<#
  XP-Fix-Install.ps1
  ------------------
  Guided fix for the problems the Install Check finds.

  1. Runs the Install Check (which only looks).
  2. For each problem it can fix, shows exactly what it would do and asks you first.
  3. NOTHING IS DELETED. Folders and files are MOVED to
        <X-Plane>\Troubleshooter_Holding\<date_time>\...
     (same drive, so moves are instant). Scenery packs are only switched off in
     scenery_packs.ini, never moved.
  4. Every change is written to a record in XP_Tools\Fix_Records, so
     "Undo the last fix" (menu option 5) can put everything back exactly as it was.

  X-Plane must be closed while this runs.
#>

param([string]$XPRoot = '')
$ErrorActionPreference = 'Stop'

# ---------- find X-Plane ----------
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
$Tools  = Join-Path $XPRoot 'XP_Tools'
$IniPath = Join-Path (Join-Path $XPRoot 'Custom Scenery') 'scenery_packs.ini'
$Stamp  = Get-Date -Format 'yyyy-MM-dd_HHmmss'
$HoldRoot = Join-Path $XPRoot 'Troubleshooter_Holding'
$Hold   = Join-Path $HoldRoot $Stamp
$RecDir = Join-Path (Join-Path $Tools 'Fix_Records') $Stamp
$RecFile = Join-Path $RecDir 'record.json'
$Allowed = @('Aircraft', 'Custom Scenery', (Join-Path 'Resources' 'plugins')) | ForEach-Object { Join-Path $XPRoot $_ }

Write-Host ""
Write-Host "X-Plane Fix Install Problems" -ForegroundColor Cyan
Write-Host "X-Plane folder: $XPRoot"
Write-Host ""

if (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.ProcessName -like 'X-Plane*' }) {
    Write-Host "X-Plane is running. Quit X-Plane first, then run this again." -ForegroundColor Yellow
    exit 1
}

