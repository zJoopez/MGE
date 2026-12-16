-- Playable atmo mods, made solid in game by Atmo Play (docs/atmo-play-plan.md) using its own modules
-- (MGE.AtmoPlay), so MGE writes and tests exactly what Atmo Play plays. A mod is playable when its atmo has
-- solid objects (a collide line) or props. File: a note line, the mod with a pool of hidden static objects on
-- every free static id (Format.POOL_MARKER) and its own static objects marked to join the pool
-- (Format.REAL_MARKER: real without Atmo Play), then a header and the atmo as "#@ " lines (skipped by the game).
-- The working copy carries the pool, moved in fights like Atmo Play does; the pool is never in the data: it's
-- rebuilt from free ids on every write. Props (atmo objects without the static bit) are pushable: the file also
-- gets a dynamic pool on free ids 1-48 and a hidden parking platform
local ModData = MGE.ModData
local FileHandler = MGE.FileHandler
local Format = MGE.AtmoPlay.Format
local Colliders = MGE.AtmoPlay.Colliders
local Pool = MGE.AtmoPlay.Pool
local Driver = MGE.AtmoPlay.Driver
local Dynamics = MGE.AtmoPlay.Dynamics

---@class PlayableParams
---@field rule integer pool rule (Atmo Play's pool.lua)
---@field radius number pool reach from a player's center
---@field dradius number? props' reach (Atmo Play's dynamics.lua), its default without one
---@field eventrate integer? events' ongoing actions step every this many frames (utils/events.lua), nil: 1

---@class Playable
local Playable = {
    DEFAULT_RULE = Pool.DEFAULT_RULE,
    DEFAULT_RADIUS = Pool.DEFAULT_RADIUS,
    NOTE = Format.NOTE,
}

---A mod file's lines in parts (Format.split): `lines` is the mod without pools and Atmo Play lines,
---`header` nil for an ordinary mod; poolObjects / dynamicObjects are the file's pools
---@param lines string[]
---@return AtmoPlaySplit|{ poolObjects: AtmoPlayPoolObject[]?, dynamicObjects: AtmoPlayPoolObject[]? }
function Playable.split(lines)
    local split = Format.split(lines)
    if split.header then
        local file = Format.read(lines)
        split.poolObjects, split.dynamicObjects, split.realObjects = file.pool, file.dynamic, file.real
    end
    return split
end

---@return boolean the data is a playable mod: its atmo has solid objects or props
function Playable.isOn()
    return Playable.poolSplitKey(ModData.parsed.atmo) ~= ""
end

---The pool params: the opened mod's header, else the defaults
---@param parsed FileParserResult
---@return PlayableParams
function Playable.params(parsed)
    return parsed.playable or { rule = Playable.DEFAULT_RULE, radius = Playable.DEFAULT_RADIUS }
end

