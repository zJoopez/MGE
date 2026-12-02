local NS = ATMOPLAY_LOADING

local Mat3 = NS.Mat3

local Colliders = {
    MIN_SIDE = 0.01,
    STATIC_FLAG = 8,
}

function Colliders.isDynamicFlag(flag)
    local n = tonumber(flag)
    if not n then return false end
    return math.floor(n / Colliders.STATIC_FLAG) % 2 == 0
end

local SKIP_KEYS = {
    count = "random", rpos = "random", randompos = "random", rsize = "random", randomsize = "random",
    move = "animated", rotate = "animated", drawfunc = "animated", framefunc = "animated",
    parent = "parented",
}

function Colliders.motion(p)
    local first = tonumber(tostring(p.prop_motion or ""):match("%S+") or "")
    if first == nil then return nil end
    return first ~= 0
end

function Colliders.startsActive(p, hasThrust)
    local start = Colliders.motion(p)
    if start == nil then return hasThrust and true or false end
    return start
end

function Colliders.collision(p)
    local function on(n) return n == nil or n ~= 0 end
    if p.prop_collide then
        local n = {}
        for v in tostring(p.prop_collide):gmatch("%S+") do n[#n + 1] = tonumber(v) end
        return on(n[1]), on(n[2]), on(n[3])
    end
    local real = not (p.prop_real ~= nil and p.prop_real:match("^%s*0") ~= nil)
    local hits = not (p.prop_hits ~= nil and p.prop_hits:match("^%s*0") ~= nil)
    return real, real, hits
end

local function numbers(text)
    local out = {}
    for n in tostring(text or ""):gmatch("%S+") do out[#out + 1] = tonumber(n) or 0 end
    return out
end
Colliders.numbers = numbers

function Colliders.shapeOf(value)
    local word = tostring(value or "box"):match("^%s*(%a+)") or "box"
    if word == "custom" then return nil end
    if word == "sphere" then return "sphere" end
    if word == "cylinder" or word == "capsule" then return "cylinder" end
    return "box"
end

function Colliders.radius(shape, sides)
    if shape == "sphere" then return sides[1] end
    if shape == "cylinder" or shape == "capsule" then return sides[2] / 2 + sides[1] end
    return math.sqrt(sides[1] ^ 2 + sides[2] ^ 2 + sides[3] ^ 2) / 2
end

function Colliders.frictionKey(value)
    local n = tonumber(value)
    return n and tostring(n) or ""
end

function Colliders.hardnessKey(value)
    local n = tonumber(value)
    return (n and n ~= 0) and tostring(n) or ""
end

Colliders.bounceKey = Colliders.frictionKey

function Colliders.flagKey(value)
    local n = tonumber(value)
    if not n then return "" end
    if not Colliders.isDynamicFlag(n) then n = n - Colliders.STATIC_FLAG end
    return n ~= 0 and tostring(n) or ""
end

function Colliders.groupKey(shape, lines, prop)
    lines = lines or {}
    local parts = { shape, Colliders.frictionKey(lines.friction), Colliders.hardnessKey(lines.hardness),
        Colliders.bounceKey(lines.bounce), Colliders.flagKey(lines.flag), prop and Colliders.bounceKey(lines.mass) or "" }
    while #parts > 2 and parts[#parts] == "" do parts[#parts] = nil end
    return table.concat(parts, "|")
end

function Colliders.splitGroup(group)
    local parts = {}
    for part in (group .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = part end
    return parts[1] or group, parts[2] or "", parts[3] or "", parts[4] or "", parts[5] or "", parts[6] or ""
end

function Colliders.frameOf(rot)
    local r = math.rad
    return Mat3.mul(Mat3.mul(Mat3.rotX(-r(rot[1] or 0)), Mat3.rotY(-r(rot[2] or 0))), Mat3.rotZ(-r(rot[3] or 0)))
end

function Colliders.entities(lines)
    local entities, header, current, ignoring = {}, {}, nil, false
    for _, raw in ipairs(lines) do
        local line = raw:gsub("^%s*", ""):gsub("[\r\n]", "")
        local name = line:match("^env_obj (.*)$")
        if name then
            current = { name = name, props = {}, lines = { raw }, player = false }
            entities[#entities + 1] = current
            ignoring = false
        elseif not current then
            header[#header + 1] = raw
        else
            current.lines[#current.lines + 1] = raw
            if line:match("^player %d") then
                ignoring, current.player = true, true
            elseif not ignoring then
                local key, value = line:match("^([%a_]+)%s+(.-)%s*$")
                if key then
                    if key == "size" then key = "sides" end
                    if key == "col" or key == "colour" then key = "color" end
                    current.props[key] = value
                end
            end
        end
    end
    return entities, header
end

function Colliders.classify(p)
    for key, why in pairs(SKIP_KEYS) do
        if p[key] ~= nil then return why, nil, nil, nil end
    end
    local shape = Colliders.shapeOf(p.shape)
    if not shape then return "model", nil, nil, nil end
    if not p.pos then return "unplaced", nil, nil, nil end
    local prop = Colliders.isDynamicFlag(p.flag)
    return nil, shape, Colliders.groupKey(shape, p, prop), prop
end

function Colliders.build(lines)
    local entities = Colliders.entities(lines)
    local colliders, skipped, props = {}, {}, {}
    local frames = {}
    for index, entity in ipairs(entities) do
        local p = entity.props
        local reason, shape, group, dynamic = Colliders.classify(p)
        if reason then
            skipped[reason] = (skipped[reason] or 0) + 1
        else
            local written = p.sides and numbers(p.sides) or { 1, 1, 1 }
            local sides = {}
            for k = 1, 3 do sides[k] = math.max(math.abs(written[k] or 0), Colliders.MIN_SIDE) end
            local pos = numbers(p.pos)
            local rotKey = p.rot or ""
            local frame = frames[rotKey]
            if not frame then
                frame = Colliders.frameOf(numbers(p.rot))
                frames[rotKey] = frame
            end
            local list = dynamic and props or colliders
            local player, real, atmo = Colliders.collision(p)
            local start = Colliders.motion(p)
            list[#list + 1] = {
                index = index,
                name = entity.name,
                shape = shape,
                pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 },
                sides = sides,
                frame = frame,
                radius = Colliders.radius(shape, sides),
                group = group,
                friction = tonumber(p.friction),
                flag = tonumber(p.flag),
                bounce = tonumber(p.bounce),
                visible = not (p.visible and p.visible:match("^0") ~= nil),
                mass = dynamic and tonumber(p.mass) or nil,
                thrust = dynamic and p.thrust or nil,
                noHits = dynamic and not atmo or nil,
                noPlayer = dynamic and not player or nil,
                noDynamic = dynamic and not real or nil,
                noReal = dynamic and not player and not real or nil,
                color = dynamic and p.color and numbers(p.color) or nil,
                startMode = (dynamic and start ~= nil) and (start and 1 or 0) or nil,
            }
        end
    end
    return colliders, { collidable = #colliders, total = #entities, skipped = skipped, props = #props }, props
end

function Colliders.distance(c, p)
    local dx, dy, dz = p[1] - c.pos[1], p[2] - c.pos[2], p[3] - c.pos[3]
    if c.shape == "sphere" then
        return math.max(0, math.sqrt(dx * dx + dy * dy + dz * dz) - c.sides[1])
    end
    local f = c.frame
    local x = dx * f[1][1] + dy * f[2][1] + dz * f[3][1]
    local y = dx * f[1][2] + dy * f[2][2] + dz * f[3][2]
    local z = dx * f[1][3] + dy * f[2][3] + dz * f[3][3]
    if c.shape == "cylinder" then
        local axial = math.max(0, math.abs(z) - c.sides[2] / 2)
        return math.max(0, math.sqrt(x * x + y * y + axial * axial) - c.sides[1])
    end
    x = math.max(0, math.abs(x) - c.sides[1] / 2)
    y = math.max(0, math.abs(y) - c.sides[2] / 2)
    z = math.max(0, math.abs(z) - c.sides[3] / 2)
    return math.sqrt(x * x + y * y + z * z)
end

NS.Colliders = Colliders
return Colliders
