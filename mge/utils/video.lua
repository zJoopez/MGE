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
    -- a mod's videos together: packing far bigger ones runs the game out of memory (1.7 GB crashed it). Mods
    -- up to ~70 MB were loaded in game
    MAX_PACK = 80 * 1024 * 1024,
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
        per = tonumber(text:match("\nper (%d+)")) or 1, -- video frames a texture
    }
    local w, h = text:match("frame (%d+) (%d+)")
    local tw, th = text:match("texture (%d+) (%d+)")
    if not (info.fps and info.frames and w and tw) then return nil end
    info.frame, info.texture = w .. "x" .. h, tw .. "x" .. th
    return info
end

---@return string? name the video in a mod's block
function Video.blockName(block)
    return block and block:match("^#atmovideo %d+ name=([%w_-]+)")
end

---Whether the folder holds something else than the block (converted again): compared by header and first frame
function Video.stale(block, name)
    local info = Video.folderInfo(name)
    if not info then return false end
    local header = block:match("^[^\n]*")
    for _, key in ipairs({ "fps", "frames", "frame", "texture" }) do
        if header:match(" " .. key .. "=([%dx]+)") ~= tostring(info[key]) then return true end
    end
    if (header:match(" per=(%d+)") or "1") ~= tostring(info.per) then return true end
    local index = Player.index(block, 1)
    if not index then return true end
    return Player.decode(block:sub(index.first[1], index.last[1])) ~= readRoot(Video.FOLDER .. name .. "/f00001.png")
end

-- the escapes Player.decode undoes
local ESCAPE = { ["\0"] = "=0", ["\n"] = "=n", ["\r"] = "=r", ["\26"] = "=z", ["="] = "==" }
local LINE = 240

---Adds data's "#v " lines
---@param lines string[]
function Video.encode(lines, data)
    local text = data:gsub("[%z\n\r\26=]", ESCAPE)
    for i = 1, #text, LINE do lines[#lines + 1] = "#v " .. text:sub(i, i + LINE - 1) end
end

---Whether a converted video's files are bigger than `limit` bytes (without reading them)
local function biggerThan(name, info, limit)
    local total = 0
    local function add(file)
        local handle = io.open(Video.FOLDER .. name .. "/" .. file, "rb", true)
        if not handle then return end
        total = total + (handle:seek("end") or 0)
        handle:close()
    end
    if info.audio then add("audio.ogg") end
    for i = 1, math.ceil(info.frames / info.per) do
        add(string.format("f%05d.png", i))
        if total > limit then return true end
    end
    return total > limit
end

---The folder's video as a mod block (as video_convert.ps1 writes it)
---@param limit integer? bytes of files at most, default MAX_PACK
---@return string? block LF, without the last newline
---@return string? err
function Video.pack(name, limit)
    local info = Video.folderInfo(name)
    if not info then return nil, "no video " .. tostring(name) .. " in Toribash/" .. Video.FOLDER end
    if biggerThan(name, info, limit or Video.MAX_PACK) then
        return nil, string.format("%s is too big for a mod (%d MB for all videos): convert it smaller", name,
            math.floor(Video.MAX_PACK / 1048576))
    end
    local per = info.per > 1 and " per=" .. info.per or ""
    local lines = { string.format("#atmovideo 2 name=%s fps=%d frames=%d%s frame=%s texture=%s", name, info.fps,
        info.frames, per, info.frame, info.texture) }
    local function add(marker, file)
        local data = readRoot(Video.FOLDER .. name .. "/" .. file)
        if not data or data == "" then return false end
        lines[#lines + 1] = marker
        Video.encode(lines, data)
        return true
    end
    for i = 1, math.ceil(info.frames / info.per) do
        local file = string.format("f%05d.png", i)
        if not add("#vf", file) then return nil, name .. ": " .. file .. " is missing" end
    end
    if info.audio and not add("#va", "audio.ogg") then return nil, name .. ": audio.ogg is missing" end
    lines[#lines + 1] = "#atmovideo end"
    return table.concat(lines, "\n")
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

---@return string? block a video's in the open mod's file
local function sourceBlock(name)
    for _, each in ipairs(Atmo.videoBlocks(MGE.sourcePath)) do
        if each.name == name then return each.block end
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
    for _, each in ipairs(Atmo.videoBlocks(MGE.sourcePath)) do add(each.name) end
    table.sort(names)
    return names
end

---@return number height over width of a video's picture (custom/, else the open mod's), 3 / 4 when unknown
function Video.aspect(name)
    local info = Video.folderInfo(name)
    local size = info and info.frame
    if not size then
        local block = sourceBlock(name)
        if block then size = block:match("^[^\n]* frame=(%d+x%d+)") end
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

---The blocks Save writes: one for each video the screens show (the source's copied, else packed from custom/)
---@param sources { name: string, block: string }[] the source file's
---@return string? blocks
---@return string[] messages
function Video.saveBlocks(sources)
    local have = {}
    for _, each in ipairs(sources) do have[each.name] = each.block end
    local out, notes, used = {}, {}, {}
    local size = 0 -- of the blocks so far
    for _, name in ipairs(Video.names()) do
        used[name] = true
        local source = have[name]
        if source and not Video.stale(source, name) then
            out[#out + 1] = source
            notes[#notes + 1] = "video kept: " .. name
        else
            local packed, err = Video.pack(name, Video.MAX_PACK - size)
            if packed then
                out[#out + 1] = packed
                notes[#notes + 1] = "video packed: " .. name
            elseif source then
                out[#out + 1] = source
                notes[#notes + 1] = "video kept: " .. name .. " (" .. err .. ")"
            else
                notes[#notes + 1] = err
            end
        end
        size = 0
        for _, block in ipairs(out) do size = size + #block end
    end
    -- no screen shows it: dropped only when it can be packed again
    for _, each in ipairs(sources) do
        if not used[each.name] then
            if Video.folderInfo(each.name) then
                notes[#notes + 1] = "video " .. each.name .. " left out: no screen shows it"
            else
                out[#out + 1] = each.block
                notes[#notes + 1] = "video kept: " .. each.name .. " (no screen shows it)"
            end
        end
    end
    if #out == 0 then return nil, notes end
    return table.concat(out, "\n"), notes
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
        local block = sourceBlock(name)
        if block and not Video.stale(block, name) then mods[name] = block end -- what Save would write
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
