# MGE: Mod Group Editor

A Toribash script for editing mods. The game's own editor changes one object at a time. MGE selects
many objects, players or joints and moves, rotates, scales or edits them together, with a gizmo in
the world and undo / redo.

Built for Toribash 5.76 and up; extra limbs and videos need the 5.78 alpha. Work in progress.

## Install

1. Download `mge.zip` and unzip it into Toribash's `data/script` folder. You get
   `data/script/mge/mge.lua` and `data/script/mge/mge/...`.
2. In game, load a mod, then type `/ls mge/mge.lua` in chat.

Another folder name works too (`/ls <folder>/mge.lua`), also one folder deeper. Keep each copy's files
together: `build.txt` tells MGE which copy it is.

F1 hides or shows the window. Running `/ls mge/mge.lua` again shows the running window instead of
starting a second one.

## What it does

The window has four lists, each with its own tabs. Rows are in collapsible groups, one open at a time.

| List | Tabs |
|---|---|
| **Objects** | **Core**: Transform (position, rotation, scale, color, shape, align), Physics (mass, friction, bounce, hardness, flags), Misc (visibility, model, reindexing ids, To atmo), Thrust (frames, direction, axes). **Joints**: the 24 joint slots; Place (position, Link, Align), Motor (axis, range, strength, velocity), Other (type, visibility). **Generate**: rows, rings and grids of new objects, each piece turned with Rot or the Rotate gizmo. **Atmo Play**: what only Atmo Play reads: Events (when: frames, a player entering an area, touches, an object in an area, points, dismembers, another event; do: move, turn, resize, push, chase, face, orbit, bob, shoot; random ranges), edited in an overlay and in the world. |
| **Atmo** | **Core**: Transform's rows as on Objects and To objects, no groups. **Generate**: as on Objects. **Atmo Play**: what only Atmo Play reads: Physics, Props (visibility, Collision, Motion), Thrust, Video (screens). |
| **Players** | **Player**: start position, rotation, scale and part averages of the selected players, model reset. **Parts**: Transform, Physics, Thrust and Scoring of the selected body parts. **Joints**: Place, Motor, Physics and Scoring of the selected joints. |
| **World** | The mod's name (where Save writes), its message lines (`|` starts the next one), the atmo's shader, Export (Atmo, Mod, +Video), map import, Reset all (loads the classic mod). |

- Number fields apply what you type when you leave them (click elsewhere) or press Enter, then show the
  new value as their placeholder. Esc while typing drops it. The Generate tab's fields keep their text:
  Enter there generates.
- Click objects in the world to select them. Shift + click adds to the selection.
- The gizmo (Move, Rotate, Scale) works on everything selected. Hold Ctrl while dragging to snap
  (Ctrl + Shift: the fine step). The steps are in Settings > Snapping.
- **In place** (the toggle left of the gizmo tools): Rotate and Scale (gizmo or Rot / Scale rows) turn and size
  each object around itself, positions unchanged. Off: the selection turns and scales as one group around its
  center. Works on objects and atmo objects, and the gizmo on body parts; kept in config.cfg.
- **Shift** while dragging Move: the selection stops flush against other objects; drag past the middle of one
  to jump to its other side. **Each** (default): every selected object stops by itself; **Group** (Settings >
  Snapping): they keep their layout. Turned objects, spheres and pills stop where their real shapes meet (in a
  dense pile of them, at their bounding boxes). Keep Shift held until you let go. Body parts stop at objects and at
  other parts.
- **Turning jointed objects:** the game pulls a turned object straight when its hinge is on a static one (a door).
  MGE swaps a box's sides at 90 degree steps so it holds. At other angles, turn on the joint's Helper (Joints, Other)
  and a small hidden ball in the saved file holds it. The ball takes one of the 48 dynamic objects and 24 joints: the
  counts include it, and the lists show its ids in their own color.
