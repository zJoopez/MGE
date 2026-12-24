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
env_obj <id>                  static pool: grey, shown (Atmo Play hides it), every free static id
    #atmoplay pool            marker
env_obj <id>                  fire log (atmo statics with events): hidden, parked, first free static id
    #atmoplay log             marker
#atmoplay v2 rule=1 radius=4  header (version, pool rule; no rule: drawn only)
#@ shader <name>              the atmo, every line commented out
#@ env_obj 1 ...
```

- MGE's groups ride along as `#mge group <name>` lines in mod and atmo objects (`utils/groups.lua`); everything
  here skips them like other `#` lines.
- The game skips `#` lines; its atmo parser reads only `shader`, `opt`, `env_obj`. 5k atmo as `#@ ` (1.6 MB,
  65k lines): `/lm` 39 ms, same as the pool alone (6.3 MB: 54 ms).
- Without Atmo Play: live play falls through; replays play right (game replays the pool) and show the pool grey
  where it stood in (section 8), no atmo.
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
   playable: next atmo loads over ours (replay cache stays off when both have props). A mod opened as
   `toribash.exe <file>.tbm` reports its full path (`C:\...\x.tbm`): read as `"../" .. path` (`Format.modFile`;
   `io.open` with root opens full paths anywhere, measured 2026-12-16, undocumented: if an update refuses them,
   `resolveModPath`'s pcall makes it "not found"). MGE reads it the same way, Save still goes to `modmaker/`.
   `export_mod` is no copy: it rebuilds the mod and drops every `#` line (bundled atmo included).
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

`unload` isn't an end (the game fires it loading menu / replay-save scripts): stop only on the window's cross or a new `/ls`.
Window (the game's movable one; title, footer and margins as Replay Focus): Detail, Ghosts, Distant, Max draws, Shade, Video, Music;
cross quits, F1 hides (not swallowed), opens at every start (old `ui off` ignored); `atmoplay.cfg`. Dev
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
  a saved replay opened cached shows them frozen. Rechecked (`tools/props_cache_probe.lua`, 2026-12-07): props
  taken at frame 1 and held, saved and opened by `open_replay` cached: pool objects and drawn props within a frame
  of the fight, 0 replay misses. But a real fight (dust2, props taken and released) saved and played from the
  Replays menu cached (user, `tools/props_cache_menu_probe.lua`): some props froze, replay misses. Cache stays off.
- No object color in replays: carried props painted while watching (`keepDressed`).
- Recorded: `set_obj_pos`, `rot`, `linear_vel`, `force`, `sides`, `angular_vel` (statics and dynamics; events_probe
  2026-12-07: replay values and physics same per frame). Not recorded: `set_obj_mass` (user), `vis`, `color`,
  flag, bounce.
- `match_begin` changes to mod objects (frame0_probe 2026-12-07): stay while turn 1 is planned; a saved replay
  shows them from frame 0 (same per frame). R before the first Space: that replay has them at 0,0,0 with sides 0
  (a velocity-only change: file place, no jump), plays on past matchframes (161, then loops from 0); no crash with
  one dynamic object. E back into the fight keeps them at 0,0,0 / sides 0 (planning and stepping on).
- Saved replays get nothing extra: the game doesn't say which file is open; its last FRAME isn't the fight end.
- Per-frame sets (perframe_probe 2026-12-07; 500 frames, turns of 10): pos / vel / rot set from `draw2d` every
  frame replay exactly (diff 0.0000); `draw2d` saw all 500 frames (none skipped). Cost: each frame with a set gets
  a `FRAME` line and an `EOBJ` line (~310 bytes) per object: the set ones and the untouched dynamic too (the
  baseline's frame 0 lists only dynamics: untouched statics likely skipped, inferred). 3 set + 1 untouched dynamic,
  500 frames: 3.7 KB -> 638 KB (1.3 KB a frame).
- A match frame is ~0.006 s.

## 4. Code layout

`ap.lua` + `atmoplay/` (`format`, `colliders` + `mat3`, `pool`, `driver`, `dynamics` (props, ghosts),
`flight`, `drawer`, `video` (docs/atmo-video-plan.md), `events`, `runtime`, `ui`); modules register on `ATMOPLAY_LOADING`
(`ATMOPLAY`, `MGE.AtmoPlay`, tests). Tests `tests/test_atmoplay_*`, `test_playable.lua`, `test_events.lua` (MGE's
`utils/events.lua`). `tools/package.ps1`:
mge.zip has the modules too; atmoplay.zip = entry, `$AtmoPlayModules`, README (`docs/atmoplay-readme.md`), LICENSE; it unzips to
`ap/` (`/ls ap/ap.lua`; `atmoplay/` in older releases).

## 5. In MGE

No switch: a mod whose atmo has solid statics or props saves playable. The working copy carries the pool, MGE
runs the driver after each reload (`Playable.loadedKey` / `poolSplitKey` decide reloads). The working copy has no
atmo lines while MGE runs (kept in memory, `MGE_ATMO` over script restarts); Quit writes them in behind the header
(`MGE.writeAtmoToWorkingCopy`, objects and pool untouched, a drawn header if none; dust2 15 ms offline): Atmo Play
draws it after MGE (an MGE fight's replay), and a start after a game restart reads it back (`loadSourceAtmo`). The
next working copy write drops them. A playable mod opens with its atmo in the Atmo list, pool left out of Objects. Atmo list edits (Core /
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
  show where the pool put them, pool objects too (grey).
- **Grey pool** (2026-12-12): static pool objects written `visible 1`, `Format.POOL_COLOR` (mods saved before:
  `visible 0`, untouched). Hidden like real objects (`Driver.poolSet`: `match_begin`, re-hidden in pre_draw after a
  replay's reset), only when the mod has atmo (MGE's working copy before MGE's Quit has none: they stay grey,
  user 2026-12-12); MGE hides them from frame 0. Costs: released Atmo Play
  (beta) doesn't hide them: grey shapes drawn over the atmo. Script-off replays also show pool objects standing in for `visible 0` atmo objects
  (invisible walls).
- **Measured** (user, 2026-12-06): `set_obj_vis(id, 0)` hides a mod static live, through turns and `set_obj_pos`
  moves, and while a replay plays; replays don't record it. Statics at ids 1-48 as pool objects: fine.
- **v1 mods** (released before `collide`; header with a rule): `Format.read` / `split` add the `collide` line that
  plays the same (`Format.upgradeAtmo`): statics `1 1`; props from `prop_collide p d a` (or `prop_real` /
  `prop_hits`, missing: on) as `p (d or a)`, old keys dropped. MGE saves them as v2. Released Atmo Play ignores
  the version: v2 mods play there with every static solid and props all on. Checked offline: ap-dust2, dust2, owo
  (170 props), play give the released build's colliders. Drawn headers keep `mode=draw` (what v1 code reads).

## Events

**Status:** built for mod objects, atmo statics (plain shapes; place kinds and ongoing ones, no `vel` / `spin`) and
atmo props (every Do, Touch on themselves; probe-checked fight vs uncached replay).

**Goal:** mod makers change objects when something happens, with random ranges, so each game plays differently.
Atmo Play only (without it: nothing happens; replays still play the recorded ones).

Only setters replays record (section 3), so the mod's objects need no seed: mass, flag, bounce, vis, color left
out; no `push` (`set_obj_force` acts one step: `vel` and the `thrust` line cover it).

**Format:** one line per object, events split by `;` (a repeated key would keep only the last: MGE's props and
`Colliders.parse` hold one value per key): `events 120 move 0 0 5; enter p1 box 0 0 1 2 2 2 spin 0 0 8`. Grammar:
`atmoplay/events.lua`'s header. Any number may be a range `a~b` (uniform; frames whole, rolled at the fight's start,
values each fire). Same text on mod objects
(`#atmoplay events ...`, a comment line the game skips; MGE keeps comment lines) and atmo objects (`events ...`
in the `#@` block), so To atmo / To objects carry it over by swapping the prefix.
- A mod with events gets a header (drawn-only `mode=draw` when it has no solid atmo): Atmo Play skips mods without
  one (`runtime.lua` returns at no header).

**Applying:** `atmoplay/events.lua`, run from `Driver.draw`'s place (`draw2d`, once per new match frame, fights
only). Events sorted by frame with a cursor: each fires once when `last < frame <= now`.
- **One set** (2026-12-08; was two): mod objects, atmo statics and props, in that order (Atmo Play and MGE alike:
  fire log slots must agree), one fire log (184 triggered events in all). Fights act (`set.acting`); replays and
  rewinds step the set and act on nothing for mod objects and props (the game replays them), statics move in their
  state. Its match_begin runs after the props' (frame-0 mod-object layouts now follow the props' frame-0 takes).
  Rolls: each event's stream from the seed (`Events.roll` in tests). Every mod with events gets the log object
  (`Events.needsLog`: own objects too). Rechecked in game after the merge (props probe, MGE probe): same results.
- **Frame 0** (start layouts) at `match_begin`: shown while turn 1 is planned, exact in saved replays (section 3).
  Only R before the first Space shows them at 0,0,0 (sides 0); with many dynamic objects that may crash as props did
  (`Driver.FIRST_FRAME`); mod makers choose (frame-0 dynamics allowed). Later frames from `draw2d`.
- **Back from a replay** (E, `Driver.draw`'s `wasReplay`): the set rewinds to its state at that frame (snapshots):
  waiting fires, repeats and running actions go on as in the fight; conditions true then count as seen. Past the
  recorded frames script-changed objects are at 0,0,0 / sides 0 (measured): those get their latest event result set
  again (`Events.repair`; dynamics: place only, speed lost). No readable log (an older mod): a new seed, events run
  to the frame without acting. A fresh fight (`match_begin`) rolls again.
- A draw that skips frames fires late; the replay keeps what happened (fights only).

**Targets, in build order:**
1. **Mod objects (built):** set on their id. An object with events isn't a pool member (`Playable.realObjects` /
   builder skip it): no copy to move, one member fewer. Joint-linked: `vel` / `spin` only (moving one part of a
   jointed set fights the joint; untested).
2. **Atmo statics (built):** plain shapes only (`Events.atmoStatics`: not models, random, animated, parented or
   parent ones). A move sets the state; `onMove` moves the collider (`Pool.moveTo`: the grid re-files it, serving
   pool objects are placed again) and the drawn item (`Drawer.changed`: the draw cache is kept only without props
   and is rebuilt on a change). Props' flights don't hit event-moved statics (left out of the flight world: no past
   places needed when replays re-fly).
   - **Fire log:** replays record nothing of the atmo, so a hidden static (`#atmoplay log`, first free static id)
     carries the fight: z = park - seed (1..1048575) at match_begin; each frame a triggered event fires (enter,
     touch, inside, points, dismember), x = (frame+1)*8 + chunk, y = a 23-bit mask of the fired ones. Whole
     numbers below 2^24: exact in EOBJ's float32. 8 chunks: 184 triggered events at most; one chunk written per
     frame, others wait for the next frames (fight and replay alike). `at` / `after` events follow from the seed.
   - Rolls: a Park-Miller stream per event from the seed and its place (same on every computer).
   - Replays (`Events.watch`, pre_draw / enter_frame) step a frame at a time from the log; snapshots (last 16
     frames, then every 25th) for rewinds; a record seen late rewinds to before it. Chase / Face follow the
     replayed players. No readable log: file places. Back to the fight: later records dropped, conditions re-armed.
   - Measured (`tools/atmo_statics_probe.lua`, 2026-12-08, drawn mod): seed and the frame-100 record read back
     exactly, uncached and cached; random `every` moves and the triggered slab match the fight within a frame (the
     probe samples fights before Atmo Play's draw2d step); Face within 0.007 (the replayed players).
3. **Props (built):** "Prop events" below.

Sizes are floored at 0.0001 when set (a range through 0 could roll 0: zero sides crash physics).

**MGE** (`utils/events.lua`, `ui/editor_events.lua`, `ui/event_editor.lua`, `ui/event_view.lua`): Objects and Atmo
lists, Atmo Play tab, Events group (Atmo list: props every Do with Collision on, plain statics place kinds; others a
note): a list; an editor overlay and a world view edit (layout: "When +
Do" below). One object selected: the picked place event's result is a ghost (file state through the events in fire
order, physics not counted) the gizmo edits: Move for `pos` / `move`, Rotate `rot`, Scale `sides`, other tools none
(`Gizmo.previewTarget`, chained after Generate's). Add: one object gets `pos` where its events leave it, several
`move` 0. Nothing selected: a note, Select the ones with events. Several with the same events edit together;
different: Clear all. Unreadable parts kept and shown. Test fights run them from frame 1 (editing at frame 0 shows
the file's layout), any mod. Save writes a drawn-only header when only events need one (`Atmo.bundledText`).
`Format.isOwnLine` excludes the events line (the builder kept dropping it).
Atmo static events: Save writes the fire log (`Playable.withLog`; playable mods' pool plan takes the same id,
`plan.log`); opening a mod frees its id. Test fights copy the moving colliders; their ghosts follow the state
(`Playable.movedGhost`).

### Prop events (built)

An event on a prop acts on a real object: the prop's pool object, taken for it when it flies drawn. Replays get the
result from the recorded pool object (section 3); the fire log tells them which prop each take is. Physics stay the
game's: real hits, Chase / Face on the real players.

- **Set:** prop events (Shoot too) are in the one set (`Events.atmoObjects`; `Events.useProps` wires `carry` /
  `hint` / `shootProp`). Its match_begin runs after the props' (`Dynamics.matchBegin`), so frame-0 events act on
  started props.
- **Fights** (`set.acting`: new fight frames only; catch-ups and rewinds act on nothing):
  - Carried: the event acts on its object (`object.carrier`), as on a mod dynamic object (Chase / Orbit / Bob by
    velocity, rot as an atmo rot line).
  - Drawn: `Dynamics.carry` takes a free pool object of its group at its pose and flight velocity, tag frame + 1.
  - Taken or carried, kept until the event's step ran (`e.shot` = frame + 1), then let go unless wanted: letting go
    reads the game's state, as the replay does (letting go in the same step read our own setters: a Bob's prop hung
    where its replay fell, probe 2026-12-08).
  - Ongoing actions hold the object while they run (`prop.eventHeld`, set by the set's runs); not released, not
    evicted; then the shot rule.
  - Pool full: the group's carried prop farthest from the players is let go (any tier). All held by actions: a miss
    (`propMisses`, `lastPropMiss`); it still counts as fired (`after` chains, replays agree).
- **Replays** act on nothing. The set steps from the seed and records; each prop fire or action step leaves a hint
  (prop, tag, where: a Place's spot, a Move from the prop, else the prop). `Dynamics.observe` gives each hinted prop
  the nearest take of its group first, at any distance; a teleported carrier is seen `jumped`, released and taken
  again by its hint. Hints wait `HINT_KEEP` 10 frames. Rewinds rebuild from take / release events; hints only steer
  new takes. Shoot makes new props instead (below).
- **Sizes:** props with a Size event (`prop.resizes`) keep their object's size when let go (fights: read before
  parking; replays: as last seen carried); size changes are kept by frame for rebuilds; drawn item, grid reach and
  flight body follow.
- **Rule:** events need a prop that joins the pool (Collision on); without it, the panel's note. Carried props are
  real: they hit players (as every carried prop).
- **Costs:** a carried prop writes ~310 B a frame to the replay (section 3); one held pool object per running action.
- **MGE:** props take every Do and Touch on themselves; Add places it where it is; Shoot's Ammo row picks a prop. Test
  fights put props in the one set (`Playable.dynamicsState`); a resized drawn prop's ghost has its size.
  Save writes the log for any atmo events (`Events.needsLog`: MGE and the builder).
- **Rejected:** acting on drawn flights and redoing it in the replay's sim: replayed players are up to ~0.007 off
  (probe), colliding props amplify it, and `move` / `vel` would apply twice after a rebuild.
- **Tested offline:** carry, eviction, miss, holds, hints (a far Place, two takes in a frame, expiry), sizes, and a
  fight vs its replay fed only the recorded objects and the log (same places and sizes, no misses).
- **In game** (`tools/atmo_props_probe.lua`, 2026-12-08, uncached): seed and record read back, 0 replay misses, 0
  event misses. First run: Bob's end off 0.34 (fixed: kept for the event's step). Rerun: Place, random Speed, Bob
  250 frames all within 0.035 at the same frame; Size + Spin within a frame (0.029; its size switch one frame apart).

### When + Do (built)
Events are unreleased: the format changes freely. Fixed actions only (user): no mod Lua, Atmo Play would run
code from downloaded mods. An event = **When** + **Do**.
- **When** (the checks of `events/template.lua`'s checkpoints):
  - `at` F; `every` N from F, K times or without end (each repeat rolled).
  - Player in area (`PLAYER_POS`): a player's (any / 1 / 2) joints inside an area, at least J (template:
    `MIN_CHECKPOINT_JOINTS`). Area: a box given by numbers (world, not turned), as the template's checkpoints:
    mod objects are solid, nothing gets inside them.
  - Object in area (`ITEM_POS`: ball in goal), same boxes.
  - Touch: a player's body within the object's shape plus a margin (`Colliders.distance`). The engine's own
    `trig_mask` / `trig_id` / `trig_action` + `mod_trigger` (template's `*_TRIGGER`): touch-based and of little use
    on their own (user); they act without Atmo Play too. Their most useful native effect is likely a win: a
    possible later Do (open).
  - Points / dismembers at least X (`PLAYER_POINTS`, `*_DISMEMBERS`).
  - After event k (`dependsCheckpoints`): chains.
  - Once, or each time (re-armed when it stops being true); a wait (+/-) before Do.
  - Checked once per new frame in `draw2d` (between steps: replays record those exactly, section 3), fights only;
    replays check nothing (the setters are recorded). Template checks in `pre_draw` once per frame too.
- **Do:** instant: pos, move, rot, sides, vel, spin. Ongoing for D frames, stepped by frames passed (skipped draws):
  Chase (nearest / 1 / 2, body part, speed; statics step pos, dynamics get vel), Face (turn toward a player),
  Orbit (around a point or player: radius, speed, axis), Bob (back and forth: direction, distance, period).
- **Probed:** ongoing actions replay exactly; each updating frame costs ~310 bytes per dynamic and per set
  object in the replay (section 3).
- **Update rate** (user): one per mod, "update every N frames" (default 1), shared by all ongoing actions so
  their frames coalesce; MGE shows the estimated replay growth a fight.
- **Built** (`atmoplay/events.lua`, grammar in its header comment): `<when> [each] [wait W] <do>`, e.g.
  `at 10 every 20~30 x3 move 0 0 1`, `enter p1 box 1 0 0.5 2 2 1 3 each wait 5 chase near head 4 for 200`. Header
  `eventrate=N` (1 not written). Frames roll at the fight's start, values each fire. One ongoing action an object
  (a new one replaces it); steps on multiples of the rate, by the frames passed. Statics chase by place, dynamics by
  velocity; orbit keeps radius and height; bob is a cosine swing; face turns about z (x axis at the target). Touch:
  a body's center within its mean half side + 0.05 of the shape. Back from a replay / rewound: see Applying (the set's
  state at that frame). `until` dropped 2026-12-08 (`xK` or no end). Errors stop the events, not the mod.
- **MGE UI** (user: the panel lists, an overlay edits; fitting the editor into the 10 rows was a bad idea):
  - Panel: header; actions (Add, < page >); 8 event lines (`P2 enters area each > Chase P1 Head 4`): click picks
    (ghost + gizmo), pencil opens the editor, trash removes (later `after K` renumbered).
  - Editor (`eventsOverlay`, 11 lines): When (7 buttons) and its rows (Frame / Repeat; Player + joints / reach;
    Area at / Size; Object: This one, or a world pick that closes the editor for the click); Fires (Once / Each
    time, wait +/-); Do (6 + 4 buttons, ones the objects can't take dimmed with the reason); values (x y z +/-;
    Toward + Part (a list on top, `eventsListOverlay`) + speed; Around; Swing); For +/-; In the world, < Prev,
    Next >, Close. Edits a copy written when it closes (Close / Esc: one undo step, typed fields included); Enter
    rebuilds it next frame. Items are `AP.parse` specs, written back by `Events.formatSpec` (fields it doesn't
    show kept). When changes start its settings fresh (once / each, wait and the area stay among
    triggers); a new area: 2 a side around where the object is then. Do changes start from the object's state then.
  - World view (In the world; the Align view's pattern: window hidden, clicks off, `Gizmo.targetOverride`,
    `Highlight.placement`): bar with Area (cyan; Move / Scale) | Result (orange; Place / Move / Turn / Size's
    tool, one object), Done / Esc back to the editor.
- **Rate in MGE:** nothing selected shows Update every N frames and the estimate (frames / rate x (objects with
  ongoing actions + dynamics in the world) x 310 B). Kept in `parsed.playable.eventrate` (undo, restarts); Save
  writes it in either header; a drawn mod's header is read too (`ModData.loadedHeader`).
- **Tested in game** (`tools/events_demo_probe.lua`, results read from the fight's autosaved replay): every When
  and Do fired at the expected frames: repeats, random rolls per fire, After chains with waits, Touch (each), Points,
  Dismember (the mod's `dismemberthreshold` read), Object in on object shapes: sphere (first side = radius), pill
  (sides = radius, length). Rate 2: ongoing actions write only on even frames. Static orbit kept radius and
  height exactly, Bob stayed on its curve, Face pointed exactly at the head, static Chase moved 2.39 of 2.40 for its
  speed. A dynamic Chase keeps driving into the player it reached. Events run on through the 100 frames the game
  plays after the match (the saved replay stops at the match's end).
- **Shoot, Face's side (user):** `face WHO [part] [SIDE] [tilt]` turns that side toward them: about z, or with
  `tilt` straight at them (the smallest turn from its start, so it doesn't roll; z / -z need tilt). Turret demo: the
  ball left the gun's side toward uke at the set speed (autosave read); tilt checked in game by the user;
  `shoot #gun [side] SPEED` puts the object just off the gun's side (its extent + the shot's + 0.05) as the gun is
  turned now, speed along it, spin 0: an instant change (two recorded setters). Dynamic, not joint-linked. A turret:
  gun `0 face near head y`, ball `40 every 40 shoot #22 y 8` (events demo 22 / 23). Editor: Do's second row has
  Shoot; From (the gun: a world pick, not itself) + side buttons; Speed +/-. Face: Tilt on the Toward row, side
  buttons on the Part row (z / -z dimmed without Tilt).
- **Atmo props in MGE:** Atmo list > Atmo Play > Events, the same list / editor / world view: `events` key on
  the atmo object (props copied per undo step: set in place; undo reloads when props' events differ); Shoot's Ammo
  row: a world pick among atmo objects (props only; itself: none), This one clears it, a name no prop has warns;
  an unnamed pick gets the first free `mge_N`. Note: a prop without Collision. Reindex renumbers its gun.
- **Atmo props shoot (user, 2026-12-08):** `shoot #gun [side] SPEED [ammo NAME]` on a prop makes a new prop, a
  copy of the ammo (the prop NAME, default itself: its look and atmo size), at the muzzle flying from the fire's
  frame (`Dynamics.shoot`, index `SHOT_INDEX` + n, drawn as its ammo's item; MGE: its ammo's ghost). Near players a
  pool object takes it as any prop. Replays make the same shot from the log (same fire, frame and roll, the gun as
  the replay has it); a rewind firing again makes nothing (id = event:fire). A shot due later waits
  (`pendingShots`) and joins at its frame inside `fly`; one fired late steps alone to the props' frame. Rebuilds
  replay `shot` / `unshot` events. `MAX_SHOTS` 16 an event: the oldest not carried goes. Pool room: each Shoot
  adds one object to its ammo's group (`Events.shotRoom`, `Pool.plan`'s `extra`). Misses (`shotMisses`,
  `lastShotMiss`): no gun, no prop of that name. Replaced the magazine rule (the nearest free prop of its kind
  within 4 of the gun, launched by a pool object for a step): in a small scene every prop near the players was
  carried, so no pool object and no bullet were free and nothing flew (watch probe, 2026-12-08).
  Probe `tools/shot_watch_probe.lua` (chat: each fire, live shots, misses).
- **Rules:** every due event fires in its frame; `wait` / `each` after a frame aren't read; `x0` = no limit;
  repairs after a replay put back the latest results, else the object's state before the events' first change, else the file's place and size (a saved replay's fight). MGE: trashing an event
  hands its When to the ones after it (waits added); Reindex / joint links renumber `#N` in events; undo reloads
  when events lines or the rate differ; a rate change counts as unsaved; the editor writes before a world pick and
  reads again after; it writes to its own objects (by selKey); undo waits while it shows. One test for an events
  line (`Format.eventsText`): Atmo Play, the builder and MGE agree; blank = none.
- **Cached replays** (`tools/events_cache_probe.lua`, 2026-12-07): event-moved objects (dynamic Bob, Orbit,
  Place / Move, Speed; static Bob) show where the fight had them, uncached exactly, cached within one frame's motion
  (the probe compared cached frame k+1 with the fight's k: cached frame k holds frame k). No replaycache 0 for
  events (props keep `Dynamics.CACHE_OFF`).
- **Enters on a mod object never fired:** mod objects are solid, joints can't get inside (measured); Object in
  only worked between statics (they don't collide). So Enters / Object in take `box X Y Z SX SY SZ` (user: option
  1); `#area` only stays for Touch. Demo redone with boxes (drawn by the probe).

## Open

- **In game, 2026-12-08:** events demo with box areas (`tools/events_demo_probe.lua`): every label right (user).
  Shots (`tools/atmo_shoot_probe.lua`, and 4 bullets in `tools/mge_events_probe.lua`'s MGE fight): every replay
  point on the fight's path (halfway between two fight samples: the fight is sampled before Atmo Play's step and
  draws can take two frames, so the probes' 0.05 frame-by-frame check reads ~0.07 at 12 m/s); a launch shows one
  frame later now and then; 0 replay misses in MGE (the magazine rule, since replaced: spawned shots not yet
  checked in game).
- **MGE test fight measured** (`tools/mge_events_probe.lua`, 2026-12-08: starts MGE on its mod, applies, one fight,
  uncached replay): working copy with pools and the log (#49); a solid door's pool object followed its move (z 1 ->
  2.5) and stood on the players' hands (user: solid at its new place); door and four prop events (Place, random Speed, Bob, Size + Spin) same as the fight within a frame; 0 replay
  misses, 0 event misses.
- Events: "one of several" choices; joint-linked moves (probe).
- Stacks under gravity -30 sink (8 rounds don't hold; -9.82 holds).
- Fast props pass thin walls (no sweep); drawn props never meet carried ones or players.
- Per-prop flight range (whose option) undecided.
- End-of-match freeze with 768 props (~1.3 s, game's own work, not our calls or GC); unexplained.

## Future: jointed atmo assemblies

Doors, lamps, chains as pooled parts + joints placed at rest. Probe first: do joints survive moving every part
together? Costs: a dynamic id per part, one pool per design, given back only at rest, a new atmo kind in MGE.
