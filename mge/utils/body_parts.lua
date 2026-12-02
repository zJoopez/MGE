local Mat3 = MGE.Mat3

local BodyParts = {}
MGE.BodyParts = BodyParts

BodyParts.DEFAULTS = {
    body = {
        head = { shape = "sphere", sides = { 0.2, 0, 0 }, pos = { 1, 0.85, 2.65 } },
        breast = { shape = "box", sides = { 0.2, 0.1, 0.3 }, pos = { 1, 0.9, 2.2 } },
        chest = { shape = "box", sides = { 0.5, 0.15, 0.2 }, pos = { 1, 0.9, 1.95 } },
        stomach = { shape = "box", sides = { 0.35, 0.15, 0.2 }, pos = { 1, 0.95, 1.75 } },
        groin = { shape = "box", sides = { 0.2, 0.15, 0.2 }, pos = { 1, 1, 1.55 } },
        r_pecs = { shape = "box", sides = { 0.2, 0.15, 0.2 }, pos = { 0.75, 0.9, 2.15 } },
        r_biceps = { shape = "box", sides = { 0.4, 0.2, 0.2 }, pos = { 0.45, 0.9, 2.3 } },
        r_triceps = { shape = "box", sides = { 0.4, 0.1, 0.1 }, pos = { 0.05, 0.9, 2.3 } },
        l_pecs = { shape = "box", sides = { 0.2, 0.15, 0.2 }, pos = { 1.25, 0.9, 2.15 } },
        l_biceps = { shape = "box", sides = { 0.4, 0.2, 0.2 }, pos = { 1.55, 0.9, 2.3 } },
        l_triceps = { shape = "box", sides = { 0.4, 0.1, 0.1 }, pos = { 1.95, 0.9, 2.3 } },
        r_hand = { shape = "box", sides = { 0.22, 0.22, 0.22 }, alt_sides = { 0.3, 0.1, 0.15 }, pos = { -0.35, 0.85, 2.3 } },
        l_hand = { shape = "box", sides = { 0.22, 0.22, 0.22 }, alt_sides = { 0.3, 0.1, 0.15 }, pos = { 2.35, 0.85, 2.3 } },
        r_butt = { shape = "box", sides = { 0.1, 0.1, 0.1 }, pos = { 0.8, 1, 1.45 } },
        l_butt = { shape = "box", sides = { 0.1, 0.1, 0.1 }, pos = { 1.2, 1, 1.45 } },
        r_thigh = { shape = "cylinder", sides = { 0.12, 0.3, 0 }, pos = { 0.8, 1, 1.1 } },
        l_thigh = { shape = "cylinder", sides = { 0.12, 0.3, 0 }, pos = { 1.2, 1, 1.1 } },
        l_leg = { shape = "cylinder", sides = { 0.13, 0.3, 0 }, pos = { 1.2, 1, 0.5 } },
        r_leg = { shape = "cylinder", sides = { 0.13, 0.3, 0 }, pos = { 0.8, 1, 0.5 } },
        r_foot = { shape = "box", sides = { 0.2, 0.5, 0.08 }, pos = { 0.8, 0.9, 0.1 } },
        l_foot = { shape = "box", sides = { 0.2, 0.5, 0.08 }, pos = { 1.2, 0.9, 0.1 } },
    },
    joint = {
        neck = { pos = { 1, 0.9, 2.5 }, radius = 0.11, axis = { 1, 0, 0 }, range = { 0.5, -0.5 }, strength = 1, velocity = 50 },
        chest = { pos = { 1, 0.9, 2.05 }, radius = 0.18, axis = { 0, 0, 1 }, range = { 1, -1 }, strength = 4, velocity = 20 },
        lumbar = { pos = { 1, 0.95, 1.85 }, radius = 0.16, axis = { 0, 1, 0 }, range = { 0.5, -0.5 }, strength = 3, velocity = 5 },
        abs = { pos = { 1, 1, 1.65 }, radius = 0.14, axis = { 1, 0, 0 }, range = { 0.4, -0.6 }, strength = 3, velocity = 5 },
        r_pecs = { pos = { 0.85, 0.85, 2.2 }, radius = 0.18, axis = { 0, 0, 1 }, range = { 1.5, -0.7 }, strength = 3, velocity = 15 },
        r_shoulder = { pos = { 0.65, 0.9, 2.3 }, radius = 0.18, axis = { 0, 1, 0 }, range = { 1.2, -1.2 }, strength = 4, velocity = 20 },
        r_elbow = { pos = { 0.25, 0.9, 2.3 }, radius = 0.16, axis = { 0, 0, 1 }, range = { 2.3, 0.05 }, strength = 2, velocity = 40 },
        l_pecs = { pos = { 1.15, 0.85, 2.2 }, radius = 0.18, axis = { 0, 0, 1 }, range = { 1.5, -0.7 }, strength = 3, velocity = 15 },
        l_shoulder = { pos = { 1.35, 0.9, 2.3 }, radius = 0.18, axis = { 0, 1, 0 }, range = { 1.2, -1.2 }, strength = 4, velocity = 20 },
        l_elbow = { pos = { 1.75, 0.9, 2.3 }, radius = 0.16, axis = { 0, 0, 1 }, range = { 2.3, 0.05 }, strength = 2, velocity = 40 },
        r_wrist = { pos = { -0.2, 0.9, 2.3 }, radius = 0.11, axis = { 0, 0, 1 }, range = { 2, -0.3 }, strength = 2, velocity = 60 },
        l_wrist = { pos = { 2.2, 0.9, 2.3 }, radius = 0.11, axis = { 0, 0, 1 }, range = { 2, -0.3 }, strength = 2, velocity = 60 },
        r_glute = { pos = { 0.9, 1.1, 1.51 }, radius = 0.16, axis = { 0, 1, 0 }, range = { 1.2, -0.2 }, strength = 4, velocity = 10 },
        l_glute = { pos = { 1.1, 1.1, 1.51 }, radius = 0.16, axis = { 0, 1, 0 }, range = { 1.2, -0.2 }, strength = 4, velocity = 10 },
        r_hip = { pos = { 0.79, 1, 1.4 }, radius = 0.16, axis = { 1, 0, 0 }, range = { 1, -1.8 }, strength = 2, velocity = 12 },
        l_hip = { pos = { 1.21, 1, 1.4 }, radius = 0.16, axis = { 1, 0, 0 }, range = { 1, -1.8 }, strength = 2, velocity = 12 },
        r_knee = { pos = { 0.8, 1, 0.8 }, radius = 0.14, axis = { 1, 0, 0 }, range = { 2.3, 0 }, strength = 4, velocity = 40 },
        l_knee = { pos = { 1.2, 1, 0.8 }, radius = 0.14, axis = { 1, 0, 0 }, range = { 2.3, 0 }, strength = 4, velocity = 40 },
        r_ankle = { pos = { 0.8, 1.05, 0.25 }, radius = 0.11, axis = { 1, 0, 0 }, range = { 1.1, -0.3 }, strength = 1, velocity = 8 },
        l_ankle = { pos = { 1.2, 1.05, 0.25 }, radius = 0.11, axis = { 1, 0, 0 }, range = { 1.1, -0.3 }, strength = 1, velocity = 8 },
    },
}

