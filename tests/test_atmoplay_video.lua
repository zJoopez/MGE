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
    local lines = { "#atmovideo 2 name=clip fps=40 frames=12 per=4 frame=4x4 texture=4x16" }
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
    local realOpen, realClock, realPath, folders = io.open, os.clock_real, ATMOPLAY.scriptPath, Video.FOLDERS
    ATMOPLAY.scriptPath = "ap/"
    Video.FOLDERS = nil -- the suite's MGE shares this module and gives it its own: Atmo Play's are tested here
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
        if not select(8, ...) then return end -- the black back
        game.drawn = game.drawn + 1
        game.texture = select(8, ...)
    end
    local ok, err = pcall(fn, game)
    io.open, os.clock_real, ATMOPLAY.scriptPath, Video.FOLDERS = realOpen, realClock, realPath, folders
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
    T.eq(Video.index("#atmovideo 2 name=old fps=10 frames=1 x\n#vf\n#v a\n#atmovideo end", 1), nil, "unpacked")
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

T.test("video: the picture's boost: x4 without shaders; with them 1 / its light along the shader's ambient dir", function()
    local saved = { rawget(_G, "get_option"), rawget(_G, "get_shader_option"), os.clock_real }
    local now = 100
    os.clock_real = function() return now end
    local shaders, dir = 0, { 0, 2, 2, 0 } -- default.inc's direction, not unit
    get_option = function(name) return name == "shaders" and shaders or 1 end
    get_shader_option = function(id) return id == 8 and dir or { 0, 0, 0, 0 } end
    -- pictures face -y: m's second column is the screen's back
    local facingLight = { r1 = 0, r5 = -1, r9 = 0 } -- faces +y: 0.71 along the light
    local sideOn = { r1 = 1, r5 = 0, r9 = 0 } -- faces -x
    local away = { r1 = 0, r5 = 1, r9 = 0 } -- faces -y
    local ok, err = pcall(function()
        T.eq(Video.boost(facingLight, Video.readLight()), Video.BOOST, "potato: capped, x4")
        shaders = 1
        local light = Video.readLight()
        T.near(light[2], math.sqrt(0.5), 1e-9, "unit")
        T.near(Video.boost(facingLight, light), 1 / (0.69 + 0.31 * math.sqrt(0.5)), 1e-9, "the probe's front: 0.91")
        T.near(Video.boost(sideOn, light), 1 / 0.69, 1e-9, "side-on (the dimmer screens)")
        T.near(Video.boost(away, light), 1 / 0.69, 1e-9, "facing away: as side-on")
        -- read at most once a second, again after a graphics reload
        now = now + 10
        T.ok(Video.currentLight() ~= nil, "shaders on")
        shaders = 0
        T.ok(Video.currentLight() ~= nil, "the same second: as read")
        now = now + 1
        T.eq(Video.currentLight(), nil, "a second later: read again")
        shaders = 1
        Video.forgetLight() -- Set:reloadTextures' on a graphics reload
        T.ok(Video.currentLight() ~= nil, "after a graphics reload: read again")
    end)
    get_option, get_shader_option, os.clock_real = saved[1], saved[2], saved[3]
    assert(ok, err)
end)

T.test("video: after a graphics reload (every loaded texture a new id) screens keep their own frames", function()
    withGame(function(game)
        local video = assert(Video.new("clip", block("\n")))
        local rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, 0 }))
        local screens = { { video = "clip", pos = { 0, 0, 0 }, size = { 1, 1, 1 }, rot = rot } }
        local function frame()
            video:update()
            video:draw(screens)
            return game.textures[game.texture]
        end
        T.eq(frame(), FRAMES[1])
        video:play()
        game.now = game.now + 0.15
        T.eq(frame(), FRAMES[2])
        -- the reload: the engine reads every loaded path again under new ids, in another order
        local paths = {}
        for _, path in pairs(game.loaded) do paths[#paths + 1] = path end
        table.sort(paths, function(a, b) return a > b end)
        local loaded, textures = {}, {}
        for i, path in ipairs(paths) do loaded[i], textures[i] = path, game.files[path] or path end
        game.loaded, game.textures, game.next = loaded, textures, #paths
        T.ok(#paths >= 2 and textures[video.texture] ~= FRAMES[2], "set up: the held id names another texture")
        video:reloadTextures()
        T.eq(frame(), FRAMES[2], "its own frame again")
        game.now = game.now + 0.1
        T.eq(frame(), FRAMES[3], "plays on")
        video:close()
        T.eq(held(game), 0, "every texture freed")
    end)
end)

