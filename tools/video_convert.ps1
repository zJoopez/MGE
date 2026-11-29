# Converts a video for an Atmo Play screen (docs/atmo-video-plan.md). Needs ffmpeg and ffprobe on PATH.
#   .\video_convert.ps1 "C:\clip.webm" -Name badapple                      folder Toribash\custom\badapple
#   .\video_convert.ps1 "C:\clip.webm" -Name badapple -Mod my.tbm          also my-video.tbm, video inside
# Frames are PNGs with the picture in the top left of a padded texture (a box face shows u 0-0.796, v 0-0.25).
param(
    [Parameter(Mandatory = $true)][string]$Source,
    [Parameter(Mandatory = $true)][ValidatePattern('^[a-z0-9_-]{1,32}$')][string]$Name,
    [ValidateRange(36, 720)][int]$Height = 192,
    [ValidateRange(1, 30)][int]$Fps = 15,
    [ValidateRange(0, 64)][int]$Levels = 8,   # gray levels; 0 = all 256
    [switch]$Color,                           # full color (several times bigger)
    [string]$Mod,                             # a .tbm to pack a copy of with the video
    [string]$Out                              # output folder (default Toribash\custom\<Name>)
)
$ErrorActionPreference = 'Stop'

$source = (Resolve-Path -LiteralPath $Source).Path
if (-not $Out) { $Out = Join-Path $PSScriptRoot "..\..\..\..\custom\$Name" }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)
if ($Mod) { $Mod = (Resolve-Path -LiteralPath $Mod).Path }

$probe = & ffprobe -v error -show_entries "stream=codec_type,width,height" -of csv=p=0 $source
if ($LASTEXITCODE) { throw "ffprobe can't read $source" }
$video = @($probe | Where-Object { $_ -match '^video,' })[0]
if (-not $video) { throw "no video in $source" }
$hasAudio = [bool]($probe | Where-Object { $_ -match '^audio' })
$size = $video.Split(',')

# Widths are multiples of 4: other row sizes can crash the game's texture loading
$width = [int][Math]::Max(4, [Math]::Round($Height * [double]$size[1] / [double]$size[2] / 4) * 4)
$texWidth = [int][Math]::Round($width / 0.796 / 4) * 4
$texHeight = $Height * 4

# only a folder this script made is overwritten
$info = Join-Path $Out 'info.txt'
if (Test-Path -LiteralPath $Out) {
    $mine = (Test-Path -LiteralPath $info) -and ((Get-Content -LiteralPath $info -TotalCount 1) -like 'atmovideo *')
    if (-not $mine -and (Get-ChildItem -LiteralPath $Out -Force)) { throw "$Out exists and isn't a converted video" }
    Get-ChildItem -LiteralPath $Out -File | Where-Object { $_.Name -match '^(f\d{5}\.png|audio\.ogg|info\.txt)$' } |
        Remove-Item -Confirm:$false
} else {
    New-Item -ItemType Directory -Path $Out | Out-Null
}
Set-Content -LiteralPath $info -Value 'atmovideo 1' -Encoding Ascii

$filters = "fps=$Fps,scale=${width}:${Height}:flags=area"
if ($Color) {
    $filters += ",format=rgb24"
} else {
    $filters += ",format=gray"
    if ($Levels -ge 2) { $filters += ",lutyuv=y='round(val/255*$($Levels - 1))*255/$($Levels - 1)'" }
}
$filters += ",pad=${texWidth}:${texHeight}:0:0:black"
$pix = if ($Color) { 'rgb24' } else { 'gray' }
Write-Host "frames ${width}x$Height at $Fps fps ($(if ($Color) { 'color' } else { 'gray' }))..."
& ffmpeg -v error -i $source -an -vf $filters -pix_fmt $pix -c:v png -compression_level 9 -start_number 1 (Join-Path $Out 'f%05d.png')
if ($LASTEXITCODE) { throw 'ffmpeg failed on the frames' }
$audio = Join-Path $Out 'audio.ogg'
if ($hasAudio) {
    & ffmpeg -v error -i $source -vn -c:a libvorbis -b:a 96k -ar 44100 $audio
    if ($LASTEXITCODE) { throw 'ffmpeg failed on the audio' }
}

$frames = @(Get-ChildItem -LiteralPath $Out -Filter 'f*.png' | Sort-Object Name)
if (-not $frames.Count) { throw 'no frames came out' }
$lines = @('atmovideo 1', "fps $Fps", "frames $($frames.Count)", "frame $width $Height", "texture $texWidth $texHeight")
if ($hasAudio) { $lines += 'audio audio.ogg' }
Set-Content -LiteralPath $info -Value $lines -Encoding Ascii

$bytes = ($frames | Measure-Object Length -Sum).Sum
if ($hasAudio) { $bytes += (Get-Item -LiteralPath $audio).Length }
Write-Host ("{0}: {1} frames, {2:N1} MB" -f $Out, $frames.Count, ($bytes / 1MB))

if (-not $Mod) { return }

# In a mod: comment lines the game skips, kept short in case its parser has a line limit
#   #atmovideo 2 name=.. fps=.. frames=.. frame=WxH texture=WxH
#   #vf            next frame          #va            the audio
#   #v <bytes>     its data, near raw: "=" escapes NUL, LF, CR, Ctrl-Z and "=" (=0 =n =r =z ==)
#   #atmovideo end
$latin = [Text.Encoding]::GetEncoding(28591) # every byte of the mod survives
$text = [IO.File]::ReadAllText($Mod, $latin)
$text = [regex]::Replace($text, '(?ms)^#atmovideo \d.*?^#atmovideo end\r?\n?', '')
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
Add-Line "#atmovideo 2 name=$Name fps=$Fps frames=$($frames.Count) frame=${width}x$Height texture=${texWidth}x$texHeight"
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
