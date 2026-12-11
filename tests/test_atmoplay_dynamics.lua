-- atmoplay/dynamics.lua (props, proof of concept), plus the parts of format.lua and colliders.lua it adds:
-- props apart from static colliders, the dynamic pool's markers, taking / releasing in fights, watching
-- replays, rebuilding from events. The engine is a small fake world (objects and two players' body parts)
local T = ...
local Format = ATMOPLAY.Format
local Colliders = ATMOPLAY.Colliders
local Dynamics = ATMOPLAY.Dynamics

---------------------------------------------------------------------------------------------------- fake world

local world -- objects[id] = { pos, rot, lin, ang, sides, mass, bounce }, players[p] = point
local calls

local function stubEngine()
    world = { objects = {}, players = { { 0, 0, 1 }, { 50, 50, 1 } } }
    calls = {}
    BODYPARTS = { HEAD = 0 }
    get_world_state = function() return { num_players = 2 } end
    get_body_info = function(player, _)
        local p = world.players[player + 1]
        return { pos = { x = p[1], y = p[2], z = p[3] } }
    end
    local function obj(id)
        world.objects[id] = world.objects[id] or { pos = { 0, 0, 0 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 1 }
        return world.objects[id]
    end
    get_obj_pos = function(id) local o = obj(id) return o.pos[1], o.pos[2], o.pos[3] end
    get_obj_rot = function(id) return obj(id).rot or { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0 } end
    get_obj_linear_vel = function(id) local v = obj(id).lin return v[1], v[2], v[3] end
    get_obj_angular_vel = function(id) local v = obj(id).ang return v[1], v[2], v[3] end
    get_obj_mass = function(id) return obj(id).mass end
    get_obj_bounce = function() return 0.1 end
    set_obj_pos = function(id, x, y, z) obj(id).pos = { x, y, z }; calls[#calls + 1] = "pos " .. id end
    set_obj_rot_m = function(id, m) obj(id).rot = m end
    set_obj_sides = function(id, x, y, z) obj(id).sides = { x, y, z }; calls[#calls + 1] = "sides " .. id end
    get_obj_sides = function(id) local v = obj(id).sides or { 1, 1, 1 } return v[1], v[2], v[3] end
    get_obj_shape = function() return 1 end -- every object a box
    set_obj_color = function(id, r, g, b, a) obj(id).color = { r, g, b, a } end
    set_obj_flag = function(id, flag) obj(id).flag = flag end
    get_body_linear_vel = function() return 0, 0, 0 end -- players stand still
    set_obj_linear_vel = function(id, x, y, z) obj(id).lin = { x, y, z } end
    set_obj_angular_vel = function(id, x, y, z) obj(id).ang = { x, y, z } end
    set_obj_mass = function(id, m) obj(id).mass = m; calls[#calls + 1] = "mass " .. id end
    set_obj_bounce = function() end
    set_obj_force = function(id, x, y, z) obj(id).force = { x, y, z }; calls[#calls + 1] = "force " .. id end
end

local ATMO = [[
env_obj floor
   collide 1 1
   shape box
   pos 0 0 0
   sides 20 20 1
   flag 8
env_obj crateA
   collide 1 1
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   color 0.2 0.4 0.6 1
   flag 0
env_obj crateB
   collide 1 1
   shape box
   pos 1.5 0 1
   sides 0.4 0.4 0.4
   flag 0
env_obj far
   collide 1 1
   shape box
   pos 30 30 1
   sides 0.4 0.4 0.4
   flag 0
env_obj plain
   collide 1 1
   shape box
   pos 5 5 5]]

local function setup(poolSize)
    stubEngine()
    local colliders, stats, props = Colliders.build(T.lines(ATMO))
    local objects = {}
    for i = 1, poolSize do objects[i] = { id = i, shape = "box" } end
    local s = Dynamics.new(objects, props, { dradius = 2, fromFrame = 0 }) -- the rules, not the timing (FIRST_FRAME: own test)
    -- the pool parked, as the file puts it
    for i = 1, poolSize do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    return s, colliders, stats, props
end

local function carried(s)
    local names = {}
    for _, e in ipairs(s.entries) do names[#names + 1] = e.prop and e.prop.name or "-" end
    return table.concat(names, " ")
end

---------------------------------------------------------------------------------------------------- format, colliders

T.test("props: a flag without the static bit, apart from the static colliders", function()
    local _, colliders, stats, props = setup(2)
    T.eq(#colliders, 2, "floor and plain (no flag line) are static colliders")
    T.eq(#props, 3, "three props")
    T.eq(stats.props, 3, "counted")
    T.eq(props[1].name, "crateA", "atmo order")
    T.eq(props[1].mass, nil, "no mass line (a prop's mass makes its own group: see the mass test)")
    T.ok(Colliders.isDynamicFlag("0") and Colliders.isDynamicFlag("4"), "flags without 8")
    T.ok(not Colliders.isDynamicFlag("8") and not Colliders.isDynamicFlag("12") and not Colliders.isDynamicFlag(nil),
        "static flags and no flag")
end)

T.test("format: dynamic pool and parking platform markers, dradius", function()
    local h = Format.parseHeader(Format.headerLine({ rule = 1, radius = 4, dradius = 2.5 }))
    T.eq(h.dradius, 2.5, "dradius round trip")
    local lines = T.lines([[
env_obj 1
   #atmoplay dynamic
   shape box
   flag 0
env_obj 2
   shape sphere
   friction 5
   #atmoplay dynamic
env_obj 3
   shape box
env_obj 49
   #atmoplay park
   shape box
env_obj 50
   #atmoplay pool
   shape box
#atmoplay v2 rule=1 radius=4 dradius=2
#@ env_obj a]])
    local file = Format.read(lines)
    T.eq(#file.dynamic, 2, "two dynamic pool objects")
    T.eq(file.dynamic[2].shape, "sphere", "shape")
    T.eq(file.dynamic[2].friction, "5", "friction")
    T.eq(file.park, 49, "park id")
    T.eq(#file.pool, 1, "the static pool apart")
    local split = Format.split(lines)
    T.eq(table.concat(split.pool, ","), "1,2,49,50", "every marked block leaves the mod's lines")
    T.ok(T.find(split.lines, "env_obj 3"), "the mod's own object stays")
    T.ok(not T.find(split.lines, "env_obj 49"), "the park block left")
end)

---------------------------------------------------------------------------------------------------- fights

T.test("fight: props near a player are taken, a far one isn't", function()
    local s = setup(3)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA crateB -", "nearest first; the far crate stays")
    T.near(world.objects[0].pos[1], 1, 1e-9, "object 0 at crateA")
    T.eq(world.objects[0].mass, 1, "no mass line: the object's own")
    T.near(world.objects[0].sides[1], 0.4, 1e-9, "the crate's size")
    T.eq(world.objects[0].flag, nil, "crateA: flag 0, as the pool object is written: no call")
    T.eq(world.objects[1].flag, nil, "crateB: flag 0 as well")
    T.eq(#s.events, 2, "two takes")
    T.eq(s.events[1].frame, 0, "match_begin's moves are tagged frame 0")
    local centers = Dynamics.centers(s)
    T.eq(#centers, 2, "carried props for the static pool")
end)

T.test("fight: release only when unwanted, at rest and untouched; free from the next frame", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA", "taken")
    -- the player walks away, the crate still moving
    world.players[1] = { 20, 0, 1 }
    world.objects[0].lin = { 1, 0, 0 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "crateA", "moving: kept")
    -- at rest, pushed to 1.2
    world.objects[0].lin = { 0, 0, 0 }
    world.objects[0].pos = { 1.2, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "-", "released")
    T.near(s.props[1].pos[1], 1.2, 1e-9, "the prop stays where it was pushed")
    T.ok(math.abs(world.objects[0].pos[3] - Dynamics.PARK_Z) < Dynamics.PARKED, "object parked (above the map)")
    -- the player near crateB now: the freed object takes it on a later frame, not the release frame
    world.players[1] = { 1.5, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 3 })
    T.eq(carried(s), "crateB", "taken next frame")
end)

T.test("fight: a body part near a resting crate keeps it", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    world.players[2] = { 1, 0, 1.2 } -- the other player standing on it, out of reach of player 1's center
    world.players[1] = { 20, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "crateA", "wanted by player 2 anyway")
    world.players[2] = { 1, 0, 3.6 } -- above: out of reach and not touching
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "-", "released once nothing is near")
end)

T.test("default timing: no takes before frame 1; replays watch, past the fight's frames too", function()
    local s = setup(1)
    s.fromFrame = ATMOPLAY.Driver.FIRST_FRAME -- as Dynamics.new sets it without the tests' 0
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    Dynamics.draw(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "-", "frame 0: nothing taken (an R now replays nothing moved)")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "crateA", "frame 1: taken")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 5 })
    -- R (no match_begin): every frame is watched, the unplayed ones after the fight's too (no tail)
    world.players[1] = { 20, 0, 1 }
    local n = #calls
    for f = 0, 12 do Dynamics.draw(s, { replay_mode = 1, match_frame = f }) end
    T.eq(#calls, n, "an R replay sets nothing")
    T.eq(carried(s), "crateA", "nothing released by a rule: the object is watched")
    -- an opened replay (match_begin in a replay): all recorded, never stepped
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    world.players[1] = { 1, 0, 1 }
    n = #calls
    for f = 0, 10 do Dynamics.draw(s, { replay_mode = 1, match_frame = f }) end
    T.eq(#calls, n, "an opened replay sets nothing")
end)

---Calls of a kind ("sides", "mass", "pos") since index n, for object id
local function callsOf(kind, id, n)
    local count = 0
    for i = (n or 0) + 1, #calls do
        if calls[i] == kind .. " " .. id then count = count + 1 end
    end
    return count
end

T.test("a prop's mass: its own group, carried by a pool object written with that mass (no mass call)", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj light
   collide 1 1
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   flag 0
env_obj heavy
   collide 1 1
   shape box
   pos 1.5 0 1
   sides 0.4 0.4 0.4
   flag 0
   mass 30]]))
    T.eq(props[1].group, "box|", "no mass line")
    T.eq(props[2].group, "box|||||30", "its mass in its group (replays don't record set_obj_mass)")
    local objects = { { id = 1, shape = "box" }, { id = 2, shape = "box", mass = "30" } }
    local s = Dynamics.new(objects, props, { dradius = 2, fromFrame = 0 })
    for i = 1, 2 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    world.objects[1].mass = 30
    local n = #calls
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "light heavy", "each by its own group's object")
    T.eq(callsOf("mass", 1, n), 0, "the heavy one's object has the mass from the mod: no set_obj_mass")
    T.eq(Colliders.groupKey("box", { mass = "30" }), "box|", "a static object's mass doesn't count (it doesn't move)")
end)

T.test("a pool written at the props' size: taking and releasing resizes and re-masses nothing", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines(ATMO))
    -- as MGE writes it: crateA's size, parked at its own spot
    local objects = { { id = 1, shape = "box", sides = "0.4 0.4 0.4", pos = "-3 0 49999" } }
    local s = Dynamics.new(objects, props, { dradius = 2, fromFrame = 0 })
    world.objects[0] = { pos = { -3, 0, 49999 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, sides = { 0.4, 0.4, 0.4 }, mass = 0.3 }
    local n = #calls
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA", "taken")
    T.eq(callsOf("sides", 0, n), 0, "its size already: no set_obj_sides")
    T.eq(callsOf("mass", 0, n), 0, "no set_obj_mass")
    world.players[1] = { 20, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "-", "released")
    T.eq(callsOf("sides", 0, n), 0, "parked at its own size: still no resize")
    T.near(world.objects[0].pos[1], -3, 1e-9, "on its own spot (the file's pos)")
    -- crateB: another size
    world.players[1] = { 1.6, 0, 1 }
    world.objects[0].lin = { 0, 0, 0 }
    s.props[1].pos = { 30, 0, 1 } -- crateA out of reach
    n = #calls
    s.props[2].sides = { 0.6, 0.6, 0.6 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "crateB", "the other crate")
    T.eq(callsOf("sides", 0, n), 1, "resized once for it")
    world.players[1] = { 20, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 3 })
    T.eq(callsOf("sides", 0, n), 2, "and back to its own size when parked")
end)

T.test("a pool object of another size than its prop: resized for it, and back to its own when parked", function()
    local s = setup(1) -- pool objects without size lines: PARK_SIDE
    local n = #calls
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(callsOf("sides", 0, n), 1, "PARK_SIDE to the crate's size")
    world.players[1] = { 20, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(world.objects[0].sides[1], Dynamics.PARK_SIDE, "back to its own size")
end)

T.test("back in a fight from a replay: a carried prop in place and moving is left alone", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA", "taken")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 10 })
    world.objects[0].lin = { 1, 0, 0 } -- pushed
    Dynamics.draw(s, { replay_mode = 1, match_frame = 4 }) -- watched: the prop's pose from its object
    world.objects[0].pos = { world.objects[0].pos[1] + 0.2, 0, 1 } -- moved on since
    local n = #calls
    Dynamics.draw(s, { replay_mode = 0, match_frame = 5 }) -- an edit: the fight goes on from here
    T.eq(world.objects[0].lin[1], 1, "still moving: not stopped")
    T.eq(callsOf("pos", 0, n), 0, "not put back")
    T.near(s.props[1].pos[1], world.objects[0].pos[1], 1e-9, "the prop's pose follows its object")
end)

T.test("back in a fight from a replay: objects the game left at 0,0,0 are set again", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA crateB", "both taken")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 10 })
    -- R: the recorded frames, then the game puts everything a script touched at the origin
    Dynamics.draw(s, { replay_mode = 1, match_frame = 5 })
    for id = 0, 1 do world.objects[id].pos, world.objects[id].sides = { 0, 0, 0 }, { 9, 9, 9 } end
    Dynamics.draw(s, { replay_mode = 0, match_frame = 11 }) -- an edit there: the fight goes on
    for id = 0, 1 do
        local p = world.objects[id].pos
        T.ok(math.abs(p[1]) + math.abs(p[2]) + math.abs(p[3]) > 0.01, "object " .. id .. " off the origin")
        T.ok(world.objects[id].sides[1] < 9, "object " .. id .. " at a real size again")
    end
end)

T.test("fight: a crate that fell off the map is released", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    world.objects[0].pos = { 1, 0, -100 }
    world.objects[0].lin = { 0, 0, -30 }
    world.players[1] = { 1, 0, -100 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "-", "released though moving and touched")
end)

T.test("fight: a full pool lets a far moving prop go for a near waiting one: it flies on drawn", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crateA", "taken")
    -- crateA kicked away, still flying; crateB next to the player has no object
    world.objects[0].pos = { 10, 0, 1 }
    world.objects[0].lin = { 5, 0, 0 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "-", "crateA let go though moving")
    T.near(s.props[1].pos[1], 10, 1e-9, "where its object was")
    T.ok(s.props[1].flight ~= nil, "flying on drawn")
    T.nearList(s.props[1].flight.vel, { 5, 0, 0 }, 1e-9, "at its object's velocity")
    T.ok(math.abs(world.objects[0].pos[3] - Dynamics.PARK_Z) < Dynamics.PARKED, "its object parked (above the map)")
    T.eq(s.events[#s.events].kind, "release", "a release event: replays see the object park")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "crateB", "the near one gets the object the next frame")
    T.near(s.props[1].pos[1], 10 + 5 * ATMOPLAY.Flight.DT, 1e-9, "crateA flew one frame on")
end)

T.test("fight: a full pool keeps a moving prop about as near as the waiting one", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    -- crateA rolling just behind crateB: farther from the player, but by less than EVICT_MARGIN
    world.players[1] = { 3.6, 0, 1 }
    world.objects[0].pos = { 1.4, 0, 1 }
    world.objects[0].lin = { 1, 0, 0 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "crateA", "kept: no swapping back and forth")
    -- it rolls the other way, out of reach: frozen now
    world.objects[0].pos = { -5, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "-", "frozen")
end)

T.test("fight: the mod's own dynamic objects want props too", function()
    local s = setup(1)
    world.players[1] = { 20, 0, 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "-", "no player near anything")
    -- a ball of the mod (id 10) rolling up to the far crate
    s.follow = { 10 }
    world.objects[10] = { pos = { 30, 28, 1 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, sides = { 1, 1, 1 }, mass = 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "far", "taken for the ball")
end)

---Crates on the y axis (atmo order as given), a pool of `poolSize`, the players far away and a cube of the
---mod (id 20, sides 1) at the origin moving at `vy`, as modmaker/test2.tbm's thrust cubes
local function lineSetup(ys, poolSize, vy)
    stubEngine()
    local lines = {}
    for i, y in ipairs(ys) do
        lines[#lines + 1] = "env_obj c" .. i
        lines[#lines + 1] = "   collide 1 1"
        lines[#lines + 1] = "   shape box"
        lines[#lines + 1] = "   pos 0 " .. y .. " 1"
        lines[#lines + 1] = "   sides 0.4 0.4 0.4"
        lines[#lines + 1] = "   flag 0"
    end
    local _, _, props = Colliders.build(lines)
    local objects = {}
    for i = 1, poolSize do objects[i] = { id = i, shape = "box" } end
    local s = Dynamics.new(objects, props, { dradius = 2, follow = { 20 }, fromFrame = 0 })
    for i = 1, poolSize do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    world.players = { { 100, 0, 1 }, { 100, 50, 1 } }
    world.objects[20] = { pos = { 0, 0, 1 }, lin = { 0, vy, 0 }, ang = { 0, 0, 0 }, sides = { 1, 1, 1 }, mass = 20 }
    return s
end

T.test("lookahead: the crate ahead of a fast cube before the one as near behind it", function()
    local s = lineSetup({ -1.5, 1.5 }, 1, 0)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "c1", "a still cube: as near, the lower atmo index")
    s = lineSetup({ -1.5, 1.5 }, 1, 20)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "c2", "moving +y: the one ahead")
end)

T.test("lookahead: a full pool freezes the crate the cube left behind for the one ahead", function()
    local s = lineSetup({ -2, 3 }, 1, 0)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "c1", "the cube standing: the nearer one, behind")
    -- the cube flies +y, the crate behind follows slower: nearer by distance, but falling back
    world.objects[20].lin = { 0, 20, 0 }
    world.objects[0].lin = { 0, 5, 0 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "-", "the crate behind frozen though moving")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "c2", "the crate ahead gets the object")
end)

T.test("tiers: a crate near a player before one the cube is about to hit", function()
    local s = lineSetup({ -1.5, 1.5 }, 1, 20)
    world.players[1] = { 0, -2.6, 1 } -- near c1 (not touching it), far from c2
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "c1", "the player's crate, though the cube's is nearer")
end)

T.test("tiers: a full pool freezes the cube's crate for a player's, however near", function()
    local s = lineSetup({ -1.5, 1.5 }, 1, 20)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "c2", "players far: the cube's crate")
    -- c2 pushed along with the cube (nearer to it than c1 will be to the player), the player walks up to c1
    world.objects[0].lin = { 0, 20, 0 }
    world.players[1] = { 0, -2.6, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "-", "the cube's crate frozen")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "c1", "the player's crate gets the object")
end)

---------------------------------------------------------------------------------------------------- replays

T.test("replay: watching the objects finds takes and releases", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    T.eq(carried(s), "- -", "a replay moves nothing at its start")
    T.eq(#calls, 2, "no object calls (only the setup's two parks)")
    -- the replay's FRAME 0: object 1 appears at crateB
    world.objects[1].pos = { 1.5, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 0 })
    T.eq(carried(s), "- crateB", "object 1 took crateB")
    world.objects[1].pos = { 2, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 1 })
    T.near(s.props[2].pos[1], 2, 1e-9, "the prop follows its object")
    world.objects[1].pos = { Dynamics.parkPos(2) }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 2 })
    T.eq(carried(s), "- -", "released")
    T.near(s.props[2].pos[1], 2, 1e-9, "left where last seen")
    T.eq(#calls, 2, "still no object calls in the replay")
    -- rewind to frame 1 (the object where it was then): rebuilt from the events, then watched
    world.objects[1].pos = { 2, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 1 })
    T.eq(carried(s), "- crateB", "carried again at frame 1")
    -- back to frame 0 and further: before the take
    Dynamics.rebuild(s, -1)
    T.eq(carried(s), "- -", "nothing before frame 0")
    T.near(s.props[2].pos[1], 1.5, 1e-9, "at the atmo's pose")
end)

T.test("fight after a replay: the props as they were at that frame", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    world.players[1] = { 20, 0, 1 }
    world.objects[0].pos = { 1.3, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 }) -- released at 1.3, tagged frame 2
    T.eq(carried(s), "-", "released")
    -- replay view of the fight so far, then back to the fight at frame 1 (before the release showed)
    Dynamics.draw(s, { replay_mode = 1, match_frame = 1 })
    world.objects[0].pos = { 1.3, 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "crateA", "at frame 1 the crate was still carried")
end)

---------------------------------------------------------------------------------------------------- the mod's own dynamic objects, MGE's drawing

T.test("the static pool follows the mod's own dynamic objects (not the dynamic pool)", function()
    stubEngine()
    local Driver = ATMOPLAY.Driver
    local Pool = ATMOPLAY.Pool
    -- ids 0, 1: dynamic (0 is the dynamic pool's, file id 1), 2: static, 3: a static pool object
    world.objects[0] = { pos = { 0, 0, -50000 }, flag = 0 }
    world.objects[1] = { pos = { 30, 0, 1 }, flag = 0 }
    world.objects[2] = { pos = { 5, 5, 0 }, flag = 8 }
    world.objects[3] = { pos = { 3, 0, -100000 }, flag = 8 }
    get_obj_pos = function(id)
        local o = world.objects[id]
        if not o then return nil end
        return o.pos[1], o.pos[2], o.pos[3]
    end
    get_obj_flag = function(id) return world.objects[id] and world.objects[id].flag end
    local ids = Driver.dynamicIds({ [1] = true })
    T.eq(table.concat(ids, ","), "1", "only the mod's dynamic object")
    -- a floor far from the players, under that object: the pool covers it
    local colliders = Colliders.build(T.lines([[
env_obj floorFar
   collide 1 1
   shape box
   pos 30 0 0
   sides 4 4 1]]))
    local pool = Pool.new({ { id = 4, shape = "box" } }, colliders, { radius = 4 })
    get_obj_bounce = function() return nil end
    set_obj_flag = function() end
    local d = Driver.new(pool)
    Driver.drive(d, { match_frame = 0 })
    T.eq(pool.entries[1].target, nil, "players far away: no floor")
    d.follow = ids
    Driver.drive(d, { match_frame = 1 })
    T.eq(pool.entries[1].target and pool.entries[1].target.name, "floorFar", "the floor under the object")
end)

T.test("driver: the first fight frame after a replay sets pool objects already in place (the ghost's copy)", function()
    stubEngine()
    local Driver, Pool = ATMOPLAY.Driver, ATMOPLAY.Pool
    world.players = { { 30, 0, 1 }, { 90, 90, 1 } }
    local colliders = Colliders.build(T.lines([[
env_obj floor
   collide 1 1
   shape box
   pos 30 0 0
   sides 4 4 1]]))
    local pool = Pool.new({ { id = 4, shape = "box" } }, colliders, { radius = 4 })
    get_obj_bounce, set_obj_flag = function() return nil end, function() end
    local d = Driver.new(pool)
    d.fromFrame = 0
    Driver.draw(d, { replay_mode = 0, match_frame = 1, num_players = 2 })
    T.eq(callsOf("pos", 3), 1, "placed")
    Driver.draw(d, { replay_mode = 1, match_frame = 1, num_players = 2 }) -- the replay put it back in place
    local n = #calls
    Driver.draw(d, { replay_mode = 0, match_frame = 2, num_players = 2 })
    T.eq(callsOf("pos", 3, n), 1, "set again though in place")
    T.eq(callsOf("sides", 3, n), 1, "its size too")
    n = #calls
    Driver.draw(d, { replay_mode = 0, match_frame = 3, num_players = 2 })
    T.eq(callsOf("pos", 3, n), 0, "later frames skip it")
end)

T.test("a fight frame with props reads the players' body parts once: the static pool takes the props' centers", function()
    stubEngine()
    local Driver, Pool = ATMOPLAY.Driver, ATMOPLAY.Pool
    world.players = { { 30, 0, 1 }, { 60, 60, 1 } }
    local reads = 0
    local read = get_body_info
    get_body_info = function(player, part) reads = reads + 1 return read(player, part) end
    get_body_linear_vel = function() return 0, 0, 0 end
    local colliders = Colliders.build(T.lines([[
env_obj floor
   collide 1 1
   shape box
   pos 30 0 0
   sides 4 4 1]]))
    local _, _, props = Colliders.build(T.lines([[
env_obj crate
   collide 1 1
   shape box
   pos -40 0 0.2
   sides 0.4 0.4 0.4
   flag 0]]))
    local pool = Pool.new({ { id = 4, shape = "box" } }, colliders, { radius = 4 })
    get_obj_bounce, set_obj_flag = function() return nil end, function() end
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0 })
    local d = Driver.new(pool)
    d.centersAt = function(frame) return Dynamics.playerCentersAt(s, frame) end
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    reads = 0
    local ws = { replay_mode = 0, match_frame = 1, num_players = 2 }
    Dynamics.draw(s, ws)
    local afterProps = reads
    Driver.drive(d, ws)
    T.ok(afterProps > 0, "the props read them")
    T.eq(reads, afterProps, "the driver didn't read them again")
    T.eq(pool.entries[1].target and pool.entries[1].target.name, "floor", "the floor under player 1 covered")
    T.eq(Dynamics.playerCentersAt(s, 2), nil, "another frame: the driver reads its own")
end)

---------------------------------------------------------------------------------------------------- the grid

---A field of crates (some scattered, two groups), players walking through it; carried crates drift while
---"moving" (deterministic from the takes). Returns the fight's events and the pool objects' positions per frame
---@param big boolean? also a 40-wide crate where the players walk and a 120-wide one far off (kept out of the grid)
local function gridField(big)
    local lines = {}
    math.randomseed(7)
    for i = 0, 299 do
        local x, y = (i % 20) * 0.9 + math.random() * 0.3, math.floor(i / 20) * 0.9 + math.random() * 0.3
        lines[#lines + 1] = "env_obj c" .. i
        lines[#lines + 1] = "   collide 1 1"
        lines[#lines + 1] = "   shape " .. (i % 7 == 0 and "sphere" or "box")
        lines[#lines + 1] = string.format("   pos %.3f %.3f 0.2", x, y)
        lines[#lines + 1] = i % 7 == 0 and "   sides 0.25 0 0" or "   sides 0.4 0.4 0.4"
        lines[#lines + 1] = "   flag 0"
    end
    if big then
        for _, l in ipairs({ "env_obj slab", "   collide 1 1", "   shape box", "   pos 9 7 -0.3", "   sides 40 40 0.4", "   flag 0",
            "env_obj far", "   collide 1 1", "   shape box", "   pos 500 500 0.5", "   sides 120 120 1", "   flag 0" }) do
            lines[#lines + 1] = l
        end
    end
    return lines
end

local function runFight(noGrid, big)
    stubEngine()
    local _, _, props = Colliders.build(gridField(big))
    local objects = {}
    for i = 1, 12 do objects[i] = { id = i, shape = i <= 3 and "sphere" or "box" } end
    local s = Dynamics.new(objects, props, { dradius = 2, noGrid = noGrid, fromFrame = 0 })
    for i = 1, 12 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    local track = {}
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    for f = 1, 160 do
        world.players[1] = { f * 0.12, f * 0.09, 1 }
        world.players[2] = { 18 - f * 0.1, f * 0.11, 1 }
        -- carried crates drift and move for a while after each take, then rest
        for _, e in ipairs(s.entries) do
            local o = world.objects[e.id - 1]
            if e.prop then
                local moving = (f + e.id) % 12 < 6
                o.lin = moving and { 0.5, 0.2, 0 } or { 0, 0, 0 }
                if moving then o.pos = { o.pos[1] + 0.05, o.pos[2] + 0.02, o.pos[3] } end
            end
        end
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        local frameTrack = {}
        for i = 1, 12 do
            local p = world.objects[i - 1].pos
            frameTrack[i] = { p[1], p[2], p[3] }
        end
        track[f + 1] = frameTrack -- shows from the next frame, as the moves are tagged
    end
    local log = {}
    for _, ev in ipairs(s.events) do
        log[#log + 1] = string.format("%d %s %d %d", ev.frame, ev.kind, ev.entry.id, ev.prop.index)
    end
    return log, track
end

local function runWatch(noGrid, track, big)
    stubEngine()
    local _, _, props = Colliders.build(gridField(big))
    local objects = {}
    for i = 1, 12 do objects[i] = { id = i, shape = i <= 3 and "sphere" or "box" } end
    local s = Dynamics.new(objects, props, { dradius = 2, noGrid = noGrid, fromFrame = 0 })
    for i = 1, 12 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    for f = 1, 161 do
        if track[f] then
            for i = 1, 12 do world.objects[i - 1].pos = track[f][i] end
        end
        Dynamics.draw(s, { replay_mode = 1, match_frame = f })
    end
    local log = {}
    for _, ev in ipairs(s.events) do
        log[#log + 1] = string.format("%s %d %d", ev.kind, ev.entry.id, ev.prop.index)
    end
    return log
end

T.test("the grid finds the same props as looking at every one (fights and replays)", function()
    local gridLog, track = runFight(false)
    local fullLog = runFight(true)
    T.ok(#gridLog > 20, "a busy fight: " .. #gridLog .. " events")
    T.eq(table.concat(gridLog, "\n"), table.concat(fullLog, "\n"), "the same takes and releases")
    local watchGrid, watchFull = runWatch(false, track), runWatch(true, track)
    T.ok(#watchGrid > 20, "the replay watched them: " .. #watchGrid .. " events")
    T.eq(table.concat(watchGrid, "\n"), table.concat(watchFull, "\n"), "the same in the replay")
end)

T.test("replay: an object that took a prop is painted its color", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    world.objects[0].pos = { 1, 0, 1 } -- object 0 appears at crateA
    Dynamics.draw(s, { replay_mode = 1, match_frame = 0 })
    T.eq(carried(s), "crateA -", "watched")
    T.eq(table.concat(world.objects[0].color, " "), "0.2 0.4 0.6 1", "painted")
    T.ok(Dynamics.isCarried(s, s.props[1].index), "carried: MGE leaves it to the object")
    T.ok(not Dynamics.isCarried(s, s.props[2].index), "crateB isn't")
    world.objects[1].pos = { 1.5, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 1 })
    T.eq(carried(s), "crateA crateB", "object 1 took crateB")
    T.eq(world.objects[1].flag, nil, "no set_obj_flag in a replay")
    T.ok(world.objects[1].color ~= nil, "painted though")
    -- the game puts the file's color back (suspected at the end of an R replay's recorded frames): painted again
    local saved = get_obj_color
    get_obj_color = function(id)
        local c = world.objects[id].color or { 1, 1, 1, 0.1 }
        return c[1], c[2], c[3], c[4]
    end
    world.objects[0].color = { 1, 1, 1, 0.1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 2 })
    T.eq(table.concat(world.objects[0].color, " "), "0.2 0.4 0.6 1", "painted again")
    world.objects[0].color = { 1, 1, 1, 0.1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 2 }) -- the same frame drawn again (no new frame to watch)
    T.eq(table.concat(world.objects[0].color, " "), "0.2 0.4 0.6 1", "painted again on the same frame")
    local sets = 0
    local setColor = set_obj_color
    set_obj_color = function(...) sets = sets + 1 setColor(...) end
    Dynamics.draw(s, { replay_mode = 1, match_frame = 3 })
    T.eq(sets, 0, "still its color: nothing set")
    set_obj_color, get_obj_color = setColor, saved
end)

T.test("a weapon prop: its own group, carried by a pool object written with that flag (no flag call)", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj crate
   collide 1 1
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   flag 0
env_obj blade
   collide 1 1
   shape box
   pos 1.5 0 1
   sides 0.4 0.4 0.4
   flag 6]]))
    T.eq(props[1].group, "box|", "a plain crate")
    T.eq(props[2].group, "box||||6", "the weapon's own group (its flag bits)")
    -- as MGE writes them: one pool object per group, the weapon's with flag 6
    local objects = { { id = 1, shape = "box", flag = "0" }, { id = 2, shape = "box", flag = "6" } }
    local s = Dynamics.new(objects, props, { dradius = 2, fromFrame = 0 })
    for i = 1, 2 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crate blade", "each taken by its own group's object")
    T.eq(world.objects[1].flag, nil, "the weapon object has the flag from the mod: no set_obj_flag")
end)

---------------------------------------------------------------------------------------------------- flight

-- a rocket prop (thrust 200 along x: 1.2 m/s more each frame) 6 left of player 1, on a static floor
local ROCKET_ATMO = [[
env_obj floor
   collide 1 1
   shape box
   pos 0 0 0
   sides 200 60 1
   flag 8
env_obj rocket
   collide 1 1
   shape box
   pos -6 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 200 0 0]]

local function setupRocket()
    stubEngine()
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
        { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 } })
    set_obj_pos(0, Dynamics.parkPos(1))
    return s
end

T.test("flight: a thrust prop flies drawn from frame 0", function()
    local s = setupRocket()
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "-", "too far to be wanted")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.near(s.props[1].pos[1], -6 + 1.2 * ATMOPLAY.Flight.DT, 1e-9, "one push, one step")
    local _, _, flying = Dynamics.counts(s)
    T.eq(flying, 1, "counted as flying")
end)

T.test("flight: taken moving when it comes near; its object pushed on the thrust's frames", function()
    local s = setupRocket()
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local f = 0
    while carried(s) == "-" and f < 60 do
        f = f + 1
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
    end
    T.eq(carried(s), "rocket", "taken")
    T.ok(world.objects[0].lin[1] > 10, "its object moving on at the flight's speed")
    T.nearList(world.objects[0].force, { 200, 0, 0 }, 1e-9, "pushed as its thrust")
    T.eq(s.props[1].flight, nil, "no longer flying drawn")
    local _, _, flying = Dynamics.counts(s)
    T.eq(flying, 0, "not counted as flying")
end)

---A fight with the rocket: flies in, taken, then the players leave and it's let go moving. The fake world steps
---the carried object by its velocity and pushes. Returns each frame's object state (before the frame's draw) and
---the rocket's pose after it
local function rocketFight(frames)
    local s = setupRocket()
    local dt = ATMOPLAY.Flight.DT
    local rec, poses = {}, {}
    local function snapshot(f)
        local o = world.objects[0]
        rec[f] = { pos = { o.pos[1], o.pos[2], o.pos[3] }, lin = { o.lin[1], o.lin[2], o.lin[3] },
            ang = { o.ang[1], o.ang[2], o.ang[3] } }
    end
    snapshot(0)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    poses[0] = s.props[1].pos
    local takenAt
    for f = 1, frames do
        -- the physics step from f - 1: the carried object moves (and takes its push)
        local o = world.objects[0]
        if o.force then
            o.lin = { o.lin[1] + o.force[1] * dt, o.lin[2] + o.force[2] * dt, o.lin[3] + o.force[3] * dt }
            o.force = nil
        end
        o.pos = { o.pos[1] + o.lin[1] * dt, o.pos[2] + o.lin[2] * dt, o.pos[3] + o.lin[3] * dt }
        if takenAt and f == takenAt + 2 then o.ang = { 0, 1, 3 } end -- it starts spinning
        if takenAt and f == takenAt + 5 then world.players = { { 100, 100, 1 }, { 120, 120, 1 } } end
        snapshot(f)
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        if not takenAt and carried(s) == "rocket" then takenAt = f end
        -- the rotation's numbers: a flying prop's rotation is one table written in place (flight.lua)
        local r, rot = s.props[1].rot, {}
        for k = 0, 11 do rot["r" .. k] = r["r" .. k] or 0 end
        local p = s.props[1].pos -- its numbers too: a flight moves its position table in place
        poses[f] = { pos = { p[1], p[2], p[3] }, rot = rot }
    end
    poses[0] = { pos = poses[0], rot = s.props[1].home.rot }
    return s, rec, poses, takenAt
end

T.test("flight: a thrust prop nobody wants is let go moving and flies on drawn", function()
    local s, _, poses, takenAt = rocketFight(60)
    T.ok(takenAt ~= nil, "taken on the way")
    T.eq(carried(s), "-", "let go once the players left")
    T.ok(s.props[1].flight ~= nil, "flying on")
    T.ok(poses[60].pos[1] > poses[59].pos[1], "still moving along x")
    T.ok(s.props[1].flight.ang ~= nil, "and spinning")
    local turned = 0
    for k = 0, 10 do turned = turned + math.abs(poses[60].rot["r" .. k] - poses[59].rot["r" .. k]) end
    T.ok(turned > 1e-6, "its drawn copy turns")
end)

T.test("flight: a flying prop's rotation is one table written in place; an event keeps its own copy", function()
    local s = setupRocket()
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local prop = s.props[1]
    prop.flight.ang = { 0, 0, 3 } -- spinning: its rotation changes every frame
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    local rot, r4 = prop.rot, prop.rot.r4
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.ok(prop.rot == rot, "the same table")
    T.ok(prop.rot.r4 ~= r4, "turned on")
    -- a take keeps the pose of its moment, not the flight's table
    local events = #s.events
    world.players = { { prop.pos[1], 0, 1 }, { 120, 120, 1 } }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 3 })
    T.eq(#s.events, events + 1, "taken")
    T.ok(s.events[#s.events].rot ~= rot, "its own copy")
end)

T.test("flight: its replay flies the same, rewinds too", function()
    local fight, rec, poses = rocketFight(60)
    local s = setupRocket()
    world.players = { { 0, 0, 1 }, { 50, 50, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    local function watch(f)
        world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
        Dynamics.draw(s, { replay_mode = 1, match_frame = f })
    end
    ---how far the prop is from the fight's pose at f (position and rotation)
    local function off(f)
        local a, b = s.props[1], poses[f]
        local d = math.abs(a.pos[1] - b.pos[1]) + math.abs(a.pos[2] - b.pos[2]) + math.abs(a.pos[3] - b.pos[3])
        for k = 0, 10 do d = d + math.abs(a.rot["r" .. k] - b.rot["r" .. k]) end
        return d
    end
    local worst = 0
    for f = 0, 60 do
        watch(f)
        worst = math.max(worst, off(f))
    end
    T.near(worst, 0, 1e-9, "every frame as in the fight")
    T.eq(#s.events, #fight.events, "the same takes and releases")
    -- back to frame 30 and on again
    worst = 0
    for f = 30, 60 do
        watch(f)
        worst = math.max(worst, off(f))
    end
    T.near(worst, 0, 1e-9, "a rewind flies the same again")
end)

T.test("flight: a prop let go spinning spins on drawn; taken again, its object gets the spin", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    -- crateA kicked away spinning; crateB next to the player has no object (as the full pool test)
    world.objects[0].pos = { 10, 0, 1 }
    world.objects[0].lin = { 5, 0, 0 }
    world.objects[0].ang = { 0, 0, 4 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.nearList(s.props[1].flight.ang, { 0, 0, 4 }, 1e-9, "let go with its spin")
    local rot = s.props[1].rot
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    T.eq(carried(s), "crateB", "the object went to crateB")
    T.ok(s.props[1].rot ~= rot, "crateA's drawn copy turns")
    T.near(s.props[1].rot.r4, math.sin(4 * ATMOPLAY.Flight.DT), 1e-9, "by its spin")
    -- the player goes over to crateA: crateB rests and is let go, crateA gets the object back
    world.players[1] = { s.props[1].pos[1], 0, 1 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 3 })
    Dynamics.draw(s, { replay_mode = 0, match_frame = 4 })
    T.eq(carried(s), "crateA", "taken again")
    T.nearList(world.objects[0].ang, { 0, 0, 4 }, 1e-9, "its object spins on")
    T.ok(world.objects[0].lin[1] > 4.9, "and moves on")
end)

T.test("the grid with big props (kept off it, offered to every query) finds the same as looking at every one", function()
    local gridLog, track = runFight(false, true)
    local fullLog = runFight(true, true)
    T.ok(#gridLog > 20, "a busy fight: " .. #gridLog .. " events")
    T.eq(table.concat(gridLog, "\n"), table.concat(fullLog, "\n"), "the same takes and releases")
    T.eq(table.concat(runWatch(false, track, true), "\n"), table.concat(runWatch(true, track, true), "\n"),
        "the same in the replay")
    local _, _, props = Colliders.build(gridField(true))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0 })
    T.eq(#s.big, 2, "both big ones off the grid")
    T.ok(s.maxRadius < 1, "queries widen by the small ones only")
end)

T.test("collide: the rocket wakes a crate in its way; a rewind and the replay fly them the same", function()
    local atmo = ROCKET_ATMO .. [[

env_obj crate
   collide 1 1
   shape box
   pos -2 0 0.7
   sides 0.4 0.4 0.4
   flag 0]]
    local function make()
        stubEngine()
        world.players = { { 100, 100, 1 }, { 120, 120, 1 } } -- nobody near: all drawn
        local colliders, _, props = Colliders.build(T.lines(atmo))
        local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
            { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 }, level = "full" })
        set_obj_pos(0, Dynamics.parkPos(1))
        return s
    end
    local s = make()
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local fight = {}
    for f = 1, 160 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        local a, b = s.props[1].pos, s.props[2].pos -- numbers: flights move their tables in place
        fight[f] = { { a[1], a[2], a[3] }, { b[1], b[2], b[3] } }
    end
    T.ok(fight[160][2][1] > -1.9, "the crate was hit and moved")
    -- a rewind to 40, then on again
    local worst = 0
    for f = 120, 160 do -- past the snapshots at 50 and 100
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        for k = 1, 2 do
            local a, b = s.props[k].pos, fight[f][k]
            worst = math.max(worst, math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]))
        end
    end
    T.near(worst, 0, 1e-9, "the rewind flies the same")
    -- its replay
    local r = make()
    Dynamics.matchBegin(r, { replay_mode = 1, match_frame = 0 })
    worst = 0
    for f = 0, 160 do
        Dynamics.draw(r, { replay_mode = 1, match_frame = f })
        if f > 0 then
            for k = 1, 2 do
                local a, b = r.props[k].pos, fight[f][k]
                worst = math.max(worst, math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]))
            end
        end
    end
    T.near(worst, 0, 1e-9, "the replay flies the same")
end)

T.test("snapshots: a rewind steps on from the nearest one, the same as from frame 0", function()
    local every = Dynamics.SNAPSHOT_EVERY
    Dynamics.SNAPSHOT_EVERY = 10
    local ok, err = pcall(function()
        -- the rocket fight (taken, spun, let go) watched as a replay, then rewound past several snapshots
        local _, rec, poses = rocketFight(60)
        local s = setupRocket()
        world.players = { { 0, 0, 1 }, { 50, 50, 1 } }
        Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
        local function watch(f)
            world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
            Dynamics.draw(s, { replay_mode = 1, match_frame = f })
        end
        for f = 0, 60 do watch(f) end
        T.ok(next(s.snapshots) ~= nil, "snapshots kept")
        local worst = 0
        for _, back in ipairs({ 45, 31, 12 }) do
            for f = back, 60 do
                watch(f)
                local a, b = s.props[1], poses[f]
                local d = math.abs(a.pos[1] - b.pos[1]) + math.abs(a.pos[2] - b.pos[2]) + math.abs(a.pos[3] - b.pos[3])
                for k = 0, 10 do d = d + math.abs(a.rot["r" .. k] - b.rot["r" .. k]) end
                worst = math.max(worst, d)
            end
        end
        T.near(worst, 0, 1e-9, "every rewind flies as the fight did")
    end)
    Dynamics.SNAPSHOT_EVERY = every
    assert(ok, err)
end)

T.test("snapshots: older ones thinned out, rewinds from what's left still fly as the fight did", function()
    local every, recent, old = Dynamics.SNAPSHOT_EVERY, Dynamics.SNAPSHOT_RECENT, Dynamics.SNAPSHOT_OLD
    Dynamics.SNAPSHOT_EVERY, Dynamics.SNAPSHOT_RECENT, Dynamics.SNAPSHOT_OLD = 5, 10, 20
    local ok, err = pcall(function()
        local _, rec, poses = rocketFight(60)
        local s = setupRocket()
        world.players = { { 0, 0, 1 }, { 50, 50, 1 } }
        Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
        local function watch(f)
            world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
            Dynamics.draw(s, { replay_mode = 1, match_frame = f })
        end
        for f = 0, 60 do watch(f) end
        local kept = {}
        for at in pairs(s.snapshots) do kept[#kept + 1] = at end
        table.sort(kept)
        T.eq(table.concat(kept, " "), "20 40 50 55 60", "the last 10 frames' every 5th, older every 20th")
        local worst = 0
        for _, back in ipairs({ 47, 33, 14 }) do -- from 40, 20 and 0
            for f = back, 60 do
                watch(f)
                local a, b = s.props[1], poses[f]
                local d = math.abs(a.pos[1] - b.pos[1]) + math.abs(a.pos[2] - b.pos[2]) + math.abs(a.pos[3] - b.pos[3])
                for k = 0, 10 do d = d + math.abs(a.rot["r" .. k] - b.rot["r" .. k]) end
                worst = math.max(worst, d)
            end
        end
        T.near(worst, 0, 1e-9, "every rewind flies as the fight did")
    end)
    Dynamics.SNAPSHOT_EVERY, Dynamics.SNAPSHOT_RECENT, Dynamics.SNAPSHOT_OLD = every, recent, old
    assert(ok, err)
end)

T.test("levels: a new level waits for the next fight (a fight and its rewinds keep one)", function()
    local s = setupRocket()
    T.eq(s.level, "shapes", "the default")
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    for f = 1, 5 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    Dynamics.setLevel(s, "simple")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 6 })
    T.eq(s.level, "shapes", "not mid-fight")
    T.ok(s.flightOpts and not s.flightOpts.simple, "still flying with shapes")
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(s.level, "simple", "from the next fight")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.ok(s.flightOpts.simple, "flying simple")
    T.eq(s.props[1].body.shape, "sphere", "as a sphere")
end)

---A fight on one pool object: crateA taken, then kicked away fast (the fake world moves the carried object by its
---velocity each frame); far enough, a full pool lets it go flying and crateB gets the object the frame after.
---Returns the object's state each frame (as a replay shows it), and the frames it was parked in
local function swapFight()
    local s = setup(1)
    local rec, parked, dt = {}, {}, ATMOPLAY.Flight.DT
    local function snapshot(f)
        local o = world.objects[0]
        rec[f] = { pos = { o.pos[1], o.pos[2], o.pos[3] }, lin = { o.lin[1], o.lin[2], o.lin[3] },
            ang = { o.ang[1], o.ang[2], o.ang[3] } }
        if math.abs(o.pos[3] - Dynamics.PARK_Z) < Dynamics.PARKED then parked[#parked + 1] = f end
    end
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 }) -- crateA taken: its object there from frame 0
    snapshot(0)
    local f = 0
    repeat
        f = f + 1
        local o = world.objects[0]
        if f == 2 then o.lin = { 150, 0, 0 } end -- kicked: 0.9 a frame from here
        o.pos = { o.pos[1] + o.lin[1] * dt, o.pos[2] + o.lin[2] * dt, o.pos[3] + o.lin[3] * dt }
        snapshot(f)
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
    until carried(s) == "crateB" or f > 40
    for _ = 1, 2 do
        f = f + 1
        snapshot(f)
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
    end
    return s, rec, parked, f
