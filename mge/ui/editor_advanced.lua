local Rows = MGE.EditorRows
local ModData = MGE.ModData
local History = MGE.History
local getSelected = ModData.getEditSelection
local atmoShown = Rows.atmoShown
local sharedChoice = Rows.sharedChoice
local createToggleButtonRow = Rows.createToggleButtonRow
local function refreshProperties() Rows.refreshProperties() end

local function getFlag(obj)
    local flag = tonumber(obj.props.flag)
    if flag then return flag end
    if obj.kind == "atmo" then return MGE.FLAGS.STATIC end
    return get_obj_flag(obj.id - 1) or 0
end

local function hasBits(flag, bits)
    return bit.band(flag, bits) == bits
end

local function withBits(flag, bits, on)
    return on and bit.bor(flag, bits) or flag - bit.band(flag, bits)
end

local function setFlagBits(bits, on)
    local atmo = atmoShown()
    local changed = false
    for _, v in ipairs(getSelected()) do
        local flag = getFlag(v)
        local newFlag = withBits(flag, bits, on)
        if newFlag ~= flag or v.props.flag == nil then
            v.props.flag = tostring(newFlag)
            if not atmo then set_obj_flag(v.id - 1, newFlag) end
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    if atmo then Rows.afterAtmoEdit() else refreshProperties() end
end

local function setStatic(static)
    local atmo = atmoShown()
    local changed = false
    for _, v in ipairs(getSelected()) do
        local isStatic = atmo and hasBits(getFlag(v), MGE.FLAGS.STATIC) or (not atmo and ModData.isStatic(v, true))
        if isStatic ~= static then
            v.props.flag = tostring(withBits(getFlag(v), MGE.FLAGS.STATIC, static))
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    if atmo then Rows.afterAtmoEdit() else MGE.apply() end
end

local function buildFlags(holder, selected)
    local FLAGS = MGE.FLAGS
    local function allHave(objects, bits)
        return sharedChoice(objects, function(obj) return hasBits(getFlag(obj), bits) end) == true
    end
    local function flagButton(label, bits, apply)
        return {
            label = label,
            active = allHave(selected, bits),
            onClick = function()
                local current = getSelected()
                if #current > 0 then apply(not allHave(current, bits)) end
            end,
        }
    end
    createToggleButtonRow("Flags", holder, {
        flagButton("Static", FLAGS.STATIC, setStatic),
        flagButton("Weapon", FLAGS.WEAPON, function(on) setFlagBits(FLAGS.WEAPON, on) end),
        flagButton("Nogrip", FLAGS.UNGRIPPABLE, function(on) setFlagBits(FLAGS.UNGRIPPABLE, on) end),
    }, "Click to toggle, lit when all selected have it.\n" ..
        (atmoShown() and "Static off: a prop, pushable in Atmo Play.\n"
            or ("Static: doesn't move. Dynamic needs ids 1-" .. MGE.MAX_NONSTATIC_OBJECTS .. " (Reindex).\n")) ..
        "Weapon: acts as a weapon. Nogrip: can't be grabbed.")
end

local function getModel(obj)
    if obj.props.use_model ~= "1" then return false end
    return ModData.fromModelName(obj.props.model_name) or obj.props.model_name or false
end

local function setModel(model)
    local changed = false
    for _, v in ipairs(getSelected()) do
        local useModel = model and "1" or "0"
        local modelName = model and ModData.toModelName(model) or v.props.model_name
        if v.props.use_model ~= useModel or v.props.model_name ~= modelName then
            v.props.use_model = useModel
            v.props.model_name = modelName
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    MGE.apply()
end

local function buildModel(holder, selected)
    if atmoShown() then return end
    local current = sharedChoice(selected, getModel)
    local labels = { [false] = "Pick model", mixed = "Mixed" }
    local label = current == nil and "-" or labels[current] or tostring(current)
    Rows.createPickRow("Model", holder, "Draws a .obj from data/mod_assets instead of the shape,\n" ..
        "the shape still collides. Trash icon: no model.", label, function()
        if #getSelected() == 0 then return end
        MGE.FilePicker.open({
            title = "Pick Model",
            root = "data/mod_assets",
            rootLabel = "mod_assets",
            extension = "obj",
            selected = type(current) == "string" and current or nil,
            confirmLabel = "Use model",
            onConfirm = setModel,
        })
    end, function() setModel(nil) end, "No model (remove)")
end

local function reindex()
    local moved, left = ModData.reindex()
    if left > 0 then
        MGE.say("reindex: " .. left .. " dynamic objects still above id " .. MGE.MAX_NONSTATIC_OBJECTS ..
            ", make some static")
    end
    if moved == 0 then
        MGE.say("reindex: nothing to move")
        return
    end
    History.commit()
    MGE.apply()
    MGE.say("reindexed")
end

local function buildIdRow(holder)
    if atmoShown() then return end
    createToggleButtonRow("Ids", holder, {
        { label = "Reindex", active = false, onClick = reindex },
    }, "Moves dynamic objects to ids 1-" .. MGE.MAX_NONSTATIC_OBJECTS .. ", static above.\n" ..
        "Acts on all objects, joints follow.")
end

local function buildLayerRow(holder)
    if atmoShown() then
        createToggleButtonRow("Atmo", holder, {
            { label = "To objects", active = false, onClick = function() MGE.AtmoLayer.toObjects() end },
        }, "To objects: back into the game (free ids allowing).\nSave keeps the atmo inside the mod.")
    else
        createToggleButtonRow("Atmo", holder, {
            { label = "To atmo", active = false, onClick = function() MGE.AtmoLayer.toAtmo() end },
        }, "Moves the selection to the atmo: drawn only, no\ncollisions, ids freed. Objects with joints stay.")
    end
end

Rows.object.flags, Rows.object.model = buildFlags, buildModel
Rows.object.ids, Rows.object.layer = buildIdRow, buildLayerRow

return {}
