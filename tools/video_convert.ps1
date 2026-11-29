# Converts a video for an Atmo Play screen. Needs ffmpeg and ffprobe (winget install Gyan.FFmpeg).
# Easiest: drag a video onto video_convert.cmd. From PowerShell:
#   .\video_convert.ps1 "C:\clip.webm"                                     folder Toribash\custom\clip
#   .\video_convert.ps1 "C:\clip.webm" -Name tv -Height 360 -Color         in color (256 a texture)
#   .\video_convert.ps1 "C:\clip.webm" -Color -Colors 0 -Fps 10            full color: 3x bigger, loads 2.4x slower
#   .\video_convert.ps1 "C:\clip.webm" -Mod my.tbm                         also my-video.tbm, video inside
# Then in MGE: Atmo list, Video tab, Add screen, pick it; World > Export > Video mod packs it to share.
# A box face shows a slice of its texture (u 0-0.8, a quarter high), and turning the box picks which: each PNG
# holds 4 video frames, the last two turned 180 as their faces show them.
param(
    [string]$Source,
    [ValidatePattern('^[a-z0-9_-]{1,32}$')][string]$Name, # default: from the file's name
    [ValidateRange(36, 720)][int]$Height = 192,
    [ValidateRange(1, 30)][int]$Fps = 15,
    [ValidateRange(0, 64)][int]$Levels = 8,   # gray levels; 0 = all 256
    [switch]$Color,                           # in color (bigger than gray)
    [ValidateRange(0, 256)][int]$Colors = 256, # with -Color: colors a texture (4 frames), 0 = full color
    [string]$Mod,                             # a .tbm to pack a copy of with the video
    [string]$Out,                             # output folder (default Toribash\custom\<Name>)
    [switch]$Ask                              # ask for what isn't given (video_convert.cmd)
)
$ErrorActionPreference = 'Stop'

foreach ($tool in 'ffmpeg', 'ffprobe') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "$tool not found. Install ffmpeg (winget install Gyan.FFmpeg), then open a new window"
    }
}
if (-not $Source -and $Ask) { $Source = (Read-Host 'Video file').Trim().Trim('"') }
if (-not $Source) { throw 'no video file given' }
$source = (Resolve-Path -LiteralPath $Source).Path

$suggested = ([IO.Path]::GetFileNameWithoutExtension($source).ToLowerInvariant() -replace '[^a-z0-9_-]+', '_').Trim('_')
if ($suggested.Length -gt 32) { $suggested = $suggested.Substring(0, 32) }
if (-not $suggested) { $suggested = 'video' }
if (-not $Name -and $Ask) {
    do {
        $typed = (Read-Host "Name [$suggested]").Trim()
        if (-not $typed) { $typed = $suggested }
        $good = $typed -match '^[a-z0-9_-]{1,32}$'
        if (-not $good) { Write-Host 'letters, digits, _ and - only, up to 32' }
    } until ($good)
    $Name = $typed
}
if (-not $Name) { $Name = $suggested }
if ($Ask) {
    if (-not $PSBoundParameters.ContainsKey('Color')) { $Color = [switch]((Read-Host 'Color? Bigger than gray [y/N]') -match '^\s*y') }
    if (-not $PSBoundParameters.ContainsKey('Height')) {
        $typed = (Read-Host "Height in pixels, 36-720; above 360 can stutter [$Height]").Trim()
        if ($typed) { $Height = [int]$typed }
    }
    if (-not $PSBoundParameters.ContainsKey('Fps')) {
        $typed = (Read-Host "Frames per second, 1-30; fewer is smaller and lighter [$Fps]").Trim()
        if ($typed) { $Fps = [int]$typed }
    }
}
if ($Colors -gt 0 -and $Colors -lt 4) { throw '-Colors: 4 to 256, or 0 for full color' }

if (-not $Out) {
    # the Toribash folder is above wherever this script was put in data\script
    $game = $PSScriptRoot
    while ($game -and -not (Test-Path -LiteralPath (Join-Path $game 'data\script'))) { $game = Split-Path -Parent $game }
    if (-not $game) { throw "keep this script in Toribash's data\script folder, or give -Out" }
    $Out = Join-Path $game "custom\$Name"
}
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if ($Mod) { $Mod = (Resolve-Path -LiteralPath $Mod).Path }

$probe = & ffprobe -v error -show_entries "stream=codec_type,width,height" -of csv=p=0 $source
if ($LASTEXITCODE) { throw "ffprobe can't read $source" }
$video = @($probe | Where-Object { $_ -match '^video,' })[0]
if (-not $video) { throw "no video in $source" }
$hasAudio = [bool]($probe | Where-Object { $_ -match '^audio' })
$size = $video.Split(',')

# The picture must fill exactly 0.8 of the texture (anything more shows on the screen's sides), and texture widths
# must be multiples of 4 (other row sizes can crash the game): widths in steps of 16
$width = [int][Math]::Max(16, [Math]::Round($Height * [double]$size[1] / [double]$size[2] / 16) * 16)
$texWidth = [int]($width / 4 * 5)
$texHeight = $Height * 4

