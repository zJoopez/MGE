# Extra limbs (plan)

Toribash 5.78 alpha 2 (Steam "alpha" branch) lets mods add extra bodies and joints and re-wire classic
joints. Beta (9017675) breaks on every such mod: save throws, saved mods get rejected, info doesn't load.

## Format

Sources: the game's mod writer and validator strings in toribash.exe, Run-The-Route v3 / v4 (`data/mod/`,
`data/mod/modmaker/`) and accepted uploads in `data/mod/new/`. The forum post only lists the Lua API.

The game's writer, inside each `player N` section:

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

Accepted uploads vary:

| Mod | Layout |
|---|---|
| magg-multiaxisv4, modern_blc_alpha | the game's writer (2 fighters) |
| jointupdate_test3_mp2 | `env_obj 0` before every part, classic ones too; closing marker unindented after the last section; `#` lines inside parts; `momentumdecay 15` |
| xl_tail | no version, no sections: unindented `env_obj 0`, then unindented shared limbs |
| fleshandsteel-4ex-v2 | shared parts, extra bodies between classic ones, no markers |
| ladderfight2 | no limbs (control) |

Rules that follow: a marker can be indented or not, in or after a section, or missing. A part after a
marker can be classic: "extra" goes by name (not a classic name). A classic joint can have two blocks.

- Limits: 16 extra bodies, 16 extra joints per fighter. Names: letters, digits, `_`, `-`, up to 31 chars.
- Lua (5.78): extra bodies are indices 21+, extra joints 20+. `get_num_bodies(p)`, `get_num_joints(p)`,
  `get_joint_bodies(p, j)`; `get_body_info` / `get_joint_info` name = name in the mod. `BODYPARTS` /
  `JOINTS` stay classic. Older clients don't have the functions.
- Mod Maker (Alt + M), Limbs tab: All fighters / You / Uke; Add Body, Add Joint, Connect (Pick in 3D),
  Remove, Rename; counts x/16; light-body warnings. Creating limbs is covered there.

## Causes (checked offline with lua5.1 on the real files)

- `FileHandler.parseLines` makes every `env_obj <n>` an object: v4 gets 8 phantom `env_obj 0` objects,
  jointupdate 135. `ModData.isStatic` then calls `get_obj_flag(-1)`: "index out of range". Save writes the
  phantoms as top-level objects.
- `sectionLast` ends a player section at the first marker: extra limbs fall out of it.
- `BodyParts.parseSection` would read the closing marker's `friction` / `hardness` as the last limb's.
- Classic-only loops (`pairs(BODYPARTS)` / `JOINTS`): players.lua (bounds, Pos / Rot / Scale), part_list,
  highlight, camera, part_target. A moved or scaled fighter would leave its extra limbs behind.
- v3 is hand-made (no markers, `version 12`): why it was rejected is unconfirmed (fleshandsteel passed
  without markers). Its stderr.txt line would tell; not needed for the fix.

## Steps

### 1. Hotfix (beta patch): MGE keeps extra-limb mods intact

**Done offline (2026-11-27), in-game check pending.** Suite passes; the 8 real files (`new/`, v3, v4) parse
with no id-0 objects and write back with no marker or `connect` line changed (only the usual blank lines
between objects; BodyParts drops blank lines inside sections, as before). New parts go before the first
marker (`BodyParts.addPart`), so 5.76 never reads them as the ground's.

