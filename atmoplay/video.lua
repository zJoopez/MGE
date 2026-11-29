-- Video on atmo screens (docs/atmo-video-plan.md): an atmo box with "video <name>", thin in y, shows PNG frames
-- in real time with the game's music player. Frames come from the mod's "#atmovideo" block (tools/video_convert.ps1;
-- written one at a time into video/, which ships with the script: scripts can't create folders) or from
-- Toribash/custom/<name>/

local NS = ATMOPLAY_LOADING

---@class AtmoPlayVideoModule
local Video = {
    -- textures held: the shown one and the one before may still be queued for drawing
    SLOTS = 3,
    -- the face shows the image's own colors only boosted: its lit color is capped at them
    BOOST = 4,
}

local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local pairValue -- two base64 characters -> 12 bits

---@param s string base64 without whitespace
---@return string
function Video.decode(s)
    if not pairValue then
        pairValue = {}
        for i = 1, 64 do
            for j = 1, 64 do pairValue[ALPHABET:sub(i, i) .. ALPHABET:sub(j, j)] = (i - 1) * 64 + j - 1 end
        end
    end
    local padding = #s:match("=*$")
    if padding > 0 then s = s:sub(1, -padding - 1) .. string.rep("A", padding) end
    local out, n = {}, 0
    local floor, char = math.floor, string.char
    for i = 1, #s - 3, 4 do
        local v = pairValue[s:sub(i, i + 1)] * 4096 + pairValue[s:sub(i + 2, i + 3)]
        n = n + 1
        out[n] = char(floor(v / 65536), floor(v / 256) % 256, v % 256)
    end
    if padding > 0 and n > 0 then out[n] = out[n]:sub(1, 3 - padding) end
    return table.concat(out)
end

---Where each frame and the audio start in a block; the data stays in the one string till used
---@return table? source
local function fromBlock(block, name)
    local header = block:match("^[^\r\n]*")
    if header:match("name=([%w_-]+)") ~= name then return nil end
    local fps = tonumber(header:match("fps=(%d+)"))
    local finish = block:find("#atmovideo end", 1, true)
    if not fps or fps < 1 or not finish then return nil end
    local audio = block:find("#va", 1, true)
    local starts, at = {}, 1
    while true do
        at = block:find("#vf", at, true)
        if not at then break end
        starts[#starts + 1] = at
        at = at + 3
    end
    if #starts == 0 then return nil end
    starts[#starts + 1] = audio or finish
    local function data(first, past)
        local text = block:sub(first + 3, past - 1):gsub("#v ", "")
        return Video.decode((text:gsub("%s+", "")))
    end
    return {
        fps = fps, frames = #starts - 1,
        frame = function(i) return data(starts[i], starts[i + 1]) end,
        audio = audio and function() return data(audio, finish) end or nil,
    }
end

---Toribash/custom/<name>/, by its info.txt
---@return table? source
local function fromFolder(name)
    local file = io.open("custom/" .. name .. "/info.txt", "r", true)
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    local fps, frames = tonumber(text:match("fps (%d+)")), tonumber(text:match("frames (%d+)"))
    if not text:match("^atmovideo %d") or not fps or fps < 1 or not frames or frames < 1 then return nil end
    return {
        fps = fps, frames = frames, folder = "custom/" .. name .. "/",
        hasAudio = text:match("audio audio%.ogg") ~= nil,
    }
end

local function writeFile(path, data)
    local file = io.open(path, "wb")
    if not file then return false end
    file:write(data)
    file:close()
    return true
end

---@class AtmoPlayVideo
---@field name string
---@field state "stopped"|"playing"|"paused"
local Player = {}
Player.__index = Player

---@param name string the screens' "video <name>"
---@param block string? the mod's video block
---@return AtmoPlayVideo? video
---@return string? err
function Video.new(name, block)
    if not tostring(name):match("^[%w_-]+$") then return nil, "bad video name " .. tostring(name) end
    local source = (block and fromBlock(block, name)) or fromFolder(name)
    if not source then return nil, "no video " .. name .. " in the mod or in Toribash/custom/" end
    return setmetatable({ name = name, source = source, state = "stopped", slots = {}, slot = 0, written = {},
        dir = NS.scriptPath .. "video/" }, Player)
end

---Loads frame i into the next slot
function Player:show(i)
    if i == self.shown then return end
    self.shown = i
    local k = self.slot % Video.SLOTS + 1
    -- freed first: a path still loaded would give the old texture back
    if self.slots[k] then
        unload_texture(self.slots[k])
        self.slots[k] = nil
    end
    local path
    if self.source.folder then
        path = string.format("../../%sf%05d.png", self.source.folder, i)
    else
        path = self.dir .. "frame" .. k .. ".png"
        if not writeFile(path, self.source.frame(i)) then error("can't write " .. path, 0) end
        self.written[path] = true
    end
    local id = load_texture(path)
    if not id or id < 0 then return end -- the last frame stays
    for j, other in pairs(self.slots) do
        if other == id then self.slots[j] = nil end -- the same path again: one texture, one slot
    end
    self.slots[k], self.slot, self.texture = id, k, id
end

---@return string? path for the music player
function Player:musicPath()
    local source = self.source
    if source.folder then return source.hasAudio and source.folder .. "audio.ogg" or nil end
    if not source.audio then return nil end
    local path = self.dir .. "audio.ogg"
    if not self.written[path] then
        if not writeFile(path, source.audio()) then return nil end
        self.written[path] = true
    end
    return "data/script/" .. path
end

function Player:play()
    if self.state == "playing" then return end
    if self.state == "paused" then
        if self.music then run_cmd("music resume") end
        self.start = self.start + (os.clock_real() - self.pausedAt)
    else
        local path = self:musicPath()
        if path then run_cmd("music play " .. path) end
        self.music = path ~= nil
        self.start = os.clock_real()
    end
    self.state = "playing"
end

function Player:pause()
    if self.state ~= "playing" then return end
    if self.music then run_cmd("music pause") end
    self.state, self.pausedAt = "paused", os.clock_real()
end

function Player:stop()
    if self.state == "stopped" then return end
    if self.music then run_cmd("music stop") end
    self.state, self.music = "stopped", false
end

---Once a drawn frame: the frame due now (the first while stopped)
---@return boolean ended the video just played out
function Player:update()
    local index, ended = 1, false
    if self.state ~= "stopped" then
        local now = self.state == "paused" and self.pausedAt or os.clock_real()
        index = math.floor((now - self.start) * self.source.fps) + 1
        if index > self.source.frames then
            self:stop()
            index, ended = 1, true
        end
    end
    self:show(index)
    return ended
end

---draw3d
---@param screens table[] Drawer.split's
function Player:draw(screens)
    if not self.texture then return end
    set_color(Video.BOOST, Video.BOOST, Video.BOOST, 1)
    for _, s in ipairs(screens) do
        if s.video == self.name then
            draw_box_m(s.pos[1], s.pos[2], s.pos[3], s.size[1], s.size[2], s.size[3], s.rot, self.texture, s.noDepth)
        end
    end
    set_color(1, 1, 1, 1)
end

---Stops, frees the textures and empties the files written (scripts can't delete them)
function Player:close()
    self:stop()
    for _, id in pairs(self.slots) do unload_texture(id) end
    self.slots, self.texture, self.shown = {}, nil, nil
    for path in pairs(self.written) do writeFile(path, "") end
    self.written = {}
end

NS.Video = Video
return Video
