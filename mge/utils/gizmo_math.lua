local GizmoMath = {}
MGE.GizmoMath = GizmoMath

local V = MGE.Mat3.vec
local sub, add, scale, dot, length, cross, normalize = V.sub, V.add, V.scale, V.dot, V.length, V.cross, V.normalize
GizmoMath.sub, GizmoMath.add, GizmoMath.scale, GizmoMath.dot, GizmoMath.length = sub, add, scale, dot, length
GizmoMath.cross, GizmoMath.normalize = cross, normalize

GizmoMath.AXES = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }

local EDGE_ON_AXIS = math.cos(math.rad(10))
local EDGE_ON_PLANE = math.sin(math.rad(10))

GizmoMath.SHAPE = {
    tipRadius = 0.072,
    pickRadius = 0.08,
    planeOffset = 0.3,
    planeHalf = 0.11,
    planeThick = 0.03,
    ringRadius = 0.85,
    uniformOffset = 0.45,
}

function GizmoMath.moveHandles(center, size, viewDir)
    local S = GizmoMath.SHAPE
    local handles = {}
    for i, a in ipairs(GizmoMath.AXES) do
        table.insert(handles, { kind = "axis", index = i, dir = a, from = center, to = add(center, scale(a, size)),
            enabled = math.abs(dot(a, viewDir)) < EDGE_ON_AXIS })
    end
    for i, n in ipairs(GizmoMath.AXES) do
        local u, v = i % 3 + 1, (i + 1) % 3 + 1
        local c, half = { center[1], center[2], center[3] }, {}
        for _, k in ipairs({ u, v }) do c[k] = c[k] + S.planeOffset * size end
        for k = 1, 3 do half[k] = (k == i and S.planeThick or S.planeHalf) * size end
        table.insert(handles, { kind = "plane", index = i, normal = n, center = c, half = half,
            enabled = math.abs(dot(n, viewDir)) > EDGE_ON_PLANE })
    end
    return handles
end

function GizmoMath.closestOnLine(o, d, p, u)
    local w = sub(p, o)
    local b = dot(u, d)
    local denom = 1 - b * b
    if denom < 1e-9 then return nil end
    return (b * dot(d, w) - dot(u, w)) / denom
end

function GizmoMath.rayPlane(o, d, p, n)
    local dn = dot(d, n)
    if math.abs(dn) < 1e-9 then return nil end
    local t = dot(sub(p, o), n) / dn
    if t < 0 then return nil end
    return add(o, scale(d, t))
end

function GizmoMath.snap(value, step)
    return math.floor(value / step + 0.5) * step
end

function GizmoMath.dragStart(handle, center, o, d)
    if handle.kind == "axis" then return GizmoMath.closestOnLine(o, d, center, handle.dir) end
    return GizmoMath.rayPlane(o, d, center, handle.normal)
end

function GizmoMath.dragOffset(handle, center, grab, o, d, step)
    if handle.kind == "axis" then
        local s = GizmoMath.closestOnLine(o, d, center, handle.dir)
        if not s then return nil end
        local delta = s - grab
        if step then delta = GizmoMath.snap(delta, step) end
        return scale(handle.dir, delta)
    end
    local hit = GizmoMath.rayPlane(o, d, center, handle.normal)
    if not hit then return nil end
    local offset = sub(hit, grab)
    for k = 1, 3 do
        if k == handle.index then
            offset[k] = 0
        elseif step then
            offset[k] = GizmoMath.snap(offset[k], step)
        end
    end
    return offset
end

local TOUCH = 1e-5

local function overlapRange(a, b, offset, dir)
    local from, to = -math.huge, math.huge
    for i = 1, 3 do
        local low, high = b.min[i] - (a.max[i] + offset[i]), b.max[i] - (a.min[i] + offset[i])
        local d = dir[i]
        if math.abs(d) < 1e-9 then
            if low >= -TOUCH or high <= TOUCH then return nil end
        else
            local t1, t2 = low / d, high / d
            if t1 > t2 then t1, t2 = t2, t1 end
            if t1 > from then from = t1 end
            if t2 < to then to = t2 end
        end
    end
    if to - from <= TOUCH then return nil end
    return from, to
end

function GizmoMath.overlaps(a, b, offset)
    offset = offset or { 0, 0, 0 }
    for i = 1, 3 do
        if b.min[i] - (a.max[i] + offset[i]) >= -TOUCH or b.max[i] - (a.min[i] + offset[i]) <= TOUCH then
            return false
        end
    end
    return true
end

local PAIR_LIMIT = 20000

