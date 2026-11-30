# Atmo video screens (idea)

**Status:** player, MGE save and the raw-bytes block work in game; MGE's video controls and Loop too. Test videos and mods cleared 2026-11-29 (the probe and
stress mods in `mge_tests/` need making again for `tools/video_stress.lua`).
The probe scripts named below were deleted after their results were written here.

A video on a screen in the atmo, drawn by Atmo Play. Drawing only: no env objects or `set_obj_color` (256
objects is about 16x9 pixels, and the collider pool needs the ids).

| Route | How | Resolution | Cost | Risk |
|---|---|---|---|---|
| **Texture** (preferred) | thin box, a TGA per video frame | 256x144+ | 1 draw + 1 load per video frame | loads cost ms (measured below) |
| **Pixel boxes** | `set_color` + `draw_box_m` per pixel, same colors merged | ~64x36 | 2,304 px ≈ 2-3 ms per rendered frame, 128x72 ≈ 10 ms+ (estimate from 0.85 us a draw) | low graphics may cut shapes (500 safe everywhere) |

## Facts and limits

- Lua can't decode video: frames converted offline (ffmpeg is installed).
- Sound (works in game, 2026-11-29): `run_cmd("music play custom/<folder>/<file>.ogg")` from a script; beeps
  landed on the picture's second changes, `music pause` / `resume` stayed in sync. Also `stop`, `volume 0-128`.
  No seek seen; it takes over the player's music, and their music volume may be 0.
- Textures: `load_texture` reads TGA; toriui stops past slot 253, shared with the UI, so load / unload while
  playing.
- Size: uncompressed 256x144 at 15 fps ≈ 1.7 MB/s (less with RLE or lower fps).
- Every viewer needs Atmo Play and the video files.

## Packaging (user: everything in the .tbm is best; alternatives if there are issues)

Per minute of video at 15 fps, as base64 `#@`-style lines (calculated, unpadded frames):

| Stored as | Per minute |
|---|---|
| 256x144 raw 24-bit | ~133 MB |
| 256x144 256-color, uncompressed | ~44 MB |
| 64x36 256-color (pixel boxes, no files to unpack) | ~3 MB |
| audio, ogg 64 kbps | ~0.6 MB |

- For scale: a 6.3 MB mod loaded in 54 ms. Big text in Lua is a memory risk (32-bit game).
- Textures and sound need real files: Atmo Play would unpack them, into an existing folder (scripts can't create
  one or delete files). Binary writing from a script: not checked.
- **PNG:** toribash.exe has libpng built in; whether `load_texture` reads PNG is not checked (a bad file can
  crash). Would shrink frames a few times over.
- Fallback: a folder per video, `Toribash/custom/<name>/` (frames from there not checked).

### Direction (user, 2026-11-29)

- Target: ~5 min videos (e.g. Bad Apple); higher resolution is a bonus.
- Everything packed in the .tbm, Atmo Play unpacks and cleans up; running from a folder can use its own.
- Idea: a folder shipped in Atmo Play's zip, a few fixed file names overwritten frame by frame (nothing piles
  up). Silhouette video as run-length TGA might be 1-3 KB a frame (guess): 5 min in single-digit MB.
- Probe: `tools/video_files_probe.lua` (script writes, gray / palette TGA, PNG).

### File probe (in game, 2026-11-29): all passed

- A script writes binary files (byte-exact) under data/script and `custom/`, overwrites them and empties them
  (0 bytes). Audio written by a script plays.
- `load_texture` returns the same id for a path that is still loaded: unload before reusing a name.
- Loads: gray and palette TGA, PNG (RGB, palette, gray), and files from `../../custom/`.
- 256x144 detailed frame: PNG 41 KB, 1.5 ms; raw TGA 108 KB, 1.0 ms.
- Freshly written file: a 2 KB RLE TGA built in Lua took 0.14 build + 0.25 write + 3.4 ms load.

**Proposed design:** the converter makes padded PNG frames; in the .tbm they are base64 comment lines, in a
folder plain files. Atmo Play decodes, writes a few rotating names in a folder its zip ships, loads, and
empties them on quit. No codec of our own. Open: MGE must keep the video lines when saving; size of real
footage.