- **Groups** (the folder button under the Objects or Atmo list): type a name, **New from selection** makes a group
  of the selected objects; later a click on its name selects it again (Shift adds it). **Add** / **Remove** put
  the selected objects in or out, the pencil puts its name in the field to edit (Enter renames), the bin deletes
  the group (its objects stay). Each list has its own. Copies join no group, but duplicating a whole group makes a new one ("Walls 2").
- **Joints** (Objects list): click a slot (Shift adds), or a joint's anchor in the world. **Link**: click one of
  its two objects' buttons, then an object in the world or the list; **Create / Update** writes it to every
  selected slot (a new joint goes halfway between the two objects' facing surfaces). With nothing picked in an
  empty slot, Create adds two joined objects. **Duplicate** copies the selected joints into the lowest empty
  slots. **Align** puts the anchor on the line between the two objects:
  **Start** / **End** on their centers, **In** / **Out** on their facing surfaces, **Mid** halfway between those.
- **Align** (Core > Transform): press **Align to object** and click one. MGE's window hides and a top bar previews
  the selection lined up with it (drag turns the camera). Pick X / Y / Z, then a place along it, low to high:
  -Touch (against the reference's low side), Min, Center, Max, Touch (against its high side; Z: on top). The
  touches take one axis. Each or Group, with a line saying what will happen. Turned objects and round shapes
  touch where they really meet. Works on atmo objects too.
- **Export** saves the selected objects (or a player's model) as an asset. **Import** adds one in
  front of the camera. Assets live in `mge/mge/assets/obj` and `mge/mge/assets/player`, and a few
  examples come with the download.
- **Settings** (UI size, camera follow, Max draws, snapping steps and more) and the color picker's saved colors
  are kept in `mge/mge/config.cfg`, so they stay between game sessions and over updates.
- **Save** writes the mod to `data/mod/modmaker/<name>.tbm`, named on **World → Core → Name** (the loaded mod's
  name, `mge` for the classic mod; click it to change it). Saving over a file that isn't this mod's asks first.
  While you edit, MGE reloads a working copy (`modmaker/mge-work.tbm`) so changes show in the game straight away.

### Players and their body parts

The **Players** list's tab decides what everything acts on:

- **Player tab:** whole players. The list has a row per player with its model (default body, or how many parts
  changed); a click selects it (Shift adds), as do world clicks and Shift + drag. The list's buttons add,
  duplicate, import, export and delete players.
- **Parts and Joints tabs:** single body parts and joints of the players' models, on a map of the default tori
  seen from behind (its left on the left; joints only on the Joints tab), whatever shape the mod gives the body,
  with the player buttons P0, P1... above it.

On the part tabs:

- **Selecting:** click a part or joint on the map, Shift + click adds. P0, P1... pick whose parts the map shows; a
  selection can span players. Clicks in the world pick parts and joints too, Shift + drag adds the ones in the
  box (Ctrl + Shift: hidden ones too). Ctrl + A selects all of the shown player's parts (on the Joints tab: its
  joints). Ctrl + Shift + Z / Y bring back an earlier selection, as on Objects.
- **Mirror** (on the list's bar, on by default, kept between sessions): an edit also changes the left / right
  twin, mirrored. A twin joint gets the same axis, range and numbers (as the default body has them), only its
  position mirrored.
- **Reset** (on the list's bar): the selected parts and joints back to the default body (Mirror: their twins
  too), one undo step. Nothing else moves.
- **Cut off** (on the list's bar, 5.78 alpha): the selected foot or hand comes loose with what hangs on it, a copy
  takes its place. Click again to put it back.
- **Import** (on the Parts list's bar, 5.78 alpha): adds an object asset as body parts, hung on a part or loose with a
  cut-off foot or hand (a scooter's deck, say). At most 16 extra parts and joints per fighter; no static objects, no
  3D models.
- **Color** works on extra parts only.
- Known limit, a game bug: extra parts, copied feet too, sink through the dojo floor. Objects hold them.
- **Editing:** the rows and the gizmo (Move, Rotate, Scale) work on the selection, one undo step each. Values are
  in the player's layout, as the mod file writes them. A joint moves only when both parts it links are
  selected; the others stay where they are. Rotating both parts turns their joint's axis too. The gizmo follows **In place**; scaling a group (In place off) sizes the
  joints between its parts too. Joints alone: Move, and Scale for their radius.
- The gizmo needs the bodies where the mod puts them: back to the fight's start (frame 0) after playing.
- The head stays a sphere: another shape crashes the game.

### Map import (experimental)

World list → **Convert map** turns a Hammer `.vmf` or a compiled Source `.bsp` (CS:S, CS:GO, TF2,
HL2, Garry's Mod) into static boxes. Put maps in `mge/mge/assets/maps`. You pick the part of the map
to convert and where it goes in the world, then Convert adds the boxes. A mod holds 256 objects, so
pick a region (one bombsite, not a whole map).

### Atmo: scenery beyond 256 objects

A mod holds 256 objects. Scenery beyond that goes in the mod's **atmo**: objects the game draws without
collisions. Players load an atmo themselves (main menu → Shaders & Atmos → Atmos); it doesn't come with
the mod.

- **The Atmo list** (next to Objects) shows the atmo objects as A1, A2… with the same grid and bottom bar:
  - **New** adds a box in front of the camera, **Duplicate** and **Delete** work on the selected ones.
  - **Import** reads an `.atmo` from `assets/atmo` or `data/atmospheres` (the game's atmos and your own)
    and adds its objects where the file has them. **Export** writes the selected ones to `assets/atmo`.
  - On this list the mod's objects turn see-through.
- **Editing:** the **Core** tab has Transform for the selected atmo objects; the gizmo, clicks and Shift + drag
  work the same. The last row has **To objects**. The **Atmo Play** tab holds what only a playable atmo mod
  reads (Atmo Play, below); the game's own atmo ignores those lines: Physics (Mass, Friction, Bounce, Hardness,
  Flags; Static off makes a pushable prop), Props (Visible, Collision, Motion), Thrust and Video. Lines MGE doesn't
  edit (depth, graphics levels, animation) are kept as written. The **Generate** tab works as on Objects, and its
  pieces go to the atmo (no joints field: atmos have none).
- **To atmo** (Objects → Core → Misc) moves the selected objects into the atmo and frees their ids. **To
  objects** moves atmo objects back while there are free ids. Objects joined by a joint stay.
- **Saving:** Save keeps the atmo **inside the mod**, as `#@` comment lines the game skips (one file to
  share), and opening the mod reads it back. **Atmo Play** draws it when the mod is loaded (a playable mod: also
  solid). For players without Atmo Play, **World → Export**: **Atmo** writes
  `data/atmospheres/MGE - exp_<name>.atmo` (loaded in the game's Shaders & Atmos > Atmos), **Mod** writes
  `modmaker/exp_<name>.tbm`, the mod without its atmo. Both ask the name first (default: the mod's), so wip and
  final copies don't change the mod's own name. The `exp_` prefix keeps exports apart from your mods: a mod's name
  never starts with it (loading `exp_foo.tbm` and saving writes `foo.tbm`), so an export replaces only an earlier
  export of the same name, without asking. A mod whose atmo is only in an old `MGE - <mod>.atmo` file opens
  without it: Import that file on the Atmo list, then Save.
- **The game's own atmo** is unloaded when MGE starts, so the saved copy loaded in game doesn't show on
  top of the one you're editing. Your default atmo setting isn't changed.
- **Drawing:** the game draws only so many shapes a frame, depending on its graphics settings. MGE draws the
  nearest atmo objects on screen: in color on the Atmo list, as faint ghosts on the Objects and Players
  lists. **Settings → Max draws** (5000 / 2000 / 1000 / 512, default 512) caps the shapes a frame: the mod's
  objects on screen count first, then the Generate preview and selection highlights on screen (nearest first),
  then the atmo; outlines past the nearest 16 only use what the atmo leaves. Lower keeps big maps' fps steady.
  **Settings → Shade** (off by default) fades atmo slightly with distance, so walls of one color stay apart.
  On the Atmo list selected atmo objects show their own color tinted toward the highlight color (no extra shape
  each), so all of them show however many are selected; with the color picker open, their own color.
- **Convert map** has two budgets: **Budget** is how many boxes become objects (up to the free ids),
  **Atmo** is how many more go to the atmo (the smaller boxes). Budget 0 puts every box in the atmo and
  leaves the object ids free. The placement view draws those boxes in purple.

### Playable atmo

Atmo objects are only drawn: tori fall through them. A **playable atmo mod** makes them solid in game with
the **Atmo Play** script, which the players need: it moves hidden objects onto the atmo objects near
each player, in fights, and the game records those moves, so replays need nothing extra.

- **Collision** (Atmo list, Atmo Play tab, Props): **Player** makes an atmo object solid near players,
  **Objects** near the mod's dynamic objects and moving props (flying props hit it). Both off (the default, and
  To atmo): only drawn. Map import's atmo overflow and atmo objects turned dynamic get both on.
- A mod whose atmo has solid objects or props is **playable**; there's no switch:
  - fights in the editor are solid: MGE moves the pool with the same code Atmo Play uses (hide the window
    with F1 to play),
  - **Save** writes one file into `modmaker/` like any mod: the mod, its atmo inside it and a pool of static
    objects on every free id (grey: replays without Atmo Play show the solid parts near the players). No separate `.atmo` file.
  - the mod's own static objects stay (the mod works without Atmo Play). Those that match a solid atmo
    object's material join the pool too: from frame 1 of a fight they're hidden and drawn as atmo (marked
    `#atmoplay real`, a line the game skips).
- Opening a playable mod reads its atmo back into the Atmo list; the pool isn't shown (it's made again from
  the free ids on every save and reload).
- Solid are boxes, spheres and capsules with a position. Custom models and objects with `count`, random
  (`rpos`, `rsize`), animated (`move`, `rotate`, draw functions) or parented lines are only drawn.
- **Atmo Play** comes with MGE (`atmoplay.lua` and `atmoplay/` in MGE's folder: `/ls mge/atmoplay.lua`) and
  as its own small release for players (`atmoplay.zip`). While MGE is open, Atmo Play leaves playable mods
  to MGE.
- **Hiding the window (F1)** draws the atmo as it looks in game (its own colors, no selection).
- **Settings → Dynamic atmo**: how MGE plays props while you test, for your computer (Atmo Play has the same
  for players). **Detail**: Low flies them as spheres, Medium (default) as their real shapes, High also
  collides them with the atmo. **Ghosts** (on by default): flying props' move predictions while a turn waits;
  off saves work with many props. **Distant**: Move (default) keeps props far from every player moving, Pause
  holds them until someone comes near.

### Video screens (experimental)

A box in the atmo can show a video, with sound, for players running **Atmo Play**.

1. **Convert** (on your PC, needs ffmpeg: `winget install Gyan.FFmpeg`): drag a video file onto
   `data/script/mge/tools/video_convert.cmd` and answer its questions. It lands in MGE's assets, in
   `mge/assets/videos/<name>/`.
   At the end it offers another one: drag the next video into its window.
2. **Add a screen:** on the Atmo list's **Atmo Play** tab, **Video** group, press **Add screen** and pick the
   video: a box in its shape appears facing you. Or give a selected box one with **Video**. It plays right away,
   here and in game: **On** (the default) / off, **Loop** repeats it, **Sound** picks the one video heard.
3. **Save** as usual: it writes no video, so saving stays quick and your versions small. The screens play
   from their folders on your PC. A mod that already holds video (one you exported) is saved without it:
   Save asks first.
4. **Share:** small videos (up to a few hundred MB): **World → Export → +Video** writes
   `modmaker/exp_<name>_video.tbm`, the mod with its videos packed in (a little each frame, progress in chat),
   the one file others need. Big ones: share the mod and the video folders apart; players put each folder in
   `data/script/atmoplay/videos/<name>/` (MGE lists those too). That has no size limit, the mod loads fast
   (the game reads a whole mod on every load: 1.5 GB froze it 2-3.5 s), and playing writes no frame files.
   Export asks first past 500 MB.

- The picture is on the box's front (its -y side). Keep it thin along y; width and height are x and z, best
  in the video's shape (4:3: 6.4 and 4.8; 16:9: 6.4 and 3.6).
- Screens can show different videos. Screens with the same one play in step and cost little more than one;
  each **different** video costs its own frame time, so keep those to a few.
- Videos play when the mod loads; players can turn all of them off in Atmo Play's window. Only one is heard:
  the game's music player plays one track, at the game's music volume (**Settings → Music**).
- Size and speed: the default is 360 pixels high, 24 fps, gray. 360-480 high stays sharp and light; 720 loads
  slowly (it plays full size only with one video on a fast PC). Each video also gets half and quarter height
  copies while they're 120+ high (~45% more): screens small on screen load those, and when loading takes too
  long every video goes a size down. Phone videos come out upright. Colors (one question): 1 gray (default),
  2 / 3 / 4 = 64 / 128 / 256 colors a texture (256: a third of full color's size, loading 2.4x faster; 64 ~20%
  faster still), 5 full color. Fewer frames per second (asked, or `-Fps`) shrink it and lighten playback.
- A video mod holds up to 1.9 GB of video (1.5 GB tested). The converter tells the size before it starts;
  Export says what it leaves out.
- In MGE the videos play on the Atmo list and with the window hidden (F1); the other lists show screens as
  ghosts.

## Keyboard shortcuts

| Keys | Action |
|---|---|
| F1 | Hide / show the window |
| Alt + Q / W / E | Move / Rotate / Scale tool (press again to turn it off) |
| Shift while dragging Move | Stop against other objects |
| Shift + Z / Shift + Y | Undo / redo (50 steps; the selection stays). Kept until another mod loads: new fights and rules applied in the game's menu (an undo step themselves) keep the history and the edits |
| Ctrl + Shift + Z / Y | Selection back / forward (Objects except its Joints tab, Atmo, and the Players list's part tabs, 50 steps): brings back a selection a misclick replaced |
| Ctrl + S | Save |
| Ctrl + A | Select / deselect all (objects, atmo objects, players, env joints on the Joints tab, or on the part tabs the shown player's parts or joints) |
| Ctrl + N / Ctrl + D | New / duplicate (an object, atmo object, player, or on the Joints tab a joint) |
| Delete | Delete the selection on the shown list (asks first) |
| Shift + drag | Box select: adds what the box shows (the front ones) |
| Ctrl + Shift + drag | Box select through: adds everything the box touches, hidden ones too (fast on big atmos) |
| Mouse wheel over a number field | +0.5 up, -0.5 down (Shift: 0.05; Rot fields: 15 degrees, Shift: 1; Color: 5, Shift: 1; whole-number fields like Frames or Amount: 1), from the typed number or the current value, applied right away. Steps in Settings > Snapping, shared with the gizmo's Ctrl snap. One undo step until the mouse leaves the field. On the Generate tab it only changes the field |
| Esc | Close the open popup, prompt or overlay |

Ctrl + Z / Y are taken by the game, so undo and redo use Shift.

## Limits

These come from the game:

- 256 objects in a mod. Only ids 1-48 can move, ids above 48 are static.
- 24 joints, and a joint can only link objects with ids 1-48. Linking a higher one reindexes it down.
- Objects never get a zero-sized side, since that breaks the physics.

## Development

- The code is Lua 5.1 (the game's version). Each module registers itself on the global `MGE` table,
  see `mge/main.lua`.
- Tests: `lua5.1 mge/tests/run.lua` checks what runs without the game (file parsing, math, map converter,
  atmo, Atmo Play and more). Everything else is checked in game.
- Release zips: `powershell -ExecutionPolicy Bypass -File mge/tools/package.ps1` runs the tests and
  writes `data/script/mge.zip` and `atmoplay.zip`.
- The map importer's design notes and status are in `docs/map-import-plan.md`.

## License

MIT, see [LICENSE](LICENSE).
