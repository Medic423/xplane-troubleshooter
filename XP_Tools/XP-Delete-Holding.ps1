<#
  XP-Delete-Holding.ps1
  ---------------------
  PERMANENTLY deletes the holding folders:
      <X-Plane>\Troubleshooter_Holding   (where "Fix install problems" (menu option 4) moves things)
  After this, "Undo the last fix" (menu option 5) can no longer put those items back.
  Nothing else is touched. Shortcuts (links) inside are removed as shortcuts only -
  whatever they point to is never followed or deleted.
  Asks you to type DELETE first.
#>

param([string]$XPRoot = '')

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

# Only the folder this tool creates. (Scenery_Holding / Aircraft_Holding were one-off folders from Chuck's 2026-11
# cleanup; another user could have folders with those names from something else, so they are left alone.)
$Targets = @('Troubleshooter_Holding') | ForEach-Object { Join-Path $XPRoot $_ } | Where-Object { Test-Path -LiteralPath $_ }
$Targets = @($Targets)
if ($Targets.Count -eq 0) { Write-Host "There are no holding folders. Nothing to do." -ForegroundColor Green; exit 0 }

Write-Host ""
Write-Host "These folders will be PERMANENTLY deleted (they do not go to the Recycle Bin):" -ForegroundColor Yellow
foreach ($t in $Targets) {
    Write-Host "  $t"
    Get-ChildItem -LiteralPath $t -Force -ErrorAction SilentlyContinue | ForEach-Object { Write-Host "      $($_.Name)" -ForegroundColor DarkGray }
}
Write-Host ""
Write-Host "After this, 'Undo the last fix' can't put these items back." -ForegroundColor Yellow
$ok = Read-Host "Type DELETE (in capitals) to delete them, or anything else to cancel"
if ($ok -cne 'DELETE') { Write-Host "Cancelled. Nothing deleted."; exit 0 }

function Remove-Safely([string]$path) {
    foreach ($c in @(Get-ChildItem -LiteralPath $path -Force -ErrorAction SilentlyContinue)) {
        if ($c.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            # a shortcut/link: remove only the link itself, never what it points to
            if ($c.PSIsContainer) { [System.IO.Directory]::Delete($c.FullName, $false) } else { [System.IO.File]::Delete($c.FullName) }
        } elseif ($c.PSIsContainer) {
            if ($env:OS -eq 'Windows_NT') { cmd /c "rmdir /s /q `"$($c.FullName)`"" | Out-Null }   # fast, and never follows links
            else { Remove-Item -LiteralPath $c.FullName -Recurse -Force }
        } else {
            [System.IO.File]::SetAttributes($c.FullName, 'Normal'); [System.IO.File]::Delete($c.FullName)
        }
    }
    [System.IO.Directory]::Delete($path, $false)
}

foreach ($t in $Targets) {
    Write-Host "Deleting $t ... (large folders can take a minute or two)"
    try { Remove-Safely $t } catch { Write-Host "  Problem: $($_.Exception.Message)" -ForegroundColor Yellow }
    if (Test-Path -LiteralPath $t) {
        $left = @(Get-ChildItem -LiteralPath $t -Force -ErrorAction SilentlyContinue | ForEach-Object Name)
        Write-Host "  NOT fully deleted. Still there: $($left -join ', ')" -ForegroundColor Yellow
        Write-Host "  Close any File Explorer window showing this folder, then run this again." -ForegroundColor Yellow
    } else { Write-Host "  deleted" -ForegroundColor Green }
}
