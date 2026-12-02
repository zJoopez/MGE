-- atmoplay/drawer.lua: which atmo shapes Atmo Play draws itself, the game keeps the rest; the on-screen test
local T = ...
local Drawer = ATMOPLAY.Drawer

T.test("drawer: plain shapes Atmo Play's, the rest the game's (with the header), visible 0 nowhere", function()
    local split = Drawer.split(T.lines([[
shader night
env_obj box
   shape box
   pos 1 2 3
   size 2 4 6
   color 255 128 0 1
   no_depth 1
   min_level 1
env_obj ball
   shape sphere
   pos 0 0 5
   sides 0.5 0 0
env_obj pill
   shape capsule
   pos 0 0 0
   sides 0.2 1 0
env_obj model
   shape custom tree
   pos 0 0 0
env_obj spinner
   shape box
   pos 0 0 0
   rotate 0 0 1
env_obj child
   shape box
   pos 1 0 0
   parent mom
env_obj mom
   shape box
   pos 0 0 0
env_obj hidden
   shape box
   pos 0 0 0
   visible 0
env_obj many
   shape box
   pos 0 0 0
   count 5]]))
    T.eq(split.own, 3, "box, ball, pill")
    T.eq(split.game, 5, "model, spinner, child, its parent, count")
    T.eq(split.hidden, 1, "visible 0")
    local game = table.concat(split.gameLines, "\n")
    T.ok(game:find("shader night", 1, true) ~= nil, "the header stays the game's")
    T.ok(game:find("env_obj mom", 1, true) ~= nil, "a parent stays with its child")
    T.ok(not game:find("env_obj box", 1, true), "a plain box isn't")
    local box = split.items[1]
    T.eq(box.shape, "box", "box")
    T.nearList(box.size, { 2, 4, 6 }, 1e-12, "size is sides")
    T.nearList(box.color, { 255 / 256, 128 / 256, 0, 1 }, 1e-12, "a 0-256 color as the game reads it")
    T.eq(box.noDepth, true, "no_depth")
    T.eq(split.items[3].shape, "capsule", "capsule")
    T.eq(split.items[1].index, 1, "atmo index (props match by it)")
end)

