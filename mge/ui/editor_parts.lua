-- Parts and Joints pages (Players list): the selected bodies' or joints' lines in collapsible groups, one open at a
-- time (PartList.openGroup). Player frame (as the mod file has them); Mirror adds the twins (ui/part_list.lua).
-- Placeholders: the value the selection shares, "mixed" where it differs; a typed one is set on all. Every edit is one
-- undo step and a reload
local Rows = MGE.EditorRows
local inwuts = Rows.inputs
local readInputs = Rows.readInputs
local createInputRow = Rows.createInputRow
local BodyParts = MGE.BodyParts
local Widgets = MGE.Widgets

local NOT_SET = { "-", "-", "-" }

---@alias PartItem { player: integer, name: string, section: BodySection }

local hint, degreeHint, numberRows = Rows.numberHint, Rows.degreeHint, Rows.numberRows

-- Gizmo rows (Pos, Rot, Scale) as the Player tab's: 2 decimals (plain numbers: the rows' own format), Rot in
-- whole degrees. The exact values stay for wheel steps

---@param values number[]
---@return number[]
local function gizmoHints(values) return { values[1], values[2], values[3] } end

---@param edit fun(section: BodySection, player: integer, names: string[], mirrorX: number?)
local function editSelected(edit) MGE.PartList.edit(edit) end

