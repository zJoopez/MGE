-- Parts panels, laid out like the object panels: Parts (Pos, Rot, Sides, Density for Mass, Shape) and
-- Advanced (Friction, Bounce, Hardness, Flag, Hit points, Name) act on the selected bodies' lines; Joints (Pos,
-- Axis, Range, Strength, Velocity, Radius, Name) and Link (Link, Align, scoring and contact values) on the
-- selected joints'. Player frame (as the mod file has them); Mirror adds the twins (ui/part_list.lua). Placeholders:
-- the value the selection shares, "mixed" where it differs; a typed one is set on all. Every edit is one undo step
-- and a reload
local Rows = MGE.EditorRows
local inwuts = Rows.inputs
local readInputs = Rows.readInputs
local createInputRow = Rows.createInputRow
local BodyParts = MGE.BodyParts
local Widgets = MGE.Widgets

local NOT_SET = { "-", "-", "-" }

---A placeholder showing up to 4 decimals, trailing zeros dropped (float noise like 0.059999999 or 0.00000842
---reads 0.06 and 0; small body values like 0.0274 stay readable). The exact value stays for wheel steps
---@param v number
---@return { text: string, value: number }
local function hint(v)
    local s = (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
    if s == "-0" then s = "0" end
    return { text = s, value = v }
end

-- Gizmo rows (Pos, Rot, Sides) as the Player tab's: 2 decimals (plain numbers: the rows' own format), Rot in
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
---@param kind "body"|"joint"? default body
---@return { player: integer, name: string, section: BodySection }[]
local function selectedParts(kind)
    local sections, out = {}, {}
    for _, part in ipairs(MGE.PartList.selected(kind or "body")) do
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
---@param items { section: BodySection, name: string }[]
---@param rows { [1]: string, [2]: string, [3]: string, [4]: number?, [5]: string, [6]: boolean? }[] input name,
---label, line, smallest value (nil: any), help, whole numbers
---@param read fun(item: table, key: string): number?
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

---@param it { section: BodySection, name: string }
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

---@param it { section: BodySection, name: string }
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

-- Pos / Rot / Sides (Parts) and Pos (Joints) names, lit for the active gizmo tool
local partLabels, highlightPartLabels = Rows.gizmoLabels()
local jointLabels, highlightJointLabels = Rows.gizmoLabels()

---Parts tab: Pos / Rot / Sides / Density / Shape
---@param holder UIElement
local function buildParts(holder)
    Rows.begin()
    local parts = selectedParts()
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

    -- Rot / Sides: the shared value per axis ("mixed"); a typed axis is set on all of them
    ---@return UIElement? label the row's name
    local function setAxisRow(label, key, help, opts)
        local name = key == "rot" and "partRot" or "partSides"
        local shown = Rows.sharedHints(parts, 3, function(p)
                return BodyParts.vector(p.section, "body", p.name, key) or (key == "rot" and { 0, 0, 0 } or nil)
            end,
            key == "rot" and degreeHint or function(v) return { text = gizmoText(v), value = v } end,
            key == "rot" and { "0", "0", "0" } or NOT_SET)
        local inputs, _, labelButton = createInputRow(label, holder, function(_, i)
            local typed = readInputs(inwuts[name], i)[i]
            if not typed or not any or (key == "sides" and typed <= 0) then return end
            editSelected(function(section, player, names, mirrorX)
                BodyParts.transform(section, player, names, { [key] = function(v)
                    local q = { v[1], v[2], v[3] }
                    q[i] = typed
                    return q
                end }, mirrorX)
            end)
        end, shown, help, nil, opts)
        inwuts[name] = inputs
        return labelButton
    end
    partLabels.rotate = setAxisRow("Rot", "rot", "Rotation in degrees, set on all selected.", { angle = true })
    partLabels.scale = setAxisRow("Sides", "sides",
        "Size, set on all: box X Y Z, sphere X radius,\npill X radius Y length.")
    highlightPartLabels()

    numberRows(holder, parts, {
        { "partDensity", "Density", "density", 0.0001, "Mass per size (classic 0.25)." },
    }, bodyNumber, writeBodyNumber)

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
        if skipped then MGE.say("the head stays a sphere (another shape crashes the game)") end
    end, "Sides are converted to keep about the same size.\nThe head stays a sphere.")
