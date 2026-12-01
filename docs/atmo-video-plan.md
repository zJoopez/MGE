# Atmo video screens

Current design and the game facts it rests on. History: git log of this file (condensed 2026-11-30).

**Status:** works in game: Atmo Play's player (from the mod and from a converted folder), several videos a mod, 4 frames
a texture, the raw-bytes block, skipping unseen screens, on / off, MGE's Video group and preview, sizes and the
load-time budget (dust3, rr3 + ba3 720p: 92-93 fps of 96, mostly half size at ~9 ms a load; on a Ryzen 9800X3D /
RTX 5080, an average PC likely 2-3x the load time). The converter in mge.zip was checked from an unzipped zip.
Write ahead (2026-11-30, dust3 export, both videos, `/atmoplay video`): 61-64 of 63 textures a 5 s written
ahead, quarter loads 5.4 → 2.6 ms (as from `custom/`: 2.66), 96-97 fps at the 96 cap (was 88-94), worst frame
13-21 ms (was 21-27). The faster decode and scan ran in that test (not timed apart).
Built, offline-tested only (no in-game result yet): item lengths (2026-11-30), the wall and view tests, yield under
60 fps, the edge and flicker fixes, the texture reload after a graphics change; converted videos in MGE's
`assets/videos` (they were in `custom/`), Save writing no video and Export > Video mod back, the players' video
folder `atmoplay/videos/`, the budget's measured size ratios (`BUDGET` 0.2), MGE's preview starting again on Loop /
Sound, the video and sound stopping under another atmo or MGE, the converter's rotation flag (checked on a real
rotated clip) and its 360 / 24 fps defaults (2026-12-01). The `/atmoplay video` line's screen rule ran in game
(dust2_video, below).

User decisions (2026-11-29): ~5 min videos (Bad Apple) the target, higher resolution a bonus; everything in the
.tbm; real time first, match frames a second option; sound nice to have; keep streaming (no extraction); several
videos a mod; per-video on / off instead of Play / Pause / Stop. 2026-12-01: Save writes no video (versions stay
small, saves quick); World > Export > Video mod writes the copy to share; a mod can also be shared apart from its
video folders (no 1.9 GB cap, small `/lm`).

## Format

