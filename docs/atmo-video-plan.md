# Atmo video screens

Current design and the game facts it rests on. History: git log of this file.

**Confirmed in game:** player (mod and folder sources), several videos a mod, 4 frames a texture, raw blocks,
seen test, on / off, MGE's Video group and preview, converter from an unzipped mge.zip, sizes and budget (dust3, rr3
+ ba3 720p: 92-93 fps of 96, mostly half, ~9 ms a load; Ryzen 9800X3D / RTX 5080, an average PC likely 2-3x), write
ahead, Export > +Video.

**User decisions:** 2026-11-29: ~5 min videos (Bad Apple) the target, higher resolution a bonus; everything in the
.tbm; real time first, match frames later; sound nice to have; streaming, no extraction; several videos a mod;
per-video on / off, no Play / Pause / Stop. 2026-12-01: Save writes no video; Export > +Video makes the copy to
share; a mod can be shared apart from its video folders (no cap, small `/lm`); mod audio put off (too complex).

**Dropped:**
- Save packing video into the mod, or rewriting its lines in place (`r+b`): worked (1.55 GB, Ctrl+S ~75-140 ms),
  but versions held GBs, reconverting left GBs unused, `/lm` froze 2-3.5 s, ~1.9 GB cap.
- Videos in `Toribash/custom/`: the game's per-player texture folder, cleared on mobile.
- Converter `-Mod`: Export does it. Sizes under 120 high: a 90-high quarter loads barely faster than 180.
- Base64 blocks (53 ms decode a 720p color frame), 1 frame a texture: convert again.
- Extracting a mod's video to files: ~15 s and 1.4 GB disk a mod swap for write ahead's load.
- `draw_box` a pixel: ~64x36 at 2-3 ms.
- Budget 0.15 / x4 / back under 0.8: two 720p stuck at quarter. Stepping only at a second's end: first ~2 s full
  size, 8-18 fps. Sphere seen test: counted screens behind the camera.

## Format