---Whether the mod has events (its objects, atmo statics or props): they need a fire log (Atmo Play's events.lua)
---@param parsed FileParserResult
---@return boolean
function Playable.needsLog(parsed)
    local entities, own = {}, {}
    for i, obj in ipairs(parsed.atmo or {}) do entities[i] = { props = obj.props } end
    for _, obj in ipairs(parsed.env_obj or {}) do
        if MGE.Events and MGE.Events.has(obj) then own[#own + 1] = { events = MGE.Events.textOf(obj) } end
    end
    return MGE.AtmoPlay.Events.needsLog(entities, own)
end

---The fire log's id: the first static id the mod doesn't use (a playable mod's pool plan takes the same), nil when
---none is needed or free
---@param parsed FileParserResult
---@return integer?
function Playable.logId(parsed)
    if not Playable.needsLog(parsed) then return nil end
    local used = {}
    for _, obj in ipairs(parsed.env_obj or {}) do used[obj.id] = true end
    for id = MGE.MAX_NONSTATIC_OBJECTS + 1, MGE.MAX_ENV_OBJECTS do
        if not used[id] then return id end
    end
    return nil
end

---Objects that can join the pool: static, not joint-linked, not a model
---@param obj FileParserEnvObj
---@return boolean
function Playable.poolable(obj)
    if not ModData.isStatic(obj, true) or ModData.jointIds[obj.id] then return false end
    if obj.props.use_model == "1" then return false end
    if MGE.Events and MGE.Events.has(obj) then return false end -- its events move it, not the pool
    return not tostring(obj.props.shape or ""):match("^%s*custom")
end

-- colliders by atmo text: an unchanged atmo isn't rebuilt (~0.1 s on 5k objects)
local colliderCache = { text = nil, colliders = nil, props = nil }

---The atmo's solid objects exactly as Atmo Play sees them
---@param atmo FileParserEnvObj[] the atmo layer
---@return AtmoPlayCollider[] colliders the static ones
---@return AtmoPlayCollider[] props the dynamic ones (pushable in Atmo Play)
function Playable.colliders(atmo)
    -- the footer's text (shared, written again only on changes); its header lines aren't entities
    local text = MGE.Atmo.cachedText(atmo or {}, MGE.Atmo.state.header)
    if colliderCache.text == text then return colliderCache.colliders, colliderCache.props end
    local lines = {}
    for line in (text .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = line end
    local colliders, _, props = Colliders.build(lines)
    colliderCache.text, colliderCache.colliders, colliderCache.props = text, colliders, props
    return colliders, props
end

---What the pools are split by: solid objects and props per group. Positions don't count (every fight
---rereads the atmo), so moves and colors need no reload
---@param atmo FileParserEnvObj[]?
---@return string
---An atmo object's pool class: "s <group>" solid, "p <group>" prop, "n <group>" a prop never real (no pool
---object: counted apart), false when not solid
---@param obj FileParserEnvObj
---@return string|false
local function splitClass(obj)
    local reason, _, group, prop = Colliders.classify(obj.props)
    if reason then return false end
    local never = false
    if prop then
        local player, objects = Colliders.collision(obj.props)
        never = not player and not objects
    end
    return (never and "n " or prop and "p " or "s ") .. group
end

-- the last key, and each object's class with the text cache's snapshot it was read from: only objects whose
-- snapshot changed are classified again (all 5k took ~14 ms per atmo edit)
local splitCache = { text = nil, key = nil, list = nil, snaps = {}, classes = {}, counts = {} }

function Playable.poolSplitKey(atmo)
    local list = atmo or {}
    local text, snaps = MGE.Atmo.cachedText(list, MGE.Atmo.state.header)
    if splitCache.text == text and splitCache.list == list then return splitCache.key end
    local c = splitCache
    if c.list ~= list then c.list, c.snaps, c.classes, c.counts = list, {}, {}, {} end
    local counts = c.counts
    local function count(class, by)
        if not class then return end
        local n = (counts[class] or 0) + by
        counts[class] = n ~= 0 and n or nil
    end
    for i, obj in ipairs(list) do
        if c.snaps[i] ~= snaps[i] then
            count(c.classes[i], -1)
            local class = splitClass(obj)
            count(class, 1)
            c.classes[i], c.snaps[i] = class, snaps[i]
        end
    end
    for i = #c.snaps, #list + 1, -1 do -- objects gone from the end
        count(c.classes[i], -1)
        c.classes[i], c.snaps[i] = nil, nil
    end
    local parts = {}
    for class, n in pairs(counts) do parts[#parts + 1] = class .. "=" .. n end
    table.sort(parts)
    c.text, c.key = text, table.concat(parts, ";")
    return c.key
end

---@type string? poolSplitKey of the loaded pools, nil: not known yet
Playable.loadedKey = nil

---After committed atmo changes: reloads the working copy when the pools no longer fit the atmo (playable or not
---any more: the key is "" then)
---@return boolean reloaded the caller's refresh is done by the reload
function Playable.reloadIfSplitChanged()
    if Playable.loadedKey == nil then return false end
    if Playable.poolSplitKey(ModData.parsed.atmo) == Playable.loadedKey then return false end
    MGE.apply()
    return true
end

---@class PlayablePlan
---@field objects { id: integer, group: string }[] the pool on free ids, by id
---@field real FileParserEnvObj[] the mod's objects in the pool too (marked), by id; a reused plan may hold older
---copies of them: match by id
---@field groups { group: string, colliders: integer, peak: integer, pool: integer }[]
---@field freeIds integer static ids the mod doesn't use
---@field solid integer solid atmo objects
---@field atmo integer all atmo objects
---@field props integer pushable atmo objects (dynamic flag)
---@field dynamic { id: integer, group: string }[] the props' pool (ids 1-48), by id
---@field park integer? the parking platform's id (with props and a dynamic pool)
---@field log integer? the fire log's id (atmo statics with events)

---@type { colliders: table?, props: table?, key: string?, plan: PlayablePlan? } read-only plans are shared
local planCache = {}

local REAL_KEYS = { "shape", "pos", "rot", "sides", "friction", "hardness", "bounce", "flag", "visible", "color" }

---The mod's objects that join the pool: poolable, of a group the atmo's solid objects have (any other would only
---ever stand in for itself)
---@param parsed FileParserResult
---@param colliders AtmoPlayCollider[] the atmo's static colliders
---@return FileParserEnvObj[] by id
function Playable.realObjects(parsed, colliders)
    local groups, out = {}, {}
    for _, c in ipairs(colliders) do groups[c.group] = true end
    if not next(groups) then return out end
    for _, obj in ipairs(parsed.env_obj or {}) do
        if obj.props.pos and Playable.poolable(obj) then
            local shape = Colliders.shapeOf(obj.props.shape) or "box"
            if groups[Colliders.groupKey(shape, obj.props)] then out[#out + 1] = obj end
        end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    return out
end

---The atmo's colliders with the real objects' copies after them (solid whatever their lines say)
---@param colliders AtmoPlayCollider[]
---@param real { id: integer, props: table<string, string> }[]
---@param atmoCount integer the atmo's entities (the copies' indices follow)
---@return AtmoPlayCollider[] all a new list
---@return string[] fixed the copies' groups, one per object
function Playable.withCopies(colliders, real, atmoCount)
    local all, fixed = {}, {}
    for i, c in ipairs(colliders) do all[i] = c end
    if real[1] then
        local copies = Colliders.build({ entities = Format.copyEntities(real) },
            { solid = true, firstIndex = atmoCount + 1 })
        for _, c in ipairs(copies) do
            all[#all + 1] = c
            fixed[#fixed + 1] = c.group
        end
    end
    return all, fixed
end

---The pool a save would write: free static ids split by Pool.plan, the mod's own static objects of the atmo's
---groups counted in. With props, free ids 1-48 are their pool and the first free static id their parking platform
---@param parsed FileParserResult
---@param colliders AtmoPlayCollider[]? Playable.colliders(parsed.atmo), made when not given
---@param props AtmoPlayCollider[]? its second result
---@return PlayablePlan
function Playable.poolPlan(parsed, colliders, props)
    if MGE.JointBalls then parsed = MGE.JointBalls.expand(parsed) end -- their ids aren't free
    local params = Playable.params(parsed)
    local used = {}
    for _, obj in ipairs(parsed.env_obj or {}) do used[obj.id] = true end
    local free, freeDynamic = {}, {}
    for id = MGE.MAX_NONSTATIC_OBJECTS + 1, MGE.MAX_ENV_OBJECTS do
        if not used[id] then free[#free + 1] = id end
    end
    for id = 1, MGE.MAX_NONSTATIC_OBJECTS do
        if not used[id] then freeDynamic[#freeDynamic + 1] = id end
    end
    if not colliders then colliders, props = Playable.colliders(parsed.atmo) end
    props = props or {}
    local real = Playable.realObjects(parsed, colliders)
    -- the same colliders (an unchanged atmo), real objects and free ids: the same plan. Every edit of a playable
    -- mod reloads, and planning a 5k atmo took ~95 ms
    local needsLog = Playable.needsLog(parsed)
    local parts = { table.concat(free, ","), table.concat(freeDynamic, ","), tostring(params.radius),
        tostring(params.dradius), tostring(needsLog) }
    for _, obj in ipairs(real) do
        parts[#parts + 1] = obj.id
        for _, k in ipairs(REAL_KEYS) do parts[#parts + 1] = obj.props[k] or "" end
    end
    local key = table.concat(parts, "|")
    if planCache.colliders == colliders and planCache.props == props and planCache.key == key then
        return planCache.plan
    end
    local dynamic, park = {}, nil
    local log = needsLog and table.remove(free, 1) or nil -- Playable.logId's
    if #props > 0 and #freeDynamic > 0 and #free > 0 then
        park = table.remove(free, 1)
        -- only props that can become real get pool objects
        local real = {}
        for _, p in ipairs(props) do
            if not p.noReal then real[#real + 1] = p end
        end
        dynamic = #real > 0 and Pool.plan(real, freeDynamic, tonumber(params.dradius) or Dynamics.DEFAULT_RADIUS, nil,
            MGE.AtmoPlay.Events.shotRoom(real)).objects or {}
    end
    local all, fixed = Playable.withCopies(colliders, real, #(parsed.atmo or {}))
    local plan = Pool.plan(all, free, tonumber(params.radius) or Playable.DEFAULT_RADIUS, fixed)
    local result = { objects = plan.objects, real = real, groups = plan.groups, freeIds = #free, solid = #colliders,
        atmo = #(parsed.atmo or {}), props = #props, dynamic = dynamic, park = park, log = log }
    planCache = { colliders = colliders, props = props, key = key, plan = result }
    return result
end

---Adds a pool object's lines: the keys, then the group's friction / hardness / bounce / mass (fixed once
---loaded), then visible
---@param obj FileParserEnvObj
---@param keys string[]
---@param group string
---@return FileParserEnvObj obj
local function withLines(obj, keys, group)
    -- replays don't record live-set bounce / flags, so the group's values are written
    local _, friction, hardness, bounce, flagBits, mass = Colliders.splitGroup(group)
    if flagBits ~= "" then obj.props.flag = tostring((tonumber(obj.props.flag) or 0) + tonumber(flagBits)) end
    for _, key in ipairs(keys) do obj.lines[#obj.lines + 1] = { key = key } end
    for _, line in ipairs({ { "friction", friction }, { "hardness", hardness }, { "bounce", bounce }, { "mass", mass } }) do
        local key, value = line[1], line[2]
        if value ~= "" then
            local listed = obj.props[key] ~= nil -- the prop look may have written it
            obj.props[key] = value
            if not listed then obj.lines[#obj.lines + 1] = { key = key } end
        end
    end
    obj.lines[#obj.lines + 1] = { key = "visible" }
    return obj
end

local POOL_KEYS = { "shape", "pos", "rot", "sides", "color", "flag" }

---A pool object: static, parked far below the map; shown grey for replays without Atmo Play (it and MGE hide it)
---@param id integer
---@param group string Colliders.groupKey
---@return FileParserEnvObj
local function poolObject(id, group)
    local shape = Colliders.splitGroup(group)
    return withLines({
        kind = "env_obj",
        id = id,
        props = {
            shape = shape,
            pos = id .. " 0 " .. Driver.PARK_Z,
            rot = "0 0 0",
            sides = "1 1 1",
            color = Format.POOL_COLOR,
            flag = tostring(Colliders.STATIC_FLAG),
            visible = "1",
        },
        lines = { { raw = Format.POOL_MARKER } },
    }, POOL_KEYS, group)
end

---Each prop group's most common size, mass and bounce: its pool objects are written so, so taking
---those props resizes nothing
---@param props AtmoPlayCollider[]?
---@return table<string, { sides: number[], mass: number?, bounce: number? }> by group
function Playable.propLooks(props)
    local counts, looks, best = {}, {}, {}
    for _, p in ipairs(props or {}) do
        local key = string.format("%.6g %.6g %.6g|%s|%s", p.sides[1], p.sides[2], p.sides[3], tostring(p.mass),
            tostring(p.bounce))
        counts[p.group] = counts[p.group] or {}
        local n = (counts[p.group][key] or 0) + 1
        counts[p.group][key] = n
        if not best[p.group] or n > best[p.group] then
            best[p.group] = n
            looks[p.group] = { sides = p.sides, mass = p.mass, bounce = p.bounce }
        end
    end
    return looks
end

---A prop pool object: dynamic, on the parking platform. Faint by alpha, not hidden: hidden objects get
---no move-prediction ghost
---@param id integer 1-48
---@param group string Colliders.groupKey
---@param look { sides: number[], mass: number?, bounce: number? }? Playable.propLooks'
---@param pos number[]? parking spot, default Dynamics.parkPos
---@return FileParserEnvObj
local function dynamicObject(id, group, look, pos)
    local shape = Colliders.splitGroup(group)
    pos = pos or { Dynamics.parkPos(id) }
    local s = look and look.sides or { Dynamics.PARK_SIDE, Dynamics.PARK_SIDE, Dynamics.PARK_SIDE }
    local obj = {
        kind = "env_obj",
        id = id,
        props = { shape = shape, pos = FileHandler.formatNumbers(pos[1], pos[2], pos[3]), rot = "0 0 0",
            sides = FileHandler.formatNumbers(s[1], s[2], s[3]), color = "1 1 1 " .. Dynamics.POOL_ALPHA, flag = "0",
            visible = "1" },
        lines = { { raw = Format.DYNAMIC_MARKER } },
    }
    local keys = { unpack(POOL_KEYS) }
    if look and look.mass then
        obj.props.mass = FileHandler.formatNumbers(look.mass)
        keys[#keys + 1] = "mass"
    end
    if look and look.bounce then
        obj.props.bounce = FileHandler.formatNumbers(look.bounce)
        keys[#keys + 1] = "bounce"
    end
    return withLines(obj, keys, group)
end

---The props' parking platform: hidden, static, high above the map
---@param id integer
---@param platform { pos: number[], sides: number[] }? Dynamics.parkLayout's
---@return FileParserEnvObj
local function parkObject(id, platform)
    local s = platform and platform.sides or Dynamics.PLATFORM_SIDES
    local obj = {
        kind = "env_obj",
        id = id,
        props = { shape = "box", pos = FileHandler.formatNumbers(0, 0, Dynamics.PARK_Z), rot = "0 0 0",
            sides = FileHandler.formatNumbers(s[1], s[2], s[3]), color = "1 1 1 1",
            flag = tostring(Colliders.STATIC_FLAG), visible = "0" },
        lines = { { raw = Format.PARK_MARKER } },
    }
    for _, key in ipairs({ "shape", "pos", "rot", "sides", "color", "flag", "visible" }) do
        obj.lines[#obj.lines + 1] = { key = key }
    end
    return obj
end

---The fire log (atmo statics' events): hidden, static, far below the map, no seed yet
---@param id integer
---@return FileParserEnvObj
local function logObject(id)
    local obj = {
        kind = "env_obj",
        id = id,
        props = { shape = "box", pos = "0 0 " .. Driver.PARK_Z, rot = "0 0 0", sides = "1 1 1", color = "1 1 1 1",
            flag = tostring(Colliders.STATIC_FLAG), visible = "0" },
        lines = { { raw = Format.LOG_MARKER } },
    }
    for _, key in ipairs({ "shape", "pos", "rot", "sides", "color", "flag", "visible" }) do
        obj.lines[#obj.lines + 1] = { key = key }
    end
    return obj
end

---The mod with its fire log when the atmo needs one (a drawn or plain mod's file; playable ones get it from the
---pool plan). The data is left as it is
---@param parsed FileParserResult
---@return FileParserResult
function Playable.withLog(parsed)
    local id = Playable.logId(parsed)
    if not id then return parsed end
    local copy = ModData.copy(parsed)
    copy.env_obj = {}
    for i, obj in ipairs(parsed.env_obj or {}) do copy.env_obj[i] = obj end
    copy.env_obj[#copy.env_obj + 1] = logObject(id)
    table.sort(copy.env_obj, function(a, b) return a.id < b.id end)
    return copy
end

---A real object as the file writes it: marked, its flag written (Atmo Play reads lines, not the game). The data's
---object is left as it is
---@param obj FileParserEnvObj
---@return FileParserEnvObj
local function markedReal(obj)
    local out = ModData.copy(obj)
    out.props = ModData.copy(obj.props)
    out.lines = { { raw = Format.REAL_MARKER } }
    for _, line in ipairs(obj.lines or {}) do out.lines[#out.lines + 1] = line end
    if out.props.flag == nil then
        local ok, flag = pcall(get_obj_flag, obj.id - 1)
        out.props.flag = tostring(ok and tonumber(flag) or Colliders.STATIC_FLAG)
    end
    return out
end

---The playable mod's text: note, mod with pools, header, atmo
---@param parsed FileParserResult
---@param atmoText string the atmo as its file would hold it (Atmo.text)
---@param colliders AtmoPlayCollider[]? Playable.colliders(parsed.atmo), made when not given
---@param props AtmoPlayCollider[]? its second result
---@return string text, PlayablePlan plan
function Playable.text(parsed, atmoText, colliders, props)
    if not colliders then colliders, props = Playable.colliders(parsed.atmo) end
    if MGE.JointBalls then parsed = MGE.JointBalls.expand(parsed) end -- before the pool takes every free id
    local plan = Playable.poolPlan(parsed, colliders, props)
    local copy = ModData.copy(parsed)
    copy.env_obj = {}
    -- by id: a reused plan may hold an older copy of the objects (undo restores copies)
    local marked = {}
    for _, obj in ipairs(plan.real) do marked[obj.id] = true end
    for _, obj in ipairs(parsed.env_obj or {}) do
        copy.env_obj[#copy.env_obj + 1] = marked[obj.id] and markedReal(obj) or obj
    end
    for _, p in ipairs(plan.objects) do copy.env_obj[#copy.env_obj + 1] = poolObject(p.id, p.group) end
    local looks, laid = Playable.propLooks(props), {}
    for _, p in ipairs(plan.dynamic) do
        local look = looks[p.group]
        laid[#laid + 1] = { id = p.id, shape = (Colliders.splitGroup(p.group)),
            sides = look and look.sides or { Dynamics.PARK_SIDE, Dynamics.PARK_SIDE, Dynamics.PARK_SIDE } }
    end
    local spots, platform = Dynamics.parkLayout(laid)
    for _, p in ipairs(plan.dynamic) do
        copy.env_obj[#copy.env_obj + 1] = dynamicObject(p.id, p.group, looks[p.group], spots[p.id])
    end
    if plan.park and #plan.dynamic > 0 then copy.env_obj[#copy.env_obj + 1] = parkObject(plan.park, platform) end
    if plan.log then copy.env_obj[#copy.env_obj + 1] = logObject(plan.log) end
    table.sort(copy.env_obj, function(a, b) return a.id < b.id end)
    local out = { FileHandler.withNote(FileHandler.modText(copy), Format.NOTE), "",
        Format.headerLine(Playable.params(parsed)) }
    MGE.Atmo.appendHidden(out, atmoText)
    return table.concat(out, "\n"), plan
end

---The working copy: the playable text without atmo lines (MGE draws the atmo; the header keeps the
---pool out of the data on reload)
---@param parsed FileParserResult
---@return string
function Playable.workingText(parsed)
    Playable.loadedKey = Playable.poolSplitKey(parsed.atmo)
    return (Playable.text(parsed, "", Playable.colliders(parsed.atmo))) -- passes both colliders and props
end

---------------------------------------------------------------------------------------------------- playing in the editor

-- editor test settings (Settings, config.cfg), not part of the mod
Playable.flightLevel = Dynamics.DEFAULT_LEVEL -- how drawn props fly (Dynamics.LEVELS)
Playable.ghosts = true -- flying props' move predictions
Playable.pauseFar = false -- props far from every player pause

local PLAY_HOOKS = MGE.hookname .. "_playable"
---@type AtmoPlayDriver?
local driver = nil
---@type table? the props in fights (Atmo Play's dynamics.lua), nil without props
local dynamics = nil
---@type number? the player's replaycache while props have it off (cached replays misplace them)
local cacheBefore = nil

---Settings > Ghosts
---@param on boolean
function Playable.setGhosts(on)
    Playable.ghosts = on and true or false
    if not Playable.ghosts and dynamics then Dynamics.dropPrediction(dynamics) end
end

---Settings > Distant; current props take it from the next fight
---@param on boolean
function Playable.setPauseFar(on)
    Playable.pauseFar = on and true or false
    if dynamics then Dynamics.setPauseFar(dynamics, Playable.pauseFar) end
end

---Settings > Detail; current props take it from the next fight
---@param level string
function Playable.setFlightLevel(level)
    Playable.flightLevel = Dynamics.level(level)
    if dynamics then Dynamics.setLevel(dynamics, Playable.flightLevel) end
end

---The player's replaycache while props have it off (config.cfg keeps it in case the game closes first)
---@return number?
function Playable.cacheBefore() return cacheBefore end

---Gives a replaycache back, unless the player changed it meanwhile (not 0 any more)
---@param before number?
function Playable.giveCacheBack(before)
    if before == nil then return end
    local ok, value = pcall(get_option, "replaycache")
    if ok and tonumber(value) == 0 then pcall(set_option, "replaycache", before) end
end

local function saveCache()
    if not MGE.Config then return end
    MGE.Config.values.replayCache = cacheBefore -- nil clears it (save keeps a value only a getter gives)
    MGE.Config.save()
end

local function setReplayCache(withProps)
    if withProps and cacheBefore == nil and Dynamics.CACHE_OFF then
        local ok, value = pcall(get_option, "replaycache")
        if ok and tonumber(value) and tonumber(value) ~= 0 then
            cacheBefore = tonumber(value)
            set_option("replaycache", 0)
            saveCache()
            MGE.say("replay cache off while props are loaded")
        end
    elseif not withProps and cacheBefore ~= nil then
        Playable.giveCacheBack(cacheBefore)
        cacheBefore = nil
        saveCache()
    end
end

---Runs a Dynamics call; an error stops the props, not the static pool
local function runDynamics(fn, ws)
    if not dynamics then return end
    local ok, err = pcall(fn, dynamics, ws)
    if not ok then
        dynamics = nil
        if driver then driver.moreCenters, driver.centersAt = nil, nil end
        MGE.say("playable: props stopped: " .. tostring(err))
    end
end

---@type AtmoPlayRealSet? the mod's objects in the pool: hidden from a fight's first frame, shown at frame 0 (editing)
local realSet = nil
---@type AtmoPlayRealSet? the grey pool objects: always hidden (MGE draws the atmo)
local poolSet = nil
---@type FileParserEnvObj[] those objects in the data, while hidden (Highlight draws them as the atmo)
local hiddenReal = {}
---@type table<integer, boolean> their 0-based ids, while hidden
local hiddenIds = {}
---@type table<integer, AtmoPlayCollider> this fight's colliders of atmo statics with events, by atmo index (copies:
---the cached ones stay where the file has them)
local movingColliders = {}
---@type table<integer, AtmoPlayEventState> atmo statics events move (utils/events.lua), by atmo index: drawn there
local movers = {}

---The pooled objects hidden now (Highlight draws them with the atmo where the data has them), nil when none
---@return FileParserEnvObj[]?
function Playable.hiddenReal()
    return realSet ~= nil and realSet.hidden and hiddenReal[1] ~= nil and hiddenReal or nil
end

---@param id integer 0-based
---@return boolean hidden as a pooled object now (its copy is drawn)
function Playable.isHiddenReal(id)
    return realSet ~= nil and realSet.hidden and hiddenIds[id] == true
end

local function showReal()
    if realSet and realSet.hidden then Driver.setRealHidden(realSet, false) end
end

---After every reload: a driver for the loaded file's pool (and props), placed for this fight
function Playable.onMatchBegin()
    driver, dynamics, movingColliders = nil, nil, {}
    showReal() -- editing is at frame 0: the objects where they are, as the game loaded them
    realSet, poolSet, hiddenReal, hiddenIds = nil, nil, {}, {}
    Dynamics.release() -- the last props' buffers
    -- every exit without props restores the replay cache
    if not Playable.isOn() then
        setReplayCache(false)
        return
    end
    local loaded = ModData.loadedPlayable
    if not (loaded and loaded.poolObjects) then
        setReplayCache(false)
        return
    end
    -- an opened mod's pools were planned for its atmo
    Playable.loadedKey = Playable.loadedKey or Playable.poolSplitKey(ModData.parsed.atmo)
    local atmoColliders, props = Playable.colliders(ModData.parsed.atmo)
    local real = loaded.realObjects or {}
    local colliders = Playable.withCopies(atmoColliders, real, #(ModData.parsed.atmo or {}))
    local still = {} -- what drawn flights hit: not the statics events move
    for i, c in ipairs(colliders) do
        local a = ModData.parsed.atmo and ModData.parsed.atmo[c.index]
        local events = a and a.kind == "atmo" and a.props.events
        if events and events:match("%S") then
            local copy = {}
            for k, v in pairs(c) do copy[k] = v end
            copy.moves = true
            colliders[i], movingColliders[c.index] = copy, copy
        else
            still[#still + 1] = colliders[i]
        end
    end
    local objects = {}
    for _, obj in ipairs(loaded.poolObjects) do objects[#objects + 1] = obj end
    for _, obj in ipairs(real) do objects[#objects + 1] = obj end
    local pool, err = Pool.new(objects, colliders, Playable.params(ModData.parsed))
    if not pool then
        MGE.say("playable: " .. tostring(err))
        setReplayCache(false)
        return
    end
    driver = Driver.new(pool)
    realSet = Driver.realSet(real)
    poolSet = Driver.poolSet(loaded.poolObjects)
    if poolSet then Driver.setRealHidden(poolSet, true) end
    if realSet then
        local byId = {}
        for _, obj in ipairs(ModData.parsed.env_obj or {}) do byId[obj.id] = obj end
        for _, obj in ipairs(real) do
            hiddenIds[obj.id - 1] = true
            if byId[obj.id] then hiddenReal[#hiddenReal + 1] = byId[obj.id] end
        end
    end
    local skip = {}
    for _, object in ipairs(loaded.dynamicObjects or {}) do skip[object.id] = true end
    driver.follow = Driver.dynamicIds(skip)
    if #props > 0 then
        -- the mod's dynamic objects push props too
        local params = { dradius = Playable.params(ModData.parsed).dradius, follow = driver.follow,
            statics = still, level = Playable.flightLevel, pauseFar = Playable.pauseFar }
        dynamics = Dynamics.new(loaded.dynamicObjects or {}, props, params)
        local d = dynamics
        driver.moreCenters = function() return Dynamics.centers(d) end
        -- the players' centers the props read for a frame (as Atmo Play), not read again
        driver.centersAt = function(frame) return Dynamics.playerCentersAt(d, frame) end
    end
    setReplayCache(dynamics ~= nil and #dynamics.entries > 0)
    local ws = get_world_state()
    runDynamics(Dynamics.matchBegin, ws) -- first: the static pool covers the props
    Driver.matchBegin(driver, ws)
end

-- one reused ghost per moved prop (a copy a frame was most of MGE's garbage)
local movedGhosts = {}

---@return AtmoPlayDynamics? this fight's props state (events shoot props through it)
function Playable.dynamicsState() return dynamics end

---This fight's atmo statics with events (utils/events.lua): their colliders, and their states drawn
---@param objects AtmoPlayEventObject[]
function Playable.setMovers(objects)
    movers = {}
    for _, object in ipairs(objects or {}) do
        if object.state then
            movers[object.index] = object.state
            object.collider = movingColliders[object.index]
        end
    end
end

---An atmo static's events moved it: its collider follows (the pool's objects on it are placed again)
---@param object AtmoPlayEventObject
function Playable.moveStatic(object)
    if object.collider then Pool.moveTo(driver and driver.pool, object.collider, object.state) end
end

---Whether props or event-moved statics are moving (movedGhost can return other than g)
---@return boolean
function Playable.moving() return dynamics ~= nil or next(movers) ~= nil end

---A prop's or event-moved static's ghost where it is now, else g. nil for a carried prop (its pool object shows it)
---@param index integer the atmo list index
---@param g AtmoGhost
---@return AtmoGhost?
function Playable.movedGhost(index, g)
    local st = movers[index]
    if st then
        local ghost = movedGhosts[index]
        if not ghost or ghost.from ~= g then
            ghost = ModData.copy(g)
            ghost.from = g
            movedGhosts[index] = ghost
        end
        if ghost.sidesOf ~= st.sides then
            local s = st.sides
            ghost.sides = { math.max(s[1], 0.01), math.max(s[2], 0.01), math.max(s[3], 0.01) }
            ghost.radius, ghost.sidesOf = Colliders.radius(ghost.shape, ghost.sides), st.sides
        end
        ghost.pos, ghost.frame, ghost.rotTB = st.pos, st.frame, st.rot
        return ghost
    end
    if not dynamics then return g end
    if Dynamics.isCarried(dynamics, index) then return nil end
    local pos, rot, sides = Dynamics.movedPose(dynamics, index)
    if not pos then return g end
    local ghost = movedGhosts[index]
    if not ghost or ghost.from ~= g then
        ghost = ModData.copy(g)
        ghost.from = g
        movedGhosts[index] = ghost
    end
    -- rotTB: drawn as is, no frame built
    ghost.pos, ghost.rotTB = pos, rot
    if ghost.sidesOf ~= (sides or g.sides) then -- an event's size, else the atmo's
        ghost.sides = sides or g.sides
        ghost.radius, ghost.sidesOf = Colliders.radius(ghost.shape, ghost.sides), sides or g.sides
    end
    return ghost
end

local shotGhostOf = setmetatable({}, { __mode = "k" }) -- one reused ghost per shot
local shotsOut = {}

---Test fights' shots (Dynamics.shoot: copies of their ammo) not carried, as ghosts of their ammo where they are
---@param ghosts table<integer, AtmoGhost> the atmo's ghosts by list index
---@return { ghost: AtmoGhost, index: integer }[] reused: read before the next call
function Playable.shotGhosts(ghosts)
    local n = 0
    for _, shot in ipairs(dynamics and dynamics.shots or {}) do
        local index = shot.ammo and shot.ammo.index
        local g = index and ghosts[index]
        if g and not shot.entry then
            local ghost = shotGhostOf[shot]
            if not ghost or ghost.from ~= g then
                ghost = ModData.copy(g)
                ghost.from = g
                shotGhostOf[shot] = ghost
            end
            ghost.pos, ghost.rotTB = shot.pos, shot.rot
            n = n + 1
            local out = shotsOut[n] or {}
            shotsOut[n] = out
            out.ghost, out.index = ghost, index
        end
    end
    for i = #shotsOut, n + 1, -1 do shotsOut[i] = nil end
    return shotsOut
end

---draw3d: the flying props' move predictions, like the game's own objects'
---@param onScreen (fun(x: number, y: number, z: number, r: number): boolean)? highlight.lua's view check
function Playable.drawGhosts(onScreen)
    if not dynamics or not Playable.ghosts then return end
    local ok, err = pcall(Dynamics.drawGhosts, dynamics, get_world_state(), onScreen)
    if not ok and not Playable.ghostError then
        Playable.ghostError = true -- once a session
        MGE.say("playable: prop ghosts failed: " .. tostring(err))
    end
end

---draw2d: the pools follow the players once per new match frame; replays move nothing
function Playable.draw()
    if not driver then return end
    local ws = get_world_state()
    runDynamics(Dynamics.draw, ws)
    local ok, err = pcall(Driver.draw, driver, ws)
    if not ok then
        driver, dynamics = nil, nil
        MGE.say("playable: the pool stopped moving: " .. tostring(err))
    end
end
remove_hooks(PLAY_HOOKS)
add_hook("draw2d", PLAY_HOOKS, function() Playable.draw() end)
-- Replays are watched in pre_draw, before draw3d draws the atmo: in draw2d a released prop vanished for a
-- frame and a taken one showed twice
local function watchReplay()
    if not dynamics then return end
    local ws = get_world_state()
    if ws.replay_mode > 0 then runDynamics(Dynamics.draw, ws) end
end
---pre_draw: pooled objects shown at frame 0 (editing), hidden from the first moved frame (fights and replays) and
---again after a replay showed them; the grey pool always hidden; replays' props
function Playable.preDraw()
    if realSet then Driver.keepReal(realSet, get_world_state().match_frame >= Driver.FIRST_FRAME) end
    if poolSet then Driver.keepReal(poolSet, true) end
    watchReplay()
end
add_hook("pre_draw", PLAY_HOOKS, function() Playable.preDraw() end)
-- and every physics frame, so no take or release falls between drawn frames; also samples players for
-- far props' pauses (same in fights and replays)
add_hook("enter_frame", PLAY_HOOKS, function()
    watchReplay()
    if dynamics and dynamics.pauseFar then runDynamics(Dynamics.sample, get_world_state()) end
end)
table.insert(MGE.onQuit, function()
    remove_hooks(PLAY_HOOKS)
    showReal()
    -- not at match_begin: the reload already shows them as the file has them, and the ids may be another mod's
    if poolSet and poolSet.hidden then Driver.setRealHidden(poolSet, false) end
    driver, dynamics, realSet, poolSet, movers, movingColliders = nil, nil, nil, nil, {}, {}
    setReplayCache(false)
end)

MGE.Playable = Playable
return Playable
