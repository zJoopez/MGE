-- The playable-mod format (docs/atmo-play-plan.md): an ordinary .tbm with marked pool objects (hidden static
-- POOL_MARKER blocks; with props also dynamic ones on ids 1-48 and a parking platform), the mod's own static
-- objects that join the pool (REAL_MARKER: real without Atmo Play, its copy drawn in their place with it), a header
-- line ("#atmoplay v2 rule=1 radius=4"; no rule: the atmo is only drawn), then the atmo as "#@ " lines, which
-- neither the mod loader nor the atmo parser reads

local NS = ATMOPLAY_LOADING

---@class AtmoPlayHeader
---@field version integer format version (the v in "#atmoplay v2")
---@field rule integer? Pool.RULES
---@field radius number? pool reach from a player's center
---@field dradius number? props' reach
---@field eventrate integer? events' ongoing actions step every this many frames (events.lua), nil: 1

---@class AtmoPlayPoolObject
---@field id integer the env_obj id as written (the game's object id is id - 1)
---@field shape string
---@field friction string? lines as written, nil without them
---@field hardness string?
---@field pos string? the dynamic pool's parking spot
---@field sides string? the dynamic pool's own size
---@field mass string?
---@field bounce string?
---@field flag string?
---@field visible string? its visible line

---@class AtmoPlayRealObject: AtmoPlayPoolObject a mod object in the pool too
---@field props table<string, string> its lines (later keys win)

---@class AtmoPlayModFile
---@field header AtmoPlayHeader? nil when the mod isn't playable
---@field atmo string[] the atmo lines, ATMO_PREFIX removed
---@field pool AtmoPlayPoolObject[] in file order
---@field dynamic AtmoPlayPoolObject[] the props' pool, in file order
---@field park integer? the parking platform's id
---@field log integer? the fire log's id (atmo statics' events, events.lua)
---@field real AtmoPlayRealObject[] the mod's objects in the pool, in file order
---@field own AtmoPlayOwnObject[] the mod's other objects (the game draws them), in file order
---@field linked table<integer, boolean> 1-based ids of joint-linked objects

---@class AtmoPlayOwnObject
---@field id integer 1-based, as the file
---@field visible string? its visible line
---@field flag string? its flag line
---@field events string? its events line (EVENTS_LINE), the prefix taken off
---@field pos string? its pos line
---@field sides string? its sides line

---@class AtmoPlayFormat
local Format = {
    VERSION = 2, -- 2: atmo collision by `collide` lines (v1 mods upgraded on read: Format.upgradeAtmo)
    POOL_MARKER = "#atmoplay pool",
    -- static pool objects are shown grey: replays without Atmo Play show the solid parts near the players
    POOL_COLOR = "0.5 0.5 0.5 1",
    DYNAMIC_MARKER = "#atmoplay dynamic",
    PARK_MARKER = "#atmoplay park",
    REAL_MARKER = "#atmoplay real",
    LOG_MARKER = "#atmoplay log", -- atmo statics' events: their fire log (events.lua), a hidden static object
    EVENTS_LINE = "#atmoplay events", -- a mod object's events (events.lua): "#atmoplay events 120 move 0 0 5; ..."
    NOTE = "#atmoplay note: a playable atmo map: its atmo is solid with the Atmo Play script (without it only the mod's own objects are)",
    DRAW_NOTE = "#atmoplay note: this mod's atmo is in its #@ lines, drawn by the Atmo Play script (MGE exports it as an .atmo file)",
    ATMO_PREFIX = "#@ ",
    -- copies' entity names: never an atmo entity's (parent lines name those)
    COPY_PREFIX = "atmoplay_real_",
}

