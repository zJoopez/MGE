# Builds the release zips:
#   mge.zip:      mge/ with the script, LICENSE, README, the sample assets and the video converter
#                 (tools/video_convert.*). Unzipped into data/script it gives data/script/mge/mge.lua, loaded
#                 with /ls mge/mge.lua.
#   atmoplay.zip: Atmo Play, the small player script for playable atmo mods ($AtmoPlayModules below), next
#                 to mge.zip. Unzipped: data/script/atmoplay/atmoplay.lua, loaded with /ls atmoplay/atmoplay.lua.
#
#   powershell -ExecutionPolicy Bypass -File mge/tools/package.ps1            -> data/script/mge.zip, atmoplay.zip
#   powershell -ExecutionPolicy Bypass -File mge/tools/package.ps1 -Out x.zip
#   or double-click tools/build.cmd (keeps the window open to show the result)
#
#   ... -KeepComments                                                            -> the .lua files as they are
#   ... -Publish                        -> also commits the zip's contents on top of origin/main and pushes it
#
# -Publish: main holds the release build, not the source. Its files are replaced with the zip's (stripped
# comments, no docs/tests/tools) in one commit "Release build from <branch> (<sha>)" on top of origin/main,
# pushed, and local main moved to it. Done in a temporary worktree, the current checkout isn't touched.
# Uncommitted changes to shipped files stop it (main would get code no commit has); nothing is
# committed when main already matches the build. Not with -KeepComments.
#
# What goes in: the files git tracks (as they are in the working tree), minus the developer-only ones
# below, plus $SampleAssets (assets/ is gitignored: converted maps and the user's own exports stay out).
# An untracked .lua file under mge/ stops the build: it would be missing from the zip.
# The tests run first when Lua 5.1 is found, a failure stops the build.
# The .lua files go in without their comments (tools/strip_comments.lua: comment lines removed, no gaps;
# so an error from a release names the stripped file's line, not the source's). Each one is checked:
# `luac -s` of the original and the stripped file must give the same code (tools/same_bytecode.lua: the
# bytes, apart from where each function starts and ends in the source), any difference stops the build.
param(
    [string]$Out,
    [string]$Lua = "$env:LOCALAPPDATA\Programs\Lua51\lua5.1.exe",
    [string]$Luac = "$env:LOCALAPPDATA\Programs\Lua51\luac5.1.exe",
    [switch]$SkipTests,
    [switch]$KeepComments,
    [switch]$Publish,
    [string]$Remote = "origin"
)
$ErrorActionPreference = "Stop"
if ($Publish -and $KeepComments) { throw "-Publish ships the stripped build, leave out -KeepComments" }

$repo = Split-Path -Parent $PSScriptRoot # mge/ (the repo), tools/ is in it
if (-not $Out) { $Out = Join-Path (Split-Path -Parent $repo) "mge.zip" } # next to the repo, in data/script

# tracked, but only for working on MGE
$DevOnly = @("^\.gitignore$", "^\.gitattributes$","^docs/", "^tests/", "^tools/(?!video_convert\.)", "^atmoplay/debuglog\.lua$")
# examples shipped with the release (assets/ isn't tracked)
$SampleAssets = @(
    "mge/assets/obj/katana.tbm", "mge/assets/obj/paddle.tbm", "mge/assets/obj/scooter.tbm",
    "mge/assets/player/bnt.tbm", "mge/assets/player/car.tbm", "mge/assets/player/fat.tbm",
    "mge/assets/player/mma.tbm",
    "mge/assets/atmo/Tori_top.atmo" # also makes the folder Export writes atmo pieces to
)
# Atmo Play's release (atmoplay.zip): its entry atmoplay.lua and these modules (atmoplay/), what the player
# script loads. mge.zip has them too (MGE writes playable mods and tests them with the same code)
$AtmoPlayModules = @("mat3.lua", "format.lua", "colliders.lua", "pool.lua", "driver.lua", "events.lua", "flight.lua", "dynamics.lua", "drawer.lua", "video.lua", "runtime.lua", "ui.lua")

