-- Import on the Parts tab: an object asset becomes a fighter's extra limbs (docs/players-parts.md), hung on one of
-- its parts ("connect") or loose, with a cut-off hand or foot as its main object ("cut"). Data only: the asset and
-- the player's section in, the section changed. The asset keeps its directions in the player frame (fighters face -y)

local BodyParts = MGE.BodyParts
local Mat3 = MGE.Mat3

---@class PartImport
local PartImport = {
    -- for asset joints without a motor of their own
    strength = 0.2,
    velocity = 80,
}
MGE.PartImport = PartImport

local MIN_MASS = 0.00025 -- the lightest classic part (a butt); the game warns below it
local BESIDE = 0.4 -- a loose import stands this far beside the fighter
local LOCKED = { range = "0 0", strength = 5, velocity = 0, radius = 0.05 }

---@class PartImportObject
---@field id integer the asset's
---@field shape string "box", "sphere" or "cylinder"
---@field pos number[]
---@field rot number[]
---@field sides number[]
---@field props table<string, string>

---@class PartImportJoint
---@field a integer
---@field b integer
---@field pos number[]
---@field axis number[]? nil: locked
---@field range string
---@field strength number
---@field velocity number

---@class PartImportAsset
---@field name string
---@field objects PartImportObject[]
---@field joints PartImportJoint[] no pair twice, no locked joint between objects already locked together
---@field static integer static objects
---@field main integer the default main object's id: the biggest

---@param text string?
---@param default number[]
---@return number[]
local function vector(text, default)
    local v = MGE.FileHandler.numbers(text)
    return { v[1] or default[1], v[2] or default[2], v[3] or default[3] }
end

---@param shape string
---@param s number[]
---@return number
local function volume(shape, s)
    local x, y, z = math.abs(s[1]), math.abs(s[2]), math.abs(s[3])
    if shape == "sphere" then return 4 / 3 * math.pi * x ^ 3 end
    if shape == "cylinder" then return math.pi * x ^ 2 * (y + 4 / 3 * x) end
    return x * y * z
end

---@param a PartImportObject
---@param b PartImportObject
---@return number[]
local function middle(a, b)
    return { (a.pos[1] + b.pos[1]) / 2, (a.pos[2] + b.pos[2]) / 2, (a.pos[3] + b.pos[3]) / 2 }
end

---@param o PartImportObject
---@return boolean
local function isStatic(o) return bit.band(tonumber(o.props.flag) or 0, MGE.FLAGS.STATIC) ~= 0 end

