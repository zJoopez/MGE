-- Events (docs/atmo-play-plan.md "Plan: events", "Next: When + Do"): the mod's own objects changed when something
-- happens. When: at frames (repeating), a player entering an area (a box given by numbers, like the game's own event
-- scripts' checkpoints: mod objects are solid, nothing gets inside them) or touching an object, an object in an area,
-- points, dismembers, another of the object's events firing. Do: an instant change, or an ongoing action for a time
-- (chase, face, orbit, bob) stepped on frames that are multiples of the mod's rate. Ranges roll each fire. Only
-- setters replays record, set from draw2d between steps (exact, measured every frame too): replays need nothing.
-- Fights only: frame 0 at match_begin, later frames once per new match frame.
--
-- An events line: events split by ";", each `<when> [each] [wait W] <do>`:
--   when: [at] F [every N [xK] [until E]] | enter WHO AREA [J] | touch WHO [#object] | inside #object AREA
--         | points WHO V | dismember WHO V | after K      (WHO: any, p1-p4; #object: an object's id;
--         AREA: box X Y Z SX SY SZ, world, not turned; J: joints inside, default 1; K: the object's K-th event;
--         xK: K fires, x0 no limit; each: every time it turns true, else once; a frame takes no each / wait)
--   do:   pos | move | rot | sides | vel | spin  X Y Z
--         | chase WHO [part] SPEED [for D] | face WHO [part] [SIDE] [tilt] [for D] | orbit CX CY SPEED [for D]
--         | bob DX DY DZ PERIOD [for D] | shoot #object [SIDE] SPEED
--         (WHO: near / any = the nearest, p1-p4; no `for`: to the end; SIDE: x -x y -y z -z, default x; face
--         turns about z, with tilt straight at them (z sides need tilt); shoot: out of the object's side at SPEED,
--         along it as it's turned now)

local NS = ATMOPLAY_LOADING
local Mat3, Colliders = NS.Mat3, NS.Colliders

---@class AtmoPlayEventSpec one event as written: ranges not rolled
---@field index integer its place in the object's line (unreadable parts count)
---@field when string "at"|"enter"|"touch"|"inside"|"points"|"dismember"|"after"
---@field frame number[]? at: the first frame { from, to }
---@field every number[]? at: frames between repeats
---@field times integer? at: fires in all
---@field untilFrame integer? at: no repeat after it
---@field who string? enter / touch / points / dismember: "any" or "p1".."p4"
---@field area integer? touch: the touched object's id, nil: the event's own object
---@field box number[]? enter / inside: the area, x y z and sizes (world, not turned)
---@field joints integer? enter: at least this many joints inside
---@field object integer? inside: the object that goes in
---@field value number? points / dismember: at least
---@field after integer? after: the event that fires this one
---@field each boolean? every time the condition turns true (else once)
---@field wait number[]? frames from the trigger to the change
---@field kind string what it does (Events.KINDS)
---@field values number[][] its numbers as { from, to }
---@field target string? chase / face: "any" (the nearest) or "p1".."p4"
---@field part integer? chase / face: the body part aimed at
---@field side string? face / shoot: the side that faces / shoots ("x", "-x", ... "-z"), nil: x
---@field tilt boolean? face: straight at them, not only about z
---@field source integer? shoot: the object it's shot out of
---@field duration number[]? ongoing: frames it runs, nil: to the end

---@class AtmoPlayEventObject
---@field id integer 1-based, as the file
---@field text string its events line
---@field dynamic boolean
---@field linked boolean joint-linked: velocities only (moving one part fights the joint)
---@field atmo AtmoPlayProp? an atmo prop's events (no id): Shoot only, its bullets are its kind (Dynamics.shoot)
---@field name string? an atmo prop's name
---@field pos number[]? the file's place (repairs, when nothing else is known)
---@field sides number[]? the file's size

---@class AtmoPlayEventEntry one usable event of one object, and its state this fight
---@field object AtmoPlayEventObject
---@field spec AtmoPlayEventSpec
---@field order integer across the set (ties at one frame fire in it)
---@field followers AtmoPlayEventEntry[] the object's events `after` this one
---@field fires integer
---@field first integer? at: this fight's first frame
---@field next integer? at: the next fire's frame
---@field pending integer[] triggered fires' frames
---@field prev boolean the condition at the last check

---@class AtmoPlayEventRun an ongoing action
---@field id integer 0-based
---@field kind string
---@field values number[] rolled
---@field target string?
---@field part integer
---@field dynamic boolean
---@field start integer
---@field stop integer? the frame it ends
---@field last integer the frame it last stepped to
---@field origin number[]? bob: where the swing starts
---@field height number? orbit: its z
---@field frame0 number[][]? face: its axes at the start
---@field side string? face: the side turned toward the target
---@field tilt boolean? face: tilted too

---@class AtmoPlayEvents
---@field objects AtmoPlayEventObject[]
---@field specs AtmoPlayEventEntry[] every usable event
---@field runs AtmoPlayEventRun[] ongoing actions, one an object
---@field started boolean this fight's starting frames rolled
---@field last integer? the frame stepped to
---@field fromFrame integer events before it fire at it (MGE: 1, editing shows frame 0 as the file)
---@field rate integer ongoing actions step on frames that are multiples of it (fewer replay lines)
---@field wasReplay boolean
---@field results table<integer, { pos: number[]?, rot: number[]?, rotTB: table?, sides: number[]? }> by 0-based id
---@field errors string[]

local FRAME_TIME = 0.006 -- seconds a match frame (measured: a velocity moves an object 0.006 x it a frame)
local TOUCH_MARGIN = 0.05 -- a body this close to an object's surface touches it
-- `after` chains can't loop (a cycle has no trigger from outside it): this only keeps a bug from hanging the game
local MAX_FIRES = 100000 -- in one frame
local MIN_SIDE = 0.0001 -- as MGE.MIN_SIDE
local JOINT_COUNT = 20 -- the classic joints, 0-19
local OBJECT_SHAPES = { [0] = "sphere", [1] = "box", [2] = "cylinder" } -- get_obj_shape's
local SIDES = { x = { 1, 1 }, ["-x"] = { 1, -1 }, y = { 2, 1 }, ["-y"] = { 2, -1 }, z = { 3, 1 }, ["-z"] = { 3, -1 } }
local SHOT_GAP = 0.05 -- a shot starts this far off its gun's side
local PARTS = { head = 0, breast = 1, chest = 2, stomach = 3, groin = 4, r_pecs = 5, r_biceps = 6, r_triceps = 7,
    l_pecs = 8, l_biceps = 9, l_triceps = 10, r_hand = 11, l_hand = 12, r_butt = 13, l_butt = 14, r_thigh = 15,
    l_thigh = 16, l_leg = 17, r_leg = 18, r_foot = 19, l_foot = 20 } -- BODYPARTS by lower-case name
local DEFAULT_PART = PARTS.chest
local IDENTITY = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } } -- Atmo Play's Mat3 has none (MGE's has)

