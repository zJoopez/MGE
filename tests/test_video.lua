-- mge/utils/video.lua: attaching a video to atmo boxes, packing a converted folder, and what Save writes
local T = ...
local Video, Atmo, ModData = MGE.Video, MGE.Atmo, MGE.ModData
local Format = MGE.AtmoPlay.Format

---A block held as a string, as Atmo.videos describes a file's
local function entryOf(block)
    local video = Format.videoRanges(block)[1]
    return { name = video.name, header = video.header, index = video.index, from = video.from, to = video.to,
        size = video.to - video.from + 1, file = "m.tbm", read = (Format.reader(block)) }
end

---Runs fn with a fake Toribash/custom/ and an atmo of two boxes and a ball
local function with(fn)
    local files = {}
    local function convert(name, first)
        files["custom/" .. name .. "/info.txt"] = "atmovideo 1\r\nfps 15\r\nframes 8\r\nper 4\r\nframe 4 4\r\ntexture 4 16\r\naudio audio.ogg\r\n"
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
    ModData.parsed = { atmo = atmo.objects, env_obj = {}, env_obj_joint = {} }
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
        T.eq(entryOf(block).name, "clip")
        local _, found = Format.extractVideos("mod\n" .. block)
        T.eq(found[1], block)
        for line in block:gmatch("[^\n]+") do T.ok(#line <= 244) end -- with its CR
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

T.test("video: a folder's smaller sizes pack after the full ones; a different set of sizes is a new conversion", function()
    with(function(_, convert, files)
        convert("clip")
        files["custom/clip/info.txt"] = files["custom/clip/info.txt"] .. "sizes 1 2\r\n"
        T.ok(not Video.pack("clip"), "a size's files missing")
        files["custom/clip/f00001_2.png"], files["custom/clip/f00002_2.png"] = "half one", "half two"
        local block = assert(Video.pack("clip"))
        T.ok(block:find(" sizes=1,2\r\n", 1, true) ~= nil, "in the header")
        local index = assert(MGE.AtmoPlay.Video.index(block, 1))
        T.eq(#index.sizes, 2)
        local Player = MGE.AtmoPlay.Video
        local half = index.sizes[2]
        T.eq(Player.decode(block:sub(half.first[2], half.last[2])), "half two")
        T.eq(Player.decode(block:sub(index.first[1], index.last[1])), files["custom/clip/f00001.png"])
        T.eq(Player.decode(block:sub(index.audio[1], index.audio[2])), "OggS")
        T.ok(not Video.stale(entryOf(block), "clip"), "the same")
        -- every item's length lands on the next marker (a wrong one would only slow the scan down)
        local items, landed = 0, 0
        for at, marker, len in block:gmatch("()(#v[fa][^\r\n]-) (%d+)\r\n") do
            items = items + 1
            local next = at + #marker + 1 + #len + 2 + tonumber(len)
            if block:sub(next, next + 2) == "#vf" or block:sub(next, next + 2) == "#va"
                or block:sub(next, next + 13) == "#atmovideo end" then
                landed = landed + 1
            end
        end
        T.eq(items, 5, "4 textures, the sound")
        T.eq(landed, items)
        files["custom/clip/info.txt"] = files["custom/clip/info.txt"]:gsub("sizes 1 2", "sizes 1")
        T.ok(Video.stale(entryOf(block), "clip"), "converted again with other sizes")
    end)
end)

---What an export would write, as entries
local function exported(sources)
    local items, notes, complete = Video.exportPlan(sources)
    local parts = {}
    for _, item in ipairs(items) do
        if item.entry then
            parts[#parts + 1] = item.entry.read(item.entry.from, item.entry.size)
        else
            Video.writeBlock(item.name, item.info, function(t) parts[#parts + 1] = t end)
        end
    end
    local entries = {}
    local _, blocks = Format.extractVideos(table.concat(parts))
    for _, block in ipairs(blocks) do entries[#entries + 1] = entryOf(block) end
    return entries, notes, table.concat(parts), complete, items
end

T.test("video: an export copies the open file's block, else packs custom/, only what screens show", function()
    with(function(objects, convert, files)
        T.eq(#Video.exportPlan({}), 0, "no screen, no video")
        convert("clip")
        convert("two")
        Video.attach({ objects[1] }, "clip")
        Video.attach({ objects[2] }, "two")
        local packed, _, text, complete = exported({})
        T.eq(#packed, 2)
        T.ok(complete)
        local _, _, again, _, items = exported(packed)
        T.eq(again, text)
        T.ok(items[1].entry and items[2].entry, "copied")
        convert("clip", "converted again")
        local _, _, newer, _, newItems = exported(packed)
        T.ok(newer ~= text and not newItems[1].entry and newItems[2].entry ~= nil, "only clip's packed again")
        files["custom/clip/info.txt"], files["custom/two/info.txt"] = nil, nil
        T.eq(select(3, exported(packed)), text, "the folders gone: from the file")
        Video.detach({ objects[2] })
        local one = exported(packed)
        T.eq(#one, 1, "unshown videos stay out")
        Video.attach({ objects[1] }, "missing")
        local _, why, _, ok = exported(packed)
        T.ok(not ok and why[1]:find("missing", 1, true) ~= nil, why[1])
    end)
end)

T.test("video: an export writes the mod and videos, copying from the file a piece at a time", function()
    with(function(objects, convert)
        convert("clip")
        Video.attach({ objects[1] }, "clip")
        local block = assert(Video.pack("clip"))
        local realOpen = io.open
        local disk = { ["data/mod/m.tbm"] = "old\r\n" .. block }
        io.open = function(path, mode, root)
            if path:sub(1, 9) ~= "data/mod/" then return realOpen(path, mode, root) end
            if mode == "wb" then
                disk[path] = ""
                return { write = function(_, part) disk[path] = disk[path] .. part end, close = function() end }
            end
            if not disk[path] then return nil end
            local at = 0
            return { close = function() end,
                seek = function(_, whence, to)
                    at = whence == "end" and #disk[path] or to
                    return at
                end,
                read = function(_, n) return disk[path]:sub(at + 1, at + n) end }
        end
        local folder = MGE.modFolder
        MGE.modFolder = "../data/mod/"
        local ok, err = pcall(function()
            T.eq(table.concat(Video.onlyIn("m.tbm"), " "), "", "custom/ has it")
            local sources = Atmo.videos("m.tbm")
            T.eq(sources[1].read(sources[1].from, sources[1].size), block, "byte for byte")
            local items = Video.exportPlan(sources)
            T.ok(items[1].entry ~= nil)
            T.ok(Video.writeExport("../data/mod/out.tbm", "env_obj 1\n    pos 0 0 0", items))
            T.eq(disk["data/mod/out.tbm"], "env_obj 1\r\n    pos 0 0 0\r\n" .. block)
        end)
        io.open, MGE.modFolder = realOpen, folder
        assert(ok, err)
    end)
end)

T.test("video: a file holding video custom/ lost is known before saving over it", function()
    with(function(_, convert, files)
        convert("clip")
        local block = assert(Video.pack("clip"))
        local folder = MGE.modFolder
        MGE.modFolder = ""
        T.files["held.tbm"] = "env_obj 1\n" .. block:gsub("\r", "")
        local before = table.concat(Video.onlyIn("held.tbm"), " ")
        files["custom/clip/info.txt"] = nil
        local after = table.concat(Video.onlyIn("held.tbm"), " ")
        MGE.modFolder = folder
        T.eq(before, "")
        T.eq(after, "clip")
    end)
end)

T.test("video: a new screen has the video's shape and faces the camera", function()
    with(function(_, convert, files)
        convert("clip")
        files["custom/clip/info.txt"] = "atmovideo 1\nfps 15\nframes 8\nper 4\nframe 320 180\ntexture 400 720\n"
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

T.test("video: MGE plays the videos that are on, from the start; off ones black", function()
    with(function(objects, convert)
        convert("clip")
        convert("two")
        local a, b = objects[1], objects[2]
        local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
        local saved, commands, drawn, blacks, loads = {}, {}, 0, 0, {}
        for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
        local clockWas, source = os.clock_real, MGE.sourcePath
        os.clock_real = function() return 1 end
        MGE.sourcePath = nil
        load_texture = function(path) loads[#loads + 1] = path return #loads end
        unload_texture, set_color = function() end, function() end
        run_cmd = function(c) commands[#commands + 1] = c end
        draw_box_m = function(_, _, _, _, _, _, _, texture)
            if texture then drawn = drawn + 1 else blacks = blacks + 1 end
        end
        local function frame()
            drawn, blacks = 0, 0
            Video.draw(true)
            return drawn, blacks
        end
        -- edits commit an undo step, as the Video tab's do (Video.draw reads the screens once per step)
        local function edited() MGE.History.commit() end
        local ok, err = pcall(function()
            Video.attach({ a }, "clip")
            Video.attach({ b }, "two")
            edited()
            frame()
            frame() -- one video loads a drawn frame
            local pictures = frame()
            T.eq(pictures, 2, "both play")
            T.eq(commands[1], "music play custom/clip/audio.ogg", "the first screen's heard")
            Video.setPlaying({ a }, false)
            edited()
            frame()
            local _, black = frame()
            T.eq(commands[#commands - 1], "music stop", "started again without it")
            T.eq(commands[#commands], "music play custom/two/audio.ogg", "the first on is heard")
            T.ok(black >= 1, "off: black")
            Video.setPlaying({ b }, false)
            edited()
            local shown
            shown, black = frame()
            T.eq(shown, 0)
            T.ok(black >= 2, "all black")
            Video.detach({ a, b })
        end)
        Video.close()
        os.clock_real, MGE.sourcePath = clockWas, source
        for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
        assert(ok, err)
    end)
end)
T.test("video: MGE's preview loads no frames while no screen of it can be seen (as Atmo Play)", function()
    with(function(objects, convert)
        convert("clip") -- 8 frames at 15 fps, 4 a texture
        local a = objects[1] -- pos 0 6 3, unturned: its picture faces -y
        local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
        local saved, loads = {}, 0
        for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
        local clockWas, source, worldSelect = os.clock_real, MGE.sourcePath, MGE.WorldSelect
        local now, view = 1, nil
        os.clock_real = function() return now end
        MGE.sourcePath = nil
        MGE.WorldSelect = { measureProjection = function() return view end }
        load_texture = function() loads = loads + 1 return loads end
        unload_texture, set_color, run_cmd, draw_box_m = function() end, function() end, function() end, function() end
        local function looking(y) -- along +y from (0, y, 3)
            view = { eye = { 0, y, 3 }, forward = { 0, 1, 0 }, right = { 1, 0, 0 }, up = { 0, 0, 1 }, cx = 500,
                cy = 500, m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6, w = 1000, h = 1000 }
        end
        local ok, err = pcall(function()
            Video.attach({ a }, "clip")
            MGE.History.commit()
            looking(20) -- past the screen, its back behind the camera
            Video.draw(true)
            T.eq(loads, 1, "a first picture, seen or not")
            now = 1.3 -- the second texture is due
            Video.draw(true)
            T.eq(loads, 1, "unseen: nothing loaded")
            looking(-10) -- in front of it
            now = 1.35
            Video.draw(true)
            T.eq(loads, 2, "seen: loads")
        end)
        Video.close()
        os.clock_real, MGE.sourcePath, MGE.WorldSelect = clockWas, source, worldSelect
        for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
        assert(ok, err)
    end)
end)

T.test("video: MGE's preview: a wall between loads nothing; lists with ghosted atmo draw no screens", function()
    with(function(objects, convert)
        convert("clip") -- 8 frames at 15 fps, 4 a texture
        local a = objects[1] -- pos 0 6 3, unturned: its picture faces -y
        a.props.sides = "6.4 0.2 3.6"
        local wall = { kind = "env_obj", lines = {}, props = { shape = "box", pos = "0 0 3", sides = "10 0.5 10" } }
        table.insert(ModData.parsed.atmo, wall)
        local names = { "load_texture", "unload_texture", "run_cmd", "set_color", "draw_box_m" }
        local saved, loads, draws = {}, 0, 0
        for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
        local clockWas, source, worldSelect = os.clock_real, MGE.sourcePath, MGE.WorldSelect
        local now = 1
        local view = { eye = { 0, -10, 3 }, forward = { 0, 1, 0 }, right = { 1, 0, 0 }, up = { 0, 0, 1 }, cx = 500,
            cy = 500, m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6, w = 1000, h = 1000 }
        os.clock_real = function() return now end
        MGE.sourcePath = nil
        MGE.WorldSelect = { measureProjection = function() return view end }
        load_texture = function() loads = loads + 1 return loads end
        draw_box_m = function() draws = draws + 1 end
        unload_texture, set_color, run_cmd = function() end, function() end, function() end
        local ok, err = pcall(function()
            Video.attach({ a }, "clip")
            MGE.History.commit()
            Video.draw(true)
            T.eq(loads, 1, "a first picture")
            T.ok(draws > 0, "the Atmo list draws the screen")
            now = 1.3 -- the second texture is due
            Video.draw(true)
            T.eq(loads, 1, "behind the wall: nothing loaded")
            table.remove(ModData.parsed.atmo) -- the wall goes
            MGE.History.commit()
            now = 1.35 -- (new screens with the undo step: no wall answer kept)
            draws = 0
            Video.draw(false)
            T.eq(draws, 0, "ghosted lists: the screen isn't drawn")
            T.eq(loads, 1, "and its video loads nothing")
            now = 1.4 -- the clip lasts 0.53 s
            Video.draw(true)
            T.eq(loads, 2, "no wall, Atmo list: loads")
        end)
        Video.close()
        os.clock_real, MGE.sourcePath, MGE.WorldSelect = clockWas, source, worldSelect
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
            Video.MAX_PACK = Video.check("clip") + 100 -- room for one of the two
            Video.attach({ objects[1] }, "clip")
            Video.attach({ objects[2] }, "big")
            local items, notes = Video.exportPlan({})
            T.eq(#items, 1)
            T.eq(items[1].name, "clip")
            T.ok(notes[1]:find("too big", 1, true) ~= nil, notes[1])
        end)
        Video.MAX_PACK = before
        assert(ok, err)
    end)
end)

T.test("video: an older unpacked conversion isn't taken", function()
    with(function(_, convert, files)
        convert("clip")
        files["custom/clip/info.txt"] = "atmovideo 1\nfps 15\nframes 2\nframe 4 4\ntexture 4 16\n"
        T.eq(Video.folderInfo("clip"), nil)
        T.ok(not Video.pack("clip"))
    end)
end)

T.test("video: on / off is set per video for all its screens, and taken by new screens of it", function()
    with(function(objects)
        local a, b = objects[1], objects[2]
        Video.attach({ a }, "clip")
        T.ok(Video.isPlaying("clip"), "on by default")
        T.ok(Video.setPlaying({ a }, false))
        T.ok(not Video.isPlaying("clip"))
        Video.attach({ b }, "clip")
        T.eq(b.props.video_off, "1", "a new screen of it")
        T.ok(Atmo.text({ objects = objects }):find("video_off 1", 1, true) ~= nil)
        T.ok(Video.setPlaying({ b }, true))
        T.eq(a.props.video_off, nil, "shared, and no line when on")
        Video.detach({ a, b })
    end)
end)
