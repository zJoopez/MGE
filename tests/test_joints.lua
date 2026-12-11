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
