-- Video screens (docs/atmo-video-plan.md): attaching converted videos (Toribash/custom/<name>/, from
-- tools/video_convert.ps1) to atmo boxes, previewing them with Atmo Play's player, and the blocks World > Export >
-- Video mod writes (Save writes none). Screens showing the same video share its playback and loop; one video of
-- the mod has the sound

local ModData = MGE.ModData
local Atmo = MGE.Atmo
local FileHandler = MGE.FileHandler
local Colliders = MGE.AtmoPlay.Colliders
local Driver = MGE.AtmoPlay.Driver
local Player = MGE.AtmoPlay.Video
local Drawer = MGE.AtmoPlay.Drawer

---@class MGEVideo
local Video = {
    FOLDER = "custom/",
    HOOKS = "mge_video",
    FRONT = 0.06, -- the preview's extra thickness: in front of MGE's own box and its highlight
    -- and this much narrower on each side: faces in the same plane as MGE's box (another color) z-fought
    INSET = 0.01,
    SCREEN_WIDTH = 6.4, -- a new screen's (newScreen)
    SCREEN_DEPTH = 0.2,
    -- a mod's videos together: a 1.48 GB export and its /lm worked in game (1.7 GB crashed MGE when its Save held
    -- it whole). Kept under 2 GB: Lua 5.1 seeks with 32-bit offsets on Windows (inferred)
    MAX_PACK = 1900 * 1024 * 1024,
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
        audio = text:match("audio audio%.ogg") ~= nil, divs = Player.folderDivs(text),
    }
    if not text:match("\nper 4") then return nil end -- converted by an older version
    local w, h = text:match("frame (%d+) (%d+)")
    local tw, th = text:match("texture (%d+) (%d+)")
    if not (info.fps and info.frames and w and tw) then return nil end
    info.frame, info.texture, info.sizes = w .. "x" .. h, tw .. "x" .. th, table.concat(info.divs, ",")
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
    if (entry.header:match(" sizes=([%d,]+)") or "1") ~= info.sizes then return true end
    local index = entry.index
    if not index then return true end
    local first = entry.read(index.first[1], index.last[1] - index.first[1] + 1)
    return Player.decode(first) ~= readRoot(Video.FOLDER .. name .. "/f00001.png")
end

-- the escapes Player.decode undoes
local ESCAPE = { ["\0"] = "=0", ["\n"] = "=n", ["\r"] = "=r", ["\26"] = "=z", ["="] = "==" }
local LINE = 240
local LINE_PATTERN = string.rep(".", LINE)

