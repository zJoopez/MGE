-- Events world view (the editor's In the world): like the Align view, MGE's window and the editor hide and a top
-- bar picks what the gizmo edits: the Area (Move, Scale: areas don't turn) or the Result (the Do's Place / Move /
-- Turn / Size on one object, with its tool). Edits the editor's copy; Done or Esc goes back to the editor
local UI = MGE.EventsUI
local Widgets = MGE.Widgets
local Highlight = MGE.Highlight
local Mat3 = MGE.Mat3
local px = Widgets.px

local AREA_COLOR = { 0.2, 0.85, 1.0 }
local TOOLS = { { "move", "Move" }, { "rotate", "Rotate" }, { "scale", "Scale" } }

---@class EventView
local View = {
    active = false, -- the view is up (MGE.isPlacing counts it)
}
MGE.EventView = View

---@class EventViewState
---@field session EventSession
---@field what string "area" or "result"
---@field onBack fun()
---@field windowShown boolean
---@field mode GizmoMode the tool before
---@field bar UIElement?
---@field drag table? the gizmo drag so far

local view = nil ---@type EventViewState?

---@return MGEEventItem
local function item() return view.session.items[view.session.index] end

---@return EventGhost? the area as a box
local function areaBox()
    local b = item().box
    if not b then return nil end
    return { shape = "box", pos = { b[1], b[2], b[3] }, sides = { b[4], b[5], b[6] }, frame = Mat3.IDENTITY }
end

---@return EventGhost? the result on the one selected object
local function resultBox()
    local s = view.session
    if #s.selected ~= 1 then return nil end
    return UI.resultGhost(s.selected[1], s.items, s.index)
end

---@param what string
---@return string? why it can't be edited
local function offReason(what)
    if what == "area" then return item().box == nil and "This event has no area." or nil end
    if #view.session.selected ~= 1 then return "Several selected: no result to show." end
    if not resultBox() then return "The Do isn't Place, Move, Turn or Size." end
    return nil
end

---@param mode GizmoMode
---@return string? why the tool does nothing on what's edited
local function toolOff(mode)
    if view.what == "area" then return mode == "rotate" and "Areas don't turn." or nil end
    local need = UI.KINDS[item().kind].mode
    if mode == need then return nil end
    for _, t in ipairs(TOOLS) do
        if t[1] == need then return "This Do takes " .. t[2] .. "." end
    end
    return nil
end

---@param mode GizmoMode
---@return GizmoTarget?
local function gizmoTarget(mode)
    if not view or toolOff(mode) then return nil end
    local function onDrag(drag) view.drag = drag end
    if view.what == "area" then
        local g = areaBox()
        if not g then return nil end
        local b = item().box
        return UI.boxTarget(g, onDrag, function(offset)
            view.drag = nil
            for k = 1, 3 do b[k] = b[k] + offset[k] end
        end, nil, function(factors)
            view.drag = nil
            local sides = MGE.Transforms.applySideFactors(g.sides, factors, false, false)
            for k = 1, 3 do b[k + 3] = math.max(math.abs(sides[k]), MGE.MIN_SIDE) end
        end)
    end
    local g = resultBox()
    if not g then return nil end
    local set = UI.resultSetters(item(), g)
    local function release(op)
        return function(arg)
            view.drag = nil
            set[op](arg)
        end
    end
    return UI.boxTarget(g, onDrag, release("move"), release("rotate"), release("scale"))
end

local function draw()
    if not view then return end
    local area, result = areaBox(), resultBox()
    local editingArea = view.what == "area"
    if area then
        Highlight.drawBox(UI.dragged(area, editingArea and view.drag or nil), AREA_COLOR, editingArea and 0.15 or 0.05,
            true)
    end
    if result then
        Highlight.drawBox(UI.dragged(result, not editingArea and view.drag or nil), Highlight.previewColor,
            not editingArea and 0.35 or 0.1, true)
    end
end

local refreshBar ---@type fun()? the bar's tool lights

local function onModeChange()
    if refreshBar then refreshBar() end
end

---Ends the view, MGE's window back
local function stop()
    if not view then return end
    local v = view
    MGE.Gizmo.cancel()
    view, View.active = nil, false
    MGE.Gizmo.targetOverride = nil
    Highlight.placement = nil
    MGE.WorldSelect.clicksOff = false
    for i = #MGE.Gizmo.modeListeners, 1, -1 do
        if MGE.Gizmo.modeListeners[i] == onModeChange then table.remove(MGE.Gizmo.modeListeners, i) end
    end
    refreshBar = nil
    if v.bar and not v.bar.destroyed then v.bar:kill() end
    if not MGE.quitting then
        MGE.Gizmo.setMode(v.mode)
        local window = MGE.Main and MGE.Main.window
        if v.windowShown and window and not window.destroyed then
            window:show(false)
            MGE.Main.applyTab()
            MGE.Main.updateWindow()
        end
    end
end

---Done / Esc: back to the editor
function View.back()
    if not view then return end
    local onBack = view.onBack
    stop()
    onBack()
end

local buildBar ---@type fun()

---Edits the area or the result; the tool follows (the result's own, the area's Move unless Scale)
---@param what string
local function edit(what)
    MGE.Gizmo.cancel()
    view.what, view.drag = what, nil
    local mode = MGE.Gizmo.mode
    if what == "result" then
        mode = UI.KINDS[item().kind].mode or mode
    elseif mode ~= "scale" then
        mode = "move"
    end
    MGE.Gizmo.setMode(mode)
    buildBar()
end

---Top bar: what the event is, Area | Result, Move | Rotate | Scale, Done
buildBar = function()
    if view.bar and not view.bar.destroyed then view.bar:kill() end
    local w, pad, gap, rowH = px(620), px(6), px(18), px(28)
    local h = pad * 2 + Widgets.INFO_HEIGHT + 4 + rowH
    local bar = UIElement:new({
        globalid = MGE.Main.window.globalid,
        pos = { (WIN_W - w) / 2, 10 },
        size = { w, h },
        bgColor = Widgets.CONTENT_BG,
        shapeType = ROUNDED,
        rounded = 5,
        interactive = true, -- clicks on it don't reach the world
    })
    view.bar = bar
    local inner = w - pad * 2
    local s = view.session
    bar:addChild({ pos = { pad, pad }, size = { inner, Widgets.INFO_HEIGHT } }):addAdaptedText(
        string.format("Event %d: %s    (drag: camera, Esc: back)", s.index, UI.summary(item())), nil, nil,
        Widgets.FONT, CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
    local top = pad + Widgets.INFO_HEIGHT + 4
    local unit = (inner - gap * 2) / 6 -- 2 + 3 + 1 buttons
    local x = pad
    ---@param label string
    ---@param off string?
    ---@param onClick fun()
    ---@param popup string?
    local function button(label, off, onClick, popup)
        local rect = { x = x, y = top, w = unit - Widgets.GAP, h = rowH }
        x = x + unit
        if off then return UI.offButton(bar, rect, label, off) end
        local btn = Widgets.button(bar, rect, label, onClick, nil, Widgets.PANEL_STYLE)
        if popup then Widgets.popupBelow(btn, popup) end
        return btn
    end
    local area = button("Area", offReason("area"), function() edit("area") end, "The area: cyan.")
    local result = button("Result", offReason("result"), function() edit("result") end,
        "Where the object ends up: orange.")
    Widgets.light(area, view.what == "area")
    Widgets.light(result, view.what == "result")
    x = x + gap
    local tools = {}
    for i, t in ipairs(TOOLS) do
        local mode = t[1]
        tools[i] = button(t[2], toolOff(mode), function() MGE.Gizmo.toggle(mode) end)
    end
    x = x + gap
    button("Done", nil, View.back, "Back to the editor (Esc too).")
    refreshBar = function()
        for i, t in ipairs(TOOLS) do
            if not toolOff(t[1]) then Widgets.light(tools[i], MGE.Gizmo.mode == t[1]) end
        end
    end
    refreshBar()
end

---Opens the view on the session's event
---@param session EventSession
---@param onBack fun() after Done / Esc
function View.open(session, onBack)
    if view then stop() end
    local window = MGE.Main.window
    view = { session = session, what = "area", onBack = onBack, windowShown = window.displayed == true,
        mode = MGE.Gizmo.mode }
    View.active = true
    MGE.WorldSelect.clicksOff = true -- clicks don't change the selection, drags turn the camera
    if view.windowShown then window:hide(false) end
    MGE.Gizmo.targetOverride = gizmoTarget
    Highlight.placement = draw
    table.insert(MGE.Gizmo.modeListeners, onModeChange)
    edit(offReason("area") and "result" or "area")
end

table.insert(MGE.onQuit, stop)

return View
