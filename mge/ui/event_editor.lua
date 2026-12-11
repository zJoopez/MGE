-- The Events editor (the panel's pencil): one event's When, Fires and Do over the screen, every choice a button
-- (body parts: a list on top). Edits a copy of the selection's events, written when it closes (Close, Esc: one undo
-- step; undo waits while it shows). Fields apply on Enter or when it closes. The world view (ui/event_view.lua)
-- closes it for a while and brings it back with the copy; a world pick writes the copy first (the panel stays
-- usable during it) and reads it again after
local UI = MGE.EventsUI
local Events = MGE.Events
local Widgets = MGE.Widgets
local Rows = MGE.EditorRows
local mid, spread, range = Events.mid, Events.spread, Events.range
local KINDS, WHENS = UI.KINDS, UI.WHENS

local KEY = "eventsOverlay"
local px = Widgets.px
local W = px(600)
local PAD = px(12)
local TITLE_H = px(36)
local ROW_H = Widgets.ROW_H
local ROW_GAP = px(4)
local LABEL_W = px(76)
local LINES = 12 -- the most a layout takes, the footer included (a prop: Enters, Shoot and Ammo)
local H = TITLE_H + LINES * (ROW_H + ROW_GAP) + PAD
local INSTANT = { "pos", "move", "rot", "sides", "vel", "spin" }
local SECOND = { "chase", "face", "orbit", "bob", "shoot" } -- the Do's second row
local WHOLE = { whole = true, step = 10, fineStep = 1 } -- frame fields

---@class EventSession the editor's copy of the selection's events
---@field items MGEEventItem[]
---@field index integer
---@field kinds table<string, boolean>
---@field selected FileParserEnvObj[] as it opened (reloads and undo make new tables: sessionObjects)
---@field key string the selection it's for (selKeys: they survive reloads and undo)
---@field atmo boolean the Atmo list's objects
---@field prop boolean props: Shoot picks their ammo

---@class EventEditor
local Editor = {}
MGE.EventEditor = Editor

local session = nil ---@type EventSession?
local suspended = false -- closing for the world view or a pick: not written yet
local pickToken = 0 -- the running pick's; a newer open drops an older pick's callbacks
local fields = {} ---@type fun()[] the open editor's typed-text appliers
local overlay, box, content = nil, nil, nil ---@type UIElement?, UIElement?, UIElement?
local build ---@type fun()

---Applies what's typed in the fields (destroyed ones still hold their text)
local function flush()
    local list = fields
    fields = {}
    for _, apply in ipairs(list) do apply() end
end

local function rebuild()
    flush()
    if not box or box.destroyed then return end
    if content and not content.destroyed then
        Widgets.releaseKeyboard(content)
        content:kill()
    end
    build()
end

local LATER = MGE.hookname .. "_event_editor"

---Enter in a field: rebuilt next frame, not inside the field's own key handler
local function rebuildLater()
    add_hook("draw3d", LATER, function()
        remove_hooks(LATER)
        rebuild()
    end)
end

---@param fn fun()
---@return fun() typed fields first, then fn, then the editor again
local function change(fn)
    return function()
        flush()
        fn()
        rebuild()
    end
end

