<#
  XP-Restore.ps1
  --------------
  Puts a backup made by XP-Backup-and-Launch.ps1 back into your X-Plane folder.

  Steps it walks you through:
    1. Pick a backup from the list (newest first)
    2. Pick what to restore (everything, or just one category)
    3. Confirm
  Before overwriting anything, it saves your CURRENT copies of those files into
  Config_Backups\SAFETY_<date-time>, so a restore can itself be undone.

  It only copies files back. It never deletes files from your X-Plane folder.
  X-Plane must be closed.
#>

param(
    [string]$XPRoot = '',
    [string]$BackupName,   # optional: skip the menu (used for testing)
    [string]$Scope,        # optional: All | Preferences | Scenery | PluginSettings | AircraftPrefs
    [switch]$Yes           # optional: skip the confirm prompt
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

$SafetyKeep = 5
$ErrorActionPreference = 'Stop'

if (-not (Test-Path $XPRoot)) {
    Write-Host "ERROR: X-Plane folder not found at '$XPRoot'. Put the XP_Tools folder inside your X-Plane 12 folder." -ForegroundColor Red
    exit 1
}
$XPRoot = (Resolve-Path $XPRoot).Path.TrimEnd('\','/')
$BackupRoot = Join-Path $XPRoot 'Config_Backups'

if (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' }) {
    Write-Host "X-Plane is running. Quit X-Plane first, then run this again." -ForegroundColor Red
    exit 1
}

$backups = @(Get-ChildItem -LiteralPath $BackupRoot -Directory -ErrorAction SilentlyContinue |
             Where-Object { $_.Name -match '^(SAFETY_)?\d{4}-\d{2}-\d{2}_\d{6}$' -and (Test-Path (Join-Path $_.FullName 'manifest.csv')) } |
             Sort-Object { $_.Name -replace '^SAFETY_','' } -Descending)
if ($backups.Count -eq 0) {
    Write-Host "No backups found in $BackupRoot" -ForegroundColor Red
    exit 1
}

# ---- Step 1: choose a backup ----
if ($BackupName) {
    $chosen = $backups | Where-Object { $_.Name -eq $BackupName } | Select-Object -First 1
    if (-not $chosen) { Write-Host "Backup '$BackupName' not found." -ForegroundColor Red; exit 1 }
} else {
    Write-Host ""
    Write-Host "Available backups (newest first):" -ForegroundColor Cyan
    for ($i = 0; $i -lt $backups.Count; $i++) {
        $b = $backups[$i]
        $count = @(Import-Csv -LiteralPath (Join-Path $b.FullName 'manifest.csv')).Count
        $label = $b.Name
        if ($label -like 'SAFETY_*') { $label = "$label   (made automatically before a restore)" }
        Write-Host ("  {0,2}. {1}   [{2} files]" -f ($i + 1), $label, $count)
    }
    Write-Host ""
    $pick = Read-Host "Type the number of the backup to restore (or press Enter to cancel)"
    if ([string]::IsNullOrWhiteSpace($pick)) { Write-Host "Cancelled."; exit 0 }
    $n = 0
    if (-not [int]::TryParse($pick, [ref]$n) -or $n -lt 1 -or $n -gt $backups.Count) {
        Write-Host "Not a valid number. Nothing restored." -ForegroundColor Red; exit 1
    }
    $chosen = $backups[$n - 1]
}

$entries = @(Import-Csv -LiteralPath (Join-Path $chosen.FullName 'manifest.csv'))

# ---- Step 2: choose what to restore ----
$scopes = @('All','Preferences','Scenery','PluginSettings','AircraftPrefs')
if (-not $Scope) {
    Write-Host ""
    Write-Host "What do you want to restore from $($chosen.Name)?" -ForegroundColor Cyan
    Write-Host "  1. Everything"
    Write-Host "  2. Preferences only  (X-Plane settings, joystick/axis/curve settings)"
    Write-Host "  3. scenery_packs.ini only"
    Write-Host "  4. Plugin settings files only"
    Write-Host "  5. Aircraft prefs files only"
    $s = Read-Host "Type 1-5"
    $si = 0
    if (-not [int]::TryParse($s, [ref]$si) -or $si -lt 1 -or $si -gt 5) {
        Write-Host "Not a valid choice. Nothing restored." -ForegroundColor Red; exit 1
    }
    $Scope = $scopes[$si - 1]
}
if ($scopes -notcontains $Scope) { Write-Host "Unknown scope '$Scope'." -ForegroundColor Red; exit 1 }

if ($Scope -ne 'All') { $entries = @($entries | Where-Object { $_.Category -eq $Scope }) }
if ($entries.Count -eq 0) { Write-Host "That backup has no files in that category. Nothing restored." -ForegroundColor Yellow; exit 0 }

# ---- Step 3: confirm ----
$changed = @($entries | Where-Object {
    $cur = Join-Path $XPRoot $_.RelativePath
    $bak = Join-Path (Join-Path $chosen.FullName 'files') $_.RelativePath
    -not (Test-Path -LiteralPath $cur) -or ((Get-FileHash -LiteralPath $cur).Hash -ne (Get-FileHash -LiteralPath $bak).Hash)
})

Write-Host ""
Write-Host ("Backup: {0}   Scope: {1}" -f $chosen.Name, $Scope) -ForegroundColor Cyan
Write-Host ("{0} files in backup, {1} differ from what's in X-Plane now:" -f $entries.Count, $changed.Count)
$changed | Select-Object -First 25 | ForEach-Object { Write-Host "    $($_.RelativePath)" }
if ($changed.Count -gt 25) { Write-Host "    ... and $($changed.Count - 25) more" }

if ($changed.Count -eq 0) { Write-Host "Nothing to do - your current files already match this backup." -ForegroundColor Green; exit 0 }

if (-not $Yes) {
    $ok = Read-Host "Restore these $($changed.Count) files? Type Y to continue"
    if ($ok -notmatch '^[Yy]') { Write-Host "Cancelled. Nothing restored."; exit 0 }
}

# ---- Safety backup of current files, then restore ----
$safety = Join-Path $BackupRoot ('SAFETY_' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
$safetyFiles = Join-Path $safety 'files'
New-Item -ItemType Directory -Path $safetyFiles -Force | Out-Null
$safetyManifest = New-Object System.Collections.Generic.List[object]
$restored = 0; $failed = 0

foreach ($e in $changed) {
    $cur = Join-Path $XPRoot $e.RelativePath
    $bak = Join-Path (Join-Path $chosen.FullName 'files') $e.RelativePath
    try {
        if (Test-Path -LiteralPath $cur) {
            $sTarget = Join-Path $safetyFiles $e.RelativePath
            $sDir = Split-Path $sTarget -Parent
            if (-not (Test-Path $sDir)) { New-Item -ItemType Directory -Path $sDir -Force | Out-Null }
            Copy-Item -LiteralPath $cur -Destination $sTarget -Force
            $ci = Get-Item -LiteralPath $cur
            $safetyManifest.Add([pscustomobject]@{
                Category = $e.Category; RelativePath = $e.RelativePath
                SizeBytes = $ci.Length; LastModified = $ci.LastWriteTime.ToString('yyyy-MM-dd HH:mm:ss')
            })
        }
        $curDir = Split-Path $cur -Parent
        if (-not (Test-Path $curDir)) { New-Item -ItemType Directory -Path $curDir -Force | Out-Null }
        Copy-Item -LiteralPath $bak -Destination $cur -Force
        $restored++
    } catch {
        $failed++
        Write-Host "    could not restore: $($e.RelativePath)" -ForegroundColor DarkYellow
    }
}
$safetyManifest | Export-Csv -LiteralPath (Join-Path $safety 'manifest.csv') -NoTypeInformation -Encoding UTF8

# keep only the newest $SafetyKeep safety backups
$safeties = @(Get-ChildItem -LiteralPath $BackupRoot -Directory | Where-Object { $_.Name -like 'SAFETY_*' } | Sort-Object Name -Descending)
if ($safeties.Count -gt $SafetyKeep) {
    $safeties | Select-Object -Skip $SafetyKeep | ForEach-Object { Remove-Item -LiteralPath $_.FullName -Recurse -Force }
}

Write-Host ""
Write-Host ("Restored {0} files. Failures: {1}" -f $restored, $failed) -ForegroundColor Green
Write-Host "Your previous versions were saved to: $safety"
Write-Host "(To undo this restore, run XP-Restore again and pick that SAFETY_ backup.)"