- One helper, `FileHandler.isLimbMarker(line)`: `env_obj 0` / `env_obj_joint 0`, any indent.
- `parseLines`: a marker is never an object; it and the non-header lines after it (the ground's values)
  stay raw lines in place (ignores / trailer).
- `sectionLast` / `scanSharedParts`: a marker and its lines don't end a section.
- `BodyParts.parseSection`: a marker ends the current part; it and its lines go to the section as loose
  lines, written back in place.
- `ModData.isStatic`: `get_obj_flag` only for id >= 1, through pcall (unknown: static, as today). The other
  16 `get_obj_*(id - 1)` callers only see real ids once phantoms are gone.

Tests (`tests/test_file_handler.lua`, `test_body_parts.lua`): one small inline fixture per layout above.
Parse + write gives the same text; no id-0 objects; player 0 section holds its limbs and markers;
`setPlayerLines`, `renumberPlayers`, `splitSharedPlayers` keep markers; a limb without friction doesn't read
the ground's. Offline check on the six real files (scratchpad harness, not committed): round-trip
unchanged.

In game: load v4 and jointupdate, Save, `/lm` the saved file, upload it.

### 2. Whole fighters carry their extra limbs

**Done offline (2026-11-27), in-game check pending.**

- `Players.parts(player, kind)` / `Players.partId`: classic parts, then indices up to `get_num_bodies` /
  `get_num_joints` with names from `get_body_info` / `get_joint_info` (`mod_name`); classic only without
  the functions. Cached; `MGE.updateSource` (every reload) forgets it.
- Use it: player highlight, Pos / Rot drag preview (`snapshot`), bounds, camera radius, world click / box
  select of players, Scale (extra blocks scaled; no block made for an extra limb without one), Player tab's
  density / strength / friction / bounce rows (the section's extra blocks).
- A re-wired classic joint's first block gets the edits (its second keeps only `connect`).
- Pos / Rot need nothing: engageplayerpos / rot move the whole fighter on reload.
- Stay classic: `measureFrame` (rigid fit), `Players.center` (the spawn reference), Atmo Play's player
  centers / dynamics points.

In game: v4 or jointupdate. Player tab: click / box-select a fighter by an extra limb, highlight covers
them, drag Pos / Rot (limbs follow live), Scale 2 then reload (limbs stay attached), density row.

### 3. Select and edit extra parts

**Done offline (2026-11-27), in-game check pending.**

Probe (`tools/body_probe.lua` with `mge_tests/limb_frame.tbm` / `limb_rot.tbm`: body_frame.tbm plus tail1 >
tail2 > knob on the groin and a claw on r_hand, both fighters; body_probe.log 21:13), every miss 0.0000:
- Extra bodies and joints sit at their file pos in the player frame, like classic parts.
- `rot`: "xyz -" like classic. An extra body turns about the joint it hangs from (the one whose `connect`
  names it as child): tail1 about tail_base, tail2 about tail_mid (not knob_j below it), claw about claw_j.
- Every joint stays at its pos line when its body turns (no knee-like carrying); a turned parent doesn't
  move its child (tail2 placed by its own rot only).
- `get_joint_bodies` gives (parent, child) as documented.

Done:
- Selection: world click / box (`pickPart`, `pickPartsBox`), Ctrl + A, highlight, camera follow, sorting.
  The Players list: the player switch is a full-width top row (like other lists' pager), the classic map
  below it; beside the map, small numbered squares (`ObjSelector.grid`, about a list row each, file order)
  are the shown fighter's extra bodies (Joints tab: extra joints): click selects, Shift adds, lit when
  selected, hover shows the name and what it hangs from / connects; a small counts line at the bottom. No
  selection text on the part tabs (the map and squares show it). Clicks don't rebuild the list
  (`PartList.select` keepList), so the grid keeps its scroll.
  Tried before: a 1-column side list (one row left in the ~6-row list) and extras drawn on the map at
  their parent's place (misleading on car-like mods, where even classic parts don't look like the tori).
- `BodyParts.pivot` (classic PIVOTS, else the connect child rule) in `placed` / `setPlaced` / `transform` /
  `reset`. `linkOf` / `jointsBetween` read the section's connect lines first (extra and re-wired joints).
- Twins (Mirror): a non-classic twin only when its block exists; no new unconnected limbs.
- Reset skips extra limbs (no default; their blocks are the limb) and keeps a re-wired joint's connect line.
- Gizmo (part_target) and rows work on extra parts by name.

In game: v4 or limb_rot. Parts tab: select tail1, move / turn with the gizmo and the rows, reload: the limb
stays attached where it was dropped; Mirror on an `r_` extra without an `l_` one; Reset on a re-wired
classic joint (v4 chest) keeps spine_link attached.

- Part tabs: extra parts selectable (world click / box: `pickPart`, `pickPartsBox`; the map stays classic,
  maybe a list of extra parts beside it), highlighted, camera follow, Ctrl + A.
- Gizmo / rows / Reset on them: unknown game rules first (probe): the point an extra body turns about with
  `rot`, whether a joint follows its body. `jointsBetween` / `linkOf` with `get_joint_bodies` for extra
  joints. Reset of an extra part: no classic default (remove its lines? disable).
- Twins: `r_` / `l_` extra names mirror like classic ones when both exist.

### 4. Create, connect, rename, remove limbs

**The Mod Maker's way** (`data/mod/modmaker/limbs.tbm`, its Limbs tab, toribash.exe strings):
- Add Body hangs a new body on any part (extras too) with a new joint `connect <parent> <new>`; Add Joint /
  Connect joins two existing parts; classic joints can be re-wired. 16 extra bodies, 16 extra joints.
- New body: box, sides 0.12 0.12 0.12, density 1.5, color 1 1 1, material flesh, flag 0, hardness 1,
  friction 0.3, bounce 0.1, point_hit 20. New joint: radius 0.14, range 1 -1, strength 2, velocity 20,
  material flesh, flag 0, dm_threshold -1, frac_threshold -1, hardness 1, point_hit 40, point_dm 5000,
  friction 0.3, bounce 0.1; axis across the limb (on l_hand: -0.058 -0.998 0).
- Placement: one step outward from the parent (a chain keeps its direction), the joint halfway.
- Names `extra_bodyN` / `extra_jointN`. Rules: letters, digits, `_`, `-`, up to 31 chars, not a classic
  name, unique per fighter; a joint connects two different bodies, not a pair already connected; removing
  a part that alone holds a limb is refused ("would cut X off Y").

**MGE's design** (user's picks, 2026-11-27):
- Part tabs' action bar: `[All] [Mirror] [Reset]` + `[+Limb] [Connect] [Delete]`. They act on the selected
  parts' fighters, like other part edits (no All fighters toggle), one undo step and a reload each.
- **+Limb** (each selected body): a body + joint with the Mod Maker's values (all lines written: extras'
  defaults in the game are unknown). Placed outward from the parent: direction from the parent's pivot
  joint (else the groin) through the parent, joint on the parent's surface, body just beyond. The new
  bodies get selected. Refused per fighter at 16 / 16 with a chat note.
