-- The in-game part (docs/atmo-play-plan.md, part 2): each match_begin checks the loaded mod; a playable mod's atmo
-- is drawn and in fights its pools follow the players (replays replay the recorded moves). Relies on: /lm and
-- open_replay run match_begin with the world present; draw2d changes record under their step (enter_frame's a
-- step late); the game's io.open can't do "../" (files go through Files); a 5k atmo loads in ~0.3 s (only on change)

local NS = ATMOPLAY_LOADING

local Format = NS.Format
local Colliders = NS.Colliders
local Pool = NS.Pool
local Driver = NS.Driver
local Events = NS.Events
local Dynamics = NS.Dynamics
local Drawer = NS.Drawer
local Video = NS.Video

---@class AtmoPlayRuntime
local Runtime = {
    HOOKS = "atmoplay",
    MOD_FOLDER = "../data/mod/",
    ATMO_FOLDER = "../data/atmospheres/",
    CACHE_ATMO = "Atmo Play.atmo", -- the drawn part of the loaded playable mod's atmo
}

---@class AtmoPlayLoaded
---@field path string the mod file under data/mod
---@field name string
---@field file AtmoPlayModFile
---@field colliders AtmoPlayCollider[]
---@field stats table Colliders.build's
---@field pool AtmoPlayPoolState
---@field driver AtmoPlayDriver
---@field missing integer pool objects not in the world (the file changed since /lm)
---@field dynamics table? nil without props
---@field screens table[]? the atmo's video screens (Drawer.split's)
---@field video AtmoPlayVideoSet?
---@field events AtmoPlayEvents? the mod objects' events (events.lua); nil without any
---@field atmoEvents AtmoPlayEvents? the atmo statics' events (a logged set); nil without any

local state = {
    modName = nil, ---@type string? the mod gamerule last seen
    loaded = nil, ---@type AtmoPlayLoaded?
    drawnByUs = false, -- the cache atmo is loaded
    ourLoad = false, -- Atmospheres.LoadAtmo is Atmo Play's call right now
    playerAtmo = nil, ---@type string? the player's own atmo (what comes back)
    cacheBefore = nil, ---@type number? the player's replaycache while a mod with props has it off
    stale = false, -- a fight began under MGE: the loaded mod may not be the world's any more, idle till read again
}
Runtime.state = state

local function say(text)
    echo("^04[Atmo Play] ^07" .. text)
end
Runtime.say = say

---@param path string Files path ("../" = the Toribash folder)
---@return string[]?
local function readLines(path)
    local file = Files.Open(path, FILES_MODE_READONLY)
    if not file.data then return nil end
    local lines = file:readAll()
    file:close()
    return lines
end

---@return boolean
local function writeLines(path, lines)
    local file = Files.Open(path, FILES_MODE_WRITE)
    if not file.data then return false end
    file:writeLine(table.concat(lines, "\n"))
    file:close()
    return true
end

---------------------------------------------------------------------------------------------------- settings

-- atmoplay.cfg next to atmoplay.lua, "key value" lines: flight simple|shapes|full, ghosts on|off,
-- farprops move|pause, maxdraws N, shade on|off, video on|off, ui on|off (window open at start), uipos X Y,
-- replaycache N (the player's value while Atmo Play has it off: given back on the next start if the game closed
-- first)
Runtime.settings = { flight = Dynamics.DEFAULT_LEVEL, ghosts = true, pauseFar = false, maxDraws = 512, ui = true,
    video = true, shade = false,
    uiPos = nil, cacheBefore = nil }

---@return string data/script path
function Runtime.settingsPath()
    return tostring(NS.scriptPath or "atmoplay/"):gsub("atmoplay/$", "") .. "atmoplay.cfg"
end

---A two-word setting's reader (nil for other words) and writer
---@return fun(word: string): boolean? read
---@return fun(on: boolean): string write
local function switch(on, off)
    return function(word)
        if word == on then return true elseif word == off then return false end
        return nil
    end, function(value) return value and on or off end
end