end

-- Advanced rows (bodies): input name, label, line, smallest value (nil: any), help, whole numbers
local BODY_ROWS = {
    { "partFriction", "Friction", "friction", nil, "Grip (classic 0.3)." },
    { "partBounce", "Bounce", "bounce", nil, "Bounciness (classic 0.1)." },
    { "partHardness", "Hardness", "hardness", 0, "Classic 1." },
    { "partFlag", "Flag", "flag", 0, "The line's number as the mod writes it\n(classic 0, hands 1).", true },
    { "partPointHit", "Hit points", "point_hit", nil, "Points for a hit on it (point_hit; classic\nhead 100, " ..
        "groin 90, breast 70, hands\nand feet 0, most others 20).", true },
}

---@param holder UIElement
local function buildAdvanced(holder)
    Rows.begin()
    numberRows(holder, selectedParts(), BODY_ROWS, bodyNumber, writeBodyNumber)
end

---Joints tab: Pos / Axis / Range / Strength / Velocity / Radius, the objects' joint order (player frame). Mirror:
---twins' pos mirrored, their other lines the same (as the classic body's twins have them)
---@param holder UIElement
local function buildJoints(holder)
    Rows.begin()
    local joints = selectedParts("joint")
    local any = #joints > 0
    local fmt = MGE.FileHandler.formatNumbers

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
    numberRows(holder, joints, {
        { "jointPartStrength", "Strength", "strength", 0, "Muscle strength (classic 1-4)." },
        { "jointPartVelocity", "Velocity", "velocity", 0, "Muscle speed (classic 5-60)." },
        { "jointPartRadius", "Radius", "radius", 0.0001, "Joint ball size (classic 0.11-0.18)." },
    }, jointNumber, writeJointNumber)
    highlightJointLabels()
end

