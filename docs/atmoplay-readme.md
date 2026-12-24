# Atmo Play

Plays **playable atmo mods**: maps far bigger than the 256 objects a mod can hold, made solid. A playable
mod carries its atmo (thousands of objects, only drawn) together with a pool of hidden objects; Atmo Play
moves that pool onto the atmo objects next to each player, every frame of a fight.

Atmo objects that aren't static are **props**: pushable crates and the like. A second, smaller pool of
dynamic objects carries the props near the players (and near the mod's own moving objects); a carried prop
shows the game's move predictions like any dynamic object.

Mods made with MGE keep their atmo inside the mod file even when it isn't playable (**drawn mods**): Atmo
Play draws those too, without making anything solid.

## Use

1. Unzip into `data/script` (you get `data/script/ap/`). Older versions were in `data/script/atmoplay/`: move your
   `videos/` folders and `atmoplay.cfg` (your settings) to the new folder, then delete the old one.
2. `/ls ap/ap.lua`. It runs until the game closes or you quit it in its window; opening the menu
   or loading other scripts doesn't stop it.
3. `/lm` a playable mod: its atmo is drawn and the map is solid. A drawn mod: its atmo is drawn.
4. Loading a normal mod gives you your own atmo back.

Atmo Play's window has everything you set (drag it by its bar). F1 hides and shows it, its cross quits
Atmo Play and gives you your own atmo back:

- **Detail**: how props move while no pool object carries them, for your computer. Low flies them as
  spheres (the least work), Medium (default) with their real shapes, High with real shapes that also hit each
  other (the most work). Used from the next fight.
- **Ghosts**: the flying props' move predictions while a turn waits (like the game's ghosts). Off saves their
  work on maps with many thrust props.
- **Distant**: what moving props do far from every player. Move (default): they keep moving. Pause: they
  wait where they are until someone comes near: less work on big maps. Neither starts a prop: ones the
  map's maker didn't set Active stay still until something reaches them.
  Used from the next fight; replays pause the same props at the same frames.
- **Max draws**: at most 5000 / 2000 / 1000 / 512 (default) shapes a frame: the mod's objects on screen count
  first, the atmo gets the rest, the nearest. Lower keeps big
  maps' fps steady; low graphics settings can show more.
- **Shade**: On / Off (default). A light fade of atmo shapes with distance from the camera, so walls and boxes of
  one color stay apart where the game's lighting makes them look flat.
- **Video**: On (default), a mod's video screens play from when it loads, as its maker set them (which, looping,
  the one heard). Off: none play or load, the screens stay black. Sound uses the game's music player, so it
  replaces your music and needs music volume above 0 (**Music** below). Far or small screens show a smaller
  picture (it looks the same there and loads faster), and when loading takes too long every video goes a size
  down. Loading another atmo stops the screens and their sound. Keep the `atmoplay/video` folder: frames are
  written there while it plays. A mod shared without its
  video (the video folders apart, no size limit): put each folder in `data/script/ap/videos/<name>/`.
  Videos need Toribash 5.78: on 5.76 the screens stay black and silent.
- **Music**: the game's music volume (the same as in its Settings), which videos play their sound at.

Your choices (and where the window is) are kept in `atmoplay.cfg`. Atmo Play stays quiet in the chat:
it only speaks up when something goes wrong or you need to load the mod again.

## Replays

The game records every move of the pools in the replay, so replays collide the way the fight did by
themselves, with seeking. Atmo Play only draws the atmo in them (and the props where they are): without it
a replay still plays right, with the solid parts near the players shown grey instead of the map.

- Atmo Play moves nothing in replays. A replay of a fight that wasn't finished (R in the middle of a
  fight, or a replay saved then) plays the moves made so far; the frames after them, which nobody played,
  have no pools: tori fall through the map there.
- A mod with props turns the replay cache off while it's loaded (cached replays misplace the props); your
  setting comes back when another mod loads, or when Atmo Play next starts if the game closed first.

## Making playable mods

With MGE (Mod Group Editor): turn **Collision** on for the atmo objects that should be solid, then Save: the
mod is playable. Fights in the editor are solid the same way. While MGE is open, Atmo Play leaves playable
mods to it. Playable mods made with older versions play as before.

The mod's own static objects stay in it, so the mod still works without Atmo Play. With Atmo Play they
join the pool too: they're hidden in fights and drawn as atmo.

**Events** (MGE's Objects and Atmo lists, Atmo Play tab): a mod's objects, plain atmo shapes and props move,
turn, resize, get pushed, chase or face a player, circle, swing or get shot out of another object, at given frames
or when something happens (a player enters an area or touches an object, points, dismembers). A prop's Shoot fires
new copies of a prop (itself or one you pick), up to 16 at a time per event. Random ranges make each game play
differently. Only with Atmo Play; replays show the mod's objects' events without it.

What an atmo object needs to play, set on MGE's Atmo list (Core tab):
- **Collision** (Atmo Play tab, Props): **Player** makes it solid near players, **Objects** near the mod's
  moving objects and props (flying props hit it). Both off (the default): only drawn.
- **Static** (Flags): solid and still. Static off makes it a prop.
- **Friction, Hardness, Bounce, Weapon / Nogrip**: each combination gets pool objects of its own, written
  with those values (the game can't change them on a pool object in a way replays keep). Maps where most
  objects share their values (the usual case) lose nothing; many different values split the pool.
- **Mass** (props): a prop's weight, written on its pool objects the same way.
- **Visible: Hidden**: solid but not drawn (invisible walls).

## Limits

- A viewer needs the playable mod file; it isn't on the game's server.
- Single player and replays only: online play isn't supported.
- Solid are boxes, spheres and capsules. Custom models, random (`count`, `rpos`, `rsize`), animated and
  parented atmo objects are only drawn.
- Props: at most 48 dynamic objects in a mod (the game's limit for dynamic objects with move predictions),
  shared with the mod's own. When more props are wanted than there are objects, the ones nearest a player
  come first; others wait or are stopped where they are. Very light props (much lighter than a tori's body
  parts) make the physics jumpy.
