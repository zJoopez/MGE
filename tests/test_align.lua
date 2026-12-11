-- utils/transforms.lua: Align (Core tab): the move that lines a group up with another object by world boxes
local T = ...
if not MGE.Transforms then -- loaded with the world stubbed, as test_atmo_layer does
    MGE.Joints = MGE.Joints or { idSet = function() return {} end, getLinked = function() return {} end,
        anyTouching = function() return false end }
    MGE.Camera = MGE.Camera or { followMoves = false }
    dofile(MGE.scriptPath .. "utils/transforms.lua")
end
local Transforms = MGE.Transforms
if not MGE.Contact then dofile(MGE.scriptPath .. "utils/contact.lua") end
if not MGE.GizmoMath then dofile(MGE.scriptPath .. "utils/gizmo_math.lua") end
local GizmoMath = MGE.GizmoMath

---Runs fn with world objects { id = { shape, sides } }, their pos / rot from the props
local function withObjects(spec, fn)
    local saved = { get_obj_pos, get_obj_sides, get_obj_shape }
    local objects = {}
    for i, o in ipairs(spec) do objects[i] = { id = i, props = { pos = o.pos, rot = o.rot } } end
    get_obj_pos = function() return 0, 0, 0 end
    get_obj_sides = function(id) return unpack(spec[id + 1].sides) end
    get_obj_shape = function(id) return spec[id + 1].shape or MGE.SHAPE.BOX end
    local ok, err = pcall(fn, objects)
    get_obj_pos, get_obj_sides, get_obj_shape = saved[1], saved[2], saved[3]
    if not ok then error(err, 0) end
end

T.test("align: min, center, max and touch by world boxes", function()
    withObjects({
        { pos = "0 0 1", sides = { 2, 2, 2 } }, -- ref: -1..1, -1..1, 0..2
        { pos = "5 0 4", sides = { 1, 1, 1 } },
    }, function(o)
        local ref, box = o[1], { o[2] }
        local function at(axes, mode) return Transforms.alignOffset(box, ref, axes, mode) end
        T.nearList(at({ true, false, false }, "min"), { -5.5, 0, 0 }, 1e-9, "low x faces")
        T.nearList(at({ true, false, false }, "max"), { -4.5, 0, 0 }, 1e-9, "high x faces")
        T.nearList(at({ true, true, true }, "center"), { -5, 0, -3 }, 1e-9, "centers")
        T.nearList(at({ false, false, true }, "touch"), { 0, 0, -1.5 }, 1e-9, "above: down onto its top")
        T.nearList(at({ true, false, false }, "touch"), { -3.5, 0, 0 }, 1e-9, "against its high x side")
        T.nearList(at({ true, false, false }, "-touch"), { -6.5, 0, 0 }, 1e-4, "-touch: against its low x side")
        T.nearList(at({ false, false, true }, "-touch"), { 0, 0, -4.5 }, 1e-4, "-touch: under it, from above")
    end)
end)

T.test("align: touch keeps the side; a group moves as one; turned and round shapes by their box", function()
    withObjects({
        { pos = "0 0 0", sides = { 2, 2, 2 } },
        { pos = "-4 0 0", sides = { 2, 2, 2 }, rot = "0 0 45" },
        { pos = "-6 0 0", sides = { 0.5, 0, 0 }, shape = MGE.SHAPE.SPHERE },
    }, function(o)
        local half = math.sqrt(2) -- the turned box reaches this far along x
        T.nearList(Transforms.alignOffset({ o[2] }, o[1], { true, false, false }, "-touch"), { -1 - (-4 + half), 0, 0 }, 1e-4,
            "on its low x side: the corner against the face")
        T.nearList(Transforms.alignOffset({ o[2], o[3] }, o[1], { true, false, false }, "max"), { 1 - (-4 + half), 0, 0 },
            1e-6, "the pair by its outer face")
        T.nearList(Transforms.alignOffset({ o[3] }, o[1], { true, false, false }, "min"), { -1 - (-6.5), 0, 0 }, 1e-9,
            "a sphere: its radius")
    end)
end)

