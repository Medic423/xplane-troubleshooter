<#
  XP-Undo-Fix.ps1
  ---------------
  Puts back the most recent changes made by "Fix install problems" (menu option 4):
  moves items back from the holding folder to where they were, and turns
  scenery packs back on. Shows what it will do and asks first.

  Run it again to undo the fix before that, and so on.
  X-Plane must be closed while this runs.
#>

param([string]$XPRoot = '')
$ErrorActionPreference = 'Stop'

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
if (-not (Test-Path -LiteralPath $XPRoot)) { Write-Host "ERROR: X-Plane folder not found at '$XPRoot'." -ForegroundColor Red; exit 1 }
$XPRoot = (Resolve-Path -LiteralPath $XPRoot).Path.TrimEnd('\', '/')
$RecRoot = Join-Path (Join-Path $XPRoot 'XP_Tools') 'Fix_Records'
$IniPath = Join-Path (Join-Path $XPRoot 'Custom Scenery') 'scenery_packs.ini'

Write-Host ""
Write-Host "Undo Last Fix" -ForegroundColor Cyan
Write-Host ""
if (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' }) {
    Write-Host "X-Plane is running. Quit X-Plane first, then run this again." -ForegroundColor Yellow
    exit 1
}

function Rel([string]$p) {
    if ($p.StartsWith($XPRoot, [StringComparison]::OrdinalIgnoreCase)) { return $p.Substring($XPRoot.Length).TrimStart('\', '/') }
    return $p
}
function Exists([string]$p) { try { [void][IO.File]::GetAttributes($p); return $true } catch { return $false } }
function IsDir([string]$p) { try { return [bool]([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::Directory) } catch { return $false } }

# newest record that still has something to undo
$rec = $null; $recFile = $null
foreach ($d in @(Get-ChildItem -LiteralPath $RecRoot -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending)) {
    $f = Join-Path $d.FullName 'record.json'
    if (-not (Test-Path -LiteralPath $f)) { continue }
    $r = [IO.File]::ReadAllText($f) | ConvertFrom-Json
    if ($r.undone) { continue }
    if (@($r.steps | Where-Object { $_ -and -not $_.undone }).Count -eq 0) { continue }
    $rec = $r; $recFile = $f; break
}
if (-not $rec) { Write-Host "There's nothing to undo." -ForegroundColor Green; exit 0 }

$todo = @($rec.steps | Where-Object { $_ -and -not $_.undone })
[array]::Reverse($todo)   # undo in the opposite order
Write-Host "The fix made on $($rec.created) changed:"
foreach ($s in @($rec.steps | Where-Object { $_ -and -not $_.undone })) { Write-Host "  - $($s.desc)" }
Write-Host ""
Write-Host "Undo puts all of that back the way it was."
$a = ''
while ($a -ne 'Y' -and $a -ne 'N') { $a = ([string](Read-Host "Undo it? Y = yes, N = no")).Trim().ToUpperInvariant() }
if ($a -ne 'Y') { Write-Host "Nothing changed."; exit 0 }

function Save { [IO.File]::WriteAllText($recFile, (ConvertTo-Json -InputObject $rec -Depth 6), (New-Object Text.UTF8Encoding($false))) }
$bad = 0; $lost = 0
foreach ($s in $todo) {
    try {
        if ($s.type -eq 'move') {
            if ((Exists $s.from) -and -not (Exists $s.to)) { $s.undone = $true; Save; continue }   # already back
            if (-not (Exists $s.to)) {
                # in neither place: it was moved or deleted by hand after the fix. Nothing to put back,
                # so note it and carry on (otherwise this record would block undo for good).
                $lost++
                Write-Host "  can't put back $(Rel $s.from): it isn't in the holding folder, and it isn't back in its old place either." -ForegroundColor Yellow
                Write-Host "    It was probably moved or deleted by hand after the fix. There's nothing for me to put back, so I've noted it and carried on." -ForegroundColor Yellow
                $s | Add-Member -NotePropertyName lost -NotePropertyValue $true -Force
                $s.undone = $true; Save; continue
            }
            if (Exists $s.from) { throw "something new is already at $(Rel $s.from)" }
            $parent = Split-Path $s.from -Parent
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            if (IsDir $s.to) { [IO.Directory]::Move($s.to, $s.from) } else { [IO.File]::Move($s.to, $s.from) }
            Write-Host "  undone: $($s.desc)" -ForegroundColor Green
        } elseif ($s.type -eq 'ini') {
            $text = [IO.File]::ReadAllText($IniPath)
            $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
            $lines = $text -split "`r?`n"
            $idx = -1
            for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -eq $s.new) { $idx = $i; break } }
            if ($idx -ge 0) {
                $lines[$idx] = $s.line
                [IO.File]::WriteAllText($IniPath, ($lines -join $nl), (New-Object Text.UTF8Encoding($false)))
                Write-Host "  undone: $($s.desc)" -ForegroundColor Green
            } elseif (@($lines | Where-Object { $_ -eq $s.line }).Count -eq 0) {
                throw "that line isn't in scenery_packs.ini any more (X-Plane may have rewritten the list); turn it back on in X-Plane's scenery settings"
            }
        }
        $s.undone = $true; Save
    } catch {
        $bad++
        Write-Host "  could not undo '$($s.desc)': $($_.Exception.Message)" -ForegroundColor Yellow
    }
}
if ($bad -eq 0) {
    $rec.undone = $true; Save
    # tidy up: remove the now-EMPTY folders this fix created in the holding area (never anything with files in it)
    if ($rec.holding -and (Test-Path -LiteralPath $rec.holding)) {
        $dirs = @(Get-ChildItem -LiteralPath $rec.holding -Recurse -Directory -Force -ErrorAction SilentlyContinue | Sort-Object { $_.FullName.Length } -Descending | ForEach-Object FullName) + @($rec.holding)
        foreach ($dd in $dirs) { if (@(Get-ChildItem -LiteralPath $dd -Force -ErrorAction SilentlyContinue).Count -eq 0) { try { [IO.Directory]::Delete($dd, $false) } catch { } } }
        $hr = Split-Path $rec.holding -Parent
        if ((Test-Path -LiteralPath $hr) -and @(Get-ChildItem -LiteralPath $hr -Force -ErrorAction SilentlyContinue).Count -eq 0) { try { [IO.Directory]::Delete($hr, $false) } catch { } }
    }
    Write-Host ""
    if ($lost -eq 0) { Write-Host "Everything is back the way it was." -ForegroundColor Green }
    else { Write-Host "Everything that was still in the holding folder is back. $lost item(s) were already gone (see above)." -ForegroundColor Yellow }
}
else {
    Write-Host ""
    Write-Host "$bad change(s) couldn't be undone (see above). Close any File Explorer windows and run this again." -ForegroundColor Yellow
    $iniCopy = Join-Path (Split-Path $recFile -Parent) 'scenery_packs_before.ini'
    if (Test-Path -LiteralPath $iniCopy) { Write-Host "A copy of scenery_packs.ini from before the fix is in $(Rel (Split-Path $recFile -Parent)) if you need it." }
}