# ---------- helpers ----------
function Rel([string]$p) {
    if ($p.StartsWith($XPRoot, [StringComparison]::OrdinalIgnoreCase)) { return $p.Substring($XPRoot.Length).TrimStart('\', '/') }
    return $p
}
function Exists([string]$p) {   # true for files, folders AND broken shortcuts (Test-Path says no to those)
    try { [void][IO.File]::GetAttributes($p); return $true } catch { return $false }
}
function IsDir([string]$p) {
    try { return [bool]([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::Directory) } catch { return $false }
}
function SafePath([string]$p) {  # only ever touch things inside Aircraft, Custom Scenery or Resources\plugins
    foreach ($a in $Allowed) { if ($p.StartsWith($a + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { return $true } }
    return $false
}
function Say([string]$text, [string]$indent = '   ', [string]$color = '', [string]$next = '') {
    if (-not $next) { $next = ' ' * $indent.Length }   # wrapped lines line up under the text, without repeating a bullet
    $line = ''; $pre = $indent
    foreach ($w in ($text -split ' ')) {
        if ($line.Length -gt 0 -and ($line.Length + 1 + $w.Length) -gt (86 - $pre.Length)) {
            if ($color) { Write-Host ($pre + $line) -ForegroundColor $color } else { Write-Host ($pre + $line) }; $line = $w; $pre = $next
        } elseif ($line.Length -gt 0) { $line += ' ' + $w } else { $line = $w }
    }
    if ($line) { if ($color) { Write-Host ($pre + $line) -ForegroundColor $color } else { Write-Host ($pre + $line) } }
}
function Ask([string]$prompt, [string[]]$valid) {
    while ($true) {
        $a = Read-Host $prompt
        if ($a -eq $null) { $a = '' }
        $a = $a.Trim().ToUpperInvariant()
        if ($valid -contains $a) { return $a }
        Write-Host ("   Please type one of: " + ($valid -join ', ')) -ForegroundColor Yellow
    }
}

# ---------- the undo record ----------
$Record = [ordered]@{ created = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'); xproot = $XPRoot; holding = $Hold; undone = $false; steps = (New-Object System.Collections.Generic.List[object]) }
function Save-Record {
    if (-not (Test-Path -LiteralPath $RecDir)) { New-Item -ItemType Directory -Path $RecDir -Force | Out-Null }
    $json = ConvertTo-Json -InputObject $Record -Depth 6
    [IO.File]::WriteAllText($RecFile, $json, (New-Object Text.UTF8Encoding($false)))
}
function Add-Step($step) { $Record.steps.Add($step); Save-Record }   # saved after EVERY change, so undo works even if something fails half-way

# ---------- the three kinds of change ----------
function Move-ToHolding([string]$path) {
    $dest = Join-Path $Hold (Rel $path)
    if (Exists $dest) { throw "the holding folder already has '$(Rel $dest)'" }
    $parent = Split-Path $dest -Parent
    if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
    if (IsDir $path) { [IO.Directory]::Move($path, $dest) } else { [IO.File]::Move($path, $dest) }
    Add-Step ([ordered]@{ type = 'move'; from = $path; to = $dest; undone = $false; desc = "Moved $(Rel $path) to the holding folder" })
    return $dest
}
function Lift([string]$outer, [string]$inner) {
    $sep = [IO.Path]::DirectorySeparatorChar
    if (-not $inner.StartsWith($outer + $sep, [StringComparison]::OrdinalIgnoreCase)) { throw "'$(Rel $inner)' isn't inside '$(Rel $outer)'" }
    $final = Join-Path (Split-Path $outer -Parent) (Split-Path $inner -Leaf)
    if ((Exists $final) -and ($final -ine $outer)) { throw "there is already a '$(Rel $final)', so I can't put it there" }
    $heldOuter = Move-ToHolding $outer
    $innerNow = $heldOuter + $inner.Substring($outer.Length)
    [IO.Directory]::Move($innerNow, $final)
    Add-Step ([ordered]@{ type = 'move'; from = $innerNow; to = $final; undone = $false; desc = "Put $(Split-Path $inner -Leaf) back as $(Rel $final)" })
}
$IniSaved = $false
function Disable-Packs([string[]]$names) {
    if (-not (Test-Path -LiteralPath $IniPath)) { throw "scenery_packs.ini isn't there" }
    $text = [IO.File]::ReadAllText($IniPath)
    $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $lines = $text -split "`r?`n"
    if (-not $script:IniSaved) {
        if (-not (Test-Path -LiteralPath $RecDir)) { New-Item -ItemType Directory -Path $RecDir -Force | Out-Null }
        Copy-Item -LiteralPath $IniPath -Destination (Join-Path $RecDir 'scenery_packs_before.ini'); $script:IniSaved = $true
    }
    foreach ($n in $names) {
        $rx = '^(\s*)SCENERY_PACK(\s+)(.*[\\/])?' + [regex]::Escape($n) + '[\\/]?\s*$'
        $hit = $false
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match $rx) {
                $old = $lines[$i]; $new = $old -replace '^(\s*)SCENERY_PACK(\s+)', '${1}SCENERY_PACK_DISABLED${2}'
                $lines[$i] = $new; $hit = $true
                [IO.File]::WriteAllText($IniPath, ($lines -join $nl), (New-Object Text.UTF8Encoding($false)))
                Add-Step ([ordered]@{ type = 'ini'; line = $old; new = $new; undone = $false; desc = "Turned off $n in scenery_packs.ini" })
            }
        }
        if (-not $hit) { Say "$n was already turned off (or isn't in the list) - nothing to change." }
    }
}

# what an action will do, in plain words (shown BEFORE asking)
function Describe($act) {
    $out = @()
    switch ($act.kind) {
        'move'    { foreach ($p in @($act.paths)) { $out += "Move $(Rel $p) to the holding folder." } }
        'unnest'  { $out += "Move $(Rel $act.outer) to the holding folder,"
                    $out += "then put the folder inside it ($(Split-Path $act.inner -Leaf)) back as $(Rel (Join-Path (Split-Path $act.outer -Parent) (Split-Path $act.inner -Leaf)))." }
        'disable' { foreach ($n in @($act.packs)) { $out += "Turn off $n in scenery_packs.ini (its folder stays where it is)." } }
    }
    return $out
}
# check everything still exists and is in a safe place (things may have changed since the check)
function Check($act) {
    switch ($act.kind) {
        'move'   { foreach ($p in @($act.paths)) { if (-not (SafePath $p)) { return "$(Rel $p) is outside the add-on folders" }; if (-not (Exists $p)) { return "$(Rel $p) isn't there any more" } } }
        'unnest' { foreach ($p in @($act.outer, $act.inner)) { if (-not (SafePath $p)) { return "$(Rel $p) is outside the add-on folders" }; if (-not (Exists $p)) { return "$(Rel $p) isn't there any more" } }
                   $final = Join-Path (Split-Path $act.outer -Parent) (Split-Path $act.inner -Leaf)
                   if ((Exists $final) -and ($final -ine $act.outer)) { return "there is already a folder called $(Rel $final), so the inner folder can't go there. Look at both and keep the one you want by hand" } }
        'disable' { if (-not (Test-Path -LiteralPath $IniPath)) { return "scenery_packs.ini isn't there" } }
    }
    return $null
}
function Run($act) {
    switch ($act.kind) {
        'move'    { foreach ($p in @($act.paths)) { [void](Move-ToHolding $p) } }
        'unnest'  { Lift $act.outer $act.inner }
        'disable' { Disable-Packs @($act.packs) }
    }
}

# ---------- 1. run the Install Check ----------
$check = Join-Path $PSScriptRoot 'XP-Install-Check.ps1'
if (-not (Test-Path -LiteralPath $check)) { Write-Host "XP-Install-Check.ps1 must be in the same folder as this script." -ForegroundColor Red; exit 1 }
$planFile = Join-Path ([IO.Path]::GetTempPath()) "xp_fix_plan_$Stamp.json"
& $check -XPRoot $XPRoot -NoOpen -PlanOut $planFile
if (-not (Test-Path -LiteralPath $planFile)) { Write-Host "The Install Check didn't finish, so nothing was changed." -ForegroundColor Red; exit 1 }
$plan = [IO.File]::ReadAllText($planFile) | ConvertFrom-Json
Remove-Item -LiteralPath $planFile -ErrorAction SilentlyContinue
$items = @($plan.items | Where-Object { $_ })

Write-Host ""
if ($items.Count -eq 0) {
    Write-Host "Nothing here that this tool can fix for you." -ForegroundColor Green
    Write-Host "(Anything else the check found is explained, with steps, in its report in XP_Tools.)"
    exit 0
}
Write-Host ("I can fix {0} of the things the check found. I'll go through them one at a time." -f $items.Count) -ForegroundColor Cyan
Say "For each one I'll show exactly what I would do, and do nothing unless you type Y. Nothing is deleted: anything I move goes to $(Rel $Hold). Scenery packs are only switched off. 'Undo the last fix' (menu option 5) puts everything back." ''

# ---------- 2. go through them ----------
$done = 0; $skipped = 0; $failed = 0; $n = 0
foreach ($it in $items) {
    $n++
    Write-Host ""
    Write-Host ("---- {0} of {1}:  [{2}] {3}: {4}" -f $n, $items.Count, $it.sev, $it.area, $it.item) -ForegroundColor $(if ($it.sev -eq 'PROBLEM') { 'Red' } else { 'Yellow' })
    Say $it.what
    $act = $it.act
    if ($act.kind -eq 'choose') {
        $opts = @($act.options)
        Write-Host ""
        Write-Host "   Your choice:"
        for ($i = 0; $i -lt $opts.Count; $i++) { Say ("{0}. {1}" -f ($i + 1), $opts[$i].label) '     ' '' '        ' }
        Say "S. Skip - change nothing." '     '
        $valid = @(1..$opts.Count | ForEach-Object { "$_" }) + @('S', 'Q')
        $a = Ask "   Type a number, S to skip, or Q to stop here" $valid
        if ($a -eq 'Q') { break }
        if ($a -eq 'S') { $skipped++; continue }
        $act = $opts[[int]$a - 1].act
    }
    $problem = Check $act
    if ($problem) { Say "Can't do this one: $problem. Run the Install Check again to see the current state." '   ' 'Yellow'; $skipped++; continue }
    Write-Host ""
    Write-Host "   What I'll do:"
    foreach ($l in (Describe $act)) { Say $l '     - ' }
    $a = Ask "   Do it? Y = yes, N = no, Q = stop here" @('Y', 'N', 'Q')
    if ($a -eq 'Q') { break }
    if ($a -eq 'N') { $skipped++; continue }
    try { Run $act; $done++; Write-Host "   Done." -ForegroundColor Green }
    catch { $failed++; Say "Couldn't finish this one: $($_.Exception.Message). Anything already moved for it is in the undo record. If a File Explorer window shows that folder, close it and try again." '   ' 'Yellow' }
}

# ---------- 3. summary ----------
Write-Host ""
Write-Host "========================================" -ForegroundColor Cyan
Write-Host ("Fixed: {0}   Skipped: {1}   Couldn't do: {2}" -f $done, $skipped, $failed)
if ($Record.steps.Count -gt 0) {
    Write-Host ""
    Write-Host "What changed:"
    foreach ($s in $Record.steps) { Say $s.desc '  - ' }
    Write-Host ""
    if (Test-Path -LiteralPath $Hold) { Say "Moved items are in: $Hold" '' }
    Say "Next: start X-Plane and fly a short test. If anything is wrong, quit X-Plane and run 'Undo the last fix' (option 5 in the Troubleshooter menu) - it puts everything back. When you're happy, 'Delete the holding folder' (menu option 6) can delete it (it asks you to type DELETE)." ''
} else {
    Write-Host "Nothing was changed."
}