- **Screen:** atmo box with `video <name>` (the atmo parser skips unknown lines), thin in y, picture on the front
  (-y). `video_loop 1`, `video_off 1` (black), `video_sound 1` (else the first screen's is heard). A video's
  screens share playback; its first screen's lines count.
- **Block**, one a video: `#atmovideo 2 name=<n> fps=<f> frames=<n> per=4 frame=WxH texture=WxH sizes=1,2,4`,
  `#vf 1 <length>` per texture, then `#vf 2` / `#vf 4 <length>`, `#va <length>` (ogg), `#atmovideo end`. Items are
  `#v ` lines (240 bytes); `<length>` = their bytes with line breaks (scans jump marker to marker). `=` escapes NUL,
  LF, CR, Ctrl-Z (EOF to Windows text reads), `=`. Markers count only at line starts. A smaller size counts only with
  every texture; `frame` / `texture` are full size's. No lengths: read in chunks; no sizes: full only.
- **Folder** `mge/assets/videos/<name>/`: `f00001.png`, `f00001_2.png`, `f00001_4.png`, `audio.ogg`, `info.txt`
  (`fps`, `frames`, `per 4`, `frame`, `texture`, `sizes 1 2 4`, `bytes` (else every file is opened: 4,982 files 169
  ms), `audio`).
- **Texture:** 4 frames stacked; strips 3-4 turned 180. Width steps of 16, texture 5/4 as wide (faces show u 0-0.8),
  last column smeared right. Each frame's top and bottom row black (edge filtering flickered).

## Converter (`tools/video_convert.ps1`, `.cmd`; in mge.zip)

ffmpeg; writes to `../mge/assets/videos`. Drag a video on the .cmd: asks name, colors (1 gray, 2-4 = 64 / 128 /
256, 5 full), height, fps, then "Convert another one?". Rotation flag (ffprobe `stream_side_data=rotation`, +-90)
swaps width / height. Defaults 360 high, 24 fps, gray 8 levels; `-Color` 256 colors a texture, no dithering; PNG
level 4. `-Sizes 3`: half and quarter too (120+ high, one decode). Estimates size from 3 samples, asks first.

Sizes add ~45% (half 35%, quarter 11%). 3.5 min at 15 fps: full color 1.9 GB at 720, 625 MB at 360, 230 MB at 192;
gray 192 19 MB. 640x352: full color 640 MB, 256 colors 222, 64 colors 140.

## Atmo Play (`atmoplay/video.lua`, `runtime.lua`)

- **Reading:** `Format.scanVideos` reads 1 MB chunks to a block, then jumps by lengths, file kept open
  (`Format.batch`; reopening was 80% of a scan). 1.48 GB offline: 63 ms, 8,133 reads; reading 1.2 GB whole 3.9 s.
  Texture lines read when due (`Format.fileReader`, nothing held). Same mod, new fight: compares size, non-block
  text and block headers (2 ms).
- **Source:** the block, else the first folder found (`Video.folders`): `videos/` beside ap.lua (players';
  atmoplay.zip ships `ap/videos/readme.txt`), `ap/videos/`, `atmoplay/videos/` (older releases), `mge/assets/videos/` beside Atmo Play's
  folder, `mge/mge/assets/videos/`. Project tests play from folders.
- **Playing:** real time from mod load, a player a video (`Video.newSet`), one heard (`music play`; a block's ogg
  written to `atmoplay/video/<name>.ogg`). `video` in atmoplay.cfg off: nothing loads, screens black. Another atmo,
  or MGE running, closes video and sound until the next mod load.
- **Frames:** written to `atmoplay/video/<name>_<k>.png`, 3 slots (shown, previous (maybe queued), next), loaded,
  unloaded before reuse, emptied on close (no delete). `video/readme.txt` ships so the folder exists.
- **Write ahead** (`Player:prepareNext`): a drawn frame without a load writes one video's next texture into the free
  slot at the current size; its load then only loads (no read, decode, write or Defender delay). Size or texture
  changed: written at load. Mod source, playing and seen only. Offline 10 s: 123 of 125 loads.
- **Drawing** (draw3d, before the atmo: see-through atmo writes depth): picture a `FLAT` 0.00001 box at the front,
  turned per strip (`Video.slice`); black box from `RECESS` 0.01 behind (0.001 z-fought). Other faces get no area.
- **Seen test:** a due texture loads only if a screen is seen from the front, in view (`Video.inView`, cut at the
  eye), one of 5 rays (middle, corners at 80%) past solid shapes (`Video.occluder`: boxes, spheres, pills; not
  see-through, no_depth, props, shapes over the graphics level, game objects). Kept 0.25 s. 3,201 shapes: built 4
  ms, check <= 0.2 ms. One video loads a drawn frame, in turns; time and sound go on.
- **Sizes:** load cost ~ pixels (~11 ns a pixel at 256 colors; 720p texture ~50 ms). Smallest size >= `FIT` 0.75 of
  the largest seen screen's on-screen height (longer edge, so turned screens count); smaller needs `COARSER_MARGIN`
  1.25 more room; changes at the next texture. Unseen video: smallest.
- **Budget** (`Set:budget`): over `BUDGET` 0.2 of time on textures (read, write, load; per second) every video goes a
  size coarser (`coarser`, max 2) at once. Back when the sharper size stays under `SHARPER_ROOM` 0.9 for a second:
  time x measured cost ratio, clamped to `SHARPER_RATIO` 1.5-4x (stale costs gave 60x), `SHARPER_COST` 3.5x until
  measured. Full / half ~2x from a folder (20 / 10 ms), ~3.1x from the mod. Two 720p (dust2_video, folders,
  2026-12-01): rule asks full, half ~12% of the time, full ~24%: stays half.
- **Yield:** smoothed frame without video loads over `SLOW_FRAME` 1/57 s until under `RECOVERED_FRAME` 1/59
  (`fpscap` <= 60: against the cap) -> 2 loads a second a video.
- **Graphics reload** (`resolution_changed`) remaps texture ids: `Player:reloadTextures`, shader light re-read.
- Dev: `/atmoplay video` (debuglog.lua) logs costs, written ahead, sizes, budget, screen rule (`screen rule <video>
  1/2 (412 of 720 px)`) every 5 s to `atmoplay_video.log`; `tools/video_stress.lua` runs stress mods.

## MGE (`mge/utils/video.lua`, `ui/editor_video.lua`)

- Atmo list > **Atmo Play** tab > Video group: Add screen (6.4 wide, facing the camera, one undo step), Video
  (folders and the open mod's; trash removes), Playback On / Loop, Sound. Acts on all screens of the selected videos.
- **Preview:** Atmo Play's player; on videos always play (restart on on / Loop / Sound change or mod switch). Atmo
  list and F1 only. Occluders rebuilt per undo step. Box `FRONT` 0.06 thicker in front, `INSET` 0.01 narrower a
  side (same-plane faces z-fought).
- **Save** writes no video; `Video.saveWarning` when the file held some. Same-name `/lm` doesn't reread: the probe
  reloads as `mge_tests//`.
- **Export > +Video:** `exp_<name>_video.tbm`, videos in use only, copied from the open file when it holds the
  same (header and first texture match), else packed from the folder. `Video.startExport`: coroutine from draw2d,
  `WRITE_SLICE` 25 ms a frame, chat progress every 3 s, Save waits, quitting leaves it incomplete, writes checked.
  In game 2026-12-01: 61 s / 26 s jobs at 21-25 fps.
- **Cap** `MAX_PACK` 1,900 MB (blocks ~5% bigger): 1.48 GB worked in game; 1.7 GB crashed when Save held it whole.
  Likely 2 GB: 32-bit seeks (inferred). Over `EXPORT_WARN` 500 MB it asks (`Video.exportQuestion`): every load reads
  the whole mod; share big videos as folders.
- Disk writes from a mod (two videos): ~0.55 MB/s quarter, ~1.6 half, ~4.6 full. A 600 TBW SSD lasts ~12,000 h at
  full.
- **Folders** (`Video.FOLDERS`, first wins): `assets/videos`, `videos/` beside ap.lua, `ap/videos/`, `atmoplay/videos/`.
  Picker, export and preview use them all.
- Opening cuts blocks out before splitting lines (`FileHandler.readModLines`). `Atmo.scan` is kept while size and
  both 4 KB ends match; shared by open, preview, Save and export.

## Mod audio (put off)

- Plan: one track a mod: a video's own (today), or a file (`mge/assets/audio/`, players' `atmoplay/audio/`) synced
  to a video or looped alone; packed by Export; `#atmoaudio name= sync=|loop=` (no screens needed); Sound "This
  video's / File...", a mod-level Music spot. No seek: switching restarts. Volume: the game's music volume.
- A video's ogg looped apart drifts (ba +16 ms, cirno +113, lucky -11 a loop): sync to the video.
- **Only ogg plays** (2026-12-01, `tools/audio_probe.lua`): not mp3, wav, flac, opus, though SDL2_mixer lists them.
- An ended track stops (no game music after). A file's loop needs its length: last Ogg granule / vorbis rate (Lua,
  within 4 ms of ffprobe). `/music normal|repeat|random` is unreadable.

