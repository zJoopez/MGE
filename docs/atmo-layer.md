# Atmo layer (MGE's Atmo list)

How MGE keeps and edits atmo objects, and the game facts behind it. Built 2026-11-14 (was atmo-tab-plan.md;
its history is in git). User-facing description: README, "Atmo".

## Design

- **Data:** `ModData.parsed.atmo`, objects with `kind = "atmo"`. `utils/atmo.lua` reads and writes `.atmo`
  text keeping every line in order, the object's name, file lines (`shader`, `opt`...) and `player` sections;
  `size` is read as `sides` and written back as `size`, `rot` unchanged.
- **Storage:** inside the mod as `#@ ` lines (docs/atmo-play-plan.md, "Format"). No fallback to the old
  `data/atmospheres/MGE - <mod>.atmo` (dropped 2026-11-28: deleting every atmo object brought it back on the next
  load); the Atmo list's Import reads those files. World > Export writes clean copies.
- **One edit path:** `utils/transforms.lua` works on lines only for atmo objects (`inWorld` false, no
  `set_obj_*`); rows, gizmo, camera framing and the pivot all use it. `ModData.getEditSelection()` gives the
  selected atmo objects while the Atmo list shows.
- **To atmo / To objects** (Objects: Core > Misc; Atmo: Core's last row): joint-linked objects stay; To objects only as far as free ids go;
  one undo step. Objects entering the atmo get colors limited to 0–2.
- **Drawing:** the game draws the mod's objects; the atmo gets the Max draws the ones on screen leave
  (`countGameObjects`), so they always win over atmo. Only the Atmo list hides them live
  (`AtmoLayer.setObjectsSeeThrough`: `set_obj_vis`, they still collide; shown when leaving the list or on F1,
  hidden again after reloads) and draws them faint (`AtmoLayer.seeThroughAlpha`, Atmo Play's
  `Drawer.collectObjects` / `drawObject`) in the room the atmo leaves, last, so the atmo shows inside them. On
  Objects the atmo objects are ghosts. Tried 2026-12-01/02 and dropped: MGE / Atmo Play drawing the objects with the
  atmo, nearest first. Hiding and giving back across quit, mod switch, reload and draw errors caused bugs, hidden
  objects lose the move-prediction ghost, see-through ones broke the draw order, and Lua pills get the Ray tracing
  artifact; mods have at most 256 objects, so their share stays bounded.
  Max draws per frame (`AtmoLayer.maxDraws`, Highlight's `startRoom`): the game's objects on screen, the hovered
  pick, what's edited (Generate preview pieces and joint anchors, selected objects: `collectEdited` /
  `planEdited`, on screen only, nearest first by `orderNearestIn`, one plain draw each), then the nearest atmo and
  the Atmo list's faint objects; detail (outlines, anchor halos) for the nearest 16 before the atmo, the rest only
  with what the atmo leaves (scenery over highlight detail). The preview is drawn before the atmo, selection
  highlights after. Max draws set above what the graphics settings allow: the game drops the last drawn
  (selection highlights first); left so on purpose (2026-12-02), the user picks Max draws. Generate adds at most
  `MAX_GENERATE`. Map placement keeps its own 512 with outlines last
  (`MapPlace.maxDraws`).
  `AtmoLayer.shade` (Settings > Shade, config `atmoShade`): unselected atmo fades by distance with Atmo Play's
  `Drawer.shadeAt` (drawer.lua is loaded into MGE.AtmoPlay for it).
- **The game's loaded atmo** is unloaded once when MGE starts (`Atmospheres.Unload`, only when `_ATMO` says
  one is loaded); `atmo.cfg` isn't touched.

## Game facts (this install)

- The atmo loader is `Atmospheres.ParseFile` (`system/atmospheres_manager.lua`). Per object: `shape` (box /
  cube, sphere, cylinder / capsule, `custom <model>`), `pos`, `rot`, `size` / `sides`, `color` (above 2:
  0–256), `parent`, `rotate` / `move`, `count` + `random*`, `no_depth 1`, `min_level` / `max_level` (0–2),
  `queue_player`, `drawfunc` / `framefunc` (functions in a sidecar `<name>.lua`). File lines: `shader`,
  `shaderopt`, `opt`. Unknown lines are skipped (so physics lines can ride along).
- **Rotation:** an atmo's `rot` turns like a mod object's: rotX(-x) rotY(-y) rotZ(-z), what `get_obj_rot`
  gives (measured in game). Atmos exported by MGE before 2026-11-14 negated it.
- Sizes: spheres and capsules as in mod files (x radius, y length; `drawCapsule` passes `size.y, size.x`).
- The game's 34 atmos: 2,733 objects, nearly all only `shape pos rot size color`.
- Atmos are client-side: each player loads their own; the mod never carries one to other players.
- `Atmospheres.LoadAtmo` can be called from a script (paths with `../` load from `data/`), but isn't cheaper:
  one `UIElement3D` per object, all drawn every frame with the same `draw_*_m` calls, plus toriui's work; it
  also replaces the player's atmo and can change options.
- How many shapes are drawn a frame depends on the graphics setting; ~10,000 ghosts drew on the lowest.
- Scripts can't delete files (`os.remove` didn't work in game) or create folders (sample assets ship the
  `assets/atmo` folder).