end

---The live shots' names and indices past SHOT_INDEX ("crateA#1 far#2")
local function shotList(s)
    local out = {}
    for _, shot in ipairs(s.shots) do out[#out + 1] = shot.name .. "#" .. (shot.index - Dynamics.SHOT_INDEX) end
    return table.concat(out, " ")
end

---A fight (or its replay: the pool object as recorded) with nothing near the players; `fires[f]` lists shots fired
---at frame f before that frame's draw: { ammo index, pos, vel, id, key }
local function shotRun(replay, rec, fires, last)
    local dt = ATMOPLAY.Flight.DT
    local s = setup(1)
    world.players[1] = { 100, 100, 1 }
    Dynamics.matchBegin(s, { replay_mode = replay and 1 or 0, match_frame = 0 })
    for f = 1, last do
        local o = world.objects[0]
        if replay then
            o.pos, o.lin = rec[f].pos, rec[f].lin
        else
            o.pos = { o.pos[1] + o.lin[1] * dt, o.pos[2] + o.lin[2] * dt, o.pos[3] + o.lin[3] * dt }
            rec[f] = { pos = { o.pos[1], o.pos[2], o.pos[3] }, lin = { o.lin[1], o.lin[2], o.lin[3] } }
        end
        for _, shot in ipairs(fires[f] or {}) do
            Dynamics.shoot(s, s.props[shot[1]], shot[2], ATMOPLAY.Flight.IDENTITY, shot[3], f, shot[4], shot[5])
        end
        Dynamics.draw(s, { replay_mode = replay and 1 or 0, match_frame = f })
    end
    return s
end

T.test("shoot: a new copy of its ammo flies from the gun (its look, its atmo size); the replay makes the same", function()
    local dt = ATMOPLAY.Flight.DT
    local fires = { [5] = { { 1, { 30, 31, 1 }, { 0, 10, 0 }, "1:1", 1 } } }
    local rec = {}
    local fight = shotRun(false, rec, fires, 5)
    T.eq(shotList(fight), "crateA#1", "a copy of crateA, numbered past the atmo")
    local shot = fight.shots[1]
    T.ok(fight.props[#fight.props] == shot and fight.byIndex[shot.index] == shot, "one of the props")
    T.ok(shot.ammo == fight.props[1] and shot.color == fight.props[1].color, "crateA's look")
    T.nearList(fight.props[1].pos, { 1, 0, 1 }, 1e-9, "crateA itself stays")
    T.nearList(shot.pos, { 30, 31, 1 }, 1e-9, "at the gun at its frame")
    T.ok(shot.flight ~= nil and not shot.entry, "flying drawn")
    for f = 6, 8 do Dynamics.draw(fight, { replay_mode = 0, match_frame = f }) end
    T.near(shot.pos[2], 31 + 3 * 10 * dt, 1e-9, "three frames on at its speed")
    T.ok(Dynamics.shoot(fight, fight.props[1], { 0, 0, 9 }, ATMOPLAY.Flight.IDENTITY, { 0, 0, 0 }, 5, "1:1", 1) == shot
        and #fight.shots == 1, "the same fire again (a rewind): nothing new")
    local replay = shotRun(true, rec, fires, 5)
    for f = 6, 8 do Dynamics.draw(replay, { replay_mode = 1, match_frame = f }) end
    T.eq(shotList(replay), "crateA#1", "the replay makes it too")
    T.nearList(replay.shots[1].pos, shot.pos, 1e-9, "where the fight has it")
    T.eq(carried(replay), "-", "no pool object")
end)

T.test("shoot: rewinds keep the shots made by then; past MAX_SHOTS an event's oldest goes; others keep theirs", function()
    local max = Dynamics.MAX_SHOTS
    Dynamics.MAX_SHOTS = 2
    local ok, err = pcall(function()
        local fires = {}
        for k = 1, 3 do fires[k * 3] = { { 1, { 30, 30 + k, 1 }, { 0, 10, 0 }, "1:" .. k, 1 } } end
        fires[4] = { { 2, { 40, 30, 1 }, { 0, 10, 0 }, "2:1", 2 } }
        local fight = shotRun(false, {}, fires, 12)
        T.eq(shotList(fight), "crateB#2 crateA#3 crateA#4", "the first crateA copy went for the third")
        local at = {}
        for _, shot in ipairs(fight.shots) do at[shot.index] = { shot.pos[1], shot.pos[2], shot.pos[3] } end
        Dynamics.rebuild(fight, 7)
        T.eq(shotList(fight), "crateA#1 crateB#2 crateA#3", "at 7: the first back, the third not made yet")
        for f = 7, 12 do
            for _, shot in ipairs(fires[f] or {}) do
                Dynamics.shoot(fight, fight.props[shot[1]], shot[2], ATMOPLAY.Flight.IDENTITY, shot[3], f, shot[4], shot[5])
            end
            Dynamics.draw(fight, { replay_mode = 0, match_frame = f })
        end
        T.eq(shotList(fight), "crateB#2 crateA#3 crateA#4", "on again: the same")
        for _, shot in ipairs(fight.shots) do T.nearList(shot.pos, at[shot.index], 1e-9, "flown as before") end
        Dynamics.rebuild(fight, 2)
        T.eq(shotList(fight), "", "before the first: none")
        T.eq(#fight.props, 3, "the atmo's props only")
    end)
    Dynamics.MAX_SHOTS = max
    assert(ok, err)
end)

T.test("shoot: a shot due later joins at its frame; one fired late steps alone to the props' frame", function()
    local dt = ATMOPLAY.Flight.DT
    local s = setup(1)
    world.players[1] = { 100, 100, 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    Dynamics.draw(s, { replay_mode = 0, match_frame = 2 })
    local due = Dynamics.shoot(s, s.props[1], { 30, 30, 1 }, ATMOPLAY.Flight.IDENTITY, { 0, 10, 0 }, 5, "1:1", 1)
    T.eq(#s.shots, 0, "not made before its frame")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 8 })
    T.near(due.pos[2], 30 + 3 * 10 * dt, 1e-9, "made at 5, flown from there")
    local late = Dynamics.shoot(s, s.props[1], { 40, 30, 1 }, ATMOPLAY.Flight.IDENTITY, { 0, 10, 0 }, 5, "1:2", 1)
    T.near(late.pos[2], 30 + 3 * 10 * dt, 1e-9, "fired for 5 at 8: caught up")
end)

T.test("shoot: a rewind past a snapshot flies a late shot as the fight did", function()
    local s = setup(1)
    world.players[1] = { 100, 100, 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    Dynamics.shoot(s, s.props[1], { 30, 30, 1 }, ATMOPLAY.Flight.IDENTITY, { 0, 10, 0 }, 1, "1:1", 1) -- flies past 50
    Dynamics.draw(s, { replay_mode = 0, match_frame = 53 })
    T.ok(s.snapshots[50] ~= nil, "a snapshot at 50")
    local late = Dynamics.shoot(s, s.props[1], { 40, 30, 1 }, ATMOPLAY.Flight.IDENTITY, { 0, 10, 0 }, 48, "1:2", 1)
    for f = 54, 60 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    local at = { late.pos[1], late.pos[2], late.pos[3] }
    Dynamics.rebuild(s, 56)
    for f = 56, 60 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    T.ok(late.flight ~= nil, "still flying")
    T.nearList(late.pos, at, 1e-9, "where the fight had it")
end)

T.test("shoot: near a player the shot is taken as any prop; the replay matches the take", function()
    local fires = { [2] = { { 1, { 5, 0, 1 }, { -20, 0, 0 }, "1:1", 1 } } }
    local dt = ATMOPLAY.Flight.DT
    local rec, taken = {}, nil
    local function run(replay)
        local s = setup(1)
        world.players[1] = { 0, 0, 1 }
        Dynamics.matchBegin(s, { replay_mode = replay and 1 or 0, match_frame = 0 })
        for f = 1, 30 do
            local o = world.objects[0]
            if replay then
                o.pos, o.lin = rec[f].pos, rec[f].lin
            else
                o.pos = { o.pos[1] + o.lin[1] * dt, o.pos[2] + o.lin[2] * dt, o.pos[3] + o.lin[3] * dt }
                rec[f] = { pos = { o.pos[1], o.pos[2], o.pos[3] }, lin = { o.lin[1], o.lin[2], o.lin[3] } }
            end
            for _, shot in ipairs(fires[f] or {}) do
                Dynamics.shoot(s, s.props[shot[1]], shot[2], ATMOPLAY.Flight.IDENTITY, shot[3], f, shot[4], shot[5])
            end
            Dynamics.draw(s, { replay_mode = replay and 1 or 0, match_frame = f })
            if not replay and not taken and s.shots[1] and s.shots[1].entry then taken = f end
        end
        return s
    end
    local fight = run(false)
    T.ok(taken ~= nil, "taken by the pool object")
    local replay = run(true)
    T.eq(replay.replayMisses.none, 0, "the replay found it")
    T.ok(replay.shots[1] and (replay.shots[1].entry ~= nil) == (fight.shots[1].entry ~= nil), "carried alike")
end)

T.test("replay, every frame drawn: the swap is seen as in the fight", function()
    local fight, rec, parked, last = swapFight()
    T.eq(carried(fight), "crateB", "the fight: crateB carried")
    T.ok(#parked > 0, "parked in between")
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    for f = 0, last do
        world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
        Dynamics.draw(s, { replay_mode = 1, match_frame = f })
    end
    T.eq(carried(s), "crateB", "crateB carried")
    T.ok(s.props[1].flight ~= nil and not s.props[1].entry, "crateA flying, drawn")
end)

T.test("replay, frames skipped (a low fps): a park between two drawn frames is still a release", function()
    local _, rec, parked, last = swapFight()
    local skip = {}
    for _, f in ipairs(parked) do skip[f] = true end
    skip[parked[#parked] + 1] = true -- and the first frame at crateB
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    local lastSeenX
    for f = 0, last do
        if not skip[f] then
            world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
            Dynamics.draw(s, { replay_mode = 1, match_frame = f })
            if s.props[1].entry then lastSeenX = rec[f].pos[1] end
        end
    end
    T.eq(carried(s), "crateB", "crateB carried (its object jumped there: a teleport, not a move)")
    T.ok(s.props[1].flight ~= nil and not s.props[1].entry, "crateA flying on, drawn (not hidden at crateB's place)")
    T.ok(lastSeenX and s.props[1].pos[1] > lastSeenX, "from where it was last seen, flown on")
end)

T.test("replay, frames skipped: a rewind gives the props as watched", function()
    local _, rec, parked, last = swapFight()
    local skip = { [parked[#parked]] = true, [parked[#parked] + 1] = true }
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    local function watch(f)
        world.objects[0].pos, world.objects[0].lin, world.objects[0].ang = rec[f].pos, rec[f].lin, rec[f].ang
        Dynamics.draw(s, { replay_mode = 1, match_frame = f })
    end
    local seen = {}
    for f = 0, last do
        if not skip[f] then
            watch(f)
            seen[f] = { carried(s), s.props[1].pos[1], s.props[2].pos[1] }
        end
    end
    watch(1) -- back
    local worst, same = 0, true
    for f = 1, last do
        if not skip[f] then
            watch(f)
            if carried(s) ~= seen[f][1] then same = false end
            worst = math.max(worst, math.abs(s.props[1].pos[1] - seen[f][2]), math.abs(s.props[2].pos[1] - seen[f][3]))
        end
    end
    T.ok(same, "the same carried")
    T.near(worst, 0, 1e-9, "the same poses")
end)

T.test("replay: a hard hit (40 m/s more in a frame) is a move, not a teleport", function()
    local s = setup(1)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    world.objects[0].pos = { 1, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 0 })
    T.eq(carried(s), "crateA", "taken")
    world.objects[0].pos, world.objects[0].lin = { 1 + 40 * ATMOPLAY.Flight.DT * 3, 0, 1 }, { 40, 0, 0 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 3 }) -- 3 frames later, hit hard in between
    T.eq(carried(s), "crateA", "still crateA")
    T.eq(#s.events, 1, "no release")
end)

T.test("replay: an object that took a prop none is near takes the nearest of its group within MATCH_FAR", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    -- the replay's props drifted from the fight's: the object shows up 2 from crateA (its prop in the fight)
    world.objects[0].pos = { -1, 0, 1 }
    Dynamics.draw(s, { replay_mode = 1, match_frame = 1 })
    T.eq(carried(s), "crateA -", "crateA taken by the wider search")
    T.eq(s.replayMisses.far, 1, "counted")
    T.near(s.props[1].pos[1], -1, 1e-9, "the prop where its object is")
    world.objects[1].pos = { 30, 0, 1 } -- nothing of its group within MATCH_FAR (far is 30 30 1)
    Dynamics.draw(s, { replay_mode = 1, match_frame = 2 })
    T.eq(carried(s), "crateA -", "nothing taken")
    T.eq(s.replayMisses.none, 1, "counted as not found")
end)

T.test("a carried prop tipping over (spinning, its center slow) makes the props it touches real", function()
    stubEngine()
    world.players = { { -2.2, 0, 1 }, { 50, 50, 1 } }
    local _, _, props = Colliders.build(T.lines([[
env_obj tipping
   collide 1 1
   shape box
   pos 0 0 1
   sides 0.4 0.4 0.4
   flag 0
env_obj leaned
   collide 1 1
   shape box
   pos 0.6 0 1
   sides 0.4 0.4 0.4
   flag 0]]))
    local s = Dynamics.new({ { id = 1, shape = "box" }, { id = 2, shape = "box" } }, props, { dradius = 2, fromFrame = 0 })
    for i = 1, 2 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "tipping -", "only the near one is wanted by the player")
    -- it tips toward the other: its center barely moves, its corners do
    world.objects[0].lin, world.objects[0].ang = { 0.05, 0, 0 }, { 0, 3, 0 }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(carried(s), "tipping leaned", "the one it tips onto is real too (else it would sink into it)")
end)

T.test("a prop without a mass line flies with its object's mass in the game (as its real object would)", function()
    stubEngine()
    world.objects[0] = { pos = { 0, 0, 0 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 0.1 } -- the game's mass
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
        { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 } })
    T.near(s.props[1].flightMass, 0.1, 1e-12, "read from its group's pool object")
    set_obj_pos(0, Dynamics.parkPos(1))
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.near(s.props[1].pos[1], -6 + 200 / 0.1 * ATMOPLAY.Flight.DT ^ 2, 1e-9, "thrust 200 on 0.1: ten times the push of 1")
end)

T.test("props overlapping where they start never push each other apart; collide's objects 0 read", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj a
   collide 1 1
   shape box
   pos 0 0 1
   sides 0.5 0.5 0.5
   flag 0
env_obj b
   collide 1 1
   shape box
   pos 0.18 0 1
   rot 0 30 0
   sides 0.5 0.5 0.5
   flag 0
env_obj c
   collide 1 1
   shape box
   pos 3 0 1
   sides 0.5 0.5 0.5
   flag 0
   collide 1 0]]))
    T.eq(props[3].noObjects, true, "objects off (the later collide line)")
    T.eq(props[1].noObjects, nil, "objects on")
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0 })
    T.ok(s.props[1].ignore and s.props[1].ignore[s.props[2]], "a and b overlap: they ignore each other")
    T.ok(not (s.props[1].ignore and s.props[1].ignore[s.props[3]]), "c is apart")
end)

T.test("a carried thrust prop gets the pushes of frames not drawn (low fps)", function()
    local s = setupRocket()
    world.players = { { -6, 0, 1 }, { 50, 50, 1 } } -- next to the rocket: taken at once
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "rocket", "taken")
    T.nearList(world.objects[0].force, { 200, 0, 0 }, 1e-9, "frame 0: one push")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 3 }) -- frames 1 and 2 not drawn
    T.nearList(world.objects[0].force, { 600, 0, 0 }, 1e-9, "frame 3: the pushes of 1, 2 and 3")
end)

T.test("rewind on Full: a prop put back far from home is found by the flights flown again", function()
    stubEngine()
    world.players = { { -20, 0, 1 }, { 50, 50, 1 } }
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO .. [[

env_obj crate
   collide 1 1
   shape box
   pos -20 0 0.7
   sides 0.4 0.4 0.4
   flag 0]]))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
        { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 }, level = "full" })
    set_obj_pos(0, Dynamics.parkPos(1))
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(s.props[2].entry ~= nil, true, "the crate taken")
    -- carried over to x 0 (the fake world's physics) and left there at rest; the players leave
    world.objects[0].pos, world.objects[0].lin = { 0, 0, 0.7 }, { 0, 0, 0 }
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    T.eq(s.props[2].entry, nil, "let go at x 0, far from its home cell")
    local live = {}
    for f = 2, 120 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        live[f] = { s.props[1].pos[1], s.props[2].pos[1] }
    end
    T.ok(live[120][2] > 0.1, "the rocket hit it (woken, pushed along)")
    -- rewound to after the hit: the flights flown again must find the crate where it was let go
    local hit
    for f = 2, 120 do
        if not hit and live[f][2] > 0.01 then hit = f end
    end
    local worst = 0
    for f = hit + 3, 120 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        worst = math.max(worst, math.abs(s.props[1].pos[1] - live[f][1]), math.abs(s.props[2].pos[1] - live[f][2]))
    end
    T.near(worst, 0, 1e-9, "rewound to after the hit and on: the same")
end)

