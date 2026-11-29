-- mge/utils/video.lua: attaching a video to atmo boxes, packing a converted folder, and what Save writes
local T = ...
local Video, Atmo, ModData = MGE.Video, MGE.Atmo, MGE.ModData
local Format = MGE.AtmoPlay.Format

---Runs fn with a fake Toribash/custom/ and an atmo of two boxes and a ball
local function with(fn)
    local files = {}
    local function convert(name, first)
        files["custom/" .. name .. "/info.txt"] = "atmovideo 1\r\nfps 15\r\nframes 2\r\nframe 4 4\r\ntexture 4 16\r\naudio audio.ogg\r\n"
        files["custom/" .. name .. "/f00001.png"] = first or (name .. " one\0\255")
        files["custom/" .. name .. "/f00002.png"] = string.rep("two", 200)
        files["custom/" .. name .. "/audio.ogg"] = "OggS"
    end
    local realOpen, parsed = io.open, ModData.parsed
    io.open = function(path)
        if not files[path] then return nil end
        return { read = function() return files[path] end, seek = function() return #files[path] end,
            close = function() end }
    end
    local atmo = Atmo.parse({ "env_obj a", "shape box", "pos 0 6 3", "env_obj b", "shape box", "env_obj ball", "shape sphere" })
    ModData.parsed = { atmo = atmo.objects }
    local ok, err = pcall(fn, atmo.objects, convert, files)
    io.open, ModData.parsed = realOpen, parsed
    assert(ok, err)
end

