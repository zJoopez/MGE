-- Exact contact for drag snapping and Align's Touch, and the joints' Align points. A snap box is { min, max, shape? }: without a shape it is the
-- shape itself (a box along the world axes); else shape = { kind = "box", c, axes (unit, rows), half } or
-- { kind = "round", c, a (half the straight part, 0 0 0 for a sphere), r }. Touching isn't overlapping

local Contact = {}
MGE.Contact = Contact

local TOUCH = 1e-5
local STEPS = 16 -- halvings: a drag's range / 65000
local abs, sqrt, max, huge = math.abs, math.sqrt, math.max, math.huge

---@return table the box as a shape
local function shapeOf(box)
    if box.shape then return box.shape end
    local c, half = {}, {}
    for i = 1, 3 do c[i], half[i] = (box.min[i] + box.max[i]) / 2, (box.max[i] - box.min[i]) / 2 end
    return { kind = "box", c = c, axes = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }, half = half }
end

---A real shape for a snap box, nil when its box along the world axes is the shape
---@param name string "box", "sphere" (x: radius) or "cylinder" (x: radius, y: length along local z)
---@param c number[] center
---@param s number[] sides
---@param axes number[][] local x, y, z in the world
---@return table?
function Contact.shape(name, c, s, axes)
    if name == "sphere" then return { kind = "round", c = c, a = { 0, 0, 0 }, r = s[1] } end
    if name == "cylinder" then
        local z = axes[3]
        return { kind = "round", c = c, a = { z[1] * s[2] / 2, z[2] * s[2] / 2, z[3] * s[2] / 2 }, r = s[1] }
    end
    local aligned = true
    for i = 1, 3 do
        local a = axes[i]
        if max(abs(a[1]), abs(a[2]), abs(a[3])) < 1 - 1e-6 then aligned = false end
    end
    if aligned then return nil end
    return { kind = "box", c = c, axes = axes, half = { s[1] / 2, s[2] / 2, s[3] / 2 } }
end

local WORLD = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }

---One shape's snap box (see Contact.shape)
---@param name string
---@param c number[]
---@param s number[]
---@param axes number[][]
---@return table
function Contact.snapBox(name, c, s, axes)
    local low, high = {}, {}
    for i = 1, 3 do
        local half = MGE.Shape.halfAlong(s[1], s[2], s[3], name, axes, WORLD[i])
        low[i], high[i] = c[i] - half, c[i] + half
    end
    return { min = low, max = high, shape = Contact.shape(name, c, s, axes) }
end

-- Signed separations: negative when overlapping, and convex in the move (mx, my, mz) of A, so the overlapping moves
-- along a line are one interval

local NEXT, LAST = { 2, 3, 1 }, { 3, 1, 2 }
local R, AR, T = { {}, {}, {} }, { {}, {}, {} }, {} -- scratch: no allocation per test

---Two boxes: the widest gap over the separating axes, in the first box's frame (Gottschalk's). The cross axes
---aren't normalized: the sign and convexity are what's used
local function boxBox(A, B, mx, my, mz)
    local dx, dy, dz = B.c[1] - A.c[1] - mx, B.c[2] - A.c[2] - my, B.c[3] - A.c[3] - mz
    local ha, hb = A.half, B.half
    local best = -huge
    for i = 1, 3 do
        local a, r, ar = A.axes[i], R[i], AR[i]
        local a1, a2, a3 = a[1], a[2], a[3]
        for j = 1, 3 do
            local b = B.axes[j]
            local v = a1 * b[1] + a2 * b[2] + a3 * b[3]
            r[j], ar[j] = v, abs(v)
        end
        T[i] = dx * a1 + dy * a2 + dz * a3
        local gap = abs(T[i]) - ha[i] - hb[1] * ar[1] - hb[2] * ar[2] - hb[3] * ar[3]
        if gap > best then best = gap end
    end
    for j = 1, 3 do
        local gap = abs(T[1] * R[1][j] + T[2] * R[2][j] + T[3] * R[3][j]) - hb[j]
            - ha[1] * AR[1][j] - ha[2] * AR[2][j] - ha[3] * AR[3][j]
        if gap > best then best = gap end
    end
    for i = 1, 3 do
        local i1, i2 = NEXT[i], LAST[i]
        for j = 1, 3 do
            local j1, j2 = NEXT[j], LAST[j]
            if AR[i][j] < 1 - 1e-6 then -- parallel edges: the face axes cover it
                local gap = abs(T[i2] * R[i1][j] - T[i1] * R[i2][j])
                    - ha[i1] * AR[i2][j] - ha[i2] * AR[i1][j] - hb[j1] * AR[i][j2] - hb[j2] * AR[i][j1]
                if gap > best then best = gap end
            end
        end
    end
    return best
