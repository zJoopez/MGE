# Atmo Play (playable atmo maps)

Current design and the game facts it rests on. History: git log of this file.

**Status:** works in game (fights, replays, two players, props). Single player and replays
only (no online). Released: older mods and their replays must keep playing (v1 upgrade below).

**Why:** a mod holds 256 env objects, an atmo 5,000+ (only drawn). The mod's free ids are a hidden pool moved
onto the atmo objects nearest each player, so only what a tori can touch is solid.

## Format

```
(the mod's own lines: gamerules, players, joints)
env_obj <id>                  the mod's objects; statics a copy stands in for:
    #atmoplay real            marker (section 8)
env_obj <id>                  static pool: hidden, every free static id
    #atmoplay pool            marker
#atmoplay v2 rule=1 radius=4  header (version, pool rule; no rule: drawn only)
#@ shader <name>              the atmo, every line commented out
#@ env_obj 1 ...
```

- The game skips `#` lines; its atmo parser reads only `shader`, `opt`, `env_obj`. 5k atmo as `#@ ` (1.6 MB,
  65k lines): `/lm` 39 ms, same as the pool alone (6.3 MB: 54 ms).
- Without Atmo Play: live play falls through; replays play right (game replays the pool) but show no atmo.
- **Drawn mods:** no solid atmo statics or props: header `mode=draw`, no rule (`Format.isDrawOnly`: no rule;
  released code reads `mode=draw`), no pools or markers. World > Export writes clean copies (`MGE - exp_<name>.atmo`,
  `modmaker/exp_<name>.tbm`). Older mods open with their separate `.atmo`.
- **One kind of mod:** the mod's objects stay (it plays without Atmo Play); Playable is derived
  (`Playable.isOn()`: the atmo has solid statics or props).
- **Pool groups** (`Colliders.groupKey`): shape | friction | hardness | bounce | flag bits. EOBJ records neither
  flag nor bounce and no friction setter exists, so each pool object is written with its group's values;
  nothing set live. Typical map: one group (dust2-5k: friction 10000, flag 8, bounce 0.1). `visible 0` statics
  collide, aren't drawn.

## 1. Builder

