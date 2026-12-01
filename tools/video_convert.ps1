# Converts a video for an Atmo Play screen. Needs ffmpeg and ffprobe (winget install Gyan.FFmpeg).
# Easiest: drag a video onto video_convert.cmd. From PowerShell:
#   .\video_convert.ps1 "C:\clip.webm"                                     folder MGE's assets\videos\clip
#   .\video_convert.ps1 "C:\clip.webm" -Name tv -Height 360 -Color         in color (256 a texture)
#   .\video_convert.ps1 "C:\clip.webm" -Color -Colors 0 -Fps 10            full color: 3x bigger, loads 2.4x slower
#   .\video_convert.ps1 "C:\clip.webm" -Mod my.tbm                         also my-video.tbm, video inside
# Then in MGE: Atmo list, Video tab, Add screen, pick it; World > Export > Video mod packs it to share.
# A box face shows a slice of its texture (u 0-0.8, a quarter high), and turning the box picks which: each PNG
# holds 4 video frames, the last two turned 180 as their faces show them. Each texture also comes at half and
# quarter height (f00001_2.png, f00001_4.png): Atmo Play loads those for screens small on screen.
param(
    [string]$Source,
    [ValidatePattern('^[a-z0-9_-]{1,32}$')][string]$Name, # default: from the file's name
    [ValidateRange(36, 720)][int]$Height = 192,
    [ValidateRange(1, 30)][int]$Fps = 15,
    [ValidateRange(0, 64)][int]$Levels = 8,   # gray levels; 0 = all 256
    [switch]$Color,                           # in color (bigger than gray)
    [ValidateRange(0, 256)][int]$Colors = 256, # with -Color: colors a texture (4 frames), 0 = full color
    [ValidateRange(1, 3)][int]$Sizes = 3,     # full, half, quarter height (each 36+ high); 1 = full only
    [string]$Mod,                             # a .tbm to pack a copy of with the video
    [string]$Out,                             # output folder (default MGE's assets\videos\<Name>)
    [switch]$Ask                              # ask for what isn't given (video_convert.cmd)
)
$ErrorActionPreference = 'Stop'

foreach ($tool in 'ffmpeg', 'ffprobe') {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "$tool not found. Install ffmpeg (winget install Gyan.FFmpeg), then open a new window"
    }
}
if (-not $Source -and $Ask) { $Source = (Read-Host 'Video file (drag it into this window, then Enter)').Trim().Trim('"') }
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
    if (-not $PSBoundParameters.ContainsKey('Color') -and -not $PSBoundParameters.ContainsKey('Colors')) {
        # one question: 1 gray ... 5 full color (bigger and slower to load going up)
        $choices = @{ '1' = -1; '2' = 64; '3' = 128; '4' = 256; '5' = 0 }
        do {
            $typed = (Read-Host 'Colors: 1 gray, 2 = 64, 3 = 128, 4 = 256, 5 full (3x bigger than 256, 2.4x slower) [1]').Trim()
            if (-not $typed) { $typed = '1' }
            $good = $choices.ContainsKey($typed)
            if (-not $good) { Write-Host '1 to 5' }
        } until ($good)
        $Color = [switch]($choices[$typed] -ge 0)
        if ($Color) { $Colors = $choices[$typed] }
    }
    if (-not $PSBoundParameters.ContainsKey('Height')) {
        $typed = (Read-Host "Height in pixels, 36-720; above 360 costs fps up close [$Height]").Trim()
        if ($typed) { $Height = [int]$typed }
    }
    if (-not $PSBoundParameters.ContainsKey('Fps')) {
        $typed = (Read-Host "Frames per second, 1-30; fewer is smaller and lighter [$Fps]").Trim()
        if ($typed) { $Fps = [int]$typed }
    }
}
if ($Colors -gt 0 -and $Colors -lt 4) { throw '-Colors: 4 to 256, or 0 for full color' }

if (-not $Out) {
    # MGE's editor assets: this script is in MGE's tools\, next to mge\ (the repo and the unzipped mge.zip alike)
    $assets = Join-Path (Split-Path -Parent $PSScriptRoot) 'mge\assets'
    if (-not (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $assets) 'main.lua'))) {
        throw "keep this script in MGE's tools folder (next to mge\), or give -Out"
    }
    $Out = Join-Path $assets "videos\$Name"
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

# The sizes: full, then half and quarter height while 36+ high (div: the full height over theirs)
$sizeList = @()
foreach ($div in @(1, 2, 4)[0..($Sizes - 1)]) {
    $h = [int][Math]::Round($Height / $div)
    if ($div -gt 1 -and $h -lt 36) { break }
    $w = [int][Math]::Max(16, [Math]::Round($width / $div / 16) * 16)
    $sizeList += [pscustomobject]@{ Div = $div; W = $w; H = $h; File = $(if ($div -eq 1) { 'f%05d.png' } else { "f%05d_$div.png" }) }
}

