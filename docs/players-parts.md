# Players' parts (body parts and extra limbs)

Editing the players' bodies and joints like objects, and the 5.78+ extra limbs. Measured game facts, the format
and the current design. History: git log of this file and of the former `body-parts-plan.md` /
`extra-limbs-plan.md`.

Code: `utils/body_parts.lua` (sections, frame, pivots, limbs), `utils/players.lua` (whole players, `Players.parts`,
`editKeepingPlace`), `utils/part_target.lua` (gizmo), `ui/part_list.lua` (map, extras list, tabs), `ui/editor_parts.lua`
(rows), `utils/file_handler.lua` (markers). Tests: `test_body_parts.lua`, `test_limbs.lua`, `test_file_handler.lua`.

## Format

- A `player N` section has `body <name>` and `joint <name>` blocks. Blocks outside a section apply to every player
  (`FileHandler.getSharedPlayerLines`, e.g. fatkido.tbm). Unindented blocks after `player N` are shared too, the
  last one wins (`tools/ladies_probe.lua`: ladies.tbm's p0 head z 2.65 and p1's 2.6 both load at 2.59). Missing
  lines: the game's defaults (`data/mod/modmaker.tbm`, player 0).
- Body keys seen in `data/mod`: pos, density, sides, point_hit, flag, rot, shape, force, hardness, alt_sides,
  dm_threshold, friction, bounce, material, trig_*. Joint keys: pos, radius, strength, velocity, axis, range.
- Positions are in a player frame (a4_drift_track_one.tbm gives both players the same head pos).

### Extra limbs (5.78+)

Sources: toribash.exe writer / validator strings (`LC_ALL=C grep -aoE "[[:print:]]{4,200}"`), Run-The-Route v3 / v4,
uploads in `data/mod/new/`. The forum post lists only the Lua API. Game's writer, inside each `player N`:

```
   body head ...            classic parts
   joint neck               re-wire: a second block for a classic joint
      connect neck_base head
   # extra limbs (Toribash 5.78+); env_obj 0 makes older versions skip them
   env_obj 0                opening marker: 5.76 and older read what follows as the ground's object
   body spine_link          extra body: shape sides pos rot density color material flag hardness friction
      ...                   bounce point_hit
   joint spine_hunch        extra joint: connect <parent> <child> + the joint keys, material flag
      connect spine_link chest   dm_threshold frac_threshold hardness point_hit point_dm friction bounce
   env_obj 0                closing marker + the ground's own values, so old versions don't keep the
   friction 10000.000000    last limb's values on the ground
   hardness 0.000000
```

| Accepted upload | Layout |
|---|---|
| magg-multiaxisv4, modern_blc_alpha | the game's writer (2 fighters) |
| jointupdate_test3_mp2 | `env_obj 0` before every part, classic too; closing marker unindented after the last section; `#` lines inside parts; `momentumdecay 15` |
| xl_tail | no version, no sections: unindented `env_obj 0`, then unindented shared limbs |
| fleshandsteel-4ex-v2 | shared parts, extra bodies between classic ones, no markers |
| ladderfight2 | no limbs (control) |

- Markers: indented or not, in or after a section, or missing. A part after a marker can be classic: "extra" = not
  a classic name. A classic joint can have two blocks. Connect order doesn't matter.
- Limits: 16 extra bodies, 16 extra joints per fighter. Names: letters, digits, `_`, `-`, max 31 chars, not
  classic, unique per fighter. A joint joins two different bodies, not an already-connected pair.
- Lua (5.78): extra bodies are indices 21+, joints 20+. `get_num_bodies(p)`, `get_num_joints(p)`,
  `get_joint_bodies(p, j)` (parent, child); `get_body_info` / `get_joint_info` name = mod name. `BODYPARTS` /
  `JOINTS` stay classic. Older clients lack the functions.
- Mod Maker (Alt + M), Limbs tab (`data/mod/modmaker/limbs.tbm`): All fighters / You / Uke; Add Body (plus joint
  `connect <parent> <new>`), Add Joint, Connect (Pick in 3D), Remove, Rename; counts x/16. Names `extra_bodyN` /
  `extra_jointN`. Places one step outward from the parent, joint halfway. Refuses removing a part that alone holds a
  limb and cutting a classic body off.

### Defaults

