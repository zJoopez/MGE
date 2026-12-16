-- Import as parts (the Parts tab's Import button, after the file picker): which fighter an object asset goes on, hung
-- on a part or with a cut-off hand or foot as its main object. The work is utils/part_import.lua's; one undo step

local Widgets = MGE.Widgets
local Rows = MGE.EditorRows
local BodyParts = MGE.BodyParts
local PartImport = MGE.PartImport
local ModData = MGE.ModData
local px = Widgets.px

---@class PartImportOverlay
local Overlay = {}
MGE.PartImportOverlay = Overlay

local KEY = "partImportOverlay"
local LATER = MGE.hookname .. "_part_import"
local W, PAD, TITLE_H, BUTTON_H, LABEL_W = px(420), px(10), px(44), px(34), px(80)
local ROW_H, ROW_GAP = Widgets.ROW_H, Widgets.GAP
local CUT_ORDER = { "l_foot", "r_foot", "l_hand", "r_hand" }

---@class PartImportSession: PartImportOptions
---@field asset PartImportAsset
---@field player integer
---@field models boolean the asset has 3D models (left out)

local session ---@type PartImportSession?
local overlay, content ---@type UIElement?, UIElement?
local fields = {} ---@type fun()[] write the typed numbers into the session

---@param s PartImportSession
---@return BodySection
local function sectionOf(s) return (BodyParts.section(ModData.parsed, s.player)) end

---@param section BodySection
---@param name string
---@return string? why this hand or foot can't be cut off
local function cutRefusal(section, name)
    local plan, why = BodyParts.cutPlan(section, name)
    if not plan then return why end
    return plan.copy and (name .. " is cut off already") or nil
end

---@param s PartImportSession
---@return string[] the fighter's bodies, classic ones first
local function bodyNames(s)
    local names = {}
    local Players = MGE.Players
    if Players.exists(s.player) then
        for _, part in ipairs(Players.parts(s.player, "body")) do names[#names + 1] = part.name end
    else
        for name in pairs(BodyParts.DEFAULTS.body) do names[#names + 1] = name end
        table.sort(names)
    end
    return names
end

---Keeps the part when the mode and fighter take it, else the selected one, else the usual one
---@param s PartImportSession
local function settlePart(s)
    local section = sectionOf(s)
    local has = {}
    for _, n in ipairs(bodyNames(s)) do has[n] = true end
    local function fits(name)
        if not name or not has[name] then return false end
        return s.mode == "connect" or cutRefusal(section, name) == nil
    end
    if fits(s.part) then return end
    for _, name in ipairs(MGE.PartList.byPlayer("body")[s.player] or {}) do
        if fits(name) then s.part = name return end
    end
    if s.mode == "connect" then s.part = "r_hand" return end
    for _, name in ipairs(CUT_ORDER) do
        if fits(name) then s.part = name return end
    end
    s.part = CUT_ORDER[1]
end

---@param o PartImportObject
---@return string "1: box 0.4 x 1.2 x 0.15"
local function objectText(o)
    local e = MGE.Shape.extents(o.sides, o.shape)
    local size = {}
    for k = 1, 3 do size[k] = Rows.formatNumberText(e[k], 2) end
    return ("%d: %s %s"):format(o.id, o.shape == "cylinder" and "pill" or o.shape, table.concat(size, " x "))
end

local function flush()
    for _, write in ipairs(fields) do write() end
    fields = {}
end

local build ---@type fun()
local function rebuild()
    if content and not content.destroyed then build() end
end

---@param fn fun()
---@return fun()
local function change(fn)
    return function()
        flush()
        fn()
        rebuild()
    end
end

local function import()
    flush()
    local s = session
    if not s or not overlay then return end
    if select(3, PartImport.needs(sectionOf(s), s.asset, s)) then return rebuild() end
    overlay:kill()
    PartImport.strength, PartImport.velocity = s.strength, s.velocity -- for the next import
    local Main = MGE.Main
    Main.selectedPlayer = s.player
    Main.selectedParts = { [s.player .. ":" .. s.part] = true } -- only this fighter is edited
    local names, result
    MGE.PartList.edit(function(section) names, result = PartImport.add(section, s.asset, s) end)
    if not names then return MGE.say(tostring(result)) end
    Main.selectedParts = {}
    for _, name in ipairs(names) do Main.selectedParts[s.player .. ":" .. name] = true end
    MGE.say(s.asset.name:gsub("%.tbm$", "") .. (s.mode == "cut" and " is beside P" or " hangs on P") .. s.player ..
        (s.mode == "cut" and ", made with " or "'s ") .. s.part ..
        (result > 0 and ("; " .. result .. " too light for the game, made heavier") or ""))
    Main.updateWindow()
end

---------------------------------------------------------------------------------------------------- layout

local y = 0

---@param label string?
---@param help string?
---@return UIElement row
---@return number x
---@return number w
local function line(label, help)
    ---@cast content UIElement
    local row = content:addChild({ pos = { PAD, y }, size = { W - PAD * 2, ROW_H }, interactive = true })
    if label then
        local l = row:addChild({ pos = { 0, 0 }, size = { LABEL_W, ROW_H }, interactive = help ~= nil })
        l:addAdaptedText(label, nil, nil, Widgets.FONT, LEFTMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
        if help then Widgets.popupBelow(l, help) end
    end
    y = y + ROW_H + ROW_GAP
    return row, LABEL_W, W - PAD * 2 - LABEL_W
end

---@param label string
---@param choices { label: string, value: any, popup: string? }[]
---@param current any
---@param onPick fun(value: any)
---@param help string?
local function choiceLine(label, choices, current, onPick, help)
    local row, x, w = line(label, help)
    local holder = row:addChild({ pos = { x, 0 }, size = { w, ROW_H } })
    local items = {}
    for i, c in ipairs(choices) do
        items[i] = { label = c.label, onClick = change(function() onPick(c.value) end) }
    end
    for i, btn in ipairs(Widgets.buttonRow(holder, 0, ROW_H, items, Widgets.GAP, nil, Widgets.PANEL_STYLE)) do
        if choices[i].value == current then Widgets.light(btn, true) end
        if choices[i].popup then Widgets.popupBelow(btn, choices[i].popup) end
    end
end

---A button that opens a list to pick from
---@param label string
---@param text string
---@param title string
---@param choices EventChoice[]
---@param current any
---@param columns integer
---@param onPick fun(value: any)
---@param help string
local function pickLine(label, text, title, choices, current, columns, onPick, help)
    local row, x, w = line(label, help)
    Widgets.button(row, { x = x, y = 0, w = w, h = ROW_H }, text, function()
        flush()
        MGE.EventsUI.choose(title, choices, current, function(v)
            onPick(v)
            rebuild()
        end, columns)
    end, nil, Widgets.PANEL_STYLE)
end

---@param text string
local function infoLine(text)
    local row = line()
    Widgets.infoText(row, text, LEFTMID)
end

build = function()
    local s = session
    if not s or not content then return end
    ---@cast overlay UIElement
    Widgets.clearChildren(content)
    fields, y = {}, 0
    settlePart(s)
    local section = sectionOf(s)
    local bodies, joints, why = PartImport.needs(section, s.asset, s)

    local players = {}
    for p = 0, MGE.Main.getPlayerCount() - 1 do players[#players + 1] = { label = "P" .. p, value = p } end
    choiceLine("Fighter", players, s.player, function(p) s.player = p end)
    choiceLine("As", {
        { label = "Connect to", value = "connect", popup = "Hangs on a part of the fighter" },
        { label = "Cut off with", value = "cut", popup = "Loose, like a vehicle: a hand or foot becomes the main\n" ..
            "object, a copy takes its place on the fighter.\nGame bug: the copy sinks into the dojo floor, objects\n" ..
            "hold it" },
    }, s.mode, function(mode) s.mode = mode end)

    local parts = {}
    if s.mode == "connect" then
        for i, name in ipairs(bodyNames(s)) do parts[i] = { label = name, value = name } end
    else
        for i, name in ipairs(CUT_ORDER) do
            parts[i] = { label = name, value = name, off = cutRefusal(section, name) }
        end
    end
    pickLine("Part", s.part, s.mode == "connect" and "Connect to" or "Cut off with", parts, s.part,
        s.mode == "connect" and 3 or 2, function(v) s.part = v end,
        s.mode == "connect" and "The part it hangs on" or "The hand or foot that becomes the main object")

    local objects, main = {}, "-"
    for i, o in ipairs(s.asset.objects) do
        objects[i] = { label = objectText(o), value = o.id }
        if o.id == s.main then main = objects[i].label end
    end
    if #objects <= BodyParts.MAX_EXTRA then
        pickLine("Main", main, "Main object", objects, s.main, 1, function(v) s.main = v end,
            s.mode == "connect" and "The object that touches the part" or "The object the hand or foot becomes")
    end

    local row, x, w = line("Joints", "The motor of joints that have none in the asset.\nLocked joints stay locked")
    for i, field in ipairs({ { "Strength", "strength" }, { "Velocity", "velocity" } }) do
        local cx, capW = x + (i - 1) * w / 2, w * 0.22
        row:addChild({ pos = { cx, 0 }, size = { capW, ROW_H } }):addAdaptedText(field[1], nil, nil, Widgets.FONT,
            CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
        local holder = row:addChild({ pos = { cx + capW, 0 }, size = { w / 2 - capW, ROW_H }, interactive = true },
            true)
        local input = Rows.createInput(holder, function()
            add_hook("draw3d", LATER, function() -- not inside the field's own key handler
                remove_hooks(LATER)
                flush()
                rebuild()
            end)
        end, Rows.numberHint(s[field[2]]), { mode = "form" })
        fields[#fields + 1] = function()
            local typed = input.textfieldstr and tonumber(input.textfieldstr[1])
            if typed and typed >= 0 then s[field[2]] = typed end
        end
    end

    local max = BodyParts.MAX_EXTRA
    infoLine(("Uses %d of %d free extra bodies, %d of %d free joints"):format(bodies,
        max - #BodyParts.extraNames(section, "body"), joints, max - #BodyParts.extraNames(section, "joint")))
    infoLine(why or (s.models and "Its 3D models are left out: only the shapes come along" or ""))

    local buttonW, footY = px(120), content.size.h - PAD - BUTTON_H
    Widgets.button(content, { x = W - PAD * 2 - buttonW * 2, y = footY, w = buttonW, h = BUTTON_H }, "Cancel",
        function() if overlay then overlay:kill() end end)
    local rect = { x = W - PAD - buttonW, y = footY, w = buttonW, h = BUTTON_H }
    if why then
        MGE.EventsUI.offButton(content, rect, "Import", why)
    else
        Widgets.button(content, rect, "Import", import)
    end
end

---Opens for an asset
---@param parsed FileParserResult the asset file
---@param name string its file name
function Overlay.open(parsed, name)
    if MGE.overlayOpen() then return end
    local asset = PartImport.read(parsed, name)
    if #asset.objects == 0 then return MGE.say("Asset file contains no objects") end
    local models = false
    for _, o in ipairs(asset.objects) do models = models or tonumber(o.props.use_model) == 1 end
    session = { asset = asset, player = MGE.Main.selectedPlayer, mode = session and session.mode or "connect",
        part = "", main = asset.main, strength = PartImport.strength, velocity = PartImport.velocity, models = models }
    local h = TITLE_H + (ROW_H + ROW_GAP) * 7 + BUTTON_H + PAD * 2
    local box
    overlay, box = Widgets.overlay(KEY, { w = W, h = h, title = "Import as parts: " .. name:gsub("%.tbm$", ""),
        titleH = TITLE_H, pad = PAD, onKill = function() overlay, content, fields = nil, nil, {} end })
    content = box:addChild({ pos = { 0, TITLE_H }, size = { W, h - TITLE_H } })
    build()
end

return Overlay
