local Rows = {}
MGE.EditorRows = Rows

local Widgets = MGE.Widgets
local History = MGE.History
local ModData = MGE.ModData

Rows.inputs = {}

Rows.object = {}

Rows.refreshProperties = function() end
Rows.refreshMeasured = function() end
Rows.refreshBlocks = function() end
local function refreshProperties() Rows.refreshProperties() end

function Rows.atmoShown() return MGE.Main ~= nil and MGE.Main.listTab == "atmo" end

function Rows.afterAtmoEdit()
    if not (MGE.Playable and MGE.Playable.reloadIfSplitChanged()) then Rows.refreshProperties() end
end

local totalHeight = 0

function Rows.begin()
    totalHeight = 0
end

local function updateContentHeight(height)
    totalHeight = totalHeight + height
end

local function readInputs(inputs, only)
    local values = {}
    for i, input in ipairs(inputs) do
        if not only or i == only then values[i] = tonumber(input.textfieldstr[1]) end
    end
    return values
end

local function isOver(input, x, y)
    return x >= input.pos.x and x <= input.pos.x + input.size.w and y >= input.pos.y and y <= input.pos.y + input.size.h
end

function Rows.setText(input, text)
    input.textfieldstr[1] = text
    input.textfieldindex = #text
end

local function sharedChoice(objects, read)
    local value
    for _, obj in ipairs(objects) do
        local v = read(obj)
        if value == nil then
            value = v
        elseif value ~= v then
            return "mixed"
        end
    end
    return value
end

function Rows.sharedHints(items, count, read, format, fallback)
    local function textOf(p)
        if type(p) == "table" then return tostring(p.text) end
        return tostring(p)
    end
    local values = {}
    for k, item in ipairs(items) do
        local v = read(item)
        values[k] = type(v) == "table" and v or (v ~= nil and { v } or false)
    end
    local out = {}
    for i = 1, count do
        local shown, text = nil, nil
        for k = 1, #items do
            local v = nil
            if values[k] then v = values[k][i] end
            local p = v ~= nil and format(v, i) or "-"
            local t = textOf(p)
            if text == nil then
                shown, text = p, t
            elseif t ~= text then
                shown = "mixed"
                break
            end
        end
        if shown == nil or shown == "-" then shown = fallback and fallback[i] or "-" end
        out[i] = shown
    end
    return out
end

local function formatHint(value)
    local s = string.format("%.2f", value)
    if s == "-0.00" then s = "0.00" end
    return s
end

local function formatHints(values)
    local hints = {}
    for i = 1, 3 do hints[i] = formatHint(values[i]) end
    return hints
end

local function formatStep(value, decimals)
    local s = string.format("%." .. (decimals or 4) .. "f", value):gsub("0+$", ""):gsub("%.$", "")
    if s == "-0" then s = "0" end
    return s
end
Rows.formatNumberText = formatStep

function Rows.numberHint(v)
    return { text = formatStep(v, 4), value = v }
end

function Rows.degreeHint(v)
    local whole = math.floor(v + 0.5)
    return { text = tostring(whole == 0 and 0 or whole), value = v }
end

function Rows.wheelBase(text, placeholder)
    return tonumber(text) or tonumber(tostring(placeholder or ""):match("^%s*(-?%d*%.?%d+)")) or 0
end

Rows.applying = nil

local function applyField(input, onInputFunc, mode, mergeKey)
    if mode ~= "live" then
        onInputFunc()
        return
    end
    local text = input.textfieldstr[1]
    if text == "" then return end
    if tonumber(text) then
        Rows.applying = input
        History.mergeKey = mergeKey
        local ok, err = pcall(onInputFunc)
        History.mergeKey = nil
        Rows.applying = nil
        if not ok then MGE.say(tostring(err)) end
    end
    if not input.destroyed then input:clearTextfield() end
end

local function addWheelStep(input, placeholder, exact, apply, opts)
    local whole, angle = opts.whole, opts.angle
    local press = input.btnDown
    input.scrollEnabled = true
    input.btnDown = function(btn, x, y)
        if btn ~= 4 and btn ~= 5 then return press(btn, x, y) end
        if not input:isDisplayed() or not isOver(input, MOUSE_X or x, MOUSE_Y or y) then
            return false
        end
        local typed = input.textfieldstr[1]
        local value = (tonumber(typed) == nil and exact) or Rows.wheelBase(typed, placeholder)
        local Config, shift = MGE.Config, get_keyboard_shift() ~= 0
        local step
        if angle then
            step = shift and 1 or Config.rotateStep
        elseif opts.step then
            step = shift and (opts.fineStep or 1) or opts.step
        elseif whole then
            step = 1
        else
            step = shift and Config.wheelFineStep or Config.wheelStep
        end
        local after = value + (btn == 4 and step or -step)
        if whole then after = math.floor(after + 0.5) end
        local text = formatStep(after)
        Rows.setText(input, text)
        if apply then apply(Rows.fieldKey(input)) end
        return true
    end