---@class AtmoPlayEventsModule
local Events = {
    -- what each Do changes, which says who takes it: places (not joint-linked), velocities (dynamics), chase
    -- (dynamics by velocity, statics by place). Mod objects: Format.EVENTS_LINE; atmo objects (later): `events`
    KINDS = {
        pos = "place", move = "place", rot = "place", sides = "place", vel = "velocity", spin = "velocity",
        chase = "chase", face = "place", orbit = "place", bob = "place", shoot = "shot",
    },
    ONGOING = { chase = 1, face = 0, orbit = 3, bob = 4 }, -- the ongoing ones and how many numbers they take
    TRIGGERS = { "at", "enter", "touch", "inside", "points", "dismember", "after" },
    PARTS = PARTS,
    FRAME_TIME = FRAME_TIME,
    random = math.random, -- tests swap it
}

local seeded = false

---"a" or "a~b" -> { a, b }
---@return number[]?
local function range(word)
    local a, b = tostring(word or ""):match("^(%-?[%d%.]+)~(%-?[%d%.]+)$")
    if a then
        a, b = tonumber(a), tonumber(b)
        if not (a and b) then return nil end
        if a > b then a, b = b, a end
        return { a, b }
    end
    local n = tonumber(word)
    return n and { n, n } or nil
end

---@param r number[]
---@return number[]
local function whole(r) return { math.floor(r[1] + 0.5), math.floor(r[2] + 0.5) } end

---@return string? "any" or "p1".."p4"
local function who(word)
    if word == "any" or word == "near" then return "any" end
    if word and word:match("^p[1-4]$") then return word end
    return nil
end

---"#12" -> 12
---@return integer?
local function objectId(word)
    return word and tonumber(word:match("^#(%d+)$")) or nil
end

---"box X Y Z SX SY SZ" from words[i]: the six numbers (sizes as positive) and the index after them
---@param words string[]
---@param i integer
---@return number[]?, integer
local function box(words, i)
    if words[i] ~= "box" then return nil, i end
    local b = {}
    for k = 1, 6 do
        b[k] = tonumber(words[i + k])
        if not b[k] then return nil, i end
    end
    for k = 4, 6 do b[k] = math.abs(b[k]) end
    return b, i + 7
end