-- words that start a section of a mod file: a block ends at the next one
local SECTION_WORDS = {
    gamerule = true,
    body = true,
    joint = true,
    player = true,
    env_obj = true,
    env_obj_joint = true,
}
Format.SECTION_WORDS = SECTION_WORDS -- read only (MGE's file_handler.lua)

---@param line string
---@return boolean
function Format.isSectionStart(line)
    local word = line:match("^%s*(%S+)")
    return word ~= nil and SECTION_WORDS[word] == true
end

---A Windows full path: the mod gamerule of a mod opened as toribash.exe <file>.tbm (measured)
---@param path string?
---@return boolean
function Format.isFullPath(path)
    return tostring(path or ""):match("^%a:[\\/]") ~= nil
end

---A mod path from resolveModPath as a Files path. A full path goes through as "../" + it: Files.Open opens it from
---the root, and io.open with root opens a full path anywhere (measured)
---@param path string under data/mod, or a full path
---@param folder string data/mod as a Files path
---@return string
function Format.modFile(path, folder)
    if Format.isFullPath(path) then return "../" .. path end
    return folder .. path
end

---The loaded mod's path under data/mod (a full path for a mod opened from outside the game), nil for the built-in
---classic ("classic" without .tbm). The mod gamerule keeps the /lm folder: a file at that path wins, else find_mod's
---(it ignores the folder; measured in game)
---@param name string? the mod gamerule
---@param folder string data/mod as a Files path
---@return string?
function Format.resolveModPath(name, folder)
    name = tostring(name or "")
    if not name:match("%.tbm$") then return nil end
    if Format.isFullPath(name) then
        -- io.open taking full paths is undocumented: if an update refuses them (nil or an error), it's not found
        local ok, exists = pcall(Files.Exists, Format.modFile(name, folder))
        return ok and exists and name or nil
    end
    if Files.Exists(folder .. name) then return name end
    local found = find_mod and find_mod(name)
    if type(found) == "string" and found ~= "" then return found end
    return nil
end

-- Video blocks (docs/atmo-video-plan.md) run to hundreds of MB: a mod's are found by reading it a chunk at a time,
-- never whole. read(first, count) gives bytes from position first (1-based)

local CHUNK = 1024 * 1024
local OVERLAP = 256 -- longer than a marker line
local MARKS = { "\n#atmovideo ", "\n#vf", "\n#va" }

---@class AtmoVideoBlock
---@field from integer its "#atmovideo" line's first byte
---@field to integer? its last byte, nil when it's cut short
---@field header string
---@field name string?
---@field index AtmoVideoIndex? nil for one Atmo Play can't play

---@class AtmoVideoSize one size of a video's textures: texture i's lines from first[i] to last[i]
---@field div integer the picture's height is the full one's / div
---@field first integer[]
---@field last integer[]

---@class AtmoVideoIndex
---@field name string
---@field fps integer
---@field frames integer video frames (4 a texture)
---@field height integer? the full size's frame height in pixels
---@field sizes AtmoVideoSize[] full size first, then smaller ones (div 2, 4)
---@field first integer[] the full size's (sizes[1])
---@field last integer[]
---@field audio integer[]? { first, last }

---A text as a reader
---@param text string
---@return fun(first: integer, count: integer): string read
---@return integer size
function Format.reader(text)
    return function(first, count) return text:sub(first, first + count - 1) end, #text
end

-- a file reader's batch (Format.batch), weak: gone with the reader
local batches = setmetatable({}, { __mode = "k" })

---A file as a reader, opened for each read (nothing held between frames; Format.batch holds it for a scan)
---@param path string from Toribash's folder
---@return (fun(first: integer, count: integer): string)? read nil when the file can't be read byte for byte
---@return integer? size
function Format.fileReader(path)
    local file = io.open(path, "rb", true)
    if not file then return nil end
    local size = file:seek("end")
    file:close()
    if not size then return nil end
    local held = nil
    local function read(first, count)
        local handle = held or io.open(path, "rb", true)
        if not handle then error("can't read " .. path, 0) end
        handle:seek("set", first - 1)
        local bytes = handle:read(count)
        if handle ~= held then handle:close() end
        return bytes or ""
    end
    batches[read] = function(fn)
        if held then return fn() end
        held = io.open(path, "rb", true)
        local results = { pcall(fn) }
        if held then held:close() end
        held = nil
        if not results[1] then error(results[2], 0) end
        return unpack(results, 2, table.maxn(results))
    end
    return read, size
end

---Runs fn with a file reader's file kept open: a scan's thousands of reads each opened it (1.48 GB mod: 318 ms,
---62 held). Other readers just run fn. Don't yield inside
---@param read fun(first: integer, count: integer): string
---@param fn fun(): ...
---@return ... fn's
function Format.batch(read, fn)
    local batch = batches[read]
    if batch then return batch(fn) end
    return fn()
end

---A texture's marker line: its div, nil for another line. "#vf <div> <length>" (length: its "#v " lines' bytes,
---line breaks included, so a scan jumps to the next marker); without a length "#vf" (full) and "#vf <div>" (2, 4)
---@param line string
---@return integer?
function Format.textureDiv(line)
    if line == "#vf" then return 1 end
    local div, length = line:match("^#vf (%d+) ?(%d*)$")
    div = tonumber(div)
    if not div then return nil end
    if length == "" then return div >= 2 and div or nil end
    return div >= 1 and div or nil
