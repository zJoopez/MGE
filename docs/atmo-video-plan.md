# Atmo video screens

Current design and the game facts it rests on. History: git log of this file (condensed 2026-11-30).

**Status:** works in game: Atmo Play's player (from the mod and from `custom/`), several videos a mod, 4 frames
a texture, the raw-bytes block, skipping unseen screens, on / off, MGE's Video tab and preview. The converter
in mge.zip was checked from an unzipped zip. Built, offline-tested only (no in-game result yet): World > Export > Video mod, the wall and view
tests, yield under 60 fps, the edge and flicker fixes, the texture reload after a graphics change.

User decisions (2026-11-29): ~5 min videos (Bad Apple) the target, higher resolution a bonus; everything in the
.tbm; real time first, match frames a second option; sound nice to have; keep streaming (no extraction); several
videos a mod; per-video on / off instead of Play / Pause / Stop.

## Format

- **Screen:** an atmo box with `video <name>` (the game's atmo parser skips unknown lines), thin in y, the
  picture on its front (-y). `video_loop 1`, `video_off 1` (black), `video_sound 1` (the one heard; else the
  first screen's). Screens of one video share its playback; its first screen's lines count.
- **Block** in the mod, one a video: `#atmovideo 2 name=<n> fps=<f> frames=<n> per=4 frame=WxH texture=WxH`,
  then `#vf` (a texture) and `#va` (the ogg) items of `#v ` lines (240 bytes), `#atmovideo end`. Near-raw
  bytes: `=` escapes NUL, LF, CR, Ctrl-Z (end of file to Windows text reads) and `=`. Markers count only at
  line starts: data can hold them. Base64 (`1`) and 1-frame-a-texture videos: convert again.
- **Folder** `Toribash/custom/<name>/`: `f00001.png`..., `audio.ogg`, `info.txt` (`fps`, `frames`, `per 4`,
  `frame`, `texture`, `audio`).
- **Texture:** 4 video frames, one a quarter of its height; strips 3 and 4 stored turned 180 (as their faces
  show them). Widths in steps of 16, the texture 5/4 as wide (faces show u 0-0.8), last column smeared right.
  Each frame's top and bottom row black: filtering at a strip's edge mixed in the next frame (a flicker).

## Converter (`tools/video_convert.ps1`, `.cmd`; in mge.zip)

ffmpeg. Drag a video onto the .cmd: asks name, color, height, fps. Defaults: 192 high, 15 fps, gray 8 levels;
`-Color` uses 256 colors a texture (no dithering; `-Colors 0` full color), PNG level 4. Writes the folder; `-Mod`
also a `<mod>-video.tbm` with the block (and a screen plus a draw-only header if the mod has none). Estimates
the size from three samples and asks before it starts.

Sizes, 3.5 min at 15 fps: full color 1.9 GB at 720, 625 MB at 360, 230 MB at 192; gray 192: 19 MB. 640x352
full color 640 MB, 256 colors 222, 64 colors 140. Bad Apple (3:39, 256x192 gray, 8 levels, 1 frame a texture):
+12.5 MB in the mod.

## Atmo Play (`atmoplay/video.lua`, `runtime.lua`)

- **Reading:** `Format.scanVideos` finds the blocks a 1 MB chunk at a time; the rest of the mod is read as
  usual; a texture's lines are read from the file when due (`Format.fileReader`). Video is never held whole. A
  new fight compares the size, the part before the first block and the last 4 KB instead of reading again.
- **Source:** the mod's block, else `custom/<name>/`.
- **Playing:** real time from the mod's load, a player a video (`Video.newSet`), all together, one heard
  (`music play`; a block's ogg written to `atmoplay/video/<name>.ogg`). Player setting Video on / off
  (`video` in atmoplay.cfg): off loads nothing, screens black.
- **Frames:** a texture written to `atmoplay/video/<name>_<k>.png` (3 slots: the shown one and the one before
  may still be queued) and loaded; unloaded before its name is reused. Files emptied on close (scripts can't
  delete). `video/readme.txt` ships so the folder exists; checked once a player.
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
- **Yield:** a smoothed game frame (without the videos' loading) over 1/57 s, until under 1/59 (a 60 cap isn't
  slow; with `fpscap` 60 or less, against the cap, re-read every second) → each video loads at most twice a
  second.
- **Graphics reload** (`resolution_changed`) gives loaded ids to other textures (screens swapped videos):
  each slot's path is loaded again (`Player:reloadTextures`) and the shader light read again.
- Dev: `/atmoplay video` (debuglog.lua) logs costs every 5 s to `atmoplay_video.log`; `tools/video_stress.lua`
  runs the stress mods.

## MGE (`mge/utils/video.lua`, `ui/editor_video.lua`)

- Atmo list > **Video** tab: Add screen (a 6.4-wide box in the video's shape facing the camera, one undo step),
  Video (pick from `custom/` and the open mod's; trash removes), Playback On / Loop, Sound. Acts on the
  selected screens' videos, on all their screens.
- **Preview:** Atmo Play's player; the videos that are on always play (restart when which are on changes or on
  a mod switch; saving keeps them). Drawn on the Atmo list and with F1; the other lists draw no screens and
  load nothing. Same seen test, occluders rebuilt per undo step. The preview box is 0.06 thicker in front of
  MGE's own box and 0.01 narrower a side (`FRONT`, `INSET`: faces in one plane z-fought).
- **Save writes no video** (a 260 MB mod ran MGE out of memory when Save packed); saving over a file holding
  video that's in no `custom/` folder asks. **World > Export > Video mod** writes `exp_<name>_video.tbm`:
  blocks copied byte for byte from the open file when they match `custom/` (header and first texture), else
  packed from it, a piece at a time. At most 200 MB of video (`MAX_PACK`; 1.7 GB crashed the game).
- Opening cuts the blocks out before splitting lines (`FileHandler.readModLines`). `Atmo.videos` keeps each
  file's scan while its size and both 4 KB ends match, unless read whole (a scan ~0.35 s per 100 MB offline; the preview asks once
  a video).

## Game facts (5.78, measured in game 2026-11-29 / 30)

- Lua can't decode video: converted offline. Drawing it as pixel boxes (`draw_box` per pixel) was rejected:
  ~64x36 at 2-3 ms.
- `load_texture`: TGA (raw, RLE, 24 / 32-bit, gray, palette) and PNG (RGB, palette, gray), also from
  `../../custom/`; non-power-of-two sizes fine. **A TGA whose rows aren't a multiple of 4 bytes crashes the game** (322 wide,
  24-bit). The same path twice gives the same id; unload is free and frees the slot; 100 held at once fine;
  toriui stops past slot 253 (shared with the UI).
- Script writes: binary, byte-exact, under data/script and `custom/`; overwrite; empty to 0 bytes. **Scripts
  can't create folders; writing into a missing one crashes the game** (cause inferred).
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
left is load time, by texture size; extracting to files isn't worth it.

## Open

- Match-frame timing (in step in replays, pauses with the fight).
- The start hitch (may be gone).
- A picture on the back (screens have a black back).
- Not confirmed in game: everything under Built in Status; a real Explorer drag onto the converter; mods over
  ~70 MB.
- Not measured: the boost facing away (kept at side-on's); other shaders' light (0.69 / 0.31 are default.inc's);
  cold-cache disk reads.
- The stress mods (`mge_tests/video_load-video`, `stress_*`) were deleted 2026-11-29: make them again for
  `tools/video_stress.lua`.
