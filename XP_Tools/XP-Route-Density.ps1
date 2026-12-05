<#
  XP-Route-Density.ps1
  --------------------
  Predicts how many "Loading sim objects for airport" events X-Plane will fire
  along a route, and where along the route they bunch up.

  Calibration (Run 30, KUNV->KPIT via PSB EARED GRACE HAYNZ MYRON COSLU PITTZ):
  X-Plane loaded sim objects for EVERY airport/heliport/seaplane base within
  5 nm of the flown track - 35 predicted, 35 in Log.txt, same 35 airports.

  HOW TO USE (examples - see the README for step-by-step):
    Using a flight plan file (best - follows the real route):
      .\XP-Route-Density.ps1 -Fms "<X-Plane>\Output\FMS plans\KLASKLAX01.fms"
    Using just two airports (straight line - rough estimate only):
      .\XP-Route-Density.ps1 -From KLAS -To KLAX

  The first run reads X-Plane's airport database (apt.dat, ~380 MB) and saves a
  small index file, so it takes a minute or two. Later runs are fast.
#>

param(
    [string]$Fms,
    [string]$From,
    [string]$To,
    [string]$XPRoot     = '',
    [double]$RadiusNm   = 5,     # load radius measured in Run 30
    [double]$PhaseNm    = 40,    # first/last this-many nm of track = climb / approach
    [double]$WindowNm   = 15,    # "burst" window length along the track
    [switch]$Rebuild,            # force re-reading apt.dat
    [string]$AptDat              # optional: use a different apt.dat (testing)
)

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

$ErrorActionPreference = 'Stop'
$ToolDir   = Join-Path $XPRoot 'XP_Tools'
$IndexFile = Join-Path $ToolDir 'airport_index.csv'
if (-not $AptDat) {
    $AptDat = Join-Path $XPRoot 'Global Scenery\Global Airports\Earth nav data\apt.dat'
}

# --------------------------- airport index ---------------------------
function Build-Index {
    if (-not (Test-Path -LiteralPath $AptDat)) { throw "apt.dat not found at '$AptDat'" }
    Write-Host "Reading X-Plane airport database (one-time, about 1-2 minutes)..." -ForegroundColor Cyan
    $list = New-Object System.Collections.Generic.List[string]
    $list.Add('id,type,lat,lon,name')
    $id = $null; $type = $null; $name = $null; $lat = $null; $lon = $null; $fbLat = $null; $fbLon = $null
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $flush = {
        if ($id) {
            $la = $lat; $lo = $lon
            if ($null -eq $la) { $la = $fbLat; $lo = $fbLon }
            if ($null -ne $la) {
                $n = ($name -replace '"','') -replace ',',' '
                $list.Add(('{0},{1},{2},{3},{4}' -f $id, $type, $la.ToString($inv), $lo.ToString($inv), $n))
            }
        }
    }
    $reader = New-Object System.IO.StreamReader($AptDat, [System.Text.Encoding]::GetEncoding(28591))
    try {
        while ($null -ne ($line = $reader.ReadLine())) {
            if ($line.Length -lt 2) { continue }
            $c0 = $line[0]
            if ($c0 -lt [char]'0' -or $c0 -gt [char]'9') { continue }
            $sp = $line.IndexOf(' ')
            if ($sp -lt 0) { continue }
            $code = $line.Substring(0, $sp)
            if ($code -eq '1' -or $code -eq '16' -or $code -eq '17') {
                & $flush
                $p = $line.Split((' '), [System.StringSplitOptions]::RemoveEmptyEntries)
                $id = $p[4]; $type = @{ '1'='airport'; '16'='seaplane'; '17'='heliport' }[$code]
                $name = ($p | Select-Object -Skip 5) -join ' '
                $lat = $null; $lon = $null; $fbLat = $null; $fbLon = $null
            }
            elseif ($code -eq '1302') {
                $p = $line.Split((' '), [System.StringSplitOptions]::RemoveEmptyEntries)
                if ($p.Count -ge 3) {
                    if ($p[1] -eq 'datum_lat') { $lat = [double]::Parse($p[2], $inv) }
                    elseif ($p[1] -eq 'datum_lon') { $lon = [double]::Parse($p[2], $inv) }
                }
            }
            elseif ($null -eq $fbLat -and ($code -eq '100' -or $code -eq '101' -or $code -eq '102')) {
                $p = $line.Split((' '), [System.StringSplitOptions]::RemoveEmptyEntries)
                if ($code -eq '100' -and $p.Count -ge 20) {
                    $fbLat = ([double]::Parse($p[9],$inv) + [double]::Parse($p[18],$inv)) / 2
                    $fbLon = ([double]::Parse($p[10],$inv) + [double]::Parse($p[19],$inv)) / 2
                } elseif ($code -eq '101' -and $p.Count -ge 9) {
                    $fbLat = ([double]::Parse($p[4],$inv) + [double]::Parse($p[7],$inv)) / 2
                    $fbLon = ([double]::Parse($p[5],$inv) + [double]::Parse($p[8],$inv)) / 2
                } elseif ($code -eq '102' -and $p.Count -ge 4) {
                    $fbLat = [double]::Parse($p[2],$inv); $fbLon = [double]::Parse($p[3],$inv)
                }
            }
        }
        & $flush
    } finally { $reader.Close() }
    if (-not (Test-Path $ToolDir)) { New-Item -ItemType Directory -Path $ToolDir -Force | Out-Null }
    [System.IO.File]::WriteAllLines($IndexFile, $list)
    Write-Host ("Indexed {0} airports." -f ($list.Count - 1)) -ForegroundColor Green
}

