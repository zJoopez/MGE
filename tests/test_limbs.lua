-- utils/body_parts.lua, extra limbs (docs/extra-limbs-plan.md step 4): +Limb, Connect, Delete, Rename with the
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

T.test("limbs: Align puts a joint at its bodies' centers or surfaces: start, center, end", function()
    local section = BodyParts.parseSection({ "   env_obj 0",
        "   body ba", "      shape box", "      sides 0.2 0.2 0.2", "      pos 0 0 1",
        "   body bb", "      shape sphere", "      sides 0.1 0 0", "      pos 1 0 1",
        "   joint jab", "      connect ba bb", "      pos 0.3 0 1",
        "   body bc", "      shape cylinder", "      sides 0.1 0.4 0", "      pos 0 0 3",
        "   body bd", "      shape box", "      sides 0.2 0.2 0.2", "      pos 0 0 4", "      rot 0 0 45",
        "   joint jcd", "      connect bc bd", "      pos 0 0 3.5", "   env_obj 0" })
    local function at(joint, where, edge) return BodyParts.alignPoint(section, joint, where, edge) end
    T.nearList(at("jab", "start"), { 0, 0, 1 }, 1e-9, "start: the first body's center")
    T.nearList(at("jab", "end"), { 1, 0, 1 }, 1e-9, "end: the second's")
    T.nearList(at("jab", "center"), { 0.5, 0, 1 }, 1e-9, "center: halfway")
    T.nearList(at("jab", "start", true), { 0.1, 0, 1 }, 1e-9, "edge start: the box's face")
    T.nearList(at("jab", "end", true), { 0.9, 0, 1 }, 1e-9, "edge end: the sphere's surface")
    T.nearList(at("jab", "center", true), { 0.5, 0, 1 }, 1e-9, "edge center: between the surfaces")
    T.nearList(at("jcd", "start", true), { 0, 0, 3.3 }, 1e-9, "a pill along its axis: the cap's tip")
    T.nearList(at("jcd", "end", true), { 0, 0, 3.9 }, 1e-9, "a box turned about z: same face along z")
    local problems = BodyParts.alignJoints(section, { "jab" }, "end", true)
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
    local S = BodyParts.alignPoint(section, "jab", "start", true) --[[@as number[] ]]
    local d = math.sqrt((S[1] - A[1]) ^ 2 + (S[2] - A[2]) ^ 2 + (S[3] - A[3]) ^ 2)
    T.near(d, 0.1 * math.sqrt(2), 1e-6, "the half side over cos 45")
end)