- **Screen:** an atmo box with `video <name>` (the game's atmo parser skips unknown lines), thin in y, the
  picture on its front (-y). `video_loop 1`, `video_off 1` (black), `video_sound 1` (the one heard; else the
  first screen's). Screens of one video share its playback; its first screen's lines count.
- **Block** in the mod, one a video: `#atmovideo 2 name=<n> fps=<f> frames=<n> per=4 frame=WxH texture=WxH
  sizes=1,2,4`, then `#vf 1 <length>` (a texture), after all of them the smaller sizes' `#vf 2 <length>` /
  `#vf 4 <length>`, then `#va <length>` (the ogg); items of `#v ` lines (240 bytes); `#atmovideo end`.
  `<length>`: the item's `#v ` lines' bytes, line breaks included, so scans jump marker to marker. Near-raw
  bytes: `=` escapes NUL, LF, CR, Ctrl-Z (end of file to Windows text reads) and `=`. Markers count only at line
  starts: data can hold them. A smaller size counts only with every texture (`frame` / `texture` are the full
  size's). Base64 (`1`) and 1-frame-a-texture videos: convert again; blocks without lengths (`#vf`, `#vf 2`)
  are still read, in chunks; ones without sizes play at full size only.
- **Folder** MGE's `mge/assets/videos/<name>/` (with its other editor assets; the converter, in `tools/`, writes
  next to itself into `../mge/assets/videos`, in the repo and in the unzipped mge.zip alike): `f00001.png`..., the
  smaller sizes' `f00001_2.png` / `f00001_4.png`, `audio.ogg`, `info.txt` (`fps`, `frames`, `per 4`, `frame`,
  `texture`, `sizes 1 2 4`, `bytes` (all its files: Save sizes a video by it; without it, an older conversion,
  each file is opened: cirno, 4,982 files, 169 ms offline), `audio`). Was `Toribash/custom/` until 2026-12-01: that's the game's, a folder per
  player's downloaded textures (`tori`, `uke`, player names), cleared on mobile (`remove_customs`).
- **Texture:** 4 video frames, one a quarter of its height; strips 3 and 4 stored turned 180 (as their faces
  show them). Widths in steps of 16, the texture 5/4 as wide (faces show u 0-0.8), last column smeared right.
  Each frame's top and bottom row black: filtering at a strip's edge mixed in the next frame (a flicker).

## Converter (`tools/video_convert.ps1`, `.cmd`; in mge.zip)

ffmpeg. Drag a video onto the .cmd: asks name, colors (1 gray, 2-4 = 64 / 128 / 256, 5 full), height, fps; at the
end "Convert another one? [y/n]" (`choice`, a new PowerShell each time).
A phone video's rotation flag (ffprobe `stream_side_data=rotation`, ±90) swaps the probed width and height: ffmpeg
decodes it upright (squashed before 2026-12-01). Defaults: 360 high, 24 fps, gray 8 levels (were 192, 15 until 2026-12-01); `-Color` uses 256 colors a texture (no dithering), PNG level 4.
`-Sizes 3` (default): also half and quarter height, each 120+ high (was 36+ until 2026-12-01: a
90-high quarter of 360 barely loads faster than 180 and adds bytes) (widths in steps of 16 again), all from one
decode. Writes the folder (`-Mod`, packing a mod copy with the video, was dropped 2026-12-01: Export > Video mod
does it). Estimates the size from three samples (every size) and asks before it starts.

The smaller sizes add ~45% (a 720p 256-color test clip: half 35%, quarter 11% of the full size's bytes; small
PNGs compress worse than their pixels suggest).

Sizes, 3.5 min at 15 fps: full color 1.9 GB at 720, 625 MB at 360, 230 MB at 192; gray 192: 19 MB. 640x352
full color 640 MB, 256 colors 222, 64 colors 140. Bad Apple (3:39, 256x192 gray, 8 levels, 1 frame a texture):
+12.5 MB in the mod.

## Atmo Play (`atmoplay/video.lua`, `runtime.lua`)

- **Reading:** `Format.scanVideos` reads the mod a 1 MB chunk at a time until a block, then jumps marker to marker
  by the lengths (a length off a marker: that block in chunks), the file kept open meanwhile (`Format.batch`:
  opening it for each read was 80% of a scan). 1.48 GB export (ba3 + rr3, offline): 63 ms, 8,133 reads (326 ms
  opening for each); reading a 1.2 GB mod whole was 3.9 s. The rest of the mod is read as usual; a texture's
  lines are read from the file when due (`Format.fileReader`, opened a read: nothing held between frames). Video
  is never held whole. A new fight compares the size, everything outside the blocks and each block's header
  instead of reading again.
- **Source:** the mod's block, else a converted folder (`Video.folders`): the players' `videos/` beside
  atmoplay.lua (atmoplay.zip ships `atmoplay/videos/readme.txt`: a mod shared apart from its video folders), the
  release's `atmoplay/videos/`, MGE's `assets/videos` beside Atmo Play's own folder (a dev copy, or Atmo Play from
  mge.zip), else `mge/mge/assets/videos/` (mge.zip unzipped). MGE's copy: its assets, the repo's `videos/`,
  `atmoplay/videos/` (`Video.FOLDERS`). Paths under data/script (textures as they are, the ogg with
  `data/script/`). Quietly: every test of a project (Save writes no video) plays from folders.