$usePalette = $Color -and $Colors -gt 0
# A size's chain from the fps'd video: scaled, gray levels or colors, 4 frames stacked into a texture (the ones past
# the video's end stay black)
function Get-Chain($s, [string]$tag) {
    $tw, $th = [int]($s.W / 4 * 5), ($s.H * 4)
    $chain = "scale=$($s.W):$($s.H):flags=area"
    if ($Color) {
        $chain += ",format=rgb24"
    } else {
        $chain += ",format=gray"
        if ($Levels -ge 2) { $chain += ",lutyuv=y='round(val/255*$($Levels - 1))*255/$($Levels - 1)'" }
    }
    # a frame's top and bottom row black: filtering at a slice's edge mixes in the next slice's row, another frame
    $chain += ",crop=$($s.W):$($s.H - 2):0:1,pad=$($s.W):$($s.H):0:1:black"
    $chain += ",hflip=enable='gte(mod(n,4),2)',vflip=enable='gte(mod(n,4),2)',tile=1x4"
    # right of the picture its last column goes on, so filtering at the screen's edge mixes in no other color
    $chain += ",pad=${tw}:${th}:0:0:black,fillborders=right=$($tw - $s.W):mode=smear"
    # Color: a palette for each texture (256 measured: a third of full color's size, loading 2.4x faster, alike to
    # look at), no dithering (it doubled the size)
    if ($usePalette) {
        $chain += ",split[x$tag][y$tag];[x$tag]palettegen=stats_mode=single:max_colors=${Colors}:reserve_transparent=0[p$tag];" +
            "[y$tag][p$tag]paletteuse=new=1:dither=none"
    }
    return $chain
}
$pix = if (-not $Color) { 'gray' } elseif ($usePalette) { 'pal8' } else { 'rgb24' }
# color is mostly incompressible detail: 4 is several times faster for a few percent more; gray gains 20% at 9
$level = if ($pix -eq 'rgb24') { 4 } else { 9 }

# ffmpeg's arguments after -i: every size into dir from one decode, and count.raw, a byte a video frame (counts them)
function Get-Outputs([string]$dir) {
    $graph = "[0:v]fps=$Fps,split=$($sizeList.Count + 1)" + (($sizeList | ForEach-Object { "[s$($_.Div)]" }) -join '') + '[n]'
    $outputs = @()
    foreach ($s in $sizeList) {
        $graph += ";[s$($s.Div)]$(Get-Chain $s $s.Div)[t$($s.Div)]"
        $outputs += '-map', "[t$($s.Div)]", '-pix_fmt', $pix, '-c:v', 'png', '-compression_level', $level,
            '-start_number', 1, (Join-Path $dir $s.File)
    }
    $graph += ';[n]scale=1:1,format=gray[c]'
    return @('-an', '-filter_complex', $graph) + $outputs + @('-map', '[c]', '-f', 'rawvideo', '-pix_fmt', 'gray',
        (Join-Path $dir 'count.raw'))
}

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
            $dir = Join-Path $samples "s$index"
            New-Item -ItemType Directory -Path $dir | Out-Null
            & ffmpeg -v error -ss $at -t $second -i $source @(Get-Outputs $dir)
        }
        # bytes a full texture, with its smaller sizes
        $pngs = @(Get-ChildItem -LiteralPath $samples -Recurse -File -Filter '*.png')
        $full = @($pngs | Where-Object { $_.Name -match '^f\d{5}\.png$' }).Count
        $perTexture = if ($full) { ($pngs | Measure-Object Length -Sum).Sum / $full } else { 0 }
    } finally {
        Remove-Item -LiteralPath $samples -Recurse -Force -Confirm:$false
    }
    if ($perTexture) {
        $mb = ($perTexture * $length * $Fps / 4 + $(if ($hasAudio) { $length * 12000 } else { 0 })) / 1MB
        Write-Host ("about {0:N0} MB" -f $mb)
        if ($mb -gt 1900) {
            Write-Warning 'too big to put in a mod (MGE packs up to 1.9 GB): try gray, a smaller height or fewer -Fps'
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
        Get-ChildItem -LiteralPath $Out -File | Where-Object { $_.Name -match '^(f\d{5}(_\d)?\.png|audio\.ogg|info\.txt|count\.raw)$' } |
            Sort-Object Name | Remove-Item -Confirm:$false
    } catch {
        throw "a file of this video is in use (the game playing its sound?): /music stop in game, then convert again"
    }
} else {
    New-Item -ItemType Directory -Path $Out | Out-Null
}
Set-Content -LiteralPath $info -Value 'atmovideo 1' -Encoding Ascii

$kind = if (-not $Color) { 'gray' } elseif ($usePalette) { "$Colors colors" } else { 'full color' }
Write-Host ("frames {0} at $Fps fps ($kind)..." -f (($sizeList | ForEach-Object { "$($_.W)x$($_.H)" }) -join ', '))
$counter = Join-Path $Out 'count.raw'
& ffmpeg -v error -i $source @(Get-Outputs $Out)
if ($LASTEXITCODE) { throw 'ffmpeg failed on the frames' }
$total = (Get-Item -LiteralPath $counter).Length
Remove-Item -LiteralPath $counter -Confirm:$false
$audio = Join-Path $Out 'audio.ogg'
if ($hasAudio) {
    & ffmpeg -v error -i $source -vn -c:a libvorbis -b:a 96k -ar 44100 $audio
    if ($LASTEXITCODE) { throw 'ffmpeg failed on the audio' }
}

