# MGE: Mod Group Editor

A Toribash script for editing mods. Select many objects, players or joints and move, rotate, scale or edit
them together, with a gizmo in the world and undo / redo.

For Toribash 5.76 and up. Extra body parts and videos need the 5.78 alpha. Work in progress.

## Install

1. Download `mge.zip` and unzip it into Toribash's `data/script` folder. You get `data/script/mge/mge.lua`.
2. In game, load a mod, then type `/ls mge/mge.lua` in chat.

F1 hides and shows the window.

## What you can edit

| List | What's there |
|---|---|
| **Objects** | Position, rotation, size, color, shape, physics, thrust and joints. **Generate** makes rows, rings and grids. |
| **Atmo** | Scenery beyond the 256 objects a mod can hold, with the same tools, plus video screens. |
| **Players** | Where players start, and the body parts and joints of each one. |
| **World** | The mod's name and messages, export and map import. |

## Basics

- **Select:** click in the world or on the list. Shift + click adds, Shift + drag draws a box.
- **Gizmo:** Move, Rotate or Scale everything selected. Hold Ctrl to snap, or Shift while moving to stop against
  other objects.
- **In place:** on, each object turns and scales around itself. Off, the selection does it as one group.
- **Number fields:** type and press Enter, or turn the mouse wheel over the field.
- **Align** (Core > Transform) lines the selection up with an object you click.
- **Joints:** pick a slot, **Link** two objects, then press **Create**.
- **Export / Import** saves objects and players as assets to use in other mods. A few examples are included.
- **Save** writes the mod to `data/mod/modmaker`, under the name on the World list.

## Players

- The **Player** tab moves whole players. **Parts** and **Joints** edit the body
  (experimental): pick parts on the map or in the world.
- **Mirror** makes the same edit on the other side, **Reset** brings back the default body.
- After playing, go back to the start of the fight to use the gizmo on parts.

## Atmo: bigger maps

Atmo objects don't count toward the 256 and are only drawn, until you make them solid.

- **To atmo** (Objects > Core > Misc) moves objects there, **To objects** (Atmo > Core) brings them back.
- **Save** keeps the atmo inside the mod, so there's one file to share. Players see it with the **Atmo Play** script,
  which comes with MGE (`/ls mge/atmoplay.lua`).
- For players without Atmo Play, **World > Export > Atmo** writes the scenery for the game's Shaders & Atmos menu:
  share `MGE - exp_<name>.atmo` from `data/atmospheres`.
- Slow on a big map? Keep **Settings > Max draws** at 512.

### Solid maps and props

These work in single player and replays, for players running Atmo Play.

- **World > Atmo > Playable** makes the map solid, **Default** makes it scenery again.
- **Static** off (Atmo Play tab, Physics > Flags) makes an atmo object a prop that players can push around.

### Video screens (experimental)

1. Install ffmpeg (`winget install Gyan.FFmpeg`), then drag a video onto `mge/tools/video_convert.cmd`.
2. On the Atmo list, **Atmo Play > Video > Add screen** and pick the video.
3. Share the mod with **World > Export > +Video**. For big videos share the mod and the folders from
   `mge/mge/assets/videos` instead: players put those in `data/script/mge/videos`.

The default size (360 pixels high, gray) runs lightest. One video at a time has sound.

### Map import (experimental)

**World > Convert map** turns Source maps (`.bsp` or `.vmf`: CS:S, CS:GO, TF2, HL2, Garry's Mod) into boxes. Make a folder
`mge/mge/assets/maps` and put them there. **Budget** is how many boxes become objects, **Atmo** how many more become scenery.

## Shortcuts

| Keys | Action |
|---|---|
| F1 | Hide / show the window |
| Alt + Q / W / E | Move / Rotate / Scale |
| Shift + Z / Y | Undo / redo |
| Ctrl + Shift + Z / Y | Previous / next selection |
| Ctrl + S | Save |
| Ctrl + A | Select / deselect all |
| Ctrl + N / D | New / duplicate |
| Delete | Delete the selection |
| Shift + drag | Box select |
| Ctrl + Shift + drag | Box select, hidden ones too |
| Esc | Close a popup |

## The game's limits

- 256 objects in a mod. Only ids 1-48 can move.
- 24 joints, only between objects with ids 1-48.

## License

MIT, see [LICENSE](LICENSE).
