-- atmoplay/video.lua: the mod's video block, base64, playback timing, texture slots and cleanup, against a fake
-- game; screens out of Drawer.split
local T = ...
local Video, Drawer, Format = ATMOPLAY.Video, ATMOPLAY.Drawer, ATMOPLAY.Format

local ESCAPE = { ["\0"] = "=0", ["\n"] = "=n", ["\r"] = "=r", ["\26"] = "=z", ["="] = "==" }
---"#v " lines as the converter writes them, a few bytes each
local function dataLines(lines, bytes)
    local text = bytes:gsub("[%z\n\r\26=]", ESCAPE)
    for i = 1, #text, 5 do lines[#lines + 1] = "#v " .. text:sub(i, i + 4) end
end

-- bytes that need escaping, and ones that look like markers
local FRAMES = { "first\0\255\26=", "second\r\n#vf\r\n!", "third\n#atmovideo end\n#va" }
local AUDIO = "OggS audio bytes"

local function block(eol)
    local lines = { "#atmovideo 2 name=clip fps=10 frames=3 frame=4x4 texture=4x16" }
    local function data(bytes) dataLines(lines, bytes) end
    for _, frame in ipairs(FRAMES) do
        lines[#lines + 1] = "#vf"
        data(frame)
    end
    lines[#lines + 1] = "#va"
    data(AUDIO)
    lines[#lines + 1] = "#atmovideo end"
    return table.concat(lines, eol) .. eol
end

---Runs fn with fake files, textures, music and clock
local function withGame(fn)
    local game = { files = {}, loaded = {}, textures = {}, commands = {}, now = 100, drawn = 0, next = 0 }
    local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local realOpen, realClock, realPath = io.open, os.clock_real, ATMOPLAY.scriptPath
    ATMOPLAY.scriptPath = "ap/"
    game.files["ap/video/readme.txt"] = "shipped"
    os.clock_real = function() return game.now end
    io.open = function(path, mode)
        if mode == "wb" then
            local parts = {}
            return { write = function(_, d) parts[#parts + 1] = d end,
                close = function() game.files[path] = table.concat(parts) end }
        end
        if not game.files[path] then return nil end
        return { read = function() return game.files[path] end, close = function() end }
    end
    -- as in game: a path still loaded gives the same texture
    load_texture = function(path)
        for id, p in pairs(game.loaded) do
            if p == path then return id end
        end
        game.next = game.next + 1
        game.loaded[game.next] = path
        game.textures[game.next] = game.files[path] or path
        return game.next
    end
    unload_texture = function(id)
        assert(game.loaded[id], "unloaded twice")
        game.loaded[id] = nil
    end
    run_cmd = function(c) game.commands[#game.commands + 1] = c end
    set_color = function() end
    draw_box_m = function(...)
        game.drawn = game.drawn + 1
        game.texture = select(8, ...)
    end
    local ok, err = pcall(fn, game)
    io.open, os.clock_real, ATMOPLAY.scriptPath = realOpen, realClock, realPath
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    assert(ok, err)
end

local function held(game)
    local n = 0
    for _ in pairs(game.loaded) do n = n + 1 end
    return n
end

T.test("video: every byte value survives the lines, LF and CRLF", function()
    local bytes = {}
    for i = 0, 255 do bytes[#bytes + 1] = string.char(i) end
    local data = table.concat(bytes) .. "==0=\r\n#v \n#vf"
    for _, eol in ipairs({ "\n", "\r\n" }) do
        local lines = {}
        dataLines(lines, data)
        T.eq(Video.decode(table.concat(lines, eol) .. (eol == "\r\n" and "\r" or "")), data)
    end
    T.eq(Video.index("#atmovideo 1 name=old fps=10\n#vf\n#v YWJj\n#atmovideo end", 1), nil, "the old format")
end)

T.test("video: the block comes out of the mod's text, LF and CRLF", function()
    for _, eol in ipairs({ "\n", "\r\n" }) do
        local mod = "gamerule" .. eol .. "#@ env_obj a" .. eol
        local rest, found = Format.extractVideos(mod .. block(eol) .. "after")
        T.eq(rest, mod .. "after")
        T.eq(found[1], block(eol))
        T.eq((Format.extractVideos(mod)), mod)
        local other = block(eol):gsub("name=clip", "name=two")
        rest, found = Format.extractVideos(mod .. block(eol) .. other .. "after" .. eol)
        T.eq(rest, mod .. "after" .. eol, "both out")
        T.eq(#found, 2)
        T.eq(found[2], other)
        local ranges = Format.videoRanges(block(eol) .. other)
        T.eq(ranges[1].name .. " " .. ranges[2].name, "clip two")
    end
    local rest, cut = Format.extractVideos("a\n#atmovideo 2 name=x\n#vf\n")
    T.eq(rest, "a\n")
    T.eq(#cut, 0)
end)

T.test("video: plays the mod's frames in real time, pauses, ends, cleans up", function()
    withGame(function(game)
        local video = assert(Video.new("clip", block("\r\n")))
        local screens = { { video = "clip", pos = { 0, 0, 0 }, size = { 1, 1, 1 } },
            { video = "other", pos = { 0, 0, 0 }, size = { 1, 1, 1 } } }
        local function frame()
            video:update()
            video:draw(screens)
            return game.textures[game.texture]
        end
        T.eq(frame(), FRAMES[1])
        T.eq(game.drawn, 1)
        video:play()
        T.eq(game.commands[1], "music play data/script/ap/video/clip.ogg")
        T.eq(game.files["ap/video/clip.ogg"], AUDIO)
        game.now = game.now + 0.15
        T.eq(frame(), FRAMES[2])
        video:pause()
        game.now = game.now + 5
        T.eq(frame(), FRAMES[2])
        video:play()
        game.now = game.now + 0.1
        T.eq(frame(), FRAMES[3])
        game.now = game.now + 0.1
        T.eq(video:update(), true)
        T.eq(video.state, "stopped")
        T.eq(table.concat(game.commands, "|", 2), "music pause|music resume|music stop")
        for _ = 1, 20 do -- many replays: the slots stay few and the shown frame right
            video:play()
            game.now = game.now + 0.05 -- mid-frame: on a boundary floating point decides
            for i = 1, 3 do
                T.eq(frame(), FRAMES[i])
                game.now = game.now + 0.1
            end
            video:stop()
        end
        assert(held(game) <= Video.SLOTS, "textures held: " .. held(game))
        video:close()
        T.eq(held(game), 0)
        for path, data in pairs(game.files) do
            if not path:match("readme") then T.eq(data, "", path) end
        end
    end)
end)

T.test("video: a folder in custom/ when the mod has none; bad names refused", function()
    withGame(function(game)
        game.files["custom/clip/info.txt"] = "atmovideo 1\r\nfps 10\r\nframes 2\r\naudio audio.ogg\r\n"
        local video = assert(Video.new("clip", nil))
        video:update()
        T.eq(game.loaded[video.texture], "../../custom/clip/f00001.png")
        video:play()
        T.eq(game.commands[1], "music play custom/clip/audio.ogg")
        for _ = 1, 8 do -- the same two paths over and over
            video:show(1)
            video:show(2)
            T.eq(game.loaded[video.texture], "../../custom/clip/f00002.png", "shown texture freed")
        end
        video:close()
        T.eq(held(game), 0)
        assert(not Video.new("../x", nil))
        assert(not Video.new("missing", nil))
    end)
end)

T.test("video: screens are left to video.lua by the drawer", function()
    local split = Drawer.split({ "env_obj screen", "shape box", "pos 0 6 3", "sides 6.4 0.2 4.8", "video clip",
        "env_obj wall", "shape box", "pos 1 0 1", "sides 1 1 1" })
    T.eq(#split.screens, 1)
    T.eq(split.screens[1].video, "clip")
    T.eq(split.screens[1].size[3], 4.8)
    T.eq(#split.items, 1)
    T.eq(#split.gameLines, 0)
end)

T.test("video: MGE's split leaves the block out, with and without a header", function()
    local own = { "env_obj 1", "    shape box" }
    for _, header in ipairs({ Format.headerLine({ mode = Format.DRAW_MODE }), false }) do
        local lines = { own[1], own[2] }
        if header then
            lines[#lines + 1] = header
            lines[#lines + 1] = "#@ env_obj screen"
        end
        for line in block("\n"):gmatch("[^\n]+") do lines[#lines + 1] = line end
        local split = Format.split(lines)
        T.eq(table.concat(split.lines, "|"), table.concat(own, "|"))
        T.eq(#split.atmo, header and 1 or 0)
    end
end)

T.test("video: looping starts the picture and the sound over", function()
    withGame(function(game)
        local video = assert(Video.new("clip", block("\n")))
        video.loop = true
        video:play()
        game.now = game.now + 0.35 -- past the 3 frames
        T.eq(video:update(), false)
        T.eq(video.state, "playing")
        T.eq(game.textures[video.texture], FRAMES[1])
        T.eq(game.commands[2], "music play data/script/ap/video/clip.ogg")
        game.now = game.now + 0.15
        video:update()
        T.eq(game.textures[video.texture], FRAMES[2])
        video:close()
    end)
end)

T.test("video: the write folder without ../ (MGE's copy of the modules)", function()
    withGame(function(game)
        ATMOPLAY.scriptPath = "mgeDev/mge/../atmoplay/"
        game.files["mgeDev/atmoplay/video/readme.txt"] = "shipped"
        T.eq(Video.new("clip", block("\n")).dir, "mgeDev/atmoplay/video/")
    end)
end)

T.test("video: nothing written without the write folder", function()
    withGame(function(game)
        game.files["ap/video/readme.txt"] = nil
        local video = assert(Video.new("clip", block("\n")))
        local ok, err = pcall(video.update, video)
        T.ok(not ok and tostring(err):find("missing", 1, true) ~= nil, tostring(err))
        T.eq(video:musicPath(), nil)
        T.eq(next(game.files), nil, "no file written")
    end)
end)

T.test("video: several videos play together, one heard, screens of one share its player", function()
    withGame(function(game)
        local two = block("\n"):gsub("name=clip", "name=two")
        local screens = { { video = "clip" }, { video = "two", sound = true, loop = true }, { video = "clip" },
            { video = "missing" } }
        local set, errors = Video.newSet(screens, { clip = block("\n"), two = two })
        T.eq(#set.players, 2)
        T.eq(#errors, 1, "the missing one")
        T.eq(set:loop(), nil, "they differ")
        local drawn = {}
        for i, s in ipairs(screens) do
            drawn[i] = { video = s.video, pos = { 0, 0, 0 }, size = { 1, 1, 1 } }
        end
        set:play()
        T.eq(table.concat(game.commands, "|"), "music play data/script/ap/video/two.ogg", "one sound")
        game.now = game.now + 0.15
        set:update()
        set:update() -- one video loads a drawn frame
        set:draw(drawn)
        T.eq(game.drawn, 3)
        T.ok(game.files["ap/video/clip_1.png"] ~= nil and game.files["ap/video/two_1.png"] ~= nil, "files by name")
        set:pause()
        T.eq(set:state(), "paused")
        set:play()
        T.eq(set:state(), "playing")
        game.now = game.now + 0.3 -- past the end: "two" loops, "clip" plays out
        T.eq(set:update(), false, "one still plays")
        T.eq(set.players[1].state, "stopped")
        T.eq(set.players[2].state, "playing")
        set:setLoop(false)
        T.eq(set:loop(), false)
        game.now = game.now + 1
        T.eq(set:update(), true)
        set:close()
        T.eq(held(game), 0)
    end)
end)

T.test("video: slice turns are the ones probed in game, also on a turned screen", function()
    local Mat3, Driver, Colliders = ATMOPLAY.Mat3, ATMOPLAY.Driver, ATMOPLAY.Colliders
    local rx, rz = Mat3.rotX(-math.rad(90)), Mat3.rotZ(math.rad(180))
    for _, rot in ipairs({ { 0, 0, 0 }, { 20, -35, 110 } }) do
        local frame = Colliders.frameOf(rot)
        local screen = { rot = Driver.matrixTB(frame), size = { 6, 1, 4 } }
        local want = { frame, Mat3.mul(frame, rx), Mat3.mul(frame, rz), Mat3.mul(frame, Mat3.mul(rz, rx)) }
        local sides = { "6 1 4", "6 4 1", "6 1 4", "6 4 1" }
        for strip = 1, 4 do
            local got, size = Video.slice(screen, strip)
            local expected = Driver.matrixTB(want[strip])
            for _, key in ipairs({ "r0", "r1", "r2", "r4", "r5", "r6", "r8", "r9", "r10" }) do
                T.near(got[key], expected[key], 1e-9, "strip " .. strip .. " " .. key)
            end
            T.eq(table.concat(size, " "), sides[strip])
        end
    end
end)

T.test("video: four frames a texture: one load for four, the box turned for each", function()
    withGame(function(game)
        local lines = { "#atmovideo 2 name=clip fps=10 frames=6 per=4 frame=4x4 texture=4x16" }
        for _, texture in ipairs({ "one", "two" }) do
            lines[#lines + 1] = "#vf"
            dataLines(lines, texture)
        end
        lines[#lines + 1] = "#atmovideo end"
        local video = assert(Video.new("clip", table.concat(lines, "\n")))
        T.eq(video.source.frames, 6, "video frames, not textures")
        local screen = { video = "clip", pos = { 0, 0, 0 }, size = { 6, 1, 4 },
            rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, 0 })) }
        local sides
        local backs = {}
        draw_box_m = function(px, py, pz, x, y, z, _, texture)
            if texture then
                sides, game.texture = x .. " " .. y .. " " .. z, texture
            else
                backs[#backs + 1] = { px, py, pz, y }
            end
        end
        video:play()
        game.now = game.now + 0.05
        local shown = {}
        for _ = 1, 6 do
            video:update()
            video:draw({ screen })
            shown[#shown + 1] = game.textures[game.texture] .. video.strip .. "/" .. sides
            game.now = game.now + 0.1
        end
        T.eq(table.concat(shown, ", "),
            "one1/6 1 4, one2/6 4 1, one3/6 1 4, one4/6 4 1, two1/6 1 4, two2/6 4 1")
        T.eq(game.next, 2, "two loads for six frames")
        T.eq(#backs, 6, "a black back each draw")
        local back = backs[1] -- behind (+y), covering the back half and just past it
        T.near(back[2], 0.255, 1e-9)
        T.near(back[2] + back[4] / 2, 0.51, 1e-9)
        T.near(back[2] - back[4] / 2, 0, 1e-9)
        T.eq(video:update(), true, "ends after the sixth")
        T.eq(video.strip, 1)
        video:close()
    end)
end)

T.test("video: a screen is seen from its front and on screen only", function()
    local turned = function(z)
        return { pos = { 0, 6, 3 }, size = { 6, 0.2, 4 },
            rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, z })) }
    end
    local radius
    local on = function(_, _, _, r) radius = r return true end
    T.ok(Video.isSeen(turned(0), { 0, -5, 3 }, on), "from -y")
    T.near(radius, math.sqrt(36 + 0.04 + 16) / 2, 1e-9)
    T.ok(not Video.isSeen(turned(0), { 0, 20, 3 }, on), "from behind")
    T.ok(Video.isSeen(turned(180), { 0, 20, 3 }, on), "turned around")
    T.ok(not Video.isSeen(turned(0), { 0, -5, 3 }, function() return false end), "off screen")
end)

T.test("video: unseen videos load nothing; one load a drawn frame, in turns", function()
    withGame(function(game)
        local two = block("\n"):gsub("name=clip", "name=two")
        local screens = { { video = "clip" }, { video = "two" } }
        local set = assert(Video.newSet(screens, { clip = block("\n"), two = two }))
        local clip, other = set.players[1], set.players[2]
        local seen = { clip = true, two = true }
        local function step()
            local before = game.next
            set:update(screens, function(s) return seen[s.video] end)
            return game.next - before
        end
        set:play()
        T.eq(step(), 1, "one a frame")
        T.eq(step(), 1)
        T.eq(step(), 0, "both have theirs")
        game.now = game.now + 0.15 -- both due their second
        T.eq(step(), 1)
        T.eq(step(), 1)
        T.eq(clip.loaded .. " " .. other.loaded, "2 2")
        seen.two = false
        game.now = game.now + 0.1
        T.eq(step(), 1, "only the seen one")
        T.eq(step(), 0)
        T.eq(other.loaded, 2, "kept its last")
        T.eq(other.state, "playing")
        seen.two = true
        T.eq(step(), 1, "caught up when seen")
        T.eq(other.loaded, 3)
        set:close()
        -- never seen: a first texture still, or the screen wouldn't be drawn at all
        set = assert(Video.newSet(screens, { clip = block("\n"), two = two }))
        seen.clip, seen.two = false, false
        T.eq(step() + step() + step(), 2)
        set:close()
        T.eq(held(game), 0)
    end)
end)

