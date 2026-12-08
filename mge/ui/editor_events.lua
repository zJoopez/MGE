-- The Objects list's Events group (Atmo Play tab): the selection's events (utils/events.lua) as a paged list. A
-- click picks a line: with one object selected its result shows as a ghost the gizmo edits (Move: Place / Move,
-- Rotate: Turn, Scale: Size). The pencil opens the editor (ui/event_editor.lua), the trash removes. Several
-- selected objects with the same events are edited together. Nothing selected: the mod's update rate.
-- What the editor and the world view (ui/event_view.lua) share is MGE.EventsUI
local Rows = MGE.EditorRows
local ModData = MGE.ModData
local Widgets = MGE.Widgets
local Events = MGE.Events
local AP = MGE.AtmoPlay.Events
local AP_DYNAMICS = MGE.AtmoPlay.Dynamics
local Mat3 = MGE.Mat3
local numbers = MGE.FileHandler.numbers
local getSelected = ModData.getEditSelection
local atmoShown = Rows.atmoShown
local mid, spread, range = Events.mid, Events.spread, Events.range

local PAGE = 8 -- event lines a page: with the header and the actions row, the panel's 10
local NEXT_GAP = 50 -- frames between a new event and the last one
local TRASH = "../textures/menu/general/buttons/trash.tga"
local EDIT = "../textures/menu/general/buttons/edit.tga"
local LIST_OVERLAY = "eventsListOverlay"
local DEFAULT_PART = AP.PARTS.chest
local AREA_SIDE = 2 -- a new area's sides

---@class EventKindInfo
---@field button string
---@field label string the value row's
---@field help string
---@field mode GizmoMode? the gizmo tool that edits it

---@type table<string, EventKindInfo>
local KINDS = {
    pos = { button = "Place", label = "Position", help = "Puts it at x y z.", mode = "move" },
    move = { button = "Move", label = "Move by", help = "Moves it by x y z.", mode = "move" },
    rot = { button = "Turn", label = "Angle", help = "Turns it to x y z degrees.", mode = "rotate" },
    sides = { button = "Size", label = "Size", help = "Resizes it to x y z.", mode = "scale" },
    vel = { button = "Speed", label = "Speed", help = "Sets its speed along x y z." },
    spin = { button = "Spin", label = "Spin", help = "Sets its spin around x y z." },
    chase = { button = "Chase", label = "Chase", help = "Goes toward a player's body part." },
    face = { button = "Face", label = "Face", help = "Turns its x side toward a player." },
    orbit = { button = "Orbit", label = "Around", help = "Circles a point x y at its height." },
    bob = { button = "Bob", label = "Swing", help = "Swings out by x y z and back." },
    shoot = { button = "Shoot", label = "Speed", help = "Fires it out of another object's side." },
}

local WHEN_ORDER = { "at", "enter", "touch", "inside", "points", "dismember", "after" }
---@type table<string, { button: string, help: string }>
local WHENS = {
    at = { button = "At frame", help = "At a frame of the fight. Can repeat." },
    enter = { button = "Enters", help = "A player gets into an area." },
    touch = { button = "Touches", help = "A player touches an object." },
    inside = { button = "Object in", help = "An object gets into an area." },
    points = { button = "Points", help = "A player's points reach a number." },
    dismember = { button = "Dismembers", help = "A player loses this many joints." },
    after = { button = "After", help = "Another of its events happens." },
}

local WHO_ORDER = { "any", "p1", "p2", "p3", "p4" }

local HELP = "Changes in fights, with Atmo Play: When\n" ..
    "something happens, Do something. Click an\n" ..
    "event to pick it, the pencil edits it. One\n" ..
    "object selected: the gizmo edits the picked\n" ..
    "Place / Move / Turn / Size's ghost.\n" ..
    "Chase, Face, Orbit and Bob update at the mod's\n" ..
    "rate: set it with nothing selected."

local ATMO_HELP = "Props shoot out of a mod object when\n" ..
    "something happens, with Atmo Play. A shot takes\n" ..
    "the nearest free prop of this kind within 4 of\n" ..
    "the gun: keep some there. Pick an event, the\n" ..
    "pencil edits it."

local RATE_HELP = "How often Chase, Face, Orbit and Bob move\n" ..
    "their objects. Higher: smaller replays, jumpier\n" ..
    "moves. 1: every frame."

local picked = nil ---@type integer? the picked event's index
local pickedFor = nil ---@type string? the selection it was picked on
---@type { offset: number[]?, rotation: number[][]?, factors: number[]? }? a gizmo drag on the ghost
local live = nil

