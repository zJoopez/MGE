-- Atmo Play's dev tools, DEV ONLY (not in the release zips): the /atmoplay command. /atmoplay log writes every hook,
-- planned pool move and engine object call to data/script/atmoplay_debug.log before the calls run, so after a crash
-- the file ends at what was happening. The release modules know nothing of it: it wraps their hooks
-- (Runtime.hooks, before Runtime.start adds them) and the module functions the runtime calls by name

local NS = ATMOPLAY_LOADING

local Runtime = NS.Runtime
local Dynamics = NS.Dynamics
local Driver = NS.Driver
local Drawer = NS.Drawer

---@class AtmoPlayDebugLog
local DebugLog = {
    PATH = "atmoplay_debug.log", -- data/script
    on = false,
    loggedFrame = nil, ---@type string? the last frame summarized
    lastDrawn = 0, -- shapes Atmo Play drew last frame
}

---Replaces module[name] with make(original). The unwrapped function is kept on the module, so loading this file
---again (the tests do, per test) wraps the original, not a wrapper
---@param module table
---@param name string
---@param make fun(original: function): function
local function wrap(module, name, make)
    module.devOriginals = module.devOriginals or {}
    local original = module.devOriginals[name] or module[name]
    module.devOriginals[name] = original
    module[name] = make(original)
end

local clock = os and os.clock or function() return 0 end

---@param lines string[]
local function write(lines)
    if not DebugLog.on then return end
    local file = Files.Open(DebugLog.PATH, FILES_MODE_APPEND)
    if not file.data then return end
    for _, line in ipairs(lines) do file:writeLine(line) end
    file:close()
end

---@param ws table get_world_state()
---@return string
local function worldLine(ws)
    return string.format("frame %s replay %s game_frame %s gameover %s paused %s winner %s", tostring(ws.match_frame),
        tostring(ws.replay_mode), tostring(ws.game_frame), tostring(ws.gameover_frame), tostring(ws.game_paused),
        tostring(ws.winner))
end

---A hook ran (match_begin, leave_game, end_game, new_game, unload)
---@param event string
function DebugLog.event(event)
    if not DebugLog.on then return end
    write({ string.format("%.3f %s: %s mod %s", clock(), event, worldLine(get_world_state()),
        tostring(get_game_rules().mod)) })
end

