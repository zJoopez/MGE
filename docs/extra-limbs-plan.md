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

### 2. Show and move extra limbs

- One helper (e.g. `Players.parts(player)`): bodies 0 .. `get_num_bodies(p) - 1`, joints 0 ..
  `get_num_joints(p) - 1`, names from `get_body_info` / `get_joint_info`; classic only without the
  functions. Replaces the `pairs(BODYPARTS / JOINTS)` loops.
- Part list shows extra parts (marked as extra); highlight, camera, bounds include them.
- Players Pos / Rot / Scale / Mirror move extra limbs with the fighter (their file `pos` / `rot`, joint `pos`
  / `axis`), like classic parts. Mirror keeps names (no twin rule for extra names unless `r_` / `l_`).

In game: v4, move and scale a fighter, reload: limbs stay attached.

### 3. Edit extra parts

Part rows (Core / Advanced / Joints) work on extra parts by name; `BodyParts.part` finds the right block
when a classic joint has a re-wire block (props go to the full block, `connect` stays). New keys only where
the rows need them (`connect` read-only).

### Not planned

- Creating, removing, renaming, connecting limbs: the Mod Maker does it; MGE keeps what it writes.
- Repairing beta-saved files: top-level markers are valid, so not detectable safely; only if a reported
  file needs it.
- `momentumdecay` row: the gamerule passes through untouched; add to Rules only if asked.
