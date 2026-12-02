-- Atmo Play draws the plain atmo shapes itself, on screen only (the game's atmo draws everything every frame),
-- binned by x / y cell so off-screen cells are skipped whole. The game's atmo keeps the rest (models, random,
-- animated, scripted, parented, player lines) and the header. Props are drawn where they are, not while carried.
-- "visible 0" and alpha 0 aren't drawn

local NS = ATMOPLAY_LOADING

local Colliders = NS.Colliders
local Driver = NS.Driver

---@class AtmoPlayDrawItem
---@field index integer place among the atmo's entities
---@field shape "box"|"sphere"|"capsule"
---@field pos number[]
---@field size number[] as the game draws it: box sides, sphere radius first, pill radius then length
---@field rot table MatrixTB, shared by every shape with the same rot line
---@field color number[] r g b a as the game reads it
---@field noDepth boolean?
---@field radius number

---@class AtmoPlayDrawer
local Drawer = {
    CELL = 16,
    -- keys that leave a shape to the game (random, animated, scripted, relative...)
    GAME_KEYS = {
        parent = true, count = true, rpos = true, randompos = true, rsize = true, randomsize = true,
        rotate = true, move = true, drawfunc = true, framefunc = true, size_dojo = true, queue_player = true,
        rcolor = true, rcolour = true, randomcolor = true, randomcolour = true, rcol = true,
    },
}

local cellKey = NS.Pool.cellKey
local numbers = Colliders.numbers

---A color line as the game reads it: the first three over 256 when any is above 2
local function colorOf(value)
    local c = numbers(value)
    local r, g, b, a = c[1] or 1, c[2] or 1, c[3] or 1, c[4] or 1
    if r > 2 or g > 2 or b > 2 then r, g, b = r / 256, g / 256, b / 256 end
    return { r, g, b, a }
end

---Why the game draws an entity, nil when Atmo Play does
---@param parents table<string, boolean> names some entity is parented to
---@return string? reason
local function gameReason(e, parents)
    if e.player then return "player" end
    if tostring(e.props.shape or ""):match("^custom") then return "model" end
    if parents[e.name] then return "parent" end
    for key in pairs(e.props) do
        if Drawer.GAME_KEYS[key] then return key end
    end
    return nil
end

---Splits an atmo into the plain shapes Atmo Play draws (props always: they move) and the lines the game keeps
---@param atmoLines string[]
---@param props table<integer, any>? the props by atmo index
---@param level integer? the game's graphics level (Drawer.graphicsLevel): shapes whose min_level / max_level leave it
---out are dropped, as the game does when it loads an atmo. nil: all kept
---@return { items: AtmoPlayDrawItem[], screens: table[], gameLines: string[], own: integer, game: integer, hidden: integer }
function Drawer.split(atmoLines, props, level)
    local entities, header = Colliders.entities(atmoLines)
    local parents = {}
    for _, e in ipairs(entities) do
        if e.props.parent then parents[e.props.parent] = true end
    end
    local gameLines, items, rots, colors = {}, {}, {}, {}
    local screens = {} -- "video <name>" boxes (video.lua draws them)
    for _, line in ipairs(header) do gameLines[#gameLines + 1] = line end
    local own, game, hidden = 0, 0, 0
    for index, e in ipairs(entities) do
        local p = e.props
        local isProp = props ~= nil and props[index] ~= nil
        local colorLine = p.color or "" -- one table per color line: drawing sets the color only when it changes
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
            hidden = hidden + 1 -- not drawn at this graphics level (as the game, read at load)
        else
            own = own + 1
            local shape = Colliders.shapeOf(p.shape) or "box" -- the game draws pills as capsules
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

-- the graphics level's options and their points, as the game's menu counts them (Settings.GetLevel)
local LEVEL_OPTIONS = { reflection = 1, ambientocclusion = 2, fluid = 1, raytracing = 4, softshadow = 1, effects = 1,
    obj = 1, particles = 1 }

---The game's graphics level (0-2) as its menu works it out (Settings.GetLevel: the menu's, not always loaded): 0 with
---shaders off, 2 with 6+ points of extras, else 1. Read when a mod loads, as the game reads it when an atmo loads
---@return integer
function Drawer.graphicsLevel()
    if get_option("shaders") == 0 then return 0 end
    local total = 0
    for name, points in pairs(LEVEL_OPTIONS) do
        if get_option(name) ~= 0 then total = total + points end
    end
    return total >= 6 and 2 or 1
end

---------------------------------------------------------------------------------------------------- the drawer

