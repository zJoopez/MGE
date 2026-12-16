-- utils/joints.lua: the Joints panel's pos edits on the parsed mod. Loads its own copy of the module with
-- stand-ins for what it reaches (ModData, Transforms, History, apply), and puts the originals back
local T = ...

---Runs fn with a fresh Joints over `parsed`, objects placed at `positions` (id -> {x, y, z})
---@param parsed table
---@param positions table<integer, number[]>
---@param fn fun(Joints: Joints, commits: { n: integer })
local function withJoints(parsed, positions, fn)
    local saved = { Joints = MGE.Joints, ModData = MGE.ModData, Transforms = MGE.Transforms,
        History = MGE.History, apply = MGE.apply, Camera = MGE.Camera }
    local commits = { n = 0 }
    MGE.ModData = { parsed = parsed }
    MGE.Transforms = { positionOf = function(obj) return positions[obj.id] end, inWorld = function() return true end }
    MGE.History = { commit = function() commits.n = commits.n + 1 end }
    MGE.apply = function() end
    local ok, err = pcall(function()
        dofile(MGE.scriptPath .. "utils/joints.lua")
        fn(MGE.Joints, commits)
    end)
    MGE.Joints, MGE.ModData, MGE.Transforms = saved.Joints, saved.ModData, saved.Transforms
    MGE.History, MGE.apply, MGE.Camera = saved.History, saved.apply, saved.Camera
    if not ok then error(err, 0) end
end

local function mod()
    return {
        env_obj = { { id = 1, props = {} }, { id = 2, props = {} }, { id = 3, props = {} } },
        env_obj_joint = {
            { kind = "env_obj_joint", id = 1, obj1 = 1, obj2 = 2, lines = {}, props = { pos = "0 0 2" } },
            { kind = "env_obj_joint", id = 2, obj1 = 2, obj2 = 3, lines = {}, props = { pos = "2 0 4" } },
            { kind = "env_obj_joint", id = 3, obj1 = 1, obj2 = 3, lines = {}, props = {} }, -- locked: no pos
        },
    }
end
local POSITIONS = { [1] = { 0, 0, 0 }, [2] = { 4, 0, 0 }, [3] = { 0, 6, 2 } }

T.test("joints: typed Pos moves anchored joints by their center", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints, commits)
        local j = parsed.env_obj_joint
        T.ok(Joints.setPosAxis({ j[1], j[2] }, 1, 5), "changed")
        T.eq(j[1].props.pos, "4 0 2", "center x 1 -> 5: moved by 4")
        T.eq(j[2].props.pos, "6 0 4", "the other moved the same")
        T.eq(commits.n, 1, "one undo step")
        T.ok(not Joints.setPosAxis({ j[1], j[2] }, 1, 5), "same value: nothing to do")
        T.eq(commits.n, 1, "no extra step")
    end)
end)

T.test("joints: a locked joint (no pos) starts from its objects' midpoint", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints)
        local j = parsed.env_obj_joint
        Joints.setPosAxis({ j[3] }, 3, 7)
        T.eq(j[3].props.pos, "0 3 7", "midpoint 0 3 1, z typed")
        -- mixed: anchored ones move by the center's change, the locked one gets the typed value
        parsed = mod()
        MGE.ModData.parsed = parsed
        j = parsed.env_obj_joint
        Joints.setPosAxis(j, 2, 1)
        T.eq(j[1].props.pos, "0 1 2", "anchored: y 0 -> 1")
        T.eq(j[2].props.pos, "2 1 4", "anchored: y 0 -> 1")
        T.eq(j[3].props.pos, "0 1 1", "locked: midpoint with y 1")
    end)
end)

T.test("joints: camera follow looks at moved anchors", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints)
        local looked
        MGE.Camera = { followMoves = true, focusOn = function(center, radius) looked = { center = center, radius = radius } end }
        local j = parsed.env_obj_joint
        Joints.setPosAxis({ j[1] }, 3, 5)
        T.ok(looked ~= nil, "looked at after a Pos change")
        T.nearList(looked and looked.center or {}, { 0, 0, 5 }, 1e-9, "at the moved anchor")
        looked = nil
        Joints.setProps({ j[1] }, "axis", function() return "0 0 1" end)
        T.eq(looked, nil, "not after an axis change")
        MGE.Camera.followMoves = false
        Joints.setPosAxis({ j[2] }, 1, 9)
        T.eq(looked, nil, "camera follow off: stays")
    end)