T.test("a prop without a collide line: never taken, even next to a player; still listed (woken by flights); replays don't match it", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj ghost
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   flag 0
env_obj crate
   collide 1 1
   shape box
   pos 1.5 0 1
   sides 0.4 0.4 0.4
   flag 0]]))
    T.eq(props[1].noReal, true, "read")
    local s = Dynamics.new({ { id = 1, shape = "box" }, { id = 2, shape = "box" } }, props, { dradius = 2, fromFrame = 0 })
    for i = 1, 2 do set_obj_pos(i - 1, Dynamics.parkPos(i)) end
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crate -", "only the crate taken, with an object to spare")
    T.ok(s.props[1].cell ~= nil, "the ghost is in the grid")
    -- a replay: an object appearing on the ghost takes the crate (its group's free prop) or nothing, never the ghost
    local r = Dynamics.new({ { id = 1, shape = "box" }, { id = 2, shape = "box" } }, props, { dradius = 2, fromFrame = 0 })
    Dynamics.matchBegin(r, { replay_mode = 1, match_frame = 0 })
    world.objects[0].pos = { 1, 0, 1 }
    world.objects[1].pos = { Dynamics.parkPos(2) } -- parked
    Dynamics.draw(r, { replay_mode = 1, match_frame = 1 })
    T.ok(r.props[1].entry == nil, "the ghost never carried in a replay")
end)

