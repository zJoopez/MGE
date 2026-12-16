-- Joints page (Objects list): env joints of the selected slots in collapsible groups. Place: Pos, Link, Align.
-- Motor: Axis, Range, Strength, Velocity. Other: Type, Visible. Each value applies to every selected joint in one
-- undo step and a reload (no live setters). Pos without a line ("none") means the game locks the objects together; a
-- typed value or Align makes a hinge. Axis is world-space and its length matters (0 0 90 is unstable).
-- Placeholders: "mixed" when joints differ, DEFAULTS for missing lines

local Rows = MGE.EditorRows
local Joints = MGE.Joints
local inwuts = Rows.inputs

local INPUT_LISTS = { "jointPos", "jointAxis", "jointRange", "jointStrength", "jointVelocity", "jointType" }

-- the draft or the picked side changed: the list (objects while picking) and the Link row
Joints.onDraftChanged = function() MGE.Main.updateWindow() end

---@return FileParserEnvObjJoint[] read at apply time: reloads replace the joint tables
local function selectedJoints()
    return MGE.Main.selectedJointList()
end

-- values for missing lines: the game modmaker's (and nearly every mod's); env joints have no getters
local DEFAULTS = { axis = "0 0 0", range = "0 0", strength = "0", velocity = "0", visible = "0", jointtype = "0" }

---@param joint FileParserEnvObjJoint|FileParserEnvObj
---@param key string
---@return string? the line's value, or its default (nil for pos: no default anchor)
local function valueOf(joint, key)
    return joint.props[key] or DEFAULTS[key]
end

---Placeholders for a `count`-number prop: the shared numbers, "mixed" where they differ (Rows.sharedHints)
---@param joints FileParserEnvObjJoint[]
---@param key string
---@param count integer
---@return InputPlaceholder[]
local function hintsOf(joints, key, count)
    return Rows.sharedHints(joints, count, function(joint)
        local value = valueOf(joint, key)
        return value and Joints.parseNumbers(value, count) or nil
    end, Rows.numberHint)
end

---A row of one prop's numbers; each field sets its number on every selected joint
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
---@param label string
---@param name string inwuts list
---@param key string prop
---@param count integer numbers in the prop
---@param help string
local function numberRow(holder, joints, label, name, key, count, help)
    inwuts[name] = Rows.createInputRow(label, holder, function(inputs, index)
        local value = tonumber(inputs[index].textfieldstr[1])
        if value then Joints.setComponent(selectedJoints(), key, index, count, value) end
    end, hintsOf(joints, key, count), help)
end