## Game facts (5.78, 2026-11-29 / 30)

- **5.76 (2026-12-02, `tools/png_probe.lua`): `load_texture` reads no PNG** (RGB, palette, the frames; -1), TGA
  loads; no `fpscap` option (`get_option` returns nothing). So videos are 5.78+: `Video.canShow` loads a 1x1 PNG
  once, without it Atmo Play keeps screens black and silent and says so once. TGA frames (any version) would be
  bigger mods; not done.

- `load_texture`: TGA (raw, RLE, 24 / 32-bit, gray, palette), PNG (RGB, palette, gray), under data/script and
  `../../custom/`; non-power-of-two fine. **TGA rows not a multiple of 4 bytes crash** (322 wide, 24-bit). Same path
  = same id; unload free; 100 held fine; toriui stops past slot 253.
- Writes: binary, byte-exact, under data/script and `custom/`. **Writing into a missing folder crashes; scripts
  can't create folders**, except `add_replay_subfolder` under `replay/`.
- Sound: `run_cmd("music play <path>.ogg")`, `pause` / `resume` / `stop` / `volume 0-128`; in sync; no seek;
  replaces the player's music.
- Music volume (2026-12-12, `tools/music_volume_probe.lua`): `set_option("musicvolume", n)` changes a playing
  track at once and prints nothing; `/music volume n` prints "Volume: n". Both change `get_option`; neither
  writes `default.cfg` then. Music slider in Atmo Play's window and MGE's Settings (`Video.musicSlider`):
  set_option while dragged. The 0-volume chat hint is gone (the slider replaces it). The game's knob is
  `TB_MENU_DEFAULT_BG_COLOR`, lost on a movable window's body: Atmo Play passes `darkerMode` (as Replay Focus).
