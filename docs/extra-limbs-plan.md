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

Why beta broke: every marker parsed as an `env_obj` (phantom id-0 objects, `get_obj_flag(-1)` throws, Save
writes them top-level); the first marker ended the player section; classic-only part loops left extra limbs
behind on Pos / Rot / Scale. v3 (hand-made, no markers, `version 12`): rejection cause unconfirmed.

## Steps

No separate beta patch: steps 1–4 ship together in the next release; each step's in-game check comes first.

### 1. MGE keeps extra-limb mods intact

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
  below it; beside the map the shown fighter's extra bodies (Joints tab: extra joints), one a row (user,
  2026-11-29, instead of numbered squares): the name selects (Shift adds, lit), what it hangs from (joints: its two
  bodies) faint on the right, the pencil renames; a counts line at the bottom (4 rows show, more scroll). No selection text on the
  part tabs (the map and list show it). Clicks don't rebuild the list (`PartList.select` keepList), so it keeps
  its scroll. Tried before: extras drawn on the map at their parent's place (misleading on car-like mods).
- `BodyParts.pivot` (classic PIVOTS, else the connect child rule) in `placed` / `setPlaced` / `transform` /
  `reset`. `linkOf` / `jointsBetween` read the section's connect lines first (extra and re-wired joints).
- Twins (Mirror): a non-classic twin only when its block exists; no new unconnected limbs.
- Reset skips extra limbs (no default; their blocks are the limb) and keeps a re-wired joint's connect line.
- Gizmo (part_target) and rows work on extra parts by name.

In game: v4 or limb_rot. Parts tab: select tail1, move / turn with the gizmo and the rows, reload: the limb
stays attached where it was dropped; Mirror on an `r_` extra without an `l_` one; Reset on a re-wired
classic joint (v4 chest) keeps spine_link attached.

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
- Part tabs' action bar, icons with hover text (2026-11-29; mge/textures mirror, reset, addlimb, connect):
  Select all, Mirror (lit), Reset, +Limb, Connect (not on Joints), Delete. They act on the selected parts'
  fighters, like other part edits (no All fighters toggle), one undo step and a reload each.
- **+Limb** (each selected body): a body + joint with the Mod Maker's values (all lines written: extras'
  defaults in the game are unknown). Placed outward from the parent: direction from the parent's pivot
  joint (else the groin) through the parent, joint on the parent's surface, body just beyond. The new
  bodies get selected. Refused per fighter at 16 / 16 with a chat note.
- **Names** follow the parent's side: `l_limbN` / `r_limbN` / `limbN`, joint `<body>_j`, N the lowest free
  on both sides, so Mirror pairs them like classic twins (+Limb on l_hand with Mirror adds r_limbN on
  r_hand).
- **Connect** (two selected bodies per fighter): a joint between them; parent the one nearer the groin
  (else the first selected). Refused for a pair already connected.
- **Delete** (Del on part tabs): selected extra bodies / joints. A body takes every joint touching it, then
  every extra limb no longer connected to the groin goes too (a joint that alone holds a limb takes it);
  what wasn't selected is listed in a confirmation first. Refused: classic parts (Reset), a body a re-wired
  classic joint holds, anything that would cut a classic body off.
- **Rename**: the pencil on an extra's row in the list beside the map (renames its connect mentions too; the
  Name row was dropped 2026-11-29). Joints page: `Link` and `Align` (4B, C below).
- Summary: `Extra 3/16 bodies, 3/16 joints` for the shown fighter.
- Markers: the first extra limb in a section adds the comment, `env_obj 0`, and at the end the closing
  `env_obj 0` + `friction 10000` / `hardness 0` (what every Mod Maker file has).

**4A (+Limb, Connect, Delete, Name, counts): done, tested in game 2026-11-28 (base cases).**
`BodyParts.addLimb`, `limbNames`, `connect`, `removePlan` / `removeParts`, `rename`, `checkName`, markers
added / dropped (tests/test_limbs.lua); `PartList.addLimbs`, `connectSelected`, `deleteSelected`,
`renamePrompt`; action bar buttons, Ctrl + N / Del on the part tabs (main.lua `listAction`), rename,
counts in the summary.

**4B (Link, Align): done offline 2026-11-28, in-game check pending.** Joints page's Place group (C):
`Link [a] [b] [Update]`, `Align [Start] [Center] [End] [Edge]`. `BodyParts.setLink`, `isHomeLink`,
`alignPoint`, `alignJoints` (tests/test_limbs.lua); `PartList.linkDraftFor`, `linkKind`, `picking`, `mapKind`,
`offerLink`, `updateLink`, `alignSelected`; `WorldSelect.pickPart(x, y, bodiesOnly)`.
- In game (user, 2026-11-28): a connect line's order doesn't matter (no Swap). Classic re-wire (r_shoulder to
  head) first looked broken, then seemed to work: allowed again, to confirm in game.
