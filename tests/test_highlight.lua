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
    m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, det = -1e6, w = 1000, h = 1000 }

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
        local h = Highlight.color
        T.eq(colors[4][1] .. " " .. colors[4][3], (1 + h[1]) / 2 .. " " .. (1 + h[3]) / 2, "selected: tinted, not faded")
        T.eq(colors[3][4], 1, "alpha kept")
    end)
end)

T.test("highlight: selected atmo tinted by its own color; its own while the color picker is open", function()
    run(function()
        local list = { atmo(10, 0, true, "1 0 0 1"), atmo(20, 0, true, "0 1 0 1") }
        local _, colors = frame(list, "atmo")
        T.ok(colors[2][1] > colors[2][2] and colors[3][2] > colors[3][1], "each keeps its hue")
        list[1].props.color = "1 1 0 1" -- an edit shows while selected
        _, colors = frame(list, "atmo")
        T.ok(colors[2][2] > 0.1, "the new color")
        MGE.colorOverlay = {}
        _, colors = frame(list, "atmo")
        MGE.colorOverlay = nil
        T.eq(colors[2][1] .. " " .. colors[2][2] .. " " .. colors[2][3], "1 1 0", "picker open: own color")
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

T.test("highlight: atmo by cells draws what the per-object pass draws; selected last in list order", function()
    run(function()
        -- a grid over many cells, around and ahead of the camera (at 0 0 0 looking down +x)
        local list = {}
        for i = 0, 24 do
            for j = 0, 24 do list[#list + 1] = atmo(i * 6 - 30, j * 6 - 72) end
        end
        list[214].selected, list[263].selected, list[386].selected = true, true, true -- x 18, 30, 60
        local Playable = MGE.Playable
        ---The draws by cells, and by the per-object pass (the one used while props move)
        local function both(cap)
            local cells = frame(list, "atmo", cap)
            MGE.Playable = { moving = function() return true end, movedGhost = function(_, g) return g end,
                hiddenReal = function() return nil end, isHiddenReal = function() return false end }
            local ok, each = pcall(frame, list, "atmo", cap)
            MGE.Playable = Playable
            assert(ok, each)
            return cells, each
        end
        local function sorted(drawn)
            local out = {}
            for k = 2, #drawn - 3 do out[#out + 1] = tostring(drawn[k]) end
            table.sort(out)
            return table.concat(out, " "), table.concat({ drawn[#drawn - 2], drawn[#drawn - 1], drawn[#drawn] }, " ")
        end
        for _, cap in ipairs({ 100000, 23 }) do
            local cells, each = both(cap)
            local cellsSet, cellsTail = sorted(cells)
            local eachSet, eachTail = sorted(each)
            T.eq(#cells, #each, "max " .. cap .. ": as many")
            T.ok(#cells > 100 or cap < 100, "max " .. cap .. ": many cells on screen")
            T.eq(cellsSet, eachSet, "max " .. cap .. ": the same unselected ones")
            T.eq(cellsTail, "18 30 60", "max " .. cap .. ": selected last, in list order")
            T.eq(eachTail, cellsTail)
        end
    end)
end)

T.test("highlight: atmo cells follow edits (a new undo state), not a drag in progress", function()
    run(function()
        local list = { atmo(10, 0), atmo(-10, 0) }
        local History = MGE.History
        local states = { {} }
        MGE.History = { states = states, index = 1 }
        local ok, err = pcall(function()
            T.eq(table.concat(frame(list, "objects"), " "), "ghosted 10", "behind: not drawn")
            list[2].props.pos = "30 0 0" -- moved by an edit: a new undo state
            T.eq(table.concat(frame(list, "objects"), " "), "ghosted 10", "same state: the cells kept")
            states[2] = {}
            MGE.History.index = 2
            T.eq(table.concat(frame(list, "objects"), " "), "ghosted 10 30", "new state: in its new cell")
        end)
        MGE.History = History
        assert(ok, err)
    end)
end)

T.test("highlight: Generate preview takes Max draws first, on screen and nearest first; outlines only as room allows", function()
    run(function()
        local boxes = {}
        local function box(x) boxes[#boxes + 1] = { pos = { x, 0, 0 }, sides = { 1, 1, 1 }, frame = MGE.Mat3.IDENTITY } end
        box(-10) -- behind the camera
        for x = 29, 10, -1 do box(x) end -- 20 ahead, farthest first
        Highlight.preview = function() return boxes, {} end
        Utils3D = { MatrixToMatrixTB = function(m) return m end } -- the preview's rotation (restore puts it back)
        local outlines
        local function count(maxDraws)
            local drawn = {}
            local stubbed = draw_box_m
            frame({ atmo(100, 0) }, "objects", maxDraws) -- sets the stubs up
            outlines = 0
            draw_box_m = function(x, _, _, sx)
                if sx < 0 then outlines = outlines + 1 else drawn[#drawn + 1] = x end
            end
            draw3d()
            draw_box_m = stubbed
            return drawn
        end
        local ok, err = pcall(function()
            local drawn = count(40)
            T.eq(#drawn, 21, "20 pieces (the one behind skipped) and the atmo")
            T.eq(drawn[21], 100, "the preview before the atmo")
            T.eq(outlines, 19, "16 outlines first, 3 more with what the atmo left")
            drawn = count(37)
            T.eq(outlines, 16, "nothing left after the atmo: the first 16 only")
            T.eq(drawn[21], 100, "the atmo still drawn")
            drawn = count(5)
            T.eq(table.concat(drawn, " "), "10 11 12 13 14", "short of room: the nearest pieces, plain")
            T.eq(outlines, 0, "no room for outlines")
        end)
        Highlight.preview = nil
        assert(ok, err)
    end)
end)

T.test("highlight: a preview box with a shape draws that shape (event ghosts), fill then the outline", function()
    local calls = {}
    local saved3 = { draw_sphere_m = draw_sphere_m, draw_capsule_m = draw_capsule_m, set_color = set_color,
        draw_box_m = draw_box_m }
    draw_sphere_m = function(_, _, _, r) calls[#calls + 1] = "sphere " .. r end
    draw_capsule_m = function(_, _, _, length, r) calls[#calls + 1] = "pill " .. length .. " " .. r end
    draw_box_m = function(_, _, _, sx) calls[#calls + 1] = "box " .. sx end
    set_color = function() end
    local ok, err = pcall(function()
        local frame = MGE.Mat3.IDENTITY
        Highlight.drawBox({ shape = "sphere", pos = { 0, 0, 0 }, sides = { 0.5, 0.01, 0.01 }, frame = frame }, { 1, 1, 1 }, 0.2)
        Highlight.drawBox({ shape = "cylinder", pos = { 0, 0, 0 }, sides = { 0.5, 2, 0.01 }, frame = frame }, { 1, 1, 1 }, 0.2)
        Highlight.drawBox({ pos = { 0, 0, 0 }, sides = { 1, 1, 1 }, frame = frame }, { 1, 1, 1 }, 0.2)
        T.eq(table.concat(calls, ","), "sphere 0.5,sphere -0.52,pill 2 0.5,pill -2.02 -0.52,box 1,box -1.02",
            "radius / length from the sides; outline inside out")
    end)
    draw_sphere_m, draw_capsule_m, set_color, draw_box_m = saved3.draw_sphere_m, saved3.draw_capsule_m,
        saved3.set_color, saved3.draw_box_m
    assert(ok, err)
end)