T.test("Collision lines: collide <player> <objects>, no line: both off", function()
    local function c(lines) return { Colliders.collision(lines) } end
    local t = c({})
    T.ok(not t[1] and not t[2], "no line: both off")
    t = c({ collide = "1 0" })
    T.ok(t[1] and not t[2], "player on, objects off")
    t = c({ collide = "0 1" })
    T.ok(not t[1] and t[2], "player off, objects on")
    T.eq(Colliders.collideLine(true, false), "1 0", "written as read")
end)

T.test("props never real (no dynamic pool at all) still fly their thrust", function()
    stubEngine()
    -- a later collide line wins
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO:gsub("thrust 1 200 0 0", "thrust 1 200 0 0\n   collide 0 0")))
    T.eq(props[1].noReal, true, "never real")
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 } })
    world.players = { { -6, 0, 1 }, { 50, 50, 1 } } -- right next to it
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    for f = 1, 10 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    T.ok(s.props[1].pos[1] > -6 + 0.1, "flying on its thrust")
    T.eq(s.props[1].entry, nil, "never carried")
end)

T.test("Collision Player / Objects: what a prop becomes real for", function()
    local function run(line)
        stubEngine()
        local _, _, props = Colliders.build(T.lines([[
env_obj crate
   collide 1 1
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   flag 0
   collide ]] .. line))
        local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0, follow = { 5 } })
        set_obj_pos(0, Dynamics.parkPos(1))
        return s
    end
    -- a player next to it (no dynamic object near)
    local s = run("0 1")
    world.objects[5] = { pos = { 40, 40, 1 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "-", "player off: not real near a player")
    s = run("1 0")
    world.objects[5] = { pos = { 40, 40, 1 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crate", "player on: real near a player")
    -- a dynamic object of the mod next to it, the players away
    s = run("1 0")
    world.players = { { 40, 0, 1 }, { 50, 50, 1 } }
    world.objects[5] = { pos = { 1.5, 0, 1 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "-", "objects off: not real near the mod's dynamic object")
    s = run("0 1")
    world.players = { { 40, 0, 1 }, { 50, 50, 1 } }
    world.objects[5] = { pos = { 1.5, 0, 1 }, lin = { 0, 0, 0 }, ang = { 0, 0, 0 }, mass = 1 }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crate", "objects on: real near it")
end)

T.test("Full, a fight drawn every third frame flies as its replay watched every frame (grid each step)", function()
    local atmo = ROCKET_ATMO .. [[

env_obj crate
   collide 1 1
   shape box
   pos -2 0 0.7
   sides 0.4 0.4 0.4
   flag 0]]
    local function make()
        stubEngine()
        world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
        local colliders, _, props = Colliders.build(T.lines(atmo))
        local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
            { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 }, level = "full" })
        set_obj_pos(0, Dynamics.parkPos(1))
        return s
    end
    local s = make()
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    for f = 3, 120, 3 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end -- several frames a call
    local fight = { s.props[1].pos, s.props[2].pos }
    T.ok(fight[2][1] > -1.9, "the crate was hit")
    local r = make()
    Dynamics.matchBegin(r, { replay_mode = 1, match_frame = 0 })
    for f = 1, 120 do Dynamics.draw(r, { replay_mode = 1, match_frame = f }) end -- one frame a call
    local worst = 0
    for k = 1, 2 do
        for a = 1, 3 do worst = math.max(worst, math.abs(r.props[k].pos[a] - fight[k][a])) end
    end
    T.near(worst, 0, 1e-9, "the same poses")
end)

T.test("movedPose: a moved prop's own pos and rotation (nothing made), nothing at home", function()
    local s = setupRocket()
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(Dynamics.movedPose(s, s.props[1].index), nil, "at home")
    Dynamics.draw(s, { replay_mode = 0, match_frame = 1 })
    local pos, rot = Dynamics.movedPose(s, s.props[1].index)
    T.ok(pos == s.props[1].pos and rot == s.props[1].rot, "its own tables")
    T.eq(Dynamics.movedPose(s, 999), nil, "no such prop")
end)

local Flight = ATMOPLAY.Flight

T.test("ghosts: the prediction is the flights to come (full: a hit and a wake), the props untouched", function()
    stubEngine()
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO .. [[

env_obj crate
   collide 1 1
   shape box
   pos -2 0 0.7
   sides 0.4 0.4 0.4
   flag 0]]))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
        { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 }, level = "full" })
    set_obj_pos(0, Dynamics.parkPos(1))
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } } -- nobody near: nothing is taken
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local rocket, crate = s.props[1], s.props[2]
    local rocketPos, rocketVx, cratePos = rocket.pos, rocket.flight.vel[1], crate.pos
    local budget = Dynamics.PREDICT_MS
    Dynamics.PREDICT_MS = math.huge -- all of it in one call
    local pr = Dynamics.predict(s, 120)
    Dynamics.PREDICT_MS = budget
    T.eq(pr.steps, 120, "120 frames ahead")
    T.ok(rocket.pos == rocketPos and rocket.flight.vel[1] == rocketVx and crate.pos == cratePos and not crate.flight,
        "predicting moved no prop")
    T.eq(Dynamics.predict(s, 120), pr, "the same frame: the same prediction")
    local worst, compared = 0, 0
    for f = 1, 120 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        for _, p in ipairs({ rocket, crate }) do
            local x, y, z = Flight.predictedPose(pr, p, f)
            if x then
                compared = compared + 1
                worst = math.max(worst, math.abs(x - p.pos[1]), math.abs(y - p.pos[2]), math.abs(z - p.pos[3]))
            else
                T.eq(p.pos, cratePos, "no prediction only while still at home (frame " .. f .. ")")
            end
        end
    end
    T.ok(crate.pos[1] > -1.9, "the rocket hit the crate")
    T.ok(compared > 120, "the crate predicted too once woken")
    T.near(worst, 0, 1e-9, "predicted = flown, every frame")
    T.eq(Dynamics.predict(s, 10), pr, "the flights followed it: kept")
    T.eq(pr.base, 120, "from their frame now")
    s.events[#s.events + 1] = { frame = 120, kind = "take" }
    T.eq(Dynamics.predict(s, 10), pr, "a take: kept (the taken prop's ghost is the game's)")
    s.flightStarts = (s.flightStarts or 0) + 1 -- a prop let go flying: a flight the prediction doesn't have
    -- no time budget: the new one is built in one call (with it, a slow call still showed the old one: a flaky test)
    Dynamics.PREDICT_MS = math.huge
    local renewed = Dynamics.predict(s, 10)
    Dynamics.PREDICT_MS = budget
    T.ok(renewed ~= pr, "a release that flies: a new prediction")
end)