Push-Location $repo
try {
    if (-not $SkipTests) {
        if (Test-Path $Lua) {
            & $Lua "tests/run.lua"
            if ($LASTEXITCODE -ne 0) { throw "tests failed, nothing packaged (-SkipTests to build anyway)" }
        } else {
            Write-Warning "Lua 5.1 not found at $Lua, tests skipped"
        }
    }

    $dirty = git status --porcelain --untracked-files=no
    if ($Publish) {
        # changes to developer-only files don't reach main, only the shipped ones matter
        $shipped = @($dirty | ForEach-Object { $_.Substring(3) } |
            Where-Object { $path = $_; -not ($DevOnly | Where-Object { $path -match $_ }) })
        if ($shipped.Count -gt 0) {
            throw "commit these first, -Publish only ships committed code:`n$($shipped -join "`n")"
        }
    } elseif ($dirty) { Write-Warning "uncommitted changes go into the zip:`n$($dirty -join "`n")" }
    # any file: textures and other assets the scripts load are shipped from git too
    $untracked = @(git ls-files --others --exclude-standard -- "mge.lua" "mge" "atmoplay.lua" "atmoplay" "build.txt")
    if ($untracked.Count -gt 0) {
        throw "untracked files would be missing from the zip (git add them):`n$($untracked -join "`n")"
    }
    # each copy's entries find their own folder by this id (the game gives scripts no path): build.txt
    # beside them holds it, and so does their BUILD line
    $Build = "{0}-{1}" -f (git rev-parse --short HEAD).Trim(), (Get-Date -Format "yyyyMMddHHmm")
    $Stamped = @{ "build.txt" = "dev"; "mge.lua" = 'local BUILD = "dev"'; "atmoplay.lua" = 'local BUILD = "dev"' }
    $strip = -not $KeepComments
    if ($strip -and -not ((Test-Path $Lua) -and (Test-Path $Luac))) {
        throw "Lua 5.1 ($Lua, $Luac) is needed to strip comments (-KeepComments to build without)"
    }

    $files = @(git ls-files | Where-Object { $path = $_; -not ($DevOnly | Where-Object { $path -match $_ }) })
    foreach ($asset in $SampleAssets) {
        if (Test-Path $asset) { $files += $asset } else { Write-Warning "sample asset missing: $asset" }
    }
    $files = $files | Sort-Object -Unique

    Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
    # stripped .lua files are written here first, checked, then zipped
    $stage = Join-Path ([System.IO.Path]::GetTempPath()) ("mge-package-" + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $stage | Out-Null
    $script:stripped, $script:before, $script:after = 0, 0, 0
    $script:shipped = @{} # repo file -> its shipped copy: Atmo Play's files go in both zips, stripped once

    # a repo file without comments: a .lua file's stripped copy (checked: the same code), anything else as it is
    function Get-Stripped([string]$file) {
        $source = Join-Path $repo $file
        if (-not ($strip -and $file -match "\.lua$")) { return $source }
        if ($script:shipped.ContainsKey($file)) { return $script:shipped[$file] }
        $staged = Join-Path $stage ($file -replace "[\\/]", "_")
        & $Lua "tools/strip_comments.lua" $source $staged
        if ($LASTEXITCODE -ne 0) { throw "stripping comments failed: $file" }
        # only comments and spacing may differ: the same bytecode without line info
        & $Luac -s -o "$stage\a.luac" $source
        if ($LASTEXITCODE -ne 0) { throw "doesn't compile: $file" }
        & $Luac -s -o "$stage\b.luac" $staged
        if ($LASTEXITCODE -ne 0) { throw "stripped file doesn't compile: $file" }
        # the same code apart from the functions' source lines (stripping moves those)
        & $Lua "tools/same_bytecode.lua" "$stage\a.luac" "$stage\b.luac"
        if ($LASTEXITCODE -ne 0) { throw "stripping comments changed the code of $file (tools/strip_comments.lua)" }
        $script:before += (Get-Item $source).Length
        $script:after += (Get-Item $staged).Length
        $script:stripped++
        $script:shipped[$file] = $staged
        return $staged
    }

    # the file that goes into a zip for a repo file: stripped, and the build's id in the files that name it
    function Get-Shipped([string]$file) {
        $path = Get-Stripped $file
        if (-not $Stamped.ContainsKey($file)) { return $path }
        $text = [System.IO.File]::ReadAllText($path)
        $mark = $Stamped[$file]
        $at = $text.IndexOf($mark)
        if ($at -lt 0 -or $text.IndexOf($mark, $at + 1) -ge 0) { throw "$file needs exactly one '$mark' to stamp" }
        $text = $text.Substring(0, $at) + $mark.Replace("dev", $Build) + $text.Substring($at + $mark.Length)
        $out = Join-Path $stage ("stamped_" + ($file -replace "[\\/]", "_"))
        [System.IO.File]::WriteAllText($out, $text, (New-Object System.Text.UTF8Encoding $false))
        return $out
    }

    # writes a zip from @{ file = <repo path>; entry = <path in the zip> } pairs (forward slashes: the zip
    # opens the same on every platform)
    function Write-Zip([string]$path, $entries) {
        $temp = "$path.tmp"
        if (Test-Path $temp) { Remove-Item $temp -Force }
        $zip = [System.IO.Compression.ZipFile]::Open($temp, "Create")
        try {
            foreach ($e in $entries) {
                [void][System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, (Get-Shipped $e.file),
                    $e.entry, "Optimal")
            }
        } finally {
            $zip.Dispose()
        }
        Move-Item $temp $path -Force
        $size = [math]::Round((Get-Item $path).Length / 1KB)
        Write-Host "wrote $path ($(@($entries).Count) files, $size KB)"
    }

    try {
        Write-Zip $Out @($files | ForEach-Object { @{ file = $_; entry = "mge/" + ($_ -replace "\\", "/") } })
        # Atmo Play, the player script for MGE's playable atmo mods: its own small zip next to mge.zip. Unzipped
        # into data/script: data/script/atmoplay/atmoplay.lua, loaded with /ls atmoplay/atmoplay.lua
        $atmoPlayOut = Join-Path (Split-Path -Parent $Out) "atmoplay.zip"
        $atmoPlay = @(@{ file = "atmoplay.lua"; entry = "atmoplay/atmoplay.lua" })
        foreach ($module in $AtmoPlayModules) {
            $atmoPlay += @{ file = "atmoplay/$module"; entry = "atmoplay/atmoplay/$module" }
        }
        # the folder video frames are written into (scripts can't create it)
        $atmoPlay += @{ file = "atmoplay/video/readme.txt"; entry = "atmoplay/atmoplay/video/readme.txt" }
        # the players' video folders (a mod and its video shared apart): data/script/atmoplay/videos/<name>/
        $atmoPlay += @{ file = "videos/readme.txt"; entry = "atmoplay/videos/readme.txt" }
        $atmoPlay += @{ file = "docs/atmoplay-readme.md"; entry = "atmoplay/README.md" }
        $atmoPlay += @{ file = "LICENSE"; entry = "atmoplay/LICENSE" }
        $atmoPlay += @{ file = "build.txt"; entry = "atmoplay/build.txt" }
        Write-Zip $atmoPlayOut $atmoPlay
    } finally {
        Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($strip) {
        Write-Host ("comments stripped from {0} .lua files: {1} KB -> {2} KB, code checked unchanged" -f `
            $script:stripped, [math]::Round($script:before / 1KB), [math]::Round($script:after / 1KB))
    }

    if ($Publish) {
        $branch = (git rev-parse --abbrev-ref HEAD).Trim()
        $source = (git rev-parse --short HEAD).Trim()
        git fetch -q $Remote main
        if ($LASTEXITCODE -ne 0) { throw "git fetch $Remote main failed, nothing published" }
        if (-not (git branch -r --contains HEAD)) {
            Write-Warning "$source isn't pushed to $Remote yet, the release commit names a sha GitHub won't have"
        }
        $work = Join-Path ([System.IO.Path]::GetTempPath()) ("mge-publish-" + [guid]::NewGuid())
        git worktree add -q --detach $work "$Remote/main"
        if ($LASTEXITCODE -ne 0) { throw "git worktree add failed, nothing published" }
        try {
            Push-Location $work
            try {
                # main = exactly the zip: drop every tracked file, then unpack the zip's mge/ folder here
                git rm -rq .
                if ($LASTEXITCODE -ne 0) { throw "git rm failed, nothing published" }
                $unpacked = "$work-zip"
                Expand-Archive -Path $Out -DestinationPath $unpacked
                Copy-Item -Path (Join-Path $unpacked "mge\*") -Destination $work -Recurse -Force
                Remove-Item $unpacked -Recurse -Force
                git -c core.safecrlf=false add -A # stripped files are LF: no "LF will be replaced" per file
                git diff --cached --quiet
                if ($LASTEXITCODE -eq 0) {
                    Write-Host "$Remote/main already matches this build, nothing published"
                } else {
                    Write-Host (git diff --cached --shortstat)
                    git commit -q -m "Release build from $branch ($source)" `
                        -m "Same contents as the release zip from tools/package.ps1."
                    if ($LASTEXITCODE -ne 0) { throw "git commit failed, nothing published" }
                    git push -q $Remote HEAD:main
                    if ($LASTEXITCODE -ne 0) { throw "git push failed, nothing published" }
                    $release = (git rev-parse --short HEAD).Trim()
                    Write-Host "published $release to $Remote/main"
                    # keep local main in step, unless it's checked out somewhere (git refuses, main stays behind)
                    git branch -f main $release
                    if ($LASTEXITCODE -ne 0) { Write-Warning "local main not moved, pull it to catch up" }
                }
            } finally {
                Pop-Location
            }
        } finally {
            git worktree remove --force $work
        }
    }
} finally {
    Pop-Location
}
