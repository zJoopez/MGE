-- atmoplay/runtime.lua against a fake game: mod detection, drawing through the cache atmo, the pool placed
-- in match_begin and moved between physics steps (draw2d) in fights, nothing moved in replays, giving the
-- player's atmo back
local T = ...
local Builder = ATMOPLAY.Builder

local ATMO = {
    "shader dark",
    "env_obj wall", "   collide 1 1", "   shape box", "   pos 1 0 1", "   sides 0.5 4 2",
    "env_obj floor", "   collide 1 1", "   shape box", "   pos 0 0 -0.1", "   sides 6 6 0.2", "   bounce 0.5",
    "env_obj ball", "   collide 1 1", "   shape sphere", "   pos 0 2 1", "   sides 0.3 0 0",
    "env_obj clip", "   collide 1 1", "   shape box", "   pos -1 0 1", "   sides 0.2 4 2", "   visible 0",
    "env_obj far", "   collide 1 1", "   shape box", "   pos 50 0 0", "   sides 1 1 1",
}

---A fake game: files by path, hooks, world, a log of every object call
local function fakeGame()
    local game = {
        files = {}, hooks = {}, log = {}, options = { replaycache = 2 }, loads = {},
        mod = "classic", frame = 0, replay = 0, bodies = { { 0, 0, 1 }, { 0, 3, 1 } }, objects = {}, said = {},
    }
    local playable = assert(Builder.build({}, ATMO, { maxId = 56 })) -- pool ids 49..56 (5 colliders: 5 used)
    game.files["../data/mod/arena.tbm"] = table.concat(playable, "\n")
    game.files["../data/mod/plain.tbm"] = "gamerule\n    matchframes 500\nenv_obj 1\n    shape box\n    flag 8"
    game.files["../data/atmospheres/atmo.cfg"] = "sunset.atmo"
    for _, line in ipairs(playable) do
        local id = line:match("^env_obj (%d+)$")
        if id then game.objects[tonumber(id) - 1] = true end
    end

    local saved = {}
    local names = { "Files", "FILES_MODE_READONLY", "FILES_MODE_WRITE", "FILES_MODE_APPEND", "get_game_rules", "get_world_state",
        "get_body_info", "BODYPARTS", "get_obj_pos", "set_obj_pos", "set_obj_sides", "set_obj_rot_m",
        "set_obj_flag", "set_obj_bounce", "set_obj_color", "set_obj_vis", "get_option", "set_option",
        "Atmospheres", "add_hook", "remove_hooks", "find_mod", "echo", "ATMOPLAY_LOADATMO", "ATMOPLAY_UNLOAD",
        "get_obj_flag", "get_obj_bounce", "get_obj_rot" }
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    function game.restore()
        for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    end

    FILES_MODE_READONLY, FILES_MODE_WRITE, FILES_MODE_APPEND = "r", "w+", "a"
    Files = {
        Open = function(path, mode)
            local file = { data = (mode == FILES_MODE_WRITE or game.files[path]) and true or nil }
            if mode == FILES_MODE_WRITE then game.files[path] = "" end
            function file:readAll(raw)
                if raw then return game.files[path] end
                return T.lines(game.files[path])
            end
            function file:writeLine(line) game.files[path] = game.files[path] .. line .. "\n" end
            function file:close() end
            return file
        end,
        Exists = function(path) return game.files[path] ~= nil end,
    }
    get_game_rules = function() return { mod = game.mod } end
    get_world_state = function() return { match_frame = game.frame, replay_mode = game.replay, num_players = 2 } end
    BODYPARTS = { HEAD = 0, CHEST = 1 }
    get_body_info = function(player, part)
        local b = game.bodies[player + 1]
        return { pos = { x = b[1], y = b[2], z = b[3] + part * 0.1 } }
    end
    get_obj_pos = function(id) if game.objects[id] then return 0, 0, 0 end end
    get_obj_flag = function() return 8 end
    get_obj_bounce = function() return 0.2 end
    get_obj_rot = function() return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0 } end -- events read it before a first change
    local function logger(name)
        return function(id, ...)
            local args = { ... }
            for i, v in ipairs(args) do
                if type(v) == "table" then args[i] = "m" elseif type(v) == "number" then args[i] = string.format("%.3f", v) end
            end
            game.log[#game.log + 1] = name .. " " .. id .. " " .. table.concat(args, " ")
        end
    end
    set_obj_pos, set_obj_sides, set_obj_rot_m = logger("pos"), logger("sides"), logger("rot")
    set_obj_flag, set_obj_bounce, set_obj_color, set_obj_vis = logger("flag"), logger("bounce"), logger("color"), logger("vis")
    get_option = function(name) return game.options[name] end
    set_option = function(name, value) game.options[name] = value end
    Atmospheres = {
        LoadAtmo = function(name) game.loads[#game.loads + 1] = name end,
        Unload = function() game.loads[#game.loads + 1] = "(unload)" end,
    }
    game.originalLoadAtmo = Atmospheres.LoadAtmo
    ATMOPLAY_LOADATMO, ATMOPLAY_UNLOAD = nil, nil
    add_hook = function(event, set, fn) game.hooks[event .. "/" .. set] = fn end
    remove_hooks = function(set)
        for key in pairs(game.hooks) do
            if key:sub(-#set - 1) == "/" .. set then game.hooks[key] = nil end
        end
    end
    find_mod = function() return nil end
    echo = function(text) game.said[#game.said + 1] = text end

    function game.fire(event, ...)
        local fn = game.hooks[event .. "/atmoplay"]
        if fn then return fn(...) end
    end
    ---/lm: the gamerule changes and match_begin runs inside it
    function game.lm(mod)
        game.mod, game.frame, game.replay = mod, 0, 0
        game.bodies[1] = { 0, 0, 1 } -- a new fight starts at the spawn
        game.fire("match_begin")
    end
    ---Frames 0..n-1 with tori walking along x: each fires enter_frame (inside the physics step) and then
    ---draw2d (between steps), like the game. Returns the object calls they made
    function game.play(n, replay, from)
        game.replay = replay and 1 or 0
        local first = #game.log
        for f = from or 0, (from or 0) + n - 1 do
            game.frame = f
            game.bodies[1] = { -2 + f * 0.1, 0, 1 }
            game.fire("enter_frame")
            game.fire("draw2d")
        end
        local calls = {}
        for i = first + 1, #game.log do calls[#calls + 1] = game.log[i] end
        return calls
    end
    ---Calls logged since index `from`
    function game.since(from)
        local calls = {}
        for i = from + 1, #game.log do calls[#calls + 1] = game.log[i] end
        return calls
    end
    ---Calls since `from` but visibility (replays don't record it: hiding the grey pool moves nothing)
    function game.moves(from)
        local calls = {}
        for i = from + 1, #game.log do
            if not game.log[i]:match("^vis ") then calls[#calls + 1] = game.log[i] end
        end
        return calls
    end
    return game
end

---@param withLog boolean? the dev build: debuglog.lua loaded too (the releases don't have it)
local function startRuntime(withLog)
    ATMOPLAY.DebugLog = nil
    ATMOPLAY_LOADING = ATMOPLAY -- a fresh module state per test, loaded like atmoplay.lua does
    dofile(ATMOPLAY.scriptPath .. "runtime.lua")
    if withLog then
        ATMOPLAY_LOADING = ATMOPLAY
        dofile(ATMOPLAY.scriptPath .. "debuglog.lua")
    end
    ATMOPLAY_LOADING = nil
    ATMOPLAY.Runtime.start()
    return ATMOPLAY.Runtime
end

local function run(name, fn)
    T.test(name, function()
        local game = fakeGame()
        local ok, err = pcall(fn, game)
        game.restore()
        if not ok then error(err) end
    end)
end

run("pooled mod objects: hidden from match_begin, their copies drawn, hidden again after a replay showed them", function(game)
    local base = { "env_obj 60", "    shape box", "    pos 3 0 -0.1", "    sides 6 6 0.2", "    flag 8", "    bounce 0.5" }
    local lines, stats = Builder.build(base, ATMO, { maxId = 56 })
    T.eq(stats.pooled, 1, "the floor's group: pooled")
    game.files["../data/mod/real.tbm"] = table.concat(lines, "\n")
    game.objects[59] = true
    local vis = {}
    local saved = { set_obj_vis = set_obj_vis, get_obj_vis = rawget(_G, "get_obj_vis") }
    local log = set_obj_vis
    set_obj_vis = function(id, v)
        vis[id] = v
        log(id, v)
    end
    get_obj_vis = function(id) return vis[id] or 1 end
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("real.tbm")
        local loaded = Runtime.state.loaded
        T.ok(loaded ~= nil, "playable")
        T.eq(#loaded.file.real, 1, "the marked object read")
        T.eq(vis[59], 0, "hidden at match_begin")
        T.eq(#loaded.pool.entries, 6, "five pool objects and the marked one")
        T.eq(Runtime.state.drawer.count, 5, "wall, floor, ball, far and the copy (clip is visible 0)")
        for _, id in ipairs(Runtime.state.drawer.gameObjects) do T.ok(id ~= 59, "the game doesn't draw it") end
        local poolId = loaded.file.pool[1].id - 1
        T.eq(vis[poolId], 0, "a grey pool object hidden at match_begin")
        vis[59], vis[poolId] = 1, 1 -- a replay shows the file's visibility
        game.fire("pre_draw")
        T.eq(vis[59], 0, "hidden again before drawing")
        T.eq(vis[poolId], 0, "the pool object too")
        local before = #game.log
        game.fire("pre_draw")
        T.eq(#game.log, before, "while hidden: nothing set")
    end)
    set_obj_vis, get_obj_vis = saved.set_obj_vis, saved.get_obj_vis
    if not ok then error(err) end
end)

run("MGE's working copy (pool, no atmo: MGE draws it): the grey pool stays shown", function(game)
    local lines = {}
    for _, line in ipairs((Builder.build({}, ATMO))) do
        if not line:match("^#@") then lines[#lines + 1] = line end
    end
    lines[#lines + 1] = "#@"
    game.files["../data/mod/work.tbm"] = table.concat(lines, "\n")
    local Runtime = startRuntime()
    game.lm("work.tbm")
    T.ok(Runtime.state.loaded and Runtime.state.loaded.driver, "read as playable")
    T.eq(T.find(game.log, "^vis ", true), nil, "nothing hidden at match_begin")
    game.fire("pre_draw")
    T.eq(T.find(game.log, "^vis ", true), nil, "nor before drawing")
end)

run("a drawn mod (no solid atmo): its atmo drawn, nothing moved", function(game)
    local Format = ATMOPLAY.Format
    local lines = { Format.DRAW_NOTE, "env_obj 1", "    shape box", "    flag 8", "",
        Format.headerLine({}) }
    for _, line in ipairs(ATMO) do lines[#lines + 1] = Format.ATMO_PREFIX .. line end
    game.files["../data/mod/drawn.tbm"] = table.concat(lines, "\n")
    local Runtime = startRuntime(true) -- its commands: dev builds only
    game.lm("drawn.tbm")
    T.ok(Runtime.state.loaded and Runtime.state.loaded.drawOnly, "read as a drawn mod")
    T.eq(game.loads[#game.loads], "Atmo Play.atmo", "its atmo drawn")
    T.eq(Runtime.state.drawer and Runtime.state.drawer.count, 4, "its plain shapes drawn by Atmo Play")
    T.eq(#game.play(30, false, 1), 0, "a fight moves nothing")
    game.fire("leave_game")
    T.eq(#game.play(10, true), 0, "nor a replay")
    ATMOPLAY.DebugLog.command("atmoplay")
    T.ok(game.said[#game.said]:find("drawn mod", 1, true) ~= nil, "the status says so")
end)

run("events: a drawn mod's object moved at frame 0 and later in fights, nothing in replays", function(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "    " .. Format.EVENTS_LINE .. " 0 pos 1 2 3; 5 move 0 0 1",
        "", Format.headerLine({}) }
    for _, line in ipairs(ATMO) do lines[#lines + 1] = Format.ATMO_PREFIX .. line end
    game.files["../data/mod/events.tbm"] = table.concat(lines, "\n")
    game.objects[0] = true
    local Runtime = startRuntime()
    game.lm("events.tbm")
    T.ok(Runtime.state.loaded.events ~= nil, "its events read")
    T.eq(game.log[#game.log], "pos 0 1.000 2.000 3.000", "frame 0 set in match_begin")
    T.eq(table.concat(game.play(10, false, 1), "|"), "pos 0 0.000 0.000 1.000", "frame 5 once (fake pos: 0,0,0)")
    game.lm("events.tbm")
    T.eq(#game.play(10, true, 1), 0, "a replay sets nothing")
end)

run("start: options untouched, normal mod left alone, playable mod drawn", function(game)
    local Runtime = startRuntime(true) -- its commands: dev builds only
    T.eq(game.options.replaycache, 2, "replaycache isn't touched")
    T.eq(Runtime.state.loaded, nil, "classic isn't playable")
    game.lm("plain.tbm")
    T.eq(Runtime.state.loaded, nil, "a mod without header isn't playable")
    game.lm("arena.tbm")
    T.ok(Runtime.state.loaded ~= nil, "arena is playable")
    T.eq(game.loads[#game.loads], "Atmo Play.atmo", "the cache atmo is loaded")
    local cache = game.files["../data/atmospheres/Atmo Play.atmo"]
    T.ok(cache:find("shader dark", 1, true) ~= nil, "the cache keeps the header")
    T.ok(cache:find("env_obj wall", 1, true) == nil, "its plain shapes are Atmo Play's to draw")
    T.eq(Runtime.state.drawer.count, 4, "wall, floor, ball, far (clip is visible 0)")
    T.eq(#Runtime.state.loaded.pool.entries, 5, "pool objects")
    T.eq(Runtime.state.loaded.missing, 0, "all pool objects exist")
end)

run("a fight places the pool from frame 1 and moves it from draw2d only", function(game)
    startRuntime()
    local before = #game.log
    game.lm("arena.tbm")
    T.eq(#game.moves(before), 0, "match_begin moves nothing (Driver.FIRST_FRAME: R before a move crashed)")
    local hidden = 0
    for _, call in ipairs(game.since(before)) do
        if call:match("^vis %d+ 0%.000$") then hidden = hidden + 1 end
    end
    T.eq(hidden, 5, "the five grey pool objects hidden")
    game.fire("enter_frame")
    game.fire("draw2d")
    T.eq(#game.moves(before), 0, "nor frame 0's draw2d")
    local atStart = game.play(1, false, 1)
    T.ok(T.find(atStart, "^pos ", true) ~= nil, "pool placed at frame 1")
    T.ok(T.find(atStart, "^rot %d+ m$", true) ~= nil, "rotations set")
    T.eq(T.find(atStart, "^bounce ", true), nil, "no bounce set live (replays don't record it)")
    T.ok(game.files["../data/mod/arena.tbm"]:find("\n%s*bounce 0.5", 1) ~= nil,
        "the floor's bounce written on its group's pool object")
    -- tori walks to x 46: the far box (x 50) comes into reach and takes the parked pool object (uke stays
    -- near the start, so the near ones stay wanted)
    local fight = game.play(479, false, 2)
    T.ok(T.find(fight, "^pos %d+ 50.000 0.000 0.000$", true) ~= nil, "the pool follows tori to the far box")
    local enterOnly = #game.log
    game.frame = 481
    game.fire("enter_frame")
    T.eq(#game.log, enterOnly, "enter_frame moves nothing")
end)

run("opened replays move nothing; back in the fight everything is set again", function(game)
    startRuntime()
    game.lm("arena.tbm")
    game.play(20, false, 1)
    -- a replay opened (its match_begin, measured): all of it is recorded
    game.fire("leave_game")
    game.replay, game.frame = 1, 0
    local before = #game.log
    game.fire("match_begin")
    T.eq(#game.moves(before), 0, "replay start: no moves (the replay has the pool's moves)")
    local replay = game.play(40, true)
    T.eq(#replay, 0, "no object calls during an opened replay, also past the last fight's frames")
    -- back to the fight (the replay view left at frame 20)
    game.frame, game.replay = 20, 0
    before = #game.log
    game.fire("draw2d")
    local positions = 0
    for _, call in ipairs(game.since(before)) do
        if call:match("^pos ") then positions = positions + 1 end
    end
    T.eq(positions, 5, "all five pool objects set again")
end)

run("a fight that goes back to an earlier frame starts the assignment over", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    game.play(30, false, 1)
    local before = #game.log
    game.frame = 5 -- a replay edited and played on from frame 5
    game.fire("draw2d")
    local positions = 0
    for _, call in ipairs(game.since(before)) do
        if call:match("^pos ") then positions = positions + 1 end
    end
    T.eq(positions, 5, "all five pool objects set again")
    T.eq(Runtime.state.loaded.driver.lastFrame, 5, "driving from frame 5 on")
end)

run("the same frames give the same calls (a fight restarted)", function(game)
    startRuntime()
    local before = #game.log
    game.lm("arena.tbm")
    local first = game.since(before)
    for _, call in ipairs(game.play(30, false, 1)) do first[#first + 1] = call end
    before = #game.log
    game.lm("arena.tbm") -- restart: match_begin again, same mod (no reload)
    local second = game.since(before)
    for _, call in ipairs(game.play(30, false, 1)) do second[#second + 1] = call end
    T.eq(table.concat(second, "\n"), table.concat(first, "\n"), "identical object calls")
end)

run("the player's atmo comes back; quit unwraps the manager", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    game.lm("plain.tbm")
    T.eq(game.loads[#game.loads], "sunset.atmo", "atmo.cfg's atmo loaded again")
    Atmospheres.LoadAtmo("night.atmo") -- the player picks another one
    game.lm("arena.tbm")
    game.lm("classic")
    T.eq(game.loads[#game.loads], "night.atmo", "the player's latest pick comes back")
    game.lm("arena.tbm")
    Runtime.quit()
    T.eq(game.loads[#game.loads], "night.atmo", "quit gives the atmo back too")
    T.eq(game.options.replaycache, 2, "replaycache never touched")
    T.eq(Atmospheres.LoadAtmo, game.originalLoadAtmo, "the manager's LoadAtmo unwrapped")
    T.eq(next(game.hooks), nil, "no hooks left")
end)

run("commands: a release has none (its window sets everything), a dev build has the dev command", function(game)
    startRuntime()
    T.eq(game.hooks["command/atmoplay"], nil, "a release: no chat command")
    game.lm("arena.tbm")
    game.play(3, false, 1)
    T.eq(game.files["atmoplay_debug.log"], nil, "no log without debuglog.lua")
    T.eq(game.hooks["end_game/atmoplay"], nil, "no hooks that only log")
    local said = #game.said
    T.eq(said, 0, "a release says nothing while all goes well")
    startRuntime(true)
    T.eq(game.fire("command", "atmoplay"), 1, "dev build: /atmoplay handled")
    T.eq(game.fire("command", "ping"), nil, "other commands left alone")
end)

run("dev build: the debug log logs frames and hooks", function(game)
    startRuntime(true)
    game.lm("arena.tbm")
    ATMOPLAY.DebugLog.command("atmoplay log")
    game.play(3, false, 3)
    local log = game.files["atmoplay_debug.log"]
    T.ok(log and log:find("drive: frame 3", 1, true) ~= nil, "frames logged")
    game.fire("leave_game")
    T.ok(game.files["atmoplay_debug.log"]:find("leave_game", 1, true) ~= nil, "hooks logged")
    ATMOPLAY.DebugLog.command("atmoplay log")
end)

run("unload (the menu, the save overlay, other scripts) doesn't stop it", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    game.fire("unload")
    T.ok(game.hooks["draw2d/atmoplay"] ~= nil, "hooks still in")
    T.ok(Runtime.state.loaded ~= nil, "the playable mod still loaded")
    T.ok(#game.play(480, false, 1) > 0, "the pool still moves")
    -- a replay opened from the menu afterwards: its mod is read and drawn
    game.mod, game.replay, game.frame = "plain.tbm", 1, 0
    game.fire("match_begin")
    game.mod = "arena.tbm"
    local loads = #game.loads
    game.fire("match_begin")
    T.eq(game.loads[loads + 1], "Atmo Play.atmo", "the replay's atmo is drawn")
end)

---------------------------------------------------------------------------------------------------- replays entered from a fight

run("R mid-fight: the replay moves nothing, also past the fight's frames (no tail)", function(game)
    startRuntime()
    game.lm("arena.tbm")
    game.play(20, false, 1) -- the fight reaches frame 20
    -- R: leave_game only, no match_begin (measured in game), then the replay draws
    game.fire("leave_game")
    T.eq(#game.play(40, true), 0, "the recorded frames and the unplayed ones after them: nothing moved")
    T.eq(#game.play(40, true), 0, "looped: nothing again")
end)

run("back in a fight after a replay: positions set again, no flag or bounce set live", function(game)
    startRuntime()
    game.lm("arena.tbm")
    local fight = game.play(20, false, 1)
    T.eq(T.find(fight, "^bounce ", true), nil, "no bounce set live (the mod has each group's)")
    game.fire("leave_game")
    game.play(21, true)
    game.frame, game.replay = 20, 0 -- the replay view left (or an edit) at frame 20
    local before = #game.log
    game.fire("draw2d")
    local back = game.since(before)
    T.ok(T.find(back, "^pos ", true) ~= nil, "every pool object set again")
    local beforeNextMatch = #game.log
    T.eq(T.find(back, "^flag ", true), nil, "no flag set again (replays don't record flags: what's set stays)")
    local last = {}
    for i = 1, beforeNextMatch do -- the fight, its replay and the way back (the next match sets them again)
        local id, value = game.log[i]:match("^bounce (%d+) (%S+)")
        if id then
            T.ok(last[id] ~= value, "bounce " .. value .. " on " .. id .. " is a change")
            last[id] = value
        end
    end
    game.lm("arena.tbm") -- a new match loads the objects from the mod: flags and bounces are the file's again
    T.eq(T.find(game.play(1, false, 1), "^bounce ", true), nil, "nor in a new fight")
end)

run("R before any move: nothing moved, in the fight or the replay", function(game)
    startRuntime()
    game.lm("arena.tbm")
    game.fire("draw2d") -- frame 0, waiting for the first move
    T.eq(#game.moves(0), 0, "nothing moved yet (no pool for that replay to put at 0,0,0)")
    game.fire("leave_game")
    T.eq(#game.play(40, true), 0, "the replay moves nothing")
end)

run("debug log: every object call and a summary per frame, the setters back after", function(game)
    startRuntime(true)
    local original = set_obj_pos
    ATMOPLAY.DebugLog.command("atmoplay log")
    T.ok(set_obj_pos ~= original, "traced while logging")
    game.lm("arena.tbm")
    game.play(2, false, 1)
    local text = game.files["atmoplay_debug.log"] or ""
    T.ok(text:find("  set_obj_pos ", 1, true) ~= nil, "object calls logged")
    T.ok(text:find("objects: frame 1 replay 0", 1, true) ~= nil, "a summary per frame")
    T.ok(text:find("pool objects at 0,0,0", 1, true) ~= nil, "with the objects at the origin")
    T.ok(#game.log > 0, "the calls still reach the game")
    ATMOPLAY.DebugLog.command("atmoplay log")
    T.eq(set_obj_pos, original, "the engine's setter back")
    T.eq(ATMOPLAY_TRACED, nil, "nothing kept")
end)

run("commands: flight sets the level, saved in atmoplay.cfg and read at start", function(game)
    local Runtime = startRuntime(true) -- its commands: dev builds only
    T.eq(Runtime.settings.flight, "shapes", "the default")
    ATMOPLAY.DebugLog.command("atmoplay flight full")
    T.eq(Runtime.settings.flight, "full", "set")
    T.ok((game.files[Runtime.settingsPath()] or ""):find("flight full", 1, true) ~= nil, "saved")
    ATMOPLAY.DebugLog.command("atmoplay flight fast")
    T.eq(Runtime.settings.flight, "full", "an unknown level changes nothing")
    T.ok(game.said[#game.said]:find("simple|shapes|full", 1, true) ~= nil, "the levels listed")
    Runtime.settings.flight = "shapes"
    Runtime.start() -- a restart reads the file
    T.eq(Runtime.settings.flight, "full", "read back")
end)

run("commands: time measures some frames, reports, and gives the game's drawing back", function(game)
    local drawn = 0
    local original = function() drawn = drawn + 1 end
    UIElement3D = { drawVisuals = original }
    Atmospheres.Globalid = 7
    local ok, err = pcall(function()
        local Runtime = startRuntime(true) -- its commands: dev builds only
        ATMOPLAY.DebugLog.TIMING_FRAMES = 5 -- the timing is dev-only (debuglog.lua)
        game.lm("arena.tbm")
        ATMOPLAY.DebugLog.command("atmoplay time")
        T.ok(UIElement3D.drawVisuals ~= original, "the atmo's drawing timed")
        for f = 1, 5 do
            UIElement3D.drawVisuals(7) -- the game's draw3d
            game.play(1, false, f)
        end
        T.eq(drawn, 5, "the atmo still drawn")
        local report = table.concat(game.said, "\n")
        T.ok(report:find("5 frames", 1, true) ~= nil, "reported")
        T.ok(report:find("the game drawing the atmo", 1, true) ~= nil, "the atmo's part")
        T.eq(UIElement3D.drawVisuals, original, "given back after")
    end)
    UIElement3D = nil
    assert(ok, err)
end)

run("drawing: draw3d draws the plain shapes on screen, nothing while MGE runs", function(game)
    local calls = {}
    local names = { "set_color", "draw_box_m", "draw_sphere_m", "draw_capsule_m", "get_camera_info", "get_screen_pos" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    set_color = function() end
    draw_box_m = function(x) calls[#calls + 1] = "box " .. x end
    draw_sphere_m = function(x) calls[#calls + 1] = "sphere " .. x end
    draw_capsule_m = function(x) calls[#calls + 1] = "pill " .. x end
    get_camera_info = function() return nil end -- no view: every shape
    local ok, err = pcall(function()
        startRuntime()
        game.lm("arena.tbm")
        game.fire("draw3d")
        T.eq(#calls, 4, "4 shapes (no view measured: all)")
        T.ok(table.concat(calls, ","):find("sphere 0", 1, true) ~= nil, "the ball as a sphere")
        MGE = { running = true }
        calls = {}
        game.fire("draw3d")
        T.eq(#calls, 0, "MGE open: it draws")
        MGE = nil
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    MGE = nil
    assert(ok, err)
end)

run("own objects: the game draws them (never hidden), the drawer leaves them their share of Max draws", function(game)
    local Format = ATMOPLAY.Format
    local lines = { Format.DRAW_NOTE, "env_obj 1", "    shape box", "    flag 8", "", "env_obj 2", "    visible 0", "",
        Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs(ATMO) do lines[#lines + 1] = Format.ATMO_PREFIX .. line end
    game.files["../data/mod/one.tbm"] = table.concat(lines, "\n")
    game.objects[0], game.objects[1] = true, true
    local Runtime = startRuntime()
    local before = #game.log
    game.lm("one.tbm")
    game.fire("draw3d")
    game.lm("plain.tbm")
    game.lm("one.tbm")
    Runtime.quit()
    for _, call in ipairs(game.since(before)) do T.ok(not call:match("^vis "), "no visibility set: " .. call) end
    Runtime.start()
    T.eq(table.concat(Runtime.state.drawer.gameObjects, " "), "0", "the visible one counted, 0-based")
end)

run("a prop's events: in the mod's one set with its objects', acting through the props' own state", function(game)
    game.files["../data/mod/shoot.tbm"] = table.concat({
        "env_obj 1", "    #atmoplay dynamic", "    shape box", "    pos -48 0 50000.76", "    sides 0.4 0.4 0.4",
        "    flag 0", "", "env_obj 60", "    shape box", "    pos 3 0 1", "    flag 8", "",
        "#atmoplay v2 rule=1 radius=4 dradius=2",
        "#@ env_obj crate", "#@    collide 1 1", "#@    shape box", "#@    pos 3 0 1", "#@    sides 0.4 0.4 0.4",
        "#@    flag 0", "#@    events 40 shoot #60 10",
    }, "\n")
    game.objects[0], game.objects[59] = true, true
    local Runtime = startRuntime()
    game.lm("shoot.tbm")
    local loaded = Runtime.state.loaded
    local events, d = loaded and loaded.events, loaded and loaded.dynamics
    T.ok(events ~= nil and d ~= nil and events.shootProp ~= nil and events.carry ~= nil and events.hint ~= nil,
        "one set, with a way to carry, hint and shoot")
    local atmoObject = nil
    for _, object in ipairs(events and events.objects or {}) do
        if object.atmo then atmoObject = object end
    end
    T.ok(atmoObject ~= nil and atmoObject.atmo == d.props[1], "the prop is the props' own (grouped, carried)")
    T.ok(atmoObject ~= nil and atmoObject.atmo.grouped == true, "pooled: it can be shot")
end)

run("replays are watched in pre_draw (before anything is drawn), fights in draw2d", function(game)
    -- a playable mod with one prop and one dynamic pool object, written as MGE writes them
    game.files["../data/mod/props.tbm"] = table.concat({
        "env_obj 1", "    #atmoplay dynamic", "    shape box", "    pos -48 0 50000.76", "    sides 0.4 0.4 0.4",
        "    flag 0", "", "#atmoplay v2 rule=1 radius=4 dradius=2",
        "#@ env_obj crate", "#@    collide 1 1", "#@    shape box", "#@    pos 1 0 1", "#@    sides 0.4 0.4 0.4", "#@    flag 0",
    }, "\n")
    game.objects[0] = true
    local Runtime = startRuntime()
    game.lm("props.tbm")
    local d = Runtime.state.loaded and Runtime.state.loaded.dynamics
    T.ok(d ~= nil, "its props loaded")
    local Dynamics = ATMOPLAY.Dynamics
    local getters = { "get_obj_linear_vel", "get_obj_angular_vel", "get_obj_rot" }
    local savedGetters = {}
    for _, name in ipairs(getters) do savedGetters[name] = rawget(_G, name) end
    get_obj_linear_vel = function() return 0, 0, 0 end
    get_obj_angular_vel = function() return 0, 0, 0 end
    get_obj_rot = function() return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0 } end
    local original, calls = Dynamics.draw, {}
    Dynamics.draw = function(s, ws)
        calls[#calls + 1] = ws.replay_mode
        return original(s, ws)
    end
    local ok, err = pcall(function()
        game.replay, game.frame = 1, 5
        game.fire("pre_draw")
        T.eq(#calls, 1, "a replay frame: watched in pre_draw")
        T.eq(d.lastFrame, 5, "this frame")
        game.replay = 0
        game.fire("pre_draw")
        T.eq(#calls, 1, "a fight: not in pre_draw")
        -- frames the game doesn't draw still have enter_frame: a replay watches each of them
        game.replay = 1
        for f = 6, 9 do
            game.frame = f
            game.fire("enter_frame")
        end
        T.eq(#calls, 5, "4 undrawn replay frames watched in enter_frame")
        T.eq(d.lastFrame, 9, "up to the last one")
        game.frame = 9
        game.fire("pre_draw")
        T.eq(d.lastFrame, 9, "a frame already watched isn't watched again")
        game.replay, game.frame = 0, 10
        game.fire("enter_frame")
        T.eq(d.lastFrame, 9, "a fight frame isn't stepped in enter_frame (fights move in draw2d)")
    end)
    Dynamics.draw = original
    for _, name in ipairs(getters) do rawset(_G, name, savedGetters[name]) end
    assert(ok, err)
end)

run("drawing: another atmo stops it; an error is said once and drawing goes on", function(game)
    local names = { "set_color", "draw_box_m", "draw_sphere_m", "draw_capsule_m", "get_camera_info" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    set_color, draw_sphere_m, draw_capsule_m = function() end, function() end, function() end
    draw_box_m = function() end
    get_camera_info = function() return nil end
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("arena.tbm")
        T.ok(Runtime.state.drawer ~= nil, "drawing")
        Atmospheres.LoadAtmo("night.atmo") -- the player's pick
        T.eq(Runtime.state.drawer, nil, "the player's atmo replaced ours: no more drawing")
        game.lm("plain.tbm")
        game.lm("arena.tbm")
        T.ok(Runtime.state.drawer ~= nil, "drawing again")
        draw_box_m = function() error("bad shape") end
        local said = #game.said
        game.fire("draw3d")
        game.fire("draw3d")
        T.eq(#game.said, said + 1, "said once")
        T.ok(Runtime.state.drawer ~= nil, "still Atmo Play's drawing")
        T.ok(game.files["../data/atmospheres/Atmo Play.atmo"]:find("env_obj wall", 1, true) == nil,
            "the game's atmo never takes the plain shapes")
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

run("leaving a playable mod ends a /atmoplay time measurement", function(game)
    local original = function() end
    UIElement3D = { drawVisuals = original }
    local ok, err = pcall(function()
        startRuntime(true) -- its commands: dev builds only
        game.lm("arena.tbm")
        ATMOPLAY.DebugLog.command("atmoplay time")
        T.ok(UIElement3D.drawVisuals ~= original, "timing")
        game.lm("plain.tbm")
        T.eq(UIElement3D.drawVisuals, original, "the game's drawing given back")
    end)
    UIElement3D = nil
    assert(ok, err)
end)

run("a playable mod whose props never become real (no dynamic pool) still flies them", function(game)
    game.files["../data/mod/ghosts.tbm"] = table.concat({
        "#atmoplay v2 rule=1 radius=4",
        "#@ env_obj ghost", "#@    collide 1 1", "#@    shape box", "#@    pos 1 0 1", "#@    sides 0.4 0.4 0.4", "#@    flag 0",
        "#@    thrust 1 0 15 0", "#@    prop_collide 0 0 1",
    }, "\n")
    local Runtime = startRuntime()
    game.lm("ghosts.tbm")
    local loaded = Runtime.state.loaded
    T.ok(loaded ~= nil, "playable")
    T.ok(loaded.dynamics ~= nil, "its props are run (they fly drawn)")
    T.eq(#loaded.dynamics.entries, 0, "with no pool objects")
    T.eq(game.options.replaycache, 2, "the replay cache left alone (no pool objects to misplace)")
end)

run("the same mod loaded again: read again only when its file changed", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    local first = Runtime.state.loaded
    T.ok(first ~= nil, "arena is playable")
    game.lm("arena.tbm")
    T.eq(Runtime.state.loaded, first, "unchanged: the same one kept (not read again)")
    game.files["../data/mod/arena.tbm"] = game.files["../data/mod/arena.tbm"] .. "\n" -- edited (MGE, a rebuild)
    game.lm("arena.tbm")
    T.ok(Runtime.state.loaded ~= first, "changed under its name: read again")
end)

run("MGE open: the mod is forgotten, read again once MGE closes", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    local first = Runtime.state.loaded
    MGE = { running = true }
    local ok, err = pcall(function()
        game.lm("arena.tbm")
        T.eq(Runtime.state.loaded, first, "MGE plays it: Atmo Play's left as it was")
        MGE.running = false
        local before = #game.log
        game.play(3, false, 5) -- MGE closed mid-fight: the old mod's ids may be another mod's now
        T.eq(#game.since(before), 0, "nothing moved till the next fight reads the mod")
        game.lm("arena.tbm")
        T.ok(Runtime.state.loaded ~= first, "MGE closed: read again (MGE may have changed it)")
        T.ok(#game.play(3) > 0, "moving again")
    end)
    MGE = nil
    assert(ok, err)
end)

run("MGE open, no fight under it: the mod keeps playing once it closes", function(game)
    startRuntime()
    game.lm("arena.tbm")
    MGE = { running = true }
    local moved = #game.play(3)
    MGE = nil
    T.eq(moved, 0, "MGE open: MGE plays it")
    T.ok(#game.play(3, false, 3) > 0, "closed, still the world's mod: moved")
end)

run("the cache atmo not written: none of it drawn, the player's stays", function(game)
    local Runtime = startRuntime()
    local open = Files.Open
    Files.Open = function(path, mode) -- read-only atmospheres folder
        if mode == FILES_MODE_WRITE and path:match("%.atmo$") then return {} end
        return open(path, mode)
    end
    game.lm("arena.tbm")
    T.eq(Runtime.state.drawer, nil, "no plain shapes over the player's atmo")
    T.eq(Runtime.state.drawnByUs, false)
    T.ok(table.concat(game.said, "\n"):find("isn't drawn", 1, true) ~= nil, "said")
end)

run("the window's side: its setters, kept in atmoplay.cfg, silent", function(game)
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    local said = #game.said
    Runtime.setFlight("full")
    Runtime.setGhosts(false)
    T.eq(Runtime.settings.flight, "full", "Flight set")
    T.eq(Runtime.settings.ghosts, false, "Ghosts set")
    local saved = game.files[Runtime.settingsPath()] or ""
    T.ok(saved:find("flight full", 1, true) and saved:find("ghosts off", 1, true), "kept in atmoplay.cfg")
    T.eq(#game.said, said, "nothing said")
end)

run("the window: open at every start (an older atmoplay.cfg's ui off ignored), F1 toggles it", function(game)
    local calls = {}
    local function note(name) return function() calls[#calls + 1] = name end end
    ATMOPLAY.UI = { show = note("show"), hide = note("hide"), toggle = note("toggle"), close = note("close"),
        shown = function() return true end, refresh = function() end }
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.files[Runtime.settingsPath()] = "ui off\nghosts off\n"
        Runtime.start() -- a restart reads the file
        T.eq(Runtime.settings.ghosts, false, "the file read")
        T.eq(calls[#calls], "show", "opened all the same")
        game.fire("key_up", 283)
        T.eq(calls[#calls], "show", "other keys: nothing")
        T.eq(game.fire("key_up", 282), nil, "F1 not swallowed: other scripts' F1 too")
        T.eq(calls[#calls], "toggle", "F1 toggles")
        Runtime.setGhosts(true)
        T.eq((game.files[Runtime.settingsPath()] or ""):find("ui ", 1, true), nil, "no ui line written")
    end)
    ATMOPLAY.UI = nil
    if not ok then error(err, 0) end
end)

run("the window's place: saved when a drag ends, read at start", function(game)
    local Runtime = startRuntime()
    Runtime.setWindowPos(300.4, 200.6)
    T.ok((game.files[Runtime.settingsPath()] or ""):find("uipos 300 201", 1, true) ~= nil, "kept in atmoplay.cfg")
    Runtime.settings.uiPos = nil
    Runtime.start() -- a restart reads the file
    T.eq(Runtime.settings.uiPos and table.concat(Runtime.settings.uiPos, " "), "300 201", "read back")
end)

run("far props: Move by default, Pause saved and read back, silently", function(game)
    local Runtime = startRuntime()
    T.eq(Runtime.settings.pauseFar, false, "move by default")
    local said = #game.said
    Runtime.setFarProps(true)
    T.ok((game.files[Runtime.settingsPath()] or ""):find("farprops pause", 1, true) ~= nil, "kept in atmoplay.cfg")
    Runtime.settings.pauseFar = false
    Runtime.start() -- a restart reads the file
    T.eq(Runtime.settings.pauseFar, true, "read back")
    T.eq(#game.said, said, "nothing said")
end)

run("max draws: 512 by default, a limit saved, read back and passed to the drawer", function(game)
    local Runtime = startRuntime()
    T.eq(Runtime.settings.maxDraws, 512, "512 by default")
    Runtime.setMaxDraws(500)
    T.ok((game.files[Runtime.settingsPath()] or ""):find("maxdraws 500", 1, true) ~= nil, "kept in atmoplay.cfg")
    Runtime.settings.maxDraws = 512
    Runtime.start()
    T.eq(Runtime.settings.maxDraws, 500, "read back")
    local Drawer, seen = ATMOPLAY.Drawer, nil
    local original = Drawer.draw
    Drawer.draw = function(_, _, maxDraws) seen = maxDraws return 0 end
    local ok, err = pcall(function()
        game.lm("arena.tbm")
        game.fire("draw3d")
    end)
    Drawer.draw = original
    assert(ok, err)
    T.eq(seen, 500, "the drawer gets it")
end)

run("graphics level: the menu's formula from the options, read when a mod loads (as the game's atmo); a fight start after a change reloads", function(game)
    startRuntime()
    local Drawer, seen = ATMOPLAY.Drawer, nil
    local original = Drawer.split
    Drawer.split = function(lines, props, level)
        seen = level
        return original(lines, props, level)
    end
    local ok, err = pcall(function()
        game.options.shaders = 0
        game.lm("arena.tbm")
        T.eq(seen, 0, "shaders off: 0")
        game.options.shaders = 1
        for _, name in ipairs({ "reflection", "ambientocclusion", "fluid", "raytracing", "softshadow", "effects", "obj",
            "particles" }) do
            game.options[name] = 0
        end
        game.fire("draw3d")
        game.fire("resolution_changed")
        T.eq(seen, 0, "drawing or a graphics reload: not read again")
        game.lm("arena.tbm")
        T.eq(seen, 1, "the next fight: shaders on, little else: 1")
        seen = nil
        game.lm("arena.tbm")
        T.eq(seen, nil, "the same level: kept, not read again")
        game.options.raytracing, game.options.ambientocclusion = 1, 1
        game.lm("arena.tbm")
        T.eq(seen, 2, "6 points of extras: 2")
    end)
    Drawer.split = original
    assert(ok, err)
end)

run("shade: off by default, on saved, read back and its strength passed to the drawer", function(game)
    local Runtime = startRuntime()
    T.eq(Runtime.settings.shade, false, "off by default")
    Runtime.setShade(true)
    T.ok((game.files[Runtime.settingsPath()] or ""):find("shade on", 1, true) ~= nil, "kept in atmoplay.cfg")
    Runtime.settings.shade = false
    Runtime.start()
    T.eq(Runtime.settings.shade, true, "read back")
    local Drawer, seen = ATMOPLAY.Drawer, nil
    local original = Drawer.draw
    Drawer.draw = function(_, _, _, shade) seen = shade return 0 end
    local ok, err = pcall(function()
        game.lm("arena.tbm")
        game.fire("draw3d")
    end)
    Drawer.draw = original
    Runtime.setShade(false) -- the next tests' default
    assert(ok, err)
    T.eq(seen, Drawer.SHADE_STRENGTH, "the drawer gets its strength")
end)

run("video: on videos play from the load; the player's Video off loads nothing, screens black", function(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs({ "env_obj screen", "   collide 1 1", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip" }) do
        lines[#lines + 1] = Format.ATMO_PREFIX .. line
    end
    for _, line in ipairs({ "#atmovideo 2 name=clip fps=10 frames=1 per=4 x", "#vf", "#v abc", "#va", "#v def", "#atmovideo end" }) do
        lines[#lines + 1] = line
    end
    game.files["../data/mod/tv.tbm"] = table.concat(lines, "\n")

    local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
    local saved, written, commands, loaded, drawn = {}, {}, {}, 0, 0
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen, realClock = io.open, os.clock_real
    os.clock_real = function() return 1 end
    io.open = function(path, mode)
        if mode ~= "wb" then return path:match("readme%.txt$") and { close = function() end } or nil end
        return { write = function(_, d) written[path] = d end, close = function() written[path] = written[path] or "" end }
    end
    load_texture = function() loaded = loaded + 1 return loaded end
    unload_texture = function() loaded = loaded - 1 end
    run_cmd = function(c) commands[#commands + 1] = c end
    set_color = function() end
    draw_box_m = function(_, _, _, _, _, _, _, texture)
        if texture then drawn = drawn + 1 end -- not the black backs
    end
    local blacks = 0
    draw_box_m = function(_, _, _, _, _, _, _, texture)
        if texture then drawn = drawn + 1 else blacks = blacks + 1 end
    end
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        local video = Runtime.state.loaded.video
        T.eq(video:state(), "playing", "plays from the load")
        T.ok(commands[1]:match("^music play data/script/.*video/clip%.ogg$"), commands[1])
        game.fire("draw3d")
        T.eq(drawn, 1, "the screen shows it")
        Runtime.setVideo(false)
        T.eq(Runtime.state.loaded.video, nil, "the player's off")
        T.eq(commands[#commands], "music stop")
        T.eq(loaded, 0, "textures freed")
        drawn, blacks = 0, 0
        game.fire("draw3d")
        T.eq(drawn .. " " .. blacks, "0 1", "a black screen")
        T.ok((game.files[Runtime.settingsPath()] or ""):find("video off", 1, true) ~= nil, "kept")
        game.lm("plain.tbm")
        game.lm("tv.tbm")
        T.eq(Runtime.state.loaded.video, nil, "stays off")
        Runtime.setVideo(true)
        T.eq(Runtime.state.loaded.video:state(), "playing", "on again: from the start")
        game.lm("plain.tbm")
        T.eq(loaded, 0, "textures freed on leaving")
    end)
    ATMOPLAY.Runtime.settings.video = true -- the next tests' default
    io.open, os.clock_real = realOpen, realClock
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

run("video: a game without PNG textures (5.76): black screens, no sound, said once", function(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs({ "env_obj screen", "   collide 1 1", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip" }) do
        lines[#lines + 1] = Format.ATMO_PREFIX .. line
    end
    for _, line in ipairs({ "#atmovideo 2 name=clip fps=10 frames=1 per=4 x", "#vf", "#v abc", "#atmovideo end" }) do
        lines[#lines + 1] = line
    end
    game.files["../data/mod/tv.tbm"] = table.concat(lines, "\n")
    local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
    local saved, commands, checks, blacks = {}, {}, 0, 0
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen = io.open
    io.open = function(path, mode)
        if mode ~= "wb" then return path:match("readme%.txt$") and { close = function() end } or nil end
        return { write = function() end, close = function() end }
    end
    load_texture = function() checks = checks + 1 return -1 end
    unload_texture, set_color = function() end, function() end
    run_cmd = function(c) commands[#commands + 1] = c end
    draw_box_m = function(_, _, _, _, _, _, _, texture) if not texture then blacks = blacks + 1 end end
    local Video = ATMOPLAY.Video
    Video.pngLoads = nil
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        T.eq(Runtime.state.loaded.video, nil, "no video")
        T.eq(#commands, 0, "no sound")
        game.fire("draw3d")
        T.eq(blacks, 1, "a black screen")
        game.lm("plain.tbm")
        game.lm("tv.tbm")
        local notes = 0
        for _, line in ipairs(game.said) do if line:find("can't show", 1, true) then notes = notes + 1 end end
        T.eq(notes, 1, "said once")
        T.eq(checks, 1, "asked once")
    end)
    Video.pngLoads = nil
    io.open = realOpen
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

run("video: a screen whose video isn't in the mod plays from a video folder, quietly", function(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs({ "env_obj a", "   collide 1 1", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip",
        "env_obj b", "   collide 1 1", "shape box", "pos 9 6 3", "sides 6.4 0.2 4.8", "video mine" }) do
        lines[#lines + 1] = Format.ATMO_PREFIX .. line
    end
    for _, line in ipairs({ "#atmovideo 2 name=clip fps=10 frames=1 per=4 x", "#vf 1 7", "#v abc", "#atmovideo end" }) do
        lines[#lines + 1] = line
    end
    game.files["../data/mod/tv.tbm"] = table.concat(lines, "\n")
    local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen, realClock = io.open, os.clock_real
    os.clock_real = function() return 1 end
    local info = "atmovideo 1\nfps 10\nframes 4\nper 4\nframe 4 4\n"
    io.open = function(path, mode)
        if mode == "wb" then return { write = function() end, close = function() end } end
        if path == ATMOPLAY.Video.folders()[1] .. "mine/info.txt" then return { read = function() return info end, close = function() end } end
        return path:match("readme%.txt$") and { close = function() end } or nil
    end
    load_texture, unload_texture = function() return 1 end, function() end
    run_cmd, set_color, draw_box_m = function() end, function() end, function() end
    local ok, err = pcall(function()
        startRuntime()
        local before = #game.said
        game.lm("tv.tbm")
        local said = table.concat(game.said, "\n", before + 1)
        T.ok(not said:find("mine", 1, true) and not said:find("clip", 1, true), said)
        local playing = {}
        for _, player in ipairs(ATMOPLAY.Runtime.state.loaded.video.players) do
            playing[#playing + 1] = player.name .. (player.source.folder and " (folder)" or "")
        end
        T.eq(table.concat(playing, " "), "clip mine (folder)", "both play: one from the mod, one from its folder")
        game.lm("plain.tbm")
    end)
    io.open, os.clock_real = realOpen, realClock
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

run("video: left in the mod file, never read whole; loaded again only when the file changes", function(game)
    local Format = ATMOPLAY.Format
    local head = table.concat({ "env_obj 1", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }),
        "#@ env_obj screen", "#@    collide 1 1", "#@ shape box", "#@ pos 0 6 3", "#@ sides 6.4 0.2 4.8", "#@ video clip",
        "#@ env_obj second", "#@    collide 1 1", "#@ shape box", "#@ pos 3 6 3", "#@ video two" }, "\r\n") .. "\r\n"
    local block = "#atmovideo 2 name=clip fps=10 frames=1 per=4 x\r\n#vf\r\n#v abc\r\n#atmovideo end\r\n"
    block = block .. "#atmovideo 2 name=two fps=10 frames=1 per=4 x\r\n#vf\r\n#v xyz\r\n#atmovideo end\r\n"
    local text = head .. block
    game.files["../data/mod/tv.tbm"] = text

    local names = { "load_texture", "unload_texture", "set_color", "draw_box_m" }
    local saved, written, reads = {}, {}, 0
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen = io.open
    io.open = function(path, mode)
        if mode == "wb" then
            return { write = function(_, d) written[path] = d end, close = function() end }
        end
        if path:match("readme%.txt$") then return { close = function() end } end
        if path ~= "data/mod/tv.tbm" then return nil end
        local at, sought = 0, false
        return {
            seek = function(_, whence, offset)
                sought = true
                at = whence == "end" and #text or offset
                return at
            end,
            read = function(_, n)
                if n == "*a" then n = #text - at end
                if not sought then reads = reads + 1 end -- a whole read: no seek first
                local out = text:sub(at + 1, at + n)
                at = at + #out
                return out
            end,
            close = function() end,
        }
    end
    load_texture = function() return 1 end
    unload_texture, set_color, draw_box_m = function() end, function() end, function() end
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        T.eq(reads, 0, "never read whole")
        T.eq(Runtime.state.modRaw, nil, "not kept")
        local loaded = Runtime.state.loaded
        game.fire("draw3d")
        game.fire("draw3d") -- one video loads a drawn frame
        local frames = {}
        for path, data in pairs(written) do frames[path:match("([^/]+)$")] = data end
        T.eq(frames["clip_1.png"], "abc", "the frame read from the file")
        T.eq(frames["two_1.png"], "xyz", "the second video's")
        game.lm("tv.tbm")
        T.eq(reads, 0)
        T.ok(Runtime.state.loaded == loaded)
        text = head:gsub("pos 0 6 3", "pos 0 7 3") .. block -- same size
        game.lm("tv.tbm")
        T.eq(reads, 0)
        T.ok(Runtime.state.loaded ~= loaded)
    end)
    io.open = realOpen
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

run("video timing (dev): starts, reports after 5 s of playing, stops", function(game)
    local names = { "add_hook", "remove_hooks" }
    local clockWas, now = os.clock_real, 10
    os.clock_real = function() return now end
    local ok, err = pcall(function()
        startRuntime(true)
        local Video, Runtime = ATMOPLAY.Video, ATMOPLAY.Runtime
        ATMOPLAY.DebugLog.command("atmoplay video")
        T.ok(Video.measure ~= nil, "measuring")
        Runtime.state.loaded = { name = "tv", video = { state = function() return "playing" end,
            players = { { name = "tv", source = { fps = 15, per = 1, height = 720 }, pixels = 400,
                pickDiv = function(_, pixels, coarser) return pixels == 400 and coarser == 0 and 2 or 1 end } } } }
        local hook = game.hooks["draw2d/atmoplay_video_time"]
        for _ = 1, 70 do
            Video.measure(1, 2, 3, 1)
            hook()
            now = now + 0.1
        end
        local said = table.concat(game.said, "\n")
        T.ok(said:find("from mod", 1, true) ~= nil and said:find("load 3.00", 1, true) ~= nil, said)
        T.ok(said:find("loaded full ", 1, true) ~= nil, "the sizes loaded: " .. said)
        T.ok(said:find("screen rule tv 1/2 (400 of 720 px)", 1, true) ~= nil, "what the screen rule asks: " .. said)
        Runtime.state.loaded = nil
        ATMOPLAY.DebugLog.command("atmoplay video")
        T.eq(Video.measure, nil)
        T.eq(game.hooks["draw2d/atmoplay_video_time"], nil)
    end)
    os.clock_real = clockWas
    assert(ok, err)
end)

run("video: a screen the maker turned off stays black, the others play", function(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs({ "env_obj screen", "   collide 1 1", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip",
        "video_off 1" }) do
        lines[#lines + 1] = Format.ATMO_PREFIX .. line
    end
    for _, line in ipairs({ "#atmovideo 2 name=clip fps=10 frames=1 per=4 x", "#vf", "#v abc", "#atmovideo end" }) do
        lines[#lines + 1] = line
    end
    game.files["../data/mod/tv.tbm"] = table.concat(lines, "\n")
    local names = { "run_cmd", "load_texture", "unload_texture", "set_color", "draw_box_m" }
    local saved, loads, blacks = {}, 0, 0
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    run_cmd, unload_texture, set_color = function() end, function() end, function() end
    load_texture = function() loads = loads + 1 return 1 end
    draw_box_m = function(_, _, _, _, _, _, _, texture) if not texture then blacks = blacks + 1 end end
    local ok, err = pcall(function()
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        T.eq(Runtime.state.loaded.video, nil, "nothing to play")
        game.fire("draw3d")
        T.eq(loads .. " " .. blacks, "0 1", "black, nothing loaded")
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end)

-- a draw-mode mod with one screen playing a 1-frame video with sound
local function tvWithSound(game)
    local Format = ATMOPLAY.Format
    local lines = { "env_obj 1", "    shape box", "    flag 8", "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    for _, line in ipairs({ "env_obj screen", "   collide 1 1", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip" }) do
        lines[#lines + 1] = Format.ATMO_PREFIX .. line
    end
    for _, line in ipairs({ "#atmovideo 2 name=clip fps=10 frames=1 per=4 x", "#vf", "#v abc", "#va", "#v def",
        "#atmovideo end" }) do
        lines[#lines + 1] = line
    end
    game.files["../data/mod/tv.tbm"] = table.concat(lines, "\n")
end

---Runs fn with the video's engine calls stubbed: ctx.commands (run_cmd), ctx.drawn (textured screen draws)
local function withVideoStubs(fn)
    local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m", "get_camera_info" }
    local saved, ctx = {}, { commands = {}, drawn = 0 }
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen, realClock = io.open, os.clock_real
    os.clock_real = function() return 1 end
    io.open = function(path, mode)
        if mode ~= "wb" then return path:match("readme%.txt$") and { close = function() end } or nil end
        return { write = function() end, close = function() end }
    end
    local n = 0
    load_texture = function() n = n + 1 return n end
    unload_texture, set_color, get_camera_info = function() end, function() end, nil
    run_cmd = function(c) ctx.commands[#ctx.commands + 1] = c end
    draw_box_m = function(_, _, _, _, _, _, _, texture) if texture then ctx.drawn = ctx.drawn + 1 end end
    local ok, err = pcall(fn, ctx)
    io.open, os.clock_real = realOpen, realClock
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end

run("video: another atmo replacing ours stops the screens, the video and its sound", function(game)
    tvWithSound(game)
    withVideoStubs(function(ctx)
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        game.fire("draw3d")
        T.ok(ctx.drawn > 0, "playing")
        Atmospheres.LoadAtmo("night.atmo")
        ctx.drawn = 0
        game.fire("draw3d")
        T.eq(Runtime.state.loaded.video, nil, "the video closed")
        T.eq(ctx.drawn, 0, "no screens drawn")
        T.eq(ctx.commands[#ctx.commands], "music stop", "its sound stopped")
        Runtime.quit()
    end)
end)

run("video: MGE opening stops ours and its sound", function(game)
    tvWithSound(game)
    withVideoStubs(function(ctx)
        local Runtime = startRuntime()
        game.lm("tv.tbm")
        local savedMGE = rawget(_G, "MGE")
        MGE = { running = true }
        local ok, err = pcall(function()
            game.lm("mge-work.tbm")
            game.fire("draw3d")
            T.eq(Runtime.state.loaded and Runtime.state.loaded.video, nil, "the video closed")
            T.eq(ctx.commands[#ctx.commands], "music stop", "its sound stopped")
        end)
        MGE = savedMGE
        Runtime.quit()
        assert(ok, err)
    end)
end)

run("video timing (dev): quitting removes its hook and the measuring", function(game)
    local clockWas = os.clock_real
    os.clock_real = os.clock_real or os.clock
    local Runtime = startRuntime(true)
    ATMOPLAY.DebugLog.command("atmoplay video")
    T.ok(game.hooks["draw2d/atmoplay_video_time"] ~= nil, "on")
    Runtime.quit()
    T.eq(game.hooks["draw2d/atmoplay_video_time"], nil, "hook gone")
    T.eq(ATMOPLAY.Video.measure, nil, "not measuring")
    os.clock_real = clockWas
end)

run("playable to playable: the next atmo loads over ours, the player's isn't loaded in between", function(game)
    game.files["../data/mod/arena2.tbm"] = game.files["../data/mod/arena.tbm"] .. "\n"
    local Runtime = startRuntime()
    game.lm("arena.tbm")
    local before = #game.loads
    game.lm("arena2.tbm")
    local between = {}
    for i = before + 1, #game.loads do between[#between + 1] = game.loads[i] end
    T.eq(table.concat(between, ","), "Atmo Play.atmo", "only ours again")
    T.ok(Runtime.state.drawnByUs, "drawn by us")
    game.lm("plain.tbm")
    T.eq(game.loads[#game.loads], "sunset.atmo", "a plain mod: the player's back")
    Runtime.quit()
end)

run("a video mod read by bytes: the text outside the blocks read once, the mod and its video load", function(game)
    tvWithSound(game)
    local text = game.files["../data/mod/tv.tbm"]
    withVideoStubs(function()
        local stubbed, reads = io.open, 0
        io.open = function(path, mode, root)
            if path == "data/mod/tv.tbm" then
                local at = 0
                return {
                    seek = function(_, whence, offset)
                        at = whence == "end" and #text or (offset or 0)
                        return at
                    end,
                    read = function(_, n)
                        reads = reads + 1
                        local bytes = text:sub(at + 1, at + n)
                        at = at + #bytes
                        return bytes ~= "" and bytes or nil
                    end,
                    close = function() end,
                }
            end
            return stubbed(path, mode, root)
        end
        local ok, err = pcall(function()
            local Runtime = startRuntime()
            game.lm("tv.tbm")
            local loaded = Runtime.state.loaded
            T.ok(loaded and loaded.screens and loaded.screens[1] ~= nil, "its screen")
            T.ok(loaded and loaded.video ~= nil, "its video plays")
            T.ok(Runtime.state.signature ~= nil, "a signature to compare the next fight with")
            Runtime.quit()
        end)
        io.open = stubbed
        assert(ok, err)
    end)
end)

run("atmo statics' events: collider, drawn shape and pool objects follow; a replay without its log: file places", function(game)
    local atmo = { "env_obj floor", "    shape box", "    pos 0 0 -0.5", "    sides 20 20 1",
        "env_obj door", "    shape box", "    pos 1 0 1", "    sides 1 1 2", "    events 3 move 0 0 2" }
    local lines, stats = Builder.build({}, atmo, { maxId = 56 })
    T.ok(lines ~= nil and stats.log ~= nil, "built with a fire log")
    game.files["../data/mod/door.tbm"] = table.concat(lines, "\n")
    for _, line in ipairs(lines) do
        local id = line:match("^env_obj (%d+)$")
        if id then game.objects[tonumber(id) - 1] = true end
    end
    local Runtime = startRuntime()
    game.lm("door.tbm")
    local loaded = Runtime.state.loaded
    local set = loaded and loaded.events
    T.ok(set ~= nil and set.log == stats.log - 1, "the mod's set on the log object")
    local door = set and set.objects[1]
    T.ok(door ~= nil and door.collider ~= nil and door.collider.moves == true, "its collider, marked as moving")
    T.ok(door ~= nil and door.state.item ~= nil and door.state.item.prop == door.state, "drawn as a mover")
    local calls = game.play(5, false, 1)
    T.eq(door and door.collider.pos[3], 3, "moved by its event at frame 3")
    local followed = false
    for _, call in ipairs(calls) do
        if call:match("^pos %d+ 1%.000 0%.000 3%.000$") then followed = true end
    end
    T.ok(followed, "its pool object followed: " .. table.concat(calls, ", "))
    game.replay = 1
    game.fire("pre_draw")
    T.eq(door and door.collider.pos[3], 1, "a replay whose log reads nothing: the file's place")
end)