T.test("ghosts: a prediction carried over turns goes on exactly, its old poses dropped", function()
    stubEngine()
    local colliders, _, props = Colliders.build(T.lines(ROCKET_ATMO .. [[

env_obj crate
   collide 1 1
   shape box
   pos -2 0 0.7
   sides 0.4 0.4 0.4
   flag 0]]))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props,
        { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 }, level = "full" })
    set_obj_pos(0, Dynamics.parkPos(1))
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local budget = Dynamics.PREDICT_MS
    Dynamics.PREDICT_MS = math.huge
    local pr = Dynamics.predict(s, 40) -- turn 1 waits at frame 0
    for f = 1, 30 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end -- 30 frames played
    T.eq(Dynamics.predict(s, 40), pr, "turn 2 at frame 30: the same prediction")
    T.eq(pr.steps, 70, "extended to 30 + 40")
    T.eq(pr.poses[s.props[1]].first, 30, "frames already played dropped")
    Dynamics.PREDICT_MS = budget
    local worst, compared = 0, 0
    for f = 31, 70 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        for _, p in ipairs(s.props) do
            local x, y, z = Flight.predictedPose(pr, p, f)
            if x and pr.poses[p] then
                compared = compared + 1
                worst = math.max(worst, math.abs(x - p.pos[1]), math.abs(y - p.pos[2]), math.abs(z - p.pos[3]))
            end
        end
    end
    T.ok(compared >= 40, "compared every frame")
    T.near(worst, 0, 1e-9, "carried over: still the flights to come")
