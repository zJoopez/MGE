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

---A placeholder showing up to 4 decimals, trailing zeros dropped (float noise like 0.059999999 or 0.00000842
---reads 0.06 and 0; small body values like 0.0274 stay readable). The exact value stays for wheel steps
---@param v number
---@return { text: string, value: number }
local function hint(v)
    local s = (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
    if s == "-0" then s = "0" end
    return { text = s, value = v }
end

-- Gizmo rows (Pos, Rot, Scale) as the Player tab's: 2 decimals (plain numbers: the rows' own format), Rot in
-- whole degrees. The exact values stay for wheel steps

---@param values number[]
---@return number[]
local function gizmoHints(values) return { values[1], values[2], values[3] } end

---@param v number degrees
---@return { text: string, value: number }
local function degreeHint(v)
    local whole = math.floor(v + 0.5)
    return { text = tostring(whole == 0 and 0 or whole), value = v } -- no "-0"
end

---@param v number
---@return string
local function gizmoText(v)
    local s = string.format("%.2f", v)
    return s == "-0.00" and "0.00" or s
end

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

---One-number rows: placeholder the shared value ("mixed"), a typed one set on all selected
---@param holder UIElement
---@param items PartItem[]
---@param rows { [1]: string, [2]: string, [3]: string, [4]: number?, [5]: string, [6]: boolean? }[] input name,
---label, line, smallest value (nil: any), help, whole numbers
---@param read fun(item: PartItem, key: string): number?
---@param write fun(key: string, value: number)
local function numberRows(holder, items, rows, read, write)
    for _, row in ipairs(rows) do
        local name, key, min, whole = row[1], row[3], row[4], row[6]
        inwuts[name] = createInputRow(row[2], holder, function()
            local typed = readInputs(inwuts[name], 1)[1]
            if not typed or #items == 0 or (min and typed < min) then return end
            write(key, whole and math.floor(typed + 0.5) or typed)
        end, Rows.sharedHints(items, 1, function(it) return read(it, key) end, hint), row[5] .. "\nSet on all selected.",
            nil, whole and { whole = true } or nil)
    end
end

---@param it PartItem
---@param key string
---@return number?
local function bodyNumber(it, key) return BodyParts.number(it.section, it.name, key) end

---@param key string
---@param value number
local function writeBodyNumber(key, value)
    editSelected(function(section, _, names, mirrorX)
        BodyParts.setNumber(section, names, key, value, mirrorX ~= nil)
    end)
end

---@param it PartItem
---@param key string
---@return number?
local function jointNumber(it, key) return BodyParts.jointNumber(it.section, it.name, key) end

---@param key string
---@param value number
local function writeJointNumber(key, value)
    editJoints(function(section, names, mirrorX)
        BodyParts.setJointLine(section, names, key, MGE.FileHandler.formatNumber(value), mirrorX ~= nil)
    end)
end

---Score once (trig_score_once) as Off / On, lit when the selection shares one
---@param holder UIElement
---@param items PartItem[]
---@param read fun(item: PartItem, key: string): number?
---@param write fun(key: string, value: number)
local function onceRow(holder, items, read, write)
    local once = nil
    for i, it in ipairs(items) do
        local v = read(it, "trig_score_once")
        if i == 1 then once = v elseif v ~= once then once = nil end
    end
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

---The flag's bits, lit when every selected body has one; a click clears it then, else sets it on all
---@param holder UIElement
---@param parts PartItem[]
local function flagRow(holder, parts)
    local toggles = {}
    for _, entry in ipairs(BodyParts.FLAG_BITS) do
        local label, bit = entry[1], entry[2]
        local all = #parts > 0
        for _, it in ipairs(parts) do
            all = all and BodyParts.hasFlag(BodyParts.number(it.section, it.name, "flag") or 0, bit)
        end
        toggles[#toggles + 1] = { label = label, active = all, onClick = function()
            if #parts == 0 then return end
            editSelected(function(section, _, names, mirrorX)
                BodyParts.setFlag(section, names, bit, not all, mirrorX ~= nil)
            end)
        end }
    end
    Rows.createToggleButtonRow("Flags", holder, toggles, "Lit when every selected body has it.\n" ..
        "No DQ: touching the ground doesn't\ndisqualify. Hands keep their grip bit.")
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

