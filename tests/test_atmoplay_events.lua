-- atmoplay/events.lua: events lines read, ranges rolled per fight, fired once per frame in fights, nothing in
-- replays, repairs after a replay put changed objects at 0,0,0
local T = ...
local Events = ATMOPLAY.Events

---A fake world: objects by 0-based id (box, unturned unless set), players' joints and bodies; every set call logged
local function world(test)
    local w = { objects = {}, log = {}, joints = {}, bodies = {}, injury = {}, lost = {} }
    local names = { "get_obj_pos", "set_obj_pos", "get_obj_sides", "set_obj_sides", "set_obj_rot",
        "set_obj_linear_vel", "set_obj_angular_vel", "get_obj_flag", "get_obj_shape", "get_obj_rot", "set_obj_rot_m",
        "get_joint_pos", "get_body_info", "get_player_info", "get_joint_dismember" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local function obj(id)
        w.objects[id] = w.objects[id] or { pos = { 0, 0, 0 }, sides = { 1, 1, 1 }, shape = 1 }
        return w.objects[id]
    end
    get_obj_pos = function(id) local o = obj(id) return o.pos[1], o.pos[2], o.pos[3] end
    get_obj_sides = function(id) local o = obj(id) return o.sides[1], o.sides[2], o.sides[3] end
    get_obj_flag = function(id) return obj(id).flag or 8 end
    get_obj_shape = function(id) return obj(id).shape end
    get_obj_rot = function(id)
        if obj(id).rotTB == false then return nil end -- the game gave nothing
        return obj(id).rotTB or { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 }
    end
    get_joint_pos = function(p, j)
        local at = (w.joints[p] or {})[j] or { 100, 100, 100 }
        return at[1], at[2], at[3]
    end
    get_body_info = function(p, b)
        local body = (w.bodies[p] or {})[b] or { pos = { 100, 100, 100 }, sides = { 0.2, 0.2, 0.2 } }
        return { pos = { x = body.pos[1], y = body.pos[2], z = body.pos[3] },
            sides = { x = body.sides[1], y = body.sides[2], z = body.sides[3] } }
    end
    get_player_info = function(p) return { injury = w.injury[p] or 0 } end
    get_joint_dismember = function(p, j) return (w.lost[p] or {})[j] == true end
    local function logged(name, field)
        return function(id, x, y, z)
            w.log[#w.log + 1] = string.format("%s %d %g %g %g", name, id, x, y, z)
            if field then obj(id)[field] = { x, y, z } end
        end
    end
    set_obj_pos, set_obj_sides = logged("pos", "pos"), logged("sides", "sides")
    set_obj_rot, set_obj_linear_vel, set_obj_angular_vel = logged("rot"), logged("vel"), logged("spin")
    set_obj_rot_m = function(id, tb)
        w.log[#w.log + 1] = string.format("rotm %d %.3f %.3f", id, tb.r0, tb.r4) -- the x axis' x and y
        obj(id).rotTB = tb
    end
    local savedRandom, savedRoll = Events.random, Events.roll
    local ok, err = pcall(test, w, obj)
    Events.random, Events.roll = savedRandom, savedRoll
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    if not ok then error(err, 0) end
end

local function ws(frame, replay) return { match_frame = frame, replay_mode = replay and 1 or 0 } end
local function since(w, n) local out = {} for i = n + 1, #w.log do out[#out + 1] = w.log[i] end return out end

T.test("events: lines read, ranges and errors", function()
    local specs, errors = Events.parse("120 move 0 0 5; 200~300 spin -1~1 0 8 ;  ; 5 fly 1 2 3; x pos 1 2 3; 1 pos 1 2")
    T.eq(#specs, 2, "two good events")
    T.eq(specs[1].frame[1], 120, "a frame")
    T.eq(specs[2].frame[2], 300, "a frame range")
    T.eq(specs[2].values[1][1], -1, "a negative range")
    T.eq(#errors, 3, "unknown kind, bad frame, two numbers")
    T.eq(Events.parse("10~5 pos 3~1 0 0")[1].values[1][2], 3, "a range written high to low")
    T.eq(#Events.parse(""), 0, "nothing")
end)

T.test("events: who takes what (statics no velocities, joint-linked only velocities)", function()
    local static = { id = 1, text = "1 pos 0 0 1; 2 vel 1 0 0", dynamic = false }
    local linked = { id = 2, text = "1 move 0 0 1; 2 spin 0 0 3", dynamic = true, linked = true }
    local set = Events.new({ static, linked })
    T.eq(#set.specs, 2, "static pos, linked spin")
    T.eq(set.specs[1].spec.kind, "pos", "static pos kept")
    T.eq(set.specs[2].spec.kind, "spin", "linked spin kept")
    T.eq(#set.errors, 2, "static vel, linked move reported")
    T.eq(Events.new({ { id = 1, text = "1 vel 1 0 0", dynamic = false } }), nil, "nothing usable: no set")
end)

T.test("events: frame 0 at match_begin, later ones once per frame in order; frames roll at the start, values each fire", function()
    world(function(w, obj)
        obj(0).pos = { 4, 6, 0.25 }
        local rolls = { 0.5, 0, 1 }
        local i = 0
        Events.roll = function() i = i + 1 return rolls[(i - 1) % #rolls + 1] end
        local set = Events.new({ { id = 1, text = "5 move 0 0 1; 0 pos 4 6 1~3; 5 sides 2 2 2", dynamic = false },
            { id = 2, text = "3~9 vel 0 0 5", dynamic = true } })
        Events.matchBegin(set, ws(0))
        T.eq(table.concat(w.log, "|"), "pos 0 4 6 1", "frame 0: z took the second roll (0); the first, 0.5, made 3~9 frame 6")
        local n = #w.log
        Events.draw(set, ws(0))
        Events.draw(set, ws(4))
        T.eq(#since(w, n), 0, "nothing before frame 5")
        Events.draw(set, ws(5))
        T.eq(table.concat(since(w, n), "|"), "pos 0 4 6 2|sides 0 2 2 2", "frame 5: move from where it is, sides")
        n = #w.log
        Events.draw(set, ws(7))
        T.eq(table.concat(since(w, n), "|"), "vel 1 0 0 5", "frame 6 fired late at 7")
        n = #w.log
        Events.draw(set, ws(7))
        Events.draw(set, ws(9))
        T.eq(#since(w, n), 0, "each event once")
    end)
end)

T.test("events: replays set nothing; back in the fight earlier events count as done, broken objects repaired", function()
    world(function(w, obj)
        Events.roll = function() return 0 end
        local set = Events.new({ { id = 1, text = "0 pos 4 6 1.5; 0 sides 1 1 2; 50 move 0 0 1", dynamic = false } })
        Events.matchBegin(set, ws(0))
        local n = #w.log
        Events.draw(set, ws(10, true))
        T.eq(#since(w, n), 0, "a replay: nothing")
        obj(0).pos, obj(0).sides = { 0, 0, 0 }, { 0, 0, 0 } -- what R before the first Space leaves
        Events.draw(set, ws(5))
        T.eq(table.concat(since(w, n), "|"), "pos 0 4 6 1.5|rotm 0 1.000 0.000|sides 0 1 1 2",
            "repaired from the latest results, the turn from before its first change")
        n = #w.log
        Events.draw(set, ws(50))
        T.eq(table.concat(since(w, n), "|"), "pos 0 4 6 2.5", "later events still fire")
        n = #w.log
        Events.draw(set, ws(60, true))
        Events.draw(set, ws(60))
        T.eq(#since(w, n), 0, "back past everything, objects fine: nothing set")
    end)
end)

T.test("events: repairs put back what the events didn't set: the start, else the file", function()
    world(function(w, obj)
        obj(0).pos, obj(0).sides = { 1, 2, 3 }, { 2, 2, 2 }
        local set = Events.new({ { id = 1, text = "5 move 0 0 1", dynamic = false },
            { id = 2, text = "50 pos 1 1 1", dynamic = false, pos = { 7, 8, 9 }, sides = { 3, 3, 3 } } })
        Events.matchBegin(set, ws(0))
        Events.draw(set, ws(5))
        Events.draw(set, ws(10, true))
        obj(0).pos, obj(0).sides = { 0, 0, 0 }, { 0, 0, 0 }
        obj(1).pos, obj(1).sides = { 0, 0, 0 }, { 0, 0, 0 }
        local n = #w.log
        Events.draw(set, ws(10))
        T.eq(table.concat(since(w, n), "|"), "pos 0 1 2 4|rotm 0 1.000 0.000|sides 0 2 2 2|pos 1 7 8 9|sides 1 3 3 3",
            "moved: its place, its size from before; not changed yet: the file's")
    end)
end)

T.test("events: an opened replay's fight (E) rolls fresh, fires only what's ahead", function()
    world(function(w)
        Events.roll = function() return 0 end
        local set = Events.new({ { id = 1, text = "0 pos 1 1 1; 20 pos 2 2 2", dynamic = false } })
        Events.matchBegin(set, ws(0, true))
        T.eq(#w.log, 0, "replay match_begin: nothing")
        Events.draw(set, ws(10))
        T.eq(#w.log, 0, "back at frame 10: frame 0 is in the replay")
        Events.draw(set, ws(20))
        T.eq(table.concat(w.log, "|"), "pos 0 2 2 2", "frame 20 fires")
    end)
end)

T.test("events: fromFrame 1 (MGE) keeps frame 0 as the file, fires it at frame 1", function()
    world(function(w)
        local set = Events.new({ { id = 1, text = "0 pos 1 1 1", dynamic = false } }, { fromFrame = 1 })
        Events.matchBegin(set, ws(0))
        Events.draw(set, ws(0))
        T.eq(#w.log, 0, "nothing at frame 0")
        Events.draw(set, ws(1))
        T.eq(table.concat(w.log, "|"), "pos 0 1 1 1", "at frame 1")
    end)
end)

T.test("events: objects from a read mod (dynamic by the live flag, joint-linked)", function()
    world(function(_, obj)
        obj(1).flag = 0
        local file = ATMOPLAY.Format.read({
            "env_obj 1", "    shape box", "    #atmoplay events 5 pos 1 2 3",
            "env_obj 2", "    shape box", "    flag 8", "    #atmoplay events 5 vel 0 0 1",
            "env_obj 3", "    shape box",
            "env_obj_joint 1 2 3",
        })
        local objects = Events.objects(file)
        T.eq(#objects, 2, "two with events")
        T.eq(objects[1].text, "5 pos 1 2 3", "the line without its prefix")
        T.eq(objects[1].dynamic, false, "flag 8 by the game")
        T.eq(objects[2].dynamic, true, "the live flag wins over the file's")
        T.eq(objects[2].linked, true, "joint-linked")
    end)
end)

T.test("events: a size range through 0 never sets 0 (it crashes physics)", function()
    world(function(w)
        Events.roll = function() return 0 end -- the range's low end
        local set = Events.new({ { id = 1, text = "0 sides -1~2 1 -3", dynamic = false } })
        Events.matchBegin(set, ws(0))
        T.eq(w.log[1], "sides 0 1 1 3", "-1 and -3 as sizes 1 and 3")
        Events.roll = function() return 1 / 3 end -- -1 + 3 / 3 = 0
        set = Events.new({ { id = 1, text = "0 sides -1~2 1 1", dynamic = false } })
        Events.matchBegin(set, ws(0))
        T.eq(w.log[2], "sides 0 0.0001 1 1", "0: the smallest size")
    end)
end)

---Draws frames from..to; returns "frame: set call" for every call made
local function play(set, w, from, to)
    local out = {}
    for f = from, to do
        local n = #w.log
        Events.draw(set, ws(f))
        for _, line in ipairs(since(w, n)) do out[#out + 1] = f .. ": " .. line end
    end
    return out
end

T.test("events: when + do read (triggers, repeats, modifiers, ongoing actions); what can't be read", function()
    local specs, errors = Events.parse(table.concat({
        "at 10 every 20~30 x3 move 0 0 1",
        "5 every 10 vel 0 0 1",
        "enter p1 box 0 0 1 2 2 1.5 3 each wait 5~10 chase near head 4 for 200",
        "touch any face p2",
        "inside #3 box 1 2 3 -4 4 4 orbit 0 0 2",
        "points p2 500 bob 0 0 1 60 for 120",
        "dismember any 2 pos 1 2 3",
        "after 1 wait 30 sides 2 2 2",
        "enter p5 pos 1 1 1",
        "touch p1 chase p1 for 10",
        "10 bob 0 0 1 0",
        "after 0 pos 1 1 1",
        "10 move 0 0 1 extra",
        "enter p1 #2 move 0 0 1",
        "inside #3 box 1 2 3 4 5 move 0 0 1",
    }, "; "))
    T.eq(#specs, 8, "eight read")
    T.eq(table.concat(errors, "|"):gsub(" [^|]*", ""), "who?|numbers?|period?|after|extra|area?|area?",
        "seven not, each says why (an object as an area, five numbers)")
    local a, b, c, d, e, f, g, h = unpack(specs)
    T.eq(a.when .. a.every[1] .. "-" .. a.every[2] .. " x" .. a.times, "at20-30 x3", "repeats")
    T.eq(#Events.parse("5 every 10 until 100 vel 0 0 1"), 0, "until: gone (x times only)")
    T.eq(table.concat({ c.when, c.who, table.concat(c.box, ","), c.joints, tostring(c.each), c.wait[2], c.kind, c.target,
        c.part, c.values[1][1], c.duration[1] }, " "), "enter p1 0,0,1,2,2,1.5 3 true 10 chase any 0 4 200",
        "a player entering an area")
    T.eq(table.concat({ d.when, d.who, tostring(d.area), d.kind, d.target, tostring(d.part), #d.values }, " "),
        "touch any nil face p2 nil 0", "touching its own object; face takes no numbers")
    T.eq(table.concat({ e.when, e.object, table.concat(e.box, ","), e.kind, #e.values }, " "), "inside 3 1,2,3,4,4,4 orbit 3",
        "an object inside (sizes positive)")
    T.eq(table.concat({ f.when, f.who, f.value, f.kind, f.values[4][1], f.duration[2] }, " "), "points p2 500 bob 60 120",
        "points")
    T.eq(g.when .. g.value, "dismember2", "dismembers")
    T.eq(h.when .. h.after .. " " .. h.wait[1] .. " " .. h.index, "after1 30 8", "after; its place in the line")
    T.eq(Events.parse("x pos 1 1 1; 5 pos 1 1 1")[1].index, 2, "unreadable parts count in the places")
end)

T.test("events: a frame takes no wait / each; x0 repeats with no limit; every due event fires in its frame", function()
    local specs, errors = Events.parse("5 wait 20 move 0 0 1; 5 each move 0 0 1; 10 every 5 x0 move 0 0 1")
    T.eq(table.concat(errors, "|"):gsub(" [^|]*", ""), "wait?|wait?", "wait / each after a frame: not read")
    T.eq(#specs == 1 and tostring(specs[1].times), "nil", "x0: no limit")
    world(function(w)
        local objects = {}
        for id = 1, 70 do objects[id] = { id = id, text = "0 pos 1 1 1", dynamic = false } end
        Events.matchBegin(Events.new(objects), ws(0))
        T.eq(#w.log, 70, "70 at frame 0, all of them")
    end)
end)

T.test("events: chase on statics (by place) and dynamics, not joint-linked statics; face / orbit / bob not linked", function()
    T.ok(Events.allowed({ dynamic = false }, "chase"), "static chase")
    T.ok(not Events.allowed({ dynamic = false, linked = true }, "chase"), "joint-linked static: none")
    T.ok(Events.allowed({ dynamic = true, linked = true }, "chase"), "joint-linked dynamic: by velocity")
    T.ok(not Events.allowed({ dynamic = true, linked = true }, "bob"), "joint-linked: no places")
end)

T.test("events: repeats every N frames, x times or without end; each repeat rolls its gap", function()
    world(function(w)
        Events.roll = function() return 0 end
        local set = Events.new({ { id = 1, text = "10 every 20 x3 move 1 0 0", dynamic = false },
            { id = 2, text = "5 every 10 x3 move 0 1 0", dynamic = false },
            { id = 3, text = "0 every 10~20 x2 move 0 0 1", dynamic = false } })
        Events.matchBegin(set, ws(0))
        local out = play(set, w, 1, 80)
        T.eq(table.concat(w.log, "|"):match("^[^|]*"), "pos 2 0 0 1", "frame 0")
        T.eq(table.concat(out, "|"), "5: pos 1 0 1 0|10: pos 0 1 0 0|10: pos 2 0 0 2|15: pos 1 0 2 0|25: pos 1 0 3 0|" ..
            "30: pos 0 2 0 0|50: pos 0 3 0 0", "x3: 10 30 50; x3: 5 15 25; 10~20 rolled 10: 0 10")
    end)
end)

T.test("events: a player entering an area (joints inside), once or each time, after a wait", function()
    world(function(w, obj)
        local set = Events.new({ { id = 2, text = "enter p1 box 0 0 1 2 2 2 2 move 0 0 1; " ..
            "enter any box 0 0 1 2 2 2 each wait 3 move 1 0 0",
            dynamic = false } })
        Events.matchBegin(set, ws(0))
        local out = play(set, w, 1, 1)
        T.eq(#out, 0, "nobody inside")
        w.joints[0] = { [0] = { 0, 0, 1 }, [1] = { 0.5, 0, 1.5 } }
        out = play(set, w, 2, 3)
        T.eq(table.concat(out, "|"), "2: pos 1 0 0 1", "two joints inside: the first at once, the second waits")
        w.joints[0] = {}
        out = play(set, w, 4, 5)
        T.eq(table.concat(out, "|"), "5: pos 1 1 0 1", "the wait over")
        w.joints[0] = { [3] = { 0, 0, 0.5 } }
        out = play(set, w, 6, 9)
        T.eq(table.concat(out, "|"), "9: pos 1 2 0 1", "in again: each fires again, once doesn't")
    end)
end)

T.test("events: touch (a body within the shape plus a margin), an object inside, points, dismembers", function()
    world(function(w, obj)
        obj(0).pos = { 0, 0, 0 } -- a box 1 1 1
        obj(1).pos = { 5, 0, 0 }
        local set = Events.new({ { id = 1, text = "touch p1 pos 9 9 9", dynamic = false },
            { id = 2, text = "inside #2 box 9 9 9 1 1 1 sides 2 2 2", dynamic = false },
            { id = 3, text = "points p1 100 pos 1 1 1; dismember p2 2 pos 2 2 2", dynamic = false } })
        Events.matchBegin(set, ws(0))
        w.bodies[0] = { [3] = { pos = { 0.66, 0, 0 }, sides = { 0.2, 0.2, 0.2 } } } -- 0.16 off: no
        T.eq(#play(set, w, 1, 1), 0, "near, not touching")
        w.bodies[0] = { [3] = { pos = { 0.64, 0, 0 }, sides = { 0.2, 0.2, 0.2 } } } -- 0.14 off: radius 0.1 + 0.05
        obj(0).rotTB = false
        T.eq(table.concat(play(set, w, 2, 2), "|"), "2: pos 0 9 9 9", "touching (no rotation read: not turned)")
        obj(0).rotTB = nil
        obj(1).pos = { 9, 9, 8.4 }
        T.eq(#play(set, w, 3, 3), 0, "just under the area")
        obj(1).pos = { 9, 9, 9.3 }
        T.eq(table.concat(play(set, w, 4, 4), "|"), "4: sides 1 2 2 2", "inside the area")
        w.injury[1] = 100 -- p2 lost 100: p1's points
        w.lost[1] = { [4] = true }
        T.eq(table.concat(play(set, w, 5, 5), "|"), "5: pos 2 1 1 1", "points")
        w.lost[1][7] = true
        T.eq(table.concat(play(set, w, 6, 6), "|"), "6: pos 2 2 2 2", "two dismembered")
    end)
end)

T.test("events: after another event (chains, waits, same frame)", function()
    world(function(w)
        local set = Events.new({ { id = 1, text = "10 move 1 0 0; after 1 wait 5 move 0 1 0; after 2 move 0 0 1",
            dynamic = false } })
        Events.matchBegin(set, ws(0))
        T.eq(table.concat(play(set, w, 1, 20), "|"), "10: pos 0 1 0 0|15: pos 0 1 1 0|15: pos 0 1 1 1",
            "the second 5 frames later, the third with it")
    end)
end)

T.test("events: ongoing actions: chase (statics step, dynamics get speed), the rate, the end", function()
    world(function(w, obj)
        w.bodies[0] = { [2] = { pos = { 10, 0, 0 }, sides = { 0.2, 0.2, 0.2 } } } -- p1's chest
        local set = Events.new({ { id = 1, text = "0 chase p1 5 for 3", dynamic = false },
            { id = 2, text = "0 chase near 2", dynamic = true } })
        obj(1).pos = { 10, 4, 0 }
        Events.matchBegin(set, ws(0))
        T.eq(#w.log, 0, "started at frame 0, first step at 1")
        T.eq(table.concat(play(set, w, 1, 4), "|"), "1: pos 0 0.03 0 0|1: vel 1 0 -2 0|2: pos 0 0.06 0 0|" ..
            "2: vel 1 0 -2 0|3: pos 0 0.09 0 0|3: vel 1 0 -2 0|4: vel 1 0 -2 0", "5 a second, 0.006 s frames; ends at 3")
        w.log = {}
        obj(0).pos = { 0, 0, 0 }
        set = Events.new({ { id = 1, text = "0 chase p1 5", dynamic = false } }, { rate = 2 })
        Events.matchBegin(set, ws(0))
        T.eq(table.concat(play(set, w, 1, 4), "|"), "2: pos 0 0.06 0 0|4: pos 0 0.12 0 0", "rate 2: every other frame")
    end)
end)

T.test("events: face (turned about z, x axis at the target), orbit (radius and height kept), bob (a smooth swing)", function()
    world(function(w, obj)
        w.bodies[0] = { [2] = { pos = { 0, 5, 0 }, sides = { 0.2, 0.2, 0.2 } } }
        obj(1).pos = { 2, 0, 1 }
        local set = Events.new({ { id = 1, text = "0 face p1", dynamic = false },
            { id = 2, text = "0 orbit 0 0 1.2", dynamic = false }, { id = 3, text = "0 bob 0 0 2 100", dynamic = false } })
        Events.matchBegin(set, ws(0))
        local out = play(set, w, 1, 1)
        T.eq(out[1], "1: rotm 0 0.000 1.000", "x axis toward +y")
        local p = obj(1).pos
        T.near(math.sqrt(p[1] ^ 2 + p[2] ^ 2), 2, 1e-9, "orbit radius kept")
        T.near(math.atan2(p[2], p[1]), 1.2 * 0.006 / 2, 1e-9, "1.2 a second along the circle")
        T.eq(p[3], 1, "height kept")
        play(set, w, 2, 50)
        T.near(obj(2).pos[3], 2, 1e-9, "half a period: the full offset")
        play(set, w, 51, 100)
        T.near(obj(2).pos[3], 0, 1e-9, "a period: back")
        set = Events.new({ { id = 3, text = "0 chase p1 1; 2 bob 0 0 1 10", dynamic = false } })
        Events.matchBegin(set, ws(0))
        play(set, w, 1, 2)
        T.eq(#set.runs .. set.runs[1].kind, "1bob", "a new action replaces the object's running one")
    end)
end)

T.test("events: face turns a chosen side; shoot puts it just off its gun's side and sends it along", function()
    local specs, errors = Events.parse("0 face p1 head -y; 5 shoot #2 z 10~12; 5 face p1 z; 5 shoot 3; 5 shoot #2 3")
    T.eq(#specs, 3, "face with a side, shoot with and without one")
    T.eq(table.concat({ specs[1].side, specs[2].source, specs[2].side, specs[2].values[1][2], tostring(specs[3].side) },
        " "), "-y 2 z 12 nil", "read")
    T.eq(table.concat(errors, "|"):gsub(" [^|]*", ""), "side?|from?", "face up / down: tilt only; shoot needs a gun")
    T.ok(Events.allowed({ dynamic = true }, "shoot") and not Events.allowed({ dynamic = false }, "shoot")
        and not Events.allowed({ dynamic = true, linked = true }, "shoot"), "shots: dynamics, not joint-linked")
    world(function(w, obj)
        w.bodies[0] = { [2] = { pos = { 5, 0, 1 }, sides = { 0.2, 0.2, 0.2 } } }
        obj(1).pos = { 0, 0, 1 }
        obj(2).sides = { 0.2, 0.2, 0.2 }
        local set = Events.new({ { id = 2, text = "0 face p1 y", dynamic = false },
            { id = 3, text = "5 shoot #2 y 10; 9 shoot #2 -z 3", dynamic = true } })
        Events.matchBegin(set, ws(0))
        play(set, w, 1, 5)
        T.nearList(obj(2).pos, { 0.65, 0, 1 }, 1e-9, "off the y side (turned to +x): 0.5 + 0.1 + 0.05")
        local vel = nil
        for _, line in ipairs(w.log) do
            if line:match("^vel 2 ") then vel = line end
        end
        local vx, vy, vz = vel:match("^vel 2 (%S+) (%S+) (%S+)")
        T.nearList({ tonumber(vx), tonumber(vy), tonumber(vz) }, { 10, 0, 0 }, 1e-9, "sent along it")
        play(set, w, 6, 9)
        T.nearList(obj(2).pos, { 0, 0, 0.35 }, 1e-9, "-z: out of the bottom")
    end)
    world(function(w, obj)
        w.bodies[0] = { [2] = { pos = { 5, 0, 6 }, sides = { 0.2, 0.2, 0.2 } } } -- up at 45 degrees
        obj(1).pos = { 0, 0, 1 }
        obj(2).sides = { 0.2, 0.2, 0.2 }
        obj(3).pos = { 0, 5, 1 }
        local set = Events.new({ { id = 2, text = "0 face p1 tilt", dynamic = false },
            { id = 3, text = "5 shoot #2 10", dynamic = true },
            { id = 4, text = "0 face p1 -z tilt", dynamic = false } })
        Events.matchBegin(set, ws(0))
        play(set, w, 1, 5)
        local h = math.sqrt(0.5)
        T.nearList(obj(2).pos, { 0.65 * h, 0, 1 + 0.65 * h }, 1e-9, "tilted: shot up along its x side")
        local f = ATMOPLAY.Mat3.fromTB(obj(3).rotTB)
        local d = { 5, -5, 5 }
        local n = math.sqrt(75)
        T.nearList({ -f[1][3], -f[2][3], -f[3][3] }, { d[1] / n, d[2] / n, d[3] / n }, 1e-9, "-z straight at them")
    end)
end)

---An atmo prop as Dynamics holds it (Colliders.build's, with its turn as a MatrixTB)
local function propOf(events, pos)
    local _, _, props = ATMOPLAY.Colliders.build({ "env_obj crate", "   collide 1 1", "   shape box", "   pos " .. pos,
        "   sides 0.4 0.4 0.4", "   flag 0", "   events " .. events })
    local p = props[1]
    p.rot = ATMOPLAY.Mat3.toTB(p.frame)
    return p
end

T.test("events: an atmo prop's events act on its pool object (set.carry); shots by set.shootProp; misses counted", function()
    local _, _, read = ATMOPLAY.Colliders.build({ "env_obj b", "   collide 1 1", "   shape box", "   pos 0 0 1",
        "   flag 0", "   events 5 shoot #2 10", "env_obj s", "   shape box", "   pos 0 0 0", "   events 1 move 0 0 1" })
    T.eq(#read .. " " .. tostring(read[1].events), "1 5 shoot #2 10", "a prop's events line read (statics: none)")
    local prop = propOf("0 shoot #2 y 10; 5 move 0 0 1; 8 sides 1 2 3; 10 chase p1 head 4 for 20; touch any spin 0 0 3",
        "1 0 1")
    local objects = Events.atmoObjects({ { name = "still" }, prop })
    T.eq(#objects .. objects[1].name, "1crate", "props with an events line")
    T.ok(prop.resizes == true, "a Size event: its size is read back when let go")
    world(function(w, obj)
        obj(1).pos = { 0, 0, 1 } -- the gun, #2: a box 1 1 1
        local set = Events.new(objects, { log = 199 })
        T.eq(#set.errors, 0, "every Do and Touch on itself")
        local carries, shots, full = {}, {}, false
        set.carry = function(p, frame)
            carries[#carries + 1] = frame
            if full then return nil, "full" end
            if not p.entry then -- taken at its place (Dynamics.take)
                p.entry = true
                obj(30).pos = { p.pos[1], p.pos[2], p.pos[3] }
            end
            return 30
        end
        set.shootProp = function(p, pos, _, vel, frame)
            shots[#shots + 1] = { p = p, pos = pos, vel = vel, frame = frame }
            return true
        end
        Events.matchBegin(set, ws(0))
        T.eq(#shots, 1, "frame 0 shoots (the props started first)")
        T.ok(shots[1].p == prop and shots[1].frame == 0, "its kind, at frame 0")
        T.nearList(shots[1].pos, { 0, 0.55 + prop.radius, 1 }, 1e-9, "off the gun's y side")
        T.nearList(shots[1].vel, { 0, 10, 0 }, 1e-9, "along it")
        T.eq(table.concat(play(set, w, 1, 9), "|"), "5: pos 30 1 0 2|8: sides 30 1 2 3", "on its pool object")
        T.eq(table.concat(carries, ","), "5,8", "reached when they fire")
        w.bodies[0] = { [0] = { pos = { 1, 5, 2 }, sides = { 0.2, 0.2, 0.2 } } }
        T.eq(table.concat(play(set, w, 10, 11), "|"), "11: vel 30 0 4 0", "Chase by velocity from the next frame")
        T.ok(prop.eventHeld == true, "its object held while it runs")
        play(set, w, 12, 30)
        T.eq(prop.eventHeld, nil, "let go when it ends")
        full = true
        w.bodies[1] = { [0] = { pos = { 1, 0, 1 }, sides = { 0.2, 0.2, 0.2 } } } -- P2 on the prop's drawn place
        T.eq(#play(set, w, 31, 31), 1, "touched: only the log written (no pool object)")
        T.ok(set.records[31] ~= nil, "logged: its replay knows")
        T.eq(tostring(set.propMisses) .. " " .. tostring(set.lastPropMiss), "1 full", "a miss counted, why kept")
        Events.repair(set) -- no id: left to the props
    end)
end)

T.test("events: a prop's Shoot makes copies of its ammo (by name, default itself) in fights and replays alike", function()
    local spec = Events.parse("5 shoot #2 z 10 ammo b2")[1]
    T.eq(spec.ammo .. " " .. spec.side, "b2 z", "ammo read")
    local _, errors = Events.parse("5 shoot #2 10 ammo")
    T.eq(errors[1], "ammo? 5 shoot #2 10 ammo", "ammo needs a name")
    local mod = Events.new({ { id = 3, text = "5 shoot #2 10 ammo b2; 6 shoot #2 10", dynamic = true } })
    T.eq(#mod.specs .. " " .. mod.errors[1], "1 object 3: ammo: props only", "a mod object shoots itself")
    world(function(w, obj)
        obj(1).pos = { 0, 0, 1 } -- the gun, #2
        local own = propOf("5 shoot #2 10; 6 shoot #2 y 10 ammo b2; 7 shoot #2 10 ammo nope", "1 0 1")
        local b2 = propOf("", "9 9 9")
        b2.name, b2.sides, b2.homeSides = "b2", { 0.2, 0.2, 0.2 }, { 0.2, 0.2, 0.2 }
        local function run(replay)
            local set = Events.new(Events.atmoObjects({ own }), { log = 199 })
            local shots = {}
            set.shootProp = function(ammo, pos, _, vel, frame, id, key)
                shots[#shots + 1] = string.format("%s %d %s %s %.3f,%.3f %g", ammo.name, frame, id, tostring(key),
                    pos[1], pos[2], vel[2])
            end
            set.ammoOf = function(name) return name == "b2" and b2 or nil end
            Events.matchBegin(set, ws(0, replay))
            for f = 0, 8 do
                if replay then Events.watch(set, ws(f, true)) else Events.draw(set, ws(f)) end
            end
            return set, shots
        end
        local fight, shots = run(false)
        T.eq(table.concat(shots, "|"), "crate 5 1:1 1 0.896,0.000 0|b2 6 2:1 2 0.000,0.723 10",
            "its own copies, then b2's (off the side by b2's reach); id = event:fire")
        T.eq(tostring(fight.shotMisses) .. " " .. tostring(fight.lastShotMiss), "1 no prop named nope", "a missing ammo")
        local _, again = run(true)
        T.eq(table.concat(again, "|"), table.concat(shots, "|"), "the replay makes the same shots")
    end)
    local _, _, props = ATMOPLAY.Colliders.build({ "env_obj gun", "   collide 1 1", "   shape box", "   pos 0 0 1",
        "   flag 0", "   events 5 shoot #2 10; 9 shoot #2 10 ammo b; 9 shoot #2 10 ammo none", "env_obj b",
        "   collide 1 1", "   shape sphere", "   pos 0 0 0", "   sides 0.2", "   flag 0" })
    local room = Events.shotRoom(props)
    T.eq(room[props[1].group] .. " " .. room[props[2].group], "1 1", "pool room: one per Shoot, in its ammo's group")
end)

T.test("events: in replays an atmo prop's events act on nothing and leave hints (a Place's spot); rewinds again", function()
    world(function(w, obj)
        local fightProp = propOf("3 pos 5 5 5; 6 move 0 0 1; 9 chase p1 head 2 for 3", "1 0 1")
        local set = Events.new(Events.atmoObjects({ fightProp }), { log = 199 })
        set.carry = function() return 30 end
        Events.matchBegin(set, ws(0)) -- the fight's seed in the log
        local prop = propOf("3 pos 5 5 5; 6 move 0 0 1; 9 chase p1 head 2 for 3", "1 0 1")
        local replay = Events.new(Events.atmoObjects({ prop }), { log = 199 })
        local hints = {}
        replay.carry = function() error("a replay takes nothing") end
        replay.hint = function(p, tag, pos)
            T.ok(p == prop, "its own prop")
            hints[#hints + 1] = tag .. (pos and string.format("@%g,%g,%g", pos[1], pos[2], pos[3]) or "")
        end
        Events.matchBegin(replay, ws(0, true))
        local n = #w.log
        for f = 0, 12 do Events.watch(replay, ws(f, true)) end
        T.eq(#w.log, n, "nothing set")
        T.eq(table.concat(hints, " "), "4@5,5,5 7@1,0,2 10 11 12 13", "Place, Move (from the prop), Chase each step")
        hints = {}
        Events.watch(replay, ws(5, true))
        Events.watch(replay, ws(7, true))
        T.eq(table.concat(hints, " "), "7@1,0,2", "rewound and on: hints again")
    end)
end)

T.test("events: back from a replay an ongoing action in its time goes on, a condition needs to turn true again", function()
    world(function(w, obj)
        local set = Events.new({ { id = 1, text = "0 bob 0 0 2 100 for 400", dynamic = false } })
        Events.matchBegin(set, ws(0))
        play(set, w, 1, 10)
        Events.draw(set, ws(30, true))
        obj(0).pos = { 0, 0, (1 - math.cos(2 * math.pi * 40 / 100)) } -- where the replay left it at frame 40
        Events.draw(set, ws(40))
        play(set, w, 41, 41)
        T.near(obj(0).pos[3], 1 - math.cos(2 * math.pi * 41 / 100), 1e-9, "the swing goes on from where it is")

        set = Events.new({ { id = 2, text = "enter p1 box 0 0 1 2 2 2 each move 0 0 1", dynamic = false } })
        Events.matchBegin(set, ws(0))
        w.joints[0] = { [0] = { 0, 0, 1 } }
        Events.draw(set, ws(10, true))
        Events.draw(set, ws(10))
        T.eq(#play(set, w, 11, 11), 0, "inside on the return: not a new entry")
        w.joints[0] = {}
        play(set, w, 12, 12)
        w.joints[0] = { [0] = { 0, 0, 1 } }
        T.eq(table.concat(play(set, w, 13, 13), "|"), "13: pos 1 0 0 1", "left and came in: fires")
    end)
end)

T.test("events: the mod's update rate rides in the header (1 left out)", function()
    local Format = ATMOPLAY.Format
    T.eq(Format.parseHeader(Format.headerLine({ eventrate = 3 })).eventrate, 3, "written and read")
    T.ok(not Format.headerLine({ eventrate = 1 }):find("eventrate"), "1: the default, not written")
end)

---------------------------------------------------------------------------------------------------- atmo statics

local LOG_ID = 199 -- the fire log's object (0-based)

---@return table[] objects, string[] errors
local function statics(lines) return Events.atmoStatics(ATMOPLAY.Colliders.parse(lines).entities) end

local function logged(objects) return Events.new(objects, { log = LOG_ID }) end

---Each object's place, turn and size, rounded
local function places(objects)
    local out = {}
    for _, o in ipairs(objects) do
        local s = o.state
        out[#out + 1] = string.format("%.6f %.6f %.6f|%.6f %.6f|%.6f %.6f %.6f", s.pos[1], s.pos[2], s.pos[3],
            s.frame[1][1], s.frame[2][1], s.sides[1], s.sides[2], s.sides[3])
    end
    return table.concat(out, " / ")
end

local function joinBox(w, at) -- every joint of player 1 at `at`
    w.joints[0] = {}
    for j = 0, 19 do w.joints[0][j] = at end
end

local DOOR = { "env_obj door", "    shape box", "    pos 0 0 1", "    sides 1 1 2", "    collide 1 1",
    "    events 2~8 move 0 0 1~3; enter p1 box 5 0 1 2 2 2 wait 1~4 pos 9 9 9; after 2 bob 0 0 1 20 for 30",
    "env_obj lamp", "    shape sphere", "    pos 3 0 2", "    sides 0.5 0.5 0.5",
    "    events 0 every 3~7 x5 rot 0 0 10~80; 1~3 sides 0.2~0.9 1 1" }

---A fight of frames 0..last, player 1 walking into the door's box at `enter`: each frame's places and log
local function fight(w, obj, enter, last)
    local objects = statics(DOOR)
    local set = logged(objects)
    Events.matchBegin(set, ws(0))
    local states, logs = { [0] = places(objects) }, { [0] = { unpack(obj(LOG_ID).pos) } }
    for f = 1, last do
        if f == enter then joinBox(w, { 5, 0, 1 }) end
        Events.draw(set, ws(f))
        states[f], logs[f] = places(objects), { unpack(obj(LOG_ID).pos) }
    end
    return states, logs, set, objects
end

T.test("atmo statics: plain shapes with events taken (file places), the game's shapes reported", function()
    local objects, errors = statics({ "env_obj a", "    pos 1 2 3", "    sides 2 2 2", "    rot 0 0 90",
        "    events 5 move 0 0 1", "env_obj b", "    pos 0 0 0", "    flag 0", "    events 40 shoot #3 10",
        "env_obj c", "    shape custom x", "    pos 0 0 0", "    events 5 move 0 0 1", "env_obj d", "    pos 0 0 0",
        "    rotate 0 0 1", "    events 5 move 0 0 1", "env_obj e", "    pos 0 0 0", "env_obj f", "    pos 0 0 0",
        "    events 5 move 0 0 1", "env_obj g", "    pos 0 0 0", "    parent f" })
    T.eq(#objects, 1, "a only (b is a prop: shoots, not logged)")
    T.eq(objects[1].index, 1, "its atmo index")
    T.eq(table.concat(objects[1].state.pos, " "), "1 2 3", "the file's place")
    T.near(objects[1].state.frame[2][1], -1, 1e-9, "the rot line's turn (as Colliders.frameOf)")
    T.ok(objects[1].state.static and objects[1].state.pos == objects[1].file.pos, "state: a copy of the file's")
    T.eq(#errors, 3, "model, animated, parent named")
end)

T.test("atmo statics: a replay plays the fight again from the fire log (seed, triggers, chained ongoing ones)", function()
    world(function(w, obj)
        local seq = { 0.37, 0.81, 0.12 }
        local n = 0
        Events.random = function() n = n + 1 return seq[(n - 1) % #seq + 1] end
        local states, logs = fight(w, obj, 10, 60)
        T.ok(states[60] ~= states[0], "things moved")
        local nine = false
        for f = 10, 60 do
            if states[f]:match("^9%.000000 9%.000000") then nine = true end
        end
        T.ok(nine, "the entered box's event fired (pos 9 9 9, then the bob)")
        T.ok(logs[0][3] < -100000 and logs[0][1] == 0, "frame 0: the seed alone")

        -- an opened replay: a fresh load, the log as the replay shows it each frame
        w.joints[0] = {}
        local objects = statics(DOOR)
        local set = logged(objects)
        Events.matchBegin(set, ws(0, true))
        T.eq(places(objects), places(statics(DOOR)), "match_begin of a replay: the file's places")
        for f = 0, 60 do
            obj(LOG_ID).pos = logs[f]
            Events.watch(set, ws(f, true))
            T.eq(places(objects), states[f], "replay frame " .. f)
        end
        -- rewound (R): from the kept states
        for f = 0, 60, 7 do
            obj(LOG_ID).pos = logs[f]
            Events.watch(set, ws(f, true))
            T.eq(places(objects), states[f], "rewound to " .. f)
        end
    end)
end)

T.test("atmo statics: a record seen a frame late is played from its own frame", function()
    world(function(w, obj)
        Events.random = function() return 0.5 end
        local states, logs = fight(w, obj, 10, 40)
        w.joints[0] = {}
        local objects = statics(DOOR)
        local set = logged(objects)
        Events.matchBegin(set, ws(0, true))
        for f = 0, 40 do
            obj(LOG_ID).pos = logs[math.max(f - 1, 0)]
            Events.watch(set, ws(f, true))
            if f ~= 10 then T.eq(places(objects), states[f], "late log, frame " .. f) end
        end
    end)
end)

T.test("atmo statics: back in the fight from a replay it goes on from the replay's state; no log: file places", function()
    world(function(w, obj)
        Events.random = function() return 0.25 end
        local states, logs = fight(w, obj, 10, 50)
        local objects = statics(DOOR)
        local set = logged(objects)
        Events.matchBegin(set, ws(0, true))
        for f = 0, 20 do
            obj(LOG_ID).pos = logs[f]
            Events.watch(set, ws(f, true))
        end
        joinBox(w, { 5, 0, 1 }) -- still inside: not a new entry
        local before = #w.log
        for f = 20, 50 do
            Events.draw(set, ws(f))
            T.eq(places(objects), states[f], "the fight on, frame " .. f)
        end
        T.eq(#since(w, before), 0, "no new trigger logged")

        obj(LOG_ID).pos = { 0, 0, 0 } -- R before the first Space: nothing readable
        Events.watch(set, ws(30, true))
        T.eq(places(objects), places(statics(DOOR)), "no log: the file's places")
    end)
end)

T.test("atmo statics: more triggers in a frame than a chunk holds fire over the next frames, replays alike", function()
    world(function(w, obj)
        local lines = {}
        for i = 1, 30 do
            for _, l in ipairs({ "env_obj s" .. i, "    pos " .. i .. " 0 0", "    events enter p1 box 0 0 1 4 4 4 move 0 0 1" }) do
                lines[#lines + 1] = l
            end
        end
        local objects = statics(lines)
        local set = logged(objects)
        Events.matchBegin(set, ws(0))
        local states, logs = {}, {}
        for f = 1, 6 do
            if f == 3 then joinBox(w, { 0, 0, 1 }) end
            Events.draw(set, ws(f))
            states[f], logs[f] = places(objects), { unpack(obj(LOG_ID).pos) }
        end
        local function raised(s)
            local k = 0
            for _ in s:gmatch("%d+%.000000 0%.000000 1%.000000|") do k = k + 1 end
            return k
        end
        T.eq(raised(states[3]), Events.LOG.BITS, "frame 3: the first chunk")
        T.eq(raised(states[4]), 30, "frame 4: the rest")
        w.joints[0] = {}
        local again = statics(lines)
        local replay = logged(again)
        Events.matchBegin(replay, ws(0, true))
        obj(LOG_ID).pos = { 0, 0, logs[1][3] }
        Events.watch(replay, ws(0, true))
        for f = 1, 6 do
            obj(LOG_ID).pos = logs[f]
            Events.watch(replay, ws(f, true))
            T.eq(places(again), states[f], "replay frame " .. f)
        end
    end)
end)

T.test("mod objects in the one set: replays set nothing; back in the fight a triggered fire and a running action go on",
    function()
        world(function(w)
            local set = Events.new({ { id = 1, text = "0 bob 0 0 2 100 for 400; enter p1 box 5 5 1 2 2 2 wait 20 pos 9 9 9",
                dynamic = false } }, { log = LOG_ID })
            Events.matchBegin(set, ws(0))
            w.joints[0] = { [0] = { 5, 5, 1 } }
            play(set, w, 1, 15) -- entered at 1: Place due at 21
            w.joints[0] = {}
            local n = #w.log
            for f = 0, 12 do Events.watch(set, ws(f, true)) end -- the fight's own replay (R), the log as the fight left it
            T.eq(#w.log, n, "the replay: nothing set (the game replays it)")
            Events.draw(set, ws(12)) -- E at 12
            local out = play(set, w, 13, 21)
            T.eq(out[1], string.format("13: pos 0 0 0 %g", 2 * (1 - math.cos(2 * math.pi * 13 / 100)) / 2),
                "the bob goes on where it was")
            T.ok(table.concat(out, "|"):find("21: pos 0 9 9 9", 1, true) ~= nil,
                "the waiting Place fires (lost before: triggered fires didn't survive a replay)")
        end)
    end)
