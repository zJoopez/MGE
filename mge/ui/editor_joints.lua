local Rows = MGE.EditorRows
local Joints = MGE.Joints
local inwuts = Rows.inputs

local INPUT_LISTS = { "jointPos", "jointAxis", "jointRange", "jointStrength", "jointVelocity", "jointType" }

Joints.onDraftChanged = function() MGE.Main.updateWindow() end

local function selectedJoints()
    return MGE.Main.selectedJointList()
end

local DEFAULTS = { axis = "0 0 0", range = "0 0", strength = "0", velocity = "0", visible = "0", jointtype = "0" }

local function valueOf(joint, key)
    return joint.props[key] or DEFAULTS[key]
end

local function hintsOf(joints, key, count)
    return Rows.sharedHints(joints, count, function(joint)
        local value = valueOf(joint, key)
        return value and Joints.parseNumbers(value, count) or nil
    end, Rows.numberHint)
end

local function numberRow(holder, joints, label, name, key, count, help)
    inwuts[name] = Rows.createInputRow(label, holder, function(inputs, index)
        local value = tonumber(inputs[index].textfieldstr[1])
        if value then Joints.setComponent(selectedJoints(), key, index, count, value) end
    end, hintsOf(joints, key, count), help)
end

local MOTOR_ROWS = {
    { "jointStrength", "Strength", "strength", nil, "The joint's strength (its motor force)." },
    { "jointVelocity", "Velocity", "velocity", nil, "The joint's motor velocity." },
}
local DECIMALS = { strength = 2, velocity = 2 }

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

local function setAll(key, value)
    Joints.setProps(selectedJoints(), key, function() return value end)
end

local function buildPos(holder, joints)
    local target = Joints.target(joints)
    local hints = target and target.pivot()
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

local function selectedSlots()
    local slots = {}
    for id in pairs(MGE.Main.selectedJoints) do table.insert(slots, id) end
    table.sort(slots)
    return slots
end

local function anyJoint(slots)
    for _, id in ipairs(slots) do
        if Joints.find(id) then return true end
    end
    return false
end

local function makesPair(slot, draft)
    return not Joints.find(slot) and not draft.obj1 and not draft.obj2
end

local function pairText(a, b)
    return tostring(a or "-") .. " and " .. tostring(b or "-")
end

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

local function buildLink(holder)
    local slot, slots = MGE.Main.selectedSlot(), selectedSlots()
    local draft, state = Joints.draftFor(slot), Joints.draftState(slot, slots)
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

local function buildAlign(holder)
    Rows.alignRow(holder, Joints.alignEdge, function(where) Joints.alignAnchors(selectedJoints(), where) end,
        function()
            Joints.alignEdge = not Joints.alignEdge
            Rows.refreshBlocks({ "objJoints" })
        end, "The selected joints' Pos onto the line between\ntheir two objects: the first, the middle, the\n" ..
            "second. Edge lit: the objects' surfaces facing\neach other, else their centers. One undo step.")
end

local function buildType(holder, joints)
    local hint = Rows.sharedChoice(joints, function(joint) return valueOf(joint, "jointtype") end) or "-"
    inwuts.jointType = Rows.createInputRow("Type", holder, function(inputs)
        local value = tonumber(inputs[1].textfieldstr[1])
        if value then setAll("jointtype", tostring(math.floor(value))) end
    end, { hint }, "The jointtype line, a number (most mods write 0).", nil, { whole = true })
end

local function buildVisible(holder, joints)
    local visible = Rows.sharedChoice(joints, function(joint) return valueOf(joint, "visible") end)
    Rows.createChoiceRow("Visible", holder, {
        { label = "Visible", value = "1" },
        { label = "Hidden", value = "0" },
    }, visible, function(value) setAll("visible", value) end,
        "The visible line, lit when all selected joints\nhave it. Without the line: hidden.")
end

local function needsJoint(build)
    return function(holder, joints)
        if #joints == 0 then return Rows.createNote(holder, "Empty slot: link it under Place") end
        build(holder, joints)
    end
end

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
                "Turning direction in world space, any numbers\n" ..
                "(0 0 1, 0.5 0 1...), negative reverses it. Very\n" ..
                "big ones like 0 0 90 can make it unstable.")
            numberRow(holder, joints, "Range", "jointRange", "range", 2,
                "Limits, high then low (1.5: 90 degrees, 3: 180).\n" ..
                "4 -4 with a motor: keeps turning.")
            buildMotorNumbers(holder, joints)
        end) },
    { id = "other", label = "Other", contents = "Type, Visible",
        build = needsJoint(function(holder, joints)
            buildType(holder, joints)
            buildVisible(holder, joints)
        end) },
}

local function buildPage(holder)
    Rows.begin()
    for _, name in ipairs(INPUT_LISTS) do inwuts[name] = {} end
    local Main = MGE.Main
    Rows.groups(holder, GROUPS, Main.openGroups.objJoints, function(id) Main.toggleGroup("objJoints", id) end,
        selectedJoints())
end

return {
    blocks = { { name = "objJoints", build = buildPage, panel = "objJoints", row = 0, rows = MGE.Widgets.PANEL_ROWS } },
    inputs = { rebuilt = INPUT_LISTS },
}