### Converter: `tools/video_convert.ps1` (built 2026-11-29)

Writes a folder (`custom/<name>/`: `f00001.png`..., `audio.ogg`, `info.txt`) and with `-Mod` a copy
`<mod>-video.tbm` with the same files as base64 `#v` lines between `#atmovideo` and `#atmovideo end`.
Bad apple (3 min 39 s), default 256x192, 15 fps, 8 gray levels: folder 11.4 MB, mod +15.5 MB. Measured PNG +
base64 MB, without audio (3 MB): 192x144 smooth 14 / 8 levels 8 / 1-bit 2.8 (1-bit loading not checked);
320x240 8 levels 16, 1-bit 6; 30 fps doubles it. Checked offline: mod decodes back to the folder's files.

Not checked in game: `/lm` of such a mod (`mge_tests/video_load-video.tbm`).

### Player v1 (built 2026-11-29, offline-tested only)

- `atmoplay/video.lua`; screens: atmo boxes with `video <name>`, thin in y, front faces -y (`draw_box_m`; its
  UVs assumed equal to `draw_box`'s). One video a mod. Window row: Play / Pause / Stop; ends stopped on frame 1.
- Source: the mod's block, else `custom/<name>/`. Converter `-Mod` adds a screen (and a draw-only header) if
  the mod has none.
- Bad apple's mod offline: block out 38 ms, frame index 16 ms, frames identical to the folder; audio decode
  370 ms (a hitch at the first Play).
- In game (2026-11-29): the player works.
- MGE keeps the video (offline-tested): Format.split skips the block; Save copies it from the source file
  (`Atmo.videoBlock`, an export's save over its project takes the project's). Not in the working copy or undo,
  so it doesn't play while MGE runs; deleting the screen keeps the block.
- Open: Atmo Play's zip carries `atmoplay/video/` (package.ps1 not run; new files need `git add` first);
  match-frame timing.

### MGE controls and loop (built 2026-11-29, offline-tested only)

- Atmo list > Core > Misc, boxes selected: **Video** (picks from `custom/` and the mod's own; trash removes),
  **Loop**, **Preview** Play / Pause / Stop (`mge/utils/video.lua`, Atmo Play's player).
- One video a mod: screens share name and `video_loop 1`. Atmo Play's window has Loop (starts at the mod's).
- Save: copies the source's block; packs from `custom/<name>/` when new or converted again; with no screen the
  block is dropped only if the folder can repack it.
- Open: the converter (`tools/`) isn't in mge.zip; no folder-only (not packed) choice.

### Streaming from the mod (2026-11-29; user: keep streaming, no extraction for now)

- The mod's text isn't kept: frame positions only (Bad apple: 4 MB held offline, was ~30), frames read from the
  file. A new fight compares size, the part before the block and the last 4 KB.
- Stress (in game, user's eye, no numbers: the timing command was broken): up to 480x360 30 fps, streamed
  57 MB mod, smooth after a quick hitch at the start.
- Measured (`atmoplay_video.log`; game ~96 fps without video), per video frame:

| 30 fps video | From | Game fps | Video frames kept | Read (decode) ms | Load ms |
|---|---|---|---|---|---|
| 480x360 color | mod | ~40 | all | 15 | 13 |
| 960x720 gray | mod / folder | 44 / 68 | all / all | 4.5 / 0 | 22 / 19 |
| 1280x720 color | mod / folder | 9 / 21 | 1 in 3 / 2 in 3 | 53 / 0 | 51 / 47 |

  So: the mod's extra cost is the base64 decode (and some load); at 720p loading alone is too slow in color.
- **Writing into a missing folder crashes the game** (folder_probe stopped at its first try, `io.open` "wb"; cause
  inferred). No way to create folders found. video.lua writes only where `video/readme.txt` is readable.

### Near-raw video data (built 2026-11-29; playback not run in game)

- The block is now `#atmovideo 2`: `#v ` lines of raw bytes, `=` escaping NUL, LF, CR, Ctrl-Z and `=`. Base64
  (`1`) dropped: such mods are saved again from MGE (folder needed) or reconverted.
- Probe (`tools/raw_probe.lua`): `/lm` takes it (55 MB, no freeze); survives binary read, MGE's text read and a
  save; a 1280x720 color frame decodes in 3.7 ms in game (base64 ~53).
- Markers count only at line starts (`
#vf`): data can contain them.
- Offline: rebuilt mods' frames equal the folders'; MGE packs the converter's block. Bad apple 15.5 -> 12.5 MB.
- Stress (`tools/video_stress.lua`, in game 2026-11-29; game ~96 fps without video):

| Video | Game fps mod / folder | Load ms mod / folder | Mod's decode ms |
|---|---|---|---|
| 256x192 gray 15 | 96 / 95 | 4.3 / 1.6 | 0.35 |
| 480x360 gray 15 | 95 / 96 | 7.8 / 5.0 | 0.42 |
| 480x360 gray 30 | 96 / 96 | 6.6 / 4.9 | 0.43 |
| 480x360 color 30 | 79 / 94 (was 40 with base64) | 13.0 / 9.5 | 1.4 |
| 960x720 gray 30 | 54 / 68 (was 44) | 21.9 / 18.4 | 0.64 |
| 1280x720 color 30, 2 in 3 frames kept or fewer | 17 / 20 (was 9) | 51 / 47 | 4.7 |

  Decoding is solved; the mod's remaining gap is a slower load of the just-written file (cause inferred).
  Extraction isn't worth it. Left: load time, by texture size.

### Released with MGE (2026-11-29)

- mge.zip carries `tools/video_convert.ps1` and `.cmd` (drag a video on it; asks name, color, height). README
  section "Video screens". Checked from an unzipped mge.zip in a scratch game folder (questions with a stand-in
  `Read-Host`); a real Explorer drag not tried.
- MGE's controls are the Atmo list's **Video** tab (`ui/editor_video.lua`): Add screen, Selected (box's video),
  then the mod's Loop and Preview, shown without a selection. Not run in game.
- **Add screen**: picks a video, adds a 6.4-wide box in its shape facing the camera\n  (`Video.newScreen`), one undo step. Not run in game.\n- **Several videos a mod** (user, 2026-11-29; supersedes "one video a mod" above): a `#atmovideo` block each;
  `atmoplay/video.lua` `newSet` plays a player per name together, files `<name>_<k>.png` / `<name>.ogg`. Screens
  of one video share playback and loop; `video_sound 1` picks the one heard (else the first screen's). MGE's tab
  acts on the selection; preview plays the selected screens' videos. Not run in game.
- Size (2026-11-29): a 3.5 min color video, 15 fps: 1.9 GB at 720, 625 MB at 360, 230 MB at 192 (gray 192: 19).
  Saving a mod with the 1.7 GB one crashed the game: MGE now packs at most 80 MB per mod (`Video.MAX_PACK`); the
  converter estimates from three samples and asks. Color uses PNG level 4 (720p: 215 s -> 40 s, +9%).
- MGE's preview: Play adds the selected screens' videos (in game: both play). Not confirmed: saving a two-video mod
  and Atmo Play playing it.
- **4 frames a texture** (2026-11-29; probe in game: slices upright with turns I, x -90, z 180, z 180 + x -90).
  Load per video frame: 256x192 gray 1.41 -> 0.38 ms, 640x360 color 16.3 -> 8.1, 960x720 gray 18.2 -> 4.7. The
  converter writes `per 4` (block `per=4`); per 1 still plays. The screen's back shows a slice 2 frames off.
  Playback not run in game.
- **Faces show u 0-0.8 exactly** (measured to 0.001 from a ruler screenshot, all four slices; v exact quarters),
  not 0.796: at 480 wide the old padding showed 3 px of black, side by side with the turned slices it shook. The
  converter now makes widths in steps of 16, textures 5/4 as wide, last column smeared right. Packed screens get
  a black back (its slices would play 3,4,1,2). Each frame's top and bottom row is black: filtering at a
  slice's edge mixed in the neighboring frame (a flicker). Videos converted before: convert again.
- **Costs with several videos** (in game 2026-11-29: fps rises with screens unseen): a video with no screen seen from its front
  and on screen loads nothing (time and sound go on; MGE's preview too since 2026-11-30: it loaded every video
  all the time, ~15 loads a second on dust3); at most one video loads
  per drawn frame, turns going round.
- **Objects in the way** (user, 2026-11-30: screens behind walls cost fps): seen also needs one of 5 rays (picture
  middle and corners) past the solid atmo shapes (any size: boxes, spheres, pills; see-through and no_depth ones
  don't count, nor ones outside the graphics level; `Video.occluder`). Asked only when a texture is due, kept 0.25 s (dust3: 3,201
  shapes, built 4 ms per mod / MGE undo step, a check 0.2 ms at most). The game's own
  objects and the players don't count. MGE's ghosted lists (all but Atmo and F1) draw no screens and load nothing.
  In view means the picture's rectangle (cut at the eye; `Video.inView`), not a sphere round the screen: that
  counted a screen within ~3.7 units behind the camera (user: fps hit close to screens, facing away).
- **Yield** (user: 60 fps; built 2026-11-29, not run in game): a smoothed game frame without the videos' loading
  over 1/57 s (back under 1/59, so a 60 cap isn't slow; an `fpscap` of 60 or less is measured against itself, re-read every second: read once,
  a cap toggled later made a slideshow) -> each video loads at most twice a
  second.
- Next (user): 256-color mode (measured: 640x352 color 3.5 min 640 MB
  -> 222, 64 colors 140; load time in game not checked).
- **Save and open** (2026-11-29, built, not run in game): only 4-frame videos (older ones: convert again). Kept
  blocks copied byte for byte, packing written straight into the file, opening cuts the blocks before splitting.
  Offline on 15 MB: kept save ~370 -> ~80 ms, packing memory 95 -> 10 MB, open lines 91 -> 36 ms. MGE packs up to
  200 MB (mods over ~70 MB untried in game).
- **Pack on demand** (user, 2026-11-29, after a 260 MB mod ran MGE out of memory; supersedes "Save keeps the
  video"): Save writes no video; World > Export > Video mod packs `exp_<name>_video.tbm` (from custom/, or copied
  from the open file). Saving over a file holding video that's nowhere else asks. MGE and Atmo Play scan mods a
  chunk at a time (`Format.scanVideos`) and never hold the videos. Not run in game.
- **Edges** (2026-11-29): side faces showed other parts of the texture (other frames flickering along the
  edges). The picture is now a flat box (0.00001) at the front, black from 0.001 behind it (the 0.002 slab still
  showed its sides as thin lines); relies on back faces being culled. Not run in game.
- **Texture formats** (palette probe in game, 2026-11-29; 640x352 color, 4 frames a texture, 800x1408):

| Format | Load per video frame | Size per video frame |
|---|---|---|
| full color PNG (today) | 7.9 ms | 204 KB |
| 256 colors PNG | 3.2 ms | 67 KB |
| 64 colors PNG | 2.6 ms | 40 KB |
| gray PNG | 3.2 ms | 70 KB |
| full color / 256 colors / gray TGA | 6.4 / 2.9 / 2.1 ms | 825 / 275 / 275 KB |

  256 colors (no dithering) looked alike at a 2D thumbnail's scale: the converter's color default (user), `-Colors 0`
  for full color; it also asks for fps.
- **On / off** (user, 2026-11-29, simpler than Play/Pause/Stop + Autoplay): MGE sets each video on (default) or
  off (`video_off 1`), plus loop and sound; on videos play from the start, in MGE all the time. Atmo Play has one
  player setting, Video on/off (`video` in atmoplay.cfg): off loads nothing, screens black. Saving keeps MGE's
  playback (it restarts on a mod switch or when which videos are on changes).
- Next items: match-frame timing, start hitch (may be gone), "In mod" switch, 4 frames a
  texture.

## Design sketch

- An atmo box with an extra `video <name>` line (the game's atmo parser skips unknown lines). Atmo Play would
  have to draw it itself, not leave it to the game.
- Timing: real time, or match frames (stays in sync in replays and pauses with the fight).

## Decisions (user, 2026-11-29)

- Timing: real time is the common case; match frames as a second option.
- Sound: nice to have; worth building without.

## Measured (5.78, 2026-11-29)

| Set | Load, bench / while playing | fps playing at 15 |
|---|---|---|
| 256x144 raw | 1.0 / 1.3 ms | 96 (as without a screen) |
| 256x144 RLE (flat test pattern) | 0.4 / 0.6 ms | 96 |
| 256x256 raw | 1.8 / 2.0 ms | 96 |
| 512x288 raw | 3.6 / 4.1 ms (max 15.5) | 95, one 82 ms frame |

- Non-power-of-two, 24-bit, 32-bit RLE all load; `draw_quad` shows them upright.
- **A TGA whose row bytes aren't a multiple of 4 crashes the game** (322 wide 24-bit: access violation, reading
  past the buffer; cause inferred). A converter must force width to a multiple of 4.
- Unload is free and frees the slot (600 cycles reused one id); 100 held at once fine; same path twice gives
  the same id. First-time disk reads (cold cache) not measured.
- `draw_box` faces show fixed slices of the texture, whatever the size (atlas):

| Face (from the front of the thin box) | u | v | Seen as |
|---|---|---|---|
| y face, no rotation | 0-0.8 | 0-0.25 | upright |
| z face (rot x 90) | 0-0.8 | 0.25-0.5 | upright |
| y face, from behind | 0-0.8 | 0.5-0.75 | turned 180 |
| z face, from behind | 0-0.8 | 0.75-1 | turned 180 |

  The end faces use the rest (u 0.8-1). Faces are lit, so slightly darker than `draw_quad`.

## Padded frames (in game, 2026-11-29)

256x144 in the top left of a 320x576 TGA on the y face fills it exactly. Playing at 15 fps, 96 fps unchanged:

| Set | Load per video frame |
|---|---|
| raw (what real footage will be near) | 4.8 ms (max 6.3) |
| RLE (flat test pattern) | 1.3 ms (max 1.7) |

## Brightness (solved, in game 2026-11-29)

**`set_color(4, 4, 4, 1)` before the textured `draw_box`** gives the image's exact colors (pixel-matched at
four angles). The face is lit by its facing and only the result is capped, so the boost fills it up:

| Facing (front = towards the default camera) | Front | Down 45 | Left 45 | Right 45 | Up 45 |
|---|---|---|---|---|---|
| Unboosted | 1.00 | 0.97 | 0.82 | 0.67 | 0.57 |

One earlier front view read 0.69 (unexplained; the boost covers anything from 0.25 up).

Measured with shaders off ("potato"). With shaders on (`tools/screen_light_probe.lua`, 2026-11-30; levels 1 and 2
read the same) nothing is capped: the face shows source x boost x light, linear (x1.25 -> 1.14, x2 -> 1.83), so x4
washed out. Light at x2 by facing, relative to the default camera side: front 0.915, down 45 1.00, left / right 45
0.85, up 45 0.70: exactly 0.69 + 0.31 x (face normal . (0, 0.71, 0.71)), default.inc's `ambient_light_dir` (its
sun, 0 0.97 0.25, doesn't fit: down 45 would be darker than front). Screens side-on to it showed dimmer (user).
`Video.boost(m, light)`: x4 with shaders off; on, 1 / (0.69 + 0.31 x facing) with the dir read from
`get_shader_option(8)` (facing clamped 0..1: facing away not measured). Other shaders' ambient / sun colors may
change 0.69 and 0.31: not measured.

Flicker at some angles (user: two colors overlapping): the black back 0.001 behind the picture (now `RECESS`
0.01), and in MGE the preview's faces in the same planes as MGE's own box of the screen (now `INSET` 0.01 a side).
Not run in game.
A graphics reload (`resolution_changed`) gives loaded texture ids to other textures (screens swapped videos, as
MGE's icons did): players load each slot's path again (`Player:reloadTextures`), in MGE and Atmo Play.

## Open

- Pad with black (the magenta test padding left a 1 px fringe).
- Fewer loads if wanted: 4 frames per texture (one per strip, picked by the box's orientation).
- Then the feature: converter script, `video <name>` atmo line, timing (real time or match frames), how files
  are shared.
