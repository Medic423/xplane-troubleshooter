<#
  XP-Safe-Mode.ps1
  ----------------
  Turns X-Plane into a "vanilla" setup by moving every add-on plugin out of
  Resources\plugins, and puts them all back afterward.

  Menu:
    1. Enter Safe Mode  - moves add-on plugins to <X-Plane>\Plugins_SafeMode\<date_time>\
    2. Leave Safe Mode  - moves them all back exactly where they were
    3. Show status      - lists what's in X-Plane now and what's parked

  Always kept in place (never moved):
    - X-Plane's own files: PluginAdmin, XPLM / XPWidgets libraries, DataRefs.txt, Commands.txt
    - XPLoadMonitor (our logging plugin - needed to record the test)
    - Anything you add to $KeepAlso below

  Aircraft plugins (inside each aircraft's own folder) are NOT touched -
  those are part of the aircraft.

  It only moves things. It never deletes anything. X-Plane must be closed.
#>

param(
    [string]$XPRoot = '',
    [ValidateSet('', 'Enter', 'Leave', 'Status')]
    [string]$Action = '',
    [switch]$Yes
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
# Extra plugin folder/file names to keep installed during Safe Mode (exact names):
$KeepAlso = @()
# ===================================================================

$ErrorActionPreference = 'Stop'

# Laminar's own items + our monitor. Compared case-insensitively.
$KeepAlways = @(
    'PluginAdmin', 'XPLM_64.dll', 'XPLM_64.so', 'XPLM.framework',
    'XPWidgets_64.dll', 'XPWidgets_64.so', 'XPWidgets.framework',
    'DataRefs.txt', 'Commands.txt',
    'XPLoadMonitor'
)
$Keep = @($KeepAlways + $KeepAlso | ForEach-Object { $_.ToLowerInvariant() })

if (-not (Test-Path $XPRoot)) {
    Write-Host "ERROR: X-Plane folder not found at '$XPRoot'. Put the XP_Tools folder inside your X-Plane 12 folder." -ForegroundColor Red
    exit 1
}
$XPRoot     = (Resolve-Path $XPRoot).Path.TrimEnd('\','/')
$PluginDir  = Join-Path $XPRoot (Join-Path 'Resources' 'plugins')
$ParkRoot   = Join-Path $XPRoot 'Plugins_SafeMode'

function Test-XPRunning {
    return [bool](Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' })
}

function Get-Parked {
    if (-not (Test-Path $ParkRoot)) { return @() }
    return @(Get-ChildItem -LiteralPath $ParkRoot -Directory |
             Where-Object { $_.Name -match '^\d{4}-\d{2}-\d{2}_\d{6}$' } |
             Sort-Object Name -Descending)
}

function Get-AddOns {
    return @(Get-ChildItem -LiteralPath $PluginDir -Force |
             Where-Object { $Keep -notcontains $_.Name.ToLowerInvariant() } |
             Sort-Object Name)
}

function Show-Status {
    Write-Host ""
    Write-Host "Plugins folder: $PluginDir" -ForegroundColor Cyan
    $addons = Get-AddOns
    if ($addons.Count -eq 0) {
        Write-Host "  No add-on plugins installed (Safe Mode / vanilla)." -ForegroundColor Green
    } else {
        Write-Host "  Add-on plugins installed ($($addons.Count)):"
        $addons | ForEach-Object { Write-Host "    $($_.Name)" }
    }
    $kept = @(Get-ChildItem -LiteralPath $PluginDir -Force | Where-Object { $Keep -contains $_.Name.ToLowerInvariant() })
    Write-Host "  Always kept: $(($kept | ForEach-Object Name) -join ', ')"
    $parked = Get-Parked
    Write-Host ""
    if ($parked.Count -eq 0) {
        Write-Host "No plugins are parked. (Safe Mode is OFF.)"
    } else {
        foreach ($p in $parked) {
            $items = @(Get-ChildItem -LiteralPath $p.FullName -Force | Where-Object { $_.Name -ne 'safe_mode_manifest.txt' })
            Write-Host ("Parked set {0}: {1} item(s)  -> Safe Mode is ON" -f $p.Name, $items.Count) -ForegroundColor Yellow
            $items | ForEach-Object { Write-Host "    $($_.Name)" }
        }
    }
    Write-Host ""
}

# All-or-nothing move. On the same drive this is a rename: either the whole
# folder moves or nothing does (if any file inside is in use, it fails cleanly).
# (Move-Item can fall back to copying file-by-file and leave a folder split in two.)
function Move-Whole([string]$src, [string]$dst) {
    if ([System.IO.Directory]::Exists($src)) { [System.IO.Directory]::Move($src, $dst) }
    else { [System.IO.File]::Move($src, $dst) }
}

# Put a parked item back. If part of it is already in the plugins folder
# (for example a folder that was split by an earlier failed move), merge:
# move back only the pieces that are missing, never overwrite anything.
function Restore-Merge([string]$src, [string]$dst) {
    if (-not (Test-Path -LiteralPath $dst)) { Move-Whole $src $dst; return @{ moved = 1; kept = 0 } }
    $isSrcDir = [System.IO.Directory]::Exists($src); $isDstDir = [System.IO.Directory]::Exists($dst)
    if (-not ($isSrcDir -and $isDstDir)) { return @{ moved = 0; kept = 1 } }   # same-name file conflict: leave both
    $m = 0; $k = 0
    foreach ($child in @(Get-ChildItem -LiteralPath $src -Force)) {
        $r = Restore-Merge $child.FullName (Join-Path $dst $child.Name)
        $m += $r.moved; $k += $r.kept
    }
    if (@(Get-ChildItem -LiteralPath $src -Force).Count -eq 0) { Remove-Item -LiteralPath $src -Force }
    return @{ moved = $m; kept = $k }
}

function Enter-SafeMode {
    $addons = Get-AddOns
    if ($addons.Count -eq 0) {
        Write-Host "Nothing to move - no add-on plugins are installed. Already vanilla." -ForegroundColor Green
        return
    }
    Write-Host ""
    Write-Host "These add-on plugins will be moved out of X-Plane:" -ForegroundColor Cyan
    $addons | ForEach-Object { Write-Host "    $($_.Name)" }
    Write-Host "Kept installed: $((@(Get-ChildItem -LiteralPath $PluginDir -Force | Where-Object { $Keep -contains $_.Name.ToLowerInvariant() }) | ForEach-Object Name) -join ', ')"
    if (-not $Yes) {
        $ok = Read-Host "Move these $($addons.Count) items? Type Y to continue"
        if ($ok -notmatch '^[Yy]') { Write-Host "Cancelled. Nothing moved."; return }
    }
    $dest = Join-Path $ParkRoot (Get-Date -Format 'yyyy-MM-dd_HHmmss')
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    $manifest = New-Object System.Collections.Generic.List[string]
    $manifest.Add("Safe Mode entered $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'). Items moved from $PluginDir :")
    $moved = 0; $failed = 0
    foreach ($a in $addons) {
        try {
            Move-Whole $a.FullName (Join-Path $dest $a.Name)
            $manifest.Add($a.Name); $moved++
        } catch {
            $failed++
            Write-Host "    NOT MOVED (left fully in place): $($a.Name) - a file inside is in use." -ForegroundColor DarkYellow
            Write-Host "      Close any program that belongs to it (for example a hardware configurator app) and run Enter again." -ForegroundColor DarkYellow
        }
    }
    $manifest | Set-Content -LiteralPath (Join-Path $dest 'safe_mode_manifest.txt') -Encoding UTF8
    Write-Host ""
    if ($failed -eq 0) {
        Write-Host ("Safe Mode ON. Moved {0} item(s) to {1}." -f $moved, $dest) -ForegroundColor Green
    } else {
        Write-Host ("Safe Mode PARTLY ON: moved {0}, but {1} item(s) are still installed (listed above)." -f $moved, $failed) -ForegroundColor Yellow
        Write-Host "Those plugins WILL still load. Don't count this as a fully vanilla test until they're moved." -ForegroundColor Yellow
    }
}

function Leave-SafeMode {
    $parked = Get-Parked
    if ($parked.Count -eq 0) {
        Write-Host "Safe Mode is already OFF - nothing is parked." -ForegroundColor Green
        return
    }
    $restored = 0; $skipped = 0
    # oldest first, so if several sets exist everything comes back
    foreach ($p in ($parked | Sort-Object Name)) {
        $items = @(Get-ChildItem -LiteralPath $p.FullName -Force | Where-Object { $_.Name -ne 'safe_mode_manifest.txt' })
        Write-Host ""
        Write-Host "Restoring $($items.Count) item(s) from $($p.Name):" -ForegroundColor Cyan
        foreach ($it in $items) {
            $target = Join-Path $PluginDir $it.Name
            $existed = Test-Path -LiteralPath $target
            try {
                $r = Restore-Merge $it.FullName $target
                if ($r.kept -gt 0) {
                    $skipped++
                    Write-Host "    PARTLY RESTORED $($it.Name) - $($r.kept) piece(s) already existed in the plugins folder and were left alone" -ForegroundColor DarkYellow
                } else {
                    $restored++
                    if ($existed) { Write-Host "    $($it.Name)  (merged back: $($r.moved) missing piece(s) returned)" }
                    else { Write-Host "    $($it.Name)" }
                }
            } catch {
                $skipped++
                Write-Host "    could not restore: $($it.Name)  ($($_.Exception.Message))" -ForegroundColor DarkYellow
            }
        }
        $left = @(Get-ChildItem -LiteralPath $p.FullName -Force | Where-Object { $_.Name -ne 'safe_mode_manifest.txt' })
        if ($left.Count -eq 0) {
            Remove-Item -LiteralPath $p.FullName -Recurse -Force   # only the now-empty set folder + its manifest
        }
    }
    Write-Host ""
    if ($skipped -eq 0) {
        Write-Host ("Safe Mode OFF. Restored {0} item(s)." -f $restored) -ForegroundColor Green
    } else {
        Write-Host ("Restored {0} item(s), but {1} could not be put back." -f $restored, $skipped) -ForegroundColor Yellow
    }
    if ($skipped -gt 0) { Write-Host "Skipped items are still in $ParkRoot - nothing was lost." -ForegroundColor Yellow }
}

# ----------------------------- main -----------------------------
if (-not (Test-Path $PluginDir)) { Write-Host "Plugins folder not found: $PluginDir" -ForegroundColor Red; exit 1 }

if (-not $Action) {
    Show-Status
    Write-Host "What do you want to do?" -ForegroundColor Cyan
    Write-Host "  1. Enter Safe Mode (move add-on plugins out)"
    Write-Host "  2. Leave Safe Mode (put them all back)"
    Write-Host "  3. Nothing - just wanted the status"
    $c = Read-Host "Type 1, 2 or 3"
    switch ($c) { '1' { $Action = 'Enter' } '2' { $Action = 'Leave' } default { exit 0 } }
}

if ($Action -eq 'Status') { Show-Status; exit 0 }

if (Test-XPRunning) {
    Write-Host "X-Plane is running. Quit X-Plane first, then run this again." -ForegroundColor Red
    exit 1
}

if ($Action -eq 'Enter') { Enter-SafeMode } else { Leave-SafeMode }
Show-Status
