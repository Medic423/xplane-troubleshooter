// StallDetective.cpp - see StallDetective.h
#include "StallDetective.h"

#include <windows.h>
#include <psapi.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

namespace StallDetective {

static const int      kStallMs      = 1000;   // no frame for this long = stall
static const int      kSampleMs     = 250;    // sample interval during a stall
static const int      kPollMs       = 50;     // watchdog check interval
static const int      kModuleRefreshSec = 10; // re-list loaded modules this often (new plugins / aircraft); never during a stall
static const size_t   kStackBytes   = 16384;  // how much of the top of the stack to copy per sample
static const int      kMaxSlots     = 24;     // distinct modules tracked per stall

// ---------- state shared with the main thread ----------
static std::atomic<long long> gLastFrameMs{0};    // steady-clock ms of the last finished frame (0 = none yet)
static std::atomic<bool>      gRun{false};
static std::thread            gThread;
static HANDLE                 gMainThread = nullptr;
static ULONG_PTR              gStackBase = 0;     // highest address of the main thread's stack
static RowWriter              gWrite;

static long long NowMs()
{
    return std::chrono::duration_cast<std::chrono::milliseconds>(
               std::chrono::steady_clock::now().time_since_epoch()).count();
}

// ---------- module table (built on the watchdog thread, never while the main thread is suspended) ----------
struct Module { ULONG_PTR base, end; std::string label; int kind; };   // kind: 0 = Windows, 1 = X-Plane, 2 = plugin, 3 = other (drivers etc.)
static std::vector<Module> gModules;

static std::string Lower(std::string s) { for (auto& c : s) c = (char)tolower((unsigned char)c); return s; }

static bool IsWindowsDll(const std::string& lowerName)
{
    static const char* k[] = { "ntdll.dll", "kernel32.dll", "kernelbase.dll", "win32u.dll", "user32.dll",
        "gdi32.dll", "gdi32full.dll", "ucrtbase.dll", "msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll",
        "combase.dll", "rpcrt4.dll", "ws2_32.dll", "sechost.dll", "advapi32.dll", "msvcrt.dll", "shell32.dll",
        "ole32.dll", "oleaut32.dll", "mswsock.dll", "winhttp.dll", "wininet.dll", "bcrypt.dll", "crypt32.dll",
        "shcore.dll", "imm32.dll", "uxtheme.dll", "dwmapi.dll", "setupapi.dll", "cfgmgr32.dll", "hid.dll",
        "dbghelp.dll", "psapi.dll", "version.dll", "powrprof.dll", "winmm.dll", "dxgi.dll" };
    for (const char* n : k) if (lowerName == n) return true;
    return false;
}

// "D:\X-Plane 12\Resources\plugins\AviTab\64\win.xpl" -> "AviTab"
// "D:\X-Plane 12\Aircraft\E-Jets\plugins\SASL_ERJ\64\win.xpl" -> "SASL_ERJ (aircraft plugin)"
static std::string LabelFor(const std::string& path, int& kind)
{
    std::string lower = Lower(path);
    size_t slash = path.find_last_of("\\/");
    std::string file = slash == std::string::npos ? path : path.substr(slash + 1);
    std::string lfile = Lower(file);
    size_t p = lower.rfind("\\plugins\\");
    if (p != std::string::npos) {
        size_t start = p + 9, stop = path.find_first_of("\\/", start);
        std::string folder = stop == std::string::npos ? file : path.substr(start, stop - start);
        if (stop == std::string::npos) folder = file;   // single-file plugin directly in plugins\ (e.g. NavigraphSimlink_64.xpl)
        bool aircraft = lower.find("\\aircraft\\") != std::string::npos;
        if (lfile == "xplm_64.dll" || lfile == "xpwidgets_64.dll") { kind = 1; return file; }
        kind = 2;
        return aircraft ? folder + " (aircraft plugin)" : folder;
    }
    if (lfile == "x-plane.exe") { kind = 1; return file; }
    kind = IsWindowsDll(lfile) ? 0 : 3;
    return file;
}

static void RefreshModules()
{
    HMODULE mods[1024]; DWORD needed = 0;
    if (!EnumProcessModules(GetCurrentProcess(), mods, sizeof(mods), &needed)) return;
    size_t n = needed / sizeof(HMODULE); if (n > 1024) n = 1024;
    std::vector<Module> list; list.reserve(n);
    for (size_t i = 0; i < n; i++) {
        MODULEINFO mi; char path[MAX_PATH * 2];
        if (!GetModuleInformation(GetCurrentProcess(), mods[i], &mi, sizeof(mi))) continue;
        if (!GetModuleFileNameExA(GetCurrentProcess(), mods[i], path, sizeof(path))) continue;
        Module m; m.base = (ULONG_PTR)mi.lpBaseOfDll; m.end = m.base + mi.SizeOfImage;
        m.label = LabelFor(path, m.kind);
        for (auto& c : m.label) if (c == ',' || c == '"' || c == ' ' || c == ':') c = '_';   // keep the CSV detail simple
        list.push_back(m);
    }
    std::sort(list.begin(), list.end(), [](const Module& a, const Module& b) { return a.base < b.base; });
    gModules.swap(list);
}

static int FindModule(ULONG_PTR a)
{
    size_t lo = 0, hi = gModules.size();          // binary search: last module with base <= a
    while (lo < hi) { size_t mid = (lo + hi) / 2; if (gModules[mid].base <= a) lo = mid + 1; else hi = mid; }
    if (lo == 0) return -1;
    const Module& m = gModules[lo - 1];
    return (a < m.end) ? (int)(lo - 1) : -1;
}

// Is 'a' plausibly a return address, i.e. does a CALL instruction end right before it?
static bool LooksLikeReturnAddress(ULONG_PTR a, const Module& m)
{
    if (a < m.base + 8 || a >= m.end) return false;
    unsigned char b[8]; SIZE_T got = 0;   // b[i] = byte at a-8+i; read safely in case the module was just unloaded
    if (!ReadProcessMemory(GetCurrentProcess(), (LPCVOID)(a - 8), b, sizeof(b), &got) || got != sizeof(b)) return false;
    if (b[8 - 5] == 0xE8) return true;                               // call rel32
    for (int k = 2; k <= 7; k++)                                     // call r/m64 (FF /2), any addressing form
        if (b[8 - k] == 0xFF && ((b[8 - k + 1] >> 3) & 7) == 2) return true;
    return false;
}

// ---------- per-stall tallies ----------
struct Tally { int idx[kMaxSlots]; int count[kMaxSlots]; int used; };
static void Add(Tally& t, int mod)
{
    if (mod < 0) return;
    for (int i = 0; i < t.used; i++) if (t.idx[i] == mod) { t.count[i]++; return; }
    if (t.used < kMaxSlots) { t.idx[t.used] = mod; t.count[t.used] = 1; t.used++; }
}
static std::string Top(const Tally& t, int maxItems)
{
    std::string out;
    bool taken[kMaxSlots] = {};
    for (int k = 0; k < maxItems; k++) {
        int best = -1;
        for (int i = 0; i < t.used; i++) if (!taken[i] && (best < 0 || t.count[i] > t.count[best])) best = i;
        if (best < 0) break;
        taken[best] = true;
        if (!out.empty()) out += ";";
        out += gModules[t.idx[best]].label + ":" + std::to_string(t.count[best]);
    }
    return out.empty() ? "none" : out;
}

// ---------- one sample ----------
static unsigned char gStackCopy[kStackBytes];   // pre-allocated: nothing is allocated while the main thread is paused

static int gUnmappedIp = 0;   // samples whose instruction pointer wasn't in any module (e.g. Lua/JIT-compiled code)

static bool Sample(Tally& ip, Tally& caller, Tally& plugin)
{
    ULONG_PTR rip = 0, rsp = 0;
    size_t copied = 0;
    if (SuspendThread(gMainThread) == (DWORD)-1) return false;
    CONTEXT ctx; memset(&ctx, 0, sizeof(ctx));
    ctx.ContextFlags = CONTEXT_CONTROL;
    if (GetThreadContext(gMainThread, &ctx)) {
        rip = (ULONG_PTR)ctx.Rip; rsp = (ULONG_PTR)ctx.Rsp;
        if (rsp && gStackBase > rsp) {
            copied = gStackBase - rsp; if (copied > kStackBytes) copied = kStackBytes;
            memcpy(gStackCopy, (const void*)rsp, copied);
        }
    }
    ResumeThread(gMainThread);
    if (!rip) return false;

    // Everything below runs with the main thread already running again.
    int ipMod = FindModule(rip);
    if (ipMod < 0) gUnmappedIp++;
    Add(ip, ipMod);
    int firstNonWindows = (ipMod >= 0 && gModules[ipMod].kind != 0) ? ipMod : -1;
    int firstPlugin     = (ipMod >= 0 && gModules[ipMod].kind == 2) ? ipMod : -1;
    for (size_t off = 0; off + sizeof(ULONG_PTR) <= copied && (firstNonWindows < 0 || firstPlugin < 0); off += sizeof(ULONG_PTR)) {
        ULONG_PTR v; memcpy(&v, gStackCopy + off, sizeof(v));
        int m = FindModule(v);
        if (m < 0 || gModules[m].kind == 0) continue;
        if (!LooksLikeReturnAddress(v, gModules[m])) continue;
        if (firstNonWindows < 0) firstNonWindows = m;
        if (firstPlugin < 0 && gModules[m].kind == 2) firstPlugin = m;
    }
    Add(caller, firstNonWindows);
    Add(plugin, firstPlugin);
    return true;
}

static void WriteStallRow(const char* event, long long stallStart, int samples, const Tally& ip, const Tally& caller, const Tally& plugin)
{
    char d[900];
    snprintf(d, sizeof(d), "dur_ms=%lld samples=%d ip=%s ip_unmapped=%d caller=%s plugin=%s",
             NowMs() - stallStart, samples, Top(ip, 3).c_str(), gUnmappedIp, Top(caller, 3).c_str(), Top(plugin, 3).c_str());
    gWrite(event, (double)(NowMs() - stallStart), d);
}

// ---------- watchdog thread ----------
static void Watch()
{
    RefreshModules();
    long long nextRefresh = NowMs() + kModuleRefreshSec * 1000LL;
    while (gRun) {
        Sleep(kPollMs);
        long long last = gLastFrameMs.load();
        long long now = NowMs();
        if (last == 0 || now - last < kStallMs) {
            if (now >= nextRefresh) { RefreshModules(); nextRefresh = now + kModuleRefreshSec * 1000LL; }
            continue;
        }
        // A stall has started (no frame for > 1 s). Sample until frames resume.
        // (No module refresh here: if the main thread is stuck holding Windows' loader lock,
        //  refreshing would block us too and we'd lose the evidence.)
        Tally ip = {}, caller = {}, plugin = {};
        int samples = 0;
        gUnmappedIp = 0;
        long long stallStart = last;
        while (gRun && gLastFrameMs.load() == last) {
            if (Sample(ip, caller, plugin)) samples++;
            // First minute: sample every 250 ms, report every second. After that (e.g. a long
            // loading screen or a hung sim) back off to every 2 s, reporting every 10 s.
            bool longStall = samples > 240;
            int every = longStall ? 5 : 4;
            if (samples > 0 && samples % every == 0) WriteStallRow("STALL_ONGOING", stallStart, samples, ip, caller, plugin);
            int waitMs = longStall ? 2000 : kSampleMs;
            for (int w = 0; w < waitMs / kPollMs && gRun && gLastFrameMs.load() == last; w++) Sleep(kPollMs);
        }
        if (samples > 0) WriteStallRow("STALL", stallStart, samples, ip, caller, plugin);
        nextRefresh = NowMs() + kModuleRefreshSec * 1000LL;
    }
}

// ---------- public ----------
bool Start(RowWriter writeRow)
{
    if (gRun) return true;
    gWrite = writeRow;
    if (!DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &gMainThread,
                         THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION, FALSE, 0))
        return false;
    NT_TIB* tib = (NT_TIB*)NtCurrentTeb();
    gStackBase = (ULONG_PTR)tib->StackBase;
    gLastFrameMs = 0;
    gRun = true;
    gThread = std::thread(Watch);
    return true;
}

void FrameDone() { gLastFrameMs.store(NowMs()); }

void Stop()
{
    gRun = false;
    if (gThread.joinable()) gThread.join();
    if (gMainThread) { CloseHandle(gMainThread); gMainThread = nullptr; }
    gLastFrameMs = 0;
}

}  // namespace StallDetective
