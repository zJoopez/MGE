# Atmo Play (playable atmo maps)

Current design and the game facts it rests on. History: git log of this file.

**Status:** works in game (fights, replays, two players, props). Single player and replays
only (no online). Not deployed: no older playable mods to support (save again from MGE).

**Why:** a mod holds 256 env objects, an atmo 5,000+ (only drawn). The mod's free ids are a hidden pool moved
onto the atmo objects nearest each player, so only what a tori can touch is solid.

## Format

```
(the mod's own lines: gamerules, players, joints)
env_obj <id>                  real objects: dynamic, joint-linked, model
env_obj <id>                  static pool: hidden, every free static id
    #atmoplay pool            marker
#atmoplay v1 rule=1 radius=4  header (version, pool rule)
#@ shader <name>              the atmo, every line commented out
#@ env_obj 1 ...
```

- The game skips `#` lines; its atmo parser reads only `shader`, `opt`, `env_obj`. 5k atmo as `#@ ` (1.6 MB,
  65k lines): `/lm` 39 ms, same as the pool alone (6.3 MB: 54 ms).
- Without Atmo Play: live play falls through; replays play right (game replays the pool) but show no atmo.
- **Drawn mods:** MGE's Default save keeps the atmo inside too, header `#atmoplay v1 mode=draw`
  (`Format.isDrawOnly`), no pools. World > Export writes clean copies (`MGE - exp_<name>.atmo`,
  `modmaker/exp_<name>.tbm`). Older mods open with their separate `.atmo`.
- **Stays real:** dynamic objects, joint-linked objects (fixed ids), static model objects. Other statics move
  into the atmo, marked `mge_was_object <id>` (`AtmoLayer.FROM_KEY`) so Default can move them back.
- **Pool groups** (`Colliders.groupKey`): shape | friction | hardness | bounce | flag bits. EOBJ records neither
  flag nor bounce and no friction setter exists, so each pool object is written with its group's values;
  nothing set live. Typical map: one group (dust2-5k: friction 10000, flag 8, bounce 0.1). `visible 0` statics
  collide, aren't drawn.

## 1. Builder

MGE World > Atmo: Playable (`mge/utils/playable.lua`); offline `tools/atmoplay/build_playable.lua` +
`builder.lua`. Fills every free static id (above `MAX_NONSTATIC_OBJECTS` 48) with pool objects split by demand
(`Pool.plan`: most objects of a group one player can reach), appends header + `#@ ` atmo. Converting is MGE's
job; Atmo Play is player-side only.

## 2. Runtime

On `match_begin` (synchronous inside `/lm` and `open_replay`):
1. Read the mod (`get_game_rules().mod` keeps the `/lm` folder; via `Files`: plain `io.open` lacks `:lines()`,
   fails on `../`). No header: give the player's atmo back, stop. Same mod and text: keep all. Playable to
   playable: next atmo loads over ours (replay cache stays off when both have props).
2. Pool objects and atmo lines (~60 ms for 5k).
3. `atmoplay/drawer.lua` draws plain shapes; the game's atmo keeps what it can't (models, `count`/random,
   `rotate`/`move`, `drawfunc`/`framefunc`, parents, header).
4. Colliders: positioned boxes, spheres, pills; not random or animated objects (rolled again per load).
5. Fights only: pool moved from `draw2d` when the match frame changed, from frame 1 (`Driver.FIRST_FRAME`);
   only differences set. With props, player centers come from the props' step (`Dynamics.playerCentersAt`).

Another atmo loaded over ours, or MGE running, stops our drawing, screens and video sound.

**Pool rule:** per group, colliders within `radius` of any player, nearest first, ties by index; an object keeps
its collider while still wanted (fewer `set_obj_*` / EOBJ lines). 2D grid: 0.15 ms a frame on dust2 (5,501
colliders, 208 pool objects); grid build 9 ms, colliders ~120 ms per mod switch.

`unload` isn't an end (the game fires it loading menu / replay-save scripts): stop only on Quit or a new `/ls`.
Window: Detail, Ghosts, Distant, Max draws, Shade, Video, Quit; "AP" launcher when hidden; `atmoplay.cfg`. Dev
builds only (`atmoplay/debuglog.lua`, not zipped): `/atmoplay status|reload|time|video|log|...`.

