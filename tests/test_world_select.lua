-- utils/world_select.lua's Ctrl + Shift box select: everything the box touches (any part of a shape's box), off screen
-- centers and shapes around the camera too. Loaded here with its hooks off (run.lua's add_hook is a no-op)
local T = ...
local ModData = MGE.ModData

local saved = { WorldSelect = MGE.WorldSelect, Main = MGE.Main, parsed = ModData.parsed, Utils3D = Utils3D,
    uielement3d = package.loaded["toriui.uielement3d"], get_obj_pos = rawget(_G, "get_obj_pos"),
    get_obj_sides = rawget(_G, "get_obj_sides"), get_obj_shape = rawget(_G, "get_obj_shape"),
    get_obj_rot = rawget(_G, "get_obj_rot") }
package.loaded["toriui.uielement3d"] = package.loaded["toriui.uielement3d"] or true
Utils3D = Utils3D or { MatrixToMatrixTB = function(m) return m end }
local WorldSelect = dofile(MGE.scriptPath .. "utils/world_select.lua") or MGE.WorldSelect

-- camera at 0 -10 0 looking down +y, 1000 x 1000 screen: x = 500 + 1000 * x / depth, y = 500 - 1000 * z / depth
local view = { eye = { 0, -10, 0 }, forward = { 0, 1, 0 }, right = { 1, 0, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
    m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6, w = 1000, h = 1000 }

local atmoIds = 100
local function atmo(name, pos, sides, shape)
    atmoIds = atmoIds + 1
    return { kind = "env_obj", id = atmoIds, name = name, lines = {},
        props = { shape = shape or "box", pos = pos, sides = sides } }
end

T.test("world select: Ctrl + Shift box takes what it touches, not just centers inside", function()
    local objects = { -- id -> pos, sides, shape (game objects)
        [0] = { { 0, 0, 3 }, { 1, 1, 1 }, MGE.SHAPE.BOX }, -- above the box
        [1] = { { -3.5, 0, 0 }, { 0.2, 0.2, 0.2 }, MGE.SHAPE.SPHERE }, -- small, inside (screen x 150)
    }
    get_obj_pos = function(id) local o = objects[id] if o then return o[1][1], o[1][2], o[1][3] end end
    get_obj_sides = function(id) local s = objects[id][2] return s[1], s[2], s[3] end
    get_obj_shape = function(id) return objects[id][3] end
    get_obj_rot = function() return nil end
    MGE.Main = { listTab = "atmo", jointsShown = function() return false end }
    local wall = atmo("wall", "5 0 0", "20 0.5 2") -- x -5..15: its middle (x 1000) off the box, its end in it
    local aside = atmo("aside", "-8 0 0", "1 1 1")
    local behind = atmo("behind", "0 -20 0", "4 4 4")
    local room = atmo("room", "0 -10 0", "30 30 30") -- the camera inside it
    ModData.parsed = { env_obj = { { kind = "env_obj", id = 1, props = {} }, { kind = "env_obj", id = 2, props = {} } },
        atmo = { wall, aside, behind, room }, env_obj_joint = {}, ignores = {}, trailer = {} }
    local measure = WorldSelect.measureProjection
    WorldSelect.measureProjection = function() return view end
    local ok, err = pcall(function()
        local picked = {}
        for _, obj in ipairs(WorldSelect.pickBoxThrough(100, 450, 200, 550)) do
            picked[obj.name or ("object " .. obj.id)] = true
        end
        T.ok(picked.wall, "a long wall whose center is off the box")
        T.ok(not picked.aside, "beside the box: no")
        T.ok(not picked.behind, "behind the camera: no")
        T.ok(picked.room, "around the camera")
        T.ok(not picked["object 1"], "a game object above the box: no")
        T.ok(picked["object 2"], "a small sphere inside")
    end)
    WorldSelect.measureProjection = measure
    assert(ok, err)
end)

T.test("world select: Ctrl + Shift box on players takes the body parts and joints it touches", function()
    local savedPlayers = MGE.Players
    local engine = { "get_body_info", "get_joint_pos", "get_joint_radius" }
    local was = {}
    for _, name in ipairs(engine) do was[name] = rawget(_G, name) end
    MGE.Players = {
        count = function() return 1 end,
        exists = function() return true end,
        parts = function(_, kind)
            if kind == "body" then return { { id = 0, name = "long" } } end
            return { { id = 0, name = "inside" }, { id = 1, name = "aside" } }
        end,
    }
    local identity = { r0 = 1, r1 = 0, r2 = 0, r4 = 0, r5 = 1, r6 = 0, r8 = 0, r9 = 0, r10 = 1 }
    get_body_info = function() -- a box x -5..15: its middle off the box, its end in it
        return { pos = { x = 5, y = 0, z = 0 }, sides = { x = 20, y = 0.5, z = 2 }, rot = identity, shape = 1 }
    end
    get_joint_pos = function(_, id) if id == 0 then return -3.5, 0, 0 end return -8, 0, 0 end
    get_joint_radius = function() return 0.1 end
    local measure = WorldSelect.measureProjection
    WorldSelect.measureProjection = function() return view end
    local ok, err = pcall(function()
        local picked = {}
        for _, part in ipairs(WorldSelect.pickPartsBox(100, 450, 200, 550, true)) do picked[part.name] = part.kind end
        T.eq(picked.long, "body", "a long body part whose center is off the box")
        T.eq(picked.inside, "joint", "a joint inside")
        T.eq(picked.aside, nil, "a joint beside the box: no")
    end)
    WorldSelect.measureProjection, MGE.Players = measure, savedPlayers
    for _, name in ipairs(engine) do rawset(_G, name, was[name]) end
    assert(ok, err)
end)

T.test("world select: a click picks what testing every object's exact shape picks (bounding spheres first)", function()
    math.randomseed(3)
    local objects, list = {}, {}
    local shapes = { MGE.SHAPE.BOX, MGE.SHAPE.SPHERE, MGE.SHAPE.CAPSULE }
    for i = 0, 59 do
        local shape = shapes[i % 3 + 1]
        local sides = { 0.2 + math.random() * 3, 0.2 + math.random() * 3, 0.2 + math.random() * 0.5 }
        if i % 5 == 0 then sides = { 0.3, 0.3, 6 } end -- long and thin
        objects[i] = { { math.random() * 16 - 8, math.random() * 20, math.random() * 10 - 5 }, sides, shape }
        list[#list + 1] = { kind = "env_obj", id = i + 1, props = {} }
    end
    get_obj_pos = function(id) local o = objects[id] if o then return o[1][1], o[1][2], o[1][3] end end
    get_obj_sides = function(id) local s = objects[id][2] return s[1], s[2], s[3] end
    get_obj_shape = function(id) return objects[id][3] end
    get_obj_rot = function() return nil end
    ModData.parsed = { env_obj = list, atmo = {}, env_obj_joint = {}, ignores = {}, trailer = {} }
    local measure = WorldSelect.measureProjection
    WorldSelect.measureProjection = function() return view end
    local ok, err = pcall(function()
        local hits = 0
        for y = 0, 1000, 25 do
            for x = 0, 1000, 25 do
                local picked = WorldSelect.pick(x, y)
                local origin, dir = WorldSelect.cameraRay(x, y)
                local best, bestT = nil, math.huge
                for _, obj in ipairs(list) do
                    local t = WorldSelect.hitObject(origin, dir, obj.id - 1)
                    if t and t < bestT then best, bestT = obj, t end
                end
                if picked ~= best then error(string.format("at %d %d: %s, every shape: %s", x, y,
                    tostring(picked and picked.id), tostring(best and best.id))) end
                if best then hits = hits + 1 end
            end
        end
        T.ok(hits > 100, "many clicks hit something: " .. hits)
    end)
    WorldSelect.measureProjection = measure
    assert(ok, err)
end)

MGE.WorldSelect, MGE.Main, ModData.parsed, Utils3D = saved.WorldSelect, saved.Main, saved.parsed, saved.Utils3D
package.loaded["toriui.uielement3d"] = saved.uielement3d
get_obj_pos, get_obj_sides, get_obj_shape, get_obj_rot = saved.get_obj_pos, saved.get_obj_sides, saved.get_obj_shape,
    saved.get_obj_rot
