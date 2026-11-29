-- Video screens (docs/atmo-video-plan.md): attaching converted videos (Toribash/custom/<name>/, from
-- tools/video_convert.ps1) to atmo boxes, previewing them with Atmo Play's player, and the blocks Save puts in the
-- mod. Screens showing the same video share its playback and loop; one video of the mod has the sound

local ModData = MGE.ModData
local Atmo = MGE.Atmo
local FileHandler = MGE.FileHandler
local Colliders = MGE.AtmoPlay.Colliders
local Driver = MGE.AtmoPlay.Driver
local Player = MGE.AtmoPlay.Video

---@class MGEVideo
local Video = {
    FOLDER = "custom/",
    HOOKS = "mge_video",
    FRONT = 0.06, -- the preview's extra thickness: in front of MGE's own box and its highlight
    SCREEN_WIDTH = 6.4, -- a new screen's (newScreen)
    SCREEN_DEPTH = 0.2,
    -- a mod's videos together: the game runs out of memory far above (1.7 GB crashed it). Mods up to ~70 MB were
    -- loaded in game
    MAX_PACK = 200 * 1024 * 1024,
}
MGE.Video = Video

local function readRoot(path)
    local file = io.open(path, "rb", true)
    if not file then return nil end
    local data = file:read("*a")
    file:close()
    return data
end

---@return table? info a converted folder's info.txt
function Video.folderInfo(name)
    if not tostring(name):match("^[%w_-]+$") then return nil end
    local text = readRoot(Video.FOLDER .. name .. "/info.txt")
    if not text or not text:match("^atmovideo %d") then return nil end
    local info = {
        fps = tonumber(text:match("fps (%d+)")), frames = tonumber(text:match("frames (%d+)")),
        audio = text:match("audio audio%.ogg") ~= nil,
    }
    if not text:match("\nper 4") then return nil end -- converted by an older version
    local w, h = text:match("frame (%d+) (%d+)")
    local tw, th = text:match("texture (%d+) (%d+)")
    if not (info.fps and info.frames and w and tw) then return nil end
    info.frame, info.texture = w .. "x" .. h, tw .. "x" .. th
    return info
end

---Whether the folder holds something else than a mod's video (converted again): header and first texture
---@param entry AtmoModVideo
function Video.stale(entry, name)
    local info = Video.folderInfo(name)
    if not info then return false end
    for _, key in ipairs({ "fps", "frames", "frame", "texture" }) do
        if entry.header:match(" " .. key .. "=([%dx]+)") ~= tostring(info[key]) then return true end
    end
    local index = entry.index
    if not index then return true end
    local first = entry.read(index.first[1], index.last[1] - index.first[1] + 1)
    return Player.decode(first) ~= readRoot(Video.FOLDER .. name .. "/f00001.png")
end

-- the escapes Player.decode undoes
local ESCAPE = { ["\0"] = "=0", ["\n"] = "=n", ["\r"] = "=r", ["\26"] = "=z", ["="] = "==" }
local LINE = 240
local LINE_PATTERN = string.rep(".", LINE)

---Writes data's "#v " lines
---@param write fun(text: string)
function Video.encode(write, data)
    local text = data:gsub("[%z\n\r\26=]", ESCAPE)
    local full = #text - #text % LINE
    if full > 0 then write((text:sub(1, full):gsub(LINE_PATTERN, "#v %0\r\n"))) end
    if full < #text then write("#v " .. text:sub(full + 1) .. "\r\n") end
end

