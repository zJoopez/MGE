# Atmo video screens

Current design and the game facts it rests on. History: git log of this file (condensed 2026-11-30).

**Status:** works in game: Atmo Play's player (from the mod and from `custom/`), several videos a mod, 4 frames
a texture, the raw-bytes block, skipping unseen screens, on / off, MGE's Video tab and preview, sizes and the
load-time budget (dust3, rr3 + ba3 720p: 92-93 fps of 96, mostly half size at ~9 ms a load; on a Ryzen 9800X3D /
RTX 5080, an average PC likely 2-3x the load time). The converter in mge.zip was checked from an unzipped zip.
Write ahead (2026-11-30, dust3 export, both videos, `/atmoplay video`): 61-64 of 63 textures a 5 s written
ahead, quarter loads 5.4 → 2.6 ms (as from `custom/`: 2.66), 96-97 fps at the 96 cap (was 88-94), worst frame
13-21 ms (was 21-27). The faster decode and scan ran in that test (not timed apart).
Built, offline-tested only (no in-game result yet): item lengths (2026-11-30), World > Export > Video mod, the wall and view tests, yield under 60 fps, the edge
and flicker fixes, the texture reload after a graphics change.

User decisions (2026-11-29): ~5 min videos (Bad Apple) the target, higher resolution a bonus; everything in the
.tbm; real time first, match frames a second option; sound nice to have; keep streaming (no extraction); several
videos a mod; per-video on / off instead of Play / Pause / Stop.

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
- **Folder** `Toribash/custom/<name>/`: `f00001.png`..., the smaller sizes' `f00001_2.png` / `f00001_4.png`,
  `audio.ogg`, `info.txt` (`fps`, `frames`, `per 4`, `frame`, `texture`, `sizes 1 2 4`, `audio`).
- **Texture:** 4 video frames, one a quarter of its height; strips 3 and 4 stored turned 180 (as their faces
  show them). Widths in steps of 16, the texture 5/4 as wide (faces show u 0-0.8), last column smeared right.
  Each frame's top and bottom row black: filtering at a strip's edge mixed in the next frame (a flicker).

## Converter (`tools/video_convert.ps1`, `.cmd`; in mge.zip)

ffmpeg. Drag a video onto the .cmd: asks name, colors (1 gray, 2-4 = 64 / 128 / 256, 5 full), height, fps; at the
end "Convert another one? [y/n]" (`choice`, a new PowerShell each time).
Defaults: 192 high, 15 fps, gray 8 levels; `-Color` uses 256 colors a texture (no dithering), PNG level 4.
`-Sizes 3` (default): also half and quarter height, each 36+ high (widths in steps of 16 again), all from one
decode. Writes the folder; `-Mod` also a `<mod>-video.tbm` with the block (and a screen plus a draw-only header
if the mod has none), written a file at a time (it held the whole mod in memory, failing near 1 GB); the given
mod is read whole, so over 256 MB is refused (give one without video). Estimates the size from three samples (every size) and asks before it starts.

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
- **Source:** the mod's block, else `custom/<name>/`. One from `custom/` is named in chat at load: players the
  mod is shared with see a black screen there (a lighter export once passed for complete).