## 3. Replays (measured)

**Replays move nothing**; the game replays the pool from EOBJ lines.

| Moved in | Recorded under | Replay, script off |
|---|---|---|
| `match_begin` | FRAME 0 | exact |
| `draw2d` (between steps) | the step it affects | exact, cache 0 and 2 |
| `enter_frame` (inside a step) | the next frame | one step late, drifts |

- Moving objects during a replay crashed the game at its last frame (RPH moves dynamic ones fine): don't drive
  replays.
- Cached replay: simulated inside `open_replay` (~620 ms / 500 frames), no `enter_frame`; `enter_frame` later
  reports frames one higher. Cache 1 uses a cache only if one exists. Uncached: `rewind_replay_to_frame` does
  nothing, `rewind_replay()` fires only `leave_game`.
- The ghost keeps its own copy of objects: `set_obj_*` updates it, a replay doesn't. Editing from a replay (E) gives
  replay 0 and the ghost fell through pool objects the replay had put in place; the first fight frame after a replay
  sets every pool object (`Driver` `force`). Confirmed in game.
- R mid-fight fires `leave_game` only; an opened replay fires `match_begin` first. Past the recorded frames
  script-moved objects go to 0,0,0.
- Body state stored once per turn: plain dynamic objects drift in some fights without a script (0.46 from frame
  133). Per-frame lines would fix it (file 12x longer): not used.
