local FileHandler = MGE.FileHandler
local ModData = MGE.ModData

local Atmo = {
    folder = "../data/atmospheres/",
    prefix = "MGE - ",
    state = { header = {} },
    headerVersion = 0,
}
MGE.Atmo = Atmo

function Atmo.parse(lines)
    local file = { header = {}, objects = {}, trailer = {} }
    local i = 1
    while i <= #lines and not lines[i]:match("^%s*env_obj%s") do
        file.header[#file.header + 1] = lines[i]
        i = i + 1
    end
    while i <= #lines do
        local name = lines[i]:match("^%s*env_obj%s+(.-)%s*$")
        if name then
            local block = { kind = "env_obj", header = "env_obj 0", lines = {} }
            i = i + 1
            while i <= #lines and not lines[i]:match("^%s*env_obj%s") and not lines[i]:match("^%s*player%s") do
                if not lines[i]:match("^%s*$") then block.lines[#block.lines + 1] = lines[i] end
                i = i + 1
            end
            local obj = FileHandler.parseBlock(block)
            if obj.props.size ~= nil then
                obj.props.sides = obj.props.sides or obj.props.size
                obj.props.size = nil
                for _, entry in ipairs(obj.lines) do
                    if entry.key == "size" then entry.key = "sides" end
                end
            end
            obj.atmoName, obj.kind = name, "atmo"
            file.objects[#file.objects + 1] = obj
            obj.id = #file.objects
        else
            file.trailer[#file.trailer + 1] = lines[i]
            i = i + 1
        end
    end
    while #file.header > 0 and file.header[#file.header]:match("^%s*$") do table.remove(file.header) end
    while #file.trailer > 0 and file.trailer[#file.trailer]:match("^%s*$") do table.remove(file.trailer) end
    return file
end

local KEY_ORDER = { "shape", "pos", "rot", "sides", "color" }
local KEY_RANK = {}
for i, key in ipairs(KEY_ORDER) do KEY_RANK[key] = i end

local function fileKey(key) return key == "sides" and "size" or key end

function Atmo.text(file)
    local lines = {}
    for _, line in ipairs(file.header or {}) do lines[#lines + 1] = line end
    if #lines > 0 then lines[#lines + 1] = "" end
    local used = {}
    for _, obj in ipairs(file.objects) do
        if obj.atmoName then used[obj.atmoName] = true end
    end
    local next = 0
    for _, obj in ipairs(file.objects) do
        local name = obj.atmoName
        if not name then
            repeat
                next = next + 1
                name = "mge_" .. next
            until not used[name]
            used[name] = true
        end
        lines[#lines + 1] = "env_obj " .. name
        FileHandler.appendObjectLines(lines, obj, KEY_RANK, fileKey)
        lines[#lines + 1] = ""
    end
    for _, line in ipairs(file.trailer or {}) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
end

function Atmo.fromMod(obj)
    local c = obj.props.color
    if not c then return end
    local n = {}
    for v in c:gmatch("%S+") do n[#n + 1] = tonumber(v) or 1 end
    local over = false
    for k = 1, 4 do
        local v = n[k] or 1
        local clamped = math.min(math.max(v, 0), k == 4 and 1 or 2)
        if clamped ~= v then over = true end
        n[k] = clamped
    end
    if over then obj.props.color = FileHandler.formatNumbers(n[1], n[2], n[3], n[4]) end
end

function Atmo.fileName(modPath)
    local name = tostring(modPath or ""):gsub("^.*[/\\]", ""):gsub("%.tbm$", "")
    if name == "" then return nil end
    return Atmo.prefix .. name .. ".atmo"
end

function Atmo.contentCount()
    local count = #(ModData.parsed.atmo or {})
    for _, line in ipairs(Atmo.state.header) do
        if line:match("^%s*shader%s+%S") then return count + 1 end
    end
    return count
end

function Atmo.currentText()
    return (Atmo.cachedText(ModData.parsed.atmo or {}, Atmo.state.header))
end

local textCache = { objects = nil, header = nil, text = nil, snap = nil }

local function sameProps(s, b)
    local a, n = s.props, 0
    for k, v in pairs(b) do
        if a[k] ~= v then return false end
        n = n + 1
    end
    return n == s.count
end

function Atmo.cachedText(objects, header)
    local headerText = table.concat(header or {}, "\n")
    local snap = textCache.snap
    local sameList = textCache.objects == objects and textCache.header == headerText and snap ~= nil
        and #snap == #objects
    local changed = {}
    if sameList then
        for i, obj in ipairs(objects) do
            local s = snap[i]
            if s.obj ~= obj then
                sameList = false
                break
            end
            if s.lines ~= obj.lines or s.name ~= obj.atmoName or not sameProps(s, obj.props) then
                changed[#changed + 1] = i
            end
        end
        if sameList and #changed == 0 then return textCache.text, snap end
    end
    local function snapshot(obj)
        local props, count = {}, 0
        for k, v in pairs(obj.props) do
            props[k] = v
            count = count + 1
        end
        return { obj = obj, props = props, count = count, lines = obj.lines, name = obj.atmoName }
    end
    if sameList then
        for _, i in ipairs(changed) do snap[i] = snapshot(objects[i]) end
    else
        snap = {}
        for i, obj in ipairs(objects) do snap[i] = snapshot(obj) end
    end
    local text = Atmo.text({ header = header, objects = objects })
    textCache.objects, textCache.header, textCache.text, textCache.snap = objects, headerText, text, snap
    return text, snap
end

function Atmo.hasChanges()
    if Atmo.state.text == nil then return Atmo.contentCount() > 0 end
    return Atmo.currentText() ~= Atmo.state.text
end

MGE_SHADER_BEFORE = MGE_SHADER_BEFORE

function Atmo.rememberShader()
    if MGE_SHADER_BEFORE or not get_shader_name then return end
    MGE_SHADER_BEFORE = (tostring(get_shader_name() or ""):gsub("^data/shader/", ""))
end

function Atmo.shaderName()
    for _, line in ipairs(Atmo.state.header or {}) do
        local name = line:match("^%s*shader%s+(.-)%s*$")
        if name and name ~= "" then return name end
    end
    return nil
end

function Atmo.applyShader(restore)
    if not runCmd then return end
    local name = not restore and Atmo.shaderName() or nil
    local file
    if name then
        file = name:find("%.inc$") and name or (name .. ".inc")
    else
        file = (MGE_SHADER_BEFORE and MGE_SHADER_BEFORE ~= "") and MGE_SHADER_BEFORE or "default.inc"
    end
    if file == Atmo.appliedShader then return end
    Atmo.appliedShader = file
    runCmd("lws " .. file)
end

function Atmo.load(modPath, embedded)
    local name = Atmo.fileName(modPath)
    local lines = embedded
    if not lines then
        ModData.parsed.atmo = {}
        Atmo.state = { name = name, text = nil, header = {} }
        return
    end
    local file = Atmo.parse(lines)
    ModData.parsed.atmo = file.objects
    Atmo.state = { name = name, header = file.header }
    Atmo.state.text = Atmo.currentText()
end

function Atmo.bundledText(modText)
    if Atmo.contentCount() == 0 then return modText end
    local Format = MGE.AtmoPlay.Format
    local out = { MGE.FileHandler.withNote(modText, Format.DRAW_NOTE), "", Format.headerLine({ mode = Format.DRAW_MODE }) }
    Atmo.appendHidden(out, Atmo.currentText())
    return table.concat(out, "\n")
end

local function modReader(path)
    local Format = MGE.AtmoPlay.Format
    local read, size = Format.fileReader(((MGE.modFolder .. path):gsub("^%.%./", "")))
    if read then return read, size end
    local raw = FileHandler.readRaw(MGE.modFolder .. path)
    if not raw then return nil end
    local textRead, textSize = Format.reader(raw)
    return textRead, textSize, true
end
Atmo.modReader = modReader

local scans = {}
local SCAN_SIGN = 4096

local function signOf(read, size)
    local n = math.min(size, SCAN_SIGN)
    return read(1, n) .. read(size - n + 1, n)
end

function Atmo.scan(path)
    if not path then return nil end
    local read, size, held = modReader(path)
    if not read or not size then return nil end
    local Format = MGE.AtmoPlay.Format
    return Format.batch(read, function()
        local sign = signOf(read, size)
        local last = scans[path]
        if last and last.size == size and last.sign == sign then return last end
        local blocks, videos = Format.scanVideos(read, size), {}
        for _, video in ipairs(blocks) do
            if video.name and video.to then
                videos[#videos + 1] = { name = video.name, header = video.header, index = video.index,
                    from = video.from, to = video.to, size = video.to - video.from + 1, file = path, read = read }
            end
        end
        local scan = { read = read, size = size, sign = sign, blocks = blocks, videos = videos }
        scans[path] = not held and scan or nil
        return scan
    end)
end

function Atmo.videos(path)
    local scan = Atmo.scan(path)
    return scan and scan.videos or {}
end

function Atmo.appendHidden(out, text)
    local prefix = MGE.AtmoPlay.Format.ATMO_PREFIX
    for line in (text .. "\n"):gmatch("(.-)\n") do
        out[#out + 1] = line == "" and "#@" or (prefix .. line)
    end
end

function Atmo.export(modPath)
    local name = Atmo.fileName(modPath)
    if not name or not FileHandler.writeText(Atmo.folder .. name, Atmo.currentText()) then return nil end
    return name
end

function Atmo.markSaved()
    Atmo.state.text = Atmo.currentText()
end

return Atmo