end

local segmentsDist2 = MGE.AtmoPlay.Colliders.segmentsDist2

---Two rounded segments (spheres, pills): their segments' distance less the radii
local function roundRound(A, B, mx, my, mz)
    -- segments p + s u and q + t v (s, t in 0..1); from p, q sits at -w
    local wx = A.c[1] + mx - A.a[1] - (B.c[1] - B.a[1])
    local wy = A.c[2] + my - A.a[2] - (B.c[2] - B.a[2])
    local wz = A.c[3] + mz - A.a[3] - (B.c[3] - B.a[3])
    return sqrt(segmentsDist2(2 * A.a[1], 2 * A.a[2], 2 * A.a[3], -wx, -wy, -wz, 2 * B.a[1], 2 * B.a[2], 2 * B.a[3]))
        - A.r - B.r
end

---A box and a rounded segment: the segment's distance to the box less the radius
local function boxRound(Box, Round, mx, my, mz)
    -- the segment in the box's own axes, the box's move taken off it
    local cx, cy, cz = Round.c[1] - Box.c[1] - mx, Round.c[2] - Box.c[2] - my, Round.c[3] - Box.c[3] - mz
    local p, d = {}, {}
    for i = 1, 3 do
        local axis, a = Box.axes[i], Round.a
        local along = axis[1] * a[1] + axis[2] * a[2] + axis[3] * a[3]
        p[i] = axis[1] * cx + axis[2] * cy + axis[3] * cz - along
        d[i] = 2 * along
    end
    local h = Box.half
    local function distance(s)
        local sum = 0
        for i = 1, 3 do
            local v = abs(p[i] + s * d[i]) - h[i]
            if v > 0 then sum = sum + v * v end
        end
        return sqrt(sum)
    end
    local lo, hi = 0, 1
    if d[1] ~= 0 or d[2] ~= 0 or d[3] ~= 0 then -- convex along the segment
        for _ = 1, STEPS do
            local m1, m2 = lo + (hi - lo) / 3, hi - (hi - lo) / 3
            if distance(m1) < distance(m2) then hi = m2 else lo = m1 end
        end
    end
    return distance((lo + hi) / 2) - Round.r
end

---@return number the shapes' separation with A moved, negative when overlapping
local function separation(A, B, mx, my, mz)
    if A.kind == "box" then
        if B.kind == "box" then return boxBox(A, B, mx, my, mz) end
        return boxRound(A, B, mx, my, mz)
    end
    if B.kind == "box" then return boxRound(B, A, -mx, -my, -mz) end
    return roundRound(A, B, mx, my, mz)
end

---@param a table snap box
---@param b table snap box
---@param offset number[] a's move
---@return boolean the real shapes overlap (call when the boxes do)
function Contact.collides(a, b, offset)
    if not a.shape and not b.shape then return true end
    return separation(shapeOf(a), shapeOf(b), offset[1], offset[2], offset[3]) < -TOUCH
end