-- atmoplay.cfg's one-value lines in file order: key, Runtime.settings field, read (nil: the line is ignored), write
local LINES = {}
local function settingLine(key, field, read, write)
    LINES[#LINES + 1] = { key = key, field = field, read = read, write = write }
end
settingLine("flight", "flight", Dynamics.level, tostring)
settingLine("ghosts", "ghosts", switch("on", "off"))
settingLine("farprops", "pauseFar", switch("pause", "move"))
settingLine("maxdraws", "maxDraws", function(word)
    local n = tonumber(word)
    return n and n >= 1 and math.floor(n) or nil
end, tostring)
settingLine("shade", "shade", switch("on", "off"))
settingLine("video", "video", switch("on", "off"))
settingLine("ui", "ui", switch("on", "off"))

function Runtime.loadSettings()
    for _, line in ipairs(readLines(Runtime.settingsPath()) or {}) do
        local key, value = tostring(line):match("^%s*(%S+)%s+(%S+)")
        for _, spec in ipairs(LINES) do
            if key == spec.key then
                local v = spec.read(value)
                if v ~= nil then Runtime.settings[spec.field] = v end
            end
        end
        if key == "uipos" then
            local x, y = tostring(line):match("^%s*%S+%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)")
            if x then Runtime.settings.uiPos = { tonumber(x), tonumber(y) } end
        end
        if key == "replaycache" and tonumber(value) then Runtime.settings.cacheBefore = tonumber(value) end
    end
end

function Runtime.saveSettings()
    local lines = {}
    for _, spec in ipairs(LINES) do lines[#lines + 1] = spec.key .. " " .. spec.write(Runtime.settings[spec.field]) end
    local pos = Runtime.settings.uiPos
    if pos then lines[#lines + 1] = string.format("uipos %d %d", pos[1], pos[2]) end
    if Runtime.settings.cacheBefore then lines[#lines + 1] = "replaycache " .. Runtime.settings.cacheBefore end
    if not writeLines(Runtime.settingsPath(), lines) then
        say("couldn't save the settings to " .. Runtime.settingsPath())
    end
end

---@return string?
local function resolveModPath(name) return Format.resolveModPath(name, Runtime.MOD_FOLDER) end

---------------------------------------------------------------------------------------------------- atmo

---Stops a loaded mod's video (its sound too) and forgets it
---@param loaded AtmoPlayLoaded?
local function closeVideo(loaded)
    if not (loaded and loaded.video) then return end
    pcall(loaded.video.close, loaded.video)
    loaded.video = nil
end

local function manager()
    local m = rawget(_G, "Atmospheres")
    if type(m) == "table" and type(m.LoadAtmo) == "function" then return m end
    return nil
end

---Loads an atmo through the game's manager as Atmo Play (not remembered as the player's); nil unloads
local function loadAtmo(name)
    local m = manager()
    if not m then return false end
    state.ourLoad = true
    local ok, err
    if name then ok, err = pcall(m.LoadAtmo, name) else ok, err = pcall(m.Unload) end
    state.ourLoad = false
    if not ok then say("couldn't load the atmo " .. tostring(name) .. ": " .. tostring(err)) end
    return ok
end

---Remembers the atmos others load (what comes back when a normal mod loads). The originals are kept in globals so a
---restart doesn't wrap the wrapper
local function wrapAtmoLoading()
    local m = manager()
    if not m then return end
    ATMOPLAY_LOADATMO = ATMOPLAY_LOADATMO or m.LoadAtmo
    local original = ATMOPLAY_LOADATMO
    ---Another atmo replaced ours: our own drawing stops with it, the screens and their video (and its sound) too
    local function replaced()
        state.drawnByUs, state.drawer, state.occluders = false, nil, nil
        Drawer.release()
        local loaded = state.loaded
        if loaded then
            closeVideo(loaded)
            loaded.screens = nil
        end
    end
    m.LoadAtmo = function(filename, ...)
        if not state.ourLoad then
            state.playerAtmo = filename
            replaced()
        end
        return original(filename, ...)
    end
    ATMOPLAY_UNLOAD = ATMOPLAY_UNLOAD or m.Unload
    local originalUnload = ATMOPLAY_UNLOAD
    if originalUnload then
        m.Unload = function(...)
            if not state.ourLoad then replaced() end
            return originalUnload(...)
        end
    end
end

local function unwrapAtmoLoading()
    local m = manager()
    if m and ATMOPLAY_LOADATMO then m.LoadAtmo = ATMOPLAY_LOADATMO end
    if m and ATMOPLAY_UNLOAD then m.Unload = ATMOPLAY_UNLOAD end
    ATMOPLAY_LOADATMO, ATMOPLAY_UNLOAD = nil, nil
end

---The player's default atmo: atmo.cfg's first line
---@return string?
local function defaultAtmo()
    local lines = readLines(Runtime.ATMO_FOLDER .. "atmo.cfg")
    local name = lines and lines[1]
    if name and name ~= "" then return name end
    return nil
end

local function restorePlayerAtmo()
    if not state.drawnByUs then return end
    state.drawnByUs = false
    local name = state.playerAtmo
    if name and name:lower() ~= "default.atmo" then loadAtmo(name) else loadAtmo(nil) end
end

local function resetPool()
    if state.loaded and state.loaded.driver then Driver.reset(state.loaded.driver) end
end

---------------------------------------------------------------------------------------------------- mods

---Draws a mod's atmo: Atmo Play draws the plain shapes (state.drawer: the nearest on screen), the game's atmo
---manager the rest (the cache atmo: models, animated shapes, the header)
---@param atmo string[]|AtmoPlayParsedAtmo
---@param dynamics table? the props
---@param own AtmoPlayOwnObject[]? the mod's objects: the game draws them, the atmo gets the Max draws they leave
---@param statics AtmoPlayEvents? atmo statics' events: drawn where their state says
---@return boolean drawn
---@return table[]? screens
local function drawModAtmo(atmo, dynamics, own, statics)
    state.drawer, state.occluders = nil, nil
    if not manager() then
        say("the game's atmosphere manager isn't loaded, the atmo isn't drawn")
        return false
    end
    local movers = dynamics and dynamics.byIndex
    if statics then
        movers = {}
        for index, prop in pairs(dynamics and dynamics.byIndex or {}) do movers[index] = prop end
        for _, object in ipairs(statics.objects) do movers[object.index] = object.state end
    end
    -- shapes outside the graphics level are dropped now, as the game does when it loads an atmo (a settings change:
    -- the next fight's start reloads, onMatchBegin)
    state.level = Drawer.graphicsLevel()
    local split = Drawer.split(atmo, movers, state.level)
    if not writeLines(Runtime.ATMO_FOLDER .. Runtime.CACHE_ATMO, split.gameLines) then
        say("couldn't write data/atmospheres/" .. Runtime.CACHE_ATMO .. ", the atmo isn't drawn")
        return false
    end
    local drawn = loadAtmo(Runtime.CACHE_ATMO)
    state.drawnByUs = drawn
    if not drawn then return false end -- the plain shapes alone would mix with the player's atmo
    state.drawer = Drawer.new(split, movers)
    state.drawer.left = split.game
    state.drawer.gameObjects = Drawer.gameObjects(own)
    if split.screens[1] then state.occluders = Video.occludersOf(split.items, dynamics and dynamics.byIndex) end
    return drawn, split.screens
end

---The players of the screens' videos the map maker turned on, playing from the start (loop and sound are theirs
---too); nil without such screens or while the player has videos off
---@param screens table[]?
---@param mods table<string, string|table>? the mod's videos (Video.new)
---@return AtmoPlayVideoSet?
local function openVideo(screens, mods)
    if not (screens and screens[1]) or not Runtime.settings.video then return nil end
    if not Video.canShow() then -- 5.76: black screens, no sound
        if not state.videoNoteSaid then
            state.videoNoteSaid = true
            say("this Toribash version can't show the mod's videos (5.78 can)")
        end
        return nil
    end
    local set, errors = Video.newSet(screens, mods)
    for _, err in ipairs(errors) do say(err) end
    if set then
        set:play()
        Runtime.musicHint()
    end
    return set
end

---The lines Files:readAll gives for a text: CRs dropped, split at LF, the last empty line dropped
---@param raw string
---@return string[]
local function splitLines(raw)
    local lines = {}
    for ln in raw:gsub("\r", ""):gmatch("[^\n]*\n?") do lines[#lines + 1] = (ln:gsub("\n$", "")) end
    if lines[#lines] == "" then lines[#lines] = nil end
    return lines
end

---The atmo statics with events (a logged set: replays run it again from its fire log), their colliders marked
---`moves` (flights don't hit them: a replay's props couldn't know where they were); nil without any
---@param atmo AtmoPlayParsedAtmo
---@param file AtmoPlayModFile
---@param colliders AtmoPlayCollider[]?
---@return AtmoPlayEvents?
local function staticEvents(atmo, file, colliders)
    local objects = Events.atmoStatics(atmo.entities)
    if not objects[1] then return nil end
    local log = file.log and file.log - 1
    if log and get_obj_pos(log) == nil then log = nil end -- the file changed since /lm: replays keep file places
    local set = Events.new(objects, { logged = true, log = log, rate = file.header.eventrate })
    if not set then return nil end
    local byIndex = {}
    for _, c in ipairs(colliders or {}) do byIndex[c.index] = c end
    for _, object in ipairs(objects) do
        local c = byIndex[object.index]
        if c then c.moves, object.collider = true, c end
    end
    return set
end

---An atmo static's events moved it: its collider (re-filed in the pool, whose objects on it are placed again) and
---its drawn shape follow
---@param pool AtmoPlayPoolState?
---@param object AtmoPlayEventObject
local function moveStatic(pool, object)
    if object.collider then Pool.moveTo(pool, object.collider, object.state) end
    if state.drawer then Drawer.changed(state.drawer, object.state) end
end

---Reads a playable mod and draws its atmo; nil when it isn't playable
---@param path string under data/mod
---@param raw string? its text when already read (a 5k atmo's mod: ~6 MB, read once), the video block taken out
---@param videos table<string, string|table>? the mod's videos by name (Video.new)
---@return AtmoPlayLoaded?
local function loadPlayable(path, raw, videos)
    local lines = raw and splitLines(raw) or readLines(Runtime.MOD_FOLDER .. path)
    if not lines then return nil end
    local file = Format.read(lines)
    if not file.header then return nil end
    local name = path:match("([^/]+)%.tbm$") or path
    if Runtime.mgeRunning() then return nil end -- MGE plays it itself (two drivers would move the same objects)
    -- the mod's objects changed when something happens (props' events join below, once the props are read)
    local eventObjects = Events.objects(file)
    local events = Events.new(eventObjects, { rate = file.header.eventrate })
    local atmo = Colliders.parse(file.atmo) -- once: the colliders and the drawer read the same entities
    if Format.isDrawOnly(file.header) then
        local statics = staticEvents(atmo, file, nil)
        if statics then statics.onMove = function(object) moveStatic(nil, object) end end
        local drawn, screens = drawModAtmo(atmo, nil, file.own, statics)
        return { path = path, name = name, file = file, drawn = drawn, drawOnly = true, screens = screens,
            video = openVideo(screens, videos), videos = videos, events = events, atmoEvents = statics }
    end
    -- pool objects the world lacks (the file changed since /lm) are left out
    local missing = 0
    local function present(list)
        local out = {}
        for _, object in ipairs(list) do
            if get_obj_pos(object.id - 1) == nil then missing = missing + 1 else out[#out + 1] = object end
        end
        return out
    end
    local poolObjects, dynamicObjects, realObjects = present(file.pool), present(file.dynamic), present(file.real)
    local colliders, stats, props = Colliders.build(atmo)
    local statics = staticEvents(atmo, file, colliders)
    if realObjects[1] then
        -- the pooled objects' copies, after the atmo's entities: drawn and solid in their place
        local copies = Format.copyEntities(realObjects)
        local solid = Colliders.build({ entities = copies }, { solid = true, firstIndex = #atmo.entities + 1 })
        for _, c in ipairs(solid) do colliders[#colliders + 1] = c end
        local entities = {}
        for i, e in ipairs(atmo.entities) do entities[i] = e end
        for _, e in ipairs(copies) do entities[#entities + 1] = e end
        atmo = { entities = entities, header = atmo.header }
        for _, obj in ipairs(realObjects) do poolObjects[#poolObjects + 1] = obj end
    end
    local pool, err = Pool.new(poolObjects, colliders, file.header)
    if not pool then
        say(name .. ": " .. tostring(err))
        return nil
    end
    if statics then statics.onMove = function(object) moveStatic(pool, object) end end
    local driver = Driver.new(pool)
    driver.real = Driver.realSet(realObjects)
    local skip = {} -- the static pool keeps a floor under the mod's own dynamic objects too
    for _, object in ipairs(file.dynamic) do skip[object.id] = true end
    driver.follow = Driver.dynamicIds(skip)
    local dynamics
    if #props > 0 then
        local still = {} -- what drawn flights hit: not the statics events move
        for _, c in ipairs(colliders) do
            if not c.moves then still[#still + 1] = c end
        end
        dynamics = Dynamics.new(dynamicObjects, props, { dradius = file.header.dradius, follow = driver.follow,
            statics = still, level = Runtime.settings.flight, pauseFar = Runtime.settings.pauseFar })
        driver.moreCenters = function() return Dynamics.centers(dynamics) end
        driver.centersAt = function(frame) return Dynamics.playerCentersAt(dynamics, frame) end
    end
    if dynamics then -- props that shoot: their kind flies out of a gun (Dynamics.shoot)
        local atmoObjects = Events.atmoObjects(dynamics.props) -- its own copies: they carry the state
        if atmoObjects[1] then
            for _, object in ipairs(atmoObjects) do eventObjects[#eventObjects + 1] = object end
            events = Events.new(eventObjects, { rate = file.header.eventrate })
            if events then
                events.shootProp = function(prop, pos, rot, vel, frame)
                    return Dynamics.shoot(dynamics, prop, pos, rot, vel, frame)
                end
            end
        end
    end
    local drawn, screens = drawModAtmo(atmo, dynamics, file.own, statics)
    if missing > 0 then
        say(missing .. " pool objects missing: load the mod again (/lm)")
    end
    return { path = path, name = name, file = file, colliders = colliders, stats = stats, pool = pool,
        driver = driver, missing = missing, drawn = drawn, dynamics = dynamics, screens = screens,
        video = openVideo(screens, videos), videos = videos, events = events, atmoEvents = statics }
end

---Cached replays misplace teleported dynamic objects: a mod with props has the replay cache off while it's loaded
local function replayCacheOff()
    if not Dynamics.CACHE_OFF then return end
    local ok, value = pcall(get_option, "replaycache")
    if not ok or tonumber(value) == 0 then return end
    state.cacheBefore = tonumber(value)
    set_option("replaycache", 0)
    Runtime.settings.cacheBefore = state.cacheBefore -- kept in atmoplay.cfg till given back
    Runtime.saveSettings()
end

---Gives the player's replaycache back, unless they changed it meanwhile (not 0 any more)
---@param before number?
local function giveCacheBack(before)
    if before == nil then return end
    local ok, value = pcall(get_option, "replaycache")
    if ok and tonumber(value) == 0 then pcall(set_option, "replaycache", before) end
end

local function restoreReplayCache()
    if state.cacheBefore == nil then return end
    giveCacheBack(state.cacheBefore)
    state.cacheBefore = nil
    Runtime.settings.cacheBefore = nil
    Runtime.saveSettings()
end

---@param switching boolean? another mod loads next: the player's atmo and replay cache wait (switchMod gives them
---back if it doesn't take their place)
local function leavePlayable(switching)
    closeVideo(state.loaded)
    state.loaded, state.drawer, state.occluders = nil, nil, nil
    Drawer.release()
    Dynamics.release()
    if switching then return end
    restoreReplayCache()
    restorePlayerAtmo()
end

---A mod to load: its text without video blocks, its videos left in the file
---@class AtmoPlayRead
---@field path string? under data/mod
---@field raw string? the whole text (a mod without video: compared with the last, interned so cheap)
---@field rest string?
---@field videos table<string, table>? by name (Video.new)
---@field signature table? a video mod's: compared instead of reading it whole again

-- A mod with a video isn't read whole (hundreds of MB): its size, everything outside the blocks and each block's
-- header line
local function signatureOf(read, size, videos, file)
    local parts = {}
    for _, gap in ipairs(Format.videoGaps(size, videos)) do parts[#parts + 1] = { gap.from, read(gap.from, gap.length) } end
    local gaps = #parts -- the text outside the blocks: parts 1..gaps
    for _, video in ipairs(videos) do parts[#parts + 1] = { video.from, read(video.from, #video.header) } end
    return { path = file, size = size, parts = parts, gaps = gaps }
end

local function unchanged(signature)
    local read, size = Format.fileReader(signature.path)
    if not read or size ~= signature.size then return false end
    for _, part in ipairs(signature.parts) do
        if read(part[1], #part[2]) ~= part[2] then return false end
    end
    return true
end

---@return AtmoPlayRead
local function readMod(name)
    local path = resolveModPath(name)
    if not path then return {} end
    local file = "data/mod/" .. path
    local read, size = Format.fileReader(file)
    local whole = nil
    if not read then -- no byte access: through Files, all of it
        local handle = Files.Open(Runtime.MOD_FOLDER .. path, FILES_MODE_READONLY)
        if not handle.data then return { path = path } end
        whole = handle:readAll(true)
        handle:close()
        read, size = Format.reader(whole)
    end
    return Format.batch(read, function()
        local videos = Format.scanVideos(read, size)
        if not videos[1] then
            local raw = whole or read(1, size)
            return { path = path, raw = raw, rest = raw }
        end
        local mods = {}
        for _, video in ipairs(videos) do
            if video.name and video.index then mods[video.name] = { read = read, index = video.index } end
        end
        if whole then return { path = path, raw = whole, rest = Format.withoutVideos(read, size, videos), videos = mods } end
        -- the signature reads the text outside the blocks anyway: the rest is made from it
        local signature = signatureOf(read, size, videos, file)
        local rest = {}
        for i = 1, signature.gaps do rest[i] = signature.parts[i][2] end
        return { path = path, rest = table.concat(rest), videos = mods, signature = signature }
    end)
end

---Leaves the old playable mod, reads the new one
---@param name string
---@param mod AtmoPlayRead? readMod's, if already read
local function switchMod(name, mod)
    state.modName = name
    state.stale = false
    mod = mod or readMod(name)
    state.modRaw, state.signature = mod.raw, mod.signature
    state.drawError, state.ghostError = nil, nil -- each mod reports its own once
    -- playable to playable: the next atmo loads over ours, the player's isn't loaded in between
    local wasDrawn, hadCacheOff = false, false
    if state.loaded then
        wasDrawn, hadCacheOff = state.drawnByUs, state.cacheBefore ~= nil
        leavePlayable(true)
        state.drawnByUs = false -- set again if the next one draws (ours stays loaded till then)
    end
    local path = mod.path or resolveModPath(name)
    if path then state.loaded = loadPlayable(path, mod.rest, mod.videos) end
    if wasDrawn and not state.drawnByUs then -- ours is still loaded: the player's back
        state.drawnByUs = true
        restorePlayerAtmo()
    end
    if NS.UI and NS.UI.shown and NS.UI.shown() then NS.UI.refresh() end
    if state.loaded and state.loaded.dynamics and #state.loaded.dynamics.entries > 0 then
        replayCacheOff() -- off already: kept as it is
    elseif hadCacheOff then
        restoreReplayCache()
    end
end

---------------------------------------------------------------------------------------------------- hooks

---MGE plays playable mods itself while it's open: Atmo Play moves nothing then
---@return boolean
function Runtime.mgeRunning()
    local mge = rawget(_G, "MGE")
    return type(mge) == "table" and mge.running == true
end

---The loaded mod moves and draws: not while MGE runs, nor after it until the next match_begin reads the mod
local function playing()
    return not state.stale and not Runtime.mgeRunning()
end

---Runs a dynamics.lua call; an error stops the props, not the static pool
local function runDynamics(fn, ws)
    local loaded = state.loaded
    if not (loaded and loaded.dynamics) then return end
    local ok, err = pcall(fn, loaded.dynamics, ws)
    if not ok then
        say("props stopped: " .. tostring(err))
        loaded.driver.moreCenters, loaded.driver.centersAt = nil, nil
        loaded.dynamics = nil
    end
end

---Runs an events.lua call on the mod objects' set and the atmo statics' (logged); an error stops that set, not the
---rest
---@param only string? "events" or "atmoEvents": that set alone
local function runEvents(fn, ws, only)
    local loaded = state.loaded
    if not loaded then return end
    for _, key in ipairs({ "events", "atmoEvents" }) do
        if loaded[key] and (not only or only == key) then
            local ok, err = pcall(fn, loaded[key], ws)
            if not ok then
                say("this mod's events stopped working")
                print("[Atmo Play] events: " .. tostring(err)) -- the details off the chat
                loaded[key] = nil
            end
        end
    end
end

local function onMatchBegin()
    if Runtime.mgeRunning() then
        state.modName = nil -- read again once MGE closes
        state.stale = true -- MGE may switch or change the mod: its pool ids may be another mod's
        return
    end
    local name = get_game_rules().mod
    local level = Drawer.graphicsLevel() -- changed since the load: shapes of another level
    if not (name == state.modName and level == state.level and state.signature and unchanged(state.signature)) then
        local mod = readMod(name)
        if name ~= state.modName or level ~= state.level or mod.signature or mod.raw ~= state.modRaw then
            state.level = level
            switchMod(name, mod)
        end
    end
    if state.loaded then
        local ws = get_world_state()
        runEvents(Events.matchBegin, ws) -- frame 0 layouts first
        runDynamics(Dynamics.matchBegin, ws) -- props first: the static pool covers the carried ones
        runEvents(Events.afterProps, ws, "events") -- frame 0's atmo shots, now the props started
        local driver = state.loaded.driver
        if driver then
            Driver.matchBegin(driver, ws)
            if driver.real then Driver.setRealHidden(driver.real, true) end
        end
        if ws.replay_mode > 0 and state.loaded.dynamics and get_replay_cache and (get_replay_cache() or 0) > 0 then
            say("replay opened cached: props may be off, open it again")
        end
    end
end

local function drawProps(ws) runDynamics(Dynamics.draw, ws) end

---Replays: the atmo statics' events follow the replay's frame (their fire log), then the props
local function watchReplay(ws)
    if ws.replay_mode <= 0 then return end
    runEvents(Events.watch, ws, "atmoEvents")
    if state.loaded and state.loaded.dynamics then drawProps(ws) end
end

---pre_draw: replays are watched here (before draw3d draws the props; in draw2d a swap showed one frame late). The
---mod's pooled objects are hidden again after a replay showed them
local function onPreDraw()
    local driver = state.loaded and state.loaded.driver
    if driver and driver.real and playing() then Driver.keepReal(driver.real, true) end
    if state.loaded and (state.loaded.dynamics or state.loaded.atmoEvents) and playing() then
        watchReplay(get_world_state())
    end
end

---enter_frame, every physics frame drawn or not: replays watched here too (every take and release at its own frame),
---and far props' samples in fights and replays alike
local function onEnterFrame()
    if state.loaded and (state.loaded.dynamics or state.loaded.atmoEvents) and playing() then
        local ws = get_world_state()
        watchReplay(ws)
        local dynamics = state.loaded and state.loaded.dynamics
        if dynamics and dynamics.pauseFar then runDynamics(Dynamics.sample, ws) end
    end
end

---draw2d, between physics steps: fights move the pools here
local function onDraw2d()
    local loaded = state.loaded
    if loaded and (loaded.driver or loaded.dynamics or loaded.events or loaded.atmoEvents) and playing() then
        local ws = get_world_state()
        runEvents(Events.draw, ws) -- before the pools: they follow moved objects
        drawProps(ws)
        if state.loaded.driver then Driver.draw(state.loaded.driver, ws) end
    end
end

local seenView = nil -- this frame's, for seenNow

local function seenNow(screen) return Video.isSeen(screen, seenView, state.occluders) end

---@return boolean ended
local function playVideo(video, screens, isSeen)
    local ended = video:update(screens, isSeen)
    video:draw(screens)
    return ended
end

---draw3d: screens, our own atmo, then the props' ghosts. See-through shapes write depth, so anything drawn
---after one is hidden behind it: opaque screens go first, ghosts after their props
local function onDraw3d()
    -- MGE plays its own preview: ours stops (its sound too); the next fight after MGE reads the mod, ours starts again
    if not playing() then closeVideo(state.loaded) end
    local needsView = state.drawer or (state.loaded and (state.loaded.dynamics or state.loaded.video))
    local view = needsView and Drawer.measureView() or nil
    local loaded = state.loaded
    if loaded and loaded.screens and loaded.screens[1] and not loaded.video and playing() then
        Video.drawScreens(nil, loaded.screens) -- videos off: black screens
    end
    if loaded and loaded.video and playing() then
        local video = loaded.video
        seenView = view
        local ok, ended = pcall(playVideo, video, loaded.screens, view and seenNow or nil)
        if not ok then
            say("video stopped: " .. tostring(ended))
            closeVideo(loaded)
        end
        if (not ok or ended) and NS.UI and NS.UI.shown and NS.UI.shown() then NS.UI.refresh() end
    end
    local drawer = state.drawer
    if drawer and playing() then
        local ok, err = pcall(Drawer.draw, drawer, view, Runtime.settings.maxDraws,
            Runtime.settings.shade and Drawer.SHADE_STRENGTH or 0)
        if not ok and not state.drawError then -- once a mod; it tries again every frame
            state.drawError = true
            say("drawing failed: " .. tostring(err))
        end
    end
    if loaded and loaded.dynamics and Runtime.settings.ghosts and playing() then
        local onScreen = view and function(x, y, z, r) return Drawer.onScreen(view, x, y, z, r) end or nil
        local ok, err = pcall(Dynamics.drawGhosts, loaded.dynamics, get_world_state(), onScreen)
        if not ok and not state.ghostError then
            state.ghostError = true
            say("prop ghosts failed: " .. tostring(err))
        end
    end
end

-- a graphics reload (changing graphics settings) gives the loaded texture ids to other textures
local function onResolutionChanged()
    local video = state.loaded and state.loaded.video
    if video then pcall(video.reloadTextures, video) end
end

local function onLeaveGame() resetPool() end

---The game hooks Atmo Play runs, by event: Runtime.start adds them (the dev tools, debuglog.lua, wrap some and add
---their own first)
Runtime.hooks = { match_begin = onMatchBegin, pre_draw = onPreDraw, enter_frame = onEnterFrame, draw2d = onDraw2d,
    draw3d = onDraw3d, leave_game = onLeaveGame, resolution_changed = onResolutionChanged }

---------------------------------------------------------------------------------------------------- the player's settings
-- Set from the window (ui.lua), silently, and kept in atmoplay.cfg

---Sets an on / off setting and saves
---@return boolean on
local function setSwitch(field, on)
    Runtime.settings[field] = on and true or false
    Runtime.saveSettings()
    return Runtime.settings[field]
end

---Detail; a running mod takes it from its next fight
function Runtime.setFlight(level)
    level = Dynamics.level(level)
    Runtime.settings.flight = level
    Runtime.saveSettings()
    local loaded = state.loaded
    if loaded and loaded.dynamics then Dynamics.setLevel(loaded.dynamics, level) end
end

---Says how to hear a video when the game's music is muted
function Runtime.musicHint()
    if not get_option then return end
    local got, volume = pcall(get_option, "musicvolume")
    if got and tonumber(volume) == 0 then say("music volume is 0: /music volume 64 for the video's sound") end
end

---Videos on or off (the player's): off stops them and loads nothing, on starts them from the beginning
function Runtime.setVideo(on)
    setSwitch("video", on)
    local loaded = state.loaded
    if not loaded then return end
    closeVideo(loaded)
    if on then loaded.video = openVideo(loaded.screens, loaded.videos) end
end

---Ghosts; off frees the predictions at once
function Runtime.setGhosts(on)
    setSwitch("ghosts", on)
    local loaded = state.loaded
    if not on and loaded and loaded.dynamics then Dynamics.dropPrediction(loaded.dynamics) end
end

---At most this many atmo shapes drawn a frame, the nearest; from the next frame
function Runtime.setMaxDraws(n)
    Runtime.settings.maxDraws = math.max(1, math.floor(tonumber(n) or 512))
    Runtime.saveSettings()
end

---Shade: the atmo fading slightly with distance, on or off
function Runtime.setShade(on) setSwitch("shade", on) end

---Distant (far props) pause; a running mod takes it from its next fight
function Runtime.setFarProps(on)
    local pause = setSwitch("pauseFar", on)
    local loaded = state.loaded
    if loaded and loaded.dynamics then Dynamics.setPauseFar(loaded.dynamics, pause) end
end

---The window open, or hidden behind its launcher
function Runtime.setWindow(open)
    setSwitch("ui", open)
    if NS.UI then
        if open then NS.UI.show() else NS.UI.hide() end
    end
end

function Runtime.setWindowPos(x, y)
    Runtime.settings.uiPos = { math.floor(x + 0.5), math.floor(y + 0.5) }
    Runtime.saveSettings()
end

---Stops Atmo Play: the player's own atmo back
function Runtime.stop()
    if ATMOPLAY and ATMOPLAY.quit then ATMOPLAY.quit() end
end

---The dev tools' /atmoplay reload (debuglog.lua): the mod read again
function Runtime.reload()
    switchMod(get_game_rules().mod)
    resetPool()
end

---------------------------------------------------------------------------------------------------- start / quit

---The player's atmo (handed on by a restart: one picked this session isn't in atmo.cfg)
---@return string?
function Runtime.playerAtmo()
    return state.playerAtmo
end

---@param playerAtmo string? a restart's
function Runtime.start(playerAtmo)
    remove_hooks(Runtime.HOOKS)
    Runtime.loadSettings()
    if Runtime.settings.cacheBefore and state.cacheBefore == nil then -- the game closed while it was off
        giveCacheBack(Runtime.settings.cacheBefore)
        Runtime.settings.cacheBefore = nil
        Runtime.saveSettings()
    end
    state.playerAtmo = playerAtmo or defaultAtmo()
    wrapAtmoLoading()

    for event, fn in pairs(Runtime.hooks) do add_hook(event, Runtime.HOOKS, fn) end

    switchMod(get_game_rules().mod)
    if NS.UI then
        if Runtime.settings.ui then NS.UI.show() else NS.UI.hide() end
    end
end

function Runtime.quit()
    remove_hooks(Runtime.HOOKS)
    if state.loaded then
        leavePlayable() -- pool objects stay until the next /lm; the atmo goes back
    end
    unwrapAtmoLoading()
    if NS.UI then NS.UI.close() end
end

NS.Runtime = Runtime
return Runtime