$filters = "fps=$Fps,scale=${width}:${Height}:flags=area"
if ($Color) {
    $filters += ",format=rgb24"
} else {
    $filters += ",format=gray"
    if ($Levels -ge 2) { $filters += ",lutyuv=y='round(val/255*$($Levels - 1))*255/$($Levels - 1)'" }
}
# 4 frames stacked into a texture (the ones past the video's end stay black)
$turn = "hflip=enable='gte(mod(n,4),2)',vflip=enable='gte(mod(n,4),2)'"
# right of the picture its last column goes on, so filtering at the screen's edge mixes in no other color
# a frame's top and bottom row black: filtering at a slice's edge mixes in the next slice's row, another frame
$edges = "crop=${width}:$($Height - 2):0:1,pad=${width}:${Height}:0:1:black"
$stack = "$edges,$turn,tile=1x4,pad=${texWidth}:${texHeight}:0:0:black,fillborders=right=$($texWidth - $width):mode=smear"
# Color: a palette of 256 for each texture (measured: a third of full color's size, loading 2.4x faster, alike to
# look at), no dithering (it doubled the size)
$palette = ''
if ($Color -and $Colors -gt 0) {
    $palette = ",split[x][y];[x]palettegen=stats_mode=single:max_colors=${Colors}:reserve_transparent=0[p];" +
        '[y][p]paletteuse=new=1:dither=none'
}
$pix = if (-not $Color) { 'gray' } elseif ($palette) { 'pal8' } else { 'rgb24' }
# color is mostly incompressible detail: 4 is several times faster for a few percent more; gray gains 20% at 9
$level = if ($pix -eq 'rgb24') { 4 } else { 9 }

# How big it will be, from three one-second samples (before anything is overwritten)
$length = 0.0
$probed = & ffprobe -v error -show_entries format=duration -of csv=p=0 $source
[void][double]::TryParse([string]$probed, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$length)
if ($length -gt 0) {
    $samples = Join-Path ([IO.Path]::GetTempPath()) ('atmovideo-' + [guid]::NewGuid())
    New-Item -ItemType Directory -Path $samples | Out-Null
    try {
        $index = 0
        $second = (16 / $Fps).ToString([Globalization.CultureInfo]::InvariantCulture) # 4 whole textures
        foreach ($share in 0.2, 0.5, 0.8) {
            $index++
            $at = ($length * $share).ToString([Globalization.CultureInfo]::InvariantCulture)
            & ffmpeg -v error -ss $at -t $second -i $source -an -vf "$filters,$stack$palette" -pix_fmt $pix -c:v png -compression_level $level (Join-Path $samples "s$index-%03d.png")
        }
        $sample = Get-ChildItem -LiteralPath $samples -File | Measure-Object Length -Average
    } finally {
        Remove-Item -LiteralPath $samples -Recurse -Force -Confirm:$false
    }
    if ($sample.Count) {
        $mb = ($sample.Average * $length * $Fps / 4 + $(if ($hasAudio) { $length * 12000 } else { 0 })) / 1MB
        Write-Host ("about {0:N0} MB" -f $mb)
        if ($mb -gt 200) {
            Write-Warning 'too big to put in a mod (MGE packs up to 200 MB): try gray, a smaller height or fewer -Fps'
            if ($Ask -and (Read-Host 'Convert anyway? [y/N]') -notmatch '^\s*y') {
                Write-Host 'nothing converted'
                return
            }
        }
    }
}

# only a folder this script made is overwritten
$info = Join-Path $Out 'info.txt'
if (Test-Path -LiteralPath $Out) {
    $mine = (Test-Path -LiteralPath $info) -and ((Get-Content -LiteralPath $info -TotalCount 1) -like 'atmovideo *')
    if (-not $mine -and (Get-ChildItem -LiteralPath $Out -Force)) { throw "$Out exists and isn't a converted video" }
    # audio.ogg goes first: the game holds it while it plays, and then nothing else is touched
    try {
        Get-ChildItem -LiteralPath $Out -File | Where-Object { $_.Name -match '^(f\d{5}\.png|audio\.ogg|info\.txt)$' } |
            Sort-Object Name | Remove-Item -Confirm:$false
    } catch {
        throw "a file of this video is in use (the game playing its sound?): /music stop in game, then convert again"
    }
} else {
    New-Item -ItemType Directory -Path $Out | Out-Null
}
Set-Content -LiteralPath $info -Value 'atmovideo 1' -Encoding Ascii

