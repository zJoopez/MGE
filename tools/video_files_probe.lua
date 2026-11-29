-- Dev probe for docs/atmo-video-plan.md (not shipped): can a script write textures / audio, and what formats
-- load. Test files in data/script/videoprobe/ and Toribash/custom/videoprobe/.
-- /ls mgeDev/tools/video_files_probe.lua    if the game crashes, load it again: that step is skipped
-- /vfprobe ogg1 | ogg2 | stop | quit        results: data/script/videofiles.log

if VIDEO_FILES_PROBE then pcall(VIDEO_FILES_PROBE.quit) end

local HOOKS, LOG, DIR = "mge_video_files_probe", "videofiles.log", "videoprobe/"
local STATE = DIR .. "files_state.txt"
local clock = os.clock_real
remove_hooks(HOOKS)

local function readFile(path, root)
    local file = io.open(path, "rb", root)
    if not file then return nil end
    local data = file:read("*a")
    file:close()
    return data
end

local function writeFile(path, data, root)
    local file, err = io.open(path, "wb", root)
    if not file then return false, tostring(err) end
    file:write(data)
    file:close()
    return true
end

local out = {}
local function say(fmt, ...)
    local text = string.format(fmt, ...)
    echo("^04[files probe] ^07" .. text)
    out[#out + 1] = text
    writeFile(LOG, table.concat(out, "\n") .. "\n")
end

-- steps that crashed the game are remembered and skipped
local skips = {}
for word, name in (readFile(STATE) or ""):gmatch("(%a+) ([%w_]+)") do
    skips[name] = true
    if word == "doing" then say("%s crashed the game last time: skipped", name) end
end
local function saveState(doing)
    local lines = {}
    for name in pairs(skips) do lines[#lines + 1] = "skip " .. name end
    if doing then lines[#lines + 1] = "doing " .. doing end
    writeFile(STATE, table.concat(lines, "\n") .. "\n")
end

local tiles = {} -- { caption, id }, drawn as 2D squares
local held = {}
local function load(path)
    local id = load_texture(path)
    if id and id >= 0 then held[id] = true end
    return id or -1
end
local function unload(id)
    if held[id] then
        unload_texture(id)
        held[id] = nil
    end
end
local function show(caption, id)
    tiles[#tiles + 1] = { string.format("%s (id %d)", caption, id), id }
end

---------------------------------------------------------------------------------------------------- steps

local steps = {}
local function step(name, fn)
    if not skips[name] then steps[#steps + 1] = { name, fn } end
end

local outId = -1

step("write_copy", function()
    local data = readFile(DIR .. "marker24.tga")
    local ok, err = writeFile(DIR .. "out.tga", data)
    if not ok then return say("write: failed, %s", err) end
    local back = readFile(DIR .. "out.tga")
    outId = load(DIR .. "out.tga")
    say("write: %d bytes, read back %s, load id %d", #data, back == data and "identical" or "DIFFERENT", outId)
    show("1 written copy: marker", outId)
end)

step("overwrite_held", function()
    writeFile(DIR .. "out.tga", readFile(DIR .. "lumref.tga"))
    local id = load(DIR .. "out.tga")
    say("overwrite while loaded: new id %d, old %d", id, outId)
    show("2 overwritten, still loaded", id)
end)

step("overwrite_unloaded", function()
    for i = #tiles, 1, -1 do
        if tiles[i][1]:match("^2") then unload(tiles[i][2]) table.remove(tiles, i) end
    end
    unload(outId) -- tile 1 goes too
    for i = #tiles, 1, -1 do
        if tiles[i][1]:match("^1") then table.remove(tiles, i) end
    end
    writeFile(DIR .. "out.tga", readFile(DIR .. "lumref.tga"))
    local id = load(DIR .. "out.tga")
    say("overwrite after unload: id %d (should show color bars)", id)
    show("3 same name again: bars", id)
end)

-- a 256x144 run-length TGA built in Lua: a white disc on black (what a silhouette video would need)
local function discTga(cx)
    local parts = { string.char(0, 0, 10, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 144, 0, 24, 32) }
    local function run(n, v)
        while n > 0 do
            local k = math.min(n, 128)
            parts[#parts + 1] = string.char(127 + k, v, v, v)
            n = n - k
        end
    end
    for y = 0, 143 do
        local dy = y - 72
        local half = dy * dy < 3600 and math.floor(math.sqrt(3600 - dy * dy)) or 0
        local a, b = math.max(0, cx - half), math.min(256, cx + half)
        run(a, 0)
        run(b - a, 255)
        run(256 - b, 0)
    end
    return table.concat(parts)
end

step("lua_tga", function()
    local id, build, write, loading, size = -1, 0, 0, 0, 0
    for i = 1, 30 do
        unload(id)
        local t = clock()
        local data = discTga(40 + i * 5)
        local t2 = clock()
        writeFile(DIR .. "gen.tga", data)
        local t3 = clock()
        id = load(DIR .. "gen.tga")
        build, write, loading = build + t2 - t, write + t3 - t2, loading + clock() - t3
        size = #data
    end
    say("Lua-made RLE TGA, %d bytes, 30 times: build %.2f ms, write %.2f ms, load %.2f ms, id %d", size,
        build / 30 * 1000, write / 30 * 1000, loading / 30 * 1000, id)
    show("4 made in Lua: disc right", id)
end)

step("truncate", function()
    writeFile(DIR .. "gen.tga", "")
    say("truncate: gen.tga is now %d bytes", #(readFile(DIR .. "gen.tga") or "?"))
end)

step("custom_load", function()
    local id = load("../../custom/videoprobe/marker.tga")
    say("load from custom/: id %d", id)
    show("5 from custom/", id)
end)

step("write_audio", function()
    local data = readFile("custom/videoprobe/beep.ogg", true)
    if not data then return say("audio: beep.ogg not found") end
    local a = writeFile(DIR .. "copy.ogg", data)
    local b = writeFile("custom/videoprobe/copy.ogg", data, true)
    say("audio copies: data/script %s (%s), custom %s (%s)", tostring(a),
        readFile(DIR .. "copy.ogg") == data and "identical" or "differs", tostring(b),
        readFile("custom/videoprobe/copy.ogg", true) == data and "identical" or "differs")
end)

local formats = {
    { "gray8_tga", "6 gray 8-bit TGA", "gray8.tga" },
    { "pal8_tga", "7 palette TGA", "pal8.tga" },
    { "png_rgb", "8 PNG", "rgb.png" },
    { "png_pal", "9 palette PNG", "pal.png" },
    { "png_gray", "10 gray PNG", "gray.png" },
}
local pngWorks = false
for _, f in ipairs(formats) do
    step(f[1], function()
        local id = load(DIR .. f[3])
        say("%s: id %d", f[3], id)
        if id >= 0 then
            show(f[2], id)
            if f[1] == "png_rgb" then pngWorks = true end
        end
    end)
end

step("speed", function()
    for _, ext in ipairs({ "tga", "png" }) do
        if ext == "tga" or pngWorks then
            local loading, size, failed = 0, 0, 0
            for i = 1, 30 do
                local path = string.format("%sspeed_%02d.%s", DIR, i, ext)
                size = size + #(readFile(path) or "")
                local t = clock()
                local id = load(path)
                loading = loading + clock() - t
                if id < 0 then failed = failed + 1 end
                unload(id)
            end
            say("detailed 256x144 %s: %.0f KB, load %.2f ms, failed %d/30", ext, size / 30 / 1024,
                loading / 30 * 1000, failed)
        end
    end
end)

---------------------------------------------------------------------------------------------------- hooks

local wait = 0
add_hook("draw2d", HOOKS, function()
    wait = wait + 1
    if steps[1] and wait >= 10 then
        wait = 0
        local s = table.remove(steps, 1)
        saveState(s[1])
        local ok, err = pcall(s[2])
        if not ok then say("%s failed: %s", s[1], tostring(err)) end
        saveState(nil)
        if not steps[1] then say("done. Screenshot the squares, then /vfprobe ogg1, ogg2 (do you hear beeps?)") end
    end
    for i, tile in ipairs(tiles) do
        local x, y = 20 + (i - 1) % 3 * 280, 200 + math.floor((i - 1) / 3) * 175
        set_color(1, 1, 1, 1)
        draw_quad(x, y + 20, 256, 144, tile[2])
        set_color(0, 0, 0, 1)
        draw_text(tile[1], x, y)
    end
end)

local function quit()
    remove_hooks(HOOKS)
    for id in pairs(held) do unload_texture(id) end
    held, tiles = {}, {}
    VIDEO_FILES_PROBE = nil
end
VIDEO_FILES_PROBE = { quit = quit }

add_hook("command", HOOKS, function(text)
    local word, rest = tostring(text or ""):match("^%s*(%S+)%s*(.-)%s*$")
    if word ~= "vfprobe" then return end
    if rest == "ogg1" then
        say("playing the copy in data/script")
        run_cmd("music play data/script/videoprobe/copy.ogg")
    elseif rest == "ogg2" then
        say("playing the copy in custom")
        run_cmd("music play custom/videoprobe/copy.ogg")
    elseif rest == "stop" then
        run_cmd("music stop")
    elseif rest == "quit" then
        quit()
        echo("^04[files probe] ^07stopped")
    else
        say("/vfprobe ogg1 | ogg2 | stop | quit")
    end
    return 1
end)
