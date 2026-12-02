local Rows = MGE.EditorRows
local Widgets = MGE.Widgets
local ModData = MGE.ModData
local History = MGE.History
local createRow = Rows.createRow
local createToggleButtonRow = Rows.createToggleButtonRow

local MESSAGE_SEPARATOR = " | "

local function findMessages()
    local at, texts = {}, {}
    for i, line in ipairs(ModData.parsed.ignores or {}) do
        if line:match("^%s*message%s") or line:match("^%s*message$") then
            at[#at + 1], texts[#texts + 1] = i, line:match("^%s*message%s*(.-)%s*$")
        end
    end
    return at, texts
end

local function splitMessage(text)
    local lines = {}
    for part in (tostring(text or "") .. "|"):gmatch("([^|]*)|") do
        part = part:gsub("^%s+", ""):gsub("%s+$", "")
        if part ~= "" then lines[#lines + 1] = part end
    end
    return lines
end

local function setMessage(text)
    if not ModData.parsed.ignores then return end
    local at, current = findMessages()
    if tostring(text or "") == table.concat(current, MESSAGE_SEPARATOR) then return end
    local wanted = splitMessage(text)
    if table.concat(current, "|") == table.concat(wanted, "|") and #current == #wanted then return end
    local ignores = ModData.copy(ModData.parsed.ignores)
    ModData.parsed.ignores = ignores
    local first = at[1]
    for k = #at, 1, -1 do table.remove(ignores, at[k]) end
    if not first then
        first = 1
        while ignores[first] and (ignores[first]:match("^#!") or ignores[first]:match("^%s*version%s")) do
            first = first + 1
        end
    end
    for k, line in ipairs(wanted) do table.insert(ignores, first + k - 1, "message " .. line) end
    History.commit()
    MGE.apply()
end

local function findShader()
    for i, line in ipairs(MGE.Atmo.state.header) do
        local name = line:match("^%s*shader%s+(.-)%s*$")
        if name then return i, name end
    end
    return nil, nil
end

local function setShader(name)
    local header = MGE.Atmo.state.header
    local i = findShader()
    if name and name ~= "" then
        if i then header[i] = "shader " .. name else table.insert(header, 1, "shader " .. name) end
    elseif i then
        table.remove(header, i)
    end
    MGE.Atmo.headerVersion = MGE.Atmo.headerVersion + 1
    MGE.Atmo.applyShader()
    Rows.refreshBlocks({ "miscFile" })
end

local function createTextInput(container, text, placeholder, onEnter)
    local input = TBMenu:spawnTextField2(container, nil, text, placeholder, {
        inputType = KEYBOARD_INPUT.ASCII,
        textfield = true,
        returnKeyType = KEYBOARD_RETURN.SEND,
        textAlign = CENTER,
        fontId = Widgets.FONT,
        darkerMode = true,
        textScale = Widgets.TEXT_SCALE_SMALL,
    })
    input:addKeyboardHandlers(nil, function(key)
        if key == 13 then onEnter(input.textfieldstr[1] or "") end
    end)
    return input
end

local function buildFileRows(holder)
    Rows.begin()
    local row, contentX, contentW = createRow("Name", holder,
        "Save writes " .. MGE.saveFolder .. "<name>.tbm.\nClick to rename.")
    local inset = Widgets.INSET
    Widgets.button(row, { x = contentX + inset, y = inset, w = contentW - inset * 2, h = row.size.h - inset * 2 },
        MGE.saveTargetName(), function() MGE.renameProject() end, nil, Widgets.PANEL_STYLE)

    row, contentX, contentW = createRow("Message", holder,
        "Shown in chat when the mod loads. | starts a\nnew line. Enter applies, empty removes them.")
    local container = row:addChild({ pos = { contentX, 0 }, size = { contentW, row.size.h } })
    local _, messages = findMessages()
    createTextInput(container, table.concat(messages, MESSAGE_SEPARATOR), "No message", setMessage)

    local _, shader = findShader()
    Rows.createPickRow("Shader", holder, "The atmo's shader, saved with it.\nTrash icon: no shader.",
        shader or "Pick shader", function()
            MGE.FilePicker.open({
                title = "Pick Shader",
                root = "data/shader",
                rootLabel = "shader",
                extension = "inc",
                selected = shader,
                confirmLabel = "Use shader",
                onConfirm = setShader,
            })
        end, function() setShader(nil) end, "No shader (remove)")
end

local function buildMapRow(holder)
    Rows.begin()
    createToggleButtonRow("Map", holder, {
        { label = "Convert map", active = false, onClick = function()
            if MGE.overlayOpen() then return end
            local ok, err = pcall(MGE.loadMapConv)
            if not ok then
                MGE.say("the map converter didn't load: " .. tostring(err))
                return
            end
            dofile(MGE.scriptPath .. "ui/map_overlay.lua")
        end },
    }, "Turns a .vmf (Hammer) or Source .bsp map (CS:S,\n" ..
        "CS:GO, TF2...) into static boxes, added where\nthe map puts them. Maps go in assets/maps.")
end

local function resetAll()
    if MGE.overlayOpen() then return end
    local function load()
        MGE.loadMod("classic")
    end
    if MGE.hasUnsavedChanges() then
        MGE.confirm("Load the classic mod? Unsaved changes to this mod and its atmo are lost.", load)
    else
        load()
    end
end

local function buildPlayableRow(holder)
    Rows.begin()
    local Playable = MGE.Playable
    local on = Playable.isOn()
    Rows.createToggleButtonRow("Atmo", holder, {
        { label = "Playable", active = on, onClick = function() Playable.setPlayable(true) end },
        { label = "Default", active = not on, onClick = function() Playable.setPlayable(false) end },
    }, "Playable: static objects move to the atmo,\nsolid in fights (needs Atmo Play).\n" ..
        "Default: atmo only drawn, objects come back.")
end

local function buildExportRow(holder)
    Rows.begin()
    createToggleButtonRow("Export", holder, {
        { label = "Atmo", active = false, onClick = function() MGE.AtmoLayer.exportAtmo() end },
        { label = "Mod", active = false, onClick = function() MGE.exportCleanMod() end },
        { label = "+Video", active = false, onClick = function() MGE.exportVideoMod() end },
    }, "Copies named exp_<name>. Atmo: an .atmo file.\nMod: without the atmo. +Video: the videos\npacked in, to share (Save writes none).")
end

local function buildModRow(holder)
    Rows.begin()
    createToggleButtonRow("Reset", holder, {
        { label = "Reset all", active = false, onClick = resetAll },
    }, "Loads the classic mod (/lm classic): a fresh start.\nAsks first when there are unsaved changes.")
end

local function buildCredits(holder)
    local line = holder:addChild({ pos = { 0, 0 }, size = { holder.size.w, holder.size.h } })
    line:addAdaptedText("Project Mod Group Editor by joopez", nil, nil, Widgets.FONT, CENTERMID, Widgets.TEXT_SCALE_SMALL)
end

return {
    fixed = {
        { build = buildExportRow, panel = "misc", row = 3, rows = 1 },
        { build = buildMapRow, panel = "misc", row = 5, rows = 1 },
        { build = buildModRow, panel = "misc", row = 6, rows = 1 },
        { build = buildCredits, panel = "misc", row = 9, rows = 1 },
    },
    blocks = {
        { name = "miscFile", build = buildFileRows, panel = "misc", row = 0, rows = 3 },
        { name = "playable", build = buildPlayableRow, panel = "misc", row = 4, rows = 1 },
    },
}