T.test("drawer: cells and shapes off screen are skipped; props drawn where they are, not while carried", function()
    local split = Drawer.split(T.lines([[
env_obj ahead
   shape box
   pos 10 0 0
env_obj behind
   shape box
   pos -10 0 0
env_obj prop
   shape box
   pos 5 0 0
   flag 0]]))
    local prop = { pos = { 20, 0, 0 }, rot = split.items[3].rot }
    local d = Drawer.new(split, { [3] = prop })
    -- a camera at the origin looking along +x, 1000 pixels a unit of sideways / depth, 1000 x 1000 screen
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local drawn = {}
    local saved = { set_color, draw_box_m }
    set_color = function() end
    draw_box_m = function(x) drawn[#drawn + 1] = x end
    local ok, err = pcall(function()
        T.eq(Drawer.draw(d, view), 2, "ahead and the prop, not behind")
        T.nearList(drawn, { 10, 20 }, 1e-12, "the prop where it is now")
        prop.entry = {}
        drawn = {}
        T.eq(Drawer.draw(d, view), 1, "a carried prop isn't drawn (its object shows)")
        T.eq(Drawer.draw(d, nil), 2, "no view: every static one")
        T.ok(not Drawer.onScreen(view, 10, 30, 0, 0.5), "far to the side: off screen")
        T.ok(Drawer.onScreen(view, 0.2, 30, 0, 0.5), "level with the camera: drawn (around it)")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: shapes outside the graphics level are dropped when read; no level keeps all", function()
    local lines = T.lines([[
env_obj low
   shape box
   pos 1 0 0
   max_level 0
env_obj mid
   shape box
   pos 2 0 0
   min_level 1
   max_level 1
env_obj high
   shape box
   pos 3 0 0
   min_level 2
env_obj always
   shape box
   pos 4 0 0]])
    local function xs(level)
        local out = {}
        for _, item in ipairs(Drawer.split(lines, nil, level).items) do out[#out + 1] = item.pos[1] end
        return table.concat(out, " ")
    end
    T.eq(xs(0), "1 4", "potato")
    T.eq(xs(1), "2 4", "level 1")
    T.eq(xs(2), "3 4", "level 2")
    T.eq(xs(nil), "1 2 3 4", "no level: all")
    T.eq(Drawer.split(lines, nil, 2).hidden, 2, "counted as not drawn")
end)

T.test("drawer: the nearest solid shapes on screen drawn near to far, props among them", function()
    local split = Drawer.split(T.lines([[
env_obj far
   shape box
   pos 90 0 0
env_obj near
   shape box
   pos 3 0 0
env_obj mid
   shape box
   pos 40 0 0
env_obj prop
   shape box
   pos 5 0 0
   flag 0]]))
    local prop = { pos = { 20, 0, 0 }, rot = split.items[4].rot }
    local d = Drawer.new(split, { [4] = prop })
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local drawn = {}
    local saved = { set_color, draw_box_m }
    set_color = function() end
    draw_box_m = function(x) drawn[#drawn + 1] = x end
    local ok, err = pcall(function()
        Drawer.draw(d, view)
        T.nearList(drawn, { 3, 20, 40, 90 }, 1e-12, "near to far, the prop where it is")
        drawn = {}
        T.eq(Drawer.draw(d, view, 2), 2, "max draws: two")
        T.nearList(drawn, { 3, 20 }, 1e-12, "the nearest two")
        drawn = {}
        T.eq(Drawer.draw(d, view, 0), 4, "0: all")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: solid near to far, then see-through far to near; max draws still picks the nearest", function()
    local split = Drawer.split(T.lines([[
env_obj glassNear
   shape box
   pos 3 0 0
   color 1 1 1 0.5
env_obj solidMid
   shape box
   pos 40 0 0
env_obj glassFar
   shape box
   pos 60 0 0
   color 1 1 1 0.5
env_obj solidNear
   shape box
   pos 10 0 0]]))
    local d = Drawer.new(split)
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local drawn = {}
    local saved = { set_color, draw_box_m }
    set_color = function() end
    draw_box_m = function(x) drawn[#drawn + 1] = x end
    local ok, err = pcall(function()
        Drawer.draw(d, view)
        T.nearList(drawn, { 10, 40, 60, 3 }, 1e-12, "solid near to far, then see-through far to near")
        drawn = {}
        Drawer.draw(d, view, 3)
        T.nearList(drawn, { 10, 40, 3 }, 1e-12, "max 3: the nearest three, same order rule")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: shade darkens shapes by distance in bands; off, or without a view, colors as set", function()
    local split = Drawer.split(T.lines([[
env_obj near
   shape box
   pos 1 0 0
   color 1 0.5 0.25 0.8
env_obj far
   shape box
   pos 200 0 0
   color 1 0.5 0.25 0.8
env_obj mid
   shape box
   pos 20 0 0
   color 1 0.5 0.25 0.8]]))
    local d = Drawer.new(split)
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local saved = { set_color, draw_box_m }
    local colors, at = {}, nil
    set_color = function(r, g, b, a) colors[#colors + 1] = { r, g, b, a } end
    draw_box_m = function(x) colors[#colors].x = colors[#colors].x or x end
    local ok, err = pcall(function()
        Drawer.draw(d, view, nil, Drawer.SHADE_STRENGTH)
        T.eq(#colors, 3, "a set_color per band (three bands here)")
        T.near(colors[1][1], 1 - Drawer.SHADE_STRENGTH, 1e-9, "the far one: full strength")
        T.near(colors[1][2], 0.5 * (1 - Drawer.SHADE_STRENGTH), 1e-9, "every channel")
        T.eq(colors[1][4], 0.8, "alpha kept")
        local factors = {}
        for b = 0, Drawer.SHADE_BANDS - 1 do factors[b] = 1 - Drawer.SHADE_STRENGTH * b / (Drawer.SHADE_BANDS - 1) end
        T.near(colors[2][1], Drawer.shadeAt(factors, 400), 1e-9, "20 away")
        local off = (1 - colors[2][1]) / Drawer.SHADE_STRENGTH
        T.ok(off >= 0.55 and off <= 0.7, "20 away: ~63% of the strength off (banded)")
        T.ok(1 - colors[3][1] < 0.1 * Drawer.SHADE_STRENGTH, "1 away: about as set")
        colors = {}
        Drawer.draw(d, view, nil, 0)
        T.eq(#colors, 1, "off: one color, set once")
        T.eq(colors[1][1] .. " " .. colors[1][2], "1 0.5", "as set")
        colors = {}
        Drawer.draw(d, nil, nil, Drawer.SHADE_STRENGTH)
        T.eq(colors[1][1], 1, "no view: no distances, as set")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: max draws over many cells: the nearest ones, as sorting every shape on screen gives", function()
    local lines = {}
    for i = 0, 29 do
        for j = 0, 29 do
            lines[#lines + 1] = "env_obj b" .. i .. "_" .. j
            lines[#lines + 1] = string.format("   pos %d %d %d", 5 + i * 7, j * 7 - 100, (i * 13 + j * 7) % 5)
        end
    end
    local d = Drawer.new(Drawer.split(lines))
    local view = { eye = { 0, 0, 2 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local saved = { set_color, draw_box_m }
    local drawn = {}
    set_color = function() end
    draw_box_m = function(x, y, z) drawn[#drawn + 1] = (x * x + y * y + (z - 2) ^ 2) end
    local ok, err = pcall(function()
        local all = Drawer.draw(d, view)
        local every = {}
        for i, v in ipairs(drawn) do every[i] = v end
        table.sort(every)
        for _, cap in ipairs({ 1, 37, 200, all, all + 50 }) do
            drawn = {}
            local n = Drawer.draw(d, view, cap)
            T.eq(n, math.min(cap, all), "max " .. cap .. ": how many")
            -- the same ones as the nearest of all (the order is near to far by buckets, not exact)
            local got = {}
            for i, v in ipairs(drawn) do got[i] = v end
            table.sort(got)
            local ok2 = true
            for i = 1, n do
                if math.abs(got[i] - every[i]) > 1e-9 then ok2 = false end
            end
            T.ok(ok2, "max " .. cap .. ": the nearest ones")
            T.ok(n == 0 or drawn[1] <= every[1] * 4 + 1, "max " .. cap .. ": a near one first")
        end
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: props always Atmo Play's (even with rcolor); alpha 0 drawn by nobody", function()
    local split = Drawer.split(T.lines([[
env_obj prop
   shape box
   pos 0 0 1
   rcolor 1 0 0 1
   flag 0
env_obj ghost
   shape box
   pos 0 0 0
   color 1 1 1 0
env_obj plain
   shape box
   pos 2 0 0]]), { [1] = {} })
    T.eq(split.own, 2, "the prop and the plain box")
    T.eq(split.items[1].index, 1, "the prop is Atmo Play's")
    T.eq(split.hidden, 1, "alpha 0: not drawn")
    T.ok(not table.concat(split.gameLines, "\n"):find("env_obj prop", 1, true), "not left to the game")
    local alone = Drawer.split(T.lines("env_obj prop\n   shape box\n   pos 0 0 1\n   rcolor 1 0 0 1\n   flag 0"))
    T.eq(alone.game, 1, "without props given: rcolor stays the game's")
end)

---A grid of boxes over several cells, a view at eye and looking at target (1920 x 1080, 940 pixels a unit at depth 1)
local function gridAndView()
    local lines = {}
    for i = 0, 19 do
        for j = 0, 19 do
            lines[#lines + 1] = "env_obj g" .. i .. "_" .. j
            lines[#lines + 1] = string.format("   pos %d %d %d", i * 5 - 40, j * 5 - 40, (i + j) % 3)
            lines[#lines + 1] = "   sides 1 2 1"
        end
    end
    local function view(eye, target)
        local f = { target[1] - eye[1], target[2] - eye[2], target[3] - eye[3] }
        local l = math.sqrt(f[1] ^ 2 + f[2] ^ 2 + f[3] ^ 2)
        f = { f[1] / l, f[2] / l, f[3] / l }
        local rl = math.sqrt(f[2] ^ 2 + f[1] ^ 2)
        local r = { f[2] / rl, -f[1] / rl, 0 }
        local u = { r[2] * f[3] - r[3] * f[2], r[3] * f[1] - r[1] * f[3], r[1] * f[2] - r[2] * f[1] }
        return { eye = eye, forward = f, right = r, up = u, cx = 960, cy = 540, m11 = 940, m12 = 0, m21 = 0,
            m22 = -940, w = 1920, h = 1080 }
    end
    return Drawer.new(Drawer.split(lines)), view
end

T.test("drawer: a cell all on screen draws all its shapes untested; the drawn are those each shape's test passes", function()
    local d, view = gridAndView()
    local saved = { set_color, draw_box_m }
    local drawn = {}
    set_color = function() end
    draw_box_m = function(x, y, z) drawn[#drawn + 1] = x .. " " .. y .. " " .. z end
    local ok, err = pcall(function()
        for _, spot in ipairs({ { { 0, -160, 120 }, { 0, 0, 0 } }, { { -60, -60, 3 }, { 0, 0, 0 } },
            { { 0, 0, 2 }, { 10, 3, 2 } }, { { 100, 0, 30 }, { -20, 10, 0 } } }) do
            local v = view(spot[1], spot[2])
            local want = {}
            for _, cell in ipairs(d.cellList) do
                for _, item in ipairs(cell.items) do
                    local p = item.pos
                    if Drawer.onScreen(v, p[1], p[2], p[3], item.radius) then want[#want + 1] = p[1] .. " " .. p[2] .. " " .. p[3] end
                end
            end
            drawn = {}
            Drawer.draw(d, v)
            table.sort(want)
            table.sort(drawn)
            T.eq(table.concat(drawn, ","), table.concat(want, ","), "from " .. table.concat(spot[1], " "))
        end
        local inside = 0
        local far = view({ 0, -160, 120 }, { 0, 0, 0 })
        for _, cell in ipairs(d.cellList) do
            if Drawer.allOnScreen(far, cell.pos[1], cell.pos[2], cell.pos[3], cell.radius) then inside = inside + 1 end
        end
        T.ok(inside > 0, "zoomed out: some cells all on screen")
        T.ok(not Drawer.allOnScreen(far, 0, 0, 0, 1000), "bigger than the screen: not all on it")
        T.ok(not Drawer.allOnScreen(far, 0, -160, 120, 1), "around the eye: not all on it")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: a still camera draws the last list again without culling; it culls again when anything changes", function()
    local d, view = gridAndView()
    local saved = { set_color, draw_box_m }
    local drawn = {}
    set_color = function() end
    draw_box_m = function(x, y, z) drawn[#drawn + 1] = x .. " " .. y .. " " .. z end
    local ok, err = pcall(function()
        local function frame(v, cap)
            drawn = {}
            local before = d.collected or 0
            local n = Drawer.draw(d, v, cap)
            return (d.collected or 0) - before, table.concat(drawn, ","), n
        end
        local spot = { { -60, -60, 3 }, { 0, 0, 0 } }
        local culled, first = frame(view(spot[1], spot[2]), 50)
        T.eq(culled, 1)
        local again, same = frame(view(spot[1], spot[2]), 50) -- a new table, the same view
        T.eq(again, 0, "still: not culled again")
        T.eq(same, first, "the same shapes in the same order")
        T.eq(frame(view({ -60 + 5e-5, -60, 3 }, spot[2]), 50), 0, "a rounding jitter: still")
        T.eq(frame(view({ -59.9, -60, 3 }, spot[2]), 50), 1, "moved: culled")
        T.eq(frame(view({ -59.9, -60, 3 }, spot[2]), 20), 1, "another max draws: culled")
        local v = view({ -59.9, -60, 3 }, spot[2])
        T.eq(frame(v, 20), 0)
        v.eye[1], v.forward[2] = 10, 0.5 -- the same table changed in place
        T.eq(frame(v, 20), 1, "a view changed in place: culled")
        T.eq(frame(nil, 20), 1, "no view: always culled")
        T.eq(frame(nil, 20), 1)
        local other = gridAndView()
        Drawer.draw(other, v, 20)
        T.eq(frame(v, 20), 1, "another drawer drew in between: culled")
        -- props move: culled every frame
        local split = Drawer.split(T.lines("env_obj a\n   shape box\n   pos 5 0 0\nenv_obj p\n   shape box\n   pos 6 0 0"))
        local prop = { pos = { 6, 0, 0 }, rot = split.items[2].rot }
        local withProp = Drawer.new(split, { [2] = prop })
        local still = view({ 0, 0, 0.5 }, { 1, 0, 0.5 })
        Drawer.draw(withProp, still)
        local before = withProp.collected
        Drawer.draw(withProp, still)
        T.eq(withProp.collected - before, 1, "with props: culled every frame")
        Drawer.release()
        T.eq(frame(view(spot[1], spot[2]), 50), 1, "after release: culled")
    end)
    set_color, draw_box_m = saved[1], saved[2]
    assert(ok, err)
end)

T.test("drawer: shade bands stepped from the last shape's match the formula's, in any order", function()
    local factors = Drawer.shadeFactors(Drawer.SHADE_STRENGTH)
    local limits = Drawer.shadeLimits()
    T.eq(#limits, Drawer.SHADE_BANDS - 1)
    local dists = {}
    for i = 1, 3000 do dists[i] = (i * 0.07) ^ 2 end -- out to 210 units: past the last band
    local function check(order, label)
        local band, ok = 0, true
        for _, dist in ipairs(order) do
            band = Drawer.shadeBand(limits, band, dist)
            if factors[band] ~= Drawer.shadeAt(factors, dist) then ok = false end
        end
        T.ok(ok, label)
    end
    check(dists, "near to far")
    local reversed = {}
    for i = #dists, 1, -1 do reversed[#reversed + 1] = dists[i] end
    check(reversed, "far to near")
    local seed, shuffled = 7, {}
    for i = 1, 500 do
        seed = (seed * 1103515245 + 12345) % 2147483648
        shuffled[i] = dists[seed % #dists + 1]
    end
    check(shuffled, "jumping about")
end)

T.test("drawer: max draws reached exactly within a cell: the threshold is the farthest kept, nearer shapes later still drawn", function()
    local Drawer = ATMOPLAY.Drawer
    local rot = { r0=1,r1=0,r2=0,r3=0,r4=0,r5=1,r6=0,r7=0,r8=0,r9=0,r10=1,r11=0,r12=0,r13=0,r14=0,r15=1 }
    local white = { 1, 1, 1, 1 }
    local function item(x) return { shape = "box", pos = { x, 0, 0 }, size = { 0.1, 0.1, 0.1 }, rot = rot, color = white, radius = 0.1 } end
    local function cell(xs, near)
        local c = { items = {}, pos = { near, 0, 0 }, radius = 0.5 }
        for _, x in ipairs(xs) do c.items[#c.items + 1] = item(x) end
        return c
    end
    -- cell A holds exactly cap=4 shapes, its farthest (30) placed before 29.99; cell B a shape at 29.995
    local d = { cellList = { cell({ 10, 20, 30, 29.99 }, 20), cell({ 29.995 }, 29.995) }, moving = {}, count = 5, drawn = 0 }
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 960, cy = 540,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1920, h = 1080 }
    local saved = { draw_box_m, set_color }
    local xs = {}
    draw_box_m = function(x) xs[#xs + 1] = x end
    set_color = function() end
    Drawer.draw(d, view, 4, 0)
    draw_box_m, set_color = saved[1], saved[2]
    table.sort(xs)
    local out = {}
    for _, x in ipairs(xs) do out[#out + 1] = tostring(x) end
    T.eq(table.concat(out, " "), "10 20 29.99 29.995", "the nearest 4")
end)

T.test("drawer: which own objects are taken; static solid ones without a model", function()
    local names = { "get_obj_pos", "get_obj_flag", "get_obj_color" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    -- 0-based: 0 plain, 1 hidden line, 2 model, 3 visible line, 4 dynamic, 5 see-through, 6 table color alpha 0,
    -- 7 not in the world, 8 color unreadable (white)
    local flag = { [0] = 8, 8, 8, 9, 0, 8, 8, nil, 8 }
    local alpha = { [0] = 1, 1, 1, 1, 1, 0.5, 0, nil, 1 }
    get_obj_pos = function(id) if id ~= 7 then return 0, 0, 0 end end
    get_obj_flag = function(id) return flag[id] end
    get_obj_color = function(id)
        if id == 8 then error("no color") end
        if id == 6 then return { 1, 1, 1, alpha[id] } end
        return 1, 1, 1, alpha[id]
    end
    local ok, err = pcall(function()
        local own = {}
        for i = 1, 9 do own[i] = { id = i } end
        own[2].visible, own[3].model, own[4].visible = "0", true, "1"
        local taken, left = Drawer.objectsToTake(own)
        T.eq(table.concat(taken, " "), "0 3 8", "visible by their line, no model, static (any other bits), solid")
        T.eq(table.concat(left, " "), "2 4 5 6", "the game keeps the model, the dynamic and see-through ones")
        local none, noneLeft = Drawer.objectsToTake(nil)
        T.eq(#none + #noneLeft, 0, "no own objects")
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    assert(ok, err)
end)

T.test("drawer: the mod's objects share Max draws with the atmo, nearest first; the game's own take theirs", function()
    local split = Drawer.split(T.lines([[
env_obj near
   shape box
   pos 10 0 0
env_obj far
   shape box
   pos 30 0 0]]))
    local d = Drawer.new(split)
    d.objects = { 0, 1 } -- one at x 20, one at x 50
    local objects = { [0] = 20, [1] = 50, [2] = 5, [3] = -40 } -- 2, 3: the game's (3 behind the eye)
    local view = { eye = { 0, 0, 0 }, forward = { 1, 0, 0 }, right = { 0, -1, 0 }, up = { 0, 0, 1 }, cx = 500, cy = 500,
        m11 = 1000, m12 = 0, m21 = 0, m22 = -1000, w = 1000, h = 1000 }
    local names = { "set_color", "draw_box_m", "get_obj_pos", "get_obj_sides", "get_obj_shape", "get_obj_rot",
        "get_obj_color" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local drawn = {}
    set_color = function() end
    draw_box_m = function(x) drawn[#drawn + 1] = x end
    get_obj_pos = function(id) if objects[id] then return objects[id], 0, 0 end end
    get_obj_sides = function() return 1, 1, 1 end
    get_obj_shape = function() return 1 end
    get_obj_rot = function() return { 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1 } end
    get_obj_color = function() return { 1, 1, 1, 1 } end
    local ok, err = pcall(function()
        T.eq(Drawer.draw(d, view, 2), 2, "two draws")
        table.sort(drawn)
        T.eq(table.concat(drawn, " "), "10 20", "the near atmo shape and the nearer object, not the far ones")
        drawn = {}
        T.eq(Drawer.draw(d, view, 10), 4, "room for all")
        T.eq(Drawer.share(3, 2, function(i) return ({ 1, 4 })[i] end, 2, function(k) return ({ 2, 3 })[k] end), 2,
            "share: objects 2 and 3 beat atmo 4")
        d.gameObjects = { 2, 3 }
        drawn = {}
        T.eq(Drawer.draw(d, view, 2), 1, "the game's object on screen takes one of Max draws")
        T.eq(table.concat(drawn, " "), "10", "the nearest of ours in the room left")
        drawn = {}
        T.eq(Drawer.draw(d, view, 1), 0, "no room left: nothing drawn")
        T.eq(#drawn, 0, "nothing drawn")
        T.eq(Drawer.draw(d, view, 0), 4, "Max draws off: all, no reserve")
        d.gameObjects = nil
    end)
    for _, n in ipairs(names) do _G[n] = saved[n] end
    assert(ok, err)
end)
