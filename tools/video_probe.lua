-- Dev probe for docs/atmo-video-plan.md (not shipped). Test frames in data/script/videoprobe/.
-- /ls mgeDev/tools/video_probe.lua   brightness view: turned boxes, as is (top) and set_color x4 (bottom)
-- /vprobe sound   video with the game's music player (a beep each second); /vprobe pause toggles, stop ends
-- /vprobe marker  a padded marker on the screen; /vprobe uv: how box faces map a texture
-- /vprobe play    no screen, then each padded frame set for 8 s (fps and load cost of each)
-- /vprobe marker | bench | quit. Results also go to data/script/videoprobe.log

if VIDEO_PROBE then pcall(VIDEO_PROBE.quit) end

local HOOKS, LOG, DIR = "mge_video_probe", "videoprobe.log", "videoprobe/"
local FPS, SECONDS = 15, 8
local SETS = { -- name, frames
    { "fitraw", 100 }, { "fitrle", 100 }, -- 256x144 in the top left of 320x576 (row bytes must divide by 4)
}
local SCREEN = { pos = { 0, 5, 3 }, size = { 6.4, 0.2, 3.6 } }
local clock = os.clock_real
remove_hooks(HOOKS)

local out = {}
local function say(fmt, ...)
    local text = string.format(fmt, ...)
    echo("^04[video probe] ^07" .. text)
    out[#out + 1] = text
    local file = io.open(LOG, "w")
    if file then
        file:write(table.concat(out, "\n"), "\n")
        file:close()
    end
end

local held = {} -- every texture loaded and not yet unloaded: id -> true
local function load(name)
    local id = load_texture(DIR .. name .. ".tga")
    if id and id >= 0 then held[id] = true end
    return id or -1
end
local function unload(id)
    if id and held[id] then
        unload_texture(id)
        held[id] = nil
    end
end
local function unloadAll()
    for id in pairs(held) do unload_texture(id) end
    held = {}
end
local function frameName(set, i) return string.format("%s_%03d", set, i) end

---------------------------------------------------------------------------------------------------- bench

-- each step runs in its own drawn frame
local steps = {}

local function benchSet(set, count, pass)
    local loadSum, loadMax, freeSum, failed, ids = 0, 0, 0, 0, {}
    for i = 1, count do
        local t = clock()
        local id = load(frameName(set, i))
        local t2 = clock()
        unload(id)
        local t3 = clock()
        local ms = (t2 - t) * 1000
        loadSum, loadMax, freeSum = loadSum + ms, math.max(loadMax, ms), freeSum + (t3 - t2) * 1000
        if id < 0 then failed = failed + 1 else ids[id] = true end
    end
    local distinct = 0
    for _ in pairs(ids) do distinct = distinct + 1 end
    say("%s pass %d: load %.2f ms (max %.2f), unload %.3f ms, failed %d/%d, ids used %d", set, pass,
        loadSum / count, loadMax, freeSum / count, failed, count, distinct)
end

local function slotTest()
    local a, b = load(frameName("raw256", 1)), load(frameName("raw256", 1))
    say("same file twice: ids %d, %d", a, b)
    unloadAll()
    local ids, first, last = 0, nil, nil
    for i = 1, 100 do
        local id = load(frameName("raw256", i))
        if id < 0 then break end
        ids, first, last = ids + 1, first or id, id
        if id > 245 then break end -- leave the game some slots
    end
    say("held at once: %d textures, ids %s .. %s", ids, tostring(first), tostring(last))
    unloadAll()
    local again = load(frameName("raw256", 1))
    say("after unloading all, next id %d (first was %s)", again, tostring(first))
    unload(again)
end

local function queueBench()
    say("bench (TORIBASH %s)", tostring(TORIBASH_VERSION))
    for _, s in ipairs(SETS) do
        for pass = 1, 2 do
            steps[#steps + 1] = function() benchSet(s[1], 30, pass) end
        end
    end
    steps[#steps + 1] = slotTest
    local cycled, worst = 0, 0
    for _ = 1, 12 do
        steps[#steps + 1] = function()
            for _ = 1, 50 do
                local id = load(frameName("raw256", cycled % 100 + 1))
                unload(id)
                cycled, worst = cycled + 1, math.max(worst, id)
                if id < 0 then worst = 9999 end
            end
            if cycled == 600 then say("600 load / unload cycles: highest id %d (9999: a load failed)", worst) end
        end
    end
end

---------------------------------------------------------------------------------------------------- screen

local screen = nil -- texture on the box and the left quad
local second = nil -- the marker's second quad (32-bit RLE)
local play = nil
local uv = nil -- the UV view's texture

-- each box is thin towards the camera's axis (y), built with a different pair of faces showing
local UV_BOXES = {
    { "A: y face", x = -6, size = { 3.2, 0.2, 1.8 }, rot = { 0, 0, 0 } },
    { "B: z face", x = -2, size = { 3.2, 1.8, 0.2 }, rot = { 90, 0, 0 } },
    { "C: x face", x = 2, size = { 0.2, 3.2, 1.8 }, rot = { 0, 0, 90 } },
    { "D: z face, half", x = 5.5, size = { 1.6, 0.9, 0.2 }, rot = { 90, 0, 0 } },
}

local FLAT = { 3.2, 0.2, 1.8 }
-- the same four turns: top row as is, bottom row with set_color boosted
local LIGHT_BOXES = {}
for i, turn in ipairs({ { "yaw -45", 0, -45 }, { "yaw 45", 0, 45 }, { "up 45", -45, 0 }, { "down 45", 45, 0 } }) do
    for _, row in ipairs({ { z = 5, boost = 1 }, { z = 2.4, boost = 4 } }) do
        LIGHT_BOXES[#LIGHT_BOXES + 1] = { turn[1] .. " x" .. row.boost, x = -5.4 + 3.6 * (i - 1), z = row.z,
            boost = row.boost, rot = { turn[2], 0, turn[3] } }
    end
end

local function showUv()
    play, screen, second = nil, nil, nil
    unloadAll()
    local id = load("calib")
    if id >= 0 then set_texture_wrapmode(id, TEXTURE_WRAP.REPEAT) end
    uv = { tex = id, ref = id, w = 256, h = 256, boxes = UV_BOXES }
    say("UV view, id %d: screenshot the four boxes from straight in front (and the back if it differs)", id)
end

local function showLight()
    play, screen, second = nil, nil, nil
    unloadAll()
    uv = { tex = load("lum"), ref = load("lumref"), w = 384, h = 216, boxes = LIGHT_BOXES }
    say("brightness view, ids %d %d: screenshot from the front with the 2D square, then from another side",
        uv.tex, uv.ref)
end

local function showMarker()
    play, uv = nil, nil
    unloadAll()
    screen, second = load("fitmarker"), nil
    say("marker id %d. The box front should show it whole: no magenta, yellow corner complete", screen)
end

-- 90 frames (6 s, testsrc2's clock) against custom/videoprobe/beep.ogg (higher beep at each loop start)
local av = nil
local MUSIC = "custom/videoprobe/beep.ogg"

local function stopSound()
    if not av then return end
    av = nil
    run_cmd("music stop")
end

local function startSound()
    stopSound()
    play, screen, second, uv = nil, nil, nil, nil
    unloadAll()
    run_cmd("music play " .. MUSIC)
    av = { start = clock(), shown = -1, old = {} }
    say("sound: do the beeps land when the screen's clock changes second? /vprobe pause, stop")
end

local function togglePause()
    if not av then return end
    if av.pausedAt then
        run_cmd("music resume")
        av.start, av.pausedAt = av.start + (clock() - av.pausedAt), nil
    else
        run_cmd("music pause")
        av.pausedAt = clock()
    end
end

local function stepSound()
    local index = math.floor(((av.pausedAt or clock()) - av.start) * FPS) % 90 + 1
    if index == av.shown then return end
    local id = load(frameName("fitraw", index))
    if #av.old >= 2 then unload(table.remove(av.old, 1)) end
    if id >= 0 then
        if screen then av.old[#av.old + 1] = screen end
        screen = id
    end
    av.shown = index
end

local function startStage(stage)
    unloadAll()
    screen, second, uv = nil, nil, nil
    play = { stage = stage, start = clock(), frames = 0, frameMax = 0, last = nil, shown = -1, old = {},
        loads = 0, loadSum = 0, loadMax = 0 }
end

local function endStage()
    local p = play
    local set = SETS[p.stage]
    local secs = clock() - p.start
    say("%s: %.0f fps (worst frame %.1f ms), %d loads, %.2f ms each (max %.2f)", set and set[1] or "no screen",
        p.frames / secs, p.frameMax, p.loads, p.loads > 0 and p.loadSum / p.loads or 0, p.loadMax)
    if SETS[p.stage + 1] then
        startStage(p.stage + 1)
    else
        say("playback done")
        showMarker()
    end
end

local function stepPlayback()
    local p = play
    local now = clock()
    if p.last then
        p.frames = p.frames + 1
        p.frameMax = math.max(p.frameMax, (now - p.last) * 1000)
    else
        p.start = now
    end
    p.last = now
    if now - p.start >= (p.stage == 0 and 3 or SECONDS) then return endStage() end
    local set = SETS[p.stage]
    if not set then return end
    local index = math.floor((now - p.start) * FPS) % set[2] + 1
    if index == p.shown then return end
    local t = clock()
    local id = load(frameName(set[1], index))
    -- two frames back: the last ones may still be queued for drawing
    if #p.old >= 2 then unload(table.remove(p.old, 1)) end
    local ms = (clock() - t) * 1000
    p.loads, p.loadSum, p.loadMax = p.loads + 1, p.loadSum + ms, math.max(p.loadMax, ms)
    if id >= 0 then
        if screen then p.old[#p.old + 1] = screen end
        screen = id
    end
    p.shown = index
end

add_hook("draw3d", HOOKS, function()
    if play then stepPlayback() end
    if av then stepSound() end
    if uv then
        for _, box in ipairs(uv.boxes) do
            local b, size, rot = box.boost or 1, box.size or FLAT, box.rot or { 0, 0, 0 }
            set_color(b, b, b, 1)
            draw_box(box.x, 5, box.z or 3, size[1], size[2], size[3], rot[1], rot[2], rot[3], uv.tex)
        end
    end
    if not screen then return end
    local s, z = SCREEN.pos, SCREEN.size
    set_color(4, 4, 4, 1) -- the lit face is capped at the image's own colors
    draw_box(s[1], s[2], s[3], z[1], z[2], z[3], 0, 0, 0, screen)
end)

add_hook("draw2d", HOOKS, function()
    if steps[1] then
        local ok, err = pcall(table.remove(steps, 1))
        if not ok then say("step failed: %s", tostring(err)) end
        if not steps[1] then
            showMarker()
            say("bench done. Screenshot the box from the front, then /vprobe play")
        end
        return
    end
    if uv then
        set_color(1, 1, 1, 1)
        draw_quad(20, 220, uv.w, uv.h, uv.ref)
        for _, box in ipairs(uv.boxes) do
            local x, y, z = get_screen_pos(box.x, 5, (box.z or 3) + 1.2)
            if x and z == 0 then
                set_color(0, 0, 0, 1)
                draw_text(box[1], x - 50, y)
            end
        end
    end
    if not screen then return end
    set_color(1, 1, 1, 1)
    draw_quad(20, 220, 384, 216, screen)
    if second then draw_quad(20, 450, 384, 216, second) end
end)

local function quit()
    stopSound()
    remove_hooks(HOOKS)
    unloadAll()
    VIDEO_PROBE = nil
end
VIDEO_PROBE = { quit = quit }

add_hook("command", HOOKS, function(text)
    local word, rest = tostring(text or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if word ~= "vprobe" then return end
    if rest == "quit" then
        quit()
        echo("^04[video probe] ^07stopped")
    elseif steps[1] then
        say("bench still running")
    elseif rest == "sound" then
        startSound()
    elseif rest == "pause" then
        togglePause()
    elseif rest == "stop" then
        stopSound()
    elseif rest == "play" then
        stopSound()
        say("playback, about %d s", 3 + SECONDS * #SETS)
        startStage(0)
    elseif rest == "marker" then
        stopSound()
        showMarker()
    elseif rest == "bench" then
        play, screen, second, uv = nil, nil, nil, nil
        unloadAll()
        queueBench()
    elseif rest == "uv" then
        showUv()
    elseif rest == "light" then
        showLight()
    else
        say("/vprobe sound | pause | stop | light | uv | play | marker | bench | quit")
    end
    return 1
end)

showLight()
