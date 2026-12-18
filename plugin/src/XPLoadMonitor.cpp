// XPLoadMonitor 1.0 beta 1 (X-Plane Troubleshooter) - development history: steps 1 to 2.5 below
// ------------------------
// A small X-Plane 12 plugin that writes its OWN log file, flushed after every
// line (so nothing is lost if X-Plane freezes - unlike Log.txt).
//
// What it records in X-Plane 12\Output\XPLoadMonitor\session_<date_time>.csv :
//   - one "heartbeat" row every 10 seconds (average frame time, position, altitude)
//   - a "SLOW_FRAME" row for any single frame longer than 100 ms
//   - a row whenever X-Plane sends a message (scenery loaded, airport loaded, plane loaded...)
//   - step 2: live airport-load prediction from X-Plane's own apt.dat
//       WITHIN_8NM      an airport/heliport came within 8 nm (early warning)
//       PREDICTED_LOAD  it came within 5 nm - Run 30 showed X-Plane loads its
//                       "sim objects" for every airport within ~5 nm of the track
//     detail shows the airport, its distance, and burst60s = how many predicted
//     loads happened in the last 60 seconds (the "stacking" we are hunting).
//   - step 2.2: cabin pressure / oxygen logging (chasing the E170 cabin warning)
//       PRESSURE   every 10 s with the heartbeat: cabin altitude, cabin climb
//                  rate, pressure differential, target cabin altitude, outflow
//                  valve, bleed air available L/R, packs L/R, crew O2 bottle psi
//                  step 2.3 adds: center bleed duct + center pack (X-Plane 11-style
//                  aircraft use only the center pack), APU running / APU N1 /
//                  APU bleed valve, and engine N1 + N2 for both engines
//       CABIN_ALERT whenever X-Plane's cabin-altitude or passenger-oxygen
//                  annunciator turns on or off, or cabin altitude crosses 10,000 ft
//   - step 2.4: memory logging (chasing the simHeaven layer 7 + Orbx forests collapse)
//       MEMORY     every 10 s with the heartbeat: X-Plane's own RAM use (working set and
//                  private bytes), free RAM on the PC and Windows' memory load %, and
//                  X-Plane's video memory use vs. the budget Windows gives it on the
//                  main graphics card (-1 if the card can't be queried)
//   - step 2.5: stall detective + memory-pressure events (MVP)
//       STALL_ONGOING / STALL  when no frame finishes for over 1 s: which program module the main
//                  thread was in (ip=), the first non-Windows module on its stack (caller=) and the
//                  first plugin on its stack (plugin=), with sample counts. See StallDetective.cpp.
//                  Turn off with [StallDetective] enabled=0 in plugins\XPLoadMonitor\XPLoadMonitor.ini
//       MEMORY_HIGH / MEMORY_OK  video memory use crossed 85% of Windows' budget (back under 80%)
//   - HEARTBEAT detail also has sun_deg=<sun's height above the horizon> (report: frame rate by light)
//   - 1.0 beta 1: "X-Plane Troubleshooter" in X-Plane's Plugins menu
//       MARK       the user chose Plugins > X-Plane Troubleshooter > Mark this moment (or pressed the
//                  button/key assigned to the command XPLoadMonitor/mark_moment). detail: n=<count>
//       MARK_CANCEL  a second press within 1.2 s = "end of flight": cancels the mark the first press made
//       END_FLIGHT   the user asked for a report from inside X-Plane (double press, menu or the command
//                  XPLoadMonitor/flight_report). The plugin runs XP_Tools\XP-Flight-Report.ps1 -Live in a
//                  hidden, low-priority PowerShell and shows the result in a window.
//       Menu also has: Status window, Stall detective on/off (saved in XPLoadMonitor.ini),
//       Open Troubleshooter folder.
//       SETTINGS_BACKUP  "Back up settings when X-Plane starts" (menu tick, [Backup] enabled= in the ini,
//                  on by default): runs XP_Tools\XP-Backup-and-Launch.ps1 -FromPlugin in a hidden,
//                  low-priority PowerShell; detail = Config_Backups folder + summary.
//       At shutdown the plugin saves this flight's Log.txt to XP_Tools\Reports\Logs\Log_<date>.txt.
//   - 1.0 beta 1 (2026-11-30): graphics settings and processor vs graphics card
//       HEARTBEAT detail also has gpu_ms=<average of sim/time/gpu_time_per_frame_sec_approx, in ms>
//                  (X-Plane's own estimate of graphics-card time per frame; compared with frame_ms it
//                  shows whether the processor or the graphics card is holding the frame rate back)
//   - 1.0 beta 2 (2026-12-06): after-flight prompt
//       FLIGHT_COMPLETE  the aircraft has flown, and is now stopped on the ground with the parking brake set
//                  and every engine off for 15 s. Depending on Plugins > X-Plane Troubleshooter > After each
//                  flight ([AfterFlight] mode= in the ini: ask / auto / off) the plugin asks "View your
//                  post-flight walkaround?" in a small window (ask, the default), builds the report straight
//                  away (auto), or does nothing (off). detail = asked / report opened.
//       The report window has an "Open full report" button: the browser version (.html) the report script
//                  writes next to the .txt, opened in the user's default browser.
//       GFX_SETTINGS  the graphics settings in Output\preferences\X-Plane.prf (renopt_* lines and
//                  vsync), detail "start: ..." when the plugin starts and "end: ..." when it stops.
//                  X-Plane writes that file when it quits, so "start" = the settings X-Plane started with.
//   - 1.0 beta 3 (2026-12-16): Install Check from inside X-Plane
//       INSTALL_CHECK  the user chose Plugins > X-Plane Troubleshooter > Run Install Check (or the command
//                  XPLoadMonitor/install_check). The plugin runs XP_Tools\XP-Install-Check.ps1 -Live in a hidden,
//                  low-priority PowerShell (it only reads files) and shows the result in the report window.
//                  detail = requested / report shown / report failed / report timed out.
//                  Report file: XP_Tools\Install_Check_<date_time>_in_sim.txt
//
// Each row starts with xp_clock: real time since X-Plane started, which is the
// clock Log.txt uses (0:47:00.940 style). sim_time is X-Plane's own simulation
// clock, which on the 2026-11-10 test ran about 10% faster than real time, so
// it can NOT be compared with Log.txt directly.

#include <cstdio>
#include <cstring>
#include <chrono>
#include <ctime>
#include <string>
#include <cstdint>
#include <thread>
#include <atomic>
#include <vector>
#include <deque>
#include <algorithm>

#include "AirportIndex.h"
#include "StallDetective.h"
#include <mutex>

#if IBM
#include <windows.h>
#include <psapi.h>
#include <dxgi1_4.h>
#endif

#include "XPLMDefs.h"
#include "XPLMPlugin.h"
#include "XPLMProcessing.h"
#include "XPLMDataAccess.h"
#include "XPLMUtilities.h"
#include "XPLMMenus.h"
#include "XPLMDisplay.h"
#include "XPLMGraphics.h"
#include <shellapi.h>

static const char* kPluginName = "XPLoadMonitor";
static const char* kPluginSig  = "chuck.xploadmonitor";
static const char* kVersion    = "1.0 beta 3";
// Keep this SHORT (under 64 characters). Some aircraft plugins may copy every plugin's description into a
// small buffer. Suspected cause of the X-Crafts E-Jets erj_functions error "Stack around the variable 'tempc'
// was corrupted" when loading a flight plan, which began after this text grew to ~150 characters.
static const char* kPluginDesc = "X-Plane Troubleshooter flight recorder";

static const double kSlowFrameMs    = 100.0;  // flag frames longer than this
static const double kHeartbeatSecs  = 10.0;   // summary row interval

static FILE* gLog = nullptr;
static XPLMFlightLoopID gLoop = nullptr;
static XPLMDataRef gElapsed = nullptr, gLat = nullptr, gLon = nullptr, gAltFt = nullptr;
static XPLMDataRef gGpuTime = nullptr;    // sim/time/gpu_time_per_frame_sec_approx (X-Plane's estimate)
static double gBeatGpuSum = 0; static int gBeatGpuN = 0;
static XPLMDataRef gSunPitch = nullptr;   // sun's height above the horizon, degrees (day / dusk / night in the report)

static std::chrono::steady_clock::time_point gLastFrame;
static bool   gHaveLastFrame = false;
static bool   gSimRunning = false;   // position datarefs are only valid once flight loops run
static double gBeatStart = 0, gBeatSumMs = 0, gBeatMaxMs = 0;
static int    gBeatFrames = 0;

static void WriteRow(const char* event, double frameMs, const char* detail);   // defined below
static std::string gLogName;                 // session_<date>.csv (shown in the Status window)
static std::string gLogPath;                 // full path of that file (for the in-sim report)
static int    gCancelCount = 0;              // marks cancelled by a double press
static bool        gBackupOn = true;
static HANDLE      gBackupProc = nullptr;
static std::chrono::steady_clock::time_point gBackupStart;
static std::string gBackupText = "not run";
static int         gItemBackup = -1;
static std::atomic<int> gStallCount{0};      // freezes the stall detective recorded this session
static int    gMarkCount = 0;                // moments the user marked this session
static double gVramMb = -1, gVramBudgetMb = -1;   // last video memory reading
static bool   gDetectiveOn = false;

// ---- cabin pressure / oxygen ----
static XPLMDataRef gCabAlt = nullptr, gCabVvi = nullptr, gDiffPsi = nullptr, gCabTarget = nullptr,
                   gOutflow = nullptr, gBleedL = nullptr, gBleedR = nullptr, gPackL = nullptr,
                   gPackR = nullptr, gO2Psi = nullptr, gAnnCab = nullptr, gAnnPaxO2 = nullptr,
                   gBleedC = nullptr, gPackC = nullptr, gApuRun = nullptr, gApuN1 = nullptr,
                   gApuBleed = nullptr, gN1 = nullptr, gN2 = nullptr;
static int gLastAnnCab = -1, gLastAnnPaxO2 = -1, gLastCabHigh = -1;

static float GetF(XPLMDataRef r) { return r ? XPLMGetDataf(r) : -1.0f; }
static int   GetI(XPLMDataRef r) { return r ? XPLMGetDatai(r) : -1; }
static float GetFA(XPLMDataRef r, int i)
{
    float v = -1.0f;
    if (r) XPLMGetDatavf(r, &v, i, 1);
    return v;
}