local function box(x, y, z, half)
    half = half or 1
    return { min = { x - half, y - half, z - half }, max = { x + half, y + half, z + half } }
end

T.test("drag snap: stops flush, jumps past the middle, leaves touching and misses alone", function()
    local movers, wall = { box(-5, 0, 0) }, { box(0, 0, 0) } -- touching at a move of 3, centered at 5
    local x = { { 1, 0, 0 } }
    local function at(move) return GizmoMath.pushOut(movers, wall, { move, 0, 0 }, x)[1] end
    T.near(at(2), 2, 1e-9, "short of it")
    T.near(at(3), 3, 1e-9, "touching")
    T.near(at(4), 3, 1e-9, "into it: stopped at its face")
    T.near(at(6), 7, 1e-9, "past the middle: the far side")
    T.near(at(8), 8, 1e-9, "beyond")
    T.near(GizmoMath.pushOut(movers, { box(0, 5, 0) }, { 5, 0, 0 }, x)[1], 5, 1e-9, "not in the way on y")
    local two = { box(0, 0, 0), box(2, 0, 0) }
    T.near(GizmoMath.pushOut(movers, two, { 4.5, 0, 0 }, x)[1], 3, 1e-9, "two side by side: never into the next")
end)

T.test("drag snap: a plane drag takes the shorter way out; turned axes; dirs per handle", function()
    local out = GizmoMath.pushOut({ box(-5, -5, 0) }, { box(0, 0, 0) }, { 3.5, 5, 0 },
        GizmoMath.dragDirs({ kind = "plane", index = 3 }))
    T.nearList(out, { 3, 5, 0 }, 1e-9, "x is the shorter way")
    local d = math.sqrt(0.5)
    local diag = GizmoMath.pushOut({ box(-5, -5, 0) }, { box(0, 0, 0) }, { 4, 4, 0 }, { { d, d, 0 } })
    T.nearList(diag, { 3, 3, 0 }, 1e-9, "along a turned axis: corner to corner")
    T.eq(#GizmoMath.dragDirs({ kind = "plane", index = 1 }), 2, "a plane: two world axes")
    T.eq(GizmoMath.dragDirs({ kind = "axis", dir = { 0, 0, 1 } })[1][3], 1, "an axis: its own")
end)

T.test("drag snap: boxes of the selection and the others; a mover ignores what it already overlaps", function()
    local saved = MGE.ModData.parsed
    local ok, err = pcall(function()
        withObjects({
            { pos = "0 0 0", sides = { 2, 2, 2 } },   -- selected
            { pos = "5 0 0", sides = { 2, 2, 2 } },   -- an obstacle
            { pos = "0 0 0", sides = { 20, 20, 20 } }, -- the selection sits inside it
        }, function(o)
            MGE.ModData.parsed = { env_obj = o, atmo = {} }
            local movers, obstacles = Transforms.snapBoxes({ o[1] })
            T.eq(#movers, 1, "one mover")
            T.eq(#obstacles, 2, "both others")
            T.nearList(obstacles[1].min, { 4, -1, -1 }, 1e-9, "the other box")
            T.near(GizmoMath.pushOut(movers, obstacles, { 3.5, 0, 0 }, { { 1, 0, 0 } })[1], 3, 1e-9,
                "stops at it, not thrown out of the box it sits in")
        end)
    end)
    MGE.ModData.parsed = saved
    if not ok then error(err, 0) end
end)

T.test("drag snap: one of the selection overlapping an obstacle doesn't let the others through it", function()
    local saved = MGE.ModData.parsed
    local ok, err = pcall(function()
        withObjects({
            { pos = "0 0 0", sides = { 2, 10, 10 } },                       -- the wall, face at x = -1
            { pos = "-1 -3 0", sides = { 0.5, 0, 0 }, shape = MGE.SHAPE.SPHERE }, -- already in it
            { pos = "-5 3 0", sides = { 0.5, 0, 0 }, shape = MGE.SHAPE.SPHERE },
        }, function(o)
            MGE.ModData.parsed = { env_obj = o, atmo = {} }
            local movers, obstacles = Transforms.snapBoxes({ o[2], o[3] })
            T.near(GizmoMath.pushOut(movers, obstacles, { 4, 0, 0 }, { { 1, 0, 0 } })[1], 3.5, 1e-4,
                "the free sphere still stops at the wall")
        end)
    end)
    MGE.ModData.parsed = saved
    if not ok then error(err, 0) end
end)

T.test("align: Each lines every object up by itself, Group moves them as one; moveEach writes both", function()
    local saved = { MGE.ModData.parsed, set_obj_pos, set_obj_rot }
    set_obj_pos, set_obj_rot = function() end, function() end
    local ok, err = pcall(function()
        withObjects({
            { pos = "0 0 0", sides = { 2, 2, 2 } },
            { pos = "5 0 4", sides = { 1, 1, 1 } },
            { pos = "-5 0 6", sides = { 1, 1, 1 } },
        }, function(o)
            MGE.ModData.parsed = { env_obj = o, atmo = {}, env_obj_joint = {} }
            local both, z = { o[2], o[3] }, { false, false, true }
            local each = Transforms.alignOffsets(both, o[1], z, "touch", true)
            T.near(each[o[2]][3], -2.5, 1e-9, "each down onto it")
            T.near(each[o[3]][3], -4.5, 1e-9, "by its own height")
            local group = Transforms.alignOffsets(both, o[1], z, "touch", false)
            T.near(group[o[2]][3], -2.5, 1e-9, "the lowest decides")
            T.near(group[o[3]][3], -2.5, 1e-9, "the same for all")
            Transforms.moveEach(both, each)
            T.eq(o[2].props.pos, "5 0 1.5", "written")
            T.eq(o[3].props.pos, "-5 0 1.5", "each its own")
        end)
    end)
    MGE.ModData.parsed, set_obj_pos, set_obj_rot = saved[1], saved[2], saved[3]
    if not ok then error(err, 0) end
end)

T.test("contact: turned and round shapes touch where they really meet", function()
    withObjects({
        { pos = "0 0 0", sides = { 2, 2, 2 }, rot = "0 0 45" },              -- ref, a diamond seen from above
        { pos = "-5 1 0", sides = { 0.5, 0.5, 0.5 } },                       -- a small box beside, off center
        { pos = "-5 0 0", sides = { 0.5, 0, 0 }, shape = MGE.SHAPE.SPHERE },
        { pos = "0 0 0", sides = { 2, 2, 2 } },
        { pos = "-5 0 4", sides = { 1, 0, 0 }, shape = MGE.SHAPE.SPHERE },
    }, function(o)
        local x = { true, false, false }
        -- the diamond's left half is |x| + |y| <= sqrt 2: at y 0.75 (the box's near edge) it reaches -(sqrt2 - 0.75)
        T.near(Transforms.alignOffset({ o[2] }, o[1], x, "-touch")[1], -(math.sqrt(2) - 0.75) - (-4.75), 1e-3,
            "a box against the turned face, past the box around it")
        T.near(Transforms.alignOffset({ o[3] }, o[1], x, "-touch")[1], -math.sqrt(2) - 0.5 - (-5), 1e-3,
            "a sphere on the corner")
        -- a sphere r 1 over a box's top edge, offset 1.6 in x: meets the edge at height sqrt(1 - 0.6^2) above it
        o[5].props.pos = "-1.6 0 4"
        T.near(Transforms.alignOffset({ o[5] }, o[4], { false, false, true }, "touch")[3], 1 + 0.8 - 4, 1e-3,
            "a sphere settles on an edge")
    end)
end)

T.test("contact: drag snap stops on the real shapes; boxes overlapping while shapes don't still count", function()
    local function sphere(x, y, r)
        return { min = { x - r, y - r, -r }, max = { x + r, y + r, r },
            shape = { kind = "round", c = { x, y, 0 }, a = { 0, 0, 0 }, r = r } }
    end
    local out = GizmoMath.pushOut({ sphere(-5, 1.2, 1) }, { sphere(0, 0, 1) }, { 4.5, 0, 0 }, { { 1, 0, 0 } })
    T.near(out[1], 5 - math.sqrt(4 - 1.44), 1e-3, "off center: the spheres meet, not their boxes")
    local pass = GizmoMath.pushOut({ sphere(-5, 1.8, 1) }, { sphere(0, 1.8 - 2.1, 1) }, { 5, 0, 0 }, { { 1, 0, 0 } })
    T.near(pass[1], 5, 1e-9, "boxes cross, the spheres pass each other")
    local pill = { min = { -0.5, -0.5, -2 }, max = { 0.5, 0.5, 2 },
        shape = { kind = "round", c = { 0, 0, 0 }, a = { 0, 0, 1.5 }, r = 0.5 } }
    local box = { min = { -4, -1, -1 }, max = { -2, 1, 1 } }
    T.near(GizmoMath.pushOut({ box }, { pill }, { 2, 0, 0 }, { { 1, 0, 0 } })[1], 1.5, 1e-3, "a box against a pill's side")
end)

T.test("align: an object's surface distance follows its shape and turn", function()
    withObjects({
        { pos = "0 0 0", sides = { 2, 4, 6 } },
        { pos = "0 0 0", sides = { 2, 4, 6 }, rot = "0 0 90" },
        { pos = "0 0 0", sides = { 0.5, 0, 0 }, shape = MGE.SHAPE.SPHERE },
        { pos = "0 0 0", sides = { 0.5, 2, 0 }, shape = MGE.SHAPE.CAPSULE },
    }, function(o)
        T.near(Transforms.surfaceDistance(o[1], { 1, 0, 0 }), 1, 1e-9, "box: half its x side")
        T.near(Transforms.surfaceDistance(o[1], { 0, 0, -1 }), 3, 1e-9, "half its z side")
        T.near(Transforms.surfaceDistance(o[2], { 1, 0, 0 }), 2, 1e-9, "turned a quarter: half its y side")
        T.near(Transforms.surfaceDistance(o[3], { 0, 1, 0 }), 0.5, 1e-9, "sphere: its radius")
        T.near(Transforms.surfaceDistance(o[4], { 1, 0, 0 }), 0.5, 1e-9, "pill side: the radius")
        T.near(Transforms.surfaceDistance(o[4], { 0, 0, 1 }), 1.5, 1e-9, "pill end: half the length and the cap")
    end)
end)

T.test("drag previews: from the file's pos and rot every frame (parsed once), new lines read again", function()
    withObjects({ { pos = "1 2 3", rot = "0 0 90", sides = { 1, 1, 1 } } }, function(o)
        local savedPos, savedRot = set_obj_pos, set_obj_rot
        local at, rot = nil, nil
        set_obj_pos = function(_, x, y, z) at = { x, y, z } end
        set_obj_rot = function(_, x, y, z) rot = { x, y, z } end
        local ok, err = pcall(function()
            Transforms.previewMove(o, { 1, 0, 0 })
            T.eq(table.concat(at, " "), "2 2 3")
            T.near(rot[3], math.rad(90), 1e-9, "the file's rotation")
            Transforms.previewMove(o, { 0, 0, 2 }) -- the next frame: from the file again, not the last preview
            T.eq(table.concat(at, " "), "1 2 5")
            o[1].props.pos = "0 0 0" -- committed: a new line
            Transforms.previewMove(o, { 1, 1, 1 })
            T.eq(table.concat(at, " "), "1 1 1", "the new line")
            Transforms.previewRotate(o, MGE.Mat3.rotZ(math.pi / 2), { 0, 0, 0 })
            T.near(at[1], 0, 1e-9) -- 0 0 0 turned about the pivot stays
        end)
        set_obj_pos, set_obj_rot = savedPos, savedRot
        if not ok then error(err, 0) end
    end)
end)