- Props need replaycache 0 (`Dynamics.CACHE_OFF`, while a props mod is loaded; player's value kept in the cfg):
  a saved replay opened cached shows them frozen.
- No object color in replays: carried props painted while watching (`keepDressed`).
- Saved replays get nothing extra: the game doesn't say which file is open; its last FRAME isn't the fight end.
- A match frame is ~0.006 s.

## 4. Code layout

`atmoplay.lua` + `atmoplay/` (`format`, `colliders` + `mat3`, `pool`, `driver`, `dynamics` (props, ghosts),
`flight`, `drawer`, `video` (docs/atmo-video-plan.md), `runtime`, `ui`); modules register on `ATMOPLAY_LOADING`
(`ATMOPLAY`, `MGE.AtmoPlay`, tests). Tests `tests/test_atmoplay_*`, `test_playable.lua`. `tools/package.ps1`:
mge.zip has the modules too; atmoplay.zip = entry, `$AtmoPlayModules`, README (`docs/atmoplay-readme.md`), LICENSE.

## 5. In MGE

World > Atmo **Playable / Default** (one undo step): the working copy carries the pool, MGE runs the driver after
each reload. A playable mod opens with its atmo in the Atmo list, pool left out of Objects. Atmo list edits (Core /
Advanced panels) reload the working copy (`Rows.afterAtmoEdit`). F1 draws the atmo as in game. Atmo Play leaves
playable mods to MGE while MGE runs.

## 6. Props (dynamic atmo objects)

Atmo objects without the static flag bit. **Dynamic pool** on free ids 1-48 (above 48: no predictions, replays
misbehave), grouped by shape, friction, mass (`#atmoplay dynamic`), each at its group's most common
size/mass/bounce (`Playable.propLooks`), parked on a hidden static platform **above** the map
(`Dynamics.PARK_Z = 50000`: below z 0 a dynamic body is in the ground and gets launched). Header `dradius=`
(default 2).

- **Wanted:** player center within `dradius`; the mod's dynamic objects (bounding sphere); a moving carried prop
  touching it (chain; speed + spin x radius > `MOVING`). Tiers player > dynamic > chain; within a tier by
  distance minus closing speed x `LOOKAHEAD` (0.1 s).
- **Release** only untouched and at rest (thrust props and evictions fly on drawn). Full pool evicts the least
  wanted lower-tier prop (`EVICT_MARGIN` 0.5 within a tier).
- Static pool also follows the mod's dynamic objects (`Driver.dynamicIds`).
- **Replays:** `enter_frame` / `pre_draw` watch pool objects: leaving the platform = took the nearest free prop
  of its group, back = left it. `MATCH_FAR` (4) takes the nearest free prop beyond the usual slack (drifted
  flights; drop if it ever takes the wrong one). Events + snapshots (every 50 frames, thinned past 200) rebuild
  props on rewinds.
- Flags set in fights only, when not 0. No mass line: flies with its pool object's `get_obj_mass`; Atmo list
  New writes mass 0.1.
- **Collision:** `prop_collide <player> <dynamic> <atmo>` (no line: all on). Player / Dynamic: what it turns real for (both off: never real). Atmo: drawn flights hit other props.
  Props overlapping at placement never push each other (`Flight.overlap`).
- **Motion:** `prop_motion 1` Active flies from frame 0; `0` waits until reached; no line: active with a pushing
  thrust (`Colliders.startsActive`).
- **Far props** (window Distant / `farprops`, MGE Settings, config `propPauseFar`): Pause stops flights farther
  than `FLY_RANGE` 30 from players and the mod's dynamic objects (sampled in `enter_frame`: replays match).
- **Grid:** cells `dradius` x 2; queries widen by the largest gridded prop. Props over `BIG_CELLS` 2 cells stay
  off it (`s.big`, offered to every query): one 120-wide prop made queries ~16x slower (offline, 40 props: 135.8
  -> 8.6 ms per 300 frames, 2026-12-01).

## 7. Drawn flight and drawing

**Physics (probes in game, 2026-11-22/24):**
- dt 0.006 s, semi-implicit Euler (`v += a*dt; pos += v*dt`), no drag; gravity from gamerules.
- `thrust <N> x y z`: one-step force on steps into frames 1, 1+N, ...; `set_obj_force` same for one step, shows
  from f + 1 when called in draw2d at f. Script forces and `set_obj_linear_vel` are recorded.
- Bounce: rebound e = 0.096 x (bounce - 0.48); 10 -> 0.91, 20 -> 1.87 (gains energy).
- Friction: -10000 on either side = frictionless (lower wins); -9999 ~ 2 N limit (`mu = friction + 10000` per
  contact); -5000 and up: same grip (speed x ~0.89 a frame). Ground always z = 0.
- Pills: ODE capsule inertia; drawn vs real cylinder 89.3 / 89.6 travelled. Spheres exact; tumbling boxes part
  after ~150 frames (chaos, not bias).

**Sim** (`flight.lua`): boxes by corners + separating axes, spheres, pill end spheres; impulse solver (8 rounds,
island stops below `SETTLE` 1e-7 N s); friction cone `MU` 2 capped by `(friction + 10000) x 0.5` N per contact;
rest by speed/spin or drift (`REST_DRIFT` 0.01, `REST_TURN` 0.03). Detail: Low = sphere, no turning hits;
Medium = real shapes; High = props hit each other, wake still ones. All flights step together per frame in atmo
order: fight = replay, rewinds work. Lua is on the main thread (no threads, no GPU). Offline ms a frame
(Low / Medium / High): 360-box pile 0.28 / 2.5 / 4.3; 1.7k thrust boxes 8.9 / 55 / 57; 2.6k rolling spheres
~11-13; 100 thrust props over 5k statics 0.4 / 1.4 / 1.4.

**Ghosts:** flying props drawn faint at the ghost frame (`get_ghost_frame`), fights with ghosts on, after the
frame held `GHOST_STILL`. `MAX_GHOSTS` 100 nearest on screen, predicted `PREDICT_MS` 2 a drawn frame, swapped in
when complete; drawn last, shrunk `GHOST_SHRINK`.

**Mod objects:** the game draws them; the atmo gets Max draws less the mod's visible objects on screen
(`Drawer.gameObjects`, `Drawer.countObjects`). Dropped 2026-12-02: drawing them ourselves with the atmo (see
docs/atmo-layer.md, Drawing).

**Drawing** (Atmo Play's drawer, MGE's `drawAtmo`): cull to screen, nearest **Max draws** (default 512: safe on
every graphics setting (user); past ~5k fps drops) by 256 distance buckets, colors set only on change. Solid
near to far (less shading), see-through far to near (they write depth). Max draws, not order, keeps under the
game's limit. MGE ghost lists near to far (else fog), Atmo list selection last. Video screens before the atmo.
Shader light read once a second and after a graphics reload; draw2d skips get_world_state for draw-only mods.
Cells fully on screen skip per-shape tests; Atmo Play reuses the last list while camera (1e-4 eye, 1e-6
direction) and props hold still (`Drawer.draw`); Shade band stepped (`Drawer.shadeBand`); MGE culls by the same cells.

**Costs** (2026-12-01, dust3: 3,202 boxes, 15 colors): in game (`tools/draw_cost_probe.lua`) `draw_box_m` ~1.09
us a call (~3.5 ms at 3.2k); `set_color` ~0.18 us, ~0.27 ms a frame: not worth grouping. No boxes share a face.
Max draws is the big lever. Lua offline, 5000 draws: Atmo Play 1.1-1.7 ms moving, 0.3-0.7 still; MGE 1.5-2.0.
In game (`tools/frame_timing.lua`) MGE zoomed out `draw3d:mge` 7.6-8.7 ms.

**`min_level` / `max_level`** (checked with mge_tests/atmo_levels.tbm): shapes outside the graphics level
(`Drawer.graphicsLevel`, menu's formula) dropped at mod load; a fight start at another level reloads the mod.
MGE draws every shape.

**Shade** (user, 2026-11-30; off by default, Atmo Play and MGE): the game shades by facing only, so one color's
faces merge. Shade darkens by 0.2 x (1 - e^(-d / 20)) in 16 bands (0.35 / 0.6 looked dark; on / off is enough).
~0.2 ms a frame offline (dust2-5k, 1000 draws). Screens and prop ghosts unshaded.

## Plan: real objects in the pool (not built)

**Goal:** one kind of mod, no World > Atmo Playable / Default. The mod's static objects stay real (a mod without
Atmo Play keeps them), and Atmo Play also uses them as pool objects.

**Why pool them:** map import fills the free ids with the biggest boxes (`objectBudget`), so pooling free ids alone
leaves an imported map almost no pool. Pooling real objects only when ids run short would add a second path, and
it would only save looks: objects carry no textures, so a copy looks the same.

**Measured** (user, 2026-12-06): `set_obj_vis(id, 0)` hides a static mod object live, through turns, and works
while a replay plays. Replays don't record it (cache off: a replay shows the file's visibility). A hidden dynamic
is drawn at the world center: don't hide dynamic objects.

