-- utils/atmo_layer.lua: objects over the game's limit (the atmo layer, its file is utils/atmo.lua), To atmo /
-- To objects, ghosts, editing them with the gizmo
local T = ...
local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local AtmoLayer = MGE.AtmoLayer

-- To atmo / To objects on a small mod: world reads stubbed, MGE.apply only counted
local function setup(objects, joints)
    ModData.parsed = { env_obj = objects, env_obj_joint = joints or {}, atmo = {}, ignores = {}, trailer = {} }
    ModData.freeIds = { nonStatic = {}, static = {} }
    local used = {}
    for _, obj in ipairs(objects) do used[obj.id] = true end
    for id = 1, MGE.MAX_ENV_OBJECTS do
        if not used[id] then table.insert(id <= MGE.MAX_NONSTATIC_OBJECTS and ModData.freeIds.nonStatic or ModData.freeIds.static, id) end
    end
    ModData.jointIds = {}
    MGE.History.reset()
end
local applied = 0
MGE.apply = function() applied = applied + 1 end
get_obj_flag = function() return 0 end
get_obj_color = function() return 0.2, 0.4, 0.6, 1 end

local function object(id, props)
    props = props or {}
    props.pos = props.pos or (id .. " 0 0")
    return { kind = "env_obj", id = id, lines = {}, props = props }
end