end)

T.test("ghosts: play along with the game's ghost loop (its frame and fade), from frame 0", function()
    local s = setupRocket()
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local saved = { get_ghost, get_ghost_length, get_ghost_frame, get_option, set_color, draw_box_m }
    local draws, opts, ghostAt = {}, { ghostenvobj = 1, ghostopacity = 50 }, { 30, 0.5 }
    get_ghost = function() return 2 end
    get_ghost_length = function() return 100 end
    get_ghost_frame = function() return ghostAt[1], ghostAt[2], 99 end
    get_option = function(name) return opts[name] end
    set_color = function(r, g, b, a) draws.alpha = a end
    draw_box_m = function(x) draws[#draws + 1] = x end
    local ws = { replay_mode = 0, match_frame = 0, match_turn_frame = 0 } -- frame 0: no turn frames counted yet
    local still = Dynamics.GHOST_STILL
    Dynamics.GHOST_STILL = -1
    local budget = Dynamics.PREDICT_MS
    Dynamics.PREDICT_MS = math.huge
    T.eq(Dynamics.drawGhosts(s, ws), 1, "the rocket's ghost on frame 0")
    local pr = s.prediction
    T.eq(pr.steps, 99, "the ghost's 100 frames predicted")
    T.near(draws[1], (Flight.predictedPose(pr, s.props[1], 30)), 1e-12, "where the game's ghost is (30 ahead)")
    T.ok(draws[1] > s.props[1].pos[1], "ahead of the rocket")
    T.near(draws.alpha, 0.25, 1e-12, "the ghost opacity, fading with the game's")
    ghostAt = { 70.5, 1 }
    Dynamics.drawGhosts(s, ws)
    T.near(draws[2], (Flight.predictedPose(pr, s.props[1], 70.5)), 1e-12, "on along the loop, between frames")
    T.ok(draws[2] > draws[1], "further on")
    get_ghost_frame = nil
    T.eq(Dynamics.drawGhosts(s, ws), 1, "no game frame: our own loop")
    opts.ghostenvobj = 0
    T.eq(Dynamics.drawGhosts(s, ws), 0, "object ghosts off")
    opts.ghostenvobj = 1
    T.eq(Dynamics.drawGhosts(s, { replay_mode = 1, match_frame = 0 }), 0, "none in replays")
    Dynamics.GHOST_STILL = 1000
    T.eq(Dynamics.drawGhosts(s, { replay_mode = 0, match_frame = 1 }), 0, "frames playing: none")
    local fresh = setupRocket() -- a new state (MGE's reload after an edit): at once, no hold
    Dynamics.matchBegin(fresh, { replay_mode = 0, match_frame = 0 })
    T.eq(Dynamics.drawGhosts(fresh, ws), 1, "a state's first frame shows them at once")
    Dynamics.GHOST_STILL, Dynamics.PREDICT_MS = still, budget
    get_ghost, get_ghost_length, get_ghost_frame, get_option, set_color, draw_box_m =
        saved[1], saved[2], saved[3], saved[4], saved[5], saved[6]
end)

T.test("ghosts: only on screen, the nearest the camera past MAX_GHOSTS, colors as MGE draws them", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj left
   collide 1 1
   shape box
   pos -20 0 1
   sides 0.4 0.4 0.4
   color 1.6 0.5 0.25 1
   flag 0
   thrust 1 0 0 50
env_obj right
   collide 1 1
   shape box
   pos 20 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 50]]))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 } })
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local saved = { get_ghost, get_ghost_length, get_ghost_frame, get_option, set_color, draw_box_m, get_camera_info }
    local drawnAt, colors = {}, {}
    get_ghost = function() return 2 end
    get_ghost_length = function() return 20 end
    get_ghost_frame = function() return 10, 1, 19 end
    get_option = function(name) return name == "ghostopacity" and 100 or 1 end
    set_color = function(r, g, b, a) colors[#colors + 1] = { r, g, b, a } end
    draw_box_m = function(x) drawnAt[#drawnAt + 1] = x end
    local camera = { x = 25, y = 0, z = 2 }
    get_camera_info = function() return { pos = camera } end
    local still, budget, cap = Dynamics.GHOST_STILL, Dynamics.PREDICT_MS, Dynamics.MAX_GHOSTS
    Dynamics.GHOST_STILL, Dynamics.PREDICT_MS = -1, math.huge
    local ws = { replay_mode = 0, match_frame = 0 }
    T.eq(Dynamics.drawGhosts(s, ws), 2, "both under the cap")
    Dynamics.MAX_GHOSTS = 1
    drawnAt = {}
    Dynamics.drawGhosts(s, ws)
    T.ok(#drawnAt == 1 and drawnAt[1] > 0, "over the cap: the one nearest the camera (right)")
    camera = { x = -25, y = 0, z = 2 }
    drawnAt, colors = {}, {}
    Dynamics.drawGhosts(s, ws)
    T.ok(#drawnAt == 1 and drawnAt[1] < 0, "the camera moved: the left one")
    T.eq(table.concat(colors[1], " "), "1 0.5 0.25 1", "a color over 1 drawn as 1")
    Dynamics.MAX_GHOSTS = cap
    drawnAt = {}
    T.eq(Dynamics.drawGhosts(s, ws, function(x) return x > 0 end), 1, "off screen: not drawn")
    T.ok(drawnAt[1] > 0, "the one on screen")
    Dynamics.GHOST_STILL, Dynamics.PREDICT_MS = still, budget
    get_ghost, get_ghost_length, get_ghost_frame, get_option, set_color, draw_box_m, get_camera_info =
        saved[1], saved[2], saved[3], saved[4], saved[5], saved[6], saved[7]
end)

T.test("ghosts: past MAX_GHOSTS only the props nearest the camera are predicted, picked again when it moves away", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj left
   collide 1 1
   shape box
   pos -20 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 50
env_obj right
   collide 1 1
   shape box
   pos 20 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 50]]))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 } })
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local cap, budget = Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS
    Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS = 1, math.huge
    local pr = Dynamics.predict(s, 20, { 25, 0, 2 })
    T.eq(#pr.props, 1, "one predicted")
    T.eq(pr.props[1], s.props[2], "the one nearest the camera")
    T.eq(Dynamics.predict(s, 20, { 27, 0, 2 }), pr, "the camera moved a little: kept")
    local again = Dynamics.predict(s, 20, { -25, 0, 2 })
    T.ok(again ~= pr, "moved away: picked again")
    T.eq(again.props[1], s.props[1], "the other one now")
    s.prediction = nil -- both as far from the camera: the one on screen first
    local seen = Dynamics.predict(s, 20, { 0, 0, 2 }, function(x) return x > 0 end)
    T.eq(seen.props[1], s.props[2], "on screen first")
    Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS = cap, budget
end)

