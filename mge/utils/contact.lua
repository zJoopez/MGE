local Contact = {}
MGE.Contact = Contact

local TOUCH = 1e-5
local STEPS = 16
local abs, sqrt, max, huge = math.abs, math.sqrt, math.max, math.huge

local function shapeOf(box)
    if box.shape then return box.shape end
    local c, half = {}, {}
    for i = 1, 3 do c[i], half[i] = (box.min[i] + box.max[i]) / 2, (box.max[i] - box.min[i]) / 2 end
    return { kind = "box", c = c, axes = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }, half = half }
end

local NEXT, LAST = { 2, 3, 1 }, { 3, 1, 2 }
local R, AR, T = { {}, {}, {} }, { {}, {}, {} }, {}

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
            if AR[i][j] < 1 - 1e-6 then
                local gap = abs(T[i2] * R[i1][j] - T[i1] * R[i2][j])
                    - ha[i1] * AR[i2][j] - ha[i2] * AR[i1][j] - hb[j1] * AR[i][j2] - hb[j2] * AR[i][j1]
                if gap > best then best = gap end
            end
        end
    end
    return best
end

local function clamp(v) return v < 0 and 0 or v > 1 and 1 or v end

local function roundRound(A, B, mx, my, mz)
    local ux, uy, uz = 2 * A.a[1], 2 * A.a[2], 2 * A.a[3]
    local vx, vy, vz = 2 * B.a[1], 2 * B.a[2], 2 * B.a[3]
    local wx = A.c[1] + mx - A.a[1] - (B.c[1] - B.a[1])
    local wy = A.c[2] + my - A.a[2] - (B.c[2] - B.a[2])
    local wz = A.c[3] + mz - A.a[3] - (B.c[3] - B.a[3])
    local uu, vv = ux * ux + uy * uy + uz * uz, vx * vx + vy * vy + vz * vz
    local uw, vw = ux * wx + uy * wy + uz * wz, vx * wx + vy * wy + vz * wz
    local uv = ux * vx + uy * vy + uz * vz
    local s, t = 0, 0
    if uu <= 1e-12 then
        t = vv > 1e-12 and clamp(vw / vv) or 0
    elseif vv <= 1e-12 then
        s = clamp(-uw / uu)
    else
        local den = uu * vv - uv * uv
        if den > 1e-12 then s = clamp((uv * vw - uw * vv) / den) end
        t = (uv * s + vw) / vv
        if t < 0 then
            t, s = 0, clamp(-uw / uu)
        elseif t > 1 then
            t, s = 1, clamp((uv - uw) / uu)
        end
    end
    local x, y, z = wx + s * ux - t * vx, wy + s * uy - t * vy, wz + s * uz - t * vz
    return sqrt(x * x + y * y + z * z) - A.r - B.r
end

local function boxRound(Box, Round, mx, my, mz)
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
    if d[1] ~= 0 or d[2] ~= 0 or d[3] ~= 0 then
        for _ = 1, STEPS do
            local m1, m2 = lo + (hi - lo) / 3, hi - (hi - lo) / 3
            if distance(m1) < distance(m2) then hi = m2 else lo = m1 end
        end
    end
    return distance((lo + hi) / 2) - Round.r
end

local function separation(A, B, mx, my, mz)
    if A.kind == "box" then
        if B.kind == "box" then return boxBox(A, B, mx, my, mz) end
        return boxRound(A, B, mx, my, mz)
    end
    if B.kind == "box" then return boxRound(B, A, -mx, -my, -mz) end
    return roundRound(A, B, mx, my, mz)
end

function Contact.collides(a, b, offset)
    if not a.shape and not b.shape then return true end
    return separation(shapeOf(a), shapeOf(b), offset[1], offset[2], offset[3]) < -TOUCH
end

function Contact.range(a, b, offset, dir, from, to)
    if not a.shape and not b.shape then return from, to end
    local A, B = shapeOf(a), shapeOf(b)
    local ox, oy, oz, x, y, z = offset[1], offset[2], offset[3], dir[1], dir[2], dir[3]
    local function at(t) return separation(A, B, ox + x * t, oy + y * t, oz + z * t) end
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

function Contact.linePoint(A, B, where, surface)
    local S, E = A, B
    if surface then
        local d = { B[1] - A[1], B[2] - A[2], B[3] - A[3] }
        local len = sqrt(d[1] * d[1] + d[2] * d[2] + d[3] * d[3])
        if len < 1e-9 then return nil end
        for k = 1, 3 do d[k] = d[k] / len end
        local ta, tb = surface(1, d), surface(2, { -d[1], -d[2], -d[3] })
        S = { A[1] + d[1] * ta, A[2] + d[2] * ta, A[3] + d[3] * ta }
        E = { B[1] - d[1] * tb, B[2] - d[2] * tb, B[3] - d[3] * tb }
    end
    if where == "start" then return S end
    if where == "end" then return E end
    return { (S[1] + E[1]) / 2, (S[2] + E[2]) / 2, (S[3] + E[3]) / 2 }
end

return Contact
