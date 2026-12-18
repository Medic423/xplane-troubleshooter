<#
  XP-Install-Check.ps1
  --------------------
  Looks through an X-Plane 12 install for add-ons that are installed the wrong
  way (aircraft, scenery, plugins) and explains each problem in plain language
  with steps to fix it.

  REPORT ONLY: it never moves, renames or deletes anything.

  Writes:  <X-Plane>\XP_Tools\Install_Check_<date_time>.txt
  -PlanOut <file>: also writes the findings that "Fix install problems" (menu option 4) can fix
                   (used by XP-Fix-Install.ps1; this script still changes nothing).
  -OutFile <file>: write the report there instead of XP_Tools\Install_Check_<date_time>.txt
  -Live:           run from inside X-Plane (the plugin's "Run Install Check" menu item). X-Plane is
                   running, so Log.txt is this session so far; the report says so.
#>

param(
    [string]$XPRoot = '',
    [switch]$NoOpen,
    [string]$PlanOut = '',
    [string]$OutFile = '',
    [switch]$Live
)

$ErrorActionPreference = 'Continue'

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
if (-not (Test-Path -LiteralPath $XPRoot)) {
    Write-Host "ERROR: X-Plane folder not found at '$XPRoot'." -ForegroundColor Red
    exit 1
}
$XPRoot   = (Resolve-Path -LiteralPath $XPRoot).Path.TrimEnd('\','/')
$AcDir    = Join-Path $XPRoot 'Aircraft'
$CsDir    = Join-Path $XPRoot 'Custom Scenery'
$PlDir    = Join-Path $XPRoot (Join-Path 'Resources' 'plugins')
$IniPath  = Join-Path $CsDir 'scenery_packs.ini'
$LogPath  = Join-Path $XPRoot 'Log.txt'
$OutDir   = Join-Path $XPRoot 'XP_Tools'
if (-not (Test-Path -LiteralPath $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

$S = [string][IO.Path]::DirectorySeparatorChar
$Findings = New-Object System.Collections.Generic.List[object]
function Add-Finding([string]$Sev, [string]$Area, [string]$Item, [string]$What, [string[]]$Fix, $Act = $null) {
    # $Act (optional) = what "Fix install problems" (menu option 4) can do about it:
    #   @{ kind='move'; paths=@(...) }            move to the holding folder
    #   @{ kind='unnest'; outer=..; inner=.. }     outer folder to holding, inner one up to outer's level
    #   @{ kind='disable'; packs=@(names) }        turn packs off in scenery_packs.ini
    #   @{ kind='choose'; options=@(@{ label=..; act=@{...} }, ...) }
    if ($Act) { $Fix = @($Fix) + @("Or let 'Fix install problems' (option 4 in the Troubleshooter menu) do this for you. It shows what it will do, asks first, and can undo it.") }
    $Findings.Add([pscustomobject]@{ Sev = $Sev; Area = $Area; Item = $Item; What = $What; Fix = $Fix; Act = $Act })
}
function MoveAct([string[]]$paths) { return @{ kind = 'move'; paths = @($paths) } }
function Rel([string]$p) {
    if ($p.StartsWith($XPRoot, [StringComparison]::OrdinalIgnoreCase)) { return $p.Substring($XPRoot.Length).TrimStart('\','/') }
    return $p
}
function Show-Progress([string]$msg) { Write-Host "  $msg" -ForegroundColor DarkGray }
function Join-Some($list, [int]$max) {
    $a = @($list)
    if ($a.Count -le $max) { return ($a -join ', ') }
    return ((@($a[0..($max - 1)]) -join ', ') + " ... and $($a.Count - $max) more")
}
$Laminar = @('pluginadmin', 'xplm_64.dll', 'xplm_64.so', 'xplm.framework', 'xpwidgets_64.dll',
             'xpwidgets_64.so', 'xpwidgets.framework', 'datarefs.txt', 'commands.txt')

Write-Host ""
Write-Host "X-Plane Install Check  (report only - nothing is changed)" -ForegroundColor Cyan
Write-Host "X-Plane folder: $XPRoot"
Write-Host ""

# =====================================================================
# Log.txt (read first: other checks use it)
# =====================================================================
$LogLines = @()
$LogInfo  = ''
if (Test-Path -LiteralPath $LogPath) {
    $LogLines = @(Get-Content -LiteralPath $LogPath -ErrorAction SilentlyContinue)
    $verLine  = @($LogLines | Select-Object -First 3) -join ' | '
    $LogInfo  = "Log.txt from " + (Get-Item -LiteralPath $LogPath).LastWriteTime.ToString('yyyy-MM-dd HH:mm') + "  ($verLine)"
}
$LastAircraft = ''
foreach ($l in $LogLines) {
    if ($l -match 'Starting new flight in (Aircraft/.+?\.acf)') { $LastAircraft = $Matches[1] }
}

# =====================================================================
# AIRCRAFT
# =====================================================================
Show-Progress "Checking aircraft..."
$AcfAll = @()
if (Test-Path -LiteralPath $AcDir) {
    $AcfAll = @(Get-ChildItem -LiteralPath $AcDir -Recurse -File -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '\.acf$' -or $_.Name -match '\.acf\.(hidden|original|orig|bak|backup|old|disabled|off)$' })
}
function Get-AcfInfo($f) {
    $ver = 0; $name = ''
    try {
        $sr = New-Object System.IO.StreamReader($f.FullName)
        $n = 0
        while (($line = $sr.ReadLine()) -ne $null) {
            $n++
            if ($n -le 3 -and $line -match '^\s*(\d{3,4})\s+Version') { $ver = [int]$Matches[1] }
            if ($line.StartsWith('P acf/_name ')) { $name = $line.Substring(12).Trim(); break }
            if ($n -gt 200000) { break }
        }
        $sr.Close()
    } catch { }
    return [pscustomobject]@{ File = $f; Dir = $f.DirectoryName; Ver = $ver; Name = $name }
}
$Active = @($AcfAll | Where-Object { $_.Name -match '\.acf$' } | ForEach-Object { Get-AcfInfo $_ })
$Hidden = @($AcfAll | Where-Object { $_.Name -notmatch '\.acf$' })

# --- nested duplicate copies (a copy of an aircraft folder inside itself) ---
$byDir = @{}
foreach ($a in $Active) {
    if (-not $byDir.ContainsKey($a.Dir)) { $byDir[$a.Dir] = New-Object System.Collections.Generic.List[object] }
    $byDir[$a.Dir].Add($a)
}
$dirs = @($byDir.Keys | Sort-Object Length)
$ReportedPairs = @{}
$hiddenByDir = @{}
foreach ($h in $Hidden) {
    if (-not $hiddenByDir.ContainsKey($h.DirectoryName)) { $hiddenByDir[$h.DirectoryName] = @() }
    $hiddenByDir[$h.DirectoryName] += ($h.Name -replace '\.acf\..*$', '.acf').ToLowerInvariant()
}
foreach ($outer in $dirs) {
    # the outer folder's aircraft names, including ones renamed to hide them
    $outerNames = @($byDir[$outer] | ForEach-Object { $_.File.Name.ToLowerInvariant() })
    if ($hiddenByDir.ContainsKey($outer)) { $outerNames += $hiddenByDir[$outer] }
    foreach ($inner in $dirs) {
        if ($inner -eq $outer) { continue }
        if (-not $inner.StartsWith($outer + $S, [StringComparison]::OrdinalIgnoreCase)) { continue }
        $shared = @($byDir[$inner] | ForEach-Object { $_.File.Name } | Where-Object { $outerNames -contains $_.ToLowerInvariant() } | Sort-Object -Unique)
        if ($shared.Count -eq 0) { continue }
        $ReportedPairs["$outer|$inner"] = $true
        $outerDate = ($byDir[$outer] | ForEach-Object { $_.File.LastWriteTime } | Sort-Object -Descending | Select-Object -First 1)
        $innerDate = ($byDir[$inner] | ForEach-Object { $_.File.LastWriteTime } | Sort-Object -Descending | Select-Object -First 1)
        $what = "A second copy of an aircraft is stored INSIDE the first copy's folder. " +
                "Both copies show up in X-Plane's aircraft list with the same names ($(Join-Some $shared 6)), " +
                "so you can't tell which one you are flying, and updates may only go to one of them. " +
                "Outer copy: $(Rel $outer) (aircraft files dated $($outerDate.ToString('yyyy-MM-dd'))). " +
                "Inner copy: $(Rel $inner) (dated $($innerDate.ToString('yyyy-MM-dd'))). " +
                "This usually happens when a download is unzipped into a folder that already has the same name."
        if ($LastAircraft -and ($LastAircraft -replace '[\\/]', $S).StartsWith((Rel $inner) + $S, [StringComparison]::OrdinalIgnoreCase)) {
            $what += " Your last flight (Log.txt) used the INNER copy."
        } elseif ($LastAircraft -and ($LastAircraft -replace '[\\/]', $S).StartsWith((Rel $outer) + $S, [StringComparison]::OrdinalIgnoreCase)) {
            $what += " Your last flight (Log.txt) used the OUTER copy."
        }
        if ((Test-Path (Join-Path $outer 'skunkcrafts_updater.cfg')) -and (Test-Path (Join-Path $inner 'skunkcrafts_updater.cfg'))) {
            $what += " Both copies have their own Skunkcrafts updater file, so the updater may be keeping one copy current and not the other."
        }
        Add-Finding 'PROBLEM' 'Aircraft' (Rel $inner) $what @(
            'Quit X-Plane.',
            ('Make a holding folder OUTSIDE the Aircraft folder, for example ' + (Join-Path $XPRoot 'Aircraft_Holding')),
            'Decide which copy to keep (normally the newest one, or the one your updater keeps current).',
            'Move the copy you are NOT keeping into the holding folder (don''t delete it yet).',
            '   If you keep the inner copy: move the inner folder to the holding folder first, move the outer folder out too, then move the inner one back so it sits directly in Aircraft.',
            'Start X-Plane, load the aircraft, and fly a short test.',
            'When you''re happy, delete the copy in the holding folder.') @{ kind = 'choose'; options = @(
                @{ label = "Keep the OUTER copy ($(Rel $outer)). Move the inner copy to the holding folder."; act = (MoveAct $inner) },
                @{ label = "Keep the INNER copy. Move the outer copy to the holding folder and put the inner one at the outer one's place."; act = @{ kind = 'unnest'; outer = $outer; inner = $inner } }) }
    }
}

# --- same aircraft installed in two separate places (not nested) ---
$groups = $Active | Where-Object { $_.Name } | Group-Object { ($_.File.Name + '|' + $_.Name).ToLowerInvariant() } | Where-Object { $_.Count -gt 1 }
foreach ($g in $groups) {
    $gd = @($g.Group | ForEach-Object { $_.Dir } | Sort-Object -Unique)
    if ($gd.Count -lt 2) { continue }
    $nestedPair = $false
    foreach ($x in $gd) { foreach ($y in $gd) { if ($ReportedPairs.ContainsKey("$x|$y")) { $nestedPair = $true } } }
    if ($nestedPair) { continue }
    $f0 = $g.Group[0]
    Add-Finding 'WARNING' 'Aircraft' $f0.File.Name ("The same aircraft ('$($f0.Name)', file $($f0.File.Name)) is installed in $($gd.Count) places: " +
        ((@($gd | ForEach-Object { Rel $_ })) -join ' ; ') + ". X-Plane lists each one, which makes it easy to fly an old copy.") @(
        'Check which copy is the newest (look at the Version Notes or the file dates).',
        'Quit X-Plane and move the older copy out of the Aircraft folder into a holding folder.',
        'Fly a short test, then delete the old copy.')
}

# --- XP11-format files sitting next to XP12 ones ---
foreach ($d in $dirs) {
    $list = $byDir[$d].ToArray()
    $old  = @($list | Where-Object { $_.Ver -gt 0 -and $_.Ver -lt 1200 })
    $new  = @($list | Where-Object { $_.Ver -ge 1200 })
    if ($old.Count -eq 0) { continue }
    if ($new.Count -gt 0) {
        Add-Finding 'WARNING' 'Aircraft' (Rel $d) ("This folder has both X-Plane 12 and older X-Plane 11 versions of the aircraft. " +
            "XP11 files: $(Join-Some @($old | ForEach-Object { $_.File.Name }) 8). XP12 files: $(Join-Some @($new | ForEach-Object { $_.File.Name }) 8). " +
            "The developer ships both on purpose, but they fly differently and look almost the same in X-Plane's aircraft list.") @(
            'In X-Plane''s aircraft screen, pick the one WITHOUT "XP11" in its name.',
            'If you add it to Favorites, make sure the favorite points at the XP12 file (the XP11 one often shows a small (11) badge).',
            'Optional: to stop picking the wrong one by accident, rename the XP11 .acf file (add .hidden to the end of the name). X-Plane will stop listing it, and you can rename it back any time.')
    } elseif ((Rel $d) -notmatch '(?i)traffic global|_tcas_ai_') {   # AI-traffic helper files aren't flown
        Add-Finding 'INFO' 'Aircraft' (Rel $d) ("This aircraft is in the older X-Plane 11 format ($(Join-Some @($old | ForEach-Object { $_.File.Name }) 6)). " +
            "It usually works in X-Plane 12 but may fly, sound or light differently than intended.") @(
            'Check the developer''s site for an X-Plane 12 version.')
    }
}

# --- renamed (hidden) aircraft files ---
if ($Hidden.Count -gt 0) {
    Add-Finding 'INFO' 'Aircraft' 'Hidden aircraft files' ("These aircraft files have been renamed so X-Plane doesn't list them: " +
        (Join-Some @($Hidden | ForEach-Object { Rel $_.FullName }) 10) + ".") @(
        'Nothing to do if you renamed them on purpose. To bring one back, remove the extra ending so the name ends in .acf again.')
}

# --- top-level Aircraft folders with no aircraft, archives left behind ---
if (Test-Path -LiteralPath $AcDir) {
    foreach ($top in @(Get-ChildItem -LiteralPath $AcDir -Force -ErrorAction SilentlyContinue)) {
        if ($top.PSIsContainer) {
            $has = @($Active | Where-Object { $_.Dir.StartsWith($top.FullName, [StringComparison]::OrdinalIgnoreCase) }).Count
            $hasHidden = @($Hidden | Where-Object { $_.DirectoryName.StartsWith($top.FullName, [StringComparison]::OrdinalIgnoreCase) }).Count
            if ($has -eq 0 -and $hasHidden -eq 0) {
                $obj = @(Get-ChildItem -LiteralPath $top.FullName -Recurse -File -Filter '*.obj' -ErrorAction SilentlyContinue | Select-Object -First 1)
                if ($obj.Count -gt 0) {
                    Add-Finding 'INFO' 'Aircraft' (Rel $top.FullName) "No flyable aircraft here, but it has 3D models - usually AI traffic models read by a traffic plugin (for example Traffic Global). Normal; it just won't appear in your aircraft list." @('Nothing to do.')
                    continue
                }
                Add-Finding 'WARNING' 'Aircraft' (Rel $top.FullName) "This folder has no aircraft (.acf) file anywhere inside it, so nothing from it appears in X-Plane. It may be an unfinished download or the wrong part of a package." @(
                    'Check the developer''s install instructions; the folder you need usually contains a file ending in .acf.',
                    'If it''s leftover, move it out of the Aircraft folder.')
            }
        } elseif ($top.Extension -match '^\.(zip|7z|rar|exe|msi)$') {
            Add-Finding 'WARNING' 'Aircraft' (Rel $top.FullName) "A download or installer file is sitting in the Aircraft folder. X-Plane can't use zipped aircraft, and installers don't belong here." @(
                'If it''s a .zip/.7z/.rar: unzip it, then make sure the folder that holds the .acf file sits directly in Aircraft (or one level down).',
                'Move the original download out of the Aircraft folder (for example to Downloads).') (MoveAct $top.FullName)
        }
    }
    foreach ($a in $Active) {
        $depth = ((Rel $a.Dir) -split '[\\/]').Count - 1
        if ($depth -gt 4) {
            Add-Finding 'INFO' 'Aircraft' (Rel $a.File.FullName) "This aircraft is $depth folders deep inside Aircraft. It may still work, but it often means the download was unzipped into extra folders." @(
                'Compare with the developer''s instructions; usually the aircraft folder sits directly in Aircraft or one level down.')
        }
    }
}

# =====================================================================
# CUSTOM SCENERY
# =====================================================================
Show-Progress "Checking scenery..."
function Test-Child([string]$dir, [string]$name) { return (Test-Path -LiteralPath (Join-Path $dir $name)) }
function Get-TileSigs([string]$packDir) {
    $end = Join-Path $packDir 'Earth nav data'
    if (-not (Test-Path -LiteralPath $end)) { return @() }
    return @(Get-ChildItem -LiteralPath $end -Recurse -File -Filter '*.dsf' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.ToLowerInvariant() + '|' + $_.Length })
}
function Get-Tiles([string]$packDir) {
    $end = Join-Path $packDir 'Earth nav data'
    if (-not (Test-Path -LiteralPath $end)) { return @() }
    return @(Get-ChildItem -LiteralPath $end -Recurse -File -Filter '*.dsf' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.ToLowerInvariant() })
}

$Packs = @{}   # name(lower) -> object
$BrokenLinks = @()
if (Test-Path -LiteralPath $CsDir) {
    foreach ($d in @(Get-ChildItem -LiteralPath $CsDir -Directory -Force -ErrorAction SilentlyContinue)) {
        $isLink = [bool]($d.Attributes -band [IO.FileAttributes]::ReparsePoint)
        $kind = ''; $note = ''
        $ok = $true
        try { $children = @(Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction Stop) } catch { $ok = $false; $children = @() }
        $hasEnd = Test-Child $d.FullName 'Earth nav data'
        $hasLib = Test-Child $d.FullName 'library.txt'
        $hasApt = Test-Child $d.FullName (Join-Path 'Earth nav data' 'apt.dat')
        if (-not $ok)                                { $kind = 'broken' }
        elseif ($d.Name -ieq 'Earth nav data')       { $kind = 'stray' }
        elseif ($hasEnd -or $hasLib) {
            if     ($d.Name -match '(?i)simheaven')                         { $kind = 'simheaven' }
            elseif ($d.Name -match '(?i)overlay')                           { $kind = 'overlay' }
            elseif ($d.Name -match '(?i)ortho|^z_ao_|^zz|mesh|vstates|_terrain') { $kind = 'ortho' }
            elseif ($hasApt)                                                { $kind = 'airport' }
            elseif ($hasLib -and -not $hasEnd)                              { $kind = 'library' }
            else                                                            { $kind = 'other' }
        }
        elseif ($children.Count -eq 0) {
            if ($d.Name -match '^[-_=#*~ ]{3,}' -or $d.Name -match '[-_=]{5,}') { $kind = 'divider' } else { $kind = 'empty' }
        }
        else {
            $deeper = @($children | Where-Object { $_.PSIsContainer -and ((Test-Child $_.FullName 'Earth nav data') -or (Test-Child $_.FullName 'library.txt')) })
            if ($deeper.Count -gt 0) { $kind = 'nested'; $note = $deeper[0].Name } else { $kind = 'notpack' }
        }
        $Packs[$d.Name.ToLowerInvariant()] = [pscustomobject]@{ Name = $d.Name; Dir = $d.FullName; Kind = $kind; Link = $isLink; Note = $note; Apt = $hasApt }
    }

    # --- folders that aren't packs ---
    foreach ($p in $Packs.Values) {
        switch ($p.Kind) {
            'stray' {
                $tiles = Get-Tiles $CsDir   # Custom Scenery itself acts as the "pack"
                $sigs  = Get-TileSigs $CsDir
                $tileDates = @(Get-ChildItem -LiteralPath $p.Dir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.LastWriteTime } | Sort-Object)
                $alsoIn = @()
                foreach ($q in $Packs.Values) {
                    if ($q.Link -or $q.Kind -in @('stray', 'broken', 'divider', 'empty', 'notpack', 'nested')) { continue }
                    $qt = Get-TileSigs $q.Dir
                    if (@($sigs | Where-Object { $qt -contains $_ }).Count -gt 0) { $alsoIn += $q.Name }
                }
                $what = "There is an 'Earth nav data' folder loose in Custom Scenery. That folder belongs INSIDE a scenery pack; on its own it means part of a pack was unzipped one level too high. " +
                        "It holds $($tiles.Count) scenery tile file(s): $(Join-Some $tiles 6)"
                if ($tileDates.Count -gt 0) { $what += " (dated $($tileDates[0].ToString('yyyy-MM-dd')))" }
                $what += "."
                if ($alsoIn.Count -gt 0) { $what += " Exact copies of these tile files (same name and size) are also in: $(Join-Some ($alsoIn | Sort-Object) 6). So this is most likely a leftover duplicate, and X-Plane may be drawing those areas twice (doubled roads, trees or buildings)." }
                else { $what += " No exact copy of these files was found in another pack, so this may be the only copy of something - keep the holding copy until you've checked." }
                Add-Finding 'PROBLEM' 'Scenery' (Rel $p.Dir) $what @(
                    'Quit X-Plane.',
                    ('Make a holding folder OUTSIDE Custom Scenery, for example ' + (Join-Path $XPRoot 'Scenery_Holding')),
                    'Move this "Earth nav data" folder into the holding folder (don''t delete it yet).',
                    'Start X-Plane and fly over the area those tiles cover. (Tile +40-080 means the square from 40 to 41 degrees north, 80 to 79 degrees west.)',
                    'If everything looks normal, it was a leftover - delete the holding copy later. If something is missing, move it back.') (MoveAct $p.Dir)
            }
            'nested' {
                Add-Finding 'PROBLEM' 'Scenery' (Rel $p.Dir) ("This scenery pack is one folder too deep. X-Plane looks for 'Earth nav data' or 'library.txt' directly inside '$($p.Name)', " +
                    "but they're inside '$($p.Name)\$($p.Note)'. X-Plane won't load it.") @(
                    'Quit X-Plane.',
                    "Open Custom Scenery\$($p.Name) and move the folder '$($p.Note)' up into Custom Scenery.",
                    "If the outer '$($p.Name)' folder is now empty, it can be removed.",
                    'Start X-Plane; it adds the pack to scenery_packs.ini by itself.') @{ kind = 'unnest'; outer = $p.Dir; inner = (Join-Path $p.Dir $p.Note) }
            }
            'empty' {
                Add-Finding 'WARNING' 'Scenery' (Rel $p.Dir) "This folder in Custom Scenery is empty, so X-Plane loads nothing from it. If you bought or downloaded scenery with this name, its files are missing (a failed or unfinished install, or the files were moved)." @(
                    'If you expected scenery here: reinstall it from where you got it.',
                    'If you don''t know what it is, it''s safe to move it out of Custom Scenery.') (MoveAct $p.Dir)
            }
            'broken' { $BrokenLinks += $p.Name }
            'notpack' {
                if ($p.Name -ieq 'z_autoortho') {
                    Add-Finding 'INFO' 'Scenery' (Rel $p.Dir) "AutoOrtho's own working folder. It isn't a scenery pack, and X-Plane ignores it. Normal." @('Nothing to do.')
                } else {
                    Add-Finding 'WARNING' 'Scenery' (Rel $p.Dir) "This folder doesn't look like a scenery pack (no 'Earth nav data' folder or library.txt inside), so X-Plane ignores it." @(
                        'Check the add-on''s install instructions - you may have copied the wrong folder level, or this is documentation/extras.',
                        'If it''s not needed, move it out of Custom Scenery.') (MoveAct $p.Dir)
                }
            }
        }
    }
    if ($BrokenLinks.Count -gt 0) {
        $bl = @($BrokenLinks | Sort-Object)
        $msg = "These are shortcuts (links) whose target can't be opened, so X-Plane can't load them: $(Join-Some $bl 8)."
        if (@($bl | Where-Object { $_ -match '^z_ao_' }).Count -gt 0) { $msg += " The z_ao_ ones belong to AutoOrtho; they only work while the AutoOrtho program is running (or AutoOrtho has been uninstalled)." }
        Add-Finding 'WARNING' 'Scenery' 'Broken scenery links' $msg @(
            'If you use AutoOrtho: start AutoOrtho before X-Plane.',
            'If you don''t use the program that made these links any more, the links can be removed. They are only shortcuts; removing them deletes no scenery.') (MoveAct @($bl | ForEach-Object { Join-Path $CsDir $_ }))
    }
    $div = @($Packs.Values | Where-Object { $_.Kind -eq 'divider' })
    if ($div.Count -gt 0) {
        Add-Finding 'INFO' 'Scenery' 'Divider folders' "$($div.Count) empty folder(s) used as labels in the scenery list (for example '$($div[0].Name)'). Harmless." @('Nothing to do.')
    }

    # --- loose files in Custom Scenery ---
    foreach ($f in @(Get-ChildItem -LiteralPath $CsDir -File -Force -ErrorAction SilentlyContinue)) {
        if ($f.Extension -match '^\.(zip|7z|rar)$') {
            Add-Finding 'WARNING' 'Scenery' (Rel $f.FullName) "A zipped download is sitting in Custom Scenery. X-Plane can't load zipped scenery." @(
                'Unzip it, then make sure the folder that contains "Earth nav data" (or library.txt) sits directly in Custom Scenery.',
                'Move the .zip out of Custom Scenery.') (MoveAct $f.FullName)
        } elseif ($f.Extension -match '^\.(exe|msi)$') {
            Add-Finding 'WARNING' 'Scenery' (Rel $f.FullName) "An installer program is sitting in Custom Scenery. It doesn't belong here." @('Move it to your Downloads folder.') (MoveAct $f.FullName)
        } elseif ($f.Extension -match '^\.(dsf|dds|png|obj|ter|pol|for|fac|agp)$' -or $f.Name -ieq 'library.txt' -or $f.Name -ieq 'apt.dat') {
            Add-Finding 'PROBLEM' 'Scenery' (Rel $f.FullName) "A scenery data file is loose in Custom Scenery. Files like this only work inside a scenery pack folder; this usually means a pack was unzipped one level too high." @(
                'Find which add-on it came from and reinstall that add-on so all its files are inside its own folder.') (MoveAct $f.FullName)
        }
    }
    $iniCopies = @(Get-ChildItem -LiteralPath $CsDir -File -Force -ErrorAction SilentlyContinue |
                   Where-Object { $_.Name -like 'scenery_packs*' -and $_.Name -ine 'scenery_packs.ini' })
    if ($iniCopies.Count -gt 0) {
        Add-Finding 'INFO' 'Scenery' 'Old scenery_packs copies' ("X-Plane only reads scenery_packs.ini. These extra copies are ignored: " +
            (Join-Some @($iniCopies | ForEach-Object { $_.Name }) 10) + ".") @(
            'Harmless. Keep any you want as backups (the Launch tool also backs up scenery_packs.ini every time you start X-Plane), or move them out to tidy up.')
    }

    # --- scenery_packs.ini vs. what's on disk ---
    $Entries = New-Object System.Collections.Generic.List[object]
    $hasGlobal = $false
    if (Test-Path -LiteralPath $IniPath) {
        $i = 0
        foreach ($line in @(Get-Content -LiteralPath $IniPath)) {
            if ($line -match '^\s*(SCENERY_PACK_DISABLED|SCENERY_PACK)\s+(.+?)\s*$') {
                $i++
                $en = ($Matches[1] -eq 'SCENERY_PACK'); $path = $Matches[2]
                if ($path -eq '*GLOBAL_AIRPORTS*') { $hasGlobal = $true; $Entries.Add([pscustomobject]@{ Pos = $i; On = $en; Name = '*GLOBAL_AIRPORTS*'; Pack = $null; Path = $path }); continue }
                $clean = $path.TrimEnd('/', '\')
                $name  = ($clean -split '[\\/]')[-1]
                $full  = if ($clean -match '^[A-Za-z]:' -or $clean.StartsWith('/') -or $clean.StartsWith('\\')) { $clean } else { Join-Path $XPRoot $clean }
                $pk    = $null
                if ($Packs.ContainsKey($name.ToLowerInvariant()) -and ((Split-Path $full -Parent) -ieq $CsDir)) { $pk = $Packs[$name.ToLowerInvariant()] }
                $Entries.Add([pscustomobject]@{ Pos = $i; On = $en; Name = $name; Pack = $pk; Path = $full })
            }
        }
        if (-not $hasGlobal) {
            Add-Finding 'WARNING' 'Scenery' 'scenery_packs.ini' "The *GLOBAL_AIRPORTS* line is missing from scenery_packs.ini. That line tells X-Plane where its own default airports sit in the order." @(
                'Quit X-Plane, open scenery_packs.ini in Notepad, and add the line  SCENERY_PACK *GLOBAL_AIRPORTS*  just below your last custom airport.')
        }
        foreach ($e in $Entries) {
            if ($e.Name -eq '*GLOBAL_AIRPORTS*') { continue }
            if (-not (Test-Path -LiteralPath $e.Path)) {
                Add-Finding 'WARNING' 'Scenery' $e.Name "scenery_packs.ini lists this pack, but its folder isn't there any more. X-Plane skips it, but it may mean an add-on was moved or uninstalled by accident." @(
                    'If you removed it on purpose, nothing to do (X-Plane cleans up the list over time).',
                    'If you didn''t, reinstall it.')
            }
        }
        $dups = $Entries | Group-Object { $_.Path.TrimEnd('/', '\').ToLowerInvariant() } | Where-Object { $_.Count -gt 1 }
        foreach ($g in $dups) {
            Add-Finding 'WARNING' 'Scenery' $g.Group[0].Name "This pack is listed $($g.Count) times in scenery_packs.ini." @(
                'Quit X-Plane, open scenery_packs.ini in Notepad, and delete the extra line(s).')
        }
        $listed = @{}
        foreach ($e in $Entries) { if ($e.Pack) { $listed[$e.Pack.Name.ToLowerInvariant()] = $true } }
        $notListed = @($Packs.Values | Where-Object { $_.Kind -in @('airport', 'library', 'ortho', 'overlay', 'simheaven', 'other') -and -not $listed.ContainsKey($_.Name.ToLowerInvariant()) })
        $aoNot = @($notListed | Where-Object { $_.Name -match '^z_ao_' })
        $otherNot = @($notListed | Where-Object { $_.Name -notmatch '^z_ao_' })
        if ($otherNot.Count -gt 0) {
            Add-Finding 'INFO' 'Scenery' 'New packs not in the list yet' ("These packs are installed but not yet in scenery_packs.ini: " + (Join-Some @($otherNot | ForEach-Object { $_.Name }) 10) +
                ". X-Plane adds new packs (at the top, turned on) the next time it starts.") @(
                'Nothing to do now. After the next start, run this check again to make sure they landed in a sensible place in the order.')
        }
        if ($aoNot.Count -gt 0) {
            Add-Finding 'INFO' 'Scenery' 'AutoOrtho scenery' ("AutoOrtho's scenery folders ($(Join-Some @($aoNot | ForEach-Object { $_.Name }) 6)) are in Custom Scenery but not in scenery_packs.ini, so X-Plane isn't using them." +
                " That's expected if you don't use AutoOrtho any more, or if AutoOrtho wasn't running when X-Plane last started.") @(
                'If you DO want AutoOrtho: start AutoOrtho first, then X-Plane. X-Plane will add these to the list.',
                'If you don''t use AutoOrtho: nothing to do.')
        }
        $off = @($Entries | Where-Object { -not $_.On })
        if ($off.Count -gt 0) {
            Add-Finding 'INFO' 'Scenery' 'Turned-off packs' ("These packs are installed but turned OFF in scenery_packs.ini: " + (Join-Some @($off | ForEach-Object { $_.Name }) 12) + ".") @(
                'Nothing to do if that''s on purpose. To turn one back on: X-Plane Settings > General > Scenery, or change SCENERY_PACK_DISABLED to SCENERY_PACK in scenery_packs.ini.')
        }
        $strayListed = @($Entries | Where-Object { $_.On -and $_.Pack -and $_.Pack.Kind -eq 'stray' })
        if ($strayListed.Count -gt 0) {
            Add-Finding 'PROBLEM' 'Scenery' 'scenery_packs.ini' "scenery_packs.ini has the loose 'Earth nav data' folder turned ON as if it were a pack (line $($strayListed[0].Pos)), so X-Plane is loading those tiles. See the 'Earth nav data' finding above." @(
                'Fix the loose folder first (see above). X-Plane removes the line by itself once the folder is gone.')
        }

        # --- order checks (only turned-on entries, top = highest priority) ---
        $on = @($Entries | Where-Object { $_.On -and ($_.Name -eq '*GLOBAL_AIRPORTS*' -or $_.Pack) })
        $firstOrtho = @($on | Where-Object { $_.Pack -and $_.Pack.Kind -eq 'ortho' } | Select-Object -First 1)
        $firstSH    = @($on | Where-Object { $_.Pack -and $_.Pack.Kind -eq 'simheaven' } | Select-Object -First 1)
        $glob       = @($on | Where-Object { $_.Name -eq '*GLOBAL_AIRPORTS*' } | Select-Object -First 1)
        if ($firstOrtho.Count -gt 0) {
            $bad = @($on | Where-Object { $_.Pos -gt $firstOrtho[0].Pos -and $_.Pack -and $_.Pack.Kind -eq 'airport' })
            if ($bad.Count -gt 0) {
                Add-Finding 'WARNING' 'Scenery order' (Join-Some @($bad | ForEach-Object { $_.Name }) 6) ("These packs contain airports but are listed BELOW photo/mesh scenery ('$($firstOrtho[0].Name)'). " +
                    "Packs higher in the list win, so the ground can cover or flatten these airports.") @(
                    'Quit X-Plane, open scenery_packs.ini in Notepad and move these lines up near your other airports (above *GLOBAL_AIRPORTS*).',
                    'Rule of thumb, top to bottom: custom airports, *GLOBAL_AIRPORTS*, libraries and overlays (simHeaven etc.), photo/ortho scenery, mesh.')
            }
            if ($glob.Count -gt 0 -and $glob[0].Pos -gt $firstOrtho[0].Pos) {
                Add-Finding 'WARNING' 'Scenery order' '*GLOBAL_AIRPORTS*' "X-Plane's default airports (*GLOBAL_AIRPORTS*) are listed below photo/mesh scenery. Default airports can end up flattened or covered." @(
                    'Move the  SCENERY_PACK *GLOBAL_AIRPORTS*  line up, just below your custom airports.')
            }
        }
        if ($glob.Count -gt 0) {
            $below = @($on | Where-Object { $_.Pos -gt $glob[0].Pos -and $_.Pack -and $_.Pack.Kind -eq 'airport' -and ($firstOrtho.Count -eq 0 -or $_.Pos -lt $firstOrtho[0].Pos) })
            if ($below.Count -gt 0) {
                Add-Finding 'WARNING' 'Scenery order' (Join-Some @($below | ForEach-Object { $_.Name }) 6) ("These packs contain airport data but are listed BELOW *GLOBAL_AIRPORTS*. " +
                    "For an airport that X-Plane also has by default, the default version wins and the add-on may not show up. " +
                    "(Some packs include airport data only for small fixes - if the add-on looks right in the sim, ignore this.)") @(
                    'Quit X-Plane, open scenery_packs.ini in Notepad, and move these lines ABOVE the *GLOBAL_AIRPORTS* line.')
            }
            if ($firstSH.Count -gt 0 -and $glob[0].Pos -gt $firstSH[0].Pos) {
                Add-Finding 'WARNING' 'Scenery order' '*GLOBAL_AIRPORTS*' "simHeaven is listed above X-Plane's default airports. simHeaven's manual says airports must be above it, or its buildings and trees can appear on runways." @(
                    'Move the  SCENERY_PACK *GLOBAL_AIRPORTS*  line above the simHeaven lines.')
            }
        }
        if ($firstSH.Count -gt 0 -and $firstOrtho.Count -gt 0) {
            $shLow = @($on | Where-Object { $_.Pack -and $_.Pack.Kind -eq 'simheaven' -and $_.Pos -gt $firstOrtho[0].Pos })
            if ($shLow.Count -gt 0) {
                Add-Finding 'WARNING' 'Scenery order' (Join-Some @($shLow | ForEach-Object { $_.Name }) 4) "simHeaven packs are listed below '$($firstOrtho[0].Name)', which looks like photo/mesh scenery. simHeaven's manual says X-World should sit above ortho and mesh. (If that pack isn't really ortho/mesh, ignore this.)" @(
                    'Move the simHeaven lines up, above your ortho/mesh packs.')
            }
        }

        # --- AutoOrtho overlays on, AutoOrtho scenery off ---
        $aoOvl = @($on | Where-Object { $_.Name -ieq 'yAutoOrtho_Overlays' })
        $aoOn  = @($on | Where-Object { $_.Name -match '^z_ao_' })
        if ($aoOvl.Count -gt 0 -and $aoOn.Count -eq 0) {
            Add-Finding 'WARNING' 'Scenery' 'yAutoOrtho_Overlays' ("AutoOrtho's overlay pack is turned on, but none of AutoOrtho's photo scenery (z_ao_...) is in use. " +
                "Those overlays are meant to put back the roads, trees and buildings that ortho scenery removes. Without AutoOrtho's ortho, " +
                "they most likely sit on top of X-Plane's own roads and trees, so the same things are drawn twice - worldwide - which costs frame rate.") @(
                'If you still use AutoOrtho: start AutoOrtho before X-Plane, and this note goes away.',
                'If you don''t: turn yAutoOrtho_Overlays off (X-Plane Settings > General > Scenery, or SCENERY_PACK_DISABLED in scenery_packs.ini) and compare on your next flight. Nothing is deleted; you can turn it back on.') @{ kind = 'disable'; packs = @($aoOvl[0].Name) }
        }

        # --- more than one forest pack turned on (learned 2026-11-23) ---
        # simHeaven X-World "7-forests" + Orbx "Global_Forests_v2" together froze X-Plane on a
        # KUNV->KBOS test flight every time; either one alone flew smoothly.
        $forest = @($on | Where-Object { $_.Pack -and $_.Pack.Kind -notin @('stray', 'broken', 'divider', 'empty', 'notpack', 'nested') -and
                                         $_.Name -match '(?i)forest' -and $_.Name -notmatch '(?i)library' })
        if ($forest.Count -ge 2) {
            $fsets = @{}
            foreach ($e in $forest) { $fsets[$e.Name] = @{}; foreach ($x in (Get-Tiles $e.Pack.Dir)) { $fsets[$e.Name][$x] = $true } }
            $fn = @($forest | ForEach-Object { $_.Name })
            # tiles covered by at least two of the forest packs
            $shared = @($fsets.Keys | ForEach-Object { $fsets[$_].Keys } | Group-Object | Where-Object { $_.Count -ge 2 } | ForEach-Object Name)
            $sev = 'WARNING'; if ($shared.Count -eq 0) { $sev = 'INFO' }
            $what = "More than one forest pack is turned on: $(Join-Some $fn 4). Each one replaces X-Plane's trees, so where they overlap the sim has to handle both sets of forests at once."
            if ($shared.Count -gt 0) { $what += " They cover the same $($shared.Count) scenery tile(s)." }
            $what += " On a test PC (RTX 4080 SUPER, 64 GB RAM), simHeaven's forests layer plus Orbx Global_Forests_v2 together froze X-Plane completely about 35 minutes into a flight from State College toward Boston, every time; with either pack alone the same flight was smooth at about 47 FPS, and the trees looked as good or better."
            Add-Finding $sev 'Scenery' (Join-Some $fn 4) $what @(
                'Keep ONE forest pack turned on. Pick whichever trees you like better - fly the same area with each and compare.',
                'Quit X-Plane, open Custom Scenery\scenery_packs.ini in Notepad, and change SCENERY_PACK to SCENERY_PACK_DISABLED at the start of the other forest pack''s line (or turn it off in X-Plane''s scenery settings).',
                'Nothing is deleted; change it back the same way any time.') @{ kind = 'choose'; options = @($fn | ForEach-Object { $keep = $_
                    $others = @($fn | Where-Object { $_ -ne $keep })
                    @{ label = "Keep $keep turned on. Turn off $(Join-Some $others 4)."; act = @{ kind = 'disable'; packs = $others } } }) }
        }

        # --- overlay packs covering the same tiles twice ---
        $ovl = @($on | Where-Object { $_.Pack -and $_.Pack.Kind -eq 'overlay' })
        if ($ovl.Count -ge 2) {
            $tileSets = @{}
            foreach ($e in $ovl) {
                $t = Get-Tiles $e.Pack.Dir
                $tileSets[$e.Name] = @{}; foreach ($x in $t) { $tileSets[$e.Name][$x] = $true }
            }
            $names = @($tileSets.Keys | Sort-Object)
            for ($a = 0; $a -lt $names.Count; $a++) { for ($b = $a + 1; $b -lt $names.Count; $b++) {
                $common = @($tileSets[$names[$a]].Keys | Where-Object { $tileSets[$names[$b]].ContainsKey($_) } | Sort-Object)
                if ($common.Count -gt 0) {
                    Add-Finding 'WARNING' 'Scenery' "$($names[$a]) + $($names[$b])" ("Two overlay sources are both turned on for the same $($common.Count) tile(s) ($(Join-Some $common 5)). " +
                        "Overlays add roads, trees and buildings, so the same area can be drawn twice, which looks odd and costs frame rate.") @(
                        'You normally need only one overlay source per area: the one that came with the ortho scenery you actually use.',
                        'If you''re not sure, leave both on and compare: turn one off (Settings > General > Scenery), fly the area, and see if anything is missing.') @{ kind = 'choose'; options = @(
                        @{ label = "Keep $($names[$a]) turned on. Turn off $($names[$b])."; act = @{ kind = 'disable'; packs = @($names[$b]) } },
                        @{ label = "Keep $($names[$b]) turned on. Turn off $($names[$a])."; act = @{ kind = 'disable'; packs = @($names[$a]) } }) }
                }
            } }
        }
    } else {
        Add-Finding 'WARNING' 'Scenery' 'scenery_packs.ini' "Custom Scenery\scenery_packs.ini doesn't exist. X-Plane creates it at startup, so if X-Plane has run before, something deleted it." @(
            'Start X-Plane once; it will rebuild the file. Then run this check again.')
    }
}

# =====================================================================
# PLUGINS
# =====================================================================
Show-Progress "Checking plugins..."
$LoadedLines = @($LogLines | Where-Object { $_ -match '^Loaded: .+?[\\/]Resources[\\/]plugins[\\/]' })
$loadedTop = @{}
foreach ($l in $LoadedLines) {
    if ($l -match '[\\/]Resources[\\/]plugins[\\/]([^\\/]+?)(?:[\\/]| \()') { $loadedTop[$Matches[1].ToLowerInvariant()] = $true }
}
$Installed = @()
if (Test-Path -LiteralPath $PlDir) {
    foreach ($it in @(Get-ChildItem -LiteralPath $PlDir -Force -ErrorAction SilentlyContinue)) {
        if ($Laminar -contains $it.Name.ToLowerInvariant()) { continue }
        if (-not $it.PSIsContainer) {
            if ($it.Extension -ieq '.xpl') { $Installed += $it.Name; continue }
            if ($it.Extension -match '^\.(zip|7z|rar)$') {
                Add-Finding 'WARNING' 'Plugins' (Rel $it.FullName) "A zipped download is in the plugins folder. X-Plane can't load zipped plugins." @(
                    'Unzip it somewhere else first, read its instructions, then copy only the plugin''s folder into Resources\plugins.',
                    'Move the .zip out of the plugins folder.') (MoveAct $it.FullName)
            } elseif ($it.Extension -match '^\.(exe|msi)$') {
                Add-Finding 'WARNING' 'Plugins' (Rel $it.FullName) "An installer program is in the plugins folder. It doesn't belong here." @('Move it to your Downloads folder.') (MoveAct $it.FullName)
            }
            continue
        }
        $Installed += $it.Name
        $d = $it.FullName
        $win = @()
        $win += @(Get-ChildItem -LiteralPath $d -File -Filter '*.xpl' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(mac|lin)\.xpl$' })
        foreach ($sub in @('64', 'win_x64')) {
            $sd = Join-Path $d $sub
            if (Test-Path -LiteralPath $sd) { $win += @(Get-ChildItem -LiteralPath $sd -File -Filter '*.xpl' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch '^(mac|lin)\.xpl$' }) }
        }
        if ($win.Count -gt 0) { continue }
        $anyXpl = @(Get-ChildItem -LiteralPath $d -Recurse -File -Filter '*.xpl' -Depth 4 -ErrorAction SilentlyContinue)
        $deepWin = @($anyXpl | Where-Object { $_.Name -notmatch '^(mac|lin)\.xpl$' -and $_.Directory.Name -notmatch '^(mac_x64|lin_x64)$' })
        if ($deepWin.Count -gt 0) {
            $where = Rel $deepWin[0].FullName
            $plugRoot = $deepWin[0].Directory
            if ($plugRoot.Name -match '^(64|win_x64)$') { $plugRoot = $plugRoot.Parent }
            Add-Finding 'PROBLEM' 'Plugins' (Rel $d) ("This plugin is installed one or more folders too deep, so X-Plane won't load it. " +
                "Its program file is at $where, but X-Plane only looks directly inside each folder in Resources\plugins (and its 64 / win_x64 folder).") @(
                'Quit X-Plane.',
                "Move the folder '$($plugRoot.Name)' (the one that holds the plugin) up so it sits directly in Resources\plugins.",
                "If '$($it.Name)' is then empty, it can be removed.",
                'Start X-Plane and check the Plugins menu.') @{ kind = 'unnest'; outer = $d; inner = $plugRoot.FullName }
        } elseif ($anyXpl.Count -gt 0) {
            Add-Finding 'PROBLEM' 'Plugins' (Rel $d) "This plugin only has Mac or Linux program files - there's no Windows version in it, so X-Plane on Windows won't load it." @(
                'Download the Windows version from the developer and reinstall.')
        } else {
            $msg = "No plugin program (.xpl) inside, so X-Plane doesn't load this folder as a plugin."
            if (Test-Path -LiteralPath (Join-Path $d 'CSL')) { $msg += " It holds CSL aircraft models, which another plugin (for example a network client or traffic plugin) reads. That's normal." ; $sev = 'INFO' }
            else { $msg += " It may be a data folder used by another plugin, or an incomplete install."; $sev = 'WARNING' }
            Add-Finding $sev 'Plugins' (Rel $d) $msg @('If it''s a data folder for another plugin, nothing to do. Otherwise check the plugin''s install instructions.')
        }
    }
}

# --- Safe Mode leftovers / split plugins ---
$Park = Join-Path $XPRoot 'Plugins_SafeMode'
if (Test-Path -LiteralPath $Park) {
    foreach ($set in @(Get-ChildItem -LiteralPath $Park -Directory -ErrorAction SilentlyContinue)) {
        $items = @(Get-ChildItem -LiteralPath $set.FullName -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'safe_mode_manifest.txt' })
        if ($items.Count -eq 0) { continue }
        foreach ($it in $items) {
            if (Test-Path -LiteralPath (Join-Path $PlDir $it.Name)) {
                $parkedParts = @(Get-ChildItem -LiteralPath $it.FullName -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
                Add-Finding 'PROBLEM' 'Plugins' $it.Name ("This plugin is split in two: part of it is in Resources\plugins\$($it.Name) and the rest is still parked in $(Rel $it.FullName) " +
                    "($(Join-Some $parkedParts 6)). It may not work properly until it's whole again. This happens when a file was in use during Safe Mode (often a helper app that runs in the background).") @(
                    'Quit X-Plane.',
                    'Close any helper app that belongs to this plugin (look in the system tray, the small icons by the clock - for AFC_Bridge that''s the Honeycomb Configurator).',
                    'Run Safe Mode (option 7 in the Troubleshooter menu) and choose 2 (Leave Safe Mode). It merges the missing pieces back without overwriting anything.',
                    'Run this check again to confirm.')
            }
        }
        $notInst = @($items | Where-Object { -not (Test-Path -LiteralPath (Join-Path $PlDir $_.Name)) } | ForEach-Object { $_.Name })
        if ($notInst.Count -gt 0) {
            Add-Finding 'WARNING' 'Plugins' (Rel $set.FullName) ("Safe Mode is still holding these plugins outside X-Plane, so they won't load: " + (Join-Some $notInst 10) + ".") @(
                'If your test is finished: quit X-Plane, run Safe Mode (option 7 in the Troubleshooter menu) and choose 2 (Leave Safe Mode).')
        }
    }
}
$seenDis = @{}
foreach ($cand in @('Plugins_Disabled', 'Disabled Plugins', (Join-Path 'Resources' 'plugins (disabled)'), (Join-Path 'Resources' 'plugins_disabled'), (Join-Path 'Resources' 'Disabled Plugins'))) {
    $p = Join-Path $XPRoot $cand
    if (-not (Test-Path -LiteralPath $p)) { continue }
    $key = (Get-Item -LiteralPath $p).FullName.ToLowerInvariant()
    if ($seenDis.ContainsKey($key)) { continue }
    $seenDis[$key] = $true
    $its = @(Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    if ($its.Count -gt 0) {
        Add-Finding 'INFO' 'Plugins' (Rel $p) "This folder holds plugin(s) set aside by hand, so they don't load: $(Join-Some $its 10)." @('Nothing to do if that''s on purpose. To use one again, move it back into Resources\plugins.')
    }
}

# --- FlyWithLua scripts (a common cause of stutters and odd behaviour) ---
$fwl = Join-Path $PlDir (Join-Path 'FlyWithLua' 'Scripts')
if (Test-Path -LiteralPath $fwl) {
    $luas = @(Get-ChildItem -LiteralPath $fwl -File -Filter '*.lua' -ErrorAction SilentlyContinue | ForEach-Object { $_.Name })
    if ($luas.Count -gt 0) {
        Add-Finding 'INFO' 'Plugins' 'FlyWithLua scripts' ("These Lua scripts run every flight: " + (Join-Some $luas 15) + ".") @(
            'Scripts are a common cause of stutters. If you troubleshoot, try moving them into "Scripts (disabled)" one at a time.')
    }
}

# --- did each plugin load in the last session? ---
if ($LogLines.Count -gt 0 -and $LoadedLines.Count -gt 0) {
    $notLoaded = @($Installed | Where-Object { -not $loadedTop.ContainsKey($_.ToLowerInvariant()) })
    $broken = @($Findings | Where-Object { $_.Area -eq 'Plugins' } | ForEach-Object { ($_.Item -split '[\\/]')[-1] })
    $notLoaded = @($notLoaded | Where-Object { $broken -notcontains $_ })
    if ($notLoaded.Count -gt 0) {
        $sev = 'INFO'
        $what = "Installed now, but NOT loaded in the last X-Plane session (per Log.txt): " + (Join-Some $notLoaded 12) + "."
        if ($notLoaded.Count -le 2 -and -not (Test-Path -LiteralPath $Park)) { $sev = 'WARNING' }
        $what += " That's normal if you ran Safe Mode or installed them after that session; otherwise X-Plane may have failed to load them."
        Add-Finding $sev 'Plugins' 'Plugins not loaded last time' $what @(
            'Start X-Plane, then run this check again after you quit.',
            'If one still shows here, search Log.txt for its name to see the error, and check it''s the Windows / X-Plane 12 version.')
    }
}

# =====================================================================
# NAVIGATION DATA  (known clashes between nav data and aircraft)
# =====================================================================
# X-Crafts E-Jets: the FMC crashes ("Run-Time Check Failure #2 - Stack around the variable 'tempc' was corrupted")
# when it reads an airport whose procedure file has helicopter records (HAPPCH / HPRDAT lines). Navigraph's
# cycle 2612 added them for KLGA and KJFK. Found 2026-11-29.
$ejets = @()
$acDir = Join-Path $XPRoot 'Aircraft'
if (Test-Path -LiteralPath $acDir) { $ejets = @(Get-ChildItem -LiteralPath $acDir -Directory -Recurse -Depth 3 -ErrorAction SilentlyContinue | Where-Object { $_.Name -eq 'erj_functions' }) }
if ($ejets.Count -gt 0) {
    Show-Progress "Checking navigation data for the E-Jets..."
    $cifp = Join-Path (Join-Path $XPRoot 'Custom Data') 'CIFP'
    if (-not (Test-Path -LiteralPath $cifp)) { $cifp = Join-Path (Join-Path (Join-Path $XPRoot 'Resources') 'default data') 'CIFP' }
    $heli = @()
    if (Test-Path -LiteralPath $cifp) {
        foreach ($f in [IO.Directory]::EnumerateFiles($cifp, '*.dat')) {
            $sr = $null
            try {
                $sr = New-Object IO.StreamReader($f)
                for ($i = 0; $i -lt 3; $i++) {
                    $ln = $sr.ReadLine(); if ($null -eq $ln) { break }
                    if ($ln.StartsWith('HAPPCH') -or $ln.StartsWith('HPRDAT') -or $ln.StartsWith('HSID') -or $ln.StartsWith('HSTAR')) { $heli += [IO.Path]::GetFileNameWithoutExtension($f); break }
                }
            } catch { } finally { if ($sr) { $sr.Close() } }
        }
    }
    if ($heli.Count -gt 0) {
        Add-Finding 'WARNING' 'Navigation data' ('E-Jets + ' + (Join-Some $heli 8)) ("You have the X-Crafts E-Jets, and your navigation data has helicopter approaches for $($heli.Count) airport(s): $(Join-Some $heli 12). " +
            "The E-Jets' FMC crashes when it reads these: loading a flight plan to or from one of them shows a 'Debug Error! Run-Time Check Failure #2 - Stack around the variable 'tempc' was corrupted' box, and clicking Abort closes X-Plane.") @(
            'If the box appears, click Ignore (twice) - X-Plane keeps running. Do not click Abort.',
            'Until X-Crafts fixes the E-Jets, fly to or from these airports in another aircraft, or ask on the X-Crafts forum.',
            "Advanced: back up the airport's file in $(Rel $cifp), then delete the lines that start with HAPPCH or HPRDAT at the top of it. Your next Navigraph update puts them back.")
    }
}

# =====================================================================
# LOG.TXT  (what X-Plane complained about last time)
# =====================================================================
Show-Progress "Reading Log.txt..."
if ($LogLines.Count -gt 0) {
    # missing scenery resources, grouped by pack
    $miss = @{}
    foreach ($l in $LogLines) {
        if ($l -match "Failed to find resource '([^']+)', referenced from (?:file|scenery package) '(?:Custom Scenery[\\/])?([^\\/']+)") {
            $pk = $Matches[2]; $res = $Matches[1]
            if (-not $miss.ContainsKey($pk)) { $miss[$pk] = New-Object System.Collections.Generic.List[string] }
            if (-not $miss[$pk].Contains($res)) { $miss[$pk].Add($res) }
        }
    }
    foreach ($pk in $miss.Keys) {
        $r = $miss[$pk]
        $prefixes = @($r | ForEach-Object { ($_ -split '/')[0] } | Sort-Object -Unique)
        if ($r.Count -ge 5) {
            Add-Finding 'WARNING' 'Scenery (Log.txt)' $pk ("X-Plane couldn't find $($r.Count) object(s) this pack uses, for example: $(Join-Some $r 3). " +
                "Usually the pack needs a scenery library that isn't installed (these names start with: $(Join-Some $prefixes 5)).") @(
                'Read the pack''s readme / product page for "required libraries" and install any you''re missing (common ones: OpenSceneryX, MisterX Library, SAM, R2 Library, Flags of the World).',
                'Libraries go in Custom Scenery like any other pack.')
        } else {
            Add-Finding 'INFO' 'Scenery (Log.txt)' $pk ("X-Plane couldn't find $($r.Count) small item(s) used by this pack: $(Join-Some $r 3). Usually cosmetic (a missing texture or sign).") @(
                'Nothing to do unless you see something obviously broken in that scenery.')
        }
    }

    # plugin errors
    $plAll = @($LogLines | Where-Object { $_ -match '(?i)(E/PLG|failed to load plugin|couldn.t load plugin|error loading plugin|unable to load plugin)' })
    # "This is discouraged" lines are X-Plane nudging a developer about coding style - not a problem for the user
    $plNote = @($plAll | Where-Object { $_ -match '(?i)discouraged' })
    $plErr  = @($plAll | Where-Object { $_ -notmatch '(?i)discouraged' })
    if ($plNote.Count -gt 0) {
        $who = @($plNote | ForEach-Object { if ($_ -match 'E/PLG:\s*(.+?)\s+(V[\d.]+\s+)?called') { $Matches[1] } } | Sort-Object -Unique)
        Add-Finding 'INFO' 'Plugins (Log.txt)' 'Developer notices' ("X-Plane logged $($plNote.Count) 'this is discouraged' notice(s) about how a plugin is written" + $(if ($who.Count) { " ($(Join-Some $who 4))" } else { '' }) + ". These are messages for the plugin's developer, not errors in your install.") @(
            'Nothing to do. A future update of that plugin will usually make them go away.')
    }
    if ($plErr.Count -gt 0) {
        Add-Finding 'WARNING' 'Plugins (Log.txt)' 'Plugin errors' ("X-Plane reported $($plErr.Count) plugin error line(s), for example: " + ($plErr[0].Trim()) ) @(
            'Search Log.txt for that line. Most often the plugin is the wrong version (XP11 / Mac / Linux) or needs an update.')
    }

    # joystick axes X-Plane thinks need calibrating
    $over = @{}
    foreach ($l in $LogLines) { if ($l -match 'CALIBRATION OVERRIDE: (.+?) Axis #(\d+)') { $over["$($Matches[1])#$($Matches[2])"] = $true } }
    $unc = @()
    foreach ($l in $LogLines) {
        if ($l -match 'UNCALIBRATED AXIS DETECTED: (.+?) Axis #(\d+), assigned to (\S+),') {
            $dev = ($Matches[1] -replace '\s*\(VID:.*$', ''); $ax = $Matches[2]; $use = $Matches[3]
            if ($use -eq 'joy_use_none') { continue }
            if ($over.ContainsKey("$($Matches[1])#$ax")) { continue }
            $unc += "$dev axis $ax ($($use -replace '^joy_use_', ''))"
        }
    }
    if ($unc.Count -gt 0) {
        Add-Finding 'WARNING' 'Controls (Log.txt)' 'Joystick calibration' ("X-Plane says these axes you use are not calibrated: $(Join-Some ($unc | Sort-Object -Unique) 6). Uncalibrated axes can give jumpy or partial control movement.") @(
            'In X-Plane: Settings > Joystick > pick the device > Calibrate, and move every axis through its full range.')
    }

    # X-Plane fell behind loading scenery
    $rl = @($LogLines | Where-Object { $_ -match 'Runloop is backed up' })
    if ($rl.Count -gt 0) {
        $worst = 0.0
        foreach ($l in $rl) { if ($l -match 'estimated runtime: ([\d.]+)s') { $v = [double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture); if ($v -gt $worst) { $worst = $v } } }
        Add-Finding 'INFO' 'Performance (Log.txt)' 'Scenery loading fell behind' ("$($rl.Count) time(s) X-Plane reported its background loading queue was backed up (worst: about $([math]::Round($worst, 0)) s of work waiting). " +
            "This happens when the aircraft flies into new scenery faster than it can be loaded, often with heavy scenery (simHeaven, ortho) and high settings.") @(
            'Not an install problem. If you see pauses or blurry ground at those times, lower scenery-related settings or turn off heavy packs to compare.')
    }

    # road-network repairs in DSFs (harmless)
    $dsf = @{}
    foreach ($l in $LogLines) { if ($l -match "E/DSF: The DSF Custom Scenery/([^/]+)/.+problems with its road network") { $dsf[$Matches[1]] = 1 + [int]$dsf[$Matches[1]] } }
    foreach ($k in $dsf.Keys) {
        Add-Finding 'INFO' 'Scenery (Log.txt)' $k "X-Plane quietly repaired small road-network errors in $($dsf[$k]) tile(s) of this pack. Harmless - it's in the developer's data, not your install." @('Nothing to do.')
    }
    if ($LastAircraft) {
        Add-Finding 'INFO' 'Last flight' $LastAircraft "This is the aircraft file your last flight used (from Log.txt)." @('Useful for checking you flew the copy and version you meant to.')
    }
}

# =====================================================================
# REPORT
# =====================================================================
function Wrap([string]$text, [int]$width, [string]$indent) {
    $out = New-Object System.Collections.Generic.List[string]
    $line = ''
    foreach ($w in ($text -split ' ')) {
        if ($line.Length -gt 0 -and ($line.Length + 1 + $w.Length) -gt $width) { $out.Add($indent + $line); $line = $w }
        elseif ($line.Length -gt 0) { $line += ' ' + $w }
        else { $line = $w }
    }
    if ($line.Length -gt 0) { $out.Add($indent + $line) }
    return $out
}
$order = @{ 'PROBLEM' = 0; 'WARNING' = 1; 'INFO' = 2 }
$sorted = @($Findings | Sort-Object @{ Expression = { $order[$_.Sev] } }, Area, Item)
$nP = @($Findings | Where-Object { $_.Sev -eq 'PROBLEM' }).Count
$nW = @($Findings | Where-Object { $_.Sev -eq 'WARNING' }).Count
$nI = @($Findings | Where-Object { $_.Sev -eq 'INFO' }).Count

$R = New-Object System.Collections.Generic.List[string]
$R.Add('X-PLANE INSTALL CHECK')
$R.Add('=====================')
$R.Add("Checked:   $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
$R.Add("X-Plane:   $XPRoot")
if ($LogInfo) { foreach ($x in (Wrap $LogInfo 95 '           ')) { $R.Add($x) } }
if ($Live) { $R.Add('Run from:  inside X-Plane, while it was running. Log.txt notes cover this session so far.') }
$R.Add("Scanned:   $($Active.Count) aircraft files, $($Packs.Count) Custom Scenery folders, $($Installed.Count) add-on plugins")
$R.Add('')
$R.Add("RESULT:    $nP PROBLEM(S)   $nW WARNING(S)   $nI NOTE(S)")
$R.Add('')
$R.Add('  PROBLEM = installed wrong; X-Plane won''t use it as intended. Worth fixing.')
$R.Add('  WARNING = probably not what you want; check it.')
$R.Add('  INFO    = good to know; usually nothing to do.')
$R.Add('')
$R.Add('This check only LOOKS. It did not move, rename or delete anything.')
$R.Add('Before you fix anything: quit X-Plane, and MOVE things to a holding folder rather than deleting them,')
$R.Add('so you can put them back if something goes wrong.')
$n = 0
$lastSev = ''
foreach ($f in $sorted) {
    if ($f.Sev -ne $lastSev) {
        $R.Add('')
        $R.Add('')
        $hdr = switch ($f.Sev) { 'PROBLEM' { 'PROBLEMS' } 'WARNING' { 'WARNINGS' } default { 'NOTES (INFO)' } }
        $R.Add("==================== $hdr ====================")
        $lastSev = $f.Sev
    }
    $n++
    $R.Add('')
    $R.Add("$n. [$($f.Sev)] $($f.Area): $($f.Item)")
    foreach ($x in (Wrap $f.What 92 '     ')) { $R.Add($x) }
    if ($f.Fix -and $f.Fix.Count -gt 0) {
        $R.Add('   What to do:')
        $s = 0
        foreach ($step in $f.Fix) {
            if ($step.StartsWith('   ')) {
                foreach ($x in (Wrap $step.Trim() 86 '          ')) { $R.Add($x) }
            } else {
                $s++
                $w = @(Wrap $step 86 '')
                $R.Add("     $s. $($w[0])")
                for ($k = 1; $k -lt $w.Count; $k++) { $R.Add("        $($w[$k])") }
            }
        }
    }
}
if ($Findings.Count -eq 0) { $R.Add(''); $R.Add('Nothing found. Everything looks installed the way X-Plane expects.') }
$R.Add('')
$R.Add('-- end of report --')

if ($PlanOut) {
    $plan = @($sorted | Where-Object { $_.Act } | ForEach-Object { @{ sev = $_.Sev; area = $_.Area; item = $_.Item; what = $_.What; act = $_.Act } })
    $json = ConvertTo-Json -InputObject @{ xproot = $XPRoot; items = $plan } -Depth 10
    [IO.File]::WriteAllText($PlanOut, $json, (New-Object Text.UTF8Encoding($false)))
}

$stamp = Get-Date -Format 'yyyy-MM-dd_HHmm'
# (PowerShell names ignore case: $outFile below IS the -OutFile parameter)
if ($outFile) {
    $od = Split-Path -Parent $outFile
    if ($od -and -not (Test-Path -LiteralPath $od)) { New-Item -ItemType Directory -Path $od -Force | Out-Null }
} else { $outFile = Join-Path $OutDir "Install_Check_$stamp.txt" }
$R | Set-Content -LiteralPath $outFile -Encoding ASCII

# =====================================================================
# THE BROWSER REPORT (2026-12-16): Install_Check_<date_time>.html next to the .txt
# Same look as the flight report's browser version. One self-contained file: no internet, no scripts.
# The plugin's report window shows "Open full report (browser)" when this file exists.
# =====================================================================
$htmlOut = [IO.Path]::ChangeExtension($outFile, '.html')
try {
    function E([string]$t) { return [System.Net.WebUtility]::HtmlEncode($t) }
    $H = New-Object System.Text.StringBuilder
    function W([string]$t) { [void]$H.Append($t) }
    $when = Get-Date
    W '<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">'
    W ('<title>' + (E ("Install Check " + $when.ToString('yyyy-MM-dd HH:mm'))) + '</title>')
    W @'
<style>
*{box-sizing:border-box}body{margin:0;background:#EEF1F4;color:#14202C;font-family:"Segoe UI",system-ui,-apple-system,sans-serif;font-size:15px}
a{color:#1F5FBF}.wrap{max-width:1180px;margin:0 auto;padding:24px;display:flex;flex-direction:column;gap:24px}
header.top{background:#14202C;color:#F4F6F8}header.top .wrap{padding:12px 24px;flex-direction:row;flex-wrap:wrap;justify-content:space-between;align-items:center;gap:12px}
.brand{font-weight:600;font-size:15px}.brand small{display:block;font-weight:400;font-size:12px;color:#A9B6C4;margin-top:2px}
.btn{display:inline-block;border-radius:8px;padding:7px 14px;font-size:13px;font-weight:600;text-decoration:none;border:0;cursor:pointer;font-family:inherit}
.btn.light{background:#26394B;color:#E7ECF1}
.hero{display:flex;flex-wrap:wrap;gap:16px;align-items:flex-end;justify-content:space-between}
.hero h1{margin:0;font-size:34px;letter-spacing:.01em}.hero .sub{margin-top:6px;color:#4A5A6A;font-size:14px}
.pill{border-radius:999px;padding:7px 16px;font-weight:600;font-size:14px}.ok{background:#E6F4EA;color:#14532D}.note{background:#FFF4E5;color:#7C3A06}.warn{background:#FDECEC;color:#7F1D1D}
.tiles{display:grid;grid-template-columns:repeat(auto-fit,minmax(180px,1fr));gap:12px}
.tile{background:#fff;border-radius:12px;padding:18px}.tile .k{font-size:13px;color:#4A5A6A}.tile .v{font-family:Consolas,"Cascadia Mono",monospace;font-size:34px;font-weight:600;margin-top:4px}.tile .s{font-size:13px;color:#4A5A6A;margin-top:2px}
.tile.note{background:#FFF4E5}.tile.note .k,.tile.note .v,.tile.note .s{color:#7C3A06}.tile.warn{background:#FDECEC}.tile.warn .k,.tile.warn .v,.tile.warn .s{color:#7F1D1D}
.card{background:#fff;border-radius:12px;padding:22px}.card h2{margin:0 0 6px;font-size:22px}.card .lead{margin:0 0 16px;color:#4A5A6A;font-size:14px}
.find{border:1px solid #DCE3EA;border-radius:10px;padding:16px;margin-top:12px}.find .h{display:flex;gap:10px;align-items:baseline;font-weight:600;flex-wrap:wrap}
.find .area{color:#4A5A6A;font-weight:400}.find .item{word-break:break-word}.find p{margin:10px 0 0;line-height:1.55;font-size:14px}
.find .todo{margin:12px 0 0;font-size:13px;font-weight:600;color:#33414F}.find ol{margin:6px 0 0;padding-left:22px;font-size:14px;line-height:1.55}.find ol .more{color:#4A5A6A;margin-top:2px}
.tag{border-radius:6px;padding:2px 8px;font-size:12px;font-weight:600;flex:none;background:#E8EDF2;color:#33414F}.tag.note{background:#FFF4E5;color:#7C3A06}.tag.warn{background:#FDECEC;color:#7F1D1D}
.tip{background:#F5F7F9;border-radius:10px;padding:14px 16px;font-size:14px;line-height:1.55;color:#33414F}
footer{font-size:13px;color:#4A5A6A;display:flex;flex-wrap:wrap;gap:8px;justify-content:space-between}
</style></head><body>
'@
    $txtName = [IO.Path]::GetFileName($outFile)
    W '<header class="top"><div class="wrap"><div class="brand">X-Plane Troubleshooter &middot; Install Check<small>Looks for add-ons installed the wrong way. It only looks: nothing was changed.</small></div>'
    W ('<div><a class="btn light" href="' + (E $txtName) + '">Text version</a></div></div></header>')
    W '<div class="wrap">'
    # hero
    $sub = @($when.ToString('ddd d MMM yyyy, HH:mm'), $XPRoot, "$($Active.Count) aircraft files, $($Packs.Count) scenery folders, $($Installed.Count) add-on plugins checked")
    if ($nP -gt 0) { $vClass = 'warn'; $vText = "$nP problem$(if ($nP -ne 1) { 's' }) to fix" }
    elseif ($nW -gt 0) { $vClass = 'note'; $vText = "$nW warning$(if ($nW -ne 1) { 's' }) to check" }
    else { $vClass = 'ok'; $vText = 'Everything installed correctly' }
    W ('<section class="hero"><div><h1>Install Check</h1><div class="sub">' + (E ($sub -join '  |  ')) + '</div></div><span class="pill ' + $vClass + '">' + (E $vText) + '</span></section>')
    if ($Live) { W '<div class="tip">Run from inside X-Plane while it was running, so the notes taken from Log.txt cover this session so far. To fix anything, quit X-Plane first, then use option 4 (Fix install problems) in X-Plane Troubleshooter.bat. It shows what it will do, asks first, and can undo it.</div>' }
    else { W '<div class="tip">To fix anything, quit X-Plane, then use option 4 (Fix install problems) in X-Plane Troubleshooter.bat. It shows what it will do, asks first, and can undo it.</div>' }
    # tiles
    W '<section class="tiles">'
    W ('<div class="tile' + $(if ($nP) { ' warn' } else { '' }) + '"><div class="k">Problems</div><div class="v">' + $nP + '</div><div class="s">Installed wrong. Worth fixing.</div></div>')
    W ('<div class="tile' + $(if ($nW) { ' note' } else { '' }) + '"><div class="k">Warnings</div><div class="v">' + $nW + '</div><div class="s">Probably not what you want. Check them.</div></div>')
    W ('<div class="tile"><div class="k">Notes</div><div class="v">' + $nI + '</div><div class="s">Good to know. Usually nothing to do.</div></div>')
    W '</section>'
    # findings, one card per severity
    $n = 0
    foreach ($sv in @(@('PROBLEM', 'Problems', 'warn', 'Installed wrong: X-Plane won''t use these as intended.'),
                      @('WARNING', 'Warnings', 'note', 'Probably not what you want. Check each one.'),
                      @('INFO', 'Notes', '', 'Good to know. Usually nothing to do.'))) {
        $list = @($sorted | Where-Object { $_.Sev -eq $sv[0] })
        if ($list.Count -eq 0) { continue }
        W ('<section class="card"><h2>' + $sv[1] + '</h2><p class="lead">' + (E $sv[3]) + '</p>')
        foreach ($f in $list) {
            $n++
            W ('<div class="find"><div class="h"><span class="tag ' + $sv[2] + '">' + $n + '. ' + $f.Sev + '</span><span class="area">' + (E $f.Area) + '</span><span class="item">' + (E $f.Item) + '</span></div>')
            W ('<p>' + (E $f.What) + '</p>')
            if ($f.Fix -and @($f.Fix).Count -gt 0) {
                W '<div class="todo">What to do</div><ol>'
                $open = $false
                foreach ($step in $f.Fix) {
                    if ($step.StartsWith('   ') -and $open) { W ('<div class="more">' + (E $step.Trim()) + '</div>'); continue }
                    if ($open) { W '</li>' }
                    W ('<li>' + (E $step.Trim())); $open = $true
                }
                if ($open) { W '</li>' }
                W '</ol>'
            }
            W '</div>'
        }
        W '</section>'
    }
    if ($Findings.Count -eq 0) { W '<section class="card"><h2>Nothing found</h2><p class="lead">Everything looks installed the way X-Plane expects.</p></section>' }
    W ('<footer><span>This check only LOOKS. It did not move, rename or delete anything.</span><span>' + (E $txtName) + '</span></footer>')
    W '</div></body></html>'
    [IO.File]::WriteAllText($htmlOut, $H.ToString(), (New-Object System.Text.UTF8Encoding $false))
} catch {
    Write-Host "(The browser version could not be written: $($_.Exception.Message))" -ForegroundColor DarkGray
    $htmlOut = $null
}

Write-Host ""
$col = 'Green'; if ($nW -gt 0) { $col = 'Yellow' }; if ($nP -gt 0) { $col = 'Red' }
Write-Host "Found: $nP problem(s), $nW warning(s), $nI note(s)." -ForegroundColor $col
foreach ($f in @($sorted | Where-Object { $_.Sev -ne 'INFO' })) {
    $c = 'Yellow'; if ($f.Sev -eq 'PROBLEM') { $c = 'Red' }
    Write-Host ("  [{0}] {1}: {2}" -f $f.Sev, $f.Area, $f.Item) -ForegroundColor $c
}
Write-Host ""
Write-Host "Full report with what to do: $outFile" -ForegroundColor Cyan
if ($htmlOut) { Write-Host "In your browser: $htmlOut" -ForegroundColor Cyan }
if (-not $NoOpen) { try { Start-Process notepad.exe -ArgumentList "`"$outFile`"" } catch { } }
