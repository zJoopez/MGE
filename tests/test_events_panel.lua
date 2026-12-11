-- ui/editor_events.lua, ui/event_editor.lua, ui/event_view.lua: the Events group's list (Rows / Widgets stubbed,
-- clicks and typing recorded), the picked event's ghost (Highlight.preview) and gizmo (Gizmo.previewTarget), the
-- editor overlay (written when it closes) and its world view (Gizmo.targetOverride)
local T = ...
local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local Events = MGE.Events
local Mat3 = MGE.Mat3

local saved = { Rows = MGE.EditorRows, Widgets = MGE.Widgets, Highlight = MGE.Highlight, Gizmo = MGE.Gizmo,
    GizmoMath = MGE.GizmoMath, Transforms = MGE.Transforms, Main = MGE.Main, parsed = ModData.parsed,
    jointIds = ModData.jointIds, WorldSelect = MGE.WorldSelect, overlayOpen = MGE.overlayOpen,
    UIElement = rawget(_G, "UIElement"), WIN_W = rawget(_G, "WIN_W"), add_hook = add_hook }

---@type { rows: string[], notes: string[], buttons: table[], inputs: table[], panel: table?, drawn: table[] }
local ui
local commits, refreshes = 0, 0
local pick = nil ---@type { done: function, ended: function }? the world pick started
local later = nil ---@type function? the editor's next-frame rebuild