-- one-number rows (Rows.numberRows, as the other editors'); decimals: the lines' usual ones in mod files
local MOTOR_ROWS = {
    { "jointStrength", "Strength", "strength", nil, "The joint's strength (its motor force)." },
    { "jointVelocity", "Velocity", "velocity", nil, "The joint's motor velocity." },
}
local DECIMALS = { strength = 2, velocity = 2 }

---Strength, Velocity: shown as the line writes it (else the default in its usual decimals), written keeping them
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
local function buildMotorNumbers(holder, joints)
    local FileHandler = MGE.FileHandler
    Rows.numberRows(holder, joints, MOTOR_ROWS, function(joint, key)
        return tonumber((valueOf(joint, key) or ""):match("^%s*(%S+)"))
    end, function(key, value)
        Joints.setProps(selectedJoints(), key, function(joint)
            return FileHandler.formatPrecise(value, DECIMALS[key], joint.props[key])
        end)
    end, function(joint, key)
        local line = (joint.props[key] or ""):match("^%s*(%S+)")
        if tonumber(line) then return line end
        local v = tonumber(DEFAULTS[key])
        return v and FileHandler.formatPrecise(v, DECIMALS[key])
    end)
end

---Sets a whole prop to one value on the selected joints
---@param key string
---@param value string
local function setAll(key, value)
    Joints.setProps(selectedJoints(), key, function() return value end)
end

---------------------------------------------------------------------------------------------------- place

---Pos row: the anchors' center; a typed axis moves them together
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
local function buildPos(holder, joints)
    -- only locked joints: "none", the wheel steps from their objects' midpoint
    local target = Joints.target(joints)
    local hints = target and target.pivot() ---@type InputPlaceholder[]?
    if not hints then
        local sum, n = { 0, 0, 0 }, 0
        for _, joint in ipairs(joints) do
            local m = Joints.jointMidpoint(joint)
            if m then
                for k = 1, 3 do sum[k] = sum[k] + m[k] end
                n = n + 1
            end
        end
        hints = {}
        for k = 1, 3 do hints[k] = { text = "none", value = n > 0 and sum[k] / n or nil } end
    end
    inwuts.jointPos = Rows.createInputRow("Pos", holder, function(inputs, index)
        local value = tonumber(inputs[index].textfieldstr[1])
        if value then Joints.setPosAxis(selectedJoints(), index, value) end
    end, hints,
        "The point it turns around (world coordinates).\n" ..
        "None: the game locks the two objects together,\n" ..
        "a typed value makes it a hinge there.")
end

---The selected slots in id order (Create / Update links all of them)
---@return integer[]
local function selectedSlots()
    local slots = {}
    for id in pairs(MGE.Main.selectedJoints) do table.insert(slots, id) end
    table.sort(slots)
    return slots
end

---@param slots integer[]
---@return boolean any of them is a joint already (the button reads Update, not Create)
local function anyJoint(slots)
    for _, id in ipairs(slots) do
        if Joints.find(id) then return true end
    end
    return false
end

---Create with nothing picked in an empty slot: two new default objects joined there
---@param slot integer
---@param draft JointDraft
---@return boolean
local function makesPair(slot, draft)
    return not Joints.find(slot) and not draft.obj1 and not draft.obj2
end

---"3 and 5", the picked objects of a draft or a joint
---@param a integer?
---@param b integer?
---@return string
local function pairText(a, b)
    return tostring(a or "-") .. " and " .. tostring(b or "-")
end

---What Create / Update would do, for its popup
---@param slot integer
---@param slots integer[] the selected slots
---@return string
local function statusText(slot, slots)
    local draft, state = Joints.draftFor(slot), Joints.draftState(slot, slots)
    local many = #slots > 1
    local joint = Joints.find(slot)
    local pair = pairText(draft.obj1, draft.obj2)
    if makesPair(slot, draft) then
        return "Nothing picked: two new default objects side\nby side, joined, in front of the camera"
    elseif (state == "new" or state == "changed") and many then
        return "Links all " .. #slots .. " joints to objects " .. pair
    elseif state == "new" then
        return "Joint " .. slot .. ": joins objects " .. pair
    elseif state == "changed" and joint then
        return "Joint " .. slot .. ": links " .. pair .. " (now " .. pairText(joint.obj1, joint.obj2) .. ")"
    elseif state == "unchanged" then
        return (many and "All of them link objects " or "Joint " .. slot .. " links objects ") .. pair
    end
    return "Pick 2 objects"
end

---Create / Update: links the selected slots to the draft, or with nothing picked in an empty slot makes two joined
---default objects
---@param slot integer
local function commit(slot)
    local slots = selectedSlots()
    local state = Joints.draftState(slot, slots)
    if makesPair(slot, Joints.draftFor(slot)) then
        if MGE.Assets.newPair(slot) then Joints.resetDraft() end
    elseif state == "incomplete" then
        MGE.say("pick 2 objects first")
    elseif state == "unchanged" then
        MGE.say((#slots > 1 and "the selected joints already link" or "joint " .. slot .. " already links")
            .. " those objects")
    elseif Joints.commitDraft(slot, slots) then
        MGE.Main.followJoints()
    end
    MGE.Main.updateWindow()
end

---@param holder UIElement
local function buildLink(holder)
    local slot, slots = MGE.Main.selectedSlot(), selectedSlots()
    local draft, state = Joints.draftFor(slot), Joints.draftState(slot, slots)
    ---@param objId integer?
    local function name(objId) return objId and "Obj " .. objId or "-" end
    Rows.linkRow(holder, {
        ends = { { label = name(draft.obj1), value = "obj1" }, { label = name(draft.obj2), value = "obj2" } },
        action = anyJoint(slots) and "Update" or "Create",
        picking = Joints.linkPick,
        changed = state == "new" or state == "changed" or makesPair(slot, draft),
        pick = Joints.togglePick,
        write = function()
            Joints.linkPick = nil
            commit(slot)
        end,
        help = "The joint's two objects. Click one, then an\nobject in the world or the list (lit: the\n" ..
            "draft's). Nothing changes until Create /\nUpdate, which links every selected slot.",
        actionHelp = statusText(slot, slots),
    })
end

---@param holder UIElement
local function buildAlign(holder)
    Rows.alignRow(holder, function(where) Joints.alignAnchors(selectedJoints(), where) end,
        "The selected joints' Pos onto the line between\ntheir two objects. Start / End: the first's /\n" ..
        "second's center. In / Out: their surfaces facing\neach other. Mid: between those. One undo step.")
end

---------------------------------------------------------------------------------------------------- other

---Type row: jointtype, a whole number
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
local function buildType(holder, joints)
    local hint = Rows.sharedChoice(joints, function(joint) return valueOf(joint, "jointtype") end) or "-"
    inwuts.jointType = Rows.createInputRow("Type", holder, function(inputs)
        local value = tonumber(inputs[1].textfieldstr[1])
        if value then setAll("jointtype", tostring(math.floor(value))) end
    end, { hint }, "The jointtype line, a number (most mods write 0).", nil, { whole = true })
end

---Visible row
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
local function buildVisible(holder, joints)
    local visible = Rows.sharedChoice(joints, function(joint) return valueOf(joint, "visible") end)
    Rows.createChoiceRow("Visible", holder, {
        { label = "Visible", value = "1" },
        { label = "Hidden", value = "0" },
    }, visible, function(value) setAll("visible", value) end,
        "The visible line, lit when all selected joints\nhave it. Without the line: hidden.")
end

---Helper row: a hidden ball holds angles the game can't (utils/joint_balls.lua)
---@param holder UIElement
---@param joints FileParserEnvObjJoint[]
local function buildHelper(holder, joints)
    local Balls, ModData = MGE.JointBalls, MGE.ModData
    local isStatic = ModData.isStatic
    local open, reason = {}, nil
    for _, joint in ipairs(joints) do
        local a, b = Joints.objectById(joint.obj1), Joints.objectById(joint.obj2)
        local why = a and b and Balls.offReason(joint, isStatic(a, true), isStatic(b, true)) or nil
        if why then reason = reason or why else open[#open + 1] = joint end
    end
    local off = not open[1] and reason or nil
    local status = ""
    if #open == 1 and Balls.helper(open[1]) then
        local plan = Balls.plan(ModData.parsed) or { of = {}, short = {} }
        local short = false
        for _, joint in ipairs(plan.short) do short = short or joint == open[1] end
        status = plan.of[open[1]] and "\nNow: in use." or short and "\nNow: no free object or joint left."
            or "\nNow: not needed at this angle."
    end
    Rows.createChoiceRow("Helper", holder, {
        { label = "Off", value = "0", off = off },
        { label = "On", value = "1", off = off },
    }, Rows.sharedChoice(open, function(joint) return Balls.helper(joint) and "1" or "0" end), function(value)
        local changed = false
        for _, joint in ipairs(open) do changed = Balls.setHelper(joint, value == "1") or changed end
        if changed then
            MGE.History.commit()
            MGE.apply()
        end
    end, "On: a hidden ball holds angles the game can't,\ntaking 1 object and 1 joint while needed. For a\n" ..
        "turned joint that pulls its objects straight." .. status)
end

---------------------------------------------------------------------------------------------------- the page

---Value groups need a joint: an empty slot says where to make one
---@param build fun(holder: UIElement, joints: FileParserEnvObjJoint[])
---@return fun(holder: UIElement, joints: FileParserEnvObjJoint[])
local function needsJoint(build)
    return function(holder, joints)
        if #joints == 0 then return Rows.createNote(holder, "Empty slot: link it under Place") end
        build(holder, joints)
    end
end

---@type RowGroup[]
local GROUPS = {
    { id = "place", label = "Place", contents = "Pos, Link, Align",
        build = function(holder, joints)
            if #joints > 0 then buildPos(holder, joints) end
            buildLink(holder)
            if #joints > 0 then buildAlign(holder) end
        end },
    { id = "motor", label = "Motor", contents = "Axis, Range, Strength, Velocity",
        build = needsJoint(function(holder, joints)
            numberRow(holder, joints, "Axis", "jointAxis", "axis", 3,
                "Turning direction, any numbers (0 0 1, 0.5 0 1...),\n" ..
                "negative reverses it. Counted along the objects' own\n" ..
                "axes (with a static object: the world's). Very big\n" ..
                "ones like 0 0 90 can make it unstable.")
            numberRow(holder, joints, "Range", "jointRange", "range", 2,
                "Limits, high then low (1.5: 90 degrees, 3: 180).\n" ..
                "4 -4 with a motor: keeps turning.")
            buildMotorNumbers(holder, joints)
        end) },
    { id = "other", label = "Other", contents = "Type, Visible, Helper",
        build = needsJoint(function(holder, joints)
            buildType(holder, joints)
            buildVisible(holder, joints)
            buildHelper(holder, joints)
        end) },
}

---@param holder UIElement
local function buildPage(holder)
    Rows.begin()
    for _, name in ipairs(INPUT_LISTS) do inwuts[name] = {} end -- unbuilt rows have none
    local Main = MGE.Main
    Rows.groups(holder, GROUPS, Main.openGroups.objJoints, function(id) Main.toggleGroup("objJoints", id) end,
        selectedJoints())
end

---@type EditorPanelModule
return {
    blocks = { { name = "objJoints", build = buildPage, panel = "objJoints", row = 0, rows = MGE.Widgets.PANEL_ROWS } },
    inputs = { rebuilt = INPUT_LISTS },
}
