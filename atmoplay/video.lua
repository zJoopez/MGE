-- Video on atmo screens (docs/atmo-video-plan.md): an atmo box with "video <name>", thin in y, shows PNG frames
-- in real time with the game's music player. Frames come from the mod's "#atmovideo" block (tools/video_convert.ps1;
-- written one at a time into video/, which ships with the script: scripts can't create folders) or from
-- Toribash/custom/<name>/

local NS = ATMOPLAY_LOADING

---@class AtmoPlayVideoModule
local Video = {
    PER = 4, -- video frames a texture
    -- textures held: the shown one and the one before may still be queued for drawing
    SLOTS = 3,
    -- set_color's boost for the picture (docs/atmo-video-plan.md, Brightness). Shaders off: the lit color is capped
    -- at the image's own, x4 fills it at any facing. Shaders on: uncapped, lit LIT_BASE + LIT_DIR x the face's
    -- facing along the shader's ambient light dir (0..1; measured on default.inc), so each screen gets 1 / that
    BOOST = 4,
    LIT_BASE = 0.69,
    LIT_DIR = 0.31,
    -- the picture is a flat box at the screen's front (its back face isn't drawn: the game culls them), the rest of
    -- the screen a black box starting just behind it. A box's other faces show other parts of the texture (other
    -- frames: they flickered along the edges), so they get no area
    FLAT = 0.00001,
    RECESS = 0.01, -- 0.001 z-fought: the black flickered through the picture at some angles
    -- videos yield while the game is slow without them: under ~57 fps (until over ~59: a game capped at 60 isn't
    -- slow), then each loads at most twice a second
    SLOW_FRAME = 1 / 57,
    RECOVERED_FRAME = 1 / 59,
    YIELD_EVERY = 0.5,
    ---Dev builds only (debuglog.lua's timing): ms to get a frame's data, write it, load it
    ---@type fun(readMs: number, writeMs: number, loadMs: number, frame: integer)?
    measure = nil,
}

-- A block's data is near-raw bytes in "#v " lines: "=" escapes NUL, LF, CR, Ctrl-Z (end of file to Windows text
-- reads) and itself. It can hold "#vf": markers count only after a line break, which data never has
local UNESCAPE = { ["0"] = "\0", n = "\n", r = "\r", z = "\26", ["="] = "=" }

---@param text string an item's "#v " lines, from the first one's "#" up to the next marker's line break
---@return string bytes
function Video.decode(text)
    return (text:gsub("\r$", ""):sub(4):gsub("\r?\n#v ", ""):gsub("=(.)", UNESCAPE))
end

-- A texture holds 4 video frames, one a quarter of its height; a box face shows one quarter, picked by
-- turning the box: these are applied after the screen's own rotation (strip 1: as is). 2 and 4 swap the box's y
-- and z sides. Strips 3 and 4 are stored turned 180, as their faces show them
local SLICE_TURNS = {
    [2] = { { 1, 0, 0 }, { 0, 0, 1 }, { 0, -1, 0 } }, -- x -90
    [3] = { { -1, 0, 0 }, { 0, -1, 0 }, { 0, 0, 1 } }, -- z 180
    [4] = { { -1, 0, 0 }, { 0, 0, -1 }, { 0, -1, 0 } }, -- z 180, then x -90
}

---The rotation and box sides that put a texture's strip on a screen's front
---@param screen { rot: table, size: number[], turned: table? } rot a MatrixTB
---@return table rot
---@return number[] size
function Video.slice(screen, strip)
    local turn = SLICE_TURNS[strip]
    if not turn then return screen.rot, screen.size end
    screen.turned = screen.turned or {}
    local found = screen.turned[strip]
    if not found then
        local m, s = screen.rot, screen.size
        local rows = { { m.r0, m.r1, m.r2 }, { m.r4, m.r5, m.r6 }, { m.r8, m.r9, m.r10 } }
        local r = {}
        for i = 1, 3 do
            r[i] = {}
            for j = 1, 3 do
                r[i][j] = rows[i][1] * turn[1][j] + rows[i][2] * turn[2][j] + rows[i][3] * turn[3][j]
            end
        end
        found = {
            rot = { r0 = r[1][1], r1 = r[1][2], r2 = r[1][3], r3 = 0, r4 = r[2][1], r5 = r[2][2], r6 = r[2][3], r7 = 0,
                r8 = r[3][1], r9 = r[3][2], r10 = r[3][3], r11 = 0, r12 = 0, r13 = 0, r14 = 0, r15 = 1 },
            size = strip == 3 and s or { s[1], s[3], s[2] },
        }
        screen.turned[strip] = found
    end
    return found.rot, found.size