- **Playing:** real time from the mod's load, a player a video (`Video.newSet`), all together, one heard
  (`music play`; a block's ogg written to `atmoplay/video/<name>.ogg`). Player setting Video on / off
  (`video` in atmoplay.cfg): off loads nothing, screens black. Another atmo loaded over ours, or MGE running, closes
  the video and its sound (2026-12-01: they played on); the next mod load starts it again.
- **Frames:** a texture written to `atmoplay/video/<name>_<k>.png` (3 slots: the shown one, the one before (may
  still be queued), the next one's file) and loaded; unloaded before its name is reused. Files emptied on close
  (scripts can't delete). `video/readme.txt` ships so the folder exists; checked once a player.
- **Write ahead** (`Player:prepareNext`): a drawn frame without a load writes one video's next texture into the
  third slot's file (its texture, two loads old, freed first): the one due when it may load next, at the size it
  would load now. Its load then only loads: no read, decode or write in that frame, and no scan on open (see
  Costs). Another texture or size due (skipped, size changed): written at its load as before. Only from the mod,
  playing and seen. Offline (both videos of the 1.48 GB export, 10 s at 96 fps): 123 of 125 loads written ahead
  (each video's first isn't).
- **Drawing** (draw3d, before the atmo: see-through atmo writes depth and hid screens drawn after it): the
  picture is a flat box (`FLAT` 0.00001) at the front, turned per strip (`Video.slice`); the rest a black box
  from `RECESS` 0.01 behind (0.001 z-fought). A box's other faces show other frames: they get no area, and back
  faces are culled.
- **Loading only what's seen:** a texture due loads only if a screen of its video is seen: from its front, its
  picture's rectangle in view (`Video.inView`, cut at the eye; a sphere counted screens just behind the
  camera), and one of 5 rays (middle, corners at 80%) past the solid atmo shapes (`Video.occluder`: boxes,
  spheres, pills; see-through, no_depth, props and shapes outside the graphics level don't count, nor the
  game's objects and players). The answer is kept 0.25 s. dust3 (3,201 shapes): built in 4 ms, a check 0.2 ms
  at most. At most one video loads a drawn frame, turns going round. Time and sound go on regardless.
- **Sizes:** a texture's load costs by its pixels (~11 ns a pixel at 256 colors: a 720p texture ~50 ms), and a
  smaller picture can't be told apart on a screen small on screen. Each texture loads the smallest size at least
  `FIT` 0.75 of its largest seen screen's height on screen (`Video.inView`: the longer side edge, or top / bottom
  edge in the screen's shape, so a turned screen counts right; the bounds when cut at the eye). Going smaller
  needs `COARSER_MARGIN` 1.25 more room than the size shown (no back and forth); sizes change only at the next
  texture. A video not seen yet loads its first picture at the smallest size.
- **Budget:** over `BUDGET` 0.2 of the time spent on textures (read, write, load; a second at a time), every
  video loads a size smaller than its screens need (`Set.coarser`, up to 2), as soon as the second's budget is
  spent (at its end it hitched 2 s at the start: below); back when the sharper size would stay under 0.9 of the budget
  (`SHARPER_ROOM`), a whole second measured: each video's time that second x its measured cost ratio between the two
  sizes (smoothed per size, written-ahead part included), kept within 1.5-4x a size (`SHARPER_RATIO`: stale costs
  gave 60x in a test), 3.5x (`SHARPER_COST`) until both are measured. Ratios measured: full / half ~2x from a folder
  (dust2, 20 / 10 ms), ~3.1x from the mod (reads, writes). dust2_video (two 720p, folders, 2026-12-01): the screen
  rule asks full (screens 500-1400 px high), half takes ~12% of the time, full would ~24%: stays half at 0.2. Was 0.15, x4, 0.8 until 2026-12-01: dust3 (two
  720p) stayed at quarter for good (log: quarter ~4.7% of the time, x4 over 0.12; half measured ~3.1x, ~14%). The
  `/atmoplay video` line also gives what the screen rule asks for (`screen rule <video> 1/2 (412 of 720 px)`). The yield below only answers a game slow without videos.
- **Yield:** a smoothed game frame (without the videos' loading) over 1/57 s, until under 1/59 (a 60 cap isn't
  slow; with `fpscap` 60 or less, against the cap, re-read every second) → each video loads at most twice a
  second.
- **Graphics reload** (`resolution_changed`) gives loaded ids to other textures (screens swapped videos):
  each slot's path is loaded again (`Player:reloadTextures`) and the shader light read again.
- Dev: `/atmoplay video` (debuglog.lua) logs costs, how many loads were written ahead, the sizes loaded and the
  budget's step every 5 s to `atmoplay_video.log`; `tools/video_stress.lua` runs the stress mods.

## MGE (`mge/utils/video.lua`, `ui/editor_video.lua`)

- Atmo list > **Atmo Play** tab > Video group (Video tab until 2026-12-01): Add screen (a 6.4-wide box in the video's shape facing the camera, one undo step),
  Video (pick from the video folders and the open mod's; trash removes), Playback On / Loop, Sound. Acts on the
  selected screens' videos, on all their screens.
- **Preview:** Atmo Play's player; the videos that are on always play (restart when which are on, their Loop or the Sound changes, or on
  a mod switch; saving keeps them). Drawn on the Atmo list and with F1; the other lists draw no screens and
  load nothing. Same seen test, occluders rebuilt per undo step. The preview box is 0.06 thicker in front of
  MGE's own box and 0.01 narrower a side (`FRONT`, `INSET`: faces in one plane z-fought).
- **Save writes no video** (user, 2026-12-01): the mod's lines only, so saves stay quick and versions small;
  screens play from their folders here. One question (`Video.saveWarning`): a file that holds video (a renamed
  export; old video mods aren't supported) is written without it. Atmo Play's "same mod" check compares everything outside the blocks and each
  block's header. A `/lm` of the same name doesn't read the file again: the probe reloads under another spelling
  (`mge_tests//`).
  Tried 2026-11-30 / 12-01 and dropped for this: Save packing new video into the mod (appended over frames, the
  replaced block turned `#atmovideo 0`, a cap check, an overwrite via a `.mgecopy` beside the mod past the cap),
  and the lines of a file holding video rewritten in place after its blocks (`r+b`, `#atmovideo pad` lines for
  freed room: a file can't shrink; probe in game: opening a loaded mod `r+b`, rewriting its start, the bytes
  after untouched, all worked). It worked in game (dust3.tbm, 1.55 GB: Ctrl+S ~75-140 ms plus ~50 ms reload),
  but each version held GBs, a reconverted video left GBs unused, `/lm` of the 1.5 GB project froze 2-3.5 s, and
  one .tbm can't hold more than ~1.9 GB (cirno + lucky: 2.4 GB). Git history has it.
- **World > Export > Video mod** writes `exp_<name>_video.tbm`, the copy to share, written fresh (only the
  videos in use): the mod's lines, then each screen's video, copied byte for byte from the open file when it
  holds the same (header and first texture match the folder), else packed from its folder, a piece at a time. A
  video that doesn't fit: a confirmation names it before writing. Written over frames (`Video.startExport`): a
  coroutine resumed from draw2d, `WRITE_SLICE` 25 ms a frame, progress in chat every 3 s, Save waits for it (it
  may copy from the file Save writes), quitting MGE leaves it incomplete; every write checked (a full disk stops
  it). In game 2026-12-01 (timing, packing): 61 s and 26 s jobs at 21-25 fps, 28-36 ms a frame in the job (a
  piece's write runs past the slice). **Cap** `MAX_PACK` 1,900 MB of video (converted files' sizes: blocks run
  ~5% bigger, still under 2 GB): 1.48 GB worked in game (dust3, ba3 + rr3: `/lm` played with the folders
  deleted); 1.7 GB crashed the game when a Save held it whole. Likely hard limit 2 GB: Lua 5.1 on Windows seeks
  with 32-bit offsets (inferred); the game is 32-bit (large address aware). Mod and folders shared apart have no
  cap. Past `EXPORT_WARN` 500 MB the export asks first (`Video.exportQuestion`, with the videos left out): every
  load reads the whole mod, and playing it writes each texture; big videos are better shared as folders.
  Writes while playing from a mod (dust3's two, 12.5 textures/s, PNG sizes measured): ~0.55 MB/s at quarter
  (what the budget mostly loads), ~1.6 at half, ~4.6 at full (2 / 6 / 17 GB an hour). SSD wear isn't a concern:
  a 600 TBW drive lasts ~12,000 hours of full-size playing even at 3x write amplification. Unmeasured: a hard
  drive's write time in the write-ahead frame; Defender's CPU scanning each written file.
- **Video folders** (`Video.FOLDERS`, first found wins): MGE's `assets/videos` (the converter writes there),
  the repo's / release's `videos/`, `atmoplay/videos/` (the players'). The picker, the export (sizing, packing,
  the converted-again check) and the preview all look in these, so a video someone shared plays, is picked
  and exports like one converted here (2026-12-01). Atmo Play looks in its players' folder first, then MGE's.
- Opening cuts the blocks out before splitting lines (`FileHandler.readModLines`, with `Atmo.scan`'s scan).
  `Atmo.scan` keeps each file's scan while its size and both 4 KB ends match, unless read whole. Opening, the
  preview, Save and the export share one scan.

## Mod audio (later: put off 2026-12-01, more complex than hoped)

- One sound a mod (the game plays one track): a video's own (today), a file from `mge/assets/audio/` (players'
  `atmoplay/audio/`) synced to a video (starts, pauses, restarts at its loop), or a file on its own with its own
  loop. Packed by Export like video. A mod line (`#atmoaudio name= sync=|loop=`), so a map without screens can
  have music. Video group: Sound "This video's / File…"; a mod-level Music spot for the unsynced file. Later maybe:
  by distance or players (one track, no seek: switching restarts it).
- A converted video's ogg looped apart from its video drifts: ogg vs frames / fps, ba +16 ms, cirno +113, lucky
  -11 a loop; hence syncing to the video.
- Volume: the game's music volume, no setting of ours; maybe an on / off toggle for quick access.
- **Only ogg plays** (in game 2026-12-01, `tools/audio_probe.lua`): mp3 (CBR, VBR + ID3, 48 kHz), wav, flac, opus
  don't, though SDL2_mixer's dll lists MINIMP3, DRFLAC, WAVE, OPUS. Other formats: convert with ffmpeg.
- A track that ends stops: no repeat, no game music after. Loop: a video's restarts with its frames; a file's
  needs its length: the last Ogg page's granule / the vorbis header's rate (Lua, offline: within 4 ms of ffprobe,
  which subtracts the encoder delay). `/music normal|repeat|random` exists but is the player's mode (not readable
  to restore it).

## Game facts (5.78, measured in game 2026-11-29 / 30)

- Lua can't decode video: converted offline. Drawing it as pixel boxes (`draw_box` per pixel) was rejected:
  ~64x36 at 2-3 ms.
- `load_texture`: TGA (raw, RLE, 24 / 32-bit, gray, palette) and PNG (RGB, palette, gray), also from
  `../../custom/` (and any path under data/script); non-power-of-two sizes fine. **A TGA whose rows aren't a multiple of 4 bytes crashes the game** (322 wide,
  24-bit). The same path twice gives the same id; unload is free and frees the slot; 100 held at once fine;
  toriui stops past slot 253 (shared with the UI).
- Script writes: binary, byte-exact, under data/script and `custom/`; overwrite; empty to 0 bytes. **Scripts
  can't create folders; writing into a missing one crashes the game** (cause inferred). Except under `replay/`:
  `add_replay_subfolder`, `remove_replay_subfolder`, `delete_replay`, `rename_replay` (untried for other files).
- Sound: `run_cmd("music play <path>.ogg")`, `music pause` / `resume` / `stop` / `volume 0-128`; stays in
  sync; no seek. It takes over the player's music; at music volume 0 Atmo Play says how to raise it.
- `/lm` of a 55 MB raw-block mod: no freeze; the block survives a binary read, MGE's text read and a save.
- `draw_box` faces show fixed parts of the texture (`draw_box_m` assumed the same), from the front of a thin box:

| Face | u | v | Seen as |
|---|---|---|---|
| y face, no rotation | 0-0.8 | 0-0.25 | upright |
| z face (rot x 90) | 0-0.8 | 0.25-0.5 | upright |
| y face, from behind | 0-0.8 | 0.5-0.75 | turned 180 |
| z face, from behind | 0-0.8 | 0.75-1 | turned 180 |

  End faces use u 0.8-1. u 0-0.8 measured to 0.001 from a ruler screenshot (0.796 assumed before showed 3 px of
  black at 480 wide).
- **Brightness**, shaders off: a face is lit by its facing and the result capped, so `set_color(4, 4, 4, 1)`
  gives the image's exact colors (pixel-matched at four angles; unboosted front 1.00, down 45 0.97, left 0.82,
  right 0.67, up 0.57). Shaders on (levels 1 and 2 alike; `tools/screen_light_probe.lua`): uncapped, source x
  boost x light, light = 0.69 + 0.31 x (face normal . `ambient_light_dir`), default.inc's (0, 0.71, 0.71); x4
  washed out. `Video.boost`: x4 off; on 1 / (0.69 + 0.31 x facing), the dir from `get_shader_option(8)`, read
  once a second and after a graphics reload.

## Costs (in game; the game ~96 fps without video)

Load per video frame by format (640x352 color, 4 frames a texture, 800x1408):

| Format | Load | Size |
|---|---|---|
| full color PNG | 7.9 ms | 204 KB |
| 256 colors PNG (default) | 3.2 ms | 67 KB |
| 64 colors PNG | 2.6 ms | 40 KB |
| gray PNG | 3.2 ms | 70 KB |
| full / 256 colors / gray TGA | 6.4 / 2.9 / 2.1 ms | 825 / 275 / 275 KB |

4 frames a texture cut the load per video frame: 256x192 gray 1.41 → 0.38 ms, 640x360 color 16.3 → 8.1,
960x720 gray 18.2 → 4.7.

Streaming, 1 frame a texture (`tools/video_stress.lua`):

| Video | Game fps mod / folder | Load ms mod / folder | Decode ms |
|---|---|---|---|
| 256x192 gray 15 | 96 / 95 | 4.3 / 1.6 | 0.35 |
| 480x360 gray 30 | 96 / 96 | 6.6 / 4.9 | 0.43 |
| 480x360 color 30 | 79 / 94 | 13.0 / 9.5 | 1.4 |
| 960x720 gray 30 | 54 / 68 | 21.9 / 18.4 | 0.64 |
| 1280x720 color 30, 2 in 3 frames kept or fewer | 17 / 20 | 51 / 47 | 4.7 |

Base64 decoding was the mod route's cost (53 ms a 720p color frame); raw blocks closed most of the gap. What's
left is load time, by texture size (hence the sizes); extracting to files isn't worth it.

With sizes (dust3, ba3 + rr3 720p, budget mostly one size down), per load: from the folder half 9 ms, quarter
2.7; from the 1.48 GB mod quarter 5.4 ms plus 1-2 ms read and decode (one 91 ms read, likely the first, uncached).
Game 88-95 fps from the mod, 92-93 from the folder (96 without video). A just-written file loads ~2x slower:
Windows Defender's scan on open (offline, this PC, real-time protection on): opening a PNG within ~5 ms of
writing it +3.3-3.7 ms (94-813 KB), 5 ms or more later nothing. A new file, a `wb` rewrite and an `r+b` edit in
place alike. In game (`tools/texture_age_probe.lua`, rr3 half, 284 KB, median of 30): `load_texture` 16.3 ms
written just before, 13.4 a frame before, 13.2 0.25 s before, 13.0 long before. Hence write ahead; extracting a
mod's video instead would cost ~15 s of work and 1.4 GB more disk a mod swap for the same load.

Decode (`Video.decode`, offline, the 1.48 GB export): plain finds, not patterns (an unanchored pattern is tried at
every byte), halved it: rr3 full 12.4 → 6.3 ms, half 3.05 → 1.42, quarter 1.00 → 0.51; ba3 (gray) full 1.5 → 0.8;
the ogg at play start 38-44 → 19-26 ms. Reading a texture's lines: 0.2-1.5 ms; writing it 0.3-1 ms.

Video's own cost (2026-11-30, dust3 export, one spot, fps cap 360, `tools/frame_timing.lua`): Video off 6.6 ms a
frame (151-153 fps), on 6.9-7.1 (141-145) at quarter size, ~7.7 at half: +0.4 ms a frame at quarter, +1.1 at
half (about `BUDGET`'s 0.15). Without Atmo Play 2.8 ms (360). Most of the rest is Atmo Play drawing the atmo
(`draw3d:atmoplay` 5.8 ms with Video off; 3,201 shapes, `maxdraws 5000` in that cfg, default then 1000). The 339 fps
5 s earlier was another view.

## The game's Lua (toribash.exe's startup script, read 2026-11-30)

`os.execute`, `os.exit`, `os.getenv`, `os.remove`, `os.rename`, `os.setlocale`, `io.popen` and `package.loadlib`
are set to nil; `require` empties `package.cpath` (no C modules); `io.open` refuses `../` and `tb_login.dat`. No
outside programs or native code: converting stays outside the game. The exe's function names (951 with an
underscore) against system_defines.lua: none loads textures in the background or in part. Names without an
underscore not checked (an in-game dump of `_G` would).

## Open

- Check in game (`/atmoplay video`): dust3 back to half with `BUDGET` 0.2 and the measured ratios. Two 720p
  videos stay at half by design (full ~24% of the time); convert at 360-480 for sharper. Tune `FIT`.
- Match-frame timing (in step in replays, pauses with the fight).
- The start hitch: the first ~2 s loaded full size (the budget stepped a size a second, from none): dust3 export
  8-18 fps, full loads ~38 ms (worst 52). Then mostly quarter (`over budget: 2 size(s) smaller`): half loads
  ~9-13 ms with ~2.5 ms prep each for 12.5 textures/s go over `BUDGET` 0.15. Now a size smaller once the
  second's budget is spent. In game (2026-11-30, `tools/frame_timing.lua`, averages only): the first 2 s after
  Video on 7.6-8.5 ms a frame (118-132 fps; before: the first 5 s at 18 fps), ~7.7 for a few seconds more (half
  size), then 7.0. Worst frames not measured.
- Switching mods (`/lm dust2`, then the dust3 export, 2026-11-30): the game's own `/lm` of the export froze ~2-3.5
  s (a 2 s timing window stretched to 5); Atmo Play's `match_begin` ~380 ms loading the export, of it ~75 ms reading
  the mod (scan, lines) and ~30 ms the ogg (decode, write) by offline times; the rest the atmo (3,201 shapes). A
  kept scan per file would save the ~65 ms scan when switching back. A new fight on the same mod: the 2 ms check.
- A picture on the back (screens have a black back).
- Not confirmed in game: everything under Built in Status; a real Explorer drag onto the converter; mods of
  1.5-1.9 GB; the timing log playing from a 1.4 GB mod.
- Not measured: the boost facing away (kept at side-on's); other shaders' light (0.69 / 0.31 are default.inc's);
  cold-cache disk reads.
- The stress mods (`mge_tests/video_load-video`, `stress_*`) were deleted 2026-11-29: make them again for
  `tools/video_stress.lua`.