---Name row: the one selected part's name; an extra limb's (5.78+) opens a rename prompt, the trash icon
---deletes the selected extra limbs
---@param holder UIElement
---@param kind "body"|"joint"
local function buildName(holder, kind)
    Rows.begin()
    local list = MGE.PartList.selected(kind)
    local one = #list == 1 and list[1] or nil
    local text = one and one.name or (#list > 1 and (#list .. " selected") or "-")
    Rows.createPickRow("Name", holder, "An extra limb's name: click to rename it.\nClassic parts keep their names." ..
        "\nTrash icon: delete the selected extra limbs.", text, function()
        if not one then
            MGE.say("select one extra limb to rename")
        elseif BodyParts.isClassic(kind, one.name) then
            MGE.say("classic parts keep their names")
        else
            MGE.PartList.renamePrompt(one)
        end
    end, function() MGE.PartList.deleteSelected() end, "Delete the selected extra limbs (Del)")
end

---Link and Align rows (Link tab). Link: the one selected joint's two bodies as a draft; a side's button picks it
---(next map, extras grid or world click on a body); nothing changes until Update. A re-wired classic joint's
---untouched draft: Classic puts it back. Align: the selected joints onto the line between their bodies
---@param holder UIElement
local function buildLink(holder)
    Rows.begin()
    local L = MGE.PartList
    local d = L.linkDraftFor()
    local restores = L.linkRestores()
    local buttons = Rows.createChoiceRow("Link", holder, {
        { label = d and tostring(d.a or "-") or "-", value = "a" },
        { label = d and tostring(d.b or "-") or "-", value = "b" },
        { label = restores and "Classic" or "Update", value = "update" },
    }, L.picking() and L.linkPick or nil, function(v)
        if v == "update" then L.updateLink() else L.toggleLinkPick(v) end
    end, "The selected joint's two bodies. Click one,\nthen a body on the map or in the world (the\n" ..
        "map shows bodies, lit: the draft's). Nothing\nchanges until Update. A re-wired classic\n" ..
        "joint: Classic puts it back.")
    Rows.setHighlighted(buttons[3], L.linkChanged())
    Widgets.popupBelow(buttons[3], restores and "Back to its classic bodies (Mirror: the twin too).\nOne undo step."
        or "Writes the link (Mirror: the twin joint's too,\nwith the twin bodies). One undo step.")

    local align = Rows.createChoiceRow("Align", holder, {
        { label = "Start", value = "start" },
        { label = "Center", value = "center" },
        { label = "End", value = "end" },
        { label = "Edge", value = "edge" },
    }, L.alignEdge and "edge" or nil, function(v)
        if v ~= "edge" then return L.alignSelected(v) end
        L.alignEdge = not L.alignEdge
        Rows.refreshBlocks({ "jointsLink" })
    end, "The selected joints onto the line between\ntheir two bodies: the first, the middle, the\n" ..
        "second. Edge lit: the bodies' surfaces facing\neach other, else their centers. Mirror: twins\n" ..
        "too, by their own bodies. One undo step.")
    Widgets.popupBelow(align[4], "Lit: on the bodies' surfaces. Off: their centers.")
end

-- Link tab's joint lines: scoring, then contact (the joint ball touching things)
local JOINT_ROWS = {
    { "jointDismember", "Dismember", "dm_threshold", nil, "The joint's own dismember threshold\n(dm_threshold; classic -1)." },
    { "jointFracture", "Fracture", "frac_threshold", nil, "The joint's own fracture threshold\n(frac_threshold; classic -1)." },
    { "jointPointHit", "Hit points", "point_hit", nil, "Points for a hit on it (point_hit; classic\n40, elbows " ..
        "and knees 0, ankles 10).", true },
    { "jointPointDm", "Dm points", "point_dm", nil, "Points for dismembering it (point_dm;\nclassic 5000, neck " ..
        "15000, wrists 2000).", true },
    { "jointFriction", "Friction", "friction", nil, "The joint ball's grip (classic 0.3)." },
    { "jointBounce", "Bounce", "bounce", nil, "The joint ball's bounciness (classic 0.1)." },
    { "jointHardness", "Hardness", "hardness", 0, "Classic 1." },
}

---@param holder UIElement
local function buildJointLines(holder)
    Rows.begin()
    numberRows(holder, selectedParts("joint"), JOINT_ROWS, jointNumber, writeJointNumber)
end

local REBUILT = { "partPos", "partRot", "partSides", "jointPartPos", "jointPartAxis", "jointPartRange" }
for _, rows in ipairs({ BODY_ROWS, JOINT_ROWS, { { "partDensity" }, { "jointPartStrength" }, { "jointPartVelocity" },
    { "jointPartRadius" } } }) do
    for _, row in ipairs(rows) do REBUILT[#REBUILT + 1] = row[1] end
end

---@type EditorPanelModule
return {
    blocks = {
        { name = "parts", build = buildParts, panel = "parts", row = 0, rows = 5 },
        { name = "partsAdvanced", build = buildAdvanced, panel = "partsAdvanced", row = 0, rows = #BODY_ROWS },
        { name = "partsName", build = function(holder) buildName(holder, "body") end, panel = "partsAdvanced",
            row = #BODY_ROWS, rows = 1 },
        { name = "partsJoints", build = buildJoints, panel = "partsJoints", row = 0, rows = 6 },
        { name = "jointsName", build = function(holder) buildName(holder, "joint") end, panel = "partsJoints",
            row = 6, rows = 1 },
        { name = "jointsLink", build = buildLink, panel = "partsLink", row = 0, rows = 2 },
        { name = "jointsLines", build = buildJointLines, panel = "partsLink", row = 2, rows = #JOINT_ROWS },
    },
    inputs = { rebuilt = REBUILT },
}