end

---A block's index (tests and blocks held as strings; mod files are scanned by Format.scanVideos)
---@param text string
---@param from integer? where its "#atmovideo" line starts, default 1
---@return table?
function Video.index(text, from)
    for _, video in ipairs(NS.Format.videoRanges(text)) do
        if video.from == (from or 1) then return video.index end
    end
    return nil
end

---@param read fun(first: integer, last: integer): string the indexed text's bytes
local function blockSource(index, read)
    local first, last, audio = index.first, index.last, index.audio
    return {
        -- frame(i): texture i's bytes
        fps = index.fps, frames = math.min(index.frames, #first * Video.PER),
        frame = function(i) return Video.decode(read(first[i], last[i])) end,
        audio = audio and function() return Video.decode(read(audio[1], audio[2])) end or nil,
    }
end

---A block held as a string, or one left in the mod file: { read = Format.fileReader's, index = Format.scanVideos' },
---read a frame at a time
---@param mod string|table|nil
---@return table? source
local function fromMod(mod, name)
    local read, index
    if type(mod) == "string" then
        read, index = NS.Format.reader(mod), Video.index(mod)
    elseif mod then
        read, index = mod.read, mod.index
    end
    if not index or index.name ~= name then return nil end
    return blockSource(index, function(a, b) return read(a, b - a + 1) end)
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
    if not text:match("\nper 4") then return nil, name .. " was converted by an older version: convert it again" end
    return {
        fps = fps, frames = frames, folder = "custom/" .. name .. "/",
        hasAudio = text:match("audio audio%.ogg") ~= nil,
    }
end

-- Writing into a missing folder crashes the game: the write folder is checked by the file shipped in it
local function hasFolder(dir)
    local file = io.open(dir .. "readme.txt", "r")
    if file then file:close() end
    return file ~= nil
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
---@field loop boolean? starts over at the end
---@field silent boolean? its sound isn't played (another video's is)
local Player = {}
Player.__index = Player

---@param name string the screens' "video <name>"
---@param mod string|table|nil the mod's video (fromMod)
---@return AtmoPlayVideo? video
---@return string? err
function Video.new(name, mod)
    if not tostring(name):match("^[%w_-]+$") then return nil, "bad video name " .. tostring(name) end
    local source, err = fromMod(mod, name), nil
    if not source then source, err = fromFolder(name) end
    if not source then return nil, err or "no video " .. name .. " in the mod or in Toribash/custom/" end
    return setmetatable({ name = name, source = source, state = "stopped", slots = {}, paths = {}, slot = 0, written = {},
        dir = ((NS.scriptPath .. "video/"):gsub("[^/]+/%.%./", "")) }, Player) -- the game's io.open can't do "../"
end