---@param selected FileParserEnvObj[]
---@return string
local function selectionKey(selected)
    local keys = {}
    for i, obj in ipairs(selected) do keys[i] = tostring(obj.selKey) end
    return table.concat(keys, ",")
end

---@param selected FileParserEnvObj[]
---@return table<string, boolean> kinds every selected object takes
local function sharedKinds(selected)
    local counts, kinds = {}, {}
    for _, obj in ipairs(selected) do
        for _, kind in ipairs(Events.kindsFor(obj)) do counts[kind] = (counts[kind] or 0) + 1 end
    end
    for kind, n in pairs(counts) do
        if n == #selected then kinds[kind] = true end
    end
    return kinds
end

---Writes the items to every selected object (or these): one undo step, then the mod reloads
---@param items MGEEventItem[]
---@param objects FileParserEnvObj[]?
local function write(items, objects)
    local text, changed = Events.format(items), false
    for _, obj in ipairs(objects or getSelected()) do
        if Events.setText(obj, text) then changed = true end
    end
    if changed then Rows.commitEdit() end
end

---@param v number[]
---@return number[]
local function copy3(v)
    return { v[1] or 0, v[2] or 0, v[3] or 0 }
end

---Fixed ranges from numbers
---@param v number[]
---@return number[][]
local function fixed(v)
    local out = {}
    for i, n in ipairs(v) do out[i] = { n, n } end
    return out
end

---@param values number[][]
---@return number[]
local function mids(values)
    local out = {}
    for i, r in ipairs(values) do out[i] = mid(r) end
    return out
end

---@class EventState
---@field pos number[]
---@field rot number[] degrees, as the rot line
---@field sides number[]