end)

T.test("joints: Joints.target leaves locked joints out", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints)
        local j = parsed.env_obj_joint
        T.eq(Joints.target({ j[3] }), nil, "only a locked one: nothing to drag")
        local pivot = Joints.target(j).pivot()
        T.eq(pivot[1], 1, "center of the two anchors")
        T.eq(pivot[3], 3, "center z")
    end)
end)

T.test("joints: Align puts the anchor on the line between its objects: start, in, center, out, end", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints, commits)
        MGE.Transforms.surfaceDistance = function(obj, d) return obj.id == 1 and 1 or 0.5 end
        local j = parsed.env_obj_joint -- joint 1: object 1 at 0 0 0, object 2 at 4 0 0
        T.nearList(Joints.alignPoint(j[1], "start"), { 0, 0, 0 }, 1e-9, "start: the first object's center")
        T.nearList(Joints.alignPoint(j[1], "end"), { 4, 0, 0 }, 1e-9, "end: the second's")
        T.nearList(Joints.alignPoint(j[1], "in"), { 1, 0, 0 }, 1e-9, "in: the first's surface")
        T.nearList(Joints.alignPoint(j[1], "out"), { 3.5, 0, 0 }, 1e-9, "out: the second's")
        T.nearList(Joints.alignPoint(j[1], "center"), { 2.25, 0, 0 }, 1e-9, "halfway between the surfaces")
        T.ok(Joints.alignAnchors({ j[3] }, "end"), "a locked joint gets an anchor")
        T.eq(j[3].props.pos, "0 6 2", "on object 3's center")
        T.eq(commits.n, 1, "one undo step")
        local _, why = Joints.alignPoint({ id = 4, obj1 = 1, obj2 = 9, props = {} }, "center")
        T.ok(why ~= nil, "a gone object: says why")
        local objs = parsed.env_obj
        T.nearList(Joints.newAnchor(objs[1], objs[2]), { 2.25, 0, 0 }, 1e-9, "Create: Align's Center")
        T.ok(Joints.anyTouching({ [3] = true }), "object 3: an end of joints 2 and 3")
        T.ok(not Joints.anyTouching({ [9] = true }), "no joint on object 9")
        -- surfaces are read from the game: an object out of it only has centers
        MGE.Transforms.inWorld = function(obj) return obj.id ~= 2 end
        local p, away = Joints.alignPoint(j[1], "in")
        T.ok(p == nil and away:find("object 2 isn't in the world") ~= nil, "in: refused, says which")
        T.nearList(Joints.alignPoint(j[1], "end"), { 4, 0, 0 }, 1e-9, "end: still its center")
        T.nearList(Joints.newAnchor(objs[1], objs[2]), { 2, 0, 0 }, 1e-9, "Create: halfway between the centers")
    end)
end)

T.test("joints: Align's line points stay between the centers; a shared center is Center's", function()
    local linePoint = MGE.Contact.linePoint
    local function radii(ra, rb) return function(i) return i == 1 and ra or rb end end
    -- a small sphere (r 0.1) 1 inside a big one (r 5): the big one's surface lies past the small one's center
    local A, B = { 0, 0, 0 }, { 1, 0, 0 }
    T.nearList(linePoint(A, B, "in", radii(5, 0.1)), { 1, 0, 0 }, 1e-9, "in: at most the other's center")
    T.nearList(linePoint(A, B, "out", radii(5, 0.1)), { 0.9, 0, 0 }, 1e-9, "out: the small one's surface")
    T.nearList(linePoint(A, B, "center", radii(5, 0.1)), { 0.95, 0, 0 }, 1e-9, "center: between them")
    T.nearList(linePoint(A, B, "center", radii(0.3, 0.2)), { 0.55, 0, 0 }, 1e-9, "apart: the gap's middle")
    T.nearList(linePoint(A, A, "center", radii(1, 1)), { 0, 0, 0 }, 1e-9, "one center: Center is it")
    T.eq(linePoint(A, A, "in", radii(1, 1)), nil, "one center: no side to face")
end)