- **Playing:** real time from the mod's load, a player a video (`Video.newSet`), all together, one heard
  (`music play`; a block's ogg written to `atmoplay/video/<name>.ogg`). Player setting Video on / off
  (`video` in atmoplay.cfg): off loads nothing, screens black.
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
- **Budget:** over `BUDGET` 0.15 of the time spent on textures (read, write, load; a second at a time), every
  video loads a size smaller than its screens need (`Set.coarser`, up to 2), as soon as the second's budget is
  spent (at its end it hitched 2 s at the start: below); back when the sharper size (x4 `SHARPER_COST`) would stay
  under 0.8 of the budget, a whole second measured. The yield below only answers a game slow without videos.
- **Yield:** a smoothed game frame (without the videos' loading) over 1/57 s, until under 1/59 (a 60 cap isn't
  slow; with `fpscap` 60 or less, against the cap, re-read every second) → each video loads at most twice a
  second.
- **Graphics reload** (`resolution_changed`) gives loaded ids to other textures (screens swapped videos):
  each slot's path is loaded again (`Player:reloadTextures`) and the shader light read again.
- Dev: `/atmoplay video` (debuglog.lua) logs costs, how many loads were written ahead, the sizes loaded and the
  budget's step every 5 s to `atmoplay_video.log`; `tools/video_stress.lua` runs the stress mods.

## MGE (`mge/utils/video.lua`, `ui/editor_video.lua`)

- Atmo list > **Video** tab: Add screen (a 6.4-wide box in the video's shape facing the camera, one undo step),
  Video (pick from `custom/` and the open mod's; trash removes), Playback On / Loop, Sound. Acts on the
  selected screens' videos, on all their screens.
- **Preview:** Atmo Play's player; the videos that are on always play (restart when which are on changes or on
  a mod switch; saving keeps them). Drawn on the Atmo list and with F1; the other lists draw no screens and
  load nothing. Same seen test, occluders rebuilt per undo step. The preview box is 0.06 thicker in front of
  MGE's own box and 0.01 narrower a side (`FRONT`, `INSET`: faces in one plane z-fought).
- **Save keeps the video** (`Video.save`, 2026-11-30). In game 2026-12-01: `modmaker/dust3.tbm` 1,548,954,426
  bytes after saves: 926 KB of pad (the first save's lines), ba3 + rr3 untouched and playable, the 38,607 lines
  after them; Ctrl+S ~75-140 ms in MGE's key_down (mostly serializing the mod, by offline estimate) plus ~50 ms
  reload. Not tried in game: a reconverted video's append. Layout: video blocks
  first, the mod's own lines last. The usual Save rewrites those lines in place (`r+b`; probe in game: opening a
  loaded mod `r+b`, rewriting its start, the bytes after untouched, appending at the end all worked; scripts
  can't rename or delete, and a file can't be copied onto itself). Shorter lines: the rest becomes
  `#atmovideo pad` comment lines, each at most 202 bytes (a file can't shrink; the game's line limit is unknown);
  `Format.withoutVideos` drops them and lines of spaces. A video new to the file or reconverted in `custom/`
  (header or first texture differ): its block is written after the end over frames, the replaced block's header
  turned `#atmovideo 0` (one byte: unplayable), the old lines padded, the new lines last; a save cut short keeps
  the old lines. The first save with video writes the lines first, then the blocks (the next save moves the
  lines). Each video comes from the target's own block, else the open file's (copied), else `custom/` (packed);
  none: Save asks and says so. Atmo Play's "same mod" check compares everything outside the blocks and each
  block's header. Dead weight (replaced blocks, pad) stays until an Export writes a clean copy. A `/lm` of the
  same name doesn't read the file again: the probe reloads under another spelling (`mge_tests//`).
  Before (2026-11-29): Save wrote no video (a 260 MB mod ran MGE out of memory when Save packed it whole).
  **World > Export > Video mod** writes `exp_<name>_video.tbm`, a clean copy:
  blocks copied byte for byte from the open file when they match `custom/` (header and first texture), else
  packed from it, a piece at a time. A video that doesn't fit: a confirmation names it before writing.
  Written over frames (`Video.startExport`): a coroutine resumed from draw2d, `EXPORT_SLICE` 25 ms a frame,
  progress in chat every 3 s, Save waits for it (it may copy from the file Save writes), quitting MGE leaves it
  incomplete. Estimate (not measured in game): packing 1.2 GB from custom/ is ~21 s of work offline, so ~30 s at
  ~28 fps; copying from the open file is far lighter. At most 1,900 MB of video (`MAX_PACK`). In game 2026-11-30: dust3
  with ba3 + rr3 exported to 1,476 MB (a freeze of seconds, then fine), `/lm` worked and played with `custom/`
  deleted (scan 306 ms offline). 1.7 GB crashed the game when MGE's Save held it whole. Likely hard limit 2 GB: Lua 5.1 on Windows
  seeks with 32-bit offsets (inferred, not tried); the game is 32-bit (large address aware).
- Opening cuts the blocks out before splitting lines (`FileHandler.readModLines`, with `Atmo.scan`'s scan).
  `Atmo.scan` keeps each file's scan while its size and both 4 KB ends match, unless read whole; the usual Save
  signs it again (`Atmo.keepVideos`: the blocks didn't move). Opening, the preview and Save share one scan.

## Game facts (5.78, measured in game 2026-11-29 / 30)

- Lua can't decode video: converted offline. Drawing it as pixel boxes (`draw_box` per pixel) was rejected:
  ~64x36 at 2-3 ms.
- `load_texture`: TGA (raw, RLE, 24 / 32-bit, gray, palette) and PNG (RGB, palette, gray), also from
  `../../custom/`; non-power-of-two sizes fine. **A TGA whose rows aren't a multiple of 4 bytes crashes the game** (322 wide,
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

## The game's Lua (toribash.exe's startup script, read 2026-11-30)

`os.execute`, `os.exit`, `os.getenv`, `os.remove`, `os.rename`, `os.setlocale`, `io.popen` and `package.loadlib`
are set to nil; `require` empties `package.cpath` (no C modules); `io.open` refuses `../` and `tb_login.dat`. No
outside programs or native code: converting stays outside the game. The exe's function names (951 with an
underscore) against system_defines.lua: none loads textures in the background or in part. Names without an
underscore not checked (an in-game dump of `_G` would).

## Open

- Tune `BUDGET`, `FIT` in game (`/atmoplay video`): two 720 videos on a 3k-shape map dropped fps before sizes.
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

Video's own cost (2026-11-30, dust3 export, one spot, fps cap 360, `tools/frame_timing.lua`): Video off 6.6 ms a
frame (151-153 fps), on 6.9-7.1 (141-145) at quarter size, ~7.7 at half: +0.4 ms a frame at quarter, +1.1 at
half (about `BUDGET`'s 0.15). Without Atmo Play 2.8 ms (360). Most of the rest is Atmo Play drawing the atmo
(`draw3d:atmoplay` 5.8 ms with Video off; 3,201 shapes, `maxdraws 5000` in that cfg, default 1000). The 339 fps
5 s earlier was another view.
- A picture on the back (screens have a black back).
- Not confirmed in game: everything under Built in Status; a real Explorer drag onto the converter; mods of
  1.5-1.9 GB; the timing log playing from a 1.4 GB mod.
- Not measured: the boost facing away (kept at side-on's); other shaders' light (0.69 / 0.31 are default.inc's);
  cold-cache disk reads.
- The stress mods (`mge_tests/video_load-video`, `stress_*`) were deleted 2026-11-29: make them again for
  `tools/video_stress.lua`.
