-- 3x3 matrices (row-major number[][]), right-handed rotations. MGE's mge/utils/mat3.lua starts from these

local NS = ATMOPLAY_LOADING

---@class AtmoPlayMat3
local Mat3 = {}

---@param a number[][]
---@param b number[][]
---@return number[][]
function Mat3.mul(a, b)
    local r = {}
    for i = 1, 3 do
        r[i] = {}
        for j = 1, 3 do
            r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j]
        end
    end
    return r
end

---@param t number radians
function Mat3.rotX(t)
    local c, s = math.cos(t), math.sin(t)
    return { { 1, 0, 0 }, { 0, c, -s }, { 0, s, c } }
end

---@param t number radians
function Mat3.rotY(t)
    local c, s = math.cos(t), math.sin(t)
    return { { c, 0, s }, { 0, 1, 0 }, { -s, 0, c } }
end

---@param t number radians
function Mat3.rotZ(t)
    local c, s = math.cos(t), math.sin(t)
    return { { c, -s, 0 }, { s, c, 0 }, { 0, 0, 1 } }
end

---Rows from a MatrixTB (get_body_info's rot, draw_*_m's)
---@param r table r0..r10
---@return number[][]
function Mat3.fromTB(r)
    return { { r.r0, r.r1, r.r2 }, { r.r4, r.r5, r.r6 }, { r.r8, r.r9, r.r10 } }
end

---@param m number[][]
---@return table MatrixTB (set_obj_rot_m, draw_*_m)
function Mat3.toTB(m)
    return {
        r0 = m[1][1], r1 = m[1][2], r2 = m[1][3], r3 = 0,
        r4 = m[2][1], r5 = m[2][2], r6 = m[2][3], r7 = 0,
        r8 = m[3][1], r9 = m[3][2], r10 = m[3][3], r11 = 0,
    }
end

NS.Mat3 = Mat3
return Mat3
