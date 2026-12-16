-- A joint's helper (Joints panel, "#mge helper" in the data) holds hinges the game can't hold at its objects' angles
-- (utils/joint_poses.lua: a dynamic object takes the axis line in its own frame, a static one as a world direction).
-- The joint stays one joint in the data. Only the written file has the help, and only while the angle needs it: a
-- small dynamic ball in one end's middle, posed like the other end, carries the hinge, and a lock joins it to that end
-- at its turn. Measured in game (tools/objjoint_probe.lua): holds at any angle, with motors and overlapping objects.
-- Reading a file folds it back in

local Mat3 = MGE.Mat3

local JointBalls = {}
MGE.JointBalls = JointBalls

local HELPER, BALL, LOCK = "#mge helper", "#mge ball", "#mge lock"
local AXIS = "#mge axis" -- a joint's own axis line, where the file has another
local MASS_SHARE = 1 / 3 -- of the object's mass, so the two weigh the same together (as measured)
local DEFAULT_MASS = 0.1
local RADIUS = 0.05 -- at most; smaller in thin objects
local SAME = 0.01 -- unit vectors closer than this (about half a degree) agree

---@param entry { raw: string? }
---@param marker string
---@return string? rest nil: another line
local function after(entry, marker)
    local raw = entry.raw
    if not raw or raw:sub(1, #marker) ~= marker then return nil end
    return raw:sub(#marker + 1):match("^%s*(.-)%s*$")
end

---@param obj { lines: table[]? }
---@param marker string
---@return string? rest
local function marked(obj, marker)
    for _, entry in ipairs(obj.lines or {}) do
        local rest = after(entry, marker)
        if rest then return rest end
    end
    return nil
end

---@param joint FileParserEnvObjJoint
---@return boolean its helper is on
function JointBalls.helper(joint) return marked(joint, HELPER) ~= nil end

---Turns a joint's helper on or off. joint.lines is replaced, not changed (History shares it)
---@param joint FileParserEnvObjJoint
---@param on boolean
---@return boolean changed
function JointBalls.setHelper(joint, on)
    if JointBalls.helper(joint) == on then return false end
    local lines = {}
    for _, entry in ipairs(joint.lines or {}) do
        if not after(entry, HELPER) then lines[#lines + 1] = entry end
    end
    if on then lines[#lines + 1] = { raw = HELPER } end
    joint.lines = lines
    return true
end

---@param joint FileParserEnvObjJoint
---@return boolean the game locks it (no pos, no room to turn): it holds at any angle
local function isLock(joint)
    local range = MGE.FileHandler.numbers(joint.props.range)
    return joint.props.pos == nil or (range[1] or 0) == (range[2] or 0)
end

---Why a helper can't do anything for a joint, nil when it can
---@param joint FileParserEnvObjJoint
---@param aStatic boolean its first object is static
---@param bStatic boolean
---@return string?
function JointBalls.offReason(joint, aStatic, bStatic)
    if isLock(joint) then return "Locks hold at any angle." end
    if aStatic and bStatic then return "Two static objects don't move." end
    return nil
end

---The end a ball stands in for: the dynamic one, of two the second
---@param aStatic boolean
---@param bStatic boolean
---@return integer? nil: both static
function JointBalls.ballEnd(aStatic, bStatic)
    if not bStatic then return 2 end
    return not aStatic and 1 or nil
end

---@param obj FileParserEnvObj
---@param static boolean
---@return number[][]
local function frameOf(obj, static)
    return static and Mat3.IDENTITY or Mat3.fromRotLine(MGE.FileHandler.numbers(obj.props.rot))
end

---The line two frames agree about: R_a u = R_b u, what they turn about against each other
---@param Ra number[][]
---@param Rb number[][]
---@return number[]
function JointBalls.sharedAxis(Ra, Rb)
    local m = Mat3.mul(Mat3.transpose(Ra), Rb)
    local v = { m[3][2] - m[2][3], m[1][3] - m[3][1], m[2][1] - m[1][2] }
    local l = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
    if l < 1e-3 then -- (nearly) a half turn, or none: the longest column of m + 1
        local best = 0
        for k = 1, 3 do
            local c = { m[1][k] + (k == 1 and 1 or 0), m[2][k] + (k == 2 and 1 or 0), m[3][k] + (k == 3 and 1 or 0) }
            local n = math.sqrt(c[1] ^ 2 + c[2] ^ 2 + c[3] ^ 2)
            if n > best then v, best = c, n end
        end
        l = best
    end
    return { v[1] / l, v[2] / l, v[3] / l }
end

---@param Ra number[][]
---@param Rb number[][]
---@return boolean the same pose (to about half a degree), however the rot lines spell it
local function samePose(Ra, Rb)
    for k = 1, 3 do
        if (Ra[1][k] - Rb[1][k]) ^ 2 + (Ra[2][k] - Rb[2][k]) ^ 2 + (Ra[3][k] - Rb[3][k]) ^ 2 >= SAME ^ 2 then
            return false
        end
    end
    return true
end

---@param obj FileParserEnvObj
---@return number
local function radiusIn(obj)
    local s = MGE.FileHandler.numbers(obj.props.sides)
    local shape = MGE.Shape and MGE.Shape.word(obj.props.shape) or "box"
    local half = shape == "box" and math.min(s[1] or 1, s[2] or 1, s[3] or 1) / 2 or s[1] or 1
    return math.max(math.min(RADIUS, math.abs(half) * 0.8), 0.01)
end

---@class JointBallPlan
---@field balls { obj: FileParserEnvObj, frame: number[][], rot: string, id: integer, lockId: integer }[]
---@field of table<FileParserEnvObjJoint, table> the ball that stands in, by joint
---@field ends table<FileParserEnvObjJoint, integer> the end (1, 2) it stands in for
---@field axis table<FileParserEnvObjJoint, string> the written axis line of joints whose ball stands in for the first of
---two dynamic ends: in the second's frame, so the hinge keeps its line in the world
---@field short FileParserEnvObjJoint[] joints whose helper has no object or joint id left

---@class JointBallSpot one ball: in obj, posed like frame
---@field obj FileParserEnvObj
---@field frame number[][]
---@field rot string
---@field ball table?

---Moves joints to spots they can share while that needs fewer balls, starting from their first spots: a hub joined to
---wheels posed alike takes one ball, not one per wheel (tools/ballend_probe.lua: it holds as well)
---@param needs { spots: JointBallSpot[] }[]
---@param spots JointBallSpot[]
---@return table<table, integer> the spot taken, by need
local function choose(needs, spots)
    local choice = {}
    for _, need in ipairs(needs) do choice[need] = 1 end
    local function count()
        local used, n = {}, 0
        for _, need in ipairs(needs) do
            local spot = need.spots[choice[need]]
            if not used[spot] then used[spot], n = true, n + 1 end
        end
        return n
    end
    local best, better = count(), true
    while better do
        better = false
        for _, spot in ipairs(spots) do
            local moved = {}
            for _, need in ipairs(needs) do
                for i, s in ipairs(need.spots) do
                    if s == spot and choice[need] ~= i then moved[need], choice[need] = choice[need], i end
                end
            end
            if next(moved) then
                local n = count()
                if n < best then
                    best, better = n, true
                else
                    for need, i in pairs(moved) do choice[need] = i end
                end
            end
        end
    end
    return choice
end

---The balls the joints with a helper need now. Ids from the top: new objects and joints take the lowest
---@param parsed FileParserResult
---@return JointBallPlan? nil: no helper on
function JointBalls.plan(parsed)
    local byId, any = nil, false
    for _, joint in ipairs(parsed.env_obj_joint or {}) do any = any or JointBalls.helper(joint) end
    if not any then return nil end
    byId = {}
    for _, obj in ipairs(parsed.env_obj or {}) do byId[obj.id] = obj end
    local usedJoints = {}
    for _, joint in ipairs(parsed.env_obj_joint) do usedJoints[joint.id] = true end
    local isStatic, fmt = MGE.ModData.isStatic, MGE.FileHandler.formatNumbers
    local spots, needs = {}, {}
    local function spotFor(obj, frame, rot) -- one per object and pose
        for _, spot in ipairs(spots) do
            if spot.obj == obj and samePose(spot.frame, frame) then return spot end
        end
        spots[#spots + 1] = { obj = obj, frame = frame, rot = rot }
        return spots[#spots]
    end
    for _, joint in ipairs(parsed.env_obj_joint) do
        local A, B = byId[joint.obj1], byId[joint.obj2]
        local which = A and B and A ~= B and JointBalls.helper(joint) and not isLock(joint)
            and JointBalls.ballEnd(isStatic(A, true), isStatic(B, true))
        local obj, other = which == 1 and A or B, which == 1 and B or A
        local a = which and MGE.FileHandler.numbers(joint.props.axis or "1 0 0") or {} -- no line: about x
        local l = math.sqrt((a[1] or 0) ^ 2 + (a[2] or 0) ^ 2 + (a[3] or 0) ^ 2)
        if which and l > 1e-6 then
            local static = isStatic(other, true)
            local Ro, R = frameOf(other, static), frameOf(obj, false)
            local line = { a[1] / l, (a[2] or 0) / l, (a[3] or 0) / l }
            local own = Mat3.apply(Mat3.transpose(R), Mat3.apply(Ro, line))
            if (own[1] - line[1]) ^ 2 + (own[2] - line[2]) ^ 2 + (own[3] - line[3]) ^ 2 >= SAME ^ 2 then
                -- the line as the other end reads it; of two dynamic ends the ball can stand in for the first too,
                -- posed like the second, the line then in the second's frame
                local need = { joint = joint, ends = { which },
                    spots = { spotFor(obj, Ro, static and "0 0 0" or other.props.rot or "0 0 0") } }
                if not static then
                    need.ends[2], need.spots[2] = 3 - which, spotFor(other, R, obj.props.rot or "0 0 0")
                    need.axis = fmt(own[1] * l, own[2] * l, own[3] * l)
                end
                needs[#needs + 1] = need
            end
        end
    end
    local choice = choose(needs, spots)
    local nextObj, nextJoint = MGE.MAX_NONSTATIC_OBJECTS, MGE.MAX_ENV_JOINTS
    local plan = { balls = {}, of = {}, ends = {}, axis = {}, short = {} }
    for _, need in ipairs(needs) do
        local spot = need.spots[choice[need]]
        if not spot.ball then
            while nextObj > 0 and byId[nextObj] do nextObj = nextObj - 1 end
            while nextJoint > 0 and usedJoints[nextJoint] do nextJoint = nextJoint - 1 end
            if nextObj > 0 and nextJoint > 0 then
                spot.ball = { obj = spot.obj, frame = spot.frame, rot = spot.rot, id = nextObj, lockId = nextJoint }
                plan.balls[#plan.balls + 1] = spot.ball
                nextObj, nextJoint = nextObj - 1, nextJoint - 1
            end
        end
        if spot.ball then
            plan.of[need.joint], plan.ends[need.joint] = spot.ball, need.ends[choice[need]]
            if choice[need] == 2 then plan.axis[need.joint] = need.axis end
        else
            plan.short[#plan.short + 1] = need.joint
        end
    end
    return plan
end

---@return integer balls the data's helpers use now: each takes a dynamic object id and a joint id
function JointBalls.count()
    local plan = JointBalls.plan(MGE.ModData.parsed)
    return plan and #plan.balls or 0
end

---The ids the data's helpers use now, each with the joints whose helper took it
---@return table<integer, integer[]> objects by object id
---@return table<integer, integer[]> joints by joint id (the balls' locks)
function JointBalls.reserved()
    local objects, joints = {}, {}
    local plan = JointBalls.plan(MGE.ModData.parsed)
    for joint, ball in pairs(plan and plan.of or {}) do
        objects[ball.id] = objects[ball.id] or {}
        table.insert(objects[ball.id], joint.id)
        joints[ball.lockId] = objects[ball.id]
    end
    for _, list in pairs(objects) do table.sort(list) end
    return objects, joints
end

---The mod as the game gets it, with the balls. The data isn't changed; without balls it is returned as it is
---@param parsed FileParserResult
---@return FileParserResult
function JointBalls.expand(parsed)
    if parsed.withBalls then return parsed end
    local plan = JointBalls.plan(parsed)
    if not plan or not plan.balls[1] then return parsed end
    local FH, copy = MGE.FileHandler, MGE.ModData.copy
    local out = copy(parsed)
    out.withBalls, out.env_obj, out.env_obj_joint = true, {}, {}
    local count = {}
    for _, ball in ipairs(plan.balls) do count[ball.obj] = (count[ball.obj] or 0) + 1 end
    for _, obj in ipairs(parsed.env_obj) do
        if count[obj] then
            local lighter = copy(obj)
            lighter.props = copy(obj.props)
            local mass = tonumber(obj.props.mass) or DEFAULT_MASS
            lighter.props.mass = FH.formatNumber(mass / (1 + count[obj] * MASS_SHARE / (1 - MASS_SHARE)))
            obj = lighter
        end
        out.env_obj[#out.env_obj + 1] = obj
    end
    for _, joint in ipairs(parsed.env_obj_joint) do
        local ball = plan.of[joint]
        if ball then
            local moved = copy(joint)
            if plan.ends[joint] == 1 then moved.obj1 = ball.id else moved.obj2 = ball.id end
            local axis = plan.axis[joint]
            if axis then
                -- after the helper's line: a file read back is written the same again
                local mark, at = { raw = AXIS .. " " .. (joint.props.axis or "-") }, nil
                moved.props, moved.lines = copy(joint.props), {}
                for _, entry in ipairs(joint.lines or {}) do
                    moved.lines[#moved.lines + 1] = entry
                    if not at and after(entry, HELPER) then at = #moved.lines + 1 end
                end
                table.insert(moved.lines, at or #moved.lines + 1, mark)
                moved.props.axis = axis
            end
            joint = moved
        end
        out.env_obj_joint[#out.env_obj_joint + 1] = joint
    end
    for _, ball in ipairs(plan.balls) do
        local p = ball.obj.props
        local r = FH.formatNumber(radiusIn(ball.obj))
        local color = FH.numbers(p.color)
        local mass = tonumber(p.mass) or DEFAULT_MASS
        local rest = mass / (1 + count[ball.obj] * MASS_SHARE / (1 - MASS_SHARE))
        out.env_obj[#out.env_obj + 1] = { kind = "env_obj", id = ball.id,
            lines = { { raw = BALL .. " " .. (p.mass or "-") } }, -- its mass, to read back as it was
            props = { shape = "sphere", pos = p.pos, rot = ball.rot, sides = r .. " " .. r .. " " .. r,
                color = FH.formatNumbers(color[1] or 1, color[2] or 1, color[3] or 1, 0), flag = p.flag or "0",
                mass = FH.formatNumber(rest * MASS_SHARE / (1 - MASS_SHARE)), bounce = p.bounce, friction = p.friction,
                hardness = p.hardness } }
        local u = JointBalls.sharedAxis(ball.frame, frameOf(ball.obj, false))
        out.env_obj_joint[#out.env_obj_joint + 1] = { kind = "env_obj_joint", id = ball.lockId, obj1 = ball.obj.id,
            obj2 = ball.id, lines = { { raw = LOCK } },
            props = { pos = p.pos, axis = FH.formatNumbers(u[1], u[2], u[3]), range = "0 0", visible = "0" } }
    end
    table.sort(out.env_obj, function(a, b) return a.id < b.id end)
    table.sort(out.env_obj_joint, function(a, b) return (a.id or 0) < (b.id or 0) end)
    return out
end

---Folds a read file's balls back into their joints, in place
---@param parsed FileParserResult
function JointBalls.restore(parsed)
    local balls, owner = {}, {}
    for _, obj in ipairs(parsed.env_obj) do
        local mass = marked(obj, BALL)
        if mass then balls[obj.id] = mass end
    end
    if not next(balls) then return end
    for _, joint in ipairs(parsed.env_obj_joint) do -- by the lock: another tool may have renumbered the objects
        if marked(joint, LOCK) then
            if balls[joint.obj2] then
                owner[joint.obj2] = joint.obj1
            elseif balls[joint.obj1] then
                owner[joint.obj1] = joint.obj2
            end
        end
    end
    local objects, joints, mass = {}, {}, {}
    for id, obj in pairs(owner) do mass[obj] = balls[id] end
    for _, obj in ipairs(parsed.env_obj) do
        if not owner[obj.id] then
            objects[#objects + 1] = obj
            if mass[obj.id] then obj.props.mass = mass[obj.id] ~= "-" and mass[obj.id] or nil end
        end
    end
    for _, joint in ipairs(parsed.env_obj_joint) do
        local isLock = marked(joint, LOCK) and (owner[joint.obj1] or owner[joint.obj2])
        if not isLock then
            joint.obj1, joint.obj2 = owner[joint.obj1] or joint.obj1, owner[joint.obj2] or joint.obj2
            local axis = marked(joint, AXIS)
            if axis then -- its own line back ("-": none; the file's axis line keeps its place for the next write)
                local lines = {}
                for _, entry in ipairs(joint.lines) do
                    if not after(entry, AXIS) then lines[#lines + 1] = entry end
                end
                joint.lines, joint.props.axis = lines, axis ~= "-" and axis or nil
            end
            joints[#joints + 1] = joint
        end
    end
    parsed.env_obj, parsed.env_obj_joint = objects, joints
end

return JointBalls