$kind = if (-not $Color) { 'gray' } elseif ($palette) { "$Colors colors" } else { 'full color' }
Write-Host "frames ${width}x$Height at $Fps fps ($kind)..."
# the second output, a byte a video frame, counts them
$counter = Join-Path $Out 'count.raw'
& ffmpeg -v error -i $source -an -filter_complex "[0:v]$filters,split[a][b];[a]$stack$palette[t];[b]scale=1:1,format=gray[c]" `
    -map '[t]' -pix_fmt $pix -c:v png -compression_level $level -start_number 1 (Join-Path $Out 'f%05d.png') `
    -map '[c]' -f rawvideo -pix_fmt gray $counter
if ($LASTEXITCODE) { throw 'ffmpeg failed on the frames' }
$total = (Get-Item -LiteralPath $counter).Length
Remove-Item -LiteralPath $counter -Confirm:$false
$audio = Join-Path $Out 'audio.ogg'
if ($hasAudio) {
    & ffmpeg -v error -i $source -vn -c:a libvorbis -b:a 96k -ar 44100 $audio
    if ($LASTEXITCODE) { throw 'ffmpeg failed on the audio' }
}

$frames = @(Get-ChildItem -LiteralPath $Out -Filter 'f*.png' | Sort-Object Name)
if (-not $frames.Count -or $frames.Count -ne [Math]::Ceiling($total / 4)) { throw "$($frames.Count) textures for $total frames" }
$lines = @('atmovideo 1', "fps $Fps", "frames $total", 'per 4', "frame $width $Height", "texture $texWidth $texHeight")
if ($hasAudio) { $lines += 'audio audio.ogg' }
Set-Content -LiteralPath $info -Value $lines -Encoding Ascii

$bytes = ($frames | Measure-Object Length -Sum).Sum
if ($hasAudio) { $bytes += (Get-Item -LiteralPath $audio).Length }
Write-Host ("{0}: {1} frames, {2:N1} MB" -f $Out, $total, ($bytes / 1MB))
Write-Host "In MGE: Atmo list, Video tab, Add screen, pick $Name; World > Export > Video mod packs it to share."

if (-not $Mod) { return }

# In a mod: comment lines the game skips, kept short in case its parser has a line limit
#   #atmovideo 2 name=.. fps=.. frames=.. per=4 frame=WxH texture=WxH
#   #vf            next texture        #va            the audio
#   #v <bytes>     its data, near raw: "=" escapes NUL, LF, CR, Ctrl-Z and "=" (=0 =n =r =z ==)
#   #atmovideo end
$latin = [Text.Encoding]::GetEncoding(28591) # every byte of the mod survives
$text = [IO.File]::ReadAllText($Mod, $latin)
# replaces this video's block; other videos' stay
$text = [regex]::Replace($text, '(?ms)^#atmovideo \d+ name=' + [regex]::Escape($Name) + ' .*?^#atmovideo end\r?\n?', '')
$eol = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
if ($text.Length -and -not $text.EndsWith("`n")) { $text += $eol }

$block = New-Object Text.StringBuilder
function Add-Line([string]$line) { [void]$block.Append($line).Append($eol) }
function Add-Data([string]$path) {
    $data = $latin.GetString([IO.File]::ReadAllBytes($path)).Replace('=', '==').Replace([string][char]0, '=0').
        Replace("`n", '=n').Replace("`r", '=r').Replace([string][char]26, '=z')
    for ($i = 0; $i -lt $data.Length; $i += 240) {
        Add-Line ('#v ' + $data.Substring($i, [Math]::Min(240, $data.Length - $i)))
    }
}
Add-Line "#atmovideo 2 name=$Name fps=$Fps frames=$total per=4 frame=${width}x$Height texture=${texWidth}x$texHeight"
foreach ($frame in $frames) {
    Add-Line '#vf'
    Add-Data $frame.FullName
}
if ($hasAudio) {
    Add-Line '#va'
    Add-Data $audio
}
Add-Line '#atmovideo end'

# A screen for it, unless the mod's atmo has one: a box thin in y, facing -y. Atmo Play reads atmo lines only after
# its header, so a mod without one gets a draw-only header
if ($text -notmatch ('(?m)^#@\s+video\s+' + [regex]::Escape($Name) + '\s*?$')) {
    $tall = [Math]::Round(6.4 * $Height / $width, 3).ToString([Globalization.CultureInfo]::InvariantCulture)
    $screen = @()
    if ($text -notmatch '(?m)^#atmoplay v\d') { $screen += '#atmoplay v1 mode=draw' }
    $screen += '#@ env_obj video_screen', '#@ shape box', '#@ pos 0 6 3', "#@ sides 6.4 0.2 $tall",
        '#@ color 0 0 0 1', "#@ video $Name"
    $text += ($screen -join $eol) + $eol
    Write-Host 'added a screen at 0 6 3'
}

$packed = Join-Path (Split-Path $Mod) ([IO.Path]::GetFileNameWithoutExtension($Mod) + '-video.tbm')
[IO.File]::WriteAllText($packed, $text + $block.ToString(), $latin)
Write-Host ("{0}: {1:N1} MB" -f $packed, ((Get-Item -LiteralPath $packed).Length / 1MB))