local BODY_POINT_HIT = { head = 100, breast = 70, chest = 50, stomach = 50, groin = 90, r_pecs = 15, l_pecs = 15,
    r_butt = 15, l_butt = 15, r_hand = 0, l_hand = 0, r_foot = 0, l_foot = 0 }
BodyParts.JOINT_NUMBER_DEFAULTS = {
    dm_threshold = -1, frac_threshold = -1, friction = 0.3, bounce = 0.1, hardness = 1, trig_score = 0,
    trig_score_once = 0,
    point_hit = { r_elbow = 0, l_elbow = 0, r_knee = 0, l_knee = 0, r_ankle = 10, l_ankle = 10, default = 40 },
    point_dm = { neck = 15000, r_wrist = 2000, l_wrist = 2000, default = 5000 },
}

function BodyParts.jointNumber(section, name, key)
    name = name:lower()
    local part = BodyParts.part(section, "joint", name)
    local v = part and tonumber((BodyParts.getProp(part, key) or ""):match("^(%S+)"))
    if v then return v end
    local d = BodyParts.DEFAULTS.joint[name]
    if not d then return nil end
    local t = BodyParts.JOINT_NUMBER_DEFAULTS[key]
    if type(t) == "table" then return t[name] or t.default end
    if t ~= nil then return t end
    local dv = d[key]
    return type(dv) == "number" and dv or nil
end

function BodyParts.range(section, name)
    name = name:lower()
    local part = BodyParts.part(section, "joint", name)
    local a, b = tostring(part and BodyParts.getProp(part, "range") or ""):match("(%S+)%s+(%S+)")
    if tonumber(a) and tonumber(b) then return { tonumber(a), tonumber(b) } end
    local d = BodyParts.DEFAULTS.joint[name]
    return d and d.range and { d.range[1], d.range[2] } or nil
end

function BodyParts.setJointLine(section, names, key, text, mirror)
    for _, n in ipairs(BodyParts.withTwins(names, mirror, section, "joint")) do
        BodyParts.setProp(BodyParts.part(section, "joint", n, true)  , key, text)
    end
end

function BodyParts.transformJoints(section, names, fn, mirrorX)
    BodyParts.transform(section, nil, {}, { pos = fn }, mirrorX, names)
end

BodyParts.NUMBER_DEFAULTS = { density = 0.25, friction = 0.3, bounce = 0.1, hardness = 1, flag = 0, trig_score = 0,
    trig_score_once = 0 }
local FLAG_DEFAULTS = { r_hand = 1, l_hand = 1 }

function BodyParts.number(section, name, key)
    name = name:lower()
    local part = BodyParts.part(section, "body", name)
    local v = part and tonumber((BodyParts.getProp(part, key) or ""):match("^(%S+)"))
    if v then return v end
    if key == "flag" and FLAG_DEFAULTS[name] then return FLAG_DEFAULTS[name] end
    if key == "point_hit" then
        return BodyParts.DEFAULTS.body[name] and (BODY_POINT_HIT[name] or 20) or nil
    end
    return BodyParts.NUMBER_DEFAULTS[key]
end

BodyParts.DECIMALS = {
    body = { density = 4, friction = 6, bounce = 6, hardness = 6 },
    joint = { radius = 2, strength = 2, velocity = 2, friction = 6, bounce = 6, hardness = 6 },
}

function BodyParts.formatValue(kind, key, value, old)
    return MGE.FileHandler.formatPrecise(value, BodyParts.DECIMALS[kind][key], old)
end

function BodyParts.numberText(section, kind, name, key)
    local part = BodyParts.part(section, kind, name)
    local s = part and (BodyParts.getProp(part, key) or ""):match("^(%S+)")
    return tonumber(s) and s or nil
end