T.test("video: objects in the way hide screens: rays to the picture's middle and corners against solid shapes", function()
    local Drawer = ATMOPLAY.Drawer
    local function rotZ(deg) return ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, deg })) end
    -- a 6.4 x 3.6 screen at y 6 facing -y; the eye in front of it
    local screen = { video = "clip", pos = { 0, 6, 3 }, size = { 6.4, 0.2, 3.6 }, rot = rotZ(0) }
    local eye = { 0, -10, 3 }
    local function walls(lines, level)
        local split = Drawer.split(T.lines(lines), nil, level)
        return Video.occludersOf(split.items)
    end
    local wall = walls([[
env_obj wall
   shape box
   pos 0 0 3
   sides 10 0.5 10]])
    T.eq(#wall, 1, "a wall is in the way")
    T.ok(Video.hidden(screen, eye, wall), "behind it: hidden")
    T.ok(not Video.hidden(screen, { 0, 3, 3 }, wall), "the eye past the wall: seen")
    local small = walls([[
env_obj small
   shape box
   pos 0 0 3
   sides 1 0.5 1]])
    T.eq(#small, 1, "any size counts")
    T.ok(Video.blocked(small, 0, -10, 3, 0, 5.85, 3), "a small box blocks the ray through it")
    T.ok(not Video.hidden(screen, eye, small), "its middle covered, corners not: seen")
    T.ok(Video.hidden(screen, eye, walls([[
env_obj pill
   shape cylinder
   pos 0 0 3
   rot 0 90 0
   sides 3 12 1]])), "a pill lying across hides it")
    T.ok(not Video.hidden(screen, eye, walls([[
env_obj pole
   shape cylinder
   pos 0 0 3
   sides 0.3 12 1]])), "a thin upright pole: corners seen")
    T.ok(Video.blocked(walls([[
env_obj pole
   shape cylinder
   pos 0 0 3
   sides 0.3 12 1]]), 0, -10, 3, 0, 5.85, 3), "but the middle ray hits it")
    T.ok(Video.hidden(screen, eye, walls([[
env_obj turned
   shape box
   pos 0 0 3
   rot 0 0 45
   sides 14 0.5 10]])), "a turned wall hides too")
    T.ok(Video.hidden(screen, eye, walls([[
env_obj ball
   shape sphere
   pos 0 -8 3
   sides 3 3 3]])), "a big sphere near the eye hides it")
    T.eq(#walls([[
env_obj glass
   shape box
   pos 0 0 3
   sides 10 0.5 10
   color 1 1 1 0.5]]), 0, "see-through: not in the way")
    local lowOnly = [[
env_obj lowonly
   shape box
   pos 0 0 3
   sides 10 0.5 10
   max_level 1]]
    T.eq(#walls(lowOnly, 1), 1, "drawn at this level: in the way")
    T.eq(#walls(lowOnly, 2), 0, "not drawn at this level: not loaded, not in the way")
    -- isSeen: facing and on screen first, the wall answer kept OCCLUSION_EVERY
    local function from(at) -- looking along +y from `at`
        return { eye = at, forward = { 0, 1, 0 }, right = { 1, 0, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
            m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    end
    local clockWas, now = os.clock_real, 10
    os.clock_real = function() return now end
    local ok, err = pcall(function()
        T.eq(Video.isSeen(screen, from(eye), wall), false, "behind the wall")
        T.eq(Video.isSeen(screen, from(eye), {}), true, "nothing in the way")
        T.eq(Video.isSeen(screen, from(eye), wall), false, "kept")
        screen.hiddenAt = nil
        T.eq(Video.isSeen(screen, from({ 0, 3, 3 }), wall), true, "past it: seen")
        now = now + 0.1
        T.eq(Video.isSeen(screen, from(eye), wall), true, "the same quarter second: as found")
        now = now + Video.OCCLUSION_EVERY
        T.eq(Video.isSeen(screen, from(eye), wall), false, "later: checked again")
    end)
    os.clock_real = clockWas
    assert(ok, err)
end)

T.test("video: whether a screen is seen is asked only when one of its video's textures is due", function()
    withGame(function(game)
        local set = assert(Video.newSet({ { video = "clip", pos = { 0, 0, 0 }, size = { 1, 1, 1 },
            rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, 0 })) } }, { clip = block("\n") }))
        local asked = 0
        local function isSeen() asked = asked + 1 return false end
        local screens = { { video = "clip" } }
        set:play()
        set:update(screens, isSeen)
        T.eq(asked, 1, "the first picture asks (its size)")
        T.ok(set.players[1].texture ~= nil, "and loads unseen")
        for _ = 1, 3 do
            game.now = game.now + 0.01
            set:update(screens, isSeen)
        end
        T.eq(asked, 1, "the same texture: not asked")
        game.now = game.now + 0.1 -- the second texture is due
        set:update(screens, isSeen)
        T.eq(asked, 2, "a texture due: asked")
        set:close()
    end)
end)

T.test("video: plays the mod's frames in real time, pauses, ends, cleans up", function()
    withGame(function(game)
        local video = assert(Video.new("clip", block("\r\n")))
        local rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, 0 }))
        local screens = { { video = "clip", pos = { 0, 0, 0 }, size = { 1, 1, 1 }, rot = rot },
            { video = "other", pos = { 0, 0, 0 }, size = { 1, 1, 1 }, rot = rot } }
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