---The object as the file starts it (missing lines: the game's values; an atmo object's: Atmo Play's)
---@param obj FileParserEnvObj
---@return EventState
local function startState(obj)
    local p, id = obj.props, obj.id and obj.id - 1
    local at, size = numbers(p.pos), numbers(p.sides) ---@type number[], number[]
    if not at[3] then
        local x, y, z = nil, nil, nil
        if id then x, y, z = get_obj_pos(id) end
        at = { x or 0, y or 0, z or 0 }
    end
    if not size[3] then
        local ok, sx, sy, sz = false, nil, nil, nil
        if id then ok, sx, sy, sz = pcall(get_obj_sides, id) end
        size = ok and { sx or 1, sy or 1, sz or 1 } or { size[1] or 1, size[2] or 1, size[3] or 1 }
    end
    return { pos = at, rot = copy3(numbers(p.rot)), sides = size }
end

---When an event fires, for ordering: `at` ones by frame, triggered ones after them all
---@param it MGEEventItem
---@return number
local function fireKey(it)
    return it.when == "at" and mid(it.frame) or math.huge
end

---The object after its place events in fire order (see fireKey, then list order) up to `last`, without
---spreads or repeats. Physics and ongoing actions aren't counted
---@param obj FileParserEnvObj
---@param items MGEEventItem[]
---@param last integer? nil: all
---@param before boolean? stop before `last`
---@return EventState
local function stateAt(obj, items, last, before)
    local s = startState(obj)
    local order = {}
    for i, it in ipairs(items) do
        if not it.raw then order[#order + 1] = i end
    end
    table.sort(order, function(a, b)
        local fa, fb = fireKey(items[a]), fireKey(items[b])
        if fa ~= fb then return fa < fb end
        return a < b
    end)
    for _, i in ipairs(order) do
        if i == last and before then break end
        local it = items[i]
        if it.kind == "pos" then
            s.pos = mids(it.values)
        elseif it.kind == "move" then
            local v = mids(it.values)
            s.pos = { s.pos[1] + v[1], s.pos[2] + v[2], s.pos[3] + v[3] }
        elseif it.kind == "rot" or it.kind == "sides" then
            s[it.kind] = mids(it.values)
        end
        if i == last then break end
    end
    return s
end

---@class EventGhost: HighlightBox
---@field shape string

---An event's result on one object, nil when it isn't a place event
---@param obj FileParserEnvObj
---@param items MGEEventItem[]
---@param index integer
---@return EventGhost?
local function resultGhost(obj, items, index)
    local it = items[index]
    if not it or it.raw or not KINDS[it.kind] or not KINDS[it.kind].mode then return nil end
    local s = stateAt(obj, items, index)
    local sides = {}
    for k = 1, 3 do sides[k] = math.max(math.abs(s.sides[k] or 0), 0.01) end
    return { shape = MGE.AtmoLayer.shapeOf(obj), pos = s.pos, frame = Mat3.fromRotLine(s.rot), sides = sides }
end

---@return boolean the Objects or Atmo list's Atmo Play tab shows the Events group
local function eventsShown()
    local Main = MGE.Main
    if not (Main ~= nil and Main.window ~= nil and Main.window.displayed == true) then return false end
    local list = Main.listTab
    if list ~= "objects" and list ~= "atmo" or Main.activeTabs[list] ~= "atmoplay" then return false end
    return (list == "atmo" and Main.openGroups.atmoplay or Main.openGroups.objAtmoplay) == "events"
end

---@return FileParserEnvObj? the one selected object (the shown list's), nil with none or several
local function single()
    local one = nil
    local parsed = ModData.parsed or {}
    for _, obj in ipairs((atmoShown() and parsed.atmo or parsed.env_obj) or {}) do
        if obj.selected then
            if one then return nil end
            one = obj
        end
    end
    return one
end

local ghostCache = {} ---@type { key: string?, ghost: EventGhost?, item: MGEEventItem? }

---The picked place event's result on the one selected object
---@return EventGhost? ghost, MGEEventItem? item, FileParserEnvObj? obj
local function pickedGhost()
    if not picked or not eventsShown() then return nil end
    local obj = single()
    if not obj or pickedFor ~= tostring(obj.selKey) then return nil end
    local text = Events.textOf(obj)
    if not text then return nil end
    local p = obj.props
    local key = table.concat({ text, picked, tostring(p.pos), tostring(p.rot), tostring(p.sides), tostring(p.shape) },
        "|")
    if ghostCache.key ~= key then
        local items = Events.items(text)
        ghostCache = { key = key, ghost = resultGhost(obj, items, picked), item = items[picked] }
    end
    if not ghostCache.ghost then return nil end
    return ghostCache.ghost, ghostCache.item, obj
end

---@param g EventGhost
---@param factors number[]
---@return number[]
local function scaledSides(g, factors)
    return MGE.Transforms.applySideFactors(g.sides, factors, g.shape == "sphere", g.shape == "cylinder")
end

---A box with a gizmo drag so far
---@param g EventGhost
---@param drag { offset: number[]?, rotation: number[][]?, factors: number[]? }?
---@return EventGhost
local function dragged(g, drag)
    if not drag then return g end
    local pos, frame, sides = g.pos, g.frame, g.sides
    if drag.offset then pos = MGE.GizmoMath.add(pos, drag.offset) end
    if drag.rotation then frame = Mat3.mul(drag.rotation, frame) end
    if drag.factors then sides = scaledSides(g, drag.factors) end
    return { shape = g.shape, pos = pos, frame = frame, sides = sides }
end

---A place event's x y z set from the gizmo (their spreads kept)
---@param it MGEEventItem
---@param g EventGhost the result now
---@return { move: fun(offset: number[]), rotate: fun(rotation: number[][]), scale: fun(factors: number[]) }
local function resultSetters(it, g)
    local function set(v)
        for k = 1, 3 do it.values[k] = range(v[k], spread(it.values[k])) end
    end
    return {
        move = function(offset) -- Place and Move both shift by the drag
            local v = mids(it.values)
            set({ v[1] + offset[1], v[2] + offset[2], v[3] + offset[3] })
        end,
        rotate = function(rotation) set(Mat3.toRotLine(Mat3.mul(rotation, g.frame))) end,
        scale = function(factors) set(scaledSides(g, factors)) end,
    }
end

---A gizmo target on a box: the drag previews through `onDrag`, the release calls the setter
---@param g EventGhost
---@param onDrag fun(drag: table?)
---@param moveBy fun(offset: number[])
---@param rotateBy fun(rotation: number[][])?
---@param scaleBy fun(factors: number[])
---@return GizmoTarget
local function boxTarget(g, onDrag, moveBy, rotateBy, scaleBy)
    return {
        scalable = true,
        pivot = function() return copy3(g.pos) end,
        frame = function()
            local f = MGE.Gizmo.mode == "move" and Mat3.IDENTITY or g.frame
            return { copy3(f[1]), copy3(f[2]), copy3(f[3]) }
        end,
        previewMove = function(offset) onDrag({ offset = offset }) end,
        previewRotate = function(rotation) onDrag({ rotation = rotation }) end,
        previewScale = function(factors) onDrag({ factors = factors }) end,
        liveSides = function() return nil end,
        restoreLive = function() onDrag(nil) end,
        moveBy = moveBy,
        rotateByMatrix = rotateBy or function() end,
        scaleBy = scaleBy,
    }
end

-- Generate's preview first (nil when its tab is closed), else the picked event's ghost
local generatePreview = MGE.Highlight.preview
---@diagnostic disable-next-line: duplicate-set-field
MGE.Highlight.preview = function()
    if generatePreview then
        local boxes, anchors = generatePreview()
        if boxes then return boxes, anchors end
    end
    local g = pickedGhost()
    if not g then
        live = nil
        return nil
    end
    return { dragged(g, live) }
end

local generateTarget = MGE.Gizmo.previewTarget
---@diagnostic disable-next-line: duplicate-set-field
MGE.Gizmo.previewTarget = function(mode)
    if generateTarget then
        local t = generateTarget(mode)
        if t ~= nil then return t end
    end
    local g, it, obj = pickedGhost()
    if not g or not it or not obj then return nil end
    if KINDS[it.kind].mode ~= mode then return false end -- the picked event isn't this tool's
    local index = picked ---@type integer
    ---@param op string resultSetters' key
    local function release(op)
        return function(arg)
            live = nil
            local items = Events.items(Events.textOf(obj))
            local now = items[index]
            if not now or now.raw then return end
            resultSetters(now, g)[op](arg)
            write(items)
        end
    end
    return boxTarget(g, function(drag) live = drag end, release("move"), release("rotate"), release("scale"))
end

---------------------------------------------------------------------------------------------------- edits

local gunFor -- below

---@param items MGEEventItem[]
---@param skip integer? an item left out
---@return number the frame after the last `at` event
local function nextFrame(items, skip)
    local last = nil
    for i, it in ipairs(items) do
        if i ~= skip and it.when == "at" and (not last or it.frame[2] > last) then last = it.frame[2] end
    end
    return last and last + NEXT_GAP or 0
end

---A new event, picked: one object gets Place at where its events leave it, several Move by 0
---@param items MGEEventItem[]
---@param kinds table<string, boolean>
---@param selected FileParserEnvObj[]
local function add(items, kinds, selected)
    local f = nextFrame(items)
    if Events.isProp(selected[1]) then -- a prop: shot out of the nearest mod object
        local gun = gunFor(selected[1])
        if not gun or not kinds.shoot then return end
        items[#items + 1] = { index = #items + 1, when = "at", frame = { f, f }, kind = "shoot", source = gun,
            values = fixed({ 10 }) }
    else
        local kind = (#selected == 1 and kinds.pos and "pos") or (kinds.move and "move") or (kinds.vel and "vel") or nil
        if not kind then return end
        local v = kind == "pos" and stateAt(selected[1], items).pos or { 0, 0, 0 }
        items[#items + 1] = { index = #items + 1, when = "at", frame = { f, f }, kind = kind, values = fixed(v) }
    end
    picked = #items
    write(items)
end

---For a new Shoot: another object to shoot out of, a static one first (a gun stays put). A prop: the mod object
---nearest it (nil without one)
---@param obj FileParserEnvObj
---@return integer?
gunFor = function(obj)
    if obj.kind == "atmo" then
        local at, best, bestD = numbers(obj.props.pos), nil, nil
        for _, other in ipairs(ModData.parsed.env_obj) do
            local p = numbers(other.props.pos)
            local d = ((p[1] or 0) - (at[1] or 0)) ^ 2 + ((p[2] or 0) - (at[2] or 0)) ^ 2 + ((p[3] or 0) - (at[3] or 0)) ^ 2
            if not bestD or d < bestD then best, bestD = other.id, d end
        end
        return best
    end
    local any = nil
    for _, other in ipairs(ModData.parsed.env_obj) do
        if other.id ~= obj.id then
            if ModData.isStatic(other, true) then return other.id end
            any = any or other.id
        end
    end
    return any or obj.id
end

---A kind change starts from the first selected object's state then (moves and speeds from 0); ongoing ones keep
---their time
---@param items MGEEventItem[]
---@param index integer
---@param kind string
---@param obj FileParserEnvObj
local function setKind(items, index, kind, obj)
    local it = items[index]
    if it.kind == kind then return end
    local s = stateAt(obj, items, index, true)
    it.kind, it.target, it.part, it.side, it.source, it.tilt = kind, nil, nil, nil, nil, nil
    if not Events.isOngoing(kind) then it.duration = nil end
    if kind == "pos" or kind == "rot" or kind == "sides" then
        it.values = fixed(copy3(s[kind]))
    elseif kind == "chase" then
        it.target, it.values = "any", fixed({ 4 })
    elseif kind == "face" then
        it.target, it.values = "any", {}
    elseif kind == "orbit" then
        it.values = fixed({ s.pos[1] - 2, s.pos[2], 2 }) -- 2 away, 2 a second
    elseif kind == "bob" then
        it.values = fixed({ 0, 0, 1, 100 })
    elseif kind == "shoot" then
        it.source, it.values = gunFor(obj), fixed({ 10 })
    else
        it.values = fixed({ 0, 0, 0 })
    end
end

---For a new "Object in": another object, a dynamic one first
---@param obj FileParserEnvObj
---@return integer
local function otherObject(obj)
    local any = nil
    for _, other in ipairs(ModData.parsed.env_obj) do
        if other.id ~= obj.id then
            if not ModData.isStatic(other, true) then return other.id end
            any = any or other.id
        end
    end
    return any or obj.id
end

local WHEN_FIELDS = { "frame", "every", "times", "untilFrame", "who", "area", "box", "joints", "object", "value",
    "after" }
local BOXED = { enter = true, inside = true }

---A When change: its own settings start fresh (an area stays between Enters and Object in); once / each and the
---wait stay among triggers. A new area: around where the object is then
---@param items MGEEventItem[]
---@param index integer
---@param when string
---@param obj FileParserEnvObj
local function setWhen(items, index, when, obj)
    local it = items[index]
    if it.when == when then return end
    local box = BOXED[it.when] and it.box or nil
    for _, field in ipairs(WHEN_FIELDS) do it[field] = nil end
    it.when = when
    if BOXED[when] then
        local p = box and nil or stateAt(obj, items, index, true).pos
        it.box = box or { p[1], p[2], p[3], AREA_SIDE, AREA_SIDE, AREA_SIDE }
    end
    if when == "at" then
        local f = nextFrame(items, index)
        it.frame, it.each, it.wait = { f, f }, nil, nil
    elseif when == "inside" then
        it.object = otherObject(obj)
    elseif when == "after" then
        it.after = index > 1 and index - 1 or 2
    else
        it.who = "any"
        if when == "points" then it.value = 1000 elseif when == "dismember" then it.value = 1 end
        if when == "touch" and Events.isProp(obj) then it.area = gunFor(obj) end -- a prop has no number
    end
end

---@return number[]? a + b (nil counts as 0)
local function addRanges(a, b)
    if not a then return b end
    if not b then return a end
    return { a[1] + b[1], a[2] + b[2] }
end

local function copyValue(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = x end
    return out
end

---An event following a removed one starts as it did: its When, both waits added (a frame: added to it), each only
---if both had it, so the chain keeps its timing
---@param follower MGEEventItem
---@param removed MGEEventItem
local function takeOver(follower, removed)
    local wait = addRanges(removed.wait, follower.wait)
    local each = removed.each and follower.each or nil
    for _, field in ipairs(WHEN_FIELDS) do follower[field] = copyValue(removed[field]) end
    follower.when = removed.when
    if removed.when == "at" then
        follower.frame = addRanges(follower.frame, wait)
        follower.wait, follower.each = nil, nil
    else
        follower.wait, follower.each = wait, each
    end
end

---@param items MGEEventItem[]
---@param index integer
local function remove(items, index)
    local gone = table.remove(items, index)
    local followed = false
    for _, it in ipairs(items) do
        if it.after == index and not gone.raw then
            takeOver(it, gone)
            followed = true
        end
    end
    for _, it in ipairs(items) do -- "after K" of a later event follows it to its new number
        if it.after and it.after > index then it.after = it.after - 1 end
    end
    if followed then MGE.say("the events after it now start as it did") end
    if picked and picked > index then picked = picked - 1 end
    if picked and not items[picked] then picked = items[1] and #items or nil end
    write(items)
end

local function refresh() Rows.refreshBlocks({ "atmoplay" }) end

---------------------------------------------------------------------------------------------------- texts

---@param who string?
---@return string
local function whoText(who) return who == "any" and "any" or tostring(who):upper() end

---@param part integer?
---@return string
local function partText(part)
    local name = Events.PART_NAMES[part or DEFAULT_PART] or "chest"
    return (name:gsub("_", " "):gsub("^%l", string.upper))
end

---@param it MGEEventItem
---@return string
local function whenText(it)
    local w, t = it.when, nil
    if w == "at" then
        t = "at " .. Events.rangeText(it.frame)
        if it.every then
            t = t .. " every " .. Events.rangeText(it.every) .. (it.times and " x" .. it.times or "")
        end
        if it.untilFrame then t = t .. " until " .. it.untilFrame end
    elseif w == "enter" then
        t = whoText(it.who) .. " enters area"
    elseif w == "touch" then
        t = whoText(it.who) .. " touches " .. (it.area and "#" .. it.area or "it")
    elseif w == "inside" then
        t = "#" .. it.object .. " in area"
    elseif w == "points" then
        t = whoText(it.who) .. " points " .. Events.num(it.value)
    elseif w == "dismember" then
        t = whoText(it.who) .. " loses " .. Events.num(it.value)
    else
        t = "after " .. it.after
    end
    if it.each then t = t .. " each" end
    if it.wait then t = t .. ", wait " .. Events.rangeText(it.wait) end
    return t
end

---@param it MGEEventItem
---@return string
local function doText(it)
    local t = KINDS[it.kind].button
    if it.target then t = t .. " " .. (it.target == "any" and "nearest" or it.target:upper()) .. " " .. partText(it.part) end
    if it.kind == "shoot" then t = t .. " from #" .. tostring(it.source) end
    if it.side and it.side ~= "x" then t = t .. " " .. it.side end
    if it.tilt then t = t .. " tilt" end
    for _, r in ipairs(it.values) do t = t .. " " .. Events.rangeText(r) end
    if it.duration then t = t .. " for " .. Events.rangeText(it.duration) end
    return t
end

---The line's text: When > Do as the file has them
---@param it MGEEventItem
---@return string
local function summary(it)
    if it.raw then return "can't read: " .. it.raw end
    return whenText(it) .. "  >  " .. doText(it)
end

---@param kind string
---@param prop boolean? the selection is props
---@return string why an object can't take it
local function offReason(kind, prop)
    if prop then return "Props shoot only, for now." end
    if AP.KINDS[kind] == "velocity" then return "Dynamic objects only." end
    if AP.KINDS[kind] == "shot" then return "Dynamic objects only, not joined ones." end
    return "Not on joined objects: they follow their joint."
end

---------------------------------------------------------------------------------------------------- widgets

---A button that does nothing, its text dimmed, the reason on hover
---@param parent UIElement
---@param rect WidgetRect
---@param label string
---@param reason string
---@return UIElement
local function offButton(parent, rect, label, reason)
    local dark = Widgets.BAR_COLOR
    local btn = Widgets.button(parent, rect, "", nil, nil, { bg = dark, hover = dark, pressed = dark })
    btn:addAdaptedText(label, nil, nil, Widgets.FONT, CENTERMID, Widgets.BUTTON_TEXT_SCALE, nil, nil, nil,
        { 1, 1, 1, 0.35 })
    Widgets.popupBelow(btn, reason)
    return btn
end

---@class EventChoice
---@field label string
---@field value any
---@field off string? why it can't be picked: dimmed, the reason on hover

---A list over the editor in columns; a click picks and closes it, Esc or a click outside closes it
---@param title string
---@param choices EventChoice[]
---@param current any lit
---@param onPick fun(value: any)
---@param columns integer
local function choose(title, choices, current, onPick, columns)
    if MGE[LIST_OVERLAY] and not MGE[LIST_OVERLAY].destroyed then return end
    local px, gap, pad = Widgets.px, Widgets.GAP, 10
    local rowH, titleH = Widgets.ROW_H, px(36)
    local lines = math.ceil(#choices / columns)
    local w = px(330)
    local overlay, box = Widgets.overlay(LIST_OVERLAY, { w = w, h = titleH + lines * (rowH + gap) + pad, title = title,
        titleH = titleH, pad = pad, closeOnBg = true })
    local nameW = (w - pad * 2 - gap * (columns - 1)) / columns
    for i, c in ipairs(choices) do
        local col, line = (i - 1) % columns, math.floor((i - 1) / columns)
        local rect = { x = pad + col * (nameW + gap), y = titleH + line * (rowH + gap), w = nameW, h = rowH }
        local btn
        if c.off then
            btn = offButton(box, rect, c.label, c.off)
        else
            btn = Widgets.button(box, rect, c.label, function()
                overlay:kill()
                onPick(c.value)
            end, nil, Widgets.PANEL_STYLE)
        end
        if c.value == current then Widgets.light(btn, true) end
    end
end

---The Update row: a captioned number field and a caption
---@param holder UIElement
local function rateRow(holder)
    local rate = Events.rate()
    local row, contentX, contentW = Rows.createRow("Update", holder, RATE_HELP)
    local h, colW = row.size.h, contentW / 3
    row:addChild({ pos = { contentX, 0 }, size = { colW * 0.45, h } }, true):addAdaptedText("every", nil, nil,
        Widgets.FONT, CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
    local box = row:addChild({ pos = { contentX + colW * 0.45, 0 }, size = { colW * 0.55, h }, interactive = true },
        true)
    local input
    input = Rows.createInput(box, function()
        local v = input and tonumber(input.textfieldstr[1])
        if v and Events.setRate(v) then Rows.commitEdit() end
    end, Rows.numberHint(rate), { whole = true })
    row:addChild({ pos = { contentX + colW, 0 }, size = { colW, h } }, true):addAdaptedText(
        rate == 1 and "frame" or "frames", nil, nil, Widgets.FONT, CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
end

---------------------------------------------------------------------------------------------------- rows

---Add, page back / forward and which lines show
---@param holder UIElement
---@param items MGEEventItem[]
---@param first integer the page's first line
---@param kinds table<string, boolean>
---@param selected FileParserEnvObj[]
local function actionsRow(holder, items, first, kinds, selected)
    local prop = Events.isProp(selected[1])
    local row, contentX, contentW = Rows.createRow("Events", holder, prop and ATMO_HELP or HELP)
    local inset, gap = Widgets.INSET, Widgets.GAP
    local h = row.size.h - inset * 2
    local x, w = contentX + inset, contentW - inset * 2
    local addW = math.floor(w * 0.35)
    local style = Widgets.PANEL_STYLE
    local addRect = { x = x, y = inset, w = addW, h = h }
    if prop and not gunFor(selected[1]) then
        offButton(row, addRect, "Add", "Needs a mod object as the gun.")
    else
        Widgets.popupBelow(Widgets.button(row, addRect, "Add", function() add(items, kinds, selected) end, nil, style),
            "A new event after the last one.")
    end
    x = x + addW + gap
    local last = math.min(first + PAGE - 1, #items)
    local function pageButton(bx, label, target)
        local rect = { x = bx, y = inset, w = h, h = h }
        if not target then return offButton(row, rect, label, "No more events this way.") end
        return Widgets.button(row, rect, label, function()
            picked = target
            refresh()
        end, nil, style)
    end
    pageButton(x, "<", first > 1 and first - PAGE or nil)
    local textW = w - addW - gap * 3 - h * 2
    row:addChild({ pos = { x + h + gap, inset }, size = { textW, h } }):addAdaptedText(
        #items == 0 and "none yet" or string.format("%d-%d of %d", first, last, #items), nil, nil, Widgets.FONT,
        CENTERMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
    pageButton(x + h + gap + textW + gap, ">", last < #items and last + 1 or nil)
end

---One event: its number, the summary (click: pick it, lit when picked), edit and trash buttons
---@param holder UIElement
---@param items MGEEventItem[]
---@param index integer
---@param kinds table<string, boolean>
local function eventLine(holder, items, index, kinds)
    local it = items[index]
    local row, contentX, contentW = Rows.createRow(tostring(index), holder)
    local inset, gap = Widgets.INSET, Widgets.GAP
    local h = row.size.h - inset * 2
    local trashX = contentX + contentW - inset - h
    local editX = trashX - gap - h
    local btn = Widgets.button(row, { x = contentX + inset, y = inset, w = editX - gap - contentX - inset, h = h },
        summary(it), function()
            picked = index
            refresh()
        end, Widgets.TEXT_SCALE_SMALL, Widgets.PANEL_STYLE)
    if index == picked then Widgets.light(btn, true) end
    if not it.raw and not kinds[it.kind] then Widgets.popupBelow(btn, "Atmo Play skips it: not for this object.") end
    local editRect = { x = editX, y = inset, w = h, h = h }
    if it.raw then
        offButton(row, editRect, "", "Can't read this event: remove it.")
    else
        Widgets.popupBelow(Widgets.iconButton(row, editRect, EDIT, function()
            picked = index
            MGE.EventEditor.open(index)
        end, Widgets.PANEL_STYLE), "Edit this event")
    end
    Widgets.popupBelow(Widgets.iconButton(row, { x = trashX, y = inset, w = h, h = h }, TRASH,
        function() remove(items, index) end, Widgets.PANEL_STYLE), "Remove this event")
end

---@param bytes number
---@return string
local function sizeText(bytes)
    if bytes >= 1024 * 1024 then return string.format("%.1f MB", bytes / 1024 / 1024) end
    return string.format("%d KB", math.max(1, math.floor(bytes / 1024 + 0.5)))
end

---Nothing selected: what to do, the objects that have events, the mod's update rate
---@param holder UIElement
---@param atmo boolean the Atmo list's (props: no rate)
local function buildNone(holder, atmo)
    picked, pickedFor = nil, nil
    Rows.createNote(holder, atmo and "Select atmo objects to give them events." or "Select objects to give them events.")
    local list = ModData.parsed and (atmo and ModData.parsed.atmo or ModData.parsed.env_obj) or {}
    local with = {}
    for _, obj in ipairs(list) do
        if Events.has(obj) then with[#with + 1] = obj end
    end
    if not with[1] then return end
    Rows.createToggleButtonRow("Events", holder, { { label = string.format("Select the %d with events", #with),
        active = false, onClick = function()
            for _, obj in ipairs(list) do obj.selected = Events.has(obj) or nil end
            MGE.Main.updateWindow()
            MGE.Main.selectionMade()
        end } })
    if atmo then return end
    rateRow(holder)
    local bytes = Events.replayGrowth(Events.rate())
    Rows.createNote(holder, bytes and "Replays: up to " .. sizeText(bytes) .. " more a fight."
        or "No Chase, Face, Orbit or Bob yet.")
end

---The Events group
---@param holder UIElement
---@param selected FileParserEnvObj[]
---@param atmo boolean? the Atmo list's (props)
local function buildEvents(holder, selected, atmo)
    if atmoShown() ~= (atmo == true) then return end
    if #selected == 0 then return buildNone(holder, atmo == true) end
    local key = selectionKey(selected)
    if key ~= pickedFor then picked, pickedFor = nil, key end
    local text = Events.textOf(selected[1]) or ""
    for i = 2, #selected do
        if (Events.textOf(selected[i]) or "") ~= text then
            picked = nil
            Rows.createNote(holder, "The selected objects have different events.")
            Rows.createToggleButtonRow("Events", holder, { { label = "Clear all", active = false,
                onClick = function() write({}) end } }, "Removes the events of every selected object.")
            return
        end
    end
    local items, kinds = Events.items(text), sharedKinds(selected)
    if not next(kinds) and not items[1] then
        local reason = "Joined static objects take no events."
        if atmo then
            reason = Events.isProp(selected[1]) and "Needs Collision (Props group) to be shot."
                or "Only plain shapes move: not models, random,\nanimated, parented or parent ones."
        end
        Rows.createNote(holder, reason)
        return
    end
    if picked and not items[picked] then picked = nil end
    if not picked and items[1] then picked = 1 end
    local first = picked and math.floor((picked - 1) / PAGE) * PAGE + 1 or 1
    actionsRow(holder, items, first, kinds, selected)
    if not items[1] then
        Rows.createNote(holder, "No events yet: Add one.")
        return
    end
    for i = first, math.min(first + PAGE - 1, #items) do eventLine(holder, items, i, kinds) end
end

Rows.object.events = function(holder, selected) buildEvents(holder, selected, false) end
Rows.object.atmoEvents = function(holder, selected) buildEvents(holder, selected, true) end

---How many props of the prop's kind start within 4 of the gun's middle plus its half size (where shots come out:
---Dynamics.shoot takes the nearest free one there)
---@param obj FileParserEnvObj the prop
---@param gunId integer
---@return integer? nil when it can't be told
local function ammo(obj, gunId)
    local index = nil
    for i, a in ipairs(ModData.parsed.atmo or {}) do
        if a == obj then index = i end
    end
    local gun = nil
    for _, o in ipairs(ModData.parsed.env_obj) do
        if o.id == gunId then gun = o end
    end
    if not index or not gun then return nil end
    local _, props = MGE.Playable.colliders(ModData.parsed.atmo)
    local mine = nil
    for _, p in ipairs(props or {}) do
        if p.index == index then mine = p end
    end
    if not mine then return nil end
    local g, size = numbers(gun.props.pos), numbers(gun.props.sides)
    local reach = AP_DYNAMICS.MATCH_FAR + math.max(size[1] or 1, size[2] or 1, size[3] or 1) / 2
    local count = 0
    for _, p in ipairs(props) do
        if p.group == mine.group then
            local d = math.sqrt((p.pos[1] - (g[1] or 0)) ^ 2 + (p.pos[2] - (g[2] or 0)) ^ 2 + (p.pos[3] - (g[3] or 0)) ^ 2)
            if d - p.radius <= reach then count = count + 1 end
        end
    end
    return count
end

---@class EventsUI what the panel, the editor and the world view share
MGE.EventsUI = {
    KINDS = KINDS, WHENS = WHENS, WHEN_ORDER = WHEN_ORDER, WHO_ORDER = WHO_ORDER, DEFAULT_PART = DEFAULT_PART,
    selectionKey = selectionKey, sharedKinds = sharedKinds, write = write, copy3 = copy3, single = single,
    resultGhost = resultGhost, dragged = dragged, resultSetters = resultSetters, boxTarget = boxTarget,
    setKind = setKind, setWhen = setWhen, summary = summary, partText = partText, offReason = offReason,
    offButton = offButton, choose = choose, refresh = refresh, ammo = ammo,
    ---Picks a line (the editor closing on it)
    ---@param index integer
    pick = function(index)
        picked, pickedFor = index, selectionKey(getSelected())
    end,
}
dofile(MGE.scriptPath .. "ui/event_editor.lua")
dofile(MGE.scriptPath .. "ui/event_view.lua")

---@type EditorPanelModule
return {}
