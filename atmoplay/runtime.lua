local NS = ATMOPLAY_LOADING

local Format = NS.Format
local Colliders = NS.Colliders
local Pool = NS.Pool
local Driver = NS.Driver
local Dynamics = NS.Dynamics
local Drawer = NS.Drawer
local Video = NS.Video

local Runtime = {
    HOOKS = "atmoplay",
    MOD_FOLDER = "../data/mod/",
    ATMO_FOLDER = "../data/atmospheres/",
    CACHE_ATMO = "Atmo Play.atmo",
}

local state = {
    modName = nil,
    loaded = nil,
    drawnByUs = false,
    ourLoad = false,
    playerAtmo = nil,
    cacheBefore = nil,
    stale = false,
}
Runtime.state = state

Runtime.measure = nil

local function say(text)
    echo("^04[Atmo Play] ^07" .. text)
end
Runtime.say = say

local function readLines(path)
    local file = Files.Open(path, FILES_MODE_READONLY)
    if not file.data then return nil end
    local lines = file:readAll()
    file:close()
    return lines
end

local function writeLines(path, lines)
    local file = Files.Open(path, FILES_MODE_WRITE)
    if not file.data then return false end
    file:writeLine(table.concat(lines, "\n"))
    file:close()
    return true
end

Runtime.settings = { flight = Dynamics.DEFAULT_LEVEL, ghosts = true, pauseFar = false, maxDraws = 512, ui = true,
    video = true, shade = false,
    uiPos = nil, cacheBefore = nil }

function Runtime.settingsPath()
    return tostring(NS.scriptPath or "atmoplay/"):gsub("atmoplay/$", "") .. "atmoplay.cfg"
end

function Runtime.loadSettings()
    for _, line in ipairs(readLines(Runtime.settingsPath()) or {}) do
        local key, value = tostring(line):match("^%s*(%S+)%s+(%S+)")
        if key == "flight" then Runtime.settings.flight = Dynamics.level(value) end
        if key == "ghosts" and (value == "on" or value == "off") then Runtime.settings.ghosts = value == "on" end
        if key == "ui" and (value == "on" or value == "off") then Runtime.settings.ui = value == "on" end
        if key == "video" and (value == "on" or value == "off") then Runtime.settings.video = value == "on" end
        if key == "shade" and (value == "on" or value == "off") then Runtime.settings.shade = value == "on" end
        if key == "maxdraws" and tonumber(value) and tonumber(value) >= 1 then
            Runtime.settings.maxDraws = math.floor(tonumber(value))
        end
        if key == "farprops" and (value == "move" or value == "pause") then
            Runtime.settings.pauseFar = value == "pause"
        end
        if key == "uipos" then
            local x, y = tostring(line):match("^%s*%S+%s+(%-?[%d%.]+)%s+(%-?[%d%.]+)")
            if x then Runtime.settings.uiPos = { tonumber(x), tonumber(y) } end
        end
        if key == "replaycache" and tonumber(value) then Runtime.settings.cacheBefore = tonumber(value) end
    end
end