T.test("video: a folder in MGE's assets/videos when the mod has none; bad names refused", function()
    withGame(function(game)
        game.files["ap/mge/assets/videos/clip/info.txt"] = "atmovideo 1\r\nfps 40\r\nframes 8\r\nper 4\r\naudio audio.ogg\r\n"
        local video = assert(Video.new("clip", nil))
        video:update()
        T.eq(game.loaded[video.texture], "ap/mge/assets/videos/clip/f00001.png")
        video:play()
        T.eq(game.commands[1], "music play data/script/ap/mge/assets/videos/clip/audio.ogg")
        for _ = 1, 8 do -- the same two textures over and over (four frames each)
            video:show(1)
            video:show(5)
            T.eq(game.loaded[video.texture], "ap/mge/assets/videos/clip/f00002.png", "shown texture freed")
        end
        video:close()
        T.eq(held(game), 0)
        assert(not Video.new("../x", nil))
        assert(not Video.new("missing", nil))
        game.files["ap/mge/assets/videos/old/info.txt"] = "atmovideo 1\nfps 10\nframes 2\n"
        local none, err = Video.new("old", nil)
        T.ok(not none and err:find("convert it again", 1, true) ~= nil, tostring(err))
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
        T.eq(set.players[2].loop, true, "the mod's loop")
        local drawn = {}
        for i, s in ipairs(screens) do
            drawn[i] = { video = s.video, pos = { 0, 0, 0 }, size = { 1, 1, 1 },
                rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, 0 })) }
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
        set.players[2].loop = false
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
            "one1/6 1e-005 4, one2/6 4 1e-005, one3/6 1e-005 4, one4/6 4 1e-005, two1/6 1e-005 4, two2/6 4 1e-005")
        T.eq(game.next, 2, "two loads for six frames")
        T.eq(#backs, 6, "a black body each draw")
        local back = backs[1] -- the rest of the box (1 deep), behind the picture's slab at the front (-y)
        T.near(back[2] - back[4] / 2, -0.5 + Video.RECESS, 1e-9, "starts RECESS behind the front")
        T.near(back[2] + back[4] / 2, 0.5, 1e-9)
        T.eq(video:update(), true, "ends after the sixth")
        T.eq(video.strip, 1)
        video:close()
    end)
end)

T.test("video: a screen is seen from its front with its picture in the view only", function()
    local turned = function(z)
        return { pos = { 0, 6, 3 }, size = { 6, 0.2, 4 },
            rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 0, z })) }
    end
    local function view(at, forward, right) -- a 1000 x 1000 screen, 90 degrees across
        return { eye = at, forward = forward, right = right, up = { 0, 0, 1 }, cx = 500, cy = 500, m11 = 500,
            m12 = 0, m21 = 0, m22 = -500, w = 1000, h = 1000 }
    end
    local along, back = view({ 0, -5, 3 }, { 0, 1, 0 }, { 1, 0, 0 }), view({ 0, 20, 3 }, { 0, -1, 0 }, { -1, 0, 0 })
    T.ok(Video.isSeen(turned(0), along), "from -y, looking at it")
    T.ok(not Video.isSeen(turned(0), back), "from behind")
    T.ok(Video.isSeen(turned(180), back), "turned around")
    T.ok(not Video.isSeen(turned(0), view({ 0, -5, 3 }, { 0, -1, 0 }, { -1, 0, 0 })), "looking away")
    T.ok(not Video.isSeen(turned(0), view({ 0, 4, 3 }, { 0, -1, 0 }, { -1, 0, 0 })),
        "close in front of it, looking away (a sphere round it counted this)")
    T.ok(not Video.isSeen(turned(0), view({ 0, -5, 3 }, { 1, 0, 0 }, { 0, -1, 0 })), "beside the view")
    T.ok(Video.isSeen(turned(0), view({ 0, 5.5, 3 }, { 1, 0, 0 }, { 0, -1, 0 })),
        "right in front, looking along it: half of it in view (cut at the eye)")
    T.ok(Video.isSeen(turned(0), view({ 2, 3, 3 }, { 0, 1, 0 }, { 1, 0, 0 })), "a corner in view")
    -- the picture's height on screen: 4 high, its front 10.9 ahead, 500 px a unit at depth 1
    local _, pixels = Video.isSeen(turned(0), along)
    T.near(pixels, 4 / 10.9 * 500, 1e-6, "height on screen")
    local _, nearer = Video.isSeen(turned(0), view({ 0, 0, 3 }, { 0, 1, 0 }, { 1, 0, 0 }))
    T.near(nearer, 4 / 5.9 * 500, 1e-6, "closer: taller")
    local sideways = { pos = { 0, 6, 3 }, size = { 6, 0.2, 4 },
        rot = ATMOPLAY.Driver.matrixTB(ATMOPLAY.Colliders.frameOf({ 0, 90, 0 })) }
    local _, turnedPixels = Video.isSeen(sideways, along)
    T.near(turnedPixels, pixels, 1e-6, "turned on its side: its width on screen in its shape")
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