T.test("to atmo", function()
    local a = object(60, { flag = "8" })
    local b = object(2) -- no flag or color line: read from the game
    local c = object(3)
    local d = object(70, { flag = "8" })
    setup({ b, c, a, d }, { { kind = "env_obj_joint", id = 1, obj1 = 3, obj2 = 70, props = {}, lines = {} } })
    a.selected, b.selected, c.selected = true, true, true
    applied = 0
    AtmoLayer.moveIn()
    T.eq(#ModData.parsed.env_obj, 2, "joined object stays")
    T.eq(ModData.parsed.env_obj[1], c, "the joined one is c")
    T.eq(#ModData.parsed.atmo, 2, "two in the atmo")
    T.eq(ModData.parsed.atmo[1], b, "atmo in id order")
    T.eq(b.id, 1, "atmo ids are their place")
    T.eq(a.id, 2, "second")
    T.ok(a.selected and b.selected, "still selected")
    T.eq(b.props.flag, "0", "missing flag read from the game")
    T.eq(b.props.color, "0.2 0.4 0.6 1", "missing color read from the game")
    local freed = false
    for _, id in ipairs(ModData.freeIds.nonStatic) do if id == 2 then freed = true end end
    T.ok(freed, "id 2 is free again")
    T.eq(applied, 1, "saved once")
    T.eq(#MGE.History.states, 2, "one undo step")
end)

T.test("to objects", function()
    local a, b, c = object(1, { flag = "8" }), object(2, { flag = "0" }), object(3, { flag = "8" })
    setup({})
    ModData.parsed.atmo = { a, b, c }
    a.selected, c.selected = true, true
    -- one free static id only: a comes back, c stays
    ModData.freeIds = { nonStatic = {}, static = { 100 } }
    applied = 0
    AtmoLayer.moveOut()
    T.eq(#ModData.parsed.env_obj, 1, "one back")
    T.eq(ModData.parsed.env_obj[1], a, "the first selected")
    T.eq(a.id, 100, "on the free id")
    T.eq(#ModData.parsed.atmo, 2, "two stay in the atmo")
    T.eq(b.id, 1, "renumbered")
    T.eq(c.id, 2, "renumbered")
    T.ok(c.selected, "the one left over stays selected")
    T.eq(applied, 1, "saved")

    ModData.freeIds = { nonStatic = {}, static = {} }
    applied = 0
    AtmoLayer.moveOut()
    T.eq(applied, 0, "no free ids: nothing changes")
    T.eq(#ModData.parsed.atmo, 2, "still in the atmo")
end)

T.test("delete atmo objects", function()
    local a, b = object(1), object(2)
    setup({})
    ModData.parsed.atmo = { a, b }
    a.selected = true
    T.eq(AtmoLayer.removeSelected(), 1, "one removed")
    T.eq(ModData.parsed.atmo[1], b, "the other stays")
    T.eq(b.id, 1, "renumbered")
end)

T.test("atmo over a save and undo", function()
    local a = object(5, { flag = "8" })
    setup({ a })
    a.selected = true
    AtmoLayer.moveIn()
    T.eq(ModData.parsed.atmo[1], a, "in the atmo layer")
    T.eq(a.props.pos, "5 0 0", "with its lines")
    local text = FileHandler.modText(ModData.parsed)
    T.ok(not text:find("env_obj 5", 1, true), "not an object any more")
    T.ok(not text:find("#mge", 1, true), "nor in the mod file at all")
    MGE.History.undo()
    T.eq(#ModData.parsed.env_obj, 1, "undo: back in the game")
    T.eq(#ModData.parsed.atmo, 0, "undo: atmo empty")
end)

T.test("undo steps share unchanged atmo copies, an edited one gets its own; undo gives each step back", function()
    setup({})
    local atmo = {}
    for i = 1, 3 do atmo[i] = { kind = "atmo", id = i, lines = {}, props = { pos = i .. " 0 0", shape = "box" } } end
    ModData.parsed.atmo = atmo
    local History = MGE.History
    History.reset()
    History.commit()
    local first = History.states[History.index]
    atmo[2].props.pos = "9 9 9" -- an edit writes the live props in place (Transforms.writeVector)
    History.commit()
    local second = History.states[History.index]
    T.eq(second.atmo[1], first.atmo[1], "an unchanged one is shared")
    T.eq(second.atmo[3], first.atmo[3], "and the other")
    T.ok(second.atmo[2] ~= first.atmo[2], "the edited one is a new copy")
    T.eq(first.atmo[2].props.pos, "2 0 0", "the step before keeps its value")
    atmo[3].props.extra = "1" -- a line added
    History.commit()
    T.ok(History.states[History.index].atmo[3] ~= second.atmo[3], "a new line: a new copy")
    History.undo()
    T.eq(ModData.parsed.atmo[2].props.pos, "9 9 9", "undo: the second step")
    T.eq(ModData.parsed.atmo[3].props.extra, nil, "without the added line")
    ModData.parsed.atmo[1].props.pos = "7 7 7" -- the restored live copy is the data's own, not the stored one
    T.eq(first.atmo[1].props.pos, "1 0 0", "editing after undo leaves the stored steps alone")
    History.undo()
    T.eq(ModData.parsed.atmo[2].props.pos, "2 0 0", "undo: the first step")
end)

T.test("selection back after delete and undo: the restored objects are found", function()
    setup({})
    local atmo = {}
    for i = 1, 3 do atmo[i] = { kind = "atmo", id = i, lines = {}, props = { pos = i .. " 0 0", shape = "box" } } end
    ModData.parsed.atmo = atmo
    local saved = MGE.SelectionHistory
    dofile(MGE.scriptPath .. "utils/selection_history.lua")
    local History, SH = MGE.History, MGE.SelectionHistory
    History.reset()
    SH.reset()
    SH.record()
    atmo[2].selected, atmo[3].selected = true, true
    SH.record()
    T.eq(AtmoLayer.removeSelected(), 2, "two deleted")
    History.commit() -- as Delete does
    SH.record() -- nothing selected now
    History.undo()
    T.eq(#ModData.parsed.atmo, 3, "undo: back")
    T.ok(SH.move("atmo", -1), "back")
    local sel = {}
    for i, obj in ipairs(ModData.parsed.atmo) do if obj.selected then sel[#sel + 1] = i end end
    T.eq(table.concat(sel, " "), "2 3", "the deleted ones selected again")
    MGE.SelectionHistory = saved
end)

T.test("history: the mod's lines by content (a reload's new tables alone don't need a reload)", function()
    local a = { env_obj = {}, env_obj_joint = {}, ignores = { "version 15", "gamerule" }, trailer = {} }
    local b = { env_obj = {}, env_obj_joint = {}, ignores = { "version 15", "gamerule" }, trailer = {} }
    T.ok(MGE.History.sameObjects(a, b), "same lines in new tables: the same")
    b.ignores = { "version 15", "gamerule", "   gravity 0 0 -10" }
    T.ok(not MGE.History.sameObjects(a, b), "a changed rule: not the same")
end)

T.test("history: rules changed in the game's menu go into the step committed next", function()
    setup({})
    local synced = 0
    local before = MGE.syncGamerules
    MGE.syncGamerules = function()
        synced = synced + 1
        ModData.parsed.ignores = { "gamerule", "   gravity 0 0 -10" } -- what setGamerules swaps in
    end
    local ok, err = pcall(function()
        MGE.History.commit()
        T.eq(synced, 1, "synced on commit")
        T.eq(MGE.History.states[MGE.History.index].ignores[2], "   gravity 0 0 -10", "in the stored step")
    end)
    MGE.syncGamerules = before
    if not ok then error(err, 0) end
end)

-- Ghosts and exported atmos turn like the object. What the game draws an object with is get_obj_rot,
-- measured in game (mge/tools/rotcheck.lua, 2026-11-14) for rot 10 -20 30:
local MEASURED = { rot = { 10, -20, 30 },
    rows = { { 0.8138, 0.4698, 0.3420 }, { -0.5438, 0.8232, 0.1632 }, { -0.2049, -0.3188, 0.9254 } } }

T.test("ghost rotation is the game's", function()
    local frame = AtmoLayer.frameOf(MEASURED.rot)
    local a, b = {}, {}
    for i = 1, 3 do
        for j = 1, 3 do a[#a + 1], b[#b + 1] = frame[i][j], MEASURED.rows[i][j] end
    end
    T.nearList(a, b, 1e-4, "rot 10 -20 30 as get_obj_rot gave it")
    -- and the transform code's orientation (what the gizmo and Rot row turn), for any rot
    local r, Mat3 = math.rad, MGE.Mat3
    for _, rot in ipairs({ { 10, -20, 30 }, { 0, 90, 0 }, { 45, 0, 0 }, { -170, 33, 81 }, { 30, 90, -45 } }) do
        local orientation = Mat3.mul(Mat3.rotX(-r(rot[1])), Mat3.mul(Mat3.rotY(-r(rot[2])), Mat3.rotZ(-r(rot[3]))))
        frame = AtmoLayer.frameOf(rot)
        a, b = {}, {}
        for i = 1, 3 do
            for j = 1, 3 do a[#a + 1], b[#b + 1] = frame[i][j], orientation[i][j] end
        end
        T.nearList(a, b, 1e-12, "rot " .. table.concat(rot, " "))
    end
end)

-- the atmo file's rot (the mod's rot line unchanged, utils/atmo.lua), turned into a rotation the way the
-- game's atmo loader does it (Atmospheres.SpawnObject: UIElement3D's EulerRotation of the file's
-- angles), is the object's (AtmoLayer.frameOf). Uses the game's own toriui/uielement3d.lua when it's next to
-- MGE (data/script/toriui), otherwise this check is skipped
T.test("atmo rotation matches the mod file", function()
    local path = T.dir .. "../../toriui/uielement3d.lua"
    local file = io.open(path, "r")
    if not file then
        print("  (skipped: " .. path .. " not found)")
        return
    end
    file:close()
    package.preload["toriui.uielement"] = package.preload["toriui.uielement"] or function()
        UIElement = UIElement or setmetatable({}, { __index = function() return function() end end })
        return UIElement
    end
    dofile(path)
    for _, rot in ipairs({ { 10, -20, 30 }, { 0, 90, 0 }, { 45, 0, 0 }, { -170, 33, 81 }, { 30, 90, -45 } }) do
        local frame = AtmoLayer.frameOf(rot)
        -- what the atmo file gets: written by Atmo.text, read back the way the game reads the line
        local text = MGE.Atmo.text({ objects = { { kind = "env_obj", id = 1, props = { rot = table.concat(rot, " ") } } } })
        local x, y, z = text:match("\n%s*rot%s+(%S+)%s+(%S+)%s+(%S+)")
        local m = Utils3D.MatrixToMatrixTB(EulerRotation.New(tonumber(x), tonumber(y), tonumber(z)):toMatrix())
        -- MGE's highlight hands the frame over row by row (Highlight.toMatrixTB): r0 r1 r2 = first row
        local expected = { frame[1][1], frame[1][2], frame[1][3], frame[2][1], frame[2][2], frame[2][3],
            frame[3][1], frame[3][2], frame[3][3] }
        T.nearList({ m.r0, m.r1, m.r2, m.r4, m.r5, m.r6, m.r8, m.r9, m.r10 }, expected, 1e-9,
            "rot " .. table.concat(rot, " "))
    end
end)

-- Atmo objects through the same transforms as objects (utils/transforms.lua: the rows and the gizmo): the
-- same lines, and the game never touched for them, also with an object of the same id in the world.
-- transforms.lua is loaded here with the world stubbed: one object in the world (its id 1), everything
-- else isn't. A drag's preview is AtmoLayer.liveGhost, checked against these commits below
if not MGE.Transforms then
    MGE.Joints = MGE.Joints or { idSet = function() return {} end, getLinked = function() return {} end,
        anyTouching = function() return false end }
    MGE.Camera = MGE.Camera or { followMoves = false }
    MGE.POS_ORIGIN = MGE.POS_ORIGIN or { 0, 0, 0 }
    dofile(MGE.scriptPath .. "utils/transforms.lua")
end
local Transforms = MGE.Transforms
local Mat3 = MGE.Mat3

local worldCalls = 0 -- set_obj_* calls, an atmo object must never make one
---World stubs for one object in the world with these sides and shape (box when nil)
local function world(id, sides, shape)
    get_obj_pos = function(i) if i == id - 1 then return 0, 0, 0 end return nil end
    get_obj_sides = function() return sides[1], sides[2], sides[3] end
    get_obj_shape = function() return shape or MGE.SHAPE.BOX end
    local function count() worldCalls = worldCalls + 1 end
    set_obj_pos, set_obj_rot, set_obj_sides = count, count, count
end

---An atmo copy of an object (same lines, same id: the clash the transforms must stay clear of), in the
---atmo list next to it
local function atmoTwin(obj)
    local twin = { kind = "atmo", id = obj.id, lines = {}, props = ModData.copy(obj.props) }
    ModData.parsed = { env_obj = { obj }, env_obj_joint = {}, atmo = { twin }, ignores = {}, trailer = {} }
    return twin
end

T.test("atmo objects are told apart from objects with the same id", function()
    local obj = object(1)
    local twin = atmoTwin(obj)
    T.ok(AtmoLayer.isAtmo(twin), "the atmo one")
    T.ok(not AtmoLayer.isAtmo(obj), "the object with the same id isn't")
end)

T.test("atmo move, rotate and scale write what the objects' own would, without touching the game", function()
    local cases = {
        { pos = "1 2 3", rot = "10 -20 30", sides = "2 1 0.5" },
        { pos = "-4 0.5 7", rot = "0 0 45", sides = "1 1 1" },
        { pos = "0 0 0", rot = "0 90 0", sides = "3 0.2 1" },
    }
    for i, props in ipairs(cases) do
        -- move
        local obj = object(1, { pos = props.pos, rot = props.rot, sides = props.sides })
        local twin = atmoTwin(obj)
        world(1, { 2, 1, 0.5 })
        Transforms.moveBy({ obj }, { 1, -2, 0.25 })
        worldCalls = 0
        Transforms.moveBy({ twin }, { 1, -2, 0.25 })
        T.eq(worldCalls, 0, "move " .. i .. ": the game untouched")
        T.eq(twin.props.pos, obj.props.pos, "move " .. i)

        -- rotate around the pivot by a matrix, like the gizmo's rotateByMatrix
        obj = object(1, { pos = props.pos, rot = props.rot, sides = props.sides })
        twin = atmoTwin(obj)
        local rotation = Mat3.mul(Mat3.mul(Mat3.rotX(0.3), Mat3.rotY(-0.7)), Mat3.rotZ(1.1))
        local pivot = { Transforms.getSelectionPivot({ obj }) }
        T.nearList({ Transforms.getSelectionPivot({ twin }) }, pivot, 1e-12, "rotate " .. i .. ": the same pivot")
        Transforms.rotateByMatrix({ obj }, rotation)
        worldCalls = 0
        Transforms.rotateByMatrix({ twin }, rotation)
        T.eq(worldCalls, 0, "rotate " .. i .. ": the game untouched")
        T.eq(twin.props.rot, obj.props.rot, "rotate " .. i .. ": rot line")
        T.eq(twin.props.pos, obj.props.pos, "rotate " .. i .. ": pos line")

        -- scale along the group frame (an object alone: its own axes)
        local s = {}
        for n in props.sides:gmatch("%S+") do s[#s + 1] = tonumber(n) end
        obj = object(1, { pos = props.pos, rot = props.rot, sides = props.sides })
        twin = atmoTwin(obj)
        world(1, s)
        T.nearList(Transforms.groupExtents({ twin }), Transforms.groupExtents({ obj }), 1e-9,
            "scale " .. i .. ": the Scale row's size from the sides line")
        Transforms.scaleBy({ obj }, { 2, 0.5, 1.5 })
        worldCalls = 0
        Transforms.scaleBy({ twin }, { 2, 0.5, 1.5 })
        T.eq(worldCalls, 0, "scale " .. i .. ": the game untouched")
        T.eq(twin.props.sides, obj.props.sides, "scale " .. i .. ": sides line")
        T.eq(twin.props.pos, obj.props.pos, "scale " .. i .. ": pos line")
    end
end)

T.test("in place: Rotate and Scale keep every position, rot and sides as the group's", function()
    local function pair()
        local a = { kind = "atmo", id = 1, lines = {}, props = { pos = "1 2 3", rot = "10 -20 30", sides = "2 1 0.5" } }
        local b = { kind = "atmo", id = 2, lines = {}, props = { pos = "-4 0.5 7", rot = "0 0 45", sides = "1 1 1" } }
        ModData.parsed = { env_obj = {}, env_obj_joint = {}, atmo = { a, b }, ignores = {}, trailer = {} }
        return { a, b }
    end
    world(99, { 1, 1, 1 }) -- nothing of theirs in the world
    local rotation = Mat3.mul(Mat3.rotX(0.3), Mat3.rotZ(1.1))
    local ok, err = pcall(function()
        local group = pair()
        Transforms.rotateByMatrix(group, rotation)
        Transforms.inPlace = true
        local list = pair()
        Transforms.rotateByMatrix(list, rotation)
        for i = 1, 2 do
            T.eq(list[i].props.pos, pair()[i].props.pos, "rotate " .. i .. ": the position stays")
            T.eq(list[i].props.rot, group[i].props.rot, "rotate " .. i .. ": turned as in the group")
        end

        Transforms.inPlace = false
        group = pair()
        Transforms.scaleBy(group, { 2, 0.5, 1.5 })
        Transforms.inPlace = true
        list = pair()
        Transforms.scaleBy(list, { 2, 0.5, 1.5 })
        for i = 1, 2 do
            T.eq(list[i].props.pos, pair()[i].props.pos, "scale " .. i .. ": the position stays")
            T.eq(list[i].props.sides, group[i].props.sides, "scale " .. i .. ": sized as in the group")
        end

        -- a drag's ghost (AtmoLayer.liveGhost) stays where it is too
        local ghost = { shape = "box", pos = { 1, 2, 3 }, frame = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }, sides = { 1, 1, 1 }, radius = 1 }
        local turned = AtmoLayer.liveGhost(ghost, { rotation = rotation, pivot = { 0, 0, 0 } })
        T.nearList(turned.pos, { 1, 2, 3 }, 1e-12, "ghost: rotated in place")
        local sized = AtmoLayer.liveGhost(ghost, { scale = { 2, 2, 2 }, pivot = { 0, 0, 0 }, frame = ghost.frame })
        T.nearList(sized.pos, { 1, 2, 3 }, 1e-12, "ghost: scaled in place")
        T.nearList(sized.sides, { 2, 2, 2 }, 1e-12, "ghost: its size still scaled")
    end)
    Transforms.inPlace = false
    if not ok then error(err, 0) end
end)

T.test("atmo spheres and pills scale like the objects' shapes", function()
    for _, case in ipairs({ { "sphere", MGE.SHAPE.SPHERE, "0.5 0.5 0.5" }, { "capsule", MGE.SHAPE.CAPSULE, "0.3 2 0" } }) do
        local obj = object(1, { pos = "0 0 0", rot = "0 0 30", sides = case[3], shape = case[1] })
        local twin = atmoTwin(obj)
        local s = {}
        for n in case[3]:gmatch("%S+") do s[#s + 1] = tonumber(n) end
        world(1, s, case[2])
        Transforms.scaleBy({ obj }, { 2, 1, 3 })
        Transforms.scaleBy({ twin }, { 2, 1, 3 })
        T.eq(twin.props.sides, obj.props.sides, case[1])
    end
end)

-- the drag preview works on the ghost (AtmoLayer.liveGhost) instead of copying and rewriting every selected
-- object's lines (Transforms moveBy / rotateByMatrix / scaleBy, what the final edit writes): it must end where they do
T.test("a drag's preview ghost matches the edit's lines", function()
    local function frameNear(a, b, eps, message)
        local fa, fb = {}, {}
        for i = 1, 3 do for j = 1, 3 do fa[#fa + 1], fb[#fb + 1] = a[i][j], b[i][j] end end
        T.nearList(fa, fb, eps, message)
    end
    local cases = {
        { shape = "box", pos = "1 2 3", rot = "0 0 0", sides = "1 2 0.5" },
        { shape = "box", pos = "-2 0.5 4", rot = "30 -45 60", sides = "0.5 1.5 2" },
        { shape = "sphere", pos = "3 -1 2", rot = "10 20 30", sides = "0.7 0.7 0.7" },
        { shape = "capsule", pos = "0 4 1", rot = "-60 15 90", sides = "0.3 2 0" },
    }
    local rotation = Mat3.mul(Mat3.rotZ(math.rad(35)), Mat3.mul(Mat3.rotY(math.rad(-20)), Mat3.rotX(math.rad(50))))
    local pivot = { 0.5, -1, 2 }
    local groupFrame = Mat3.mul(Mat3.rotZ(math.rad(25)), Mat3.rotX(math.rad(-15)))
    local factors = { 2, 0.5, 1.5 }
    for i, case in ipairs(cases) do
        local obj = { kind = "atmo", id = i, lines = {},
            props = { pos = case.pos, rot = case.rot, sides = case.sides, shape = case.shape } }
        local g = AtmoLayer.ghost(obj)

        local moved = AtmoLayer.liveGhost(g, { move = { 1, -2, 0.25 } })
        local copy = { kind = "atmo", id = i, lines = {}, props = ModData.copy(obj.props) }
        Transforms.moveBy({ copy }, { 1, -2, 0.25 })
        T.nearList(moved.pos, AtmoLayer.ghost(copy).pos, 1e-4, case.shape .. " " .. i .. ": move pos")

        local turned = AtmoLayer.liveGhost(g, { rotation = rotation, pivot = pivot })
        copy = { kind = "atmo", id = i, lines = {}, props = ModData.copy(obj.props) }
        Transforms.rotateByMatrix({ copy }, rotation, pivot)
        local want = AtmoLayer.ghost(copy)
        T.nearList(turned.pos, want.pos, 1e-3, case.shape .. " " .. i .. ": rotate pos")
        frameNear(turned.frame, want.frame, 1e-3, case.shape .. " " .. i .. ": rotate frame")

        local scaled = AtmoLayer.liveGhost(g, { scale = factors, pivot = pivot, frame = groupFrame })
        copy = { kind = "atmo", id = i, lines = {}, props = ModData.copy(obj.props) }
        Transforms.scaleBy({ copy }, factors, pivot, groupFrame)
        want = AtmoLayer.ghost(copy)
        T.nearList(scaled.pos, want.pos, 1e-3, case.shape .. " " .. i .. ": scale pos")
        T.nearList(scaled.sides, want.sides, 1e-3, case.shape .. " " .. i .. ": scale sides")
    end
end)

T.test("unloading the game's loaded atmo (MGE's start)", function()
    local unloads = 0
    local savedManager, savedAtmo = rawget(_G, "Atmospheres"), rawget(_G, "_ATMO")
    Atmospheres = { Unload = function() unloads = unloads + 1; _ATMO = nil end }
    _ATMO = nil
    T.eq(AtmoLayer.unloadGameAtmo(), false, "nothing loaded: nothing unloaded (the shader isn't reset)")
    T.eq(unloads, 0, "Unload not called")
    _ATMO = {}
    T.eq(AtmoLayer.unloadGameAtmo(), true, "loaded: unloaded")
    T.eq(unloads, 1, "Unload called once")
    T.eq(rawget(_G, "_ATMO"), nil, "the manager's flag is cleared")
    _ATMO = {}
    setup({})
    AtmoLayer.add({ object(1) })
    T.eq(unloads, 1, "adding to the atmo leaves the game's atmo alone")
    Atmospheres = { Unload = function() error("broken") end }
    T.eq(AtmoLayer.unloadGameAtmo(), false, "a failing Unload is caught")
    Atmospheres, _ATMO = savedManager, savedAtmo
end)

T.test("undo / redo of atmo changes: restored without a reload", function()
    local obj = object(1)
    local atmoObj = { kind = "atmo", id = 1, lines = {}, props = { shape = "box", pos = "0 0 0", sides = "1 1 1" } }
    ModData.parsed = { env_obj = { obj }, env_obj_joint = {}, atmo = { atmoObj }, ignores = {}, trailer = {} }
    MGE.History.reset()
    atmoObj.selected = true
    MGE.Transforms.moveBy({ atmoObj }, { 2, 0, 0 }) -- commits, like a gizmo move
    T.eq(atmoObj.props.pos, "2 0 0", "moved")
    applied = 0
    MGE.History.undo()
    local restored = ModData.parsed.atmo[1]
    T.eq(restored.props.pos, "0 0 0", "undo: the old pos line")
    T.eq(restored.kind, "atmo", "undo: still an atmo object")
    T.eq(restored.selected, true, "undo: the selection stays")
    T.eq(applied, 0, "undo: atmo only, no reload")
    MGE.History.redo()
    T.eq(ModData.parsed.atmo[1].props.pos, "2 0 0", "redo: moved again")
    T.eq(applied, 0, "redo: no reload")

    -- New / Delete in the atmo: the list itself changes, still no reload
    ModData.parsed.atmo[2] = { kind = "atmo", id = 2, lines = {}, props = { shape = "box", pos = "5 5 5" } }
    MGE.History.commit()
    MGE.History.undo()
    T.eq(#ModData.parsed.atmo, 1, "undo: the added one is gone")
    T.eq(applied, 0, "undo of an add: no reload")

    -- an object change with it still reloads when it has to (a deleted object)
    ModData.parsed.env_obj = {}
    MGE.History.commit()
    MGE.History.undo()
    T.eq(#ModData.parsed.env_obj, 1, "undo: the object is back")
    T.eq(applied, 1, "an object list change reloads")
end)

T.test("moving a joint's single end reloads (the game would drag the joint along live), undo too", function()
    local a, b, c = object(1), object(2), object(3)
    local joint = { kind = "env_obj_joint", id = 1, obj1 = 1, obj2 = 2, lines = {}, props = { pos = "1.5 0 0" } }
    ModData.parsed = { env_obj = { a, b, c }, env_obj_joint = { joint }, atmo = {}, ignores = {}, trailer = {} }
    MGE.History.reset()
    world(1, { 1, 1, 1 })
    -- the Joints transforms.lua took (a stand-in here): the real pair test (utils/joints.lua's anyTouching)
    local J = MGE.Joints
    local saved = { idSet = J.idSet, anyTouching = J.anyTouching }
    J.idSet = function(objects)
        local set = {}
        for _, obj in ipairs(objects) do set[obj.id] = true end
        return set
    end
    J.anyTouching = function(ids) return ids[joint.obj1] or ids[joint.obj2] or false end
    local ok, err = pcall(function()
        applied = 0
        Transforms.moveBy({ c }, { 1, 0, 0 })
        T.eq(applied, 0, "no joint: live only")
        Transforms.moveBy({ a }, { 1, 0, 0 })
        T.eq(applied, 1, "one end: a reload")
        T.eq(joint.props.pos, "1.5 0 0", "the joint stays")
        a.selected = true
        local steps = #MGE.History.states
        Transforms.positionTo({})
        a.selected = nil
        T.eq(applied, 1, "Pos with nothing typed: no reload")
        T.eq(#MGE.History.states, steps, "and no undo step")
        MGE.History.undo()
        T.eq(applied, 2, "undo of the end's move: a reload")
        MGE.History.undo()
        T.eq(applied, 2, "undo of the other's move: live")
    end)
    J.idSet, J.anyTouching = saved.idSet, saved.anyTouching
    if not ok then error(err, 0) end
end)

T.test("merged history steps: a wheel scroll is one undo step", function()
    local History = MGE.History
    local atmoObj = { kind = "atmo", id = 1, lines = {}, props = { shape = "box", pos = "0 0 0", sides = "1 1 1" } }
    ModData.parsed = { env_obj = {}, env_obj_joint = {}, atmo = { atmoObj }, ignores = {}, trailer = {} }
    History.reset()
    local function step(x, key)
        ModData.parsed.atmo[1].props.pos = x .. " 0 0"
        History.mergeKey = key
        History.commit()
        History.mergeKey = nil
    end
    step(1, "field 1,1")
    step(2, "field 1,1")
    step(3, "field 1,1")
    T.eq(#History.states, 2, "three steps on one field: one state")
    History.undo()
    T.eq(ModData.parsed.atmo[1].props.pos, "0 0 0", "undo: before the scroll")
    History.redo()
    T.eq(ModData.parsed.atmo[1].props.pos, "3 0 0", "redo: the scroll's last value")
    -- after an undo / redo the next step is new
    step(4, "field 1,1")
    T.eq(#History.states, 3, "after redo: a new state")
    -- another field, a plain commit and the mouse leaving the field all end the run
    step(5, "field 9,9")
    T.eq(#History.states, 4, "another field: a new state")
    step(6, nil)
    step(7, nil)
    T.eq(#History.states, 6, "plain commits never merge")
    step(8, "field 1,1")
    History.endMerge("field 1,1")
    step(9, "field 1,1")
    T.eq(#History.states, 8, "mouse left the field: a new state")
    History.endMerge("field 5,5") -- another field's leaving doesn't end this run
    step(10, "field 1,1")
    T.eq(#History.states, 8, "still the same run")
    History.reset()
    T.eq(History.lastMerge, nil, "reset ends the run")
end)

T.test("the Atmo list hides the objects for MGE to draw; undo keeps them hidden", function()
    local a = object(2, { color = "1 0 0 1", visible = "1" })
    local b = object(3, { visible = "0" })
    setup({ a, b })
    -- the world: two objects, the second one already hidden by its line
    local color, vis = { [1] = { 1, 0, 0, 1 }, [2] = { 1, 1, 1, 1 } }, { [1] = 1, [2] = 0 }
    local saved = { get_obj_pos, get_obj_color, set_obj_color, get_obj_vis, set_obj_vis }
    get_obj_pos = function(id) return color[id] and 0 or nil, 0, 0 end
    get_obj_color = function(id) local c = color[id] return c[1], c[2], c[3], c[4] end
    set_obj_color = function(id, r, g, bl, al) color[id] = { r, g, bl, al } end
    get_obj_vis = function(id) return vis[id] end
    set_obj_vis = function(id, v) vis[id] = v end
    local ok, err = pcall(function()
        AtmoLayer.setObjectsSeeThrough(true)
        T.eq(vis[1], 0, "hidden live on the Atmo list")
        T.ok(AtmoLayer.hiddenObjects()[1], "MGE draws it")
        T.eq(AtmoLayer.hiddenObjects()[2], nil, "an object hidden by its line isn't drawn")
        T.eq(table.concat(color[1], " "), "1 0 0 1", "colors untouched")
        a.props.color = "0 1 0 1"
        MGE.History.commit()
        MGE.History.undo() -- the restored lines are set live (applyLive), visible 1 among them
        T.eq(color[1][2], 0, "the undone color")
        T.eq(vis[1], 0, "still hidden after the undo")
        AtmoLayer.setObjectsSeeThrough(false)
        T.eq(vis[1], 1, "leaving the list shows it again")
        T.eq(vis[2], 0, "the one hidden by its line stays hidden")
        T.eq(AtmoLayer.hiddenObjects(), nil, "nothing for MGE to draw")
    end)
    get_obj_pos, get_obj_color, set_obj_color, get_obj_vis, set_obj_vis =
        saved[1], saved[2], saved[3], saved[4], saved[5]
    if not ok then error(err, 0) end
end)


T.test("undo keeps the atmo selection by object, not by list position", function()
    setup({})
    local atmo = {}
    for i = 1, 3 do atmo[i] = { kind = "atmo", id = i, lines = {}, props = { pos = i .. " 0 0", shape = "box" } } end
    ModData.parsed.atmo = atmo
    local History = MGE.History
    History.reset()
    local c = atmo[3]
    atmo[2].selected = true
    AtmoLayer.removeSelected() -- B gone: [A, C]
    History.commit()
    for _, obj in ipairs(ModData.parsed.atmo) do obj.selected = nil end
    c.selected = true -- C, now second in the list
    History.undo() -- B back in between: [A, B, C]
    local selected = {}
    for _, obj in ipairs(ModData.parsed.atmo) do
        if obj.selected then selected[#selected + 1] = obj.props.pos end
    end
    T.eq(table.concat(selected, ","), "3 0 0", "C still selected (was: B, now at C's old position)")
end)

T.test("collide lines: To atmo writes none (drawn only), To objects drops it, an import's overflow is solid", function()
    local a = object(60, { flag = "8" })
    setup({ a })
    a.selected = true
    AtmoLayer.moveIn()
    T.eq(a.props.collide, nil, "To atmo: no collide line")
    a.props.collide = "1 1"
    a.selected = true
    AtmoLayer.moveOut()
    T.eq(a.kind, "env_obj", "back")
    T.eq(a.props.collide, nil, "an object's collision is the game's: the line goes")
    setup({})
    local wall, set = object(1, { flag = "8" }), object(2, { flag = "8", collide = "1 0" })
    AtmoLayer.add({ wall, set })
    T.eq(wall.props.collide, "1 1", "overflow: solid")
    T.eq(set.props.collide, "1 0", "a line it had stays")
end)