function Runtime.saveSettings()
    local lines = { "flight " .. Runtime.settings.flight,
        "ghosts " .. (Runtime.settings.ghosts and "on" or "off"),
        "farprops " .. (Runtime.settings.pauseFar and "pause" or "move"),
        "maxdraws " .. Runtime.settings.maxDraws, "shade " .. (Runtime.settings.shade and "on" or "off"),
        "video " .. (Runtime.settings.video and "on" or "off"),
        "ui " .. (Runtime.settings.ui and "on" or "off") }
    local pos = Runtime.settings.uiPos
    if pos then lines[#lines + 1] = string.format("uipos %d %d", pos[1], pos[2]) end
    if Runtime.settings.cacheBefore then lines[#lines + 1] = "replaycache " .. Runtime.settings.cacheBefore end
    if not writeLines(Runtime.settingsPath(), lines) then
        say("couldn't save the settings to " .. Runtime.settingsPath())
    end
end

local function resolveModPath(name)
    name = tostring(name or "")
    if not name:match("%.tbm$") then return nil end
    if Files.Exists(Runtime.MOD_FOLDER .. name) then return name end
    local found = find_mod and find_mod(name)
    if type(found) == "string" and found ~= "" then return found end
    return nil
end

local function manager()
    local m = rawget(_G, "Atmospheres")
    if type(m) == "table" and type(m.LoadAtmo) == "function" then return m end
    return nil
end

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

local function wrapAtmoLoading()
    local m = manager()
    if not m then return end
    ATMOPLAY_LOADATMO = ATMOPLAY_LOADATMO or m.LoadAtmo
    local original = ATMOPLAY_LOADATMO
    local function replaced()
        state.drawnByUs, state.drawer, state.occluders = false, nil, nil
        Drawer.release()
        local loaded = state.loaded
        if loaded then
            if loaded.video then pcall(loaded.video.close, loaded.video) end
            loaded.video, loaded.screens = nil, nil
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

local function debugCall(name, ...)
    local log = NS.DebugLog
    if log then log[name](...) end
end

local function drawModAtmo(atmoLines, dynamics, own)
    state.drawer, state.occluders = nil, nil
    if not manager() then
        say("the game's atmosphere manager isn't loaded, the atmo isn't drawn")
        return false
    end
    state.level = Drawer.graphicsLevel()
    local split = Drawer.split(atmoLines, dynamics and dynamics.byIndex, state.level)
    if not writeLines(Runtime.ATMO_FOLDER .. Runtime.CACHE_ATMO, split.gameLines) then
        say("couldn't write data/atmospheres/" .. Runtime.CACHE_ATMO .. ", the atmo isn't drawn")
        return false
    end
    local drawn = loadAtmo(Runtime.CACHE_ATMO)
    state.drawnByUs = drawn
    if not drawn then return false end
    state.drawer = Drawer.new(split, dynamics and dynamics.byIndex)
    state.drawer.left = split.game
    state.drawer.gameObjects = Drawer.gameObjects(own)
    if split.screens[1] then state.occluders = Video.occludersOf(split.items, dynamics and dynamics.byIndex) end
    return drawn, split.screens
end

local function openVideo(screens, mods)
    if not (screens and screens[1]) or not Runtime.settings.video then return nil end
    if not Video.canShow() then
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

local function splitLines(raw)
    local lines = {}
    for ln in raw:gsub("\r", ""):gmatch("[^\n]*\n?") do lines[#lines + 1] = (ln:gsub("\n$", "")) end
    if lines[#lines] == "" then lines[#lines] = nil end
    return lines
end

local function loadPlayable(path, raw, videos)
    local lines = raw and splitLines(raw) or readLines(Runtime.MOD_FOLDER .. path)
    if not lines then return nil end
    local file = Format.read(lines)
    if not file.header then return nil end
    local name = path:match("([^/]+)%.tbm$") or path
    if Runtime.mgeRunning() then return nil end
    if Format.isDrawOnly(file.header) then
        local drawn, screens = drawModAtmo(file.atmo, nil, file.own)
        return { path = path, name = name, file = file, drawn = drawn, drawOnly = true, screens = screens,
            video = openVideo(screens, videos), videos = videos }
    end
    local missing = 0
    local function present(list)
        local out = {}
        for _, object in ipairs(list) do
            if get_obj_pos(object.id - 1) == nil then missing = missing + 1 else out[#out + 1] = object end
        end
        return out
    end
    local poolObjects, dynamicObjects = present(file.pool), present(file.dynamic)
    local colliders, stats, props = Colliders.build(file.atmo)
    local pool, err = Pool.new(poolObjects, colliders, file.header)
    if not pool then
        say(name .. ": " .. tostring(err))
        return nil
    end
    local driver = Driver.new(pool)
    driver.onDrive = NS.DebugLog and NS.DebugLog.onDrive
    local skip = {}
    for _, object in ipairs(file.dynamic) do skip[object.id] = true end
    driver.follow = Driver.dynamicIds(skip)
    local dynamics
    if #props > 0 then
        dynamics = Dynamics.new(dynamicObjects, props, { dradius = file.header.dradius, follow = driver.follow,
            statics = colliders, level = Runtime.settings.flight, pauseFar = Runtime.settings.pauseFar })
        driver.moreCenters = function() return Dynamics.centers(dynamics) end
        driver.centersAt = function(frame) return Dynamics.playerCentersAt(dynamics, frame) end
    end
    local drawn, screens = drawModAtmo(file.atmo, dynamics, file.own)
    if missing > 0 then
        say(missing .. " pool objects missing: load the mod again (/lm)")
    end
    return { path = path, name = name, file = file, colliders = colliders, stats = stats, pool = pool,
        driver = driver, missing = missing, drawn = drawn, dynamics = dynamics, screens = screens,
        video = openVideo(screens, videos), videos = videos }
end

local function replayCacheOff()
    if not Dynamics.CACHE_OFF then return end
    local ok, value = pcall(get_option, "replaycache")
    if not ok or tonumber(value) == 0 then return end
    state.cacheBefore = tonumber(value)
    set_option("replaycache", 0)
    Runtime.settings.cacheBefore = state.cacheBefore
    Runtime.saveSettings()
end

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

local function leavePlayable(switching)
    if state.loaded and state.loaded.video then pcall(state.loaded.video.close, state.loaded.video) end
    state.loaded, state.drawer, state.occluders = nil, nil, nil
    Drawer.release()
    Dynamics.release()
    if Runtime.measure then Runtime.measure.stop() end
    if switching then return end
    restoreReplayCache()
    restorePlayerAtmo()
end

local function signatureOf(read, size, videos, file)
    local parts = {}
    for _, gap in ipairs(Format.videoGaps(size, videos)) do parts[#parts + 1] = { gap.from, read(gap.from, gap.length) } end
    local gaps = #parts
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

local function readMod(name)
    local path = resolveModPath(name)
    if not path then return {} end
    local file = "data/mod/" .. path
    local read, size = Format.fileReader(file)
    local whole = nil
    if not read then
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
        local signature = signatureOf(read, size, videos, file)
        local rest = {}
        for i = 1, signature.gaps do rest[i] = signature.parts[i][2] end
        return { path = path, rest = table.concat(rest), videos = mods, signature = signature }
    end)
end

local function switchMod(name, mod)
    state.modName = name
    state.stale = false
    mod = mod or readMod(name)
    state.modRaw, state.signature = mod.raw, mod.signature
    state.drawError, state.ghostError = nil, nil
    local wasDrawn, hadCacheOff = false, false
    if state.loaded then
        wasDrawn, hadCacheOff = state.drawnByUs, state.cacheBefore ~= nil
        leavePlayable(true)
        state.drawnByUs = false
    end
    local path = mod.path or resolveModPath(name)
    if path then state.loaded = loadPlayable(path, mod.rest, mod.videos) end
    if wasDrawn and not state.drawnByUs then
        state.drawnByUs = true
        restorePlayerAtmo()
    end
    if NS.UI and NS.UI.shown and NS.UI.shown() then NS.UI.refresh() end
    if state.loaded and state.loaded.dynamics and #state.loaded.dynamics.entries > 0 then
        replayCacheOff()
    elseif hadCacheOff then
        restoreReplayCache()
    end
end

function Runtime.mgeRunning()
    local mge = rawget(_G, "MGE")
    return type(mge) == "table" and mge.running == true
end

local function playing()
    return not state.stale and not Runtime.mgeRunning()
end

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

local function onMatchBegin()
    debugCall("event", "match_begin")
    if Runtime.mgeRunning() then
        state.modName = nil
        state.stale = true
        return
    end
    local name = get_game_rules().mod
    local level = Drawer.graphicsLevel()
    if not (name == state.modName and level == state.level and state.signature and unchanged(state.signature)) then
        local mod = readMod(name)
        if name ~= state.modName or level ~= state.level or mod.signature or mod.raw ~= state.modRaw then
            state.level = level
            switchMod(name, mod)
        end
    end
    if state.loaded then
        local ws = get_world_state()
        runDynamics(Dynamics.matchBegin, ws)
        if state.loaded.driver then Driver.matchBegin(state.loaded.driver, ws) end
        if ws.replay_mode > 0 and state.loaded.dynamics and get_replay_cache and (get_replay_cache() or 0) > 0 then
            say("replay opened cached: props may be off, open it again")
        end
    end
    debugCall("flush")
end

local frameProps = 0

local function drawProps(ws)
    runDynamics(Dynamics.draw, ws)
    if Runtime.measure then
        local d = state.loaded and state.loaded.dynamics
        if d then frameProps = frameProps + (d.lastSimMs or 0) end
    end
end

local function onPreDraw()
    if state.loaded and state.loaded.dynamics and playing() then
        local ws = get_world_state()
        if ws.replay_mode > 0 then drawProps(ws) end
    end
end

local function onEnterFrame()
    if state.loaded and state.loaded.dynamics and playing() then
        local ws = get_world_state()
        if ws.replay_mode > 0 then drawProps(ws) end
        local dynamics = state.loaded.dynamics
        if dynamics and dynamics.pauseFar then runDynamics(Dynamics.sample, ws) end
    end
end

local function onDraw2d()
    local loaded = state.loaded
    if loaded and (loaded.driver or loaded.dynamics or NS.DebugLog) and playing() then
        local ws = get_world_state()
        debugCall("frame", ws)
        drawProps(ws)
        local measure = Runtime.measure
        local t = measure and os.clock()
        if state.loaded.driver then Driver.draw(state.loaded.driver, ws) end
        if measure then
            measure.frame((os.clock() - t) * 1000, frameProps)
            frameProps = 0
        end
        debugCall("flush")
    end
end

local seenView = nil

local function seenNow(screen) return Video.isSeen(screen, seenView, state.occluders) end

local function playVideo(video, screens, isSeen)
    local ended = video:update(screens, isSeen)
    video:draw(screens)
    return ended
end

local function onDraw3d()
    if not playing() and state.loaded and state.loaded.video then
        pcall(state.loaded.video.close, state.loaded.video)
        state.loaded.video = nil
    end
    local needsView = state.drawer or (state.loaded and (state.loaded.dynamics or state.loaded.video))
    local view = needsView and Drawer.measureView() or nil
    local loaded = state.loaded
    if loaded and loaded.screens and loaded.screens[1] and not loaded.video and playing() then
        Video.drawScreens(nil, loaded.screens)
    end
    if loaded and loaded.video and playing() then
        local video = loaded.video
        seenView = view
        local ok, ended = pcall(playVideo, video, loaded.screens, view and seenNow or nil)
        if not ok then
            say("video stopped: " .. tostring(ended))
            pcall(video.close, video)
            loaded.video = nil
        end
        if (not ok or ended) and NS.UI and NS.UI.shown and NS.UI.shown() then NS.UI.refresh() end
    end
    local drawer = state.drawer
    if drawer and playing() then
        local t = Runtime.measure and os.clock()
        local ok, drawn = pcall(Drawer.draw, drawer, view, Runtime.settings.maxDraws,
            Runtime.settings.shade and Drawer.SHADE_STRENGTH or 0)
        if not ok then
            if not state.drawError then
                state.drawError = true
                say("drawing failed: " .. tostring(drawn))
            end
        elseif Runtime.measure then
            Runtime.measure.own((os.clock() - t) * 1000, drawn)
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

local function onResolutionChanged()
    local video = state.loaded and state.loaded.video
    if video then pcall(video.reloadTextures, video) end
end

local function onLeaveGame()
    debugCall("event", "leave_game")
    resetPool()
    debugCall("flush")
end

function Runtime.setFlight(level)
    level = Dynamics.level(level)
    Runtime.settings.flight = level
    Runtime.saveSettings()
    local loaded = state.loaded
    if loaded and loaded.dynamics then Dynamics.setLevel(loaded.dynamics, level) end
end

function Runtime.musicHint()
    if not get_option then return end
    local got, volume = pcall(get_option, "musicvolume")
    if got and tonumber(volume) == 0 then say("music volume is 0: /music volume 64 for the video's sound") end
end

function Runtime.setVideo(on)
    Runtime.settings.video = on and true or false
    Runtime.saveSettings()
    local loaded = state.loaded
    if not loaded then return end
    if loaded.video then
        pcall(loaded.video.close, loaded.video)
        loaded.video = nil
    end
    if on then loaded.video = openVideo(loaded.screens, loaded.videos) end
end

function Runtime.setGhosts(on)
    Runtime.settings.ghosts = on and true or false
    Runtime.saveSettings()
    local loaded = state.loaded
    if not on and loaded and loaded.dynamics then Dynamics.dropPrediction(loaded.dynamics) end
end

function Runtime.setMaxDraws(n)
    Runtime.settings.maxDraws = math.max(1, math.floor(tonumber(n) or 512))
    Runtime.saveSettings()
end

function Runtime.setShade(on)
    Runtime.settings.shade = on and true or false
    Runtime.saveSettings()
end

function Runtime.setFarProps(on)
    Runtime.settings.pauseFar = on and true or false
    Runtime.saveSettings()
    local loaded = state.loaded
    if loaded and loaded.dynamics then Dynamics.setPauseFar(loaded.dynamics, Runtime.settings.pauseFar) end
end

function Runtime.setWindow(open)
    Runtime.settings.ui = open and true or false
    Runtime.saveSettings()
    if NS.UI then
        if open then NS.UI.show() else NS.UI.hide() end
    end
end

function Runtime.setWindowPos(x, y)
    Runtime.settings.uiPos = { math.floor(x + 0.5), math.floor(y + 0.5) }
    Runtime.saveSettings()
end

function Runtime.stop()
    if ATMOPLAY and ATMOPLAY.quit then ATMOPLAY.quit() end
end

Runtime.dev = {
    state = state,
    reload = function()
        switchMod(get_game_rules().mod)
        resetPool()
    end,
}

function Runtime.playerAtmo()
    return state.playerAtmo
end

function Runtime.start(playerAtmo)
    remove_hooks(Runtime.HOOKS)
    Runtime.loadSettings()
    if Runtime.settings.cacheBefore and state.cacheBefore == nil then
        giveCacheBack(Runtime.settings.cacheBefore)
        Runtime.settings.cacheBefore = nil
        Runtime.saveSettings()
    end
    state.playerAtmo = playerAtmo or defaultAtmo()
    wrapAtmoLoading()

    add_hook("match_begin", Runtime.HOOKS, onMatchBegin)
    add_hook("pre_draw", Runtime.HOOKS, onPreDraw)
    add_hook("enter_frame", Runtime.HOOKS, onEnterFrame)
    add_hook("draw2d", Runtime.HOOKS, onDraw2d)
    add_hook("draw3d", Runtime.HOOKS, onDraw3d)
    add_hook("leave_game", Runtime.HOOKS, onLeaveGame)
    add_hook("resolution_changed", Runtime.HOOKS, onResolutionChanged)
    if NS.DebugLog then
        add_hook("command", Runtime.HOOKS, NS.DebugLog.command)
        add_hook("end_game", Runtime.HOOKS, function() debugCall("event", "end_game") end)
        add_hook("new_game", Runtime.HOOKS, function() debugCall("event", "new_game") end)
        add_hook("unload", Runtime.HOOKS, function() debugCall("event", "unload") end)
    end

    switchMod(get_game_rules().mod)
    if NS.UI then
        if Runtime.settings.ui then NS.UI.show() else NS.UI.hide() end
    end
end

function Runtime.quit()
    if Runtime.measure then Runtime.measure.stop() end
    remove_hooks(Runtime.HOOKS)
    debugCall("stop")
    if state.loaded then
        leavePlayable()
    end
    unwrapAtmoLoading()
    if NS.UI then NS.UI.close() end
end

function Runtime.command(text)
    if NS.DebugLog then return NS.DebugLog.command(text) end
end

NS.Runtime = Runtime
return Runtime