T.test("color: a carried prop's color as the game reads it (0-256, col / colour)", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj crate
   collide 1 1
   shape box
   pos 1 0 1
   sides 0.4 0.4 0.4
   colour 128 64 32 1
   flag 0]]))
    T.eq(props[1].color and props[1].color[1], 128, "colour read as color")
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0 })
    set_obj_pos(0, Dynamics.parkPos(1))
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s), "crate", "taken (a player is next to it)")
    T.near(world.objects[0].color[1], 0.5, 1e-9, "128 painted as 0.5, not white")
    T.near(world.objects[0].color[3], 0.125, 1e-9, "32 as 0.125")
end)

T.test("fight: a prop that fell off the map is let go and not taken again", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    T.eq(carried(s):sub(1, 6), "crateA", "crateA taken")
    -- it falls far below every prop's start, the player stays next to it
    world.objects[0].pos = { 1, 0, s.fallen - 5 }
    world.players[1] = { 1, 0, s.fallen - 5 }
    local events = #s.events
    for f = 1, 5 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    T.eq(s.props[1].entry, nil, "let go")
    local its = {}
    for i = events + 1, #s.events do
        if s.events[i].prop == s.props[1] then its[#its + 1] = s.events[i].kind end
    end
    T.eq(table.concat(its, " "), "release", "once: one release, no take after it")
end)

T.test("replay: a take that matches nothing is counted once", function()
    local s = setup(2)
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    world.objects[0].pos = { 40, 40, 1 } -- out of its parking spot, no prop anywhere near
    for f = 0, 20 do Dynamics.draw(s, { replay_mode = 1, match_frame = f }) end
    T.eq(s.replayMisses.none, 1, "one miss, not one a frame")
end)

T.test("restart: a state made mid-fight resets the pool objects on its first draw", function()
    local s = setup(2)
    -- no match_begin (Atmo Play restarted mid-fight): an object the old instance left carrying sits in the arena
    world.objects[0].pos = { 1, 0, 1 }
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 300 })
    local h = Dynamics.parkPos(1)
    local p = world.objects[0].pos
    T.near(math.abs(p[1] - h) + 0, 0, 1e-9, "parked again (nothing wants a prop there)")
end)

T.test("ghosts: picked again after a camera move, the old ones stay shown until the new prediction covers the ghost", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj left
   collide 1 1
   shape box
   pos -20 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 50
env_obj right
   collide 1 1
   shape box
   pos 20 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 50]]))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 } })
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local cap, budget = Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS
    Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS = 1, math.huge
    local old = Dynamics.predict(s, 20, { 25, 0, 2 })
    T.eq(old.props[1], s.props[2], "the right one picked")
    Dynamics.PREDICT_MS = -1 -- one predicted frame a call
    local shown, calls = old, 0
    repeat
        shown = Dynamics.predict(s, 20, { -25, 0, 2 })
        calls = calls + 1
        if shown == old then T.ok(s.pendingPrediction ~= nil, "a new one building meanwhile") end
    until shown ~= old or calls > 50
    T.ok(calls > 15, "the old one stayed shown while the new one built (" .. calls .. " calls)")
    T.eq(shown.props[1], s.props[1], "then the new one: the left one")
    T.ok(shown.steps >= 20, "covering the ghost's frames")
    T.eq(s.pendingPrediction, nil, "nothing left building")
    Dynamics.dropPrediction(s)
    T.ok(s.prediction == nil and s.pendingPrediction == nil, "ghosts off: both dropped")
    Dynamics.MAX_GHOSTS, Dynamics.PREDICT_MS = cap, budget
end)

T.test("motion: prop_motion read; no line: active with thrust, else waiting", function()
    T.eq(Colliders.motion({}), nil, "no line: start not set")
    T.eq(Colliders.motion({ prop_motion = "0" }), false, "0: waits")
    T.eq(Colliders.motion({ prop_motion = "1" }), true, "1: active")
    T.eq(Colliders.startsActive({}, true), true, "default with thrust: active")
    T.eq(Colliders.startsActive({}, false), false, "default without: waits")
    T.eq(Colliders.startsActive({ prop_motion = "1" }, false), true, "start 1 without thrust: active")
    T.eq(Colliders.startsActive({ prop_motion = "0" }, true), false, "start 0 with thrust: waits")
end)

T.test("motion: a plain prop set active falls and settles from frame 0 with no one near; unset it stays", function()
    local function run(line)
        stubEngine()
        local _, _, props = Colliders.build(T.lines([[
env_obj crate
   collide 1 1
   shape box
   pos 6 0 3
   sides 0.4 0.4 0.4
   flag 0]] .. (line and ("\n   prop_motion " .. line) or "")))
        local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 } })
        set_obj_pos(0, Dynamics.parkPos(1))
        world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
        Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
        for f = 1, 400 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
        return s.props[1]
    end
    local still = run(nil)
    T.eq(still.pos[3], 3, "no line: waits in the air")
    local crate = run("1 0")
    T.near(crate.pos[3], 0.2, 0.01, "active: fell to the ground")
    T.eq(crate.flight, nil, "and came to rest (its flight ended)")
end)

T.test("motion: a waiting thrust prop stays still and unpushed until a player reaches it, then flies on", function()
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj rocket
   collide 1 1
   shape box
   pos 6 0 1
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 200 0 0
   prop_motion 0]]))
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 } })
    set_obj_pos(0, Dynamics.parkPos(1))
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local rocket = s.props[1]
    for f = 1, 10 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    T.eq(rocket.flight, nil, "not flying")
    T.eq(rocket.pos, rocket.home.pos, "still where the atmo has it")
    T.ok(rocket.entry == nil, "waiting: not carried either")
    -- a player walks up to it: taken, active from now; the players leave: let go, it flies on with its thrust
    world.players = { { 6, 0, 1 }, { 120, 120, 1 } }
    Dynamics.draw(s, { replay_mode = 0, match_frame = 11 })
    T.ok(rocket.entry ~= nil, "taken: active")
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    for f = 12, 20 do Dynamics.draw(s, { replay_mode = 0, match_frame = f }) end
    T.ok(rocket.entry == nil and rocket.flight ~= nil, "let go: flying (thrust props never rest)")
    -- a rewind to before the take: waiting again; on past it: active again (the take event)
    Dynamics.rebuild(s, 5)
    T.ok(rocket.entry == nil and rocket.flight == nil, "rewound before the take: waiting")
end)

---Two thrust props far apart, the players at one; the far one may pause (`active`: it's marked Active too)
local function farSetup(active)
    stubEngine()
    local _, _, props = Colliders.build(T.lines([[
env_obj near
   collide 1 1
   shape box
   pos 0 0 5
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 3
env_obj far
   collide 1 1
   shape box
   pos 200 0 5
   sides 0.4 0.4 0.4
   flag 0
   thrust 1 0 0 3
]] .. (active and "\n   prop_motion 1" or "")))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, gravity = { 0, 0, -9.82 }, pauseFar = true })
    world.players = { { 0, 0, 1 }, { 1, 0, 1 } }
    return s
end

---A fight with samples every frame (enter_frame) and draws, as the hosts run it
local function runFar(s, frames, replay)
    local poses = {}
    for f = 0, frames do
        local ws = { replay_mode = replay and 1 or 0, match_frame = f, num_players = 2 }
        if f > 0 then Dynamics.draw(s, ws) end
        Dynamics.sample(s, ws) -- enter_frame at f: where the players are for the step from f
        poses[f] = { s.props[1].pos[3], s.props[2].pos[3] }
    end
    return poses
end

T.test("far props: one far from every player pauses (marked Active too), one near flies", function()
    local s = farSetup(false)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local poses = runFar(s, 60)
    T.ok(poses[60][1] ~= poses[1][1], "the near one flew")
    T.eq(poses[60][2], 5, "the far one paused where it started")
    T.ok(s.props[2].flight ~= nil, "still with its flight (goes on when someone comes near)")
    local a = farSetup(true)
    Dynamics.matchBegin(a, { replay_mode = 0, match_frame = 0 })
    local poses2 = runFar(a, 60)
    T.eq(poses2[60][2], 5, "marked Active: Pause pauses it all the same (the player's choice)")
    -- the player's option off: nothing pauses
    local off = farSetup(false)
    Dynamics.setPauseFar(off, false)
    T.eq(off.pauseFar, true, "a change waits for match_begin")
    Dynamics.matchBegin(off, { replay_mode = 0, match_frame = 0 })
    T.eq(off.pauseFar, false, "taken at match_begin")
    local poses3 = runFar(off, 60)
    T.ok(poses3[60][2] ~= 5, "option off: the far one flew")
end)

T.test("far props: a player walking up wakes the paused one; its replay pauses at the very same frames", function()
    local s = farSetup(false)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local fight = {}
    for f = 0, 80 do
        local ws = { replay_mode = 0, match_frame = f, num_players = 2 }
        -- the player walks over to the far prop from frame 30
        if f >= 30 then world.players[1] = { 185, 0, 1 } end
        if f > 0 and f % 3 ~= 0 then Dynamics.draw(s, ws) end -- some frames not drawn (several steps a draw)
        Dynamics.sample(s, ws)
        fight[f] = s.props[2].pos[3]
    end
    T.eq(fight[25], 5, "paused while everyone was far")
    T.ok(fight[80] ~= 5, "flying once the player came near")
    -- the replay: every frame watched, the same samples taken
    world.players[1] = { 0, 0, 1 }
    Dynamics.matchBegin(s, { replay_mode = 1, match_frame = 0 })
    local worst = 0
    for f = 0, 80 do
        local ws = { replay_mode = 1, match_frame = f, num_players = 2 }
        if f >= 30 then world.players[1] = { 185, 0, 1 } end
        if f > 0 then Dynamics.draw(s, ws) end
        Dynamics.sample(s, ws)
        if f % 3 == 2 or f == 80 then -- the fight's drawn frames (its numbers are per draw)
            worst = math.max(worst, math.abs(s.props[2].pos[3] - fight[f]))
        end
    end
    T.near(worst, 0, 1e-9, "the replay's far prop flew as the fight's")
end)