---The driver's planned moves for a frame, before they're made
---@param changes AtmoPlayPoolChange[]
---@param ws table
function DebugLog.onDrive(changes, ws)
    if not DebugLog.on then return end
    local lines = { string.format("%.3f drive: %s, %d changes", clock(), worldLine(ws), #changes) }
    for _, change in ipairs(changes) do
        local c = change.collider
        if c then
            lines[#lines + 1] = string.format("  place %d -> %s %s at %.2f %.2f %.2f", change.entry.id - 1, c.name,
                c.shape, c.pos[1], c.pos[2], c.pos[3])
        else
            lines[#lines + 1] = string.format("  park %d", change.entry.id - 1)
        end
    end
    write(lines)
end

---------------------------------------------------------------------------------------------------- trace

-- The engine's object setters, traced while the log is on: written at the end of each hook (or every 500 lines).
-- The originals are kept in a global, so a restart never wraps a wrapper
local TRACED = { "set_obj_pos", "set_obj_sides", "set_obj_rot", "set_obj_rot_m", "set_obj_linear_vel",
    "set_obj_angular_vel", "set_obj_mass", "set_obj_bounce", "set_obj_flag", "set_obj_color", "set_obj_vis",
    "set_obj_force" }
local trace = {} ---@type string[] lines not written yet

---Writes the traced lines (the end of each hook)
function DebugLog.flush()
    if #trace == 0 then return end
    write(trace)
    trace = {}
end

local function traceArg(v)
    if type(v) ~= "number" then return tostring(v) end
    if v == math.floor(v) and math.abs(v) < 1e9 then return string.format("%d", v) end
    return string.format("%.3f", v)
end

---@param on boolean
local function setTrace(on)
    -- a global that isn't one of our wrappers is the engine's
    ATMOPLAY_TRACED = ATMOPLAY_TRACED or { originals = {}, wrappers = {} }
    local traced = ATMOPLAY_TRACED
    for _, name in ipairs(TRACED) do
        local current = rawget(_G, name)
        if current and not traced.wrappers[current] then traced.originals[name] = current end
        local original = traced.originals[name]
        if original then
            if on then
                local wrapper = function(...)
                    local parts = { name }
                    for i = 1, select("#", ...) do parts[#parts + 1] = traceArg((select(i, ...))) end
                    trace[#trace + 1] = "  " .. table.concat(parts, " ")
                    if #trace >= 500 then DebugLog.flush() end
                    return original(...)
                end
                traced.wrappers[wrapper] = true
                _G[name] = wrapper
            else
                _G[name] = original
            end
        end
    end
    if not on then ATMOPLAY_TRACED = nil end
end

---Once per new frame: how many pool objects sit at 0,0,0 and which dynamic ones are off their parking spot
---@param ws table
function DebugLog.frame(ws)
    local loaded = Runtime.state.loaded
    local key = tostring(ws.replay_mode) .. ":" .. tostring(ws.match_frame)
    if not (DebugLog.on and loaded and loaded.file) or key == DebugLog.loggedFrame then return end
    DebugLog.loggedFrame = key
    local atOrigin, off = 0, {}
    local function check(object, dynamic)
        local x, y, z = get_obj_pos(object.id - 1)
        if not x then return end
        if math.abs(x) + math.abs(y) + math.abs(z) < 0.01 then atOrigin = atOrigin + 1 end
        if dynamic and math.abs(z - Dynamics.PARK_Z) > Dynamics.PARKED then
            off[#off + 1] = string.format("%d@%.2f,%.2f,%.2f", object.id - 1, x, y, z)
        end
    end
    for _, object in ipairs(loaded.file.pool or {}) do check(object, false) end
    for _, object in ipairs(loaded.file.dynamic or {}) do check(object, true) end
    trace[#trace + 1] = string.format("%.3f objects: %s; %d pool objects at 0,0,0; %d dynamic off the platform: %s",
        clock(), worldLine(ws), atOrigin, #off, table.concat(off, " "))
end

---------------------------------------------------------------------------------------------------- on / off

---/atmoplay log: on (a new log file) or off
function DebugLog.toggle()
    DebugLog.on = not DebugLog.on
    DebugLog.loggedFrame = nil
    setTrace(DebugLog.on)
    if DebugLog.on then
        local file = Files.Open(DebugLog.PATH, FILES_MODE_WRITE)
        if file.data then
            local loaded = Runtime.state.loaded
            file:writeLine("Atmo Play debug log; " .. tostring(loaded and loaded.name or "no playable mod"))
            file:close()
        end
        Runtime.say("logging every frame and object call to data/script/" .. DebugLog.PATH ..
            " (slow; /atmoplay log again stops it)")
    else
        Runtime.say("log stopped")
    end
end

---Atmo Play quits: the engine's own setters back
---Quit / reload: the trace log and the video timing (its hook outlived a quit)
function DebugLog.stop()
    if DebugLog.stopVideoTiming then DebugLog.stopVideoTiming() end
    if not DebugLog.on then return end
    DebugLog.flush()
    DebugLog.on = false
    setTrace(false)
end

---------------------------------------------------------------------------------------------------- status

local function say(text) Runtime.say(text) end

---@return integer pool objects standing in for a collider now
local function activeObjects(d)
    local active = 0
    for _, entry in ipairs(d.pool.entries) do
        if entry.target then active = active + 1 end
    end
    return active
end

function DebugLog.status()
    local state = Runtime.state
    local loaded = state.loaded
    if not loaded then
        say("running; " .. tostring(state.modName) .. " isn't a playable mod")
        return
    end
    if loaded.drawOnly then
        say(loaded.name .. ": a drawn mod, its atmo " .. (loaded.drawn and "drawn" or "not drawn") .. " (no pools)")
        return
    end
    say(string.format("%s: %d/%d pool objects in use, %d solid atmo objects", loaded.name,
        activeObjects(loaded.driver), #loaded.pool.entries, loaded.stats.collidable))
    if state.drawer then
        say(string.format("drawing: Atmo Play %d shapes (%d on screen last frame), the game %d", state.drawer.count,
            DebugLog.lastDrawn, state.drawer.left or 0))
    end
    if loaded.dynamics then
        local carried, props, flying = Dynamics.counts(loaded.dynamics)
        say(string.format("props: %d of %d carried by %d dynamic pool objects, %d flying drawn (flight %s)", carried,
            props, #loaded.dynamics.entries, flying, Runtime.settings.flight))
        local misses = loaded.dynamics.replayMisses
        if misses and misses.far + misses.none > 0 then
            say(string.format("this replay: %d takes found only by a wider search, %d not found (its props flew " ..
                "elsewhere than in the fight: recorded with another version or flight level?)", misses.far, misses.none))
        end
    end
end

---------------------------------------------------------------------------------------------------- timing

-- /atmoplay time: TIMING_FRAMES drawn frames measured, then each part's average and worst ms: props, the static pool, Atmo Play's drawing and the game's atmo drawing (UIElement3D.drawVisuals wrapped meanwhile)
DebugLog.TIMING_FRAMES = 300

local timing = nil

local function addTime(part, ms)
    part.sum, part.max = part.sum + ms, math.max(part.max, ms)
end

local function stopTiming()
    if not timing then return end
    local U = rawget(_G, "UIElement3D")
    if timing.origDraw and U then U.drawVisuals = timing.origDraw end
    timing = nil
end

local function reportTiming()
    local t, n = timing, timing.frames
    local state = Runtime.state
    local seconds = os.clock() - t.started
    local function line(name, part)
        return string.format("%s %.2f ms (worst %.1f)", name, part.sum / n, part.max)
    end
    local flying = state.loaded and state.loaded.dynamics and select(3, Dynamics.counts(state.loaded.dynamics)) or 0
    say(string.format("%d frames, ~%.0f fps, flight %s, %d flying now:", n, n / math.max(seconds, 1e-6),
        Runtime.settings.flight, flying))
    say(line("props", t.props) .. ", " .. line("static pool", t.pool))
    local ownLine = ""
    if t.draws > 0 then
        ownLine = ", " .. line("Atmo Play drawing", { sum = t.own.sum, max = t.own.max }):gsub("%(worst",
            string.format("(%.0f shapes of %d a frame, worst", t.shapes / t.draws, state.drawer and state.drawer.count or 0))
    end
    say(line("the game drawing the atmo", t.atmo) .. ownLine .. string.format(" (%.2f ms a frame in all)",
        (t.props.sum + t.pool.sum + t.atmo.sum + t.own.sum) / n))
    stopTiming()
end

local function startTiming()
    stopTiming()
    timing = { frames = 0, started = os.clock(), props = { sum = 0, max = 0 },
        pool = { sum = 0, max = 0 }, atmo = { sum = 0, max = 0 }, own = { sum = 0, max = 0 }, shapes = 0, draws = 0 }
    local U = rawget(_G, "UIElement3D")
    if U and type(U.drawVisuals) == "function" then
        local orig = U.drawVisuals
        timing.origDraw = orig
        U.drawVisuals = function(object, globalid)
            local A = rawget(_G, "Atmospheres")
            local gid = type(object) == "table" and (object.globalid or globalid) or object
            if timing and A and gid == A.Globalid then
                local t = os.clock()
                orig(object, globalid)
                addTime(timing.atmo, (os.clock() - t) * 1000)
                return
            end
            return orig(object, globalid)
        end
    end
    say("timing the next " .. DebugLog.TIMING_FRAMES .. " frames: play or watch as usual")
end

-- the props' work summed over a drawn frame (draw2d, and pre_draw / enter_frame in replays), the static pool's per
-- frame (one report line a fight frame), Atmo Play's own drawing, and its shape count for /atmoplay status
local framePropsMs = 0
wrap(Dynamics, "draw", function(draw)
    return function(...)
        if not timing then return draw(...) end
        local t = os.clock()
        draw(...)
        framePropsMs = framePropsMs + (os.clock() - t) * 1000
    end
end)
wrap(Driver, "draw", function(draw)
    return function(...)
        if not timing then return draw(...) end
        local t = os.clock()
        draw(...)
        addTime(timing.pool, (os.clock() - t) * 1000)
        addTime(timing.props, framePropsMs)
        framePropsMs = 0
        timing.frames = timing.frames + 1
        if timing.frames >= DebugLog.TIMING_FRAMES then reportTiming() end
    end
end)
wrap(Drawer, "draw", function(draw)
    return function(...)
        local t = timing and os.clock()
        local n = draw(...)
        DebugLog.lastDrawn = n
        if timing then
            addTime(timing.own, (os.clock() - t) * 1000)
            timing.shapes, timing.draws = timing.shapes + n, timing.draws + 1
        end
        return n
    end
end)
-- leaving a playable mod (only Runtime's leavePlayable releases the props' buffers) ends a measurement
wrap(Dynamics, "release", function(release)
    return function(...)
        stopTiming()
        return release(...)
    end
end)

---------------------------------------------------------------------------------------------------- video timing

-- /atmoplay video: every 5 s of playing, what a video frame costs and the game's fps; chat and atmoplay_video.log
local VIDEO_HOOKS, VIDEO_LOG = "atmoplay_video_time", "atmoplay_video.log"
local VIDEO_SECONDS = 5
local video = nil

local function videoReport(now)
    local v, seconds = video, now - (video.started or now)
    local loaded = Runtime.state.loaded
    local players = loaded and loaded.video and loaded.video.players
    if (v.shown or 0) > 0 and players then
        local player = players[1]
        local function part(p) return string.format("%.2f (%.1f)", p.sum / v.shown, p.max) end
        local due = 0
        for _, each in ipairs(players) do due = due + math.floor(seconds * each.source.fps / NS.Video.PER + 0.5) end
        local line = string.format("%s %s: game %.0f fps (worst frame %.0f ms); %d of %d textures (%d written " ..
            "ahead); ms avg (worst): read %s, write %s, load %s", loaded.name,
            player.source.folder and "from folder" or "from mod", v.frames / seconds, v.worst, v.shown, due, v.ahead,
            part(v.read), part(v.write), part(v.load))
        local sizes = {}
        for _, div in ipairs({ 1, 2, 4 }) do
            if v.divs[div] then sizes[#sizes + 1] = (div == 1 and "full" or "1/" .. div) .. " " .. v.divs[div] end
        end
        line = line .. "; loaded " .. table.concat(sizes, ", ")
        -- what the screen rule asks for now, before the budget: the size, the largest seen screen's height on
        -- screen, the full size's height
        local rule = {}
        for _, p in ipairs(players) do
            local need = p:pickDiv(p.pixels, 0)
            rule[#rule + 1] = string.format("%s %s (%s of %s px)", p.name, need == 1 and "full" or "1/" .. need,
                p.pixels and string.format("%.0f", p.pixels) or "?", tostring(p.source.height or "?"))
        end
        line = line .. "; screen rule " .. table.concat(rule, ", ")
        if (loaded.video.coarser or 0) > 0 then
            line = line .. string.format("; over budget: %d size(s) smaller", loaded.video.coarser)
        end
        if loaded.video.slow then line = line .. "; yielding (game slow)" end
        say(line)
        local file = Files.Open(VIDEO_LOG, FILES_MODE_APPEND)
        if file.data then
            file:writeLine(line)
            file:close()
        end
    end
    video.started, video.frames, video.shown, video.ahead, video.worst, video.divs = now, 0, 0, 0, 0, {}
    video.read, video.write, video.load = { sum = 0, max = 0 }, { sum = 0, max = 0 }, { sum = 0, max = 0 }
end

---@return boolean stopped it was on
function DebugLog.stopVideoTiming()
    if not video then return false end
    video = nil
    NS.Video.measure = nil
    remove_hooks(VIDEO_HOOKS)
    return true
end

function DebugLog.videoTiming()
    local Video = NS.Video
    if DebugLog.stopVideoTiming() then
        say("video timing off")
        return
    end
    video = {}
    videoReport(os.clock_real())
    Video.measure = function(readMs, writeMs, loadMs, _, div, ahead)
        video.shown = video.shown + 1
        if ahead then video.ahead = video.ahead + 1 end
        video.divs[div or 1] = (video.divs[div or 1] or 0) + 1
        addTime(video.read, readMs)
        addTime(video.write, writeMs)
        addTime(video.load, loadMs)
    end
    add_hook("draw2d", VIDEO_HOOKS, function()
        local now = os.clock_real()
        local loaded = Runtime.state.loaded
        local videos = loaded and loaded.video
        if not (videos and videos:state() == "playing") then
            video.started, video.last, video.frames, video.shown, video.ahead = now, nil, 0, 0, 0
            video.worst, video.divs = 0, {}
            return
        end
        if video.last then
            video.frames = video.frames + 1
            video.worst = math.max(video.worst, (now - video.last) * 1000)
        end
        video.last = now
        if now - video.started >= VIDEO_SECONDS then videoReport(now) end
    end)
    say("video timing on: play a video; /atmoplay video again stops it")
end

---------------------------------------------------------------------------------------------------- the command

-- /atmoplay [status | reload | time | flight <level> | ghosts on|off | log | quit]
function DebugLog.command(text)
    local word, rest = tostring(text or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if word ~= "atmoplay" then return end
    local key, value = rest:match("^(%S*)%s*(.-)$")
    local state = Runtime.state
    if key == "" or key == "status" then
        DebugLog.status()
    elseif key == "reload" then
        Runtime.reload()
    elseif key == "time" then
        if not state.loaded or state.loaded.drawOnly then say("time: load a playable mod first") else startTiming() end
    elseif key == "flight" and Dynamics.level(value) == value then
        Runtime.setFlight(value)
        say("flight " .. value)
    elseif key == "ghosts" and (value == "on" or value == "off") then
        Runtime.setGhosts(value == "on")
        say("ghosts " .. value)
    elseif key == "log" then
        DebugLog.toggle()
    elseif key == "video" then
        DebugLog.videoTiming()
    elseif key == "quit" then
        Runtime.stop()
    else
        say("/atmoplay [status | reload | time | video | flight simple|shapes|full | ghosts on|off | log | quit]")
    end
    return 1
end

---------------------------------------------------------------------------------------------------- wiring

-- the runtime's hooks, logged; and hooks that only log
local hooks = Runtime.hooks
local function logged(event, fn)
    return function(...)
        DebugLog.event(event)
        if fn then fn(...) end
        DebugLog.flush()
    end
end
hooks.match_begin = logged("match_begin", hooks.match_begin)
hooks.leave_game = logged("leave_game", hooks.leave_game)
hooks.end_game = logged("end_game")
hooks.new_game = logged("new_game")
hooks.unload = logged("unload") -- not an end: the game fires it when it loads its own scripts (the menu) too
local draw2d = hooks.draw2d
hooks.draw2d = function(...)
    if DebugLog.on then DebugLog.frame(get_world_state()) end
    draw2d(...)
    DebugLog.flush()
end
hooks.command = DebugLog.command

-- each new driver logs its planned moves
wrap(Driver, "new", function(new)
    return function(...)
        local d = new(...)
        d.onDrive = DebugLog.onDrive
        return d
    end
end)

-- quitting ends the log and the timings first (the trace gives the engine's setters back)
wrap(Runtime, "quit", function(quit)
    return function(...)
        stopTiming()
        DebugLog.stop()
        return quit(...)
    end
end)

NS.DebugLog = DebugLog
return DebugLog