MGE Save (`mge/utils/playable.lua`); offline `tools/atmoplay/build_playable.lua` +
`builder.lua`. Fills every free static id (above `MAX_NONSTATIC_OBJECTS` 48) with pool objects split by demand
(`Pool.plan`: most objects of a group one player can reach), real objects counted as members (`Pool.plan`'s `fixed`),
appends header + `#@ ` atmo. Atmo Play is player-side only.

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
- Recorded: `set_obj_pos`, `rot`, `linear_vel`, `force`, `sides`, `angular_vel` (statics and dynamics; events_probe
  2026-12-07: replay values and physics same per frame). Not recorded: `set_obj_mass` (user), `vis`, `color`,
  flag, bounce.
- `match_begin` changes to mod objects (frame0_probe 2026-12-07): stay while turn 1 is planned; a saved replay
  shows them from frame 0 (same per frame). R before the first Space: that replay has them at 0,0,0 with sides 0
  (a velocity-only change: file place, no jump), plays on past matchframes (161, then loops from 0); no crash with
  one dynamic object. E back into the fight keeps them at 0,0,0 / sides 0 (planning and stepping on).
- Saved replays get nothing extra: the game doesn't say which file is open; its last FRAME isn't the fight end.
- A match frame is ~0.006 s.

## 4. Code layout

`atmoplay.lua` + `atmoplay/` (`format`, `colliders` + `mat3`, `pool`, `driver`, `dynamics` (props, ghosts),
`flight`, `drawer`, `video` (docs/atmo-video-plan.md), `runtime`, `ui`); modules register on `ATMOPLAY_LOADING`
(`ATMOPLAY`, `MGE.AtmoPlay`, tests). Tests `tests/test_atmoplay_*`, `test_playable.lua`. `tools/package.ps1`:
mge.zip has the modules too; atmoplay.zip = entry, `$AtmoPlayModules`, README (`docs/atmoplay-readme.md`), LICENSE.

## 5. In MGE

No switch: a mod whose atmo has solid statics or props saves playable. The working copy carries the pool, MGE
runs the driver after each reload (`Playable.loadedKey` / `poolSplitKey` decide reloads). A playable mod opens with its atmo in the Atmo list, pool left out of Objects. Atmo list edits (Core /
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
- **Collision:** `collide <player> <objects>`, statics and props alike (no line: both off, drawn only; not a game
  keyword). Player: real near players. Objects: real near the mod's dynamic objects and moving carried props
  (chain); drawn flights hit it. Once real it hits everything (the game can't filter). MGE writes `collide 1 1` on
  map import's atmo overflow (`AtmoLayer.add`) and an atmo object turned dynamic in Flags; the builder on every atmo
  object without a line.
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

## 8. Real objects in the pool

The mod's poolable statics (static, not joint-linked, not a model, with a position; group among the atmo's solid
colliders: `Playable.realObjects`) are also pool objects. Why: map import fills free ids with the biggest boxes,
leaving a pool of few free ids.

- **Copies:** Atmo Play builds each one's copy from its own lines (`Format.copyEntities`, `atmoplay_real_<id>`),
  after the atmo's colliders (stable `index`), always solid, drawn as atmo (Max draws). Any pool object serves a
  copy on demand, no home. MGE writes a missing `flag` line on marked objects (`get_obj_flag`).
- **Groups:** a real object never changes group (no setters, flag / bounce not recorded): only free ids follow
  demand. Enough free ids or matching materials is the mod maker's job (no conversion, no warning).
- **Pool centers:** 1..players are players, then objects; `wanted` skips a kind whose `collide` bit is off.
- **Hiding:** `match_begin` hides them (`Driver.setRealHidden`); a replay resets to the file's visibility and R
  mid-fight fires only `leave_game`, so pre_draw reads one sentinel's `get_obj_vis` and hides all again
  (`Driver.keepReal`). Never hide dynamics (drawn at world center). `visible 0` objects: no drawn copy.
- **MGE:** editing at frame 0 shows them real; from `Driver.FIRST_FRAME` `Playable.preDraw` hides them and
  Highlight draws ghosts (`AtmoLayer.ghost`), skipping them in object draws and counts. `match_begin` and Quit
  show them again.
- **Without Atmo Play:** fights: real objects solid, solid atmo-only parts missing. Replays: used real objects
  show where the pool put them.
- **Measured** (user, 2026-12-06): `set_obj_vis(id, 0)` hides a mod static live, through turns and `set_obj_pos`
  moves, and while a replay plays; replays don't record it. Statics at ids 1-48 as pool objects: fine.
- **v1 mods** (released before `collide`; header with a rule): `Format.read` / `split` add the `collide` line that
  plays the same (`Format.upgradeAtmo`): statics `1 1`; props from `prop_collide p d a` (or `prop_real` /
  `prop_hits`, missing: on) as `p (d or a)`, old keys dropped. MGE saves them as v2. Released Atmo Play ignores
  the version: v2 mods play there with every static solid and props all on. Checked offline: ap-dust2, dust2, owo
  (170 props), play give the released build's colliders. Drawn headers keep `mode=draw` (what v1 code reads).

## Plan: events (not built)

**Goal:** mod makers change objects at given frames, with random ranges, so each game plays differently.
Atmo Play only (without it: nothing happens; replays still play the recorded ones).

**Kinds** (only setters replays record, section 3, so random values need no seed for the mod's objects):
`pos x y z` / `move dx dy dz` (absolute / from where it is), `rot x y z` (degrees), `sides x y z`, `vel x y z`,
`spin x y z` (`vel` / `spin` dynamic only). Left out: mass, flag, bounce, vis, color (not recorded); `push`
(`set_obj_force` acts one step: `vel` and the `thrust` line cover it).

**Format:** one line per object, events split by `;` (a repeated key would keep only the last: MGE's props and
`Colliders.parse` hold one value per key): `events 120 move 0 0 5; 200~300 spin 0 0 8`. Any number may be a range
`a~b` (uniform, rolled per fight at `match_begin`; frames whole). Same text on mod objects
(`#atmoplay events ...`, a comment line the game skips; MGE keeps comment lines) and atmo objects (`events ...`
in the `#@` block), so To atmo / To objects carry it over by swapping the prefix.
- A mod with events gets a header (drawn-only `mode=draw` when it has no solid atmo): Atmo Play skips mods without
  one (`runtime.lua` returns at no header).

**Applying:** `atmoplay/events.lua`, run from `Driver.draw`'s place (`draw2d`, once per new match frame, fights
only). Events sorted by frame with a cursor: each fires once when `last < frame <= now`.
- **Frame 0** (start layouts) at `match_begin`: shown while turn 1 is planned, exact in saved replays (section 3).
  Only R before the first Space shows them at 0,0,0 (sides 0); with many dynamic objects that may crash as props did
  (`Driver.FIRST_FRAME`); mod makers choose (frame-0 dynamics allowed). Later frames from `draw2d`.
- **Back from a replay** (E, `Driver.draw`'s `wasReplay`): `last` = the current frame; earlier events are in the
  replay's state, except past the recorded frames: script-changed objects there are at 0,0,0 / sides 0 and stay so
  (measured). Each object keeps its latest event result (absolute pos, rot, sides); on the return those reading
  0,0,0 or sides 0 get it set again (dynamics: place only, speed lost). A fresh fight (`match_begin`) rolls again.
- A draw that skips frames fires late; the replay keeps what happened (fights only).

**Targets, in build order:**
1. **Mod objects:** set on their id. An object with events isn't a pool member (`Playable.realObjects` /
   builder skip it): no copy to move, one member fewer. Joint-linked: `vel` / `spin` only (moving one part of a
   jointed set fights the joint; untested).
2. **Atmo statics:** move the collider and its drawn entity; the pool grid re-files it; serving pool objects
   follow (`Driver` sets pos, rot, sides per move). Replays must redraw every atmo event (fixed or random): rolls
   travel in a seed written at frame 1 on a parked pool object's x (recorded exactly), read back while watching;
   a PRNG of our own (same rolls on every computer).
3. **Props:** carried ones as 1; drawn flights get it in `Flight`; replays redo it from the same seed.

**MGE:** Events row (Objects list, later Atmo list): frame, kind, values with ranges; test fights run them through
the same module (from frame 1, so editing at frame 0 shows the file's layout; non-playable mods too).

**Open:** triggers besides frames (player near, touched); "one of several" choices; joint-linked moves
(probe).

## Open

- Stacks under gravity -30 sink (8 rounds don't hold; -9.82 holds).
- Fast props pass thin walls (no sweep); drawn props never meet carried ones or players.
- Per-prop flight range (whose option) undecided.
- End-of-match freeze with 768 props (~1.3 s, game's own work, not our calls or GC); unexplained.

## Future: jointed atmo assemblies

Doors, lamps, chains as pooled parts + joints placed at rest. Probe first: do joints survive moving every part
together? Costs: a dynamic id per part, one pool per design, given back only at rest, a new atmo kind in MGE.