end

function Rows.fieldKey(input)
    return "field " .. math.floor(input.pos.x) .. "," .. math.floor(input.pos.y)
end

local leftFields = {}
local LEAVE_HOOK = MGE.hookname .. "_rows"
add_hook("draw3d", LEAVE_HOOK, function()
    if #leftFields == 0 then return end
    local queue = leftFields
    leftFields = {}
    for _, apply in ipairs(queue) do
        local ok, err = pcall(apply)
        if not ok then MGE.say(tostring(err)) end
    end
end)
table.insert(MGE.onQuit, function() remove_hooks(LEAVE_HOOK) end)

local function applyOnLeave(input, apply)
    local focused = false
    Widgets.addDrawBefore(input, function()
        local now = input.keyboard == true
        if focused and not now and input.textfieldstr[1] ~= "" then leftFields[#leftFields + 1] = apply end
        focused = now
        if History.lastMerge and not isOver(input, MOUSE_X, MOUSE_Y) then
            History.endMerge(Rows.fieldKey(input))
        end
    end)
end

local function resolvePlaceholder(placeholder)
    if type(placeholder) == "number" then return formatHint(placeholder), placeholder end
    if type(placeholder) == "table" then return placeholder.text, placeholder.value end
    return placeholder or "0", nil
end

local function createInput(container, onInputFunc, placeholder, opts)
    opts = opts or {}
    local mode = opts.mode or "live"
    local text, exact = resolvePlaceholder(placeholder)
    local input = TBMenu:spawnTextField2(container, nil, "",
        text,
        {
            inputType = 2,
            textfield = true,
            returnKeyType = KEYBOARD_RETURN.SEND,
            isNumeric = true,
            allowDecimal = true,
            allowNegative = true,
            textAlign = CENTER,
            fontId = MGE.Widgets.FONT,
            darkerMode = true,
            textScale = MGE.Widgets.TEXT_SCALE_SMALL,
        })
    local function apply(mergeKey) applyField(input, onInputFunc, mode, mergeKey) end
    input:addKeyboardHandlers(mode == "live" and function(key)
        if key == 27 then input:clearTextfield() end
    end or nil, function(key)
        if key ~= 13 then return end
        apply()
    end)
    if mode ~= "form" then applyOnLeave(input, apply) end
    addWheelStep(input, text, exact, mode ~= "form" and apply or nil, opts)
    return input
end

local function createRow(label, parent, help, onLabelClick)
    local row = parent:addChild({
        pos = { 0, totalHeight },
        size = { parent.size.w, MGE.Widgets.ROW_H },
        interactive = true,
    }, true)

    local labelW = MGE.Widgets.px(66)
    local helpSize = MGE.Widgets.ROW_H - 6
    local helpW = help and helpSize + 8 or 0
    local labelButton
    if onLabelClick then
        local inset = Widgets.INSET
        labelButton = Widgets.button(row, { x = inset, y = inset, w = labelW - inset * 2, h = row.size.h - inset * 2 }, label, onLabelClick,
            Widgets.TEXT_SCALE, Widgets.PANEL_STYLE)
    else
        local inset = Widgets.INSET
        labelButton = row:addChild({
            pos = { inset, inset },
            size = { labelW - inset * 2, row.size.h - inset * 2 },
            bgColor = { 0, 0, 0, 0 },
        }, true)
        labelButton.plainLabel = true
        labelButton:addAdaptedText(label, nil, nil, MGE.Widgets.FONT, CENTERMID, MGE.Widgets.TEXT_SCALE, nil, nil)
    end

    if help then
        Widgets.helpIcon(row, -helpSize - 2, (row.size.h - helpSize) / 2, helpSize, help, nil, Widgets.PANEL_STYLE)
    end

    updateContentHeight(row.size.h)
    return row, labelW, row.size.w - labelW - helpW, labelButton
end

local function createInputRow(label, parent, func, placeholders, help, onLabelClick, opts)
    local row, contentX, contentW, labelButton = createRow(label, parent, help, onLabelClick)
    local columnSize = contentW / #placeholders
    local inputs = {}
    for i, placeholder in ipairs(placeholders) do
        local inputContainer = row:addChild({
            pos = { contentX + (i - 1) * columnSize, 0 },
            size = { columnSize, row.size.h },
            interactive = true,
        }, true)
        inputs[i] = createInput(inputContainer, function() func(inputs, i) end, placeholder, opts)
    end
    return inputs, row, labelButton
end

function Rows.numberRows(holder, items, rows, read, write, readText)
    for _, row in ipairs(rows) do
        local name, key, min, whole = row[1], row[3], row[4], row[6]
        local hints = Rows.sharedHints(items, 1, function(it) return read(it, key) end, Rows.numberHint)
        local hint = hints[1]
        if readText and type(hint) == "table" then
            local text = readText(items[1], key)
            for k = 2, #items do
                if not text then break end
                if readText(items[k], key) ~= text then text = nil end
            end
            if text then hints[1] = { text = text, value = hint.value } end
        end
        Rows.inputs[name] = createInputRow(row[2], holder, function()
            local typed = readInputs(Rows.inputs[name], 1)[1]
            if not typed or #items == 0 then return end
            if whole then typed = math.floor(typed + 0.5) end
            write(key, min and math.max(typed, min) or typed)
        end, hints, row[5] .. "\nSet on all selected.", nil, whole and { whole = true } or nil)
    end
end

local function createPickRow(label, parent, help, text, onPick, onNone, noneHelp)
    local row, contentX, contentW = createRow(label, parent, help)
    local gap, inset = Widgets.GAP, Widgets.INSET
    local h = row.size.h - inset * 2
    local pickW = contentW - inset * 2 - gap - h
    Widgets.button(row, { x = contentX + inset, y = inset, w = pickW, h = h }, text, onPick, nil, Widgets.PANEL_STYLE)
    local none = Widgets.iconButton(row, { x = contentX + inset + pickW + gap, y = inset, w = h, h = h },
        "../textures/menu/general/buttons/trash.tga", onNone, Widgets.PANEL_STYLE)
    Widgets.popupBelow(none, noneHelp)
end
Rows.createPickRow = createPickRow

local function setHighlighted(btn, on)
    if btn and not btn.destroyed then
        btn.bgColor = on and Widgets.ACTIVE_COLOR or (btn.plainLabel and { 0, 0, 0, 0 } or Widgets.PANEL_STYLE.bg)
    end
end

function Rows.createHeaderRow(parent, label, open, onClick)
    local row = parent:addChild({
        pos = { 0, totalHeight },
        size = { parent.size.w, MGE.Widgets.ROW_H },
        interactive = true,
    }, true)
    local inset = Widgets.INSET
    local style = { bg = Widgets.BAR_COLOR, hover = Widgets.HOVER_COLOR, pressed = Widgets.PANEL_STYLE.pressed }
    local btn = Widgets.button(row, { x = inset, y = inset, w = row.size.w - inset * 2, h = row.size.h - inset * 2 }, "",
        onClick, nil, style)
    local pad = Widgets.px(8)
    btn:addChild({ pos = { pad, 0 }, size = { btn.size.w - pad * 2, btn.size.h } }):addAdaptedText(
        (open and "-  " or "+  ") .. label, nil, nil, Widgets.FONT, LEFTMID, Widgets.TEXT_SCALE, nil, nil)
    updateContentHeight(row.size.h)
    return btn
end

function Rows.groups(holder, groups, open, toggle, items)
    for _, group in ipairs(groups) do
        local isOpen = open == group.id
        local header = Rows.createHeaderRow(holder, group.label, isOpen, function() toggle(group.id) end)
        if isOpen then
            group.build(holder, items)
        else
            Widgets.popupBelow(header, group.contents)
        end
    end
end

function Rows.createNote(parent, text)
    local pad = Widgets.px(8)
    local row = parent:addChild({ pos = { pad, totalHeight }, size = { parent.size.w - pad * 2, Widgets.ROW_H } })
    row:addAdaptedText(text, nil, nil, Widgets.FONT, LEFTMID, Widgets.TEXT_SCALE, nil, nil)
    updateContentHeight(row.size.h)
end

local function buttonHolder(row, contentX, contentW)
    return row:addChild({
        pos = { contentX + Widgets.INSET, Widgets.INSET },
        size = { contentW - Widgets.INSET * 2, row.size.h - Widgets.INSET * 2 },
    }, true)
end

local function createChoiceRow(label, parent, choices, current, onPick, help)
    local holder = buttonHolder(createRow(label, parent, help))
    local items = {}
    for i, choice in ipairs(choices) do
        items[i] = { label = choice.label, onClick = function() onPick(choice.value) end }
    end
    local buttons = Widgets.buttonRow(holder, 0, holder.size.h, items, Widgets.GAP, nil, Widgets.PANEL_STYLE)
    for i, btn in ipairs(buttons) do
        if choices[i].value == current then setHighlighted(btn, true) end
    end
    return buttons
end

local function createToggleButtonRow(label, parent, toggles, help, textScale)
    local holder = buttonHolder(createRow(label, parent, help))
    for i, btn in ipairs(Widgets.buttonRow(holder, 0, holder.size.h, toggles, Widgets.GAP, textScale, Widgets.PANEL_STYLE)) do
        if toggles[i].active then btn.bgColor = Widgets.ACTIVE_COLOR end
    end
end

function Rows.linkRow(parent, link)
    local choices = { link.ends[1], link.ends[2], { label = link.action, value = "write" } }
    local buttons = createChoiceRow("Link", parent, choices, link.picking, function(v)
        if v == "write" then link.write() else link.pick(v) end
    end, link.help)
    setHighlighted(buttons[3], link.changed)
    Widgets.popupBelow(buttons[3], link.actionHelp)
end

function Rows.alignRow(parent, edge, align, toggleEdge, help)
    local buttons = createChoiceRow("Align", parent, {
        { label = "Start", value = "start" },
        { label = "Center", value = "center" },
        { label = "End", value = "end" },
        { label = "Edge", value = "edge" },
    }, edge and "edge" or nil, function(v)
        if v == "edge" then toggleEdge() else align(v) end
    end, help)
    Widgets.popupBelow(buttons[4], "Lit: on the surfaces. Off: the centers.")
end

local PROPERTIES = {
    mass = { min = 0.0001, default = 0.1, decimals = 4,
        setter = function(id, v) set_obj_mass(id, v) end, getter = function(id) return get_obj_mass(id) end },
    friction = { default = 10000, decimals = 2 },
    bounce = { min = 0, default = 0.1, decimals = 6,
        setter = function(id, v) set_obj_bounce(id, v) end, getter = function(id) return get_obj_bounce(id) end },
    hardness = { min = 0, default = 0, decimals = 6 },
}

local function formatProperty(property, value, old)
    return MGE.FileHandler.formatPrecise(value, property.decimals, old)
end
Rows.formatProperty = formatProperty

local function setProperty(key, value)
    local atmo = Rows.atmoShown()
    local selectedObjects = ModData.getEditSelection()
    if #selectedObjects == 0 then return end

    local property = PROPERTIES[key]
    for _, v in ipairs(selectedObjects) do
        v.props[key] = formatProperty(property, value, v.props[key])
        if property.setter and not atmo then property.setter(v.id - 1, value) end
    end
    History.commit()
    if atmo then
        Rows.afterAtmoEdit()
    elseif property.setter then
        refreshProperties()
    else
        MGE.apply()
    end
end

local PROPERTY_ROWS = {
    { "propMass", "Mass", "mass", "Objects: applies live." },
    { "propFriction", "Friction", "friction", "Applied by saving, the game can't change it live." },
    { "propBounce", "Bounce", "bounce", "Bounciness. Objects: applies live." },
    { "propHardness", "Hardness", "hardness", "Points multiplier when it touches a player.\n0 (default): no points, " ..
        "still damages. 0.5: half,\n1: full, 2: double. Applied by saving." },
}
Rows.PROPERTY_INPUTS = {}
for i, row in ipairs(PROPERTY_ROWS) do Rows.PROPERTY_INPUTS[i] = row[1] end

local function propertyValue(obj, key)
    local property = PROPERTIES[key]
    return tonumber(obj.props[key])
        or (property.getter and obj.kind ~= "atmo" and property.getter(obj.id - 1))
        or property.default
end

local function buildPropertyRows(holder, selected)
    local rows = {}
    for i, row in ipairs(PROPERTY_ROWS) do rows[i] = { row[1], row[2], row[3], PROPERTIES[row[3]].min, row[4] } end
    Rows.numberRows(holder, selected, rows, propertyValue, setProperty, function(obj, key)
        local line = (obj.props[key] or ""):match("^%s*(%S+)")
        if tonumber(line) then return line end
        return formatProperty(PROPERTIES[key], propertyValue(obj, key))
    end)
end

local function setSelectedProp(key, value)
    local changed = false
    for _, v in ipairs(ModData.getEditSelection()) do
        if v.props[key] ~= value then
            v.props[key] = value
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    if Rows.atmoShown() then Rows.afterAtmoEdit() else MGE.apply() end
end

Rows.readInputs = readInputs
Rows.sharedChoice = sharedChoice
Rows.formatHints = formatHints
Rows.formatHint = formatHint
Rows.createInput = createInput
Rows.createRow = createRow
Rows.createInputRow = createInputRow
Rows.createChoiceRow = createChoiceRow
Rows.setHighlighted = setHighlighted

function Rows.gizmoLabels()
    local labels = {}
    local function highlight()
        for mode, label in pairs(labels) do setHighlighted(label, mode == MGE.Gizmo.mode) end
    end
    table.insert(MGE.Gizmo.modeListeners, highlight)
    return labels, highlight
end
Rows.createToggleButtonRow = createToggleButtonRow
Rows.buildPropertyRows = buildPropertyRows
Rows.setSelectedProp = setSelectedProp

return Rows
