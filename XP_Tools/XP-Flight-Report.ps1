<#
  XP-Flight-Report.ps1
  --------------------
  After-flight report: reads the newest XPLoadMonitor session log and X-Plane's Log.txt and
  explains, in plain English, how the flight went and what caused any pauses or stutters.

  REPORT ONLY: it never changes anything.

  Writes:  <X-Plane>\XP_Tools\Reports\Flight_Report_<session>.txt  and  .html (the browser version,
           which it opens; Notepad if no browser can open it)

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
$Tagline = 'A flight data recorder for X-Plane 12 performance.'
function HM([double]$t) { if ($sessionStart) { return $sessionStart.AddSeconds($t).ToString('HH:mm') }; return ("{0:N0} min in" -f ($t / 60)) }
function PosAlt([double]$t) { $near = $hb | Sort-Object { [Math]::Abs($_.t - $t) } | Select-Object -First 1; if (-not $near) { return 0 }; return (Num $near.alt_ft) }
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
# The text report is written in sections, then put together in reading order at the end (2026-12-06 redesign:
# AT A GLANCE first, then your marks and pauses, then the details).
$Secs = [ordered]@{}
function Sec([string]$n) { $script:R = New-Object System.Collections.Generic.List[string]; $Secs[$n] = $script:R }
Sec 'head'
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
Add $Tagline
Add ("Flight log:  {0}" -f [IO.Path]::GetFileName($Csv))
if ($sessionStart) { Add ("Started:     {0}   length: {1:N0} min" -f $sessionStart.ToString('yyyy-MM-dd HH:mm'), ($quitT / 60)) }
if ($aircraft)  { Add ("Aircraft:    $aircraft" + $(if ($acFormat) { "  ($acFormat)" } else { '' })) }
if ($xpVer)     { Add "X-Plane:     $xpVer" }
if ($gpu)       { Add ("Graphics:    $gpu" + $(if ($driver) { "  (driver $driver)" } else { '' })) }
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
Sec 'headlines'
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
Sec 'phase'
Add 'FRAME RATE BY PHASE'
Add '-------------------'
$phFps = [ordered]@{}; foreach ($name in $phases.Keys) { if ($phases[$name].Count) { $phFps[$name] = Fps $phases[$name] } }
$phScale = [Math]::Max(1.0, (@($phFps.Values) + @($wholeFps) | Measure-Object -Maximum).Maximum)
$lowPh = ''; $lowFps = 0
foreach ($name in $phFps.Keys) { if ($phases[$name].Count -ge 3 -and (-not $lowPh -or $phFps[$name] -lt $lowFps)) { $lowPh = $name; $lowFps = $phFps[$name] } }
foreach ($name in $phFps.Keys) {
    $n = [int][Math]::Round(30 * $phFps[$name] / $phScale)
    Add ("   {0,-12} {1,4:N0} FPS  {2,-30}  {3,3:N0} min{4}" -f $name, $phFps[$name], ('#' * $n), (Mins $phases[$name]), $(if ($name -eq $lowPh -and $lowFps -lt 0.8 * $wholeFps) { '   <- lowest' } else { '' }))
}
Add ("   {0,-12} {1,4:N0} FPS" -f 'Whole flight', $wholeFps)
if (-not $landed) { Add "   (The log ends in the air, so there's no approach or taxi-in.)" }
Add ''

Sec 'light'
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

Sec 'held'
$heldRows = New-Object System.Collections.Generic.List[object]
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
        if ($capFps -gt 0 -and $capShare -ge 0.7) { $heldRows.Add([pscustomobject]@{ name = $name; fps = (Fps $list); cap = $true; pct = (100 * $capShare); why = ("held at the {0:N0} FPS cap" -f $capFps) }); Add ("   {0,-12} {1,5:N0} FPS   held at your {2:N0} FPS limit {3:N0}% of the time - neither part was the limit" -f $name, (Fps $list), $capFps, (100 * $capShare)); continue }
        $sh = GpuShare $free; if ($sh -lt 0) { continue }
        $heldRows.Add([pscustomobject]@{ name = $name; fps = (Fps $list); cap = $false; pct = [Math]::Min(100.0, 100 * $sh); why = (LimitText $sh) })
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
Sec 'pauses'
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

