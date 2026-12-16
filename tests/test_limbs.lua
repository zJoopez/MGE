-- utils/body_parts.lua, extra limbs (docs/players-parts.md): +Limb, Connect, Delete, Rename with the
-- Mod Maker's values (data/mod/modmaker/limbs.tbm) and the game's rules
local T = ...
local BodyParts = MGE.BodyParts

local function linesOf(section) return BodyParts.sectionLines(section) end

---@return integer? index of the line
local function find(lines, text)
    for i, l in ipairs(lines) do if l == text then return i end end
    return nil
end

local function connectOf(section, joint)
    return BodyParts.getProp(BodyParts.part(section, "joint", joint) --[[@as BodyPart]], "connect")
end

T.test("limbs: +Limb hangs a box on the parent, outward, with the Mod Maker's lines and the markers", function()
    local section = BodyParts.parseSection({ "   body head", "      sides 0.2 0 0" })
    local body, joint, why = BodyParts.addLimb(section, "l_hand")
    T.eq(why, nil, "added")
    T.eq(body, "l_limb1", "named after the parent's side")
    T.eq(joint, "l_limb1_j", "its joint")
    local lines = linesOf(section)
    local comment = find(lines, "   # extra limbs (Toribash 5.78+); env_obj 0 makes older versions skip them")
    local open, b, j = find(lines, "   env_obj 0"), find(lines, "   body l_limb1"), find(lines, "   joint l_limb1_j")
    T.ok(comment and open and b and j and comment < open and open < b and b < j, "comment, marker, body, joint")
    T.eq(lines[#lines - 2], "   env_obj 0", "closing marker")
    T.eq(lines[#lines - 1], "   friction 10000", "with the ground's values")
    T.eq(connectOf(section, "l_limb1_j"), "l_hand l_limb1", "connect")
    T.eq(BodyParts.getProp(BodyParts.part(section, "body", "l_limb1") --[[@as BodyPart]], "density"), "1.5",
        "the Mod Maker's density")
    -- outward from the wrist through the hand: the joint on the hand's surface, the body just beyond
    local P, W = BodyParts.DEFAULTS.body.l_hand.pos, BodyParts.DEFAULTS.joint.l_wrist.pos
    local d = { P[1] - W[1], P[2] - W[2], P[3] - W[3] }
    local l = math.sqrt(d[1] ^ 2 + d[2] ^ 2 + d[3] ^ 2)
    local function at(k) return { P[1] + d[1] / l * k, P[2] + d[2] / l * k, P[3] + d[3] / l * k } end
    T.nearList(BodyParts.vector(section, "joint", "l_limb1_j", "pos"), at(0.11), 1e-5, "joint on the surface")
    T.nearList(BodyParts.placed(section, "l_limb1"), at(0.19), 1e-5, "body beyond it")
    local a = BodyParts.vector(section, "joint", "l_limb1_j", "axis") --[[@as number[] ]]
    T.near(a[1] * d[1] + a[2] * d[2] + a[3] * d[3], 0, 1e-5, "axis across the limb")
    T.eq(BodyParts.pivot(section, "l_limb1"), "l_limb1_j", "turns about its joint")
    local back = BodyParts.parseSection(lines)
    T.eq(table.concat(linesOf(back), "\n"), table.concat(lines, "\n"), "reads back the same")
end)

T.test("limbs: chains keep their direction; twins share N; 16 at most; names checked", function()
    local section = BodyParts.parseSection({})
    BodyParts.addLimb(section, "l_hand")
    T.eq(BodyParts.addLimb(section, "l_limb1"), "l_limb2", "next free N, on an extra parent")
    local P1 = BodyParts.placed(section, "l_limb1") --[[@as number[] ]]
    local P2 = BodyParts.placed(section, "l_limb2") --[[@as number[] ]]
    local J1 = BodyParts.vector(section, "joint", "l_limb1_j", "pos") --[[@as number[] ]]
    local d1 = { P1[1] - J1[1], P1[2] - J1[2], P1[3] - J1[3] }
    local d2 = { P2[1] - P1[1], P2[2] - P1[2], P2[3] - P1[3] }
    local cos = (d1[1] * d2[1] + d1[2] * d2[2] + d1[3] * d2[3]) /
        math.sqrt((d1[1] ^ 2 + d1[2] ^ 2 + d1[3] ^ 2) * (d2[1] ^ 2 + d2[2] ^ 2 + d2[3] ^ 2))
    T.near(cos, 1, 1e-6, "the chain goes on straight")
    local lb, lj, n = BodyParts.limbNames(section, "l_hand")
    T.eq(lb .. " " .. lj .. " " .. BodyParts.limbNames(section, "r_hand", n), "l_limb3 l_limb3_j r_limb3",
        "twins share N")
    T.eq(BodyParts.limbNames(section, "chest"), "limb3", "middle parts: no side")
    for _ = 3, 16 do BodyParts.addLimb(section, "groin") end
    T.eq(#BodyParts.extraNames(section, "body"), 16, "16 bodies")
    local none, _, why = BodyParts.addLimb(section, "groin")
    T.eq(none, nil, "a 17th refused")
    T.ok(why ~= nil and why:find("at most 16", 1, true) ~= nil, "said why")
    T.ok(not BodyParts.checkName(section, "head"), "a classic body's name")
    T.ok(not BodyParts.checkName(section, "neck"), "a classic joint's name")
    T.ok(not BodyParts.checkName(section, "l_limb1"), "taken")
    T.ok(not BodyParts.checkName(section, "a b"), "a space")
    T.ok(not BodyParts.checkName(section, string.rep("a", 32)), "too long")
    T.ok(BodyParts.checkName(section, "tail-1_B"), "letters, digits, _ and -")
end)

T.test("limbs: Connect joins two bodies, the parent nearer the fighter; a pair once", function()
    local section = BodyParts.parseSection({})
    BodyParts.addLimb(section, "l_hand")
    BodyParts.addLimb(section, "l_limb1")
    local joint, why = BodyParts.connect(section, "l_limb2", "r_hand")
    T.eq(why, nil, "connected")
    T.eq(joint, "l_limb2_j2", "named after the child, numbered (l_limb2_j is taken)")
    T.eq(connectOf(section, joint), "r_hand l_limb2", "r_hand the parent: fewer joints from the groin")
    local _, again = BodyParts.connect(section, "l_hand", "l_limb1")
    T.eq(again, "l_limb1_j already connects l_hand and l_limb1", "an existing pair")
    T.ok(select(2, BodyParts.connect(section, "head", "head")) ~= nil, "the same body twice")
    T.ok(select(2, BodyParts.connect(section, "head", "nope")) ~= nil, "a body the fighter hasn't")
end)

T.test("limbs: Delete takes what hangs only from the deleted part; classic parts stay", function()
    local classicLines = { "   body head", "      sides 0.2 0 0" }
    local section = BodyParts.parseSection(classicLines)
    BodyParts.addLimb(section, "l_hand")
    BodyParts.addLimb(section, "l_limb1")
    local right = BodyParts.addLimb(section, "r_hand") --[[@as string]]
    T.eq(right, "r_limb3", "N free on both sides (l_limb1, l_limb2 taken)")
    local plan = BodyParts.removePlan(section, { "l_limb1" }, {}) --[[@as table]]
    T.eq(table.concat(plan.bodies, ","), "l_limb1,l_limb2", "l_limb2 hung from it")
    T.eq(table.concat(plan.joints, ","), "l_limb1_j,l_limb2_j", "their joints")
    plan = BodyParts.removePlan(section, {}, { "l_limb2_j" }) --[[@as table]]
    T.eq(table.concat(plan.bodies, ","), "l_limb2", "a joint alone: the limb it held")
    T.eq(select(2, BodyParts.connect(section, "l_limb2", right)), nil, "l_limb2 also held from the right")
    plan = BodyParts.removePlan(section, {}, { "l_limb2_j" }) --[[@as table]]
    T.eq(#plan.bodies, 0, "held by another joint too: only the joint")
    T.ok(select(2, BodyParts.removePlan(section, { "head" }, {})) ~= nil, "a classic body refused")
    T.ok(select(2, BodyParts.removePlan(section, {}, { "neck" })) ~= nil, "a classic joint refused")
    BodyParts.removeParts(section, BodyParts.removePlan(section, { "l_limb1", right }, {}) --[[@as table]])
    T.eq(#BodyParts.extraNames(section, "body") + #BodyParts.extraNames(section, "joint"), 0, "all gone")
    T.eq(table.concat(linesOf(section), "\n"), table.concat(classicLines, "\n"), "the markers and comment too")
    -- v4's way: a re-wired classic joint holds an extra body
    local v4 = BodyParts.parseSection({ "   joint neck", "      connect neck_base head", "   env_obj 0",
        "   body neck_base", "      pos 1 0.9 2.44", "   joint nb_j", "      connect breast neck_base", "   env_obj 0" })
    local refused, why = BodyParts.removePlan(v4, { "neck_base" }, {})
    T.eq(refused, nil, "refused")
    T.ok(why ~= nil and why:find("neck", 1, true) ~= nil, "the classic joint named")
end)

T.test("limbs: Rename changes the block and the connect lines naming it", function()
    local section = BodyParts.parseSection({})
    BodyParts.addLimb(section, "l_hand")
    BodyParts.addLimb(section, "l_limb1")
    T.ok(BodyParts.rename(section, "body", "l_limb1", "L_Claw"), "renamed")
    T.ok(BodyParts.part(section, "body", "l_claw") ~= nil, "lower case, as the game reads names")
    T.ok(find(linesOf(section), "   body l_claw") ~= nil, "its header")
    T.eq(connectOf(section, "l_limb1_j"), "l_hand l_claw", "as a child")
    T.eq(connectOf(section, "l_limb2_j"), "l_claw l_limb2", "as a parent")
    T.ok(BodyParts.rename(section, "joint", "l_limb1_j", "wrist2"), "a joint")
    T.ok(not BodyParts.rename(section, "body", "head", "noggin"), "classic: refused")
    T.ok(not BodyParts.rename(section, "body", "l_claw", "l_limb2"), "taken: refused")
end)

T.test("limbs: Link re-links an extra joint; refused for a taken pair or a cut-off body", function()
    local section = BodyParts.parseSection({})
    BodyParts.addLimb(section, "l_hand")
    BodyParts.addLimb(section, "l_limb1")
    T.ok(BodyParts.setLink(section, "l_limb2_j", "r_hand", "l_limb2"), "re-linked")
    T.eq(connectOf(section, "l_limb2_j"), "r_hand l_limb2", "its connect line")
    T.ok(BodyParts.setLink(section, "l_limb2_j", "r_hand", "l_limb2"), "unchanged: ok")
    local _, taken = BodyParts.setLink(section, "l_limb2_j", "l_limb1", "l_hand")
    T.eq(taken, "l_limb1_j already connects l_hand and l_limb1", "a pair another joint has")
    local _, cut = BodyParts.setLink(section, "l_limb1_j", "l_hand", "l_limb2")
    T.eq(cut, "that would leave l_limb1 joined to no classic body (the game leaves out such extra limbs)",
        "l_limb1 hung only from it")
    T.eq(connectOf(section, "l_limb1_j"), "l_hand l_limb1", "refused: unchanged")
    T.ok(select(2, BodyParts.setLink(section, "l_limb1_j", "head", "head")) ~= nil, "the same body twice")
    T.ok(select(2, BodyParts.setLink(section, "nope", "head", "breast")) ~= nil, "a joint the fighter hasn't")
end)

T.test("limbs: Link re-wires a classic joint with a block before the markers; its classic pair drops it", function()
    local section = BodyParts.parseSection({ "   joint neck", "      radius 0.2", "   joint neck", "      connect nb head",
        "   env_obj 0", "   body nb", "      pos 1 0.9 2.44", "   joint nb_j", "      connect breast nb", "   env_obj 0" })
    T.ok(BodyParts.setLink(section, "r_shoulder", "head", "r_biceps"), "r_shoulder re-wired to the head")
    local lines = linesOf(section)
    local at, open = find(lines, "   joint r_shoulder"), find(lines, "   env_obj 0")
    T.ok(at and open and at < open, "its block before the opening marker")
    T.eq(lines[at + 1], "      connect head r_biceps", "with only connect")
    T.ok(BodyParts.setLink(section, "r_shoulder", "r_biceps", "r_pecs"), "back, either order")
    T.eq(find(linesOf(section), "   joint r_shoulder"), nil, "its block gone")
    T.ok(BodyParts.setLink(section, "r_wrist", "r_triceps", "nb"), "a classic body cut off: allowed")
    T.eq(table.concat(BodyParts.linkOf(nil, "r_wrist", section) or {}, " "), "r_triceps nb", "r_hand left floating")
    T.ok(BodyParts.setLink(section, "r_wrist", "r_triceps", "r_hand"), "back: nothing floats")
    -- an extra limb on a body that floats stays with it (mge_tests/limb_extra_loose.tbm)
    BodyParts.addLimb(section, "r_hand", "claw", "claw_j")
    BodyParts.addLimb(section, "claw", "tip", "tip_j")
    T.ok(BodyParts.setLink(section, "r_wrist", "r_triceps", "nb"), "the hand floats with its claw")
    local _, pair = BodyParts.setLink(section, "claw_j", "nb", "r_foot")
    T.ok(pair ~= nil and pair:find("claw, tip", 1, true) ~= nil, "claw and tip joined only to each other: refused")
    -- deleting on the loose piece takes what no classic body holds any more
    local plan = BodyParts.removePlan(section, {}, { "claw_j" }) --[[@as table]]
    T.eq(table.concat(plan.bodies, " "), "claw tip", "both go with their only way to a classic body")
    plan = BodyParts.removePlan(section, { "claw" }, {}) --[[@as table]]
    T.eq(table.concat(plan.bodies, " ") .. " / " .. table.concat(plan.joints, " "), "claw tip / claw_j tip_j",
        "tip would be jointless: taken along")
    plan = BodyParts.removePlan(section, {}, { "tip_j" }) --[[@as table]]
    T.eq(table.concat(plan.bodies, " "), "tip", "a joint that alone holds a loose limb takes it")
    BodyParts.removeParts(section, BodyParts.removePlan(section, { "claw" }, {}) --[[@as table]])
    BodyParts.setLink(section, "r_wrist", "r_triceps", "r_hand")
    T.ok(BodyParts.setLink(section, "neck", "breast", "head"), "v4's neck back to its classic pair")
    lines = linesOf(section)
    T.eq(lines[1] .. "|" .. lines[2] .. "|" .. lines[3], "   joint neck|      radius 0.2|   env_obj 0",
        "the re-wire block gone, the first block kept")
    T.eq(table.concat(BodyParts.linkOf(nil, "neck", section) or {}, " "), "head breast", "the classic layout")
    T.ok(BodyParts.isHomeLink("neck", "BREAST", "head") and not BodyParts.isHomeLink("neck", "nb", "head"),
        "isHomeLink")
end)

T.test("limbs: Align puts a joint at its bodies' centers or surfaces: start, in, center, out, end", function()
    local section = BodyParts.parseSection({ "   env_obj 0",
        "   body ba", "      shape box", "      sides 0.2 0.2 0.2", "      pos 0 0 1",
        "   body bb", "      shape sphere", "      sides 0.1 0 0", "      pos 1 0 1",
        "   joint jab", "      connect ba bb", "      pos 0.3 0 1",
        "   body bc", "      shape cylinder", "      sides 0.1 0.4 0", "      pos 0 0 3",
        "   body bd", "      shape box", "      sides 0.2 0.2 0.2", "      pos 0 0 4", "      rot 0 0 45",
        "   joint jcd", "      connect bc bd", "      pos 0 0 3.5", "   env_obj 0" })
    local function at(joint, where) return BodyParts.alignPoint(section, joint, where) end
    T.nearList(at("jab", "start"), { 0, 0, 1 }, 1e-9, "start: the first body's center")
    T.nearList(at("jab", "end"), { 1, 0, 1 }, 1e-9, "end: the second's")
    T.nearList(at("jab", "in"), { 0.1, 0, 1 }, 1e-9, "in: the box's face")
    T.nearList(at("jab", "out"), { 0.9, 0, 1 }, 1e-9, "out: the sphere's surface")
    T.nearList(at("jab", "center"), { 0.5, 0, 1 }, 1e-9, "center: between the surfaces")
    T.nearList(at("jcd", "in"), { 0, 0, 3.3 }, 1e-9, "a pill along its axis: the cap's tip")
    T.nearList(at("jcd", "out"), { 0, 0, 3.9 }, 1e-9, "a box turned about z: same face along z")
    T.nearList(at("jcd", "center"), { 0, 0, 3.6 }, 1e-9, "center: off the centers' midpoint when sizes differ")
    local problems = BodyParts.alignJoints(section, { "jab" }, "out")
    T.eq(#problems, 0, "aligned")
    T.nearList(BodyParts.vector(section, "joint", "jab", "pos"), { 0.9, 0, 1 }, 1e-6, "its pos line")
    local _, none = BodyParts.alignPoint(BodyParts.parseSection({ "   joint jx", "      pos 0 0 0" }), "jx", "start")
    T.ok(none ~= nil, "a joint without bodies: refused")
end)

T.test("limbs: Align on a turned box: the face along the diagonal", function()
    local section = BodyParts.parseSection({ "   env_obj 0",
        "   body ba", "      shape box", "      sides 0.2 0.2 0.2", "      pos 0 0 1", "      rot 0 0 45",
        "   body bb", "      shape sphere", "      sides 0.1 0 0", "      pos 1 0 1",
        "   joint jab", "      connect ba bb", "      pos 0.5 0 1", "   env_obj 0" })
    local A = BodyParts.placed(section, "ba") --[[@as number[] ]]
    local S = BodyParts.alignPoint(section, "jab", "in") --[[@as number[] ]]
    local d = math.sqrt((S[1] - A[1]) ^ 2 + (S[2] - A[2]) ^ 2 + (S[3] - A[3]) ^ 2)
    T.near(d, 0.1 * math.sqrt(2), 1e-6, "the half side over cos 45")
end)

T.test("limbs: Mirror leaves the twin alone when one of the two is cut off (a scooter's deck made of l_foot)", function()
    local function cut(...) -- l_foot loose with a wheel on it, l_ankle on a stand-in foot
        local lines = { "   body l_foot", "      sides 0.6 1.2 0.15", "   body r_foot", "      sides 0.2 0.5 0.08",
            "   joint l_ankle", "      connect l_leg new_foot" }
        for _, l in ipairs({ ... }) do lines[#lines + 1] = l end
        for _, l in ipairs({ "   env_obj 0", "   body new_foot", "      sides 0.2 0.5 0.08", "   body wheel",
            "      shape sphere", "   joint axle", "      connect l_foot wheel", "   env_obj 0" }) do lines[#lines + 1] = l end
        return BodyParts.parseSection(lines)
    end
    local section = cut()
    T.eq(BodyParts.mirrorTwin("l_foot", section, "body"), nil, "the deck has no twin")
    T.eq(BodyParts.mirrorTwin("r_foot", section, "body"), nil, "nor the foot left on the fighter")
    T.eq(BodyParts.mirrorTwin("l_leg", section, "body"), "r_leg", "parts on the fighter still pair")
    T.eq(BodyParts.mirrorTwin("l_ankle", section, "joint"), "r_ankle", "and the re-wired ankle")
    local double = { sides = function(s) return { s[1] * 2, s[2] * 2, s[3] * 2 } end }
    BodyParts.transform(section, nil, { "l_foot" }, double, BodyParts.mirrorX(section))
    T.nearList(BodyParts.vector(section, "body", "l_foot", "sides"), { 1.2, 2.4, 0.3 }, 1e-6, "the deck scaled")
    T.nearList(BodyParts.vector(section, "body", "r_foot", "sides"), { 0.2, 0.5, 0.08 }, 1e-6, "the right foot not")
    BodyParts.setNumber(section, { "l_foot" }, "friction", 5, true)
    T.eq(BodyParts.number(section, "r_foot", "friction"), 0.3, "nor its friction")
    BodyParts.setThrust(section, { "l_foot" }, function() return "1 1 0 0 0" end, true)
    T.eq(BodyParts.getProp(BodyParts.part(section, "body", "r_foot") --[[@as BodyPart]], "thrust"), nil, "nor its thrust")
    section = cut("   joint r_ankle", "      connect r_leg r_butt")
    T.eq(BodyParts.mirrorTwin("l_foot", section, "body"), "r_foot", "both cut off: a pair again")
end)

T.test("limbs: Cut off leaves a foot loose, its copy on the ankle; a second click puts it back", function()
    local before = { "   body l_foot", "      sides 0.3 0.6 0.1", "      pos 1.2 0.9 0.1", "      rot 10 0 0",
        "      friction 0.7", "   joint l_ankle", "      range 1.1 -0.3" }
    local section = BodyParts.parseSection(before)
    local D = BodyParts.placed(section, "l_foot")
    local copy, why = BodyParts.cutOff(section, "l_foot")
    T.eq(copy, "l_foot2", tostring(why))
    T.eq(connectOf(section, "l_ankle"), nil, "the ankle's own block as it was")
    T.eq(table.concat(BodyParts.linkOf(nil, "l_ankle", section) or {}, " "), "l_leg l_foot2", "re-wired to the copy")
    local attached = BodyParts.attachedBodies(section)
    T.eq(attached.l_foot, nil, "the foot is loose")
    T.ok(attached.l_foot2 ~= nil, "the copy is on the fighter")
    T.nearList(BodyParts.placed(section, "l_foot"), D, 1e-5, "the foot stays where it was")
    T.nearList(BodyParts.placed(section, "l_foot2"), D, 1e-5, "the copy stands there too, turned about the ankle")
    T.nearList(BodyParts.vector(section, "body", "l_foot2", "sides"), { 0.3, 0.6, 0.1 }, 1e-6, "its size")
    T.eq(BodyParts.number(section, "l_foot2", "friction"), 0.7, "its friction")
    T.eq(BodyParts.number(section, "l_foot2", "point_hit"), 0, "a foot's scoring, not a limb's 20")
    T.eq(select(2, BodyParts.cutOff(section, "l_foot")), "l_foot is cut off already", "once")
    BodyParts.transform(section, nil, { "l_foot" }, { pos = function(p) return { p[1] + 3, p[2], p[3] } end })
    T.ok(BodyParts.putBack(section, "l_foot"), "put back")
    T.nearList(BodyParts.placed(section, "l_foot"), D, 1e-5, "where the copy was")
    T.ok(BodyParts.attachedBodies(section).l_foot ~= nil, "on the fighter again")
    T.eq(#BodyParts.extraNames(section, "body"), 0, "the copy is gone")
    T.eq(find(linesOf(section), "   env_obj 0"), nil, "and the markers")
end)

T.test("limbs: Cut off on the default body, with parts hanging on the foot or its copy; what it refuses", function()
    local section = BodyParts.parseSection({})
    local wheel = BodyParts.addLimb(section, "r_foot") --[[@as string]]
    T.eq(BodyParts.cutOff(section, "r_foot"), "r_foot2", "a foot without a block of its own")
    local attached = BodyParts.attachedBodies(section)
    T.ok(attached.r_foot == nil and attached[wheel] == nil and attached.r_foot2 ~= nil, "its limb goes with it")
    T.nearList(BodyParts.vector(section, "body", "r_foot2", "sides"), { 0.2, 0.5, 0.08 }, 1e-6, "the classic size")
    T.eq(BodyParts.cutOff(section, "l_hand"), "l_hand2", "a hand")
    T.eq(BodyParts.number(section, "l_hand2", "flag"), 0, "without the grip bit")
    local toe = BodyParts.addLimb(section, "r_foot2") --[[@as string]]
    local ok, why = BodyParts.putBack(section, "r_foot")
    T.ok(not ok and why == "r_foot2 holds other parts: delete them first", tostring(why))
    T.ok(BodyParts.part(section, "body", toe) ~= nil, "nothing changed")
    for _, name in ipairs({ "head", "l_leg", "groin", wheel }) do
        T.eq(BodyParts.cutOff(section, name), nil, name .. " stays on")
    end
    section = BodyParts.parseSection({})
    for _ = 1, 16 do BodyParts.addLimb(section, "groin") end
    T.eq(BodyParts.cutOff(section, "l_foot"), nil, "no room for a copy")
    section = BodyParts.parseSection({})
    BodyParts.connect(section, "groin", "l_foot", "strap")
    T.ok(tostring(select(2, BodyParts.cutOff(section, "l_foot"))):find("more than one joint", 1, true), "held twice")
end)

T.test("parts bar: Cut off acts on the selected hands and feet, puts back when all are cut off", function()
    local keys = { "Main", "Widgets", "PartList", "ModData", "History", "apply", "say", "Players" }
    local saved, said = {}, {}
    for _, k in ipairs(keys) do saved[k] = MGE[k] end
    local ok, err = pcall(function()
        MGE.Players = { exists = function() return false end, partId = function() return nil end }
        MGE.say = function(text) said[#said + 1] = text end
        MGE.ModData = { parsed = MGE.FileHandler.parseLines({ "player 0" }) }
        MGE.History = { index = 1 }
        function MGE.History.commit() MGE.History.index = MGE.History.index + 1 end
        MGE.apply = function() end
        MGE.Main = { getPlayerCount = function() return 1 end, activeTabs = { players = "parts" },
            selectedParts = {}, updateWindow = function() end }
        MGE.Widgets = {}
        dofile(MGE.scriptPath .. "ui/part_list.lua")
        local L = MGE.PartList
        local function cutNow(name) return BodyParts.attachedBodies(BodyParts.section(MGE.ModData.parsed, 0))[name] == nil end
        T.ok(not L.cutState().any, "nothing selected: faint")
        L.cutSelected()
        T.eq(said[#said], "select a foot or a hand to cut off", "says what to do")
        MGE.Main.selectedParts = { ["0:head"] = true }
        T.ok(not L.cutState().any, "the head: faint")
        L.cutSelected()
        T.ok(said[#said]:find("only hands and feet", 1, true), "says why")
        T.eq(MGE.History.index, 1, "no undo step")
        MGE.Main.selectedParts = { ["0:l_foot"] = true }
        T.ok(L.cutState().any and not L.cutState().back, "a foot: can be cut")
        L.cutSelected()
        T.ok(cutNow("l_foot") and not cutNow("r_foot"), "only that foot, Mirror on")
        T.ok(L.cutState().back, "lit now")
        MGE.Main.selectedParts["0:r_foot"] = true
        T.ok(not L.cutState().back, "one of two cut: the click cuts the other")
        L.cutSelected()
        T.ok(cutNow("r_foot") and L.cutState().back, "both cut")
        L.cutSelected()
        T.ok(not cutNow("l_foot") and not cutNow("r_foot"), "both put back")
        T.eq(MGE.History.index, 4, "an undo step each")
    end)
    for _, k in ipairs(keys) do MGE[k] = saved[k] end
    if not ok then error(err, 0) end
end)