T.test("joints: Link picks go into the picked side, the other side's object trades places", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints, commits)
        local function pair(slot)
            local d = Joints.draftFor(slot)
            return tostring(d.obj1) .. " " .. tostring(d.obj2)
        end
        T.ok(not Joints.pickDraft(5, 1), "nothing picking")
        Joints.togglePick("obj2")
        Joints.togglePick("obj2")
        T.eq(Joints.linkPick, nil, "again: off")
        Joints.togglePick("obj2")
        T.ok(Joints.pickDraft(5, 3), "an empty slot's second side first")
        T.eq(pair(5), "nil 3")
        T.eq(Joints.linkPick, "obj1", "the empty side is picked next")
        Joints.pickDraft(5, 1)
        T.eq(pair(5), "1 3")
        T.eq(Joints.linkPick, nil, "both set: picking ends")
        Joints.togglePick("obj1")
        Joints.pickDraft(5, 3)
        T.eq(pair(5), "3 1", "the other side's object: they trade places")
        T.eq(commits.n, 0, "a draft only")
        Joints.togglePick("obj1")
        Joints.resetDraft()
        T.eq(Joints.linkPick, nil, "reset stops picking")
        Joints.togglePick("obj1")
        Joints.pickDraft(1, 3)
        T.eq(pair(1), "3 2", "a joint's draft starts from its link")
        T.eq(Joints.draftState(1), "changed")
    end)
end)

T.test("joints: a draft drops when the joint's link changes under it", function()
    local parsed = mod()
    withJoints(parsed, POSITIONS, function(Joints)
        Joints.togglePick("obj2")
        Joints.pickDraft(1, 3)
        T.eq(Joints.draftFor(1).obj2, 3, "edited")
        parsed.env_obj_joint[1].obj2 = 3
        parsed.env_obj_joint[1].obj1 = 2 -- undo, reindex
        local d = Joints.draftFor(1)
        T.eq(d.obj1, 2, "the joint's link again")
        T.eq(Joints.draftState(1), "unchanged")
    end)
end)

local function object(id, flag, pos, more)
    local props = { shape = "box", pos = pos, rot = "0 0 0", sides = "1 2 3", flag = flag }
    for k, v in pairs(more or {}) do props[k] = v end
    return { kind = "env_obj", id = id, props = props, lines = {} }
end
local function hinge(id, a, b, axis)
    return { kind = "env_obj_joint", id = id, obj1 = a, obj2 = b, lines = {},
        props = { pos = "1 0 0", axis = axis or "0 1 0", range = "4 -4", strength = "5" } }
end