---One event's words as a spec, or what's wrong
---@param words string[]
---@return AtmoPlayEventSpec?, string?
local function parseWords(words)
    local spec = { values = {} } ---@type AtmoPlayEventSpec
    local i = words[1] == "at" and 2 or 1
    local w = words[i]
    local first = range(w)
    if first then
        if first[1] < 0 then return nil, "frame?" end
        spec.when, spec.frame, i = "at", whole(first), i + 1
        if words[i] == "every" then
            local gap = range(words[i + 1])
            if not gap or gap[1] < 1 then return nil, "every?" end
            spec.every, i = whole(gap), i + 2
            local times = words[i] and words[i]:match("^x(%d+)$")
            if times then -- x0: no limit, as MGE shows it
                spec.times, i = tonumber(times) >= 1 and tonumber(times) or nil, i + 1
            end
            if words[i] == "until" then
                local last = tonumber(words[i + 1])
                if not last then return nil, "until?" end
                spec.untilFrame, i = math.floor(last + 0.5), i + 2
            end
        end
    elseif w == "enter" or w == "touch" or w == "points" or w == "dismember" then
        spec.when, spec.who, i = w, who(words[i + 1]), i + 2
        if not spec.who then return nil, "who?" end
        if w == "points" or w == "dismember" then
            spec.value = tonumber(words[i])
            if not spec.value then return nil, "how many?" end
            i = i + 1
        elseif w == "touch" then
            local area = objectId(words[i])
            if area then spec.area, i = area, i + 1 end
        else
            spec.box, i = box(words, i)
            if not spec.box then return nil, "area?" end
            local n = tonumber(words[i])
            if n then spec.joints, i = math.max(1, math.floor(n)), i + 1 end
        end
    elseif w == "inside" then
        spec.when, spec.object, i = w, objectId(words[i + 1]), i + 2
        if not spec.object then return nil, "which object?" end
        spec.box, i = box(words, i)
        if not spec.box then return nil, "area?" end
    elseif w == "after" then
        local n = tonumber(words[i + 1])
        if not n or n < 1 then return nil, "after which?" end
        spec.when, spec.after, i = w, math.floor(n), i + 2
    else
        return nil, "when?"
    end
    while true do
        if words[i] == "each" then
            spec.each, i = true, i + 1
        elseif words[i] == "wait" then
            local r = range(words[i + 1])
            if not r or r[1] < 0 then return nil, "wait?" end
            spec.wait, i = whole(r), i + 2
        else
            break
        end
    end
    if spec.when == "at" and (spec.each or spec.wait) then return nil, "wait?" end -- a frame has neither
    local kind = words[i]
    if not (kind and Events.KINDS[kind]) then return nil, "kind?" end
    spec.kind, i = kind, i + 1
    if kind == "chase" or kind == "face" then
        spec.target = who(words[i])
        if not spec.target then return nil, "who?" end
        i = i + 1
        local part = words[i] and PARTS[words[i]:lower()]
        if part then spec.part, i = part, i + 1 end
        if kind == "face" then
            if SIDES[words[i]] then spec.side, i = words[i], i + 1 end
            if words[i] == "tilt" then spec.tilt, i = true, i + 1 end
            if spec.side and SIDES[spec.side][1] == 3 and not spec.tilt then return nil, "side?" end -- up: tilt only
        end
    elseif kind == "shoot" then
        spec.source = objectId(words[i])
        if not spec.source then return nil, "from?" end
        i = i + 1
        if SIDES[words[i]] then spec.side, i = words[i], i + 1 end
    end
    for k = 1, Events.ONGOING[kind] or (kind == "shoot" and 1) or 3 do
        spec.values[k] = range(words[i])
        if not spec.values[k] then return nil, "numbers?" end
        i = i + 1
    end
    if Events.ONGOING[kind] and words[i] == "for" then
        local r = range(words[i + 1])
        if not r or r[1] < 1 then return nil, "for?" end
        spec.duration, i = whole(r), i + 2
    end
    if words[i] then return nil, "extra words?" end
    if kind == "bob" and spec.values[4][1] < 1 then return nil, "period?" end
    return spec
end