function BodyParts.withTwins(names, mirror, section, kind)
    local out, seen = {}, {}
    for _, n in ipairs(names) do
        n = n:lower()
        if not seen[n] then out[#out + 1], seen[n] = n, true end
        local twin = mirror and BodyParts.twin(n, section, kind)
        if twin and not seen[twin] then out[#out + 1], seen[twin] = twin, true end
    end
    return out
end

local function setNumberValue(section, kind, names, key, value, mirror)
    for _, n in ipairs(BodyParts.withTwins(names, mirror, section, kind)) do
        local part = BodyParts.part(section, kind, n, true)
        BodyParts.setProp(part, key, BodyParts.formatValue(kind, key, value, BodyParts.getProp(part, key)))
    end
end

function BodyParts.setNumber(section, names, key, value, mirror)
    if key == "flag" then
        local text = tostring(math.floor(value + 0.5))
        for _, n in ipairs(BodyParts.withTwins(names, mirror, section, "body")) do
            BodyParts.setProp(BodyParts.part(section, "body", n, true)  , key, text)
        end
        return
    end
    setNumberValue(section, "body", names, key, value, mirror)
end

function BodyParts.setJointNumber(section, names, key, value, mirror)
    setNumberValue(section, "joint", names, key, value, mirror)
end

BodyParts.FLAG_BITS = { { "Shield", 2 }, { "Weapon", 4 }, { "Grip", 16, true }, { "DQ", 32, true } }

function BodyParts.hasFlag(value, bit)
    return math.floor(value / bit) % 2 == 1
end

function BodyParts.setFlag(section, names, bit, on, mirror)
    for _, n in ipairs(BodyParts.withTwins(names, mirror, section, "body")) do
        local value = BodyParts.number(section, n, "flag") or 0
        if BodyParts.hasFlag(value, bit) ~= on then
            BodyParts.setBodyLine(section, n, "flag", tostring(on and value + bit or value - bit))
        end
    end
end

function BodyParts.setBodyLine(section, name, key, value)
    name = name:lower()
    if value then
        BodyParts.setProp(BodyParts.part(section, "body", name, true)  , key, value)
        return
    end
    local part = BodyParts.part(section, "body", name)
    if not part then return end
    local props = {}
    for _, p in ipairs(part.props) do
        if p.key ~= key then props[#props + 1] = p end
    end
    part.props = props
    if #props > 0 or not BodyParts.DEFAULTS.body[name] then return end
    for i, other in ipairs(section.parts) do
        if other == part then table.remove(section.parts, i) return end
    end
end

function BodyParts.mirrorThrust(line)
    local before, x, after = line:match("^(%s*%S+%s+)(%S+)(.*)$")
    local n = tonumber(x)
    if not n then return line end
    return before .. MGE.FileHandler.formatNumber(-n) .. after
end

function BodyParts.setThrust(section, names, edit, mirror)
    local selected = {}
    for _, n in ipairs(names) do selected[n:lower()] = true end
    for _, n in ipairs(names) do
        local part = BodyParts.part(section, "body", n)
        local value = edit(n:lower(), part and BodyParts.getProp(part, "thrust"))
        BodyParts.setBodyLine(section, n, "thrust", value)
        local twin = mirror and BodyParts.twin(n, section, "body")
        if twin and not selected[twin] then
            BodyParts.setBodyLine(section, twin, "thrust", value and BodyParts.mirrorThrust(value))
        end
    end
end

BodyParts.LINKS = {
    neck = { "head", "breast" }, chest = { "breast", "chest" }, lumbar = { "chest", "stomach" },
    abs = { "stomach", "groin" }, r_pecs = { "breast", "r_pecs" }, r_shoulder = { "r_pecs", "r_biceps" },
    r_elbow = { "r_biceps", "r_triceps" }, l_pecs = { "breast", "l_pecs" }, l_shoulder = { "l_pecs", "l_biceps" },
    l_elbow = { "l_biceps", "l_triceps" }, r_wrist = { "r_triceps", "r_hand" }, l_wrist = { "l_triceps", "l_hand" },
    r_glute = { "groin", "r_butt" }, l_glute = { "groin", "l_butt" }, r_hip = { "r_butt", "r_thigh" },
    l_hip = { "l_butt", "l_thigh" }, r_knee = { "r_thigh", "r_leg" }, l_knee = { "l_thigh", "l_leg" },
    r_ankle = { "r_leg", "r_foot" }, l_ankle = { "l_leg", "l_foot" },
}

local INDENT, PROP_INDENT = "   ", "      "

function BodyParts.parseSection(lines)
    local out, current = { preamble = {}, parts = {} }, nil
    for _, line in ipairs(lines) do
        local kind, name = line:match("^%s*(%a+)%s+(%S+)%s*$")
        if MGE.FileHandler.isLimbMarker(line) then
            current = { kind = "marker", name = "", header = line, props = {} }
            table.insert(out.parts, current)
        elseif kind == "body" or kind == "joint" then
            current = { kind = kind, name = name:lower(), header = line, props = {} }
            table.insert(out.parts, current)
        elseif current and line:match("%S") then
            local key, value = line:match("^%s*(%S+)%s*(.-)%s*$")
            table.insert(current.props, { key = key, value = value, raw = line })
        elseif not current then
            table.insert(out.preamble, line)
        end
    end
    return out
end

function BodyParts.getProp(part, key)
    for _, p in ipairs(part.props) do if p.key == key then return p.value end end
    return nil
end

function BodyParts.setProp(part, key, value)
    for _, p in ipairs(part.props) do
        if p.key == key then
            p.value, p.raw = value, nil
            return
        end
    end
    table.insert(part.props, { key = key, value = value })
end

function BodyParts.sectionLines(section)
    local lines = {}
    for _, l in ipairs(section.preamble) do table.insert(lines, l) end
    for _, part in ipairs(section.parts) do
        table.insert(lines, part.header or (INDENT .. part.kind .. " " .. part.name))
        for _, p in ipairs(part.props) do
            table.insert(lines, p.raw or (PROP_INDENT .. p.key .. " " .. p.value))
        end
    end
    return lines
end

function BodyParts.readVec(value)
    local x, y, z = tostring(value or ""):match("(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    return x and y and z and { x, y, z } or nil
end

function BodyParts.part(section, kind, name, create)
    name = name:lower()
    for _, part in ipairs(section.parts) do
        if part.kind == kind and part.name == name then return part end
    end
    if not create then return nil end
    return BodyParts.addPart(section, { kind = kind, name = name, props = {} })
end

function BodyParts.addPart(section, part)
    local at = #section.parts + 1
    for i, p in ipairs(section.parts) do
        if p.kind == "marker" then at = i break end
    end
    table.insert(section.parts, at, part)
    return part
end

function BodyParts.section(parsed, player)
    local FH = MGE.FileHandler
    local own = FH.getPlayerLines(parsed, player)
    return BodyParts.parseSection(own or FH.getSharedPlayerLines(parsed) or {}), own ~= nil
end

function BodyParts.write(parsed, player, section)
    MGE.FileHandler.setPlayerLines(parsed, player, BodyParts.sectionLines(section))
end

function BodyParts.vector(section, kind, name, key)
    local part = BodyParts.part(section, kind, name)
    local v = part and BodyParts.readVec(BodyParts.getProp(part, key))
    if v then return v end
    local defaults = BodyParts.DEFAULTS[kind][name:lower()]
    local d = defaults and defaults[key]
    return type(d) == "table" and { d[1], d[2], d[3] } or nil
end

function BodyParts.shape(section, name)
    local part = BodyParts.part(section, "body", name)
    local d = BodyParts.DEFAULTS.body[name:lower()]
    return MGE.Shape.word(part and BodyParts.getProp(part, "shape")) or (d and d.shape) or nil
end

function BodyParts.canChangeShape(name)
    return name:lower() ~= "head"
end

function BodyParts.convertSides(from, to, s)
    local min = MGE.MIN_SIDE or 0.0001
    local x, y, z = math.abs(s[1]), math.abs(s[2]), math.abs(s[3])
    local out
    if from == to then
        out = { s[1], s[2], s[3] }
    elseif from == "sphere" then
        out = to == "box" and { 2 * x, 2 * x, 2 * x } or { x, x, 0 }
    elseif from == "cylinder" then
        out = to == "box" and { 2 * x, 2 * x, y + 2 * x } or { x, 0, 0 }
    else
        out = to == "sphere" and { math.max(x, y, z) / 2, 0, 0 } or { math.max(x, y) / 2, math.max(z - math.max(x, y), min), 0 }
    end
    out[1] = math.max(math.abs(out[1]), min)
    if to ~= "sphere" then out[2] = math.max(math.abs(out[2]), min) end
    if to == "box" then out[3] = math.max(math.abs(out[3]), min) end
    return out
end

function BodyParts.setShape(section, name, shape)
    if not BodyParts.canChangeShape(name) then return false end
    local from = BodyParts.shape(section, name) or "box"
    if from == shape then return false end
    local sides = BodyParts.convertSides(from, shape, BodyParts.vector(section, "body", name, "sides") or { 0.1, 0.1, 0.1 })
    local part = BodyParts.part(section, "body", name, true)
    BodyParts.setProp(part, "shape", shape)
    BodyParts.setProp(part, "sides", MGE.FileHandler.formatNumbers(sides[1], sides[2], sides[3]))
    return true
end

function BodyParts.twin(name, section, kind)
    name = name:lower()
    local side, rest = name:match("^([lr])_(.+)$")
    if not side then return nil end
    local twin = (side == "l" and "r_" or "l_") .. rest
    if section and kind and not BodyParts.DEFAULTS[kind][twin] and not BodyParts.part(section, kind, twin) then
        return nil
    end
    return twin
end

function BodyParts.mirrorX(section)
    local sum, n = 0, 0
    for name in pairs(BodyParts.DEFAULTS.body) do
        if not BodyParts.twin(name) then
            sum, n = sum + BodyParts.vector(section, "body", name, "pos")[1], n + 1
        end
    end
    return n > 0 and sum / n or 1
end

function BodyParts.mirrorPos(p, cx)
    return { 2 * cx - p[1], p[2], p[3] }
end

function BodyParts.mirrorRot(r)
    return { r[1], -r[2], -r[3] }
end

function BodyParts.rotMatrix(r) return Mat3.fromRotLine(r) end

function BodyParts.rotLine(m) return Mat3.toRotLine(m) end

local sub, cross, length = Mat3.vec.sub, Mat3.vec.cross, Mat3.vec.length

local function axesOf(a, b, c)
    local x, w = sub(b, a), sub(c, a)
    local lx = length(x)
    if lx < 1e-6 then return nil end
    x = { x[1] / lx, x[2] / lx, x[3] / lx }
    local z = cross(x, w)
    local lz = length(z)
    if lz < 1e-6 * lx then return nil end
    z = { z[1] / lz, z[2] / lz, z[3] / lz }
    return { x, cross(z, x), z }
end

function BodyParts.fitFrame(points)
    if #points < 3 then return nil end
    local a, b, c = points[1], nil, nil
    local best = -1
    for _, p in ipairs(points) do
        local d = length(sub(p.file, a.file))
        if d > best then b, best = p, d end
    end
    best = -1
    local ab = sub(b.file, a.file)
    for _, p in ipairs(points) do
        local d = length(cross(ab, sub(p.file, a.file)))
        if d > best then c, best = p, d end
    end
    if not b or not c then return nil end
    local F, L = axesOf(a.file, b.file, c.file), axesOf(a.live, b.live, c.live)
    if not F or not L then return nil end
    local R = Mat3.mul(Mat3.transpose(L), F)
    local t = sub(a.live, Mat3.apply(R, a.file))
    local frame = { R = R, t = t, worst = 0 }
    for _, p in ipairs(points) do
        frame.worst = math.max(frame.worst, length(sub(p.live, BodyParts.toWorld(frame, p.file))))
    end
    return frame
end

function BodyParts.toWorld(frame, p)
    local q = Mat3.apply(frame.R, p)
    return { q[1] + frame.t[1], q[2] + frame.t[2], q[3] + frame.t[3] }
end

function BodyParts.toFile(frame, w)
    return Mat3.apply(Mat3.transpose(frame.R), sub(w, frame.t))
end

function BodyParts.rotationToFile(frame, w)
    return Mat3.mul(Mat3.transpose(frame.R), Mat3.mul(w, frame.R))
end

BodyParts.PIVOTS = {
    head = "neck", breast = "chest", chest = "lumbar", stomach = "abs",
    r_pecs = "r_pecs", r_biceps = "r_shoulder", r_triceps = "r_elbow", r_hand = "r_wrist",
    l_pecs = "l_pecs", l_biceps = "l_shoulder", l_triceps = "l_elbow", l_hand = "l_wrist",
    r_butt = "r_glute", l_butt = "l_glute", r_thigh = "r_hip", l_thigh = "l_hip", r_leg = "r_ankle", l_leg = "l_ankle",
}

local function turned(r)
    return r ~= nil and (r[1] ~= 0 or r[2] ~= 0 or r[3] ~= 0)
end

local function connectOf(part)
    local a, b = tostring(BodyParts.getProp(part, "connect") or ""):match("^(%S+)%s+(%S+)")
    return a and { a:lower(), b:lower() } or nil
end

function BodyParts.pivot(section, name)
    name = name:lower()
    if BodyParts.DEFAULTS.body[name] then return BodyParts.PIVOTS[name] end
    for _, part in ipairs(section.parts) do
        local link = part.kind == "joint" and connectOf(part)
        if link and link[2] == name then return part.name end
    end
    return nil
end

local function pivotsOf(section)
    local pivots = {}
    for body, pivot in pairs(BodyParts.PIVOTS) do pivots[body] = pivot end
    for _, part in ipairs(section.parts) do
        if part.kind == "body" and not pivots[part.name] then pivots[part.name] = BodyParts.pivot(section, part.name) end
    end
    return pivots
end

function BodyParts.placed(section, name)
    name = name:lower()
    local c = BodyParts.vector(section, "body", name, "pos")
    local r = BodyParts.vector(section, "body", name, "rot")
    local pivot = BodyParts.pivot(section, name)
    local P = pivot and BodyParts.vector(section, "joint", pivot, "pos")
    if not c or not P or not turned(r) then return c end
    local q = Mat3.apply(BodyParts.rotMatrix(r  ), sub(c, P))
    return { P[1] + q[1], P[2] + q[2], P[3] + q[3] }
end

function BodyParts.setPlaced(section, name, D)
    name = name:lower()
    local r = BodyParts.vector(section, "body", name, "rot")
    local pivot = BodyParts.pivot(section, name)
    local P = pivot and BodyParts.vector(section, "joint", pivot, "pos")
    local c = D
    if P and turned(r) then
        local q = Mat3.apply(Mat3.transpose(BodyParts.rotMatrix(r  )), sub(D, P))
        c = { P[1] + q[1], P[2] + q[2], P[3] + q[3] }
    end
    BodyParts.setProp(BodyParts.part(section, "body", name, true)  , "pos",
        MGE.FileHandler.formatNumbers(c[1], c[2], c[3]))
end

BodyParts.CARRIED = { r_knee = "r_thigh", l_knee = "l_thigh" }

function BodyParts.jointPlaced(section, joint)
    joint = joint:lower()
    local j = BodyParts.vector(section, "joint", joint, "pos")
    local body = BodyParts.CARRIED[joint]
    local r = body and BodyParts.vector(section, "body", body, "rot")
    if not j or not turned(r) then return j end
    local c = BodyParts.placed(section, body)
    local q = Mat3.apply(BodyParts.rotMatrix(r  ), sub(j, c))
    return { c[1] + q[1], c[2] + q[2], c[3] + q[3] }
end

function BodyParts.setJointPlaced(section, joint, K)
    joint = joint:lower()
    local body = BodyParts.CARRIED[joint]
    local r = body and BodyParts.vector(section, "body", body, "rot")
    local j = K
    if turned(r) then
        local c = BodyParts.placed(section, body)
        local q = Mat3.apply(Mat3.transpose(BodyParts.rotMatrix(r  )), sub(K, c))
        j = { c[1] + q[1], c[2] + q[2], c[3] + q[3] }
    end
    BodyParts.setProp(BodyParts.part(section, "joint", joint, true)  , "pos",
        MGE.FileHandler.formatNumbers(j[1], j[2], j[3]))
end

function BodyParts.measureFrame(player, section)
    local points = {}
    local attached = BodyParts.attachedBodies(section)
    for name, id in pairs(BODYPARTS) do
        local file = attached[name:lower()] and BodyParts.placed(section, name)
        local ok, info = pcall(get_body_info, player, id)
        if file and ok and info and info.pos then
            points[#points + 1] = { file = file, live = { info.pos.x, info.pos.y, info.pos.z }, name = name }
        end
    end
    table.sort(points, function(p, q) return p.name < q.name end)
    return BodyParts.fitFrame(points)
end

function BodyParts.linkOf(player, joint, section)
    joint = joint:lower()
    for _, part in ipairs(section and section.parts or {}) do
        local link = part.kind == "joint" and part.name == joint and connectOf(part)
        if link then return link end
    end
    local Players = MGE.Players
    local getBodies = rawget(_G, "get_joint_bodies")
    local id = JOINTS and JOINTS[joint:upper()]
    if not id and player and Players and Players.partId then id = Players.partId(player, "joint", joint) end
    if getBodies and id and player then
        local ok, b1, b2 = pcall(getBodies, player, id)
        if ok and b1 and b2 then
            local names = {}
            if Players and Players.parts then
                for _, b in ipairs(Players.parts(player, "body")) do names[b.id] = b.name end
            else
                for name, bid in pairs(BODYPARTS) do names[bid] = name:lower() end
            end
            if names[b1] and names[b2] then return { names[b1], names[b2] } end
        end
    end
    return BodyParts.LINKS[joint]
end

function BodyParts.jointsBetween(player, bodies, section)
    local names = {}
    for joint in pairs(BodyParts.DEFAULTS.joint) do names[joint] = true end
    for _, part in ipairs(section and section.parts or {}) do
        if part.kind == "joint" then names[part.name] = true end
    end
    local out = {}
    for joint in pairs(names) do
        local link = BodyParts.linkOf(player, joint, section)
        if link and bodies[link[1]] and bodies[link[2]] then out[#out + 1] = joint end
    end
    table.sort(out)
    return out
end

function BodyParts.reset(section, bodies, joints, mirror)
    local resetBody, resetJoint = {}, {}
    for _, n in ipairs(BodyParts.withTwins(bodies, mirror, section, "body")) do resetBody[n] = true end
    for _, n in ipairs(BodyParts.withTwins(joints, mirror, section, "joint")) do resetJoint[n] = true end
    local keepBody, keepJoint = {}, {}
    for body, pivot in pairs(pivotsOf(section)) do
        if resetJoint[pivot] and not resetBody[body] and turned(BodyParts.vector(section, "body", body, "rot")) then
            keepBody[body] = BodyParts.placed(section, body)
        end
    end
    for joint, body in pairs(BodyParts.CARRIED) do
        if resetBody[body] and not resetJoint[joint] and turned(BodyParts.vector(section, "body", body, "rot")) then
            keepJoint[joint] = BodyParts.jointPlaced(section, joint)
        end
    end
    local kept, removed = {}, 0
    for _, part in ipairs(section.parts) do
        local connect = part.kind == "joint" and BodyParts.getProp(part, "connect")
        if connect and resetJoint[part.name] then
            part.props = { { key = "connect", value = connect } }
            kept[#kept + 1] = part
            removed = removed + 1
        elseif (part.kind == "body" and resetBody[part.name]) or (part.kind == "joint" and resetJoint[part.name]) then
            removed = removed + 1
        else
            kept[#kept + 1] = part
        end
    end
    section.parts = kept
    for body, D in pairs(keepBody) do BodyParts.setPlaced(section, body, D) end
    for joint, K in pairs(keepJoint) do BodyParts.setJointPlaced(section, joint, K) end
    return removed
end

local function mirrored(fns, cx)
    local out = { sides = fns.sides, grip = fns.grip }
    if fns.pos then
        out.pos = function(p, name)
            return BodyParts.mirrorPos(fns.pos(BodyParts.mirrorPos(p, cx), name), cx)
        end
    end
    if fns.rot then
        out.rot = function(r, name) return BodyParts.mirrorRot(fns.rot(BodyParts.mirrorRot(r), name)) end
    end
    return out
end

function BodyParts.transform(section, player, bodies, fns, mirrorX, joints)
    local fmt = MGE.FileHandler.formatNumbers
    local fnsOf, moved = {}, {}
    for _, name in ipairs(bodies) do
        name = name:lower()
        fnsOf[name], moved[name] = fns, true
    end
    local twinFns = mirrorX and mirrored(fns, mirrorX)
    local twinSet = {}
    if twinFns then
        for _, name in ipairs(bodies) do
            local twin = BodyParts.twin(name, section, "body")
            if twin and not fnsOf[twin] then twinSet[twin] = true end
        end
        for twin in pairs(twinSet) do fnsOf[twin], moved[twin] = twinFns, true end
    end

    local jointFn = {}
    if fns.pos then
        if next(moved) then
            for _, joint in ipairs(BodyParts.jointsBetween(player, moved, section)) do
                local link = BodyParts.linkOf(player, joint, section)
                jointFn[joint] = (twinSet[link[1]] or twinSet[link[2]]) and twinFns.pos or fns.pos
            end
        end
        local selectedJoint = {}
        for _, j in ipairs(joints or {}) do selectedJoint[j:lower()] = true end
        for j in pairs(selectedJoint) do
            jointFn[j] = jointFn[j] or fns.pos
            local twin = twinFns and BodyParts.twin(j, section, "joint")
            if twin and not selectedJoint[twin] and not jointFn[twin] then jointFn[twin] = twinFns.pos end
        end
    end

    local target, writePos = {}, {}
    for name, f in pairs(fnsOf) do
        local D = BodyParts.placed(section, name) or { 0, 0, 0 }
        target[name] = f.pos and f.pos(D, name) or D
        writePos[name] = f.pos ~= nil or f.rot ~= nil
    end
    for body, pivot in pairs(pivotsOf(section)) do
        if jointFn[pivot] then
            target[body] = target[body] or BodyParts.placed(section, body)
            writePos[body] = true
        end
    end
    local jointTarget = {}
    for joint, f in pairs(jointFn) do
        jointTarget[joint] = f(BodyParts.jointPlaced(section, joint) or { 0, 0, 0 }, joint)
    end
    for joint, body in pairs(BodyParts.CARRIED) do
        if writePos[body] and not jointTarget[joint] then jointTarget[joint] = BodyParts.jointPlaced(section, joint) end
    end

    for name, f in pairs(fnsOf) do
        local part = BodyParts.part(section, "body", name, true)
        if f.rot then
            local r = f.rot(BodyParts.vector(section, "body", name, "rot") or { 0, 0, 0 }, name)
            BodyParts.setProp(part, "rot", fmt(r[1], r[2], r[3]))
        end
        if f.sides then
            local s = f.sides(BodyParts.vector(section, "body", name, "sides") or { 0, 0, 0 }, name)
            BodyParts.setProp(part, "sides", fmt(s[1], s[2], s[3]))
        end
        local grip = f.grip and BodyParts.vector(section, "body", name, "alt_sides")
        if grip then
            local s = f.grip(grip, name)
            BodyParts.setProp(part, "alt_sides", fmt(s[1], s[2], s[3]))
        end
    end
    for joint, K in pairs(jointTarget) do
        if not BodyParts.CARRIED[joint] then BodyParts.setJointPlaced(section, joint, K) end
    end
    for name, D in pairs(target) do
        if writePos[name] then BodyParts.setPlaced(section, name, D) end
    end
    for joint, K in pairs(jointTarget) do
        if BodyParts.CARRIED[joint] then BodyParts.setJointPlaced(section, joint, K) end
    end
    local movedJoints = {}
    for joint in pairs(jointFn) do movedJoints[joint] = true end
    return movedJoints
end

BodyParts.MAX_EXTRA = 16

local NEW_BODY = { { "shape", "box" }, { "sides", "0.12 0.12 0.12" }, { "pos" }, { "rot", "0 0 0" },
    { "density", "1.5" }, { "color", "1 1 1" }, { "material", "flesh" }, { "flag", "0" }, { "hardness", "1" },
    { "friction", "0.3" }, { "bounce", "0.1" }, { "point_hit", "20" } }
local NEW_JOINT = { { "connect" }, { "pos" }, { "axis" }, { "radius", "0.14" }, { "range", "1 -1" },
    { "strength", "2" }, { "velocity", "20" }, { "material", "flesh" }, { "flag", "0" }, { "dm_threshold", "-1" },
    { "frac_threshold", "-1" }, { "hardness", "1" }, { "point_hit", "40" }, { "point_dm", "5000" },
    { "friction", "0.3" }, { "bounce", "0.1" } }
local NEW_HALF = 0.06
local MARKER_COMMENT = "# extra limbs (Toribash 5.78+); env_obj 0 makes older versions skip them"
local GROUND_LINES = { { "friction", "10000" }, { "hardness", "0" } }

function BodyParts.isClassic(kind, name)
    return BodyParts.DEFAULTS[kind][name:lower()] ~= nil
end

function BodyParts.extraNames(section, kind)
    local out, seen = {}, {}
    for _, part in ipairs(section.parts) do
        if part.kind == kind and not seen[part.name] and not BodyParts.isClassic(kind, part.name) then
            seen[part.name] = true
            out[#out + 1] = part.name
        end
    end
    return out
end

local function nameTaken(section, name)
    if BodyParts.isClassic("body", name) or BodyParts.isClassic("joint", name) then return true end
    for _, part in ipairs(section.parts) do
        if (part.kind == "body" or part.kind == "joint") and part.name == name then return true end
    end
    return false
end

function BodyParts.checkName(section, name)
    name = tostring(name or ""):lower()
    if name == "" or #name > 31 or not name:match("^[%w_%-]+$") then
        return false, "names use letters, digits, _ and -, up to 31 characters"
    end
    if BodyParts.isClassic("body", name) or BodyParts.isClassic("joint", name) then
        return false, name .. " is the name of a classic part"
    end
    if nameTaken(section, name) then return false, "the fighter already has a part called " .. name end
    return true, nil
end

local function newPart(kind, name, values)
    local part = { kind = kind, name = name, header = INDENT .. kind .. " " .. name, props = {} }
    for _, kv in ipairs(values) do part.props[#part.props + 1] = { key = kv[1], value = kv[2] } end
    return part
end

local function markerPart(lines)
    local part = { kind = "marker", name = "", header = INDENT .. "env_obj 0", props = {} }
    for _, kv in ipairs(lines or {}) do
        part.props[#part.props + 1] = { key = kv[1], value = kv[2], raw = INDENT .. kv[1] .. " " .. kv[2] }
    end
    return part
end

local function limbSlot(section)
    local markers = 0
    for _, part in ipairs(section.parts) do if part.kind == "marker" then markers = markers + 1 end end
    if markers == 0 then
        local last = section.parts[#section.parts]
        local comment = { key = "#", value = MARKER_COMMENT:sub(3), raw = INDENT .. MARKER_COMMENT }
        if last then table.insert(last.props, comment) end
        table.insert(section.parts, markerPart())
        table.insert(section.parts, markerPart(GROUND_LINES))
        markers = 2
    end
    local last = section.parts[#section.parts]
    if markers >= 2 and last.kind == "marker" then return #section.parts end
    return #section.parts + 1
end

local function dropUnusedMarkers(section)
    if #BodyParts.extraNames(section, "body") + #BodyParts.extraNames(section, "joint") > 0 then return end
    local kept = {}
    for _, part in ipairs(section.parts) do
        if part.kind ~= "marker" then
            local props = {}
            for _, p in ipairs(part.props) do
                if not (p.raw and p.raw:match("^%s*# extra limbs")) then props[#props + 1] = p end
            end
            part.props = props
            kept[#kept + 1] = part
        end
    end
    section.parts = kept
end

local function unit(v)
    local l = length(v)
    return l > 1e-9 and { v[1] / l, v[2] / l, v[3] / l } or { 0, 0, 0 }
end

local function acrossAxis(d)
    local a = cross(d, { 0, 0, 1 })
    return length(a) > 1e-6 and unit(a) or { 1, 0, 0 }
end

local function reach(section, name)
    local s = BodyParts.vector(section, "body", name, "sides") or { 0.1, 0.1, 0.1 }
    local shape = BodyParts.shape(section, name) or "box"
    if shape == "sphere" then return math.abs(s[1]) end
    if shape == "cylinder" then return math.abs(s[2]) / 2 + math.abs(s[1]) end
    return math.max(math.abs(s[1]), math.abs(s[2]), math.abs(s[3])) / 2
end

local function outward(section, name)
    local P = BodyParts.placed(section, name) or { 1, 1, 1.55 }
    local pivot = BodyParts.pivot(section, name)
    local from = pivot and BodyParts.jointPlaced(section, pivot) or BodyParts.placed(section, "groin")
    local d = from and sub(P, from) or { 0, 0, 0 }
    if length(d) < 1e-6 then return { 0, 1, 0 } end
    return unit(d)
end

local function hasBody(section, name)
    return BodyParts.isClassic("body", name) or BodyParts.part(section, "body", name) ~= nil
end

local function limitReached(section, bodies, joints)
    if #BodyParts.extraNames(section, "body") + bodies > BodyParts.MAX_EXTRA
        or #BodyParts.extraNames(section, "joint") + joints > BodyParts.MAX_EXTRA then
        return "a fighter can have at most " .. BodyParts.MAX_EXTRA .. " extra bodies and " .. BodyParts.MAX_EXTRA ..
            " extra joints"
    end
    return nil
end

function BodyParts.limbNames(section, parent, n)
    local side = parent:lower():match("^([lr]_)") or ""
    local function free(k)
        for _, pre in ipairs({ "", "l_", "r_" }) do
            local body = pre .. "limb" .. k
            if nameTaken(section, body) or nameTaken(section, body .. "_j") then return false end
        end
        return true
    end
    if not n then
        n = 1
        while not free(n) do n = n + 1 end
    end
    return side .. "limb" .. n, side .. "limb" .. n .. "_j", n
end

function BodyParts.addLimb(section, parent, body, joint)
    parent = parent:lower()
    if not hasBody(section, parent) then return nil, nil, "no body " .. parent end
    local full = limitReached(section, 1, 1)
    if full then return nil, nil, full end
    if not body then body, joint = BodyParts.limbNames(section, parent) end
    joint = joint or (body .. "_j")
    for _, name in ipairs({ body, joint }) do
        local ok, why = BodyParts.checkName(section, name)
        if not ok then return nil, nil, why end
    end
    if body == joint then return nil, nil, "the body and its joint need different names" end
    local fmt = MGE.FileHandler.formatNumbers
    local P = BodyParts.placed(section, parent) or { 1, 1, 1.55 }
    local d, r = outward(section, parent), reach(section, parent)
    local J = { P[1] + d[1] * r, P[2] + d[2] * r, P[3] + d[3] * r }
    local out = r + NEW_HALF + 0.02
    local B = { P[1] + d[1] * out, P[2] + d[2] * out, P[3] + d[3] * out }
    local a = acrossAxis(d)
    local bodyValues, jointValues = {}, {}
    for _, kv in ipairs(NEW_BODY) do
        bodyValues[#bodyValues + 1] = { kv[1], kv[1] == "pos" and fmt(B[1], B[2], B[3]) or kv[2] }
    end
    for _, kv in ipairs(NEW_JOINT) do
        local v = kv[2]
        if kv[1] == "connect" then v = parent .. " " .. body
        elseif kv[1] == "pos" then v = fmt(J[1], J[2], J[3])
        elseif kv[1] == "axis" then v = fmt(a[1], a[2], a[3]) end
        jointValues[#jointValues + 1] = { kv[1], v }
    end
    local at = limbSlot(section)
    table.insert(section.parts, at, newPart("body", body, bodyValues))
    table.insert(section.parts, at + 1, newPart("joint", joint, jointValues))
    return body, joint, nil
end

local function linksOf(section)
    local out, seen = {}, {}
    for joint in pairs(BodyParts.DEFAULTS.joint) do
        local link = BodyParts.linkOf(nil, joint, section)
        if link then out[#out + 1] = { joint = joint, a = link[1], b = link[2], classic = true } end
        seen[joint] = true
    end
    for _, part in ipairs(section.parts) do
        if part.kind == "joint" and not seen[part.name] then
            seen[part.name] = true
            local link = BodyParts.linkOf(nil, part.name, section)
            if link then out[#out + 1] = { joint = part.name, a = link[1], b = link[2], classic = false } end
        end
    end
    return out
end

local function reachable(links, goneBodies, goneJoints, starts)
    goneBodies, goneJoints = goneBodies or {}, goneJoints or {}
    local hops, queue, head = {}, {}, 1
    for _, body in ipairs(starts or { "groin" }) do hops[body], queue[#queue + 1] = 0, body end
    while queue[head] do
        local body = queue[head]
        head = head + 1
        for _, l in ipairs(links) do
            if not goneJoints[l.joint] and (l.a == body or l.b == body) then
                local other = l.a == body and l.b or l.a
                if not goneBodies[other] and hops[other] == nil then
                    hops[other] = hops[body] + 1
                    queue[#queue + 1] = other
                end
            end
        end
    end
    return hops
end

local function anchored(links, goneBodies, goneJoints)
    local classic = {}
    for body in pairs(BodyParts.DEFAULTS.body) do classic[#classic + 1] = body end
    return reachable(links, goneBodies, goneJoints, classic)
end

function BodyParts.attachedBodies(section)
    return reachable(linksOf(section))
end

function BodyParts.connect(section, a, b, name)
    a, b = a:lower(), b:lower()
    if a == b then return nil, "a joint connects two different bodies" end
    for _, n in ipairs({ a, b }) do
        if not hasBody(section, n) then return nil, "no body " .. n end
    end
    local full = limitReached(section, 0, 1)
    if full then return nil, full end
    local links = linksOf(section)
    for _, l in ipairs(links) do
        if (l.a == a and l.b == b) or (l.a == b and l.b == a) then
            return nil, l.joint .. " already connects " .. l.a .. " and " .. l.b
        end
    end
    local hops = reachable(links)
    if (hops[b] or math.huge) < (hops[a] or math.huge) then a, b = b, a end
    if not name then
        name = b .. "_j"
        local k = 2
        while nameTaken(section, name) do name, k = b .. "_j" .. k, k + 1 end
    end
    local ok, why = BodyParts.checkName(section, name)
    if not ok then return nil, why end
    local fmt = MGE.FileHandler.formatNumbers
    local A = BodyParts.placed(section, a) or { 0, 0, 0 }
    local B = BodyParts.placed(section, b) or { 0, 0, 0 }
    local d = unit(sub(B, A))
    if length(d) < 1e-6 then d = { 0, 1, 0 } end
    local r = reach(section, b)
    local J = { B[1] - d[1] * r, B[2] - d[2] * r, B[3] - d[3] * r }
    local axis = acrossAxis(d)
    local values = {}
    for _, kv in ipairs(NEW_JOINT) do
        local v = kv[2]
        if kv[1] == "connect" then v = a .. " " .. b
        elseif kv[1] == "pos" then v = fmt(J[1], J[2], J[3])
        elseif kv[1] == "axis" then v = fmt(axis[1], axis[2], axis[3]) end
        values[#values + 1] = { kv[1], v }
    end
    table.insert(section.parts, limbSlot(section), newPart("joint", name, values))
    return name, nil
end

function BodyParts.isHomeLink(joint, a, b)
    local home = BodyParts.LINKS[joint:lower()]
    a, b = a:lower(), b:lower()
    return home ~= nil and ((home[1] == a and home[2] == b) or (home[1] == b and home[2] == a))
end

function BodyParts.linkCheck(section, joint, a, b)
    joint, a, b = joint:lower(), a:lower(), b:lower()
    if not BodyParts.isClassic("joint", joint) and not BodyParts.part(section, "joint", joint) then
        return false, "no joint " .. joint
    end
    if a == b then return false, "a joint connects two different bodies" end
    for _, n in ipairs({ a, b }) do
        if not hasBody(section, n) then return false, "no body " .. n end
    end
    local links, after, found = linksOf(section), {}, false
    for _, l in ipairs(links) do
        if l.joint == joint then
            found = true
            if l.a == a and l.b == b then return true, nil, true end
            after[#after + 1] = { joint = joint, a = a, b = b }
        else
            if (l.a == a and l.b == b) or (l.a == b and l.b == a) then
                return false, l.joint .. " already connects " .. l.a .. " and " .. l.b
            end
            after[#after + 1] = l
        end
    end
    if not found then after[#after + 1] = { joint = joint, a = a, b = b } end
    local still, lost = anchored(after), {}
    for body in pairs(anchored(links)) do
        if still[body] == nil then lost[#lost + 1] = body end
    end
    if #lost > 0 then
        table.sort(lost)
        return false, "that would leave " .. table.concat(lost, ", ") .. " joined to no classic body (the game " ..
            "leaves out such extra limbs)"
    end
    return true, nil
end

local function writeLink(section, joint, a, b)
    if BodyParts.isHomeLink(joint, a, b) then
        local kept = {}
        for _, part in ipairs(section.parts) do
            local drop = false
            if part.kind == "joint" and part.name == joint and BodyParts.getProp(part, "connect") then
                local props = {}
                for _, p in ipairs(part.props) do
                    if p.key ~= "connect" then props[#props + 1] = p end
                end
                part.props = props
                drop = #props == 0
            end
            if not drop then kept[#kept + 1] = part end
        end
        section.parts = kept
        return
    end
    local value = a .. " " .. b
    for _, part in ipairs(section.parts) do
        if part.kind == "joint" and part.name == joint and BodyParts.getProp(part, "connect") then
            BodyParts.setProp(part, "connect", value)
            return
        end
    end
    if BodyParts.isClassic("joint", joint) then
        BodyParts.addPart(section, newPart("joint", joint, { { "connect", value } }))
    else
        BodyParts.setProp(BodyParts.part(section, "joint", joint, true)  , "connect", value)
    end
end

function BodyParts.setLink(section, joint, parent, child)
    joint, parent, child = joint:lower(), parent:lower(), child:lower()
    local ok, why, unchanged = BodyParts.linkCheck(section, joint, parent, child)
    if not ok then return false, why end
    if not unchanged then writeLink(section, joint, parent, child) end
    return true, nil
end

local function surfaceDistance(section, name, d)
    local s = BodyParts.vector(section, "body", name, "sides") or { 0.1, 0.1, 0.1 }
    local r = BodyParts.vector(section, "body", name, "rot")
    local l = turned(r) and Mat3.apply(Mat3.transpose(BodyParts.rotMatrix(r  )), d) or d
    return MGE.Contact.exitDistance(BodyParts.shape(section, name) or "box", s, l)
end

function BodyParts.alignPoint(section, joint, where, edge)
    local link = BodyParts.linkOf(nil, joint, section)
    if not link then return nil, joint .. " links no bodies" end
    local A, B = BodyParts.placed(section, link[1]), BodyParts.placed(section, link[2])
    if not A or not B then return nil, joint .. ": no body " .. (A and link[2] or link[1]) end
    local point = MGE.Contact.linePoint(A, B, where,
        edge and function(i, d) return surfaceDistance(section, link[i], d) end or nil)
    if not point then return nil, joint .. ": its bodies share a center" end
    return point, nil
end

function BodyParts.alignJoints(section, joints, where, edge, mirror)
    local targets, names, problems = {}, {}, {}
    for _, n in ipairs(BodyParts.withTwins(joints, mirror, section, "joint")) do
        local K, why = BodyParts.alignPoint(section, n, where, edge)
        if K then
            targets[n], names[#names + 1] = K, n
        else
            problems[#problems + 1] = tostring(why)
        end
    end
    if #names > 0 then BodyParts.transformJoints(section, names, function(p, name) return targets[name] or p end) end
    return problems
end

local function sortedKeys(set)
    local out = {}
    for k in pairs(set) do out[#out + 1] = k end
    table.sort(out)
    return out
end

function BodyParts.removePlan(section, bodies, joints)
    local goneB, goneJ = {}, {}
    for _, n in ipairs(bodies) do
        n = n:lower()
        if BodyParts.isClassic("body", n) then return nil, n .. " is a classic body (Reset puts it back)" end
        goneB[n] = true
    end
    for _, n in ipairs(joints) do
        n = n:lower()
        if BodyParts.isClassic("joint", n) then return nil, n .. " is a classic joint (Reset puts it back)" end
        goneJ[n] = true
    end
    local links = linksOf(section)
    local before, held = reachable(links), anchored(links)
    while true do
        for _, l in ipairs(links) do
            if goneB[l.a] or goneB[l.b] then
                if l.classic then
                    return nil, "the classic joint " .. l.joint .. " holds " .. (goneB[l.a] and l.a or l.b) ..
                        ": connect it to its classic bodies again first (Reset on it)"
                end
                goneJ[l.joint] = true
            end
        end
        local after = reachable(links, goneB, goneJ)
        local more = false
        for body in pairs(before) do
            if after[body] == nil and not goneB[body] and BodyParts.isClassic("body", body) then
                return nil, "that would cut " .. body .. " off the fighter"
            end
        end
        local still = anchored(links, goneB, goneJ)
        for body in pairs(held) do
            if still[body] == nil and not goneB[body] then goneB[body], more = true, true end
        end
        if not more then break end
    end
    return { bodies = sortedKeys(goneB), joints = sortedKeys(goneJ) }, nil
end

function BodyParts.removeParts(section, plan)
    local goneB, goneJ = {}, {}
    for _, n in ipairs(plan.bodies) do goneB[n] = true end
    for _, n in ipairs(plan.joints) do goneJ[n] = true end
    local kept = {}
    for _, part in ipairs(section.parts) do
        if not ((part.kind == "body" and goneB[part.name]) or (part.kind == "joint" and goneJ[part.name])) then
            kept[#kept + 1] = part
        end
    end
    section.parts = kept
    dropUnusedMarkers(section)
end

function BodyParts.rename(section, kind, old, new)
    old, new = old:lower(), tostring(new or ""):lower()
    if BodyParts.isClassic(kind, old) then return false, "classic parts keep their names" end
    if not BodyParts.part(section, kind, old) then return false, "no " .. kind .. " " .. old end
    if new == old then return true, nil end
    local ok, why = BodyParts.checkName(section, new)
    if not ok then return false, why end
    for _, part in ipairs(section.parts) do
        if part.kind == kind and part.name == old then
            part.name = new
            part.header = (part.header or INDENT):match("^(%s*)") .. kind .. " " .. new
        elseif kind == "body" and part.kind == "joint" then
            local a, b = tostring(BodyParts.getProp(part, "connect") or ""):match("^(%S+)%s+(%S+)")
            if a and (a:lower() == old or b:lower() == old) then
                BodyParts.setProp(part, "connect", (a:lower() == old and new or a) .. " " .. (b:lower() == old and new or b))
            end
        end
    end
    return true, nil
end

return BodyParts
