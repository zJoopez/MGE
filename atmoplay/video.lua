-- Video on atmo screens (docs/atmo-video-plan.md): an atmo box with "video <name>", thin in y, shows PNG frames
-- in real time with the game's music player. Frames come from the mod's "#atmovideo" block (tools/video_convert.ps1;
-- written one at a time into video/, which ships with the script: scripts can't create folders) or from a converted
-- folder (Video.folders: the players' videos/<name>/, MGE's assets/videos/<name>/)

local NS = ATMOPLAY_LOADING

---@class AtmoPlayVideoModule
local Video = {
    PER = 4, -- video frames a texture
    -- textures and their files: the shown one, the one before (may still be queued for drawing), and the next one's
    -- file written ahead (Player:prepare)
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
    ---Dev builds only (debuglog.lua's timing): ms to get a frame's data, write it, load it; ahead: written in an
    ---earlier frame (Player:prepare)
    ---@type fun(readMs: number, writeMs: number, loadMs: number, texture: integer, div: integer, ahead: boolean)?
    measure = nil,
}

-- A block's data is near-raw bytes in "#v " lines: "=" escapes NUL, LF, CR, Ctrl-Z (end of file to Windows text
-- reads) and itself. It can hold "#vf": markers count only after a line break, which data never has
local UNESCAPE = { ["=0"] = "\0", ["=n"] = "\n", ["=r"] = "\r", ["=z"] = "\26", ["=="] = "=" }

---Plain finds, not patterns: an unanchored pattern is tried at every byte (a 720p texture 11.7 ms, now 5.6)
---@param text string an item's "#v " lines, from the first one's "#" up to the next marker's line break
---@return string bytes
function Video.decode(text)
    if text:byte(-1) == 13 then text = text:sub(1, -2) end
    local parts, n, at = {}, 0, 4
    while true do
        local i = text:find("\n#v ", at, true)
        n = n + 1
        if not i then
            parts[n] = text:sub(at)
            break
        end
        parts[n] = text:sub(at, text:byte(i - 1) == 13 and i - 2 or i - 1)
        at = i + 4
    end
    return (table.concat(parts):gsub("=.", UNESCAPE))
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
        local Mat3, s = NS.Mat3, screen.size
        found = {
            rot = Mat3.toTB(Mat3.mul(Mat3.fromTB(screen.rot), turn)),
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

---@class AtmoPlayVideoSource
---@field fps integer
---@field frames integer
---@field divs integer[] the sizes there are, full first: 1, then 2 and 4 (half, quarter height)
---@field height integer? the full size's frame height in pixels (picking a size needs it)
---@field frame (fun(i: integer, div: integer): string)? texture i's bytes at a size (the mod's)
---@field audio (fun(): string)?
---@field folder string? its converted folder under data/script, "/" at the end (files instead of frame / audio)
---@field hasAudio boolean?

---@param index AtmoVideoIndex
---@param read fun(first: integer, last: integer): string the indexed text's bytes
---@return AtmoPlayVideoSource
local function blockSource(index, read)
    local audio, byDiv, divs = index.audio, {}, {}
    for _, size in ipairs(index.sizes) do
        byDiv[size.div] = size
        divs[#divs + 1] = size.div
    end
    return {
        fps = index.fps, frames = math.min(index.frames, #index.first * Video.PER), divs = divs, height = index.height,
        frame = function(i, div)
            local size = byDiv[div] or byDiv[1]
            return Video.decode(read(size.first[i], size.last[i]))
        end,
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

---A converted folder's sizes (info.txt's "sizes 1 2 4"; none: the full size only)
---@param text string info.txt
---@return integer[] divs full first
function Video.folderDivs(text)
    local divs = { 1 }
    for div in (text:match("\nsizes ([%d ]+)") or ""):gmatch("%d+") do
        if tonumber(div) > 1 then divs[#divs + 1] = tonumber(div) end
    end
    table.sort(divs)
    return divs
end

---A folder texture's file: f00001.png at full size, f00001_2.png at half...
---@return string
function Video.textureFile(i, div)
    if div == 1 then return string.format("f%05d.png", i) end
    return string.format("f%05d_%d.png", i, div)
end

---Under data/script, without ../ (the game's io.open refuses it)
local function normalized(path)
    local out, n = path, 1
    while n > 0 do out, n = out:gsub("[^/]+/%.%./", "", 1) end
    return out
end

-- Converted video folders, this copy's first: the players' (videos/ beside ap.lua: a mod and its video folders
-- shared apart) and MGE's assets/videos (a dev copy, or Atmo Play from mge.zip); then the release copies' (where
-- atmoplay.zip and mge.zip unzip, atmoplay/ in older releases). MGE gives its copy of this module its own
---@type string[]?
Video.FOLDERS = nil

---@return string[] folders under data/script, "/" at the end
function Video.folders()
    if Video.FOLDERS then return Video.FOLDERS end
    local root = (NS.scriptPath:gsub("atmoplay/$", "")) -- the folder ap.lua is in
    local list, seen = {}, {}
    local dirs = { root .. "videos/", root .. "mge/assets/videos/", "ap/videos/", "atmoplay/videos/",
        "mge/mge/assets/videos/" }
    for _, dir in ipairs(dirs) do
        dir = normalized(dir)
        if not seen[dir] then seen[dir], list[#list + 1] = true, dir end
    end
    return list
end

---A converted folder (Video.folders), by its info.txt
---@return AtmoPlayVideoSource? source
---@return string? err
local function fromFolder(name)
    local file, folder
    for _, dir in ipairs(Video.folders()) do
        folder = dir .. name .. "/"
        file = io.open(folder .. "info.txt", "r")
        if file then break end
    end
    if not file then return nil end
    local text = file:read("*a")
    file:close()
    local fps, frames = tonumber(text:match("fps (%d+)")), tonumber(text:match("frames (%d+)"))
    if not text:match("^atmovideo %d") or not fps or fps < 1 or not frames or frames < 1 then return nil end
    if not text:match("\nper 4") then return nil, name .. " was converted by an older version: convert it again" end
    return {
        fps = fps, frames = frames, folder = folder, divs = Video.folderDivs(text),
        height = tonumber(text:match("\nframe %d+ (%d+)")), hasAudio = text:match("audio audio%.ogg") ~= nil,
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

-- a 1x1 white PNG: frames are PNG, which 5.76's load_texture can't read (TGA only; 5.78 reads both)
local PNG_CHECK = "\137\80\78\71\13\10\26\10\0\0\0\13\73\72\68\82\0\0\0\1\0\0\0\1\8\2\0\0\0\144\119\83\222\0\0\0" ..
    "\15\73\68\65\84\120\1\1\4\0\251\255\0\255\255\255\5\254\2\254\73\102\110\43\0\0\0\0\73\69\78\68\174\66\96\130"
---@type boolean? the game loads PNG, asked once a load (nil: not yet)
Video.pngLoads = nil

---Whether this game can show video frames (loads PNG textures). Unknown (no video folder, can't write) counts as
---yes: playing says what's wrong then
---@return boolean
function Video.canShow()
    if Video.pngLoads ~= nil then return Video.pngLoads end
    local dir = normalized(NS.scriptPath .. "video/")
    local path = dir .. "png_check.png"
    if not (hasFolder(dir) and writeFile(path, PNG_CHECK)) then return true end
    local id = load_texture(path)
    Video.pngLoads = type(id) == "number" and id >= 0
    if Video.pngLoads then unload_texture(id) end
    return Video.pngLoads
end

---@class AtmoPlayVideo
---@field name string
---@field state "stopped"|"playing"|"paused"
---@field loop boolean? starts over at the end
---@field silent boolean? its sound isn't played (another video's is)
---@field dir string the write folder (video/)
---@field hasDir boolean? dir was found
---@field source AtmoPlayVideoSource
---@field div integer? the loaded texture's size
---@field cost number? s the last texture took (read, write, load; a prepared one: its load)
---@field costs table<integer, number>? s a texture takes at each size (read, write, load: written ahead or not),
---smoothed: the budget's ratio between sizes
---@field spentNow number? s its textures took in the budget's current second
---@field loadedAt number?
---@field ready { i: integer, div: integer, k: integer, path: string, readMs: number, writeMs: number }? the next
---texture's file, written ahead (Player:prepare)
---@field seen boolean? the last answer to whether a screen of it can be seen
---@field pixels number? its largest seen screen's height on screen, as last asked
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
    if not source then return nil, err or "no video " .. name .. " in the mod or in a video folder" end
    return setmetatable({ name = name, source = source, state = "stopped", slots = {}, paths = {}, slot = 0, written = {},
        dir = normalized(NS.scriptPath .. "video/") }, Player)
end

---Frees slot k's texture: a path still loaded would give the old texture back
function Player:free(k)
    if self.slots[k] then
        unload_texture(self.slots[k])
        self.slots[k], self.paths[k] = nil, nil
    end
end

---Writes texture i at size div to slot k's file (a mod's video)
---@return string path
---@return number readMs
---@return number writeMs
function Player:write(k, i, div)
    if not self.hasDir then -- checked once: a file open a load
        if not hasFolder(self.dir) then error("the folder " .. self.dir .. " is missing (unzip Atmo Play again)", 0) end
        self.hasDir = true
    end
    local path = self.dir .. self.name .. "_" .. k .. ".png"
    local t0 = os.clock_real()
    local data = self.source.frame(i, div)
    local t1 = os.clock_real()
    if not writeFile(path, data) then error("can't write " .. path, 0) end
    self.written[path] = true
    return path, (t1 - t0) * 1000, (os.clock_real() - t1) * 1000
end

---Shows video frame i: loads its texture into the next slot unless it's the one shown. A new texture loads at size
---div (default the full one); the one shown keeps its size. From the file written ahead when it's that texture
---@param div integer?
function Player:show(i, div)
    local strip = (i - 1) % Video.PER + 1
    i = math.floor((i - 1) / Video.PER) + 1 -- the texture's number from here on
    if i == self.shown then
        if self.loaded == i then self.strip = strip end
        return
    end
    self.shown = i
    div = div or 1
    local k = self.slot % Video.SLOTS + 1
    local ready = self.ready
    self.ready = nil
    self:free(k)
    local source = self.source
    local path, readMs, writeMs, ahead, before = nil, 0, 0, false, 0
    local t0 = os.clock_real()
    if ready and ready.i == i and ready.div == div and ready.k == k then
        path, readMs, writeMs, ahead, before = ready.path, ready.readMs, ready.writeMs, true, ready.spent or 0
    elseif source.folder then
        path = source.folder .. Video.textureFile(i, div)
    else
        path, readMs, writeMs = self:write(k, i, div)
    end
    local t2 = os.clock_real()
    local id = load_texture(path)
    local t3 = os.clock_real()
    self.cost = t3 - t0
    self.costs = self.costs or {}
    local was, now = self.costs[div], self.cost + before
    self.costs[div] = was and was + (now - was) * Video.COST_SMOOTHING or now
    if Video.measure then Video.measure(readMs, writeMs, (t3 - t2) * 1000, i, div, ahead) end
    if not id or id < 0 then return end -- the last frame stays
    for j, other in pairs(self.slots) do
        if other == id then self.slots[j], self.paths[j] = nil, nil end -- the same path again: one texture, one slot
    end
    self.slots[k], self.paths[k], self.slot, self.texture = id, path, k, id
    self.loaded, self.strip, self.div = i, strip, div
end

-- Sizes (docs/atmo-video-plan.md): a smaller picture can't be told apart on a screen that shows few pixels
Video.FIT = 0.75 -- the picture's height at least this share of its screen's height on screen
Video.COARSER_MARGIN = 1.25 -- and this much more room to go smaller than the size shown (no back and forth)

---The size to load for a screen `pixels` high on screen (nil: unknown, full size), then `coarser` sizes smaller
---(the load-time budget's)
---@param pixels number?
---@param coarser integer?
---@return integer div
function Player:pickDiv(pixels, coarser)
    local divs, height = self.source.divs, self.source.height
    if not divs or #divs < 2 then return 1 end
    local k = 1
    if pixels and height then
        local current = self.div or 1
        for j = #divs, 1, -1 do -- the smallest that fits
            local need = pixels * Video.FIT * (divs[j] > current and Video.COARSER_MARGIN or 1)
            if height / divs[j] >= need or j == 1 then
                k = j
                break
            end
        end
    end
    return divs[math.min(k + (coarser or 0), #divs)]
end

-- Write ahead (docs/atmo-video-plan.md): a file opened right after it's written is scanned first (Windows Defender:
-- +3 ms a 284 KB load in game, none a frame later), so the next texture's file is written in an earlier frame, which
-- also takes its read and decode out of the load's frame

---The texture to write ahead: the one due at `at` (when it may load next), else the one after the shown one
---@param at number clock time
---@return integer? texture nil: none (played out)
function Player:nextTexture(at)
    local source = self.source
    local index = math.floor((at - self.start) * source.fps) + 1
    if index > source.frames then
        if not self.loop then return nil end
        index = (index - 1) % source.frames + 1
    end
    local i = math.floor((index - 1) / Video.PER) + 1
    if i ~= self.shown then return i end
    if i * Video.PER >= source.frames then return self.loop and 1 or nil end
    return i + 1
end

---Writes texture i at size div into the next slot's file. That slot's texture is freed first: two loads old, it's
---no longer drawn
---@return number s it took
function Player:prepare(i, div)
    local t0 = os.clock_real()
    local k = self.slot % Video.SLOTS + 1
    self.ready = nil -- its file changes
    self:free(k)
    local path, readMs, writeMs = self:write(k, i, div)
    local spent = os.clock_real() - t0
    self.ready = { i = i, div = div, k = k, path = path, readMs = readMs, writeMs = writeMs, spent = spent }
    return spent
end

---Writes the texture due next ahead, at the size it would load now: a mod's video, playing and seen. Nothing when
---it's written already
---@param at number clock time it may load next
---@param coarser integer? the load-time budget's (Player:pickDiv)
---@return number? s it took, nil: nothing written
function Player:prepareNext(at, coarser)
    if self.source.folder or self.state ~= "playing" or not self.texture or not self.seen then return nil end
    local i = self:nextTexture(at)
    if not i then return nil end
    local div = self:pickDiv(self.pixels, coarser)
    local ready = self.ready
    if ready and ready.i == i and ready.div == div then return nil end
    return self:prepare(i, div)
end

---@return string? path for the music player
function Player:musicPath()
    local source = self.source
    if source.folder then return source.hasAudio and "data/script/" .. source.folder .. "audio.ogg" or nil end
    if not source.audio then return nil end
    local path = self.dir .. self.name .. ".ogg"
    if not self.written[path] then
        if not hasFolder(self.dir) then return nil end
        if not writeFile(path, source.audio()) then return nil end
        self.written[path] = true
    end
    return "data/script/" .. path
end

local QUIET_HOOKS = "atmoplay_music_quiet"

---A music command without its chat lines ("Playing: ...", "Music stopped"), as the game's runCmd does it: silent
---drops the command's echo, a console hook for the call its reply
---@param args string
function Video.music(args)
    add_hook("console", QUIET_HOOKS, function() return 1 end)
    local ok, err = pcall(run_cmd, "music " .. args, 0, true)
    remove_hook("console", QUIET_HOOKS) -- never left on: it would hide all chat
    if not ok then error(err, 0) end
end
local music = Video.music

function Player:play()
    if self.state == "playing" then return end
    if self.state == "paused" then
        if self.music then music("resume") end
        self.start = self.start + (os.clock_real() - self.pausedAt)
    else
        local path = nil
        if not self.silent then path = self:musicPath() end
        if path then music("play " .. path) end
        self.music, self.musicFile = path ~= nil, path
        self.start = os.clock_real()
    end
    self.state = "playing"
end

function Player:pause()
    if self.state ~= "playing" then return end
    if self.music then music("pause") end
    self.state, self.pausedAt = "paused", os.clock_real()
end

function Player:stop()
    if self.state == "stopped" then return end
    if self.music then music("stop") end
    self.state, self.music = "stopped", false
end

Video.MUSIC_MAX = 128

---The game's music volume, which videos' sound plays at
---@return integer? volume 0-128, nil: unreadable
function Video.musicVolume()
    local got, volume = pcall(get_option, "musicvolume")
    return got and tonumber(volume) or nil
end

---Sets the game's music volume: set_option changes a playing track at once and says nothing (/music volume
---prints "Volume: n")
---@param volume number 0-128, rounded
---@return integer volume
function Video.setMusicVolume(volume)
    volume = math.max(0, math.min(Video.MUSIC_MAX, math.floor(volume + 0.5)))
    set_option("musicvolume", volume)
    return volume
end

---The music volume on the game's slider (Atmo Play's window, MGE's Settings): shown 0-100 like the game's settings,
---live while dragged
---@param parent UIElement the slider fills it
---@param radius number? the knob's size
---@param darker boolean? a darker knob: the game's default is the movable window's own background
---@return UISlider
function Video.musicSlider(parent, radius, darker)
    local last
    return TBMenu:spawnSlider2(parent, nil, Video.musicVolume() or 0,
        ---@diagnostic disable-next-line: missing-fields, assign-type-mismatch
        { maxValue = Video.MUSIC_MAX, maxValueDisp = 100, sliderRadius = radius, darkerMode = darker },
        function(value)
            local volume = math.floor(value + 0.5)
            if volume ~= last then last = Video.setMusicVolume(volume) end
        end, function() last = nil end, nil,
        function(value) return tostring(math.floor(value / Video.MUSIC_MAX * 100 + 0.5)) end)
end

---Once a drawn frame: the frame due now (the first while stopped). Time runs on whether it's loaded or not
---@param visible (boolean|fun(player: AtmoPlayVideo): boolean, number?)? false: no screen of it can be seen, nothing
---loaded (but a first texture, at the smallest size). A function also gives the largest seen screen's height on screen
---(its size); it's asked only when a texture is due (a wall check costs). nil / true: seen, full size
---@param mayLoad boolean? false: another video loaded this drawn frame, wait for the next
---@param coarser integer? sizes smaller than the screen needs (the load-time budget's)
---@return boolean ended the video just played out
---@return boolean loaded a texture was loaded
function Player:update(visible, mayLoad, coarser)
    local index, ended = 1, false
    if self.state ~= "stopped" then
        local now = self.state == "paused" and self.pausedAt or os.clock_real()
        index = math.floor((now - self.start) * self.source.fps) + 1
        if index > self.source.frames then
            index = 1
            if self.loop and self.state == "playing" then
                if self.music then music("play " .. self.musicFile) end
                self.start = now
            else
                self:stop()
                ended = true
            end
        end
    end
    -- a texture due: only a visible one's, one a drawn frame across the videos
    if math.floor((index - 1) / Video.PER) + 1 ~= self.shown then
        if mayLoad == false then return ended, false end
        local seen, pixels = visible ~= false, nil
        if type(visible) == "function" then seen, pixels = visible(self) end
        self.seen, self.pixels = seen, pixels -- for writing the next texture ahead
        if not seen then
            if self.texture then return ended, false end
            pixels = 0 -- not seen yet: a first picture all the same, the smallest
        end
        self:show(index, self:pickDiv(pixels, coarser))
        return ended, true
    end
    self:show(index) -- same texture: its strip
    return ended, false
end

---The light the pictures are boosted against: the shader's ambient light dir (unit), nil with shaders off
---@return number[]?
function Video.readLight()
    if get_option("shaders") == 0 then return nil end
    local v = get_shader_option(8)
    local x, y, z = v[1], v[2], v[3]
    local l = math.sqrt(x * x + y * y + z * z)
    if l < 1e-6 then return { 0, 0, 0 } end -- no direction: every facing side-on
    return { x / l, y / l, z / l }
end

-- Video.readLight's, read at most once a second (it was 2 engine calls and a table per video per frame) and
-- again after a graphics reload
local lightCache = { at = nil, value = nil }

---@return number[]?
function Video.currentLight()
    local now = os.clock_real()
    if not lightCache.at or now - lightCache.at >= 1 then lightCache.at, lightCache.value = now, Video.readLight() end
    return lightCache.value
end

---Read the light again next time (after a graphics reload: shaders may have been switched)
function Video.forgetLight() lightCache.at = nil end

---set_color's boost for a screen's picture
---@param m table the screen's rotation (MatrixTB): its picture faces -y
---@param light number[]? Video.currentLight()'s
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
    local light = Video.currentLight()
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
    self.slots, self.paths, self.texture, self.shown, self.loaded, self.ready = {}, {}, nil, nil, nil, nil
    for path in pairs(self.written) do writeFile(path, "") end
    self.written = {}
end

---------------------------------------------------------------------------------------------------- a mod's videos

---@class AtmoPlayVideoSet one player a video, played, paused and stopped together; one of them has the sound
---@field players AtmoPlayVideo[]
---@field slow boolean? the game is slow: videos yield
---@field coarser integer? sizes smaller than the screens need: over the load-time budget (Set:budget)
---@field window { at: number, spent: number }? the budget's current second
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
    -- 5.76 has no fpscap option: get_option returns nothing (the parentheses make that a nil)
    local cap = tonumber((get_option("fpscap")))
    if cap and cap > 0 and cap <= 60 then return 1 / (cap * 0.9), 1 / (cap * 0.94) end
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

-- Load-time budget: over BUDGET of the time spent on textures (a second at a time), every video goes a size smaller
-- than its screens need; back when the sharper size would fit under SHARPER_ROOM of it: each video's time this second
-- times its measured cost ratio between the two sizes (a ratio holds when the PC gets busier or idler; a size not
-- loaded lately has an old cost), kept within SHARPER_RATIO a size (cost ~ pixels at most: 4x), SHARPER_COST until both are
-- measured. Measured full / half: ~2x from a folder (dust2, 20 / 10 ms), ~3.1x from the mod (reads, writes).
-- Smaller as soon as the second's budget is spent, not at its end: a start at full size would hitch (dust3:
-- 8-18 fps for 2 s)
Video.BUDGET = 0.2
Video.BUDGET_EVERY = 1 -- s
Video.SHARPER_COST = 3.5
Video.SHARPER_RATIO = { 1.5, 4 }
Video.SHARPER_ROOM = 0.9
Video.COST_SMOOTHING = 0.3 -- a new texture's share in its size's cost

---Checks the loading against the budget: Set.coarser
function Set:budget(now)
    local window = self.window
    if not window then
        self.window = { at = now, spent = 0 }
        return
    end
    local coarser = self.coarser or 0
    if coarser < 2 and window.spent > Video.BUDGET * Video.BUDGET_EVERY then -- over whatever the rest of it takes
        self.coarser = coarser + 1
        self:newWindow(now)
        return
    end
    if now - window.at < Video.BUDGET_EVERY then return end
    local seconds = now - window.at
    if window.spent / seconds > Video.BUDGET and coarser < 2 then
        coarser = coarser + 1
    elseif coarser > 0 and self:sharperShare(coarser - 1) / seconds < Video.BUDGET * Video.SHARPER_ROOM then
        coarser = coarser - 1
    end
    self.coarser = coarser
    self:newWindow(now)
end

---@param now number
function Set:newWindow(now)
    self.window.at, self.window.spent = now, 0
    for _, player in ipairs(self.players) do player.spentNow = 0 end
end

---s this second's textures would have taken at `coarser`: each video's time by its cost ratio to the size it would
---load then
---@param coarser integer
---@return number
function Set:sharperShare(coarser)
    local spent = 0
    for _, player in ipairs(self.players) do
        local from = player.div or 1
        local to = player:pickDiv(player.pixels, coarser)
        local ratio = 1
        if to < from then
            local steps = math.log(from / to) / math.log(2)
            local costs = player.costs or {}
            local low, high = Video.SHARPER_RATIO[1] ^ steps, Video.SHARPER_RATIO[2] ^ steps
            ratio = (costs[to] and costs[from]) and math.min(math.max(costs[to] / costs[from], low), high)
                or Video.SHARPER_COST ^ steps
        end
        spent = spent + (player.spentNow or 0) * ratio
    end
    return spent
end

---Once a drawn frame. At most one video loads a texture in it (their hitches don't add up; whose turn goes round),
---videos nobody can see load none, and each loads the size its largest seen screen needs (Player:pickDiv)
---@param screens table[]? with isSeen
---@param isSeen (fun(screen: table): boolean, number?)? whether a screen's picture can be seen, and its height on
---screen in pixels (asked only when one of its video's textures is due)
---@return boolean ended the last one playing just played out
function Set:update(screens, isSeen)
    local before = self:state()
    local now = os.clock_real()
    self:pace(now)
    self:budget(now)
    local count, first, used = #self.players, self.turn or 1, false
    local visible = true ---@type boolean|fun(player: AtmoPlayVideo): boolean, number?
    if isSeen then
        visible = function(player)
            local seen, most = false, 0
            for _, s in ipairs(screens or {}) do
                if s.video == player.name then
                    local yes, pixels = isSeen(s)
                    if yes then seen, most = true, math.max(most, pixels or math.huge) end
                end
            end
            return seen, seen and most or nil
        end
    end
    for k = 0, count - 1 do
        local i = (first - 1 + k) % count + 1
        local player = self.players[i]
        local due = not self.slow or not player.texture or now - (player.loadedAt or 0) >= Video.YIELD_EVERY
        local _, loaded = player:update(visible, not used and due, self.coarser)
        if loaded then
            used, self.turn, player.loadedAt = true, i % count + 1, now
            self.spent = os.clock_real() - now
            self.window.spent = self.window.spent + (player.cost or 0)
            player.spentNow = (player.spentNow or 0) + (player.cost or 0)
        end
    end
    -- a drawn frame without a load writes one video's next texture ahead (when it may load next: yielding, later)
    if not used then
        for k = 0, count - 1 do
            local player = self.players[(first - 1 + k) % count + 1]
            local at = self.slow and math.max(now, (player.loadedAt or 0) + Video.YIELD_EVERY) or now
            local spent = player:prepareNext(at, self.coarser)
            if spent then
                self.spent = (self.spent or 0) + spent
                self.window.spent = self.window.spent + spent
                player.spentNow = (player.spentNow or 0) + spent
                break
            end
        end
    end
    return before ~= "stopped" and self:state() == "stopped"
end

-- Objects in the way: a screen behind a wall loaded frames as if seen. Rays from the eye to its picture's middle and
-- corners against the solid shapes
Video.OCCLUSION_EVERY = 0.25 -- s a screen's answer is kept

---A solid shape as a ray test. Box sides are full lengths; a sphere's size[1] is its radius; a pill's (capsule's,
---"cylinder" in files) size[1] its radius, size[2] its straight length along az
---@param shape string "box"|"sphere"|"capsule"|"cylinder"
---@param pos number[]
---@param ax number[] unit axes in the world
---@param ay number[]
---@param az number[]
---@param size number[]
---@return table
function Video.occluder(shape, pos, ax, ay, az, size)
    if shape == "sphere" then return { kind = "sphere", c = pos, r = math.abs(size[1]) } end
    if shape == "capsule" or shape == "cylinder" then
        local r, half = math.abs(size[1]), math.abs(size[2]) / 2
        return { kind = "capsule", c = pos, r = half + r, radius = r, half = half, z = az }
    end
    local hx, hy, hz = math.abs(size[1]) / 2, math.abs(size[2]) / 2, math.abs(size[3]) / 2
    return { kind = "box", c = pos, r = math.sqrt(hx * hx + hy * hy + hz * hz), x = ax, y = ay, z = az, hx = hx,
        hy = hy, hz = hz }
end

---The segment a -> a + d (t 0..1) against a box's slab along axis u, half width e; c the center from a
---@return number? tmin nil: misses
---@return number? tmax
local function slab(u, e, cx, cy, cz, dx, dy, dz, tmin, tmax)
    local p = u[1] * cx + u[2] * cy + u[3] * cz
    local f = u[1] * dx + u[2] * dy + u[3] * dz
    if f > -1e-12 and f < 1e-12 then
        if p - e > 0 or p + e < 0 then return nil end
        return tmin, tmax
    end
    local t1, t2 = (p - e) / f, (p + e) / f
    if t1 > t2 then t1, t2 = t2, t1 end
    if t1 > tmin then tmin = t1 end
    if t2 < tmax then tmax = t2 end
    if tmin > tmax then return nil end
    return tmin, tmax
end

local segmentsDist2 = NS.Colliders.segmentsDist2

---Whether the segment from a to b passes through any occluder
---@param occluders table[] Video.occluder's
---@return boolean
function Video.blocked(occluders, ax, ay, az, bx, by, bz)
    local dx, dy, dz = bx - ax, by - ay, bz - az
    local dd = dx * dx + dy * dy + dz * dz
    for _, o in ipairs(occluders) do
        local c = o.c
        local cx, cy, cz = c[1] - ax, c[2] - ay, c[3] - az
        -- the segment's nearest point to the center against the bounding sphere first
        local t = dd > 0 and (cx * dx + cy * dy + cz * dz) / dd or 0
        if t < 0 then t = 0 elseif t > 1 then t = 1 end
        local qx, qy, qz = cx - dx * t, cy - dy * t, cz - dz * t
        if qx * qx + qy * qy + qz * qz <= o.r * o.r then
            local kind = o.kind
            if kind == "sphere" then return true end
            if kind == "capsule" then
                local u, h = o.z, o.half
                if segmentsDist2(dx, dy, dz, cx - u[1] * h, cy - u[2] * h, cz - u[3] * h, u[1] * 2 * h, u[2] * 2 * h,
                    u[3] * 2 * h) <= o.radius * o.radius then
                    return true
                end
            else
                local tmin, tmax = slab(o.x, o.hx, cx, cy, cz, dx, dy, dz, 0, 1)
                if tmin then tmin, tmax = slab(o.y, o.hy, cx, cy, cz, dx, dy, dz, tmin, tmax) end
                if tmin then tmin = slab(o.z, o.hz, cx, cy, cz, dx, dy, dz, tmin, tmax) end
                if tmin then return true end
            end
        end
    end
    return false
end

-- where the rays aim on a picture: its middle and corners (80% out), 0.05 in front of it
local AIMS = { { 0, 0 }, { 0.8, 0.8 }, { 0.8, -0.8 }, { -0.8, 0.8 }, { -0.8, -0.8 } }

---Whether walls hide all of a screen's picture from the eye
---@param screen table Drawer.split's (its picture on the front, -y)
---@param eye number[]
---@param occluders table[]
---@return boolean
function Video.hidden(screen, eye, occluders)
    local p, m, s = screen.pos, screen.rot, screen.size
    local front = -s[2] / 2 - 0.05
    local fx, fy, fz = p[1] + m.r1 * front, p[2] + m.r5 * front, p[3] + m.r9 * front
    local w, h = s[1] / 2, s[3] / 2
    for _, aim in ipairs(AIMS) do
        local u, v = aim[1] * w, aim[2] * h
        local x, y, z = fx + m.r0 * u + m.r2 * v, fy + m.r4 * u + m.r6 * v, fz + m.r8 * u + m.r10 * v
        if not Video.blocked(occluders, eye[1], eye[2], eye[3], x, y, z) then return false end
    end
    return true
end

-- the picture's corners in turn round it, and where the view cuts it in front of the eye
local CORNERS = { { 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 } }
local NEAR = 0.05
local depths, sides, ups = {}, {}, {} -- reused: the corners from the eye in view axes
local lox, loy, hix, hiy -- inView's running bounds
local px, py = {}, {} -- inView's corners on screen (from the view's middle)

local function grow(view, d, a, b)
    local sx = view.cx + view.m11 * a / d + view.m12 * b / d
    local sy = view.cy + view.m21 * a / d + view.m22 * b / d
    if sx < lox then lox = sx end
    if sx > hix then hix = sx end
    if sy < loy then loy = sy end
    if sy > hiy then hiy = sy end
end

---Whether a screen's picture (its front rectangle) is in the view: the part in front of the eye (corners behind it cut
---off at NEAR) projected, its bounds against the screen's. A sphere round the screen counted one close behind the
---camera as in view
---@param screen table Drawer.split's
---@param view table Drawer.measureView's or MGE's WorldSelect projection (eye, axes, cx, cy, m11..m22, w, h)
---@return boolean
---@return number pixels the picture's height on screen, uncut by the view's edges: its longer side edge, or its
---longer top / bottom edge in the screen's shape (whichever needs more of the texture). Cut at the eye: its bounds
function Video.inView(screen, view)
    local p, m, s = screen.pos, screen.rot, screen.size
    local e, f, r, u = view.eye, view.forward, view.right, view.up
    local front = -s[2] / 2
    local fx, fy, fz = p[1] + m.r1 * front - e[1], p[2] + m.r5 * front - e[2], p[3] + m.r9 * front - e[3]
    local w, h = s[1] / 2, s[3] / 2
    for k, c in ipairs(CORNERS) do
        local x, y, z = fx + (m.r0 * c[1] * w + m.r2 * c[2] * h), fy + (m.r4 * c[1] * w + m.r6 * c[2] * h),
            fz + (m.r8 * c[1] * w + m.r10 * c[2] * h)
        depths[k], sides[k], ups[k] = x * f[1] + y * f[2] + z * f[3], x * r[1] + y * r[2] + z * r[3],
            x * u[1] + y * u[2] + z * u[3]
    end
    lox, loy, hix, hiy = math.huge, math.huge, -math.huge, -math.huge
    for k = 1, 4 do
        local n = k % 4 + 1
        local d1, d2 = depths[k], depths[n]
        if d1 >= NEAR then grow(view, d1, sides[k], ups[k]) end
        if (d1 >= NEAR) ~= (d2 >= NEAR) then -- the edge crosses the cut: where
            local t = (d1 - NEAR) / (d1 - d2)
            grow(view, NEAR, sides[k] + (sides[n] - sides[k]) * t, ups[k] + (ups[n] - ups[k]) * t)
        end
    end
    if hix < lox then return false, 0 end -- all of it behind the eye
    local inView = hix >= 0 and lox <= view.w and hiy >= 0 and loy <= view.h
    local pixels = math.max(hiy - loy, hix - lox)
    if depths[1] >= NEAR and depths[2] >= NEAR and depths[3] >= NEAR and depths[4] >= NEAR then
        -- corners 1-2 and 3-4 are side edges (along its height), 2-3 and 4-1 top and bottom
        for k = 1, 4 do
            local d = depths[k]
            px[k] = view.m11 * sides[k] / d + view.m12 * ups[k] / d
            py[k] = view.m21 * sides[k] / d + view.m22 * ups[k] / d
        end
        local function edge(a, b) return math.sqrt((px[a] - px[b]) ^ 2 + (py[a] - py[b]) ^ 2) end
        local across = math.max(edge(2, 3), edge(4, 1)) * (w > 0 and h / w or 1)
        pixels = math.max(edge(1, 2), edge(3, 4), across)
    end
    return inView, pixels
end

---Whether a screen's picture can be seen from the view's eye: from its front (-y; the back is black), in the view,
---and (with occluders) not hidden behind objects, that answer kept OCCLUSION_EVERY
---@param screen table Drawer.split's
---@param view table see Video.inView
---@param occluders table[]? Video.occluder's
---@return boolean
---@return number? pixels when seen: the picture's height on screen (Video.inView)
function Video.isSeen(screen, view, occluders)
    local p, m, eye = screen.pos, screen.rot, view.eye
    if (eye[1] - p[1]) * -m.r1 + (eye[2] - p[2]) * -m.r5 + (eye[3] - p[3]) * -m.r9 <= 0 then return false end
    local inView, pixels = Video.inView(screen, view)
    if not inView then return false end
    if not (occluders and occluders[1]) then return true, pixels end
    local now = os.clock_real()
    if not screen.hiddenAt or now - screen.hiddenAt >= Video.OCCLUSION_EVERY then
        screen.hiddenAt, screen.hidden = now, Video.hidden(screen, eye, occluders)
    end
    if screen.hidden then return false end
    return true, pixels
end

---Atmo Play's occluders: its drawn shapes (Drawer.split's items, those of the graphics level) that hide what's behind
---them (solid, writing depth), props left out
---@param items table[]
---@param props table<integer, any>? the props by atmo index
---@return table[]
function Video.occludersOf(items, props)
    local out = {}
    for _, item in ipairs(items) do
        if item.color[4] >= 1 and not item.noDepth and not (props and props[item.index]) then
            local m = item.rot
            out[#out + 1] = Video.occluder(item.shape, item.pos, { m.r0, m.r4, m.r8 }, { m.r1, m.r5, m.r9 },
                { m.r2, m.r6, m.r10 }, item.size)
        end
    end
    return out
end

local playing = {} -- drawScreens': the names with a picture, reused a frame to the next

---draw3d: the players' screens; the others (off, missing, or no set: videos off) black
---@param set AtmoPlayVideoSet?
---@param screens table[]
function Video.drawScreens(set, screens)
    for name in pairs(playing) do playing[name] = nil end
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

---resolution_changed: the textures, and the light (shaders may have been switched)
function Set:reloadTextures()
    Video.forgetLight()
    for _, player in ipairs(self.players) do player:reloadTextures() end
end

NS.Video = Video
return Video
