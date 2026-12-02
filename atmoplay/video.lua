local NS = ATMOPLAY_LOADING

local Video = {
    PER = 4,
    SLOTS = 3,
    BOOST = 4,
    LIT_BASE = 0.69,
    LIT_DIR = 0.31,
    FLAT = 0.00001,
    RECESS = 0.01,
    SLOW_FRAME = 1 / 57,
    RECOVERED_FRAME = 1 / 59,
    YIELD_EVERY = 0.5,
    measure = nil,
}

local UNESCAPE = { ["=0"] = "\0", ["=n"] = "\n", ["=r"] = "\r", ["=z"] = "\26", ["=="] = "=" }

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

local SLICE_TURNS = {
    [2] = { { 1, 0, 0 }, { 0, 0, 1 }, { 0, -1, 0 } },
    [3] = { { -1, 0, 0 }, { 0, -1, 0 }, { 0, 0, 1 } },
    [4] = { { -1, 0, 0 }, { 0, 0, -1 }, { 0, -1, 0 } },
}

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

function Video.index(text, from)
    for _, video in ipairs(NS.Format.videoRanges(text)) do
        if video.from == (from or 1) then return video.index end
    end
    return nil
end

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

function Video.folderDivs(text)
    local divs = { 1 }
    for div in (text:match("\nsizes ([%d ]+)") or ""):gmatch("%d+") do
        if tonumber(div) > 1 then divs[#divs + 1] = tonumber(div) end
    end
    table.sort(divs)
    return divs
end

function Video.textureFile(i, div)
    if div == 1 then return string.format("f%05d.png", i) end
    return string.format("f%05d_%d.png", i, div)
end

local function normalized(path)
    local out, n = path, 1
    while n > 0 do out, n = out:gsub("[^/]+/%.%./", "", 1) end
    return out
end

Video.FOLDERS = nil

function Video.folders()
    if Video.FOLDERS then return Video.FOLDERS end
    local root = (NS.scriptPath:gsub("atmoplay/$", ""))
    local list, seen = {}, {}
    local dirs = { root .. "videos/", "atmoplay/videos/", root .. "mge/assets/videos/", "mge/mge/assets/videos/" }
    for _, dir in ipairs(dirs) do
        dir = normalized(dir)
        if not seen[dir] then seen[dir], list[#list + 1] = true, dir end
    end
    return list
end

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

local PNG_CHECK = "\137\80\78\71\13\10\26\10\0\0\0\13\73\72\68\82\0\0\0\1\0\0\0\1\8\2\0\0\0\144\119\83\222\0\0\0" ..
    "\15\73\68\65\84\120\1\1\4\0\251\255\0\255\255\255\5\254\2\254\73\102\110\43\0\0\0\0\73\69\78\68\174\66\96\130"
Video.pngLoads = nil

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

local Player = {}
Player.__index = Player

function Video.new(name, mod)
    if not tostring(name):match("^[%w_-]+$") then return nil, "bad video name " .. tostring(name) end
    local source, err = fromMod(mod, name), nil
    if not source then source, err = fromFolder(name) end
    if not source then return nil, err or "no video " .. name .. " in the mod or in a video folder" end
    return setmetatable({ name = name, source = source, state = "stopped", slots = {}, paths = {}, slot = 0, written = {},
        dir = normalized(NS.scriptPath .. "video/") }, Player)
end

function Player:free(k)
    if self.slots[k] then
        unload_texture(self.slots[k])
        self.slots[k], self.paths[k] = nil, nil
    end
end

function Player:write(k, i, div)
    if not self.hasDir then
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

function Player:show(i, div)
    local strip = (i - 1) % Video.PER + 1
    i = math.floor((i - 1) / Video.PER) + 1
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
    if not id or id < 0 then return end
    for j, other in pairs(self.slots) do
        if other == id then self.slots[j], self.paths[j] = nil, nil end
    end
    self.slots[k], self.paths[k], self.slot, self.texture = id, path, k, id
    self.loaded, self.strip, self.div = i, strip, div
end

Video.FIT = 0.75
Video.COARSER_MARGIN = 1.25

function Player:pickDiv(pixels, coarser)
    local divs, height = self.source.divs, self.source.height
    if not divs or #divs < 2 then return 1 end
    local k = 1
    if pixels and height then
        local current = self.div or 1
        for j = #divs, 1, -1 do
            local need = pixels * Video.FIT * (divs[j] > current and Video.COARSER_MARGIN or 1)
            if height / divs[j] >= need or j == 1 then
                k = j
                break
            end
        end
    end
    return divs[math.min(k + (coarser or 0), #divs)]
end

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

function Player:prepare(i, div)
    local t0 = os.clock_real()
    local k = self.slot % Video.SLOTS + 1
    self.ready = nil
    self:free(k)
    local path, readMs, writeMs = self:write(k, i, div)
    local spent = os.clock_real() - t0
    self.ready = { i = i, div = div, k = k, path = path, readMs = readMs, writeMs = writeMs, spent = spent }
    return spent
end

function Player:prepareNext(at, coarser)
    if self.source.folder or self.state ~= "playing" or not self.texture or not self.seen then return nil end
    local i = self:nextTexture(at)
    if not i then return nil end
    local div = self:pickDiv(self.pixels, coarser)
    local ready = self.ready
    if ready and ready.i == i and ready.div == div then return nil end
    return self:prepare(i, div)
end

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

function Player:update(visible, mayLoad, coarser)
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
    if math.floor((index - 1) / Video.PER) + 1 ~= self.shown then
        if mayLoad == false then return ended, false end
        local seen, pixels = visible ~= false, nil
        if type(visible) == "function" then seen, pixels = visible(self) end
        self.seen, self.pixels = seen, pixels
        if not seen then
            if self.texture then return ended, false end
            pixels = 0
        end
        self:show(index, self:pickDiv(pixels, coarser))
        return ended, true
    end
    self:show(index)
    return ended, false
end

function Video.readLight()
    if get_option("shaders") == 0 then return nil end
    local v = get_shader_option(8)
    local x, y, z = v[1], v[2], v[3]
    local l = math.sqrt(x * x + y * y + z * z)
    if l < 1e-6 then return { 0, 0, 0 } end
    return { x / l, y / l, z / l }
end

local lightCache = { at = nil, value = nil }

function Video.currentLight()
    local now = os.clock_real()
    if not lightCache.at or now - lightCache.at >= 1 then lightCache.at, lightCache.value = now, Video.readLight() end
    return lightCache.value
end

function Video.forgetLight() lightCache.at = nil end

function Video.boost(m, light)
    if not light then return Video.BOOST end
    local facing = -(m.r1 * light[1] + m.r5 * light[2] + m.r9 * light[3])
    facing = math.min(math.max(facing, 0), 1)
    return 1 / (Video.LIT_BASE + Video.LIT_DIR * facing)
end

function Player:draw(screens)
    if not self.texture then return end
    local light = Video.currentLight()
    for _, s in ipairs(screens) do
        if s.video == self.name then
            local p, m, w, d, h = s.pos, s.rot, s.size[1], s.size[2], s.size[3]
            local skin, recess = Video.FLAT, math.min(Video.RECESS, d / 2)
            local front = (skin - d) / 2
            local rot = Video.slice(s, self.strip)
            local side = self.strip == 2 or self.strip == 4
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

function Player:reloadTextures()
    for k, path in pairs(self.paths) do
        local id = load_texture(path)
        if id and id >= 0 then self.slots[k] = id else self.slots[k], self.paths[k] = nil, nil end
    end
    self.texture = self.slots[self.slot]
    if not self.texture then self.shown, self.loaded = nil, nil end
end

function Player:close()
    self:stop()
    for _, id in pairs(self.slots) do unload_texture(id) end
    self.slots, self.paths, self.texture, self.shown, self.loaded, self.ready = {}, {}, nil, nil, nil, nil
    for path in pairs(self.written) do writeFile(path, "") end
    self.written = {}
end

local Set = {}
Set.__index = Set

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
        if state == "stopped" or player.state == "paused" then player:play() end
    end
end

function Set:pause()
    for _, player in ipairs(self.players) do player:pause() end
end

function Set:stop()
    for _, player in ipairs(self.players) do player:stop() end
end

function Video.slowFrames()
    local cap = tonumber((get_option("fpscap")))
    if cap and cap > 0 and cap <= 60 then return 1 / (cap * 0.9), 1 / (cap * 0.94) end
    return Video.SLOW_FRAME, Video.RECOVERED_FRAME
end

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

Video.BUDGET = 0.2
Video.BUDGET_EVERY = 1
Video.SHARPER_COST = 3.5
Video.SHARPER_RATIO = { 1.5, 4 }
Video.SHARPER_ROOM = 0.9
Video.COST_SMOOTHING = 0.3

function Set:budget(now)
    local window = self.window
    if not window then
        self.window = { at = now, spent = 0 }
        return
    end
    local coarser = self.coarser or 0
    if coarser < 2 and window.spent > Video.BUDGET * Video.BUDGET_EVERY then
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

function Set:newWindow(now)
    self.window.at, self.window.spent = now, 0
    for _, player in ipairs(self.players) do player.spentNow = 0 end
end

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

function Set:update(screens, isSeen)
    local before = self:state()
    local now = os.clock_real()
    self:pace(now)
    self:budget(now)
    local count, first, used = #self.players, self.turn or 1, false
    local visible = true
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

Video.OCCLUSION_EVERY = 0.25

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

local function clamp01(v)
    if v < 0 then return 0 elseif v > 1 then return 1 end
    return v
end

local function segmentsDist2(dx, dy, dz, bx, by, bz, ex, ey, ez)
    local rx, ry, rz = -bx, -by, -bz
    local a, e, f = dx * dx + dy * dy + dz * dz, ex * ex + ey * ey + ez * ez, ex * rx + ey * ry + ez * rz
    local s, t = 0, 0
    if a <= 1e-12 then
        if e > 1e-12 then t = clamp01(f / e) end
    else
        local c = dx * rx + dy * ry + dz * rz
        if e <= 1e-12 then
            s = clamp01(-c / a)
        else
            local b = dx * ex + dy * ey + dz * ez
            local denom = a * e - b * b
            if denom > 1e-12 then s = clamp01((b * f - c * e) / denom) end
            t = (b * s + f) / e
            if t < 0 then
                t, s = 0, clamp01(-c / a)
            elseif t > 1 then
                t, s = 1, clamp01((b - c) / a)
            end
        end
    end
    local qx, qy, qz = rx + dx * s - ex * t, ry + dy * s - ey * t, rz + dz * s - ez * t
    return qx * qx + qy * qy + qz * qz
end

function Video.blocked(occluders, ax, ay, az, bx, by, bz)
    local dx, dy, dz = bx - ax, by - ay, bz - az
    local dd = dx * dx + dy * dy + dz * dz
    for _, o in ipairs(occluders) do
        local c = o.c
        local cx, cy, cz = c[1] - ax, c[2] - ay, c[3] - az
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

local AIMS = { { 0, 0 }, { 0.8, 0.8 }, { 0.8, -0.8 }, { -0.8, 0.8 }, { -0.8, -0.8 } }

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

local CORNERS = { { 1, 1 }, { 1, -1 }, { -1, -1 }, { -1, 1 } }
local NEAR = 0.05
local depths, sides, ups = {}, {}, {}
local lox, loy, hix, hiy
local px, py = {}, {}

local function grow(view, d, a, b)
    local sx = view.cx + view.m11 * a / d + view.m12 * b / d
    local sy = view.cy + view.m21 * a / d + view.m22 * b / d
    if sx < lox then lox = sx end
    if sx > hix then hix = sx end
    if sy < loy then loy = sy end
    if sy > hiy then hiy = sy end
end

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
        if (d1 >= NEAR) ~= (d2 >= NEAR) then
            local t = (d1 - NEAR) / (d1 - d2)
            grow(view, NEAR, sides[k] + (sides[n] - sides[k]) * t, ups[k] + (ups[n] - ups[k]) * t)
        end
    end
    if hix < lox then return false, 0 end
    local inView = hix >= 0 and lox <= view.w and hiy >= 0 and loy <= view.h
    local pixels = math.max(hiy - loy, hix - lox)
    if depths[1] >= NEAR and depths[2] >= NEAR and depths[3] >= NEAR and depths[4] >= NEAR then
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

local playing = {}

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

function Set:draw(screens)
    Video.drawScreens(self, screens)
end

function Set:close()
    for _, player in ipairs(self.players) do player:close() end
end

function Set:reloadTextures()
    Video.forgetLight()
    for _, player in ipairs(self.players) do player:reloadTextures() end
end

NS.Video = Video
return Video
