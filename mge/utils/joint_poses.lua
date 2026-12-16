-- Jointed objects at rest after a turn. The game takes a joint's axis line in a dynamic object's own frame and as a
-- world direction for a static one (tools/objjoint_probe.lua), so a turned dynamic object on a static one, or only one
-- of two, is pulled back into line when the fight starts. A box looks the same in 24 poses with its sides swapped, a
-- ball in any, a pill turned about its length: where one of those agrees with the joints, the object is written that
-- way. Else a hinge with its helper on is held by a ball (utils/joint_balls.lua), one without is pulled straight in the
-- fight, and a lock gets an axis both ends share

local Mat3 = MGE.Mat3
local ModData = MGE.ModData

local JointPoses = {}
MGE.JointPoses = JointPoses

local SAME = 0.01 -- unit vectors closer than this (about half a degree) agree
local MAX_TRIES = 20000

-- the 24 turns that map the axes onto each other, small ones first
local BOX_TURNS = {}
for _, p in ipairs({ { 1, 2, 3 }, { 2, 3, 1 }, { 3, 1, 2 }, { 1, 3, 2 }, { 3, 2, 1 }, { 2, 1, 3 } }) do
    for signs = 0, 7 do
        local m, product = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }, 1
        for i = 1, 3 do
            local s = math.floor(signs / 2 ^ (i - 1)) % 2 == 0 and 1 or -1
            m[p[i]][i], product = s, product * s
        end
        local even = (p[1] % 3 + 1) == p[2]
        if (product == 1) == even then BOX_TURNS[#BOX_TURNS + 1] = m end
    end
end

local function trace(m) return m[1][1] + m[2][2] + m[3][3] end
for i = 2, #BOX_TURNS do -- in order, equal ones as they are (table.sort wouldn't)
    local m, k = BOX_TURNS[i], i
    while k > 1 and trace(BOX_TURNS[k - 1]) < trace(m) do BOX_TURNS[k], k = BOX_TURNS[k - 1], k - 1 end
    BOX_TURNS[k] = m
end
JointPoses.BOX_TURNS = BOX_TURNS

---@param a number[]
---@param b number[]
---@return boolean
local function same(a, b)
    return (a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2 < SAME ^ 2
end

---@param R number[][]
---@return boolean
local function isUnturned(R) return same(R[1], { 1, 0, 0 }) and same(R[2], { 0, 1, 0 }) end

---@param obj FileParserEnvObj
---@return boolean its pose can be written another way: a plain shape nothing else measures by its own axes
local function isPlain(obj)
    local p = obj.props
    local thrust = MGE.FileHandler.numbers(p.thrust)
    if tonumber(p.use_model) == 1 or (thrust[5] or 0) ~= 0 then return false end
    return not (MGE.Events and MGE.Events.has and MGE.Events.has(obj))
end

---The poses an object looks the same in, its own first, then unturned
---@param obj FileParserEnvObj
---@param others number[][][] poses of other objects to try (a ball or pill can take them)
---@return { R: number[][], sides: number[]?, own: boolean? }[]
local function posesOf(obj, others)
    local O = MGE.Transforms.orientationOf(obj)
    local out = { { R = O, own = true } }
    if not isPlain(obj) then return out end
    local shape = MGE.Shape.word(obj.props.shape) or "box"
    if shape == "box" then
        local s = MGE.FileHandler.numbers(obj.props.sides)
        if #s < 3 then return out end
        for _, P in ipairs(BOX_TURNS) do
            local sides = {}
            for i = 1, 3 do
                for k = 1, 3 do if P[k][i] ~= 0 then sides[i] = s[k] end end
            end
            local pose = { R = Mat3.mul(O, P), sides = sides }
            table.insert(out, isUnturned(pose.R) and 2 or #out + 1, pose)
        end
        return out
    end
    local long = { O[1][3], O[2][3], O[3][3] }
    local tries = { Mat3.IDENTITY }
    for _, R in ipairs(others) do tries[#tries + 1] = R end
    for _, R in ipairs(tries) do
        local z = { R[1][3], R[2][3], R[3][3] }
        if shape == "sphere" or same(z, long) or same({ -z[1], -z[2], -z[3] }, long) then out[#out + 1] = { R = R } end
    end
    return out
end

---@class JointPoseLink
---@field joint FileParserEnvObjJoint
---@field locked boolean it can't turn: any axis will do
---@field world number[] unit: the axis as it should be in the world
---@field length number
---@field ends { obj: FileParserEnvObj, static: boolean, R: number[][] }[]

---The joints that touch the objects and have an axis
---@param set table<integer, boolean> object ids
---@return JointPoseLink[]
local function linksOf(set)
    local Joints, links = MGE.Joints, {}
    for _, joint in ipairs(ModData.parsed.env_obj_joint or {}) do
        local a, b = Joints.objectById(joint.obj1), Joints.objectById(joint.obj2)
        local v = Joints.axisOf(joint) or {}
        local length = math.sqrt((v[1] or 0) ^ 2 + (v[2] or 0) ^ 2 + (v[3] or 0) ^ 2)
        if a and b and (set[a.id] or set[b.id]) and length > 1e-6 then
            local ends = {}
            for i, obj in ipairs({ a, b }) do
                ends[i] = { obj = obj, static = ModData.isStatic(obj, true), R = MGE.Transforms.orientationOf(obj) }
            end
            -- a static end says where the axis is, else the end that wasn't turned, else the first
            local from = ends[1]
            if ends[1].static or ends[2].static then
                from = nil
            elseif set[a.id] and not set[b.id] then
                from = ends[2]
            end
            local line = { v[1] / length, (v[2] or 0) / length, (v[3] or 0) / length }
            links[#links + 1] = { joint = joint, length = length, ends = ends, locked = Joints.isLocked(joint),
                world = from and Mat3.apply(from.R, line) or line }
        end
    end
    return links
end

---The axis line an end wants for the joint's axis
---@param world number[]
---@param static boolean
---@param R number[][]
---@return number[]
local function lineFor(world, static, R) return static and world or Mat3.apply(Mat3.transpose(R), world) end

---@param link JointPoseLink
---@return boolean
local function agrees(link)
    local a, b = link.ends[1], link.ends[2]
    return same(lineFor(link.world, a.static, a.R), lineFor(link.world, b.static, b.R))
end

---@param objects FileParserEnvObj[]
---@return table<integer, boolean>
local function idsOf(objects)
    local set = {}
    for _, obj in ipairs(objects) do if obj.kind ~= "atmo" then set[obj.id] = true end end
    return set
end

---After the objects turned: where a disagreement can be undone by writing objects in another pose they look the same
---in, writes it (rot, sides and the joints' axis lines). Every joint of theirs, also ones that pulled before (a turn
---to 90 in two steps swaps the box's sides). No commit
---@param objects FileParserEnvObj[] the turned ones
---@return FileParserEnvObjJoint[] stuck joints whose helper has no object or joint left: they will pull
function JointPoses.settle(objects)
    local JointBalls = MGE.JointBalls
    local set = idsOf(objects)
    local touching, fresh, locks = {}, {}, {}
    for _, link in ipairs(linksOf(set)) do
        if link.locked then
            locks[#locks + 1] = link
        else
            if not agrees(link) then fresh[#fresh + 1] = link end
            for _, e in ipairs(link.ends) do
                if set[e.obj.id] and not e.static then
                    touching[e.obj] = touching[e.obj] or {}
                    table.insert(touching[e.obj], link)
                end
            end
        end
    end
    local failed, done = {}, {}
    for _, start in ipairs(fresh) do
        if not done[start] then
            -- the turned dynamic objects it reaches, nearest first, and the lines ends outside ask for
            local order, seen, line = {}, {}, {}
            for _, e in ipairs(start.ends) do
                if touching[e.obj] then order[#order + 1], seen[e.obj] = e.obj, true end
            end
            local i = 1
            while order[i] do
                for _, link in ipairs(touching[order[i]]) do
                    done[link] = true
                    for _, e in ipairs(link.ends) do
                        if touching[e.obj] then
                            if not seen[e.obj] then order[#order + 1], seen[e.obj] = e.obj, true end
                        else
                            line[link] = lineFor(link.world, e.static, e.R)
                        end
                    end
                end
                i = i + 1
            end
            local chosen, tries = {}, 0
            local function place(n)
                local obj = order[n]
                if not obj then return true end
                local others = {}
                for _, link in ipairs(touching[obj]) do
                    for _, e in ipairs(link.ends) do others[#others + 1] = chosen[e.obj] and chosen[e.obj].R or e.R end
                end
                for _, pose in ipairs(posesOf(obj, others)) do
                    tries = tries + 1
                    if tries > MAX_TRIES then return false end
                    local own, fits = {}, true
                    for _, link in ipairs(touching[obj]) do
                        local want = lineFor(link.world, false, pose.R)
                        if not line[link] then
                            line[link], own[#own + 1] = want, link
                        elseif not same(line[link], want) then
                            fits = false
                            break
                        end
                    end
                    chosen[obj] = pose
                    if fits and place(n + 1) then return true end
                    chosen[obj] = nil
                    for _, link in ipairs(own) do line[link] = nil end
                end
                return false
            end
            if place(1) then
                local fmt = MGE.FileHandler.formatNumbers
                for obj, pose in pairs(chosen) do
                    if not pose.own then
                        local r = Mat3.toRotLine(pose.R)
                        obj.props.rot = fmt(r[1], r[2], r[3])
                        if pose.sides then obj.props.sides = fmt(pose.sides[1], pose.sides[2], pose.sides[3]) end
                    end
                end
                for link, v in pairs(line) do
                    local k = link.length
                    link.joint.props.axis = fmt(v[1] * k, v[2] * k, v[3] * k)
                end
            else
                for _, link in ipairs(fresh) do -- this group's
                    if seen[link.ends[1].obj] or seen[link.ends[2].obj] then failed[#failed + 1] = link end
                end
            end
        end
    end
    -- what no pose fixes: a helper's ball holds it, else the game pulls it straight
    local plan, short = failed[1] and JointBalls.plan(ModData.parsed), {}
    for _, joint in ipairs(plan and plan.short or {}) do short[joint] = true end
    local stuck = {}
    for _, link in ipairs(failed) do
        if JointBalls.helper(link.joint) and short[link.joint] then stuck[#stuck + 1] = link.joint end
    end
    for _, link in ipairs(locks) do
        local a, b = link.ends[1], link.ends[2]
        local Ra = a.static and Mat3.IDENTITY or MGE.Transforms.orientationOf(a.obj)
        local Rb = b.static and Mat3.IDENTITY or MGE.Transforms.orientationOf(b.obj)
        local line = MGE.FileHandler.numbers(link.joint.props.axis)
        if not same(Mat3.apply(Ra, line), Mat3.apply(Rb, line)) then
            local u = JointBalls.sharedAxis(Ra, Rb)
            link.joint.props.axis = MGE.FileHandler.formatNumbers(u[1], u[2], u[3])
        end
    end
    return stuck
end

return JointPoses