- Each `/music` command prints its reply ("Playing: path", "Music stopped") and the command itself:
  `Video.music` sends them silent with a console hook returning 1 for the call (the game's runCmd
  `CMD_ECHO_FORCE_DISABLED`).
- `/lm` of a 55 MB raw-block mod: no freeze.
- Thin `draw_box` from the front: y face u 0-0.8 v 0-0.25 upright; z face (rot x 90) v 0.25-0.5; y from behind v
  0.5-0.75 turned 180; z from behind v 0.75-1 turned 180. End faces u 0.8-1 (0.8 measured to 0.001).
- **Brightness**, shaders off: capped, so `set_color(4, 4, 4, 1)` gives exact colors (unboosted: front 1.00, down 45
  0.97, left 0.82, right 0.67, up 0.57). Shaders on (`tools/screen_light_probe.lua`): uncapped, light = 0.69 + 0.31
  x (normal . `ambient_light_dir`), default.inc dir (0, 0.71, 0.71). `Video.boost`: 4 off, 1 / light on, dir from
  `get_shader_option(8)` each second and after a graphics reload.
- Sandbox: no `os.execute`, `io.popen`, C modules; `io.open` refuses `../`. No exe function loads textures in the
  background or in part (951 underscore names checked).

## Costs (in game; ~96 fps without video)

Load per video frame (640x352 color, 4 a texture): PNG full color 7.9 ms / 204 KB, 256 colors 3.2 / 67, 64 colors
2.6 / 40, gray 3.2 / 70; TGA full / 256 / gray 6.4 / 2.9 / 2.1 ms. 4 a texture vs 1: 256x192 gray 1.41 -> 0.38 ms,
640x360 color 16.3 -> 8.1, 960x720 gray 18.2 -> 4.7.

1 a texture (`tools/video_stress.lua`), fps mod / folder: 480x360 color 30 79 / 94; 960x720 gray 30 54 / 68;
1280x720 color 30 17 / 20 (load 51 / 47 ms). Load time by texture size is what's left (hence sizes).

Sizes (dust3, two 720p), per load: folder half 9 ms, quarter 2.7; 1.48 GB mod quarter 5.4 + 1-2 ms read and decode.

Write ahead (2026-11-30, dust3 export, both videos): 61-64 of 63 textures a 5 s written ahead, quarter load 5.4 ->
2.6 ms (folder 2.66), 96-97 fps at the 96 cap (88-94 before), worst frame 13-21 ms (21-27 before).

**Just-written files load slower** (Defender scans on open): offline, within ~5 ms of writing +3.3-3.7 ms. In game
(`tools/texture_age_probe.lua`, 284 KB): 16.3 ms just written, 13.4 a frame later, 13.0 old. Hence write ahead.

`Video.decode` (offline, plain finds): rr3 full 6.3 ms, half 1.42, quarter 0.51; ogg at start 19-26 ms. Reading a
texture's lines 0.2-1.5 ms, writing 0.3-1.

Frame cost (2026-11-30, dust3 export, cap 360, `tools/frame_timing.lua`): Video off 6.6 ms, quarter +0.4, half
+1.1. Without Atmo Play 2.8 ms; `draw3d:atmoplay` 5.8 ms (3,201 shapes).

## Open

- In game (`/atmoplay video`): dust3 back to half with `BUDGET` 0.2. Two 720p stay half by design; convert at
  360-480 for sharper. Tune `FIT`.
- Not confirmed in game: item lengths, yield under 60 fps, edge / flicker fixes, reload after a graphics change,
  `mge/assets/videos`, Save without video, `atmoplay/videos/`, budget ratios,
  preview restart on Loop / Sound, stop under another atmo / MGE, converter rotation and defaults, Explorer drag
  onto the converter, 1.5-1.9 GB mods.
- Start: first 2 s 7.6-8.5 ms a frame, then 7.0 (averages, 2026-11-30); worst frames not measured.
- Mod switch (2026-11-30): the game's `/lm` of the export froze ~2-3.5 s; `match_begin` ~380 ms (~75 mod read, ~30
  ogg, rest the atmo). A kept scan per file would save ~65 ms.
- Match-frame timing (in step in replays, pauses with the fight).
- A picture on the back (screens have a black back).
- Unmeasured: boost facing away; other shaders' light; cold-cache reads; hard drive write time; Defender CPU.
- `tools/video_stress.lua`'s stress mods are gone: remake them before using it.