function GizmoMath.inTheWay(movers, obstacles, offset, dirs)
    local hull = GizmoMath.around(movers)
    local out = {}
    for _, b in ipairs(obstacles) do
        for _, dir in ipairs(dirs) do
            if overlapRange(hull, b, offset, dir) then out[#out + 1] = b break end
        end
    end
    return out
end

function GizmoMath.around(boxes)
    local min, max = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    local skip = {}
    for _, b in ipairs(boxes) do
        for other in pairs(b.skip or {}) do skip[other] = true end
        for i = 1, 3 do
            if b.min[i] < min[i] then min[i] = b.min[i] end
            if b.max[i] > max[i] then max[i] = b.max[i] end
        end
    end
    return { min = min, max = max, skip = skip }
end

local function runAround0(ranges)
    table.sort(ranges, function(x, y) return x[1] < y[1] end)
    local from, to = nil, nil
    for _, r in ipairs(ranges) do
        if from and r[1] <= to + TOUCH then
            if r[2] > to then to = r[2] end
        else
            if from and from < -TOUCH and to > TOUCH then break end
            from, to = r[1], r[2]
        end
    end
    if from and from < -TOUCH and to > TOUCH then return from, to end
    return nil
end

GizmoMath.EXACT_BUDGET = 300

local function realRun(ranges, offset, dir, budget)
    local lo, hi = 0, 0
    local tested = {}
    local grew = true
    while grew do
        grew = false
        for i, r in ipairs(ranges) do
            if not tested[i] and r[1] <= hi + TOUCH and r[2] >= lo - TOUCH then
                if budget.left <= 0 then return false end
                budget.left = budget.left - 1
                tested[i] = true
                local f, t = MGE.Contact.range(r[3], r[4], offset, dir, r[1], r[2])
                if f then tested[i] = { f, t } end
                grew = true
            end
        end
        for i, real in pairs(tested) do
            if type(real) == "table" then
                local f, t = real[1], real[2]
                local holds = (f < -TOUCH and t > TOUCH) or (lo < hi and f <= hi + TOUCH and t >= lo - TOUCH)
                if holds and (f < lo or t > hi) then
                    lo, hi = math.min(lo, f), math.max(hi, t)
                    grew = true
                end
            end
        end
    end
    if lo < -TOUCH and hi > TOUCH then return lo, hi end
    return nil
end

function GizmoMath.pushOut(movers, obstacles, offset, dirs, budget)
    budget = budget or { left = GizmoMath.EXACT_BUDGET }
    local best, bestDir = nil, nil
    if #movers == 0 then return offset end
    local hull = GizmoMath.around(movers)
    for _, dir in ipairs(dirs) do
        local near = {}
        for _, b in ipairs(obstacles) do
            if overlapRange(hull, b, offset, dir) then near[#near + 1] = b end
        end
        local ranges = {}
        for _, a in ipairs(#movers * #near > PAIR_LIMIT and { hull } or movers) do
            for _, b in ipairs(near) do
                if not (a.skip and a.skip[b]) then
                    local from, to = overlapRange(a, b, offset, dir)
                    if from then ranges[#ranges + 1] = { from, to, a, b } end
                end
            end
        end
        local from, to = runAround0(ranges)
        if from then
            local realFrom, realTo = realRun(ranges, offset, dir, budget)
            if realFrom ~= false then from, to = realFrom or nil, realTo end
        end
        if from then
            local t = -from < to and from or to
            if t > -math.huge and t < math.huge and (not best or math.abs(t) < math.abs(best)) then
                best, bestDir = t, dir
            end
        end
    end
    if not best then return offset end
    return { offset[1] + bestDir[1] * best, offset[2] + bestDir[2] * best, offset[3] + bestDir[3] * best }
end

function GizmoMath.firstContact(a, b, offset, dir)
    local from, to = overlapRange(a, b, offset, dir)
    if not from then return nil end
    from = MGE.Contact.range(a, b, offset, dir, from, to)
    return from
end

function GizmoMath.dragDirs(handle)
    if handle.kind == "axis" then return { handle.dir } end
    local out = {}
    for k = 1, 3 do
        if k ~= handle.index then out[#out + 1] = { k == 1 and 1 or 0, k == 2 and 1 or 0, k == 3 and 1 or 0 } end
    end
    return out
end

local atan2 = math.atan2 or math.atan

GizmoMath.RING_SEGMENTS = 64
GizmoMath.RING_PLANE_LIMIT = 0.3

GizmoMath.rotationAbout = MGE.Mat3.rotationAbout

function GizmoMath.ringHandles(center, frame, radius)
    local cols = MGE.Mat3.transpose(frame)
    local handles = {}
    for i = 1, 3 do
        local u, v = cols[i % 3 + 1], cols[(i + 1) % 3 + 1]
        local points = {}
        for k = 0, GizmoMath.RING_SEGMENTS do
            local a = 2 * math.pi * k / GizmoMath.RING_SEGMENTS
            points[k + 1] = add(center, add(scale(u, radius * math.cos(a)), scale(v, radius * math.sin(a))))
        end
        table.insert(handles, { kind = "ring", index = i, normal = cols[i], center = center, radius = radius,
            u = u, v = v, points = points, enabled = true })
    end
    return handles
end

function GizmoMath.ringGrab(ring, o, d, t, viewDir)
    local n, c = ring.normal, ring.center
    local q = sub(add(o, scale(d, t)), c)
    q = sub(q, scale(n, dot(q, n)))
    local dirOut = normalize(q)
    if not dirOut then return nil end
    local point = add(c, scale(dirOut, ring.radius))
    if math.abs(dot(n, viewDir)) >= GizmoMath.RING_PLANE_LIMIT then
        local hit = GizmoMath.rayPlane(o, d, c, n)
        local from = hit and sub(hit, c)
        if from and length(from) > 1e-9 then
            return { method = "plane", point = point, from = from, raw = 0, angle = 0 }
        end
    end
    local tangent = cross(n, dirOut)
    local s0 = GizmoMath.closestOnLine(o, d, point, tangent)
    if not s0 then return nil end
    return { method = "tangent", point = point, tangent = tangent, s0 = s0, angle = 0 }
end

function GizmoMath.ringAngle(ring, grab, o, d, step)
    if grab.method == "plane" then
        local hit = GizmoMath.rayPlane(o, d, ring.center, ring.normal)
        local to = hit and sub(hit, ring.center)
        if not to or length(to) < 1e-9 then return nil end
        local raw = atan2(dot(ring.normal, cross(grab.from, to)), dot(grab.from, to))
        local delta = raw - grab.raw
        if delta > math.pi then delta = delta - 2 * math.pi elseif delta < -math.pi then delta = delta + 2 * math.pi end
        grab.raw, grab.angle = raw, grab.angle + delta
    else
        local s = GizmoMath.closestOnLine(o, d, grab.point, grab.tangent)
        if not s then return nil end
        grab.angle = (s - grab.s0) / ring.radius
    end
    if step then return GizmoMath.snap(grab.angle, step) end
    return grab.angle
end

GizmoMath.SCALE_PER_SIZE = 5
GizmoMath.MIN_FACTOR, GizmoMath.MAX_FACTOR = 1e-3, 1e4

function GizmoMath.scaleHandles(center, axes, tips, corner, viewDir)
    local handles = {}
    for i = 1, 3 do
        local a = axes[i]
        table.insert(handles, { kind = "scale", index = i, dir = a, from = center, to = add(center, scale(a, tips[i])),
            axes = axes, enabled = math.abs(dot(a, viewDir)) < EDGE_ON_AXIS })
    end
    local toCorner = { 0, 0, 0 }
    for i = 1, 3 do toCorner = add(toCorner, scale(axes[i], corner[i])) end
    local dir = normalize(toCorner) or axes[1]
    table.insert(handles, { kind = "uniform", index = 4, dir = dir, from = center, to = add(center, toCorner),
        axes = axes, enabled = math.abs(dot(dir, viewDir)) < EDGE_ON_AXIS })
    return handles
end

function GizmoMath.scaleStart(handle, o, d)
    return GizmoMath.closestOnLine(o, d, handle.from, handle.dir)
end

function GizmoMath.scaleFactor(travel, size, step)
    local f = GizmoMath.SCALE_PER_SIZE ^ (travel / size)
    if step then f = math.max(GizmoMath.snap(f, step), step) end
    return math.min(math.max(f, GizmoMath.MIN_FACTOR), GizmoMath.MAX_FACTOR)
end

function GizmoMath.scaleFactors(handle, s0, o, d, size, step)
    local s = GizmoMath.closestOnLine(o, d, handle.from, handle.dir)
    if not s then return nil end
    local f = GizmoMath.scaleFactor(s - s0, size, step)
    if handle.kind == "uniform" then return { f, f, f }, s - s0 end
    local factors = { 1, 1, 1 }
    factors[handle.index] = f
    return factors, s - s0
end

return GizmoMath