T.test("far props: a paused one gets no ghost (the prediction wouldn't pause it), a near one does", function()
    local s = farSetup(false)
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    runFar(s, 10)
    local pr = Dynamics.predict(s, 20)
    T.eq(#pr.list, 1, "one ghost")
    T.eq(pr.list[1].of, s.props[1], "the near one's")
end)

T.test("rest: a dropped tower settles on itself and rests; a rewind through it rests the same frames", function()
    stubEngine()
    -- four Active boxes dropped as a tower (light and gripping as the user's test2), on Full, no pool objects (still
    -- props listed all the same: the next one lands on them). Gravity -9.82: at -30 a falling stack still sinks into
    -- itself (the solver's rounds don't hold it; see docs/atmo-play-plan.md)
    local text = {}
    for i = 1, 4 do
        text[#text + 1] = ("env_obj b%d\n   shape box\n   pos %.2f 0 %.2f\n   sides 0.5 0.5 0.5\n" ..
            "   flag 0\n   mass 0.0001\n   friction 10000\n   prop_motion 1"):format(i, (i % 2) * 0.02, 0.3 + (i - 1) * 0.7)
    end
    local colliders, _, props = Colliders.build(T.lines(table.concat(text, "\n")))
    local s = Dynamics.new({}, props, { dradius = 2, fromFrame = 0, statics = colliders, gravity = { 0, 0, -9.82 },
        level = "full" })
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, { replay_mode = 0, match_frame = 0 })
    local poses, restedAt = {}, {}
    for f = 1, 600 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        local row = {}
        for i, p in ipairs(s.props) do
            row[#row + 1] = p.pos[1] row[#row + 1] = p.pos[2] row[#row + 1] = p.pos[3]
            if not p.flight and not restedAt[i] then restedAt[i] = f end
        end
        poses[f] = row
    end
    local flying = 0
    for _, p in ipairs(s.props) do if p.flight then flying = flying + 1 end end
    T.eq(flying, 0, "all at rest by frame 600")
    -- they met: box 2 sat on box 1 for a while (a resting prop is woken and held, not passed through)
    local sat = false
    for f = 1, 600 do if poses[f][6] > 0.6 and poses[f][6] < 0.9 and math.abs(poses[f][3] - 0.25) < 0.05 then sat = true end end
    T.ok(sat, "box 2 rested on box 1 at some point")
    -- a rewind to frame 70 (mid-fall: anchors in the snapshot) and on again: the same poses, the same rest frames
    Dynamics.rebuild(s, 70)
    local worst = 0
    for f = 71, 600 do
        Dynamics.draw(s, { replay_mode = 0, match_frame = f })
        local k = 0
        for _, p in ipairs(s.props) do
            for c = 1, 3 do
                k = k + 1
                worst = math.max(worst, math.abs(p.pos[c] - poses[f][k]))
            end
        end
    end
    T.near(worst, 0, 1e-9, "rewound and played on: the same poses every frame")
end)

T.test("flights hit only static objects with Objects on", function()
    stubEngine()
    local colliders, _, props = Colliders.build(T.lines([[
env_obj wall
   pos 0 0 0
   collide 1 1
env_obj playerOnly
   pos 5 0 0
   collide 1 0
env_obj crate
   pos 10 0 1
   flag 0
   collide 1 1]]))
    T.eq(#colliders, 2, "both solid for the pool")
    local s = Dynamics.new({ { id = 1, shape = "box" } }, props, { dradius = 2, fromFrame = 0, statics = colliders })
    local seen, count = {}, 0
    local function add(c)
        if not seen[c] then seen[c], count = true, count + 1 end
    end
    for _, c in ipairs(s.world.big) do add(c) end
    for _, cell in pairs(s.world.cells) do
        for _, c in ipairs(cell) do add(c) end
    end
    T.eq(count, 1, "one in the flights' world")
    T.ok(seen[colliders[1]] and not seen[colliders[2]], "the wall, not the Player-only one")
end)

---------------------------------------------------------------------------------------------------- atmo events

local FIGHT = function(f) return { replay_mode = 0, match_frame = f } end
local REPLAY = function(f) return { replay_mode = 1, match_frame = f } end

T.test("carry: an atmo event takes a drawn prop's object, kept for its step, then let go; carried: its own object", function()
    local s = setup(2)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } } -- nobody near
    Dynamics.matchBegin(s, FIGHT(0))
    local far = s.props[3]
    T.eq(Dynamics.carry(s, far, 5), 0, "the first free object")
    T.eq(carried(s), "far -", "taken")
    T.nearList(world.objects[0].pos, { 30, 30, 1 }, 1e-9, "at its place")
    T.eq(Dynamics.carry(s, far, 5), 0, "already carried: the same object")
    Dynamics.draw(s, FIGHT(5))
    T.eq(carried(s), "far -", "at rest and unwanted, kept: its change runs this step")
    Dynamics.draw(s, FIGHT(6))
    T.eq(carried(s), "- -", "then let go")
    T.eq(Dynamics.carry(s, { index = 99 }, 7), nil, "not a pooled prop")
end)

T.test("carry: a full pool lets the carried prop farthest from the players go; none while every one runs an action", function()
    local s = setup(1)
    Dynamics.matchBegin(s, FIGHT(0))
    T.eq(carried(s), "crateA", "the player's crate")
    local far = s.props[3]
    T.eq(Dynamics.carry(s, far, 3), 0, "its object")
    T.eq(carried(s), "far", "crateA let go for it")
    T.ok(s.props[1].entry == nil, "crateA drawn again")
    far.eventHeld = true
    local id, why = Dynamics.carry(s, s.props[2], 3)
    T.eq(tostring(id) .. " " .. tostring(why), "nil every pool object of its kind runs an event", "a miss")
end)

T.test("held: a prop running an action keeps its object (at rest, unwanted, a full pool) until it ends", function()
    local s = setup(1)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, FIGHT(0))
    local far = s.props[3]
    Dynamics.carry(s, far, 1)
    far.eventHeld = true
    for f = 1, 4 do Dynamics.draw(s, FIGHT(f)) end
    T.eq(carried(s), "far", "held")
    world.players[1] = { 1, 0, 1 } -- crateA wanted now, the pool full
    Dynamics.draw(s, FIGHT(5))
    T.eq(carried(s), "far", "not evicted for a player's prop")
    far.eventHeld = nil
    Dynamics.draw(s, FIGHT(6))
    T.eq(carried(s), "-", "let go when it ends")
    Dynamics.draw(s, FIGHT(7))
    T.eq(carried(s), "crateA", "the player's crate next")
end)

T.test("replay: a take an atmo event made goes to its hinted prop, however far; with others in the same frame", function()
    local s = setup(3)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, REPLAY(0))
    Dynamics.hint(s, s.props[3], 5, { 10, 0, 1 }) -- far put at 10 0 1 by a Place
    world.objects[0].pos = { 10, 0, 1 }
    Dynamics.draw(s, REPLAY(5))
    T.eq(carried(s), "far - -", "the hinted prop, 20 away")
    T.eq(s.replayMisses.far + s.replayMisses.none, 0, "no miss")
    Dynamics.hint(s, s.props[2], 7, { 20, 0, 1 }) -- crateB put at 20 0 1
    world.objects[1].pos = { 1, 0, 1 } -- and a plain take of crateA where it lies
    world.objects[2].pos = { 20, 0, 1 }
    Dynamics.draw(s, REPLAY(7))
    T.eq(carried(s), "far crateA crateB", "each take its own")
    Dynamics.hint(s, s.props[1], 8, nil)
    Dynamics.draw(s, REPLAY(8 + Dynamics.HINT_KEEP + 1))
    T.eq(next(s.hints), nil, "a hint no take came for is dropped")
end)

T.test("sizes: a Size event's prop keeps its object's size when let go (fights, replays); rebuilds before it don't", function()
    local s = setup(1)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, FIGHT(0))
    local far = s.props[3]
    far.resizes = true
    local r = far.radius
    Dynamics.carry(s, far, 1)
    set_obj_sides(0, 1, 2, 3) -- the event
    Dynamics.draw(s, FIGHT(1))
    Dynamics.draw(s, FIGHT(2))
    T.eq(carried(s), "-", "let go")
    T.nearList(far.sides, { 1, 2, 3 }, 1e-9, "its new size")
    T.ok(far.radius > r, "and reach")
    local own = Dynamics.PARK_SIDE
    T.nearList(world.objects[0].sides, { own, own, own }, 1e-9, "the object back to its own")
    Dynamics.rebuild(s, 1)
    T.nearList(far.sides, { 0.4, 0.4, 0.4 }, 1e-9, "before it: the atmo's size")

    local w = setup(1)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(w, REPLAY(0))
    w.props[3].resizes = true
    Dynamics.hint(w, w.props[3], 2, nil)
    world.objects[0].pos, world.objects[0].sides = { 30, 30, 1 }, { 1, 2, 3 }
    Dynamics.draw(w, REPLAY(2))
    T.eq(carried(w), "far", "taken in the replay")
    world.objects[0].pos, world.objects[0].sides = { Dynamics.parkPos(1) }, { 0.4, 0.4, 0.4 }
    Dynamics.draw(w, REPLAY(3))
    T.nearList(w.props[3].sides, { 1, 2, 3 }, 1e-9, "as last seen carried, not the parked object's")
end)

T.test("atmo events on props, end to end: the fight acts through pool objects; its replay, fed the recorded objects " ..
    "and the log, puts every prop where the fight did", function()
    local Events = ATMOPLAY.Events
    local function copy3(v) return v and { v[1], v[2], v[3] } or nil end
    local function recorded() -- what the replay keeps: each object's place, speeds and size
        local r = {}
        for id, o in pairs(world.objects) do
            r[id] = { pos = copy3(o.pos), lin = copy3(o.lin), ang = copy3(o.ang), sides = copy3(o.sides), rot = o.rot }
        end
        return r
    end
    local function newSet(d)
        d.props[3].events = "3 pos 10 0 1"
        d.props[2].events = "5 move 0 0 2; 9 sides 0.8 0.8 0.8"
        local set = Events.new(Events.atmoObjects(d.props), { log = 199 })
        Events.useProps(set, d)
        return set
    end
    local s = setup(2)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    local set = newSet(s)
    Dynamics.matchBegin(s, FIGHT(0))
    Events.matchBegin(set, FIGHT(0))
    local rec = { [0] = recorded() }
    for f = 1, 20 do
        Events.draw(set, FIGHT(f)) -- as the runtime: events, then the props
        Dynamics.draw(s, FIGHT(f))
        rec[f] = recorded()
    end
    local fight = {}
    for i, p in ipairs(s.props) do fight[i] = string.format("%.6f %.6f %.6f %.3f", p.pos[1], p.pos[2], p.pos[3], p.sides[1]) end
    T.eq(carried(s), "- -", "every object let go")
    T.eq(fight[3]:sub(1, 27), "10.000000 0.000000 1.000000", "far placed")
    T.eq(fight[2], "1.500000 0.000000 3.000000 0.800", "crateB moved up, its size kept")

    local r = setup(2)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    local watched = newSet(r)
    Dynamics.matchBegin(r, REPLAY(0))
    Events.matchBegin(watched, REPLAY(0))
    for f = 1, 21 do
        world.objects = {}
        for id, o in pairs(rec[f - 1]) do world.objects[id] = o end -- frame f shows what the draw at f - 1 set
        Events.watch(watched, REPLAY(f))
        Dynamics.draw(r, REPLAY(f))
    end
    local replay = {}
    for i, p in ipairs(r.props) do replay[i] = string.format("%.6f %.6f %.6f %.3f", p.pos[1], p.pos[2], p.pos[3], p.sides[1]) end
    T.eq(table.concat(replay, " | "), table.concat(fight, " | "), "the same places and sizes")
    T.eq(r.replayMisses.far + r.replayMisses.none, 0, "every take matched")
end)

T.test("carry: an action's last step on a carried prop keeps it a step more: let go from what the game made of it", function()
    local s = setup(1)
    world.players = { { 100, 100, 1 }, { 120, 120, 1 } }
    Dynamics.matchBegin(s, FIGHT(0))
    local far = s.props[3]
    Dynamics.carry(s, far, 1)
    far.eventHeld = true
    for f = 1, 9 do Dynamics.draw(s, FIGHT(f)) end
    -- the action's last step at 10: placed up high, still (events run before the props' step)
    far.eventHeld = nil
    Dynamics.carry(s, far, 10)
    world.objects[0].pos, world.objects[0].lin = { 30, 30, 2 }, { 0, 0, 0 }
    Dynamics.draw(s, FIGHT(10))
    T.eq(carried(s), "far", "kept: its step hasn't run")
    world.objects[0].pos, world.objects[0].lin = { 30, 30, 1.999 }, { 0, 0, -0.06 } -- the game's step: falling
    Dynamics.draw(s, FIGHT(11))
    T.eq(carried(s), "-", "let go")
    T.ok(far.flight ~= nil, "falling on drawn, as its replay sees it")
end)