end

---An item marker's data length ("#vf <div> <length>", "#va <length>"), nil without one
---@param line string
---@return integer?
function Format.itemLength(line)
    return tonumber(line:match("^#vf %d+ (%d+)$") or line:match("^#va (%d+)$"))
end

local function isAudio(line) return line == "#va" or line:match("^#va %d+$") ~= nil end

-- a block's index from its frame and audio marker lines; nil for one Atmo Play can't play
---@return AtmoVideoIndex?
local function indexOf(block, items, finish)
    local header = block.header
    local fps, frames = tonumber(header:match("fps=(%d+)")), tonumber(header:match(" frames=(%d+)"))
    if not header:match("^#atmovideo 2 .* per=4 ") or not block.name or not fps or fps < 1 or not frames then
        return nil
    end
    local index = { name = block.name, fps = fps, frames = frames, sizes = {},
        height = tonumber(header:match(" frame=%d+x(%d+)")) }
    local byDiv = {}
    for k, item in ipairs(items) do
        -- the data runs to the line break before the next marker
        local first, last = item.after, (items[k + 1] and items[k + 1].at or finish) - 2
        local div = Format.textureDiv(item.line)
        if div then
            local size = byDiv[div]
            if not size then
                size = { div = div, first = {}, last = {} }
                byDiv[div] = size
                index.sizes[#index.sizes + 1] = size
            end
            size.first[#size.first + 1], size.last[#size.last + 1] = first, last
        else
            index.audio = { first, last }
        end
    end
    local full = byDiv[1]
    if not full or #full.first == 0 then return nil end
    -- smaller sizes only with every texture
    local sizes = { full }
    for _, size in ipairs(index.sizes) do
        if size.div > 1 and #size.first == #full.first then sizes[#sizes + 1] = size end
    end
    table.sort(sizes, function(a, b) return a.div < b.div end)
    index.sizes, index.first, index.last = sizes, full.first, full.last
    return index
end

---Every video block, in order. Data lines start "#v " and hold no line break, so markers only match at line starts.
---Read a chunk at a time; a block whose items give their lengths is jumped through marker to marker (a 1 GB mod
---reads its markers, not its data). A length that doesn't land on a marker: that block is read in chunks
---@param read fun(first: integer, count: integer): string
---@param size integer
---@param chunk integer? bytes read at a time (tests)
---@return AtmoVideoBlock[]
function Format.scanVideos(read, size, chunk)
    chunk = chunk or CHUNK
    local marks = {}
    ---A marker line at `i` of `text`, whose first byte is file position `base`
    local function markOf(text, i, base)
        local line = text:match("^[^\r\n]*", i)
        local brk = text:match("^\r?\n", i + #line)
        return { at = base + i - 1, line = line, after = base + i - 1 + #line + (brk and #brk or 0) }
    end
    ---From a header, marker to marker by the lengths: the items and end line, and where the block ends; nil when a
    ---length is missing or wrong
    local function follow(header)
        local found, pos = {}, header.after
        while pos <= size do
            local m = markOf(read(pos, OVERLAP), 1, pos)
            found[#found + 1] = m
            if m.line:match("^#atmovideo end") then return found, m.after end
            local length = Format.itemLength(m.line)
            if not length then return nil end
            pos = m.after + length
        end
        return nil
    end
    local pos, lineStart = 1, true
    while pos <= size do
        local text = read(pos, chunk + OVERLAP)
        local starts = {}
        if lineStart and text:sub(1, 11) == "#atmovideo " then starts[1] = 1 end
        for _, pattern in ipairs(MARKS) do
            local i = text:find(pattern, 1, true)
            while i and i <= chunk do -- later ones are the next chunk's
                starts[#starts + 1] = i + 1
                i = text:find(pattern, i + 1, true)
            end
        end
        table.sort(starts)
        local jumped = nil
        for _, i in ipairs(starts) do
            local m = markOf(text, i, pos)
            marks[#marks + 1] = m
            if m.line:match("^#atmovideo %d") then
                local items, after = follow(m)
                if items then
                    for _, item in ipairs(items) do marks[#marks + 1] = item end
                    jumped = after
                    break -- the rest of this chunk is the block's
                end
            end
        end
        pos, lineStart = jumped or pos + chunk, jumped ~= nil
    end
    table.sort(marks, function(a, b) return a.at < b.at end)

    local videos, open, items = {}, nil, nil
    for _, m in ipairs(marks) do
        if m.line:match("^#atmovideo %d") then
            open = { from = m.at, header = m.line, name = m.line:match("name=([%w_-]+)") }
            items = {}
            videos[#videos + 1] = open
        elseif open and m.line:match("^#atmovideo end") then
            open.to = m.after - 1
            open.index = indexOf(open, items, m.at)
            open = nil
        elseif open and (Format.textureDiv(m.line) or isAudio(m.line)) then
            items[#items + 1] = m
        end
    end
    return videos
end

---@param text string
---@return AtmoVideoBlock[]
function Format.videoRanges(text)
    return Format.scanVideos(Format.reader(text))
end

---A mod without its video blocks (their lines aren't worth splitting; a cut one goes with all after it)
---@param read fun(first: integer, count: integer): string
---@param size integer
---@param videos AtmoVideoBlock[] Format.scanVideos'
---@return string
function Format.withoutVideos(read, size, videos)
    local parts = {}
    for _, gap in ipairs(Format.videoGaps(size, videos)) do parts[#parts + 1] = read(gap.from, gap.length) end
    return table.concat(parts)
end

---The parts of a file outside its video blocks (a cut block takes all after it)
---@param size integer
---@param videos AtmoVideoBlock[] Format.scanVideos', in order
---@return { from: integer, length: integer }[]
function Format.videoGaps(size, videos)
    local gaps, at = {}, 1
    for _, video in ipairs(videos) do
        if video.from > at then gaps[#gaps + 1] = { from = at, length = video.from - at } end
        at = video.to and video.to + 1 or size + 1
    end
    if at <= size then gaps[#gaps + 1] = { from = at, length = size - at + 1 } end
    return gaps
end

---Takes the video blocks out of a mod's text
---@param raw string
---@return string rest
---@return string[] blocks whole ones
function Format.extractVideos(raw)
    local videos, blocks = Format.videoRanges(raw), {}
    for _, video in ipairs(videos) do
        if video.to then blocks[#blocks + 1] = raw:sub(video.from, video.to) end
    end
    local read, size = Format.reader(raw)
    return Format.withoutVideos(read, size, videos), blocks
end

---An events line's text ("" when blank), nil for any other line. The one test Atmo Play, the builder and MGE use;
---an object has events when the text isn't blank
---@param trimmed string the line without its indent
---@return string?
function Format.eventsText(trimmed)
    if trimmed == Format.EVENTS_LINE then return "" end
    if trimmed:sub(1, #Format.EVENTS_LINE + 1) == Format.EVENTS_LINE .. " " then
        return trimmed:sub(#Format.EVENTS_LINE + 2)
    end
    return nil
end

---Lines Atmo Play writes: header, note, markers and atmo lines (an events line is the mod maker's)
---@param line string
---@return boolean
function Format.isOwnLine(line)
    if line:match("^%s*#atmoplay events") then return false end
    return line:match("^%s*#atmoplay") ~= nil or line:match("^#@") ~= nil
end

---@param params { rule: integer?, radius: number?, dradius: number?, eventrate: integer? } no rule: the atmo is only
---drawn; eventrate: ongoing events step every N frames (1 when missing)
---@return string
function Format.headerLine(params)
    local parts = { "#atmoplay v" .. Format.VERSION }
    -- no rule: drawn only; mode=draw tells released Atmo Play (v1 code reads only that)
    parts[#parts + 1] = params.rule and "rule=" .. params.rule or "mode=draw"
    if params.radius then parts[#parts + 1] = "radius=" .. params.radius end
    if params.dradius then parts[#parts + 1] = "dradius=" .. params.dradius end
    if params.eventrate and params.eventrate ~= 1 then parts[#parts + 1] = "eventrate=" .. params.eventrate end
    return table.concat(parts, " ")
end

---@param header AtmoPlayHeader?
---@return boolean the atmo only drawn, no pools
function Format.isDrawOnly(header)
    return header ~= nil and header.rule == nil
end

---@param line string a block's line, trimmed
---@return "pool"|"dynamic"|"park"|"real"|"log"|nil the marker it is
local function markerOf(line)
    if line == Format.POOL_MARKER then return "pool" end
    if line == Format.DYNAMIC_MARKER then return "dynamic" end
    if line == Format.PARK_MARKER then return "park" end
    if line == Format.REAL_MARKER then return "real" end
    if line == Format.LOG_MARKER then return "log" end
    return nil
end

---A color line as an atmo reads it: a mod's 0-1 colors, clamped as MGE's To Atmo does (an atmo takes values
---over 2 as 0-255)
---@param value string?
---@return string?
local function atmoColor(value)
    if value == nil then return nil end
    local n = {}
    for v in value:gmatch("%S+") do n[#n + 1] = tonumber(v) or 1 end
    for k = 1, 4 do n[k] = math.min(math.max(n[k] or 1, 0), k == 4 and 1 or 2) end
    return string.format("%.6g %.6g %.6g %.6g", n[1], n[2], n[3], n[4])
end

---The atmo entities standing for the mod's objects in the pool: drawn and solid in their place while the objects
---serve the pool (Colliders.build with solid, Drawer.split)
---@param objects { id: integer, props: table<string, string> }[] Format.read's real, or MGE's objects
---@return { name: string, props: table<string, string>, lines: string[], player: boolean }[]
function Format.copyEntities(objects)
    local out = {}
    for _, obj in ipairs(objects) do
        local props = {}
        for key, value in pairs(obj.props) do props[key] = value end
        props.color = atmoColor(props.color)
        local name = Format.COPY_PREFIX .. obj.id
        out[#out + 1] = { name = name, props = props, lines = { "env_obj " .. name }, player = false }
    end
    return out
end

---@param line string
---@return string? an atmo line's text without "#@ ", nil for other lines
local function atmoLineOf(line)
    return line:match("^#@ ?(.*)$")
end

---@param line string
---@return AtmoPlayHeader?
function Format.parseHeader(line)
    local version, rest = line:match("^#atmoplay v(%d+)(.*)$")
    if not version then return nil end
    local header = { version = tonumber(version) }
    for key, value in rest:gmatch("(%w+)=(%S+)") do
        header[key] = tonumber(value) or value
    end
    return header
end

-- v1 collision of a prop: `prop_collide <player> <dynamic> <atmo>`, older prop_real / prop_hits; missing: on
local OLD_COLLISION_KEYS = { prop_collide = true, prop_real = true, prop_hits = true }
local function v1Collide(p)
    local flag = tonumber(p.flag)
    if not (flag and math.floor(flag / 8) % 2 == 0) then return "1 1" end -- statics were all solid
    local player, dynamic, atmo
    if p.prop_collide then
        local n = {}
        for v in p.prop_collide:gmatch("%S+") do n[#n + 1] = tonumber(v) end
        player, dynamic, atmo = n[1] ~= 0, n[2] ~= 0, n[3] ~= 0
    else
        dynamic = not (p.prop_real and p.prop_real:match("^0"))
        player, atmo = dynamic, not (p.prop_hits and p.prop_hits:match("^0"))
    end
    return (player and "1" or "0") .. " " .. ((dynamic or atmo) and "1" or "0")
end

---A v1 playable mod's atmo (released before `collide`) with the `collide` lines that play it the same; other
---atmos as they are
---@param header AtmoPlayHeader?
---@param atmo string[] without ATMO_PREFIX
---@return string[]
function Format.upgradeAtmo(header, atmo)
    if not (header and header.rule ~= nil and (header.version or 1) < 2) then return atmo end
    local out, block = {}, nil
    local function close()
        if not block then return end
        local hasCollide = block.props.collide ~= nil
        for _, line in ipairs(block.lines) do
            local key = line:match("^%s+([%a_]+)")
            if not (key and OLD_COLLISION_KEYS[key] and not hasCollide) then out[#out + 1] = line end
        end
        if not hasCollide then
            out[#out + 1] = (block.indent ~= "" and block.indent or "    ") .. "collide " .. v1Collide(block.props)
        end
        block = nil
    end
    for _, line in ipairs(atmo) do
        local indent, key, value = line:match("^(%s+)([%a_]+)%s*(.-)%s*$")
        if block and indent then
            block.lines[#block.lines + 1] = line
            block.props[key] = value
            if block.indent == "" then block.indent = indent end
        else
            close()
            if line:match("^env_obj%s") then
                block = { lines = { line }, props = {}, indent = "" }
            else
                out[#out + 1] = line
            end
        end
    end
    close()
    return out
end

---Reads a mod's lines: its header, atmo and pool objects
---@param lines string[]
---@return AtmoPlayModFile
function Format.read(lines)
    local result = { header = nil, atmo = {}, pool = {}, dynamic = {}, park = nil, real = {}, own = {}, linked = {} }
    local block = nil -- { id, props, marked = marker kind }
    local function closeBlock()
        if block and not block.marked then
            result.own[#result.own + 1] = { id = block.id, visible = block.props.visible, flag = block.props.flag,
                events = block.events, pos = block.props.pos, sides = block.props.sides }
        elseif block and block.marked then
            local object = { id = block.id, shape = block.props.shape or "box", friction = block.props.friction,
                hardness = block.props.hardness, pos = block.props.pos, sides = block.props.sides,
                mass = block.props.mass, bounce = block.props.bounce, flag = block.props.flag,
                visible = block.props.visible }
            if block.marked == "real" then
                object.props = block.props
                result.real[#result.real + 1] = object
            elseif block.marked == "pool" then
                result.pool[#result.pool + 1] = object
            elseif block.marked == "dynamic" then
                result.dynamic[#result.dynamic + 1] = object
            elseif block.marked == "log" then
                result.log = block.id
            else
                result.park = block.id
            end
        end
        block = nil
    end
    for _, raw in ipairs(lines) do
        local line = raw:gsub("\r$", "")
        if result.header then
            local atmoLine = atmoLineOf(line)
            if atmoLine then result.atmo[#result.atmo + 1] = atmoLine end
        else
            local header = Format.parseHeader(line)
            if header then
                closeBlock()
                result.header = header
            elseif Format.isSectionStart(line) then
                closeBlock()
                local id = line:match("^%s*env_obj%s+(%d+)")
                if id then block = { id = tonumber(id), props = {}, marked = false } end
                local _, a, b = line:match("^%s*env_obj_joint%s+(%d+)%s+(%d+)%s+(%d+)")
                if a then
                    result.linked[tonumber(a)], result.linked[tonumber(b)] = true, true
                end
            elseif block then
                local trimmed = line:match("^%s*(.-)%s*$")
                local marker = markerOf(trimmed)
                local events = Format.eventsText(trimmed)
                if events then
                    block.events = events
                elseif marker then
                    block.marked = marker
                else
                    local key, value = trimmed:match("^([%a_]+)%s+(.-)$")
                    if key then block.props[key] = value end
                end
            end
        end
    end
    closeBlock()
    result.atmo = Format.upgradeAtmo(result.header, result.atmo)
    return result
end

---@class AtmoPlaySplit
---@field lines string[] the mod without Atmo Play's lines and pool blocks (what MGE edits; real objects kept,
---their markers dropped)
---@field header AtmoPlayHeader? nil: not playable
---@field atmo string[] ATMO_PREFIX removed
---@field pool integer[] every pool, dynamic and park block's env_obj id
---@field poolObjects AtmoPlayPoolObject[]? added by MGE's Playable.split
---@field realObjects AtmoPlayRealObject[]? added by MGE's Playable.split

---A mod file's lines in parts: the mod itself and what Atmo Play's format adds
---@param lines string[]
---@return AtmoPlaySplit
function Format.split(lines)
    local result = { lines = {}, header = nil, atmo = {}, pool = {} }
    local i = 1
    while i <= #lines do
        local line = lines[i]:gsub("\r$", "")
        if line:match("^#atmovideo %d") then -- a video block is neither the mod's nor the atmo's (Save copies it)
            repeat i = i + 1 until i > #lines or lines[i]:match("^#atmovideo end")
            i = i + 1
        elseif result.header then
            local atmoLine = atmoLineOf(line)
            if atmoLine then result.atmo[#result.atmo + 1] = atmoLine end
            i = i + 1
        else
            local header = Format.parseHeader(line)
            local id = line:match("^%s*env_obj%s+(%d+)")
            if header then
                result.header = header
                i = i + 1
            elseif id then
                local block, marked = { line }, false
                i = i + 1
                while i <= #lines do
                    local bodyLine = lines[i]:gsub("\r$", "")
                    if Format.isSectionStart(bodyLine) or Format.parseHeader(bodyLine) or bodyLine:match("^#@")
                        or bodyLine:match("^#atmovideo ") then
                        break
                    end
                    local marker = markerOf(bodyLine:match("^%s*(.-)%s*$"))
                    if marker and marker ~= "real" then marked = true end
                    if marker ~= "real" then block[#block + 1] = bodyLine end
                    i = i + 1
                end
                if marked then
                    result.pool[#result.pool + 1] = tonumber(id)
                else
                    for _, blockLine in ipairs(block) do result.lines[#result.lines + 1] = blockLine end
                end
            else
                if not Format.isOwnLine(line) then result.lines[#result.lines + 1] = line end
                i = i + 1
            end
        end
    end
    result.atmo = Format.upgradeAtmo(result.header, result.atmo)
    return result
end

NS.Format = Format
return Format