if ($Rebuild -or -not (Test-Path -LiteralPath $IndexFile) -or
    ((Test-Path -LiteralPath $AptDat) -and (Get-Item -LiteralPath $AptDat).LastWriteTime -gt (Get-Item -LiteralPath $IndexFile).LastWriteTime)) {
    Build-Index
}
$airports = Import-Csv -LiteralPath $IndexFile
$byId = @{}
foreach ($a in $airports) { $a.lat = [double]$a.lat; $a.lon = [double]$a.lon; if (-not $byId.ContainsKey($a.id)) { $byId[$a.id] = $a } }

# --------------------------- route ---------------------------
$route = New-Object System.Collections.Generic.List[object]
$label = ''
if (-not $Fms -and -not ($From -and $To)) {
    # No arguments given (e.g. double-clicked) - ask.
    $fmsDir = Join-Path $XPRoot 'Output\FMS plans'
    Write-Host ""
    Write-Host "Route density check" -ForegroundColor Cyan
    Write-Host "  Option 1: type the name of a flight plan in '$fmsDir' (for example KLASKLAX01)"
    Write-Host "  Option 2: type two airports separated by a space (for example KLAS KLAX) for a rough straight-line estimate"
    $ans = (Read-Host "Flight plan name or two airports").Trim()
    $parts = @($ans -split '\s+')
    if ($parts.Count -eq 2 -and $parts[0] -match '^[A-Za-z0-9]{3,4}$' -and $parts[1] -match '^[A-Za-z0-9]{3,4}$') {
        $From = $parts[0]; $To = $parts[1]
    } elseif ($ans) {
        $Fms = $ans
        if (-not (Test-Path -LiteralPath $Fms)) { $Fms = Join-Path $fmsDir $ans }
        if (-not (Test-Path -LiteralPath $Fms) -and -not $Fms.EndsWith('.fms')) { $Fms = "$Fms.fms" }
    }
}
if ($Fms) {
    if (-not (Test-Path -LiteralPath $Fms)) { throw "Flight plan not found: $Fms" }
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    $started = $false
    foreach ($line in Get-Content -LiteralPath $Fms) {
        if ($line -match '^\s*NUMENR') { $started = $true; continue }
        if (-not $started) { continue }
        $p = @($line.Trim() -split '\s+')
        if ($p.Count -lt 4 -or $p[0] -notmatch '^\d+$') { continue }
        $lat = 0.0; $lon = 0.0
        if ([double]::TryParse($p[-2], [System.Globalization.NumberStyles]::Float, $inv, [ref]$lat) -and
            [double]::TryParse($p[-1], [System.Globalization.NumberStyles]::Float, $inv, [ref]$lon)) {
            if ($lat -eq 0 -and $lon -eq 0) { continue }
            $route.Add([pscustomobject]@{ id = $p[1]; lat = $lat; lon = $lon })
        }
    }
    $label = [System.IO.Path]::GetFileNameWithoutExtension($Fms)
} elseif ($From -and $To) {
    foreach ($code in @($From.ToUpper(), $To.ToUpper())) {
        if (-not $byId.ContainsKey($code)) { throw "Airport '$code' not found in X-Plane's database." }
        $route.Add([pscustomobject]@{ id = $code; lat = $byId[$code].lat; lon = $byId[$code].lon })
    }
    $label = "$($From.ToUpper())-$($To.ToUpper()) (straight line - rough estimate)"
} else {
    Write-Host "Give either -Fms <flight plan file> or -From <ICAO> -To <ICAO>." -ForegroundColor Red
    exit 1
}
if ($route.Count -lt 2) { throw "Route needs at least 2 points (found $($route.Count))." }

# --------------------------- geometry ---------------------------
$NmPerDeg = 60.0
function Get-LegLength($a, $b) {
    $cl = [math]::Cos(($a.lat + $b.lat) / 2 * [math]::PI / 180)
    return [math]::Sqrt([math]::Pow(($b.lon - $a.lon) * $cl * $NmPerDeg, 2) + [math]::Pow(($b.lat - $a.lat) * $NmPerDeg, 2))
}
$cum = @(0.0)
for ($i = 1; $i -lt $route.Count; $i++) { $cum += $cum[-1] + (Get-LegLength $route[$i-1] $route[$i]) }
$total = $cum[-1]