---Pos, Rot, Scale, Grip size, Shape
---@param holder UIElement
---@param parts PartItem[]
local function bodyTransform(holder, parts)
    local any = #parts > 0
    -- Pos: the selection's center (player frame); a typed axis moves them all by the difference
    local center = { 0, 0, 0 }
    for _, p in ipairs(parts) do
        local v = BodyParts.placed(p.section, p.name) or { 0, 0, 0 }
        for k = 1, 3 do center[k] = center[k] + v[k] / #parts end
    end
    local _
    inwuts.partPos, _, partLabels.move = createInputRow("Pos", holder, function(_, i)
        local typed = readInputs(inwuts.partPos, i)[i]
        if not typed or not any then return end
        local delta = typed - center[i]
        editSelected(function(section, player, names, mirrorX)
            BodyParts.transform(section, player, names, { pos = function(p)
                local q = { p[1], p[2], p[3] }
                q[i] = q[i] + delta
                return q
            end }, mirrorX)
        end)
    end, any and gizmoHints(center) or NOT_SET,
        "Center of the selected parts in the player's\nlayout (as the mod file). Joints between two\nselected parts move too.")

    -- Rot: the shared value per axis ("mixed"); a typed axis is set on all of them
    inwuts.partRot, _, partLabels.rotate = createInputRow("Rot", holder, function(_, i)
        local typed = readInputs(inwuts.partRot, i)[i]
        if not typed or not any then return end
        editSelected(function(section, player, names, mirrorX)
            BodyParts.transform(section, player, names, { rot = function(v)
                local q = { v[1], v[2], v[3] }
                q[i] = typed
                return q
            end }, mirrorX)
        end)
    end, Rows.sharedHints(parts, 3, function(p)
        return BodyParts.vector(p.section, "body", p.name, "rot") or { 0, 0, 0 }
    end, degreeHint, { "0", "0", "0" }), "Rotation in degrees, set on all selected.", nil, { angle = true })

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
    end, function(v) return { text = gizmoText(v), value = v } end, NOT_SET),
        "Each part's size along its own axes, set on all\n(as objects' Scale: a sphere takes any axis).")
    highlightPartLabels()
    gripRow(holder, parts)

    -- Shape: lit when the selection shares one
    local shared = nil
    for i, p in ipairs(parts) do
        local s = BodyParts.shape(p.section, p.name)
        if i == 1 then shared = s elseif s ~= shared then shared = nil end
    end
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

---Frames, Direction, Axes; bodies without thrust show the defaults
---@param holder UIElement
---@param parts PartItem[]
local function bodyThrust(holder, parts)
    local function shownThrust(it) return thrustOf(it) or Thrust.DEFAULT end
    inwuts.partThrustFrames = createInputRow("Frames", holder, function()
        local typed = readInputs(inwuts.partThrustFrames, 1)[1]
        if not typed or #parts == 0 then return end
        editThrust(function(thrust)
            thrust.frames = math.max(1, math.floor(typed + 0.5)) -- 0 would never fire
            return thrust
        end)
    end, Rows.sharedHints(parts, 1, function(it) return shownThrust(it).frames end, hint, { "1" }),
        "Pushes every N frames, 1: every frame.", nil, { whole = true })
    inwuts.partThrustDir = createInputRow("Direction", holder, function(_, i)
        local typed = readInputs(inwuts.partThrustDir, i)[i]
        if not typed or #parts == 0 then return end
        editThrust(function(thrust)
            thrust.dir[i] = typed
            return thrust
        end)
    end, Rows.sharedHints(parts, 3, function(it) return shownThrust(it).dir end, hint, { "0", "0", "0" }),
        "Push along the axes below. Turns thrust on if\nit's off. Mirror: the twin's x reversed.")

    local current = nil
    for i, it in ipairs(parts) do
        local thrust = thrustOf(it)
        local v = thrust and thrust.space or "off"
        if i == 1 then current = v elseif v ~= current then current = nil end
    end
    Rows.createChoiceRow("Axes", holder,
        { { label = "Off", value = "off" }, { label = "World", value = 0 }, { label = "Body", value = 1 } }, current,
        function(space)
            if #parts == 0 then return end
            editThrust(function(thrust)
                if space == "off" then return nil end
                thrust.space = space
                return thrust
            end)
        end, "Off: no thrust. World: world axes.\nBody: turns with the body.")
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
    Rows.alignRow(holder, L.alignEdge, L.alignSelected, function()
        L.alignEdge = not L.alignEdge
        Rows.refreshBlocks({ "partsJoints" })
    end, "The selected joints onto the line between\ntheir two bodies: the first, the middle, the\n" ..
        "second. Edge lit: the bodies' surfaces facing\neach other, else their centers. Mirror: twins\n" ..
        "too, by their own bodies. One undo step.")
end

