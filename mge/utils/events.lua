-- Events on the mod's objects (atmoplay/events.lua, docs/atmo-play-plan.md "Plan: events"): read and written as the
-- object's "#atmoplay events" comment line (FileHandler keeps it as a raw line). Test fights run them like Atmo Play
-- does, but from Driver.FIRST_FRAME: editing at frame 0 shows the file's layout
local ModData = MGE.ModData
local AP = MGE.AtmoPlay.Events
local LINE = MGE.AtmoPlay.Format.EVENTS_LINE
local HOOKS = "mge_events"

---@class MGEEvents
local Events = {}
local set = nil ---@type AtmoPlayEvents? this fight's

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

---The kinds an object takes (AP.allowed), in the panel's order
---@param obj FileParserEnvObj
---@return string[]
function Events.kindsFor(obj)
    if obj.kind == "atmo" then -- props shoot, when they can be made real (Collision on)
        local Colliders = MGE.AtmoPlay.Colliders
        local player, objects = Colliders.collision(obj.props)
        return (Colliders.isDynamicFlag(obj.props.flag) and (player or objects)) and { "shoot" } or {}
    end
    local info = { dynamic = not ModData.isStatic(obj, true), linked = ModData.jointIds and ModData.jointIds[obj.id] == true }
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

---After every reload: this fight's events from the mod's objects
function Events.onMatchBegin()
    set = nil
    local objects = {}
    for _, obj in ipairs(ModData.parsed and ModData.parsed.env_obj or {}) do
        if Events.has(obj) then
            objects[#objects + 1] = { id = obj.id, text = Events.textOf(obj), dynamic = not ModData.isStatic(obj, true),
                linked = ModData.jointIds and ModData.jointIds[obj.id] == true }
        end
    end
    -- props that shoot: the test fight's props state (Playable started it already)
    local dynamics = MGE.Playable.dynamicsState and MGE.Playable.dynamicsState()
    if dynamics then
        for _, object in ipairs(AP.atmoObjects(dynamics.props)) do objects[#objects + 1] = object end
    end
    set = AP.new(objects, { fromFrame = MGE.AtmoPlay.Driver.FIRST_FRAME, rate = Events.rate() })
    if not set then return end
    if dynamics then
        local Dynamics = MGE.AtmoPlay.Dynamics
        set.shootProp = function(prop, pos, rot, vel, frame) return Dynamics.shoot(dynamics, prop, pos, rot, vel, frame) end
    end
    AP.matchBegin(set, get_world_state())
    AP.afterProps(set)
end

---draw2d: once per new match frame in fights; replays set nothing
function Events.draw()
    if not set then return end
    local ok, err = pcall(AP.draw, set, get_world_state())
    if not ok then
        set = nil
        MGE.say("the events stopped working in this fight")
        print("[MGE] events: " .. tostring(err)) -- the details off the chat
    end
end
remove_hooks(HOOKS)
add_hook("draw2d", HOOKS, function() Events.draw() end)
table.insert(MGE.onQuit, function()
    remove_hooks(HOOKS)
    set = nil
end)

MGE.Events = Events
