<#
  XP-Flight-Report.ps1
  --------------------
  After-flight report: reads the newest XPLoadMonitor session log and X-Plane's Log.txt and
  explains, in plain English, how the flight went and what caused any pauses or stutters.

  REPORT ONLY: it never changes anything.

  Writes:  <X-Plane>\XP_Tools\Reports\Flight_Report_<session>.txt   (and opens it in Notepad)

  Options:  -Csv <session csv>  -Log <Log.txt>  (defaults: newest session, and the Log.txt
            that belongs to it - X-Plane's own, or a saved copy)
            -Pick   list the last 6 flights and let you choose one

  X-Plane overwrites Log.txt every time it starts, so the report keeps a copy of the
  matching Log.txt in Reports\Logs (newest 20). The launcher also saves one per start in
  Config_Backups. Either copy lets you report on an older flight later.
#>

param(
    [string]$XPRoot = '',
    [string]$Csv = '',
    [string]$Log = '',
    [string]$OutDir = '',
    [switch]$NoOpen,
    [switch]$Pick,
    [switch]$Live,          # made from inside X-Plane while it's still running (Mark pressed twice)
    [string]$OutFile = ''   # where to write the report (default: Reports\Flight_Report_<session>.txt)
)
$ErrorActionPreference = 'Stop'
$Inv = [Globalization.CultureInfo]::InvariantCulture

# ---------- locate files ----------
if (-not $XPRoot) {
    $here = $PSScriptRoot
    if ($here -and (Test-Path -LiteralPath (Join-Path (Split-Path $here -Parent) 'X-Plane.exe'))) { $XPRoot = Split-Path $here -Parent }
    else {
        Write-Host ""
        Write-Host "Can't find X-Plane." -ForegroundColor Red
        Write-Host "Put the XP_Tools folder inside your X-Plane 12 folder (the folder that has X-Plane.exe in it), then try again."
        Write-Host "This XP_Tools folder is in: $(Split-Path $here -Parent)"
        exit 1
    }
}
$InvC = [Globalization.CultureInfo]::InvariantCulture
function SessionTime([string]$name) {   # session_2026-11-24_174832.csv -> DateTime
    if ($name -match 'session_(\d{4})-(\d{2})-(\d{2})_(\d{2})(\d{2})(\d{2})') {
        return New-Object DateTime ([int]$Matches[1]), ([int]$Matches[2]), ([int]$Matches[3]), ([int]$Matches[4]), ([int]$Matches[5]), ([int]$Matches[6]) }
    return $null
}
function LogStart([string]$path) {      # "X-Plane Started on Tue Nov 24 17:48:25 2026" -> DateTime
    foreach ($ln in @(Get-Content -LiteralPath $path -TotalCount 5 -ErrorAction SilentlyContinue)) {
        if ($ln -match 'X-Plane Started on \w+ (\w+) +(\d+) (\d+):(\d+):(\d+) (\d+)') {
            try { return [DateTime]::ParseExact(("{0} {1} {2} {3}:{4}:{5}" -f $Matches[6], $Matches[1], $Matches[2], $Matches[3], $Matches[4], $Matches[5]), 'yyyy MMM d H:m:s', $InvC) } catch { return $null } } }
    return $null
}
if (-not $OutDir) { $OutDir = Join-Path $XPRoot (Join-Path 'XP_Tools' 'Reports') }
$LogStore = Join-Path $OutDir 'Logs'
function FindLog([DateTime]$when) {     # the Log.txt that belongs to a flight: X-Plane's own, or a saved copy
    if (-not $when) { return $null }
    $cands = @(Join-Path $XPRoot 'Log.txt')
    $cands += @(Get-ChildItem -LiteralPath $LogStore -Filter 'Log_*.txt' -ErrorAction SilentlyContinue | ForEach-Object FullName)
    $cands += @(Get-ChildItem -LiteralPath (Join-Path $XPRoot 'Config_Backups') -Directory -ErrorAction SilentlyContinue |
                ForEach-Object { Join-Path $_.FullName 'previous_session_Log.txt' } | Where-Object { Test-Path -LiteralPath $_ })
    foreach ($cf in $cands) {
        if (-not (Test-Path -LiteralPath $cf)) { continue }
        $st = LogStart $cf
        if ($st -and [Math]::Abs(($st - $when).TotalMinutes) -lt 5) { return $cf }
    }
    return $null
}
if (-not $Csv) {
    $dir = Join-Path $XPRoot (Join-Path 'Output' 'XPLoadMonitor')
    $c = @(Get-ChildItem -LiteralPath $dir -Filter 'session_*.csv' -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    if ($c.Count -eq 0) { Write-Host "No flight log found in $dir. Is the XPLoadMonitor plugin installed, and have you flown since?" -ForegroundColor Red; exit 1 }
    $Csv = $c[0].FullName
    if ($Pick) {
        $list = @($c | Select-Object -First 6)
        Write-Host ""
        Write-Host "Your last flights:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $list.Count; $i++) {
            $st = SessionTime $list[$i].Name
            $mins = 0; $tail = @(Get-Content -LiteralPath $list[$i].FullName -Tail 1 -ErrorAction SilentlyContinue)
            if ($tail.Count -and $tail[0] -match '^(\d+):(\d+):') { $mins = [int]$Matches[1] * 60 + [int]$Matches[2] }
            $hasLog = if (FindLog $st) { '' } else { '   (no Log.txt saved - shorter report)' }
            Write-Host ("  {0}. {1}   {2} min{3}" -f ($i + 1), $(if ($st) { $st.ToString('ddd MMM d  HH:mm', $InvC) } else { $list[$i].Name }), $mins, $hasLog)
        }
        Write-Host ""
        $ans = Read-Host "Type a number and press Enter (just Enter = 1, your last flight)"
        $k = 0
        if ($ans -and [int]::TryParse($ans.Trim(), [ref]$k) -and $k -ge 1 -and $k -le $list.Count) { $Csv = $list[$k - 1].FullName }
        elseif ($ans.Trim()) { Write-Host "Not a number from the list - using your last flight." -ForegroundColor Yellow }
    }
}
if (-not $Log) { $found = FindLog (SessionTime ([IO.Path]::GetFileName($Csv))); $Log = if ($found) { $found } else { Join-Path $XPRoot 'Log.txt' } }
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

function Num([string]$s) { $v = 0.0; if ([double]::TryParse($s, [Globalization.NumberStyles]::Float, $Inv, [ref]$v)) { return $v }; return 0.0 }
function Secs([string]$clock) {   # "1:03:24.345" -> seconds
    $p = $clock.Split(':'); if ($p.Count -ne 3) { return 0.0 }
    return [int]$p[0] * 3600 + [int]$p[1] * 60 + (Num $p[2])
}
function KV([string]$detail) {      # "a=1 b=x" -> hashtable
    $h = @{}
    foreach ($tok in ($detail -split '\s+')) { $i = $tok.IndexOf('='); if ($i -gt 0) { $h[$tok.Substring(0, $i)] = $tok.Substring($i + 1) } }
    return $h
}

# ---------- read the plugin log ----------
$rows = @(Import-Csv -LiteralPath $Csv)
foreach ($r in $rows) { $r | Add-Member -NotePropertyName t -NotePropertyValue (Secs $r.xp_clock) }
$hb     = @($rows | Where-Object { $_.event -eq 'HEARTBEAT' })
$mem    = @($rows | Where-Object { $_.event -eq 'MEMORY' -and $_.t -gt 0 })
$slow   = @($rows | Where-Object { $_.event -eq 'SLOW_FRAME' })
$stalls = @($rows | Where-Object { $_.event -eq 'STALL' })
$ongoing= @($rows | Where-Object { $_.event -eq 'STALL_ONGOING' })
$gpuRow = @($rows | Where-Object { $_.event -eq 'GPU_INFO' } | Select-Object -First 1)
$pluginVer = (@($rows | Where-Object { $_.event -eq 'PLUGIN_ENABLED' } | Select-Object -First 1) | ForEach-Object detail)
$detective = (@($rows | Where-Object { $_.event -eq 'STALL_DETECTIVE' } | Select-Object -First 1) | ForEach-Object detail)
$endRow = @($rows | Where-Object { $_.event -eq 'PLUGIN_DISABLED' } | Select-Object -Last 1)
$cancelled = @($rows | Where-Object { $_.event -eq 'MARK_CANCEL' } | ForEach-Object { $_.detail })   # 2nd press of a double press
$marks = @($rows | Where-Object { $_.event -eq 'MARK' -and $cancelled -notcontains $_.detail } | Sort-Object t)   # Plugins > X-Plane Troubleshooter > Mark this moment
$detToggles = @($rows | Where-Object { $_.event -eq 'STALL_DETECTIVE' -and $_.detail -like '*(menu)*' } | Sort-Object t)
$crashes = @($rows | Where-Object { $_.event -eq 'MSG_PLANE_CRASHED' } | Sort-Object t)
# still flying? (X-Plane open and this recording not finished yet)
$stillRunning = [bool]$Live -or ((-not $endRow.Count) -and [bool](Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' }))
if ($stillRunning) {
    Write-Host ""
    Write-Host "X-Plane is still running, so this flight is still being recorded." -ForegroundColor Yellow
    Write-Host "This report only covers it up to now. Quit X-Plane and run the report again for the whole flight." -ForegroundColor Yellow
}
$lastT = ($rows | Measure-Object t -Maximum).Maximum
if ($hb.Count -lt 3) {
    $short = "This flight has only just started - less than a minute of flying has been recorded (X-Plane records nothing while it loads or while menus are open). Fly a little longer, then ask for the report again."
    Write-Host $short -ForegroundColor Yellow
    if ($OutFile) { @('NOT ENOUGH FLYING YET', '=====================', '', $short) | Set-Content -LiteralPath $OutFile -Encoding ASCII }
    exit 0
}

# ---------- read Log.txt (only if it belongs to this session) ----------
$LogLines = @(); $logOk = $false
$sessionStart = $null
if ($Csv -match 'session_(\d{4})-(\d{2})-(\d{2})_(\d{2})(\d{2})(\d{2})') {
    $sessionStart = New-Object DateTime ([int]$Matches[1]), ([int]$Matches[2]), ([int]$Matches[3]), ([int]$Matches[4]), ([int]$Matches[5]), ([int]$Matches[6])
}
if (Test-Path -LiteralPath $Log) {
    $ls = LogStart $Log
    if ($ls -and $sessionStart -and [Math]::Abs(($ls - $sessionStart).TotalMinutes) -lt 5) {
        $logOk = $true
        $LogLines = @(Get-Content -LiteralPath $Log -ErrorAction SilentlyContinue)
        # keep our own copy (X-Plane overwrites Log.txt at its next start); newest 20 copies kept
        $keep = Join-Path $LogStore ("Log_{0}.txt" -f $sessionStart.ToString('yyyy-MM-dd_HHmmss'))
        try {
            # never from a report made while X-Plane runs (Log.txt is only half written); replace a shorter copy
            $haveLen = if (Test-Path -LiteralPath $keep) { (Get-Item -LiteralPath $keep).Length } else { -1 }
            if (-not $Live -and $haveLen -lt (Get-Item -LiteralPath $Log).Length) {
                if (-not (Test-Path -LiteralPath $LogStore)) { New-Item -ItemType Directory -Path $LogStore -Force | Out-Null }
                Copy-Item -LiteralPath $Log -Destination $keep
                @(Get-ChildItem -LiteralPath $LogStore -Filter 'Log_*.txt' | Sort-Object Name -Descending | Select-Object -Skip 20) | ForEach-Object { Remove-Item -LiteralPath $_.FullName }
            }
        } catch { }
    }
}
# Log.txt timestamps run a few seconds behind the plugin's clock; line them up on the quit.
$offset = 8.0
$logQuit = @($LogLines | Where-Object { $_ -match '^(\d+:\d+:\d+\.\d+) I/SIM: User confirmed they want to quit' } | Select-Object -Last 1)
if ($logOk -and $logQuit.Count -gt 0 -and $endRow.Count -gt 0) {
    [void]($logQuit[0] -match '^(\d+:\d+:\d+\.\d+)'); $o = $endRow[0].t - (Secs $Matches[1]); if ($o -gt 0 -and $o -lt 30) { $offset = $o }
} else {
    # no quit yet (X-Plane still running): Log.txt's clock starts about 1 s after the recorder does
    $enRow = @($rows | Where-Object { $_.event -eq 'PLUGIN_ENABLED' } | Select-Object -First 1)
    if ($enRow.Count -and $enRow[0].t -gt 0 -and $enRow[0].t -lt 30) { $offset = $enRow[0].t + 1.2 }
}
function LogT([string]$line) { if ($line -match '^(\d+:\d+:\d+\.\d+) ') { return (Secs $Matches[1]) + $offset }; return $null }

# ---------- helpers for wording ----------
function Clock([double]$t) {
    $m = [int][Math]::Floor($t / 60)
    $when = if ($m -lt 60) { "$m min in" } else { "{0}h{1:00} in" -f [int][Math]::Floor($m / 60), ($m % 60) }
    if ($sessionStart) { return ("{0} ({1})" -f $sessionStart.AddSeconds($t).ToString('HH:mm'), $when) }
    return $when
}
function AltText($r) { $a = Num $r.alt_ft; if ($a -le 0) { return 'on the ground' }; return ("at {0:N0} ft" -f $a) }
function PosText([double]$t) {   # position text at time t
    $near = $hb | Sort-Object { [Math]::Abs($_.t - $t) } | Select-Object -First 1
    if (-not $near) { return '' }
    return ("{0}, near {1:N2}{2} {3:N2}{4}" -f (AltText $near), [Math]::Abs((Num $near.lat)), $(if ((Num $near.lat) -ge 0) { 'N' } else { 'S' }), [Math]::Abs((Num $near.lon)), $(if ((Num $near.lon) -ge 0) { 'E' } else { 'W' }))
}
$Drivers = 'nvoglv64|nvwgf2umx|nvgpucomp|amdvlk64|amdxx64|atio6axx|igvk64|igxelpicd64|vulkan-1'

# ---------- aircraft, versions, plugins (Log.txt) ----------
$xpVer = ''; $gpu = ''; $driver = ''; $layers = @(); $aircraft = ''; $plugins = @(); $screenRes = ''
if ($logOk) {
    if ($LogLines[0] -match 'X-Plane (\d+\.\d+\.\d+[^ ]*)') { $xpVer = $Matches[1] }
    foreach ($l in $LogLines) {
        if (-not $gpu -and $l -match '^Vulkan Device\s*:\s*(.+?)\s*(\(|$)') { $gpu = $Matches[1] }
        elseif (-not $driver -and $l -match '^Vulkan Driver\s*:\s*(\S+)') { $driver = $Matches[1] }
        elseif ($layers.Count -eq 0 -and $l -match 'Vulkan Layers:\s*(.+)$') { $layers = @(($Matches[1] -split ',') | ForEach-Object { ($_ -replace '\(\d+\)', '').Trim() } | Where-Object { $_ }) }
        elseif (-not $screenRes -and $l -match 'Created swapchain .*size \{ (\d+)x(\d+)') { $screenRes = $Matches[1] + ' x ' + $Matches[2] }
        elseif ($l -match 'Starting new flight in (Aircraft/.+?\.acf)') { $aircraft = $Matches[1] }
        elseif ($l -match 'I/ACF: Loading airplane number 0 with (Aircraft/.+?\.acf)') { $aircraft = $Matches[1] }   # situation / saved flight; number 0 = your aircraft
        elseif ($l -match '^Loaded: .+?[\\/]Resources[\\/]plugins[\\/]([^\\/]+?)(?:[\\/]| \()') { $plugins += $Matches[1] }
    }
}
if (-not $gpu -and $gpuRow.Count) { $k = KV ($gpuRow[0].detail -replace 'gpu=', 'gpu='); $gpu = ($gpuRow[0].detail -replace '^gpu=', '' -replace ' dedicated_vram_mb=.*$', '') }
$acFormat = ''
if ($aircraft) {
    $acPath = Join-Path $XPRoot ($aircraft -replace '/', '\')
    if (Test-Path -LiteralPath $acPath) {
        $second = @(Get-Content -LiteralPath $acPath -TotalCount 3)
        if ($second.Count -ge 2 -and $second[1] -match '^\s*(\d{3,4})\s+Version') { $v = [int]$Matches[1]; $acFormat = if ($v -ge 1200) { 'X-Plane 12 format' } else { 'X-Plane 11 format (older)' } }
    } else { $acFormat = 'file no longer at that location' }
}
$oddLayers = @($layers | Where-Object { $_ -notmatch '^VK_LAYER_(NV|NVIDIA|AMD|KHRONOS|LUNARG|VALVE|INTEL|MESA)_' })

# ---------- menu screens and windows (Log.txt) ----------
# X-Plane stops running plugins while a full-screen menu (Settings, Flight Configuration, quit dialog)
# is up, so the plugin sees "no frames" even though nothing is wrong.
# real-world weather downloads ("I/WXR: Will fetch '.../manifest/.../2026-06-30T16:23:45Z'" then "Parsing weather manifest")
$wx = New-Object System.Collections.Generic.List[object]
$wxFor = $null    # the date/time X-Plane fetched weather for (the simulator's date, not necessarily today)
if ($logOk) {
    foreach ($wl in $LogLines) {
        if ($wl -match 'I/WXR: Will fetch .+/(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):\d{2}Z') {
            if (-not $wxFor) { $wxFor = New-Object DateTime ([int]$Matches[1]), ([int]$Matches[2]), ([int]$Matches[3]), ([int]$Matches[4]), ([int]$Matches[5]), 0 }
        } elseif ($wl -match '^(\d+:\d+:\d+\.\d+) I/WXR: Parsing weather manifest') {
            $wt = (Secs $Matches[1]) + $offset
            if ($wt -gt 60) { $wx.Add($wt) }   # the first ones belong to loading the flight
        }
    }
}
function WeatherAt([double]$s, [double]$e) { foreach ($w in $wx) { if ($w -ge $s - 10 -and $w -le $e + 2) { return $true } }; return $false }

$menus = New-Object System.Collections.Generic.List[object]
if ($logOk) {
    $open = $null; $lastWin = ''
    foreach ($l in $LogLines) {
        if ($l -match 'I/WIN: Opened window (.+)$') { $w = $Matches[1].Trim(); if ($w -notmatch '^(menu bar|Primary V11 UI)$') { $lastWin = $w; $tt = LogT $l; $menus.Add([pscustomobject]@{ s = $tt; e = $tt + 60; name = $w }) } }
        elseif ($l -match 'User is entering the holodeck') { $open = LogT $l }
        elseif ($l -match 'User is leaving the holodeck' -and $open -ne $null) {
            $e = LogT $l; $nm = if ($lastWin) { $lastWin } else { 'a menu screen' }
            $menus.Add([pscustomobject]@{ s = $open; e = $e; name = $nm }); $open = $null; $lastWin = ''
        }
    }
}
function MenuAt([double]$s, [double]$e) {
    $m = @($menus | Where-Object { $_.s -le $e + 3 -and $_.e -ge $s - 3 } | Sort-Object { $_.e - $_.s } | Select-Object -First 1)
    if ($m.Count) { return $m[0].name }; return $null
}

# ---------- scenery loading (Log.txt DSF loads) ----------
$dsf = New-Object System.Collections.Generic.List[object]
if ($logOk) {
    foreach ($l in $LogLines) {
        if ($l -match '^(\d+:\d+:\d+\.\d+) I/SCN: DSF load time: (\d+) for file (.+?\.dsf)') {
            $tt = (Secs $Matches[1]) + $offset; $ms = [double]$Matches[2] / 1000.0; $f = $Matches[3]   # (capture before the next -match overwrites $Matches)
            $pack = if ($f -match '^Custom Scenery/([^/]+)/') { $Matches[1] } elseif ($f -match '^Global Scenery/([^/]+)/') { "X-Plane's own " + $Matches[1] } else { $f }
            $dsf.Add([pscustomobject]@{ t = $tt; ms = $ms; pack = $pack; tile = [IO.Path]::GetFileNameWithoutExtension($f) })
        }
    }
}
function SceneryAt([double]$s, [double]$e) {
    return @($dsf | Where-Object { $_.t -ge $s - 25 -and $_.t -le $e + 15 -and $_.ms -ge 300 } | Sort-Object ms -Descending)
}

# ---------- flight phases ----------
$hb2 = @($hb | Select-Object -Skip 1)
$startAlt = Num $hb2[0].alt_ft; $endAlt = Num $hb2[-1].alt_ft
$peakI = 0; for ($i = 0; $i -lt $hb2.Count; $i++) { if ((Num $hb2[$i].alt_ft) -gt (Num $hb2[$peakI].alt_ft)) { $peakI = $i } }
$top = Num $hb2[$peakI].alt_ft
$landed = $endAlt -lt $startAlt + 1000
$phases = [ordered]@{ 'Taxi out' = @(); 'Climb' = @(); 'Cruise' = @(); 'Descent' = @(); 'Approach' = @(); 'Taxi in' = @() }
for ($i = 0; $i -lt $hb2.Count; $i++) {
    $a = Num $hb2[$i].alt_ft
    if ($i -le $peakI -and $a -lt $startAlt + 300) { $ph = 'Taxi out' }
    elseif ($i -gt $peakI -and $landed -and $a -lt $endAlt + 300) { $ph = 'Taxi in' }
    elseif ($a -ge $top - 500) { $ph = 'Cruise' }
    elseif ($i -lt $peakI) { $ph = 'Climb' }
    elseif ($a -gt $endAlt + 4000 -or -not $landed) { $ph = 'Descent' }
    else { $ph = 'Approach' }
    $phases[$ph] += $hb2[$i]
}
# Heartbeats come every 10 s of X-Plane's sim clock, which can run faster than the real clock, so frame rate and
# minutes are worked out from the real frame times (frame_ms = average real ms per frame in that heartbeat).
function BeatSecs($h) { return [int]((KV $h.detail)['frames']) * (Num $h.frame_ms) / 1000.0 }
function Mins($list) { $s = 0.0; foreach ($h in $list) { $s += BeatSecs $h }; return $s / 60.0 }
function Fps($list) { $f = 0; $s = 0.0; foreach ($h in $list) { $f += [int]((KV $h.detail)['frames']); $s += BeatSecs $h }; if ($s -le 0) { return 0 }; return $f / $s }
function GpuShare($list) {
    $g = 0.0; $t = 0.0
    foreach ($h in $list) { $k = KV $h.detail; if ($k['gpu_ms'] -eq $null) { continue }; $fr = [int]$k['frames']; $g += (Num $k['gpu_ms']) * $fr; $t += (Num $h.frame_ms) * $fr }
    if ($t -le 0) { return -1 }; return $g / $t
}
function LimitText([double]$sh) {
    if ($sh -ge 0.85) { return 'mostly the graphics card' }
    if ($sh -lt 0.6) { return 'mostly the processor' }
    return 'mixed'
}
$airborne = @($hb2 | Where-Object { (Num $_.alt_ft) -ge $startAlt + 300 })
$tAir0 = if ($airborne.Count) { $airborne[0].t } else { 0 }; $tAir1 = if ($airborne.Count) { $airborne[-1].t } else { 0 }

# ---------- pauses ----------
$flightStart = ($hb | Select-Object -First 1).t
$quitT = if ($endRow.Count) { $endRow[0].t } else { $lastT }
$events = New-Object System.Collections.Generic.List[object]
foreach ($s in $stalls) {
    $k = KV $s.detail; $d = (Num $k['dur_ms']) / 1000.0
    $events.Add([pscustomobject]@{ s = $s.t - $d; e = $s.t; dur = $d; k = $k; src = 'detective' })
}
# freeze still in progress when the log ended (X-Plane hung or was killed)
$hung = $false
if ($ongoing.Count -gt 0) {
    $lo = $ongoing[-1]
    if (-not @($stalls | Where-Object { $_.t -ge $lo.t }).Count) {
        $hung = $true; $k = KV $lo.detail; $d = (Num $k['dur_ms']) / 1000.0
        $events.Add([pscustomobject]@{ s = $lo.t - $d; e = $lo.t; dur = $d; k = $k; src = 'hung' })
    }
}
foreach ($f in $slow) {   # long frames without a detective record (older plugin, or detective off)
    $d = (Num $f.frame_ms) / 1000.0
    if ($d -lt 1.0) { continue }
    if (@($events | Where-Object { $f.t -ge $_.s - 1 -and $f.t -le $_.e + 2 }).Count) { continue }
    $events.Add([pscustomobject]@{ s = $f.t - $d; e = $f.t; dur = $d; k = $null; src = 'frame' })
}
$events = @($events | Sort-Object s)

function TopName($k, [string]$field) {   # "FlyWithLua:8;msvcrt.dll:1" -> name, share
    if (-not $k -or -not $k[$field] -or $k[$field] -eq 'none') { return $null }
    $first = ($k[$field] -split ';')[0]; $i = $first.LastIndexOf(':')
    $name = $first.Substring(0, $i) -replace '_\(aircraft_plugin\)', ' (aircraft plugin)' -replace '_', ' '
    $n = [int]$first.Substring($i + 1); $tot = [Math]::Max(1, [int]$k['samples'])
    return [pscustomobject]@{ name = $name; share = $n / $tot }
}
$WinParts = @{
    'msctf.dll'    = "Windows' keyboard and text-input service (MSCTF.dll). This usually means typing - for example into the FMS from the keyboard - or switching between windows"
    'win32u.dll'   = "Windows' window handling (win32u.dll), for example a window being opened, moved or switched to"
    'user32.dll'   = "Windows' window handling (user32.dll), for example a window being opened, moved or switched to"
    'dinput8.dll'  = "Windows' game-controller input (dinput8.dll) - a joystick, yoke, throttle or panel"
    'hid.dll'      = "Windows' USB device input (hid.dll) - a joystick, yoke, throttle or panel"
    'xinput1_4.dll' = "Windows' game-controller input (xinput1_4.dll)"
    'dsound.dll'   = "Windows' sound system (dsound.dll)"
    'audioses.dll' = "Windows' sound system (AudioSes.dll)"
    'ws2_32.dll'   = "Windows' network connection code (ws2_32.dll) - something talking over the network"
    'winhttp.dll'  = "Windows' internet connection code (winhttp.dll) - something downloading or talking to a server"
}
function Explain($ev) {
    if ($ev.s -le $flightStart + 5 -or $ev.e -le $flightStart + 15) { return @('Loading', "X-Plane was loading the flight. Normal.") }
    foreach ($c in $crashes) { if ($ev.e -ge $c.t - 2 -and $ev.s -le $c.t + 120) { return @('Crash', "The aircraft had just crashed; X-Plane was showing its crash screen and resetting. Expected after a crash.") } }
    if ($ev.e -ge $quitT - 3) { return @('Quitting', "You were quitting X-Plane. Normal.") }
    $menu = MenuAt $ev.s $ev.e
    if ($menu) {
        if ($menu -match '(?i)save') { return @('You', "You were saving the flight ($menu window); X-Plane pauses while it saves. Normal.") }
        return @('You', "You had the '$menu' screen open. X-Plane pauses add-ons while its menu screens are up, so this is not a freeze.")
    }
    $plug = TopName $ev.k 'plugin'; $call = TopName $ev.k 'caller'
    $scen = SceneryAt $ev.s $ev.e
    if ($plug -and $plug.share -ge 0.5) {
        $ipTop = TopName $ev.k 'ip'
        if ($ipTop -and $ipTop.share -ge 0.8 -and $ipTop.name -match '(?i)^(win32u|user32)\.dll$') {
            return @('Plugin', ("The plugin '{0}' was most likely showing a Windows message box (a warning or error window). X-Plane is stopped until you click OK on it. If you saw such a box, note what it said and tell the plugin's maker." -f $plug.name))
        }
        return @('Plugin', ("X-Plane was busy inside the plugin '{0}' for most of this pause ({1:P0} of samples).{2}" -f $plug.name, $plug.share, $(if ([int]$ev.k['samples'] -lt 3) { ' (Brief - only a couple of samples, so treat this as a clue, not proof.)' } else { '' })))
    }
    $weak = if ($ev.k -and [int]$ev.k['samples'] -lt 3) { ' (Brief - only a couple of samples, so treat this as a clue, not proof.)' } else { '' }
    if ($call -and $call.name -match "(?i)$Drivers") {
        return @('Driver', "X-Plane was busy in the graphics card driver ($($call.name)), i.e. drawing or uploading graphics.$weak")
    }
    if (WeatherAt $ev.s $ev.e) {
        return @('Weather', "X-Plane had just downloaded new real-world weather and was updating the clouds and wind.$weak")
    }
    if ($scen.Count -gt 0) {
        $packs = @($scen | ForEach-Object pack | Select-Object -Unique)
        $slowest = $scen[0]
        return @('Scenery', ("X-Plane was loading scenery: {0} (slowest: {1} tile {2}, {3:N1} s)." -f (($packs | Select-Object -First 4) -join ', '), $slowest.pack, $slowest.tile, ($slowest.ms / 1000.0)))
    }
    if ($call -and $call.name -notmatch '(?i)^(X-Plane\.exe|XPLM 64\.dll)$') {
        $wp = $WinParts[$call.name.ToLowerInvariant()]
        if ($wp) { return @('Program', "X-Plane was waiting on $wp.$weak") }
        return @('Program', "X-Plane was busy in '$($call.name)'.$weak")
    }
    if ($ev.src -eq 'frame') {
        if ($detective -like 'on*' -and $ev.dur -lt 2) { return @('Unknown', "Too short for the stall detective to look at (it starts after a full second), and nothing else was loading. One of these now and then is normal.") }
        return @('Unknown', "No explanation in the logs (this flight was recorded without the stall detective).")
    }
    return @('Unknown', "X-Plane itself was busy and nothing else was loading. Cause unknown - if it happens again, note what you were doing at that moment.")
}

# hitch bursts: 3+ short hitches (0.1-1 s) within 60 s, airborne
$bursts = New-Object System.Collections.Generic.List[object]
$short = @($slow | Where-Object { (Num $_.frame_ms) -lt 1000 -and $_.t -gt $flightStart + 15 -and $_.t -lt $quitT - 5 } | Sort-Object t)
$i = 0
while ($i -lt $short.Count) {
    $j = $i; while ($j + 1 -lt $short.Count -and $short[$j + 1].t - $short[$i].t -le 60) { $j++ }
    if ($j - $i + 1 -ge 3) {
        $grp = @($short[$i..$j]); $s = $grp[0].t; $e = $grp[-1].t
        $bursts.Add([pscustomobject]@{ s = $s; e = $e; n = $grp.Count; worst = (@($grp | ForEach-Object { Num $_.frame_ms }) | Measure-Object -Maximum).Maximum; scen = (SceneryAt $s $e) })
        $i = $j + 1
    } else { $i++ }
}

# rhythmic stutter: many slow frames at a steady interval
$rhythm = $null
$inAir = @($slow | Where-Object { $_.t -gt $flightStart + 60 -and $_.t -lt $quitT - 10 } | Sort-Object t)
if ($inAir.Count -ge 8) {
    $gaps = @(); for ($i = 1; $i -lt $inAir.Count; $i++) { $gaps += ($inAir[$i].t - $inAir[$i - 1].t) }
    $sorted = @($gaps | Sort-Object); $med = $sorted[[int]($sorted.Count / 2)]
    if ($med -gt 1) {
        $close = @($gaps | Where-Object { [Math]::Abs($_ - $med) -le 0.15 * $med }).Count
        if ($close / $gaps.Count -ge 0.6) { $rhythm = [pscustomobject]@{ period = $med; count = $inAir.Count } }
    }
}

# frame-rate collapse: 3+ heartbeats in a row averaging over 100 ms (under 10 FPS), not in a menu
$collapse = $null
for ($i = 0; $i + 2 -lt $hb2.Count; $i++) {
    if ((Num $hb2[$i].frame_ms) -gt 100 -and (Num $hb2[$i + 1].frame_ms) -gt 100 -and (Num $hb2[$i + 2].frame_ms) -gt 100 -and -not (MenuAt $hb2[$i].t $hb2[$i + 2].t)) {
        $collapse = [pscustomobject]@{ t = $hb2[$i].t - 10; row = $hb2[$i] }; break
    }
}
if (-not $collapse) {   # or: 40+ slow frames within 2 minutes in flight (a heartbeat can't fire during a long freeze)
    $sf = @($slow | Where-Object { $_.t -gt $flightStart + 60 } | Sort-Object t)
    for ($i = 0; $i + 39 -lt $sf.Count; $i++) {
        if ($sf[$i + 39].t - $sf[$i].t -le 120 -and -not (MenuAt $sf[$i].t $sf[$i + 39].t)) {
            $collapse = [pscustomobject]@{ t = $sf[$i].t; row = ($hb2 | Sort-Object { [Math]::Abs($_.t - $sf[$i].t) } | Select-Object -First 1) }; break
        }
    }
}
if (-not $collapse -and $hung -and $events.Count) { $hev = @($events | Where-Object { $_.src -eq 'hung' })[0]; if ($hev -and -not (MenuAt $hev.s $hev.e)) { $collapse = [pscustomobject]@{ t = $hev.s; row = ($hb2 | Sort-Object { [Math]::Abs($_.t - $hev.s) } | Select-Object -First 1) } } }
# graphics overload: the frame rate was low all flight and the graphics card was the limit (gpu_ms, 2026-11-30 plugin).
# Then a 'collapse' is just the settings asking too much - not a scenery or plugin fault.
$gpuAll = GpuShare $hb2
$wholeFpsEarly = Fps $hb2
$overload = ($gpuAll -ge 0.85 -and $wholeFpsEarly -lt 25)
$cpuLow = ($gpuAll -ge 0 -and $gpuAll -lt 0.6 -and $wholeFpsEarly -lt 25)
if ($overload) { $collapse = $null }
# slow motion: when the frame rate is very low, X-Plane slows its simulation clock to keep the flight model stable,
# so sim time passes slower than real time (heartbeats are 10 s of sim time apart).
$slowMo = @(); $slowMoReal = 0.0; $slowMoSim = 0.0
for ($i = 1; $i -lt $hb2.Count; $i++) {
    $dr = $hb2[$i].t - $hb2[$i - 1].t; $ds = (Num $hb2[$i].sim_seconds) - (Num $hb2[$i - 1].sim_seconds)
    if ($dr -gt 5 -and $dr -lt 60 -and $ds -gt 0 -and $ds / $dr -lt 0.85) { $slowMo += $hb2[$i]; $slowMoReal += $dr; $slowMoSim += $ds }
}
$slowMoPct = if ($slowMoReal -gt 0) { 100 * $slowMoSim / $slowMoReal } else { 100 }
$jump = $null
if ($collapse -and $mem.Count -gt 2) {
    $best = 0; $bt = 0
    for ($i = 1; $i -lt $mem.Count; $i++) {
        if ($mem[$i].t -lt $collapse.t - 180 -or $mem[$i].t -gt $collapse.t + 30) { continue }
        $d = (Num (KV $mem[$i].detail)['proc_private_mb']) - (Num (KV $mem[$i - 1].detail)['proc_private_mb'])
        if ($d -gt $best) { $best = $d; $bt = $mem[$i].t }
    }
    if ($best -ge 3000) { $jump = [pscustomobject]@{ mb = $best; t = $bt; scen = (SceneryAt ($bt - 60) $bt) } }
}

# ---------- memory ----------
$vPeak = $null; $vPct = 0; $ramPeak = 0; $freeMin = [double]::MaxValue
foreach ($m in $mem) {
    if ($m.t -gt $quitT - 15) { continue }
    $k = KV $m.detail; $u = Num $k['vram_used_mb']; $b = Num $k['vram_budget_mb']
    if ($u -gt 0 -and $b -gt 0 -and (100.0 * $u / $b) -gt $vPct) { $vPct = 100.0 * $u / $b; $vPeak = [pscustomobject]@{ t = $m.t; used = $u; budget = $b } }
    $p = Num $k['proc_private_mb']; if ($p -gt $ramPeak) { $ramPeak = $p }
    $fr = Num $k['sys_avail_mb']; if ($fr -gt 0 -and $fr -lt $freeMin) { $freeMin = $fr }
}
$texMin = $null
$squeezes = New-Object System.Collections.Generic.List[object]   # X-Plane ran out of texture headroom and lowered texture sharpness
if ($logOk) {
    $sq = $null
    foreach ($l in $LogLines) {
        if ($l -match '^(\d+:\d+:\d+\.\d+) I/TEX: Target scale moved to ([\d.]+)\. Texture usage is ([\d.]+) gb out of ([\d.]+) gb available\. Memory headroom is ([\d.]+) (gb|mb|b)') {
            $tt = (Secs $Matches[1]) + $offset; $late = ($tt -gt $quitT - 5); if ($tt -gt $quitT + 10) { continue }
            $hr = [double]::Parse($Matches[5], $Inv); if ($Matches[6] -eq 'mb') { $hr /= 1024 } elseif ($Matches[6] -eq 'b') { $hr /= 1GB }
            if (-not $late -and (-not $texMin -or $hr -lt $texMin.hr)) { $texMin = [pscustomobject]@{ t = $tt; hr = $hr; scale = $Matches[2] } }
            if ($hr -lt 0.5) {
                if (-not $sq -and -not $late -and -not (MenuAt $tt $tt)) { $sq = [pscustomobject]@{ s = $tt; e = $null; low = $hr } }
                elseif ($sq -and $hr -lt $sq.low) { $sq.low = $hr }
            } elseif ($sq -and $hr -ge 1) { $sq.e = $tt; $squeezes.Add($sq); $sq = $null }
        }
    }
    if ($sq) { $squeezes.Add($sq) }   # never recovered before the log ended
}

# ---------- how the session ended ----------
$ending = 'unknown'
if ($logOk) {
    if (@($LogLines | Select-Object -Last 40 | Where-Object { $_ -match 'X-Plane has shut down|User confirmed they want to quit' }).Count) { $ending = 'normal' }
    else { $ending = 'abrupt' }
} elseif ($endRow.Count) { $ending = 'normal' }
if ($stillRunning) { $ending = 'running' }

# =====================================================================
# WRITE THE REPORT
# =====================================================================
$R = New-Object System.Collections.Generic.List[string]
function Add([string]$s) { $R.Add($s) }
function Wrap([string]$text, [string]$indent = '   ', [string]$next = '') {
    if (-not $next) { $next = ' ' * $indent.Length }
    $line = ''; $first = $true
    foreach ($w in ($text -split ' ')) {
        if ($line.Length -gt 0 -and ($line.Length + 1 + $w.Length) -gt 88) { $R.Add($(if ($first) { $indent } else { $next }) + $line); $line = $w; $first = $false }
        elseif ($line.Length -gt 0) { $line += ' ' + $w } else { $line = $w }
    }
    if ($line) { $R.Add($(if ($first) { $indent } else { $next }) + $line) }
}

$realPauses = @($events | ForEach-Object { $x = Explain $_; [pscustomobject]@{ ev = $_; cat = $x[0]; text = $x[1] } })
$problemPauses = @($realPauses | Where-Object { $_.cat -notin @('Loading', 'Quitting', 'You', 'Crash') })
$wholeFps = Fps $hb2

if ($Live) { Add 'X-PLANE FLIGHT REPORT - SO FAR'; Add '==============================' }
else { Add 'X-PLANE AFTER-FLIGHT REPORT'; Add '===========================' }
Add ("Flight log:  {0}" -f [IO.Path]::GetFileName($Csv))
if ($sessionStart) { Add ("Started:     {0}   length: {1:N0} min" -f $sessionStart.ToString('yyyy-MM-dd HH:mm'), ($quitT / 60)) }
if ($aircraft)  { Add ("Aircraft:    $aircraft" + $(if ($acFormat) { "  ($acFormat)" } else { '' })) }
if ($xpVer)     { Add "X-Plane:     $xpVer" }
if ($gpu)       { Add ("Graphics:    $gpu" + $(if ($driver) { "  (driver $driver)" } else { '' })) }
if ($plugins.Count) { Add ("Plugins:     " + (($plugins | Select-Object -Unique) -join ', ')) }
$bk = @($rows | Where-Object { $_.event -eq 'SETTINGS_BACKUP' } | Select-Object -First 1)
# graphics settings the plugin copied from Output\preferences\X-Plane.prf ("start: tex_res_04=4 ANISO=16 ...")
function GfxRow([string]$when) {
    $r = @($rows | Where-Object { $_.event -eq 'GFX_SETTINGS' -and $_.detail -like "${when}:*" } | Select-Object -Last 1)
    if (-not $r.Count -or $r[0].detail -match 'not found') { return $null }
    $h = [ordered]@{}
    foreach ($p in ($r[0].detail.Substring($when.Length + 1).Trim() -split '\s+')) { if ($p -match '^([^=]+)=(.*)$') { $h[$Matches[1]] = $Matches[2] } }
    return $h
}
$gfxStart = GfxRow 'start'; $gfxEnd = GfxRow 'end'
$gfxNames = [ordered]@{ 'tex_res_04' = 'Texture quality'; 'ANISO' = 'Anisotropic filtering'; 'MSAA' = 'Anti-aliasing (MSAA)'; 'FXAA' = 'Anti-aliasing (FXAA)';
    'FSR_04' = 'FSR upscaling'; 'SSAO_04' = 'Ambient occlusion'; 'shadow_quality_04' = 'Shadow quality'; 'clouds_02' = 'Cloud quality';
    'draw_3d_04' = 'World objects'; 'draw_distance04' = 'Draw distance'; 'vegetation_quality_04' = 'Vegetation density'; 'vegetation_3d' = '3D vegetation';
    'boats' = 'Boats'; 'static_acf' = 'Static aircraft'; 'gload' = 'Dim under high G'; 'use_vsync1' = 'Vsync' }
function GfxValue([string]$key, [string]$v) {
    if ($key -eq 'FSR_04' -and $v -eq '0') { return 'off' }
    if ($key -match '0[24]$' -or $key -eq 'MSAA') { return "level $v" }
    if ($key -in @('FXAA', 'vegetation_3d', 'boats', 'static_acf', 'gload', 'use_vsync1')) { if ($v -eq '0') { return 'off' } else { return 'on' } }
    return $v
}
if ($bk.Count) {
    if ($bk[0].detail -match '^(Config_Backups\\\S+) - (.+)$') { Add ("Backup:      {0}" -f $Matches[1]); Add ("             {0}" -f $Matches[2]) }
    else { Add ("Backup:      {0}" -f $bk[0].detail) }
}
if (-not $logOk) { Add "Note:        X-Plane's Log.txt for this flight wasn't saved (X-Plane replaces it each time it"; Add "             starts), so explanations are limited. XPLoadMonitor 1.0 saves it by itself when"; Add "             X-Plane closes, so this only affects older flights." }
if ($detective -and $detective -ne 'on') { Add "Note:        Stall detective was $detective." }
foreach ($dt in $detToggles) { Add ("Note:        Stall detective switched {0} from the menu at {1}." -f ($dt.detail -replace ' \(menu\)$', ''), (Clock $dt.t)) }
if ($Live) { Add ("Note:        Made from inside X-Plane at {0}, so it covers your flight up to then." -f (Get-Date -Format 'HH:mm')); Add "             For the complete report (including how the session ended), quit X-Plane and"; Add "             run the Flight Report from the Troubleshooter menu." }
elseif ($stillRunning) { Add "Note:        X-Plane was still running when this report was made, so it only covers the"; Add "             flight up to that moment. Quit X-Plane and run the report again for all of it." }
Add ''

# ----- summary -----
Add 'FLIGHT HEADLINES'
Add '----------------'
$sum = New-Object System.Collections.Generic.List[string]
if ($marks.Count) { $sum.Add(("You marked {0} during the flight; YOUR MARKS below shows what was happening each time." -f $(if ($marks.Count -eq 1) { 'one moment' } else { "$($marks.Count) moments" }))) }
foreach ($c in $crashes) { $sum.Add(("The aircraft crashed at {0}, {1}." -f (Clock $c.t), (PosText $c.t))) }
if ($ending -eq 'abrupt' -or $hung) { $sum.Add("The session did NOT end normally: X-Plane appears to have frozen or crashed (see below).") }
if ($collapse) { $sum.Add(("The frame rate collapsed at {0}, {1}." -f (Clock $collapse.t), (PosText $collapse.t))) }
if ($overload) { $sum.Add(("Your graphics settings asked more than the graphics card could give: {0:N0} FPS on average, with the graphics card busy {1:N0}% of every frame. This is not a fault - see 'What held the frame rate back'." -f $wholeFpsEarly, (100 * [Math]::Min(1.0, $gpuAll)))) }
if ($slowMo.Count -ge 6) { $sum.Add(("For {0:N0} minutes the frame rate was so low that X-Plane slowed the simulation down - time in the sim passed at about {1:N0}% of real time, which looks like slow motion and can make instruments update sluggishly." -f ($slowMoReal / 60), $slowMoPct)) }
if ($cpuLow) { $sum.Add(("The frame rate was low ({0:N0} FPS on average) and the processor, not the graphics card, was the limit - see 'What held the frame rate back'." -f $wholeFpsEarly)) }
if ($rhythm) { $sum.Add(("There was a steady, repeating stutter about every {0:N0} seconds - the typical sign of a plugin." -f $rhythm.period)) }
if ($problemPauses.Count -eq 0 -and -not $collapse) {
    $sum.Add(("A smooth flight: {0:N0} FPS on average, and no freezes{1}." -f $wholeFps, $(if ($realPauses.Count) { ' apart from normal loading and menu pauses' } else { '' })))
} elseif ($problemPauses.Count) {
    $sum.Add(("{0} during the flight; {1} explained below. Average {2:N0} FPS." -f $(if ($problemPauses.Count -eq 1) { 'One pause of a second or more' } else { "$($problemPauses.Count) pauses of a second or more" }), $(if ($problemPauses.Count -eq 1) { 'it is' } else { 'each one is' }), $wholeFps))
}
if ($bursts.Count) {
    $withScen = @($bursts | Where-Object { $_.scen.Count }).Count
    $sum.Add(("{0} of small hitches (under a second each){1}." -f $(if ($bursts.Count -eq 1) { 'One short burst' } else { "$($bursts.Count) short bursts" }), $(if ($withScen -eq $bursts.Count) { ', while scenery loaded' } elseif ($withScen) { ', some while scenery loaded' } else { '' })))
}
if ($vPct -ge 90) { $sum.Add(("Video memory was AT ITS LIMIT ({0:N0}%)." -f $vPct)) } elseif ($vPct -ge 75) { $sum.Add(("Video memory got close to its limit ({0:N0}%)." -f $vPct)) }
if ($squeezes.Count) {
    $f = $squeezes[0]
    $sum.Add(("X-Plane ran short of texture memory {0} and briefly lowered texture sharpness, first at {1}, {2}. See 'Memory'." -f $(if ($squeezes.Count -eq 1) { 'once' } else { "$($squeezes.Count) times" }), (Clock $f.s), (PosText $f.s)))
}
if ($oddLayers.Count) { $sum.Add("Extra graphics software is hooked into X-Plane (see 'Graphics checks').") }
if ($acFormat -match 'X-Plane 11') { $sum.Add("You flew the older X-Plane 11 version of this aircraft.") }
foreach ($s in $sum) { Wrap $s '' }
Add ''

# ----- FPS by phase -----
Add 'FRAME RATE BY PHASE'
Add '-------------------'
foreach ($name in $phases.Keys) {
    $list = $phases[$name]; if ($list.Count -eq 0) { continue }
    Add ("   {0,-10} {1,5:N0} FPS   ({2:N0} min)" -f $name, (Fps $list), (Mins $list))
}
Add ("   {0,-10} {1,5:N0} FPS" -f 'Whole flight', $wholeFps)
if (-not $landed) { Add "   (The log ends in the air, so there's no approach or taxi-in.)" }
Add ''

# ----- frame rate by light (sun_deg in HEARTBEAT, plugin 1.0 beta 1 and later) -----
$light = [ordered]@{ 'Daylight' = @(); 'Dusk/dawn' = @(); 'Night' = @() }
foreach ($h in $hb2) {
    $sd = (KV $h.detail)['sun_deg']; if ($sd -eq $null) { continue }
    $sv = Num $sd
    if ($sv -gt 6) { $light['Daylight'] += $h } elseif ($sv -ge -6) { $light['Dusk/dawn'] += $h } else { $light['Night'] += $h }
}
if ($light['Dusk/dawn'].Count -ge 6 -or $light['Night'].Count -ge 6) {   # only worth a section when some of the flight wasn't daylight
    Add 'FRAME RATE BY LIGHT'
    Add '-------------------'
    foreach ($name in $light.Keys) {
        $list = $light[$name]; if ($list.Count -eq 0) { continue }
        Add ("   {0,-10} {1,5:N0} FPS   ({2:N0} min)" -f $name, (Fps $list), (Mins $list))
    }
    Wrap "Dusk and night can cost frame rate in X-Plane 12, because it draws many more lights (cities, roads, runways, the aircraft). Dusk/dawn here means the sun is within 6 degrees of the horizon."
    Add ''
}

# ----- what held the frame rate back (gpu_ms in HEARTBEAT, plugin 2026-11-30 and later) -----
# gpu_ms = X-Plane's own estimate of graphics-card time per frame (sim/time/gpu_time_per_frame_sec_approx).
# Busy share = graphics-card time / whole frame time. Near 100%: the graphics card is the limit. Well under:
# the processor (X-Plane's simulation, scenery loading, plugins) is.
if ((GpuShare $hb2) -ge 0) {
    # A frame-rate cap (vsync, the graphics driver's Max Frame Rate, a monitor limit) pins many heartbeats just
    # under one value. While capped the graphics card sits idle part of each frame, so neither part is the limit.
    $capFps = 0
    $hbFps = @($hb2 | ForEach-Object { $m = Num $_.frame_ms; if ($m -gt 0) { 1000.0 / $m } else { 0 } })
    if ($hbFps.Count -ge 20) {
        $topFps = ($hbFps | Measure-Object -Maximum).Maximum
        $atTop = @($hbFps | Where-Object { $_ -ge $topFps - 1.5 }).Count
        # only a real cap value counts (vsync / driver limits sit just under a refresh rate); a steady frame rate
        # on the ground (for example 47 FPS parked) is not a cap (fixed 2026-12-02)
        $knownCap = $false
        foreach ($c in @(30, 60, 72, 75, 90, 100, 120, 144, 165, 240)) { if ($topFps -ge $c - 1.5 -and $topFps -le $c + 0.5) { $knownCap = $true } }
        if ($knownCap -and $atTop -ge 12 -and $atTop -ge 0.15 * $hbFps.Count) { $capFps = $topFps }
    }
    function IsCapped($h) { if ($capFps -le 0) { return $false }; $m = Num $h.frame_ms; return ($m -gt 0 -and 1000.0 / $m -ge $capFps - 1.5) }
    Add 'WHAT HELD THE FRAME RATE BACK'
    Add '-----------------------------'
    $rowsOut = @(); foreach ($name in $phases.Keys) { $rowsOut += ,@($name, $phases[$name]) }
    $rowsOut += ,@('Whole flight', $hb2)
    foreach ($ro in $rowsOut) {
        $name = $ro[0]; $list = @($ro[1]); if ($list.Count -eq 0) { continue }
        $free = @($list | Where-Object { -not (IsCapped $_) })
        $capShare = 1 - $free.Count / $list.Count
        if ($capFps -gt 0 -and $capShare -ge 0.7) { Add ("   {0,-12} {1,5:N0} FPS   held at your {2:N0} FPS limit {3:N0}% of the time - neither part was the limit" -f $name, (Fps $list), $capFps, (100 * $capShare)); continue }
        $sh = GpuShare $free; if ($sh -lt 0) { continue }
        Add ("   {0,-12} {1,5:N0} FPS   graphics card busy {2,3:N0}% of each frame  -> {3}" -f $name, (Fps $list), ([Math]::Min(100.0, 100 * $sh)), (LimitText $sh))
    }
    if ($capFps -gt 0) { Wrap ("Your frame rate never went above about {0:N0} FPS, so something caps it there - vsync, a Max Frame Rate setting in the graphics driver, or the monitor. Time spent at the cap is left out of the graphics-card figures above." -f $capFps) }
    Wrap "The graphics-card figure is X-Plane's own estimate. In testing it clearly showed when settings asked far too much of the graphics card; in between it is only a hint. Busy almost the whole frame: anti-aliasing, shadows, ambient occlusion, clouds and screen resolution matter most. Busy much less: world objects, vegetation, traffic, scenery loading and plugins matter most. The sure test is to lower anti-aliasing (or turn on FSR) one step and fly the same place again: if the frame rate rises, the graphics card was the limit; if it doesn't, the processor was."
    if ($overload) { Wrap "To get frame rate back, lower the settings that load the graphics card, one or two at a time, restarting X-Plane after each change: anti-aliasing (MSAA), shadow quality, ambient occlusion and cloud quality first. On a large screen, FSR upscaling helps a lot because X-Plane draws fewer pixels. See 'Graphics settings' for where yours were." }
    if ($cpuLow) { Wrap "To get frame rate back, lower the settings that load the processor first: world objects, vegetation density and AI traffic. Heavy plugins also cost processor time - Safe Mode can show how much." }
    if ($gfxStart -and $gfxStart['use_vsync1'] -eq '1' -and $capFps -le 0) { Wrap "Vsync was on, which caps the frame rate at your monitor's refresh rate - while capped, neither part is really the limit." }
    Add ''
}

# ----- pauses -----
Add 'PAUSES AND FREEZES (1 second or longer)'
Add '---------------------------------------'
if ($realPauses.Count -eq 0) { Add '   None.' }
$n = 0; $quitShown = $false
foreach ($p in $realPauses) {
    if ($p.cat -eq 'Quitting') { if ($quitShown) { continue }; $quitShown = $true }   # several shutdown pauses = one entry
    $n++
    Add ("{0}. {1}  -  {2:N1} s, {3}" -f $n, (Clock $p.ev.s), $p.ev.dur, (PosText $p.ev.s))
    Wrap $p.text
    if ($p.cat -eq 'Plugin') { Wrap "What to do: check for an update to that plugin. If it keeps happening, use Safe Mode to fly once without it and compare." }
    if ($p.cat -eq 'Driver') { Wrap "What to do: usually heavy graphics work (dense scenery, settings changes). If it repeats, try lowering graphics settings or updating the graphics driver." }
    if ($p.cat -eq 'Unknown' -and $p.ev.src -ne 'frame') { Wrap "What to do: nothing yet. One unexplained pause is common; if it repeats, the stall detective's notes on each will show a pattern." }
    if ($p.ev.src -eq 'hung') { Wrap "X-Plane was still frozen when the log ended - it never recovered from this one." }
}
Add ''

if ($marks.Count) {
    Add 'YOUR MARKS'
    Add '----------'
    Wrap "You chose 'Mark this moment' at these times. For each one, this is what the recording shows for the minute before you pressed it."
    $mkN = 0
    foreach ($mk in $marks) {
        $mkN++; $mkT = $mk.t; $mkFound = $false
        Add ("Mark {0}: {1}, {2}" -f $mkN, (Clock $mkT), (PosText $mkT))
        foreach ($p in $realPauses) {
            if ($p.ev.e -ge $mkT - 60 -and $p.ev.s -le $mkT + 2) { Wrap ("A {0:N1} s pause at {1}. {2}" -f $p.ev.dur, (Clock $p.ev.s), $p.text) '   - ' '     '; $mkFound = $true }
        }
        $mkHit = @($slow | Where-Object { $_.t -ge $mkT - 30 -and $_.t -le $mkT + 2 -and (Num $_.frame_ms) -lt 1000 })
        if ($mkHit.Count) {
            $mkWorst = (@($mkHit | ForEach-Object { Num $_.frame_ms }) | Measure-Object -Maximum).Maximum
            Wrap ("{0} short {1} in the 30 seconds before, the worst {2:N2} s." -f $mkHit.Count, $(if ($mkHit.Count -eq 1) { 'hitch' } else { 'hitches' }), ($mkWorst / 1000.0)) '   - ' '     '; $mkFound = $true
        }
        $mkHb = @($hb2 | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
        if ($mkHb.Count) {
            $mkFps = Fps $mkHb
            if ($wholeFps -gt 0 -and $mkFps -lt 0.75 * $wholeFps) { Wrap ("Frame rate dropped to {0:N0} FPS (this flight's average was {1:N0})." -f $mkFps, $wholeFps) '   - ' '     '; $mkFound = $true }
            else { Wrap ("Frame rate {0:N0} FPS (this flight's average was {1:N0})." -f $mkFps, $wholeFps) '   - ' '     ' }
        }
        # compare the 20 s before the press with the few minutes before that (heartbeats are 10 s apart)
        $mkNow  = @($hb2 | Where-Object { $_.t -ge $mkT - 20 -and $_.t -le $mkT + 5 })
        $mkBase = @($hb2 | Where-Object { $_.t -ge $mkT - 360 -and $_.t -lt $mkT - 60 })
        if ($mkNow.Count -and $mkBase.Count -ge 6) {
            $mkDip = $false
            $mkBaseFps = Fps $mkBase
            $mkLow = (@($mkNow | ForEach-Object { $mkMs = Num $_.frame_ms; if ($mkMs -gt 0) { 1000.0 / $mkMs } else { 0 } }) | Measure-Object -Minimum).Minimum
            if ($mkBaseFps -gt 0 -and $mkLow -lt 0.9 * $mkBaseFps) {
                Wrap ("Frame rate dipped to {0:N0} FPS just before you pressed - {1:N0}% below the few minutes before ({2:N0} FPS)." -f $mkLow, (100.0 * (1 - $mkLow / $mkBaseFps)), $mkBaseFps) '   - ' '     '
                $mkDip = $true
            }
            $mkMaxNow = (@($mkNow | ForEach-Object { Num ((KV $_.detail)['max_ms']) }) | Measure-Object -Maximum).Maximum
            $mkBaseMax = @($mkBase | ForEach-Object { Num ((KV $_.detail)['max_ms']) } | Where-Object { $_ -gt 0 } | Sort-Object)
            if ($mkMaxNow -gt 0 -and $mkBaseMax.Count -ge 6 -and $mkMaxNow -lt 100) {
                $mkMed = $mkBaseMax[[int][Math]::Floor($mkBaseMax.Count / 2)]
                if ($mkMaxNow -ge 55 -and $mkMaxNow -ge 1.3 * $mkMed) {
                    Wrap ("The slowest frame just before you pressed took {0:N2} s, against about {1:N2} s normally on this part of the flight - a small stutter you can feel, but too short for the slow-frame log." -f ($mkMaxNow / 1000.0), ($mkMed / 1000.0)) '   - ' '     '
                    $mkDip = $true
                }
            }
            if ($mkDip) {
                $mkFound = $true
                $mkScenNear = @($dsf | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
                if (-not $mkScenNear.Count) { Wrap "Nothing was loading, so the view itself got harder to draw - usually flying into or out of cloud, a busy city, or lots of objects coming into view." '   - ' '     ' }
            }
        }
        $mkScen = @($dsf | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
        if ($mkScen.Count) {
            Wrap ("X-Plane was loading scenery: {0} tile{1} from {2}." -f $mkScen.Count, $(if ($mkScen.Count -eq 1) { '' } else { 's' }), ((@($mkScen | ForEach-Object pack | Select-Object -Unique) | Select-Object -First 4) -join ', ')) '   - ' '     '; $mkFound = $true
        }
        $mkMem = @($mem | Where-Object { [Math]::Abs($_.t - $mkT) -le 30 } | Sort-Object { [Math]::Abs($_.t - $mkT) } | Select-Object -First 1)
        if ($mkMem.Count) {
            $mk2 = KV $mkMem[0].detail; $mkU = Num $mk2['vram_used_mb']; $mkB = Num $mk2['vram_budget_mb']
            if ($mkU -gt 0 -and $mkB -gt 0) {
                $mkPct = 100.0 * $mkU / $mkB
                if ($mkPct -ge 75) { Wrap ("Video memory was {0:N0}% full - {1}." -f $mkPct, $(if ($mkPct -ge 90) { 'at the limit' } else { 'getting close' })) '   - ' '     '; $mkFound = $true }
            }
        }
        if (WeatherAt ($mkT - 60) ($mkT + 3)) { Wrap "X-Plane downloaded new real-world weather in this minute." '   - ' '     '; $mkFound = $true }
        foreach ($q in $squeezes) {
            $qe = if ($q.e) { $q.e } else { $q.s + 30 }
            if ($qe -ge $mkT - 60 -and $q.s -le $mkT + 5) { Wrap "X-Plane was short of texture memory and had lowered texture sharpness (textures may have looked blurry)." '   - ' '     '; $mkFound = $true; break }
        }
        if (-not $mkFound) { Wrap "Nothing unusual was recorded - frame rate and frame times were normal for this part of the flight, so if you saw a stutter here it was very brief." '   - ' '     ' }
    }
    Add ''
}

if ($bursts.Count) {
    Add 'BURSTS OF SMALL HITCHES'
    Add '-----------------------'
    $showB = $bursts.ToArray()
    if ($overload -or $cpuLow) { Wrap "At this frame rate many frames take close to 0.1 s on their own, so most of these 'hitches' are the low frame rate itself rather than separate problems." }
    if ($bursts.Count -gt 10) { $showB = @($bursts.ToArray() | Sort-Object n -Descending | Select-Object -First 6 | Sort-Object s); Wrap ("{0} bursts in all; the 6 biggest:" -f $bursts.Count) }
    foreach ($b in $showB) {
        $why = if ($b.scen.Count) { "while scenery loaded (" + ((@($b.scen | ForEach-Object pack | Select-Object -Unique) | Select-Object -First 3) -join ', ') + ")" } elseif (WeatherAt $b.s $b.e) { 'while X-Plane updated the weather' } else { 'nothing in particular was loading' }
        Wrap ("{0}: {1} hitches in {2:N0} s, worst {3:N2} s, {4}; {5}." -f (Clock $b.s), $b.n, ($b.e - $b.s), ($b.worst / 1000.0), (PosText $b.s), $why) '   - ' '     '
    }
    Wrap "Short hitches over cities and while new scenery loads are normal in X-Plane. Lower 'world objects' or scenery settings if they bother you."
    Add ''
}

if ($collapse) {
    Add 'FRAME-RATE COLLAPSE'
    Add '-------------------'
    Wrap ("At {0}, {1}, the frame rate fell below 10 FPS and stayed there." -f (Clock $collapse.t), (PosText $collapse.t))
    if ($jump) {
        Wrap ("Just before it, X-Plane's memory use jumped by {0:N1} GB in a few seconds{1}." -f ($jump.mb / 1024), $(if ($jump.scen.Count) { " while it loaded scenery from: " + ((@($jump.scen | ForEach-Object pack | Select-Object -Unique) | Select-Object -First 4) -join ', ') } else { '' }))
        Wrap "This is the signature of a scenery combination overloading X-Plane - most often two add-ons covering the same area, such as two forest packs or two photo-scenery packs."
        Wrap "What to do: run the X-Plane Install Check (it flags overlapping packs), turn one of them off, and fly the same route again."
    } else {
        Wrap "What to do: note what you were doing, then run the Install Check. If it repeats in the same place, it's likely scenery; if it repeats anywhere, try Safe Mode."
    }
    Add ''
}

if ($rhythm) {
    Add 'REPEATING STUTTER'
    Add '-----------------'
    Wrap ("{0} stutters came at a steady rhythm, about every {1:N0} seconds. Scenery doesn't do that; a plugin doing a job on a timer does." -f $rhythm.count, $rhythm.period)
    Wrap "What to do: use Safe Mode to fly once without add-on plugins. If the rhythm disappears, put plugins back a few at a time to find the one responsible."
    Add ''
}

# ----- memory -----
Add 'MEMORY'
Add '------'
if ($vPeak) {
    $level = if ($vPct -ge 90) { 'AT THE LIMIT - X-Plane may lower texture quality or stutter here. Lower the texture quality setting, or turn off heavy scenery for this area.' }
             elseif ($vPct -ge 75) { 'getting close - adding heavy scenery here (for example a city or airport pack) could push it over.' }
             else { 'fine.' }
    Wrap ("Video memory peaked at {0:N1} of {1:N1} GB ({2:N0}%) at {3}, {4}: {5}" -f ($vPeak.used / 1024), ($vPeak.budget / 1024), $vPct, (Clock $vPeak.t), (PosText $vPeak.t), $level)
} else { Wrap "Video memory wasn't recorded on this flight (older plugin)." }
if ($ramPeak -gt 0) { Wrap ("X-Plane used up to {0:N1} GB of RAM; the PC had at least {1:N1} GB free." -f ($ramPeak / 1024), ($freeMin / 1024)) }
if ($squeezes.Count) {
    Wrap "X-Plane keeps its own count of how much video memory it can use for textures. It ran out of room here and lowered texture sharpness until it caught up:"
    foreach ($q in $squeezes) {
        $how = if ($q.e) { "for about {0:N0} s" -f ($q.e - $q.s) } else { "and had not recovered when the log ended" }
        Wrap ("- {0}, {1}: textures blurrier {2}." -f (Clock $q.s), (PosText $q.s), $how) '   ' '     '
    }
    Wrap "This is X-Plane coping, not a fault, and it can happen even when the Windows figure above looks fine. If you see blurry ground or buildings in these places, lower 'Texture Quality' one step, or turn off a heavy scenery pack for that area. On a graphics card with less memory this will happen more often."
} elseif ($texMin) {
    Wrap ("X-Plane's own texture memory headroom never fell below {0:N1} GB." -f $texMin.hr)
}
Add ''

# ----- weather -----
if ($wxFor) {
    Add 'WEATHER'
    Add '-------'
    $wxHit = 0
    foreach ($w in $wx) { if (@($slow | Where-Object { $_.t -ge $w - 2 -and $_.t -le $w + 20 }).Count) { $wxHit++ } }
    if ($wx.Count) {
        Wrap ("Real-world weather was on. X-Plane downloaded new weather {0} {1} during the flight; {2}." -f $wx.Count, $(if ($wx.Count -eq 1) { 'time' } else { 'times' }),
              $(if ($wxHit -eq 0) { 'none of them caused a pause or hitch' } elseif ($wxHit -eq 1) { 'one of them lined up with a hitch or pause' } else { "$wxHit of them lined up with a hitch or pause" }))
    } else { Wrap "Real-world weather was on." }
    if ($sessionStart -and [Math]::Abs(($wxFor.Date - $sessionStart.Date).TotalDays) -ge 1) {
        Wrap ("Note: X-Plane fetched the weather for {0} UTC - the simulator's own date and time - not today's. To fly in today's real weather, set Time of Day to track the real-world date and time." -f $wxFor.ToString('d MMM yyyy HH:mm', $InvC))
    }
    Add ''
}

# ----- graphics settings -----
if ($gfxStart -or $screenRes) {
    Add 'GRAPHICS SETTINGS'
    Add '-----------------'
    if ($screenRes) { Add ("   {0,-24} {1}" -f 'Screen size X-Plane drew', $screenRes) }
    if ($gfxStart) {
        $gfxKeys = @(@($gfxNames.Keys | Where-Object { $gfxStart.Contains($_) }) + @($gfxStart.Keys | Where-Object { -not $gfxNames.Contains($_) }))
        foreach ($key in $gfxKeys) {
            $label = if ($gfxNames.Contains($key)) { $gfxNames[$key] } else { $key }
            Add ("   {0,-24} {1}" -f $label, (GfxValue $key $gfxStart[$key]))
        }
        Wrap "These are the settings X-Plane started with (from its preferences file)."
        if ($gfxEnd) {
            $chg = @()
            foreach ($key in $gfxEnd.Keys) { if ($gfxStart[$key] -ne $gfxEnd[$key]) { $label = if ($gfxNames.Contains($key)) { $gfxNames[$key] } else { $key }; $chg += ("{0} {1} -> {2}" -f $label, (GfxValue $key $gfxStart[$key]), (GfxValue $key $gfxEnd[$key])) } }
            if ($chg.Count) { Wrap ("Changed by the time X-Plane closed: " + ($chg -join '; ') + ". The frame rates above mix both sets of settings - for a clean comparison, change settings, restart X-Plane, then fly.") }
        }
    }
    Add ''
}

# ----- graphics checks -----
Add 'GRAPHICS CHECKS'
Add '---------------'
if ($driver) { Wrap "Graphics driver version: $driver. If you get crashes that mention 'device loss', updating the driver is Laminar's first recommendation." }
if ($oddLayers.Count) {
    Wrap ("Extra software is hooked into X-Plane's graphics: {0}. Overlays and injectors (screen recorders, FPS counters, ReShade, tuning tools) are a common cause of 'device loss' crashes and stutters - try closing them before flying." -f ($oddLayers -join ', '))
} elseif ($layers.Count) { Wrap "No unusual graphics add-ons hooked into X-Plane." }
Add ''

if ($crashes.Count -and $ending -ne 'abrupt') {
    Add 'HOW THE SESSION ENDED'
    Add '---------------------'
    foreach ($c in $crashes) { Wrap ("X-Plane registered a crash at {0}, {1}. Pauses right after it are X-Plane's crash screen, not a fault." -f (Clock $c.t), (PosText $c.t)) }
    if ($ending -eq 'normal') { Wrap "X-Plane was then closed normally." }
    Add ''
}
if ($ending -eq 'abrupt') {
    Add 'HOW THE SESSION ENDED'
    Add '---------------------'
    Wrap "Log.txt ends without X-Plane's normal shutdown messages, so X-Plane crashed, froze, or was closed with Task Manager. The last lines it wrote:"
    foreach ($l in ($LogLines | Where-Object { $_.Trim() } | Select-Object -Last 6)) { Add ("      " + ($(if ($l.Length -gt 110) { $l.Substring(0, 110) } else { $l }))) }
    Wrap "If this keeps happening, send this report and Log.txt with your question on the forums."
    Add ''
}

Add '-- end of report --'
$name = 'Flight_Report_' + ([IO.Path]::GetFileNameWithoutExtension($Csv) -replace '^session_', '') + '.txt'
$out = if ($OutFile) { $OutFile } else { Join-Path $OutDir $name }
$R | Set-Content -LiteralPath $out -Encoding ASCII
Write-Host ""
foreach ($s in $sum) { Write-Host $s }
Write-Host ""
Write-Host "Full report: $out" -ForegroundColor Cyan
if (-not $NoOpen) { try { Start-Process notepad.exe -ArgumentList "`"$out`"" } catch { } }