---Pos, Radius, Link, Align
---@param holder UIElement
---@param joints PartItem[]
local function jointPlace(holder, joints)
    local any = #joints > 0
    local center = { 0, 0, 0 }
    for _, j in ipairs(joints) do
        local v = BodyParts.jointPlaced(j.section, j.name) or { 0, 0, 0 }
        for k = 1, 3 do center[k] = center[k] + v[k] / #joints end
    end
    local _
    inwuts.jointPartPos, _, jointLabels.move = createInputRow("Pos", holder, function(_, i)
        local typed = readInputs(inwuts.jointPartPos, i)[i]
        if not typed or not any then return end
        local delta = typed - center[i]
        editJoints(function(section, names, mirrorX)
            BodyParts.transformJoints(section, names, function(p)
                local q = { p[1], p[2], p[3] }
                q[i] = q[i] + delta
                return q
            end, mirrorX)
        end)
    end, any and gizmoHints(center) or NOT_SET, "Center of the selected joints in the player's\nlayout (as the mod file).")
    highlightJointLabels()

    numberRows(holder, joints, JOINT_RADIUS, jointNumber, writeJointNumber)
    linkRows(holder)
end

---Axis, Range, Strength, Velocity (Mirror: twins get the same lines, as the classic body's twins have them)
---@param holder UIElement
---@param joints PartItem[]
local function jointMotor(holder, joints)
    local any = #joints > 0
    local fmt = MGE.FileHandler.formatNumbers
    -- Axis / Range: shared per number ("mixed"); a typed number set on all (each keeps its other numbers)
    inwuts.jointPartAxis = createInputRow("Axis", holder, function(_, i)
        local typed = readInputs(inwuts.jointPartAxis, i)[i]
        if not typed or not any then return end
        editJoints(function(section, names, mirrorX)
            for _, n in ipairs(names) do
                local a = BodyParts.vector(section, "joint", n, "axis") or { 0, 0, 0 }
                a[i] = typed
                BodyParts.setJointLine(section, { n }, "axis", fmt(a[1], a[2], a[3]), mirrorX ~= nil)
            end
        end)
    end, Rows.sharedHints(joints, 3, function(j) return BodyParts.vector(j.section, "joint", j.name, "axis") end, hint),
        "The hinge's axis in the player's layout.\nSet on all selected.")
    inwuts.jointPartRange = createInputRow("Range", holder, function(_, i)
        local typed = readInputs(inwuts.jointPartRange, i)[i]
        if not typed or not any then return end
        editJoints(function(section, names, mirrorX)
            for _, n in ipairs(names) do
                local r = BodyParts.range(section, n) or { 0, 0 }
                r[i] = typed
                BodyParts.setJointLine(section, { n }, "range", fmt(r[1], r[2]), mirrorX ~= nil)
            end
        end)
    end, Rows.sharedHints(joints, 2, function(j) return BodyParts.range(j.section, j.name) end, hint),
        "How far it bends: its two limits as the mod\nwrites them (classic elbow 2.3, 0.05).\nSet on all selected.")
    numberRows(holder, joints, JOINT_MOTOR, jointNumber, writeJointNumber)
end

---------------------------------------------------------------------------------------------------- pages

-- at most PANEL_ROWS rows: every header and the open group's (5 at most)
---@type RowGroup[]
local BODY_GROUPS = {
    { id = "transform", label = "Transform", contents = "Pos, Rot, Scale, Grip size, Shape", build = bodyTransform },
    { id = "physics", label = "Physics", contents = "Density, Friction, Bounce, Hardness, Flags",
        build = function(holder, parts)
            numberRows(holder, parts, BODY_PHYSICS, bodyNumber, writeBodyNumber)
            flagRow(holder, parts)
        end },
    { id = "thrust", label = "Thrust", contents = "Frames, Direction, Axes", build = bodyThrust },
    { id = "scoring", label = "Scoring", contents = "Multiplier, Trig score, Score once",
        build = function(holder, parts)
            numberRows(holder, parts, BODY_SCORING, bodyNumber, writeBodyNumber)
            onceRow(holder, parts, bodyNumber, writeBodyNumber)
        end },
}
---@type RowGroup[]
local JOINT_GROUPS = {
    { id = "place", label = "Place", contents = "Pos, Radius, Link, Align", build = jointPlace },
    { id = "motor", label = "Motor", contents = "Axis, Range, Strength, Velocity", build = jointMotor },
    { id = "physics", label = "Physics", contents = "Friction, Bounce, Hardness,\nDismember, Fracture",
        build = function(holder, joints) numberRows(holder, joints, JOINT_PHYSICS, jointNumber, writeJointNumber) end },
    { id = "scoring", label = "Scoring", contents = "Multiplier, Dm score, Trig score, Score once",
        build = function(holder, joints)
            numberRows(holder, joints, JOINT_SCORING, jointNumber, writeJointNumber)
            onceRow(holder, joints, jointNumber, writeJointNumber)
        end },
}

-- each page's input lists: typed text is kept over a rebuild
local BODY_INPUTS = { "partPos", "partRot", "partSides", "partGrip", "partThrustFrames", "partThrustDir" }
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