---Shows video frame i: loads its texture into the next slot unless it's the one shown
function Player:show(i)
    local strip = (i - 1) % Video.PER + 1
    i = math.floor((i - 1) / Video.PER) + 1 -- the texture's number from here on
    if i == self.shown then
        if self.loaded == i then self.strip = strip end
        return
    end
    self.shown = i
    local k = self.slot % Video.SLOTS + 1
    -- freed first: a path still loaded would give the old texture back
    if self.slots[k] then
        unload_texture(self.slots[k])
        self.slots[k], self.paths[k] = nil, nil
    end
    local measure = Video.measure
    local path, t0, t1, t2
    if measure then t0 = os.clock_real() end
    if self.source.folder then
        path = string.format("../../%sf%05d.png", self.source.folder, i)
        t1 = t0
    else
        if not hasFolder(self.dir) then error("the folder " .. self.dir .. " is missing (unzip Atmo Play again)", 0) end
        path = self.dir .. self.name .. "_" .. k .. ".png"
        local data = self.source.frame(i)
        if measure then t1 = os.clock_real() end
        if not writeFile(path, data) then error("can't write " .. path, 0) end
        self.written[path] = true
    end
    if measure then t2 = os.clock_real() end
    local id = load_texture(path)
    if measure then measure((t1 - t0) * 1000, (t2 - t1) * 1000, (os.clock_real() - t2) * 1000, i) end
    if not id or id < 0 then return end -- the last frame stays
    for j, other in pairs(self.slots) do
        if other == id then self.slots[j], self.paths[j] = nil, nil end -- the same path again: one texture, one slot
    end
    self.slots[k], self.paths[k], self.slot, self.texture = id, path, k, id
    self.loaded, self.strip = i, strip
end

---@return string? path for the music player
function Player:musicPath()
    local source = self.source
    if source.folder then return source.hasAudio and source.folder .. "audio.ogg" or nil end
    if not source.audio then return nil end
    local path = self.dir .. self.name .. ".ogg"
    if not self.written[path] then
        if not hasFolder(self.dir) then return nil end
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
        local path = nil
        if not self.silent then path = self:musicPath() end
        if path then run_cmd("music play " .. path) end
        self.music, self.musicFile = path ~= nil, path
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

---Once a drawn frame: the frame due now (the first while stopped). Time runs on whether it's loaded or not
---@param visible boolean? false: no screen of it can be seen, nothing loaded (but a first texture)
---@param mayLoad boolean? false: another video loaded this drawn frame, wait for the next
---@return boolean ended the video just played out
---@return boolean loaded a texture was loaded
function Player:update(visible, mayLoad)
    local index, ended = 1, false
    if self.state ~= "stopped" then
        local now = self.state == "paused" and self.pausedAt or os.clock_real()
        index = math.floor((now - self.start) * self.source.fps) + 1
        if index > self.source.frames then
            index = 1
            if self.loop and self.state == "playing" then
                if self.music then run_cmd("music play " .. self.musicFile) end
                self.start = now
            else
                self:stop()
                ended = true
            end
        end
    end
    -- a texture due: only a visible one's, one a drawn frame across the videos
    if math.floor((index - 1) / Video.PER) + 1 ~= self.shown then
        if (visible == false and self.texture) or mayLoad == false then return ended, false end
        self:show(index)
        return ended, true
    end
    self:show(index) -- same texture: its strip
    return ended, false
end

-- default.inc's ambient_light_dir, when the shader's can't be read
local DEFAULT_LIGHT = { 0, 0.70710678, 0.70710678 }

---The light the pictures are boosted against: the shader's ambient light dir (unit), nil with shaders off
---@return number[]?
function Video.shadedLight()
    local ok, shaders = pcall(get_option, "shaders")
    if not ok or not tonumber(shaders) or tonumber(shaders) == 0 then return nil end
    local got, v = pcall(get_shader_option, 8)
    if not got or type(v) ~= "table" then return DEFAULT_LIGHT end
    local x, y, z = tonumber(v[1] or v.r), tonumber(v[2] or v.g), tonumber(v[3] or v.b)
    local l = x and y and z and math.sqrt(x * x + y * y + z * z) or 0
    if l < 1e-6 then return DEFAULT_LIGHT end
    return { x / l, y / l, z / l }
end

---set_color's boost for a screen's picture
---@param m table the screen's rotation (MatrixTB): its picture faces -y
---@param light number[]? Video.shadedLight()'s
---@return number
function Video.boost(m, light)
    if not light then return Video.BOOST end
    local facing = -(m.r1 * light[1] + m.r5 * light[2] + m.r9 * light[3])
    facing = math.min(math.max(facing, 0), 1) -- facing away: not measured, kept at side-on's
    return 1 / (Video.LIT_BASE + Video.LIT_DIR * facing)
end

