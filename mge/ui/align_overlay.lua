-- Align view (Core > Transform's Align button: pick the reference in the world first): like the map placement view, MGE's
-- window hides and a top bar has the axes, -Touch / Min / Center / Max / Touch (low to high; the touches: one axis) and
-- Each / Group, a line saying what
-- will happen, previewed live in the world
-- (drags still turn the camera). Apply is one undo step; Cancel or Esc puts things back
local Widgets = MGE.Widgets
local px = Widgets.px

---@class Align
local Align = {
    axes = { false, false, true }, -- kept while the script runs
    mode = "touch",
    active = false, -- the view is up (MGE.isPlacing counts it)
    picking = false, -- the next click picks the reference
}
MGE.Align = Align

local REF_COLOR = { 1, 0.85, 0.2, 1 }

---@type table? the running view: targets, ref, offsets, bar, what to put back
local view = nil

---@param ref FileParserEnvObj
---@return string
local function refName(ref)
    return ref.kind == "atmo" and "an atmo object" or ("object " .. ref.id)
end

local AXIS_NAMES = { "X", "Y", "Z" }

---@param mode string
---@return boolean Touch or -Touch: contact, one axis
local function contact(mode) return mode == "touch" or mode == "-touch" end

---Lights an axis: Touch and -Touch take one (meeting on two would only join corners), the others any number
---@param i integer
function Align.clickAxis(i)
    if contact(Align.mode) then
        Align.axes = { i == 1, i == 2, i == 3 }
    else
        Align.axes[i] = not Align.axes[i]
    end
end

---Switching to Touch keeps one of the lit axes: Z first
---@param mode string
function Align.setMode(mode)
    Align.mode = mode
    if not contact(mode) then return end
    local keep = Align.axes[3] and 3 or Align.axes[1] and 1 or Align.axes[2] and 2 or 3
    Align.axes = { keep == 1, keep == 2, keep == 3 }
end

---What the lit buttons do, in words
---@param each boolean
---@param name string the reference
---@return string
function Align.describe(each, name)
    local lit = {}
    for i = 1, 3 do
        if Align.axes[i] then lit[#lit + 1] = AXIS_NAMES[i] end
    end
    if #lit == 0 then return "Light X, Y or Z" end
    local axes = table.concat(lit, " and ")
    local who = each and "Each object" or "The selection"
    if contact(Align.mode) then
        return who .. " sits against " .. name .. "'s " .. (Align.mode == "touch" and "high " or "low ") .. axes .. " side"
    end
    if Align.mode == "center" then return who .. "'s center lines up with " .. name .. "'s on " .. axes end
    return who .. "'s " .. (Align.mode == "min" and "low " or "high ") .. axes ..
        (#lit > 1 and " sides line" or " side lines") .. " up with " .. name .. "'s"
end

local function restorePreview()
    if MGE.AtmoLayer then MGE.AtmoLayer.live = nil end
    MGE.Transforms.restoreLive(view.targets)
end

local function preview()
    view.offsets = MGE.Transforms.alignOffsets(view.targets, view.ref, Align.axes, Align.mode, MGE.Config.snapEach)
    MGE.Transforms.previewMoves(view.targets, view.offsets)
    if MGE.AtmoLayer then MGE.AtmoLayer.live = { moves = view.offsets } end
end

---Ends the view and brings MGE's window back
---@param restore boolean put the previewed objects back (not after a mod switch: they're gone)
local function stop(restore)
    if not view then return end
    if restore then restorePreview() elseif MGE.AtmoLayer then MGE.AtmoLayer.live = nil end
    local v = view
    view, Align.active = nil, false
    MGE.Highlight.placement = nil
    MGE.WorldSelect.clicksOff = false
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

---Cancel / Esc: everything as it was
function Align.cancel() stop(true) end

---A new mod took the world: the view goes, nothing to put back
function Align.drop() stop(false) end

local function apply()
    if not view then return end
    local targets, offsets = view.targets, view.offsets
    stop(true) -- the window back first: moving may reload
    MGE.Transforms.moveEach(targets, offsets)
end

local function buildBar()
    local w, pad, gap, rowH = px(620), px(6), px(18), px(28)
    local h = pad * 2 + (Widgets.INFO_HEIGHT + 4) * 2 + rowH * 2 + 4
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
    bar:addChild({ pos = { pad, pad }, size = { inner, Widgets.INFO_HEIGHT } }):addAdaptedText(
        "Align to " .. refName(view.ref) .. "    (drag: camera, Esc: cancel)", nil, nil, Widgets.FONT, CENTERMID,
        Widgets.TEXT_SCALE_SMALL, nil, nil)

    ---@type { button: UIElement, lit: fun(): boolean }[]
    local lights = {}
    local top = pad + Widgets.INFO_HEIGHT + 4
    local says = bar:addChild({ pos = { pad, top + rowH * 2 + 8 }, size = { inner, Widgets.INFO_HEIGHT } })
    local function relight()
        for _, l in ipairs(lights) do l.button.bgColor = l.lit() and Widgets.ACTIVE_COLOR or Widgets.STYLE.bg end
        Widgets.infoText(says, Align.describe(MGE.Config.snapEach, refName(view.ref)))
    end
    local unit = (inner - gap * 2) / 10 -- 3 axes, 5 modes, Each / Group
    ---A group of choices, lit as they are; a click changes and previews
    local function group(x, choices, popup)
        local holder = bar:addChild({ pos = { pad + x, top }, size = { unit * #choices, rowH } })
        local items = {}
        for i, c in ipairs(choices) do
            items[i] = { label = c.label, onClick = function()
                c.click()
                preview()
                relight()
            end }
        end
        for i, button in ipairs(Widgets.buttonRow(holder, 0, rowH, items, Widgets.GAP)) do
            lights[#lights + 1] = { button = button, lit = choices[i].lit }
            Widgets.popupBelow(button, popup)
        end
    end

    local axes = {}
    for i, label in ipairs({ "X", "Y", "Z" }) do
        axes[i] = { label = label, lit = function() return Align.axes[i] end, click = function() Align.clickAxis(i) end }
    end
    group(0, axes, "The axes to line up on (Touch: one).")
    local modes = {}
    for i, m in ipairs({ { "-Touch", "-touch" }, { "Min", "min" }, { "Center", "center" }, { "Max", "max" },
        { "Touch", "touch" } }) do
        modes[i] = { label = m[1], lit = function() return Align.mode == m[2] end,
            click = function() Align.setMode(m[2]) end }
    end
    group(unit * 3 + gap, modes, "Low to high along the axis:\n-Touch: against its low side.\nMin / Max: the " ..
        "low / high sides line up.\nCenter: centers.\nTouch: against its high side (Z: on top).")
    local function setEach(value)
        MGE.Config.snapEach = value
        MGE.Config.save()
    end
    group(unit * 8 + gap * 2, {
        { label = "Each", lit = function() return MGE.Config.snapEach end, click = function() setEach(true) end },
        { label = "Group", lit = function() return not MGE.Config.snapEach end, click = function() setEach(false) end },
    }, "Each: every selected object by itself.\nGroup: the selection moves as one.\nShift-drag too.")

    local actions = bar:addChild({ pos = { pad, top + rowH + 4 }, size = { inner, rowH } })
    Widgets.buttonRow(actions, 0, rowH, {
        -- Cancel on the left, like other backing-out buttons
        { label = TB_MENU_LOCALIZED.BUTTONCANCEL, onClick = Align.cancel },
        { label = "Pick another", onClick = function()
            Align.cancel()
            Align.pick()
        end },
        { label = "Apply", onClick = apply },
    }, Widgets.GAP)
    relight()
end

---The view for the current selection against ref
---@param ref FileParserEnvObj
function Align.open(ref)
    if view or MGE.overlayOpen() then return end
    local targets = {}
    for _, obj in ipairs(MGE.ModData.getEditSelection()) do
        if obj == ref then return MGE.say("click an object that isn't selected") end
        targets[#targets + 1] = obj
    end
    if #targets == 0 then return end

    local window = MGE.Main.window
    view = { targets = targets, ref = ref, mode = MGE.Gizmo.mode, windowShown = window.displayed == true }
    Align.active = true
    MGE.Gizmo.setMode("none")
    MGE.WorldSelect.clicksOff = true -- clicks don't change the selection, drags turn the camera
    if view.windowShown then window:hide(false) end
    -- the reference outlined
    local min, max = MGE.Transforms.bounds({ ref })
    local box = { pos = {}, frame = MGE.Mat3.IDENTITY, sides = {} }
    for i = 1, 3 do box.pos[i], box.sides[i] = (min[i] + max[i]) / 2, max[i] - min[i] end
    MGE.Highlight.placement = function() MGE.Highlight.drawBox(box, REF_COLOR, 0, true) end
    buildBar()
    preview()
end

---Picks the reference in the world, then opens the view; again: cancels
function Align.pick()
    local WorldSelect = MGE.WorldSelect
    if Align.picking then
        WorldSelect.cancelPick()
        return
    end
    if #MGE.ModData.getEditSelection() == 0 then return MGE.say("select the objects to align first") end
    local function refresh()
        if MGE.EditorRows then MGE.EditorRows.refreshBlocks({ "core" }) end
    end
    WorldSelect.startPick(function(ref) Align.open(ref) end, function()
        Align.picking = false
        refresh()
    end, true)
    Align.picking = true
    refresh()
    MGE.say("click the object to align to (Esc cancels)")
end

table.insert(MGE.onQuit, function() stop(true) end)

return Align