---Writes an item: its marker with the length of its data lines (scans jump by it), then data's "#v " lines
---@param write fun(text: string)
---@param marker string "#vf <div>" or "#va"
function Video.encode(write, data, marker)
    local text = data:gsub("[%z\n\r\26=]", ESCAPE)
    local full = #text - #text % LINE
    local length = full / LINE * (LINE + 5) + (full < #text and #text - full + 5 or 0) -- "#v " and CRLF a line
    write(marker .. " " .. length .. "\r\n")
    if full > 0 then write((text:sub(1, full):gsub(LINE_PATTERN, "#v %0\r\n"))) end
    if full < #text then write("#v " .. text:sub(full + 1) .. "\r\n") end
end

---@return { file: string, marker: string }[] files a converted video's, in block order: every size's textures
---(full first), then the sound
local function videoFiles(info)
    local files = {}
    for _, div in ipairs(info.divs) do
        local marker = "#vf " .. div
        for i = 1, math.ceil(info.frames / Player.PER) do
            files[#files + 1] = { file = Player.textureFile(i, div), marker = marker }
        end
    end
    if info.audio then files[#files + 1] = { file = "audio.ogg", marker = "#va" } end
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
    for _, each in ipairs(videoFiles(info)) do
        local handle = io.open(Video.FOLDER .. name .. "/" .. each.file, "rb", true)
        local size = handle and handle:seek("end") or 0
        if handle then handle:close() end
        if size == 0 then return nil, name .. ": " .. each.file .. " is missing" end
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
    write(string.format("#atmovideo 2 name=%s fps=%d frames=%d per=4 frame=%s texture=%s sizes=%s\r\n", name,
        info.fps, info.frames, info.frame, info.texture, info.sizes))
    for _, each in ipairs(videoFiles(info)) do
        local data = readRoot(Video.FOLDER .. name .. "/" .. each.file)
        if not data then error(name .. ": " .. each.file .. " is missing", 0) end
        Video.encode(write, data, each.marker)
    end
    write("#atmovideo end\r\n")
end

---The folder's video as one block (tests; the export writes it straight into the file)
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

---@return boolean whether a video plays (from the start; its first screen's). Off: black screens
function Video.isPlaying(name)
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name then return not isOn(obj.props.video_off) end
    end
    return true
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

---Makes the boxes among `objects` screens of a video, with that video's loop, on / off and sound
---@return boolean changed
function Video.attach(objects, name)
    local loop = Video.loops(name) and "1" or nil
    local off = not Video.isPlaying(name) and "1" or nil
    local sound = nil
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name and isOn(obj.props.video_sound) then sound = "1" end
    end
    local changed = false
    for _, obj in ipairs(objects) do
        local p = obj.props
        if Video.canShow(obj) and (p.video ~= name or p.video_loop ~= loop or p.video_sound ~= sound
            or p.video_off ~= off) then
            p.video, p.video_loop, p.video_sound, p.video_off = name, loop, sound, off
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
            obj.props.video, obj.props.video_loop, obj.props.video_sound, obj.props.video_off = nil, nil, nil, nil
            changed = true
        end
    end
    return changed
end

---Sets a line for the videos `objects` show, on all their screens (they share playback)
---@return boolean changed
local function setShared(objects, key, on)
    local wanted = {}
    for _, name in ipairs(Video.names(objects)) do wanted[name] = true end
    local changed = false
    local line = on and "1" or nil
    for _, obj in ipairs(Video.screens()) do
        if wanted[nameOf(obj)] and obj.props[key] ~= line then
            obj.props[key] = line
            changed = true
        end
    end
    return changed
end

---@return boolean changed
function Video.setLoop(objects, on) return setShared(objects, "video_loop", on) end

---@return boolean changed
function Video.setPlaying(objects, on) return setShared(objects, "video_off", not on) end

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

---Save keeps the video (Video.save): it warns only about a screen's video with no copy anywhere (not in the target,
---the open file or custom/). nil: nothing missing
---@param source string? the open file, under data/mod
---@param target string where Save writes
---@return string? warning
function Video.saveWarning(source, target)
    local missing = {}
    for _, item in ipairs((Video.savePlan(source, target))) do
        if item.how == "missing" then missing[#missing + 1] = item.name end
    end
    if not missing[1] then return nil end
    return "No copy of the video " .. table.concat(missing, ", ") .. " (not in " .. target .. ", the open file or " ..
        "Toribash/custom/): the saved mod won't have it."
end

---@class AtmoVideoItem one block an export writes: a mod's copied, or a converted folder packed
---@field entry AtmoModVideo?
---@field name string?
---@field info table?
---@field bytes integer its size, for the export's progress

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
            items[#items + 1] = { entry = source, bytes = source.size }
            size = size + source.size
        else
            local bytes, err, info = Video.check(name, Video.MAX_PACK - size)
            if bytes then
                items[#items + 1] = { name = name, info = info, bytes = bytes }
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

---Writes one item's block a piece at a time: a mod's copied, or a converted folder packed
---@param out fun(part: string)
---@param item AtmoVideoItem
---@param done fun(bytes: integer)? after each piece: the item's bytes done so far
local function writeItem(out, item, done)
    local entry = item.entry
    if entry then
        local last = ""
        for at = entry.from, entry.to, COPY do
            last = entry.read(at, math.min(COPY, entry.to - at + 1))
            out(last)
            if done then done(at + #last - entry.from) end
        end
        if last:sub(-1) ~= "\n" then out("\r\n") end
    else
        local written = 0
        Video.writeBlock(item.name, item.info, function(part)
            out(part)
            written = written + #part
            if done then done(math.min(written, item.bytes or 0)) end
        end)
    end
end

---The mod's own lines as written: CRLF, ending in a line break
---@param text string LF
---@return string
local function headOf(text) return (text:gsub("\r?\n", "\r\n")) .. "\r\n" end

---Writes a mod with its videos a piece at a time, nothing joined in memory
---@param out fun(part: string) writes; a piece at a time (a copied MB, a packed file's parts)
---@param text string the mod without them (LF)
---@param items AtmoVideoItem[]
---@param done fun(bytes: integer)? after each piece: the items' bytes done so far
local function writeExportTo(out, text, items, done)
    out(headOf(text))
    local finished = 0
    for _, item in ipairs(items) do
        writeItem(out, item, done and function(bytes) done(finished + bytes) end)
        finished = finished + (item.bytes or 0)
    end
end

---Writes a mod with its videos at once (tests; MGE's export goes over frames: Video.startExport)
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
    local ok, err = pcall(writeExportTo, function(part) file:write(part) end, text, items)
    file:close()
    if not ok then MGE.say("couldn't write the video: " .. tostring(err)) end
    return ok
end

---------------------------------------------------------------------------------------------------- jobs over frames

-- Export and Save write video over frames: at most EXPORT_SLICE of each drawn frame (a 1.5 GB export froze the game
-- for seconds), a coroutine resumed from draw2d. Lua 5.1 can't yield across pcall: resume catches its errors instead
Video.EXPORT_SLICE = 0.025 -- s a frame
Video.EXPORT_SAY_EVERY = 3 -- s between progress lines
local JOB_HOOKS = "mge_video_export"

---@class MGEVideoJob
---@field co thread
---@field file file*? closed when it ends
---@field what string "exporting the video", "saving the video"
---@field path string
---@field total integer bytes
---@field done integer
---@field saidAt number
---@field sliceStart number
---@field onDone fun(ok: boolean)?

---@type MGEVideoJob?
local job = nil

---@return boolean an export or save is writing video
function Video.exporting() return job ~= nil end

---Inside a job: yields once this frame's slice is used (outside one, never)
local function jobYield()
    if job and coroutine.running() == job.co and os.clock_real() - job.sliceStart >= Video.EXPORT_SLICE then
        coroutine.yield()
    end
end

---Ends the job: the file closed, the hook gone
---@param ok boolean written whole
local function finishJob(ok, err)
    local ended = job
    if not ended then return end
    job = nil
    remove_hooks(JOB_HOOKS)
    if ended.file then pcall(ended.file.close, ended.file) end
    if not ok then
        MGE.say("couldn't finish " .. ended.what .. (err and ": " .. tostring(err) or "") .. " (" .. ended.path ..
            " may be incomplete)")
    end
    if ended.onDone then ended.onDone(ok) end
end

---Runs body over frames
---@param body fun(j: MGEVideoJob) writes, calling jobYield between pieces and setting j.done
---@return boolean started
local function startJob(what, path, total, body, onDone)
    if job then
        MGE.say("video is still being written: wait for it")
        return false
    end
    local j = { what = what, path = path, total = math.max(total, 1), done = 0, saidAt = os.clock_real(),
        sliceStart = 0, onDone = onDone }
    j.co = coroutine.create(function() body(j) end)
    job = j
    add_hook("draw2d", JOB_HOOKS, function()
        if job ~= j then return end
        j.sliceStart = os.clock_real()
        local ok, err = coroutine.resume(j.co)
        if not ok then return finishJob(false, err) end
        if coroutine.status(j.co) == "dead" then return finishJob(true) end
        if j.sliceStart - j.saidAt >= Video.EXPORT_SAY_EVERY then
            j.saidAt = j.sliceStart
            MGE.say(string.format("%s: %d%%", what, math.floor(j.done / j.total * 100)))
        end
    end)
    MGE.say(string.format("%s %s (%.0f MB) a little each frame: keep MGE open", what, path, total / 1048576))
    return true
end

---Stops video being written (MGE quitting)
function Video.stopExport() finishJob(false, "stopped") end

---Starts writing a mod with its videos, EXPORT_SLICE a frame; onDone(true) once written
---@param path string Files path, not a file the items copy from
---@param text string the mod without them (LF)
---@param items AtmoVideoItem[]
---@param onDone fun(ok: boolean)?
---@return boolean started
function Video.startExport(path, text, items, onDone)
    if job then
        MGE.say("video is still being written: wait for it")
        return false
    end
    local file = io.open((path:gsub("^%.%./", "")), "wb", true)
    if not file then
        MGE.say("can't write " .. path)
        return false
    end
    local total = #text
    for _, item in ipairs(items) do total = total + (item.bytes or 0) end
    return startJob("exporting the video", path, total, function(j)
        j.file = file
        writeExportTo(function(part)
            file:write(part)
            jobYield()
        end, text, items, function(bytes) j.done = #text + bytes end)
    end, onDone)
end

---------------------------------------------------------------------------------------------------- save with video

-- Save keeps the video (docs/atmo-video-plan.md, Saving): the video blocks first, the mod's own lines last. Save
-- rewrites those lines in place ("r+b"; scripts can't rename or delete, and a file can't be copied onto itself). A
-- new or reconverted video's block goes after the current end, then the lines behind it; a replaced block's header
-- turns "#atmovideo 0" (one byte: unplayable). A file can't shrink: freed room becomes "#atmovideo pad" comment lines
-- (Format.withoutVideos drops them), each short (the game's line length limit is unknown)
local PAD = "#atmovideo pad"
local PAD_LINE = 202 -- bytes a pad line at most

---Pad lines filling exactly n bytes
---@param n integer
---@return string
function Video.pad(n)
    if n <= 0 then return "" end
    if n < #PAD + 2 then return string.rep(" ", n - 1) .. "\n" end -- too short for a pad line: a blank one
    local lines = math.ceil(n / PAD_LINE)
    local base = math.floor(n / lines)
    local extra = n - base * lines
    local out = {}
    for i = 1, lines do
        local length = base + (i <= extra and 1 or 0)
        out[i] = PAD .. string.rep(" ", length - #PAD - 2) .. "\r\n"
    end
    return table.concat(out)
end

---@class MGEVideoSaveItem
---@field name string
---@field how "keep"|"copy"|"pack"|"missing" in the target already / from the open file / from custom/ / nowhere
---@field entry AtmoModVideo?
---@field info table?
---@field bytes integer?

---Where each screen's video comes from when saving to target: the target's own block unless custom/ holds a newer
---conversion, then the open file's, then custom/
---@param source string? the open file, under data/mod
---@param target string under data/mod
---@return MGEVideoSaveItem[] items
---@return AtmoModVideo[] blocks every block the target holds (replaced and unplayable ones too)
function Video.savePlan(source, target)
    local inTarget, inSource = {}, {}
    local blocks = Atmo.videos(target)
    for _, each in ipairs(blocks) do
        if each.index then inTarget[each.name] = each end
    end
    if source and source ~= target then
        for _, each in ipairs(Atmo.videos(source)) do
            if each.index then inSource[each.name] = each end
        end
    end
    local items = {}
    for _, name in ipairs(Video.names()) do
        local own, other = inTarget[name], inSource[name]
        local item
        if own and not Video.stale(own, name) then
            item = { name = name, how = "keep", entry = own }
        elseif other and not Video.stale(other, name) then
            item = { name = name, how = "copy", entry = other, bytes = other.size }
        else
            local bytes, _, info = Video.check(name)
            if bytes then
                item = { name = name, how = "pack", info = info, bytes = bytes }
            elseif own then -- custom/'s newer one can't be packed: the old one stays
                item = { name = name, how = "keep", entry = own }
            elseif other then
                item = { name = name, how = "copy", entry = other, bytes = other.size }
            else
                item = { name = name, how = "missing" }
            end
        end
        items[#items + 1] = item
    end
    return items, blocks
end

---The parts of a file before and between its blocks, and where the last block ends
---@param blocks AtmoModVideo[]
---@return { from: integer, length: integer }[] gaps
---@return integer lastEnd the last block's last byte
local function gapsOf(blocks)
    local sorted = {}
    for i, b in ipairs(blocks) do sorted[i] = b end
    table.sort(sorted, function(a, b) return a.from < b.from end)
    local gaps, pos = {}, 1
    for _, b in ipairs(sorted) do
        if b.from > pos then gaps[#gaps + 1] = { from = pos, length = b.from - pos } end
        pos = math.max(pos, b.to + 1)
    end
    return gaps, pos - 1
end

---Writes the mod and its screens' videos to path. "plain": no video in it or to add, write the text as before;
---"done": written now (the lines rewritten in place); "started": written over frames, onDone(ok) after
---@param path string under data/mod
---@param text string the mod (LF)
---@param source string? the open file, under data/mod
---@param onDone fun(ok: boolean)? a started save's end (only "started" calls it)
---@return "plain"|"done"|"started"|nil how nil: failed (said)
---@return string[] missing the screens' videos the saved mod lacks (no copy anywhere)
function Video.save(path, text, source, onDone)
    local items, blocks = Video.savePlan(source, path)
    local missing, adds, replaced = {}, {}, {}
    for _, item in ipairs(items) do
        if item.how == "missing" then
            missing[#missing + 1] = item.name
        elseif item.how ~= "keep" then
            adds[#adds + 1] = item
            replaced[item.name] = true
        end
    end
    if not blocks[1] and not adds[1] then return "plain", missing end
    local head = headOf(text)
    local file = ((MGE.modFolder .. path):gsub("^%.%./", ""))
    local function done(ok)
        Atmo.forgetVideos(path)
        if onDone then onDone(ok) end
    end
    local total = #head
    for _, item in ipairs(adds) do total = total + (item.bytes or 0) end

    if not blocks[1] then
        -- the first video: the lines first (a save cut short still loads), then the blocks; the next save moves the
        -- lines behind them
        local handle = io.open(file, "wb", true)
        if not handle then
            MGE.say("can't write " .. path)
            return nil, missing
        end
        local started = startJob("saving the video", path, total, function(j)
            j.file = handle
            handle:write(head)
            local finished = #head
            for _, item in ipairs(adds) do
                writeItem(function(part)
                    handle:write(part)
                    jobYield()
                end, item, function(bytes) j.done = finished + bytes end)
                finished = finished + (item.bytes or 0)
            end
        end, done)
        if not started then handle:close() end
        return started and "started" or nil, missing
    end

    local reader, size = Atmo.modReader(path)
    local handle = reader and size and io.open(file, "r+b", true)
    if not handle then
        MGE.say("can't write " .. path .. " in place")
        return nil, missing
    end
    local gaps, lastEnd = gapsOf(blocks)
    ---Gaps that aren't pad yet become pad (the mod's lines from before: they move to the end)
    local function padGaps(list)
        for _, gap in ipairs(list) do
            if reader(gap.from, #PAD) ~= PAD then
                handle:seek("set", gap.from - 1)
                handle:write(Video.pad(gap.length))
            end
        end
    end

    if not adds[1] then
        -- the usual save: the lines rewritten after the last block, pad for what they no longer fill
        local ok, err = pcall(function()
            padGaps(gaps)
            handle:seek("set", lastEnd)
            handle:write(head)
            local rest = size - lastEnd - #head
            if rest > 0 then handle:write(Video.pad(rest)) end
        end)
        handle:close()
        -- the blocks didn't move: the scan stays good. No onDone: the caller finishes a "done" save
        if ok then Atmo.keepVideos(path) else Atmo.forgetVideos(path) end
        if not ok then
            MGE.say("couldn't save " .. path .. ": " .. tostring(err))
            return nil, missing
        end
        return "done", missing
    end

    -- new blocks after the current end (the old lines still load if this is cut short), then the replaced blocks
    -- turned off, the old lines padded, the new lines last
    local started = startJob("saving the video", path, total, function(j)
        j.file = handle
        handle:seek("end")
        local finished = 0
        for _, item in ipairs(adds) do
            writeItem(function(part)
                handle:write(part)
                jobYield()
            end, item, function(bytes) j.done = finished + bytes end)
            finished = finished + (item.bytes or 0)
        end
        for _, b in ipairs(blocks) do
            if replaced[b.name] and reader(b.from, 12) == "#atmovideo 2" then
                handle:seek("set", b.from - 1 + 11)
                handle:write("0")
            end
        end
        padGaps(gaps)
        if size > lastEnd then padGaps({ { from = lastEnd + 1, length = size - lastEnd } }) end
        handle:seek("end")
        handle:write(head)
        j.done = j.total
    end, done)
    if not started then handle:close() end
    return started and "started" or nil, missing
end

---------------------------------------------------------------------------------------------------- preview

---@type { set: AtmoPlayVideoSet, key: string }?
local preview = nil

function Video.close()
    if not preview then return end
    local set = preview.set
    preview = nil
    if set then pcall(set.close, set) end
end

---The preview of the videos that are on, playing from the start as players see them
local function open(names)
    local sound = Video.soundName()
    local own = false
    for _, name in ipairs(names) do own = own or name == sound end
    if not own then sound = names[1] end -- the one heard is off: the first on is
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
    preview = { set = set, key = table.concat(names, " ") }
    if set then pcall(set.play, set) end
end

-- the screens kept per undo state: every atmo edit commits a new state (as highlight's readyGhosts), so the
-- atmo (thousands of objects on converted maps) is read once per edit, not once a frame
local ready = { list = nil, count = 0, state = nil }

---An atmo object as a ray test for screens behind it (Atmo Play's Video.occluder), nil when it hides nothing
---(see-through, no depth) or isn't drawn at this graphics level
---@param obj FileParserEnvObj
---@param level integer Drawer.graphicsLevel()
---@return table?
local function occluderOf(obj, level)
    local p = obj.props
    local alpha = tonumber((tostring(p.color or ""):match("^%s*%S+%s+%S+%s+%S+%s+(%S+)"))) or 1
    if alpha < 1 or (p.no_depth and p.no_depth:match("^1")) or level < (tonumber(p.min_level) or 0)
        or level > (tonumber(p.max_level) or 2) then
        return nil
    end
    local g = MGE.AtmoLayer.ghost(obj)
    if not g then return nil end
    local f = g.frame -- its columns are the axes
    return Player.occluder(g.shape, g.pos, { f[1][1], f[2][1], f[3][1] }, { f[1][2], f[2][2], f[3][2] },
        { f[1][3], f[2][3], f[3][3] }, g.sides)
end

---@return table[] screens
---@return string[] names the videos that are on
---@return table<string, table> firsts each video's first screen's props
local function readyScreens()
    local list = ModData.parsed.atmo or {}
    local History = MGE.History
    local state = History and History.states and History.states[History.index]
    if state and ready.list == list and ready.count == #list and ready.state == state then
        return ready.screens, ready.names, ready.firsts
    end
    local screens, names, firsts = {}, {}, {}
    for _, obj in ipairs(list) do
        local p = obj.props
        local name = p.video and nameOf(obj)
        if name then
            if not firsts[name] then -- a video's first screen holds its settings
                firsts[name] = p
                if not isOn(p.video_off) then names[#names + 1] = name end
            end
            local pos, s = Colliders.numbers(p.pos), Colliders.numbers(p.sides)
            screens[#screens + 1] = {
                video = name, pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 },
                size = { math.max((s[1] or 1) - 2 * Video.INSET, 0.01), (s[2] or 1) + Video.FRONT,
                    math.max((s[3] or 1) - 2 * Video.INSET, 0.01) },
                rot = Driver.matrixTB(Colliders.frameOf(Colliders.numbers(p.rot))),
            }
        end
    end
    local occluders = {} -- only maps with screens need them
    if screens[1] then
        local level = Drawer.graphicsLevel() -- as when built (each undo step)
        for _, obj in ipairs(list) do
            local o = occluderOf(obj, level)
            if o then occluders[#occluders + 1] = o end
        end
    end
    ready.list, ready.count, ready.state, ready.occluders = list, #list, state, occluders
    ready.screens, ready.names, ready.firsts, ready.key = screens, names, firsts, table.concat(names, " ")
    return screens, names, firsts
end

-- this frame's camera for isSeen (WorldSelect's, measured once a frame)
local view = nil

---Whether a screen's picture can be seen now (facing, on screen, not behind walls): videos no one sees load no frames
---(as in Atmo Play)
local function isSeen(screen)
    if not view then return true end
    return Player.isSeen(screen, view, ready.occluders) -- seen, and its height on screen (the size loaded)
end
local function never() return false end

---A preview frame: loop flags as edited, frames due, the screens
---@param set AtmoPlayVideoSet?
local function step(set, screens, firsts, shown)
    if set then
        for _, player in ipairs(set.players) do player.loop = isOn(firsts[player.name].video_loop) end
        set:update(screens, shown and isSeen or never)
    end
    if shown then Player.drawScreens(set, screens) end
end

---draw3d: the videos that are on play on their screens (started again when which are on changes); off ones black.
---Called by highlight's hook before the atmo: see-through atmo writes depth, so screens drawn after it were hidden
---@param shown boolean false: the lists where atmo shows as ghosts. The screens aren't drawn (their boxes show as the
---ghosts they are) and their videos load nothing; time and sound go on
function Video.draw(shown)
    local screens, names, firsts = readyScreens()
    view = shown and MGE.WorldSelect and MGE.WorldSelect.measureProjection() or nil
    if not screens[1] then return Video.close() end
    local key = ready.key
    if not preview or preview.key ~= key then
        Video.close()
        if names[1] then open(names) else preview = { key = key } end
    end
    local ok, err = pcall(step, preview and preview.set, screens, firsts, shown)
    if not ok then
        MGE.say("video stopped: " .. tostring(err))
        Video.close()
        preview = { key = key } -- not tried again until which are on changes
    end
end

-- a graphics reload (changing graphics settings) gives the loaded texture ids to other textures
remove_hooks(Video.HOOKS)
add_hook("resolution_changed", Video.HOOKS, function()
    local set = preview and preview.set
    if set then pcall(set.reloadTextures, set) end
end)
table.insert(MGE.onQuit, function()
    Video.stopExport()
    Video.close()
    remove_hooks(Video.HOOKS)
end)

return Video
