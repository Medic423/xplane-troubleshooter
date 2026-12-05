<#
  XP-Backup-and-Launch.ps1
  ------------------------
  Backs up your X-Plane 12 configuration, then starts X-Plane.

  What it saves (into a timestamped folder under Config_Backups):
    - Output\preferences\           (all X-Plane prefs, incl. joystick/axis/curve settings)
    - Custom Scenery\scenery_packs.ini
    - Plugin settings files under Resources\plugins (.ini .cfg .json .txt .lua .prf .xml ...)
    - Aircraft *_prefs.txt files under Aircraft\
    - The PREVIOUS session's Log.txt (saved before X-Plane overwrites it)
    - A list of which plugin folders were installed at that moment

  It keeps the newest 20 backups and deletes older ones automatically.
  It also writes Config_Backups\last_backup.txt (a short summary the XPLoadMonitor plugin shows)
  and keeps only the newest 20 Log copies in XP_Tools\Reports\Logs.

  -FromPlugin: run by the XPLoadMonitor plugin when X-Plane starts normally. X-Plane is already
  running then, so this backs up only (no launch), skips the Log.txt copy (X-Plane has already
  started a new one - the plugin saves each flight's Log.txt itself at shutdown), and does nothing
  if a backup was made in the last 3 minutes (for example by the launcher a moment ago).
  Nothing in your X-Plane folder is changed by this script - it only copies.

  Use the matching XP-Restore.ps1 to put a backup back.
#>

param(
    [string]$XPRoot = '',
    [switch]$NoLaunch,     # backup only, don't start X-Plane (used for testing)
    [switch]$FromPlugin    # started by the XPLoadMonitor plugin as X-Plane starts (see above)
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

# ===================== SETTINGS YOU CAN CHANGE =====================
$KeepCount   = 20          # how many normal backups to keep
$MaxFileMB   = 5           # skip any single plugin file bigger than this (avoids textures/databases)
$ConfigExtensions = @('.ini','.cfg','.json','.txt','.lua','.prf','.xml','.toml','.conf','.yaml','.yml','.csv')
# ===================================================================

$ErrorActionPreference = 'Stop'

function Write-Step($msg) { Write-Host "  $msg" }

if (-not (Test-Path $XPRoot)) {
    Write-Host "ERROR: X-Plane folder not found at '$XPRoot'. Put the XP_Tools folder inside your X-Plane 12 folder." -ForegroundColor Red
    exit 1
}
$XPRoot = (Resolve-Path $XPRoot).Path.TrimEnd('\','/')

$xpRunning = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' }
if ($xpRunning -and -not $FromPlugin) {
    Write-Host "X-Plane is already running - skipping backup and launch." -ForegroundColor Yellow
    exit 0
}

$BackupRoot = Join-Path $XPRoot 'Config_Backups'
$Summary    = Join-Path $BackupRoot 'last_backup.txt'
if ($FromPlugin) {
    $recent = @(Get-ChildItem -LiteralPath $BackupRoot -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}_\d{6}$' -and $_.CreationTime -gt (Get-Date).AddMinutes(-3) })
    if ($recent.Count) { exit 0 }   # the launcher made one a moment ago; last_backup.txt already describes it
}
$stamp      = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$dest       = Join-Path $BackupRoot $stamp
$filesDest  = Join-Path $dest 'files'
New-Item -ItemType Directory -Path $filesDest -Force | Out-Null

Write-Host ""
Write-Host "Backing up X-Plane configuration to:" -ForegroundColor Cyan
Write-Host "  $dest"
Write-Host ""

$manifest = New-Object System.Collections.Generic.List[object]
$failed   = 0

function Get-RelPath([string]$full) {
    return $full.Substring($XPRoot.Length).TrimStart('\','/')
}

function Save-File($fileItem, [string]$category) {
    $rel    = Get-RelPath $fileItem.FullName
    $target = Join-Path $filesDest $rel
    try {
        $dir = Split-Path $target -Parent
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        Copy-Item -LiteralPath $fileItem.FullName -Destination $target -Force
        $script:manifest.Add([pscustomobject]@{
            Category     = $category
            RelativePath = $rel
            SizeBytes    = $fileItem.Length
            LastModified = $fileItem.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
        })
    } catch {
        $script:failed++
        Write-Host "    could not copy: $rel" -ForegroundColor DarkYellow
    }
}

# 1. Output\preferences (everything, any extension)
$prefDir = Join-Path $XPRoot (Join-Path 'Output' 'preferences')
if (Test-Path $prefDir) {
    Get-ChildItem -LiteralPath $prefDir -Recurse -File | ForEach-Object { Save-File $_ 'Preferences' }
    Write-Step "Preferences: done"
} else { Write-Step "Preferences folder not found (skipped)" }

# 2. scenery_packs.ini
$sceneryIni = Join-Path $XPRoot (Join-Path 'Custom Scenery' 'scenery_packs.ini')
if (Test-Path $sceneryIni) {
    Save-File (Get-Item -LiteralPath $sceneryIni) 'Scenery'
    Write-Step "scenery_packs.ini: done"
} else { Write-Step "scenery_packs.ini not found (skipped)" }

# 3. Plugin settings files
$pluginDir = Join-Path $XPRoot (Join-Path 'Resources' 'plugins')
if (Test-Path $pluginDir) {
    $maxBytes = $MaxFileMB * 1MB
    Get-ChildItem -LiteralPath $pluginDir -Recurse -File -ErrorAction SilentlyContinue |
        Where-Object { ($ConfigExtensions -contains $_.Extension.ToLower()) -and ($_.Length -le $maxBytes) } |
        ForEach-Object { Save-File $_ 'PluginSettings' }
    Write-Step "Plugin settings files: done"

    # Plugin inventory (which plugin folders existed at backup time)
    $inv = Get-ChildItem -LiteralPath $pluginDir -Directory | Sort-Object Name | ForEach-Object {
        $hasXpl = @(Get-ChildItem -LiteralPath $_.FullName -Recurse -Filter '*.xpl' -File -ErrorAction SilentlyContinue).Count -gt 0
        "{0}`t{1}" -f $_.Name, $(if ($hasXpl) { 'has .xpl' } else { 'no .xpl found' })
    }
    $inv | Set-Content -LiteralPath (Join-Path $dest 'plugin_inventory.txt') -Encoding UTF8
} else { Write-Step "Plugins folder not found (skipped)" }

# 4. Aircraft *_prefs.txt files
$acDir = Join-Path $XPRoot 'Aircraft'
if (Test-Path $acDir) {
    Get-ChildItem -LiteralPath $acDir -Recurse -File -Filter '*_prefs.txt' -ErrorAction SilentlyContinue |
        ForEach-Object { Save-File $_ 'AircraftPrefs' }
    Write-Step "Aircraft prefs: done"
}

# 5. Previous session's Log.txt (kept separately - never restored)
$logFile = Join-Path $XPRoot 'Log.txt'
if ((Test-Path $logFile) -and -not $FromPlugin) {
    Copy-Item -LiteralPath $logFile -Destination (Join-Path $dest 'previous_session_Log.txt') -Force
    Write-Step "Previous session Log.txt: saved"
}

# Manifest
$manifest | Export-Csv -LiteralPath (Join-Path $dest 'manifest.csv') -NoTypeInformation -Encoding UTF8

$totalMB = [math]::Round((($manifest | Measure-Object SizeBytes -Sum).Sum) / 1MB, 1)
Write-Host ""
Write-Host ("Backed up {0} files ({1} MB). Copy failures: {2}" -f $manifest.Count, $totalMB, $failed) -ForegroundColor Green

# Short summary for the plugin's Status window and the Flight Report (line 1 = folder, line 2 = details)
$byCat = @{}; foreach ($m in $manifest) { $byCat[$m.Category] = 1 + [int]$byCat[$m.Category] }
$parts = @()
foreach ($c in @(@('Preferences', 'preferences'), @('Scenery', 'scenery list'), @('PluginSettings', 'plugin settings'), @('AircraftPrefs', 'aircraft settings'))) {
    if ($byCat[$c[0]]) { $parts += ("{0} {1}" -f $c[1], $byCat[$c[0]]) }
}
$how = if ($FromPlugin) { 'when X-Plane started' } else { 'by the launcher' }
$line2 = "{0} files ({1} MB) saved at {2} {3}: {4}" -f $manifest.Count, $totalMB, (Get-Date -Format 'HH:mm'), $how, ($parts -join ', ')
if ($failed) { $line2 += "; $failed could not be copied" }
try { [IO.File]::WriteAllLines($Summary, [string[]]@($stamp, $line2)) } catch { }

# Keep only the newest 20 Log copies in XP_Tools\Reports\Logs (the plugin adds one per flight)
$logStore = Join-Path $XPRoot (Join-Path 'XP_Tools' (Join-Path 'Reports' 'Logs'))
if (Test-Path -LiteralPath $logStore) {
    @(Get-ChildItem -LiteralPath $logStore -Filter 'Log_*.txt' -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -Skip 20) |
        ForEach-Object { try { Remove-Item -LiteralPath $_.FullName } catch { } }
}

# Rotation: keep newest $KeepCount normal backups (SAFETY_ folders are handled by the restore script)
$normal = Get-ChildItem -LiteralPath $BackupRoot -Directory |
          Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}_\d{6}$' } |
          Sort-Object Name -Descending
if ($normal.Count -gt $KeepCount) {
    $normal | Select-Object -Skip $KeepCount | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force
        Write-Step "Removed old backup $($_.Name)"
    }
}

if ($NoLaunch -or $FromPlugin) { exit 0 }

$exe = Join-Path $XPRoot 'X-Plane.exe'
if (-not (Test-Path $exe)) {
    Write-Host "Backup done, but X-Plane.exe was not found at '$exe'." -ForegroundColor Red
    exit 1
}
Write-Host ""
Write-Host "Starting X-Plane..." -ForegroundColor Cyan
Start-Process -FilePath $exe -WorkingDirectory $XPRoot