$minLat = ($route | Measure-Object lat -Minimum).Minimum - 0.2
$maxLat = ($route | Measure-Object lat -Maximum).Maximum + 0.2
$minLon = ($route | Measure-Object lon -Minimum).Minimum - 0.3
$maxLon = ($route | Measure-Object lon -Maximum).Maximum + 0.3

$hits = New-Object System.Collections.Generic.List[object]
foreach ($ap in $airports) {
    if ($ap.lat -lt $minLat -or $ap.lat -gt $maxLat -or $ap.lon -lt $minLon -or $ap.lon -gt $maxLon) { continue }
    $best = 1e9; $bestAlong = 0
    $cl = [math]::Cos($ap.lat * [math]::PI / 180)
    for ($i = 0; $i -lt $route.Count - 1; $i++) {
        $a = $route[$i]; $b = $route[$i+1]
        $ax = $a.lon * $cl * 60; $ay = $a.lat * 60
        $bx = $b.lon * $cl * 60; $by = $b.lat * 60
        $px = $ap.lon * $cl * 60; $py = $ap.lat * 60
        $dx = $bx - $ax; $dy = $by - $ay; $L2 = $dx*$dx + $dy*$dy
        $t = 0.0; if ($L2 -gt 0) { $t = [math]::Max(0.0, [math]::Min(1.0, (($px-$ax)*$dx + ($py-$ay)*$dy) / $L2)) }
        $d = [math]::Sqrt([math]::Pow($px - ($ax + $t*$dx), 2) + [math]::Pow($py - ($ay + $t*$dy), 2))
        if ($d -lt $best) { $best = $d; $bestAlong = $cum[$i] + $t * ($cum[$i+1] - $cum[$i]) }
    }
    if ($best -le $RadiusNm) {
        $phase = if ($bestAlong -le $PhaseNm) { 'Climb' } elseif ($bestAlong -ge $total - $PhaseNm) { 'Approach' } else { 'Cruise' }
        $hits.Add([pscustomobject]@{ Airport = $ap.id; Type = $ap.type; AlongTrackNm = [math]::Round($bestAlong,1); OffTrackNm = [math]::Round($best,1); Phase = $phase; Name = $ap.name })
    }
}
$hits = @($hits | Sort-Object AlongTrackNm)

# burst = most loads inside any WindowNm stretch of track
$peak = 0; $peakStart = 0
for ($i = 0; $i -lt $hits.Count; $i++) {
    $j = $i; while ($j + 1 -lt $hits.Count -and $hits[$j+1].AlongTrackNm - $hits[$i].AlongTrackNm -le $WindowNm) { $j++ }
    if (($j - $i + 1) -gt $peak) { $peak = $j - $i + 1; $peakStart = $hits[$i].AlongTrackNm }
}

# --------------------------- report ---------------------------
$climb = @($hits | Where-Object Phase -eq 'Climb').Count
$cruise = @($hits | Where-Object Phase -eq 'Cruise').Count
$appr = @($hits | Where-Object Phase -eq 'Approach').Count
$heli = @($hits | Where-Object Type -eq 'heliport').Count

Write-Host ""
Write-Host "Route: $label" -ForegroundColor Cyan
Write-Host ("  Waypoints: {0}   Track length: {1:N0} nm   Load radius: {2} nm" -f $route.Count, $total, $RadiusNm)
Write-Host ""
Write-Host ("  Predicted airport object loads: {0}   (heliports: {1})" -f $hits.Count, $heli) -ForegroundColor Green
Write-Host ("    Climb    (first {0} nm): {1}" -f $PhaseNm, $climb)
Write-Host ("    Cruise              : {0}" -f $cruise)
Write-Host ("    Approach (last {0} nm) : {1}" -f $PhaseNm, $appr)
Write-Host ("  Densest burst: {0} loads within {1} nm, starting {2:N0} nm into the flight" -f $peak, $WindowNm, $peakStart) -ForegroundColor Yellow
Write-Host ""
Write-Host "  Benchmark - KUNV->KPIT as flown in Run 30: 35 loads (climb 10, cruise 8, approach 17); densest burst 14 within 15 nm, on approach."
Write-Host ""

$outCsv = Join-Path $ToolDir ("density_{0}.csv" -f (($label -split ' ')[0] -replace '[^\w\-]','_'))
if (-not (Test-Path $ToolDir)) { New-Item -ItemType Directory -Path $ToolDir -Force | Out-Null }
$hits | Export-Csv -LiteralPath $outCsv -NoTypeInformation -Encoding UTF8
Write-Host "Full airport list saved to: $outCsv"