**Format**
- Real static objects that can be pooled (`Playable.convertible`'s rule: static, not joint-linked, not a model)
  get a marker `#atmoplay real` in their block, like `#atmoplay pool`. Nothing else is written: Atmo Play builds
  each one's copy (an atmo collider, drawn) from its own `env_obj` lines (same keys as atmo lines), after the
  atmo's colliders so `index` stays stable. Copies are always solid (`collide` ignored: they're real objects).
  MGE writes a missing `flag` line on marked objects (`writeMissingLines`): Atmo Play reads lines, not the game.
- `Format.split` keeps a real block and drops only its marker (it drops every marked block today: MGE would lose
  the objects). `Format.read` gives real blocks with their keys (`own` has only id and visible now).
- Header `#atmoplay v1 rule=1 radius=4` and markers only when the atmo has solid statics or props; else the
  header is draw-only and real objects stay unmarked (nothing to pool for). `mode=draw` and `Format.isDrawOnly`
  go: draw-only = no pool objects and no real ones. v1 kept (not deployed).
- **Collision** for props and static atmo: `prop_collide <player> <dynamic> <atmo>` becomes `collide <player>
  <objects>` (not a game keyword, checked in toribash.exe). Atmo list row: Player / Objects.
  - **No line = both off** (drawn only, as the game's own atmo and To Atmo's tooltip say). MGE writes `collide 1 1`
    where solid is the point: map import's atmo overflow (`AtmoLayer.add` from `Assets.addObjects`) and an atmo
    object turned dynamic in Flags (`buildFlags`), only when it has no line yet.
  - Player: becomes real near players.
  - Objects (today's Dynamic + Atmo): becomes real near the mod's dynamic objects and when a moving carried prop
    touches it (chain); drawn flights hit it.
  - Both off: drawn only (statics: no collider; props: never real, as now).
  - Lost combinations: real near dynamic objects but drawn flights pass through, and the reverse.
  - Once real, a pool object hits everything (the game can't filter): the bits only say when it becomes real and
    what drawn flights hit.

**Pool:** rule 1, plus center kinds: each center is a player or an object (the mod's dynamic objects, carried
props); `wanted` skips a collider whose bit for that kind is off. Drawn flights get only statics with Objects on
(`Dynamics.new`'s `statics`). Real objects are ordinary pool members of their own group (shape, friction,
hardness, bounce, flag bits; never set live). Their copies are ordinary colliders: any pool object serves them on demand,
no home. `Pool.plan` counts real objects as members of their groups already; free ids split as now on top. Idle
real objects park like the rest (one replay line each when first parked).
A real object never changes group (no shape / friction / hardness setter; flag, bounce not recorded), so only
free ids follow demand: enough free ids or matching materials is the mod maker's job (no conversion, no warning).

**Hiding:** while Atmo Play runs, every pooled real object is hidden from `match_begin` and its copy is drawn.
A replay resets visibility to the file's, and R mid-fight fires only `leave_game`: each draw reads one pooled
object's `get_obj_vis` and hides them all again when it shows (one call a frame). Objects with `visible 0` in the
file have no drawn copy. Quit / a normal mod: nothing to undo (the next load resets objects).

**Drawing:** `Drawer.gameObjects` skips pooled real objects; their copies are atmo draws (Max draws). Copies are
plain shapes and colors: whatever the drawer can't show on a real object is lost while Atmo Play runs.

**MGE**
- Remove: the Atmo row (`buildPlayableRow`, `Playable.setPlayable` / `turnOn` / `turnOff`), `AtmoLayer.moveIn`'s
  `mark` and `FROM_KEY` / `mge_was_object`. To Atmo / To Objects stay (user moves).
- `Playable.isOn()` derived: the atmo has solid objects or props. `parsed.playable` keeps rule / radius / dradius.
- Objects and Atmo lists, undo: unchanged (no stored copies).
- Editing is at frame 0; the driver moves from frame 1 (`Driver.FIRST_FRAME`), so real objects are visible and in
  place while editing. From frame 1 of a test fight MGE hides them and draws their copies (`AtmoLayer.ghost`).
  `match_begin` sets them visible again itself (file visibility), not trusting a reset. A selected, moved object
  highlights where it is (accepted).
- MGE's see-through (`AtmoLayer.setObjectsSeeThrough`, `setObjectVis`) also sets visibility: the two must not
  undo each other.

**Builder** (`tools/atmoplay/build_playable.lua`, `builder.lua`): mark real objects instead of moving them; writes
`collide 1 1` on atmo objects without a line (its input atmos are meant solid).

**Without Atmo Play:** fights: real objects solid, solid atmo-only parts missing. Replays: used real objects
show where the pool put them (parked far below, or at 0,0,0 past the recorded frames).

**Tests:** `test_playable.lua` (toggle tests out; marking, isOn, text), `test_atmoplay_format` (marker, header
without mode, split keeps real blocks, copies from real objects and always solid), colliders (`collide` for
statics and props, no line = off), pool (center kinds, real members in plan), dynamics (Objects bit = old
Dynamic + Atmo, flight statics without Objects-off ones), MGE (`collide 1 1` on import and Flags dynamic, flag
line on marked objects, no markers without solid atmo), runtime (hiding at match_begin, again after a reset),
drawer (count).

**Checked in game** (user): a hidden object stays hidden when moved (`set_obj_pos`) until a replay shows the
file's state. Statics at ids 1-48 as pool objects: fine.

**Existing mods:** drawn mods stay decoration. Playable mods' statics and props lose solidity (no `collide`
line): turn Player / Objects on in MGE, or re-import (dust2 test maps, `tools/atmoplay` builds).

## Open

- Stacks under gravity -30 sink (8 rounds don't hold; -9.82 holds).
- Fast props pass thin walls (no sweep); drawn props never meet carried ones or players.
- Per-prop flight range (whose option) undecided.
- End-of-match freeze with 768 props (~1.3 s, game's own work, not our calls or GC); unexplained.

## Future: jointed atmo assemblies

Doors, lamps, chains as pooled parts + joints placed at rest. Probe first: do joints survive moving every part
together? Costs: a dynamic id per part, one pool per design, given back only at rest, a new atmo kind in MGE.
