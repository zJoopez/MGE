-- utils/body_parts.lua: player sections' body / joint blocks, the classic defaults, the player frame fit,
-- rot lines and mirror twins, and the edit rule (joints move only between moved bodies)
local T = ...
local BodyParts, Mat3, FileHandler = MGE.BodyParts, MGE.Mat3, MGE.FileHandler
if not MGE.Transforms then -- PartTarget scales with it, loaded with the world stubbed as in test_align
    MGE.Joints = MGE.Joints or { idSet = function() return {} end, getLinked = function() return {} end,
        anyTouching = function() return false end }
    MGE.Camera = MGE.Camera or { followMoves = false }
    dofile(MGE.scriptPath .. "utils/transforms.lua")
end

local function vec(section, kind, name, key) return BodyParts.vector(section, kind, name, key) end

T.test("body parts: a section reads and writes back as written; a change rewrites only its line", function()
    local lines = { "  # model by someone", "   body head", "      shape sphere", "      pos 1.00 0.85 2.65",
        "\tbody GROIN", "      sides 0.2 0.15 0.2", "   joint neck", "     radius 0.11" }
    local section = BodyParts.parseSection(lines)
    T.eq(table.concat(BodyParts.sectionLines(section), "\n"), table.concat(lines, "\n"), "round trip")
    T.eq(#section.preamble, 1, "the line before the first part")
    local head = BodyParts.part(section, "body", "head") --[[@as BodyPart]]
    BodyParts.setProp(head, "pos", "1 2 3")
    local out = BodyParts.sectionLines(section)
    T.eq(out[4], "      pos 1 2 3", "the changed line")
    T.eq(out[3], "      shape sphere", "the others as written")
    T.ok(BodyParts.part(section, "body", "groin") ~= nil, "names read lower case")
    T.eq(BodyParts.part(section, "body", "r_hand"), nil, "missing without create")
    local hand = BodyParts.part(section, "body", "R_HAND", true) --[[@as BodyPart]]
    BodyParts.setProp(hand, "sides", "0.1 0.1 0.1")
    out = BodyParts.sectionLines(section)
    T.eq(out[#out - 1], "   body r_hand", "a new part at the end")
    T.eq(out[#out], "      sides 0.1 0.1 0.1", "with its line")
end)

T.test("body parts: a player's section from the mod, written back to that player only", function()
    T.files["bodies.tbm"] = table.concat({ "version 15", "gamerule", "   numplayers 2",
        "player 0", "   body head", "      pos 1 0.85 3", "player 1", "   body head", "      pos 1 0.85 2.65", "" }, "\n")
    local parsed = FileHandler.ParseMod("bodies.tbm")
    local s0, own = BodyParts.section(parsed, 0)
    T.ok(own, "player 0 has its own section")
    T.nearList(vec(s0, "body", "head", "pos"), { 1, 0.85, 3 }, 1e-9, "its line")
    T.nearList(vec(s0, "body", "groin", "pos"), { 1, 1, 1.55 }, 1e-9, "a missing one: the classic default")
    BodyParts.setProp(BodyParts.part(s0, "body", "head") --[[@as BodyPart]], "pos", "2 2 2")
    BodyParts.write(parsed, 0, s0)
    T.nearList(vec(BodyParts.section(parsed, 0), "body", "head", "pos"), { 2, 2, 2 }, 1e-9, "written")
    T.nearList(vec(BodyParts.section(parsed, 1), "body", "head", "pos"), { 1, 0.85, 2.65 }, 1e-9, "player 1 kept")

    T.files["nobody.tbm"] = "version 15\ngamerule\n   numplayers 2\n"
    local _, ownNone = BodyParts.section(FileHandler.ParseMod("nobody.tbm"), 0)
    T.ok(not ownNone, "no section: not its own")
end)

T.test("body parts: shapes as MGE writes them; the head keeps its sphere", function()
    local section = BodyParts.parseSection({ "   body l_leg", "      shape capsule", "   body chest", "      shape Cube",
        "   body breast", "      shape cylinder" })
    T.eq(BodyParts.shape(section, "l_leg"), "cylinder", "capsule reads as cylinder")
    T.eq(BodyParts.shape(section, "chest"), "box", "cube as box")
    T.eq(BodyParts.shape(section, "breast"), "cylinder", "as written")
    T.eq(BodyParts.shape(section, "head"), "sphere", "missing: the default")
    T.ok(not BodyParts.canChangeShape("head") and not BodyParts.canChangeShape("HEAD"), "not the head")
    T.ok(BodyParts.canChangeShape("r_thigh"), "the others")
end)

T.test("body parts: rot lines turn as env_obj's, and back", function()
    local m = BodyParts.rotMatrix({ 0, 0, 30 })
    local expected = Mat3.rotZ(math.rad(-30))
    for i = 1, 3 do T.nearList(m[i], expected[i], 1e-12, "rotZ(-z) row " .. i) end
    local r = BodyParts.rotLine(BodyParts.rotMatrix({ 10, 20, 30 }))
    T.nearList(r, { 10, 20, 30 }, 1e-9, "round trip")
end)

---The classic bodies placed by a frame (what the game does to a player's file layout)
local function placed(R, t)
    local points = {}
    local names = {}
    for name in pairs(BodyParts.DEFAULTS.body) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
        local p = BodyParts.DEFAULTS.body[name].pos
        local q = Mat3.apply(R, p)
        points[#points + 1] = { file = { p[1], p[2], p[3] }, live = { q[1] + t[1], q[2] + t[2], q[3] + t[3] }, name = name }
    end
    return points
end

T.test("body parts: the player frame fit, file <-> world", function()
    local R, t = Mat3.rotZ(math.pi), { 2, 0.25, -0.06 } -- classic player 1 (measured)
    local frame = BodyParts.fitFrame(placed(R, t)) --[[@as BodyFrame]]
    T.ok(frame ~= nil, "fitted")
    T.near(frame.worst, 0, 1e-9, "every part fits")
    for i = 1, 3 do T.nearList(frame.R[i], R[i], 1e-9, "R row " .. i) end
    T.nearList(frame.t, t, 1e-9, "t")
    local w = BodyParts.toWorld(frame, { 0.45, 0.9, 2.3 })
    T.nearList(BodyParts.toFile(frame, w), { 0.45, 0.9, 2.3 }, 1e-9, "toFile undoes toWorld")
    -- a world turn about z by 90 degrees is the same turn in a frame turned about z
    local f = BodyParts.rotationToFile(frame, Mat3.rotZ(math.pi / 2))
    local z = Mat3.rotZ(math.pi / 2)
    for i = 1, 3 do T.nearList(f[i], z[i], 1e-9, "rotationToFile row " .. i) end

    local bent = placed(Mat3.rotZ(math.pi / 2), { 4.85, 0.9, -0.06 })
    bent[1].live[3] = bent[1].live[3] + 0.5 -- one part not where the file puts it
    T.ok(BodyParts.fitFrame(bent).worst > 0.1, "a part off: worst shows it")
    T.eq(BodyParts.fitFrame({ { file = { 0, 0, 0 }, live = { 0, 0, 0 } }, { file = { 1, 0, 0 }, live = { 1, 0, 0 } },
        { file = { 2, 0, 0 }, live = { 2, 0, 0 } } }), nil, "points on a line: no fit")
end)

T.test("body parts: measureFrame from the live bodies", function()
    local saved = { BODYPARTS = BODYPARTS, get_body_info = get_body_info }
    local ok, err = pcall(function()
        BODYPARTS = {}
        local id = 0
        for name in pairs(BodyParts.DEFAULTS.body) do
            BODYPARTS[name:upper()] = id
            id = id + 1
        end
        local live = {}
        for _, p in ipairs(placed(Mat3.rotZ(math.pi), { 2, 0.25, -0.06 })) do live[BODYPARTS[p.name:upper()]] = p.live end
        get_body_info = function(_, bid)
            local p = live[bid]
            return { pos = { x = p[1], y = p[2], z = p[3] } }
        end
        local frame = BodyParts.measureFrame(1, BodyParts.parseSection({})) --[[@as BodyFrame]]
        T.near(frame.worst, 0, 1e-9, "fits")
        T.nearList(frame.t, { 2, 0.25, -0.06 }, 1e-9, "t")
        -- a cut-off hand that fell through the ground doesn't spoil the fit
        live[BODYPARTS.R_HAND] = { 0, 0, -50 }
        local cut = BodyParts.parseSection({})
        BodyParts.setLink(cut, "r_wrist", "r_triceps", "groin")
        local fit = BodyParts.measureFrame(1, cut) --[[@as BodyFrame]]
        T.near(fit.worst, 0, 1e-9, "the loose hand left out")
        T.ok(BodyParts.measureFrame(1, BodyParts.parseSection({})).worst > 1, "attached, it would count")
    end)
    BODYPARTS, get_body_info = saved.BODYPARTS, saved.get_body_info
    if not ok then error(err, 0) end
end)

T.test("body parts: mirror twins", function()
    T.eq(BodyParts.twin("r_biceps"), "l_biceps", "r to l")
    T.eq(BodyParts.twin("L_FOOT"), "r_foot", "l to r")
    T.eq(BodyParts.twin("breast"), nil, "middle")
    local section = BodyParts.parseSection({})
    T.near(BodyParts.mirrorX(section), 1, 1e-9, "classic middle x")
    T.nearList(BodyParts.mirrorPos({ 0.45, 0.9, 2.3 }, 1), { 1.55, 0.9, 2.3 }, 1e-9, "r_biceps to l_biceps")
    -- a mirrored rot line is the rotation seen in the mirror: S M S
    local S = { { -1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }
    local r = { 10, 20, 30 }
    local want = Mat3.mul(S, Mat3.mul(BodyParts.rotMatrix(r), S))
    local got = BodyParts.rotMatrix(BodyParts.mirrorRot(r))
    for i = 1, 3 do T.nearList(got[i], want[i], 1e-9, "S M S row " .. i) end
end)

T.test("body parts: an edit moves the joints between moved bodies only; Mirror moves the twins", function()
    local section = BodyParts.parseSection({})
    local up = { pos = function(p) return { p[1], p[2], p[3] + 0.3 } end }
    BodyParts.transform(section, 0, { "r_biceps", "r_triceps" }, up)
    T.nearList(vec(section, "body", "r_biceps", "pos"), { 0.45, 0.9, 2.6 }, 1e-9, "biceps up")
    T.nearList(vec(section, "body", "r_triceps", "pos"), { 0.05, 0.9, 2.6 }, 1e-9, "triceps up")
    T.nearList(vec(section, "joint", "r_elbow", "pos"), { 0.25, 0.9, 2.6 }, 1e-9, "the elbow between them")
    T.eq(BodyParts.part(section, "joint", "r_shoulder"), nil, "the shoulder (to r_pecs) not written")
    T.eq(BodyParts.part(section, "joint", "r_wrist"), nil, "nor the wrist")
    T.eq(BodyParts.part(section, "body", "l_biceps"), nil, "no Mirror: the twin left")

    section = BodyParts.parseSection({})
    local inward = { pos = function(p) return { p[1] + 0.1, p[2], p[3] } end,
        rot = function(r) return { r[1], r[2], r[3] + 10 } end }
    BodyParts.transform(section, 0, { "breast", "r_pecs" }, inward, BodyParts.mirrorX(section))
    -- turned parts: where the game places them (their pos lines make up for its pivots)
    T.nearList(BodyParts.placed(section, "r_pecs"), { 0.85, 0.9, 2.15 }, 1e-5, "r_pecs +x (lines at 6 decimals)")
    T.nearList(BodyParts.placed(section, "l_pecs"), { 1.15, 0.9, 2.15 }, 1e-5, "its twin -x")
    T.nearList(BodyParts.placed(section, "breast"), { 1.1, 0.9, 2.2 }, 1e-5, "the middle one as typed")
    T.nearList(vec(section, "body", "r_pecs", "rot"), { 0, 0, 10 }, 1e-9, "rot")
    T.nearList(vec(section, "body", "l_pecs", "rot"), { 0, 0, -10 }, 1e-9, "the twin's mirrored")
    T.nearList(vec(section, "joint", "r_pecs", "pos"), { 0.95, 0.85, 2.2 }, 1e-9, "joint breast-r_pecs: the edit")
    T.nearList(vec(section, "joint", "l_pecs", "pos"), { 1.05, 0.85, 2.2 }, 1e-9, "joint breast-l_pecs: mirrored")
    T.eq(BodyParts.part(section, "joint", "neck"), nil, "neck (to the head) stays")

    section = BodyParts.parseSection({})
    BodyParts.transform(section, 0, { "r_hand", "l_hand" }, inward, 1)
    T.nearList(BodyParts.placed(section, "l_hand"), { 2.45, 0.85, 2.3 }, 1e-5, "both selected: both as typed")
end)

T.test("body parts: shape changes convert the sides; the head refuses", function()
    T.nearList(BodyParts.convertSides("box", "sphere", { 0.2, 0.4, 0.3 }), { 0.2, 0, 0 }, 1e-9, "box to sphere")
    T.nearList(BodyParts.convertSides("box", "cylinder", { 0.2, 0.2, 0.6 }), { 0.1, 0.4, 0 }, 1e-9, "box to pill")
    T.nearList(BodyParts.convertSides("cylinder", "box", { 0.1, 0.4, 0 }), { 0.2, 0.2, 0.6 }, 1e-9, "pill to box")
    T.nearList(BodyParts.convertSides("sphere", "box", { 0.2, 0, 0 }), { 0.4, 0.4, 0.4 }, 1e-9, "sphere to box")
    T.ok(BodyParts.convertSides("box", "cylinder", { 0.4, 0.4, 0.1 })[2] > 0, "a flat box: the pill keeps a length")
    local section = BodyParts.parseSection({})
    T.ok(not BodyParts.setShape(section, "head", "box"), "head refused")
    T.eq(BodyParts.part(section, "body", "head"), nil, "and not written")
    T.ok(BodyParts.setShape(section, "r_thigh", "box"), "thigh changed")
    T.eq(BodyParts.shape(section, "r_thigh"), "box", "written as box")
    T.nearList(vec(section, "body", "r_thigh", "sides"), { 0.24, 0.24, 0.54 }, 1e-9, "classic pill 0.12 0.3 as a box")
    T.ok(not BodyParts.setShape(section, "r_thigh", "box"), "same shape: nothing")
end)

T.test("parts map: seen from behind, the nearest part takes the click", function()
    local saved = { Main = MGE.Main, Widgets = MGE.Widgets, PartList = MGE.PartList, BODYPARTS = BODYPARTS }
    local ok, err = pcall(function()
        MGE.Main, MGE.Widgets = {}, {}
        BODYPARTS = BODYPARTS or { HEAD = 0 }
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        local L = MGE.PartList
        local items = L.mapItems()
        local byName = {}
        for _, it in ipairs(items) do byName[it.name] = it end
        local toScreen = L.fitMap(items, { x = 0, y = 0, w = 100, h = 100 })
        local rx = toScreen(byName.r_hand.u, byName.r_hand.v)
        local lx = toScreen(byName.l_hand.u, byName.l_hand.v)
        T.ok(lx < rx, "left hand on the left, right on the right (from behind)")
        local _, headY = toScreen(byName.head.u, byName.head.v)
        local _, footY = toScreen(byName.l_foot.u, byName.l_foot.v)
        T.ok(headY < footY, "head on top")
        T.ok(L.hitsItem(byName.head, byName.head.u, byName.head.v + 0.15), "inside the head's circle")
        T.ok(not L.hitsItem(byName.head, byName.head.u + 0.2, byName.head.v + 0.2), "outside it")
        T.ok(L.hitsItem(byName.r_thigh, byName.r_thigh.u, byName.r_thigh.v + 0.15 + 0.1), "a pill's cap")
        T.ok(items[1].depth <= items[#items].depth, "far to near")
    end)
    MGE.Main, MGE.Widgets, MGE.PartList, BODYPARTS = saved.Main, saved.Widgets, saved.PartList, saved.BODYPARTS
    if not ok then error(err, 0) end
end)

T.test("parts gizmo: previews mirror the twins, releases write each player's frame", function()
    local G = { "BODYPARTS", "get_body_info", "set_body_pos", "set_body_rotation_m", "get_world_state" }
    local savedG, savedM = {}, {}
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    for _, k in ipairs({ "PartList", "Players", "Highlight", "PartTarget", "reloadPending" }) do savedM[k] = MGE[k] end
    local ok, err = pcall(function()
        BODYPARTS = {}
        local names = {}
        for name in pairs(BodyParts.DEFAULTS.body) do names[#names + 1] = name end
        table.sort(names)
        for i, name in ipairs(names) do BODYPARTS[name:upper()] = i - 1 end
        -- player 1 as the game places the classic body: turned 180 degrees about z, moved
        local R, t = Mat3.rotZ(math.pi), { 2, 0.25, -0.06 }
        local live = {}
        for _, name in ipairs(names) do
            local p = Mat3.apply(R, BodyParts.DEFAULTS.body[name].pos)
            live[BODYPARTS[name:upper()]] = { p[1] + t[1], p[2] + t[2], p[3] + t[3] }
        end
        local placedAt = {}
        get_body_info = function(_, id)
            local p = placedAt[id] or live[id]
            return { pos = { x = p[1], y = p[2], z = p[3] }, sides = { x = 0.1, y = 0.1, z = 0.1 }, shape = 1,
                rot = { r0 = R[1][1], r1 = R[1][2], r2 = R[1][3], r4 = R[2][1], r5 = R[2][2], r6 = R[2][3],
                    r8 = R[3][1], r9 = R[3][2], r10 = R[3][3] } }
        end
        set_body_pos = function(_, id, x, y, z) placedAt[id] = { x, y, z } end
        set_body_rotation_m = function() end
        get_world_state = function() return { match_frame = 0 } end
        MGE.reloadPending = nil
        MGE.Highlight = { toMatrixTB = function(m) return m end }
        MGE.Players = { exists = function() return true end,
            partId = function(_, kind, name) return (kind == "joint" and JOINTS or BODYPARTS)[name:upper()] end }
        local section = BodyParts.parseSection({})
        local commits = 0
        MGE.PartList = {
            mirror = true,
            selected = function() return { { player = 1, name = "r_hand", kind = "body" } } end,
            edit = function(apply)
                apply(section, 1, { "r_hand" }, BodyParts.mirrorX(section), {})
                commits = commits + 1
            end,
        }
        dofile(MGE.scriptPath .. "utils/part_target.lua")
        local target = MGE.PartTarget.get()
        T.ok(target ~= nil, "a target")
        target.begin()
        target.previewMove({ 1, 0, 0 })
        local rh, lh = BODYPARTS.R_HAND, BODYPARTS.L_HAND
        T.nearList(placedAt[rh], { live[rh][1] + 1, live[rh][2], live[rh][3] }, 1e-9, "the part moves by the offset")
        T.nearList(placedAt[lh], { live[lh][1] - 1, live[lh][2], live[lh][3] }, 1e-9, "its twin mirrored")
        target.restoreLive()
        T.nearList(placedAt[rh], live[rh], 1e-9, "restored")

        target.moveBy({ 1, 0, 0 }) -- world +x is the turned player's file -x
        T.eq(commits, 1, "one edit")
        T.nearList(vec(section, "body", "r_hand", "pos"), { -1.35, 0.85, 2.3 }, 1e-9, "file -x")
        T.nearList(vec(section, "body", "l_hand", "pos"), { 3.35, 0.85, 2.3 }, 1e-9, "twin file +x")

        section = BodyParts.parseSection({})
        target.rotateByMatrix(Mat3.rotZ(math.pi / 2)) -- about the hand itself: it only turns
        T.nearList(BodyParts.placed(section, "r_hand"), { -0.35, 0.85, 2.3 }, 1e-9, "turned in place")
        T.nearList(vec(section, "body", "r_hand", "rot"), { 0, 0, -90 }, 1e-9, "rot line: rotZ(-z) = +90 about z")
        T.nearList(vec(section, "body", "l_hand", "rot"), { 0, 0, 90 }, 1e-9, "twin turned the other way")

        section = BodyParts.parseSection({})
        target.scaleBy({ 2, 1, 1 })
        T.nearList(vec(section, "body", "r_hand", "sides"), { 0.44, 0.22, 0.22 }, 1e-9, "box x doubled")
        -- same rule as objects: sphere by the geometric mean, pill radius by x / y's
        local scaleSides, min = MGE.PartTarget.scaleSides, MGE.MIN_SIDE
        T.nearList(scaleSides("cylinder", { 0.1, 0.3, 0 }, { 1, 1, 2 }), { 0.1, 0.6, min }, 1e-9, "pill length along z")
        T.nearList(scaleSides("cylinder", { 0.1, 0.3, 0 }, { 4, 1, 1 }), { 0.2, 0.3, min }, 1e-9, "pill radius")
        T.nearList(scaleSides("sphere", { 0.2, 0, 0 }, { 8, 1, 1 }), { 0.4, 0.4, 0.4 }, 1e-9, "sphere: one axis")
        T.nearList(scaleSides("sphere", { 0.2, 0, 0 }, { 2, 2, 2 }), { 0.4, 0.4, 0.4 }, 1e-9, "sphere: uniform")
        T.nearList(scaleSides("box", { 0.2, 0.2, 0.2 }, { 2, 1, 0.5 }), { 0.4, 0.2, 0.1 }, 1e-9, "box per axis")

        -- Scale row: typed sizes along the part's own axes, any axis of a sphere
        local PT = MGE.PartTarget
        T.nearList(PT.extents("cylinder", { 0.1, 0.3, 0 }), { 0.2, 0.2, 0.5 }, 1e-9, "pill size: caps on z")
        for i = 1, 3 do
            local typed = {}
            typed[i] = 0.6
            T.nearList(PT.sizeSides("sphere", { 0.2, 0, 0 }, typed), { 0.3, 0.3, 0.3 }, 1e-6, "sphere by axis " .. i)
        end
        T.nearList(PT.sizeSides("cylinder", { 0.1, 0.3, 0 }, { nil, nil, 0.8 }), { 0.1, 0.6, min }, 1e-6,
            "pill z: length (caps kept)")
        T.nearList(PT.sizeSides("cylinder", { 0.1, 0.3, 0 }, { nil, 0.4 }), { 0.2, 0.3, min }, 1e-6, "pill y: radius")
        T.nearList(PT.sizeSides("box", { 0.2, 0.2, 0.2 }, { nil, 0.5 }), { 0.2, 0.5, 0.2 }, 1e-6, "box y")
        local out, axis = PT.sizeSides("cylinder", { 0.1, 0.3, 0 }, { nil, nil, 0.1 })
        T.ok(out == nil and axis == 3, "pill shorter than its caps: unreachable")
    end)
    for _, k in ipairs(G) do _G[k] = savedG[k] end -- nil ones too
    for _, k in ipairs({ "PartList", "Players", "Highlight", "PartTarget", "reloadPending" }) do MGE[k] = savedM[k] end
    if not ok then error(err, 0) end
end)

T.test("body parts: single-number lines, classic values, set with the twins", function()
    local section = BodyParts.parseSection({ "   body r_thigh", "      density 0.6956", "      flag 24" })
    T.near(BodyParts.number(section, "r_thigh", "density"), 0.6956, 1e-12, "as written")
    T.eq(BodyParts.number(section, "r_thigh", "flag"), 24, "flag as written")
    T.eq(BodyParts.number(section, "l_thigh", "density"), 0.25, "missing: classic")
    T.eq(BodyParts.number(section, "R_HAND", "flag"), 1, "hands: flag 1")
    T.eq(BodyParts.number(section, "head", "flag"), 0, "others 0")
    T.eq(table.concat(BodyParts.withTwins({ "r_thigh", "breast", "l_thigh" }, true), " "), "r_thigh l_thigh breast",
        "twins once, middle alone")
    BodyParts.setNumber(section, { "r_thigh" }, "friction", 0.5, true)
    T.eq(BodyParts.number(section, "l_thigh", "friction"), 0.5, "twin set too")
    BodyParts.setNumber(section, { "r_thigh" }, "flag", 16.4, false)
    T.eq(BodyParts.getProp(BodyParts.part(section, "body", "r_thigh") --[[@as BodyPart]], "flag"), "16", "flag whole")
    T.eq(BodyParts.number(section, "l_thigh", "flag"), 0, "no Mirror: twin kept")
end)

T.test("body parts: number lines' text as written, for the rows' placeholders", function()
    local section = BodyParts.parseSection({ "   body r_thigh", "      friction 0.300000", "      bounce x",
        "   joint r_knee", "      strength 3.00 1" })
    T.eq(BodyParts.numberText(section, "body", "R_THIGH", "friction"), "0.300000", "trailing zeros kept")
    T.eq(BodyParts.numberText(section, "body", "r_thigh", "bounce"), nil, "not a number")
    T.eq(BodyParts.numberText(section, "body", "l_thigh", "friction"), nil, "not set")
    T.eq(BodyParts.numberText(section, "joint", "r_knee", "strength"), "3.00", "first value")
end)

T.test("body parts: number writes keep the line's decimals, never round", function()
    local keep = MGE.FileHandler.keepDecimals
    T.eq(keep("0.5", "0.300000"), "0.500000", "padded")
    T.eq(keep("2", "0.2500"), "2.0000", "whole gets the dot")
    T.eq(keep("0.12345", "0.25"), "0.12345", "typed precision kept")
    T.eq(keep("0.5", nil), "0.5", "new line as typed")
    T.eq(keep("0.5", "1e-05"), "0.5", "exponent: no guide")
    T.eq(keep("-1", "3.00 1"), "-1.00", "first value's decimals")
    local precise = MGE.FileHandler.formatPrecise
    T.eq(precise(0.25, 4), "0.2500", "usual decimals")
    T.eq(precise(0.5, 2, "0.300000"), "0.500000", "old line's when more")
    T.eq(precise(0.125, 2), "0.125", "typed kept")
    T.eq(precise(20, nil), "20", "whole lines plain")
    local section = BodyParts.parseSection({ "   body r_thigh", "      density 0.25", "   body l_thigh",
        "      density 0.123456", "   joint r_knee", "      strength 3" })
    BodyParts.setNumber(section, { "r_thigh" }, "density", 0.5, true)
    T.eq(BodyParts.numberText(section, "body", "r_thigh", "density"), "0.5000", "body line: usual decimals")
    T.eq(BodyParts.numberText(section, "body", "l_thigh", "density"), "0.500000", "twin keeps its own")
    BodyParts.setNumber(section, { "head" }, "friction", 1, false)
    T.eq(BodyParts.numberText(section, "body", "head", "friction"), "1.000000", "new line: usual decimals")
    BodyParts.setJointNumber(section, { "r_knee" }, "strength", 4, false)
    T.eq(BodyParts.numberText(section, "joint", "r_knee", "strength"), "4.00", "joint line")
    BodyParts.setJointNumber(section, { "r_knee" }, "point_hit", 40, false)
    T.eq(BodyParts.numberText(section, "joint", "r_knee", "point_hit"), "40", "whole keys plain")
    BodyParts.setNumber(section, { "r_thigh" }, "flag", 16, false)
    T.eq(BodyParts.numberText(section, "body", "r_thigh", "flag"), "16", "flag stays whole")
    T.eq(BodyParts.formatValue("body", "density", 0.25), "0.2500", "classic placeholder in usual decimals")
end)

T.test("body parts: joint lines, classic values, moves with Mirror and without moving one twice", function()
    local section = BodyParts.parseSection({ "   joint r_elbow", "      range 2.00 0.10", "      strength 3.00" })
    T.nearList(BodyParts.range(section, "r_elbow"), { 2, 0.1 }, 1e-12, "range as written")
    T.nearList(BodyParts.range(section, "l_elbow"), { 2.3, 0.05 }, 1e-12, "classic range")
    T.eq(BodyParts.jointNumber(section, "r_elbow", "strength"), 3, "strength as written")
    T.eq(BodyParts.jointNumber(section, "l_knee", "velocity"), 40, "classic velocity")
    T.nearList(BodyParts.vector(section, "joint", "r_shoulder", "axis"), { 0, 1, 0 }, 1e-12, "classic axis")
    BodyParts.setJointLine(section, { "r_elbow" }, "axis", "0 0 1", true)
    T.eq(BodyParts.getProp(BodyParts.part(section, "joint", "l_elbow") --[[@as BodyPart]], "axis"), "0 0 1",
        "the twin gets the same line")

    section = BodyParts.parseSection({})
    local out = function(p) return { p[1] - 0.1, p[2], p[3] } end
    BodyParts.transformJoints(section, { "r_elbow", "neck" }, out, BodyParts.mirrorX(section))
    T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.15, 0.9, 2.3 }, 1e-9, "r_elbow -x")
    T.nearList(BodyParts.vector(section, "joint", "l_elbow", "pos"), { 1.85, 0.9, 2.3 }, 1e-9, "its twin +x")
    T.nearList(BodyParts.vector(section, "joint", "neck", "pos"), { 0.9, 0.9, 2.5 }, 1e-9, "middle as typed")

    section = BodyParts.parseSection({})
    local up = function(p) return { p[1], p[2], p[3] + 0.3 } end
    local moved = BodyParts.transform(section, 0, { "r_biceps", "r_triceps" }, { pos = up }, nil, { "r_elbow", "r_wrist" })
    T.ok(moved.r_elbow and moved.r_wrist, "the elbow (between) and the wrist (selected) moved")
    T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.25, 0.9, 2.6 }, 1e-9, "not moved twice")
    T.nearList(BodyParts.vector(section, "joint", "r_wrist", "pos"), { -0.2, 0.9, 2.6 }, 1e-9, "a selected joint")
end)

T.test("parts selection: bodies and joints apart (names overlap)", function()
    local saved = { Main = MGE.Main, Widgets = MGE.Widgets, PartList = MGE.PartList, SelectionHistory = MGE.SelectionHistory }
    local ok, err = pcall(function()
        MGE.Main = { getPlayerCount = function() return 2 end, activeTabs = { players = "parts" } }
        MGE.Widgets = {}
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        local L = MGE.PartList
        MGE.Main.selectedParts = { ["0:chest"] = true, ["0:j:chest"] = true, ["1:j:r_knee"] = true, ["3:head"] = true }
        local list = L.selected()
        T.eq(#list, 3, "player 3 out of range")
        T.eq(list[1].kind .. " " .. list[1].name, "body chest", "body first")
        T.eq(list[2].kind .. " " .. list[2].name, "joint chest", "then the joint of the same name")
        T.eq(list[3].player .. " " .. list[3].kind, "1 joint", "player 1's joint")
        T.eq(#L.selected("joint"), 2, "joints only")
        T.eq(table.concat(L.byPlayer("joint")[0], " "), "chest", "joint names per player")
        T.eq(table.concat(L.byPlayer()[0], " "), "chest", "bodies by default")
        local updated = 0
        MGE.Main.updateWindow = function() updated = updated + 1 end
        MGE.Main.selectedParts, MGE.Main.selectedPlayer = {}, 0
        L.add({ { player = 1, name = "r_knee", kind = "joint" }, { player = 1, name = "head", kind = "body" } })
        T.ok(MGE.Main.selectedParts["1:j:r_knee"] and MGE.Main.selectedParts["1:head"], "box select adds")
        T.eq(MGE.Main.selectedPlayer, 1, "the map shows their player")
        L.add({ { player = 0, name = "groin", kind = "body" }, { player = 1, name = "chest", kind = "body" } })
        T.eq(MGE.Main.selectedPlayer, 1, "kept when one is on the shown player")
        T.eq(updated, 2, "window rebuilt each time")

        -- player 1 deleted: player 2 becomes 1, player 1's parts go; the parts' history is dropped
        local dropped
        MGE.SelectionHistory = { resetLayer = function(layer) dropped = layer end }
        MGE.Main.selectedParts = { ["0:head"] = true, ["1:r_hand"] = true, ["2:j:r_knee"] = true }
        L.renumber({ [0] = 0, [1] = false, [2] = 1 })
        local keys = {}
        for k in pairs(MGE.Main.selectedParts) do keys[#keys + 1] = k end
        table.sort(keys)
        T.eq(table.concat(keys, " "), "0:head 1:j:r_knee", "selections follow their player")
        T.eq(dropped, "parts", "the parts' history forgotten")
        MGE.Main.selectedParts = { ["0:jaw"] = true }
        T.eq(L.selected()[1].kind .. " " .. L.selected()[1].name, "body jaw", "a body starting with j")
    end)
    MGE.Main, MGE.Widgets, MGE.PartList, MGE.SelectionHistory = saved.Main, saved.Widgets, saved.PartList,
        saved.SelectionHistory
    if not ok then error(err, 0) end
end)

T.test("parts gizmo: joints alone move and size, not turn, previewed by the highlight, written mirrored", function()
    local G = { "BODYPARTS", "JOINTS", "get_body_info", "get_joint_pos", "set_body_pos", "set_body_rotation_m",
        "get_world_state" }
    local M = { "PartList", "Players", "Highlight", "PartTarget", "Gizmo", "reloadPending" }
    local savedG, savedM = {}, {}
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    for _, k in ipairs(M) do savedM[k] = MGE[k] end
    local ok, err = pcall(function()
        BODYPARTS, JOINTS = {}, {}
        local bodies, joints = {}, {}
        for name in pairs(BodyParts.DEFAULTS.body) do bodies[#bodies + 1] = name end
        for name in pairs(BodyParts.DEFAULTS.joint) do joints[#joints + 1] = name end
        table.sort(bodies)
        table.sort(joints)
        for i, name in ipairs(bodies) do BODYPARTS[name:upper()] = i - 1 end
        for i, name in ipairs(joints) do JOINTS[name:upper()] = i - 1 end
        local byId = {}
        for _, name in ipairs(joints) do byId[JOINTS[name:upper()]] = BodyParts.DEFAULTS.joint[name].pos end
        get_body_info = function(_, id) -- player 0 unmoved: file = world
            local p = BodyParts.DEFAULTS.body[bodies[id + 1]].pos
            return { pos = { x = p[1], y = p[2], z = p[3] }, sides = { x = 0.1, y = 0.1, z = 0.1 }, shape = 1,
                rot = { r0 = 1, r1 = 0, r2 = 0, r4 = 0, r5 = 1, r6 = 0, r8 = 0, r9 = 0, r10 = 1 } }
        end
        get_joint_pos = function(_, id) local p = byId[id] return p[1], p[2], p[3] end
        set_body_pos, set_body_rotation_m = function() end, function() end
        get_world_state = function() return { match_frame = 0 } end
        MGE.reloadPending = nil
        MGE.Highlight = { toMatrixTB = function(m) return m end }
        MGE.Players = { exists = function() return true end,
            partId = function(_, kind, name) return (kind == "joint" and JOINTS or BODYPARTS)[name:upper()] end }
        MGE.Gizmo = { mode = "rotate" }
        local section = BodyParts.parseSection({})
        MGE.PartList = {
            mirror = true,
            selected = function() return { { player = 0, name = "r_elbow", kind = "joint" } } end,
            edit = function(apply) apply(section, 0, {}, BodyParts.mirrorX(section), { "r_elbow" }) end,
        }
        dofile(MGE.scriptPath .. "utils/part_target.lua")
        T.eq(MGE.PartTarget.get(), nil, "joints alone: no Rotate")
        MGE.Gizmo.mode = "move"
        local target = MGE.PartTarget.get() --[[@as table]]
        T.ok(target ~= nil and target.uniformScaleOnly, "Scale: the white cube only")
        T.eq(target.snapBoxes, nil, "a joint has no surface to snap")
        target.begin()
        target.previewMove({ -0.1, 0, 0 })
        local previews = {}
        for _, e in ipairs(MGE.PartTarget.preview or {}) do previews[e.name] = e.preview end
        T.nearList(previews.r_elbow, { 0.15, 0.9, 2.3 }, 1e-9, "preview where it goes")
        T.nearList(previews.l_elbow, { 1.85, 0.9, 2.3 }, 1e-9, "twin mirrored")
        target.moveBy({ -0.1, 0, 0 })
        T.eq(MGE.PartTarget.preview, nil, "preview cleared")
        T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.15, 0.9, 2.3 }, 1e-9, "written")
        T.nearList(BodyParts.vector(section, "joint", "l_elbow", "pos"), { 1.85, 0.9, 2.3 }, 1e-9, "twin written")
        T.eq(BodyParts.part(section, "body", "r_biceps"), nil, "no body touched")
    end)
    for _, k in ipairs(G) do _G[k] = savedG[k] end
    for _, k in ipairs(M) do MGE[k] = savedM[k] end
    if not ok then error(err, 0) end
end)

T.test("body parts: turned parts placed about their pivot joint (probe 2b), pos lines written to land there", function()
    -- shifts measured in game (body_rot_x / _y, 30 degrees, classic layout)
    local function shiftOf(name, rot)
        local section = BodyParts.parseSection({ "   body " .. name, "      rot " .. rot })
        local c, p = BodyParts.vector(section, "body", name, "pos"), BodyParts.placed(section, name)
        return { p[1] - c[1], p[2] - c[2], p[3] - c[3] }
    end
    T.nearList(shiftOf("r_thigh", "30 0 0"), { 0, -0.150, 0.040 }, 1e-3, "r_thigh about r_hip")
    T.nearList(shiftOf("r_thigh", "0 30 0"), { 0.149, 0, 0.045 }, 1e-3, "and about y")
    T.nearList(shiftOf("l_leg", "0 30 0"), { -0.125, 0, -0.033 }, 1e-3, "l_leg about l_ankle")
    T.nearList(shiftOf("head", "30 0 0"), { 0, 0.082, 0.005 }, 1e-3, "head about neck")
    T.nearList(shiftOf("r_biceps", "0 0 30"), { 0.027, 0.100, 0 }, 1e-3, "biceps about shoulder")
    T.nearList(shiftOf("groin", "30 0 0"), { 0, 0, 0 }, 1e-12, "groin about itself")
    T.nearList(shiftOf("r_foot", "0 30 0"), { 0, 0, 0 }, 1e-12, "feet about themselves")

    local section = BodyParts.parseSection({ "   body r_thigh", "      rot 20 -10 35" })
    BodyParts.setPlaced(section, "r_thigh", { 0.7, 1.2, 1.0 })
    T.nearList(BodyParts.placed(section, "r_thigh"), { 0.7, 1.2, 1.0 }, 1e-5, "setPlaced lands where asked")
end)

T.test("body parts: a whole leg turned stays together; a pivot joint moved alone leaves its body in place", function()
    local section = BodyParts.parseSection({})
    local legs = { "r_thigh", "r_leg", "r_foot" }
    local before = {}
    for _, n in ipairs(legs) do before[n] = BodyParts.placed(section, n) end
    local hip0 = BodyParts.vector(section, "joint", "r_hip", "pos")
    local knee0 = BodyParts.jointPlaced(section, "r_knee")
    local W = Mat3.rotX(math.rad(30))
    local about = { 0.8, 1, 0.8 }
    local function turn(p)
        local q = Mat3.apply(W, { p[1] - about[1], p[2] - about[2], p[3] - about[3] })
        return { about[1] + q[1], about[2] + q[2], about[3] + q[3] }
    end
    BodyParts.transform(section, 0, legs, {
        pos = turn,
        rot = function(r) return BodyParts.rotLine(Mat3.mul(W, BodyParts.rotMatrix(r))) end,
    }, nil, { "r_hip" })
    for _, n in ipairs(legs) do
        T.nearList(BodyParts.placed(section, n), turn(before[n]), 1e-5, n .. " where the turn takes it")
        T.nearList(BodyParts.vector(section, "body", n, "rot"), { -30, 0, 0 }, 1e-5, n .. " turned")
    end
    T.nearList(BodyParts.vector(section, "joint", "r_hip", "pos"), turn(hip0), 1e-5, "the selected hip turned too")
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), turn(knee0), 1e-5, "the knee (between) lands with them")

    local thigh = BodyParts.placed(section, "r_thigh")
    BodyParts.transformJoints(section, { "r_hip" }, function(p) return { p[1] + 0.1, p[2], p[3] } end)
    T.nearList(BodyParts.placed(section, "r_thigh"), thigh, 1e-5, "the turned thigh keeps its place")
end)

T.test("body parts: knees move with a turned thigh (measured), kept in place when it turns", function()
    -- body_rot_knee: r_thigh rot 30 0 0 alone moved r_knee by (0, -0.19, -0.029); l_leg turned alone left l_knee
    local section = BodyParts.parseSection({ "   body r_thigh", "      rot 30 0 0", "   body l_leg", "      rot 30 0 0" })
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), { 0.8, 0.81, 0.771 }, 1e-3, "r_knee carried by its thigh")
    T.nearList(BodyParts.jointPlaced(section, "l_knee"), { 1.2, 1, 0.8 }, 1e-12, "a turned leg doesn't move it")
    T.nearList(BodyParts.jointPlaced(section, "r_hip"), { 0.79, 1, 1.4 }, 1e-12, "other joints at their line")
    BodyParts.setJointPlaced(section, "r_knee", { 0.8, 1, 0.8 })
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), { 0.8, 1, 0.8 }, 1e-5, "setJointPlaced lands where asked")

    -- the Rot row on a thigh alone: it turns in place, its knee stays
    section = BodyParts.parseSection({})
    local knee0, thigh0 = BodyParts.jointPlaced(section, "r_knee"), BodyParts.placed(section, "r_thigh")
    BodyParts.transform(section, 0, { "r_thigh" }, { rot = function() return { 40, 0, 0 } end })
    T.nearList(BodyParts.placed(section, "r_thigh"), thigh0, 1e-5, "thigh in place")
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), knee0, 1e-5, "knee in place")
    T.ok(BodyParts.vector(section, "joint", "r_knee", "pos")[2] ~= knee0[2], "its line makes up for the thigh")
end)

T.test("parts selection: the camera looks at the selected parts and joints (follow on), zoom kept", function()
    local G = { "BODYPARTS", "JOINTS", "get_body_info", "get_joint_pos" }
    local savedG = {}
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    local saved = { Main = MGE.Main, Widgets = MGE.Widgets, PartList = MGE.PartList, Camera = MGE.Camera,
        Players = MGE.Players }
    local ok, err = pcall(function()
        BODYPARTS, JOINTS = { HEAD = 0 }, { R_KNEE = 16 }
        get_body_info = function() return { pos = { x = 1, y = 0, z = 3 } } end
        get_joint_pos = function() return 1, 0, 1 end
        local calls = {}
        MGE.Camera = { followMoves = true, focusOn = function(c, r, fit) calls[#calls + 1] = { c = c, r = r, fit = fit } end }
        MGE.Players = { exists = function() return true end,
            partId = function(_, kind, name) return (kind == "joint" and JOINTS or BODYPARTS)[name:upper()] end }
        MGE.Main = { getPlayerCount = function() return 2 end, activeTabs = { players = "parts" },
            selectedParts = { ["0:head"] = true, ["0:j:r_knee"] = true } }
        MGE.Widgets = {}
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        MGE.PartList.follow()
        T.eq(#calls, 1, "one look")
        T.nearList(calls[1].c, { 1, 0, 2 }, 1e-9, "at the middle of the head and the knee")
        T.near(calls[1].r, 1.3, 1e-9, "radius: the farthest plus a part's size")
        T.ok(not calls[1].fit, "keeps the zoom")
        MGE.Camera.followMoves = false
        MGE.PartList.follow()
        T.eq(#calls, 1, "camera follow off: no look")
    end)
    for _, k in ipairs(G) do _G[k] = savedG[k] end
    for _, k in ipairs({ "Main", "Widgets", "PartList", "Camera", "Players" }) do MGE[k] = saved[k] end -- nil ones too
    if not ok then error(err, 0) end
end)

T.test("parts selection: extra limbs are edited, but Reset leaves them alone", function()
    local keys = { "Main", "Widgets", "PartList", "ModData", "History", "apply", "say", "Players" }
    local saved, savedG = {}, { BODYPARTS = BODYPARTS, JOINTS = JOINTS }
    for _, k in ipairs(keys) do saved[k] = MGE[k] end
    local ok, err = pcall(function()
        BODYPARTS, JOINTS = { HEAD = 0 }, { NECK = 0 }
        MGE.Players = { exists = function() return true end,
            partId = function(_, kind, name) return kind == "body" and ({ head = 0, tail = 21 })[name] or nil end }
        local said, applied = {}, {}
        MGE.say = function(text) said[#said + 1] = text end
        MGE.ModData = { parsed = FileHandler.parseLines({ "player 0", "   body head", "   env_obj 0", "   body tail",
            "      sides 0.1 0.1 0.1" }) }
        MGE.History = { commit = function() end }
        MGE.apply = function() end
        MGE.Main = { getPlayerCount = function() return 1 end, activeTabs = { players = "parts" },
            selectedParts = { ["0:head"] = true, ["0:tail"] = true } }
        MGE.Widgets = {}
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        MGE.PartList.mirror = false
        T.eq(#MGE.PartList.selected(), 2, "both selected")
        local function record(_, player, bodies) applied[#applied + 1] = { player = player, bodies = bodies } end
        MGE.PartList.edit(record)
        T.eq(table.concat(applied[1].bodies, ","), "head,tail", "an edit: both")
        T.eq(#said, 0, "nothing to say")
        applied = {}
        MGE.PartList.edit(record, "no default")
        T.eq(table.concat(applied[1].bodies, ","), "head", "Reset's way: only the classic part")
        T.ok(said[1] and said[1]:find("no default", 1, true), "said why")
        MGE.Main.selectedParts = { ["0:tail"] = true }
        applied = {}
        MGE.PartList.resetSelected()
        T.eq(#applied, 0, "Reset with only an extra limb: nothing edited")
        T.eq(#MGE.ModData.parsed.trailer + #MGE.ModData.parsed.ignores, 5, "the tail's lines all kept")
    end)
    BODYPARTS, JOINTS = savedG.BODYPARTS, savedG.JOINTS
    for _, k in ipairs(keys) do MGE[k] = saved[k] end
    if not ok then error(err, 0) end
end)

T.test("body parts: lines at 6 decimals don't drift: a leg turned a full circle in 24 steps comes back", function()
    local section = BodyParts.parseSection({})
    local legs = { "r_thigh", "r_leg", "r_foot" }
    local start = {}
    for _, n in ipairs(legs) do start[n] = BodyParts.placed(section, n) end
    local knee0 = BodyParts.jointPlaced(section, "r_knee")
    local W = Mat3.mul(Mat3.rotX(math.rad(15)), Mat3.rotY(math.rad(5))) -- not about one axis: rot lines change in 3D
    local about = { 0.9, 1.1, 1.2 }
    local turned = { pos = function(p)
        local q = Mat3.apply(W, { p[1] - about[1], p[2] - about[2], p[3] - about[3] })
        return { about[1] + q[1], about[2] + q[2], about[3] + q[3] }
    end, rot = function(r) return BodyParts.rotLine(Mat3.mul(W, BodyParts.rotMatrix(r))) end }
    -- W turned 24 times is not the identity (two axes): undo with its inverse 24 times instead
    for _ = 1, 24 do BodyParts.transform(section, 0, legs, turned, nil, { "r_hip" }) end
    local Wt = Mat3.transpose(W)
    local back = { pos = function(p)
        local q = Mat3.apply(Wt, { p[1] - about[1], p[2] - about[2], p[3] - about[3] })
        return { about[1] + q[1], about[2] + q[2], about[3] + q[3] }
    end, rot = function(r) return BodyParts.rotLine(Mat3.mul(Wt, BodyParts.rotMatrix(r))) end }
    for _ = 1, 24 do BodyParts.transform(section, 0, legs, back, nil, { "r_hip" }) end
    for _, n in ipairs(legs) do
        T.nearList(BodyParts.placed(section, n), start[n], 1e-4, n .. " back where it started")
        T.nearList(BodyParts.vector(section, "body", n, "rot"), { 0, 0, 0 }, 1e-3, n .. " unturned")
    end
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), knee0, 1e-4, "the knee too")
end)

T.test("body parts: Reset puts parts and joints back to the classic body, the rest stays where it stands", function()
    local section = BodyParts.parseSection({
        "   body r_thigh", "      pos 0.7 1 1.2", "      rot 30 0 0", "      density 0.6",
        "   body l_thigh", "      pos 1.3 1 1.2",
        "   body r_leg", "      rot 0 0 20",
        "   joint r_ankle", "      pos 0.85 1.05 0.3",
        "   joint r_hip", "      pos 0.8 1 1.45", "      strength 9" })
    local leg0 = BodyParts.placed(section, "r_leg")
    local knee0 = BodyParts.jointPlaced(section, "r_knee")
    -- the thigh (and its twin with Mirror) and the ankle reset
    local removed = BodyParts.reset(section, { "r_thigh" }, { "r_ankle" }, true)
    T.eq(removed, 3, "r_thigh, l_thigh and r_ankle blocks gone")
    T.eq(BodyParts.part(section, "body", "l_thigh"), nil, "the twin too")
    T.nearList(BodyParts.placed(section, "r_thigh"), { 0.8, 1, 1.1 }, 1e-9, "the thigh: classic place")
    T.eq(BodyParts.number(section, "r_thigh", "density"), 0.25, "and classic lines")
    T.nearList(BodyParts.placed(section, "r_leg"), leg0, 1e-5, "the turned leg, whose ankle went back, stays")
    T.nearList(BodyParts.jointPlaced(section, "r_knee"), knee0, 1e-5, "the knee its thigh carried stays")
    T.eq(BodyParts.jointNumber(section, "r_hip", "strength"), 9, "the hip wasn't selected: kept")

    section = BodyParts.parseSection({ "   body r_thigh", "      pos 0.7 1 1.2", "   body l_thigh", "      pos 1.3 1 1.2" })
    BodyParts.reset(section, { "r_thigh" }, {}, false)
    T.nearList(BodyParts.vector(section, "body", "l_thigh", "pos"), { 1.3, 1, 1.2 }, 1e-9, "no Mirror: the twin kept")
end)

T.test("parts: Mirror is kept in config.cfg, read when the list loads", function()
    local saved = { Main = MGE.Main, Widgets = MGE.Widgets, PartList = MGE.PartList, Config = MGE.Config }
    local ok, err = pcall(function()
        local Config = saved.Config
        T.eq(Config.parse("partsMirror 0\n").partsMirror, false, "a config line")
        MGE.Main, MGE.Widgets = { getPlayerCount = function() return 2 end, activeTabs = {} }, {}
        MGE.Config = { values = { partsMirror = false } }
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        T.eq(MGE.PartList.mirror, false, "off, as saved")
        MGE.Config = { values = {} }
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        T.eq(MGE.PartList.mirror, true, "nothing saved: on")
    end)
    for _, k in ipairs({ "Main", "Widgets", "PartList", "Config" }) do MGE[k] = saved[k] end
    if not ok then error(err, 0) end
end)

T.test("body parts: limb markers are parts of their own, new parts go before them", function()
    local lines = { "   body head", "      sides 0.2 0 0", "   env_obj 0", "   body tail", "      sides 0.1 0.1 0.1",
        "   joint tail_base", "      connect groin tail", "   env_obj 0", "   friction 10000", "   hardness 0" }
    local section = BodyParts.parseSection(lines)
    T.eq(table.concat(BodyParts.sectionLines(section), "\n"), table.concat(lines, "\n"), "round trip")
    local joint = BodyParts.part(section, "joint", "tail_base") --[[@as BodyPart]]
    T.eq(BodyParts.getProp(joint, "friction"), nil, "the ground's friction isn't the last limb's")
    T.eq(#joint.props, 1, "only its own line")
    local groin = BodyParts.part(section, "body", "groin", true) --[[@as BodyPart]]
    BodyParts.setProp(groin, "sides", "0.3 0.3 0.3")
    local out = BodyParts.sectionLines(section)
    T.eq(out[3], "   body groin", "a new part before the first marker")
    T.eq(out[5], "   env_obj 0", "the marker after it")
    T.eq(out[#out], "   hardness 0", "the ground's values still last")
end)

-- extra limbs (5.78+), as the limb_rot probe measured (mge_tests/limb_rot.tbm, 2026-11-27): an extra body turns
-- about the joint it hangs from (its connect child), "xyz -" like classic ones; joints stay at their pos line
local LIMB_LINES = {
    "   body tail1", "      pos 1 1.2 1.48", "      rot 30 0 0",
    "   body tail2", "      pos 1 1.36 1.44", "      rot 0 30 0",
    "   body claw", "      pos -0.55 0.85 2.3", "      rot 0 0 30",
    "   body r_spike", "      pos 0.6 0.9 2.5",
    "   joint tail_base", "      connect groin tail1", "      pos 1 1.11 1.5",
    "   joint tail_mid", "      connect tail1 tail2", "      pos 1 1.28 1.46",
    "   joint claw_j", "      connect r_hand claw", "      pos -0.47 0.85 2.3",
    "   joint r_spike_j", "      connect r_biceps r_spike", "      pos 0.6 0.9 2.4",
}

T.test("extra limbs: each turns about the joint it hangs from, where the probe found it", function()
    local section = BodyParts.parseSection(LIMB_LINES)
    T.eq(BodyParts.pivot(section, "tail1"), "tail_base", "tail1 hangs from tail_base")
    T.eq(BodyParts.pivot(section, "tail2"), "tail_mid", "tail2 from tail_mid, not knob_j below it")
    T.eq(BodyParts.pivot(section, "r_leg"), "r_ankle", "classic bodies as measured before")
    -- live minus the player's offset (0, -0.45, -0.06), from body_probe.log
    T.nearList(BodyParts.placed(section, "tail1"), { 1, 1.178, 1.438 }, 1e-3, "tail1")
    T.nearList(BodyParts.placed(section, "tail2"), { 1.010, 1.36, 1.443 }, 1e-3, "tail2")
    T.nearList(BodyParts.placed(section, "claw"), { -0.539, 0.89, 2.30 }, 1e-3, "claw")
    BodyParts.setPlaced(section, "tail1", { 1.1, 1.3, 1.4 })
    T.nearList(BodyParts.placed(section, "tail1"), { 1.1, 1.3, 1.4 }, 1e-6, "setPlaced lands there")
end)

T.test("extra limbs: moving both bodies of an extra joint moves it; Mirror adds no missing twin", function()
    local section = BodyParts.parseSection(LIMB_LINES)
    local shift = { pos = function(p) return { p[1] + 0.1, p[2], p[3] } end }
    local moved = BodyParts.transform(section, nil, { "tail1", "tail2" }, shift)
    T.ok(moved.tail_mid, "tail_mid: both its bodies moved")
    T.ok(not moved.tail_base, "tail_base stays: the groin didn't move")
    T.nearList(BodyParts.vector(section, "joint", "tail_mid", "pos"), { 1.1, 1.28, 1.46 }, 1e-9, "tail_mid moved")
    T.nearList(BodyParts.placed(section, "tail1"), { 1.1, 1.178, 1.438 }, 1e-3, "tail1 turned as before, moved")
    T.eq(BodyParts.twin("r_spike", section, "body"), nil, "no l_spike in the mod")
    T.eq(BodyParts.twin("r_hand", section, "body"), "l_hand", "classic twins as before")
    BodyParts.transform(section, nil, { "r_spike" }, shift, 1)
    T.eq(BodyParts.part(section, "body", "l_spike"), nil, "Mirror made no l_spike block")
    BodyParts.setNumber(section, { "r_spike" }, "density", 2, true)
    T.eq(BodyParts.part(section, "body", "l_spike"), nil, "nor a number row")
end)

T.test("extra limbs: Reset of a re-wired classic joint keeps its connect line", function()
    local section = BodyParts.parseSection({ "   joint chest", "      pos 1 0.9 2.1", "   joint chest",
        "      connect breast spine_link", "   body spine_link", "      pos 1 0.96 1.9" })
    BodyParts.reset(section, {}, { "chest" })
    T.eq(table.concat(BodyParts.sectionLines(section), "|"),
        "   joint chest|      connect breast spine_link|   body spine_link|      pos 1 0.96 1.9",
        "classic values back, spine_link still hangs from it")
end)

T.test("parts edit: a head edit on a turned fighter goes through Players.editKeepingPlace, the groin its target", function()
    local keys = { "Main", "Widgets", "PartList", "ModData", "History", "apply", "say", "Players", "PartTarget" }
    local G = { "BODYPARTS", "JOINTS", "get_body_info" }
    local saved, savedG = {}, {}
    for _, k in ipairs(keys) do saved[k] = MGE[k] end
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    local ok, err = pcall(function()
        BODYPARTS, JOINTS = {}, {}
        local names = {}
        for name in pairs(BodyParts.DEFAULTS.body) do names[#names + 1] = name end
        table.sort(names)
        for i, name in ipairs(names) do BODYPARTS[name:upper()] = i - 1 end
        local R, t = Mat3.rotZ(math.pi), { 2, 0.25, -0.06 } -- classic P1: live = R x + t at the loaded pose
        get_body_info = function(_, id)
            local p = BodyParts.DEFAULTS.body[names[id + 1]].pos
            local q = Mat3.apply(R, p)
            return { pos = { x = q[1] + t[1], y = q[2] + t[2], z = q[3] + t[3] } }
        end
        local calls, commits, applies = {}, 0, 0
        MGE.Players = { exists = function() return true end,
            editKeepingPlace = function(write, targets) calls[#calls + 1] = { write = write, targets = targets } end }
        MGE.PartTarget = { MAX_MISS = 0.02 }
        MGE.History = { commit = function() commits = commits + 1 end }
        MGE.apply = function() applies = applies + 1 end
        MGE.say = function() end
        MGE.ModData = { parsed = FileHandler.parseLines({ "gamerule", "   numplayers 2" }) }
        MGE.Main = { getPlayerCount = function() return 2 end, activeTabs = { players = "parts" },
            selectedParts = { ["1:head"] = true } }
        MGE.Widgets = {}
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        MGE.PartList.mirror = false
        local function moveX(section, player, bodies)
            BodyParts.transform(section, player, bodies, { pos = function(p) return { p[1] + 0.3, p[2], p[3] } end })
        end
        MGE.PartList.edit(moveX)
        T.eq(#calls, 1, "handed over")
        T.eq(commits + applies, 0, "not committed yet: one undo step with the correction")
        local g = BodyParts.DEFAULTS.body.groin.pos
        T.nearList(calls[1].targets[1], { -g[1] + t[1], -g[2] + t[2], g[3] + t[3] }, 1e-9, "the groin where it is now")
        T.eq(FileHandler.getPlayerLines(MGE.ModData.parsed, 1), nil, "nothing written before write runs")
        calls[1].write()
        T.ok(FileHandler.getPlayerLines(MGE.ModData.parsed, 1) ~= nil, "write puts the edit in")
        -- not turned (P0): committed right away
        R = Mat3.IDENTITY
        MGE.Main.selectedParts = { ["0:head"] = true }
        MGE.PartList.edit(moveX)
        T.eq(#calls, 1, "no hand-over")
        T.eq(commits, 1, "committed")
    end)
    for _, k in ipairs(keys) do MGE[k] = saved[k] end
    for _, k in ipairs(G) do _G[k] = savedG[k] end
    if not ok then error(err, 0) end
end)


T.test("body parts: classic scoring defaults as the game writes them; extras have none", function()
    local section = BodyParts.parseSection({ "   body head", "      point_hit 7", "   joint neck", "      point_dm 3" })
    T.eq(BodyParts.number(section, "head", "point_hit"), 7, "a line wins")
    T.eq(BodyParts.number(section, "groin", "point_hit"), 90, "groin")
    T.eq(BodyParts.number(section, "r_thigh", "point_hit"), 20, "most others 20")
    T.eq(BodyParts.number(section, "claw", "point_hit"), nil, "an extra body without the line")
    T.eq(BodyParts.jointNumber(section, "neck", "point_dm"), 3, "a joint line wins")
    T.eq(BodyParts.jointNumber(section, "r_wrist", "point_dm"), 2000, "wrists 2000")
    T.eq(BodyParts.jointNumber(section, "l_knee", "point_hit"), 0, "knees 0")
    T.eq(BodyParts.jointNumber(section, "abs", "dm_threshold"), -1, "dm_threshold -1")
    T.eq(BodyParts.jointNumber(section, "abs", "trig_score_once"), 0, "no trigger score")
    T.eq(BodyParts.jointNumber(section, "abs", "radius"), 0.14, "the classic layout's numbers still")
end)

T.test("body parts: an extra limb's defaults (density 0.25, strength 2 measured; friction 0.3 / bounce 0.1 as classic)", function()
    local section = BodyParts.parseSection({ "   body claw", "      friction 0.7", "   joint claw_j",
        "      connect r_hand claw" })
    T.eq(BodyParts.number(section, "claw", "density"), 0.25, "extra body density")
    T.eq(BodyParts.number(section, "claw", "friction"), 0.7, "a line wins")
    T.eq(BodyParts.number(section, "claw", "bounce"), 0.1, "extra body bounce as classic")
    T.eq(BodyParts.number(section, "head", "bounce"), 0.1, "a classic body's is known")
    T.eq(BodyParts.jointNumber(section, "claw_j", "strength"), 2, "extra joint strength")
    T.eq(BodyParts.jointNumber(section, "claw_j", "friction"), 0.3, "extra joint friction as classic")
    T.eq(BodyParts.jointNumber(section, "claw_j", "velocity"), nil, "not measured: none")
end)

T.test("body parts: shared placeholders show mixed where the selection differs", function()
    local Rows = MGE.EditorRows or dofile(MGE.scriptPath .. "ui/editor_rows.lua")
    local function fmt(v) return string.format("%.2f", v) end
    local items = { { 1, 2, 3 }, { 1, 5, 3.0001 } }
    local out = Rows.sharedHints(items, 3, function(v) return v end, fmt)
    T.eq(table.concat(out, " "), "1.00 mixed 3.00", "per field; float noise below the shown digits counts as equal")
    T.eq(table.concat(Rows.sharedHints({ 1, false }, 1, function(v) return v or nil end, fmt), " "), "mixed",
        "one set, one not")
    T.eq(table.concat(Rows.sharedHints({}, 2, function(v) return v end, fmt, { "0", "0" }), " "), "0 0", "fallback")

    -- the shared placeholders every number row uses: shown short, the exact value kept for wheel steps
    local h = Rows.numberHint(0.059999999)
    T.eq(h.text, "0.06", "float noise rounded away")
    T.eq(h.value, 0.059999999, "exact value kept")
    T.eq(Rows.numberHint(-0.00001).text, "0", "no -0")
    T.eq(Rows.numberHint(10000).text, "10000", "big values plain, no exponent")
    T.eq(Rows.numberHint(0.0274).text, "0.0274", "small values readable")
    T.eq(Rows.degreeHint(-0.4).text, "0", "degrees: no -0")
    T.eq(Rows.degreeHint(44.6).text, "45", "whole degrees")
    local mixed = Rows.sharedHints({ 0.1, 0.1000000001 }, 1, function(v) return v end, Rows.numberHint)
    T.eq(mixed[1].text, "0.1", "joint-style noise isn't mixed")

    -- object / atmo physics lines: the game's decimals at least, the old line's if more, typed never rounded
    local mass, friction = { decimals = 4 }, { decimals = 2 }
    T.eq(Rows.formatProperty(mass, 0.1), "0.1000", "game's decimals")
    T.eq(Rows.formatProperty(friction, 0.125), "0.125", "typed kept")
    T.eq(Rows.formatProperty(friction, 0.5, "10000.000000"), "0.500000", "old line's decimals")
    T.eq(Rows.formatProperty(friction, 10000, "10000"), "10000.00", "game's when the line had fewer")
end)

T.test("body parts: thrust lines, mirrored to the twin with x reversed; off drops them", function()
    local section = BodyParts.parseSection({ "   body l_hand", "      density 0.5" })
    BodyParts.setThrust(section, { "r_hand" }, function(_, line)
        T.eq(line, nil, "none yet")
        return "1 2 3 4 0"
    end, true)
    local function thrust(name)
        local part = BodyParts.part(section, "body", name)
        return part and BodyParts.getProp(part, "thrust")
    end
    T.eq(thrust("r_hand"), "1 2 3 4 0", "the selected hand")
    T.eq(thrust("l_hand"), "1 -2 3 4 0", "its twin, x reversed")
    BodyParts.setThrust(section, { "r_hand", "l_hand" }, function(name) return name == "r_hand" and "5 0 0 1 1" or nil end,
        true)
    T.eq(thrust("r_hand"), "5 0 0 1 1", "both selected: each its own")
    T.eq(thrust("l_hand"), nil, "off")
    T.ok(BodyParts.part(section, "body", "l_hand") ~= nil, "its other lines keep the block")
    BodyParts.setThrust(section, { "r_hand" }, function() return nil end)
    T.eq(BodyParts.part(section, "body", "r_hand"), nil, "an emptied classic block goes")
    T.eq(BodyParts.mirrorThrust("10 0.00 1 2"), "10 0 1 2", "no negative zero, space kept")
end)

T.test("body parts: flag bits keep the others; hands keep their grip bit and default grip size", function()
    local section = BodyParts.parseSection({})
    BodyParts.setFlag(section, { "r_hand" }, 32, true, true)
    T.eq(BodyParts.number(section, "r_hand", "flag"), 33, "No DQ on top of the grip bit")
    T.eq(BodyParts.number(section, "l_hand", "flag"), 33, "the twin too")
    BodyParts.setFlag(section, { "r_hand" }, 4, true)
    BodyParts.setFlag(section, { "r_hand" }, 32, false)
    T.eq(BodyParts.number(section, "r_hand", "flag"), 5, "weapon, grip")
    BodyParts.setFlag(section, { "head" }, 16, false)
    T.eq(BodyParts.part(section, "body", "head"), nil, "nothing to clear: no block")
    T.ok(BodyParts.hasFlag(38, 4) and BodyParts.hasFlag(38, 2) and not BodyParts.hasFlag(38, 8), "38: shield, weapon, no DQ")
    T.nearList(BodyParts.vector(section, "body", "l_hand", "alt_sides"), { 0.3, 0.1, 0.15 }, 1e-9, "classic grip size")
end)

T.test("body parts: a scale edit takes the hands' grip size along, a Sides edit leaves it", function()
    local section = BodyParts.parseSection({})
    local function double(v) return { v[1] * 2, v[2] * 2, v[3] * 2 } end
    BodyParts.transform(section, nil, { "r_hand", "head" }, { sides = double, grip = double }, 1)
    T.nearList(BodyParts.vector(section, "body", "r_hand", "alt_sides"), { 0.6, 0.2, 0.3 }, 1e-6, "the hand's grip size")
    T.nearList(BodyParts.vector(section, "body", "l_hand", "alt_sides"), { 0.6, 0.2, 0.3 }, 1e-6, "Mirror: the twin's")
    T.eq(BodyParts.getProp(BodyParts.part(section, "body", "head") --[[@as BodyPart]], "alt_sides"), nil, "hands only")
    BodyParts.transform(section, nil, { "r_hand" }, { sides = double })
    T.nearList(BodyParts.vector(section, "body", "r_hand", "alt_sides"), { 0.6, 0.2, 0.3 }, 1e-6, "sides alone")
end)

---Runs fn with fighters in their layout: player 1 turned a half turn about z. Gives the target for a selection, the
---section its edits go to, and where the game puts a part (world)
local function withFighters(sections, fn)
    local G = { "BODYPARTS", "JOINTS", "get_body_info", "get_joint_pos", "get_joint_radius", "set_body_pos",
        "set_body_rotation_m", "get_world_state", "get_obj_pos" }
    local M = { "PartList", "Players", "Highlight", "PartTarget", "Gizmo", "Main", "Transforms", "reloadPending", "ModData" }
    local savedG, savedM = {}, {}
    for _, k in ipairs(G) do savedG[k] = _G[k] end
    for _, k in ipairs(M) do savedM[k] = MGE[k] end
    local ok, err = pcall(function()
        local names, ids = { body = {}, joint = {} }, { body = {}, joint = {} }
        for kind, list in pairs(names) do
            for name in pairs(BodyParts.DEFAULTS[kind]) do list[#list + 1] = name end
            table.sort(list)
            for i, name in ipairs(list) do ids[kind][name] = i - 1 end
        end
        BODYPARTS, JOINTS = {}, {}
        for name, id in pairs(ids.body) do BODYPARTS[name:upper()] = id end
        for name, id in pairs(ids.joint) do JOINTS[name:upper()] = id end
        local frames = { [0] = { R = Mat3.IDENTITY, t = { 0, -0.45, -0.06 } }, { R = Mat3.rotZ(math.pi), t = { 2, 0.25, -0.06 } } }
        local start = { [0] = BodyParts.parseSection(BodyParts.sectionLines(sections[0])),
            BodyParts.parseSection(BodyParts.sectionLines(sections[1])) }
        local moved = {}
        get_body_info = function(player, id)
            local name, s = names.body[id + 1], start[player]
            local p = moved[player .. name] or BodyParts.toWorld(frames[player], BodyParts.placed(s, name))
            local r = Mat3.mul(frames[player].R, BodyParts.rotMatrix(BodyParts.vector(s, "body", name, "rot") or { 0, 0, 0 }))
            local d = BodyParts.vector(s, "body", name, "sides")
            return { pos = { x = p[1], y = p[2], z = p[3] }, sides = { x = d[1], y = d[2], z = d[3] or 0 },
                shape = MGE.SHAPE[({ box = "BOX", sphere = "SPHERE", cylinder = "CAPSULE" })[BodyParts.shape(s, name)]],
                rot = Mat3.toTB and Mat3.toTB(r) or ATMOPLAY.Mat3.toTB(r) }
        end
        get_joint_pos = function(player, id)
            local p = BodyParts.toWorld(frames[player], BodyParts.jointPlaced(start[player], names.joint[id + 1]))
            return p[1], p[2], p[3]
        end
        get_joint_radius = function(player, id) return BodyParts.jointNumber(start[player], names.joint[id + 1], "radius") end
        set_body_pos = function(player, id, x, y, z) moved[player .. names.body[id + 1]] = { x, y, z } end
        set_body_rotation_m = function() end
        get_world_state = function() return { match_frame = 0 } end
        get_obj_pos = function() return nil end
        MGE.reloadPending = nil
        MGE.Highlight = { toMatrixTB = function(m) return m end }
        MGE.Players = { exists = function(p) return p < 2 end,
            partId = function(_, kind, name) return ids[kind][name] end,
            parts = function(_, kind)
                local out = {}
                for i, name in ipairs(names[kind]) do out[i] = { id = i - 1, name = name } end
                return out
            end }
        MGE.Main = { getPlayerCount = function() return 2 end }
        MGE.Gizmo = { mode = "scale" }
        MGE.ModData = setmetatable({ parsed = { env_obj = {}, env_obj_joint = {}, atmo = {}, ignores = {}, trailer = {} } },
            { __index = savedM.ModData })
        if not MGE.Transforms then dofile(MGE.scriptPath .. "utils/transforms.lua") end
        local section = BodyParts.section
        BodyParts.section = function(_, player) return start[player] end
        local now = {}
        local function target(player, bodies, joints, mirror)
            now[player] = BodyParts.parseSection(BodyParts.sectionLines(start[player]))
            local list = {}
            for _, n in ipairs(bodies) do list[#list + 1] = { player = player, name = n, kind = "body" } end
            for _, n in ipairs(joints) do list[#list + 1] = { player = player, name = n, kind = "joint" } end
            MGE.PartList = { mirror = mirror, selected = function() return list end, edit = function(apply)
                apply(now[player], player, bodies, mirror and BodyParts.mirrorX(now[player]) or nil, joints)
            end }
            dofile(MGE.scriptPath .. "utils/part_target.lua")
            local t = MGE.PartTarget.get() --[[@as table]]
            if t then t.begin() end
            return t, now[player]
        end
        local function at(player, kind, name)
            local placed = kind == "joint" and BodyParts.jointPlaced or BodyParts.placed
            return BodyParts.toWorld(frames[player], placed(now[player], name))
        end
        local inPlace = MGE.Transforms.inPlace
        local done, why = pcall(fn, target, at)
        BodyParts.section, MGE.Transforms.inPlace = section, inPlace
        if not done then error(why, 0) end
    end)
    for _, k in ipairs(G) do _G[k] = savedG[k] end
    for _, k in ipairs(M) do MGE[k] = savedM[k] end
    if not ok then error(err, 0) end
end

T.test("parts gizmo: Scale and Rotate follow In place; what's written lands where the preview showed it", function()
    local turned = BodyParts.parseSection({ "   body r_triceps", "      rot 20 0 35" })
    withFighters({ [0] = BodyParts.parseSection({}), turned }, function(target, at)
        local f = { 2, 1.5, 0.8 }
        for player = 0, 1 do
            for _, inPlace in ipairs({ false, true }) do
                MGE.Transforms.inPlace = inPlace
                local who = "P" .. player .. (inPlace and " in place " or " as a group ")
                local t, section = target(player, { "r_hand", "r_triceps" }, {}, true)
                t.previewScale(f)
                local shown = {}
                for _, e in ipairs(MGE.PartTarget.scalePreview.entries) do shown[e.name] = e.scaled end
                T.ok(shown.l_hand and shown.l_triceps, who .. "the twins too")
                local before = BodyParts.parseSection(BodyParts.sectionLines(section))
                t.scaleBy(f)
                T.eq(MGE.PartTarget.scalePreview, nil, who .. "preview cleared")
                for name, s in pairs(shown) do
                    T.nearList(at(player, "body", name), s.pos, 1e-5, who .. "scaled " .. name .. " lands there")
                    T.nearList(BodyParts.vector(section, "body", name, "sides"), s.sides, 1e-5, who .. name .. "'s size")
                end
                local wrist = BodyParts.jointNumber(section, "r_wrist", "radius")
                local stayed, isAt = BodyParts.placed(before, "r_hand"), BodyParts.placed(section, "r_hand")
                local gone = math.abs(isAt[1] - stayed[1]) + math.abs(isAt[2] - stayed[2]) + math.abs(isAt[3] - stayed[3])
                T.eq(gone < 1e-6, inPlace, who .. "spacing")
                T.near(wrist, inPlace and 0.11 or 0.11 * (2 * 1.5 * 0.8) ^ (1 / 3), 1e-5, who .. "the joint between them")

                t = target(player, { "r_hand", "r_triceps" }, {}, true)
                local moves = {}
                set_body_pos = function(_, id, x, y, z) moves[id] = { x, y, z } end
                t.previewRotate(Mat3.rotX(0.7))
                local seen = {}
                for id, p in pairs(moves) do seen[id] = p end
                t.rotateByMatrix(Mat3.rotX(0.7))
                for name, id in pairs({ r_hand = BODYPARTS.R_HAND, l_hand = BODYPARTS.L_HAND, r_triceps = BODYPARTS.R_TRICEPS }) do
                    T.nearList(at(player, "body", name), seen[id], 1e-5, who .. "turned " .. name .. " lands there")
                end
            end
        end
    end)
end)

T.test("parts gizmo: Scale sizes a joint's radius; moved only when several scale as a group", function()
    withFighters({ [0] = BodyParts.parseSection({}), BodyParts.parseSection({}) }, function(target)
        MGE.Transforms.inPlace = false
        local t, section = target(1, {}, { "r_elbow" }, true)
        t.previewScale({ 2, 2, 2 })
        T.near(MGE.PartTarget.scalePreview.entries[1].scaled.radius, 0.32, 1e-9, "preview")
        t.scaleBy({ 2, 2, 2 })
        T.near(BodyParts.jointNumber(section, "r_elbow", "radius"), 0.32, 1e-9, "twice the radius")
        T.near(BodyParts.jointNumber(section, "l_elbow", "radius"), 0.32, 1e-9, "its twin's too")
        T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.25, 0.9, 2.3 }, 1e-6, "where it was")
        T.eq(BodyParts.part(section, "body", "r_biceps"), nil, "no body touched")
        t, section = target(0, {}, { "r_elbow", "r_wrist" }, false)
        t.scaleBy({ 2, 2, 2 })
        T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.475, 0.9, 2.3 }, 1e-6, "two as a group: apart")
        MGE.Transforms.inPlace = true
        t, section = target(0, {}, { "r_elbow", "r_wrist" }, false)
        t.scaleBy({ 0.001, 0.001, 0.001 })
        T.nearList(BodyParts.vector(section, "joint", "r_elbow", "pos"), { 0.25, 0.9, 2.3 }, 1e-6, "in place: not")
        T.near(BodyParts.jointNumber(section, "r_elbow", "radius"), 0.01, 1e-9, "never gone")
    end)
end)

T.test("parts gizmo: Shift stops a part at objects and other parts, each by itself or as a group", function()
    withFighters({ [0] = BodyParts.parseSection({}), BodyParts.parseSection({}) }, function(target, at)
        MGE.Transforms.inPlace = false
        local boxes = MGE.Transforms.snapBoxes
        MGE.Transforms.snapBoxes = function() -- a wall of the mod: its near face at x = -1.5
            return {}, { { min = { -2.5, -3, 0 }, max = { -1.5, 3, 5 } } }
        end
        local t, section = target(0, { "r_hand", "r_triceps" }, {}, true)
        t.previewMove({ 5, 5, 5 }) -- the live bodies are elsewhere when Shift goes down
        local movers, obstacles = t.snapBoxes()
        T.eq(#movers, 2, "the two parts, not their twins")
        T.eq(#obstacles, 1 + 42 - 4, "the wall and every other part of both fighters")
        local left = { { 1, 0, 0 } }
        local group = MGE.GizmoMath.pushOut(movers, obstacles, { -1.3, 0, 0 }, left)
        T.near(group[1], -1.04, 1e-4, "the hand's face meets the wall (-0.46 - 1.04)")
        local offsets = {}
        for _, m in ipairs(movers) do offsets[m.obj] = MGE.GizmoMath.pushOut({ m }, obstacles, { -1.6, 0, 0 }, left) end
        t.previewMoves(offsets)
        t.moveEach(offsets)
        T.near(at(0, "body", "r_hand")[1], -0.35 - 1.04, 1e-4, "the hand stops")
        T.near(at(0, "body", "r_triceps")[1], 0.05 - 1.35, 1e-4, "the arm by itself, further")
        T.near(at(0, "body", "l_hand")[1], 2.35 + 1.04, 1e-4, "the twin as its hand, mirrored")
        T.near(BodyParts.vector(section, "joint", "r_wrist", "pos")[1], -0.2 - (1.04 + 1.35) / 2, 1e-4, "the wrist between them")
        T.near(BodyParts.vector(section, "joint", "l_wrist", "pos")[1], 2.2 + (1.04 + 1.35) / 2, 1e-4, "and the other one")
        MGE.Transforms.snapBoxes = boxes
    end)
end)

T.test("parts gizmo: Rotate turns the axes of the joints between the parts, the twins' mirrored", function()
    withFighters({ [0] = BodyParts.parseSection({}), BodyParts.parseSection({}) }, function(target)
        local function axis(section, joint) return BodyParts.vector(section, "joint", joint, "axis") end
        for player = 0, 1 do
            for _, inPlace in ipairs({ false, true }) do
                MGE.Transforms.inPlace = inPlace
                local who = "P" .. player .. (inPlace and " in place: " or ": ")
                local t, section = target(player, { "r_hand", "r_triceps" }, { "r_shoulder" }, true)
                t.rotateByMatrix(Mat3.rotX(0.7))
                -- the half turn about z flips x: the turned fighter's file sees the turn the other way
                local W = Mat3.rotX(player == 0 and 0.7 or -0.7)
                T.nearList(axis(section, "r_wrist"), Mat3.apply(W, { 0, 0, 1 }), 1e-5, who .. "between")
                T.nearList(axis(section, "l_wrist"), Mat3.apply(W, { 0, 0, 1 }), 1e-5, who .. "the twin")
                T.nearList(axis(section, "r_shoulder"), Mat3.apply(W, { 0, 1, 0 }), 1e-5, who .. "a selected joint")
                T.eq(BodyParts.part(section, "joint", "r_elbow"), nil, who .. "a joint with one end turned stays")
                t, section = target(player, { "r_thigh", "r_butt" }, {}, true)
                t.rotateByMatrix(Mat3.rotZ(0.5))
                T.nearList(axis(section, "r_hip"), Mat3.apply(Mat3.rotZ(0.5), { 1, 0, 0 }), 1e-5, who .. "hip")
                T.nearList(axis(section, "l_hip"), Mat3.apply(Mat3.rotZ(-0.5), { 1, 0, 0 }), 1e-5, who .. "its twin mirrored")
                t, section = target(player, { "r_hand", "r_triceps" }, {}, false)
                t.moveBy({ 1, 0, 0 })
                T.nearList(axis(section, "r_wrist"), { 0, 0, 1 }, 0, who .. "a move leaves it")
            end
        end
    end)
end)

T.test("body parts: the Rot row turns the axes of joints between the parts too", function()
    local section = BodyParts.parseSection({ "   body r_hand", "      rot 0 0 20", "   body r_triceps", "      rot 0 0 20" })
    BodyParts.setRot(section, nil, { "r_hand", "r_triceps" }, { 90 }, BodyParts.mirrorX(section))
    local function axisAfter(name, before) -- as if it sat on the part
        local M = BodyParts.rotMatrix(BodyParts.vector(section, "body", name, "rot"))
        return Mat3.apply(Mat3.mul(M, Mat3.transpose(BodyParts.rotMatrix(before))), { 0, 0, 1 })
    end
    T.nearList(BodyParts.vector(section, "body", "r_hand", "rot"), { 90, 0, 20 }, 1e-9, "typed x, its z kept")
    T.nearList(BodyParts.vector(section, "joint", "r_wrist", "axis"), axisAfter("r_hand", { 0, 0, 20 }), 1e-5, "with the hand")
    T.nearList(BodyParts.vector(section, "joint", "l_wrist", "axis"), axisAfter("l_hand", { 0, 0, 0 }), 1e-5, "the twin with its own")
    BodyParts.setRot(section, nil, { "head" }, { nil, nil, 30 }, nil)
    T.eq(BodyParts.part(section, "joint", "neck"), nil, "one part alone: its joints stay")
end)
