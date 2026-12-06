# Extra limbs

Toribash 5.78 alpha 2 (Steam "alpha" branch): mods add extra bodies / joints and re-wire classic joints. MGE beta (9017675) breaks on such mods (save throws, saved mods rejected, info doesn't load). No beta patch: all below ships in the next release.

## Format

Sources: toribash.exe writer / validator strings, Run-The-Route v3 / v4 (`data/mod/`, `data/mod/modmaker/`), uploads in `data/mod/new/`. The forum post lists only the Lua API.

Game's writer, inside each `player N` section:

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

Accepted uploads:

| Mod | Layout |
|---|---|
| magg-multiaxisv4, modern_blc_alpha | the game's writer (2 fighters) |
| jointupdate_test3_mp2 | `env_obj 0` before every part, classic too; closing marker unindented after the last section; `#` lines inside parts; `momentumdecay 15` |
| xl_tail | no version, no sections: unindented `env_obj 0`, then unindented shared limbs |
| fleshandsteel-4ex-v2 | shared parts, extra bodies between classic ones, no markers |
| ladderfight2 | no limbs (control) |

- Markers: indented or not, in or after a section, or missing. A part after a marker can be classic: "extra" = not a classic name. A classic joint can have two blocks. Connect order doesn't matter (in game 2026-11-28).
- Limits: 16 extra bodies, 16 extra joints per fighter. Names: letters, digits, `_`, `-`, max 31 chars, not classic, unique per fighter. A joint joins two different bodies, not an already-connected pair.
- Lua (5.78): extra bodies are indices 21+, joints 20+. `get_num_bodies(p)`, `get_num_joints(p)`, `get_joint_bodies(p, j)` (parent, child); `get_body_info` / `get_joint_info` name = mod name. `BODYPARTS` / `JOINTS` stay classic. Older clients lack the functions.
- Mod Maker (Alt + M), Limbs tab (`data/mod/modmaker/limbs.tbm`): All fighters / You / Uke; Add Body (on any part, plus joint `connect <parent> <new>`), Add Joint, Connect (Pick in 3D), Remove, Rename; counts x/16; light-body warnings. Names `extra_bodyN` / `extra_jointN`. Places one step outward from the parent (chains keep direction), joint halfway. Refuses removing a part that alone holds a limb ("would cut X off Y") and cutting a classic body off.
- Mod Maker defaults. Body: box, sides 0.12 0.12 0.12, density 1.5, color 1 1 1, material flesh, flag 0, hardness 1, friction 0.3, bounce 0.1, point_hit 20. Joint: radius 0.14, range 1 -1, strength 2, velocity 20, material flesh, flag 0, dm / frac_threshold -1, hardness 1, point_hit 40, point_dm 5000, friction 0.3, bounce 0.1; axis across the limb (l_hand: -0.058 -0.998 0).
- Game's defaults for an extra limb's missing lines (`tools/limb_default_probe.lua`, 2026-12-06): body density 0.25 (as classic), joint strength 2. Body friction / bounce: no effect seen in that setup (a falling tail), still unknown: MGE shows none and leaves them out of the Player panel's averages (`BodyParts.EXTRA_DEFAULTS`).
- Classic defaults (game's writer, `mge_tests/body_frame.tbm`). Body point_hit: head 100, groin 90, breast 70, chest / stomach 50, pecs / butts 15, hands / feet 0, others 20. Joint: point_hit 40 (elbows, knees 0, ankles 10), point_dm 5000 (neck 15000, wrists 2000), dm / frac_threshold -1, friction 0.3, bounce 0.1, hardness 1. Hands' `alt_sides` 0.3 0.1 0.15.
- Why beta broke: markers parsed as `env_obj` (phantom id-0 objects, `get_obj_flag(-1)` throws, Save writes them top-level); the first marker ended the player section; classic-only loops left limbs behind on Pos / Rot / Scale. v3 (hand-made, no markers, `version 12`): rejection cause unconfirmed.

## Game facts (measured)

- Probe (`tools/body_probe.lua`, `mge_tests/limb_frame.tbm` / `limb_rot.tbm`: tail1 > tail2 > knob on the groin, claw on r_hand; all misses 0.0000): extras sit at their file pos in the player frame; `rot` "xyz -" like classic. An extra body turns about the joint whose `connect` names it as child (tail2 about tail_mid, not knob_j). Joints stay at their pos when their body turns; a turned parent doesn't move its child.
- Classic body with no joint to the fighter: floats free (toribash.exe loader message), loads fine (2026-11-28); an extra limb on it stays with it (2026-11-29, `limb_extra_loose.tbm` P1). Extra body joined (via any chain) to no classic body: dropped by the game (2026-11-29, also P0's jointless claw).
- Not cuts: `connect r_triceps r_triceps`, one-body `connect r_triceps` (`limb_selflink.tbm`, `limb_oneend.tbm`) leave r_hand on; `dm_threshold 1` (`limb_dm_start.tbm`) holds at load, breaks on the first moves.
- Loose-body hitboxes (2026-11-28/29, `limb_cut_*.tbm`, stub cuts): only hands, feet, head parts work; others hit the other player and env objects, not the ground or own fighter; flag 32 / point_hit 0 don't help. A Link cut keeps working hitboxes (user, 2026-11-29; parts not recorded). Extra bodies show the same, so likely partly an alpha bug: retest after updates (`limb_cut_ground.tbm`, `limb_cut_flags.tbm`).
- Head must stay a sphere (other shapes crashed). Classic hands grip (flag 1); extra-body grip via flag not probed. Bodies have no color option in game (user).

## Model

Fighter = bodies linked by joints, like env objects / env_obj_joints, but: `density` not `mass`, scoring keys, joints link by name with a `radius` and are motors; fighter frame (one section turned / mirrored / copied, fitted after reload) not world; classic bodies turn about PIVOTS, extras about their parent joint. Share UI with objects; keep data layer and gizmo math separate.

## Built

### 1. Round trip: done offline 2026-11-27, in game pending

- `FileHandler.isLimbMarker`: `env_obj 0` / `env_obj_joint 0`, any indent. `parseLines`: a marker and the non-header lines after it (ground's values) stay raw lines, never an object. `sectionLast` / `scanSharedParts`: markers don't end a section.
- `BodyParts.parseSection`: a marker ends the part; it and its lines stay loose section lines in place. `BodyParts.addPart` inserts before the first marker (5.76 safety).
- `ModData.isStatic`: `get_obj_flag` only for id >= 1, via pcall (unknown = static).
- Tests (`test_file_handler.lua`, `test_body_parts.lua`): fixture per layout; same text back, no id-0 objects, markers kept by `setPlayerLines` / `renumberPlayers` / `splitSharedPlayers`, limbs don't read the ground's friction. Real files (`new/`, v3, v4) round-trip unchanged (scratchpad harness).

### 2. Whole fighters: done offline 2026-11-27, in game pending

- `Players.parts(player, kind)` / `partId`: classic, then up to `get_num_bodies` / `get_num_joints` by `get_*_info` name; classic only on old clients. Cached, cleared by `MGE.updateSource`.
- Used by highlight, Pos / Rot preview (`snapshot`), bounds, camera radius, world / box select of players, Scale (extra blocks only where they exist), Player tab rows (density, strength, friction, bounce).
- Re-wired classic joint: edits go to the first block; the second keeps only `connect`. Pos / Rot: engageplayerpos / rot move everything.
- Stay classic: `Players.center`, Atmo Play centers / dynamics points. `BodyParts.measureFrame` fits only `BodyParts.attachedBodies`.

### 3. Select and edit: done offline 2026-11-27, in game pending

- `WorldSelect.pickPart` / `pickPartsBox`, Ctrl + A, highlight, camera follow, sorting.
- Players list (user, 2026-11-29): full-width player switch on top, classic map below, beside it one row per extra body (Joints tab: joint): name selects (Shift adds), parent (joints: both bodies) faint right, pencil renames; counts line at the bottom (4 rows, scroll). `PartList.select(..., keepList)` keeps scroll.
- `BodyParts.pivot` (PIVOTS, else connect-child rule) in placed / setPlaced / transform / reset; `linkOf` / `jointsBetween` read connect lines first.
- Mirror: non-classic twin only if its block exists. Reset skips extras, keeps a re-wired joint's connect. Gizmo (`part_target`) and rows work by name.

### 4A. +Limb, Connect, Delete, Rename: done, in game 2026-11-28 (base cases)

Part tabs' icon bar (`mge/textures` mirror, reset, addlimb, connect): Select all, Mirror, Reset, +Limb, Connect (not on Joints), Delete. Acts on the selected parts' fighters, one undo + reload each. Ctrl + N / Del (main.lua `listAction`). Tests: `tests/test_limbs.lua`.
- +Limb (`PartList.addLimbs`, `BodyParts.addLimb`): per body, Mod Maker defaults, all lines written (friction / bounce defaults still unknown). Direction parent's pivot (else groin) through parent; joint on its surface, body beyond. Selects new bodies. 16 / 16: refused, chat note.
- Names (`limbNames`): `l_limbN` / `r_limbN` / `limbN` by parent side, joint `<body>_j`, N lowest free on both sides, so Mirror pairs them.
- Connect (`connectSelected`, `BodyParts.connect`): two bodies per fighter, parent nearer the groin (else first). Refused for connected pairs.
- Delete (`deleteSelected`, `removePlan` / `removeParts`): a body takes its joints, then extras cut from the groin go too; unselected victims confirmed first. Refused: classic parts (Reset), bodies a re-wired classic joint holds, cutting a classic body off.
- Rename (`renamePrompt`, `BodyParts.rename` / `checkName`): list pencil; updates connect lines.
- Summary `Extra 3/16 bodies, 3/16 joints`. Markers (comment, `env_obj 0`, closing `env_obj 0` + `friction 10000` / `hardness 0`) added with the first limb, dropped with the last.

### 4B. Link, Align: done offline 2026-11-28, in game pending

Joints, Place group: `Link [a] [b] [Update]`, `Align [Start] [Center] [End] [Edge]`. `BodyParts.setLink`, `isHomeLink`, `linkCheck`, `alignPoint`, `alignJoints`; `PartList.linkDraftFor`, `linkKind`, `picking`, `mapKind`, `offerLink`, `updateLink`, `alignSelected`; `WorldSelect.pickPart(x, y, bodiesOnly)`.
- Link (one joint, draft = file's link): clicking a side picks from map, grid or world (bodies only, box select off); the other side's body swaps. Only while Place is open. No Swap button.
- Update refused: a pair another joint has; an extra body left joined to no classic body (Delete takes those along). Cutting a classic body off: allowed, no confirmation (user, 2026-11-29); Delete still refuses it.
- Classic joint on other bodies: connect block before the markers; back on its pair (either order) drops it. Untouched re-wired draft shows `Classic`. Mirror: twin joint on twin bodies if they exist.
- Classic re-wire (r_shoulder to head) looked broken, then seemed to work: allowed, to confirm.
- Align (each joint by its link): Start / End = first / second body, Center halfway. Edge (default on): facing surfaces (box with rot, sphere, pill along z), else centers. Mirror by twins' own bodies. Bodies turning about a moved joint keep their place.

### C. Part rows: done offline 2026-11-29, in game pending

Players tabs Player, Parts, Joints: collapsible groups, one open (user's pick over dropdown / second tab row): `PartList.openGroup` / `toggleGroup`, `Rows.createHeaderRow`; headers + open group fit 9 rows; closed header hover lists rows; dark bars, text left, not selection color (user, 2026-11-29).
- Parts: Transform (Pos, Rot, Scale, Grip size = hands' `alt_sides`, scaled by both Scales, Shape), Physics (Density, Friction, Bounce, Hardness, Flags: Shield 2, Weapon 4, Grip / DQ = bits 16 / 32 shown inverted (lit = bit clear), bits 1 and 8 kept, not offered), Thrust (Frames, Direction, Axes Off / World / Body = `thrust f x y z space`; Mirror flips twin's x, right for World only when facing the classic way), Scoring (Multiplier `point_hit`, Trig score `trig_score`, Score once `trig_score_once`). No Color.
- Joints: Place (Pos, Radius, Link, Align), Motor (Axis, Range, Strength, Velocity), Physics (Friction, Bounce, Hardness, Dismember `dm_threshold`, Fracture `frac_threshold`), Scoring (Multiplier, Dm score `point_dm`, Trig score, Score once). No thrust.
- Old menu's Damage To Score has no per-part line (likely gamerule pointthreshold, unconfirmed; in Rules).
- `Rows.sharedHints`: placeholder = shared value or "mixed". `Rows.numberRows` builds one-number rows. Extras without a line: "-".

## In-game checks pending

- 1: v4 and jointupdate: Save, `/lm` the saved file, upload.
- 2: v4 / jointupdate, Player tab: select a fighter by an extra limb (click, box), highlight, Pos / Rot drag (limbs follow), Scale 2 + reload (attached), density row.
- 3: v4 / limb_rot, Parts tab: tail1 by gizmo and rows, reload (stays put); Mirror on an `r_` extra without `l_`; Reset on v4 chest keeps spine_link.
- 4B: picks from map, list, world; Update with Mirror; r_shoulder to head (fight, `/lm` saved); r_wrist re-wired off r_hand (r_hand in a fight, stderr.txt, upload accepted?); v4 Classic on neck (neck_base still on via nb_j?); Align each option, Edge on / off, classic + extra joint, turned body; undo; save, `/lm`, Mod Maker Import (counts match).
- C: each group on classic and extra, "mixed", header open / close (typed text, gizmo name lighting), Link picks, closing Place while picking, Ctrl + A / Delete on Joints.
- Combinations: Mirror at 15/16; Mirror on an extra parent without twin; several fighters, shared-parts mods; +Limb on jointupdate / xl_tail; Connect loop then delete one joint; Delete / Rename on v4 with undo, save, `/lm`; Scale / Pos / gizmo on new limbs; Mod Maker Import / Export round trip.

## Dropped

- Cut button (re-wire joints onto a stub body): dropped (user, 2026-11-29) for loose-body hitboxes; never committed, rewrite if the game fixes them.
- Extras drawn on the map at the parent's place: misleading on car-like mods. Numbered squares: replaced by rows. Name row: replaced by the pencil (2026-11-29). Selection text on part tabs: map and list show it.

## Later

- D (large): Attach selected objects as a limb (objects > bodies, env joints > joints, one joint to the part), Detach back; limb assets via the asset list. Needs `BodyParts.toFile` frame conversion, axis to fighter frame, mass > density, 16 / 16 check.

## Not planned

- Repairing beta-saved files: top-level markers are valid, not safely detectable; only on a reported file.
- Grip on extra bodies: grip states are hands-only (user's view, not probed).
- `momentumdecay`: Rules opens the game's menu, Save writes every reported rule.