static void WritePressureRow()
{
    char d[512];
    snprintf(d, sizeof(d),
        "cab_alt=%.0f cab_vvi=%.0f dp_psi=%.2f cab_target=%.0f outflow=%.2f bleed_L=%.2f bleed_R=%.2f bleed_C=%.2f "
        "pack_L=%d pack_R=%d pack_C=%d o2_psi=%.0f apu_run=%d apu_n1=%.0f apu_bleed=%d "
        "n1_1=%.1f n1_2=%.1f n2_1=%.1f n2_2=%.1f",
        GetF(gCabAlt), GetF(gCabVvi), GetF(gDiffPsi), GetF(gCabTarget), GetF(gOutflow),
        GetF(gBleedL), GetF(gBleedR), GetF(gBleedC), GetI(gPackL), GetI(gPackR), GetI(gPackC), GetF(gO2Psi),
        GetI(gApuRun), GetF(gApuN1), GetI(gApuBleed),
        GetFA(gN1, 0), GetFA(gN1, 1), GetFA(gN2, 0), GetFA(gN2, 1));
    WriteRow("PRESSURE", 0, d);
}

static void CheckCabinAlerts()
{
    int annCab = GetI(gAnnCab), annO2 = GetI(gAnnPaxO2);
    int cabHigh = GetF(gCabAlt) >= 10000.0f ? 1 : 0;
    char d[160];
    if (gLastAnnCab != -1 && annCab != gLastAnnCab) {
        snprintf(d, sizeof(d), "cabin_altitude_12500 annunciator %s cab_alt=%.0f", annCab ? "ON" : "OFF", GetF(gCabAlt));
        WriteRow("CABIN_ALERT", 0, d); WritePressureRow();
    }
    if (gLastAnnPaxO2 != -1 && annO2 != gLastAnnPaxO2) {
        snprintf(d, sizeof(d), "passenger_oxy_on annunciator %s cab_alt=%.0f", annO2 ? "ON" : "OFF", GetF(gCabAlt));
        WriteRow("CABIN_ALERT", 0, d); WritePressureRow();
    }
    if (gLastCabHigh != -1 && cabHigh != gLastCabHigh) {
        snprintf(d, sizeof(d), "cabin altitude %s 10000 ft cab_alt=%.0f", cabHigh ? "ABOVE" : "back below", GetF(gCabAlt));
        WriteRow("CABIN_ALERT", 0, d); WritePressureRow();
    }
    gLastAnnCab = annCab; gLastAnnPaxO2 = annO2; gLastCabHigh = cabHigh;
}

// ---- airport-load prediction ----
static const double kLoadRadiusNm  = 5.0;   // measured on Run 30 (35 of 35 matched)
static const double kWarnRadiusNm  = 8.0;
static const double kCheckEverySec = 0.5;
static AirportIndex      gIndex;
static std::thread       gLoader;
static std::atomic<bool> gIndexReady{false};
static std::atomic<bool> gIndexFailed{false};
static bool              gIndexAnnounced = false;
static std::vector<uint8_t> gState;          // per airport: bit0 = within 8 nm logged, bit1 = within 5 nm logged
static std::deque<double>   gRecentLoads;    // sim times of recent PREDICTED_LOAD rows
static double gNextCheck = 0;
static std::string gAptDatPath;

// ---------- clocks ----------
// Real seconds since the X-Plane process started (matches Log.txt timestamps to ~1 s).
static double gProcStartOffset = 0;   // seconds the process had already run when the plugin loaded
static std::chrono::steady_clock::time_point gPluginStart;
static void InitClock()
{
    gPluginStart = std::chrono::steady_clock::now();
#if IBM
    FILETIME created, ex, kern, user, now;
    if (GetProcessTimes(GetCurrentProcess(), &created, &ex, &kern, &user)) {
        GetSystemTimeAsFileTime(&now);
        ULARGE_INTEGER c, n;
        c.LowPart = created.dwLowDateTime; c.HighPart = created.dwHighDateTime;
        n.LowPart = now.dwLowDateTime;     n.HighPart = now.dwHighDateTime;
        gProcStartOffset = (double)(n.QuadPart - c.QuadPart) / 1.0e7;   // 100 ns units
    }
#endif
}
static double XPClock()
{
    return gProcStartOffset + std::chrono::duration<double>(std::chrono::steady_clock::now() - gPluginStart).count();
}

// ---------- helpers ----------
static void FormatSimTime(double secs, char* out, size_t n)
{
    if (secs < 0) secs = 0;
    int h = (int)(secs / 3600); secs -= h * 3600;
    int m = (int)(secs / 60);   secs -= m * 60;
    snprintf(out, n, "%d:%02d:%06.3f", h, m, secs);
}

// The stall detective writes from its own thread, so file writes are serialized and the
// last position the main thread saw is cached (other threads must never call the X-Plane SDK).
static std::mutex gLogLock;
static std::atomic<double> gLastT{0}, gLastLat{0}, gLastLon{0}, gLastAlt{0};

static void WriteRowAt(const char* event, double frameMs, const char* detail, double t, double lat, double lon, double alt)
{
    std::lock_guard<std::mutex> lock(gLogLock);
    if (!gLog) return;
    char ts[32]; FormatSimTime(t, ts, sizeof(ts));
    char xc[32]; FormatSimTime(XPClock(), xc, sizeof(xc));
    fprintf(gLog, "%s,%s,%.3f,%s,%.1f,%.6f,%.6f,%.0f,\"%s\"\n",
            xc, ts, t, event, frameMs, lat, lon, alt, detail ? detail : "");
    fflush(gLog);   // the whole point: write to disk immediately
}

// Main thread only.
static void WriteRow(const char* event, double frameMs, const char* detail)
{
    double t   = gElapsed ? XPLMGetDataf(gElapsed) : 0;
    double lat = 0, lon = 0, alt = 0;
    if (gSimRunning) {   // reading position before the flight starts makes X-Plane log an error
        lat = gLat ? XPLMGetDatad(gLat) : 0;
        lon = gLon ? XPLMGetDatad(gLon) : 0;
        alt = gAltFt ? XPLMGetDataf(gAltFt) : 0;
    }
    gLastT = t; gLastLat = lat; gLastLon = lon; gLastAlt = alt;
    WriteRowAt(event, frameMs, detail, t, lat, lon, alt);
}

// Any thread: uses the last position the main thread recorded.
static void WriteRowFromThread(const char* event, double frameMs, const char* detail)
{
    if (event && strcmp(event, "STALL") == 0) gStallCount++;
    WriteRowAt(event, frameMs, detail, gLastT.load(), gLastLat.load(), gLastLon.load(), gLastAlt.load());
}

static void OpenLog()
{
    char sysPath[1024]; XPLMGetSystemPath(sysPath);           // e.g. D:\X-Plane 12\  (ends with separator)
    const char* sep = XPLMGetDirectorySeparator();
    std::string dir = std::string(sysPath) + "Output" + sep + "XPLoadMonitor";
#if IBM
    CreateDirectoryA(dir.c_str(), nullptr);                     // ok if it already exists
#endif
    time_t now = time(nullptr); struct tm lt;
#if IBM
    localtime_s(&lt, &now);
#else
    localtime_r(&now, &lt);
#endif
    char name[64]; strftime(name, sizeof(name), "session_%Y-%m-%d_%H%M%S.csv", &lt);
    std::string path = dir + sep + name;
    gLogName = name; gLogPath = path;
    gLog = fopen(path.c_str(), "w");
    if (gLog) {
        fprintf(gLog, "xp_clock,sim_time,sim_seconds,event,frame_ms,lat,lon,alt_ft,detail\n");
        fflush(gLog);
    }
    std::string msg = std::string(kPluginName) + ": logging to " + path + "\n";
    XPLMDebugString(msg.c_str());                                // also note it in Log.txt
}

static const char* TypeName(char t) { return t == 'H' ? "heliport" : (t == 'S' ? "seaplane" : "airport"); }

static void CheckAirports()
{
    if (gIndexFailed && !gIndexAnnounced) {
        WriteRow("AIRPORT_INDEX_FAILED", 0, gAptDatPath.c_str());
        gIndexAnnounced = true;
        return;
    }
    if (!gIndexReady) return;
    if (!gIndexAnnounced) {
        gState.assign(gIndex.All().size(), 0);
        char d[96]; snprintf(d, sizeof(d), "airports=%zu", gIndex.All().size());
        WriteRow("AIRPORT_INDEX_READY", 0, d);
        gIndexAnnounced = true;
    }
    double t = gElapsed ? XPLMGetDataf(gElapsed) : 0;
    if (t < gNextCheck) return;
    gNextCheck = t + kCheckEverySec;

    double lat = XPLMGetDatad(gLat), lon = XPLMGetDatad(gLon);
    static std::vector<int> nearby;   // (not "near" - windows.h defines near as a macro)
    gIndex.FindNear(lat, lon, kWarnRadiusNm, nearby);
    for (int i : nearby) {
        const Airport& a = gIndex.All()[i];
        double d = AirportIndex::DistanceNm(lat, lon, a.lat, a.lon);
        char detail[128];
        if (!(gState[i] & 1)) {
            gState[i] |= 1;
            snprintf(detail, sizeof(detail), "%s %s dist=%.2f", a.id.c_str(), TypeName(a.type), d);
            WriteRow("WITHIN_8NM", 0, detail);
        }
        if (!(gState[i] & 2) && d <= kLoadRadiusNm) {
            gState[i] |= 2;
            gRecentLoads.push_back(t);
            while (!gRecentLoads.empty() && t - gRecentLoads.front() > 60.0) gRecentLoads.pop_front();
            snprintf(detail, sizeof(detail), "%s %s dist=%.2f burst60s=%zu", a.id.c_str(), TypeName(a.type), d, gRecentLoads.size());
            WriteRow("PREDICTED_LOAD", 0, detail);
        }
    }
}

// ---------- memory (step 2.4) ----------
static IDXGIAdapter3* gGpu = nullptr;   // the graphics card with the most dedicated video memory
static char gGpuName[128] = "";

