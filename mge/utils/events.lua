-- Events on the mod's objects (atmoplay/events.lua, docs/atmo-play-plan.md "Events"): read and written as the
-- object's "#atmoplay events" comment line (FileHandler keeps it as a raw line). Test fights run them like Atmo Play
-- does, but from Driver.FIRST_FRAME: editing at frame 0 shows the file's layout
local ModData = MGE.ModData
local AP = MGE.AtmoPlay.Events
local LINE = MGE.AtmoPlay.Format.EVENTS_LINE
local HOOKS = "mge_events"

---@class MGEEvents
local Events = {}
local set = nil ---@type AtmoPlayEvents? this fight's
local statics = nil ---@type AtmoPlayEvents? this fight's atmo statics' (a logged set: replays run it from its log)

---@param raw string?
---@return boolean
local function isEventsLine(raw)
    return raw ~= nil and MGE.AtmoPlay.Format.eventsText(raw) ~= nil
end

---@param obj FileParserEnvObj
---@return string? its events, nil without a line (atmo objects: their `events` key, Atmo Play's props read it)
function Events.textOf(obj)
    if obj.kind == "atmo" then return obj.props.events end
    for _, entry in ipairs(obj.lines or {}) do
        local text = entry.raw and MGE.AtmoPlay.Format.eventsText(entry.raw)
        if text then return text end
    end
    return nil
end

---@param obj FileParserEnvObj
---@return boolean
function Events.has(obj)
    local text = Events.textOf(obj)
    return text ~= nil and text:match("%S") ~= nil
end

---Sets an object's events; blank removes the line. obj.lines is replaced, not changed (History shares it)
---@param obj FileParserEnvObj
---@param text string?
---@return boolean changed
function Events.setText(obj, text)
    text = tostring(text or ""):match("^%s*(.-)%s*$")
    if text == (Events.textOf(obj) or "") then return false end
    if obj.kind == "atmo" then -- props are copied per undo step: set in place
        obj.props.events = text ~= "" and text or nil
        return true
    end
    local lines, done = {}, false
    for _, entry in ipairs(obj.lines or {}) do
        if isEventsLine(entry.raw) then
            if text ~= "" and not done then lines[#lines + 1] = { raw = LINE .. " " .. text } end
            done = true
        else
            lines[#lines + 1] = entry
        end
    end
    if text ~= "" and not done then lines[#lines + 1] = { raw = LINE .. " " .. text } end
    obj.lines = lines
    return true
end

---Whether any of the mod's objects has events (Save then writes the header Atmo Play looks for)
---@return boolean
function Events.any()
    for _, obj in ipairs(ModData.parsed and ModData.parsed.env_obj or {}) do
        if Events.has(obj) then return true end
    end
    return false
end

---@class MGEEventItem: AtmoPlayEventSpec one event as the panel edits it (AP.parse's spec; ranges { from, to })
---@field raw string? a part that can't be read, kept as written (no spec fields)

---An events text as items, in its order
---@param text string?
---@return MGEEventItem[]
function Events.items(text)
    local items = {}
    for part in (tostring(text or "") .. ";"):gmatch("([^;]*);") do
        if part:match("%S") then
            items[#items + 1] = AP.parse(part)[1] or { raw = part:match("^%s*(.-)%s*$") }
        end
    end
    return items
end

---@param n number
---@return string
local function num(n)
    local text = string.format("%.4f", n):gsub("0+$", ""):gsub("%.$", "")
    if text == "-0" then text = "0" end
    return text
end
Events.num = num

---A range as the file writes it: "a" or "a~b"
---@param r number[]
---@return string
function Events.rangeText(r)
    if r[1] == r[2] then return num(r[1]) end
    return num(r[1]) .. "~" .. num(r[2])
end
local rangeText = Events.rangeText

---A range's middle and half width: the panel's value and +/-
---@param r number[]
---@return number
function Events.mid(r) return (r[1] + r[2]) / 2 end

---@param r number[]
---@return number
function Events.spread(r) return (r[2] - r[1]) / 2 end

---value +/- spread as a range
---@param min number? the lowest either end may be
---@param whole boolean? ends rounded (frames)
---@return number[]
function Events.range(value, spread, min, whole)
    spread = math.abs(spread or 0)
    local a, b = value - spread, value + spread
    if min then a, b = math.max(a, min), math.max(b, min) end
    if whole then a, b = math.floor(a + 0.5), math.floor(b + 0.5) end
    return { a, b }
end

local PART_NAMES = {} -- BODYPARTS id -> the name the file uses
for name, id in pairs(AP.PARTS) do PART_NAMES[id] = name end
Events.PART_NAMES = PART_NAMES

---One item as its part of the line (atmoplay/events.lua's grammar)
---@param s MGEEventItem
---@return string
function Events.formatSpec(s)
    if s.raw then return s.raw end
    local w = {}
    local function add(word) w[#w + 1] = word end
    local when = s.when
    if when == "at" then
        add(rangeText(s.frame))
        if s.every then
            add("every")
            add(rangeText(s.every))
            if s.times then add("x" .. s.times) end
            if s.untilFrame then add("until " .. s.untilFrame) end
        end
    elseif when == "touch" then
        add("touch " .. s.who)
        if s.area then add("#" .. s.area) end
    elseif when == "enter" or when == "inside" then
        add(when == "enter" and "enter " .. s.who or "inside #" .. s.object)
        if s.box then -- none: Atmo Play can't read it
            add("box")
            for k = 1, 6 do add(num(s.box[k])) end
        end
        if when == "enter" and s.joints and s.joints ~= 1 then add(tostring(s.joints)) end
    elseif when == "points" or when == "dismember" then
        add(when .. " " .. s.who .. " " .. num(s.value))
    elseif when == "after" then
        add("after " .. s.after)
    end
    if s.each then add("each") end
    if s.wait then add("wait " .. rangeText(s.wait)) end
    add(s.kind)
    if s.target then
        add(s.target == "any" and "near" or s.target)
        if s.part and PART_NAMES[s.part] then add(PART_NAMES[s.part]) end
    end
    if s.kind == "shoot" then add("#" .. tostring(s.source)) end
    if s.side and s.side ~= "x" then add(s.side) end
    if s.tilt then add("tilt") end
    for _, r in ipairs(s.values or {}) do add(rangeText(r)) end
    if s.duration then add("for " .. rangeText(s.duration)) end
    return table.concat(w, " ")
end

---Items back to an events text
---@param items MGEEventItem[]
---@return string
function Events.format(items)
    local parts = {}
    for i, it in ipairs(items) do parts[i] = Events.formatSpec(it) end
    return table.concat(parts, "; ")
end

---@param kind string?
---@return boolean an ongoing action (chase, face, orbit, bob)
function Events.isOngoing(kind)
    return AP.ONGOING[kind or ""] ~= nil
end

---@param obj FileParserEnvObj
---@return boolean an atmo prop (no static bit)
function Events.isProp(obj)
    return obj.kind == "atmo" and MGE.AtmoPlay.Colliders.isDynamicFlag(obj.props.flag)
end

---The atmo list as Atmo Play's parser gives it (index = list place)
---@param atmo FileParserEnvObj[]
---@return table[]
local function entities(atmo)
    local out = {}
    for i, obj in ipairs(atmo or {}) do
        out[i] = { name = obj.atmoName or tostring(i), props = obj.props, player = false }
    end
    return out
end

local parentCache = { text = nil, names = {} } -- names other atmo objects are parented to, by the atmo's text

---@param obj FileParserEnvObj an atmo static
---@return boolean Atmo Play can move it: a plain shape (AP.atmoStatics), not a parent
local function plainAtmo(obj)
    local list = ModData.parsed and ModData.parsed.atmo or {}
    local text = MGE.Atmo.cachedText(list, MGE.Atmo.state.header)
    if parentCache.text ~= text then
        parentCache.text, parentCache.names = text, {}
        for _, a in ipairs(list) do
            if a.props.parent then parentCache.names[a.props.parent] = true end
        end
    end
    if obj.atmoName and parentCache.names[obj.atmoName] then return false end
    local props = {}
    for k, v in pairs(obj.props) do props[k] = v end
    props.events = "0 move 0 0 0" -- with events or not
    return AP.atmoStatics({ { name = obj.atmoName, props = props, player = false } })[1] ~= nil
end

---The kinds an object takes (AP.allowed), in the panel's order
---@param obj FileParserEnvObj
---@return string[]
function Events.kindsFor(obj)
    local info
    if Events.isProp(obj) then -- events act on a prop's pool object: it must be able to become real (Collision on)
        local player, objects = MGE.AtmoPlay.Colliders.collision(obj.props)
        if not (player or objects) then return {} end
        info = { dynamic = true, linked = false }
    elseif obj.kind == "atmo" then
        if not plainAtmo(obj) then return {} end -- the game draws it: Atmo Play can't move it
        info = { dynamic = false, linked = false }
    else
        info = { dynamic = not ModData.isStatic(obj, true), linked = ModData.jointIds and ModData.jointIds[obj.id] == true }
    end
    local kinds = {}
    for _, kind in ipairs(Events.KIND_ORDER) do
        if AP.allowed(info, kind) then kinds[#kinds + 1] = kind end
    end
    return kinds
end
Events.KIND_ORDER = { "pos", "move", "rot", "sides", "vel", "spin", "chase", "face", "orbit", "bob", "shoot" }

-- the mod's update rate: the header's eventrate, kept with the pool params (ModData.parsed.playable)

---@return integer ongoing actions step every this many frames
function Events.rate()
    local params = ModData.parsed and ModData.parsed.playable
    return math.max(1, math.floor(tonumber(params and params.eventrate) or 1))
end

---Sets the rate (whole, at least 1). The params table is replaced, not changed (History shares it)
---@param n number
---@return boolean changed
function Events.setRate(n)
    n = math.max(1, math.floor(n + 0.5))
    if n == Events.rate() then return false end
    local params = {}
    for k, v in pairs(MGE.Playable.params(ModData.parsed)) do params[k] = v end
    params.eventrate = n ~= 1 and n or nil
    ModData.parsed.playable = params
    return true
end

Events.REPLAY_LINE = 310 -- bytes a replay keeps per set object and per dynamic, each frame with a set (measured)

---What ongoing actions may add to a fight's replay at a rate: each updating frame writes a line for every
---object they move and every dynamic object in the world
---@param rate integer
---@return number? bytes, nil without ongoing actions
function Events.replayGrowth(rate)
    local moved, ids = 0, {}
    for _, obj in ipairs(ModData.parsed and ModData.parsed.env_obj or {}) do
        for _, spec in ipairs(Events.has(obj) and AP.parse(Events.textOf(obj)) or {}) do
            if AP.ONGOING[spec.kind] then
                moved, ids[obj.id - 1] = moved + 1, true
                break
            end
        end
    end
    if moved == 0 then return nil end
    local Colliders = MGE.AtmoPlay.Colliders
    for id = 0, MGE.MAX_ENV_OBJECTS - 1 do
        if not ids[id] and get_obj_pos(id) ~= nil then
            local ok, flag = pcall(get_obj_flag, id)
            if ok and tonumber(flag) and Colliders.isDynamicFlag(flag) then moved = moved + 1 end
        end
    end
    local rules = get_game_rules and get_game_rules() or {}
    local frames = tonumber(rules.matchframes) or 500
    return math.ceil(frames / rate) * moved * Events.REPLAY_LINE
end

---The problems in an events text (empty when fine)
---@param text string
---@return string[]
function Events.errors(text)
    local _, errors = AP.parse(text)
    return errors
end

---This fight's atmo events: statics (Playable draws and pools them) and props (through the test fight's props state,
---which Playable started already); the working copy's log carries them into replays
local function startStatics(ws)
    statics = nil
    local objects = AP.atmoStatics(entities(ModData.parsed and ModData.parsed.atmo))
    MGE.Playable.setMovers(objects)
    local dynamics = MGE.Playable.dynamicsState and MGE.Playable.dynamicsState()
    if dynamics then
        for _, object in ipairs(AP.atmoObjects(dynamics.props)) do objects[#objects + 1] = object end
    end
    if not objects[1] then return end
    local id = MGE.Playable.logId(ModData.parsed)
    local log = id and get_obj_pos(id - 1) ~= nil and id - 1 or nil
    statics = AP.new(objects, { logged = true, log = log, fromFrame = MGE.AtmoPlay.Driver.FIRST_FRAME,
        rate = Events.rate() })
    if not statics then
        MGE.Playable.setMovers(nil)
        return
    end
    statics.onMove = MGE.Playable.moveStatic
    if dynamics then AP.useProps(statics, dynamics) end
    AP.matchBegin(statics, ws)
end

---After every reload: this fight's events from the mod's objects
function Events.onMatchBegin()
    set = nil
    startStatics(get_world_state())
    local objects = {}
    for _, obj in ipairs(ModData.parsed and ModData.parsed.env_obj or {}) do
        if Events.has(obj) then
            objects[#objects + 1] = { id = obj.id, text = Events.textOf(obj), dynamic = not ModData.isStatic(obj, true),
                linked = ModData.jointIds and ModData.jointIds[obj.id] == true }
        end
    end
    set = AP.new(objects, { fromFrame = MGE.AtmoPlay.Driver.FIRST_FRAME, rate = Events.rate() })
    if not set then return end
    AP.matchBegin(set, get_world_state())
end

---@return AtmoPlayEvents? this fight's atmo events (statics and props; probes read it)
function Events.atmoSet() return statics end

---Runs an Atmo Play events call on a set; an error stops that set
---@return boolean ok
local function run(fn, which, ws)
    local ok, err = pcall(fn, which, ws)
    if not ok then
        MGE.say("the events stopped working in this fight")
        print("[MGE] events: " .. tostring(err)) -- the details off the chat
    end
    return ok
end

---draw2d: once per new match frame in fights; replays set nothing (atmo statics: watched, Events.watch)
function Events.draw()
    local ws = get_world_state()
    if statics and not run(AP.draw, statics, ws) then
        statics = nil
        MGE.Playable.setMovers(nil)
    end
    if set and not run(AP.draw, set, ws) then set = nil end
end

---pre_draw / enter_frame: replays move the atmo statics as their fight did (from the log)
function Events.watch()
    if not statics then return end
    local ws = get_world_state()
    if ws.replay_mode > 0 and not run(AP.watch, statics, ws) then
        statics = nil
        MGE.Playable.setMovers(nil)
    end
end
remove_hooks(HOOKS)
add_hook("draw2d", HOOKS, function() Events.draw() end)
add_hook("pre_draw", HOOKS, function() Events.watch() end)
add_hook("enter_frame", HOOKS, function() Events.watch() end)
table.insert(MGE.onQuit, function()
    remove_hooks(HOOKS)
    set, statics = nil, nil
end)

MGE.Events = Events