Sec 'marks'
$markInfo = New-Object System.Collections.Generic.List[object]
function MkNote([string]$t) { Wrap $t '   - ' '     '; $mkCur.Add($t) }
if ($marks.Count) {
    Add 'YOUR MARKS'
    Add '----------'
    Wrap "You chose 'Mark this moment' at these times. For each one, this is what the recording shows for the minute before you pressed it."
    $mkN = 0
    foreach ($mk in $marks) {
        $mkN++; $mkT = $mk.t; $mkFound = $false; $mkCur = New-Object System.Collections.Generic.List[string]; $mkFps = -1
        Add ("Mark {0}: {1}, {2}" -f $mkN, (Clock $mkT), (PosText $mkT))
        foreach ($p in $realPauses) {
            if ($p.ev.e -ge $mkT - 60 -and $p.ev.s -le $mkT + 2) { MkNote ("A {0:N1} s pause at {1}. {2}" -f $p.ev.dur, (Clock $p.ev.s), $p.text); $mkFound = $true }
        }
        $mkHit = @($slow | Where-Object { $_.t -ge $mkT - 30 -and $_.t -le $mkT + 2 -and (Num $_.frame_ms) -lt 1000 })
        if ($mkHit.Count) {
            $mkWorst = (@($mkHit | ForEach-Object { Num $_.frame_ms }) | Measure-Object -Maximum).Maximum
            MkNote ("{0} short {1} in the 30 seconds before, the worst {2:N2} s." -f $mkHit.Count, $(if ($mkHit.Count -eq 1) { 'hitch' } else { 'hitches' }), ($mkWorst / 1000.0)); $mkFound = $true
        }
        $mkHb = @($hb2 | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
        if ($mkHb.Count) {
            $mkFps = Fps $mkHb
            if ($wholeFps -gt 0 -and $mkFps -lt 0.75 * $wholeFps) { MkNote ("Frame rate dropped to {0:N0} FPS (this flight's average was {1:N0})." -f $mkFps, $wholeFps); $mkFound = $true }
            else { MkNote ("Frame rate {0:N0} FPS (this flight's average was {1:N0})." -f $mkFps, $wholeFps) }
        }
        # compare the 20 s before the press with the few minutes before that (heartbeats are 10 s apart)
        $mkNow  = @($hb2 | Where-Object { $_.t -ge $mkT - 20 -and $_.t -le $mkT + 5 })
        $mkBase = @($hb2 | Where-Object { $_.t -ge $mkT - 360 -and $_.t -lt $mkT - 60 })
        if ($mkNow.Count -and $mkBase.Count -ge 6) {
            $mkDip = $false
            $mkBaseFps = Fps $mkBase
            $mkLow = (@($mkNow | ForEach-Object { $mkMs = Num $_.frame_ms; if ($mkMs -gt 0) { 1000.0 / $mkMs } else { 0 } }) | Measure-Object -Minimum).Minimum
            if ($mkBaseFps -gt 0 -and $mkLow -lt 0.9 * $mkBaseFps) {
                MkNote ("Frame rate dipped to {0:N0} FPS just before you pressed - {1:N0}% below the few minutes before ({2:N0} FPS)." -f $mkLow, (100.0 * (1 - $mkLow / $mkBaseFps)), $mkBaseFps)
                $mkDip = $true
            }
            $mkMaxNow = (@($mkNow | ForEach-Object { Num ((KV $_.detail)['max_ms']) }) | Measure-Object -Maximum).Maximum
            $mkBaseMax = @($mkBase | ForEach-Object { Num ((KV $_.detail)['max_ms']) } | Where-Object { $_ -gt 0 } | Sort-Object)
            if ($mkMaxNow -gt 0 -and $mkBaseMax.Count -ge 6 -and $mkMaxNow -lt 100) {
                $mkMed = $mkBaseMax[[int][Math]::Floor($mkBaseMax.Count / 2)]
                if ($mkMaxNow -ge 55 -and $mkMaxNow -ge 1.3 * $mkMed) {
                    MkNote ("The slowest frame just before you pressed took {0:N2} s, against about {1:N2} s normally on this part of the flight - a small stutter you can feel, but too short for the slow-frame log." -f ($mkMaxNow / 1000.0), ($mkMed / 1000.0))
                    $mkDip = $true
                }
            }
            if ($mkDip) {
                $mkFound = $true
                $mkScenNear = @($dsf | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
                if (-not $mkScenNear.Count) { MkNote "Nothing was loading, so the view itself got harder to draw - usually flying into or out of cloud, a busy city, or lots of objects coming into view." }
            }
        }
        $mkScen = @($dsf | Where-Object { $_.t -ge $mkT - 60 -and $_.t -le $mkT + 5 })
        if ($mkScen.Count) {
            MkNote ("X-Plane was loading scenery: {0} tile{1} from {2}." -f $mkScen.Count, $(if ($mkScen.Count -eq 1) { '' } else { 's' }), ((@($mkScen | ForEach-Object pack | Select-Object -Unique) | Select-Object -First 4) -join ', ')); $mkFound = $true
        }
        $mkMem = @($mem | Where-Object { [Math]::Abs($_.t - $mkT) -le 30 } | Sort-Object { [Math]::Abs($_.t - $mkT) } | Select-Object -First 1)
        if ($mkMem.Count) {
            $mk2 = KV $mkMem[0].detail; $mkU = Num $mk2['vram_used_mb']; $mkB = Num $mk2['vram_budget_mb']
            if ($mkU -gt 0 -and $mkB -gt 0) {
                $mkPct = 100.0 * $mkU / $mkB
                if ($mkPct -ge 75) { MkNote ("Video memory was {0:N0}% full - {1}." -f $mkPct, $(if ($mkPct -ge 90) { 'at the limit' } else { 'getting close' })); $mkFound = $true }
            }
        }
        if (WeatherAt ($mkT - 60) ($mkT + 3)) { MkNote "X-Plane downloaded new real-world weather in this minute."; $mkFound = $true }
        foreach ($q in $squeezes) {
            $qe = if ($q.e) { $q.e } else { $q.s + 30 }
            if ($qe -ge $mkT - 60 -and $q.s -le $mkT + 5) { MkNote "X-Plane was short of texture memory and had lowered texture sharpness (textures may have looked blurry)."; $mkFound = $true; break }
        }
        if (-not $mkFound) { MkNote "Nothing unusual was recorded - frame rate and frame times were normal for this part of the flight, so if you saw a stutter here it was very brief." }
        $markInfo.Add([pscustomobject]@{ n = $mkN; t = $mkT; fps = $mkFps; alt = (PosAlt $mkT); notes = $mkCur.ToArray() })
    }
    Add ''
}

Sec 'bursts'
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

Sec 'collapse'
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

Sec 'rhythm'
if ($rhythm) {
    Add 'REPEATING STUTTER'
    Add '-----------------'
    Wrap ("{0} stutters came at a steady rhythm, about every {1:N0} seconds. Scenery doesn't do that; a plugin doing a job on a timer does." -f $rhythm.count, $rhythm.period)
    Wrap "What to do: use Safe Mode to fly once without add-on plugins. If the rhythm disappears, put plugins back a few at a time to find the one responsible."
    Add ''
}

# ----- memory -----
Sec 'memory'
Add 'MEMORY'
Add '------'
if ($vPeak) {
    $level = if ($vPct -ge 90) { 'AT THE LIMIT - X-Plane may lower texture quality or stutter here. Lower the texture quality setting, or turn off heavy scenery for this area.' }
             elseif ($vPct -ge 75) { 'getting close - adding heavy scenery here (for example a city or airport pack) could push it over.' }
             else { 'fine.' }
    $vn = [int][Math]::Round(34 * [Math]::Min(100.0, $vPct) / 100.0)
    Add ("   Video memory  [{0}{1}]  {2:N0}%   (75% = close, 90% = limit)" -f ('#' * $vn), ('.' * (34 - $vn)), $vPct)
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
Sec 'weather'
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
Sec 'gfx'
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
Sec 'checks'
Add 'GRAPHICS CHECKS'
Add '---------------'
if ($driver) { Wrap "Graphics driver version: $driver. If you get crashes that mention 'device loss', updating the driver is Laminar's first recommendation." }
if ($oddLayers.Count) {
    Wrap ("Extra software is hooked into X-Plane's graphics: {0}. Overlays and injectors (screen recorders, FPS counters, ReShade, tuning tools) are a common cause of 'device loss' crashes and stutters - try closing them before flying." -f ($oddLayers -join ', '))
} elseif ($layers.Count) { Wrap "No unusual graphics add-ons hooked into X-Plane." }
Add ''

Sec 'ended1'
if ($crashes.Count -and $ending -ne 'abrupt') {
    Add 'HOW THE SESSION ENDED'
    Add '---------------------'
    foreach ($c in $crashes) { Wrap ("X-Plane registered a crash at {0}, {1}. Pauses right after it are X-Plane's crash screen, not a fault." -f (Clock $c.t), (PosText $c.t)) }
    if ($ending -eq 'normal') { Wrap "X-Plane was then closed normally." }
    Add ''
}
Sec 'ended2'
if ($ending -eq 'abrupt') {
    Add 'HOW THE SESSION ENDED'
    Add '---------------------'
    Wrap "Log.txt ends without X-Plane's normal shutdown messages, so X-Plane crashed, froze, or was closed with Task Manager. The last lines it wrote:"
    foreach ($l in ($LogLines | Where-Object { $_.Trim() } | Select-Object -Last 6)) { Add ("      " + ($(if ($l.Length -gt 110) { $l.Substring(0, 110) } else { $l }))) }
    Wrap "If this keeps happening, send this report and Log.txt with your question on the forums."
    Add ''
}

Sec 'ask'
# ----- ask for help (2026-12-05): a short, paste-ready summary for a forum post or an AI -----
# No Windows user name, computer name or folder paths go in here.
Add 'ASK FOR HELP - copy everything from here to the end into a forum post or an AI'
Add '-------------------------------------------------------------------------------'
$ah = New-Object System.Collections.Generic.List[string]
function AH([string]$s) { $ah.Add($s) }
# PC (read from Windows when the report is made - the same PC that flew, unless you copied the files elsewhere)
$cpuName = ''; $ramGb = 0; $winName = ''
try { $cpuName = ((Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1).Name -replace '\s+', ' ').Trim() } catch { }
try { $ramGb = [Math]::Round((Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).TotalPhysicalMemory / 1GB) } catch { }
try { $os = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop; $winName = ($os.Caption -replace '^Microsoft ', '') + ' (build ' + $os.BuildNumber + ')' } catch { }
$vramGb = 0; if ($gpuRow.Count) { $vk = KV ($gpuRow[0].detail -replace '^gpu=.*? dedicated_vram_mb=', 'dedicated_vram_mb='); $vramGb = [Math]::Round((Num $vk['dedicated_vram_mb']) / 1024) }
$pcParts = @()
if ($cpuName) { $pcParts += $cpuName }
if ($ramGb -gt 0) { $pcParts += "$ramGb GB RAM" }
if ($gpu) { $pcParts += ($gpu + $(if ($vramGb -gt 0) { " ($vramGb GB)" } else { '' })) }
if ($screenRes) { $pcParts += "screen $screenRes" }
if ($winName) { $pcParts += $winName }
if ($pcParts.Count) { AH ("PC: " + ($pcParts -join ', ')) }
$xpLine = "X-Plane: " + $(if ($xpVer) { $xpVer } else { 'version unknown' })
if ($driver) { $xpLine += ", graphics driver $driver" }
if (Get-Variable -Name capFps -ErrorAction SilentlyContinue) { if ($capFps -gt 0) { $xpLine += (", frame rate capped at about {0:N0} FPS" -f $capFps) } }
AH $xpLine
if ($gfxStart) {
    $short = [ordered]@{ 'tex_res_04' = 'textures'; 'MSAA' = 'MSAA'; 'FXAA' = 'FXAA'; 'FSR_04' = 'FSR'; 'SSAO_04' = 'ambient occlusion'; 'shadow_quality_04' = 'shadows';
        'clouds_02' = 'clouds'; 'draw_3d_04' = 'world objects'; 'draw_distance04' = 'draw distance'; 'vegetation_quality_04' = 'vegetation'; 'vegetation_3d' = '3D vegetation' }
    $g = @(); foreach ($key in $short.Keys) { if ($gfxStart.Contains($key)) { $v = $gfxStart[$key]; if ($key -eq 'FSR_04' -and $v -eq '0') { $v = 'off' } elseif ($key -in @('FXAA', 'vegetation_3d')) { $v = $(if ($v -eq '0') { 'off' } else { 'on' }) }; $g += "$($short[$key]) $v" } }
    AH ("Graphics settings (X-Plane's own levels): " + ($g -join ', '))
}
# aircraft and route
$dep = ''; $arr = ''
$aptRows = @($rows | Where-Object { $_.event -eq 'PREDICTED_LOAD' -and $_.detail -match '^(\S+) airport dist=([\d.]+)' })
if ($aptRows.Count) {
    $t0 = $aptRows[0].t; $best = 99.0
    foreach ($a in $aptRows) { if ($a.t -gt $t0 + 60) { break }; if ($a.detail -match '^(\S+) airport dist=([\d.]+)') { $d = Num $Matches[2]; if ($d -lt $best) { $best = $d; $dep = $Matches[1] } } }
    if ($landed -and -not $stillRunning) {
        $low = @($aptRows | Where-Object { $_.t -gt $hb2[$peakI].t -and (Num $_.alt_ft) -lt 5000 })
        if ($low.Count -and $low[-1].detail -match '^(\S+) airport') { $arr = $Matches[1] }
    }
}
$acName = if ($aircraft) { [IO.Path]::GetFileNameWithoutExtension($aircraft) } else { 'unknown aircraft' }
$route = if ($dep -and $arr -and $dep -ne $arr) { "$dep to $arr" } elseif ($dep) { "from $dep" } else { 'route unknown' }
$flightMin = [Math]::Round(($quitT - $flightStart) / 60)
AH ("Flight: {0}, {1}, about {2} minutes, cruise {3:N0} ft{4}" -f $acName, $route, $flightMin, $top, $(if ($Live) { ' (report made during the flight)' } else { '' }))
# frame rate in one line
$ph = @(); foreach ($name in $phases.Keys) { if ($phases[$name].Count) { $ph += ("{0} {1:N0}" -f $name.ToLower(), (Fps $phases[$name])) } }
AH ("Frame rate (FPS): whole flight {0:N0}; {1}" -f $wholeFps, ($ph -join ', '))
if ($vPeak) { AH ("Video memory: peak {0:N0}% of what X-Plane could use, at {1}{2}" -f $vPct, (Clock $vPeak.t), $(if ($squeezes.Count) { "; X-Plane lowered texture sharpness $($squeezes.Count) time(s) to cope" } else { '' })) }
# what happened
AH ''
AH 'What happened:'
function Clip([string]$t, [int]$max) {   # shorten at a word, and drop pointers to sections that aren't pasted
    $t = $t -replace "\s*[-;]?\s*[Ss]ee '[^']+'( below)?\.?", '.' -replace ' - see below', '' -replace '; it is explained below', '' -replace '\.\.$', '.'
    if ($t.Length -le $max) { return $t }
    $cut = $t.Substring(0, $max); $sp = $cut.LastIndexOf(' '); if ($sp -gt $max / 2) { $cut = $cut.Substring(0, $sp) }
    return $cut.TrimEnd(',', ';', ' ') + '...'
}
foreach ($s in $sum) { if ($s -like 'You marked *') { continue }; AH ("- " + (Clip $s 220)) }   # marks are listed one by one below
$mi = 0
foreach ($mk in $marks) {
    $mi++; if ($mi -gt 8) { AH ("- ...and {0} more marked moments (see YOUR MARKS)" -f ($marks.Count - 8)); break }
    $near = @($hb2 | Where-Object { $_.t -le $mk.t + 5 } | Select-Object -Last 1)
    $mf = if ($near.Count -and (Num $near[0].frame_ms) -gt 0) { 1000.0 / (Num $near[0].frame_ms) } else { 0 }
    $loads = @($dsf | Where-Object { $_.t -ge $mk.t - 60 -and $_.t -le $mk.t + 5 })
    $packsNear = @($loads | ForEach-Object { $_.pack } | Select-Object -Unique)
    $extra = if ($loads.Count) { "; scenery loading just before: " + (($packsNear | Select-Object -First 3) -join ', ') } else { '' }
    AH ("- Mark {0} at {1}, {2}: {3:N0} FPS{4}" -f $mi, (Clock $mk.t), (PosText $mk.t), $mf, $extra)
}
$worst = @($problemPauses | Sort-Object { $_.ev.dur } -Descending | Select-Object -First 3)
foreach ($p in $worst) { $w = Clip $p.text 170; AH ("- Pause {0:N1} s at {1}: {2}" -f $p.ev.dur, (Clock $p.ev.s), $w) }
# what the tool ruled out
$ok = @()
if ($problemPauses.Count -eq 0) { $ok += 'no freezes of a second or more' }
if (-not @($problemPauses | Where-Object { $_.cat -eq 'Plugin' }).Count) { $ok += 'no plugin caused a freeze' }
if ($vPeak -and $vPct -lt 75 -and -not $squeezes.Count) { $ok += 'video memory was not the problem' }   # same 75% line as the headline
if ($layers.Count -and -not $oddLayers.Count) { $ok += 'no overlays or injectors hooked into the graphics' }
if (-not $crashes.Count -and $ending -ne 'abrupt' -and -not $hung) { $ok += 'no crash' }
if ($ok.Count) { AH ("Already ruled out by the troubleshooter: " + ($ok -join '; ')) }
# add-ons: scenery packs that loaded along this route, in X-Plane's load order, plus a count of the rest
$order = @{}; $enabledCustom = 0
foreach ($l in $LogLines) { if ($l -match '^\s*(\d+) Custom Scenery/(.+?)/(\s*\(disabled\))?\s*$') { if (-not $Matches[3]) { $order[$Matches[2]] = [int]$Matches[1]; $enabledCustom++ } } }
$used = @($dsf | Where-Object { $_.pack -notlike "X-Plane's own*" } | ForEach-Object { $_.pack } | Select-Object -Unique)
foreach ($ap in @($dep, $arr)) { if ($ap) { foreach ($k in $order.Keys) { if ($k -match "(^|[^A-Za-z0-9])$ap([^A-Za-z0-9]|$)" -and $used -notcontains $k) { $used += $k } } } }
function PackKind([string]$n) {
    if ($n -match '(?i)forest|tree|vegetation') { return 'forests' }
    if ($n -match '(?i)overlay|landmark') { return 'overlay' }
    if ($n -match '(?i)ortho|^z_?photo|^zPhoto') { return 'ortho' }
    if ($n -match '(?i)mesh|^zzz|uhd|terrain') { return 'mesh' }
    if ($n -match '(?i)simheaven|x-world|overlay|osm|autogen|roads|city') { return 'overlay' }
    if ($n -match '(?i)airport|^[A-Z]{4}\b|_[A-Z]{4}[-_ ]|\b[A-Z]{4}\b') { return 'airport' }
    return 'other'
}
if ($used.Count) {
    AH ''
    AH 'Scenery packs that loaded along this route (X-Plane load order; lower number = higher priority):'
    foreach ($pk in @($used | Sort-Object { if ($order.ContainsKey($_)) { $order[$_] } else { 9999 } })) {
        $idx = if ($order.ContainsKey($pk)) { '{0,3}' -f $order[$pk] } else { '  ?' }
        AH ("  {0}  {1}  [{2}]" -f $idx, $pk, (PackKind $pk))
    }
    $rest = $enabledCustom - @($used | Where-Object { $order.ContainsKey($_) }).Count
    if ($rest -gt 0) { AH ("  ...and $rest other enabled Custom Scenery packs") }
}
if ($plugins.Count) { AH ("Plugins loaded: " + ((@($plugins | Select-Object -Unique) | Sort-Object) -join ', ')) }
# latest Install Check findings, if it has been run
# (2026-12-16) Findings that no longer match THIS flight are left out, with a note saying why: a scenery pack
# the finding names was installed but not turned on for this flight (Log.txt's scenery list - X-Plane rewrites
# scenery_packs.ini at every start, so its file time can't tell us anything), or a folder it names is gone.
# The check's date AND time are shown, so a check from earlier the same day is easy to spot.
$icDir = Join-Path $XPRoot 'XP_Tools'
$ic = @(Get-ChildItem -LiteralPath $icDir -Filter 'Install_Check_*.txt' -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1)
if ($ic.Count) {
    $icWhen = $ic[0].LastWriteTime.ToString('yyyy-MM-dd HH:mm')
    $icAll = @(Get-Content -LiteralPath $ic[0].FullName -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\d+\. \[(PROBLEM|WARNING)\] ' } | ForEach-Object { $_ -replace '^\d+\. ', '' })
    # scenery packs turned on for this flight: Log.txt's list; scenery_packs.ini now if Log.txt had none
    $icOn = $order
    if ($icOn.Count -eq 0) {
        $icOn = @{}
        $spi = Join-Path $XPRoot 'Custom Scenery\scenery_packs.ini'
        foreach ($l in @(Get-Content -LiteralPath $spi -ErrorAction SilentlyContinue)) { if ($l -match '^SCENERY_PACK Custom Scenery/(.+?)/?\s*$') { $icOn[$Matches[1]] = 1 } }
    }
    $icLines = @(); $icGone = @()
    foreach ($il in $icAll) {
        $why = @()
        if ($il -match '^\[(PROBLEM|WARNING)\] ([^:]+): (.+)$') {
            $icArea = $Matches[2]
            $icNames = @(($Matches[3] -replace '\s*\.\.\. and \d+ more$', '') -split ',\s*' | Where-Object { $_ })
            if ($icArea -match '^Scenery' -and $icOn.Count) {
                foreach ($nm in $icNames) {
                    if ($nm -notmatch '[\\/*]' -and -not $icOn.ContainsKey($nm) -and (Test-Path -LiteralPath (Join-Path $XPRoot "Custom Scenery\$nm"))) { $why += "$nm was turned off for this flight" }
                }
            } elseif ($icNames.Count -eq 1 -and $icNames[0] -match '^(Aircraft|Custom Scenery|Resources)[\\/]' -and -not (Test-Path -LiteralPath (Join-Path $XPRoot $icNames[0]))) {
                $why += "$($icNames[0]) is no longer there"
            }
        }
        if ($why.Count) { $icGone += ($why -join ', ') } else { $icLines += $il }
    }
    if ($icLines.Count) {
        AH ("Install Check ({0}) found:" -f $icWhen)
        if ($sessionStart -and ($sessionStart - $ic[0].LastWriteTime).TotalDays -gt 3) { AH "  (that check is older than this flight - run Install Check again for current results)" }
        foreach ($il in ($icLines | Select-Object -First 6)) { AH ("  " + $il) }
        if ($icLines.Count -gt 6) { AH ("  ...and {0} more" -f ($icLines.Count - 6)) }
    } elseif ($icGone.Count) { AH ("Install Check ({0}): nothing it found still applies to this flight." -f $icWhen) }
    else { AH ("Install Check ({0}) found no problems or warnings." -f $icWhen) }
    if ($icGone.Count) { AH ("  No longer applies, left out: " + ($icGone -join '; ') + '.') }
}
AH ''
AH ("Made by X-Plane Troubleshooter " + $(if ($pluginVer) { ($pluginVer -replace '^XPLoadMonitor ', '') } else { '' }) + " - https://github.com/Medic423/xplane-troubleshooter")
foreach ($l in $ah) { Add $l }

# ----- plugins (2026-12-06): what loaded, what failed, and which ones X-Plane was inside during pauses -----
# From Log.txt ("Loaded: <path>.xpl (<signature>).") and the stall detective's plugin= samples.
# Per-plugin frame-rate cost isn't something an outside tool can measure; X-Plane's Plugin Admin shows it.
$plugInfo = New-Object System.Collections.Generic.List[object]
function PlugFromPath([string]$p) {
    $p = $p -replace '\\', '/'
    if ($p -match '(?i)Resources/plugins/([^/]+)/') { return [pscustomobject]@{ name = $Matches[1]; kind = 'x'; where = '' } }
    if ($p -match '(?i)Resources/plugins/([^/]+?)(_64)?\.xpl') { return [pscustomobject]@{ name = $Matches[1]; kind = 'x'; where = '' } }
    if ($p -match '(?i)Custom Scenery/([^/]+)/plugins/([^/]+)/') { return [pscustomobject]@{ name = $Matches[2]; kind = 'scenery'; where = $Matches[1] } }
    if ($p -match '(?i)Aircraft/(?:.+/)?([^/]+)/plugins/([^/]+)/') { return [pscustomobject]@{ name = $Matches[2]; kind = 'aircraft'; where = $Matches[1] } }
    return $null
}
foreach ($l in $LogLines) {
    $pp = $null; $bad = $false
    if ($l -match '^Loaded: (.+?\.xpl)\b') { $pp = PlugFromPath $Matches[1] }
    elseif ($l -match '(?i)\.xpl' -and $l -match '(?i)(error|fail|unable|could not|couldn''t|not loaded)') { $m = [regex]::Match($l, '(?i)[^\s"'']*\.xpl'); if ($m.Success) { $pp = PlugFromPath $m.Value; $bad = $true } }
    if (-not $pp -or $pp.name -match '^(?i)(PluginAdmin)$') { continue }
    $have = @($plugInfo | Where-Object { $_.name -eq $pp.name -and $_.where -eq $pp.where })
    if ($have.Count) { if ($bad) { $have[0].failed = $true } elseif (-not $bad) { $have[0].loaded = $true }; continue }
    $plugInfo.Add([pscustomobject]@{ name = $pp.name; kind = $pp.kind; where = $pp.where; loaded = (-not $bad); failed = $bad; main = 0; seen = 0 })
}
function PlugKey([string]$n) { return (($n -replace '_\(aircraft_plugin\)$', '' -replace '[_\s]+', ' ').Trim().ToLowerInvariant()) }
foreach ($p in $realPauses) {
    if ($p.cat -in @('Loading', 'Quitting')) { continue }
    $k = $p.ev.k; if (-not $k -or -not $k['plugin'] -or $k['plugin'] -eq 'none') { continue }
    $tot = [Math]::Max(1, [int]$k['samples'])
    foreach ($part in ($k['plugin'] -split ';')) {
        $i = $part.LastIndexOf(':'); if ($i -le 0) { continue }
        $pk = PlugKey $part.Substring(0, $i); $share = [int]$part.Substring($i + 1) / $tot
        foreach ($pi in $plugInfo) { if ((PlugKey $pi.name) -eq $pk) { if ($share -ge 0.5) { $pi.main++ } elseif ($share -ge 0.2) { $pi.seen++ } } }
    }
}
$plugFailed = @($plugInfo | Where-Object { $_.failed -and -not $_.loaded })
$plugMain = @($plugInfo | Where-Object { $_.main -gt 0 })
$plugLoadedN = @($plugInfo | Where-Object { $_.loaded }).Count
$plugVerdict = ''; $plugTag = 'OK'
if (-not $logOk) { $plugVerdict = ''; $plugTag = '' }
elseif ($plugFailed.Count) { $plugTag = 'WARN'; $plugVerdict = ("{0} plugin{1} failed to load: {2}" -f $plugFailed.Count, $(if ($plugFailed.Count -eq 1) { '' } else { 's' }), (($plugFailed | ForEach-Object name) -join ', ')) }
elseif ($plugMain.Count) { $plugTag = 'NOTE'; $plugVerdict = ("All {0} plugins loaded; X-Plane was inside {1} during a pause" -f $plugLoadedN, (($plugMain | ForEach-Object name) -join ', ')) }
else { $plugVerdict = ("All {0} plugins loaded; none caused a pause" -f $plugLoadedN) }
function PlugNote($pi) {
    $n = @()
    if ($pi.name -match '^(?i)XPLoadMonitor$') { $n += 'this troubleshooter' }
    if ($pi.kind -eq 'aircraft') { $n += "comes with the aircraft ($($pi.where))" }
    if ($pi.kind -eq 'scenery') { $n += "comes with $($pi.where)" }
    return ($n -join '; ')
}
Sec 'plugins'
if ($plugInfo.Count) {
    Add 'PLUGINS'
    Add '-------'
    Add ("   {0,-4} {1}" -f $plugTag, $plugVerdict)
    Add ''
    Add ("   {0,-26} {1,-8} {2,-9} {3}" -f 'Plugin', 'Status', 'In pauses', 'Note')
    foreach ($pi in @($plugInfo | Sort-Object @{ e = { @('x', 'aircraft', 'scenery').IndexOf($_.kind) } }, name)) {
        $st = if ($pi.failed -and -not $pi.loaded) { 'FAILED' } else { 'OK' }
        $nm = if ($pi.name.Length -gt 26) { $pi.name.Substring(0, 25) + '~' } else { $pi.name }
        $nt = PlugNote $pi; if ($nt.Length -gt 40) { $nt = $nt.Substring(0, 39) + '~' }
        Add ("   {0,-26} {1,-8} {2,-9} {3}" -f $nm, $st, $(if ($pi.main) { "$($pi.main) (main)" } else { "$($pi.seen)" }), $nt)
    }
    Wrap "'In pauses' counts the pauses of a second or more where the stall detective found X-Plane busy inside that plugin ('main' = most of the pause). Short hitches are too brief for it to look at."
    Wrap "Want each plugin's frame-rate cost? X-Plane measures that itself: Plugins > Plugin Admin > Performance tab, while you fly. For a sure answer, fly the same route once in Safe Mode (Troubleshooter menu, option 7) and compare the two reports."
    if ($plugFailed.Count) { Wrap "A plugin that failed to load usually needs updating for your version of X-Plane, or is missing a file it needs. Check its download page, or run the Install Check." }
    Add ''
}

# ----- AT A GLANCE (2026-12-06): one box at the top of the text report -----
$capNow = 0; if (Get-Variable -Name capFps -ErrorAction SilentlyContinue) { $capNow = $capFps }
$glance = New-Object System.Collections.Generic.List[object]
function G([string]$tag, [string]$text) { $glance.Add([pscustomobject]@{ tag = $tag; text = $text }) }
if ($ending -eq 'abrupt' -or $hung) { G 'WARN' 'The session did not end normally - X-Plane froze or crashed (see the end)' }
foreach ($c in $crashes) { G 'WARN' ("The aircraft crashed at {0}" -f (HM $c.t)) }
if ($problemPauses.Count -eq 0 -and -not $collapse) { G 'OK' 'Smooth flight - no freezes' }
elseif ($problemPauses.Count) { G 'WARN' ("{0} - each one explained under PAUSES" -f $(if ($problemPauses.Count -eq 1) { 'One pause of a second or more' } else { "$($problemPauses.Count) pauses of a second or more" })) }
$fpsText = ("{0:N0} FPS average" -f $wholeFps) + $(if ($capNow -gt 0) { (", held at your {0:N0} FPS cap much of the way" -f $capNow) } else { '' })
G $(if ($overload -or $cpuLow -or $wholeFps -lt 25) { 'WARN' } else { 'OK' }) $fpsText
if ($lowPh) { if ($lowFps -lt 0.8 * $wholeFps) { G 'NOTE' ("Lowest: {0:N0} FPS during {1}" -f $lowFps, $lowPh.ToLower()) } else { G 'OK' ("Steady in every phase (lowest {0:N0} FPS, {1})" -f $lowFps, $lowPh.ToLower()) } }
if ($collapse) { G 'WARN' ("The frame rate collapsed at {0} (see FRAME-RATE COLLAPSE)" -f (HM $collapse.t)) }
if ($overload) { G 'WARN' 'Your graphics settings asked more than the graphics card could give' }
if ($cpuLow) { G 'WARN' 'Low frame rate, and the processor was the limit' }
if ($slowMo.Count -ge 6) { G 'WARN' ("The sim ran in slow motion for {0:N0} min because the frame rate was so low" -f ($slowMoReal / 60)) }
if ($rhythm) { G 'WARN' ("A repeating stutter about every {0:N0} s - the typical sign of a plugin" -f $rhythm.period) }
if ($bursts.Count) { $ws = @($bursts | Where-Object { $_.scen.Count }).Count; G 'NOTE' ("{0} of small hitches{1}" -f $(if ($bursts.Count -eq 1) { 'One burst' } else { "$($bursts.Count) bursts" }), $(if ($ws -eq $bursts.Count) { ' while scenery loaded' } elseif ($ws) { ', some while scenery loaded' } else { '' })) }
if ($vPeak) { G $(if ($vPct -ge 90) { 'WARN' } elseif ($vPct -ge 75) { 'NOTE' } else { 'OK' }) ("Video memory peaked at {0:N0}%{1}" -f $vPct, $(if ($vPct -ge 90) { ' - AT THE LIMIT' } elseif ($vPct -ge 75) { ' - getting close' } else { '' })) }
if ($squeezes.Count) { G 'NOTE' ("X-Plane ran short of texture memory {0} and lowered texture sharpness" -f $(if ($squeezes.Count -eq 1) { 'once' } else { "$($squeezes.Count) times" })) }
if ($plugVerdict) { G $plugTag $plugVerdict }
if ($oddLayers.Count) { G 'NOTE' 'Extra graphics software is hooked into X-Plane (see GRAPHICS CHECKS)' }
if ($acFormat -match 'X-Plane 11') { G 'NOTE' 'You flew the older X-Plane 11 version of this aircraft' }
if ($marks.Count) { G 'MARKS' ("{0} - details just below" -f $marks.Count) }
Sec 'glance'
$boxW = 69
$routeTxt = if ($dep -and $arr -and $dep -ne $arr) { "$dep -> $arr" } elseif ($dep) { "from $dep" } else { '' }
$head2 = (@($routeTxt, $acName) | Where-Object { $_ -and $_ -ne 'unknown aircraft' }) -join '   '
if ($head2) { Add ("   " + $head2) }
Add ('+-- AT A GLANCE ' + ('-' * ($boxW - 17)) + '+')
foreach ($g in $glance) {
    $room = $boxW - 11; $line = ''; $first = $true; $out = New-Object System.Collections.Generic.List[string]
    foreach ($w in ($g.text -split ' ')) { if ($line.Length -and ($line.Length + 1 + $w.Length) -gt $room) { $out.Add($line); $line = $w } elseif ($line.Length) { $line += ' ' + $w } else { $line = $w } }
    if ($line) { $out.Add($line) }
    foreach ($o in $out) { Add ('|  ' + ($(if ($first) { $g.tag } else { '' })).PadRight(7) + $o.PadRight($room) + '|'); $first = $false }
}
Add ('+' + ('-' * ($boxW - 2)) + '+')
Add ''

# ----- put the text report together in reading order -----
$final = New-Object System.Collections.Generic.List[string]
foreach ($sn in @('head', 'glance', 'marks', 'pauses', 'phase', 'light', 'collapse', 'rhythm', 'bursts', 'held', 'memory', 'plugins', 'weather', 'gfx', 'checks', 'ended1', 'ended2', 'ask')) {
    if ($Secs.Contains($sn)) { foreach ($l in $Secs[$sn]) { $final.Add($l) } }
}
$final.Add('')
$final.Add('-- end of report --')
$name = 'Flight_Report_' + ([IO.Path]::GetFileNameWithoutExtension($Csv) -replace '^session_', '') + '.txt'
$out = if ($OutFile) { $OutFile } else { Join-Path $OutDir $name }
$final | Set-Content -LiteralPath $out -Encoding ASCII

# =====================================================================
# THE BROWSER REPORT (2026-12-06): Flight_Report_<session>.html next to the .txt
# One self-contained file: no internet, no scripts from anywhere else. Same facts as the text report.
# =====================================================================
$htmlOut = [IO.Path]::ChangeExtension($out, '.html')
try {
    function E([string]$t) { return [System.Net.WebUtility]::HtmlEncode($t) }
    function F0([double]$v) { return $v.ToString('N0', $Inv) }
    $H = New-Object System.Text.StringBuilder
    function W([string]$t) { [void]$H.Append($t) }
    W '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
    W ('<title>' + (E ("Flight report " + $(if ($routeTxt) { $routeTxt + ' ' } else { '' }) + $(if ($sessionStart) { $sessionStart.ToString('yyyy-MM-dd HH:mm') } else { '' }))) + '</title>')
    W @'
<style>
*{box-sizing:border-box}body{margin:0;background:#EEF1F4;color:#14202C;font-family:"Segoe UI",system-ui,-apple-system,sans-serif;font-size:15px}
a{color:#1F5FBF}.wrap{max-width:1180px;margin:0 auto;padding:24px;display:flex;flex-direction:column;gap:24px}
header.top{background:#14202C;color:#F4F6F8}header.top .wrap{padding:12px 24px;flex-direction:row;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px}
.brand{font-weight:600;font-size:15px}.brand small{display:block;font-weight:400;font-size:12px;color:#A9B6C4;margin-top:2px}
.btn{display:inline-block;border-radius:8px;padding:7px 14px;font-size:13px;font-weight:600;text-decoration:none;border:0;cursor:pointer;font-family:inherit}
.btn.light{background:#26394B;color:#E7ECF1}.btn.blue{background:#2F6FD6;color:#fff}
.hero{display:flex;flex-wrap:wrap;gap:16px;align-items:flex-end;justify-content:space-between}
.hero h1{margin:0;font-size:34px;letter-spacing:.01em}.hero .sub{margin-top:6px;color:#4A5A6A;font-size:14px}
.pill{border-radius:999px;padding:7px 16px;font-weight:600;font-size:14px}.ok{background:#E6F4EA;color:#14532D}.note{background:#FFF4E5;color:#7C3A06}.warn{background:#FDECEC;color:#7F1D1D}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px}
.tile{background:#fff;border-radius:12px;padding:18px}.tile .k{font-size:13px;color:#4A5A6A}.tile .v{font-family:Consolas,"Cascadia Mono",monospace;font-size:34px;font-weight:600;margin-top:4px}.tile .v span{font-size:16px;color:#4A5A6A}.tile .s{font-size:13px;color:#4A5A6A;margin-top:2px}
.tile.note{background:#FFF4E5}.tile.note .k,.tile.note .v,.tile.note .s{color:#7C3A06}.tile.warn{background:#FDECEC}.tile.warn .k,.tile.warn .v,.tile.warn .s{color:#7F1D1D}
.card{background:#fff;border-radius:12px;padding:22px}.card h2{margin:0 0 6px;font-size:22px}.card .lead{margin:0 0 16px;color:#4A5A6A;font-size:14px}
.row2{display:flex;flex-wrap:wrap;gap:24px}.row2>.card{flex:1 1 440px;min-width:0}
.marks{display:grid;grid-template-columns:repeat(auto-fit,minmax(250px,1fr));gap:12px}
.mark{border:1px solid #DCE3EA;border-radius:10px;padding:16px}.mark .h{display:flex;gap:10px;align-items:center;font-weight:600}
.num{width:26px;height:26px;border-radius:50%;background:#C2410C;color:#fff;font-weight:700;font-size:13px;display:flex;align-items:center;justify-content:center;flex:none}
.mark .f{font-family:Consolas,monospace;font-size:22px;margin-top:10px}.mark ul{margin:8px 0 0;padding-left:18px;font-size:14px;line-height:1.5}
.pz{display:flex;gap:12px;align-items:baseline;font-size:14px;padding:6px 0}.pz .t{font-family:Consolas,monospace;width:52px;flex:none}
.tag{border-radius:6px;padding:2px 8px;font-size:12px;font-weight:600;flex:none;background:#E8EDF2;color:#33414F}.tag.note{background:#FFF4E5;color:#7C3A06}.tag.warn{background:#FDECEC;color:#7F1D1D}
svg text{font-family:"Segoe UI",system-ui,sans-serif}
.bar{height:14px;background:#EEF1F4;border-radius:6px;position:relative}.bar>div{height:14px;border-radius:6px}
.hb{display:grid;grid-template-columns:110px 70px 1fr;gap:10px;align-items:center;font-size:14px;padding:5px 0}
table{border-collapse:collapse;width:100%;font-size:14px}th{text-align:left;font-size:12px;color:#4A5A6A;font-weight:600;padding:0 8px 8px 0;border-bottom:1px solid #DCE3EA}td{padding:8px 8px 8px 0;border-bottom:1px solid #EEF1F4}
.chips{display:flex;flex-wrap:wrap;gap:8px;font-size:13px}.chips span{background:#EEF1F4;border-radius:6px;padding:6px 10px}
.tip{margin-top:16px;background:#F5F7F9;border-radius:10px;padding:14px 16px;font-size:14px;line-height:1.55;color:#33414F}
.ask{background:#14202C;color:#E7ECF1;border-radius:12px;padding:22px}.ask h2{margin:0;color:#fff;font-size:22px}.ask p{margin:4px 0 0;font-size:14px;color:#B5C2CF}
.ask pre{margin:16px 0 0;background:#0D161F;border-radius:8px;padding:16px;font-family:Consolas,monospace;font-size:13px;line-height:1.5;white-space:pre-wrap;color:#DCE4EC;max-height:420px;overflow:auto}
footer{font-size:13px;color:#4A5A6A;display:flex;flex-wrap:wrap;gap:8px;justify-content:space-between}
</style></head><body>
'@
    $txtName = [IO.Path]::GetFileName($out)
    W '<header class="top"><div class="wrap"><div class="brand">X-Plane Troubleshooter &middot; Flight report<small>'
    W (E $Tagline)
    W ('</small></div><div><a class="btn light" href="#ask">Ask for help</a> <a class="btn light" href="' + (E $txtName) + '">Text version</a></div></div></header>')
    W '<div class="wrap">'
    # hero
    $heroTitle = if ($dep -and $arr -and $dep -ne $arr) { (E $dep) + ' &rarr; ' + (E $arr) } elseif ($dep) { 'From ' + (E $dep) } else { 'Your flight' }
    $subParts = @()
    if ($sessionStart) { $subParts += $sessionStart.ToString('ddd d MMM yyyy, HH:mm', $InvC) }
    $subParts += ("{0:N0} min" -f (($quitT - $flightStart) / 60))
    if ($acName -and $acName -ne 'unknown aircraft') { $subParts += $acName }
    if ($xpVer) { $subParts += "X-Plane $xpVer" }
    if ($gpu) { $subParts += $gpu }
    if ($ending -eq 'abrupt' -or $hung) { $vClass = 'warn'; $vText = 'Did not end normally' }
    elseif ($crashes.Count) { $vClass = 'warn'; $vText = 'Aircraft crashed' }
    elseif ($problemPauses.Count -eq 0 -and -not $collapse) { $vClass = 'ok'; $vText = 'Smooth flight: no freezes' }
    elseif ($collapse) { $vClass = 'warn'; $vText = 'Frame rate collapsed' }
    else { $vClass = 'warn'; $vText = ("{0} pause{1} of a second or more" -f $problemPauses.Count, $(if ($problemPauses.Count -eq 1) { '' } else { 's' })) }
    if ($Live) { $vText += ' (so far)' }
    W ('<section class="hero"><div><h1>' + $heroTitle + '</h1><div class="sub">' + (E ($subParts -join '  |  ')) + '</div></div><span class="pill ' + $vClass + '">' + (E $vText) + '</span></section>')
    if ($Live) { W '<div class="tip">This report covers your flight up to now. Quit X-Plane and run the Flight report from the Troubleshooter menu for the whole flight, including how it ended.</div>' }
    # tiles
    W '<section class="tiles">'
    $t1s = if ($capNow -gt 0) { ("Capped at {0:N0} much of the way" -f $capNow) } elseif ($overload) { 'Graphics card was the limit' } elseif ($cpuLow) { 'Processor was the limit' } else { 'Whole flight' }
    W ('<div class="tile' + $(if ($wholeFps -lt 25) { ' warn' } else { '' }) + '"><div class="k">Average frame rate</div><div class="v">' + (F0 $wholeFps) + '<span> FPS</span></div><div class="s">' + (E $t1s) + '</div></div>')
    if ($lowPh) { W ('<div class="tile' + $(if ($lowFps -lt 25) { ' warn' } else { '' }) + '"><div class="k">Lowest phase</div><div class="v">' + (F0 $lowFps) + '<span> FPS</span></div><div class="s">' + (E $lowPh) + '</div></div>') }
    $pzRows = @(); $qShown = $false
    foreach ($p in $realPauses) { if ($p.cat -eq 'Quitting') { if ($qShown) { continue }; $qShown = $true }; $pzRows += $p }
    $normalN = @($pzRows | Where-Object { $_.cat -in @('Loading', 'Quitting', 'You') }).Count
    W ('<div class="tile' + $(if ($problemPauses.Count) { ' warn' } else { '' }) + '"><div class="k">Freezes (1 s or more)</div><div class="v">' + $problemPauses.Count + '</div><div class="s">' + $(if ($normalN) { "$normalN normal pause" + $(if ($normalN -eq 1) { '' } else { 's' }) + ': loading, menus, quitting' } else { 'None' }) + '</div></div>')
    if ($vPeak) { $vc = if ($vPct -ge 90) { ' warn' } elseif ($vPct -ge 75) { ' note' } else { '' }; W ('<div class="tile' + $vc + '"><div class="k">Video memory peak</div><div class="v">' + (F0 $vPct) + '%</div><div class="s">' + $(if ($vPct -ge 90) { 'At the limit' } elseif ($vPct -ge 75) { 'Getting close' } else { 'Fine' }) + ', at ' + (E (HM $vPeak.t)) + '</div></div>') }
    W ('<div class="tile"><div class="k">Your marks</div><div class="v">' + $marks.Count + '</div><div class="s">' + $(if ($marks.Count) { 'Details just below' } else { 'Mark a moment from the Plugins menu' }) + '</div></div>')
    W '</section>'
    # anything worth knowing that the tiles don't show (graphics overload, slow motion, a plugin, a crash...)
    $gl2 = @($glance | Where-Object { $_.tag -in @('WARN', 'NOTE') })
    if ($gl2.Count) {
        W '<section class="card"><h2>Worth knowing</h2>'
        foreach ($g in $gl2) { W ('<div class="pz"><span class="tag ' + $(if ($g.tag -eq 'WARN') { 'warn' } else { 'note' }) + '">' + $g.tag + '</span><span>' + (E $g.text) + '</span></div>') }
        W '<p class="lead" style="margin:10px 0 0">Each is explained further down, or in the text version.</p></section>'
    }
    # marks
    if ($markInfo.Count) {
        W '<section class="card"><h2>Your marks</h2><p class="lead">What the recording shows for the minute before each press.</p><div class="marks">'
        foreach ($mi2 in $markInfo) {
            W ('<div class="mark"><div class="h"><span class="num">' + $mi2.n + '</span><span>' + (E (HM $mi2.t)) + ' &middot; ' + $(if ($mi2.alt -gt 50) { (F0 $mi2.alt) + ' ft' } else { 'on the ground' }) + '</span></div>')
            if ($mi2.fps -ge 0) { W ('<div class="f">' + (F0 $mi2.fps) + ' FPS</div>') }
            W '<ul>'; foreach ($nt in $mi2.notes) { W ('<li>' + (E $nt) + '</li>') }; W '</ul></div>'
        }
        W '</div></section>'
    }
    # pauses
    W '<section class="card"><h2>Pauses of a second or more</h2>'
    if (-not $pzRows.Count -and -not $bursts.Count) { W '<p class="lead">None.</p>' }
    foreach ($p in $pzRows) {
        $tg = if ($p.cat -in @('Loading', 'Quitting', 'You')) { @('', 'NORMAL') } elseif ($p.cat -eq 'Crash') { @('warn', 'CRASH') } else { @('warn', $p.cat.ToUpper()) }
        W ('<div class="pz"><span class="t">' + (E (HM $p.ev.s)) + '</span><span class="tag ' + $tg[0] + '">' + $tg[1] + '</span><span>' + (E ("{0:N1} s - {1}" -f $p.ev.dur, $p.text)) + '</span></div>')
    }
    $showB2 = $bursts.ToArray()
    if ($bursts.Count -gt 10) { $showB2 = @($bursts.ToArray() | Sort-Object n -Descending | Select-Object -First 6 | Sort-Object s); W ('<p class="lead" style="margin:8px 0">' + $bursts.Count + ' bursts of small hitches in all; the 6 biggest:</p>') }
    foreach ($b in $showB2) {
        $why = if ($b.scen.Count) { "while scenery loaded (" + ((@($b.scen | ForEach-Object pack | Select-Object -Unique) | Select-Object -First 3) -join ', ') + ")" } elseif (WeatherAt $b.s $b.e) { 'while X-Plane updated the weather' } else { 'nothing in particular was loading' }
        W ('<div class="pz"><span class="t">' + (E (HM $b.s)) + '</span><span class="tag note">HITCHES</span><span>' + (E ("{0} small hitches in {1:N0} s (worst {2:N2} s), {3}." -f $b.n, ($b.e - $b.s), ($b.worst / 1000.0), $why)) + '</span></div>')
    }
    W '</section>'
    # chart: frame rate (30-second buckets) over altitude, with phases, cap, marks and pauses
    $t0 = $hb2[0].t - 10; $t1 = [Math]::Max($hb2[-1].t, $t0 + 60)
    $bk2 = @{}; foreach ($hbx in $hb2) { $bi = [int][Math]::Floor(($hbx.t - $t0) / 30); if (-not $bk2.ContainsKey($bi)) { $bk2[$bi] = New-Object System.Collections.Generic.List[object] }; $bk2[$bi].Add($hbx) }
    $pts = @(); foreach ($bi in @($bk2.Keys | Sort-Object)) { $g2 = $bk2[$bi].ToArray(); $pts += [pscustomobject]@{ t = ($g2 | Measure-Object t -Average).Average; f = (Fps $g2); a = (@($g2 | ForEach-Object { Num $_.alt_ft }) | Measure-Object -Average).Average } }
    $fMax = [Math]::Max(60, [Math]::Ceiling((($pts | Measure-Object f -Maximum).Maximum + 5) / 10) * 10)
    $aMax = [Math]::Max(1000, $top * 1.1)
    $X0 = 44; $X1 = 990; $Y0 = 30; $Y1 = 230
    function CX([double]$t) { return [Math]::Round($X0 + ($X1 - $X0) * ($t - $t0) / ($t1 - $t0), 1) }
    function CY([double]$f) { return [Math]::Round($Y1 - ($Y1 - $Y0) * [Math]::Min($f, $fMax) / $fMax, 1) }
    function CA([double]$a) { return [Math]::Round($Y1 - ($Y1 - $Y0) * [Math]::Max(0, $a) / $aMax, 1) }
    $sv = New-Object System.Text.StringBuilder
    function S([string]$t) { [void]$sv.Append($t) }
    S ('<svg viewBox="0 0 1000 262" width="100%" role="img" aria-label="Frame rate through the flight">')
    $phi = 0
    foreach ($name in $phases.Keys) {
        $lst = @($phases[$name]); if (-not $lst.Count) { continue }
        $xa = CX ($lst[0].t - 10); $xb = CX $lst[-1].t
        S ('<rect x="' + $xa + '" y="' + $Y0 + '" width="' + [Math]::Max(1, $xb - $xa) + '" height="' + ($Y1 - $Y0) + '" fill="' + $(if ($phi % 2) { '#F3F5F8' } else { '#FFFFFF' }) + '"/>')
        if ($xb - $xa -gt 46) { S ('<text x="' + (($xa + $xb) / 2) + '" y="22" font-size="12" text-anchor="middle" fill="#4A5A6A">' + (E $name) + '</text>') }
        $phi++
    }
    $ap = 'M' + (CX $pts[0].t) + ' ' + $Y1; foreach ($pt in $pts) { $ap += ' L' + (CX $pt.t) + ' ' + (CA $pt.a) }; $ap += ' L' + (CX $pts[-1].t) + ' ' + $Y1 + ' Z'
    S ('<path d="' + $ap + '" fill="#DCE6F2" opacity="0.8"/>')
    for ($gv = 0; $gv -le $fMax; $gv += 20) { S ('<line x1="' + $X0 + '" x2="' + $X1 + '" y1="' + (CY $gv) + '" y2="' + (CY $gv) + '" stroke="#E2E7EC"/><text x="' + ($X0 - 6) + '" y="' + ((CY $gv) + 4) + '" font-size="11" text-anchor="end" fill="#6B7A89">' + $gv + '</text>') }
    if ($capNow -gt 0) { S ('<line x1="' + $X0 + '" x2="' + $X1 + '" y1="' + (CY $capNow) + '" y2="' + (CY $capNow) + '" stroke="#6B7A89" stroke-dasharray="5 4"/><text x="' + ($X1 - 4) + '" y="' + ((CY $capNow) - 5) + '" font-size="11" text-anchor="end" fill="#4A5A6A">' + (F0 $capNow) + ' FPS cap</text>') }
    foreach ($p in $pzRows) { if ($p.ev.s -lt $t0 -or $p.ev.s -gt $t1) { continue }; $px = CX $p.ev.s; $col = if ($p.cat -in @('Loading', 'Quitting', 'You')) { '#9AA7B4' } else { '#B91C1C' }; S ('<line x1="' + $px + '" x2="' + $px + '" y1="' + $Y0 + '" y2="' + $Y1 + '" stroke="' + $col + '" stroke-dasharray="3 3"/>') }
    foreach ($b in $(if ($overload -or $cpuLow) { @() } else { $showB2 })) { $bx = CX $b.s; S ('<line x1="' + $bx + '" x2="' + $bx + '" y1="' + $Y0 + '" y2="' + $Y1 + '" stroke="#D97706" stroke-dasharray="2 3"/>') }
    $fp = ''; $fi = 0; foreach ($pt in $pts) { $fp += $(if ($fi) { ' L' } else { 'M' }) + (CX $pt.t) + ' ' + (CY $pt.f); $fi++ }
    S ('<path d="' + $fp + '" fill="none" stroke="#2F6FD6" stroke-width="2.2" stroke-linejoin="round"/>')
    foreach ($mi2 in $markInfo) { $mx = CX $mi2.t; S ('<line x1="' + $mx + '" x2="' + $mx + '" y1="' + ($Y0 + 8) + '" y2="' + $Y1 + '" stroke="#C2410C" stroke-width="1"/><circle cx="' + $mx + '" cy="' + ($Y0 + 8) + '" r="9" fill="#C2410C"/><text x="' + $mx + '" y="' + ($Y0 + 12) + '" font-size="11" font-weight="700" text-anchor="middle" fill="#fff">' + $mi2.n + '</text>') }
    $step = if (($t1 - $t0) -gt 7200) { 1800 } elseif (($t1 - $t0) -gt 2400) { 600 } else { 300 }
    for ($tk = [Math]::Ceiling($t0 / $step) * $step; $tk -le $t1; $tk += $step) { S ('<text x="' + (CX $tk) + '" y="250" font-size="11" text-anchor="middle" fill="#6B7A89">' + (E (HM $tk)) + '</text>') }
    S '</svg>'
    W '<section class="card"><h2>Frame rate through the flight</h2><p class="lead">Blue line: frame rate (30-second averages). Shaded: altitude. Orange pins: your marks. Dashed lines: pauses (grey = normal, red = a freeze) and bursts of small hitches (amber).</p>'
    W $sv.ToString()
    if ($lowPh -and $lowFps -lt 0.8 * $wholeFps) { W ('<p class="lead" style="margin:10px 0 0">The lowest stretch was ' + (E $lowPh.ToLower()) + ' at ' + (F0 $lowFps) + ' FPS, against ' + (F0 $wholeFps) + ' for the whole flight.</p>') }
    W '</section>'
    # what held it back + memory
    W '<div class="row2">'
    if ($heldRows.Count) {
        W '<section class="card"><h2>What held the frame rate back</h2><p class="lead">How busy the graphics card was in each phase (X-Plane''s own estimate).</p>'
        foreach ($hr2 in $heldRows) {
            $bc = if ($hr2.cap) { '#9AA7B4' } elseif ($hr2.pct -ge 85) { '#C2410C' } else { '#2F6FD6' }
            W ('<div class="hb"><span>' + (E $hr2.name) + '</span><span style="font-family:Consolas,monospace">' + (F0 $hr2.fps) + ' FPS</span><span><div class="bar"><div style="width:' + [Math]::Round($hr2.pct) + '%;background:' + $bc + '"></div></div><span style="font-size:12px;color:#4A5A6A">' + (E $hr2.why) + '</span></span></div>')
        }
        if ($capNow -gt 0) { W ('<p class="lead" style="margin:12px 0 0">Something caps your frame rate at about ' + (F0 $capNow) + ' FPS: vsync, the graphics driver or the monitor. While it''s at the cap, neither the processor nor the graphics card is the limit.</p>') }
        W '</section>'
    }
    W '<section class="card"><h2>Memory</h2>'
    if ($vPeak) {
        $vcol = if ($vPct -ge 90) { '#B91C1C' } elseif ($vPct -ge 75) { '#D97706' } else { '#2F6FD6' }
        W ('<div style="font-size:14px;color:#4A5A6A">Video memory &middot; peak ' + ("{0:N1} of {1:N1} GB" -f ($vPeak.used / 1024), ($vPeak.budget / 1024)) + '</div>')
        W ('<div class="bar" style="height:16px;margin-top:8px"><div style="height:16px;width:' + [Math]::Round([Math]::Min(100, $vPct)) + '%;background:' + $vcol + '"></div><div style="position:absolute;left:75%;top:-4px;bottom:-4px;border-left:2px solid #7C3A06"></div><div style="position:absolute;left:90%;top:-4px;bottom:-4px;border-left:2px solid #7F1D1D"></div></div>')
        W '<div style="display:flex;justify-content:space-between;font-size:12px;color:#4A5A6A;margin-top:6px"><span>0%</span><span>75% close &middot; 90% limit</span></div>'
        W ('<p style="font-size:14px;line-height:1.55">Peaked at <strong>' + (F0 $vPct) + '%</strong> at ' + (E (HM $vPeak.t)) + ', ' + (E (PosText $vPeak.t)) + '. ' + $(if ($vPct -ge 90) { 'At the limit: lower Texture Quality, or turn off heavy scenery for this area.' } elseif ($vPct -ge 75) { 'Getting close: adding heavy scenery here (a city or airport pack) could push it over.' } else { 'Fine.' }) + '</p>')
    } else { W '<p class="lead">Video memory wasn''t recorded on this flight.</p>' }
    if ($ramPeak -gt 0) { W ('<p style="font-size:14px;color:#33414F">RAM: X-Plane used up to ' + ("{0:N1} GB; the PC still had at least {1:N1} GB free." -f ($ramPeak / 1024), ($freeMin / 1024)) + '</p>') }
    if ($squeezes.Count) { W ('<p style="font-size:14px;color:#7C3A06">X-Plane ran short of texture memory ' + $squeezes.Count + ' time(s) and lowered texture sharpness for a while (see the text version).</p>') }
    W '</section></div>'
    # plugins + graphics settings
    W '<div class="row2">'
    if ($plugInfo.Count) {
        $pc = switch ($plugTag) { 'WARN' { 'warn' } 'NOTE' { 'note' } default { 'ok' } }
        W ('<section class="card" style="flex:1 1 620px"><div style="display:flex;flex-wrap:wrap;gap:12px;justify-content:space-between;align-items:baseline"><h2>Plugins</h2><span class="pill ' + $pc + '" style="font-size:13px;padding:4px 12px">' + (E $plugVerdict) + '</span></div>')
        W '<p class="lead">From X-Plane''s log and the troubleshooter''s stall detective. "In pauses" counts the pauses of a second or more where X-Plane was busy inside that plugin.</p>'
        W '<table><tr><th>Plugin</th><th>Status</th><th>In pauses</th><th>Note</th></tr>'
        foreach ($pi in @($plugInfo | Sort-Object @{ e = { @('x', 'aircraft', 'scenery').IndexOf($_.kind) } }, name)) {
            $st = if ($pi.failed -and -not $pi.loaded) { '<span class="tag warn">FAILED TO LOAD</span>' } else { '<span style="color:#14532D;font-weight:600">OK</span>' }
            $inP = if ($pi.main) { '<span class="tag warn">' + $pi.main + ' (main cause)</span>' } else { [string]$pi.seen }
            W ('<tr><td>' + (E $pi.name) + '</td><td>' + $st + '</td><td style="font-family:Consolas,monospace">' + $inP + '</td><td style="color:#4A5A6A">' + (E (PlugNote $pi)) + '</td></tr>')
        }
        W '</table><div class="tip"><strong>Want each plugin''s frame-rate cost?</strong> X-Plane measures that itself: <em>Plugins &gt; Plugin Admin &gt; Performance</em> tab, while you fly. For a sure answer, fly the same route once in Safe Mode (Troubleshooter menu, option 7) and compare the two reports.</div></section>'
    }
    if ($gfxStart -or $screenRes) {
        W '<section class="card" style="flex:1 1 340px"><h2>Graphics settings</h2><div class="chips" style="margin-top:12px">'
        if ($screenRes) { W ('<span>Screen ' + (E $screenRes) + '</span>') }
        if ($gfxStart) { foreach ($key in @($gfxNames.Keys | Where-Object { $gfxStart.Contains($_) })) { W ('<span>' + (E ($gfxNames[$key] + ': ' + (GfxValue $key $gfxStart[$key]))) + '</span>') } }
        W ('</div><p class="lead" style="margin:14px 0 0">As X-Plane started.' + $(if ($driver) { ' Driver ' + (E $driver) + '.' } else { '' }) + $(if ($oddLayers.Count) { ' Extra graphics software hooked in: ' + (E ($oddLayers -join ', ')) + '.' } elseif ($layers.Count) { ' No add-ons hooked into the graphics.' } else { '' }) + '</p></section>')
    }
    W '</div>'
    # ask for help
    W '<section class="ask" id="ask"><div style="display:flex;flex-wrap:wrap;gap:12px;justify-content:space-between;align-items:center"><div><h2>Ask for help</h2><p>Paste this into a forum post or an AI. No names, folder paths or computer name.</p></div><button class="btn blue" id="copy" type="button">Copy</button></div>'
    W ('<pre id="asktext">' + (E ($ah -join "`n")) + '</pre></section>')
    W ('<footer><span>X-Plane Troubleshooter ' + (E ($pluginVer -replace '^XPLoadMonitor ', '')) + ' &middot; ' + (E ($Tagline.TrimEnd('.'))) + ' &middot; free and open source</span><a href="https://github.com/Medic423/xplane-troubleshooter">github.com/Medic423/xplane-troubleshooter</a></footer>')
    W '</div>'
    W @'
<script>
document.getElementById('copy').addEventListener('click', function () {
  var b = this, t = document.getElementById('asktext').innerText;
  function done() { b.textContent = 'Copied'; setTimeout(function () { b.textContent = 'Copy'; }, 2000); }
  function fallback() { var a = document.createElement('textarea'); a.value = t; document.body.appendChild(a); a.select(); try { document.execCommand('copy'); done(); } catch (e) { } document.body.removeChild(a); }
  if (navigator.clipboard && navigator.clipboard.writeText) { navigator.clipboard.writeText(t).then(done, fallback); } else { fallback(); }
});
</script></body></html>
'@
    [IO.File]::WriteAllText($htmlOut, $H.ToString(), (New-Object System.Text.UTF8Encoding $false))
} catch {
    $htmlOut = $null
    Write-Host ("The browser version of the report couldn't be made ({0}); the text version is complete." -f $_.Exception.Message) -ForegroundColor Yellow
}

Write-Host ""
foreach ($s in $sum) { Write-Host $s }
Write-Host ""
Write-Host "Full report: $out" -ForegroundColor Cyan
if ($htmlOut) { Write-Host "In your browser: $htmlOut" -ForegroundColor Cyan }
if (-not $NoOpen) {
    $opened = $false
    if ($htmlOut) {
        # Windows asks "How do you want to open this?" when no default app has been chosen for .html files.
        # Then open it in Microsoft Edge, which every Windows 10 and 11 PC has (2026-12-06).
        $htmlApp = $null
        try { $htmlApp = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\.html\UserChoice' -ErrorAction Stop).ProgId } catch { }
        if (-not $htmlApp) {
            $edge = $null
            try { $edge = (Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\msedge.exe' -ErrorAction Stop).'(default)' } catch { }
            if (-not $edge -or -not (Test-Path -LiteralPath $edge)) { $edge = Join-Path ${env:ProgramFiles(x86)} 'Microsoft\Edge\Application\msedge.exe' }
            if (Test-Path -LiteralPath $edge) { try { Start-Process -FilePath $edge -ArgumentList "`"$htmlOut`""; $opened = $true } catch { } }
        }
        if (-not $opened) { try { Start-Process -FilePath $htmlOut; $opened = $true } catch { } }
    }
    if (-not $opened) { try { Start-Process notepad.exe -ArgumentList "`"$out`"" } catch { } }
}