T.test("video: each box its video; loop per video, one heard; detach", function()
    with(function(objects)
        local a, b, ball = objects[1], objects[2], objects[3]
        T.ok(Video.attach({ a, ball }, "clip"))
        T.eq(a.props.video, "clip")
        T.eq(ball.props.video, nil, "only boxes")
        T.ok(not Video.attach({ a }, "clip"), "nothing to change")
        T.ok(Video.attach({ b }, "other"))
        T.eq(a.props.video, "clip", "the others keep theirs")
        T.eq(table.concat(Video.names(), " "), "clip other")
        T.eq(table.concat(Video.names({ b }), " "), "other")
        T.eq(Video.soundName(), "clip", "the first by default")
        T.ok(Video.setSound("other"))
        T.eq(Video.soundName(), "other")
        T.ok(Video.setLoop({ b }, true))
        T.ok(Video.loops("other") and not Video.loops("clip"))
        T.ok(Atmo.text({ objects = objects }):find("video_sound 1", 1, true) ~= nil, "written in the atmo")
        T.ok(Video.attach({ a }, "other"))
        T.eq(a.props.video_loop .. a.props.video_sound, "11", "takes the video's settings")
        T.ok(Video.detach({ a, b }))
        T.eq(#Video.names(), 0)
        T.eq(Video.soundName(), nil)
    end)
end)

T.test("video: a folder packs into a block that reads back identical", function()
    with(function(_, convert, files)
        convert("clip")
        local block = assert(Video.pack("clip"))
        T.eq(Video.blockName(block), "clip")
        local _, found = Format.extractVideos("mod\n" .. block .. "\n")
        T.eq(found[1], block .. "\n")
        for line in block:gmatch("[^\n]+") do T.ok(#line <= 243) end
        local Player = MGE.AtmoPlay.Video
        local index = assert(Player.index(block, 1))
        T.eq(#index.first, 2)
        local function item(first, last) return Player.decode(block:sub(first, last)) end
        T.eq(item(index.first[1], index.last[1]), files["custom/clip/f00001.png"])
        T.eq(item(index.first[2], index.last[2]), files["custom/clip/f00002.png"])
        T.eq(item(index.audio[1], index.audio[2]), files["custom/clip/audio.ogg"])
        files["custom/clip/f00002.png"] = nil
        T.ok(not Video.pack("clip"))
        T.ok(not Video.pack("../clip"))
    end)
end)

T.test("video: Save keeps, packs, repacks or drops each block", function()
    with(function(objects, convert, files)
        local function source(text)
            local list = {}
            local _, blocks = Format.extractVideos(text and (text .. "\n") or "")
            for _, block in ipairs(blocks) do
                list[#list + 1] = { name = block:match("name=([%w_-]+)"), block = (block:gsub("\n+$", "")) }
            end
            return list
        end
        T.eq(Video.saveBlocks({}), nil, "no screen, no video")
        convert("clip")
        convert("two")
        Video.attach({ objects[1] }, "clip")
        Video.attach({ objects[2] }, "two")
        local packed, notes = Video.saveBlocks({})
        T.eq(#source(packed), 2)
        T.ok(notes[1]:find("packed: clip", 1, true) ~= nil and notes[2]:find("packed: two", 1, true) ~= nil)
        local kept, keptNotes = Video.saveBlocks(source(packed))
        T.eq(kept, packed)
        T.ok(keptNotes[1]:find("kept", 1, true) ~= nil)
        convert("clip", "converted again")
        local again = Video.saveBlocks(source(packed))
        T.ok(again ~= packed and source(again)[2].block == source(packed)[2].block, "only clip's replaced")
        files["custom/clip/info.txt"], files["custom/two/info.txt"] = nil, nil
        T.eq(Video.saveBlocks(source(packed)), packed, "kept without the folders")
        Video.attach({ objects[1] }, "missing")
        local out, why = Video.saveBlocks(source(packed))
        T.eq(#source(out), 2, "never lost to a missing video")
        T.ok(why[1]:find("missing", 1, true) ~= nil, why[1])
        Video.detach({ objects[1], objects[2] })
        T.eq(Video.saveBlocks(source(packed)), packed, "no screen, no folder: kept")
        convert("clip")
        out = Video.saveBlocks(source(packed))
        T.eq(source(out)[1].name, "two", "no screen, can be packed again: dropped")
        T.eq(#source(out), 1)
    end)
end)

T.test("video: a new screen has the video's shape and faces the camera", function()
    with(function(_, convert, files)
        convert("clip")
        files["custom/clip/info.txt"] = "atmovideo 1\nfps 15\nframes 2\nframe 320 180\ntexture 404 720\n"
        T.near(Video.aspect("clip"), 0.5625, 1e-9)
        T.eq(Video.aspect("unknown"), 0.75)
        local Colliders = MGE.AtmoPlay.Colliders
        -- looking along +y, +x, -y, -x and slantwise: the box's -y side points back at the camera
        for _, dir in ipairs({ { 0, 1, -0.3 }, { 1, 0, 0 }, { 0, -1, 0 }, { -1, 0, 0 }, { 0.6, 0.8, -0.5 } }) do
            local screen = Video.newScreen("clip", dir)
            local frame = Colliders.frameOf(Colliders.numbers(screen.props.rot))
            local len = math.sqrt(dir[1] ^ 2 + dir[2] ^ 2)
            for k = 1, 2 do T.near(-frame[k][2], -dir[k] / len, 1e-3, "front " .. k) end
            T.near(frame[3][3], 1, 1e-9, "upright")
        end
        local screen = Video.newScreen("clip", { 0, 1, 0 })
        local sides, pos = Colliders.numbers(screen.props.sides), Colliders.numbers(screen.props.pos)
        T.near(sides[1], 6.4, 1e-3)
        T.near(sides[3], 3.6, 1e-3)
        T.near(pos[3], 1.8, 1e-3, "standing on the floor")
        T.ok(Video.attach({ screen }, "clip"))
        T.eq(screen.props.video, "clip")
    end)
end)

T.test("video: preview plays the selected screens' videos, on every screen showing them", function()
    with(function(objects, convert)
        convert("clip")
        convert("two")
        local a, b = objects[1], objects[2]
        Video.attach({ a }, "clip")
        Video.attach({ b }, "two")
        local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
        local saved, commands, drawn, loads = {}, {}, 0, {}
        for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
        local clockWas, source = os.clock_real, MGE.sourcePath
        os.clock_real = function() return 1 end
        MGE.sourcePath = nil
        load_texture = function(path) loads[#loads + 1] = path return #loads end
        unload_texture, set_color = function() end, function() end
        run_cmd = function(c) commands[#commands + 1] = c end
        draw_box_m = function() drawn = drawn + 1 end
        local ok, err = pcall(function()
            Video.preview("playing", {})
            T.eq(Video.previewState(), "stopped", "nothing selected")
            Video.preview("playing", { b })
            T.eq(Video.previewState(), "playing")
            T.eq(commands[1], "music play custom/two/audio.ogg", "alone: its own sound")
            Video.draw()
            T.eq(drawn, 1, "only the previewed video's screen")
            T.eq(loads[1], "../../custom/two/f00001.png")
            Video.preview("playing", { a, b })
            T.eq(commands[#commands], "music play custom/clip/audio.ogg", "the mod's sound when selected")
            Video.draw() -- one video loads a drawn frame: the second's next
            drawn = 0
            Video.draw()
            T.eq(drawn, 2)
            Video.preview("stopped")
            Video.preview("playing", { b })
            Video.preview("playing", { a })
            Video.draw()
            drawn = 0
            Video.draw()
            T.eq(drawn, 2, "Play adds: both play")
            Video.preview("playing", {})
            T.eq(Video.previewState(), "playing")
            Video.preview("paused", {})
            T.eq(Video.previewState(), "paused")
            Video.detach({ a, b })
            Video.draw()
            T.eq(Video.previewState(), "stopped", "no screen left")
        end)
        Video.close()
        os.clock_real, MGE.sourcePath = clockWas, source
        for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
        assert(ok, err)
    end)
end)

T.test("video: too big for a mod isn't packed (it crashes the game)", function()
    with(function(objects, convert)
        convert("big")
        convert("clip")
        local before = Video.MAX_PACK
        local ok, err = pcall(function()
            Video.MAX_PACK = 100
            local block, why = Video.pack("big")
            T.eq(block, nil)
            T.ok(why:find("too big", 1, true) ~= nil, why)
            Video.MAX_PACK = before
            local one = #Video.pack("clip")
            Video.MAX_PACK = one + 100 -- room for one of the two
            Video.attach({ objects[1] }, "clip")
            Video.attach({ objects[2] }, "big")
            local out, notes = Video.saveBlocks({})
            T.ok(out:find("name=clip", 1, true) ~= nil and not out:find("name=big", 1, true))
            T.ok(notes[2]:find("too big", 1, true) ~= nil, notes[2])
        end)
        Video.MAX_PACK = before
        assert(ok, err)
    end)
end)

T.test("video: a packed conversion packs its textures and says so; a re-conversion packed differs", function()
    with(function(_, convert, files)
        convert("clip")
        local plain = assert(Video.pack("clip"))
        T.ok(not plain:find(" per=", 1, true))
        files["custom/clip/info.txt"] = "atmovideo 1\r\nfps 15\r\nframes 7\r\nper 4\r\nframe 4 4\r\ntexture 4 16\r\n"
        T.ok(Video.stale(plain, "clip"))
        local block = assert(Video.pack("clip"))
        T.ok(block:find("frames=7 per=4 ", 1, true) ~= nil, "header")
        local index = assert(MGE.AtmoPlay.Video.index(block, 1))
        T.eq(#index.first, 2, "two textures for seven frames")
        T.eq(index.per, 4)
        T.ok(not Video.stale(block, "clip"))
    end)
end)