---The selected bodies' (or joints') lines read once per build
---@param kind "body"|"joint"
---@return PartItem[]
local function selectedParts(kind)
    local sections, out = {}, {}
    for _, part in ipairs(MGE.PartList.selected(kind)) do
        sections[part.player] = sections[part.player] or BodyParts.section(MGE.ModData.parsed, part.player)
        out[#out + 1] = { player = part.player, name = part.name, section = sections[part.player] }
    end
    return out
end

---Edits the selected joints (Mirror: their twins too), one undo step and a reload
---@param fn fun(section: BodySection, joints: string[], mirrorX: number?)
local function editJoints(fn)
    MGE.PartList.edit(function(section, _, _, mirrorX, joints)
        if #joints > 0 then fn(section, joints, mirrorX) end
    end)
end

---The number rows' read (the line, else the classic value), write (on the selection) and text (the file's,
---else the classic value in the line's usual decimals: trailing zeros tell the precision)
---@param kind "body"|"joint"
---@return fun(it: PartItem, key: string): number? read
---@return fun(key: string, value: number) write
---@return fun(it: PartItem, key: string): string? text
local function numberFns(kind)
    local body = kind == "body"
    local function read(it, key)
        if body then return BodyParts.number(it.section, it.name, key) end
        return BodyParts.jointNumber(it.section, it.name, key)
    end
    local function write(key, value)
        if body then
            editSelected(function(section, _, names, mirrorX)
                BodyParts.setNumber(section, names, key, value, mirrorX ~= nil)
            end)
        else
            editJoints(function(section, names, mirrorX)
                BodyParts.setJointNumber(section, names, key, value, mirrorX ~= nil)
            end)
        end
    end
    local function text(it, key)
        local v = read(it, key)
        return BodyParts.numberText(it.section, kind, it.name, key) or (v and BodyParts.formatValue(kind, key, v))
    end
    return read, write, text
end
local bodyNumber, writeBodyNumber, bodyText = numberFns("body")
local jointNumber, writeJointNumber, jointText = numberFns("joint")

---Pos: the selection's center in the player's layout; a typed axis moves them all by the difference
---@param holder UIElement
---@param input string inwuts key
---@param items PartItem[]
---@param placed fun(section: BodySection, name: string): number[]?
---@param move fun(fn: fun(p: number[]): number[]) edits the selection's positions with fn
---@param help string
---@return UIElement label
local function posRow(holder, input, items, placed, move, help)
    local any = #items > 0
    local center = { 0, 0, 0 }
    for _, it in ipairs(items) do
        local v = placed(it.section, it.name) or { 0, 0, 0 }
        for k = 1, 3 do center[k] = center[k] + v[k] / #items end
    end
    local row, _, label = createInputRow("Pos", holder, function(_, i)
        local typed = readInputs(inwuts[input], i)[i]
        if not typed or not any then return end
        local delta = typed - center[i]
        move(function(p)
            local q = { p[1], p[2], p[3] }
            q[i] = q[i] + delta
            return q
        end)
    end, any and gizmoHints(center) or NOT_SET, help)
    inwuts[input] = row
    return label
end

---Score once (trig_score_once) as Off / On, lit when the selection shares one
---@param holder UIElement
---@param items PartItem[]
---@param read fun(item: PartItem, key: string): number?
---@param write fun(key: string, value: number)
local function onceRow(holder, items, read, write)
    local once = Rows.sharedChoice(items, function(it) return read(it, "trig_score_once") or false end)
    Rows.createChoiceRow("Score once", holder, { { label = "Off", value = 0 }, { label = "On", value = 1 } }, once,
        function(v) if #items > 0 then write("trig_score_once", v) end end,
        "Its trigger scores only once (trig_score_once).")
end

---------------------------------------------------------------------------------------------------- bodies

-- Pos / Rot / Scale and the joints' Pos names, lit for the active gizmo tool
local partLabels, highlightPartLabels = Rows.gizmoLabels()
local jointLabels, highlightJointLabels = Rows.gizmoLabels()

-- input name, label, line, smallest value (nil: any), help, whole numbers
local BODY_PHYSICS = {
    { "partDensity", "Density", "density", 0.0001, "Mass per size (classic 0.25)." },
    { "partFriction", "Friction", "friction", nil, "Grip (classic 0.3)." },
    { "partBounce", "Bounce", "bounce", nil, "Bounciness (classic 0.1)." },
    { "partHardness", "Hardness", "hardness", 0, "Classic 1." },
}
-- scoring, as the game's old menu names it (its Damage To Score has no body line: a gamerule)
local BODY_SCORING = {
    { "partPointHit", "Multiplier", "point_hit", nil, "Scoring multiplier for hits on it (point_hit;\n" ..
        "classic head 100, groin 90, breast 70,\nhands and feet 0, most others 20).", true },
    { "partTrigScore", "Trig score", "trig_score", nil, "Score its trigger gives (trig_score).\n" ..
        "MGE doesn't edit the trigger itself.", true },
}

local FLAG_TEXT_SCALE = 0.38 * Widgets.UI_SCALE -- "Weapon" fits a quarter of the row

---The flag's bits, lit when every selected body has one (inverted: none has the bit); a click flips it on all
---@param holder UIElement
---@param parts PartItem[]
local function flagRow(holder, parts)
    local toggles = {}
    for _, entry in ipairs(BodyParts.FLAG_BITS) do
        local label, bit, inverted = entry[1], entry[2], entry[3]
        local all = #parts > 0
        for _, it in ipairs(parts) do
            local has = BodyParts.hasFlag(BodyParts.number(it.section, it.name, "flag") or 0, bit)
            all = all and has ~= (inverted == true)
        end
        toggles[#toggles + 1] = { label = label, active = all, onClick = function()
            if #parts == 0 then return end
            editSelected(function(section, _, names, mirrorX)
                BodyParts.setFlag(section, names, bit, all == (inverted == true), mirrorX ~= nil)
            end)
        end }
    end
    Rows.createToggleButtonRow("Flags", holder, toggles, "Lit when every selected body has it.\n" ..
        "Grip: hands can grab. DQ: touching the\nground disqualifies. Hands keep their grip bit.", FLAG_TEXT_SCALE)
end

---Grip size (alt_sides): a hand's size while gripping. Selected hands only (Mirror: the twin too)
---@param holder UIElement
---@param parts PartItem[]
local function gripRow(holder, parts)
    local hands = {}
    for _, it in ipairs(parts) do
        if it.name == "r_hand" or it.name == "l_hand" then hands[#hands + 1] = it end
    end
    inwuts.partGrip = createInputRow("Grip size", holder, function(_, i)
        local typed = readInputs(inwuts.partGrip, i)[i]
        if not typed or typed <= 0 then return end
        if #hands == 0 then return MGE.say("select a hand to set its grip size") end
        editSelected(function(section, _, names, mirrorX)
            for _, n in ipairs(BodyParts.withTwins(names, mirrorX ~= nil, section, "body")) do
                if n == "r_hand" or n == "l_hand" then
                    local s = BodyParts.vector(section, "body", n, "alt_sides") or { 0.3, 0.1, 0.15 }
                    s[i] = typed
                    BodyParts.setBodyLine(section, n, "alt_sides", MGE.FileHandler.formatNumbers(s[1], s[2], s[3]))
                end
            end
        end)
    end, Rows.sharedHints(hands, 3, function(it) return BodyParts.vector(it.section, "body", it.name, "alt_sides") end,
        hint), "A hand's size while it grips (alt_sides),\nbox sides; classic 0.3 0.1 0.15. Hands only.")
end

---Color of the selected extra parts, 0-255 as objects'; the game has none for classic parts
---@param holder UIElement
---@param parts PartItem[]
local function colorRow(holder, parts)
    local extras = {}
    for _, it in ipairs(parts) do
        if BodyParts.color(it.section, it.name) then extras[#extras + 1] = it end
    end
    local function refused()
        if #extras > 0 then return false end
        MGE.say(#parts > 0 and "only extra parts have a color" or "select the extra parts to color first")
        return true
    end
    ---@param colorFor fun(current: number[]): number[]
    local function write(colorFor)
        editSelected(function(section, _, names, mirrorX)
            BodyParts.setColor(section, names, colorFor, mirrorX ~= nil)
        end)
    end
    inwuts.partColor = createInputRow("Color", holder, function()
        local typed = readInputs(inwuts.partColor)
        if not (typed[1] or typed[2] or typed[3]) or refused() then return end
        write(function(current)
            local c = {}
            for i = 1, 3 do c[i] = typed[i] and math.max(0, math.min(500, typed[i])) / 255 or current[i] end
            return c
        end)
    end, Rows.sharedHints(extras, 3, function(it) return BodyParts.color(it.section, it.name) end, function(v)
        local whole = math.floor(v * 255 + 0.5)
        return { text = tostring(whole), value = whole }
    end), "RGB 0-255 (up to 500: brighter). Click the name:\ncolor picker. Extra parts only: classic parts take\n" ..
        "the player's colors.", function()
        if refused() then return end
        local first = BodyParts.color(extras[1].section, extras[1].name) --[[@as number[] ]]
        MGE.ColorPicker.open({ color = { first[1], first[2], first[3], 1 }, onApply = function(color)
            write(function() return { color[1], color[2], color[3] } end)
        end })
    end, { whole = true, step = 5 })
end

---Pos, Rot, Scale, Grip size, Shape, Color
---@param holder UIElement
---@param parts PartItem[]
local function bodyTransform(holder, parts)
    local any = #parts > 0
    partLabels.move = posRow(holder, "partPos", parts, BodyParts.placed, function(fn)
        editSelected(function(section, player, names, mirrorX)
            BodyParts.transform(section, player, names, { pos = fn }, mirrorX)
        end)
    end, "Center of the selected parts in the player's\nlayout (as the mod file). Joints between two\nselected parts move too.")
    local _

    -- Rot: the shared value per axis ("mixed"); a typed axis is set on all of them
    inwuts.partRot, _, partLabels.rotate = createInputRow("Rot", holder, function(_, i)
        local typed = readInputs(inwuts.partRot, i)[i]
        if not typed or not any then return end
        editSelected(function(section, player, names, mirrorX)
            BodyParts.setRot(section, player, names, { [i] = typed }, mirrorX)
        end)
    end, Rows.sharedHints(parts, 3, function(p)
        return BodyParts.vector(p.section, "body", p.name, "rot") or { 0, 0, 0 }
    end, degreeHint, { "0", "0", "0" }), "Rotation in degrees, set on all selected.\nJoints between them turn their axis along.", nil, { angle = true })

    -- Scale: each part's size along its own axes, solved like objects' Scale row (PartTarget.sizeSides)
    local PartTarget = MGE.PartTarget
    inwuts.partSides, _, partLabels.scale = createInputRow("Scale", holder, function(_, i)
        local typed = readInputs(inwuts.partSides, i)[i]
        if not typed or typed <= 0 or not any then return end
        local sizes = { nil, nil, nil }
        sizes[i] = typed
        local failed = nil
        editSelected(function(section, player, names, mirrorX)
            BodyParts.transform(section, player, names, { sides = function(v, name)
                local out, axis, reached = PartTarget.sizeSides(BodyParts.shape(section, name) or "box", v, sizes)
                if axis and not failed then
                    failed = string.format("can't size %s to %g on %s: it gets to %.3g", name, typed,
                        ({ "x", "y", "z" })[axis], reached)
                end
                return out or v
            end }, mirrorX)
        end)
        if failed then MGE.say(failed) end
    end, Rows.sharedHints(parts, 3, function(p)
        local s = BodyParts.vector(p.section, "body", p.name, "sides")
        return s and PartTarget.extents(BodyParts.shape(p.section, p.name) or "box", s)
    end, function(v) return { text = Rows.formatHint(v), value = v } end, NOT_SET),
        "Each part's size along its own axes, set on all\n(as objects' Scale: a sphere takes any axis).")
    highlightPartLabels()
    gripRow(holder, parts)

    -- Shape: lit when the selection shares one
    local shared = Rows.sharedChoice(parts, function(p) return BodyParts.shape(p.section, p.name) or false end)
    Rows.createChoiceRow("Shape", holder, {
        { label = "Box", value = "box" },
        { label = "Sphere", value = "sphere" },
        { label = "Pill", value = "cylinder" },
    }, shared, function(shape)
        local skipped = false
        editSelected(function(section, _, names, mirrorX)
            for _, n in ipairs(BodyParts.withTwins(names, mirrorX ~= nil, section, "body")) do
                if not BodyParts.canChangeShape(n) then skipped = true end
                BodyParts.setShape(section, n, shape)
            end
        end)
        if skipped then MGE.say("the head stays a sphere") end
    end, "Sides are converted to keep about the same size.\nThe head stays a sphere.")
    colorRow(holder, parts)
end

-- "thrust <frames> <x> <y> <z> <space>", as on objects (ui/editor_thrust.lua)
local Thrust = Rows.thrust

---@param it PartItem
---@return Thrust? nil without one
local function thrustOf(it)
    local part = BodyParts.part(it.section, "body", it.name)
    return Thrust.parse(part and BodyParts.getProp(part, "thrust"))
end

-- the thrust a body had before Off, so World / Body restores it. By "<player>:<name>", session only
local thrustBeforeOff = {} ---@type table<string, string>

---Edits the selected bodies' thrust (Mirror: twins with x reversed)
---@param edit fun(thrust: Thrust): Thrust? gets a copy (defaults without one), nil removes it
local function editThrust(edit)
    editSelected(function(section, player, names, mirrorX)
        BodyParts.setThrust(section, names, function(name, line)
            local id = tostring(MGE.sourcePath) .. ":" .. player .. ":" .. name -- not another mod's
            local current = Thrust.parse(line) or Thrust.parse(thrustBeforeOff[id]) or Thrust.DEFAULT
            local thrust = edit({ frames = current.frames, dir = { current.dir[1], current.dir[2], current.dir[3] },
                space = current.space })
            if thrust then
                thrustBeforeOff[id] = nil
            elseif line then -- Off again keeps the remembered one
                thrustBeforeOff[id] = line
            end
            return thrust and Thrust.format(thrust) or nil
        end, mirrorX ~= nil)
    end)
end

---Frames, Direction, Axes (Rows.thrust.rows); bodies without thrust show the defaults
---@param holder UIElement
---@param parts PartItem[]
local function bodyThrust(holder, parts)
    Thrust.rows(holder, parts, {
        read = thrustOf,
        edit = editThrust,
        frames = "partThrustFrames",
        dir = "partThrustDir",
        own = "Body",
        dirHelp = "Push along the axes below. Turns thrust on if\nit's off. Mirror: the twin's x reversed.",
        axesHelp = "Off: no thrust. World: world axes.\nBody: turns with the body.",
    })
end

---------------------------------------------------------------------------------------------------- joints

local JOINT_RADIUS = {
    { "jointPartRadius", "Radius", "radius", 0.0001, "Joint ball size (classic 0.11-0.18)." },
}
local JOINT_MOTOR = {
    { "jointPartStrength", "Strength", "strength", 0, "Muscle strength (classic 1-4)." },
    { "jointPartVelocity", "Velocity", "velocity", 0, "Muscle speed (classic 5-60)." },
}
-- contact (the joint ball touching things), then breaking
local JOINT_PHYSICS = {
    { "jointFriction", "Friction", "friction", nil, "The joint ball's grip (classic 0.3)." },
    { "jointBounce", "Bounce", "bounce", nil, "The joint ball's bounciness (classic 0.1)." },
    { "jointHardness", "Hardness", "hardness", 0, "Classic 1." },
    { "jointDismember", "Dismember", "dm_threshold", nil, "The joint's own dismember threshold\n(dm_threshold; classic -1)." },
    { "jointFracture", "Fracture", "frac_threshold", nil, "The joint's own fracture threshold\n(frac_threshold; classic -1)." },
}
local JOINT_SCORING = {
    { "jointPointHit", "Multiplier", "point_hit", nil, "Scoring multiplier for hits on it (point_hit;\n" ..
        "classic 40, elbows and knees 0, ankles 10).", true },
    { "jointPointDm", "Dm score", "point_dm", nil, "Score for dismembering it (point_dm; classic\n" ..
        "5000, neck 15000, wrists 2000).", true },
    { "jointTrigScore", "Trig score", "trig_score", nil, "Score its trigger gives (trig_score).\n" ..
        "MGE doesn't edit the trigger itself.", true },
}

---Link row: the one selected joint's two bodies as a draft; a side's button picks it (next map, extras list or world
---click on a body); nothing changes until Update. A re-wired classic joint's untouched draft: Classic puts it back.
---Align row: the selected joints onto the line between their bodies
---@param holder UIElement
local function linkRows(holder)
    local L = MGE.PartList
    local d = L.linkDraftFor()
    local restores = L.linkRestores()
    Rows.linkRow(holder, {
        ends = {
            { label = d and tostring(d.a or "-") or "-", value = "a" },
            { label = d and tostring(d.b or "-") or "-", value = "b" },
        },
        action = restores and "Classic" or "Update",
        picking = L.picking() and L.linkPick or nil,
        changed = L.linkChanged(),
        pick = L.toggleLinkPick,
        write = L.updateLink,
        help = "The selected joint's two bodies. Click one,\nthen a body on the map or in the world (the\n" ..
            "map: lit stays, faint gets replaced). Nothing\nchanges until Update. A re-wired classic\n" ..
            "joint: Classic puts it back.",
        actionHelp = restores and "Back to its classic bodies (Mirror: the twin too).\nOne undo step."
            or "Writes the link (Mirror: the twin joint's too,\nwith the twin bodies). One undo step.",
    })
    Rows.alignRow(holder, L.alignSelected,
        "The selected joints onto the line between\ntheir two bodies. Start / End: the first's /\n" ..
        "second's center. In / Out: their surfaces facing\neach other. Mid: between those. Mirror:\n" ..
        "twins too, by their own bodies. One undo step.")
end

---Pos, Radius, Link, Align
---@param holder UIElement
---@param joints PartItem[]
local function jointPlace(holder, joints)
    jointLabels.move = posRow(holder, "jointPartPos", joints, BodyParts.jointPlaced, function(fn)
        editJoints(function(section, names, mirrorX) BodyParts.transformJoints(section, names, fn, mirrorX) end)
    end, "Center of the selected joints in the player's\nlayout (as the mod file).")
    highlightJointLabels()

    numberRows(holder, joints, JOINT_RADIUS, jointNumber, writeJointNumber, jointText)
    linkRows(holder)
end

---Axis, Range, Strength, Velocity (Mirror: twins get the same lines, as the classic body's twins have them)
---@param holder UIElement
---@param joints PartItem[]
local function jointMotor(holder, joints)
    local any = #joints > 0
    -- Axis / Range: shared per number ("mixed"); a typed number set on all (each keeps its other numbers)
    local function lineRow(input, label, key, count, read, help)
        inwuts[input] = createInputRow(label, holder, function(_, i)
            local typed = readInputs(inwuts[input], i)[i]
            if not typed or not any then return end
            editJoints(function(section, names, mirrorX)
                for _, n in ipairs(names) do
                    local v = read(section, n) or { 0, 0, 0 }
                    v[i] = typed
                    BodyParts.setJointLine(section, { n }, key, MGE.FileHandler.formatNumbers(unpack(v, 1, count)),
                        mirrorX ~= nil)
                end
            end)
        end, Rows.sharedHints(joints, count, function(j) return read(j.section, j.name) end, hint), help)
    end
    lineRow("jointPartAxis", "Axis", "axis", 3, function(section, n) return BodyParts.vector(section, "joint", n, "axis") end,
        "The hinge's axis in the player's layout.\nSet on all selected.")
    lineRow("jointPartRange", "Range", "range", 2, BodyParts.range,
        "How far it bends: its two limits as the mod\nwrites them (classic elbow 2.3, 0.05).\nSet on all selected.")
    numberRows(holder, joints, JOINT_MOTOR, jointNumber, writeJointNumber, jointText)
end

---------------------------------------------------------------------------------------------------- pages

-- at most PANEL_ROWS rows: every header and the open group's (6 at most)
---@type RowGroup[]
local BODY_GROUPS = {
    { id = "transform", label = "Transform", contents = "Pos, Rot, Scale, Grip size, Shape, Color", build = bodyTransform },
    { id = "physics", label = "Physics", contents = "Density, Friction, Bounce, Hardness, Flags",
        build = function(holder, parts)
            numberRows(holder, parts, BODY_PHYSICS, bodyNumber, writeBodyNumber, bodyText)
            flagRow(holder, parts)
        end },
    { id = "thrust", label = "Thrust", contents = "Frames, Direction, Axes", build = bodyThrust },
    { id = "scoring", label = "Scoring", contents = "Multiplier, Trig score, Score once",
        build = function(holder, parts)
            numberRows(holder, parts, BODY_SCORING, bodyNumber, writeBodyNumber, bodyText)
            onceRow(holder, parts, bodyNumber, writeBodyNumber)
        end },
}
---@type RowGroup[]
local JOINT_GROUPS = {
    { id = "place", label = "Place", contents = "Pos, Radius, Link, Align", build = jointPlace },
    { id = "motor", label = "Motor", contents = "Axis, Range, Strength, Velocity", build = jointMotor },
    { id = "physics", label = "Physics", contents = "Friction, Bounce, Hardness,\nDismember, Fracture",
        build = function(holder, joints)
            numberRows(holder, joints, JOINT_PHYSICS, jointNumber, writeJointNumber, jointText)
        end },
    { id = "scoring", label = "Scoring", contents = "Multiplier, Dm score, Trig score, Score once",
        build = function(holder, joints)
            numberRows(holder, joints, JOINT_SCORING, jointNumber, writeJointNumber, jointText)
            onceRow(holder, joints, jointNumber, writeJointNumber)
        end },
}

-- each page's input lists: typed text is kept over a rebuild
local BODY_INPUTS = { "partPos", "partRot", "partSides", "partGrip", "partColor", "partThrustFrames",
    "partThrustDir" }
local JOINT_INPUTS = { "jointPartPos", "jointPartAxis", "jointPartRange" }
for _, set in ipairs({ { BODY_INPUTS, { BODY_PHYSICS, BODY_SCORING } },
    { JOINT_INPUTS, { JOINT_RADIUS, JOINT_MOTOR, JOINT_PHYSICS, JOINT_SCORING } } }) do
    for _, rows in ipairs(set[2]) do
        for _, row in ipairs(rows) do set[1][#set[1] + 1] = row[1] end
    end
end

---@param holder UIElement
---@param tab "parts"|"partsJoints"
---@param kind "body"|"joint"
---@param groups RowGroup[]
---@param inputs string[]
local function buildPage(holder, tab, kind, groups, inputs)
    Rows.begin()
    for _, name in ipairs(inputs) do inwuts[name] = {} end -- closed groups have none
    local L = MGE.PartList
    Rows.groups(holder, groups, L.openGroup[tab], function(id) L.toggleGroup(tab, id) end, selectedParts(kind))
end

local REBUILT = {}
for _, list in ipairs({ BODY_INPUTS, JOINT_INPUTS }) do
    for _, name in ipairs(list) do REBUILT[#REBUILT + 1] = name end
end

---@type EditorPanelModule
return {
    blocks = {
        { name = "parts", panel = "parts", row = 0, rows = Widgets.PANEL_ROWS,
            build = function(holder) buildPage(holder, "parts", "body", BODY_GROUPS, BODY_INPUTS) end },
        { name = "partsJoints", panel = "partsJoints", row = 0, rows = Widgets.PANEL_ROWS,
            build = function(holder) buildPage(holder, "partsJoints", "joint", JOINT_GROUPS, JOINT_INPUTS) end },
    },
    inputs = { rebuilt = REBUILT },
}