---@return string[] files a converted video's, in block order
local function videoFiles(info)
    local files = {}
    for i = 1, math.ceil(info.frames / Player.PER) do files[i] = string.format("f%05d.png", i) end
    if info.audio then files[#files + 1] = "audio.ogg" end
    return files
end

---Whether a converted video can be packed: all its files there, at most `limit` bytes (none is read)
---@param limit integer? default MAX_PACK
---@return integer? bytes
---@return string? err
---@return table? info
function Video.check(name, limit)
    local info = Video.folderInfo(name)
    if not info then return nil, "no video " .. tostring(name) .. " in Toribash/" .. Video.FOLDER end
    local total = 0
    for _, file in ipairs(videoFiles(info)) do
        local handle = io.open(Video.FOLDER .. name .. "/" .. file, "rb", true)
        local size = handle and handle:seek("end") or 0
        if handle then handle:close() end
        if size == 0 then return nil, name .. ": " .. file .. " is missing" end
        total = total + size
        if total > (limit or Video.MAX_PACK) then
            return nil, string.format("%s is too big for a mod (%d MB for all videos): convert it smaller", name,
                math.floor(Video.MAX_PACK / 1048576))
        end
    end
    return total, nil, info
end

---Writes a converted folder as a mod block (as video_convert.ps1 writes it), a file at a time
---@param write fun(text: string)
function Video.writeBlock(name, info, write)
    write(string.format("#atmovideo 2 name=%s fps=%d frames=%d per=4 frame=%s texture=%s\r\n", name, info.fps,
        info.frames, info.frame, info.texture))
    for _, file in ipairs(videoFiles(info)) do
        write(file == "audio.ogg" and "#va\r\n" or "#vf\r\n")
        local data = readRoot(Video.FOLDER .. name .. "/" .. file)
        if not data then error(name .. ": " .. file .. " is missing", 0) end
        Video.encode(write, data)
    end
    write("#atmovideo end\r\n")
end

---The folder's video as one block (tests; Save writes it straight into the file)
---@return string? block
---@return string? err
function Video.pack(name)
    local bytes, err, info = Video.check(name)
    if not bytes then return nil, err end
    local parts = {}
    Video.writeBlock(name, info, function(text) parts[#parts + 1] = text end)
    return table.concat(parts)
end

---@return FileParserEnvObj[] the atmo boxes that show a video
function Video.screens()
    local out = {}
    for _, obj in ipairs(ModData.parsed.atmo or {}) do
        if obj.props.video then out[#out + 1] = obj end
    end
    return out
end

---@return string? name
local function nameOf(obj)
    local video = obj.props.video
    return video and video:match("^%S+") or nil
end

local function isOn(value) return tostring(value):match("^1") ~= nil end

---@param objects FileParserEnvObj[]? default every screen
---@return string[] names the videos they show, in order
function Video.names(objects)
    local names, seen = {}, {}
    for _, obj in ipairs(objects or Video.screens()) do
        local name = nameOf(obj)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    return names
end

---@return boolean whether a video starts over (its first screen's)
function Video.loops(name)
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name then return isOn(obj.props.video_loop) end
    end
    return false
end

---@return string? name the video with the sound: the one marked, else the first
function Video.soundName()
    local screens = Video.screens()
    for _, obj in ipairs(screens) do
        if isOn(obj.props.video_sound) then return nameOf(obj) end
    end
    return screens[1] and nameOf(screens[1])
end

---@return boolean an atmo box (only boxes can be screens)
function Video.canShow(obj)
    return obj.kind == "atmo" and Colliders.shapeOf(obj.props.shape) == "box"
end

---Makes the boxes among `objects` screens of a video, with that video's loop and sound
---@return boolean changed
function Video.attach(objects, name)
    local loop = Video.loops(name) and "1" or nil
    local sound = nil
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name and isOn(obj.props.video_sound) then sound = "1" end
    end
    local changed = false
    for _, obj in ipairs(objects) do
        local p = obj.props
        if Video.canShow(obj) and (p.video ~= name or p.video_loop ~= loop or p.video_sound ~= sound) then
            p.video, p.video_loop, p.video_sound = name, loop, sound
            changed = true
        end
    end
    return changed
end

---@return boolean changed
function Video.detach(objects)
    local changed = false
    for _, obj in ipairs(objects) do
        if obj.props.video then
            obj.props.video, obj.props.video_loop, obj.props.video_sound = nil, nil, nil
            changed = true
        end
    end
    return changed
end

---Sets loop for the videos `objects` show, on all their screens
---@return boolean changed
function Video.setLoop(objects, on)
    local wanted = {}
    for _, name in ipairs(Video.names(objects)) do wanted[name] = true end
    local changed = false
    local line = on and "1" or nil
    for _, obj in ipairs(Video.screens()) do
        if wanted[nameOf(obj)] and obj.props.video_loop ~= line then
            obj.props.video_loop = line
            changed = true
        end
    end
    return changed
end

---Gives a video the mod's sound
---@return boolean changed
function Video.setSound(name)
    local changed = false
    for _, obj in ipairs(Video.screens()) do
        local line = nameOf(obj) == name and "1" or nil
        if obj.props.video_sound ~= line then
            obj.props.video_sound = line
            changed = true
        end
    end
    return changed
end

---@return AtmoModVideo? entry a video in the open mod's file
local function sourceVideo(name)
    for _, each in ipairs(Atmo.videos(MGE.sourcePath)) do
        if each.name == name then return each end
    end
    return nil
end

---@return string[] names the converted videos, and those in the open mod
function Video.list()
    local names, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for _, name in ipairs(get_folders("custom") or {}) do
        if Video.folderInfo(name) then add(name) end
    end
    for _, each in ipairs(Atmo.videos(MGE.sourcePath)) do add(each.name) end
    table.sort(names)
    return names
end

---@return number height over width of a video's picture (custom/, else the open mod's), 3 / 4 when unknown
function Video.aspect(name)
    local info = Video.folderInfo(name)
    local size = info and info.frame
    if not size then
        local entry = sourceVideo(name)
        if entry then size = entry.header:match(" frame=(%d+x%d+)") end
    end
    local w, h = tostring(size):match("^(%d+)x(%d+)$")
    if not w or tonumber(w) == 0 then return 0.75 end
    return tonumber(h) / tonumber(w)
end

---A new screen box in the video's shape, upright on z = 0, its picture (the -y side) turned to whoever looks
---along viewDir. Not in the layer yet
---@param viewDir number[]?
---@return FileParserEnvObj
function Video.newScreen(name, viewDir)
    local turn = 0
    if viewDir and (math.abs(viewDir[1]) > 1e-6 or math.abs(viewDir[2]) > 1e-6) then
        turn = math.deg(math.atan2(viewDir[1], viewDir[2]))
    end
    local height = Video.SCREEN_WIDTH * Video.aspect(name)
    return { kind = "atmo", id = 1, props = {
        shape = "box",
        pos = FileHandler.formatNumbers(0, 0, height / 2),
        rot = FileHandler.formatNumbers(0, 0, turn),
        sides = FileHandler.formatNumbers(Video.SCREEN_WIDTH, Video.SCREEN_DEPTH, height),
        color = FileHandler.formatNumbers(0, 0, 0, 1),
    } }
end

---Videos only `path` holds (their custom/ folder is gone): saving over it without them would lose them
---@param path string? under data/mod
---@return string[] names
function Video.onlyIn(path)
    local names = {}
    for _, entry in ipairs(Atmo.videos(path)) do
        if not Video.folderInfo(entry.name) then names[#names + 1] = entry.name end
    end
    return names
end

---@class AtmoVideoItem one block an export writes: a mod's copied, or a converted folder packed
---@field entry AtmoModVideo?
---@field name string?
---@field info table?

---What an export writes: a block for each video the screens show, copied from the open mod's file when it holds the
---same, else packed from custom/
---@param sources AtmoModVideo[] the open mod's file's
---@return AtmoVideoItem[] items
---@return string[] messages
---@return boolean complete every shown video is in
function Video.exportPlan(sources)
    local have = {}
    for _, each in ipairs(sources) do
        if each.index then have[each.name] = each end
    end
    local items, notes, complete = {}, {}, true
    local size = 0
    for _, name in ipairs(Video.names()) do
        local source = have[name]
        if source and size + source.size <= Video.MAX_PACK and not Video.stale(source, name) then
            items[#items + 1] = { entry = source }
            size = size + source.size
        else
            local bytes, err, info = Video.check(name, Video.MAX_PACK - size)
            if bytes then
                items[#items + 1] = { name = name, info = info }
                size = size + bytes
            else
                complete = false
                notes[#notes + 1] = err
            end
        end
    end
    return items, notes, complete
end

local COPY = 1024 * 1024

---Writes a mod with its videos into a file a piece at a time, nothing joined in memory
---@param path string Files path, not a file the items copy from
---@param text string the mod without them (LF)
---@param items AtmoVideoItem[]
---@return boolean written
function Video.writeExport(path, text, items)
    local file = io.open((path:gsub("^%.%./", "")), "wb", true)
    if not file then
        MGE.say("can't write " .. path)
        return false
    end
    local function out(part) file:write(part) end
    local ok, err = pcall(function()
        out((text:gsub("\r?\n", "\r\n")) .. "\r\n")
        for _, item in ipairs(items) do
            local entry = item.entry
            if entry then
                local last = ""
                for at = entry.from, entry.to, COPY do
                    last = entry.read(at, math.min(COPY, entry.to - at + 1))
                    out(last)
                end
                if last:sub(-1) ~= "\n" then out("\r\n") end
            else
                Video.writeBlock(item.name, item.info, out)
            end
        end
    end)
    file:close()
    if not ok then MGE.say("couldn't write the video: " .. tostring(err)) end
    return ok
end

---------------------------------------------------------------------------------------------------- preview

---@type { set: AtmoPlayVideoSet, names: string[], source: string? }?
local preview = nil

function Video.close()
    if not preview then return end
    local set = preview.set
    preview = nil
    pcall(set.close, set)
end

---@return "stopped"|"playing"|"paused"
function Video.previewState()
    if not preview then return "stopped" end
    return preview.set:state()
end

---A preview of the videos `objects` show
---@param names string[]
local function open(names)
    local sound = Video.soundName()
    local own = false
    for _, name in ipairs(names) do own = own or name == sound end
    if not own then sound = names[1] end -- previewed alone: with its own sound
    local screens, mods = {}, {}
    for _, name in ipairs(names) do
        screens[#screens + 1] = { video = name, loop = Video.loops(name) }
        local entry = sourceVideo(name)
        if entry and entry.index and not Video.stale(entry, name) then -- else the folder's
            mods[name] = { read = entry.read, index = entry.index }
        end
    end
    local set, errors = Player.newSet(screens, mods, sound)
    for _, err in ipairs(errors) do MGE.say(tostring(err)) end
    if set then preview = { set = set, names = names, source = MGE.sourcePath } end
end

---Plays or pauses the preview; Play adds the videos of the selected screens to it (shown on every screen of theirs),
---"stopped" ends it
---@param wanted "playing"|"paused"|"stopped"
---@param objects FileParserEnvObj[]? the selected
function Video.preview(wanted, objects)
    if wanted == "stopped" then return Video.close() end
    if wanted == "playing" then
        if preview and preview.source ~= MGE.sourcePath then Video.close() end
        local names, have, added = {}, {}, false
        for _, name in ipairs(preview and preview.names or {}) do
            names[#names + 1], have[name] = name, true
        end
        for _, name in ipairs(Video.names(objects or {})) do
            if not have[name] then
                names[#names + 1], have[name], added = name, true, true
            end
        end
        if added then -- all start over together, as in game
            Video.close()
            open(names)
        end
    end
    if not preview then return end
    local set = preview.set
    local ok, err = pcall(wanted == "playing" and set.play or set.pause, set)
    if not ok then
        MGE.say("preview: " .. tostring(err))
        Video.close()
    end
end

---The screens as the players draw them
local function screenList()
    local out = {}
    for _, obj in ipairs(Video.screens()) do
        local p = obj.props
        local pos, s = Colliders.numbers(p.pos), Colliders.numbers(p.sides)
        out[#out + 1] = {
            video = nameOf(obj), pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 },
            size = { s[1] or 1, (s[2] or 1) + Video.FRONT, s[3] or 1 },
            rot = Driver.matrixTB(Colliders.frameOf(Colliders.numbers(p.rot))),
        }
    end
    return out
end

---draw3d
function Video.draw()
    if not preview then return end
    local shown = {}
    for _, name in ipairs(Video.names()) do shown[name] = true end
    local any = false
    for _, name in ipairs(preview.names) do any = any or shown[name] end
    if not any or MGE.sourcePath ~= preview.source then return Video.close() end
    local set = preview.set
    local ok, ended = pcall(function()
        for _, player in ipairs(set.players) do player.loop = Video.loops(player.name) end
        local over = set:update()
        set:draw(screenList())
        return over
    end)
    if not ok then
        MGE.say("preview stopped: " .. tostring(ended))
        Video.close()
    elseif ended and MGE.EditorRows then
        MGE.EditorRows.refreshProperties()
    end
end

add_hook("draw3d", Video.HOOKS, Video.draw)
table.insert(MGE.onQuit, function()
    Video.close()
    remove_hooks(Video.HOOKS)
end)

return Video
