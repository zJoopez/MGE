local NS = ATMOPLAY_LOADING

local Colliders = NS.Colliders
local Driver = NS.Driver

local Drawer = {
    CELL = 16,
    GAME_KEYS = {
        parent = true, count = true, rpos = true, randompos = true, rsize = true, randomsize = true,
        rotate = true, move = true, drawfunc = true, framefunc = true, size_dojo = true, queue_player = true,
        rcolor = true, rcolour = true, randomcolor = true, randomcolour = true, rcol = true,
    },
}

local cellKey = NS.Pool.cellKey
local numbers = Colliders.numbers

local function colorOf(value)
    local c = numbers(value)
    local r, g, b, a = c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    if r > 2 or g > 2 or b > 2 then r, g, b = r / 256, g / 256, b / 256 end
    return { r, g, b, a }
end

local function gameReason(e, parents)
    if e.player then return "player" end
    if tostring(e.props.shape or ""):match("^custom") then return "model" end
    if parents[e.name] then return "parent" end
    for key in pairs(e.props) do
        if Drawer.GAME_KEYS[key] then return key end
    end
    return nil
end

function Drawer.split(atmoLines, props, level)
    local entities, header = Colliders.entities(atmoLines)
    local parents = {}
    for _, e in ipairs(entities) do
        if e.props.parent then parents[e.props.parent] = true end
    end
    local gameLines, items, rots, colors = {}, {}, {}, {}
    local screens = {}
    for _, line in ipairs(header) do gameLines[#gameLines + 1] = line end
    local own, game, hidden = 0, 0, 0
    for index, e in ipairs(entities) do
        local p = e.props
        local isProp = props ~= nil and props[index] ~= nil
        local colorLine = p.color or ""
        local color = colors[colorLine]
        if not color then
            color = colorOf(p.color)
            colors[colorLine] = color
        end
        local reason = gameReason(e, parents)
        if p.video and p.pos then
            local s, pos = numbers(p.sides), numbers(p.pos)
            screens[#screens + 1] = {
                video = p.video:match("^%S+"), loop = p.video_loop ~= nil and p.video_loop:match("^1") ~= nil,
                sound = p.video_sound ~= nil and p.video_sound:match("^1") ~= nil,
                off = p.video_off ~= nil and p.video_off:match("^1") ~= nil, pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 },
                size = { s[1] or 1, s[2] or 1, s[3] or 1 }, rot = Driver.matrixTB(Colliders.frameOf(numbers(p.rot))),
                noDepth = p.no_depth ~= nil and p.no_depth:match("^1") ~= nil or nil,
            }
        elseif (p.visible and p.visible:match("^0")) or (color[4] <= 0 and not reason) then
            hidden = hidden + 1
        elseif not isProp and (reason or not p.pos) then
            game = game + 1
            for _, line in ipairs(e.lines) do gameLines[#gameLines + 1] = line end
        elseif level and (level < (tonumber(p.min_level) or 0) or level > (tonumber(p.max_level) or 2)) then
            hidden = hidden + 1
        else
            own = own + 1
            local shape = Colliders.shapeOf(p.shape) or "box"
            if shape == "cylinder" then shape = "capsule" end
            local s = numbers(p.sides)
            local size = { s[1] or 1, s[2] or 1, s[3] or 1 }
            local radius = Colliders.radius(shape, { math.abs(size[1]), math.abs(size[2]), math.abs(size[3]) })
            local rotLine = p.rot or ""
            local rot = rots[rotLine]
            if not rot then
                rot = Driver.matrixTB(Colliders.frameOf(numbers(p.rot)))
                rots[rotLine] = rot
            end
            local pos = numbers(p.pos)
            items[#items + 1] = {
                index = index, shape = shape, pos = { pos[1] or 0, pos[2] or 0, pos[3] or 0 }, size = size, rot = rot,
                color = color, noDepth = p.no_depth ~= nil and p.no_depth:match("^1") ~= nil or nil, radius = radius,
            }
        end
    end
    return { items = items, screens = screens, gameLines = gameLines, own = own, game = game, hidden = hidden }
end

local LEVEL_OPTIONS = { reflection = 1, ambientocclusion = 2, fluid = 1, raytracing = 4, softshadow = 1, effects = 1,
    obj = 1, particles = 1 }

function Drawer.graphicsLevel()
    if get_option("shaders") == 0 then return 0 end
    local total = 0
    for name, points in pairs(LEVEL_OPTIONS) do
        if get_option(name) ~= 0 then total = total + points end
    end
    return total >= 6 and 2 or 1
end

function Drawer.new(split, props)
    local d = { cells = {}, cellList = {}, moving = {}, count = #split.items, drawn = 0 }
    for _, item in ipairs(split.items) do
        local prop = props and props[item.index]
        if prop then
            item.prop = prop
            d.moving[#d.moving + 1] = item
        else
            local key = cellKey(math.floor(item.pos[1] / Drawer.CELL), math.floor(item.pos[2] / Drawer.CELL))
            local cell = d.cells[key]
            if not cell then
                cell = { items = {}, lo = { math.huge, math.huge, math.huge }, hi = { -math.huge, -math.huge, -math.huge } }
                d.cells[key] = cell
                d.cellList[#d.cellList + 1] = cell
            end
            cell.items[#cell.items + 1] = item
            for k = 1, 3 do
                cell.lo[k] = math.min(cell.lo[k], item.pos[k] - item.radius)
                cell.hi[k] = math.max(cell.hi[k], item.pos[k] + item.radius)
            end
        end
    end
    for _, cell in ipairs(d.cellList) do
        local lo, hi = cell.lo, cell.hi
        cell.pos = { (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2 }
        cell.radius = math.sqrt((hi[1] - lo[1]) ^ 2 + (hi[2] - lo[2]) ^ 2 + (hi[3] - lo[3]) ^ 2) / 2
    end
    return d
end

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function normalize(v)
    local l = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    if l < 1e-9 then return nil end
    return { v[1] / l, v[2] / l, v[3] / l }
end

local function screenAt(target, dir, e)
    local x, y, z = get_screen_pos(target[1] + dir[1] * e, target[2] + dir[2] * e, target[3] + dir[3] * e)
    if x == nil or z ~= 0 then return nil end
    return x, y
end

local MEASURE_SHARES = { 0.25, 0.05 }
local MEASURE_MIN_DEPTH = 10

function Drawer.measureView()
    local ok, info = pcall(get_camera_info)
    if not ok or type(info) ~= "table" or not info.pos or not info.lookat then return nil end
    local eye = { info.pos.x, info.pos.y, info.pos.z }
    local target = { info.lookat.x, info.lookat.y, info.lookat.z }
    local toTarget = sub(target, eye)
    local dist = math.sqrt(toTarget[1] ^ 2 + toTarget[2] ^ 2 + toTarget[3] ^ 2)
    local forward = normalize(toTarget)
    if not forward then return nil end
    local right = normalize(cross(forward, { 0, 0, 1 })) or { 1, 0, 0 }
    local up = cross(right, forward)
    local depths = dist >= MEASURE_MIN_DEPTH and { dist, MEASURE_MIN_DEPTH } or { MEASURE_MIN_DEPTH, MEASURE_MIN_DEPTH * 3 }
    for _, depth in ipairs(depths) do
        local anchor = { eye[1] + forward[1] * depth, eye[2] + forward[2] * depth, eye[3] + forward[3] * depth }
        for _, share in ipairs(MEASURE_SHARES) do
            local e = depth * share
            local rx1, ry1 = screenAt(anchor, right, e)
            local rx2, ry2 = screenAt(anchor, right, -e)
            local ux1, uy1 = screenAt(anchor, up, e)
            local ux2, uy2 = screenAt(anchor, up, -e)
            local m11, m21, m12, m22
            if rx1 and rx2 and ux1 and ux2 then
                local k = depth / (2 * e)
                m11, m21 = (rx1 - rx2) * k, (ry1 - ry2) * k
                m12, m22 = (ux1 - ux2) * k, (uy1 - uy2) * k
            end
            if m11 and math.abs(m11 * m22 - m12 * m21) >= 1e-9 then
                return { eye = eye, forward = forward, right = right, up = up, cx = (rx1 + rx2 + ux1 + ux2) / 4,
                    cy = (ry1 + ry2 + uy1 + uy2) / 4, m11 = m11, m12 = m12, m21 = m21, m22 = m22,
                    w = rawget(_G, "WIN_W") or 1920, h = rawget(_G, "WIN_H") or 1080 }
            end
        end
    end
    return nil
end

local scaleView, viewScale = nil, 0.0

local function onScreen(v, x, y, z, r)
    if not v then return true end
    if v ~= scaleView then
        scaleView, viewScale = v, math.sqrt(v.m11 * v.m11 + v.m21 * v.m21) * 1.5
    end
    local e, f = v.eye, v.forward
    local rx, ry, rz = x - e[1], y - e[2], z - e[3]
    local depth = rx * f[1] + ry * f[2] + rz * f[3]
    if depth < -r then return false end
    if depth <= r then return true end
    local right, up = v.right, v.up
    local a = (rx * right[1] + ry * right[2] + rz * right[3]) / depth
    local b = (rx * up[1] + ry * up[2] + rz * up[3]) / depth
    local sx, sy = v.cx + v.m11 * a + v.m12 * b, v.cy + v.m21 * a + v.m22 * b
    local sr = r / depth * viewScale + 8
    return sx + sr >= 0 and sx - sr <= v.w and sy + sr >= 0 and sy - sr <= v.h
end
Drawer.onScreen = onScreen

local function allOnScreen(v, x, y, z, r)
    local e, f = v.eye, v.forward
    local rx, ry, rz = x - e[1], y - e[2], z - e[3]
    local depth = rx * f[1] + ry * f[2] + rz * f[3]
    if depth <= r then return false end
    if v ~= scaleView then
        scaleView, viewScale = v, math.sqrt(v.m11 * v.m11 + v.m21 * v.m21) * 1.5
    end
    local right, up = v.right, v.up
    local a = (rx * right[1] + ry * right[2] + rz * right[3]) / depth
    local b = (rx * up[1] + ry * up[2] + rz * up[3]) / depth
    local sx, sy = v.cx + v.m11 * a + v.m12 * b, v.cy + v.m21 * a + v.m22 * b
    local sr = r / depth * viewScale * 1.5
    return sx - sr >= 0 and sx + sr <= v.w and sy - sr >= 0 and sy + sr <= v.h
end
Drawer.allOnScreen = allOnScreen

local lastColor, lastShade = nil, 1

Drawer.SHADE_STRENGTH = 0.2
Drawer.SHADE_SCALE = 20
Drawer.SHADE_BANDS = 16
local shadeSteps = { strength = nil }

function Drawer.shadeFactors(strength)
    if shadeSteps.strength ~= strength then
        shadeSteps = { strength = strength }
        for b = 0, Drawer.SHADE_BANDS - 1 do shadeSteps[b] = 1 - strength * b / (Drawer.SHADE_BANDS - 1) end
    end
    return shadeSteps
end

function Drawer.shadeAt(factors, dist)
    local b = math.floor(Drawer.SHADE_BANDS * (1 - math.exp(-math.sqrt(dist) / Drawer.SHADE_SCALE)))
    return factors[math.min(b, Drawer.SHADE_BANDS - 1)]
end

local shadeLimits = { scale = nil, bands = nil }

function Drawer.shadeLimits()
    local scale, bands = Drawer.SHADE_SCALE, Drawer.SHADE_BANDS
    if shadeLimits.scale ~= scale or shadeLimits.bands ~= bands then
        shadeLimits = { scale = scale, bands = bands }
        for b = 1, bands - 1 do shadeLimits[b] = (-scale * math.log(1 - b / bands)) ^ 2 end
    end
    return shadeLimits
end

function Drawer.shadeBand(limits, band, dist)
    local last = limits.bands - 1
    while band < last and dist >= limits[band + 1] do band = band + 1 end
    while band > 0 and dist < limits[band] do band = band - 1 end
    return band
end

local function drawItem(item, x, y, z, rot, k)
    local c, s = item.color, item.size
    if c ~= lastColor or k ~= lastShade then
        set_color(c[1] * k, c[2] * k, c[3] * k, c[4])
        lastColor, lastShade = c, k
    end
    if item.shape == "box" then
        draw_box_m(x, y, z, s[1], s[2], s[3], rot, nil, item.noDepth)
    elseif item.shape == "sphere" then
        draw_sphere_m(x, y, z, s[1], rot, nil, item.noDepth)
    else
        draw_capsule_m(x, y, z, s[2], s[1], rot, nil, item.noDepth)
    end
end

local visible, cellOrder = {}, {}
local function nearer(a, b) return a.dist < b.dist end
local function cellNearer(a, b) return a.near < b.near end

local BUCKETS = 256
local bucketCount, bucketEnd, bucketOf, ordered, boundary = {}, {}, {}, {}, {}

local function orderNearest(n, most)
    if n < 2 then return end
    local sqrt, lo, hi = math.sqrt, math.huge, 0
    for i = 1, n do
        local d = sqrt(visible[i].dist)
        bucketOf[i] = d
        if d < lo then lo = d end
        if d > hi then hi = d end
    end
    local scale = hi > lo and (BUCKETS - 1e-9) / (hi - lo) or 0
    for b = 1, BUCKETS do bucketCount[b] = 0 end
    for i = 1, n do
        local b = math.floor((bucketOf[i] - lo) * scale) + 1
        bucketOf[i] = b
        bucketCount[b] = bucketCount[b] + 1
    end
    local at = 1
    for b = 1, BUCKETS do
        bucketEnd[b] = at
        at = at + bucketCount[b]
    end
    for i = 1, n do
        local b = bucketOf[i]
        local slot = bucketEnd[b]
        ordered[slot] = visible[i]
        bucketEnd[b] = slot + 1
    end
    for i = 1, n do visible[i] = ordered[i] end
    if most >= n then return end
    local b = 1
    while bucketEnd[b] <= most do b = b + 1 end
    local first, last = bucketEnd[b] - bucketCount[b], bucketEnd[b] - 1
    local m = 0
    for k = first, last do
        m = m + 1
        boundary[m] = visible[k]
    end
    for k = #boundary, m + 1, -1 do boundary[k] = nil end
    table.sort(boundary, nearer)
    for k = 1, m do visible[first + k - 1] = boundary[k] end
end

local function collect(d, view, cap)
    d.collected = (d.collected or 0) + 1
    local n = 0
    local e = view and view.eye
    local ex, ey, ez = 0, 0, 0
    if e then ex, ey, ez = e[1], e[2], e[3] end
    for _, item in ipairs(d.moving) do
        local prop = item.prop
        if not prop.entry then
            local p = prop.pos
            if onScreen(view, p[1], p[2], p[3], item.radius) then
                n = n + 1
                visible[n] = item
                item.at, item.atRot = p, prop.rot
                local dx, dy, dz = p[1] - ex, p[2] - ey, p[3] - ez
                item.dist = dx * dx + dy * dy + dz * dz
            end
        end
    end
    local m = 0
    for _, cell in ipairs(d.cellList) do
        local cp = cell.pos
        if onScreen(view, cp[1], cp[2], cp[3], cell.radius) then
            m = m + 1
            cellOrder[m] = cell
            local dx, dy, dz = cp[1] - ex, cp[2] - ey, cp[3] - ez
            local near = math.sqrt(dx * dx + dy * dy + dz * dz) - cell.radius
            cell.near = near > 0 and near * near or 0
            cell.inside = not view or allOnScreen(view, cp[1], cp[2], cp[3], cell.radius)
        end
    end
    for i = #cellOrder, m + 1, -1 do cellOrder[i] = nil end
    if e then table.sort(cellOrder, cellNearer) end
    local threshold = math.huge
    for k = 1, m do
        local cell = cellOrder[k]
        if cell.near >= threshold then break end
        local items, inside = cell.items, cell.inside
        for j = 1, #items do
            local item = items[j]
            local p = item.pos
            local dx, dy, dz = p[1] - ex, p[2] - ey, p[3] - ez
            local dist = dx * dx + dy * dy + dz * dz
            if dist < threshold and (inside or onScreen(view, p[1], p[2], p[3], item.radius)) then
                n = n + 1
                visible[n] = item
                item.at, item.atRot, item.dist = p, item.rot, dist
            end
        end
        if e and threshold == math.huge and n >= cap then
            local exact = n == cap
            orderNearest(n, cap)
            n = cap
            if exact then
                threshold = 0
                for i = 1, cap do
                    if visible[i].dist > threshold then threshold = visible[i].dist end
                end
            else
                threshold = visible[cap].dist
            end
        end
    end
    for i = #visible, n + 1, -1 do visible[i] = nil end
    if e then orderNearest(n, cap) end
    if n > cap then n = cap end
    return n
end

local kept = { d = nil, n = 0, cap = 0, view = {} }
local KEEP_EYE, KEEP_DIR, KEEP_MAP = 1e-4, 1e-6, 1e-3

local function keepView(v)
    local k = kept.view
    k.ex, k.ey, k.ez = v.eye[1], v.eye[2], v.eye[3]
    k.fx, k.fy, k.fz = v.forward[1], v.forward[2], v.forward[3]
    k.cx, k.cy, k.m11, k.m12, k.m21, k.m22, k.w, k.h = v.cx, v.cy, v.m11, v.m12, v.m21, v.m22, v.w, v.h
end

local function sameView(v)
    local k, e, f, abs = kept.view, v.eye, v.forward, math.abs
    return abs(e[1] - k.ex) <= KEEP_EYE and abs(e[2] - k.ey) <= KEEP_EYE and abs(e[3] - k.ez) <= KEEP_EYE
        and abs(f[1] - k.fx) <= KEEP_DIR and abs(f[2] - k.fy) <= KEEP_DIR and abs(f[3] - k.fz) <= KEEP_DIR
        and abs(v.cx - k.cx) <= KEEP_MAP and abs(v.cy - k.cy) <= KEEP_MAP and abs(v.m11 - k.m11) <= KEEP_MAP
        and abs(v.m12 - k.m12) <= KEEP_MAP and abs(v.m21 - k.m21) <= KEEP_MAP and abs(v.m22 - k.m22) <= KEEP_MAP
        and v.w == k.w and v.h == k.h
end

local OBJECT_SHAPES = { [0] = "sphere", [1] = "box", [2] = "cylinder" }

local function objectColor(id)
    local ok, r, g, b, a = pcall(get_obj_color, id)
    if ok and type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
    if not (ok and tonumber(r)) then return 1, 1, 1, 1 end
    return tonumber(r) or 1, tonumber(g) or 1, tonumber(b) or 1, tonumber(a) or 1
end

function Drawer.gameObjects(own)
    local ids = {}
    for _, o in ipairs(own or {}) do
        if o.visible ~= "0" and get_obj_pos(o.id - 1) ~= nil then ids[#ids + 1] = o.id - 1 end
    end
    return ids
end

local function objectRot(id)
    local r = get_obj_rot(id)
    if type(r) ~= "table" or r.r0 then return r end
    if type(r[1]) == "number" then
        return { r0 = r[1], r1 = r[2], r2 = r[3], r3 = r[4], r4 = r[5], r5 = r[6], r6 = r[7], r7 = r[8],
            r8 = r[9], r9 = r[10], r10 = r[11], r11 = r[12] }
    end
    return { r0 = r[1][1], r1 = r[2][1], r2 = r[3][1], r3 = 0, r4 = r[1][2], r5 = r[2][2], r6 = r[3][2], r7 = 0,
        r8 = r[1][3], r9 = r[2][3], r10 = r[3][3], r11 = 0 }
end

local function objectSize(id)
    local abs = math.abs
    local sx, sy, sz = get_obj_sides(id)
    local shape = OBJECT_SHAPES[get_obj_shape(id)] or "box"
    sx, sy, sz = abs(sx), abs(sy), abs(sz)
    local r = shape == "sphere" and sx or shape == "cylinder" and sy / 2 + sx or math.sqrt(sx * sx + sy * sy + sz * sz) / 2
    return shape, sx, sy, sz, r
end

function Drawer.countObjects(ids, shows)
    local n = 0
    for _, id in ipairs(ids or {}) do
        local x, y, z = get_obj_pos(id)
        if x then
            local _, _, _, _, r = objectSize(id)
            if shows(x, y, z, r) then n = n + 1 end
        end
    end
    return n
end

function Drawer.collectObjects(ids, eye, shows, out)
    local n = 0
    for _, id in ipairs(ids) do
        local x, y, z = get_obj_pos(id)
        if x then
            local shape, sx, sy, sz, r = objectSize(id)
            if shows(x, y, z, r) then
                n = n + 1
                local o = out[n] or {}
                out[n] = o
                o.id, o.shape, o.x, o.y, o.z, o.sx, o.sy, o.sz = id, shape, x, y, z, sx, sy, sz
                o.dist = eye and (x - eye[1]) ^ 2 + (y - eye[2]) ^ 2 + (z - eye[3]) ^ 2 or n
            end
        end
    end
    for i = #out, n + 1, -1 do out[i] = nil end
    if eye then table.sort(out, nearer) end
    return n
end

function Drawer.drawObject(o, maxAlpha)
    local r, g, b, a = objectColor(o.id)
    set_color(r, g, b, math.min(a, maxAlpha))
    local rot = objectRot(o.id)
    if o.shape == "sphere" then
        draw_sphere_m(o.x, o.y, o.z, o.sx, rot)
    elseif o.shape == "cylinder" then
        draw_capsule_m(o.x, o.y, o.z, o.sy, o.sx, rot)
    else
        draw_box_m(o.x, o.y, o.z, o.sx, o.sy, o.sz, rot)
    end
end

function Drawer.draw(d, view, maxDraws, shade)
    lastColor, lastShade = nil, 1
    local cap = (maxDraws and maxDraws > 0) and maxDraws or math.huge
    local function shows(x, y, z, r) return onScreen(view, x, y, z, r) end
    if cap < math.huge and d.gameObjects and d.gameObjects[1] then
        cap = math.max(cap - Drawer.countObjects(d.gameObjects, shows), 0)
    end
    local n
    if cap == 0 then
        n = 0
        kept.d = nil
    elseif view and kept.d == d and kept.cap == cap and sameView(view) then
        n = kept.n
    else
        n = collect(d, view, cap)
        if view and #d.moving == 0 then
            kept.d, kept.cap, kept.n = d, cap, n
            keepView(view)
        else
            kept.d = nil
        end
    end
    local e = view and view.eye
    local factors = e and shade and shade > 0 and Drawer.shadeFactors(shade) or nil
    local limits, band, shadeBand = Drawer.shadeLimits(), 0, Drawer.shadeBand
    local seeThrough = false
    for i = 1, n do
        local item = visible[i]
        if item.color[4] < 1 then
            seeThrough = true
        else
            local p, k = item.at, 1
            if factors then
                band = shadeBand(limits, band, item.dist)
                k = factors[band]
            end
            drawItem(item, p[1], p[2], p[3], item.atRot, k)
        end
    end
    for i = seeThrough and n or 0, 1, -1 do
        local item = visible[i]
        if item.color[4] < 1 then
            local p, k = item.at, 1
            if factors then
                band = shadeBand(limits, band, item.dist)
                k = factors[band]
            end
            drawItem(item, p[1], p[2], p[3], item.atRot, k)
        end
    end
    d.drawn = n
    return n
end

function Drawer.release()
    visible, cellOrder, ordered, boundary, bucketOf = {}, {}, {}, {}, {}
    kept.d = nil
end

NS.Drawer = Drawer
return Drawer