---draw3d
---@param screens table[] Drawer.split's
function Player:draw(screens)
    if not self.texture then return end
    local light = Video.shadedLight()
    for _, s in ipairs(screens) do
        if s.video == self.name then
            -- the box is thin in y, its front -y: m's second column points to the back
            local p, m, w, d, h = s.pos, s.rot, s.size[1], s.size[2], s.size[3]
            local skin, recess = Video.FLAT, math.min(Video.RECESS, d / 2)
            local front = (skin - d) / 2
            local rot = Video.slice(s, self.strip)
            local side = self.strip == 2 or self.strip == 4 -- turned onto its z face: y and z trade places
            local boost = Video.boost(m, light)
            set_color(boost, boost, boost, 1)
            draw_box_m(p[1] + m.r1 * front, p[2] + m.r5 * front, p[3] + m.r9 * front,
                w, side and h or skin, side and skin or h, rot, self.texture, s.noDepth)
            set_color(0, 0, 0, 1)
            draw_box_m(p[1] + m.r1 * recess / 2, p[2] + m.r5 * recess / 2, p[3] + m.r9 * recess / 2,
                w, d - recess, h, m, nil, s.noDepth)
        end
    end
    set_color(1, 1, 1, 1)
end

---After a graphics reload (resolution_changed) the held ids name other textures: screens swapped videos. Each
---slot's path loaded again gives its own (the old ids aren't unloaded: they're no longer ours), as MGE's icons
function Player:reloadTextures()
    for k, path in pairs(self.paths) do
        local id = load_texture(path)
        if id and id >= 0 then self.slots[k] = id else self.slots[k], self.paths[k] = nil, nil end
    end
    self.texture = self.slots[self.slot]
    if not self.texture then self.shown, self.loaded = nil, nil end -- loads again when next due
end

