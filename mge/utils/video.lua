-- Video screens (docs/atmo-video-plan.md): attaching a converted video (Toribash/custom/<name>/, from
-- tools/video_convert.ps1) to atmo boxes, previewing it with Atmo Play's player, and the block Save puts in the mod.
-- A mod has one video: its screens share the name and the loop setting

local ModData = MGE.ModData
local Atmo = MGE.Atmo
local Colliders = MGE.AtmoPlay.Colliders
local Driver = MGE.AtmoPlay.Driver
local Player = MGE.AtmoPlay.Video

---@class MGEVideo
local Video = {
    FOLDER = "custom/",
    HOOKS = "mge_video",
    FRONT = 0.06, -- the preview's extra thickness: in front of MGE's own box and its highlight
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

---The folder's video as a mod block (as video_convert.ps1 writes it)
---@return string? block LF, without the last newline
---@return string? err
function Video.pack(name)
    local info = Video.folderInfo(name)
    if not info then return nil, "no video " .. tostring(name) .. " in Toribash/" .. Video.FOLDER end
    local lines = { string.format("#atmovideo 2 name=%s fps=%d frames=%d frame=%s texture=%s", name, info.fps,
        info.frames, info.frame, info.texture) }
    local function add(marker, file)
        local data = readRoot(Video.FOLDER .. name .. "/" .. file)
        if not data or data == "" then return false end
        lines[#lines + 1] = marker
        Video.encode(lines, data)
        return true
    end
    for i = 1, info.frames do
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

---@return string? name the mod's video: the first screen's
---@return boolean loop
function Video.current()
    local first = Video.screens()[1]
    if not first then return nil, false end
    return first.props.video:match("^%S+"), tostring(first.props.video_loop):match("^1") ~= nil
end

---@return boolean an atmo box (only boxes can be screens)
function Video.canShow(obj)
    return obj.kind == "atmo" and Colliders.shapeOf(obj.props.shape) == "box"
end

---Makes the boxes among `objects` screens of a video; the other screens switch to it (one video a mod)
---@return boolean changed
function Video.attach(objects, name)
    local _, loop = Video.current()
    local changed = false
    local function set(obj)
        local line = loop and "1" or nil
        if obj.props.video ~= name or obj.props.video_loop ~= line then
            obj.props.video, obj.props.video_loop = name, line
            changed = true
        end
    end
    for _, obj in ipairs(Video.screens()) do set(obj) end
    for _, obj in ipairs(objects) do
        if Video.canShow(obj) then set(obj) end
    end
    return changed
end

---@return boolean changed
function Video.detach(objects)
    local changed = false
    for _, obj in ipairs(objects) do
        if obj.props.video then
            obj.props.video, obj.props.video_loop = nil, nil
            changed = true
        end
    end
    return changed
end

---@return boolean changed
function Video.setLoop(on)
    local changed = false
    local line = on and "1" or nil
    for _, obj in ipairs(Video.screens()) do
        if obj.props.video_loop ~= line then
            obj.props.video_loop = line
            changed = true
        end
    end
    return changed
end

---@return string[] names the converted videos, and the one in the open mod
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
    add(Video.blockName(Atmo.videoBlock(MGE.sourcePath)))
    table.sort(names)
    return names
end

---The block Save writes: the screens' video (the source's copied, else packed from custom/)
---@param source string? the source's block
---@return string? block
---@return string? message
function Video.saveBlock(source)
    local name = Video.current()
    local had = Video.blockName(source)
    if name then
        if had == name and not Video.stale(source, name) then return source, "video kept: " .. name end
        local packed, err = Video.pack(name)
        if packed then return packed, "video packed: " .. name end
        if had == name then return source, "video kept: " .. name .. " (" .. err .. ")" end
        return source, err .. (had and ("; the mod keeps " .. had) or "")
    end
    if not had then return source, nil end
    -- no screen: dropped only when it can be packed again
    if Video.folderInfo(had) then return nil, "video " .. had .. " left out: no screen shows it" end
    return source, "video kept: " .. had .. " (no screen shows it)"
end

---------------------------------------------------------------------------------------------------- preview

---@type { player: AtmoPlayVideo, name: string, source: string? }?
local preview = nil

function Video.close()
    if not preview then return end
    local player = preview.player
    preview = nil
    pcall(player.close, player)
end

---@return "stopped"|"playing"|"paused"
function Video.previewState()
    return preview and preview.player.state or "stopped"
end

---Plays or pauses the mod's video on its screens; "stopped" ends the preview
---@param wanted "playing"|"paused"|"stopped"
function Video.preview(wanted)
    if wanted == "stopped" then return Video.close() end
    local name = Video.current()
    if preview and (preview.name ~= name or preview.source ~= MGE.sourcePath) then Video.close() end
    if not preview then
        if wanted ~= "playing" or not name then return end
        local block = Atmo.videoBlock(MGE.sourcePath)
        if block and Video.stale(block, name) then block = nil end -- what Save would write
        local player, err = Player.new(name, block)
        if not player then return MGE.say(tostring(err)) end
        preview = { player = player, name = name, source = MGE.sourcePath }
    end
    local player = preview.player
    local ok, err = pcall(wanted == "playing" and player.play or player.pause, player)
    if not ok then
        MGE.say("preview: " .. tostring(err))
        Video.close()
    end
end

---The screens as the player draws them
local function screenList(name)
    local out = {}
    for _, obj in ipairs(Video.screens()) do
        local p = obj.props
        local pos, s = Colliders.numbers(p.pos), Colliders.numbers(p.sides)
        out[#out + 1] = {
            video = name, pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 },
            size = { s[1] or 1, (s[2] or 1) + Video.FRONT, s[3] or 1 },
            rot = Driver.matrixTB(Colliders.frameOf(Colliders.numbers(p.rot))),
        }
    end
    return out
end

---draw3d
function Video.draw()
    if not preview then return end
    local name, loop = Video.current()
    if name ~= preview.name or MGE.sourcePath ~= preview.source then return Video.close() end
    local player = preview.player
    local ok, ended = pcall(function()
        player.loop = loop
        local over = player:update()
        player:draw(screenList(name))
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
