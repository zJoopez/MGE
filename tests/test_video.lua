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
        return { read = function() return files[path] end, close = function() end }
    end
    local atmo = Atmo.parse({ "env_obj a", "shape box", "pos 0 6 3", "env_obj b", "shape box", "env_obj ball", "shape sphere" })
    ModData.parsed = { atmo = atmo.objects }
    local ok, err = pcall(fn, atmo.objects, convert, files)
    io.open, ModData.parsed = realOpen, parsed
    assert(ok, err)
end

T.test("video: attach makes boxes screens of one video, loop shared, detach", function()
    with(function(objects)
        local a, b, ball = objects[1], objects[2], objects[3]
        T.ok(Video.attach({ a, ball }, "clip"))
        T.eq(a.props.video, "clip")
        T.eq(ball.props.video, nil, "only boxes")
        T.ok(not Video.attach({ a }, "clip"), "nothing to change")
        T.ok(Video.setLoop(true))
        T.ok(Video.attach({ b }, "other"))
        T.eq(a.props.video, "other", "one video a mod")
        T.eq(b.props.video_loop, "1")
        T.ok(Atmo.text({ objects = objects }):find("video_loop 1", 1, true) ~= nil, "written in the atmo")
        T.ok(Video.detach({ a, b }))
        T.eq(Video.current(), nil)
    end)
end)

T.test("video: a folder packs into a block that reads back identical", function()
    with(function(_, convert, files)
        convert("clip")
        local block = assert(Video.pack("clip"))
        T.eq(Video.blockName(block), "clip")
        local _, found = Format.extractVideo("mod\n" .. block .. "\n")
        T.eq(found, block .. "\n")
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

T.test("video: Save keeps, packs, repacks or drops the block", function()
    with(function(objects, convert, files)
        T.eq(Video.saveBlock(nil), nil, "no screen, no video")
        convert("clip")
        Video.attach({ objects[1] }, "clip")
        local packed, note = Video.saveBlock(nil)
        T.ok(note:find("packed", 1, true) ~= nil, note)
        local kept, keptNote = Video.saveBlock(packed)
        T.eq(kept, packed)
        T.ok(keptNote:find("kept", 1, true) ~= nil, keptNote)
        convert("clip", "converted again")
        local again = Video.saveBlock(packed)
        T.ok(again ~= packed, "a new conversion replaces it")
        files["custom/clip/info.txt"] = nil
        T.eq(Video.saveBlock(packed), packed, "kept without the folder")
        Video.attach({ objects[1] }, "missing")
        local other, why = Video.saveBlock(packed)
        T.eq(other, packed, "never lost to a missing video")
        T.ok(why:find("missing", 1, true) ~= nil, why)
        Video.detach({ objects[1] })
        T.eq(Video.saveBlock(packed), packed, "no screen, no folder: kept")
        convert("clip")
        T.eq(Video.saveBlock(packed), nil, "no screen, can be packed again: dropped")
    end)
end)
