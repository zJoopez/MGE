local ModData = MGE.ModData
local Atmo = MGE.Atmo
local FileHandler = MGE.FileHandler
local Colliders = MGE.AtmoPlay.Colliders
local Driver = MGE.AtmoPlay.Driver
local Player = MGE.AtmoPlay.Video
local Drawer = MGE.AtmoPlay.Drawer

local function normalized(path)
    local out, n = path, 1
    while n > 0 do out, n = out:gsub("[^/]+/%.%./", "", 1) end
    return out
end

local Video = {
    FOLDER = normalized(MGE.scriptPath .. "assets/videos/"),
    HOOKS = "mge_video",
    FRONT = 0.06,
    INSET = 0.01,
    SCREEN_WIDTH = 6.4,
    SCREEN_DEPTH = 0.2,
    MAX_PACK = 1900 * 1024 * 1024,
}
MGE.Video = Video
Video.FOLDERS = { Video.FOLDER }
for _, dir in ipairs({ normalized(MGE.scriptPath .. "../videos/"), "atmoplay/videos/" }) do
    if dir ~= Video.FOLDERS[#Video.FOLDERS] then Video.FOLDERS[#Video.FOLDERS + 1] = dir end
end
Player.FOLDERS = Video.FOLDERS

local function readFile(path)
    local file = io.open(path, "rb")
    if not file then return nil end
    local data = file:read("*a")
    file:close()
    return data
end

function Video.folderInfo(name)
    if not tostring(name):match("^[%w_-]+$") then return nil end
    local dir, text
    for _, folder in ipairs(Video.FOLDERS) do
        dir = folder .. name .. "/"
        text = readFile(dir .. "info.txt")
        if text then break end
    end
    if not text or not text:match("^atmovideo %d") then return nil end
    local info = {
        dir = dir,
        fps = tonumber(text:match("fps (%d+)")), frames = tonumber(text:match("frames (%d+)")),
        audio = text:match("audio audio%.ogg") ~= nil, divs = Player.folderDivs(text),
        bytes = tonumber(text:match("\nbytes (%d+)")),
    }
    if not text:match("\nper 4") then return nil end
    local w, h = text:match("frame (%d+) (%d+)")
    local tw, th = text:match("texture (%d+) (%d+)")
    if not (info.fps and info.frames and w and tw) then return nil end
    info.frame, info.texture, info.sizes = w .. "x" .. h, tw .. "x" .. th, table.concat(info.divs, ",")
    return info
end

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
    return Player.decode(first) ~= readFile(info.dir .. "f00001.png")
end

local ESCAPE = { ["\0"] = "=0", ["\n"] = "=n", ["\r"] = "=r", ["\26"] = "=z", ["="] = "==" }
local LINE = 240
local LINE_PATTERN = string.rep(".", LINE)

function Video.encode(write, data, marker)
    local text = data:gsub("[%z\n\r\26=]", ESCAPE)
    local full = #text - #text % LINE
    local length = full / LINE * (LINE + 5) + (full < #text and #text - full + 5 or 0)
    write(marker .. " " .. length .. "\r\n")
    if full > 0 then write((text:sub(1, full):gsub(LINE_PATTERN, "#v %0\r\n"))) end
    if full < #text then write("#v " .. text:sub(full + 1) .. "\r\n") end
end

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

function Video.check(name, limit)
    local info = Video.folderInfo(name)
    if not info then return nil, tostring(name) .. ": not found" end
    local function tooBig()
        return nil, name .. ": too large"
    end
    if info.bytes then
        if info.bytes > (limit or Video.MAX_PACK) then return tooBig() end
        return info.bytes, nil, info
    end
    local total = 0
    for _, each in ipairs(videoFiles(info)) do
        local handle = io.open(info.dir .. each.file, "rb")
        local size = handle and handle:seek("end") or 0
        if handle then handle:close() end
        if size == 0 then return nil, name .. ": " .. each.file .. " is missing" end
        total = total + size
        if total > (limit or Video.MAX_PACK) then return tooBig() end
    end
    return total, nil, info
end

function Video.writeBlock(name, info, write)
    write(string.format("#atmovideo 2 name=%s fps=%d frames=%d per=4 frame=%s texture=%s sizes=%s\r\n", name,
        info.fps, info.frames, info.frame, info.texture, info.sizes))
    for _, each in ipairs(videoFiles(info)) do
        local data = readFile(info.dir .. each.file)
        if not data then error(name .. ": " .. each.file .. " is missing", 0) end
        Video.encode(write, data, each.marker)
    end
    write("#atmovideo end\r\n")
end

function Video.pack(name)
    local bytes, err, info = Video.check(name)
    if not bytes then return nil, err end
    local parts = {}
    Video.writeBlock(name, info, function(text) parts[#parts + 1] = text end)
    return table.concat(parts)
end

function Video.screens()
    local out = {}
    for _, obj in ipairs(ModData.parsed.atmo or {}) do
        if obj.props.video then out[#out + 1] = obj end
    end
    return out
end

local function nameOf(obj)
    local video = obj.props.video
    return video and video:match("^%S+") or nil
end

local function isOn(value) return tostring(value):match("^1") ~= nil end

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

function Video.loops(name)
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name then return isOn(obj.props.video_loop) end
    end
    return false
end

function Video.isPlaying(name)
    for _, obj in ipairs(Video.screens()) do
        if nameOf(obj) == name then return not isOn(obj.props.video_off) end
    end
    return true
end

function Video.soundName()
    local screens = Video.screens()
    for _, obj in ipairs(screens) do
        if isOn(obj.props.video_sound) then return nameOf(obj) end
    end
    return screens[1] and nameOf(screens[1])
end

function Video.canShow(obj)
    return obj.kind == "atmo" and Colliders.shapeOf(obj.props.shape) == "box"
end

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

function Video.setLoop(objects, on) return setShared(objects, "video_loop", on) end

function Video.setPlaying(objects, on) return setShared(objects, "video_off", not on) end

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

local function sourceVideo(name)
    for _, each in ipairs(Atmo.videos(MGE.sourcePath)) do
        if each.name == name then return each end
    end
    return nil
end

function Video.list()
    local names, seen = {}, {}
    local function add(name)
        if name and not seen[name] then
            seen[name] = true
            names[#names + 1] = name
        end
    end
    for _, dir in ipairs(Video.FOLDERS) do
        for _, name in ipairs(get_folders("data/script/" .. dir:gsub("/$", "")) or {}) do
            if not seen[name] and Video.folderInfo(name) then add(name) end
        end
    end
    for _, each in ipairs(Atmo.videos(MGE.sourcePath)) do add(each.name) end
    table.sort(names)
    return names
end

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

Video.COPY = 1024 * 1024

local function sizeOf(item) return item.bytes or (item.entry and item.entry.size) or 0 end

local function writeItem(out, item, done)
    local entry = item.entry
    if entry then
        local last = ""
        for at = entry.from, entry.to, Video.COPY do
            last = entry.read(at, math.min(Video.COPY, entry.to - at + 1))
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

local function headOf(text) return (text:gsub("\r?\n", "\r\n")) .. "\r\n" end

local function put(handle, data)
    local ok, err = handle:write(data)
    if not ok then error("can't write: " .. tostring(err), 0) end
end

Video.WRITE_SLICE = 0.025
Video.WRITE_SAY_EVERY = 3
local JOB_HOOKS = "mge_video_write"

local job = nil

function Video.writing() return job ~= nil end

local function jobYield()
    if job and coroutine.running() == job.co and os.clock_real() - job.sliceStart >= Video.WRITE_SLICE then
        coroutine.yield()
    end
end

local function finishJob(ok, err)
    local ended = job
    if not ended then return end
    job = nil
    remove_hooks(JOB_HOOKS)
    for _, handle in ipairs(ended.files) do pcall(handle.close, handle) end
    if not ok then
        MGE.say("couldn't finish " .. ended.what .. (err and ": " .. tostring(err) or "") .. " (" .. ended.path ..
            " may be incomplete)")
    end
    if ended.onDone then ended.onDone(ok) end
end

local function startJob(what, path, total, body, onDone)
    if job then
        MGE.say("video is still being written: wait for it")
        return false
    end
    local j = { what = what, path = path, total = math.max(total, 1), done = 0, saidAt = os.clock_real(),
        sliceStart = 0, onDone = onDone, files = {} }
    j.co = coroutine.create(function() body(j) end)
    job = j
    add_hook("draw2d", JOB_HOOKS, function()
        if job ~= j then return end
        j.sliceStart = os.clock_real()
        local ok, err = coroutine.resume(j.co)
        if not ok then return finishJob(false, err) end
        if coroutine.status(j.co) == "dead" then return finishJob(true) end
        if j.sliceStart - j.saidAt >= Video.WRITE_SAY_EVERY then
            j.saidAt = j.sliceStart
            MGE.say(string.format("%s: %d%%", what, math.floor(j.done / j.total * 100)))
        end
    end)
    MGE.say(string.format("%s %s (%.0f MB)", what, path, total / 1048576))
    return true
end

function Video.stopWriting() finishJob(false, "stopped") end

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

Video.EXPORT_WARN = 500 * 1024 * 1024

function Video.exportQuestion(items, notes, complete)
    local lines, total = {}, 0
    for _, item in ipairs(items) do total = total + sizeOf(item) end
    if not complete then
        lines[#lines + 1] = "Not included:\n" .. table.concat(notes, "\n")
    end
    if total > Video.EXPORT_WARN then
        lines[#lines + 1] = "Large videos detected\nSharing as folders recommended"
    end
    if not lines[1] then return nil end
    return table.concat(lines, "\n")
end

local function writeExportTo(out, text, items, done)
    out(headOf(text))
    local finished = 0
    for _, item in ipairs(items) do
        writeItem(out, item, done and function(bytes) done(finished + bytes) end)
        finished = finished + sizeOf(item)
    end
end

function Video.writeExport(path, text, items)
    local file = io.open((path:gsub("^%.%./", "")), "wb", true)
    if not file then
        MGE.say("can't write " .. path)
        return false
    end
    local ok, err = pcall(writeExportTo, function(part) put(file, part) end, text, items)
    file:close()
    if not ok then MGE.say("couldn't write the video: " .. tostring(err)) end
    return ok
end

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
    for _, item in ipairs(items) do total = total + sizeOf(item) end
    return startJob("exporting the video", path, total, function(j)
        j.files[1] = file
        writeExportTo(function(part)
            put(file, part)
            jobYield()
        end, text, items, function(bytes) j.done = #text + bytes end)
    end, onDone)
end

function Video.prepareSave(target)
    local plan = { target = target, dropped = {} }
    local held = {}
    for _, each in ipairs(Atmo.videos(target)) do
        if each.index and not held[each.name] then
            held[each.name] = true
            plan.dropped[#plan.dropped + 1] = each.name
        end
    end
    return plan
end

function Video.saveWarning(plan)
    local lines = {}
    if plan.dropped[1] then
        lines[#lines + 1] = "This file has videos: saving removes them"
    end
    return lines[1] and table.concat(lines, "\n") or nil
end

local preview = nil
local cantShowSaid = false

function Video.close()
    if not preview then return end
    local set = preview.set
    preview = nil
    if set then pcall(set.close, set) end
end

local function open(names, key)
    if not Player.canShow() then
        if not cantShowSaid then
            cantShowSaid = true
            MGE.say("this Toribash version can't show videos (5.78 can)")
        end
        preview = { set = nil, key = key }
        return
    end
    local sound = Video.soundName()
    local own = false
    for _, name in ipairs(names) do own = own or name == sound end
    if not own then sound = names[1] end
    local screens, mods = {}, {}
    for _, name in ipairs(names) do
        screens[#screens + 1] = { video = name, loop = Video.loops(name) }
        local entry = sourceVideo(name)
        if entry and entry.index and not Video.stale(entry, name) then
            mods[name] = { read = entry.read, index = entry.index }
        end
    end
    local set, errors = Player.newSet(screens, mods, sound)
    for _, err in ipairs(errors) do MGE.say(tostring(err)) end
    preview = { set = set, key = key }
    if set then pcall(set.play, set) end
end

local ready = { list = nil, count = 0, state = nil }

local function occluderOf(obj, level)
    local p = obj.props
    local alpha = tonumber((tostring(p.color or ""):match("^%s*%S+%s+%S+%s+%S+%s+(%S+)"))) or 1
    if alpha < 1 or (p.no_depth and p.no_depth:match("^1")) or level < (tonumber(p.min_level) or 0)
        or level > (tonumber(p.max_level) or 2) then
        return nil
    end
    local g = MGE.AtmoLayer.ghost(obj)
    if not g then return nil end
    local f = g.frame
    return Player.occluder(g.shape, g.pos, { f[1][1], f[2][1], f[3][1] }, { f[1][2], f[2][2], f[3][2] },
        { f[1][3], f[2][3], f[3][3] }, g.sides)
end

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
            if not firsts[name] then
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
    local occluders = {}
    if screens[1] then
        local level = Drawer.graphicsLevel()
        for _, obj in ipairs(list) do
            local o = occluderOf(obj, level)
            if o then occluders[#occluders + 1] = o end
        end
    end
    local parts = {}
    for i, name in ipairs(names) do parts[i] = name .. (isOn(firsts[name].video_loop) and "+loop" or "") end
    parts[#parts + 1] = "sound=" .. tostring(Video.soundName())
    ready.list, ready.count, ready.state, ready.occluders = list, #list, state, occluders
    ready.screens, ready.names, ready.firsts, ready.key = screens, names, firsts, table.concat(parts, " ")
    return screens, names, firsts
end

local view = nil

local function isSeen(screen)
    if not view then return true end
    return Player.isSeen(screen, view, ready.occluders)
end
local function never() return false end

local function step(set, screens, firsts, shown)
    if set then
        for _, player in ipairs(set.players) do player.loop = isOn(firsts[player.name].video_loop) end
        set:update(screens, shown and isSeen or never)
    end
    if shown then Player.drawScreens(set, screens) end
end

function Video.draw(shown)
    local screens, names, firsts = readyScreens()
    view = shown and MGE.WorldSelect and MGE.WorldSelect.measureProjection() or nil
    if not screens[1] then return Video.close() end
    local key = ready.key
    if not preview or preview.key ~= key then
        Video.close()
        if names[1] then open(names, key) else preview = { key = key } end
    end
    local ok, err = pcall(step, preview and preview.set, screens, firsts, shown)
    if not ok then
        MGE.say("video stopped: " .. tostring(err))
        Video.close()
        preview = { key = key }
    end
end

remove_hooks(Video.HOOKS)
add_hook("resolution_changed", Video.HOOKS, function()
    local set = preview and preview.set
    if set then pcall(set.reloadTextures, set) end
end)
table.insert(MGE.onQuit, function()
    Video.stopWriting()
    Video.close()
    remove_hooks(Video.HOOKS)
end)

return Video
