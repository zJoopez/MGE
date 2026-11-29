-- Dev stress run (docs/atmo-video-plan.md): loads each test mod, plays its video and measures 10 s, by itself.
-- /ls mgeDev/tools/video_stress.lua   (MGE closed; it restarts Atmo Play). /vstress quit stops.
-- Results: chat and data/script/video_stress.log. Mods in data/mod/mge_tests/

if VIDEO_STRESS then pcall(VIDEO_STRESS.quit) end

local HOOKS, LOG = "mge_video_stress", "video_stress.log"
local SETTLE, WARM, MEASURE = 2, 1, 10 -- seconds: after /lm, after Play, measured
local MODS = { "video_load-video", "stress_base_dir", "stress_bad360_mod", "stress_bad360_dir", "stress_bad360x30_mod",
    "stress_bad360x30_dir", "stress_color360_mod", "stress_color360_dir", "stress_bad720_mod", "stress_bad720_dir",
    "stress_color720_mod", "stress_color720_dir" }
local clock = os.clock_real
remove_hooks(HOOKS)

local out = {}
local function say(fmt, ...)
    local text = string.format(fmt, ...)
    echo("^04[video stress] ^07" .. text)
    out[#out + 1] = text
    local file = io.open(LOG, "w")
    if file then
        file:write(table.concat(out, "\n"), "\n")
        file:close()
    end
end

if MGE and MGE.running then
    echo("^04[video stress] ^07close MGE first")
    return
end
dofile("mgeDev/atmoplay.lua") -- the current code
if not ATMOPLAY then return end

local run = { at = 1, phase = "load", since = clock() }

local function part() return { sum = 0, max = 0 } end
local function add(p, ms) p.sum, p.max = p.sum + ms, math.max(p.max, ms) end

local function quit()
    remove_hooks(HOOKS)
    if ATMOPLAY then
        ATMOPLAY.Video.measure = nil
        if ATMOPLAY.Runtime.videoState() then ATMOPLAY.Runtime.setVideo("stopped") end
    end
    VIDEO_STRESS = nil
end
VIDEO_STRESS = { quit = quit }

local function following()
    run.at, run.phase, run.since = run.at + 1, "load", clock()
    if not MODS[run.at] then
        say("done")
        quit()
    end
end

local function report(seconds)
    local video = ATMOPLAY.Runtime.state.loaded.video
    local n = math.max(run.shown, 1)
    local function ms(p) return string.format("%.2f (%.1f)", p.sum / n, p.max) end
    say("%s: game %.0f fps (worst frame %.0f ms); %d of %d textures; ms avg (worst): read %s, write %s, load %s",
        MODS[run.at], run.frames / seconds, run.worst, run.shown, math.floor(seconds * video.players[1].source.fps / video.players[1].source.per + 0.5),
        ms(run.read), ms(run.write), ms(run.load))
end

local function step()
    local now, name, Runtime = clock(), MODS[run.at], ATMOPLAY.Runtime
    if run.phase == "load" then
        say("%s: loading", name) -- in the log should the game crash
        run.phase, run.since = "settle", now
        run_cmd("lm mge_tests/" .. name .. ".tbm")
        run.since = clock()
    elseif run.phase == "settle" and now - run.since >= SETTLE then
        local loaded = Runtime.state.loaded
        if not (loaded and loaded.video and loaded.name == name) then
            say("%s: no video loaded, skipped", name)
            return following()
        end
        Runtime.setVideoLoop(true)
        Runtime.setVideo("playing")
        run.phase, run.since = "warm", clock()
    elseif run.phase == "warm" and now - run.since >= WARM then
        run.phase, run.since, run.last, run.frames, run.worst, run.shown = "measure", now, nil, 0, 0, 0
        run.read, run.write, run.load = part(), part(), part()
        ATMOPLAY.Video.measure = function(readMs, writeMs, loadMs)
            run.shown = run.shown + 1
            add(run.read, readMs)
            add(run.write, writeMs)
            add(run.load, loadMs)
        end
    elseif run.phase == "measure" then
        if run.last then
            run.frames = run.frames + 1
            run.worst = math.max(run.worst, (now - run.last) * 1000)
        end
        run.last = now
        if now - run.since >= MEASURE then
            ATMOPLAY.Video.measure = nil
            report(now - run.since)
            Runtime.setVideo("stopped")
            following()
        end
    end
end

add_hook("draw2d", HOOKS, function()
    local ok, err = pcall(step)
    if not ok then
        say("stopped: %s", tostring(err))
        quit()
    end
end)

add_hook("command", HOOKS, function(text)
    local word, rest = tostring(text or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if word ~= "vstress" then return end
    if rest == "quit" then
        quit()
        echo("^04[video stress] ^07stopped")
    end
    return 1
end)

say("%d mods, about %d s; just watch", #MODS, #MODS * (SETTLE + WARM + MEASURE))
