# Atmo video screens (idea)

**Status:** probing done (textures, box mapping, brightness, sound, file writing, PNG); player v1 works in game; MGE save keeps the video (not checked in game). Probe
`tools/video_probe.lua`, frames
in `data/script/videoprobe/`.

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
| y face, no rotation | 0-0.796 | 0-0.25 | upright |
| z face (rot x 90) | 0-0.796 | 0.25-0.5 | upright |
| y face, from behind | 0-0.796 | 0.5-0.75 | turned 180 |
| z face, from behind | 0-0.796 | 0.75-1 | turned 180 |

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

## Open

- Pad with black (the magenta test padding left a 1 px fringe).
- Fewer loads if wanted: 4 frames per texture (one per strip, picked by the box's orientation).
- Then the feature: converter script, `video <name>` atmo line, timing (real time or match frames), how files
  are shared.