- **Names** follow the parent's side: `l_limbN` / `r_limbN` / `limbN`, joint `<body>_j`, N the lowest free
  on both sides, so Mirror pairs them like classic twins (+Limb on l_hand with Mirror adds r_limbN on
  r_hand).
- **Connect** (two selected bodies per fighter): a joint between them; parent the one that hangs from the
  fighter (else the lower index); Swap on the Link row flips it. Refused for a pair already connected.
- **Delete** (Del on part tabs): selected extra bodies / joints. A body takes every joint touching it, then
  every extra limb no longer connected to the groin goes too (a joint that alone holds a limb takes it);
  what wasn't selected is listed in a confirmation first. Refused: classic parts (Reset), a body a re-wired
  classic joint holds, anything that would cut a classic body off.
- **Rows**: Advanced tab `Name` (one extra part selected; renames its connect mentions too). Joints tab
  `Link`, the objects' Link tab flow (ui/editor_link.lua: a draft of two picks, nothing changes until
  Create / Update): `parent > child` of the selected joint, `Swap`, `Pick parent` / `Pick child` (next map
  or world click on a body), Update; a classic joint re-wired gets its connect block before the markers.
- Summary: `Extra 3/16 bodies, 3/16 joints` for the shown fighter.
- Markers: the first extra limb in a section adds the comment, `env_obj 0`, and at the end the closing
  `env_obj 0` + `friction 10000` / `hardness 0` (what every Mod Maker file has).

**A done, tested in game (2026-11-28: +Limb, Connect, Delete, Rename in the base case)**: `BodyParts.addLimb`, `limbNames`, `connect`,
`removePlan` / `removeParts`, `rename`, `checkName`, markers added / dropped (tests/test_limbs.lua);
`PartList.addLimbs`, `connectSelected`, `deleteSelected`, `renamePrompt`; action bar buttons, Ctrl + N / Del
on the part tabs (main.lua `listAction`), Name rows (Advanced: bodies, Joints: joints), counts in the summary.
B (Link row) not started.

Checks left for after the bigger changes (combinations, not base cases): Mirror at 15/16; Mirror on an extra
parent without a twin; several fighters at once and shared-parts mods; +Limb on jointupdate / xl_tail
layouts; Connect making a loop, then deleting one joint; Delete / Rename on v4 with undo, save, `/lm`;
Scale / Pos / gizmo on new limbs; MGE limbs through the Mod Maker's Import / Export and back.

In game: +Limb on a classic and an extra body (and with Mirror), Connect, Swap, Pick, Rename, Delete with
cascade; save, `/lm`, the Mod Maker's Import reads it (counts match).

### Body parts as objects (the model, 2026-11-27)

A fighter is objects (bodies) linked by joints, like env objects and env_obj_joints: the classic 21 / 20
always exist, plus up to 16 / 16 extras. Same keys: shape, pos, rot, sides, color, flag, material,
friction, bounce, hardness; joints pos, axis, range, strength, velocity. Differences MGE keeps:
- Weight `density` (objects: `mass`). Scoring: bodies `point_hit`, joints `point_dm`, `dm_threshold`,
  `frac_threshold`. Joints link by name (`connect parent child`), have a `radius` sphere, and are motors
  the player drives (forward / back / hold / relax), can dismember / fracture.
- Frame: a fighter's own (one section turned, mirrored, copied per fighter; MGE fits it after a reload);
  objects are world.
- Turning: objects about their center; classic bodies about their measured joint (PIVOTS); extras about
  the joint they hang from.
- Head stays a sphere (another shape crashed the game); hands grip (classic hands flag 1). Whether an extra
  body grips through its flag: not probed.

So: share UI and workflows with objects; keep the data layer and gizmo math separate (frame, pivots,
reload, 4 fighters).

### Later (by size; pick when wanted)

| | What | Size | Needs |
|---|---|---|---|
| A | Step 4 core: +Limb, Connect, Delete, Name row, counts | medium | nothing new |
| B | Link row (Swap, Pick parent / child, re-wire classic joints) | small-medium | A |
| C | Part rows like the object panels (same row builders; Density for Mass; a Scoring group) | medium | nothing new; mostly refactor |
| D | Attach selected objects as a limb on a body part (objects > extra bodies, their env joints > fighter joints, one joint to the part), Detach (limb > objects); limb assets through the asset list | large | A; frame conversion (`BodyParts.toFile`), axis to the fighter frame, mass > density, 16 / 16 check |
| E | Grip on extra bodies (an extra hand) | probe first | a probe mod with flag 1 on an extra body |

### Not planned

- Repairing beta-saved files: top-level markers are valid, so not detectable safely; only if a reported
  file needs it.
- `momentumdecay`: nothing needed. MGE's Rules opens the game's gamerules menu (it has the rule) and Save
  writes every rule the game reports.
