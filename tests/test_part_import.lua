-- utils/part_import.lua: an object asset as a fighter's extra limbs (docs/players-parts.md), with a scooter like
-- assets/obj/scooter.tbm, and the Color row's data
local T = ...
local BodyParts, PartImport = MGE.BodyParts, MGE.PartImport

local function object(id, shape, pos, sides, mass, more)
    return { "env_obj " .. id, "   shape " .. shape, "   pos " .. pos, "   sides " .. sides, "   mass " .. mass,
        "   flag 0", "   friction 10000", "   color 0.44 0.05 0.44 1", more }
end
local function asset(blocks, name)
    local lines = {}
    for _, block in ipairs(blocks) do for _, l in ipairs(block) do lines[#lines + 1] = l end end
    return PartImport.read(MGE.FileHandler.parseLines(lines), name or "scooter.tbm")
end
local function scooter()
    return asset({
        object(1, "box", "1 0.3 0.3", "0.4 1.2 0.15", "0.005"), object(2, "sphere", "1 1.3 0.25", "0.25 0.5 0.15", "0.0025"),
        object(3, "sphere", "1 -0.7 0.25", "0.25 0.5 0.15", "0.0025"), object(4, "box", "1 -0.7 1.16", "0.15 0.15 1.1", "0.005"),
        object(5, "box", "1 -0.7 1.6", "1.2 0.12 0.12", "0.0025"),
        { "env_obj_joint 1 4 5", "   pos 1 -0.7 1.6" },
        { "env_obj_joint 2 1 4", "   pos 1 -0.7 0.25", "   axis 0 0 1", "   range 4 -4" },
        { "env_obj_joint 3 4 3", "   pos 1 -0.7 0.25", "   axis -1 0 0", "   range 4 -4" },
        { "env_obj_joint 4 1 2", "   pos 1 1.3 0.25", "   axis -1 0 0", "   range 4 -4", "   strength 3", "   velocity 7" },
    })
end
local function opts(mode, part, main) return { mode = mode, part = part, main = main, strength = 0.2, velocity = 80 } end
local function prop(section, kind, name, key)
    return BodyParts.getProp(BodyParts.part(section, kind, name) --[[@as BodyPart]], key)
end
local function links(section)
    local out = {}
    for _, j in ipairs(BodyParts.extraNames(section, "joint")) do out[#out + 1] = prop(section, "joint", j, "connect") end
    return table.concat(out, ", ")
end

T.test("part import: a scooter with the cut-off left foot as its deck", function()
    local a = scooter()
    T.eq(a.main, 1, "the biggest object is the main one")
    local section = BodyParts.parseSection({})
    local bodies, joints, why = PartImport.needs(section, a, opts("cut", "l_foot", 1))
    T.eq(bodies .. " " .. joints .. " " .. tostring(why), "5 4 nil", "four parts and the foot's copy")
    local names = PartImport.add(section, a, opts("cut", "l_foot", 1)) --[[@as string[] ]]
    T.eq(table.concat(names, " "), "l_foot scooter_1 scooter_2 scooter_3 scooter_4", "the parts, the deck first")
    T.eq(#BodyParts.extraNames(section, "body"), bodies, "as many bodies as said")
    T.eq(#BodyParts.extraNames(section, "joint"), joints, "and joints")
    T.eq(links(section), "l_foot scooter_3, l_foot scooter_1, scooter_3 scooter_4, scooter_3 scooter_2",
        "joined from the deck outward")
    local attached = BodyParts.attachedBodies(section)
    T.ok(attached.l_foot2 ~= nil and attached.l_foot == nil and attached.scooter_4 == nil, "loose, a copy on the ankle")
    local D = BodyParts.placed(section, "l_foot") --[[@as number[] ]]
    local offsets = { scooter_1 = { 0, 1, -0.05 }, scooter_2 = { 0, -1, -0.05 }, scooter_3 = { 0, -1, 0.86 },
        scooter_4 = { 0, -1, 1.3 } }
    for name, o in pairs(offsets) do
        T.nearList(BodyParts.placed(section, name), { D[1] + o[1], D[2] + o[2], D[3] + o[3] }, 1e-5, name .. " keeps its place")
    end
    T.ok(D[1] - 0.6 > 2.35 + 0.11, "beside the left hand")
    T.near(D[3] - 0.3, 0.06, 1e-5, "its wheels on the fighter's ground")
    T.nearList(BodyParts.vector(section, "body", "l_foot", "sides"), { 0.4, 1.2, 0.15 }, 1e-6, "the foot is the deck now")
    T.near(BodyParts.number(section, "l_foot", "density"), 0.005 / 0.072, 1e-5, "with its mass")
    T.nearList(BodyParts.vector(section, "body", "l_foot2", "sides"), { 0.2, 0.5, 0.08 }, 1e-6, "the copy a normal foot")
    T.near(BodyParts.number(section, "scooter_1", "density"), 0.0025 / (4 / 3 * math.pi * 0.25 ^ 3), 1e-5, "a wheel's mass")
    T.nearList(BodyParts.color(section, "scooter_1"), { 0.44, 0.05, 0.44 }, 1e-6, "its color")
    T.eq(prop(section, "joint", "scooter_j3", "range"), "0 0", "the bar locked to the stem")
    T.eq(prop(section, "joint", "scooter_j1", "range"), "4 -4", "the stem turns")
    T.eq(prop(section, "joint", "scooter_j1", "strength") .. " " .. prop(section, "joint", "scooter_j1", "velocity"), "0.2 80",
        "with the typed motor")
    T.eq(prop(section, "joint", "scooter_j2", "strength") .. " " .. prop(section, "joint", "scooter_j2", "velocity"), "3 7",
        "an asset joint keeps its own")
    local ball = BodyParts.vector(section, "joint", "scooter_j4", "pos") --[[@as number[] ]]
    T.near(math.abs(ball[1] - D[1]), 0.28, 0.011, "the wheel's joint beside it, on its axle")
    T.nearList({ ball[2] - D[2], ball[3] - D[3] }, { -1, -0.05 }, 1e-5, "the same hinge")
    T.ok(BodyParts.putBack(section, "l_foot"), "the foot can be put back")
end)

T.test("part import: hung on a hand, locked there; a second one gets free names", function()
    local a = asset({ object(7, "box", "0 0 5", "0.1 0.1 1", "0.00001", "   rot 0 30 0"), object(8, "box", "0 0 6", "0.2 0.2 0.2", "0.001") },
        "my sword.tbm")
    local section = BodyParts.parseSection({})
    local bodies, joints = PartImport.needs(section, a, opts("connect", "r_hand", 7))
    T.eq(bodies .. " " .. joints, "2 2", "both objects, the loose one locked on too")
    local names, light = PartImport.add(section, a, opts("connect", "r_hand", 7))
    T.eq(table.concat(names --[[@as string[] ]], " "), "my_sword_1 my_sword_2", "names the game takes")
    T.eq(light, 1, "one too light for the physics")
    T.eq(links(section), "r_hand my_sword_1, my_sword_1 my_sword_2", "hung on the hand")
    T.ok(BodyParts.attachedBodies(section).my_sword_2 ~= nil, "all on the fighter")
    local A = BodyParts.placed(section, "my_sword_1") --[[@as number[] ]]
    local B = BodyParts.placed(section, "my_sword_2") --[[@as number[] ]]
    T.nearList({ B[1] - A[1], B[2] - A[2], B[3] - A[3] }, { 0, 0, 1 }, 1e-5, "in the asset's layout, the turned one too")
    T.ok(A[1] < -0.35 - 0.11, "outward from the hand")
    names = PartImport.add(section, a, opts("connect", "l_hand", 7))
    T.eq(table.concat(names --[[@as string[] ]], " "), "my_sword_3 my_sword_4", "the next numbers")
end)

T.test("part import: a turned asset's joint axis, which its objects carry, becomes the fighter's", function()
    local a = asset({ object(1, "box", "0 0 0", "1 1 1", "1", "   rot 0 0 -90"), object(2, "box", "0 2 0", "0.5 0.5 0.5", "1", "   rot 0 0 -90"),
        { "env_obj_joint 1 1 2", "   pos 0 1 0", "   axis 1 0 0", "   range 1 -1" } })
    T.nearList(a.joints[1].axis, { 0, 1, 0 }, 1e-6, "turned with them")
end)

T.test("part import: what it refuses, nothing changed then", function()
    local section = BodyParts.parseSection({})
    local static = asset({ { "env_obj 1", "   shape box", "   pos 0 0 0", "   sides 1 1 1", "   flag 8" } })
    local names, why = PartImport.add(section, static, opts("connect", "groin", 1))
    T.ok(names == nil and tostring(why):find("Static", 1, true), "static objects")
    local many = {}
    for i = 1, 17 do many[i] = object(i, "box", i .. " 0 0", "0.1 0.1 0.1", "0.001") end
    T.ok(tostring(select(3, PartImport.needs(section, asset(many), opts("connect", "groin", 1)))):find("room for 16", 1, true),
        "too many")
    T.ok(select(3, PartImport.needs(section, scooter(), opts("cut", "head", 1))) ~= nil, "only hands and feet are cut off")
    T.eq(#section.parts, 0, "untouched")
    BodyParts.cutOff(section, "l_foot")
    T.eq(select(3, PartImport.needs(section, scooter(), opts("cut", "l_foot", 1))), "l_foot is cut off already", "taken")
end)

T.test("part import: joints twice on a pair and locked loops are left out", function()
    local a = asset({ object(1, "box", "0 0 0", "1 1 1", "1"), object(2, "box", "1 0 0", "0.5 0.5 0.5", "1"),
        object(3, "box", "2 0 0", "0.5 0.5 0.5", "1"),
        { "env_obj_joint 1 1 2" }, { "env_obj_joint 2 2 3" }, { "env_obj_joint 3 1 3" }, { "env_obj_joint 4 2 1", "   pos 0 0 0" } })
    T.eq(#a.joints, 2, "a katana's triangle: two locks hold it")
end)

T.test("body parts: color of extra parts only, with Mirror's twin", function()
    local section = BodyParts.parseSection({ "   env_obj 0", "   body l_fin", "      color 1 0 0", "   joint lj",
        "      connect l_hand l_fin", "   body r_fin", "   joint rj", "      connect r_hand r_fin", "   env_obj 0" })
    T.eq(BodyParts.color(section, "head"), nil, "classic: none")
    T.nearList(BodyParts.color(section, "r_fin"), { 1, 1, 1 }, 0, "white without a line")
    BodyParts.setColor(section, { "l_fin", "head" }, function(c) return { c[1], 0.5, c[3] } end, true)
    T.eq(prop(section, "body", "l_fin", "color"), "1 0.5 0", "one channel typed, the others kept")
    T.eq(prop(section, "body", "r_fin", "color"), "1 0.5 1", "the twin too")
    T.eq(BodyParts.part(section, "body", "head"), nil, "the head left alone")
end)