---The shifts t along dir for which a (moved by offset) really overlaps b, inside the boxes' own range from..to
---@param a table snap box
---@param b table snap box
---@param offset number[]
---@param dir number[]
---@param from number
---@param to number
---@return number? from nil when they never meet
---@return number? to
function Contact.range(a, b, offset, dir, from, to)
    if not a.shape and not b.shape then return from, to end
    local A, B = shapeOf(a), shapeOf(b)
    local ox, oy, oz, x, y, z = offset[1], offset[2], offset[3], dir[1], dir[2], dir[3]
    local function at(t) return separation(A, B, ox + x * t, oy + y * t, oz + z * t) end
    -- a point inside: the deepest (convex along the line)
    local lo, hi, inside = from, to, nil
    for _ = 1, STEPS * 2 do
        local m1, m2 = lo + (hi - lo) / 3, hi - (hi - lo) / 3
        local f1, f2 = at(m1), at(m2)
        if f1 < -TOUCH then inside = m1 break end
        if f2 < -TOUCH then inside = m2 break end
        if f1 < f2 then hi = m2 else lo = m1 end
        if hi - lo < TOUCH then break end
    end
    if not inside then return nil end
    ---where it stops overlapping between out (not overlapping) and inside
    local function edge(out)
        local deep = inside
        for _ = 1, STEPS do
            local mid = (out + deep) / 2
            if at(mid) < -TOUCH / 10 then deep = mid else out = mid end
        end
        return out
    end
    local first, last = edge(from), edge(to)
    if last - first <= TOUCH then return nil end
    return max(first, from), last < to and last or to
end

---How far a shape's surface is from its center along l (unit, in the shape's own axes): box full sides, sphere x
---radius, cylinder (pill) x radius and y length between the caps, along z
---@param shape string "box", "sphere" or "cylinder"
---@param s number[] sides
---@param l number[]
---@return number
function Contact.exitDistance(shape, s, l)
    if shape == "sphere" then return abs(s[1]) end
    if shape == "cylinder" then
        local radius, half = abs(s[1]), abs(s[2]) / 2
        local a = abs(l[3])
        local side = sqrt(max(1 - a * a, 0))
        if side > 1e-9 and radius / side * a <= half then return radius / side end
        return a * half + sqrt(max(a * a * half * half - half * half + radius * radius, 0))
    end
    local t = huge
    for k = 1, 3 do
        local h = abs(s[k]) / 2
        if abs(l[k]) > 1e-9 then t = math.min(t, h / abs(l[k])) end
    end
    return t < huge and t or 0
end

---A joint's Align point on the line between its two ends, in order: start (A's center), in (A's surface facing
---B), center (halfway between the surfaces), out (B's surface facing A), end (B's center). In / out stay between
---the centers (one end inside the other would put them past it)
---@param A number[]
---@param B number[]
---@param where "start"|"in"|"center"|"out"|"end"
---@param surface fun(i: integer, d: number[]): number end i's (1: A, 2: B) surface distance along unit d
---@return number[]? point nil: in / out wanted and the centers coincide
function Contact.linePoint(A, B, where, surface)
    if where == "start" then return A end
    if where == "end" then return B end
    local d = { B[1] - A[1], B[2] - A[2], B[3] - A[3] }
    local len = sqrt(d[1] * d[1] + d[2] * d[2] + d[3] * d[3])
    if len < 1e-9 then return where == "center" and A or nil end
    for k = 1, 3 do d[k] = d[k] / len end
    local ta = math.min(surface(1, d), len)
    local tb = math.min(surface(2, { -d[1], -d[2], -d[3] }), len)
    local S = { A[1] + d[1] * ta, A[2] + d[2] * ta, A[3] + d[3] * ta }
    local E = { B[1] - d[1] * tb, B[2] - d[2] * tb, B[3] - d[3] * tb }
    if where == "in" then return S end
    if where == "out" then return E end
    return { (S[1] + E[1]) / 2, (S[2] + E[2]) / 2, (S[3] + E[3]) / 2 }
end

return Contact