---Parses an events line ("120 move 0 0 5; enter p1 box 1 0 0.5 2 2 1 each chase near head 4 for 200")
---@param text string?
---@return AtmoPlayEventSpec[] specs
---@return string[] errors one per part that can't be read
function Events.parse(text)
    local specs, errors, index = {}, {}, 0
    for part in (tostring(text or "") .. ";"):gmatch("([^;]*);") do
        local words = {}
        for w in part:gmatch("%S+") do words[#words + 1] = w end
        if words[1] then
            index = index + 1
            local spec, problem = parseWords(words)
            if spec then
                spec.index = index
                specs[#specs + 1] = spec
            else
                errors[#errors + 1] = tostring(problem) .. " " .. part
            end
        end
    end
    return specs, errors
end

---Whether an object takes a kind: velocities need a dynamic object; a joint-linked one takes only those
---@param object AtmoPlayEventObject
---@param kind string
---@return boolean
function Events.allowed(object, kind)
    local group = Events.KINDS[kind]
    if group == "velocity" then return object.dynamic end
    if group == "shot" then return object.dynamic and not object.linked end -- placed, then a speed
    if group == "chase" then return object.dynamic or not object.linked end
    return not object.linked
end

---A read mod's objects with events (Format.read's own): dynamic by the live flag (the file's when unreadable)
---@param file AtmoPlayModFile
---@return AtmoPlayEventObject[]
---@param text string?
---@return number[]? "x y z" as numbers
local function triple(text)
    local x, y, z = tostring(text or ""):match("^%s*(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if not (x and y and z) then return nil end
    return { x, y, z }
end

function Events.objects(file)
    local out = {}
    for _, o in ipairs(file.own or {}) do
        if o.events and o.events:match("%S") then
            local ok, flag = pcall(get_obj_flag, o.id - 1)
            if not (ok and tonumber(flag)) then flag = o.flag or 0 end -- no flag line: 0, dynamic
            out[#out + 1] = { id = o.id, text = o.events, dynamic = NS.Colliders.isDynamicFlag(flag),
                linked = file.linked and file.linked[o.id] or false, pos = triple(o.pos), sides = triple(o.sides) }
        end
    end
    return out
end

---The props with an events line, as event objects
---@param props AtmoPlayProp[]
---@return AtmoPlayEventObject[]
function Events.atmoObjects(props)
    local out = {}
    for _, prop in ipairs(props or {}) do
        if prop.events and prop.events:match("%S") then
            out[#out + 1] = { atmo = prop, name = prop.name, text = prop.events, dynamic = true, linked = false }
        end
    end
    return out
end

---@param objects AtmoPlayEventObject[] objects with an events line
---@param options { fromFrame: integer?, rate: integer? }?
---@return AtmoPlayEvents? nil when no object has a usable event
function Events.new(objects, options)
    options = options or {}
    local set = { objects = objects, specs = {}, runs = {}, started = false, last = nil, wasReplay = true,
        results = {}, errors = {}, fromFrame = options.fromFrame or 0,
        rate = math.max(1, math.floor(tonumber(options.rate) or 1)) }
    for _, object in ipairs(objects or {}) do
        local specs, errors = Events.parse(object.text)
        local label = object.atmo and "atmo " .. tostring(object.name) or "object " .. tostring(object.id)
        for _, e in ipairs(errors) do set.errors[#set.errors + 1] = label .. ": " .. e end
        local byIndex, mine = {}, {}
        for _, spec in ipairs(specs) do
            local why = nil
            if object.atmo and spec.kind ~= "shoot" then
                why = spec.kind .. ": atmo props shoot only (for now)"
            elseif object.atmo and spec.when == "touch" and not spec.area then
                why = "touch: which object? (a prop has no id)"
            elseif not Events.allowed(object, spec.kind) then
                why = spec.kind .. " not for this object"
            end
            if not why then
                local entry = { object = object, spec = spec, order = #set.specs + 1, followers = {}, fires = 0,
                    pending = {}, prev = false }
                set.specs[#set.specs + 1] = entry
                byIndex[spec.index], mine[#mine + 1] = entry, entry
            else
                set.errors[#set.errors + 1] = label .. ": " .. why
            end
        end
        for _, entry in ipairs(mine) do
            local leader = entry.spec.after and byIndex[entry.spec.after]
            if leader then table.insert(leader.followers, entry) end
        end
    end
    if not set.specs[1] then return nil end
    return set
end

---@param r number[]
---@return number
local function roll(r)
    if r[1] == r[2] then return r[1] end
    return r[1] + (r[2] - r[1]) * Events.random()
end

---@param r number[]
---@return integer
local function rollWhole(r)
    return math.floor(roll(r) + 0.5)
end

---------------------------------------------------------------------------------------------------- the world

---@param ws table get_world_state()
---@return integer[] the 0-based players `who` names that are in the fight
local function players(which, ws)
    local count = ws.num_players or 2
    if which == "any" then
        local all = {}
        for p = 0, count - 1 do all[#all + 1] = p end
        return all
    end
    local p = tonumber(tostring(which):match("^p(%d)$"))
    if p and p - 1 < count then return { p - 1 } end
    return {}
end

---get_obj_rot's matrix (a list of 12 or a MatrixTB) as axes (columns: the object's axes in the world)
---@param id integer 0-based
---@return number[][]
local function frameOf(id)
    local r = get_obj_rot(id)
    if type(r) ~= "table" then return IDENTITY end
    if r.r0 == nil then
        r = { r0 = r[1], r1 = r[2], r2 = r[3], r4 = r[5], r5 = r[6], r6 = r[7], r8 = r[9], r9 = r[10], r10 = r[11] }
    end
    return Mat3.fromTB(r)
end

---An object as a shape test takes it (Colliders.distance), from the world now
---@param id integer 0-based
---@return AtmoPlayCollider?
local function areaOf(id)
    local x, y, z = get_obj_pos(id)
    if not x then return nil end
    local ok, shape = pcall(get_obj_shape, id)
    local sx, sy, sz = get_obj_sides(id)
    return { shape = OBJECT_SHAPES[ok and shape or 1] or "box", pos = { x, y, z },
        sides = { math.abs(sx or 0), math.abs(sy or 0), math.abs(sz or 0) }, frame = frameOf(id) }
end

local point = { 0, 0, 0 } -- reused by the shape tests

---@param b number[] x y z and sizes
---@return boolean
local function inBox(b, x, y, z)
    return math.abs(x - b[1]) <= b[4] / 2 and math.abs(y - b[2]) <= b[5] / 2 and math.abs(z - b[3]) <= b[6] / 2
end

---A player's points: what the others lost (the game's score)
local function pointsOf(p, ws)
    local total = 0
    for q = 0, (ws.num_players or 2) - 1 do
        if q ~= p then
            local ok, info = pcall(get_player_info, q)
            if ok and info then total = total + (tonumber(info.injury) or 0) end
        end
    end
    return total
end

---Whether an event's condition holds now
---@param entry AtmoPlayEventEntry
---@param ws table
---@return boolean
local function condition(entry, ws)
    local s = entry.spec
    local when = s.when
    if when == "inside" then
        local x, y, z = get_obj_pos(s.object - 1)
        return x ~= nil and inBox(s.box, x, y, z)
    end
    local area = nil
    if when == "touch" then
        area = areaOf((s.area or entry.object.id) - 1)
        if not area then return false end
    end
    for _, p in ipairs(players(s.who, ws)) do
        if when == "enter" then
            local n = 0
            for j = 0, JOINT_COUNT - 1 do
                local x, y, z = get_joint_pos(p, j)
                if x and inBox(s.box, x, y, z) then n = n + 1 end
            end
            if n >= (s.joints or 1) then return true end
        elseif when == "touch" then
            for b = 0, 20 do
                local ok, info = pcall(get_body_info, p, b)
                if ok and info and info.pos then
                    local d = info.sides
                    local r = d and (math.abs(d.x) + math.abs(d.y) + math.abs(d.z)) / 6 or 0
                    point[1], point[2], point[3] = info.pos.x, info.pos.y, info.pos.z
                    if Colliders.distance(area, point) <= r + TOUCH_MARGIN then return true end
                end
            end
        elseif when == "points" then
            if pointsOf(p, ws) >= s.value then return true end
        elseif when == "dismember" then
            local n = 0
            for j = 0, JOINT_COUNT - 1 do
                if get_joint_dismember(p, j) then n = n + 1 end
            end
            if n >= s.value then return true end
        end
    end
    return false
end

---The nearest of the run's players' aimed-at body part
---@param run AtmoPlayEventRun
---@return number[]?
local function targetOf(run, ws, x, y, z)
    local best, bestD = nil, nil
    for _, p in ipairs(players(run.target, ws)) do
        local ok, info = pcall(get_body_info, p, run.part)
        if ok and info and info.pos then
            local t = { info.pos.x, info.pos.y, info.pos.z }
            local d = (t[1] - x) ^ 2 + (t[2] - y) ^ 2 + (t[3] - z) ^ 2
            if not bestD or d < bestD then best, bestD = t, d end
        end
    end
    return best
end

---------------------------------------------------------------------------------------------------- changes

---@return table the object's latest results (repairs set them again), and `start`: where it was before the
---events' first change (repairs put back what they didn't set)
local function resultOf(set, id)
    local result = set.results[id]
    if not result then
        local x, y, z = get_obj_pos(id)
        local ok, sx, sy, sz = pcall(get_obj_sides, id)
        result = { start = { pos = x and { x, y, z } or nil, sides = ok and sx and { sx, sy, sz } or nil,
            rotTB = Mat3.toTB(frameOf(id)) } }
        set.results[id] = result
    end
    return result
end

---An instant change; keeps the object's latest place / turn / size for repairs
local function apply(set, id, kind, x, y, z)
    local result = resultOf(set, id)
    if kind == "pos" or kind == "move" then
        if kind == "move" then
            local px, py, pz = get_obj_pos(id)
            if not px then return end
            x, y, z = px + x, py + y, pz + z
        end
        set_obj_pos(id, x, y, z)
        result.pos = { x, y, z }
    elseif kind == "rot" then
        set_obj_rot(id, math.rad(x), math.rad(y), math.rad(z))
        result.rot, result.rotTB = { x, y, z }, nil
    elseif kind == "sides" then
        -- a range through 0 can roll it: zero sides crash physics
        x, y, z = math.max(math.abs(x), MIN_SIDE), math.max(math.abs(y), MIN_SIDE), math.max(math.abs(z), MIN_SIDE)
        set_obj_sides(id, x, y, z)
        result.sides = { x, y, z }
    elseif kind == "vel" then
        set_obj_linear_vel(id, x, y, z)
    elseif kind == "spin" then
        set_obj_angular_vel(id, x, y, z)
    end
end

---@param set AtmoPlayEvents
---@param run AtmoPlayEventRun
local function placeRun(set, run, x, y, z, vx, vy, vz)
    local result = resultOf(set, run.id) -- first: its start is read before the change
    set_obj_pos(run.id, x, y, z)
    result.pos = { x, y, z }
    if run.dynamic then set_obj_linear_vel(run.id, vx or 0, vy or 0, vz or 0) end
end

---The smallest turn taking unit vector a onto unit vector b (Rodrigues)
---@return number[][]
local function turnOnto(a, b)
    local kx, ky, kz = a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1]
    local s = math.sqrt(kx * kx + ky * ky + kz * kz)
    local c = a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    if s < 1e-9 then
        if c > 0 then return IDENTITY end
        -- opposite: half a turn about an axis square to a
        local px, py = math.abs(a[1]) < 0.9 and 1 or 0, math.abs(a[1]) < 0.9 and 0 or 1
        kx, ky, kz = a[2] * 0 - a[3] * py, a[3] * px - a[1] * 0, a[1] * py - a[2] * px
        local n = math.sqrt(kx * kx + ky * ky + kz * kz)
        kx, ky, kz = kx / n, ky / n, kz / n
        return { { 2 * kx * kx - 1, 2 * kx * ky, 2 * kx * kz }, { 2 * ky * kx, 2 * ky * ky - 1, 2 * ky * kz },
            { 2 * kz * kx, 2 * kz * ky, 2 * kz * kz - 1 } }
    end
    kx, ky, kz = kx / s, ky / s, kz / s
    local t = 1 - c
    return {
        { c + kx * kx * t, kx * ky * t - kz * s, kx * kz * t + ky * s },
        { ky * kx * t + kz * s, c + ky * ky * t, ky * kz * t - kx * s },
        { kz * kx * t - ky * s, kz * ky * t + kx * s, c + kz * kz * t },
    }
end

---Bob's offset share at a frame: 0 at its start, 1 half a period later, smooth both ways
local function bobShare(run, frame)
    return (1 - math.cos(2 * math.pi * (frame - run.start) / run.values[4])) / 2
end

---One step of an ongoing action to `frame`, `frames` after its last
---@param set AtmoPlayEvents
---@param run AtmoPlayEventRun
local function stepRun(set, run, frame, frames, ws)
    local id, v = run.id, run.values
    local x, y, z = get_obj_pos(id)
    if not x then return end
    if run.kind == "chase" then
        local t = targetOf(run, ws, x, y, z)
        if not t then return end
        local dx, dy, dz = t[1] - x, t[2] - y, t[3] - z
        local d = math.sqrt(dx * dx + dy * dy + dz * dz)
        if d < 1e-6 then return end
        if run.dynamic then
            set_obj_linear_vel(id, dx / d * v[1], dy / d * v[1], dz / d * v[1])
        else
            local step = v[1] * FRAME_TIME * frames
            if step >= d then
                placeRun(set, run, t[1], t[2], t[3])
            else
                placeRun(set, run, x + dx / d * step, y + dy / d * step, z + dz / d * step)
            end
        end
    elseif run.kind == "face" then
        local t = targetOf(run, ws, x, y, z)
        if not t then return end
        -- turned around the world's z so its x axis heads at the target
        local f0 = run.frame0
        local side = SIDES[run.side or "x"]
        local c, sign = side[1], side[2]
        local tb
        if run.tilt then -- the smallest turn from its start taking the side straight at them
            local dx, dy, dz = t[1] - x, t[2] - y, t[3] - z
            local d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d < 1e-6 then return end
            local v = { sign * f0[1][c], sign * f0[2][c], sign * f0[3][c] }
            tb = Mat3.toTB(Mat3.mul(turnOnto(v, { dx / d, dy / d, dz / d }), f0))
        else
            local heading = math.atan2(sign * f0[2][c], sign * f0[1][c])
            tb = Mat3.toTB(Mat3.mul(Mat3.rotZ(math.atan2(t[2] - y, t[1] - x) - heading), f0))
        end
        local result = resultOf(set, id)
        set_obj_rot_m(id, tb)
        result.rotTB, result.rot = tb, nil
        if run.dynamic then set_obj_angular_vel(id, 0, 0, 0) end
    elseif run.kind == "orbit" then
        local rx, ry = x - v[1], y - v[2]
        local r = math.sqrt(rx * rx + ry * ry)
        if r < 1e-6 then return end
        local a = math.atan2(ry, rx) + v[3] * FRAME_TIME * frames / r
        local c, s = math.cos(a), math.sin(a)
        placeRun(set, run, v[1] + r * c, v[2] + r * s, run.height, -s * v[3], c * v[3], 0)
    elseif run.kind == "bob" then
        local k, o = bobShare(run, frame), run.origin
        local speed = math.pi / v[4] * math.sin(2 * math.pi * (frame - run.start) / v[4]) / FRAME_TIME
        placeRun(set, run, o[1] + v[1] * k, o[2] + v[2] * k, o[3] + v[3] * k, v[1] * speed, v[2] * speed, v[3] * speed)
    end
end

---Starts an ongoing action; it replaces the object's running one
---@param set AtmoPlayEvents
---@param entry AtmoPlayEventEntry
---@param values number[] rolled
---@param frame integer its start
---@return AtmoPlayEventRun
local function startRun(set, entry, values, frame)
    local s, id = entry.spec, entry.object.id - 1
    local x, y, z = get_obj_pos(id)
    local run = { id = id, kind = s.kind, values = values, target = s.target, part = s.part or DEFAULT_PART,
        dynamic = entry.object.dynamic, start = frame, last = frame,
        stop = s.duration and frame + rollWhole(s.duration) or nil }
    if s.kind == "bob" then run.origin = { x or 0, y or 0, z or 0 } end
    if s.kind == "orbit" then run.height = z or 0 end
    if s.kind == "face" then run.frame0, run.side, run.tilt = frameOf(id), s.side, s.tilt end
    for i, other in ipairs(set.runs) do
        if other.id == id then
            set.runs[i] = run
            return run
        end
    end
    set.runs[#set.runs + 1] = run
    return run
end

---@param entry AtmoPlayEventEntry
---@param frame integer the trigger's
local function trigger(entry, frame)
    if not entry.spec.each and (entry.fires > 0 or entry.pending[1]) then return end -- once
    entry.pending[#entry.pending + 1] = frame + (entry.spec.wait and rollWhole(entry.spec.wait) or 0)
end

---An `at` event's next fire after one at `at` (fires: before this one), nil when done
---@param entry AtmoPlayEventEntry
---@return integer?
local function nextRepeat(entry, at)
    local s = entry.spec
    if not s.every or (s.times and entry.fires + 1 >= s.times) then return nil end
    local n = at + math.max(1, rollWhole(s.every))
    if s.untilFrame and n > s.untilFrame then return nil end
    return n
end

---@param id integer 0-based
---@return string shape, number[] sides
local function shapeOf(id)
    local ok, shape = pcall(get_obj_shape, id)
    local sx, sy, sz = get_obj_sides(id)
    return OBJECT_SHAPES[ok and shape or 1] or "box", { math.abs(sx or 0), math.abs(sy or 0), math.abs(sz or 0) }
end

---Half its size along its own axis c
local function extent(shape, sides, c)
    if shape == "sphere" then return sides[1] end
    if shape == "cylinder" then return c == 3 and sides[2] / 2 or sides[1] end
    return sides[c] / 2
end

---Shoot: the object put just off its gun's side, then sent along it
---@param set AtmoPlayEvents
---@param entry AtmoPlayEventEntry
---@param speed number
---Where a shot comes out of its gun: own = the shot's reach from its center
---@return number[]? pos, number[] direction, number[][] the gun's axes
local function muzzle(spec, own)
    local gun = spec.source - 1
    local x, y, z = get_obj_pos(gun)
    if not x then return nil, {}, {} end
    local side = SIDES[spec.side or "x"]
    local f = frameOf(gun)
    local d = { side[2] * f[1][side[1]], side[2] * f[2][side[1]], side[2] * f[3][side[1]] }
    local gunShape, gunSides = shapeOf(gun)
    local gap = extent(gunShape, gunSides, side[1]) + own + SHOT_GAP
    return { x + d[1] * gap, y + d[2] * gap, z + d[3] * gap }, d, f
end

local function shoot(set, entry, speed)
    local s, id = entry.spec, entry.object.id - 1
    if s.source - 1 == id then return end
    local shape, sides = shapeOf(id)
    local own = shape == "sphere" and sides[1] or shape == "cylinder" and math.max(sides[1], sides[2] / 2)
        or math.max(sides[1], sides[2], sides[3]) / 2
    local p, d = muzzle(s, own)
    if not p then return end
    local result = resultOf(set, id)
    set_obj_pos(id, p[1], p[2], p[3])
    result.pos = p
    set_obj_linear_vel(id, d[1] * speed, d[2] * speed, d[3] * speed)
    set_obj_angular_vel(id, 0, 0, 0)
end

---An atmo prop's Shoot: a prop of its kind out of the gun (Dynamics.shoot, through set.shootProp). Fired while the
---props start their match (frame 0), it waits for them (Events.afterProps)
local function shootProp(set, entry, speed, frame)
    if not set.shootProp then return end
    if set.holdShots then
        set.heldShots[#set.heldShots + 1] = { entry = entry, speed = speed, frame = frame }
        return
    end
    local prop = entry.object.atmo
    local p, d, f = muzzle(entry.spec, prop.radius)
    if not p then return end
    local ok, why = set.shootProp(prop, p, Mat3.toTB(f), { d[1] * speed, d[2] * speed, d[3] * speed }, frame)
    if not ok then set.shotMisses = (set.shotMisses or 0) + 1 end
    set.lastShotMiss = not ok and why or nil
end

---@param set AtmoPlayEvents
---@param entry AtmoPlayEventEntry
local function fire(set, entry, frame)
    entry.fires = entry.fires + 1
    local s = entry.spec
    local values = {}
    for k, r in ipairs(s.values) do values[k] = roll(r) end
    if Events.ONGOING[s.kind] then
        startRun(set, entry, values, frame)
    elseif s.kind == "shoot" then
        if entry.object.atmo then shootProp(set, entry, values[1], frame) else shoot(set, entry, values[1]) end
    else
        apply(set, entry.object.id - 1, s.kind, values[1], values[2], values[3])
    end
    for _, follower in ipairs(entry.followers) do trigger(follower, frame) end
end

---Fires everything due by `frame`, earliest first (ties: the set's order); chained ones due too fire now
local function fireDue(set, frame)
    for _ = 1, MAX_FIRES do
        local best, bestAt, bestK = nil, nil, nil
        for _, entry in ipairs(set.specs) do
            local at = entry.next
            if at and at <= frame and (not bestAt or at < bestAt or at == bestAt and entry.order < best.order) then
                best, bestAt, bestK = entry, at, nil
            end
            for k, p in ipairs(entry.pending) do
                if p <= frame and (not bestAt or p < bestAt or p == bestAt and entry.order < best.order) then
                    best, bestAt, bestK = entry, p, k
                end
            end
        end
        if not best then return end
        if bestK then
            table.remove(best.pending, bestK)
        else
            best.next = nextRepeat(best, bestAt)
        end
        fire(set, best, frame)
    end
end

---Steps the ongoing actions that reach a multiple of the rate (all on the same frames: a frame's replay lines
---cover them together); ended ones step to their end and stop
local function stepRuns(set, frame, ws)
    local rate, kept = set.rate, {}
    for _, run in ipairs(set.runs) do
        local ending = run.stop ~= nil and frame >= run.stop
        local upto = ending and run.stop or frame
        if upto > run.last and (ending or math.floor(frame / rate) > math.floor(run.last / rate)) then
            stepRun(set, run, upto, upto - run.last, ws)
            run.last = upto
        end
        if not ending then kept[#kept + 1] = run end
    end
    set.runs = kept
end

---One new frame: conditions checked, due events fired, ongoing actions stepped
local function step(set, frame, ws)
    for _, entry in ipairs(set.specs) do
        local when = entry.spec.when
        if when ~= "at" and when ~= "after" then
            local now = condition(entry, ws)
            if now and not entry.prev then trigger(entry, frame) end
            entry.prev = now
        end
    end
    fireDue(set, frame)
    stepRuns(set, frame, ws)
    set.last = frame
end

---This fight's starting state: `at` events' first frames rolled
local function start(set)
    if not seeded and Events.random == math.random then
        seeded = true
        math.randomseed(os.time())
    end
    set.started, set.runs = true, {}
    for _, entry in ipairs(set.specs) do
        entry.fires, entry.pending, entry.prev = 0, {}, false
        entry.first = entry.spec.when == "at" and math.max(rollWhole(entry.spec.frame), set.fromFrame) or nil
        entry.next = entry.first
    end
end

---@param v number[]?
---@param eps number
---@return number[]? v unless it's all zeros
local function nonZero(v, eps)
    if not v or math.abs(v[1]) + math.abs(v[2]) + math.abs(v[3]) < eps then return nil end
    return v
end

---@param object AtmoPlayEventObject
local function repairObject(set, object)
    local id = object.id - 1
    local x, y, z = get_obj_pos(id)
    local ok, sx, sy, sz = pcall(get_obj_sides, id)
    if (x and not nonZero({ x, y, z }, 1e-6)) or (ok and sx and not nonZero({ sx, sy, sz }, 1e-9)) then
        local result = set.results[id] or {}
        local start = result.start or {}
        local pos = result.pos or nonZero(start.pos, 1e-6) or object.pos
        local sides = result.sides or nonZero(start.sides, 1e-9) or object.sides
        if pos then set_obj_pos(id, pos[1], pos[2], pos[3]) end
        if result.rot and not result.rotTB then
            set_obj_rot(id, math.rad(result.rot[1]), math.rad(result.rot[2]), math.rad(result.rot[3]))
        elseif result.rotTB or start.rotTB then
            set_obj_rot_m(id, result.rotTB or start.rotTB)
        end
        if sides then set_obj_sides(id, sides[1], sides[2], sides[3]) end
    end
end

---Back in a fight from a replay: past the recorded frames the game puts script-changed objects at 0,0,0 with
---sides 0 (measured). Those get their latest results set again, else where they were before the events' first
---change, else the file's place and size (a saved replay's fight: nothing changed yet). Dynamics: place only,
---their speed is lost
function Events.repair(set)
    for _, object in ipairs(set.objects or {}) do
        if object.id then -- atmo props have none: their pool objects are Dynamics'
            repairObject(set, object)
        end
    end
end



---Back in the fight at `frame` (from a replay, or rewound): what's in the world counts as done. `at` events' fires
---up to it are skipped, replanned from their first frame (repeat gaps roll again); an ongoing one still in its time
---goes on. Conditions need to turn true again; triggered fires and ongoing actions from conditions are lost
local function resume(set, frame, ws)
    if not set.started then start(set) end -- a saved replay's fight: its values are unknown, later ones new
    Events.repair(set)
    set.runs = {}
    local going = {} -- the latest ongoing `at` action by object, if still in its time
    for _, entry in ipairs(set.specs) do
        entry.pending, entry.fires, entry.next = {}, 0, entry.first
        while entry.next and entry.next <= frame do
            local at = entry.next
            entry.next = nextRepeat(entry, at)
            entry.fires = entry.fires + 1
            local g = going[entry.object.id]
            if Events.ONGOING[entry.spec.kind] and not (g and g.at > at) then
                going[entry.object.id] = { entry = entry, at = at }
            end
        end
        local when = entry.spec.when
        if when ~= "at" and when ~= "after" then entry.prev = condition(entry, ws) end
    end
    for _, entry in ipairs(set.specs) do
        local g = going[entry.object.id]
        if g and g.entry == entry then
            local values = {}
            for k, r in ipairs(entry.spec.values) do values[k] = roll(r) end
            local run = startRun(set, entry, values, g.at)
            run.last = frame
            if run.stop and run.stop <= frame then
                table.remove(set.runs)
            elseif run.kind == "bob" then -- the swing's start from where it is now
                local k, o = bobShare(run, frame), run.origin
                run.origin = { o[1] - values[1] * k, o[2] - values[2] * k, o[3] - values[3] * k }
            end
        end
    end
    set.last = frame
end

---match_begin (inside /lm and open_replay): a fight rolls and runs frame 0; a replay sets nothing
---@param ws table get_world_state()
function Events.matchBegin(set, ws)
    set.results, set.runs, set.last, set.started = {}, {}, nil, false
    set.wasReplay = ws.replay_mode > 0
    if set.wasReplay then return end
    start(set)
    set.holdShots, set.heldShots = true, {} -- the props start after: atmo shots wait (Events.afterProps)
    if set.fromFrame <= 0 then step(set, 0, ws) else set.last = 0 end
end

---match_begin, after the props started: frame 0's atmo shots
function Events.afterProps(set)
    set.holdShots = false
    local held = set.heldShots or {}
    set.heldShots = {}
    for _, h in ipairs(held) do shootProp(set, h.entry, h.speed, h.frame) end
end

---draw2d: once per new match frame in fights; back from a replay or rewound, see resume
---@param ws table get_world_state()
function Events.draw(set, ws)
    if ws.replay_mode > 0 then
        set.wasReplay = true
        return
    end
    local frame = ws.match_frame
    if set.wasReplay or (set.last ~= nil and frame < set.last) then
        set.wasReplay = false
        resume(set, frame, ws)
        return
    end
    if frame ~= set.last and frame >= set.fromFrame then step(set, frame, ws) end
end

NS.Events = Events
