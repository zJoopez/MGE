-- utils/highlight.lua's draw3d: atmo culled to the screen, the nearest maxDraws (solid near to far, see-through
-- far to near), selected ones last, video screens before the atmo. Loaded here with its hook caught (run.lua's add_hook is a no-op)
local T = ...
local ModData = MGE.ModData
local AtmoLayer = MGE.AtmoLayer

local saved = { add_hook = add_hook, Highlight = MGE.Highlight, Main = MGE.Main, WorldSelect = MGE.WorldSelect,
    Video = MGE.Video, isPlacing = MGE.isPlacing, parsed = ModData.parsed, maxDraws = AtmoLayer.maxDraws,
    set_color = set_color, draw_box_m = draw_box_m, WIN_W = WIN_W, WIN_H = WIN_H, Utils3D = Utils3D,
    uielement3d = package.loaded["toriui.uielement3d"] }

local draw3d
add_hook = function(event, _, fn) if event == "draw3d" then draw3d = fn end end
package.loaded["toriui.uielement3d"] = package.loaded["toriui.uielement3d"] or true
Utils3D = Utils3D or { MatrixToMatrixTB = function(m) return m end }
dofile(MGE.scriptPath .. "utils/highlight.lua")
local Highlight = MGE.Highlight -- restore() puts the suite's back
add_hook = saved.add_hook

-- camera at 0 0 0 looking down +x, 1000 x 1000 screen
local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
    m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6 }

local function atmo(x, y, selected, color)
    return { kind = "env_obj", selected = selected or nil,
        props = { pos = x .. " " .. y .. " 0", shape = "box", sides = "1 1 1", color = color } }
end

---Runs one draw3d on the given list tab; returns the draws in order ("video" or a box's x), and each draw's color
local function frame(list, tab, maxDraws)
    local drawn, colors, color = {}, {}, nil
    ModData.parsed = { atmo = list, env_obj = {}, env_obj_joint = {}, ignores = {}, trailer = {} }
    AtmoLayer.maxDraws = maxDraws or 1000
    MGE.Main = { window = { displayed = true }, listTab = tab,
        partsShown = function() return false end, jointsShown = function() return false end }
    MGE.WorldSelect = { measureProjection = function() return view end }
    MGE.Video = { draw = function(shown) drawn[#drawn + 1] = shown and "video" or "ghosted" end }
    MGE.isPlacing = function() return true end -- no prop ghosts
    WIN_W, WIN_H = 1000, 1000
    set_color = function(r, g, b, a) color = { r, g, b, a } end
    draw_box_m = function(x)
        drawn[#drawn + 1] = x
        colors[#drawn] = color
    end
    draw3d()
    return drawn, colors
end

local function restore()
    AtmoLayer.shade = false
    MGE.Highlight, MGE.Main, MGE.WorldSelect, MGE.Video = saved.Highlight, saved.Main, saved.WorldSelect, saved.Video
    MGE.isPlacing, ModData.parsed, AtmoLayer.maxDraws = saved.isPlacing, saved.parsed, saved.maxDraws
    set_color, draw_box_m, WIN_W, WIN_H, Utils3D = saved.set_color, saved.draw_box_m, saved.WIN_W, saved.WIN_H, saved.Utils3D
    package.loaded["toriui.uielement3d"] = saved.uielement3d
end

local function run(fn)
    local ok, err = pcall(fn)
    restore()
    assert(ok, err)
end

T.test("highlight: Objects list draws only on-screen atmo (behind and beside skipped), faint ghosts near to far", function()
    run(function()
        local list = { atmo(10, 0), atmo(-10, 0), atmo(10, 100), atmo(30, 2), atmo(5, -1) }
        T.eq(table.concat(frame(list, "objects"), " "), "ghosted 5 10 30", "screens as ghosts (their boxes), then the ones ahead near to far")
        T.eq(table.concat(frame(list, "objects", 2), " "), "ghosted 5 10", "max 2: the nearest two")
    end)
end)

T.test("highlight: Atmo list: selected ones drawn after the rest, still culled", function()
    run(function()
        local list = { atmo(5, 0, true), atmo(20, 0), atmo(-20, 0, true), atmo(40, 0), atmo(10, 0) }
        T.eq(table.concat(frame(list, "atmo"), " "), "video 10 20 40 5", "unselected (solid) near to far, selected last")
    end)
end)

T.test("highlight: Shade fades the atmo by distance (Atmo Play's formula); selected keep the plain highlight", function()
    run(function()
        local list = { atmo(2, 0, nil, "1 1 1 1"), atmo(80, 0, nil, "1 1 1 1"), atmo(40, 0, true, "1 1 1 1") }
        local drawn, colors = frame(list, "atmo")
        T.eq(table.concat(drawn, " "), "video 2 80 40", "order as without")
        T.eq(colors[3][1], 1, "off: as set")
        AtmoLayer.shade = true
        drawn, colors = frame(list, "atmo")
        local Drawer = MGE.AtmoPlay.Drawer
        local factors = Drawer.shadeFactors(Drawer.SHADE_STRENGTH)
        T.near(colors[3][1], Drawer.shadeAt(factors, 80 * 80), 1e-9, "the far one faded")
        T.ok(colors[3][1] < colors[2][1] and colors[2][1] > 0.98, "the near one about as set")
        T.eq(colors[4][1] .. " " .. colors[4][3], Highlight.color[1] .. " " .. Highlight.color[3], "selected: plain")
        T.eq(colors[3][4], 1, "alpha kept")
    end)
end)

T.test("highlight: F1 (window hidden) draws the atmo culled, video first", function()
    run(function()
        local list = { atmo(10, 0), atmo(-10, 0), atmo(20, 0) }
        frame(list, "objects") -- sets the stubs up
        MGE.Main.window.displayed = false
        local order = {}
        draw_box_m = function(x) order[#order + 1] = x end
        MGE.Video = { draw = function(shown) order[#order + 1] = shown and "video" or "ghosted" end }
        MGE.isPlacing = function() return false end
        local Playable, drawGhosts = MGE.Playable, MGE.Playable and MGE.Playable.drawGhosts
        if Playable then Playable.drawGhosts = function() end end
        local ok, err = pcall(draw3d)
        if Playable then Playable.drawGhosts = drawGhosts end
        assert(ok, err)
        T.eq(table.concat(order, " "), "video 10 20", "hidden window: as played")
    end)
end)
