-- Makes a playable mod (docs/atmo-play-plan.md, part 1) from a base mod's lines and an atmo's lines. Plain text
-- work, no game needed: a developer tool (tools/atmoplay/build_playable.lua). MGE makes playable mods in the
-- editor with its own code (mge/utils/playable.lua) and the same Pool.plan.
--   1. The base mod's lines stay as they are. Its static objects of a group the atmo has (not joint-linked, not
--      models, no events) join the pool too (REAL_MARKER): real without Atmo Play, hidden and drawn as copies with it.
--   2. Every free static id (above MAX_NONSTATIC, the range static objects need) gets a pool object: a
--      hidden static object with the pool marker, parked far below the map. No more pool objects than
--      collidable atmo objects.
--   3. The pool is split by group (shape, friction and hardness: the game can't change those on an object), in
--      proportion to how many of each group a player can have in reach at once (sampled over the map),
--      at least one per group while ids last; the pooled real objects count as members already.
--   4. The header and the atmo, every line behind "#@ ". Atmo objects without a collide line get "collide 1 1"
--      (no line is drawn only; the atmos this tool gets are maps, meant solid).
--   5. Atmo statics with events get a fire log (LOG_MARKER, events.lua) on the first free static id.
-- Lines Atmo Play wrote before (note, header, pool objects, markers, "#@ " lines) are dropped first, so building
-- from a playable mod replaces its pool and atmo.

local NS = ATMOPLAY_LOADING -- the namespace the loader gives (Atmo Play's ATMOPLAY, MGE's MGE.AtmoPlay)

local Format = NS.Format
local Colliders = NS.Colliders
local Pool = NS.Pool

---@class AtmoPlayBuildOptions
---@field rule integer? pool rule written to the header (Pool.DEFAULT_RULE)
---@field radius number? pool reach written to the header (Pool.DEFAULT_RADIUS)
---@field maxId integer? highest env_obj id (256)
---@field maxNonStatic integer? highest id outside the static range (48)
---@field lowIds boolean? also use free ids 1..maxNonStatic for the pool

---@class AtmoPlayBuildStats
---@field kept integer the base mod's objects outside the pool
---@field pooled integer the base mod's static objects in the pool too (REAL_MARKER)
---@field pool integer pool objects
---@field freeIds integer free ids the pool could use
---@field collidable integer collidable atmo objects (pooled objects' copies included)
---@field atmoObjects integer all atmo objects
---@field skipped table<string, integer> atmo objects drawn but not collidable, by reason
---@field groups { group: string, colliders: integer, peak: integer, pool: integer }[]
---@field log integer? the fire log's id (atmo statics with events)

---@class AtmoPlayBuilder
local Builder = {
    MAX_ID = 256,
    MAX_NONSTATIC = 48,
    STATIC_FLAG = 8,
    PARK_Z = -100000,
    INDENT = "   ",
}

---@param line string
---@return string
local function stripCR(line)
    return (line:gsub("\r$", ""))
end

---The base mod in pieces: text lines, env_obj blocks and env_obj_joint blocks, in order
---@param lines string[]
---@return table[] items { kind = "text", line } | { kind = "env_obj" | "env_obj_joint", id, header, body, props }
local function readBase(lines)
    local items, i = {}, 1
    while i <= #lines do
        local line = stripCR(lines[i])
        local objectId = line:match("^%s*env_obj%s+(%d+)")
        local jointId, obj1, obj2 = line:match("^%s*env_obj_joint%s+(%d+)%s+(%d+)%s+(%d+)")
        if objectId or jointId then
            local item = {
                kind = objectId and "env_obj" or "env_obj_joint",
                id = tonumber(objectId or jointId),
                obj1 = tonumber(obj1), obj2 = tonumber(obj2),
                header = line, body = {}, props = {}, pool = false,
            }
            i = i + 1
            while i <= #lines and not Format.isSectionStart(stripCR(lines[i])) do
                local bodyLine = stripCR(lines[i])
                local trimmed = bodyLine:match("^%s*(.-)%s*$")
                if trimmed == Format.POOL_MARKER or trimmed == Format.LOG_MARKER then
                    item.pool = true
                elseif trimmed == Format.REAL_MARKER then -- marked again if it still joins the pool
                    item.real = true
                elseif Format.isOwnLine(bodyLine) then -- the header or atmo lines after a pool block
                    break
                else
                    item.body[#item.body + 1] = bodyLine
                    local events = Format.eventsText(trimmed)
                    if events and events:match("%S") then item.events = true end -- as MGE's Events.has
                    local key, value = trimmed:match("^([%a_]+)%s+(.-)$")
                    if key then item.props[key] = value end
                end
                i = i + 1
            end
            if not item.pool then items[#items + 1] = item end
        else
            if not Format.isOwnLine(line) then items[#items + 1] = { kind = "text", line = line } end
            i = i + 1
        end
    end
    -- trailing blank lines (the pool follows them)
    while #items > 0 and items[#items].kind == "text" and items[#items].line:match("^%s*$") do
        table.remove(items)
    end
    return items
end

---@param props table<string, string>
---@return boolean
local function isStatic(props)
    local flag = tonumber(props.flag)
    if not flag then return false end -- no flag line: 0, a dynamic object
    return math.floor(flag / Builder.STATIC_FLAG) % 2 == 1
end

---@param props table<string, string>
---@return boolean
local function isModel(props)
    return props.use_model == "1" or tostring(props.shape or ""):match("^%s*custom") ~= nil
end

---The atmo's lines, each entity without a collide line given "collide 1 1"
---@param lines string[]
---@return string[]
local function solidAtmo(lines)
    local out, i = {}, 1
    while i <= #lines do
        local line = stripCR(lines[i])
        out[#out + 1] = line
        i = i + 1
        if line:match("^%s*env_obj%s") then
            local first, has = i, false
            while i <= #lines and not stripCR(lines[i]):match("^%s*env_obj%s") do
                if stripCR(lines[i]):match("^%s*collide%s") then has = true end
                i = i + 1
            end
            if not has then out[#out + 1] = Builder.INDENT .. "collide 1 1" end
            for k = first, i - 1 do out[#out + 1] = stripCR(lines[k]) end
        end
    end
    return out
end

---A pool object's lines: shown grey (replays without Atmo Play), Atmo Play hides it
---@param id integer
---@param group string Colliders.groupKey: shape|friction|hardness|bounce|flag bits, empty ones at the end left out
---@return string[]
local function poolBlock(id, group)
    local shape, friction, hardness, bounce, flagBits = Colliders.splitGroup(group)
    local lines = {
        "env_obj " .. id,
        Builder.INDENT .. Format.POOL_MARKER,
        Builder.INDENT .. "shape " .. shape,
        Builder.INDENT .. "pos " .. id .. " 0 " .. Builder.PARK_Z,
        Builder.INDENT .. "rot 0 0 0",
        Builder.INDENT .. "sides 1 1 1",
        Builder.INDENT .. "color " .. Format.POOL_COLOR,
        Builder.INDENT .. "flag " .. (Builder.STATIC_FLAG + (tonumber(flagBits) or 0)),
    }
    if friction ~= "" then lines[#lines + 1] = Builder.INDENT .. "friction " .. friction end
    if hardness ~= "" then lines[#lines + 1] = Builder.INDENT .. "hardness " .. hardness end
    if bounce ~= "" then lines[#lines + 1] = Builder.INDENT .. "bounce " .. bounce end
    lines[#lines + 1] = Builder.INDENT .. "visible 1"
    return lines
end

---The fire log's lines (atmo statics' events): hidden, static, far below the map, seed 0 (none yet)
---@param id integer
---@return string[]
function Builder.logBlock(id)
    return { "env_obj " .. id, Builder.INDENT .. Format.LOG_MARKER, Builder.INDENT .. "shape box",
        Builder.INDENT .. "pos 0 0 " .. Builder.PARK_Z, Builder.INDENT .. "rot 0 0 0", Builder.INDENT .. "sides 1 1 1",
        Builder.INDENT .. "color 1 1 1 1", Builder.INDENT .. "flag " .. Builder.STATIC_FLAG,
        Builder.INDENT .. "visible 0" }
end

---Makes the playable mod
---@param baseLines string[] the base mod's lines ({} for the built-in classic, which has no file)
---@param atmoLines string[] the atmo's lines
---@param options AtmoPlayBuildOptions?
---@return string[]? lines, AtmoPlayBuildStats|string stats or the error
function Builder.build(baseLines, atmoLines, options)
    options = options or {}
    local maxId = options.maxId or Builder.MAX_ID
    local maxNonStatic = options.maxNonStatic or Builder.MAX_NONSTATIC
    local rule = options.rule or Pool.DEFAULT_RULE
    local radius = options.radius or Pool.DEFAULT_RADIUS

    local items = readBase(baseLines)
    local linked = {}
    for _, item in ipairs(items) do
        if item.kind == "env_obj_joint" then
            if item.obj1 then linked[item.obj1] = true end
            if item.obj2 then linked[item.obj2] = true end
        end
    end

    local atmo = solidAtmo(atmoLines)
    local parsed = Colliders.parse(atmo)
    local colliders, colliderStats = Colliders.build(parsed)
    if #colliders == 0 then return nil, "the atmo has no collidable objects (positioned boxes, spheres, cylinders)" end
    local atmoGroups = {}
    for _, c in ipairs(colliders) do atmoGroups[c.group] = true end

    -- the base mod's static objects of a group the atmo has join the pool; every object keeps its id
    local used, kept, real = {}, 0, {}
    for _, item in ipairs(items) do
        if item.kind == "env_obj" then
            used[item.id] = true
            item.real = false
            -- an object with events stays itself (its events move it, not the pool)
            if isStatic(item.props) and not linked[item.id] and not isModel(item.props) and item.props.pos
                and not item.events then
                local shape = Colliders.shapeOf(item.props.shape) or "box"
                item.real = atmoGroups[Colliders.groupKey(shape, item.props)] == true
            end
            if item.real then real[#real + 1] = item else kept = kept + 1 end
        end
    end
    local fixed = {}
    if real[1] then
        local copies = Colliders.build({ entities = Format.copyEntities(real) },
            { solid = true, firstIndex = #parsed.entities + 1 })
        for _, c in ipairs(copies) do
            colliders[#colliders + 1] = c
            fixed[#fixed + 1] = c.group
        end
    end

    local free = {}
    for id = maxNonStatic + 1, maxId do
        if not used[id] then free[#free + 1] = id end
    end
    if options.lowIds then
        for id = 1, maxNonStatic do
            if not used[id] then free[#free + 1] = id end
        end
    end
    local log = nil
    if free[1] and NS.Events.needsLog(parsed.entities, items) then log = table.remove(free, 1) end
    if #free == 0 and not real[1] then return nil, "no free object ids for the pool" end
    local plan = Pool.plan(colliders, free, radius, fixed)

    local out = { Format.NOTE }
    for _, item in ipairs(items) do
        if item.kind == "text" then
            out[#out + 1] = item.line
        else
            out[#out + 1] = item.header
            if item.real then out[#out + 1] = Builder.INDENT .. Format.REAL_MARKER end
            for _, line in ipairs(item.body) do out[#out + 1] = line end
        end
    end
    for _, p in ipairs(plan.objects) do
        out[#out + 1] = ""
        for _, line in ipairs(poolBlock(p.id, p.group)) do out[#out + 1] = line end
    end
    if log then
        out[#out + 1] = ""
        for _, line in ipairs(Builder.logBlock(log)) do out[#out + 1] = line end
    end
    out[#out + 1] = ""
    out[#out + 1] = Format.headerLine({ rule = rule, radius = radius })
    for _, line in ipairs(atmo) do
        out[#out + 1] = line == "" and "#@" or (Format.ATMO_PREFIX .. line)
    end

    return out, {
        kept = kept,
        pooled = #real,
        pool = #plan.objects + #real,
        freeIds = #free,
        collidable = #colliders,
        atmoObjects = colliderStats.total,
        skipped = colliderStats.skipped,
        groups = plan.groups,
        log = log,
    }
end

NS.Builder = Builder
return Builder