static void InitGpuQuery()
{
    IDXGIFactory1* f = nullptr;
    if (FAILED(CreateDXGIFactory1(__uuidof(IDXGIFactory1), (void**)&f)) || !f) return;
    SIZE_T best = 0;
    IDXGIAdapter1* a = nullptr;
    for (UINT i = 0; f->EnumAdapters1(i, &a) != DXGI_ERROR_NOT_FOUND; i++) {
        DXGI_ADAPTER_DESC1 desc;
        if (SUCCEEDED(a->GetDesc1(&desc)) && !(desc.Flags & DXGI_ADAPTER_FLAG_SOFTWARE) && desc.DedicatedVideoMemory > best) {
            IDXGIAdapter3* a3 = nullptr;
            if (SUCCEEDED(a->QueryInterface(__uuidof(IDXGIAdapter3), (void**)&a3)) && a3) {
                if (gGpu) gGpu->Release();
                gGpu = a3; best = desc.DedicatedVideoMemory;
                WideCharToMultiByte(CP_UTF8, 0, desc.Description, -1, gGpuName, sizeof(gGpuName), nullptr, nullptr);
                char d[256];
                snprintf(d, sizeof(d), "gpu=%s dedicated_vram_mb=%.0f", gGpuName, desc.DedicatedVideoMemory / 1048576.0);
                for (char* c = d; *c; c++) if (*c == ',' || *c == '"') *c = ' ';
                WriteRow("GPU_INFO", 0, d);
            }
        }
        a->Release();
    }
    f->Release();
}

static void WriteMemoryRow()
{
    double wsMb = -1, privMb = -1, availMb = -1, vramMb = -1, budgetMb = -1;
    int loadPct = -1;
    PROCESS_MEMORY_COUNTERS_EX pmc;
    if (GetProcessMemoryInfo(GetCurrentProcess(), (PROCESS_MEMORY_COUNTERS*)&pmc, sizeof(pmc))) {
        wsMb = pmc.WorkingSetSize / 1048576.0; privMb = pmc.PrivateUsage / 1048576.0;
    }
    MEMORYSTATUSEX ms; ms.dwLength = sizeof(ms);
    if (GlobalMemoryStatusEx(&ms)) { availMb = ms.ullAvailPhys / 1048576.0; loadPct = (int)ms.dwMemoryLoad; }
    if (gGpu) {
        DXGI_QUERY_VIDEO_MEMORY_INFO vi;
        if (SUCCEEDED(gGpu->QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &vi))) {
            vramMb = vi.CurrentUsage / 1048576.0; budgetMb = vi.Budget / 1048576.0;
            gVramMb = vramMb; gVramBudgetMb = budgetMb;
        }
    }
    char d[256];
    snprintf(d, sizeof(d), "proc_ws_mb=%.0f proc_private_mb=%.0f sys_avail_mb=%.0f sys_load_pct=%d vram_used_mb=%.0f vram_budget_mb=%.0f",
             wsMb, privMb, availMb, loadPct, vramMb, budgetMb);
    WriteRow("MEMORY", 0, d);

    // Memory-pressure events: over 85% of the video memory budget, and back under 80%.
    static bool high = false;
    if (vramMb > 0 && budgetMb > 0) {
        double pct = 100.0 * vramMb / budgetMb;
        char e[160];
        snprintf(e, sizeof(e), "vram_pct=%.0f vram_used_mb=%.0f vram_budget_mb=%.0f", pct, vramMb, budgetMb);
        if (!high && pct >= 85.0)     { high = true;  WriteRow("MEMORY_HIGH", 0, e); }
        else if (high && pct < 80.0)  { high = false; WriteRow("MEMORY_OK", 0, e); }
    }
}

// ---------- settings file: plugins\XPLoadMonitor\XPLoadMonitor.ini ----------
static std::string IniPath()
{
    HMODULE self = nullptr; char path[MAX_PATH * 2];
    if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                            (LPCSTR)&IniPath, &self) || !GetModuleFileNameA(self, path, sizeof(path)))
        return "";
    std::string p = path;                                   // ...\plugins\XPLoadMonitor\64\win.xpl
    for (int up = 0; up < 2; up++) { size_t k = p.find_last_of("\\/"); if (k != std::string::npos) p.resize(k); }
    return p + "\\XPLoadMonitor.ini";
}

static bool IniFlag(const char* section, bool dflt)   // reads/creates [section] enabled=0/1
{
    std::string ini = IniPath();
    if (ini.empty()) return dflt;
    int v = GetPrivateProfileIntA(section, "enabled", -1, ini.c_str());
    if (v == -1) { WritePrivateProfileStringA(section, "enabled", dflt ? "1" : "0", ini.c_str()); return dflt; }
    return v != 0;
}
static void IniSetFlag(const char* section, bool on)
{
    std::string ini = IniPath();
    if (!ini.empty()) WritePrivateProfileStringA(section, "enabled", on ? "1" : "0", ini.c_str());
}

static bool StallDetectiveEnabled()
{
    std::string ini = IniPath();
    if (ini.empty()) return true;
    if (GetFileAttributesA(ini.c_str()) == INVALID_FILE_ATTRIBUTES) {
        FILE* f = fopen(ini.c_str(), "w");
        if (f) {
            fprintf(f, "; XPLoadMonitor settings\n"
                       "; Stall detective: when X-Plane freezes for more than 1 second, record which program\n"
                       "; (X-Plane, a plugin, a driver) it was busy in. Set enabled=0 to turn it off.\n"
                       "[StallDetective]\nenabled=1\n");
            fclose(f);
        }
    }
    return GetPrivateProfileIntA("StallDetective", "enabled", 1, ini.c_str()) != 0;
}

// ---------- "X-Plane Troubleshooter" in X-Plane's Plugins menu (1.0 beta 1) ----------
//   Mark this moment     - also the command XPLoadMonitor/mark_moment, so it can go on a joystick button
//   Status...            - small window: recording, marks, freezes, video memory
//   Stall detective      - tick = on; saved in XPLoadMonitor.ini
//   Open Troubleshooter folder
// All of this runs on X-Plane's main thread (menu, command and window callbacks).
static XPLMMenuID     gMenu = nullptr;
static int            gMenuItem = -1, gItemDetective = -1;
static XPLMCommandRef gMarkCmd = nullptr;
static XPLMWindowID   gStatusWin = nullptr;
static double         gEnableClock = 0;
enum { kItemStatus = 1, kItemDetective = 2, kItemFolder = 3, kItemBackup = 4, kItemAfterAsk = 10, kItemAfterAuto = 11, kItemAfterOff = 12 };
static XPLMMenuID     gAfterMenu = nullptr;
static int            gAfterParent = -1, gItemAfter[3] = {-1, -1, -1};
static XPLMCommandRef gReportCmd = nullptr;
static XPLMCommandRef gInstallCmd = nullptr;   // XPLoadMonitor/install_check (1.0 beta 3)

static void UpdateDetectiveTick()
{
    if (gMenu && gItemDetective >= 0)
        XPLMCheckMenuItem(gMenu, gItemDetective, gDetectiveOn ? xplm_Menu_Checked : xplm_Menu_Unchecked);
}

static void SetDetective(bool on)
{
    if (on == gDetectiveOn) return;
    if (on) gDetectiveOn = StallDetective::Start(WriteRowFromThread);
    else  { StallDetective::Stop(); gDetectiveOn = false; }
    std::string ini = IniPath();
    if (!ini.empty()) WritePrivateProfileStringA("StallDetective", "enabled", gDetectiveOn ? "1" : "0", ini.c_str());
    WriteRow("STALL_DETECTIVE", 0, gDetectiveOn ? "on (menu)" : (on ? "could not start (menu)" : "off (menu)"));
    UpdateDetectiveTick();
}

static void MarkMoment()
{
    gMarkCount++;
    char d[32]; snprintf(d, sizeof(d), "n=%d", gMarkCount);
    WriteRow("MARK", 0, d);
    char msg[96]; snprintf(msg, sizeof(msg), "Troubleshooter: moment %d marked", gMarkCount - gCancelCount);
    XPLMSpeakString(msg);   // X-Plane shows this on screen (and speaks it if speech is turned on)
}

static void StartReport();   // below
static std::chrono::steady_clock::time_point gLastPress;
static bool gPressArmed = false;   // true for 1.2 s after a single press: a second press means "end of flight"

static int MarkCommand(XPLMCommandRef, XPLMCommandPhase phase, void*)
{
    if (phase != xplm_CommandBegin) return 0;
    auto now = std::chrono::steady_clock::now();
    if (gPressArmed && std::chrono::duration<double>(now - gLastPress).count() < 1.2) {
        gPressArmed = false;
        char d[32]; snprintf(d, sizeof(d), "n=%d", gMarkCount);   // the first press's mark wasn't a real mark
        WriteRow("MARK_CANCEL", 0, d);
        gCancelCount++;
        StartReport();
    } else {
        gPressArmed = true; gLastPress = now;
        MarkMoment();
    }
    return 0;   // handled
}
static int ReportCommand(XPLMCommandRef, XPLMCommandPhase phase, void*)
{
    if (phase == xplm_CommandBegin) StartReport();
    return 0;
}
static void StartInstallCheck();   // below
static int InstallCommand(XPLMCommandRef, XPLMCommandPhase phase, void*)
{
    if (phase == xplm_CommandBegin) StartInstallCheck();
    return 0;
}