---An asset's objects and joints, read once
---@param parsed FileParserResult
---@param name string
---@return PartImportAsset
function PartImport.read(parsed, name)
    local asset = { name = name, objects = {}, joints = {}, static = 0, main = 0 }
    local byId, group, biggest = {}, {}, -1
    for _, obj in ipairs(parsed.env_obj) do
        local p = obj.props
        local shape = MGE.Shape.word(p.shape) or "box"
        local o = { id = obj.id, shape = shape, pos = vector(p.pos, { 0, 0, 0 }), rot = vector(p.rot, { 0, 0, 0 }),
            sides = vector(p.sides, { 0.5, 0.5, 0.5 }), props = p }
        asset.objects[#asset.objects + 1], byId[obj.id], group[obj.id] = o, o, obj.id
        if bit.band(tonumber(p.flag) or 0, MGE.FLAGS.STATIC) ~= 0 then asset.static = asset.static + 1 end
        local v = volume(shape, o.sides)
        if v > biggest then asset.main, biggest = obj.id, v end
    end
    local pairsSeen = {}
    for _, joint in ipairs(parsed.env_obj_joint) do
        local a, b = byId[joint.obj1], byId[joint.obj2]
        local key = a and b and math.min(a.id, b.id) .. " " .. math.max(a.id, b.id)
        if key and a ~= b and not pairsSeen[key] then
            local p = joint.props
            -- dynamic objects' joints have their axis in the object's frame, parts' in the fighter's
            -- (with a helper the end without the ball says which way)
            local Balls = MGE.JointBalls
            local ball = Balls and Balls.helper(joint) and Balls.ballEnd(isStatic(a), isStatic(b))
            local from = ball == 1 and b or a
            local axis = Mat3.apply(BodyParts.rotMatrix(from.rot), vector(p.axis, { 0, 0, 0 }))
            local range = MGE.FileHandler.numbers(p.range)
            -- the game locks a joint without a pos, an axis or room to turn
            local free = p.pos ~= nil and (axis[1] ~= 0 or axis[2] ~= 0 or axis[3] ~= 0)
                and (range[1] or 0) ~= (range[2] or 0)
            if free or group[a.id] ~= group[b.id] then
                pairsSeen[key] = true
                local strength = tonumber(p.strength) or 0
                asset.joints[#asset.joints + 1] = { a = a.id, b = b.id, axis = free and axis or nil,
                    pos = vector(p.pos, middle(a, b)),
                    range = free and (range[1] .. " " .. range[2]) or LOCKED.range,
                    strength = strength > 0 and strength or nil,
                    velocity = strength > 0 and (tonumber(p.velocity) or 0) or nil }
                if not free then
                    local from, to = group[b.id], group[a.id]
                    for id, g in pairs(group) do if g == from then group[id] = to end end
                end
            end
        end
    end
    return asset
end

---The joints from the main object outward: parent before child, then the ones closing a loop. Objects the main one
---doesn't reach get a locked joint to it (the game drops parts that hang on nothing)
---@param asset PartImportAsset
---@param main integer
---@return { joint: PartImportJoint, parent: integer, child: integer }[]
local function tree(asset, main)
    local out, reached, used = {}, { [main] = true }, {}
    local byId = {}
    for _, o in ipairs(asset.objects) do byId[o.id] = o end
    local function spread(queue)
        while queue[1] do
            local id = table.remove(queue, 1)
            for _, j in ipairs(asset.joints) do
                local other = j.a == id and j.b or j.b == id and j.a or nil
                if other and not used[j] and not reached[other] then
                    out[#out + 1], used[j], reached[other] = { joint = j, parent = id, child = other }, true, true
                    queue[#queue + 1] = other
                end
            end
        end
    end
    spread({ main })
    for _, o in ipairs(asset.objects) do
        if not reached[o.id] then
            out[#out + 1] = { parent = main, child = o.id, joint = { a = main, b = o.id, range = LOCKED.range,
                pos = middle(byId[main], o) } }
            reached[o.id] = true
            spread({ o.id })
        end
    end
    for _, j in ipairs(asset.joints) do
        if not used[j] then out[#out + 1] = { joint = j, parent = j.a, child = j.b } end
    end
    return out
end

---@class PartImportOptions
---@field mode "connect"|"cut"
---@field part string the part it hangs on, or the hand / foot that becomes the main object
---@field main integer the main object's id
---@field strength number
---@field velocity number

---What an import takes of the fighter's extra limbs, and why it can't be done
---@param section BodySection
---@param asset PartImportAsset
---@param opts PartImportOptions
---@return integer bodies
---@return integer joints
---@return string? why not
function PartImport.needs(section, asset, opts)
    -- cut: the main object is the part itself, but its copy takes one
    local bodies, joints = #asset.objects, #tree(asset, opts.main) + (opts.mode == "connect" and 1 or 0)
    if bodies == 0 then return 0, 0, "The asset has no objects" end
    if asset.static > 0 then
        return bodies, joints, "Static objects can't become parts: " .. asset.static .. " in this asset"
    end
    if opts.mode == "cut" then
        local plan, why = BodyParts.cutPlan(section, opts.part)
        if not plan then return bodies, joints, why end
        if plan.copy then return bodies, joints, opts.part .. " is cut off already" end
    end
    local max = BodyParts.MAX_EXTRA
    for _, n in ipairs({ { "bodies", bodies, "body" }, { "joints", joints, "joint" } }) do
        local free = max - #BodyParts.extraNames(section, n[3])
        if n[2] > free then
            return bodies, joints, ("Needs %d extra %s, the fighter has room for %d"):format(n[2], n[1], free)
        end
    end
    return bodies, joints, nil
end

---@param o PartImportObject
---@param p number[]
---@return boolean
local function inside(o, p)
    local l = Mat3.apply(Mat3.transpose(BodyParts.rotMatrix(o.rot)),
        { p[1] - o.pos[1], p[2] - o.pos[2], p[3] - o.pos[3] })
    local s = o.sides
    if o.shape == "sphere" then return l[1] ^ 2 + l[2] ^ 2 + l[3] ^ 2 < s[1] ^ 2 end
    if o.shape == "cylinder" then
        local z = math.max(0, math.abs(l[3]) - s[2] / 2)
        return l[1] ^ 2 + l[2] ^ 2 + z ^ 2 < s[1] ^ 2
    end
    return math.abs(l[1]) < s[1] / 2 and math.abs(l[2]) < s[2] / 2 and math.abs(l[3]) < s[3] / 2
end

---A turning joint's pos slid along its axis out of the objects (the same hinge), so its ball can be clicked
---@param asset PartImportAsset
---@param joint PartImportJoint
---@return number[]
local function visiblePos(asset, joint)
    local a, p = joint.axis, joint.pos
    if not a then return p end
    local l = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2)
    for step = 0, 200 do
        for _, side in ipairs({ 1, -1 }) do
            local t = step * 0.01 * side / l
            local q = { p[1] + a[1] * t, p[2] + a[2] * t, p[3] + a[3] * t }
            local hidden = false
            for _, o in ipairs(asset.objects) do hidden = hidden or inside(o, q) end
            if not hidden then
                if step == 0 then return p end
                t = t + 0.03 * side / l
                return { p[1] + a[1] * t, p[2] + a[2] * t, p[3] + a[3] * t }
            end
        end
    end
    return p
end

---A box around shapes in the player frame
---@param shapes { pos: number[], rot: number[], sides: number[], shape: string }[]
---@return number[] min
---@return number[] max
local function bounds(shapes)
    local min, max = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    for _, o in ipairs(shapes) do
        local axes = Mat3.transpose(BodyParts.rotMatrix(o.rot))
        for k = 1, 3 do
            local e = MGE.Shape.halfAlong(o.sides[1], o.sides[2], o.sides[3] or 0, o.shape, axes, Mat3.IDENTITY[k])
            min[k], max[k] = math.min(min[k], o.pos[k] - e), math.max(max[k], o.pos[k] + e)
        end
    end
    return min, max
end

---How far the asset moves: loose ones beside the fighter (the cut part's side) on its ground, hung ones with the main
---object against the part, outward
---@param section BodySection
---@param asset PartImportAsset
---@param opts PartImportOptions
---@param main PartImportObject
---@return number[] shift
---@return number[]? jointPos where it hangs
local function placement(section, asset, opts, main)
    if opts.mode == "connect" then
        local P, d = BodyParts.placed(section, opts.part) --[[@as number[] ]], BodyParts.outward(section, opts.part)
        local r = BodyParts.surfaceDistance(section, opts.part, d)
        local back = Mat3.apply(Mat3.transpose(BodyParts.rotMatrix(main.rot)), { -d[1], -d[2], -d[3] })
        local far = r + MGE.Contact.exitDistance(main.shape, main.sides, back)
        local shift, at = {}, {}
        for k = 1, 3 do shift[k], at[k] = P[k] + d[k] * far - main.pos[k], P[k] + d[k] * r end
        return shift, at
    end
    local own = {}
    for body in pairs(BodyParts.attachedBodies(section)) do
        own[#own + 1] = { pos = BodyParts.placed(section, body), shape = BodyParts.shape(section, body) or "box",
            rot = BodyParts.vector(section, "body", body, "rot") or { 0, 0, 0 },
            sides = BodyParts.vector(section, "body", body, "sides") or { 0.1, 0.1, 0.1 } }
    end
    local fMin, fMax = bounds(own)
    local aMin, aMax = bounds(asset.objects)
    local right = opts.part:match("^r_") ~= nil -- the fighter's right is at low x
    local groin = BodyParts.placed(section, "groin") --[[@as number[] ]]
    return { right and fMin[1] - BESIDE - aMax[1] or fMax[1] + BESIDE - aMin[1],
        groin[2] - (aMin[2] + aMax[2]) / 2, fMin[3] - aMin[3] }, nil
end

---Free names: the asset's, numbered
---@param section BodySection
---@param name string
---@return fun(kind: string): string
local function namer(section, name)
    local base = name:lower():gsub("%.tbm$", ""):gsub("[^%w_%-]", "_"):gsub("^[lr]_", ""):sub(1, 20)
    if base == "" then base = "part" end
    local n = { body = 0, joint = 0 }
    return function(kind)
        local text
        repeat
            n[kind] = n[kind] + 1
            text = base .. (kind == "joint" and "_j" or "_") .. n[kind]
        until BodyParts.checkName(section, text)
        return text
    end
end

---@param o PartImportObject
---@return table<string, string> its body lines
---@return boolean light its mass was raised to the lightest the physics takes
local function bodyLines(o)
    local p, FH = o.props, MGE.FileHandler
    local mass, light = tonumber(p.mass), false
    if mass and mass < MIN_MASS then mass, light = MIN_MASS, true end
    local density = mass and mass / math.max(volume(o.shape, o.sides), 1e-9) or 0.25
    local c = FH.numbers(p.color)
    local hardness = tonumber(p.hardness) or 0
    return { shape = o.shape, sides = FH.formatNumbers(o.sides[1], o.sides[2], o.sides[3]),
        rot = FH.formatNumbers(o.rot[1], o.rot[2], o.rot[3]), density = FH.formatNumber(math.max(density, 0.0001)),
        color = FH.formatNumbers(c[1] or 1, c[2] or 1, c[3] or 1), material = "flesh",
        flag = tostring(bit.band(tonumber(p.flag) or 0, 2 + 4 + 16 + 32)), -- shield, weapon, no grip, no DQ
        hardness = FH.formatNumber(hardness > 0 and hardness or 1), friction = p.friction or "0.3",
        bounce = p.bounce or "0.1", point_hit = "0", thrust = p.thrust }, light
end
local BODY_ORDER = { "shape", "sides", "pos", "rot", "density", "color", "material", "flag", "hardness", "friction",
    "bounce", "point_hit", "thrust" }

---Puts the asset on the fighter
---@param section BodySection changed
---@param asset PartImportAsset
---@param opts PartImportOptions
---@return string[]? bodies the asset's parts, the main one first; nil: nothing changed
---@return string|integer whyOrLight why not, or how many parts were too light and got heavier
function PartImport.add(section, asset, opts)
    local _, _, why = PartImport.needs(section, asset, opts)
    if why then return nil, why end
    local FH = MGE.FileHandler
    local main ---@type PartImportObject
    for _, o in ipairs(asset.objects) do if o.id == opts.main then main = o end end
    local shift, hangAt = placement(section, asset, opts, main)
    local function at(p) return { p[1] + shift[1], p[2] + shift[2], p[3] + shift[3] } end
    local links, newName = tree(asset, opts.main), namer(section, asset.name)
    local names, bodies, light = {}, {}, 0

    if opts.mode == "cut" then
        BodyParts.cutOff(section, opts.part)
        names[main.id] = opts.part
        bodies[1] = opts.part
    end
    local function addBody(o)
        local lines, raised = bodyLines(o)
        if raised then light = light + 1 end
        if names[o.id] then -- the cut part takes the main object's shape; a hand keeps its grip bit
            local part = BodyParts.part(section, "body", opts.part, true) --[[@as BodyPart]]
            lines.flag = tostring(tonumber(lines.flag) + (opts.part:match("_hand$") and 1 or 0))
            for _, key in ipairs(BODY_ORDER) do
                if lines[key] and key ~= "color" and key ~= "material" then BodyParts.setProp(part, key, lines[key]) end
            end
            return
        end
        local values, name = {}, newName("body")
        local pos = at(o.pos)
        lines.pos = FH.formatNumbers(pos[1], pos[2], pos[3])
        for _, key in ipairs(BODY_ORDER) do if lines[key] then values[#values + 1] = { key, lines[key] } end end
        BodyParts.addExtra(section, "body", name, values)
        names[o.id] = name
        bodies[#bodies + 1] = name
    end
    addBody(main)
    for _, o in ipairs(asset.objects) do if o ~= main then addBody(o) end end

    ---@param j PartImportJoint
    local function addJoint(parent, child, j, pos)
        local free = j.axis ~= nil
        local axis = j.axis or { 1, 0, 0 }
        BodyParts.addExtra(section, "joint", newName("joint"), {
            { "connect", parent .. " " .. child }, { "pos", FH.formatNumbers(pos[1], pos[2], pos[3]) },
            { "axis", FH.formatNumbers(axis[1], axis[2], axis[3]) },
            { "radius", tostring(free and 0.1 or LOCKED.radius) }, { "range", j.range },
            { "strength", FH.formatNumber(free and (j.strength or opts.strength) or LOCKED.strength) },
            { "velocity", FH.formatNumber(free and (j.velocity or opts.velocity) or LOCKED.velocity) },
            { "material", "flesh" }, { "flag", "0" }, { "dm_threshold", "-1" }, { "frac_threshold", "-1" },
            { "hardness", "1" }, { "point_hit", "0" }, { "point_dm", "0" }, { "friction", "0.3" }, { "bounce", "0.1" },
        })
    end
    if hangAt then addJoint(opts.part, names[main.id], { range = LOCKED.range }, hangAt) end
    for _, l in ipairs(links) do addJoint(names[l.parent], names[l.child], l.joint, at(visiblePos(asset, l.joint))) end
    -- last: a turned body's pos line counts about the joint it hangs from
    for _, o in ipairs(asset.objects) do BodyParts.setPlaced(section, names[o.id], at(o.pos)) end
    return bodies, light
end

return PartImport