---Stops, frees the textures and empties the files written (scripts can't delete them)
function Player:close()
    self:stop()
    for _, id in pairs(self.slots) do unload_texture(id) end
    self.slots, self.paths, self.texture, self.shown, self.loaded = {}, {}, nil, nil, nil
    for path in pairs(self.written) do writeFile(path, "") end
    self.written = {}
end

---------------------------------------------------------------------------------------------------- a mod's videos

---@class AtmoPlayVideoSet one player a video, played, paused and stopped together; one of them has the sound
---@field players AtmoPlayVideo[]
---@field slow boolean? the game is slow: videos yield
local Set = {}
Set.__index = Set

---@param screens { video: string, loop: boolean?, sound: boolean?, off: boolean? }[] off ones get no player
---@param mods table<string, string|table>? each video's data in the mod (Video.new)
---@param sound string? whose sound plays: default the first screen marked for it, else the first screen's
---@return AtmoPlayVideoSet? set nil when none can play
---@return string[] errors
function Video.newSet(screens, mods, sound)
    local on = {}
    for _, s in ipairs(screens) do
        if not s.off then on[#on + 1] = s end
    end
    screens = on
    for _, s in ipairs(screens) do
        if not sound and s.sound then sound = s.video end
    end
    sound = sound or (screens[1] and screens[1].video)
    local players, seen, errors = {}, {}, {}
    for _, s in ipairs(screens) do
        if not seen[s.video] then
            seen[s.video] = true
            local player, err = Video.new(s.video, mods and mods[s.video])
            if player then
                player.loop, player.silent = s.loop, s.video ~= sound
                players[#players + 1] = player
            else
                errors[#errors + 1] = err
            end
        end
    end
    if #players == 0 then return nil, errors end
    return setmetatable({ players = players }, Set), errors
end

---@return "stopped"|"playing"|"paused"
function Set:state()
    local state = "stopped"
    for _, player in ipairs(self.players) do
        if player.state == "playing" then return "playing" end
        if player.state == "paused" then state = "paused" end
    end
    return state
end

function Set:play()
    local state = self:state()
    if state == "playing" then return end
    for _, player in ipairs(self.players) do
        -- resuming leaves the ones that had played out
        if state == "stopped" or player.state == "paused" then player:play() end
    end
end

function Set:pause()
    for _, player in ipairs(self.players) do player:pause() end
end

function Set:stop()
    for _, player in ipairs(self.players) do player:stop() end
end

---The frame times that count as slow and recovered: a player capping the game at 60 or less is measured against
---their cap, which they can change any time
---@return number slow
---@return number recovered
function Video.slowFrames()
    local ok, cap = pcall(function() return tonumber(get_option("fpscap")) end)
    if ok and cap and cap > 0 and cap <= 60 then return 1 / (cap * 0.9), 1 / (cap * 0.94) end
    return Video.SLOW_FRAME, Video.RECOVERED_FRAME
end

-- the game's drawn frames without the videos' own loading (smoothed): whether to yield
function Set:pace(now)
    if not self.capRead or now - self.capRead >= 1 then
        self.capRead = now
        self.slowFrame, self.recoveredFrame = Video.slowFrames()
    end
    if self.last then
        local frame = math.max(math.min(now - self.last - (self.spent or 0), 0.1), 0)
        self.frame = (self.frame or 0) + (frame - (self.frame or 0)) * 0.05
        self.slow = self.frame > (self.slow and self.recoveredFrame or self.slowFrame)
    end
    self.last, self.spent = now, 0
end

---Once a drawn frame. At most one video loads a texture in it (their hitches don't add up; whose turn goes round),
---and videos nobody can see load none
---@param screens table[]? with isSeen
---@param isSeen (fun(screen: table): boolean)? whether a screen's picture can be seen
---@return boolean ended the last one playing just played out
function Set:update(screens, isSeen)
    local before = self:state()
    local now = os.clock_real()
    self:pace(now)
    local count, first, used = #self.players, self.turn or 1, false
    for k = 0, count - 1 do
        local i = (first - 1 + k) % count + 1
        local player = self.players[i]
        local visible = true
        if isSeen then
            visible = false
            for _, s in ipairs(screens or {}) do
                if s.video == player.name and isSeen(s) then
                    visible = true
                    break
                end
            end
        end
        local due = not self.slow or not player.texture or now - (player.loadedAt or 0) >= Video.YIELD_EVERY
        local _, loaded = player:update(visible, not used and due)
        if loaded then
            used, self.turn, player.loadedAt = true, i % count + 1, now
            self.spent = os.clock_real() - now
        end
    end
    return before ~= "stopped" and self:state() == "stopped"
end

---Whether a screen's picture can be seen from `eye`: from its front (-y; the back is black) and on screen
---@param screen table Drawer.split's
---@param eye number[]
---@param onScreen fun(x: number, y: number, z: number, radius: number): boolean
---@return boolean
function Video.isSeen(screen, eye, onScreen)
    local p, m, s = screen.pos, screen.rot, screen.size
    if (eye[1] - p[1]) * -m.r1 + (eye[2] - p[2]) * -m.r5 + (eye[3] - p[3]) * -m.r9 <= 0 then return false end
    return onScreen(p[1], p[2], p[3], math.sqrt(s[1] * s[1] + s[2] * s[2] + s[3] * s[3]) / 2)
end

---draw3d: the players' screens; the others (off, missing, or no set: videos off) black
---@param set AtmoPlayVideoSet?
---@param screens table[]
function Video.drawScreens(set, screens)
    local playing = {}
    for _, player in ipairs(set and set.players or {}) do
        if player.texture then
            playing[player.name] = true
            player:draw(screens)
        end
    end
    set_color(0, 0, 0, 1)
    for _, s in ipairs(screens) do
        if not playing[s.video] then
            draw_box_m(s.pos[1], s.pos[2], s.pos[3], s.size[1], s.size[2], s.size[3], s.rot, nil, s.noDepth)
        end
    end
    set_color(1, 1, 1, 1)
end

---draw3d
function Set:draw(screens)
    Video.drawScreens(self, screens)
end

function Set:close()
    for _, player in ipairs(self.players) do player:close() end
end

---resolution_changed
function Set:reloadTextures()
    for _, player in ipairs(self.players) do player:reloadTextures() end
end



NS.Video = Video
return Video