static void OpenToolsFolder()
{
    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    std::string tools = std::string(sysPath) + "XP_Tools";
    std::string target = (GetFileAttributesA(tools.c_str()) != INVALID_FILE_ATTRIBUTES)
                         ? tools : std::string(sysPath) + "Output\\XPLoadMonitor";
    ShellExecuteA(nullptr, "open", target.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
}

static void DrawStatus(XPLMWindowID id, void*)
{
    int l, t, r, b; XPLMGetWindowGeometry(id, &l, &t, &r, &b);
    float white[] = {1.0f, 1.0f, 1.0f}, green[] = {0.55f, 1.0f, 0.55f}, amber[] = {1.0f, 0.8f, 0.3f}, red[] = {1.0f, 0.45f, 0.4f};
    int x = l + 10, y = t - 20;
    char line[200];
    auto put = [&](float* c, const char* txt) { XPLMDrawString(c, x, y, txt, nullptr, xplmFont_Proportional); y -= 18; };

    snprintf(line, sizeof(line), "X-Plane Troubleshooter %s", kVersion); put(white, line);
    if (gLog) { snprintf(line, sizeof(line), "Recording: on  (%s)", gLogName.c_str()); put(green, line); }
    else put(red, "Recording: OFF - the recording file could not be opened");
    snprintf(line, sizeof(line), "Recording for: %.0f min", (XPClock() - gEnableClock) / 60.0); put(white, line);
    snprintf(line, sizeof(line), "Stall detective: %s     Freezes recorded: %d", gDetectiveOn ? "on" : "off", gStallCount.load());
    put(gDetectiveOn ? white : amber, line);
    snprintf(line, sizeof(line), "Moments marked: %d", gMarkCount - gCancelCount); put(white, line);
    if (gVramMb > 0 && gVramBudgetMb > 0) {
        double pct = 100.0 * gVramMb / gVramBudgetMb;
        snprintf(line, sizeof(line), "Video memory: %.0f%% of %.1f GB  (%s)", pct, gVramBudgetMb / 1024.0,
                 pct < 75 ? "fine" : (pct < 90 ? "getting close" : "at the limit"));
        put(pct < 75 ? green : (pct < 90 ? amber : red), line);
    } else put(white, "Video memory: not available");
    snprintf(line, sizeof(line), "Settings backup: %s", gBackupText.c_str());
    int wrapW = r - l - 20;
    XPLMDrawString(white, x, y, line, &wrapW, xplmFont_Proportional);
    y -= (XPLMMeasureString(xplmFont_Proportional, line, (int)strlen(line)) > wrapW) ? 36 : 18;
    y -= 4;
    put(white, "Saw a stutter? Plugins > X-Plane Troubleshooter > Mark this moment.");
    put(white, "Report so far: press Mark twice quickly, or choose Show flight report.");
}
static int  StatusClick(XPLMWindowID, int, int, XPLMMouseStatus, void*) { return 1; }
static void StatusKey(XPLMWindowID, char, XPLMKeyFlags, char, void*, int) {}
static XPLMCursorStatus StatusCursor(XPLMWindowID, int, int, void*) { return xplm_CursorDefault; }
static int  StatusWheel(XPLMWindowID, int, int, int, int, void*) { return 0; }

static void ShowStatus()
{
    if (!gStatusWin) {
        int sl, st, sr, sb; XPLMGetScreenBoundsGlobal(&sl, &st, &sr, &sb);
        XPLMCreateWindow_t w = {};
        w.structSize = sizeof(w);
        w.left = sl + 80; w.top = st - 120; w.right = w.left + 520; w.bottom = w.top - 214;   // 10-11 lines
        w.visible = 1;
        w.drawWindowFunc = DrawStatus; w.handleMouseClickFunc = StatusClick; w.handleRightClickFunc = StatusClick;
        w.handleKeyFunc = StatusKey; w.handleCursorFunc = StatusCursor; w.handleMouseWheelFunc = StatusWheel;
        w.decorateAsFloatingWindow = xplm_WindowDecorationRoundRectangle;
        w.layer = xplm_WindowLayerFloatingWindows;
        gStatusWin = XPLMCreateWindowEx(&w);
        if (gStatusWin) XPLMSetWindowTitle(gStatusWin, "X-Plane Troubleshooter");
    } else {
        XPLMSetWindowIsVisible(gStatusWin, 1);
        XPLMBringWindowToFront(gStatusWin);
    }
}

// ---------- flight report from inside X-Plane ----------
// Runs XP_Tools\XP-Flight-Report.ps1 -Live in a hidden, low-priority PowerShell (it only reads files),
// checks once per frame whether it has finished, then shows the report in a scrollable window.
enum ReportState { kRepNone, kRepBuilding, kRepReady, kRepFailed };
static ReportState  gRepState = kRepNone;
static HANDLE       gRepProc = nullptr;
static std::chrono::steady_clock::time_point gRepStart;
static std::string  gRepFile, gRepMsg;
static char         gRepAsOf[16] = "";          // local time the report was asked for, e.g. 11:58
static std::vector<std::string> gRepLines, gRepWrapped;
static int          gRepWrapChars = 0, gRepScroll = 0;
static XPLMWindowID gRepWin = nullptr;
static int gBtnNoteL = 0, gBtnNoteR = 0, gBtnCloseL = 0, gBtnCloseR = 0, gBtnB = 0, gBtnT = 0;   // button hit boxes
static int gBtnHtmlL = 0, gBtnHtmlR = 0;
// 1.0 beta 3: the same window also shows the Install Check (XP_Tools\XP-Install-Check.ps1 -Live).
static bool         gRepInstall = false;        // true = the window holds the Install Check, false = the flight report
static const char*  RepWhat() { return gRepInstall ? "Install Check" : "flight report"; }
static std::string ReportHtml()   // the browser version the report script writes next to the .txt
{
    std::string h = gRepFile; size_t dot = h.rfind('.');
    if (dot == std::string::npos) return "";
    h = h.substr(0, dot) + ".html";
    return (GetFileAttributesA(h.c_str()) != INVALID_FILE_ATTRIBUTES) ? h : "";
}

static std::string ToolsDir()
{
    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    return std::string(sysPath) + "XP_Tools";
}

static void LoadReportFile()
{
    gRepLines.clear(); gRepWrapped.clear(); gRepWrapChars = 0; gRepScroll = 0;
    FILE* f = fopen(gRepFile.c_str(), "r");
    if (!f) { gRepState = kRepFailed; gRepMsg = "The report finished, but its file could not be opened: " + gRepFile; return; }
    char buf[2048];
    while (fgets(buf, sizeof(buf), f)) {
        size_t n = strlen(buf);
        while (n && (buf[n - 1] == '\n' || buf[n - 1] == '\r')) buf[--n] = 0;
        gRepLines.push_back(buf);
    }
    fclose(f);
    gRepState = gRepLines.empty() ? kRepFailed : kRepReady;
    if (gRepLines.empty()) gRepMsg = "The report came out empty.";
}

static void PollReport()   // called every frame from the flight loop; cheap when nothing is running
{
    if (!gRepProc) return;
    if (WaitForSingleObject(gRepProc, 0) == WAIT_OBJECT_0) {
        DWORD code = 1; GetExitCodeProcess(gRepProc, &code);
        CloseHandle(gRepProc); gRepProc = nullptr;
        const char* ev = gRepInstall ? "INSTALL_CHECK" : "END_FLIGHT";
        if (GetFileAttributesA(gRepFile.c_str()) != INVALID_FILE_ATTRIBUTES) {
            LoadReportFile();
            if (gRepState == kRepReady) XPLMSpeakString(gRepInstall ? "Troubleshooter: the install check is ready"
                                                                    : "Troubleshooter: your flight report is ready");
        } else {
            gRepState = kRepFailed;
            char m[260]; snprintf(m, sizeof(m), "The %s program stopped without making a report (exit code %lu). Quit X-Plane and run %s from X-Plane Troubleshooter.bat instead.",
                                  RepWhat(), (unsigned long)code, gRepInstall ? "option 3 (Install Check)" : "option 2 (Flight report)");
            gRepMsg = m;
        }
        WriteRow(ev, 0, gRepState == kRepReady ? "report shown" : "report failed");
    } else if (std::chrono::duration<double>(std::chrono::steady_clock::now() - gRepStart).count() > (gRepInstall ? 300 : 180)) {
        TerminateProcess(gRepProc, 1); CloseHandle(gRepProc); gRepProc = nullptr;
        gRepState = kRepFailed;
        gRepMsg = gRepInstall ? "The Install Check took more than 5 minutes and was stopped. Quit X-Plane and run option 3 (Install Check) from X-Plane Troubleshooter.bat instead."
                              : "The report took more than 3 minutes and was stopped. Quit X-Plane and run the Flight Report from the Troubleshooter menu instead.";
        WriteRow(gRepInstall ? "INSTALL_CHECK" : "END_FLIGHT", 0, "report timed out");
    }
}

static void WrapReport(int maxChars)   // re-wrap the report lines to the window width
{
    if (maxChars < 30) maxChars = 30;
    if (maxChars == gRepWrapChars && !gRepWrapped.empty()) return;
    gRepWrapChars = maxChars; gRepWrapped.clear();
    for (const std::string& l : gRepLines) {
        if ((int)l.size() <= maxChars) { gRepWrapped.push_back(l); continue; }
        size_t ind = l.find_first_not_of(' '); if (ind == std::string::npos || ind > 20) ind = 0;
        std::string pad(ind + 2, ' '), rest = l; bool first = true;
        while (!rest.empty()) {
            int room = first ? maxChars : maxChars - (int)pad.size();
            if ((int)rest.size() <= room) { gRepWrapped.push_back(first ? rest : pad + rest); break; }
            int cut = room; while (cut > room / 2 && rest[cut] != ' ') cut--;
            if (cut <= room / 2) cut = room;
            gRepWrapped.push_back(first ? rest.substr(0, cut) : pad + rest.substr(0, cut));
            rest = rest.substr(cut); size_t k = rest.find_first_not_of(' '); rest = (k == std::string::npos) ? "" : rest.substr(k);
            first = false;
        }
    }
}

static void DrawReport(XPLMWindowID id, void*)
{
    int l, t, r, b; XPLMGetWindowGeometry(id, &l, &t, &r, &b);
    int cw = 8, ch = 12; XPLMGetFontDimensions(xplmFont_Basic, &cw, &ch, nullptr);
    if (cw <= 0) cw = 8;
    int lh = ch + 3;
    float white[] = {1.0f, 1.0f, 1.0f}, amber[] = {1.0f, 0.8f, 0.3f}, grey[] = {0.7f, 0.7f, 0.7f}, cyan[] = {0.5f, 0.85f, 1.0f},
          red[] = {1.0f, 0.45f, 0.4f};
    int x = l + 10, y = t - 16;
    char line[400];
    if (gRepInstall) {
        // notice at the top: what the Install Check is, and that fixing needs X-Plane closed
        snprintf(line, sizeof(line), "Install Check (%s): looks at your add-ons on disk. It only LOOKS - nothing was changed.", gRepAsOf);
        XPLMDrawString(amber, x, y, line, nullptr, xplmFont_Proportional); y -= 16;
        XPLMDrawString(amber, x, y, "To fix anything, quit X-Plane first, then use option 4 in X-Plane Troubleshooter.bat.", nullptr, xplmFont_Proportional);
    } else {
        // notice at the top: this report covers the flight up to now
        snprintf(line, sizeof(line), "This report covers your flight up to now (%s) - everything so far is included.", gRepAsOf);
        XPLMDrawString(amber, x, y, line, nullptr, xplmFont_Proportional); y -= 16;
        XPLMDrawString(amber, x, y, "Only how the session ends (a normal quit or a crash) is missing until X-Plane has closed.", nullptr, xplmFont_Proportional);
    }
    y -= 22;
    int contentTop = y, contentBottom = b + 34;

    if (gRepState == kRepBuilding) {
        double secs = std::chrono::duration<double>(std::chrono::steady_clock::now() - gRepStart).count();
        snprintf(line, sizeof(line), gRepInstall ? "Checking your aircraft, scenery and plugins... %.0f s" : "Building your flight report... %.0f s", secs);
        XPLMDrawString(white, x, y, line, nullptr, xplmFont_Proportional); y -= 18;
        XPLMDrawString(grey, x, y, gRepInstall ? "X-Plane keeps running normally while it checks. This usually takes about a minute."
                                               : "X-Plane keeps running normally while it builds. This usually takes 10-30 seconds.", nullptr, xplmFont_Proportional);
    } else if (gRepState == kRepFailed) {
        int wrapW = r - l - 20;
        XPLMDrawString(amber, x, y, gRepMsg.c_str(), &wrapW, xplmFont_Proportional);
    } else if (gRepState == kRepReady) {
        WrapReport((r - l - 24) / cw);
        int rows = (contentTop - contentBottom) / lh; if (rows < 1) rows = 1;
        int maxScroll = (int)gRepWrapped.size() - rows; if (maxScroll < 0) maxScroll = 0;
        if (gRepScroll > maxScroll) gRepScroll = maxScroll;
        if (gRepScroll < 0) gRepScroll = 0;
        for (int i = 0; i < rows && gRepScroll + i < (int)gRepWrapped.size(); i++) {
            const std::string& s = gRepWrapped[gRepScroll + i];
            bool head = !s.empty() && s[0] != ' ' && s.find_first_of("abcdefghijklmnopqrstuvwxyz") == std::string::npos;
            float* col = head ? cyan : white;
            if (gRepInstall && !s.empty() && s[0] != ' ') {   // Install Check finding titles: "3. [WARNING] Scenery: ..."
                if (s.find("[PROBLEM]") != std::string::npos) col = red;
                else if (s.find("[WARNING]") != std::string::npos) col = amber;
            }
            XPLMDrawString(col, x, contentTop - i * lh, s.c_str(), nullptr, xplmFont_Basic);
        }
        if (maxScroll > 0) {
            snprintf(line, sizeof(line), "Lines %d-%d of %d - scroll with the mouse wheel", gRepScroll + 1,
                     (gRepScroll + rows < (int)gRepWrapped.size()) ? gRepScroll + rows : (int)gRepWrapped.size(), (int)gRepWrapped.size());
            XPLMDrawString(grey, r - 10 - (int)XPLMMeasureString(xplmFont_Proportional, line, (int)strlen(line)), b + 12, line, nullptr, xplmFont_Proportional);
        }
    }
    // buttons along the bottom
    gBtnB = b + 6; gBtnT = b + 24;
    const char* html = "[ Open full report (browser) ]"; const char* note = "[ Open in Notepad ]"; const char* close = "[ Close ]";
    bool haveHtml = (gRepState == kRepReady) && !ReportHtml().empty();
    gBtnHtmlL = x; gBtnHtmlR = haveHtml ? x + (int)XPLMMeasureString(xplmFont_Proportional, html, (int)strlen(html)) : x - 20;
    gBtnNoteL = gBtnHtmlR + 20; gBtnNoteR = gBtnNoteL + (int)XPLMMeasureString(xplmFont_Proportional, note, (int)strlen(note));
    gBtnCloseL = gBtnNoteR + 20; gBtnCloseR = gBtnCloseL + (int)XPLMMeasureString(xplmFont_Proportional, close, (int)strlen(close));
    if (haveHtml) XPLMDrawString(cyan, gBtnHtmlL, b + 12, html, nullptr, xplmFont_Proportional);
    if (gRepState == kRepReady) XPLMDrawString(cyan, gBtnNoteL, b + 12, note, nullptr, xplmFont_Proportional);
    XPLMDrawString(cyan, gBtnCloseL, b + 12, close, nullptr, xplmFont_Proportional);
}
static int ReportClick(XPLMWindowID id, int mx, int my, XPLMMouseStatus st, void*)
{
    if (st != xplm_MouseDown) return 1;
    if (my >= gBtnB && my <= gBtnT) {
        if (mx >= gBtnHtmlL && mx <= gBtnHtmlR && gRepState == kRepReady) {
            std::string h = ReportHtml();
            if (!h.empty()) ShellExecuteA(nullptr, "open", h.c_str(), nullptr, nullptr, SW_SHOWNORMAL);   // default browser
        }
        else if (mx >= gBtnNoteL && mx <= gBtnNoteR && gRepState == kRepReady)
            ShellExecuteA(nullptr, "open", "notepad.exe", ("\"" + gRepFile + "\"").c_str(), nullptr, SW_SHOWNORMAL);
        else if (mx >= gBtnCloseL && mx <= gBtnCloseR) XPLMSetWindowIsVisible(id, 0);
    }
    return 1;
}
static int ReportWheel(XPLMWindowID, int, int, int wheel, int clicks, void*)
{
    if (wheel == 0) gRepScroll -= clicks * 3;
    return 1;
}

static void ShowReportWindow()
{
    if (!gRepWin) {
        int sl, st, sr, sb; XPLMGetScreenBoundsGlobal(&sl, &st, &sr, &sb);
        int w = 800, h = 600;
        if (sr - sl < w + 100) w = sr - sl - 100;
        if (st - sb < h + 150) h = st - sb - 150;
        XPLMCreateWindow_t c = {};
        c.structSize = sizeof(c);
        c.left = sl + (sr - sl - w) / 2; c.right = c.left + w; c.top = st - 100; c.bottom = c.top - h;
        c.visible = 1;
        c.drawWindowFunc = DrawReport; c.handleMouseClickFunc = ReportClick; c.handleRightClickFunc = StatusClick;
        c.handleKeyFunc = StatusKey; c.handleCursorFunc = StatusCursor; c.handleMouseWheelFunc = ReportWheel;
        c.decorateAsFloatingWindow = xplm_WindowDecorationRoundRectangle;
        c.layer = xplm_WindowLayerFloatingWindows;
        gRepWin = XPLMCreateWindowEx(&c);
        if (gRepWin) XPLMSetWindowResizingLimits(gRepWin, 560, 300, 1600, 1400);
    } else {
        XPLMSetWindowIsVisible(gRepWin, 1);
        XPLMBringWindowToFront(gRepWin);
    }
    if (gRepWin) XPLMSetWindowTitle(gRepWin, gRepInstall ? "X-Plane Troubleshooter - Install Check" : "X-Plane Troubleshooter - Flight report");
}

static bool ReportBusy()   // only one report program runs at a time (they share the window)
{
    if (!gRepProc) return false;
    ShowReportWindow();
    XPLMSpeakString(gRepInstall ? "Troubleshooter: the install check is still running" : "Troubleshooter: the report is still being built");
    return true;
}

// Runs XP_Tools\XP-Install-Check.ps1 -Live in a hidden, low-priority PowerShell (it only reads files:
// it never moves, renames or deletes anything) and shows the result in the report window.
static void StartInstallCheck()
{
    if (ReportBusy()) return;
    gRepInstall = true;
    time_t now = time(nullptr); struct tm lt; localtime_s(&lt, &now); strftime(gRepAsOf, sizeof(gRepAsOf), "%H:%M", &lt);
    std::string tools = ToolsDir(), script = tools + "\\XP-Install-Check.ps1";
    gRepLines.clear(); gRepWrapped.clear(); gRepScroll = 0;
    if (GetFileAttributesA(script.c_str()) == INVALID_FILE_ATTRIBUTES) {
        gRepState = kRepFailed;
        gRepMsg = "Can't find XP_Tools\\XP-Install-Check.ps1. Put the XP_Tools folder inside your X-Plane 12 folder (see the README).";
        ShowReportWindow(); return;
    }
    char stamp[32]; strftime(stamp, sizeof(stamp), "%Y-%m-%d_%H%M%S", &lt);
    gRepFile = tools + "\\Install_Check_" + stamp + "_in_sim.txt";   // next to the ones option 3 writes
    DeleteFileA(gRepFile.c_str());
    std::string cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + script +
                      "\" -Live -NoOpen -OutFile \"" + gRepFile + "\"";
    std::vector<char> buf(cmd.begin(), cmd.end()); buf.push_back(0);
    STARTUPINFOA si = {}; si.cb = sizeof(si);
    PROCESS_INFORMATION pi = {};
    if (CreateProcessA(nullptr, buf.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW | BELOW_NORMAL_PRIORITY_CLASS,
                       nullptr, tools.c_str(), &si, &pi)) {
        CloseHandle(pi.hThread);
        gRepProc = pi.hProcess; gRepStart = std::chrono::steady_clock::now(); gRepState = kRepBuilding;
        WriteRow("INSTALL_CHECK", 0, "requested");
        XPLMSpeakString("Troubleshooter: checking your add-ons");
    } else {
        gRepState = kRepFailed;
        char m[160]; snprintf(m, sizeof(m), "Couldn't start PowerShell to run the Install Check (Windows error %lu).", (unsigned long)GetLastError());
        gRepMsg = m;
    }
    ShowReportWindow();
}

static void StartReport()
{
    if (ReportBusy()) return;
    gRepInstall = false;
    time_t now = time(nullptr); struct tm lt; localtime_s(&lt, &now); strftime(gRepAsOf, sizeof(gRepAsOf), "%H:%M", &lt);
    std::string tools = ToolsDir(), script = tools + "\\XP-Flight-Report.ps1";
    gRepLines.clear(); gRepWrapped.clear(); gRepScroll = 0;
    if (GetFileAttributesA(script.c_str()) == INVALID_FILE_ATTRIBUTES || gLogPath.empty()) {
        gRepState = kRepFailed;
        gRepMsg = gLogPath.empty() ? "Nothing has been recorded yet, so there's no report to show."
                                   : "Can't find XP_Tools\\XP-Flight-Report.ps1. Put the XP_Tools folder inside your X-Plane 12 folder (see the README).";
        ShowReportWindow(); return;
    }
    std::string reports = tools + "\\Reports";
    CreateDirectoryA(reports.c_str(), nullptr);
    std::string base = gLogName; size_t dot = base.rfind('.'); if (dot != std::string::npos) base.resize(dot);
    if (base.rfind("session_", 0) == 0) base = base.substr(8);
    gRepFile = reports + "\\Flight_Report_" + base + "_so_far.txt";
    DeleteFileA(gRepFile.c_str());
    std::string cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + script +
                      "\" -Csv \"" + gLogPath + "\" -Live -NoOpen -OutFile \"" + gRepFile + "\"";
    std::vector<char> buf(cmd.begin(), cmd.end()); buf.push_back(0);
    STARTUPINFOA si = {}; si.cb = sizeof(si);
    PROCESS_INFORMATION pi = {};
    if (CreateProcessA(nullptr, buf.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW | BELOW_NORMAL_PRIORITY_CLASS,
                       nullptr, tools.c_str(), &si, &pi)) {
        CloseHandle(pi.hThread);
        gRepProc = pi.hProcess; gRepStart = std::chrono::steady_clock::now(); gRepState = kRepBuilding;
        WriteRow("END_FLIGHT", 0, "report requested");
        XPLMSpeakString("Troubleshooter: building your flight report");
    } else {
        gRepState = kRepFailed;
        char m[160]; snprintf(m, sizeof(m), "Couldn't start PowerShell to build the report (Windows error %lu).", (unsigned long)GetLastError());
        gRepMsg = m;
    }
    ShowReportWindow();
}

// ---------- after each flight (1.0 beta 2): "View your post-flight walkaround?" ----------
// The flight is over when the aircraft has been airborne (over ~500 ft above the ground) and is now on the
// ground, stopped, with the parking brake set and every engine off, for 15 seconds. Checked once a second.
enum { kAfterAsk = 0, kAfterAuto = 1, kAfterOff = 2 };
static int          gAfterMode = kAfterAsk;
static XPLMDataRef  gOnGround = nullptr, gGroundSpeed = nullptr, gParkBrake = nullptr, gEngRunning = nullptr, gAglM = nullptr;
static bool         gWasAirborne = false, gEndHandled = false;
static double       gEndSince = -1;
static std::chrono::steady_clock::time_point gEndLastCheck;
static XPLMWindowID gAfterWin = nullptr;
static int gAftViewL = 0, gAftViewR = 0, gAftNotL = 0, gAftNotR = 0, gAftB = 0, gAftT = 0;

static void LoadAfterMode()
{
    std::string ini = IniPath(); if (ini.empty()) return;
    char v[16] = "";
    GetPrivateProfileStringA("AfterFlight", "mode", "", v, sizeof(v), ini.c_str());
    if (!v[0]) { WritePrivateProfileStringA("AfterFlight", "mode", "ask", ini.c_str()); gAfterMode = kAfterAsk; return; }
    gAfterMode = (_stricmp(v, "auto") == 0) ? kAfterAuto : (_stricmp(v, "off") == 0) ? kAfterOff : kAfterAsk;
}
static void SaveAfterMode()
{
    std::string ini = IniPath(); if (ini.empty()) return;
    WritePrivateProfileStringA("AfterFlight", "mode", gAfterMode == kAfterAuto ? "auto" : (gAfterMode == kAfterOff ? "off" : "ask"), ini.c_str());
}

static void DrawAfter(XPLMWindowID id, void*)
{
    int l, t, r, b; XPLMGetWindowGeometry(id, &l, &t, &r, &b);
    float white[] = {1.0f, 1.0f, 1.0f}, grey[] = {0.7f, 0.7f, 0.7f}, cyan[] = {0.5f, 0.85f, 1.0f};
    int x = l + 12, y = t - 22;
    char line[200];
    XPLMDrawString(cyan, x, y, "FLIGHT COMPLETE", nullptr, xplmFont_Proportional); y -= 20;
    int marks = gMarkCount - gCancelCount, stalls = gStallCount.load();
    snprintf(line, sizeof(line), "%.0f min recorded  |  %d mark%s  |  %d freeze%s of a second or more",
             (XPClock() - gEnableClock) / 60.0, marks, marks == 1 ? "" : "s", stalls, stalls == 1 ? "" : "s");
    XPLMDrawString(white, x, y, line, nullptr, xplmFont_Proportional); y -= 24;
    XPLMDrawString(white, x, y, "View your post-flight walkaround?", nullptr, xplmFont_Proportional); y -= 30;
    const char* view = "[ View report ]"; const char* later = "[ Not now ]";
    gAftB = y - 6; gAftT = y + 12;
    gAftViewL = x; gAftViewR = x + (int)XPLMMeasureString(xplmFont_Proportional, view, (int)strlen(view));
    gAftNotL = gAftViewR + 24; gAftNotR = gAftNotL + (int)XPLMMeasureString(xplmFont_Proportional, later, (int)strlen(later));
    XPLMDrawString(cyan, gAftViewL, y, view, nullptr, xplmFont_Proportional);
    XPLMDrawString(cyan, gAftNotL, y, later, nullptr, xplmFont_Proportional);
    XPLMDrawString(grey, x, b + 10, "Change this: Plugins > X-Plane Troubleshooter > After each flight", nullptr, xplmFont_Proportional);
}
static int AfterClick(XPLMWindowID id, int mx, int my, XPLMMouseStatus st, void*)
{
    if (st != xplm_MouseDown) return 1;
    if (my >= gAftB && my <= gAftT) {
        if (mx >= gAftViewL && mx <= gAftViewR) { XPLMSetWindowIsVisible(id, 0); WriteRow("FLIGHT_COMPLETE", 0, "view report"); StartReport(); }
        else if (mx >= gAftNotL && mx <= gAftNotR) { XPLMSetWindowIsVisible(id, 0); WriteRow("FLIGHT_COMPLETE", 0, "not now"); }
    }
    return 1;
}
static void ShowAfterPrompt()
{
    if (!gAfterWin) {
        int sl, st, sr, sb; XPLMGetScreenBoundsGlobal(&sl, &st, &sr, &sb);
        int w = 470, h = 150;
        XPLMCreateWindow_t c = {};
        c.structSize = sizeof(c);
        c.left = sl + (sr - sl - w) / 2; c.right = c.left + w; c.top = st - 140; c.bottom = c.top - h;
        c.visible = 1;
        c.drawWindowFunc = DrawAfter; c.handleMouseClickFunc = AfterClick; c.handleRightClickFunc = StatusClick;
        c.handleKeyFunc = StatusKey; c.handleCursorFunc = StatusCursor; c.handleMouseWheelFunc = StatusWheel;
        c.decorateAsFloatingWindow = xplm_WindowDecorationRoundRectangle;
        c.layer = xplm_WindowLayerFloatingWindows;
        gAfterWin = XPLMCreateWindowEx(&c);
        if (gAfterWin) XPLMSetWindowTitle(gAfterWin, "X-Plane Troubleshooter");
    } else {
        XPLMSetWindowIsVisible(gAfterWin, 1);
        XPLMBringWindowToFront(gAfterWin);
    }
}

static void ResetFlightEnd() { gWasAirborne = false; gEndHandled = false; gEndSince = -1; }

static void CheckFlightEnd()   // called every frame; does its work once a second
{
    if (gAfterMode == kAfterOff || !gOnGround) return;
    auto now = std::chrono::steady_clock::now();
    if (std::chrono::duration<double>(now - gEndLastCheck).count() < 1.0) return;
    gEndLastCheck = now;
    bool ground = XPLMGetDatai(gOnGround) != 0;
    float agl = gAglM ? XPLMGetDataf(gAglM) : 0.0f;
    if (!ground && agl > 150.0f) { if (!gWasAirborne) gEndHandled = false; gWasAirborne = true; }   // 150 m = ~500 ft
    if (!gWasAirborne || gEndHandled) { gEndSince = -1; return; }
    float gs = gGroundSpeed ? XPLMGetDataf(gGroundSpeed) : 0.0f;
    float brake = gParkBrake ? XPLMGetDataf(gParkBrake) : 1.0f;
    int eng[16] = {0}; int n = gEngRunning ? XPLMGetDatavi(gEngRunning, eng, 0, 16) : 0;
    bool anyRunning = false; for (int i = 0; i < n && i < 16; i++) if (eng[i]) anyRunning = true;
    bool parked = ground && gs < 0.5f && brake >= 0.9f && !anyRunning;
    if (!parked) { gEndSince = -1; return; }
    double t = XPClock();
    if (gEndSince < 0) { gEndSince = t; return; }
    if (t - gEndSince < 15.0) return;
    gEndHandled = true; gWasAirborne = false; gEndSince = -1;
    if (gAfterMode == kAfterAuto) { WriteRow("FLIGHT_COMPLETE", 0, "report opened"); StartReport(); }
    else { WriteRow("FLIGHT_COMPLETE", 0, "asked"); ShowAfterPrompt(); XPLMSpeakString("Troubleshooter: flight complete"); }
}

// ---------- settings backup when X-Plane starts, and this flight's Log.txt at shutdown ----------

static std::string ReadFirstLines(const std::string& path, std::string* second)
{
    FILE* f = fopen(path.c_str(), "r"); if (!f) return "";
    char a[600] = "", b[600] = "";
    if (!fgets(a, sizeof(a), f)) a[0] = 0;
    if (!fgets(b, sizeof(b), f)) b[0] = 0;
    fclose(f);
    for (char* c : {a, b}) { size_t n = strlen(c); while (n && (c[n - 1] == '\n' || c[n - 1] == '\r')) c[--n] = 0; }
    if (second) *second = b;
    return a;
}

// Graphics settings from Output\preferences\X-Plane.prf: "renopt_tex_res_04 4" -> "tex_res_04=4"
static void WriteGfxSettings(const char* when)
{
    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    FILE* f = fopen((std::string(sysPath) + "Output\\preferences\\X-Plane.prf").c_str(), "r");
    if (!f) { WriteRow("GFX_SETTINGS", 0, (std::string(when) + ": X-Plane.prf not found").c_str()); return; }
    std::string out = std::string(when) + ":";
    char line[512];
    while (fgets(line, sizeof(line), f)) {
        const char* name = nullptr;
        if (strncmp(line, "renopt_", 7) == 0) name = line + 7;
        else if (strncmp(line, "_use_vsync", 10) == 0) name = line + 1;
        if (!name) continue;
        std::string k, v; const char* c = name;
        while (*c && *c != ' ' && *c != '\t' && *c != '\r' && *c != '\n') k += *c++;
        while (*c == ' ' || *c == '\t') c++;
        while (*c && *c != '\r' && *c != '\n' && *c != '"' && *c != ',') v += *c++;
        if (!k.empty() && !v.empty() && out.size() < 900) out += " " + k + "=" + v;
    }
    fclose(f);
    WriteRow("GFX_SETTINGS", 0, out.c_str());
}

static void StartBackup()
{
    std::string tools = ToolsDir(), script = tools + "\\XP-Backup-and-Launch.ps1";
    if (GetFileAttributesA(script.c_str()) == INVALID_FILE_ATTRIBUTES) { gBackupText = "not made - XP_Tools folder not found"; return; }
    std::string cmd = "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + script + "\" -FromPlugin";
    std::vector<char> buf(cmd.begin(), cmd.end()); buf.push_back(0);
    STARTUPINFOA si = {}; si.cb = sizeof(si); PROCESS_INFORMATION pi = {};
    if (CreateProcessA(nullptr, buf.data(), nullptr, nullptr, FALSE, CREATE_NO_WINDOW | BELOW_NORMAL_PRIORITY_CLASS,
                       nullptr, tools.c_str(), &si, &pi)) {
        CloseHandle(pi.hThread); gBackupProc = pi.hProcess; gBackupStart = std::chrono::steady_clock::now();
        gBackupText = "saving...";
    } else gBackupText = "not made - PowerShell could not be started";
}

static void PollBackup()
{
    if (!gBackupProc) return;
    bool done = WaitForSingleObject(gBackupProc, 0) == WAIT_OBJECT_0;
    if (!done && std::chrono::duration<double>(std::chrono::steady_clock::now() - gBackupStart).count() < 300) return;
    if (!done) TerminateProcess(gBackupProc, 1);
    CloseHandle(gBackupProc); gBackupProc = nullptr;
    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    std::string details, folder = ReadFirstLines(std::string(sysPath) + "Config_Backups\\last_backup.txt", &details);
    if (done && !folder.empty() && !details.empty()) {
        gBackupText = details;
        WriteRow("SETTINGS_BACKUP", 0, ("Config_Backups\\" + folder + " - " + details).c_str());
    } else {
        gBackupText = done ? "could not be made (see XP_Tools\\README.txt)" : "stopped - took more than 5 minutes";
        WriteRow("SETTINGS_BACKUP", 0, ("failed: " + gBackupText).c_str());
    }
}

static void SaveFlightLog()   // copy Log.txt for this flight (X-Plane replaces it at its next start)
{
    std::string tools = ToolsDir();
    if (GetFileAttributesA(tools.c_str()) == INVALID_FILE_ATTRIBUTES || gLogName.empty()) return;
    std::string base = gLogName; size_t dot = base.rfind('.'); if (dot != std::string::npos) base.resize(dot);
    if (base.rfind("session_", 0) == 0) base = base.substr(8);
    std::string dir = tools + "\\Reports"; CreateDirectoryA(dir.c_str(), nullptr);
    dir += "\\Logs"; CreateDirectoryA(dir.c_str(), nullptr);
    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    std::string src = std::string(sysPath) + "Log.txt", dst = dir + "\\Log_" + base + ".txt";
    // X-Plane still has Log.txt open for writing, so open it with full sharing and copy by hand
    HANDLE in = CreateFileA(src.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (in == INVALID_HANDLE_VALUE) return;
    HANDLE out = CreateFileA(dst.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (out != INVALID_HANDLE_VALUE) {
        static char buf[65536]; DWORD got = 0, put = 0;
        while (ReadFile(in, buf, sizeof(buf), &got, nullptr) && got > 0) WriteFile(out, buf, got, &put, nullptr);
        CloseHandle(out);
    }
    CloseHandle(in);
}

static void UpdateBackupTick()
{
    if (gMenu && gItemBackup >= 0) XPLMCheckMenuItem(gMenu, gItemBackup, gBackupOn ? xplm_Menu_Checked : xplm_Menu_Unchecked);
}

static void UpdateAfterTicks()
{
    if (!gAfterMenu) return;
    for (int i = 0; i < 3; i++)
        if (gItemAfter[i] >= 0) XPLMCheckMenuItem(gAfterMenu, gItemAfter[i], gAfterMode == i ? xplm_Menu_Checked : xplm_Menu_Unchecked);
}

static void MenuHandler(void*, void* item)
{
    switch ((int)(intptr_t)item) {
        case kItemAfterAsk:  gAfterMode = kAfterAsk;  SaveAfterMode(); UpdateAfterTicks(); break;
        case kItemAfterAuto: gAfterMode = kAfterAuto; SaveAfterMode(); UpdateAfterTicks(); break;
        case kItemAfterOff:  gAfterMode = kAfterOff;  SaveAfterMode(); UpdateAfterTicks(); break;
        case kItemStatus:    ShowStatus(); break;
        case kItemDetective: SetDetective(!gDetectiveOn); break;
        case kItemFolder:    OpenToolsFolder(); break;
        case kItemBackup:
            gBackupOn = !gBackupOn; IniSetFlag("Backup", gBackupOn); UpdateBackupTick();
            if (!gBackupOn) gBackupText = "off (switched off in the menu)";
            else if (!gBackupProc) gBackupText = "on - next backup when X-Plane next starts";
            break;
    }
}

static void BuildTroubleshooterMenu()
{
    gMarkCmd = XPLMCreateCommand("XPLoadMonitor/mark_moment", "X-Plane Troubleshooter: mark this moment in the flight recording");
    if (gMarkCmd) XPLMRegisterCommandHandler(gMarkCmd, MarkCommand, 1, nullptr);
    gReportCmd = XPLMCreateCommand("XPLoadMonitor/flight_report", "X-Plane Troubleshooter: show the flight report so far");
    if (gReportCmd) XPLMRegisterCommandHandler(gReportCmd, ReportCommand, 1, nullptr);
    gInstallCmd = XPLMCreateCommand("XPLoadMonitor/install_check", "X-Plane Troubleshooter: run the Install Check (looks for add-on problems)");
    if (gInstallCmd) XPLMRegisterCommandHandler(gInstallCmd, InstallCommand, 1, nullptr);
    XPLMMenuID plugins = XPLMFindPluginsMenu();
    gMenuItem = XPLMAppendMenuItem(plugins, "X-Plane Troubleshooter", nullptr, 0);
    gMenu = XPLMCreateMenu("X-Plane Troubleshooter", plugins, gMenuItem, MenuHandler, nullptr);
    if (!gMenu) return;
    if (gMarkCmd) XPLMAppendMenuItemWithCommand(gMenu, "Mark this moment  (press twice quickly = flight report)", gMarkCmd);
    if (gReportCmd) XPLMAppendMenuItemWithCommand(gMenu, "Show flight report (up to now)", gReportCmd);
    if (gInstallCmd) XPLMAppendMenuItemWithCommand(gMenu, "Run Install Check (looks for add-on problems - changes nothing)", gInstallCmd);
    XPLMAppendMenuItem(gMenu, "Status...", (void*)(intptr_t)kItemStatus, 0);
    XPLMAppendMenuSeparator(gMenu);
    gItemDetective = XPLMAppendMenuItem(gMenu, "Stall detective (looks at what X-Plane is doing during a freeze)", (void*)(intptr_t)kItemDetective, 0);
    gItemBackup = XPLMAppendMenuItem(gMenu, "Back up settings when X-Plane starts", (void*)(intptr_t)kItemBackup, 0);
    gAfterParent = XPLMAppendMenuItem(gMenu, "After each flight", nullptr, 0);
    gAfterMenu = XPLMCreateMenu("After each flight", gMenu, gAfterParent, MenuHandler, nullptr);
    if (gAfterMenu) {
        gItemAfter[kAfterAsk]  = XPLMAppendMenuItem(gAfterMenu, "Ask me if I want the report", (void*)(intptr_t)kItemAfterAsk, 0);
        gItemAfter[kAfterAuto] = XPLMAppendMenuItem(gAfterMenu, "Show the report automatically", (void*)(intptr_t)kItemAfterAuto, 0);
        gItemAfter[kAfterOff]  = XPLMAppendMenuItem(gAfterMenu, "Do nothing", (void*)(intptr_t)kItemAfterOff, 0);
    }
    XPLMAppendMenuItem(gMenu, "Open Troubleshooter folder", (void*)(intptr_t)kItemFolder, 0);
    LoadAfterMode();
    UpdateDetectiveTick(); UpdateBackupTick(); UpdateAfterTicks();
}

static void RemoveTroubleshooterMenu()
{
    if (gStatusWin) { XPLMDestroyWindow(gStatusWin); gStatusWin = nullptr; }
    if (gRepWin) { XPLMDestroyWindow(gRepWin); gRepWin = nullptr; }
    if (gAfterWin) { XPLMDestroyWindow(gAfterWin); gAfterWin = nullptr; }
    if (gAfterMenu) { XPLMDestroyMenu(gAfterMenu); gAfterMenu = nullptr; }
    for (int i = 0; i < 3; i++) gItemAfter[i] = -1;
    gAfterParent = -1;
    if (gReportCmd) XPLMUnregisterCommandHandler(gReportCmd, ReportCommand, 1, nullptr);
    if (gInstallCmd) XPLMUnregisterCommandHandler(gInstallCmd, InstallCommand, 1, nullptr);
    if (gRepProc) { CloseHandle(gRepProc); gRepProc = nullptr; }   // a running report just finishes on its own
    if (gMarkCmd) XPLMUnregisterCommandHandler(gMarkCmd, MarkCommand, 1, nullptr);
    if (gMenu) { XPLMDestroyMenu(gMenu); gMenu = nullptr; }
    if (gMenuItem >= 0) { XPLMRemoveMenuItem(XPLMFindPluginsMenu(), gMenuItem); gMenuItem = -1; }
    gItemDetective = -1; gItemBackup = -1;
    if (gBackupProc) { CloseHandle(gBackupProc); gBackupProc = nullptr; }   // it finishes on its own
}

// ---------- per-frame callback ----------
static float FrameCallback(float, float, int, void*)
{
    StallDetective::FrameDone();
    auto now = std::chrono::steady_clock::now();
    gSimRunning = true;
    if (gHaveLastFrame) {
        double ms = std::chrono::duration<double, std::milli>(now - gLastFrame).count();
        if (ms >= kSlowFrameMs) WriteRow("SLOW_FRAME", ms, "");
        gBeatSumMs += ms; gBeatFrames++;
        if (ms > gBeatMaxMs) gBeatMaxMs = ms;
        if (gGpuTime) { float g = XPLMGetDataf(gGpuTime); if (g > 0 && g < 5) { gBeatGpuSum += g * 1000.0; gBeatGpuN++; } }

        double t = gElapsed ? XPLMGetDataf(gElapsed) : 0;
        if (t - gBeatStart >= kHeartbeatSecs && gBeatFrames > 0) {
            char d[160];
            int n = snprintf(d, sizeof(d), "frames=%d max_ms=%.1f", gBeatFrames, gBeatMaxMs);
            if (gSunPitch && n > 0 && n < (int)sizeof(d)) n += snprintf(d + n, sizeof(d) - n, " sun_deg=%.1f", XPLMGetDataf(gSunPitch));
            if (gBeatGpuN && n > 0 && n < (int)sizeof(d)) snprintf(d + n, sizeof(d) - n, " gpu_ms=%.1f", gBeatGpuSum / gBeatGpuN);
            WriteRow("HEARTBEAT", gBeatSumMs / gBeatFrames, d);
            WritePressureRow();
            WriteMemoryRow();
            gBeatStart = t; gBeatSumMs = 0; gBeatMaxMs = 0; gBeatFrames = 0; gBeatGpuSum = 0; gBeatGpuN = 0;
        }
    }
    gLastFrame = now; gHaveLastFrame = true;
    CheckAirports();
    CheckCabinAlerts();
    PollReport();
    PollBackup();
    CheckFlightEnd();
    return -1.0f;   // call again next frame
}

// ---------- required plugin entry points ----------
PLUGIN_API int XPluginStart(char* outName, char* outSig, char* outDesc)
{
    strcpy(outName, kPluginName);
    strcpy(outSig,  kPluginSig);
    strcpy(outDesc, kPluginDesc);
    XPLMEnableFeature("XPLM_USE_NATIVE_PATHS", 1);
    InitClock();

    gElapsed = XPLMFindDataRef("sim/time/total_running_time_sec");
    gLat     = XPLMFindDataRef("sim/flightmodel/position/latitude");
    gLon     = XPLMFindDataRef("sim/flightmodel/position/longitude");
    gAltFt   = XPLMFindDataRef("sim/cockpit2/gauges/indicators/altitude_ft_pilot");
    gSunPitch = XPLMFindDataRef("sim/graphics/scenery/sun_pitch_degrees");
    gGpuTime  = XPLMFindDataRef("sim/time/gpu_time_per_frame_sec_approx");
    gOnGround    = XPLMFindDataRef("sim/flightmodel/failures/onground_any");      // end of flight (1.0 beta 2)
    gGroundSpeed = XPLMFindDataRef("sim/flightmodel/position/groundspeed");       // m/s
    gParkBrake   = XPLMFindDataRef("sim/cockpit2/controls/parking_brake_ratio");  // 0..1
    gEngRunning  = XPLMFindDataRef("sim/flightmodel/engine/ENGN_running");        // int[16]
    gAglM        = XPLMFindDataRef("sim/flightmodel/position/y_agl");             // m above the ground

    gCabAlt    = XPLMFindDataRef("sim/cockpit2/pressurization/indicators/cabin_altitude_ft");
    gCabVvi    = XPLMFindDataRef("sim/cockpit2/pressurization/indicators/cabin_vvi_fpm");
    gDiffPsi   = XPLMFindDataRef("sim/cockpit2/pressurization/indicators/pressure_diffential_psi");  // (sic) X-Plane's spelling
    gCabTarget = XPLMFindDataRef("sim/cockpit2/pressurization/actuators/cabin_altitude_ft");
    gOutflow   = XPLMFindDataRef("sim/cockpit2/pressurization/indicators/outflow_valve");
    gBleedL    = XPLMFindDataRef("sim/cockpit2/bleedair/indicators/bleed_available_left");
    gBleedR    = XPLMFindDataRef("sim/cockpit2/bleedair/indicators/bleed_available_right");
    gPackL     = XPLMFindDataRef("sim/cockpit2/bleedair/actuators/pack_left");
    gPackR     = XPLMFindDataRef("sim/cockpit2/bleedair/actuators/pack_right");
    gO2Psi     = XPLMFindDataRef("sim/cockpit2/oxygen/indicators/o2_bottle_pressure_psi");
    gAnnCab    = XPLMFindDataRef("sim/cockpit2/annunciators/cabin_altitude_12500");
    gAnnPaxO2  = XPLMFindDataRef("sim/cockpit2/annunciators/passenger_oxy_on");
    gBleedC    = XPLMFindDataRef("sim/cockpit2/bleedair/indicators/bleed_available_center");
    gPackC     = XPLMFindDataRef("sim/cockpit2/bleedair/actuators/pack_center");
    gApuRun    = XPLMFindDataRef("sim/cockpit2/electrical/APU_running");
    gApuN1     = XPLMFindDataRef("sim/cockpit2/electrical/APU_N1_percent");
    gApuBleed  = XPLMFindDataRef("sim/cockpit2/bleedair/actuators/apu_bleed");
    gN1        = XPLMFindDataRef("sim/cockpit2/engine/indicators/N1_percent");
    gN2        = XPLMFindDataRef("sim/cockpit2/engine/indicators/N2_percent");

    char sysPath[1024]; XPLMGetSystemPath(sysPath);
    const char* sep = XPLMGetDirectorySeparator();
    gAptDatPath = std::string(sysPath) + "Global Scenery" + sep + "Global Airports" + sep +
                  "Earth nav data" + sep + "apt.dat";
    BuildTroubleshooterMenu();
    return 1;
}

PLUGIN_API int XPluginEnable(void)
{
    OpenLog();
    WriteRow("PLUGIN_ENABLED", 0, (std::string("XPLoadMonitor ") + kVersion).c_str());
    WriteGfxSettings("start");
    InitGpuQuery();
    WriteMemoryRow();
    gEnableClock = XPClock(); gMarkCount = 0; gCancelCount = 0; gStallCount = 0; gDetectiveOn = false; gPressArmed = false;
    if (!StallDetectiveEnabled())                                        WriteRow("STALL_DETECTIVE", 0, "off (XPLoadMonitor.ini)");
    else if ((gDetectiveOn = StallDetective::Start(WriteRowFromThread))) WriteRow("STALL_DETECTIVE", 0, "on");
    else                                                                 WriteRow("STALL_DETECTIVE", 0, "could not start");
    UpdateDetectiveTick();
    gBackupOn = IniFlag("Backup", true); UpdateBackupTick();
    if (gBackupOn) StartBackup(); else gBackupText = "off (switched off in the menu)";

    // Read apt.dat on a background thread so X-Plane never stutters while we load it.
    if (!gIndexReady && !gLoader.joinable()) {
        gLoader = std::thread([]() {
            if (gIndex.Load(gAptDatPath)) gIndexReady = true; else gIndexFailed = true;
        });
    }
    XPLMCreateFlightLoop_t p = { sizeof(XPLMCreateFlightLoop_t), xplm_FlightLoop_Phase_BeforeFlightModel, FrameCallback, nullptr };
    gLoop = XPLMCreateFlightLoop(&p);
    XPLMScheduleFlightLoop(gLoop, -1.0f, 1);
    gHaveLastFrame = false;
    gBeatStart = gElapsed ? XPLMGetDataf(gElapsed) : 0;
    return 1;
}

PLUGIN_API void XPluginDisable(void)
{
    StallDetective::Stop();   // before anything else, so it can't sample while we shut down
    gDetectiveOn = false; UpdateDetectiveTick();
    SaveFlightLog();
    if (gStatusWin) XPLMSetWindowIsVisible(gStatusWin, 0);
    if (gRepWin) XPLMSetWindowIsVisible(gRepWin, 0);
    if (gAfterWin) XPLMSetWindowIsVisible(gAfterWin, 0);
    ResetFlightEnd();
    if (gLoop) { XPLMDestroyFlightLoop(gLoop); gLoop = nullptr; }
    gSimRunning = false;
    if (gLoader.joinable()) gLoader.join();
    gLastAnnCab = gLastAnnPaxO2 = gLastCabHigh = -1;
    gIndexAnnounced = false;
    WriteGfxSettings("end");
    WriteRow("PLUGIN_DISABLED", 0, "");
    if (gGpu) { gGpu->Release(); gGpu = nullptr; }
    if (gLog) { fclose(gLog); gLog = nullptr; }
}

PLUGIN_API void XPluginStop(void) { RemoveTroubleshooterMenu(); }

PLUGIN_API void XPluginReceiveMessage(XPLMPluginID, int msg, void* param)
{
    const char* name = nullptr;
    switch (msg) {
        case XPLM_MSG_PLANE_CRASHED:  name = "MSG_PLANE_CRASHED";  break;
        case XPLM_MSG_PLANE_LOADED:   name = "MSG_PLANE_LOADED";   break;
        case XPLM_MSG_AIRPORT_LOADED: name = "MSG_AIRPORT_LOADED"; break;
        case XPLM_MSG_SCENERY_LOADED: name = "MSG_SCENERY_LOADED"; break;
        case XPLM_MSG_PLANE_UNLOADED: name = "MSG_PLANE_UNLOADED"; break;
        case XPLM_MSG_LIVERY_LOADED:  name = "MSG_LIVERY_LOADED";  break;
        default: return;   // ignore others for now
    }
    char d[48]; snprintf(d, sizeof(d), "param=%lld", (long long)(intptr_t)param);
    WriteRow(name, 0, d);

    // A new aircraft or a new flight starts the after-flight watch again.
    if (msg == XPLM_MSG_PLANE_LOADED && (intptr_t)param == 0) ResetFlightEnd();
    // New flight / reposition: X-Plane reloads airports around the new spot, so start fresh.
    if (msg == XPLM_MSG_AIRPORT_LOADED && gIndexAnnounced) {
        std::fill(gState.begin(), gState.end(), 0);
        gRecentLoads.clear();
        gNextCheck = 0;
    }
}