$textures = [Math]::Ceiling($total / 4)
$frames = @() # every size's textures, full first: block order
foreach ($s in $sizeList) {
    $pattern = if ($s.Div -eq 1) { '^f\d{5}\.png$' } else { "^f\d{5}_$($s.Div)\.png$" }
    $files = @(Get-ChildItem -LiteralPath $Out -File | Where-Object { $_.Name -match $pattern } | Sort-Object Name)
    if (-not $files.Count -or $files.Count -ne $textures) { throw "$($files.Count) textures at 1/$($s.Div) for $total frames" }
    foreach ($file in $files) { $frames += [pscustomobject]@{ File = $file; Div = $s.Div } }
}
$bytes = ($frames | ForEach-Object { $_.File.Length } | Measure-Object -Sum).Sum
if ($hasAudio) { $bytes += (Get-Item -LiteralPath $audio).Length }
# bytes: every file's together, so MGE's Save needn't open thousands of them to size a video
$lines = @('atmovideo 1', "fps $Fps", "frames $total", 'per 4', "frame $width $Height", "texture $texWidth $texHeight",
    "sizes $(($sizeList | ForEach-Object { $_.Div }) -join ' ')", "bytes $bytes")
if ($hasAudio) { $lines += 'audio audio.ogg' }
Set-Content -LiteralPath $info -Value $lines -Encoding Ascii

Write-Host ("{0}: {1} frames, {2:N1} MB" -f $Out, $total, ($bytes / 1MB))
Write-Host "In MGE: Atmo list, Video tab, Add screen, pick $Name; World > Export > Video mod packs it to share."

if (-not $Mod) { return }

# In a mod: comment lines the game skips, kept short in case its parser has a line limit
#   #atmovideo 2 name=.. fps=.. frames=.. per=4 frame=WxH texture=WxH sizes=1,2,4
#   #vf <div> <length>   next texture at full (1), half (2) or quarter (4) height, smaller ones after all full ones
#   #va <length>         the audio
#   #v <bytes>           its data, near raw: "=" escapes NUL, LF, CR, Ctrl-Z and "=" (=0 =n =r =z ==)
#   #atmovideo end
# <length>: the bytes of the item's "#v " lines, line breaks included: readers jump marker to marker
$latin = [Text.Encoding]::GetEncoding(28591) # every byte of the mod survives
# the mod is read whole (the video never is): one without video, as MGE saves it
if ((Get-Item -LiteralPath $Mod).Length -gt 256MB) { throw "$Mod is over 256 MB: give the mod without its video (MGE's Save)" }
$text = [IO.File]::ReadAllText($Mod, $latin)
# replaces this video's block; other videos' stay
$text = [regex]::Replace($text, '(?ms)^#atmovideo \d+ name=' + [regex]::Escape($Name) + ' .*?^#atmovideo end\r?\n?', '')
$eol = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
if ($text.Length -and -not $text.EndsWith("`n")) { $text += $eol }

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

# Written as it goes, a file at a time: nothing the video's size is held
$packed = Join-Path (Split-Path $Mod) ([IO.Path]::GetFileNameWithoutExtension($Mod) + '-video.tbm')
$writer = New-Object IO.StreamWriter($packed, $false, $latin, 1MB)
try {
    $writer.Write($text)
    $writer.Write("#atmovideo 2 name=$Name fps=$Fps frames=$total per=4 frame=${width}x$Height " +
        "texture=${texWidth}x$texHeight sizes=$(($sizeList | ForEach-Object { $_.Div }) -join ',')$eol")
    $items = @($frames | ForEach-Object { [pscustomobject]@{ Marker = "#vf $($_.Div)"; Path = $_.File.FullName } })
    if ($hasAudio) { $items += [pscustomobject]@{ Marker = '#va'; Path = $audio } }
    foreach ($item in $items) {
        $data = $latin.GetString([IO.File]::ReadAllBytes($item.Path)).Replace('=', '==').Replace([string][char]0, '=0').
            Replace("`n", '=n').Replace("`r", '=r').Replace([string][char]26, '=z')
        $lines = [Math]::Ceiling($data.Length / 240)
        $writer.Write("$($item.Marker) $($data.Length + $lines * (3 + $eol.Length))$eol")
        for ($i = 0; $i -lt $data.Length; $i += 240) {
            $writer.Write('#v ')
            $writer.Write($data.Substring($i, [Math]::Min(240, $data.Length - $i)))
            $writer.Write($eol)
        }
    }
    $writer.Write("#atmovideo end$eol")
} finally {
    $writer.Close()
}
Write-Host ("{0}: {1:N1} MB" -f $packed, ((Get-Item -LiteralPath $packed).Length / 1MB))