- Mod Maker's new limb. Body: box, sides 0.12 0.12 0.12, density 1.5, color 1 1 1, material flesh, flag 0,
  hardness 1, friction 0.3, bounce 0.1, point_hit 20. Joint: radius 0.14, range 1 -1, strength 2, velocity 20,
  material flesh, flag 0, dm / frac_threshold -1, hardness 1, point_hit 40, point_dm 5000, friction 0.3, bounce
  0.1; axis across the limb (l_hand: -0.058 -0.998 0).
- An extra limb's missing lines (`tools/limb_default_probe.lua`, 2026-12-06): body density 0.25 (as classic), joint
  strength 2. Friction / bounce showed no effect (falling tail); assumed the classic 0.3 / 0.1
  (`BodyParts.EXTRA_DEFAULTS`).
- Classic (game's writer, `mge_tests/body_frame.tbm`). Body point_hit: head 100, groin 90, breast 70, chest /
  stomach 50, pecs / butts 15, hands / feet 0, others 20. Joint: point_hit 40 (elbows, knees 0, ankles 10), point_dm
  5000 (neck 15000, wrists 2000), dm / frac_threshold -1, friction 0.3, bounce 0.1, hardness 1. Hands' `alt_sides`
  0.3 0.1 0.15.

## Game facts (measured)

Probe: `tools/body_probe.lua` (`/ls mgeDev/tools/body_probe.lua`, then `/lm mge_tests/body_<name>.tbm` or
`limb_<name>.tbm`). It logs file lines next to live ones to `data/script/body_probe.log`, with a rigid fit and
pivot lines; `/bprobe` dumps again, `/bprobe quit` stops.

- **Frame:** rigid, no mirror (every part and joint miss 0). Player 0 unturned, player 1 turned 180° about z
  (classic) or by its engageplayerrot. Classic offsets p0 (0, -0.45, -0.06), p1 (2, 0.25, -0.06). MGE fits R, t per
  player after each reload (`fitFrame` / `measureFrame`, attached bodies only) instead of deriving them.
- **Head pivot:** a turned player turns about its own head's pos line (live = R x + (I - R) head + t), so a head
  edit on a turned player moves its whole body. Not on every axis in every mod (a working mod's p1 ignored head y),
  so head edits on turned players are measured and corrected: `Players.editKeepingPlace` (edit, reload, groin
  measured, engageplayerpos shifted back, bodies moved live; one undo step, two reloads).
- **Rot line:** "xyz -" like env_obj (rotX(-x) rotY(-y) rotZ(-z)), in the player frame. Each body turns about one
  joint (`BodyParts.PIVOTS`): head neck, breast chest, chest lumbar, stomach abs, pecs their pecs joint, biceps
  shoulder, triceps elbow, hand wrist, butt glute, thigh hip, leg **ankle**; groin and feet their own center.
  Knees (no body's pivot) move as turned about the thigh's placed center by the **thigh's** rot.
- **Joints don't follow bodies:** at frame 0 every joint sits at its file pos.
- **Joint axes are the file's**, whatever rot the two bodies have (all 20 and extras, knees too; within 5 degrees, the
  control's own error; `tools/partaxis_probe.lua`, 2026-12-14). So turning parts must turn the axis lines. The groin's
  live rot read 0 there with a rot line of 30 40 50: to check.
- **Shapes:** sphere x = radius; cylinder (shape 2, a capsule) x = radius, y = length, z ignored; box x y z.
  `capsule` reads as cylinder. **A head that isn't a sphere crashes the game.**
- **Extras:** sit at their file pos in the player frame, rot the same. An extra body turns about the joint whose
  `connect` names it as child. A turned parent doesn't move its child.
- **Loose parts:** a classic body with no joint to the fighter floats free and loads (extras on it stay). An extra
  body joined to no classic body is dropped. Not cuts: `connect r_triceps r_triceps`, one-body `connect`;
  `dm_threshold 1` holds at load, breaks on the first moves.
- **Extra bodies sink through the dojo floor**, attached ones too (a copied foot, `limb_copy_foot.tbm`, 2026-12-14):
  game bug, a known limit. Env objects hold them. Their `color` line shows (r g b, 1 is 255); classic parts have none.
- **Loose-body hitboxes** (5.78 alpha, `limb_cut_*.tbm`): only hands, feet, head parts work; others hit the other
  player and env objects, not the ground or own fighter; flag 32 / point_hit 0 don't help. Likely partly an alpha
  bug: retest after updates (`limb_cut_ground.tbm`, `limb_cut_flags.tbm`).
- **Loose vehicle from parts** (`mge_tests/limb_scooter.tbm`, works in game, 2026-12-14): a cut-off classic foot as the
  deck, wheels / stem / bar as extras on it, an extra foot on the re-wired ankle. Joint states drive the wheels and steering.
- `set_joint_pos` (`tools/jointpos_probe.lua`): moves only the joint's ball; the hinge doesn't move in the fight. A
  live preview at most, never an edit.
- Live API: `get_body_info` (pos, rot, sides, shape), `set_body_pos / sides / rotation_m`. No live read of density,
  friction, flags. Classic hands grip (flag 1); classic bodies have no color option in game.

## Model

Fighter = bodies linked by joints, like env objects / env_obj_joints, but: `density` not `mass`, scoring keys,
joints link by name with a `radius` and are motors; fighter frame (turned / mirrored / copied, fitted after reload),
not world; classic bodies turn about PIVOTS, extras about their parent joint. UI shared with objects; data layer
and gizmo math separate.

## Design

- **Players list** tabs **Player** (whole players), **Parts**, **Joints**; the tab decides what clicks, keys, box
  select and the gizmo act on (`Main.partsShown`). Part tabs' icon bar: Select all, Mirror, Reset, +Limb, Connect
  (not on Joints), Delete; Ctrl + N / Del.
- **Tori map:** full-width player switch on top, a 2D back view of the classic tori (its left on screen left)
  below, always classic proportions (custom layouts overlap too much to click). Own drawing (`draw_quad` /
  `draw_disk`), not RPH's atlas. Joints drawn on top. Beside it one row per extra body (Joints tab: joint): name
  selects, parent faint right, pencil renames; counts line `Extra 3/16 bodies, 3/16 joints`.
- **Selection:** `{ player, part }` keys; map, world (`WorldSelect.pickPart`, nearer of body and joint), Shift adds,
  Ctrl + A all of the shown player. Shift + drag: parts the box's rays reach first (`pickPartsBox`); Ctrl + Shift:
  every part the box touches. Selection history layer "parts".
- **Mirror** (on by default): an edit also changes the l_ / r_ twin, x mirrored in the player frame; extras only if
  the twin's block exists. A twin joint gets the same lines, only pos mirrored (classic twins share axis and range).
  Thrust: the twin's x flipped, right for World only when facing the classic way. Link / Align: by the twins' own
  bodies. No all-players toggle (players can have separate models). No twin when only one of the two is
  cut off the fighter (`BodyParts.mirrorTwin`; a scooter's deck made of `l_foot`); Link still pairs by name.
- **Writing:** edit the parsed section, `FileHandler.setPlayerLines`, one `History.commit`, reload. Pos lines go
  through `BodyParts.placed` / `setPlaced` and `jointPlaced` / `setJointPlaced`, never raw: bodies turning about a
  moved joint and knees under a turned thigh keep their place. A mod with shared blocks: an edit writes the player's
  own section. Missing blocks are created; untouched lines stay as written. Head edits on turned players:
  `Players.editKeepingPlace`.
- **Joints** move (and turn, scale) with the parts only when both their bodies are selected.
- **Gizmo** (`part_target`): Move / Rotate preview with `set_body_*` (twins mirrored), Scale through the highlight;
  the release writes each player's frame (fitted at frame 0, else refused with a message). Joints alone: Move, and
  Scale (white cube) for the radius. In place as on objects: off, Rotate and Scale act about the selection's center
  along the first body's axes, with the joints between (Scale: their radius too). The Rot / Scale rows stay per part.
  Rotate and the Rot row turn the axis of the joints between the parts (as objects' joints).
  Shift snaps to the mod's objects and every other body (twins left out), Each or Group as in Settings.
- **Rows:** collapsible groups, one open, dark header bars. Parts: Transform (Pos, Rot, Scale, Grip size = hands'
  `alt_sides`, scaled by both Scales, Shape: box / sphere / cylinder, not for the head, Color: extras
  only), Physics (Density, Friction, Bounce, Hardness, Flags: Shield 2, Weapon 4, Grip / DQ = bits 16 / 32 shown inverted, bits 1 and 8 kept, not offered), Thrust
  (Frames, Direction, Axes Off / World / Body = `thrust f x y z space`), Scoring (`point_hit`, `trig_score`,
  `trig_score_once`). Joints: Place (Pos, Radius, Link, Align), Motor (Axis, Range, Strength, Velocity), Physics
  (Friction, Bounce, Hardness, `dm_threshold`, `frac_threshold`), Scoring (`point_hit`, `point_dm`, trig).
  Placeholder = default, shared value or "mixed" (`Rows.sharedHints`); extras without a line: "-".
- **Extras in the file:** markers (`FileHandler.isLimbMarker`, `env_obj 0` / `env_obj_joint 0`, any indent) and
  the ground's lines after them stay raw lines, never objects, and don't end a section. `BodyParts.addPart` inserts
  before the first marker. Markers are added with the first limb and dropped with the last.
  `ModData.isStatic` reads `get_obj_flag` only for id >= 1.
- **Extras elsewhere:** `Players.parts(player, kind)` (classic, then up to `get_num_*` by name; cached, cleared by
  `MGE.updateSource`) feeds highlight, Pos / Rot preview, bounds, camera, world / box select, Scale, Player tab rows.
  A re-wired classic joint: edits go to the first block, the second keeps only `connect`. `Players.center` and
  Atmo Play's centers stay classic.
- **+Limb** (`BodyParts.addLimb`): per selected body, Mod Maker defaults, all lines written; direction from the
  parent's pivot (else groin) through the parent, joint on its surface. Names `l_limbN` / `r_limbN` / `limbN` by
  side, joint `<body>_j`, N lowest free on both sides so Mirror pairs them. 16 / 16: refused.
- **Connect:** two bodies per fighter, parent nearer the groin. Refused for connected pairs.
- **Cut off** (`cutPlan`, `cutOff`, `putBack`; hands and feet only, the parts that keep their hitbox loose): the part
  stays where it is with what hangs on it, a copy (`l_foot2`, an extra body, no grip bit) takes its joint. Lit on a
  cut-off part: puts it back at the copy's place and drops the copy (Link and Delete each refuse that alone). Ignores
  Mirror.
- **Import as parts** (`utils/part_import.lua`, `ui/part_import_overlay.lua`; Parts bar > Import, an `assets/obj` file):
  Connect to a part (locked joint on its surface, the main object outward) or Cut off with a hand / foot (it becomes
  the main object, beside the fighter on its ground). Player frame = the asset's directions. Mass > density (at least
  a butt's 0.00025), hardness 0 > 1, point_hit 0. Asset joints without pos, axis or range: locked (`0 0`, strength 5);
  a locked joint closing a locked loop is dropped; objects the main one doesn't reach get a locked joint to it.
  Turning joints slide along their axis out of the objects (same hinge, clickable ball) and take the overlay's
  strength / velocity when they have none. Refused: statics, more than 16 / 16.
- **Delete** (`removePlan`): a body takes its joints, then extras cut from the groin; unselected victims confirmed
  first. Refused: classic parts (Reset instead), bodies a re-wired classic joint holds, cutting a classic body off.
- **Rename:** list pencil, `BodyParts.checkName`; updates connect lines.
- **Link** (Joints > Place, one joint): click a side, pick a body on map, list or world. Update refused for a pair
  another joint has or an extra left joined to no classic body; cutting a classic body off is allowed (user). A
  classic joint on other bodies gets a connect block before the markers; back on its pair drops it; an untouched re-wired draft shows `Classic`.
- **Align** (shared with object joints, `Rows.alignRow`): Start / In / Mid / Out / End along each joint's link.
  Start / End: the centers; In / Out: the surfaces facing each other, kept between the centers (one inside the
  other); Mid: halfway between the surfaces, or the shared center. Object joints: In / Out / Mid need both
  objects in the world (surfaces are read from the game); Create uses Mid, else halfway between the centers.

## Dropped

- A Cut button for any joint (re-wired onto a stub body): most loose bodies lose their hitbox. Cut off takes hands and
  feet only.
- Extras drawn on the map at the parent's place (misleading on car-like mods); numbered squares; a name row;
  selection text on part tabs.
- A file-shift formula for head edits on turned players (failed in game): measured instead.

## Open, later, not planned

- Classic re-wire (r_shoulder to head) looked broken, then seemed to work: to confirm.
- Body flag bits beyond the measured classic ones (hands 1, 24 = 8 + 16 in mods) not measured; extra-body grip via
  flag not probed (grip states are hands-only, user's view).
- Old menu's Damage To Score: likely gamerule pointthreshold, unconfirmed.
- Later: parts back to objects; limb assets.
- Not planned: repairing files saved by MGE beta 9017675 (top-level markers are valid, not safely detectable);
  `momentumdecay` (Rules opens the game's menu).