---Turns objects of a mod with the real modules: fn gets turn(ids, W), the parsed mod and what was said
local function withMod(objects, joints, fn)
    local keys = { "Joints", "ModData", "Transforms", "JointPoses", "History", "apply", "Camera", "say" }
    local saved, world = {}, { get_obj_pos, get_obj_sides, get_obj_shape, set_obj_pos, set_obj_rot }
    for _, k in ipairs(keys) do saved[k] = MGE[k] end
    local ok, err = pcall(function()
        get_obj_pos, get_obj_sides, get_obj_shape = function() return 0, 0, 0 end, function() return 1, 1, 1 end,
            function() return MGE.SHAPE.BOX end
        set_obj_pos, set_obj_rot = function() end, function() end
        local parsed, said = { env_obj = objects, env_obj_joint = joints, atmo = {}, ignores = {}, trailer = {} }, {}
        MGE.ModData = setmetatable({ parsed = parsed }, { __index = saved.ModData })
        MGE.History, MGE.apply, MGE.Camera = { commit = function() end }, function() end, { followMoves = false }
        MGE.say = function(text) said[#said + 1] = text end
        for _, m in ipairs({ "joints", "transforms", "joint_poses" }) do dofile(MGE.scriptPath .. "utils/" .. m .. ".lua") end
        fn(function(ids, W)
            local list = {}
            for _, id in ipairs(ids) do list[#list + 1] = MGE.Joints.objectById(id) end
            MGE.Transforms.rotateByMatrix(list, W, { 0, 0, 0 })
        end, parsed, said)
    end)
    for _, k in ipairs(keys) do MGE[k] = saved[k] end
    get_obj_pos, get_obj_sides, get_obj_shape, set_obj_pos, set_obj_rot = world[1], world[2], world[3], world[4], world[5]
    if not ok then error(err, 0) end
end
local Mat3 = MGE.Mat3
local QUARTER, THIRTY = Mat3.rotZ(math.pi / 2), Mat3.rotZ(math.pi / 6)

T.test("joints: Rotate leaves the axis line between dynamic objects (the game turns it), at any angle", function()
    withMod({ object(1, "0", "0 0 0"), object(2, "0", "2 0 0") }, { hinge(1, 1, 2) }, function(turn, parsed, said)
        T.eq(#MGE.JointPoses.BOX_TURNS, 24, "a box looks the same in 24 poses")
        turn({ 1, 2 }, THIRTY)
        T.nearList(parsed.env_obj_joint[1].props.axis, { 0, 1, 0 }, 1e-9, "as it was")
        T.nearList(parsed.env_obj_joint[1].props.pos, { math.cos(math.pi / 6), 0.5, 0 }, 1e-6, "its anchor turned")
        T.nearList(parsed.env_obj[2].props.rot, { 0, 0, -30 }, 1e-6, "and the objects")
        T.eq(parsed.env_obj[2].props.sides, "1 2 3", "no pose to change")
        T.eq(#said, 0, "nothing to say")
    end)
end)

T.test("joints: a box on a static object turned 90 is written unturned with its sides swapped, with what hangs on it", function()
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0"), object(3, "0", "3 0 0", { sides = "4 5 6" }) },
        { hinge(1, 1, 2, "0 2 0"), hinge(2, 2, 3, "1 0 0") }, function(turn, parsed, said)
            turn({ 1, 2, 3 }, QUARTER)
            local o, j = parsed.env_obj, parsed.env_obj_joint
            T.nearList(o[1].props.rot, { 0, 0, -90 }, 1e-6, "the static one keeps its turn")
            T.nearList(j[1].props.axis, { -2, 0, 0 }, 1e-6, "its joint's axis turned, as long as before")
            T.nearList(o[2].props.rot, { 0, 0, 0 }, 1e-6, "unturned")
            T.nearList(o[2].props.sides, { 2, 1, 3 }, 1e-6, "x and y swapped: it looks the same")
            -- the next one agrees with it about their axis, whichever pose it took
            local R = MGE.Transforms.orientationOf(o[3])
            T.nearList(Mat3.apply(R, MGE.FileHandler.numbers(j[2].props.axis)), { 0, 1, 0 }, 1e-6, "the next joint's axis turned too")
            T.nearList(j[2].props.axis, { 0, 1, 0 }, 1e-6, "and fits the unturned box")
            T.eq(#said, 0, "nothing to say")
        end)
end)

---What the game reads of a mod: the parsed text as the file has it, balls and all
local function written(parsed)
    local balls, lines = MGE.JointBalls, {}
    for line in (MGE.FileHandler.modText(parsed) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    MGE.JointBalls = nil
    local raw = MGE.FileHandler.parseLines(lines)
    MGE.JointBalls = balls
    return raw, lines
end

---Every hinge and lock in a written mod holds: both ends agree about its axis
local function holds(raw)
    local by = {}
    for _, o in ipairs(raw.env_obj) do by[o.id] = o end
    for _, j in ipairs(raw.env_obj_joint) do
        local ends = {}
        for i, id in ipairs({ j.obj1, j.obj2 }) do
            local static = by[id].props.flag == "8"
            local a = MGE.FileHandler.numbers(j.props.axis)
            ends[i] = static and a or Mat3.apply(Mat3.fromRotLine(MGE.FileHandler.numbers(by[id].props.rot)), a)
        end
        for k = 1, 3 do if math.abs(ends[1][k] - ends[2][k]) > 1e-4 then return false, j.id end end
    end
    return true
end

T.test("joints: a hinge on a static object at an off angle: pulls without its helper; with it a ball, only in the file", function()
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0", { mass = "0.300", color = "1 0 0 1" }) }, { hinge(5, 1, 2) },
        function(turn, parsed, said)
            local Balls = MGE.JointBalls
            turn({ 1, 2 }, THIRTY)
            T.eq(#said .. " " .. #written(parsed).env_obj, "0 2", "no helper: no ball, nothing said")
            T.ok(Balls.setHelper(parsed.env_obj_joint[1], true) and not Balls.setHelper(parsed.env_obj_joint[1], true),
                "the helper on (once)")
            T.eq(#parsed.env_obj .. " " .. #parsed.env_obj_joint, "2 1", "the data: two objects and their joint")
            local raw, lines = written(parsed)
            T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "3 2", "the file: a ball and its lock too")
            local ball = raw.env_obj[3]
            T.eq(ball.id .. " " .. ball.props.shape .. " " .. ball.props.rot, "48 sphere 0 0 0", "the highest dynamic id, not turned")
            T.eq(ball.props.pos, parsed.env_obj[2].props.pos, "in the box's middle")
            T.near(tonumber(ball.props.mass) + tonumber(raw.env_obj[2].props.mass), 0.3, 1e-6, "the two weigh what the box did")
            T.ok(holds(raw), "every joint's ends agree")
            for _, j in ipairs(raw.env_obj_joint) do
                if j.id == 5 then
                    T.eq(j.obj1 .. " " .. j.obj2 .. " " .. j.props.strength, "1 48 5", "the hinge and its motor on the ball")
                    T.nearList(j.props.axis, Mat3.apply(THIRTY, { 0, 1, 0 }), 1e-6, "its axis turned 30")
                else
                    T.eq(j.id .. " " .. j.obj1 .. " " .. j.obj2 .. " " .. j.props.range, "24 2 48 0 0", "the lock")
                end
            end
            local back = MGE.FileHandler.parseLines(lines)
            T.eq(#back.env_obj .. " " .. #back.env_obj_joint, "2 1", "read back: folded in")
            T.ok(Balls.helper(back.env_obj_joint[1]), "the helper still on")
            local objects, joints = Balls.reserved()
            T.eq(table.concat(objects[48] or {}, ",") .. " " .. table.concat(joints[24] or {}, ","), "5 5",
                "its ids reserved for joint 5")
            T.eq(Balls.count(), 1, "counted")
            T.eq(back.env_obj[2].props.mass, "0.300", "the mass as it was typed")
            T.eq(MGE.FileHandler.modText(back), table.concat(lines, "\n"), "and written the same again")

            T.eq(#MGE.Joints.freeIds(), 22, "its joint isn't offered for new ones (24 - 1 - 1)")
            turn({ 2 }, Mat3.rotX(0.4))
            T.ok(holds((written(parsed))), "turned on alone: still held")
            T.eq(#said, 0, "nothing said")
            turn({ 2 }, Mat3.rotX(-0.4))
            turn({ 1, 2 }, Mat3.rotZ(math.pi / 3))
            raw = written(parsed)
            T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "2 1", "30 + 60: the sides swapped, no ball")
            T.nearList(raw.env_obj[2].props.sides, { 2, 1, 3 }, 1e-6, "swapped")
            T.ok(holds(raw) and Balls.helper(parsed.env_obj_joint[1]), "holds without, the helper still on")
        end)
end)

T.test("joints: a box turned to 90 in two steps: swapped at the second, though it pulled after the first", function()
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0") }, { hinge(1, 1, 2) }, function(turn, parsed, said)
        local EIGHTH = Mat3.rotZ(math.pi / 4)
        turn({ 1, 2 }, EIGHTH)
        T.ok(not holds((written(parsed))), "45: pulls (no helper)")
        turn({ 1, 2 }, EIGHTH)
        local raw = written(parsed)
        T.ok(holds(raw) and #raw.env_obj == 2, "90: holds, no ball")
        T.nearList(parsed.env_obj[2].props.sides, { 2, 1, 3 }, 1e-6, "its sides swapped")
        T.eq(#said, 0, "nothing said")
    end)
end)

T.test("joints: helper: nothing to do for locks and two statics; the ball on the dynamic end, of two the second", function()
    local B, lock = MGE.JointBalls, hinge(1, 1, 2)
    lock.props.range = "0 0"
    T.ok(tostring(B.offReason(lock, true, false)):find("Locks", 1, true), "a lock")
    T.ok(B.offReason({ props = { pos = "1 0 0" } }, false, false) ~= nil, "a bare joint, as Create writes it, is one")
    T.ok(tostring(B.offReason(hinge(1, 1, 2), true, true)):find("static", 1, true), "two static objects")
    T.eq(B.offReason(hinge(1, 1, 2), true, false), nil, "a hinge on a static one")
    T.eq(tostring(B.ballEnd(true, false)) .. tostring(B.ballEnd(false, true)) .. tostring(B.ballEnd(false, false))
        .. tostring(B.ballEnd(true, true)), "212nil", "the dynamic end, of two the second")
end)

---Turns every joint's helper on
local function helpers(parsed)
    for _, joint in ipairs(parsed.env_obj_joint) do MGE.JointBalls.setHelper(joint, true) end
end

T.test("joints: balls: one for two hinges on one box, for one of two dynamic boxes, for copies; none left: says so", function()
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0") }, { hinge(1, 1, 2), hinge(2, 2, 1, "0 2 0") }, function(turn, parsed)
        helpers(parsed)
        turn({ 1, 2 }, Mat3.mul(THIRTY, Mat3.rotX(0.5)))
        local raw = written(parsed)
        T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "3 3", "shared")
        T.ok(holds(raw), "both hold, whichever end the box is")
        MGE.Joints.copyLinked(parsed.env_obj_joint, { [1] = 1, [2] = 3 })
        local copy = object(3, "0", "5 0 0", { rot = parsed.env_obj[2].props.rot })
        table.insert(parsed.env_obj, copy)
        raw = written(parsed)
        T.eq(#raw.env_obj, 5, "a copied door: a ball of its own")
        T.ok(holds(raw), "and holds")
    end)
    withMod({ object(1, "0", "0 0 0", { rot = "0 0 20" }), object(2, "0", "2 0 0", { rot = "0 0 20" }) }, { hinge(1, 1, 2, "1 0 0") },
        function(turn, parsed)
            helpers(parsed)
            turn({ 1 }, THIRTY)
            local raw = written(parsed)
            T.ok(holds(raw), "holds at its new angle")
            T.eq(raw.env_obj_joint[1].obj1 .. " " .. raw.env_obj_joint[1].obj2, "1 48", "the ball stands in for the second")
            T.eq(parsed.env_obj_joint[1].props.axis, "1 0 0", "the other one's axis")
        end)
    local full = { object(1, "8", "0 0 0"), object(2, "0", "2 0 0") }
    for id = 3, 48 do full[id] = object(id, "0", id * 3 .. " 0 0") end
    withMod(full, { hinge(1, 1, 2) }, function(turn, parsed, said)
        helpers(parsed)
        turn({ 1, 2 }, THIRTY)
        T.ok(said[1] and said[1]:find("no free object or joint left for the helper of joint 1", 1, true),
            "no dynamic id free: said")
        T.eq(#written(parsed).env_obj, 48, "written as it is")
        T.eq(MGE.JointBalls.count(), 0, "counted as none")
    end)
end)

T.test("joints: balls: other ends in the same pose share one, however their rot lines spell it", function()
    withMod({ object(1, "0", "0 0 0", { rot = "0 0 20" }), object(2, "0", "2 0 0", { rot = "0 0 50" }),
        object(3, "0", "0 2 0", { rot = "360 0 20" }), object(4, "0", "0 4 0", { rot = "0 0 21" }),
        object(5, "8", "0 6 0", { rot = "0 0 70" }), object(6, "0", "0 8 0", { rot = "0 360 0" }) },
        { hinge(1, 1, 2, "1 0 0"), hinge(2, 3, 2, "1 0 0"), hinge(3, 4, 2, "1 0 0"), hinge(4, 5, 2, "1 0 0"),
            hinge(5, 6, 2, "1 0 0") }, function(_, parsed)
            helpers(parsed)
            local raw = written(parsed)
            T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "9 8",
                "20 and 360 0 20 share, 21 has its own, a static and 0 360 0 share")
            T.ok(holds(raw), "all hold")
        end)
end)

---A hub (object 1) and wheels posed alike (2, 3, 4), the hub first in each joint unless `wheelFirst`
local function hub(wheelFirst, axis, extra, rot)
    local objects = { object(1, "0", "0 0 0") }
    local joints = {}
    for id = 2, 4 do
        objects[id] = object(id, "0", "0 " .. id .. " 0", { rot = rot or "90 0 0" })
        joints[#joints + 1] = wheelFirst and hinge(id - 1, id, 1, axis) or hinge(id - 1, 1, id, axis)
        if axis == false then joints[#joints].props.axis = nil end
    end
    for _, o in ipairs(extra or {}) do objects[#objects + 1] = o end
    return objects, joints
end

T.test("joints: balls: a hub joined to wheels posed alike takes one ball, whichever end each joint names first", function()
    local objects, joints = hub(false)
    withMod(objects, joints, function(_, parsed)
        helpers(parsed)
        local raw, lines = written(parsed)
        T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "5 4", "one ball, not three")
        T.ok(holds(raw), "all hold")
        local by = {}
        for _, o in ipairs(raw.env_obj) do by[o.id] = o end
        T.eq(by[48].props.pos .. " " .. by[48].props.rot, "0 0 0 90 0 0", "in the hub, posed like the wheels")
        for _, j in ipairs(raw.env_obj_joint) do
            if j.id <= 3 then
                T.eq(j.obj1, 48, "joint " .. j.id .. ": the ball stands in for the hub")
                local R = Mat3.fromRotLine(MGE.FileHandler.numbers(by[j.obj2].props.rot))
                T.nearList(Mat3.apply(R, MGE.FileHandler.numbers(j.props.axis)), { 0, 1, 0 }, 1e-6,
                    "joint " .. j.id .. ": its line in the world as the hub read it")
            else
                T.eq(j.obj1 .. " " .. j.obj2, "1 48", "the lock on the hub")
            end
        end
        local back = MGE.FileHandler.parseLines(lines)
        T.eq(#back.env_obj .. " " .. #back.env_obj_joint, "4 3", "read back: folded in")
        for _, j in ipairs(back.env_obj_joint) do
            T.eq(j.obj1 .. " " .. j.props.axis, "1 0 1 0", "joint " .. j.id .. ": its ends and line as they were")
        end
        T.eq(MGE.FileHandler.modText(back), table.concat(lines, "\n"), "and written the same again")
    end)
    objects, joints = hub(true)
    withMod(objects, joints, function(_, parsed)
        helpers(parsed)
        local raw, lines = written(parsed)
        T.eq(#raw.env_obj, 5, "wheels first: one ball too")
        T.ok(holds(raw) and not table.concat(lines, "\n"):find("#mge axis", 1, true), "holds, the lines as they are")
    end)
    objects, joints = hub(false, false, nil, "0 0 90")
    withMod(objects, joints, function(_, parsed)
        helpers(parsed)
        local raw, lines = written(parsed)
        T.ok(#raw.env_obj == 5 and holds(raw), "no axis line (about x): one ball, holds")
        local back = MGE.FileHandler.parseLines(lines)
        T.eq(back.env_obj_joint[1].props.axis, nil, "read back without one")
        T.eq(MGE.FileHandler.modText(back), table.concat(lines, "\n"), "and written the same again")
    end)
end)

T.test("joints: balls: the end only changes when that saves a ball", function()
    withMod({ object(1, "0", "0 0 0"), object(2, "0", "0 2 0", { rot = "90 0 0" }) }, { hinge(1, 1, 2) }, function(_, parsed)
        helpers(parsed)
        local raw = written(parsed)
        T.eq(raw.env_obj_joint[2].obj1 .. " " .. raw.env_obj_joint[2].obj2, "2 48", "one joint: the ball in the second")
    end)
    -- each wheel also hangs on a rod posed like the hub: their balls are needed anyway, the hub's joints share them
    local objects, joints = hub(false, nil, { object(5, "0", "3 2 0"), object(6, "0", "3 3 0"), object(7, "0", "3 4 0") })
    for id = 2, 4 do joints[#joints + 1] = hinge(id + 2, id + 3, id) end
    withMod(objects, joints, function(_, parsed)
        helpers(parsed)
        local raw = written(parsed)
        T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "10 9", "three balls, one per wheel, none in the hub")
        T.ok(holds(raw), "all hold")
        for _, j in ipairs(raw.env_obj_joint) do
            if j.id <= 3 then T.eq(j.obj1, 1, "joint " .. j.id .. ": on the hub as it is") end
        end
    end)
end)

T.test("joints: locks hold at any angle: an axis both ends share, none without an axis line; no ball", function()
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0") }, { hinge(1, 1, 2), hinge(2, 1, 2) }, function(turn, parsed, said)
        parsed.env_obj_joint[1].props.range = "0 0"
        parsed.env_obj_joint[2].props = { pos = "1 0 0", visible = "1" } -- as Create writes it
        turn({ 1, 2 }, Mat3.mul(THIRTY, Mat3.rotX(0.5)))
        local raw = written(parsed)
        T.eq(#raw.env_obj .. " " .. #raw.env_obj_joint, "2 2", "no ball")
        T.eq(parsed.env_obj_joint[2].props.axis, nil, "the bare one stays bare")
        table.remove(raw.env_obj_joint, 2)
        T.ok(holds(raw), "the other's ends agree")
        T.eq(#said, 0, "nothing to say")
    end)
end)

T.test("joints: off angles on a static object: round ones are unturned, boxes and models need the helper", function()
    local function turned(props, axis, W, helper)
        local out
        withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0", props) }, { hinge(1, 2, 1, axis) }, function(turn, parsed, said)
            if helper then helpers(parsed) end
            turn({ 1, 2 }, W or THIRTY)
            out = { props = parsed.env_obj[2].props, said = said[1], holds = holds((written(parsed))) }
        end)
        return out
    end
    for _, shape in ipairs({ "sphere", "cylinder" }) do
        local r = turned({ shape = shape })
        T.nearList(r.props.rot, { 0, 0, 0 }, 1e-6, shape .. " unturned")
        T.eq(r.props.sides, "1 2 3", shape .. "'s sides as they are")
        T.eq(r.said, nil, shape .. " holds")
    end
    local box = turned({})
    T.nearList(box.props.rot, { 0, 0, -30 }, 1e-6, "a box stays as turned")
    T.ok(box.said == nil and not box.holds, "pulls without its helper")
    T.eq(turned({}, "0 0 1").said, nil, "turned about its own axis: nothing pulls")
    for what, r in pairs({ ["a model can't swap its sides"] = turned({ use_model = "1" }, nil, QUARTER, true),
        ["nor one pushed along its own axes"] = turned({ thrust = "1 1 0 0 1" }, nil, QUARTER, true),
        ["a pill can't lie along another axis"] = turned({ shape = "cylinder" }, nil, Mat3.rotX(math.pi / 2), true),
        ["a half turn"] = turned({ use_model = "1" }, nil, Mat3.rotX(math.pi), true),
        ["a box"] = turned({}, nil, nil, true) }) do
        T.ok(r.said == nil and r.holds, what .. ": its helper holds it")
    end
end)

T.test("joints: one of two dynamic boxes turned alone: swapped when it can be; else only turned", function()
    withMod({ object(1, "0", "0 0 0", { rot = "0 0 -30" }), object(2, "0", "2 0 0", { rot = "0 0 -30" }) }, { hinge(1, 1, 2, "1 0 0") },
        function(turn, parsed, said)
            turn({ 2 }, QUARTER)
            local o = parsed.env_obj[2]
            T.eq(parsed.env_obj_joint[1].props.axis, "1 0 0", "the joint as it was")
            T.nearList(Mat3.apply(MGE.Transforms.orientationOf(o), { 1, 0, 0 }), Mat3.apply(THIRTY, { 1, 0, 0 }), 1e-6, "the box agrees with it")
            T.nearList(o.props.sides, { 2, 1, 3 }, 1e-6, "its sides swapped")
            T.eq(#said, 0, "nothing pulls")
        end)
    withMod({ object(1, "8", "0 0 0"), object(2, "0", "2 0 0", { rot = "0 0 10" }) }, { hinge(1, 1, 2) }, function(turn, parsed, said)
        turn({ 1, 2 }, QUARTER)
        T.nearList(parsed.env_obj[2].props.rot, { 0, 0, -80 }, 1e-6, "no pose fixes the mod's own disagreement: only turned")
        T.eq(#said, 0, "no message about it")
    end)
end)