- Link: one joint selected; the draft is the file's link (the reload after Update comes later). Clicking a
  side picks (map and grid show bodies, the draft's lit; world clicks pick bodies, box select off); the other
  side's body: the two trade places. Update refused for a pair another joint has or a body cut off. A classic
  joint on other bodies gets a connect block before the markers; its classic pair (either order) drops it. A
  re-wired one's untouched draft shows `Classic` (one click back). Mirror: the twin joint with twin bodies
  (Classic: its own pair), when they exist.
- Cut off (`BodyParts.linkCheck`): a classic body left with no joint to the fighter floats free in game
  (toribash.exe loader message; the Mod Maker itself refuses it): allowed, no confirmation (user, 2026-11-29). An
  extra limb on a loose body stays with it (in game 2026-11-29, limb_extra_loose.tbm P1): allowed. Refused:
  leaving an extra body joined (through any chain) to no classic body: the game drops it (in game 2026-11-29;
  P0's jointless claw too). Delete takes such bodies along.
  Delete still refuses cutting a classic body off. In game (2026-11-28): the floating body loads fine. No
  cleaner cut: `connect r_triceps r_triceps` and one-body `connect r_triceps` (mge_tests/limb_selflink.tbm,
  limb_oneend.tbm) leave r_hand on (MGE keeps refusing both).
- Loose classic bodies (2026-11-28/29, mge_tests/limb_cut_*.tbm): only hands, feet and head parts keep a
  proper hitbox. Others hit the other player and env objects, not the ground or their own fighter (each other
  included); flag 32 or point_hit 0 doesn't help. So `measureFrame` fits only bodies still on the fighter
  (`attachedBodies`).
- A cut made with Link (joint re-wired to two other bodies) keeps working hitboxes (user, 2026-11-29), so the
  hitbox trouble above was seen with stub cuts; which parts were tried with Link isn't recorded.
- Extra bodies show the same hitbox trouble (user, 2026-11-29), so part of it is likely an alpha bug. Retest
  after a game update (mge_tests/limb_cut_ground.tbm, limb_cut_flags.tbm).
- Cut button (re-wire each joint onto a new stub body): built, then dropped (user, 2026-11-29) for those
  hitboxes; may come back if the game fixes them (never committed: write it again). Not a cut either: `dm_threshold 1` (limb_dm_start.tbm: stays on at load, breaks on the first moves).
- Align (selected joints, each by its own link): Start / End the first / second body, Center halfway. Edge
  lit (default): their surfaces facing each other (box with its rot, sphere, pill along z), else their
  centers. Mirror: twins by their own bodies. Bodies turning about a moved joint keep their place.

**C (part rows like the object panels): done offline 2026-11-29, in-game check pending.** Players tabs: Player,
Parts, Joints. Each page is collapsible groups, one open at a time (user's pick over a dropdown or a second tab
row): `PartList.openGroup` / `toggleGroup`, `Rows.createHeaderRow`; every header plus the open group fits the 9
rows. A closed header's hover lists its rows. Headers are dark bars, text left
(not the selection's color, user 2026-11-29). Link picks only while Place is open.
- Parts: Transform (Pos, Rot, Scale, Grip size: hands' `alt_sides`, classic 0.3 0.1 0.15, scaled with the hand by both Scales; Shape), Physics
  (Density for Mass, Friction, Bounce, Hardness, Flags as the old menu: Shield 2, Weapon 4, Static 8, No Grip 16,
  No DQ 32, bit 1 kept; values seen in data/mod),
  Thrust (Frames, Direction, Axes Off / World / Body: `thrust f x y z space` as on objects; Mirror reverses the
  twin's x, right for World only on a fighter facing the classic way), Scoring (Multiplier `point_hit`, Trig score
  `trig_score`, Score once `trig_score_once`). No Color: bodies have no color option in game (user). Joints have
  no thrust.
- Joints: Place (Pos, Radius, Link, Align), Motor (Axis, Range, Strength, Velocity), Physics (Friction,
  Bounce, Hardness, Dismember `dm_threshold`, Fracture `frac_threshold`), Scoring (Multiplier, Dm score
  `point_dm`, Trig score, Score once).
- Scoring is named as the old menu's score tabs. Its Damage To Score has no per-part line (likely gamerule
  pointthreshold, unconfirmed: Rules has it).
- Placeholders: `Rows.sharedHints` (editor_rows.lua): the shared value, "mixed" where the selection differs
  (was the first part's value). One `numberRows` builder for the one-number rows.
- Classic defaults from the game's writer (mge_tests/body_frame.tbm): body point_hit head 100, groin 90, breast
  70, chest / stomach 50, pecs / butts 15, hands / feet 0, others 20; joint point_hit 40 (elbows, knees 0,
  ankles 10), point_dm 5000 (neck 15000, wrists 2000), dm / frac_threshold -1, friction 0.3, bounce 0.1,
  hardness 1. Extra parts without a line: "-".

In game (C): every group on a classic and an extra part, "mixed" with two different parts, headers open / close
(typed text, gizmo name lighting), Link picks, closing Place while picking, Ctrl + A / Delete on Joints.

Checks left for after the bigger changes (combinations, not base cases): Mirror at 15/16; Mirror on an extra
parent without a twin; several fighters at once and shared-parts mods; +Limb on jointupdate / xl_tail
layouts; Connect making a loop, then deleting one joint; Delete / Rename on v4 with undo, save, `/lm`;
Scale / Pos / gizmo on new limbs; MGE limbs through the Mod Maker's Import / Export and back.

In game (4B): pick from map, list and world, Update with Mirror; r_shoulder to head (fights, `/lm` of the
saved file); a floating classic body (r_wrist re-wired off r_hand: what r_hand does in a fight, stderr.txt,
upload accepted?); v4: Classic on neck (neck_base still attached by nb_j?); Align each option with Edge on / off on a classic and an extra joint, a turned body; undo;
save, `/lm`, the Mod Maker's Import reads it (counts match).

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
| D | Attach selected objects as a limb on a body part (objects > extra bodies, their env joints > fighter joints, one joint to the part), Detach (limb > objects); limb assets through the asset list | large | 4A; frame conversion (`BodyParts.toFile`), axis to the fighter frame, mass > density, 16 / 16 check |

### Not planned

- Repairing beta-saved files: top-level markers are valid, so not detectable safely; only if a reported
  file needs it.
- Grip on extra bodies: the game has grip states for the hands only (user's view, not probed).
- `momentumdecay`: nothing needed. MGE's Rules opens the game's gamerules menu (it has the rule) and Save
  writes every rule the game reports.
