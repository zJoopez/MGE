# Object joints (env_obj_joint) at an angle

Code: `utils/joint_poses.lua` (poses, locks), `utils/joint_balls.lua` (helper balls), `utils/joints.lua`
(`axisInWorld`, `isLocked`, `axisOf`), `Transforms.finishTransform`. Tests: `test_joints.lua`.

## Game facts (measured, `tools/objjoint_probe.lua`, three runs, 2026-12-14)

- **Axis line:** a dynamic object takes it in its own frame (the game turns it with the object's rot), a static one as a
  world direction. Two dynamic objects turned alike hold and turn about the turned axis with the line left alone; with
  the line turned too the axis is off by the turn again (30 degrees at 30).
- **Ends that disagree** (a turned dynamic on a static, one of two turned) are pulled into line from the first frame.
- **Anchor** (`pos`) is a world position either way. **Limits** count from the pose the mod loads.
- **Locks:** no `range` line or equal limits. They hold at any angle, on statics too, with no axis line, or with one
  both ends agree about. Open limits without an axis line: a hinge about x.
- **Helper ball:** a dynamic ball in the object's middle, locked to it (range 0 0, axis: the line both poses share),
  carrying the hinge: axis off 0 degrees at 30 and tilted, with a motor, overlapping objects too.
- **Ball at the static instead** (turned like the door, locked to the static; `tools/helperside_probe.lua`, 2026-12-15,
  no gravity, motor): holds too, but no better. Door spin at f50 vs unturned 51.6: in the door 55.4 (the third of the
  mass at its middle: ~7% for a door, up to a third for a wheel turning about its middle), at the static 52.4. Axis
  off at 30 40 50: in the door 0.7 degrees, at the static 4.6; that ball drifts ~0.07. Both give twice the
  unturned's gap at the pin (0.13 vs 0.07: two joints). Kept in the door.
- The game caches a mod by the text after /lm: a probe needs a new file name each run.
- **Axis length** (`tools/axislen_probe.lua`, `axisgrav_probe.lua`, 2026-12-15): scales how hard the hinge line is
  held, nothing else. 10-30 hold stiffer than 1; 40+ overshoot under load and fling the object, which then hovers
  away (farther for bigger numbers). Not worth a warning in MGE (user).

## Design

- **Rotate** (gizmo, Rot row): the axis line turns only with a static end. Then `JointPoses.settle`, for every joint
  of the turned objects whose ends disagree, also ones that pulled before (90 in two steps swaps):
  1. Locks get an axis both ends share.
  2. Hinges: a pose the object looks the same in (box: 24, sides swapped; ball: any; pill: about its length), through
     everything joined to it. Not for models, events or thrust along own axes.
  3. Else, with the joint's helper on (Joints > Other > Helper, `#mge helper` in the data, off by default), a ball
     holds it whenever the file is written. Off: the game pulls it straight (not said: the user's call).
- **Helper:** greyed for locks and two static ends. The ball stands in for the dynamic end, of two the second unless
  the first saves a ball (Ball end). Off by
  default so hidden ids are only used when asked (user, 2026-12-15). The header's counts include the balls and locks;
  the Objects and Joints lists show their ids in amber (`JointBalls.reserved`), not clickable.
- **Balls live only in the file:** `JointBalls.expand` in `FileHandler.writeParser` adds `#mge ball <mass>` objects and
  `#mge lock` joints, `restore` in `parseLines` folds them back (owner by the lock, so renumbered objects are fine).
  The ball takes a third of the object's mass; the marker keeps the mass as typed. Color alpha 0, inside the object.
  One ball for several hinges of an object with the same other pose (compared as turns, not rot text; statics are
  all one pose).
- **Ball end:** of two dynamic ends either can take the ball (posed like the other). `JointBalls.plan` starts from the
  second for each and moves joints to a shared ball only while that saves balls: a hub joined to N wheels posed alike
  takes 1, whatever the joints' order; a wheel that needs its own ball anyway keeps the hub's joint too. The axis line
  means the first end's reading (world axis R1 a); a ball in the first end is written with the line in the second's
  frame (R2^T R1 a, length kept) and `#mge axis <own line or ->` after the helper's line, which `restore` puts back.
  Measured (`tools/ballend_probe.lua`, 2026-12-16; axle: body 0.3, two box wheels 0.1 written turned 90,
  no gravity, motor, push on one wheel at f200), reference / ball per wheel / one ball in the body:
  - Both hold: axis off 0 / 0.1 degrees, no gap before the push; 30 40 50 the same as unturned.
  - The ball's object spins easier (a third of its mass to the middle). Body counter-turn at f50: 40.0 / 31.6 / 50.4;
    wheels 1.0: 77.6 / 74.1 / 85.5. Wheel spin at f50 within 2% (the motor's speed caps it).
  - Push give at the pins: 0.017 / 0.025 / 0.027; wheels 1.0: 0.044 / 0.059 / 0.064; wide axle (pins 1.55 from the
    body's middle): 0.017 / 0.026 / 0.037. The lock's give: under 1 degree in every case.
- `range 4 -4` didn't stop the motor's wheels: they turned 612 degrees in 300 frames (not understood).
- **Ids** from the top (object 48, joint 24 down). Balls are in the world, not the data, so their object ids aren't
  offered as free; `Joints.freeIds` keeps back their joints. `Playable.poolPlan` / `text` expand first: the pool takes
  every free id. No id left: no ball, MGE says the joint will pull.
- Known: a live mass edit on a held object counts in full until the next reload.