---@param s EventSession
---@return FileParserEnvObj[] its objects in the data now, by selKey (Ctrl+A works under overlays: not the selection)
local function sessionObjects(s)
    local keys, out = {}, {}
    for _, obj in ipairs(s.selected) do keys[tostring(obj.selKey)] = true end
    local parsed = MGE.ModData.parsed or {}
    for _, obj in ipairs((s.atmo and parsed.atmo or parsed.env_obj) or {}) do
        if keys[tostring(obj.selKey)] then out[#out + 1] = obj end
    end
    return out
end

---Writes the copy to its objects: one undo step when it changed
---@param s EventSession
local function writeSession(s)
    local objects = sessionObjects(s)
    if objects[1] then UI.write(s.items, objects) end
end

---The overlay closed: written unless it's away for a while
local function closed()
    flush()
    overlay, box, content = nil, nil, nil
    if suspended then return end
    local s = session
    session = nil
    if not s then return end
    UI.pick(s.index)
    writeSession(s)
    UI.refresh()
end

local function show()
    if not session or (overlay and not overlay.destroyed) then return end
    overlay, box = Widgets.overlay(KEY, { w = W, h = H, onKill = closed })
    build()
end

---Closes for a while (world view, a pick); `resume` brings it back
local function suspend()
    if not overlay or overlay.destroyed then return end
    suspended = true
    overlay:kill()
    suspended = false
end

---@return boolean the selection is still the one the editor is for
local function sameSelection()
    return session ~= nil and UI.selectionKey(MGE.ModData.getEditSelection()) == session.key
end

---@return boolean the editor shows (undo waits: closing writes its copy)
function Editor.isOpen()
    return overlay ~= nil and not overlay.destroyed
end

---@param index integer
---@return EventSession? the selection's event `index` as the file has it, nil when it can't be edited
local function newSession(index)
    local selected = MGE.ModData.getEditSelection()
    if not selected[1] then return nil end
    -- every object keyed: sessionObjects finds them by it
    MGE.ModData.keyObjects(selected[1].kind == "atmo" and MGE.ModData.parsed.atmo or MGE.ModData.parsed.env_obj)
    local items = Events.items(Events.textOf(selected[1]))
    if not items[index] or items[index].raw then return nil end
    return { items = items, index = index, kinds = UI.sharedKinds(selected), selected = selected,
        key = UI.selectionKey(selected), atmo = selected[1].kind == "atmo", prop = Events.isProp(selected[1]) }
end

---Back after the world view, its edits in the copy (nothing if the selection changed meanwhile)
function Editor.resume()
    if not sameSelection() then
        session = nil
        return
    end
    show()
end

---Back after a pick: read again (written before it; the panel stayed usable), the picked object set if the event
---still takes it
---@param index integer
---@param field string "area" (touch), "object" (inside), "source" (shoot) or "ammo" (a prop's shoot)
---@param obj FileParserEnvObj? the picked object, nil: cancelled
local function afterPick(index, field, obj)
    session = sameSelection() and newSession(index) or nil
    local s = session
    if not s then return end
    local it = s.items[index]
    local id = obj and obj.kind ~= "atmo" and obj.id or nil
    local own = #s.selected == 1 and not s.atmo and id == s.selected[1].id
    if field == "ammo" then
        if not obj then
            -- cancelled
        elseif not Events.isProp(obj) then
            MGE.say("pick a prop for the ammo")
        elseif it.kind == "shoot" then
            local self = #s.selected == 1 and obj.selKey ~= nil and obj.selKey == s.selected[1].selKey
            it.ammo = not self and UI.nameOf(obj) or nil
        end
    elseif not id then
        -- cancelled
    elseif field == "area" and it.when == "touch" then
        it.area = not own and id or nil -- its own: nil
    elseif field == "object" and it.when == "inside" then
        it.object = id
    elseif field == "source" and it.kind == "shoot" and not own then -- not out of itself
        it.source = id
    end
    show()
end

---Opens the editor on the selection's event `index`
---@param index integer
function Editor.open(index)
    if MGE.overlayOpen() or (MGE.EventView and MGE.EventView.active) then return end
    local s = newSession(index)
    if not s then return end
    pickToken = pickToken + 1 -- a pick left running (the panel stays usable during it) does nothing
    MGE.WorldSelect.cancelPick()
    session = s
    show()
end

---------------------------------------------------------------------------------------------------- cells

---@class EditorCell
---@field button string? a button's text
---@field onClick fun()?
---@field off string? why the button can't be used: dimmed, the reason on hover
---@field lit boolean?
---@field popup string? hover text (a field's: on its caption)
---@field caption string? a short name before a field, or the cell's only text
---@field get (fun(): number)? a field's value now
---@field set fun(value: number)? a typed value
---@field opts InputOptions?
---@field angle boolean? degrees

---Equal cells across a rect: buttons, captioned number fields (applied on Enter or flush), text; false: empty
---@param row UIElement
---@param x number
---@param w number
---@param cells (EditorCell|false)[]
---@param count integer? cells across, default #cells
local function cellsIn(row, x, w, cells, count)
    local inset, h = Widgets.INSET, row.size.h
    local colW = w / (count or #cells)
    for i, cell in ipairs(cells) do
        local cx = x + (i - 1) * colW
        if cell and cell.button then
            local rect = { x = cx + inset, y = inset, w = colW - inset * 2, h = h - inset * 2 }
            if cell.off then
                local btn = UI.offButton(row, rect, cell.button, cell.off)
                if cell.lit then Widgets.light(btn, true) end
            else
                local btn = Widgets.button(row, rect, cell.button, cell.onClick, Widgets.TEXT_SCALE_SMALL,
                    Widgets.PANEL_STYLE)
                if cell.popup then Widgets.popupBelow(btn, cell.popup) end
                if cell.lit then Widgets.light(btn, true) end
            end
        elseif cell then
            local capW = cell.caption and (cell.get and math.floor(colW * 0.4) or colW) or 0
            if cell.caption then
                local cap = row:addChild({ pos = { cx, 0 }, size = { capW, h }, interactive = cell.popup ~= nil }, true)
                cap:addAdaptedText(cell.caption, nil, nil, Widgets.FONT, CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
                if cell.popup then Widgets.popupBelow(cap, cell.popup) end
            end
            if cell.get then
                local get, set = cell.get, cell.set ---@type fun(): number, fun(value: number)
                local holder = row:addChild({ pos = { cx + capW, 0 }, size = { colW - capW, h }, interactive = true },
                    true)
                local value = get()
                local opts = { mode = "form" }
                for k, v in pairs(cell.opts or {}) do opts[k] = v end
                if cell.angle then opts.angle = true end
                local input
                input = Rows.createInput(holder, rebuildLater, cell.angle and Rows.degreeHint(value) or Rows.numberHint(value),
                    opts)
                fields[#fields + 1] = function()
                    local typed = input and input.textfieldstr and tonumber(input.textfieldstr[1])
                    if typed then set(typed) end
                end
            end
        end
    end
end

---A range's value field: typing keeps its spread
---@param get fun(): number[]
---@param set fun(r: number[])
---@param min number?
---@param whole boolean?
---@param caption string?
---@param popup string?
---@param angle boolean?
---@return EditorCell
local function valueCell(get, set, min, whole, caption, popup, angle)
    return { caption = caption, popup = popup, angle = angle, opts = whole and WHOLE or nil,
        get = function() return mid(get()) end,
        set = function(v) set(range(v, spread(get()), min, whole)) end }
end

---A range's +/- field: typing keeps its value
---@param get fun(): number[]
---@param set fun(r: number[])
---@param min number?
---@param whole boolean?
---@param caption string?
---@param angle boolean?
---@return EditorCell
local function spreadCell(get, set, min, whole, caption, angle)
    return { caption = caption, popup = caption and "A random amount each time, 0: fixed." or nil, angle = angle,
        opts = whole and WHOLE or nil,
        get = function() return spread(get()) end,
        set = function(s) set(range(mid(get()), s, min, whole)) end }
end

---------------------------------------------------------------------------------------------------- layout

local y = 0

---A row below the last, its label on the left
---@param label string?
---@param help string?
---@return UIElement row, number x, number w where its cells go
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

---@param label string?
---@param cells (EditorCell|false)[]
---@param count integer?
---@param help string?
local function cellLine(label, cells, count, help)
    local row, x, w = line(label, help)
    cellsIn(row, x, w, cells, count)
end

---Player buttons (Any or Nearest, P1-P4), then more cells sharing the row
---@param it MGEEventItem
---@param field string "who" or "target"
---@param label string
---@param more (EditorCell|false)[]? after the players, in two cells' room
local function whoLine(it, field, label, more)
    local cells = {}
    for i, who in ipairs(UI.WHO_ORDER) do
        cells[i] = { button = who == "any" and (field == "target" and "Nearest" or "Any") or who:upper(),
            lit = it[field] == who, onClick = change(function() it[field] = who end) }
    end
    local row, x, w = line(label)
    local whoW = more and w * 5 / 7 or w
    cellsIn(row, x, whoW, cells)
    if more then cellsIn(row, x + whoW, w - whoW, more) end
end

---An object button: the copy written, then a click on an object in the world, then the editor again
---@param field string "area" (touch: nil is the event's own) or "object"
local function pickObject(field)
    local s = session ---@cast s EventSession
    flush()
    writeSession(s)
    suspend()
    pickToken = pickToken + 1
    local token, chosen = pickToken, nil
    MGE.WorldSelect.startPick(function(obj)
        if token == pickToken then chosen = obj end
    end, function()
        if token == pickToken then afterPick(s.index, field, chosen) end
    end, field == "ammo")
    MGE.say(field == "ammo" and "click a prop (Esc cancels)" or "click an object (Esc cancels)")
end

---Area at / Size rows: the box's numbers
---@param it MGEEventItem
local function areaLines(it)
    local b = it.box
    local function cell(k, caption, min)
        return { caption = caption, get = function() return b[k] end,
            set = function(v) b[k] = min and math.max(math.abs(v), min) or v end }
    end
    cellLine("Area at", { cell(1, "x"), cell(2, "y"), cell(3, "z") }, nil,
        "The area's middle. In the world: drag it.")
    local min = MGE.MIN_SIDE
    cellLine("Size", { cell(4, "x", min), cell(5, "y", min), cell(6, "z", min) }, nil, "The area's sides.")
end

---The When rows
---@param s EventSession
---@param it MGEEventItem
local function whenLines(s, it)
    local cells = {}
    for i, when in ipairs(UI.WHEN_ORDER) do
        cells[i] = { button = WHENS[when].button, lit = it.when == when, popup = WHENS[when].help,
            off = when == "after" and #s.items < 2 and "Needs another event." or nil,
            onClick = change(function() UI.setWhen(s.items, s.index, when, s.selected[1]) end) }
    end
    cellLine("When", cells)
    local w = it.when
    local function setField(field) return function(v) it[field] = v end end
    if w == "at" then
        local function frame() return it.frame end
        cellLine("Frame", { valueCell(frame, setField("frame"), 0, true, "frame", "The frame."),
            spreadCell(frame, setField("frame"), 0, true, "+/-"), false })
        local function every() return it.every or { 0, 0 } end
        cellLine("Repeat", {
            { caption = "every", popup = "Frames between repeats, 0: no repeat.", opts = WHOLE,
                get = function() return mid(every()) end,
                set = function(v)
                    if v < 1 then
                        it.every, it.times = nil, nil
                    else
                        it.every = range(v, spread(every()), 1, true)
                    end
                end },
            it.every and spreadCell(every, setField("every"), 1, true, "+/-") or false,
            it.every and { caption = "times", popup = "How many in all, 0: till the end.", opts = { whole = true },
                get = function() return it.times or 0 end,
                set = function(v)
                    v = math.floor(v + 0.5)
                    it.times = v >= 1 and v or nil
                end } or false,
        })
    elseif w == "enter" then
        whoLine(it, "who", "Player", { { caption = "joints", popup = "How many of its joints inside, at least.",
            opts = { whole = true }, get = function() return it.joints or 1 end,
            set = function(v) it.joints = math.max(1, math.floor(v + 0.5)) end } })
        areaLines(it)
    elseif w == "touch" then
        whoLine(it, "who", "Player")
        cellLine("Object", {
            { button = "This one", lit = it.area == nil, popup = "The object with the event.",
                onClick = change(function() it.area = nil end) },
            { button = it.area and "#" .. it.area or "Another", lit = it.area ~= nil,
                popup = "Click, then click an object in the world.", onClick = function() pickObject("area") end },
            false,
        })
    elseif w == "inside" then
        cellLine("Object", { { button = "#" .. tostring(it.object), popup = "The object that goes in. Click, then\n" ..
            "click an object in the world.", onClick = function() pickObject("object") end }, false, false })
        areaLines(it)
    elseif w == "points" or w == "dismember" then
        whoLine(it, "who", "Player", { { caption = "reach",
            popup = w == "points" and "Its points, at least." or "Joints lost, at least.",
            opts = w == "dismember" and { whole = true } or nil, get = function() return it.value end,
            set = function(v) it.value = math.max(0, w == "dismember" and math.floor(v + 0.5) or v) end } })
    else -- after
        cellLine("Event", { { caption = "number", popup = "The number of the event it follows.",
            opts = { whole = true }, get = function() return it.after end,
            set = function(v) it.after = math.max(1, math.min(#s.items, math.floor(v + 0.5))) end }, false, false })
    end
    if w ~= "at" then
        local function wait() return it.wait or { 0, 0 } end
        local function setWait(r) it.wait = (r[1] > 0 or r[2] > 0) and r or nil end
        cellLine("Fires", {
            { button = "Once", lit = not it.each, popup = "The first time only.",
                onClick = change(function() it.each = nil end) },
            { button = "Each time", lit = it.each == true, popup = "Again every time it happens.",
                onClick = change(function() it.each = true end) },
            valueCell(wait, setWait, 0, true, "wait", "Frames from then to the change."),
            spreadCell(wait, setWait, 0, true, "+/-"),
        })
    end
end

---A side button (Face, Shoot): lit when it's the event's (none: x)
---@param it MGEEventItem
---@param side string
---@return EditorCell
---@param off string? why it can't be picked
local function sideCell(it, side, off)
    return { button = side, lit = (it.side or "x") == side, off = off,
        onClick = change(function() it.side = side ~= "x" and side or nil end) }
end

---The Do rows
---@param s EventSession
---@param it MGEEventItem
local function doLines(s, it)
    local function kindCells(list)
        local cells = {}
        for i, k in ipairs(list) do
            cells[i] = { button = KINDS[k].button, lit = it.kind == k, popup = KINDS[k].help,
                off = not s.kinds[k] and UI.offReason(k, s.prop) or nil,
                onClick = change(function() UI.setKind(s.items, s.index, k, s.selected[1]) end) }
        end
        return cells
    end
    cellLine("Do", kindCells(INSTANT))
    cellLine(nil, kindCells(SECOND), #INSTANT)

    local kind, values = it.kind, it.values
    local function get(k) return function() return values[k] end end
    local function set(k, min)
        return function(r)
            if min then r = { math.max(r[1], min), math.max(r[2], min) } end
            values[k] = r
        end
    end
    local label = KINDS[kind].label
    if kind == "chase" or kind == "face" then
        whoLine(it, "target", "Toward", kind == "face" and { { button = "Tilt", lit = it.tilt == true,
            popup = "Tilts too, straight at them\n(else it only turns around).", onClick = change(function()
                it.tilt = not it.tilt or nil
                if not it.tilt and (it.side == "z" or it.side == "-z") then it.side = nil end -- up: tilt only
            end) } } or nil)
        local choices = {}
        for id = 0, 20 do choices[#choices + 1] = { label = UI.partText(id), value = id } end
        local part = { button = UI.partText(it.part), popup = "The body part it aims at.", onClick = function()
            UI.choose("Body part", choices, it.part or UI.DEFAULT_PART, function(id)
                it.part = id
                rebuild()
            end, 3)
        end }
        if kind == "face" then
            local cells = { part, { caption = "side", popup = "The side turned toward them." } }
            for _, side in ipairs({ "x", "-x", "y", "-y", "z", "-z" }) do
                local up = side == "z" or side == "-z"
                cells[#cells + 1] = sideCell(it, side, up and not it.tilt and "With Tilt only." or nil)
            end
            cellLine("Part", cells)
        else
            cellLine("Part", { part, valueCell(get(1), set(1), nil, false, "speed", "Units a second."),
                spreadCell(get(1), set(1), nil, false, "+/-") })
        end
    elseif kind == "shoot" then
        local cells = { { button = "#" .. tostring(it.source), popup = "The object it's shot out of. Click, then\n" ..
            "click an object in the world.", onClick = function() pickObject("source") end },
            { caption = "side", popup = "The side it comes out of, as\nthat object is turned then." } }
        for _, side in ipairs({ "x", "-x", "y", "-y", "z", "-z" }) do cells[#cells + 1] = sideCell(it, side) end
        cellLine("From", cells)
        cellLine(label, { valueCell(get(1), set(1), 0, false, "speed", "Units a second."),
            spreadCell(get(1), set(1), 0, false, "+/-"), false })
        if s.prop then -- props: each shot is a new copy of the ammo
            local missing = it.ammo and not UI.ammoProp(it.ammo)
            cellLine("Ammo", {
                { button = it.ammo or "This one", popup = "The prop each shot copies. Click,\nthen click a prop in the world.",
                    onClick = function() pickObject("ammo") end },
                it.ammo and { button = "This one", popup = "Shoots copies of this prop.",
                    onClick = change(function() it.ammo = nil end) } or false,
                missing and { caption = "No such prop: no shots." } or false,
            }, nil, "Each shot is a new copy of this prop,\nflying from the gun.")
        end
    elseif kind == "orbit" then
        cellLine(label, { valueCell(get(1), set(1), nil, false, "x", "The point it circles."),
            valueCell(get(2), set(2), nil, false, "y", "The point it circles."),
            valueCell(get(3), set(3), nil, false, "speed", "Units a second, minus: the other way.") })
        cellLine("+/-", { spreadCell(get(1), set(1)), spreadCell(get(2), set(2)), spreadCell(get(3), set(3)) })
    elseif kind == "bob" then
        cellLine(label, { valueCell(get(1), set(1), nil, false, "x"), valueCell(get(2), set(2), nil, false, "y"),
            valueCell(get(3), set(3), nil, false, "z"),
            valueCell(get(4), set(4, 1), 1, false, "time", "Frames for out and back.") })
        cellLine("+/-", { spreadCell(get(1), set(1)), spreadCell(get(2), set(2)), spreadCell(get(3), set(3)),
            spreadCell(get(4), set(4, 1), 1) })
    else
        local angle, min = kind == "rot", kind == "sides" and MGE.MIN_SIDE or nil
        local cells, spreads = {}, {}
        for k, axis in ipairs({ "x", "y", "z" }) do
            cells[k] = valueCell(get(k), set(k, min), min, false, axis, nil, angle)
            if min then -- sizes are never below the smallest side
                cells[k].set = function(v) set(k, min)(range(math.max(math.abs(v), min), spread(values[k]), min)) end
            end
            spreads[k] = spreadCell(get(k), set(k, min), min, false, nil, angle)
        end
        cellLine(label, cells)
        cellLine("+/-", spreads)
    end
    if Events.isOngoing(kind) then
        local function d() return it.duration or { 0, 0 } end
        local function setFor(r) it.duration = r[2] >= 1 and range(mid(r), spread(r), 1, true) or nil end
        cellLine("For", {
            { caption = "frames", popup = "Frames it runs, 0: till the end.", opts = WHOLE,
                get = function() return mid(d()) end,
                set = function(v)
                    if v < 1 then it.duration = nil else setFor(range(v, spread(d()), 0, true)) end
                end },
            it.duration and spreadCell(d, setFor, 0, true, "+/-") or false, false })
    end
end

---@param s EventSession
---@return string? why the world view has nothing to show
local function worldOff(s)
    local it = s.items[s.index]
    if it.box then return nil end
    if #s.selected ~= 1 then return "Several selected: no area to place." end
    if not KINDS[it.kind].mode then return "No area, and the Do isn't\nPlace, Move, Turn or Size." end
    return nil
end

---In the world, Prev / Next, Close
---@param s EventSession
local function footer(s)
    y = H - PAD - ROW_H -- the last line
    local row = content:addChild({ pos = { PAD, y }, size = { W - PAD * 2, ROW_H }, interactive = true })
    local function go(index) return change(function() s.index = index end) end
    local off = worldOff(s)
    cellsIn(row, 0, row.size.w, {
        { button = "In the world", off = off, popup = "Edit the area or the result with the gizmo.",
            onClick = function()
                suspend()
                MGE.EventView.open(s, Editor.resume)
            end },
        false,
        { button = "< Prev", off = s.index == 1 and "The first event." or nil, onClick = go(s.index - 1) },
        { button = "Next >", off = s.index == #s.items and "The last event." or nil, onClick = go(s.index + 1) },
        false,
        { button = "Close", popup = "Keeps the changes (Esc too).", onClick = function()
            if overlay and not overlay.destroyed then overlay:kill() end
        end },
    })
end

build = function()
    local s = session
    if not s or not box then return end
    local it = s.items[s.index]
    content = box:addChild({ pos = { 0, 0 }, size = { W, H } })
    content:addChild({ pos = { PAD, 0 }, size = { W - PAD * 2, TITLE_H } }):addAdaptedText(true,
        string.format("Event %d of %d", s.index, #s.items) .. (#s.selected > 1 and
            string.format(" (%d objects)", #s.selected) or (s.atmo and " (" .. (s.selected[1].atmoName or
            "A" .. tostring(s.selected[1].id)) .. ")")
            or ""), nil, nil, Widgets.FONT, nil, Widgets.TITLE_SCALE)
    y = TITLE_H
    if it.raw then
        cellLine(nil, { { caption = "Can't read this event: remove it." } })
    else
        whenLines(s, it)
        doLines(s, it)
    end
    footer(s)
end

table.insert(MGE.onQuit, function()
    remove_hooks(LATER)
    session, fields = nil, {}
end)

return Editor
