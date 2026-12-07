-- Offline draw3d benchmark on the real dust2 atmo (data/mod/modmaker/dust2.tbm): MGE's highlight hook per view,
-- Max draws and Generate preview size; Lua ms a frame and draw calls (in game ~1.09 us each). From mgeDev:
--   lua5.1 tools/bench_draw.lua                        the working copy's mge/utils/highlight.lua
--   lua5.1 tools/bench_draw.lua <highlight.lua> [label] another version, e.g. from git show <rev>:mge/utils/highlight.lua
local root = (arg[0]:match("^(.*[/\\])") or "./") .. "../"
local hlPath, label = arg[1] or root .. "mge/utils/highlight.lua", arg[2] or arg[1] or "working"

-- the suite's setup (stubs, modules), no tests
arg = { [0] = root .. "tests/run.lua", "__no_test__" }
local realExit, realPrint = os.exit, print
os.exit, print = function() end, function() end
dofile(root .. "tests/run.lua")
os.exit, print = realExit, realPrint

local ModData, AtmoLayer = MGE.ModData, MGE.AtmoLayer
local draw3d
add_hook = function(event, _, fn) if event == "draw3d" then draw3d = fn end end
package.loaded["toriui.uielement3d"] = package.loaded["toriui.uielement3d"] or true
Utils3D = { MatrixToMatrixTB = function(m) return m end }
dofile(hlPath)
local Highlight = MGE.Highlight

local file = assert(io.open(root .. "../../../data/mod/modmaker/dust2.tbm", "rb"))
local text = file:read("*a")
file:close()
local lines = {}
for ln in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = (ln:gsub("\r$", "")) end
local atmo = MGE.Atmo.parse(MGE.AtmoPlay.Format.read(lines).atmo).objects

-- 128 mod objects in a grid, 20 of them selected
local env, objPos = {}, {}
for i = 1, 128 do
    env[i] = { id = i, kind = "env_obj", props = { shape = "box", visible = "1" }, selected = i <= 20 or nil }
    objPos[i - 1] = { (i % 16) * 8 - 64, math.floor(i / 16) * 8 - 32, 1 }
end
get_obj_pos = function(id) local p = objPos[id] if p then return p[1], p[2], p[3] end end
get_obj_sides = function() return 1, 1, 1 end
get_obj_shape = function() return 1 end
get_obj_rot = function() return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 } end
get_obj_vis = function() return 1 end
get_obj_color = function() return 1, 1, 1, 1 end

local calls = 0
local function count() calls = calls + 1 end
set_color = function() end
draw_box_m, draw_sphere_m, draw_capsule_m, draw_sphere, draw_box, draw_capsule = count, count, count, count, count, count
WIN_W, WIN_H = 1000, 1000

local function cross(a, b) return { a[2] * b[3] - a[3] * b[2], a[3] * b[1] - a[1] * b[3], a[1] * b[2] - a[2] * b[1] } end
local function norm(v)
    local l = math.sqrt(v[1] ^ 2 + v[2] ^ 2 + v[3] ^ 2)
    return { v[1] / l, v[2] / l, v[3] / l }
end
local function viewAt(eye, target)
    local fw = norm({ target[1] - eye[1], target[2] - eye[2], target[3] - eye[3] })
    local right = norm(cross(fw, { 0, 0, 1 }))
    return { eye = eye, forward = fw, right = right, up = cross(right, fw), cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6, w = 1000, h = 1000 }
end
local VIEWS = { out = viewAt({ 0, -150, 120 }, { 0, 0, 0 }), inside = viewAt({ 0, 0, 3 }, { 50, 10, 2 }) }

local boxes = {}
local function preview(n)
    for i = #boxes, 1, -1 do boxes[i] = nil end
    for i = 1, n do
        boxes[i] = { pos = { (i % 70) * 1.5 - 50, math.floor(i / 70) * 1.5 - 30, 2 }, sides = { 1, 1, 1 },
            frame = MGE.Mat3.IDENTITY }
    end
end

---One case: 100 frames after 5 warm-up ones (cells and caches built)
local function run(tab, viewName, maxDraws, pieces, hidden)
    ModData.parsed = { atmo = atmo, env_obj = env, env_obj_joint = {}, ignores = {}, trailer = {} }
    AtmoLayer.maxDraws = maxDraws
    AtmoLayer.setObjectsSeeThrough(tab == "atmo")
    local view = VIEWS[viewName]
    MGE.Main = { window = { displayed = not hidden }, listTab = tab,
        partsShown = function() return false end, jointsShown = function() return false end }
    MGE.WorldSelect = { measureProjection = function() return view end }
    MGE.Video, MGE.isPlacing = nil, function() return false end
    MGE.History = { states = { {} }, index = 1 } -- else the atmo cells rebuild every frame
    MGE.Playable = { drawGhosts = function() end, moving = function() return false end,
        hiddenReal = function() return {} end, isHiddenReal = function() return false end }
    preview(pieces)
    Highlight.preview = pieces > 0 and function() return boxes, {} end or nil
    for _ = 1, 5 do draw3d() end
    local frames = 100
    calls = 0
    local t = os.clock()
    for _ = 1, frames do draw3d() end
    realPrint(string.format("%-10s %-10s %-6s max %4d preview %4d: %6.2f ms Lua, %5d draws", label,
        tab .. (hidden and " (F1)" or ""), viewName, maxDraws, pieces, (os.clock() - t) * 1000 / frames, calls / frames))
    AtmoLayer.setObjectsSeeThrough(false)
end

realPrint(label .. ": " .. #atmo .. " atmo shapes")
for _, v in ipairs({ "out", "inside" }) do
    for _, most in ipairs({ 5000, 512 }) do
        run("objects", v, most, 0)
        run("atmo", v, most, 0)
        run("objects", v, most, 0, true)
    end
    run("objects", v, 512, 381)
    run("objects", v, 5000, 5000)
end