---@param split table Drawer.split's
---@param props table<integer, table>? the props by atmo index
---@return table drawer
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
    for _, cell in ipairs(d.cellList) do -- a sphere around each cell's shapes
        local lo, hi = cell.lo, cell.hi
        cell.pos = { (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2 }
        cell.radius = math.sqrt((hi[1] - lo[1]) ^ 2 + (hi[2] - lo[2]) ^ 2 + (hi[3] - lo[3]) ^ 2) / 2
    end
    return d
end

---------------------------------------------------------------------------------------------------- the view

local function sub(a, b) return { a[1] - b[1], a[2] - b[2], a[3] - b[3] } end
local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function normalize(v)
    local l = math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
    if l < 1e-9 then return nil end
    return { v[1] / l, v[2] / l, v[3] / l }
end

---Screen position of a point `e` out from `target` along `dir`, nil off screen
local function screenAt(target, dir, e)
    local x, y, z = get_screen_pos(target[1] + dir[1] * e, target[2] + dir[2] * e, target[3] + dir[3] * e)
    if x == nil or z ~= 0 then return nil end
    return x, y
end

local MEASURE_SHARES = { 0.25, 0.05 } -- of the measuring depth, farthest first (MGE's world_select.lua)
local MEASURE_MIN_DEPTH = 10 -- past the game's near clip (~5 units)

---This frame's camera: eye, axes and the screen mapping, measured with get_screen_pos around its target. nil: draw
---everything
---@return table?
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
    -- at least MEASURE_MIN_DEPTH out: free camera's look-at point is close to the eye, inside the near clip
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
            -- a degenerate measure: the next share or depth may measure fine
            if m11 and math.abs(m11 * m22 - m12 * m21) >= 1e-9 then
                return { eye = eye, forward = forward, right = right, up = up, cx = (rx1 + rx2 + ux1 + ux2) / 4,
                    cy = (ry1 + ry2 + uy1 + uy2) / 4, m11 = m11, m12 = m12, m21 = m21, m22 = m22,
                    w = rawget(_G, "WIN_W") or 1920, h = rawget(_G, "WIN_H") or 1080 }
            end
        end
    end
    return nil
end

-- onScreen's screen-radius factor for the last view (a sqrt per shape was measurable at 5k shapes)
local scaleView, viewScale = nil, 0.0

---Whether a sphere can show on screen (with a margin); true without a view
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

---Whether a sphere is all on screen with room to spare (a sphere projects bigger toward the screen's edges), so
---whatever it holds is too: a cell's shapes then skip their own test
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

---------------------------------------------------------------------------------------------------- drawing

local lastColor, lastShade = nil, 1 -- set_color only when either changes

-- Shade (a setting in Atmo Play and MGE): shapes darkened by distance from the camera, strength x
-- (1 - e^(-d / SHADE_SCALE)), so one color's faces at different depths tell apart (the game shades a face by its
-- facing only). In SHADE_BANDS steps: shapes go in distance order, so set_color stays rare. Kept light: 0.35 / 0.6
-- made maps look dark
Drawer.SHADE_STRENGTH = 0.2 -- with Shade on
Drawer.SHADE_SCALE = 20 -- game units: 63% of the strength this far, ~95% at 60
Drawer.SHADE_BANDS = 16
local shadeSteps = { strength = nil } -- each band's color factor for the last strength

---@param strength number 0-1
---@return number[] factors by band 0..SHADE_BANDS - 1 (one table per strength: equal factors compare equal)
function Drawer.shadeFactors(strength)
    if shadeSteps.strength ~= strength then
        shadeSteps = { strength = strength }
        for b = 0, Drawer.SHADE_BANDS - 1 do shadeSteps[b] = 1 - strength * b / (Drawer.SHADE_BANDS - 1) end
    end
    return shadeSteps
end

---A shape's color factor at squared distance dist
---@param factors number[] Drawer.shadeFactors'
---@param dist number
---@return number
function Drawer.shadeAt(factors, dist)
    local b = math.floor(Drawer.SHADE_BANDS * (1 - math.exp(-math.sqrt(dist) / Drawer.SHADE_SCALE)))
    return factors[math.min(b, Drawer.SHADE_BANDS - 1)]
end

local shadeLimits = { scale = nil, bands = nil }

---Where each band starts, by squared distance (limits[b], b = 1..SHADE_BANDS - 1): shapes drawn near to far step
---through them instead of a sqrt and an exp each (Drawer.shadeAt's bands)
---@return { [integer]: number, bands: integer, scale: number }
function Drawer.shadeLimits()
    local scale, bands = Drawer.SHADE_SCALE, Drawer.SHADE_BANDS
    if shadeLimits.scale ~= scale or shadeLimits.bands ~= bands then
        shadeLimits = { scale = scale, bands = bands }
        for b = 1, bands - 1 do shadeLimits[b] = (-scale * math.log(1 - b / bands)) ^ 2 end
    end
    return shadeLimits
end

---The band of squared distance dist, stepped from `band` (the last shape's: near ones come in order, so a step or two)
---@param limits { [integer]: number, bands: integer } Drawer.shadeLimits'
---@param band integer
---@param dist number
---@return integer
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

-- this frame's shapes on screen and the cells on screen by distance (reused)
local visible, cellOrder = {}, {}
local function nearer(a, b) return a.dist < b.dist end
local function cellNearer(a, b) return a.near < b.near end

-- orderNearest's buckets: sorting thousands with table.sort was most of a frame
local BUCKETS = 256
local bucketCount, bucketEnd, bucketOf, ordered, boundary = {}, {}, {}, {}, {}

---visible[1..n] near to far by distance buckets, exactly sorted in the bucket holding the most-th, so
---visible[1..most] are exactly the nearest most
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
        bucketEnd[b] = at -- the next free slot while placing; one past the bucket's last after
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
    local b = 1 -- the bucket holding the most-th: sorted exactly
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

---visible[1..n]: the nearest cap on-screen shapes, near to far by buckets. Cells go nearest first; once cap are
---found, the farthest of them is a threshold past which cells and shapes are skipped (same result, less work). A
---cell all on screen spares its shapes their own test
---@return integer n
local function collect(d, view, cap)
    d.collected = (d.collected or 0) + 1
    local n = 0
    local e = view and view.eye
    local ex, ey, ez = 0, 0, 0
    if e then ex, ey, ez = e[1], e[2], e[3] end
    for _, item in ipairs(d.moving) do -- props first (few, not in cells)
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
    -- cells on screen, nearest edge first
    local m = 0
    for _, cell in ipairs(d.cellList) do
        local cp = cell.pos
        if onScreen(view, cp[1], cp[2], cp[3], cell.radius) then
            m = m + 1
            cellOrder[m] = cell
            local dx, dy, dz = cp[1] - ex, cp[2] - ey, cp[3] - ez
            local near = math.sqrt(dx * dx + dy * dy + dz * dz) - cell.radius
            cell.near = near > 0 and near * near or 0 -- squared, as the shapes' dist
            cell.inside = not view or allOnScreen(view, cp[1], cp[2], cp[3], cell.radius)
        end
    end
    for i = #cellOrder, m + 1, -1 do cellOrder[i] = nil end
    if e then table.sort(cellOrder, cellNearer) end
    local threshold = math.huge -- once cap are in hand: the cap-th nearest's dist (nothing at or past it is drawn)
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
            local exact = n == cap -- orderNearest sorts no bucket then: visible[cap] may not be the farthest
            orderNearest(n, cap)
            n = cap -- the rest are at or past the threshold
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

-- The last frame's list, drawn again while the camera holds still (Toribash's turns): no culling or ordering. Not with
-- props (they move); the view within a hair of the one it was made for (a still camera may jitter by rounding)
local kept = { d = nil, n = 0, cap = 0, view = {} }
local KEEP_EYE, KEEP_DIR, KEEP_MAP = 1e-4, 1e-6, 1e-3

local function keepView(v) -- copied: a caller may change its view table in place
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

-- The mod's own objects: the game draws every visible one whatever the atmo needs, so they're hidden from its
-- drawing (Drawer.hideObjects; they still collide) and drawn here with the atmo, the nearest Max draws of both.
-- Only static solid ones without a model: the game keeps moving ones (their move-prediction ghost), see-through
-- ones (drawn here they'd hide what's behind) and models. MGE uses these too
local OBJECT_SHAPES = { [0] = "sphere", [1] = "box", [2] = "cylinder" }
local STATIC = 8 -- the static flag bit

---A live object's color, white when unreadable
---@return number r
---@return number g
---@return number b
---@return number a
local function objectColor(id)
    local ok, r, g, b, a = pcall(get_obj_color, id)
    if ok and type(r) == "table" then r, g, b, a = r[1], r[2], r[3], r[4] end
    if not (ok and tonumber(r)) then return 1, 1, 1, 1 end
    return tonumber(r) or 1, tonumber(g) or 1, tonumber(b) or 1, tonumber(a) or 1
end

---Whether an object in the world can be drawn here: static and solid (its line's visible and model are the caller's)
---@param id integer 0-based
---@return boolean
function Drawer.takesObject(id)
    if get_obj_pos(id) == nil then return false end
    local ok, flag = pcall(get_obj_flag, id)
    if not ok or math.floor((tonumber(flag) or 0) / STATIC) % 2 == 0 then return false end
    local _, _, _, a = objectColor(id)
    return a >= 1
end

---0-based ids of the own objects to draw here (visible by their line, no model, takesObject), and of the visible
---ones the game keeps drawing (they take their share of Max draws)
---@param own AtmoPlayOwnObject[]?
---@return integer[] taken
---@return integer[] left
function Drawer.objectsToTake(own)
    local taken, left = {}, {}
    for _, o in ipairs(own or {}) do
        local id = o.id - 1
        if o.visible ~= "0" and get_obj_pos(id) ~= nil then
            if not o.model and Drawer.takesObject(id) then taken[#taken + 1] = id else left[#left + 1] = id end
        end
    end
    return taken, left
end

---Hides the objects from the game's drawing, or shows them again
---@param ids integer[]? 0-based
---@param hidden boolean
function Drawer.hideObjects(ids, hidden)
    for _, id in ipairs(ids or {}) do
        if get_obj_pos(id) ~= nil then pcall(set_obj_vis, id, hidden and 0 or 1) end
    end
end

---A live rotation as draw_*_m takes it (get_obj_rot's flat or nested matrix)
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

---A live object's shape, sides and bounding radius
---@return string shape
---@return number sx
---@return number sy
---@return number sz
---@return number r
local function objectSize(id)
    local abs = math.abs
    local sx, sy, sz = get_obj_sides(id)
    local shape = OBJECT_SHAPES[get_obj_shape(id)] or "box"
    sx, sy, sz = abs(sx), abs(sy), abs(sz)
    local r = shape == "sphere" and sx or shape == "cylinder" and sy / 2 + sx or math.sqrt(sx * sx + sy * sy + sz * sz) / 2
    return shape, sx, sy, sz, r
end

---How many of ids show on screen
---@param ids integer[]? 0-based
---@param shows fun(x: number, y: number, z: number, r: number): boolean
---@return integer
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

---The objects among ids that can show, into out (entries reused), nearest first with an eye
---@param ids integer[] 0-based
---@param eye number[]? nil: unordered
---@param shows fun(x: number, y: number, z: number, r: number): boolean on screen
---@param out table[]
---@return integer n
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

---Draws a collected object in its live turn and color, alpha at most maxAlpha
---@param o table collectObjects' entry
---@param maxAlpha number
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

---How many of each a budget takes, nearest first: nA atmo shapes and nO objects, each list's distances ascending
---@param room integer
---@param distA fun(i: integer): number
---@param distO fun(k: integer): number
---@return integer objects, integer atmo
function Drawer.share(room, nA, distA, nO, distO)
    local a, k = 0, 0
    while a + k < room and (a < nA or k < nO) do
        if k < nO and (a >= nA or distO(k + 1) < distA(a + 1)) then k = k + 1 else a = a + 1 end
    end
    return k, a
end

local objectsOn = {} -- Drawer.draw's objects this frame (reused)

---draw3d: the nearest maxDraws on-screen shapes, the atmo's and the mod's objects' (d.objects) together, less the
---own objects the game still draws on screen (d.gameObjects). Solid atmo near to far, then the objects, then
---see-through atmo far to near
---@param view table? Drawer.measureView's (nil: unordered, the first maxDraws)
---@param maxDraws integer? nil or 0: all
---@param shade number? Shade strength 0-1 (Drawer.SHADE_STRENGTH when on); nil or 0: off
---@return integer drawn
function Drawer.draw(d, view, maxDraws, shade)
    lastColor, lastShade = nil, 1 -- others drew in between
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
        kept.sorted = false
        if view and #d.moving == 0 then
            kept.d, kept.cap, kept.n = d, cap, n
            keepView(view)
        else
            kept.d = nil
        end
    end
    -- the objects take their nearest share: the atmo's list sorted exactly to merge with them
    local objects = 0
    local ids = d.objects
    if ids and ids[1] then
        local e = view and view.eye
        local m = Drawer.collectObjects(ids, e, shows, objectsOn)
        if e and not kept.sorted then
            table.sort(visible, nearer) -- may hold more than n: the nearest n come first all the same
            kept.sorted = kept.d == d
        end
        objects, n = Drawer.share(cap, n, function(i) return visible[i].dist end, m,
            function(k) return objectsOn[k].dist end)
    end
    -- solid ones near to far: the nearest fill the depth first, so what they cover isn't shaded (less work for the
    -- graphics card); then see-through ones far to near: they write depth, drawn first they hid what's behind. Max
    -- draws, not the order, keeps the count under the game's limit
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
    for k = 1, objects do Drawer.drawObject(objectsOn[k], 1) end
    if objects > 0 then lastColor = nil end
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
    d.drawn = n + objects
    return n + objects
end

---Drops the reused buffers' references to the last mod's shapes (a 5k atmo's, until the next draw filled them)
function Drawer.release()
    visible, cellOrder, ordered, boundary, bucketOf = {}, {}, {}, {}, {}
    kept.d = nil
end

NS.Drawer = Drawer
return Drawer