T.test("video: videos yield while the game is slow, their own loading not counted", function()
    withGame(function(game)
        local video = Video
        local lines = { "#atmovideo 2 name=clip fps=40 frames=1600 per=4 x" }
        for i = 1, 400 do
            lines[#lines + 1] = "#vf"
            dataLines(lines, "f" .. i)
        end
        lines[#lines + 1] = "#atmovideo end"
        local set = assert(video.newSet({ { video = "clip" } }, { clip = table.concat(lines, "\n") }))
        local load, heavy = load_texture, 0
        load_texture = function(path)
            game.now = game.now + heavy
            return load(path)
        end
        set:play()
        ---Runs `seconds` of frames, `frame` s of game each: textures loaded
        local function run(frame, seconds)
            local before, till = game.next, game.now + seconds
            while game.now < till do
                set:update()
                game.now = game.now + frame
            end
            return game.next - before
        end
        T.ok(run(0.01, 3) >= 28, "every frame at 100 fps")
        T.ok(not set.slow)
        heavy = 0.03
        run(0.01, 3)
        T.ok(not set.slow, "the video's own loading doesn't count")
        heavy = 0
        run(1 / 60, 2)
        T.ok(not set.slow, "a 60 fps cap isn't slow")
        run(1 / 30, 3)
        T.ok(set.slow, "30 fps is")
        local loads = run(1 / 30, 4)
        T.ok(loads >= 6 and loads <= 9, "about two a second: " .. loads)
        T.eq(set.players[1].state, "playing")
        run(0.01, 3)
        T.ok(not set.slow, "recovers")
        T.ok(run(0.01, 2) >= 18)
        set:close()
        local saved, cap = rawget(_G, "get_option"), 0
        get_option = function() return cap end
        local ok, err = pcall(function()
            set = assert(video.newSet({ { video = "clip" } }, { clip = table.concat(lines, "\n") }))
            set:play()
            run(0.01, 2)
            cap = 30 -- toggled while it plays: the game's speed at it isn't slow
            run(1 / 30, 4)
            T.ok(not set.slow, "at the new cap")
            run(1 / 29, 3)
            T.ok(not set.slow, "a little under it neither")
            run(1 / 20, 3)
            T.ok(set.slow, "well under it")
            cap = 60
            run(1 / 59, 4)
            T.ok(not set.slow, "at a 60 cap")
        end)
        get_option = saved
        assert(ok, err)
        set:close()
    end)
end)

T.test("video: blocks found a chunk at a time, whatever the chunk splits", function()
    local mod = "env_obj 1\r\n#@ env_obj screen\r\n" .. block("\r\n") .. "between\r\n"
        .. block("\n"):gsub("name=clip", "name=two") .. "after\r\n#atmovideo 2 name=cut x\r\n#vf\r\n#v a\r\n"
    local read, size = Format.reader(mod)
    local whole = Format.scanVideos(read, size)
    T.eq(#whole, 3)
    T.eq(whole[1].name .. " " .. whole[2].name .. " " .. whole[3].name, "clip two cut")
    T.eq(whole[3].to, nil, "cut short")
    T.eq(Format.withoutVideos(read, size, whole), "env_obj 1\r\n#@ env_obj screen\r\nbetween\r\nafter\r\n")
    local function describe(videos)
        local out = {}
        for _, v in ipairs(videos) do
            out[#out + 1] = v.from .. "-" .. tostring(v.to)
            local index = v.index
            if index then
                for i = 1, #index.first do
                    out[#out + 1] = Video.decode(mod:sub(index.first[i], index.last[i]))
                end
                out[#out + 1] = Video.decode(mod:sub(index.audio[1], index.audio[2]))
            end
        end
        return table.concat(out, "|")
    end
    local want = describe(whole)
    T.ok(want:find(FRAMES[1], 1, true) ~= nil and want:find(AUDIO, 1, true) ~= nil)
    for _, chunk in ipairs({ 1, 2, 3, 5, 7, 16, 33, 100, 257 }) do
        T.eq(describe(Format.scanVideos(read, size, chunk)), want, "chunk " .. chunk)
    end
end)

---A block with every size: texture t's data "t<t>/<div>", frames 400 high
local function sizedBlock(textures, fps)
    local lines = { string.format("#atmovideo 2 name=clip fps=%d frames=%d per=4 frame=400x400 texture=500x1600 " ..
        "sizes=1,2,4", fps, textures * 4) }
    for _, div in ipairs({ 1, 2, 4 }) do
        for t = 1, textures do
            lines[#lines + 1] = div == 1 and "#vf" or "#vf " .. div
            dataLines(lines, "t" .. t .. "/" .. div)
        end
    end
    lines[#lines + 1] = "#atmovideo end"
    return table.concat(lines, "\n")
end

T.test("video: a block's sizes: full first, smaller ones only with every texture", function()
    local lines = { "#atmovideo 2 name=clip fps=10 frames=8 per=4 frame=8x6 texture=10x24 sizes=1,2,4" }
    for _, marker in ipairs({ "#vf 2", "#vf", "#vf 4", "#vf 2", "#vf" }) do
        lines[#lines + 1] = marker
        dataLines(lines, marker)
    end
    lines[#lines + 1] = "#atmovideo end"
    local index = assert(Video.index(table.concat(lines, "\n")))
    T.eq(#index.sizes, 2, "the quarter size lacks a texture")
    T.eq(index.sizes[1].div .. " " .. index.sizes[2].div, "1 2")
    T.eq(index.first, index.sizes[1].first)
    T.eq(index.height, 6)
    T.eq(Format.textureDiv("#vf 2"), 2)
    T.eq(Format.textureDiv("#vf 1"), nil)
    T.eq(Format.textureDiv("#vfx"), nil)
end)

T.test("video: sizes: the smallest whose picture fills its screen's height on screen, back and forth with a margin", function()
    withGame(function()
        local video = assert(Video.new("clip", sizedBlock(2, 10)))
        T.eq(table.concat(video.source.divs, " "), "1 2 4")
        -- 400 high: half 200, quarter 100; at least FIT (0.75) of the screen's pixels
        T.eq(video:pickDiv(nil), 1, "unknown: full")
        T.eq(video:pickDiv(500), 1, "close")
        T.eq(video:pickDiv(200), 2)
        T.eq(video:pickDiv(100), 4, "far")
        T.eq(video:pickDiv(0), 4)
        T.eq(video:pickDiv(500, 1), 2, "the budget's one smaller")
        T.eq(video:pickDiv(500, 5), 4, "no smaller than the smallest")
        video.div = 2 -- shown at half: going smaller needs COARSER_MARGIN more room, going sharper none
        T.eq(video:pickDiv(120), 2, "near the edge: stays")
        T.eq(video:pickDiv(100), 4)
        video.div = 4
        T.eq(video:pickDiv(140), 2, "sharper at once")
        video:close()
    end)
end)

T.test("video: each texture loads at the size its largest seen screen needs; unseen first pictures the smallest", function()
    withGame(function(game)
        local set = assert(Video.newSet({ { video = "clip" } }, { clip = sizedBlock(3, 10) }))
        local screens = { { video = "clip", near = true }, { video = "clip" } }
        local pixels = { 90, 60 } -- on screen
        local seen = true
        local function isSeen(s) return seen, s.near and pixels[1] or pixels[2] end
        local function shown()
            return game.textures[set.players[1].texture]
        end
        seen = false
        set:update(screens, isSeen)
        T.eq(shown(), "t1/4", "nothing seen yet: the smallest")
        set:play()
        seen = true
        pixels = { 180, 60 }
        game.now = game.now + 0.45 -- the second texture
        set:update(screens, isSeen)
        T.eq(shown(), "t2/2", "by the larger screen")
        pixels = { 500, 60 }
        game.now = game.now + 0.1 -- same texture, a closer screen: the size waits for the next one
        set:update(screens, isSeen)
        T.eq(shown(), "t2/2")
        game.now = game.now + 0.4
        set:update(screens, isSeen)
        T.eq(shown(), "t3/1")
        set:close()
        -- from a folder: the size's file
        game.files["ap/mge/assets/videos/clip/info.txt"] = "atmovideo 1\nfps 10\nframes 8\nper 4\nframe 400 400\nsizes 1 2 4\n"
        set = assert(Video.newSet({ { video = "clip" } }))
        pixels = { 100, 100 }
        set:update(screens, isSeen)
        T.eq(game.loaded[set.players[1].texture], "ap/mge/assets/videos/clip/f00001_4.png")
        set:close()
        -- two sizes (the converter's smaller ones are 120+ high): the smallest there is, also when over budget
        game.files["ap/mge/assets/videos/clip/info.txt"] = "atmovideo 1\nfps 10\nframes 8\nper 4\nframe 400 360\nsizes 1 2\n"
        set = assert(Video.newSet({ { video = "clip" } }))
        set.coarser = 2
        set:update(screens, isSeen)
        T.eq(game.loaded[set.players[1].texture], "ap/mge/assets/videos/clip/f00001_2.png", "no quarter: half")
        set:close()
    end)
end)

T.test("video: over the load-time budget videos go a size smaller; back when the sharper size would fit", function()
    withGame(function(game)
        local set = assert(Video.newSet({ { video = "clip" } }, { clip = sizedBlock(200, 40) })) -- a texture 0.1 s
        local screens = { { video = "clip" } }
        local function isSeen() return true, 1000 end -- close: full size wanted
        local cost = { 0.03, 0.0075, 0.002 } -- s a load, full / half / quarter
        local load = load_texture
        load_texture = function(path)
            local div = tonumber(game.files[path]:match("/(%d)$"))
            game.now = game.now + cost[div == 1 and 1 or div == 2 and 2 or 3]
            return load(path)
        end
        set:play()
        local function run(seconds)
            local till = game.now + seconds
            while game.now < till do
                set:update(screens, isSeen)
                game.now = game.now + 0.01
            end
            return set.players[1].div
        end
        T.eq(run(0.3), 1, "full at first")
        T.eq(run(0.6), 2, "0.3 of the time loading: half once the second's budget is spent, not at its end")
        T.eq(run(2), 2)
        T.eq(run(3), 2, "half fits the budget, full wouldn't: stays")
        cost = { 0.002, 0.0005, 0.0001 }
        T.eq(run(3), 1, "cheap loads: full again")
        T.eq(set.coarser, 0)
        cost = { 0.25, 0.06, 0.01 }
        local counts, counting = {}, load_texture
        load_texture = function(path)
            local div = game.files[path]:match("/(%d)$")
            counts[div] = (counts[div] or 0) + 1
            return counting(path)
        end
        -- in game: the step back by each video's measured cost ratio between sizes
        local player = set.players[1]
        local was = { coarser = set.coarser, div = player.div, costs = player.costs }
        local function second(coarser, div, spent, costs)
            set.coarser, player.div, player.costs, player.spentNow = coarser, div, costs, spent
            set.window = { at = game.now, spent = spent }
            set:budget(game.now + 1)
            return set.coarser
        end
        local dust3 = { 0.04, 0.0115, nil, 0.0037 } -- from the mod: half ~3.1x quarter
        T.eq(second(2, 4, 0.047, dust3), 1, "dust3, quarter at 4.7% (half ~14.6%): half again")
        T.eq(second(1, 2, 0.14, dust3), 1, "dust3, half at 14% (full ~49%): stays")
        local dust2 = { 0.02, 0.01 } -- from a folder: full ~2x half
        T.eq(second(1, 2, 0.12, dust2), 1, "dust2, half at 12% (full ~24%, over 0.18): stays")
        T.eq(second(1, 2, 0.08, dust2), 0, "half at 8% (full ~16%): full")
        T.eq(second(1, 2, 0.08, { 0.6, 0.01 }), 1, "a stale 60x ratio counts 4x at most: 32%, stays")
        T.eq(second(1, 2, 0.04, { 0.6, 0.01 }), 0, "4x of 4%: full")
        T.eq(second(1, 2, 0.08, { [2] = 0.01 }), 1, "full not measured: 3.5x, 28%, stays")
        set.coarser, player.div, player.costs, set.window = was.coarser, was.div, was.costs, nil
        T.eq(run(4), 4, "still over at half: quarter")
        T.eq((counts["1"] or 0) .. " " .. (counts["2"] or 0), "1 4",
            "one full load spends the second's budget, four half ones the next (the hitch: was a second of each)")
        set:close()
    end)
end)

---A block whose items give their lengths (as MGE and the converter write them): `textures` of `bytes` each
local function lengthBlock(name, textures, bytes, eol)
    local out = { "#atmovideo 2 name=" .. name .. " fps=10 frames=" .. textures * 4 .. " per=4 frame=8x8 texture=10x32" ..
        " sizes=1" .. eol }
    local function item(marker, data)
        local lines = {}
        dataLines(lines, data)
        local body = table.concat(lines, eol) .. eol
        out[#out + 1] = marker .. " " .. #body .. eol .. body
    end
    for t = 1, textures do item("#vf 1", string.rep(string.char(t % 256), bytes) .. "\n=\0") end
    item("#va", AUDIO)
    out[#out + 1] = "#atmovideo end" .. eol
    return table.concat(out)
end

T.test("video: items with lengths are jumped through: markers read, not data; a wrong length reads it all", function()
    for _, eol in ipairs({ "\n", "\r\n" }) do
        local mod = "env_obj 1" .. eol .. lengthBlock("big", 40, 3000, eol) .. "between" .. eol .. block(eol)
            .. lengthBlock("two", 3, 100, eol) .. "after" .. eol
        local read, size = Format.reader(mod)
        local bytes = 0
        local function counted(first, count)
            bytes = bytes + count
            return read(first, count)
        end
        local fast = Format.scanVideos(counted, size, 4096)
        T.ok(bytes < size / 4, "read " .. bytes .. " of " .. size)
        T.eq(#fast, 3)
        T.eq(fast[1].name .. " " .. fast[2].name .. " " .. fast[3].name, "big clip two")
        local function describe(videos)
            local out = {}
            for _, v in ipairs(videos) do
                out[#out + 1] = v.from .. "-" .. v.to
                for i = 1, #v.index.first do out[#out + 1] = Video.decode(mod:sub(v.index.first[i], v.index.last[i])) end
                out[#out + 1] = Video.decode(mod:sub(v.index.audio[1], v.index.audio[2]))
            end
            return table.concat(out, "|")
        end
        T.ok(describe(fast):find(string.rep("\2", 3000) .. "\n=\0", 1, true) ~= nil, "data decodes")
        -- the same blocks read in chunks: a length off by one lands off the marker
        local broken = mod:gsub("#vf 1 (%d+)", function(n) return "#vf 1 " .. (tonumber(n) + 1) end, 1)
        local slow = Format.scanVideos(Format.reader(broken), #broken, 4096)
        T.eq(#slow, 3)
        T.eq(describe(slow), describe(fast), "the same blocks")
        for _, chunk in ipairs({ 7, 100, 333 }) do
            T.eq(describe(Format.scanVideos(read, size, chunk)), describe(fast), "chunk " .. chunk)
        end
    end
    T.eq(Format.itemLength("#vf 2 123"), 123)
    T.eq(Format.itemLength("#va 9"), 9)
    T.eq(Format.itemLength("#vf 2"), nil)
    T.eq(Format.textureDiv("#vf 1 50"), 1)
    T.eq(Format.textureDiv("#vf 4 50"), 4)
end)

T.test("video: screens turned off get no player", function()
    withGame(function()
        local two = block("\n"):gsub("name=clip", "name=two")
        local set = assert(Video.newSet({ { video = "clip", off = true }, { video = "two" } },
            { clip = block("\n"), two = two }))
        T.eq(#set.players, 1)
        T.eq(set.players[1].name, "two")
        T.eq(set.players[1].silent, false, "the one heard: the first on")
        set:close()
        T.eq(Video.newSet({ { video = "clip", off = true } }, { clip = block("\n") }), nil)
    end)
end)

T.test("video: the next texture is written ahead in a frame without a load; its load then only loads", function()
    withGame(function(game)
        local set = assert(Video.newSet({ { video = "clip" } }, { clip = block("\n") }))
        local video = set.players[1]
        local writes, aheads = {}, {}
        local open = io.open
        io.open = function(path, mode)
            if mode == "wb" and path:match("clip_%d") then writes[#writes + 1] = path:match("clip_%d") end
            return open(path, mode)
        end
        Video.measure = function(_, _, _, texture, _, ahead) aheads[#aheads + 1] = texture .. (ahead and "a" or "") end
        local seen = true
        local screens = { { video = "clip" } }
        local function step() set:update(screens, function() return seen end) end
        local ok, err = pcall(function()
            set:play()
            local start = game.now
            T.eq(video:prepareNext(start), nil, "nothing shown yet: nothing ahead")
            step()
            T.eq(table.concat(writes, " ") .. " | " .. table.concat(aheads, " "), "clip_1 | 1", "the first: now")
            T.eq(video:nextTexture(start), 2, "the one after the shown")
            T.eq(video:nextTexture(start + 0.25), 3, "the one due then")
            step()
            T.eq(table.concat(writes, " "), "clip_1 clip_2", "the next frame: the second written")
            T.eq(game.files["ap/video/clip_2.png"], FRAMES[2])
            step()
            T.eq(#writes, 2, "written once")
            game.now = start + 0.11
            step()
            T.eq(table.concat(aheads, " "), "1 2a", "loaded from the file written ahead")
            T.eq(#writes, 2, "no write in the load's frame")
            T.eq(game.textures[video.texture], FRAMES[2])
            step()
            T.eq(writes[3], "clip_3", "then the third, in the slot two loads old")
            T.eq(held(game), 2, "the one before kept (may still be drawn), the second shown")
            -- unseen: nothing written ahead
            game.now = start + 0.21
            seen = false
            step()
            T.eq(video.loaded, 2, "not loaded unseen")
            -- a texture skipped: the one written ahead isn't it, written again at its load
            video.ready.i = 1
            seen = true
            step()
            T.eq(aheads[#aheads], "3", "written at its load")
            T.eq(game.textures[video.texture], FRAMES[3])
            step()
            T.eq(#writes, 4, "the last one shown, not looping: nothing ahead")
            video.loop = true
            T.eq(video:nextTexture(game.now), 1, "looping: the first again")
            T.eq(video:nextTexture(start + 0.35), 1, "past the end: from the start")
            step()
            T.eq(writes[5], "clip_1")
            T.eq(held(game), 2, "the first, two loads old, freed for it")
            T.ok(game.loaded[video.texture] ~= nil, "the shown texture is never freed")
            set:close()
            T.eq(held(game), 0)
            T.eq(video.ready, nil)
        end)
        Video.measure = nil
        assert(ok, err)
    end)
end)

T.test("video: a folder's textures aren't written ahead (nothing to write)", function()
    withGame(function(game)
        game.files["ap/mge/assets/videos/clip/info.txt"] = "atmovideo 1\r\nfps 40\r\nframes 8\r\nper 4\r\n"
        local set = assert(Video.newSet({ { video = "clip" } }, {}))
        set:play()
        set:update()
        T.eq(set.players[1]:prepareNext(game.now), nil)
        set:update()
        T.eq(set.players[1].ready, nil)
        set:close()
    end)
end)

T.test("video: video folders: this copy's videos/ and MGE assets/videos, then the release copies'", function()
    local path, folders = ATMOPLAY.scriptPath, Video.FOLDERS
    local ok, err = pcall(function()
        Video.FOLDERS = nil
        local function of(scriptPath)
            ATMOPLAY.scriptPath = scriptPath
            return table.concat(Video.folders(), " ")
        end
        T.eq(of("ap/atmoplay/"), "ap/videos/ ap/mge/assets/videos/ atmoplay/videos/ mge/mge/assets/videos/",
            "atmoplay.zip: its players' folder, an older release's, then mge.zip's assets")
        T.eq(of("atmoplay/atmoplay/"), "atmoplay/videos/ atmoplay/mge/assets/videos/ ap/videos/ mge/mge/assets/videos/",
            "unzipped into the older release's folder")
        T.eq(of("mgeDev/atmoplay/"), "mgeDev/videos/ mgeDev/mge/assets/videos/ ap/videos/ atmoplay/videos/ " ..
            "mge/mge/assets/videos/", "a dev copy: its own, then the releases'")
        T.eq(of("mge/atmoplay/"), "mge/videos/ mge/mge/assets/videos/ ap/videos/ atmoplay/videos/", "from mge.zip")
        T.eq(of("mgeDev/mge/../atmoplay/"), "mgeDev/videos/ mgeDev/mge/assets/videos/ ap/videos/ " ..
            "atmoplay/videos/ mge/mge/assets/videos/", "without ../")
        Video.FOLDERS = { "x/" }
        T.eq(of("mgeDev/atmoplay/"), "x/", "MGE's copy: MGE's own")
    end)
    ATMOPLAY.scriptPath, Video.FOLDERS = path, folders
    assert(ok, err)
end)

T.test("video: slow frames without an fpscap option (5.76: get_option returns nothing)", function()
    local saved = get_option
    local ok, err = pcall(function()
        get_option = function() end
        local slow, recovered = Video.slowFrames()
        T.eq(slow, Video.SLOW_FRAME, "the default")
        T.eq(recovered, Video.RECOVERED_FRAME)
        get_option = function(name) if name == "fpscap" then return 30 end end
        T.near(Video.slowFrames(), 1 / 27, 1e-12, "capped at 30: its own")
    end)
    get_option = saved
    assert(ok, err)
end)

T.test("video: music volume, rounded and kept 0-128, set silently (no /music volume)", function()
    local saved = { get_option, rawget(_G, "set_option"), rawget(_G, "run_cmd") }
    local options, commands = {}, {}
    local ok, err = pcall(function()
        get_option = function(name) return options[name] end
        set_option = function(name, value) options[name] = value end
        run_cmd = function(c) commands[#commands + 1] = c end
        T.eq(Video.musicVolume(), nil, "unset: unreadable")
        T.eq(Video.setMusicVolume(63.6), 64)
        T.eq(Video.musicVolume(), 64)
        T.eq(Video.setMusicVolume(200), 128, "past the top")
        T.eq(Video.setMusicVolume(-3), 0)
        T.eq(#commands, 0, "no command: /music volume prints a chat line")
        get_option = function() error("no options") end
        T.eq(Video.musicVolume(), nil, "an error: unreadable")
    end)
    get_option, set_option, run_cmd = saved[1], saved[2], saved[3]
    assert(ok, err)
end)

T.test("video: music slider, 0-100 shown, set while dragged on whole changes", function()
    local saved = { get_option, rawget(_G, "set_option"), rawget(_G, "TBMenu") }
    local options, sets, spawned = { musicvolume = 64 }, 0, nil
    local ok, err = pcall(function()
        get_option = function(name) return options[name] end
        set_option = function(name, value)
            sets = sets + 1
            options[name] = value
        end
        TBMenu = { spawnSlider2 = function(_, parent, rect, value, settings, onMove, onDown, onUp, label)
            spawned = { value = value, settings = settings, onMove = onMove, onDown = onDown, label = label }
            return spawned
        end }
        Video.musicSlider({}, 18)
        T.eq(spawned.value, 64, "starts at the game's volume")
        T.eq(spawned.settings.maxValue, 128)
        T.eq(spawned.settings.maxValueDisp, 100)
        T.eq(spawned.settings.sliderRadius, 18)
        T.eq(spawned.settings.darkerMode, nil, "MGE's Settings: the game's knob")
        Video.musicSlider({}, nil, true)
        T.eq(spawned.settings.darkerMode, true, "Atmo Play's window: darker knob")
        Video.musicSlider({}, 18)
        T.eq(spawned.label(64), "50")
        spawned.onDown()
        spawned.onMove(80.2)
        spawned.onMove(79.9)
        spawned.onMove(96.4)
        T.eq(sets, 2, "only whole changes")
        T.eq(options.musicvolume, 96)
        options.musicvolume = 30 -- the game's Settings between drags
        spawned.onDown()
        spawned.onMove(96)
        T.eq(options.musicvolume, 96, "a new drag sets even its last value")
    end)
    get_option, set_option, TBMenu = saved[1], saved[2], saved[3]
    assert(ok, err)
end)

T.test("video: music commands go out silent with chat held for the call, the hook always removed", function()
    local saved = { rawget(_G, "run_cmd"), add_hook, remove_hook }
    local hooks, calls = {}, {}
    local ok, err = pcall(function()
        add_hook = function(event, set, fn) hooks[event .. "/" .. set] = fn end
        remove_hook = function(event, set) hooks[event .. "/" .. set] = nil end
        local function held()
            local n = 0
            for key, fn in pairs(hooks) do
                if key:match("^console/") and fn() == 1 then n = n + 1 end
            end
            return n
        end
        run_cmd = function(c, online, silent) calls[#calls + 1] = { c, online, silent, held() } end
        Video.music("stop")
        T.eq(calls[1][1], "music stop")
        T.eq(calls[1][2], 0, "offline")
        T.eq(calls[1][3], true, "silent")
        T.eq(calls[1][4], 1, "chat lines dropped during the call")
        T.eq(next(hooks), nil, "removed after")
        run_cmd = function() error("game error") end
        T.throws(function() Video.music("play x.ogg") end, "game error")
        T.eq(next(hooks), nil, "removed after an error too")
    end)
    run_cmd, add_hook, remove_hook = saved[1], saved[2], saved[3]
    assert(ok, err)
end)