local function element(w, h, parent)
    local e = { size = { w = w or 300, h = h or 24 }, pos = { x = 0, y = 0 }, parent = parent, children = {},
        displayed = true }
    function e:addChild(o)
        local c = element(o.size[1], o.size[2], self)
        self.children[#self.children + 1] = c
        return c
    end
    function e:addAdaptedText(a, b) self.text = type(a) == "string" and a or b end
    function e:kill()
        self.destroyed = true
        for _, c in ipairs(self.children) do c:kill() end
    end
    function e:hide() self.displayed = false end
    function e:show() self.displayed = true end
    return e
end

---@return boolean not killed, nor any parent
local function alive(e)
    while e do
        if e.destroyed then return false end
        e = e.parent
    end
    return true
end

local function button(parent, rect, label, onClick)
    local b = parent:addChild({ size = { rect.w, rect.h } })
    b.label, b.onClick = label, onClick
    ui.buttons[#ui.buttons + 1] = b
    return b
end

local Widgets = {
    INSET = 1, GAP = 2, PANEL_STYLE = {}, BAR_COLOR = {}, FONT = 0, TEXT_SCALE = 1, TEXT_SCALE_SMALL = 1,
    BUTTON_TEXT_SCALE = 1, ROW_H = 24, INFO_HEIGHT = 18, TITLE_SCALE = 1, CONTENT_BG = {},
    px = function(n) return n end,
    button = button,
    iconButton = function(parent, rect, image, onClick)
        return button(parent, rect, image:match("(%w+)%.tga$"), onClick)
    end,
    light = function(btn, on) btn.lit = on end,
    popupBelow = function(e, message) e.popup = message end,
    releaseKeyboard = function() end,
    overlay = function(key, opts)
        local o = element()
        local box = o:addChild({ size = { opts.w, opts.h } })
        local kill = o.kill
        function o:kill()
            if self.destroyed then return end
            kill(self)
            if opts.onKill then opts.onKill() end
            MGE[key] = nil
        end
        MGE[key] = o
        ui.opened = (ui.opened or 0) + 1
        return o, box
    end,
}
MGE.Widgets = Widgets
MGE.EditorRows = {
    object = {},
    atmoShown = function() return ui.atmo == true end,
    commitEdit = function() commits = commits + 1 end,
    refreshBlocks = function() refreshes = refreshes + 1 end,
    createRow = function(label, parent)
        ui.rows[#ui.rows + 1] = label
        local row = parent:addChild({ size = { parent.size.w, 24 } })
        row.label = label
        return row, 66, parent.size.w - 66
    end,
    createNote = function(_, text)
        ui.rows[#ui.rows + 1] = "note"
        ui.notes[#ui.notes + 1] = text
    end,
    createToggleButtonRow = function(label, parent, toggles)
        ui.rows[#ui.rows + 1] = label
        for _, t in ipairs(toggles) do button(parent, { w = 10, h = 10 }, t.label, t.onClick) end
    end,
    createInput = function(container, onInput, placeholder, opts)
        local row = container.parent
        local first = row.children[1]
        local input = { textfieldstr = { "" }, placeholder = placeholder, onInput = onInput, opts = opts,
            parent = container, row = row.label or (first and first.label == nil and first.text) or nil }
        ui.inputs[#ui.inputs + 1] = input
        return input
    end,
    numberHint = function(v) return { text = string.format("%g", v), value = v } end,
    degreeHint = function(v) return { text = string.format("%d", math.floor(v + 0.5)), value = v } end,
}
MGE.Highlight = { preview = nil }
MGE.Gizmo = { previewTarget = nil }
-- read by the module when used (the suite loads neither)
local gizmoMath = MGE.GizmoMath or { add = function(a, b) return { a[1] + b[1], a[2] + b[2], a[3] + b[3] } end }
local transforms = MGE.Transforms or
    { applySideFactors = function(s, f) return { s[1] * f[1], s[2] * f[2], s[3] * f[3] } end }
dofile(MGE.scriptPath .. "ui/editor_events.lua")
local build, preview, target = MGE.EditorRows.object.events, MGE.Highlight.preview, MGE.Gizmo.previewTarget
local buildAtmo = MGE.EditorRows.object.atmoEvents
local Gizmo, Highlight = MGE.Gizmo, MGE.Highlight

local MOD = [[
version 15
env_obj 1
    shape box
    pos 1 2 3
    sides 1 1 1
    flag 0
    #atmoplay events 0 move 0 0 1; 50 rot 0 0 90
env_obj 2
    shape box
    pos 5 5 5
    sides 2 2 2
    flag 8
env_obj 3
    shape box
    pos 0 0 0
    sides 1 1 1
    flag 8
]]

local function setup()
    local lines = {}
    for line in (MOD .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    ModData.parsed = FileHandler.parseLines(lines)
    ModData.jointIds = {}
    MGE.GizmoMath, MGE.Transforms, MGE.Gizmo, MGE.Highlight = gizmoMath, transforms, Gizmo, Highlight
    MGE.Main = { window = element(), listTab = "objects", activeTabs = { objects = "atmoplay", atmo = "atmoplay" },
        openGroups = { objAtmoplay = "events", atmoplay = "events" }, updateWindow = function() end, selectionMade = function() end,
        applyTab = function() end }
    MGE.overlayOpen = function() return MGE.eventsOverlay ~= nil or MGE.eventsListOverlay ~= nil end
    pick = nil
    MGE.WorldSelect = {
        startPick = function(done, ended, atmo) pick = { done = done, ended = ended, atmo = atmo } end,
        cancelPick = function()
            local p = pick
            pick = nil
            if p then p.ended() end
        end,
    }
    Gizmo.mode, Gizmo.modeListeners, Gizmo.targetOverride = "none", {}, nil
    Gizmo.cancel = function() end
    Gizmo.setMode = function(mode)
        Gizmo.mode = mode
        for _, listener in ipairs(Gizmo.modeListeners) do listener() end
    end
    Gizmo.toggle = function(mode) Gizmo.setMode(Gizmo.mode == mode and "none" or mode) end
    Highlight.previewColor = { 1, 0.6, 0 }
    Highlight.drawBox = function(box, color) ui.drawn[#ui.drawn + 1] = { box = box, color = color } end
    UIElement = { new = function(_, o) return element(o.size[1], o.size[2]) end }
    WIN_W = 1000
    later = nil
    add_hook = function(_, set, fn)
        if set:match("event_editor") then later = fn end
    end
    commits, refreshes = 0, 0
    ui = { rows = {}, notes = {}, buttons = {}, inputs = {}, drawn = {} }
    return ModData.parsed.env_obj
end

local function rebuild()
    if ui.panel then ui.panel:kill() end
    ui.rows, ui.notes = {}, {}
    ui.panel = element(400, 240)
    local fn = ui.atmo and buildAtmo or build
    fn(ui.panel, ModData.getEditSelection())
end

local function find(label)
    for _, b in ipairs(ui.buttons) do
        if (b.label == label or b.text == label) and alive(b) then return b end
    end
    return nil
end

---Clicks a button; the panel rebuilds as the commit's reload would
local function click(label)
    local b = find(label)
    assert(b and b.onClick, "no button " .. tostring(label))
    b.onClick()
    rebuild()
end

---The row's number fields, in order
local function inputs(row)
    local out = {}
    for _, input in ipairs(ui.inputs) do
        if input.row == row and alive(input.parent) then out[#out + 1] = input end
    end
    return out
end

---Types into the row's k-th number field and presses Enter
local function typeIn(row, k, text)
    local input = inputs(row)[k]
    assert(input, "no field " .. k .. " on " .. row)
    input.textfieldstr[1] = text
    input.onInput()
    if later then -- the editor's next frame
        local fn = later
        later = nil
        fn()
    end
    rebuild()
end

---@return string the object's first event
local function first(obj) return (Events.textOf(obj) or ""):match("^[^;]*") end

---@return string the object's last event
local function last(obj) return (Events.textOf(obj) or ""):match("[^;]*$"):match("^%s*(.-)$") end

---Clicks the k-th visible line's icon ("edit" or "trash")
local function icon(name, k)
    local found = {}
    for _, b in ipairs(ui.buttons) do
        if b.label == name and alive(b) then found[#found + 1] = b end
    end
    found[k].onClick()
    rebuild()
end

---@return string the open editor's row labels ("-": a row without one), its title left out
local function editorRows()
    local o = MGE.eventsOverlay
    assert(o, "the editor isn't open")
    local content = nil
    for _, c in ipairs(o.children[1].children) do
        if not c.destroyed then content = c end
    end
    local labels = {}
    for i, row in ipairs(content.children) do
        if i > 1 then
            local l = row.children[1]
            labels[#labels + 1] = (l and l.label == nil and l.text) or "-"
        end
    end
    return table.concat(labels, ",")
end

---A test with the stubs in place (the modules keep the ones they read at load), then everything put back
local function using(fn)
    return function()
        local ok, err = pcall(fn)
        if MGE.eventsListOverlay then MGE.eventsListOverlay:kill() end
        if MGE.EventView.active then MGE.EventView.back() end
        if MGE.eventsOverlay then MGE.eventsOverlay:kill() end
        MGE.EditorRows, MGE.Widgets, MGE.Highlight, MGE.Gizmo = saved.Rows, saved.Widgets, saved.Highlight, saved.Gizmo
        MGE.GizmoMath, MGE.Transforms, MGE.Main = saved.GizmoMath, saved.Transforms, saved.Main
        MGE.WorldSelect, MGE.overlayOpen = saved.WorldSelect, saved.overlayOpen
        ModData.parsed, ModData.jointIds = saved.parsed, saved.jointIds
        UIElement, WIN_W, add_hook = saved.UIElement, saved.WIN_W, saved.add_hook
        assert(ok, err)
    end
end

T.test("events panel: nothing selected: what to do, select the ones with events, the update rate", using(function()
    local objects = setup()
    rebuild()
    T.eq(ui.notes[1], "Select objects to give them events.", "a note, not an empty page")
    T.eq(ui.rows[3], "Update", "the mod's rate")
    T.eq(inputs("Update")[1].placeholder.text, "1", "1 at first")
    T.eq(ui.notes[2], "No Chase, Face, Orbit or Bob yet.", "nothing to estimate")
    typeIn("Update", 1, "3")
    T.eq(Events.rate(), 3, "set")
    T.eq(commits, 1, "one undo step")
    click("Select the 1 with events")
    T.ok(objects[1].selected and not objects[2].selected, "selected")
    T.eq(ui.rows[1], "Events", "the group's rows now")
end))

T.test("events panel: a list only; a click picks, the ghost and the gizmo edit it", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    T.eq(table.concat(ui.rows, ","), "Events,1,2", "the actions and the lines")
    T.ok(find("at 0  >  Move 0 0 1").lit, "the first picked")
    local g = preview()[1]
    T.nearList(g.pos, { 1, 2, 4 }, 1e-9, "the ghost where the move leaves it")
    T.eq(target("rotate"), false, "another tool: no gizmo")
    local t = target("move")
    t.previewMove({ 1, 0, 0 })
    T.nearList(preview()[1].pos, { 2, 2, 4 }, 1e-9, "dragged")
    t.moveBy({ 1, 0, 0 })
    T.eq(Events.textOf(objects[1]), "0 move 1 0 1; 50 rot 0 0 90", "released: the move grows")
    T.eq(commits, 1, "one undo step")
    T.nearList(preview()[1].pos, { 2, 2, 4 }, 1e-9, "the drag is over")

    click("at 50  >  Turn 0 0 90")
    g = preview()[1]
    T.nearList(g.pos, { 2, 2, 4 }, 1e-9, "turned where the move left it")
    local turn = Mat3.fromRotLine({ 90, 0, 0 })
    target("rotate").rotateByMatrix(turn)
    local items = Events.items(Events.textOf(objects[1]))
    local want = Mat3.mul(turn, Mat3.fromRotLine({ 0, 0, 90 }))
    local v = items[2].values
    local got = Mat3.fromRotLine({ Events.mid(v[1]), Events.mid(v[2]), Events.mid(v[3]) })
    for r = 1, 3 do T.nearList(got[r], want[r], 1e-4, "the turn composed, row " .. r) end
end))

T.test("events panel: Add, trash, pages of 8, mixed and shared selections", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    click("Add")
    T.eq(last(objects[1]), "100 pos 1 2 4", "one object: Place after the last, where its events leave it")
    T.ok(find("at 100  >  Place 1 2 4").lit, "the new one picked")
    icon("trash", 1)
    T.eq(Events.textOf(objects[1]), "50 rot 0 0 90; 100 pos 1 2 4", "removed")
    T.ok(find("at 100  >  Place 1 2 4").lit, "the picked one stays picked")

    objects[1].selected = nil
    objects[2].selected = true
    rebuild()
    T.eq(ui.notes[1], "No events yet: Add one.", "none yet")
    for _ = 1, 9 do click("Add") end
    T.eq(table.concat(ui.rows, ","), "Events,9", "the last on its page")
    click("<")
    T.eq(table.concat(ui.rows, ","), "Events,1,2,3,4,5,6,7,8", "a page back")
    click(">")
    T.eq(find(">").onClick, nil, "no further")
    objects[1].selected = true
    rebuild()
    T.eq(ui.notes[1], "The selected objects have different events.", "mixed")
    objects[1].selected = nil
    objects[3].selected = true
    Events.setText(objects[3], Events.textOf(objects[2]))
    rebuild()
    T.eq(target("move"), nil, "several selected: the gizmo moves them, no ghost")
    click("Add")
    T.eq(Events.items(Events.textOf(objects[3]))[10].kind, "move", "several: Move by 0")
    T.eq(Events.textOf(objects[2]), Events.textOf(objects[3]), "written to both")
end))

T.test("events editor: its rows; typing applies on Enter or closing; one undo step; Do, Prev / Next", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    icon("edit", 1)
    T.ok(MGE.eventsOverlay ~= nil, "open")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,Move by,+/-,-", "an at event's rows, the footer last")
    T.eq(inputs("Frame")[1].placeholder.text, "0", "frame as a whole number")
    T.eq(inputs("Repeat")[1].placeholder.text, "0", "no repeat")
    typeIn("Frame", 2, "20")
    T.eq(commits, 0, "nothing written while it's open")
    inputs("Move by")[3].textfieldstr[1] = "5" -- typed, no Enter
    click("Close")
    T.ok(MGE.eventsOverlay == nil, "closed")
    T.eq(Events.textOf(objects[1]), "0~20 move 0 0 5; 50 rot 0 0 90", "written when it closes, typing included")
    T.eq(commits, 1, "one undo step")

    icon("edit", 1)
    click("Size")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,Size,+/-,-", "Size's rows")
    typeIn("Size", 2, "-3")
    typeIn("Repeat", 1, "20")
    T.eq(#inputs("Repeat"), 3, "every: its +/- and times show")
    typeIn("Repeat", 3, "5")
    click("Next >")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,Angle,+/-,-", "the next event")
    T.eq(find("Next >").onClick, nil, "the last")
    click("< Prev")
    click("Close")
    T.eq(Events.textOf(objects[1]), "0~20 every 20 x5 sides 1 3 1; 50 rot 0 0 90", "from its size then, sizes positive")
    T.eq(commits, 2, "one more")
    T.ok(find("at 0~20 every 20 x5  >  Size 1 3 1").lit, "picked in the list")

    objects[1].selected = nil
    objects[2].selected = true
    rebuild()
    click("Add")
    icon("edit", 1)
    local speed = find("Speed")
    T.ok(speed ~= nil and speed.onClick == nil and speed.popup == "Dynamic objects only.", "static: Speed off, why")
    click("Close")
end))

T.test("events editor: triggers: an area box, player, joints, once / each, wait, objects picked", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    icon("edit", 1)
    click("Enters")
    T.eq(editorRows(), "When,Player,Area at,Size,Fires,Do,-,Move by,+/-,-", "Enters' rows")
    T.eq(table.concat({ inputs("Area at")[1].placeholder.text, inputs("Area at")[2].placeholder.text,
        inputs("Area at")[3].placeholder.text, inputs("Size")[1].placeholder.text }, " "), "1 2 3 2",
        "a new area: around the object, 2 a side")
    click("P2")
    typeIn("Player", 1, "3")
    typeIn("Area at", 3, "0.5")
    typeIn("Size", 1, "-4")
    click("Each time")
    typeIn("Fires", 1, "30")
    typeIn("Fires", 2, "5")
    click("Close")
    T.eq(first(objects[1]), "enter p2 box 1 2 0.5 4 2 2 3 each wait 25~35 move 0 0 1", "written")
    T.ok(find("P2 enters area each, wait 25~35  >  Move 0 0 1") ~= nil, "the line says it")

    icon("edit", 1)
    click("Object in")
    T.eq(editorRows(), "When,Object,Area at,Size,Fires,Do,-,Move by,+/-,-", "Object in's rows")
    click("#2")
    T.ok(pick ~= nil and MGE.eventsOverlay == nil, "a world pick, the editor away")
    pick.done(objects[3])
    pick.ended()
    T.ok(MGE.eventsOverlay ~= nil and find("#3") ~= nil, "back with the picked object")
    click("Close")
    T.eq(first(objects[1]), "inside #3 box 1 2 0.5 4 2 2 each wait 25~35 move 0 0 1",
        "the area stays; once / each and the wait too")

    icon("edit", 1)
    click("Touches")
    T.ok(find("This one").lit, "its own")
    click("Another")
    pick.done(objects[2])
    pick.ended()
    T.ok(find("#2").lit, "another")
    click("Close")
    T.eq(first(objects[1]), "touch any #2 each wait 25~35 move 0 0 1", "touch another")
    icon("edit", 1)
    click("At frame")
    click("Close")
    T.eq(first(objects[1]), "100 move 0 0 1", "back to a frame: after the others")
    T.eq(commits, 6, "a step each time it closed, and before each pick")

    Events.setText(objects[1], "touch any move 0 0 1")
    rebuild()
    icon("edit", 1)
    click("Another")
    local opened = ui.opened
    icon("edit", 1) -- the panel stays usable during a pick
    T.ok(pick == nil and ui.opened == opened + 1, "the pick dropped, the editor opened once")
    click("Close")
    T.eq(first(objects[1]), "touch any move 0 0 1", "unchanged")
end))

T.test("events editor: a pick writes first, panel changes during it stay; it writes to its own objects", using(function()
    local objects = setup()
    objects[1].selected = true
    Events.setText(objects[1], "touch any move 0 0 1")
    rebuild()
    icon("edit", 1)
    typeIn("Move by", 3, "2")
    click("Another")
    T.eq(Events.textOf(objects[1]), "touch any move 0 0 2", "written before the pick")
    click("Add") -- the panel during the pick
    pick.done(objects[2])
    pick.ended()
    T.ok(find("#2").lit, "back with the picked object")
    objects[3].selected = true -- Ctrl+A works under the editor
    click("Close")
    T.eq(Events.textOf(objects[1]), "touch any #2 move 0 0 2; 0 pos 1 2 5", "the panel's Add kept")
    T.eq(Events.textOf(objects[3]), nil, "nothing written to what got selected meanwhile")
end))

T.test("events editor: ongoing actions: time, player, body part list, speed, orbit, bob, face", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    icon("edit", 1)
    click("Chase")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,Toward,Part,For,-", "Chase's rows")
    T.eq(inputs("For")[1].placeholder.text, "0", "runs to the end")
    typeIn("For", 1, "200")
    click("P1")
    click("Chest")
    T.ok(MGE.eventsListOverlay ~= nil, "the body parts over the editor")
    click("Head")
    T.ok(MGE.eventsListOverlay == nil and find("Head") ~= nil, "picked")
    typeIn("Part", 2, "1")
    click("Close")
    T.eq(first(objects[1]), "0 chase p1 head 3~5 for 200", "player, part, speed, time")

    icon("edit", 1)
    typeIn("For", 2, "50")
    click("Orbit")
    click("Close")
    T.eq(first(objects[1]), "0 orbit -1 2 2 for 150~250", "2 away from where it is; the time kept")
    icon("edit", 1)
    click("Bob")
    T.eq(#inputs("Swing"), 4, "x y z and the time")
    typeIn("Swing", 4, "0")
    click("Close")
    T.eq(first(objects[1]), "0 bob 0 0 1 1 for 150~250", "the time at least 1")
    icon("edit", 1)
    click("Face")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,Toward,Part,For,-", "no numbers")
    typeIn("For", 1, "0")
    click("Close")
    T.eq(first(objects[1]), "0 face near", "0: till the end")
    icon("edit", 1)
    click("Move")
    click("Close")
    T.eq(first(objects[1]), "0 move 0 0 0", "back to an instant one")
end))

T.test("events editor: Face's side; Shoot out of another object's side, the gun picked in the world", using(function()
    local objects = setup()
    objects[1].selected = true
    rebuild()
    icon("edit", 1)
    click("Face")
    click("-y")
    click("Close")
    T.eq(first(objects[1]), "0 face near -y", "the side turned toward them")
    icon("edit", 1)
    T.eq(find("z").onClick, nil, "up / down: with Tilt only")
    click("Tilt")
    click("z")
    click("Close")
    T.eq(first(objects[1]), "0 face near z tilt", "tilted, its top at them")
    icon("edit", 1)
    click("Tilt")
    click("Close")
    T.eq(first(objects[1]), "0 face near", "Tilt off: back to its x side")
    icon("edit", 1)
    click("Shoot")
    T.eq(editorRows(), "When,Frame,Repeat,Do,-,From,Speed,-", "Shoot's rows")
    T.ok(find("#2") ~= nil and find("x").lit, "a static gun, out of its x side")
    click("z")
    typeIn("Speed", 2, "2")
    click("#2")
    pick.done(objects[1]) -- itself: not taken
    pick.ended()
    T.ok(find("#2") ~= nil, "not out of itself")
    click("#2")
    pick.done(objects[3])
    pick.ended()
    click("Close")
    T.eq(first(objects[1]), "0 shoot #3 z 8~12", "gun, side, speed +/-")
    T.ok(find("at 0  >  Shoot 8~12 from #3 z") == nil and find("at 0  >  Shoot from #3 z 8~12") ~= nil, "the line")
    objects[1].selected = nil
    objects[2].selected = true
    rebuild()
    click("Add")
    icon("edit", 1)
    local shoot = find("Shoot")
    T.ok(shoot ~= nil and shoot.onClick == nil and shoot.popup == "Dynamic objects only, not joined ones.",
        "static: off, why")
    click("Close")
end))

T.test("events editor: After off with one event; numbers follow a removed earlier event", using(function()
    local objects = setup()
    objects[1].selected = true
    Events.setText(objects[1], "0 move 0 0 1")
    rebuild()
    icon("edit", 1)
    local after = find("After")
    T.ok(after ~= nil and after.onClick == nil and after.popup == "Needs another event.", "one event: off")
    click("Close")
    Events.setText(objects[1], "0 move 0 0 1; 50 rot 0 0 90; 60 pos 0 0 0")
    rebuild()
    icon("edit", 3)
    click("After")
    click("Close")
    T.eq(last(objects[1]), "after 2 pos 0 0 0", "after the one before")
    icon("trash", 1)
    T.eq(Events.textOf(objects[1]), "50 rot 0 0 90; after 1 pos 0 0 0", "still after the turn")
    icon("trash", 1)
    T.eq(Events.textOf(objects[1]), "50 pos 0 0 0", "its follower starts as it did")
    Events.setText(objects[1], "touch p1 each wait 5 move 0 0 1; after 1 wait 10~20 rot 0 0 90; after 2 each pos 0 0 0")
    rebuild()
    icon("trash", 2)
    T.eq(Events.textOf(objects[1]), "touch p1 each wait 5 move 0 0 1; after 1 wait 10~20 pos 0 0 0",
        "a chain closes over the gap: the waits add, once stays once")
end))

T.test("events world view: area and result by the gizmo, Done / Esc back to the editor", using(function()
    local objects = setup()
    objects[1].selected = true
    Events.setText(objects[1], "enter any box 1 2 3 2 2 2 move 0 0 1")
    rebuild()
    icon("edit", 1)
    click("In the world")
    local View = MGE.EventView
    T.ok(View.active and MGE.eventsOverlay == nil, "the view, the editor away")
    T.ok(not MGE.Main.window.displayed and MGE.WorldSelect.clicksOff, "window hidden, clicks off")
    T.eq(Gizmo.mode, "move", "the area: Move")
    T.ok(find("Area").lit, "editing the area")
    local override = Gizmo.targetOverride ---@cast override function
    T.eq(override("rotate"), nil, "areas don't turn")
    local t = override("move")
    t.previewMove({ 1, 0, 0 })
    ui.drawn = {}
    Highlight.placement()
    T.nearList(ui.drawn[1].box.pos, { 2, 2, 3 }, 1e-9, "the area dragged")
    T.nearList(ui.drawn[2].box.pos, { 1, 2, 4 }, 1e-9, "the result: where the move leaves it")
    t.moveBy({ 1, 0, 0 })
    override("scale").scaleBy({ 2, 1, 1 })
    click("Result")
    T.eq(Gizmo.mode, "move", "Move's tool")
    T.eq(find("Rotate").onClick, nil, "other tools off")
    override("move").moveBy({ 0, 0, 1 })
    click("Done")
    T.ok(not View.active and MGE.Main.window.displayed, "the window back")
    T.eq(Gizmo.mode, "none", "the tool as before")
    T.ok(MGE.eventsOverlay ~= nil, "the editor back")
    T.eq(commits, 0, "nothing written yet")
    click("In the world")
    View.back() -- Esc
    T.ok(MGE.eventsOverlay ~= nil, "Esc: the editor back")
    click("Close")
    T.eq(Events.textOf(objects[1]), "enter any box 2 2 3 4 2 2 move 0 0 2", "area moved and sized, the move grown")
    T.eq(commits, 1, "one undo step")

    objects[2].selected = true
    Events.setText(objects[1], "0 move 0 0 1")
    Events.setText(objects[2], "0 move 0 0 1")
    rebuild()
    icon("edit", 1)
    T.eq(find("In the world").onClick, nil, "several selected, no area: nothing to place")
end))

---@return boolean some text in the open editor
local function editorSays(text)
    local function walk(e)
        if e.text == text and alive(e) then return true end
        for _, c in ipairs(e.children or {}) do
            if walk(c) then return true end
        end
        return false
    end
    return MGE.eventsOverlay ~= nil and walk(MGE.eventsOverlay)
end

---An atmo object as the Atmo list holds it
local function atmoObject(name, props)
    local lines = {}
    for key in pairs(props) do lines[#lines + 1] = { key = key } end
    table.sort(lines, function(a, b) return a.key < b.key end)
    return { kind = "atmo", atmoName = name, props = props, lines = lines }
end

T.test("events panel, Atmo list: props take every Do (Add places it), Shoot's ammo picked, Touch on itself",
    using(function()
        local objects = setup()
        local bullet = atmoObject("b1", { shape = "sphere", pos = "5 5 4.5", sides = "0.1 0.1 0.1", flag = "0",
            collide = "1 1" })
        local spare = atmoObject("b2", { shape = "sphere", pos = "5 5 3.5", sides = "0.1 0.1 0.1", flag = "0",
            collide = "1 1" })
        local wall = atmoObject("wall", { shape = "box", pos = "0 0 0", sides = "1 1 1", flag = "8", collide = "1 1" })
        local loose = atmoObject("loose", { shape = "box", pos = "9 9 1", sides = "0.3 0.3 0.3", flag = "0" })
        local unnamed = atmoObject(nil, { shape = "box", pos = "9 8 1", sides = "0.3 0.3 0.3", flag = "0",
            collide = "1 1" })
        ModData.parsed.atmo = { bullet, spare, wall, loose, unnamed }
        MGE.Main.listTab, ui.atmo = "atmo", true
        rebuild()
        T.eq(ui.notes[1], "Select atmo objects to give them events.", "nothing selected")
        loose.selected = true
        rebuild()
        T.eq(ui.notes[1], "Needs Collision (Props group) to take events.", "a prop never made real")
        loose.selected, bullet.selected = nil, true
        rebuild()
        click("Add")
        T.eq(bullet.props.events, "0 pos 5 5 4.5", "placed where it is")
        T.eq(commits, 1, "one undo step")
        icon("edit", 1)
        local speed = find("Speed")
        T.ok(speed ~= nil and speed.onClick ~= nil, "velocities on: a prop is dynamic")
        click("Shoot")
        T.eq(editorRows(), "When,Frame,Repeat,Do,-,From,Speed,Ammo,-", "Shoot's rows and the ammo")
        T.ok(find("This one") ~= nil and not editorSays("No such prop: no shots."), "its own copies by default")
        click("This one")
        T.ok(pick ~= nil and pick.atmo == true, "a pick among atmo objects")
        pick.done(wall)
        pick.ended()
        T.ok(find("This one") ~= nil and find("wall") == nil, "a static: not ammo")
        click("This one")
        pick.done(spare)
        pick.ended()
        T.ok(find("b2") ~= nil and find("This one") ~= nil, "b2's copies; This one goes back")
        click("b2")
        pick.done(unnamed)
        pick.ended()
        T.eq(unnamed.atmoName, "mge_1", "an unnamed prop gets a name")
        click("mge_1")
        pick.done(bullet)
        pick.ended()
        T.ok(find("mge_1") == nil and find("This one") ~= nil, "itself: its own copies")
        click("This one")
        pick.done(spare)
        pick.ended()
        click("Close")
        T.eq(bullet.props.events, "0 shoot #2 10 ammo b2", "written with its ammo")
        T.ok(find("at 0  >  Shoot from #2 10 ammo b2") ~= nil, "the line")
        icon("edit", 1)
        spare.atmoName = "gone"
        click("At frame") -- rebuilt
        T.ok(editorSays("No such prop: no shots."), "an ammo name no prop has")
        spare.atmoName = "b2"
        click("Touches")
        local own = find("This one")
        T.ok(own ~= nil and own.onClick ~= nil and own.lit, "touching the prop itself")
        click("Close")
        T.eq(bullet.props.events, "touch any shoot #2 10 ammo b2", "written to the prop")
        for _, obj in ipairs(objects) do obj.selected = nil end
        bullet.selected = nil
        rebuild()
        T.eq(ui.rows[2], "Events", "Select the 1 with events")
        ui.atmo = false
    end))

T.test("events panel, Atmo list: plain static shapes take place kinds (Add places it), the result's ghost; models none",
    using(function()
        setup()
        local door = atmoObject("door", { shape = "box", pos = "1 2 3", sides = "1 1 2", flag = "8" })
        local model = atmoObject("statue", { shape = "custom statue", pos = "0 0 0", flag = "8" })
        local child = atmoObject("arm", { shape = "box", pos = "0 0 1", flag = "8", parent = "door" })
        ModData.parsed.atmo = { door, model, child }
        MGE.Main.listTab, ui.atmo = "atmo", true
        model.selected = true
        rebuild()
        T.eq(ui.notes[1], "Only plain shapes move: not models, random,\nanimated, parented or parent ones.", "a model")
        model.selected, door.selected = nil, true
        rebuild()
        T.eq(ui.notes[1], "Only plain shapes move: not models, random,\nanimated, parented or parent ones.",
            "a parent: the game draws it with its child")
        ModData.parsed.atmo = { door, model }
        rebuild()
        T.eq(ui.notes[1], "No events yet: Add one.", "a plain static")
        click("Add")
        T.eq(door.props.events, "0 pos 1 2 3", "placed where it is")
        icon("edit", 1)
        local speed = find("Speed")
        T.ok(speed ~= nil and speed.onClick == nil and speed.popup == "Dynamic objects only.", "velocities off")
        click("Close")
        local boxes = preview()
        T.ok(boxes ~= nil and boxes[1] ~= nil, "the picked Place's ghost")
        T.nearList(boxes and boxes[1].pos or {}, { 1, 2, 3 }, 1e-9, "where the event puts it")
        door.selected = nil
        ui.atmo = false
    end))
