require("toriui.uielement3d")

local ModData = MGE.ModData
local SHAPE = MGE.SHAPE

local Highlight = {
    color = { 0.0, 0.333, 1.0 },
    fillAlpha = 0.25,
    previewColor = { 1.0, 0.6, 0.0 },
    previewAlpha = 0.2,
    preview = nil,
    placement = nil,
    lastPreview = 0,
    errorShown = false,
}
MGE.Highlight = Highlight

local function toMatrixTB(m)
    return Utils3D.MatrixToMatrixTB({
        m[1][1], m[1][2], m[1][3], 0,
        m[2][1], m[2][2], m[2][3], 0,
        m[3][1], m[3][2], m[3][3], 0,
    })
end

Highlight.toMatrixTB = toMatrixTB

local rotCache = setmetatable({}, { __mode = "k" })

local function rotOf(box)
    local rot = box.rotTB or rotCache[box.frame]
    if not rot then
        rot = toMatrixTB(box.frame)
        rotCache[box.frame] = rot
    end
    return rot
end

local function setColor(c, alpha)
    set_color(c[1], c[2], c[3], alpha)
end

function Highlight.drawBox(box, color, fillAlpha, outline, grow)
    local p, s, c = box.pos, box.sides, color
    grow = grow or 0
    local rot = rotOf(box)
    if fillAlpha > 0 then
        setColor(c, fillAlpha)
        draw_box_m(p[1], p[2], p[3], s[1] + grow, s[2] + grow, s[3] + grow, rot)
    end
    if outline ~= false then
        setColor(c, 1.0)
        draw_box_m(p[1], p[2], p[3], -(s[1] + 0.02), -(s[2] + 0.02), -(s[3] + 0.02), rot)
    end
end

local function drawPreviewBox(box, fillOnly)
    Highlight.drawBox(box, Highlight.previewColor, Highlight.previewAlpha, not fillOnly)
end

local function getObjRotTB(id)
    local rot = get_obj_rot(id)
    if type(rot) ~= "table" then return nil end
    return Utils3D.MatrixToMatrixTB(rot)
end

local colorByLine = {}

local function colorOf(obj)
    local line = obj.props.color or "1 1 1 1"
    local c = colorByLine[line]
    if c then return c end
    c = {}
    for n in tostring(line):gmatch("%S+") do c[#c + 1] = tonumber(n) or 1 end
    for k = 1, 4 do c[k] = math.min(math.max(c[k] or 1, 0), 1) end
    colorByLine[line] = c
    return c
end

local GROW = 0.01

local function drawShapeHighlight(shape, x, y, z, sx, sy, sz, rot, color, fillOnly)
    local c = color
    set_color(c[1], c[2], c[3], Highlight.fillAlpha)
    if shape == "sphere" then
        draw_sphere_m(x, y, z, sx + 0.01, rot)
        if fillOnly then return end
        set_color(c[1], c[2], c[3], 1.0)
        draw_sphere_m(x, y, z, -(sx + 0.02), rot)
    elseif shape == "box" then
        draw_box_m(x, y, z, sx + 0.02, sy + 0.02, sz + 0.01, rot)
        if fillOnly then return end
        set_color(c[1], c[2], c[3], 1.0)
        draw_box_m(x, y, z, -(sx + 0.04), -(sy + 0.04), -(sz + 0.02), rot)
    else
        draw_capsule_m(x, y, z, sy + 0.01, sx + 0.01, rot)
        if fillOnly then return end
        set_color(c[1], c[2], c[3], 1.0)
        draw_capsule_m(x, y, z, -(sy + 0.02), -(sx + 0.02), rot)
    end
end

local SELECTED_ALPHA = 0.75
local SELECTED_TINT = 0.5

local tintOf = setmetatable({}, { __mode = "k" })

local function tinted(c)
    local t = tintOf[c]
    if t then return t end
    local h, k = Highlight.color, SELECTED_TINT
    t = { c[1] + (h[1] - c[1]) * k, c[2] + (h[2] - c[2]) * k, c[3] + (h[3] - c[3]) * k, c[4] }
    tintOf[c] = t
    return t
end

local view = nil

local scaleView, viewScale = nil, 0.0

local function onScreen(g)
    local v = view
    if not v then return true end
    if v ~= scaleView then
        scaleView, viewScale = v, math.sqrt(v.m11 * v.m11 + v.m21 * v.m21) * 1.5
    end
    local e, f = v.eye, v.forward
    local rx, ry, rz = g.pos[1] - e[1], g.pos[2] - e[2], g.pos[3] - e[3]
    local r = g.radius or 0
    local depth = rx * f[1] + ry * f[2] + rz * f[3]
    if depth < -r then return false end
    if depth <= r then return true end
    local a = (rx * v.right[1] + ry * v.right[2] + rz * v.right[3]) / depth
    local b = (rx * v.up[1] + ry * v.up[2] + rz * v.up[3]) / depth
    local x, y = v.cx + v.m11 * a + v.m12 * b, v.cy + v.m21 * a + v.m22 * b
    local sr = r / depth * viewScale + 8
    return x + sr >= 0 and x - sr <= WIN_W and y + sr >= 0 and y - sr <= WIN_H
end

local ghostProbe = { pos = { 0, 0, 0 }, radius = 0 }

local function ghostOnScreen(x, y, z, r)
    local p = ghostProbe.pos
    p[1], p[2], p[3], ghostProbe.radius = x, y, z, r
    return onScreen(ghostProbe)
end

local visG, visC, visA, visGrow, visDist, visOrder = {}, {}, {}, {}, {}, {}
local visN = 0
local sortDist = visDist
local function nearerSort(i, j) return sortDist[i] < sortDist[j] end

local BUCKETS = 256
local bucketCount, bucketEnd, visKey, boundary = {}, {}, {}, {}

local function orderNearestIn(dist, order, n, most)
    if n == 0 then return end
    local sqrt, lo, hi = math.sqrt, math.huge, 0
    for i = 1, n do
        local d = sqrt(dist[i])
        visKey[i] = d
        if d < lo then lo = d end
        if d > hi then hi = d end
    end
    local scale = hi > lo and (BUCKETS - 1e-9) / (hi - lo) or 0
    for b = 1, BUCKETS do bucketCount[b] = 0 end
    for i = 1, n do
        local b = math.floor((visKey[i] - lo) * scale) + 1
        visKey[i] = b
        bucketCount[b] = bucketCount[b] + 1
    end
    local at = 1
    for b = 1, BUCKETS do
        bucketEnd[b] = at
        at = at + bucketCount[b]
    end
    for i = 1, n do
        local b = visKey[i]
        local slot = bucketEnd[b]
        order[slot] = i
        bucketEnd[b] = slot + 1
    end
    if most >= n then return end
    local b = 1
    while bucketEnd[b] <= most do b = b + 1 end
    local first, last = bucketEnd[b] - bucketCount[b], bucketEnd[b] - 1
    local m = 0
    for k = first, last do
        m = m + 1
        boundary[m] = order[k]
    end
    for k = #boundary, m + 1, -1 do boundary[k] = nil end
    sortDist = dist
    table.sort(boundary, nearerSort)
    for k = 1, m do order[first + k - 1] = boundary[k] end
end

local function orderNearest(n, most) orderNearestIn(visDist, visOrder, n, most) end
local visCut = math.huge
local CUT_MARGIN = 2
local pendingDist = 0

local function nearEnough(g)
    local e = view and view.eye
    if not e then
        pendingDist = 0
        return true
    end
    local p = g.pos
    local dx, dy, dz = p[1] - e[1], p[2] - e[2], p[3] - e[3]
    pendingDist = dx * dx + dy * dy + dz * dz
    return pendingDist < visCut
end

local function addVisible(g, c, alpha, grow)
    visN = visN + 1
    local n = visN
    visG[n], visC[n], visA[n], visGrow[n], visOrder[n], visDist[n] = g, c, alpha, grow or 0, n, pendingDist
end

local selG, selC, selA, selGrow = {}, {}, {}, {}
local selN = 0

local ready = { list = nil, count = 0, state = nil, ghosts = {}, cells = {} }
local CELL = 16

local function cellsOf(ghosts)
    local byKey, cells = {}, {}
    for i, g in ipairs(ghosts) do
        if g then
            local p, r = g.pos, g.radius or 0
            local key = math.floor(p[1] / CELL) .. " " .. math.floor(p[2] / CELL)
            local cell = byKey[key]
            if not cell then
                cell = { indices = {}, lo = { math.huge, math.huge, math.huge }, hi = { -math.huge, -math.huge, -math.huge } }
                byKey[key] = cell
                cells[#cells + 1] = cell
            end
            cell.indices[#cell.indices + 1] = i
            for k = 1, 3 do
                if p[k] - r < cell.lo[k] then cell.lo[k] = p[k] - r end
                if p[k] + r > cell.hi[k] then cell.hi[k] = p[k] + r end
            end
        end
    end
    for _, cell in ipairs(cells) do
        local lo, hi = cell.lo, cell.hi
        cell.pos = { (lo[1] + hi[1]) / 2, (lo[2] + hi[2]) / 2, (lo[3] + hi[3]) / 2 }
        cell.radius = math.sqrt((hi[1] - lo[1]) ^ 2 + (hi[2] - lo[2]) ^ 2 + (hi[3] - lo[3]) ^ 2) / 2
    end
    return cells
end

local function readyGhosts(list)
    local History = MGE.History
    local state = History and History.states and History.states[History.index]
    if state and ready.list == list and ready.count == #list and ready.state == state then
        return ready.ghosts, ready.cells
    end
    local AtmoLayer = MGE.AtmoLayer
    local ghosts = {}
    for i, obj in ipairs(list) do ghosts[i] = AtmoLayer.ghost(obj) or false end
    ready.list, ready.count, ready.state, ready.ghosts, ready.cells = list, #list, state, ghosts, cellsOf(ghosts)
    return ghosts, ready.cells
end

local function allOnScreen(c)
    local v = view
    if not v then return true end
    local e, f = v.eye, v.forward
    local rx, ry, rz = c.pos[1] - e[1], c.pos[2] - e[2], c.pos[3] - e[3]
    local depth = rx * f[1] + ry * f[2] + rz * f[3]
    if depth <= c.radius then return false end
    if v ~= scaleView then
        scaleView, viewScale = v, math.sqrt(v.m11 * v.m11 + v.m21 * v.m21) * 1.5
    end
    local a = (rx * v.right[1] + ry * v.right[2] + rz * v.right[3]) / depth
    local b = (rx * v.up[1] + ry * v.up[2] + rz * v.up[3]) / depth
    local x, y = v.cx + v.m11 * a + v.m12 * b, v.cy + v.m21 * a + v.m22 * b
    local sr = c.radius / depth * viewScale * 1.5
    return x - sr >= 0 and x + sr <= WIN_W and y - sr >= 0 and y + sr <= WIN_H
end

local function collectAtmo(full, plain, most)
    local AtmoLayer = MGE.AtmoLayer
    local list = ModData.parsed.atmo or {}
    local ghosts, cells = readyGhosts(list)
    local moved = MGE.Playable and MGE.Playable.moving() and MGE.Playable.movedGhost
    visN, selN = 0, 0
    local selecting = full and not plain
    local grow = selecting and GROW or 0
    local faintColor, faintAlpha = AtmoLayer.color, AtmoLayer.alpha
    if selecting then
        local live = AtmoLayer.live
        for i, atmoObj in ipairs(list) do
            if selN >= most then return end
            local g = atmoObj.selected and ghosts[i] or nil
            if g and moved then g = moved(i, g) end
            if g and live then g = AtmoLayer.liveGhost(g, live, atmoObj) end
            if g and onScreen(g) then
                selN = selN + 1
                local c = colorOf(atmoObj)
                selG[selN], selC[selN], selA[selN], selGrow[selN] = g, c, math.max(c[4], SELECTED_ALPHA), grow
            end
        end
    end
    local function take(i, g, inside)
        local atmoObj = list[i]
        if selecting and atmoObj.selected then return end
        if not (nearEnough(g) and (inside or onScreen(g))) then return end
        if full then
            local c = colorOf(atmoObj)
            addVisible(g, c, c[4], grow)
        else
            addVisible(g, faintColor, faintAlpha)
        end
    end
    if moved or not view then
        for i in ipairs(list) do
            local g = ghosts[i] or nil
            if g and moved then g = moved(i, g) end
            if g then take(i, g, false) end
        end
        return
    end
    local e = view.eye
    local ex, ey, ez, cut = e[1], e[2], e[3], visCut
    for _, cell in ipairs(cells) do
        local p = cell.pos
        local dx, dy, dz = p[1] - ex, p[2] - ey, p[3] - ez
        local near = math.sqrt(dx * dx + dy * dy + dz * dz) - cell.radius
        if (near <= 0 or near * near < cut) and onScreen(cell) then
            local inside = allOnScreen(cell)
            local indices = cell.indices
            for k = 1, #indices do
                local i = indices[k]
                local atmoObj = list[i]
                if not (selecting and atmoObj.selected) then
                    local g = ghosts[i]
                    local q = g.pos
                    local gx, gy, gz = q[1] - ex, q[2] - ey, q[3] - ez
                    local dist = gx * gx + gy * gy + gz * gz
                    if dist < cut and (inside or onScreen(g)) then
                        local n = visN + 1
                        visN = n
                        visG[n], visOrder[n], visDist[n] = g, n, dist
                        if full then
                            local c = colorByLine[atmoObj.props.color or "1 1 1 1"] or colorOf(atmoObj)
                            visC[n], visA[n], visGrow[n] = c, c[4], grow
                        else
                            visC[n], visA[n], visGrow[n] = faintColor, faintAlpha, 0
                        end
                    end
                end
            end
        end
    end
end

local objectsOn, objectIds = {}, {}
local probe = { pos = { 0, 0, 0 }, radius = 0 }

local function objectShows(x, y, z, r)
    local p = probe.pos
    p[1], p[2], p[3], probe.radius = x, y, z, r
    return onScreen(probe)
end

local function collectObjects()
    local hidden = MGE.AtmoLayer.hiddenObjects()
    if not hidden then return 0 end
    local n = 0
    for id in pairs(hidden) do
        n = n + 1
        objectIds[n] = id
    end
    for i = #objectIds, n + 1, -1 do objectIds[i] = nil end
    return MGE.AtmoPlay.Drawer.collectObjects(objectIds, view and view.eye, objectShows, objectsOn)
end

local function countGameObjects()
    local Shape, hidden = MGE.Shape, MGE.AtmoLayer.hiddenObjects() or {}
    local n = 0
    for _, obj in ipairs(ModData.parsed.env_obj) do
        local id = obj.id - 1
        if obj.props.visible ~= "0" and not hidden[id] then
            local x, y, z = get_obj_pos(id)
            if x then
                local sx, sy, sz = get_obj_sides(id)
                if objectShows(x, y, z, Shape.radius(sx, sy, sz, Shape.nameOf(get_obj_shape(id)))) then n = n + 1 end
            end
        end
    end
    return n
end

local function drawObjects(n)
    local Drawer, alpha = MGE.AtmoPlay.Drawer, MGE.AtmoLayer.seeThroughAlpha
    for k = 1, n do Drawer.drawObject(objectsOn[k], alpha) end
end

local frameRoom = math.huge

local function drawAtmo(full, plain, objects, beforeDraw)
    local most = frameRoom
    if not view then visCut = math.huge end
    collectAtmo(full, plain, most)
    local room = most - math.min(selN, most)
    if visN < room and visCut < math.huge then
        visCut = math.huge
        collectAtmo(full, plain, most)
        room = most - math.min(selN, most)
    end
    local n = visN
    for i = #visOrder, n + 1, -1 do visOrder[i] = nil end
    if view and room > 0 then orderNearest(n, room) end
    if n > room then n = room end
    if not view then
        visCut = math.huge
    elseif room <= 0 then
        visCut = 0
    else
        visCut = visN >= room and visDist[visOrder[room]] * CUT_MARGIN + 1 or math.huge
    end
    local objectsShown = 0
    if objects and objects > 0 then objectsShown = math.max(math.min(objects, room - n), 0) end
    if beforeDraw then beforeDraw(n + math.min(selN, most) + objectsShown) end
    local lastC, lastA, lastK = nil, nil, 1
    local setColorNow, box, sphere, capsule = set_color, draw_box_m, draw_sphere_m, draw_capsule_m
    local function draw(g, c, alpha, grow, k)
        local shape = g.shape
        if shape == "box" and alpha <= 0 then return end
        if c ~= lastC or alpha ~= lastA or k ~= lastK then
            setColorNow(c[1] * k, c[2] * k, c[3] * k, alpha)
            lastC, lastA, lastK = c, alpha, k
        end
        local rot = g.rotTB
        if not rot then
            rot = rotOf(g)
            g.rotTB = rot
        end
        local p, s = g.pos, g.sides
        if shape == "box" then
            box(p[1], p[2], p[3], s[1] + grow, s[2] + grow, s[3] + grow, rot)
        elseif shape == "sphere" then
            sphere(p[1], p[2], p[3], s[1] + grow / 2, rot)
        else
            capsule(p[1], p[2], p[3], s[2], s[1] + grow / 2, rot)
        end
    end
    local Drawer = MGE.AtmoPlay.Drawer
    local factors = view and MGE.AtmoLayer.shade and Drawer.shadeFactors(Drawer.SHADE_STRENGTH) or nil
    local limits, band, shadeBand = Drawer.shadeLimits(), 0, Drawer.shadeBand
    local seeThrough = false
    for k = 1, n do
        local i = visOrder[k]
        if full and visA[i] < 1 then
            seeThrough = true
        else
            local shade = 1
            if factors then
                band = shadeBand(limits, band, visDist[i])
                shade = factors[band]
            end
            draw(visG[i], visC[i], visA[i], visGrow[i], shade)
        end
    end
    for k = seeThrough and n or 0, 1, -1 do
        local i = visOrder[k]
        if visA[i] < 1 then
            local shade = 1
            if factors then
                band = shadeBand(limits, band, visDist[i])
                shade = factors[band]
            end
            draw(visG[i], visC[i], visA[i], visGrow[i], shade)
        end
    end
    local own = MGE.colorOverlay ~= nil
    for k = 1, math.min(selN, most) do
        local c = selC[k]
        draw(selG[k], own and c or tinted(c), selA[k], selGrow[k], 1)
    end
    drawObjects(objectsShown)
    visN, selN = 0, 0
end

local function drawObjectHighlight(id, color, fillOnly)
    local x, y, z = get_obj_pos(id)
    if x == nil then return end
    local sx, sy, sz = get_obj_sides(id)
    local shape = get_obj_shape(id)
    drawShapeHighlight(MGE.Shape.nameOf(shape), x, y, z, sx, sy, sz, getObjRotTB(id), color or Highlight.color, fillOnly)
end

local function highlightPlan(count, room)
    room = math.max(0, room)
    if count * 2 <= room then return false, count end
    return true, math.min(count, room)
end

local function startRoom(reserved)
    local most = MGE.AtmoLayer.maxDraws
    if not (most and most > 0) then most = math.huge end
    frameRoom = math.max(most - reserved, 0)
end

local function takeRoom(count)
    local fillOnly, drawn = highlightPlan(count, frameRoom)
    frameRoom = frameRoom - drawn * (fillOnly and 1 or 2)
    return fillOnly, drawn
end

local function drawBodyHighlight(player, id, c, f, at, sides)
    f = f or 1
    local b = get_body_info(player, id)
    local p, rot = at and at(b.pos.x, b.pos.y, b.pos.z) or b.pos, b.rot
    local s = sides and { x = sides[1], y = sides[2], z = sides[3] }
        or { x = b.sides.x * f, y = b.sides.y * f, z = b.sides.z * f }
    set_color(c[1], c[2], c[3], Highlight.fillAlpha)
    if b.shape == SHAPE.SPHERE then
        draw_sphere_m(p.x, p.y, p.z, s.x + 0.01, rot)
        set_color(c[1], c[2], c[3], 1.0)
        draw_sphere_m(p.x, p.y, p.z, -(s.x + 0.02), rot)
    elseif b.shape == SHAPE.CAPSULE then
        draw_capsule_m(p.x, p.y, p.z, s.y + 0.01, s.x + 0.01, rot)
        set_color(c[1], c[2], c[3], 1.0)
        draw_capsule_m(p.x, p.y, p.z, -(s.y + 0.02), -(s.x + 0.02), rot)
    else
        draw_box_m(p.x, p.y, p.z, s.x + 0.02, s.y + 0.02, s.z + 0.02, rot)
        set_color(c[1], c[2], c[3], 1.0)
        draw_box_m(p.x, p.y, p.z, -(s.x + 0.04), -(s.y + 0.04), -(s.z + 0.04), rot)
    end
end

local function drawPlayerHighlight(player, scale)
    local c = scale and Highlight.previewColor or Highlight.color
    local f = scale and scale.factor or 1
    local function at(x, y, z)
        if not scale then return { x = x, y = y, z = z } end
        local q = scale.pivot
        return { x = q[1] + (x - q[1]) * f, y = q[2] + (y - q[2]) * f, z = q[3] + (z - q[3]) * f }
    end
    local Players = MGE.Players
    for _, part in ipairs(Players.parts(player, "body")) do drawBodyHighlight(player, part.id, c, f, at) end
    set_color(c[1], c[2], c[3], Highlight.fillAlpha)
    for _, part in ipairs(Players.parts(player, "joint")) do
        local id = part.id
        local x, y, z = get_joint_pos(player, id)
        if x then
            local p = at(x, y, z)
            draw_sphere(p.x, p.y, p.z, (get_joint_radius(player, id) or 0.1) * f + 0.01)
        end
    end
end

local JOINT_ANCHOR_RADIUS = 0.12
Highlight.anchorPickRadius = JOINT_ANCHOR_RADIUS * 2

local function drawAnchor(x, y, z, faint, noHalo)
    local c = Highlight.previewColor
    set_color(c[1], c[2], c[3], faint and 0.35 or 1.0)
    draw_sphere(x, y, z, JOINT_ANCHOR_RADIUS)
    if noHalo then return end
    set_color(c[1], c[2], c[3], faint and 0.1 or 0.3)
    draw_sphere(x, y, z, JOINT_ANCHOR_RADIUS * 2)
end

local function drawJointAnchor(joint, faint)
    local p = MGE.Joints.anchorOf(joint)
    if p then drawAnchor(p[1], p[2], p[3], faint) end
end

local edKind, edRef, edDist, edOrder = {}, {}, {}, {}
local edN = 0
local DETAIL_FIRST = 16

local function addEdited(kind, ref, x, y, z, r)
    if not objectShows(x, y, z, r) then return end
    edN = edN + 1
    edKind[edN], edRef[edN] = kind, ref
    local e = view and view.eye
    edDist[edN] = e and (x - e[1]) ^ 2 + (y - e[2]) ^ 2 + (z - e[3]) ^ 2 or 0
end

local function collectEdited(boxes, anchors, selected)
    edN = 0
    for _, box in ipairs(boxes) do
        local s = box.sides
        addEdited("box", box, box.pos[1], box.pos[2], box.pos[3], math.sqrt(s[1] ^ 2 + s[2] ^ 2 + s[3] ^ 2) / 2)
    end
    for _, p in ipairs(anchors) do addEdited("anchor", p, p[1], p[2], p[3], JOINT_ANCHOR_RADIUS * 2) end
    if selected then
        local Shape = MGE.Shape
        for _, obj in ipairs(ModData.parsed.env_obj) do
            if obj.selected then
                local id = obj.id - 1
                local x, y, z = get_obj_pos(id)
                if x then
                    local sx, sy, sz = get_obj_sides(id)
                    addEdited("object", id, x, y, z, Shape.radius(sx, sy, sz, Shape.nameOf(get_obj_shape(id))))
                end
            end
        end
    end
    for i = 1, edN do edOrder[i] = i end
    for i = #edOrder, edN + 1, -1 do edOrder[i] = nil end
end

local function planEdited()
    local shown = math.min(edN, frameRoom)
    if view and shown > 0 then orderNearestIn(edDist, edOrder, edN, shown) end
    frameRoom = frameRoom - shown
    local details = math.min(shown, DETAIL_FIRST, frameRoom)
    frameRoom = frameRoom - details
    return shown, details
end

local function drawEdited(shown, details, objects)
    for k = 1, shown do
        local i = edOrder[k]
        local kind, ref, plain = edKind[i], edRef[i], k > details
        if (kind == "object") == objects then
            if kind == "box" then
                drawPreviewBox(ref, plain)
            elseif kind == "anchor" then
                drawAnchor(ref[1], ref[2], ref[3], false, plain)
            else
                drawObjectHighlight(ref, nil, plain)
            end
        end
    end
end

local function drawJointHighlights(joints)
    local objects, selected = {}, {}
    for _, joint in ipairs(joints) do
        selected[joint] = true
        if joint.obj1 then objects[joint.obj1] = true end
        if joint.obj2 then objects[joint.obj2] = true end
    end
    for id in pairs(objects) do drawObjectHighlight(id - 1) end
    for _, joint in ipairs(ModData.parsed.env_obj_joint) do
        if not selected[joint] then drawJointAnchor(joint, true) end
    end
    for _, joint in ipairs(joints) do drawJointAnchor(joint) end
end

local HOVER_COLOR = { 1.0, 1.0, 1.0 }

local function drawLinkHighlights(slot)
    local Joints = MGE.Joints
    local draft = Joints.draftFor(slot)
    local hover = MGE.WorldSelect and MGE.WorldSelect.hover
    if draft.obj1 then drawObjectHighlight(draft.obj1 - 1) end
    if draft.obj2 then drawObjectHighlight(draft.obj2 - 1) end
    if hover then drawObjectHighlight(hover.id - 1, HOVER_COLOR) end
    local selected = MGE.Main.selectedJoints
    for _, other in ipairs(ModData.parsed.env_obj_joint) do
        if other.id ~= slot then drawJointAnchor(other, not selected[other.id]) end
    end
    local joint = Joints.find(slot)
    if joint then
        drawJointAnchor(joint)
    elseif draft.obj1 and draft.obj2 then
        local ax, ay, az = get_obj_pos(draft.obj1 - 1)
        local bx, by, bz = get_obj_pos(draft.obj2 - 1)
        if ax and bx then drawAnchor((ax + bx) / 2, (ay + by) / 2, (az + bz) / 2) end
    end
end

local function drawVideo(shown)
    if not MGE.Video then return end
    local ok, err = pcall(MGE.Video.draw, shown)
    if not ok and not Highlight.errorShown then
        Highlight.errorShown = true
        MGE.say("video error: " .. tostring(err))
    end
end

add_hook("draw3d", MGE.hookname, function()
    local Main = MGE.Main
    if not Main or not Main.window then return end
    local ok, err = pcall(function()
        view = MGE.WorldSelect and MGE.WorldSelect.measureProjection() or nil
        local boxes, anchors
        if Highlight.preview then boxes, anchors = Highlight.preview() end
        Highlight.lastPreview = boxes and #boxes or 0
        if Highlight.placement then Highlight.placement() end
        if not Main.window.displayed and not (MGE.Align and MGE.Align.active) then
            local placing = MGE.isPlacing()
            drawVideo(not placing)
            if not placing then
                startRoom(countGameObjects())
                drawAtmo(true, true)
            end
            return
        end
        if Main.listTab == "players" and not Main.partsShown() then
            drawVideo(false)
            startRoom(countGameObjects())
            drawAtmo(false)
            local Players = MGE.Players
            local scale = Players and Players.scalePreview
            for _, player in ipairs(scale and scale.players or Main.selectedPlayerList()) do
                if Players and Players.exists(player) then drawPlayerHighlight(player, scale) end
            end
            return
        end
        if Main.partsShown() then
            drawVideo(false)
            startRoom(countGameObjects())
            drawAtmo(false)
            local Players, PartTarget = MGE.Players, MGE.PartTarget
            local scale = PartTarget and PartTarget.scalePreview
            if scale then
                for _, e in ipairs(scale.entries) do
                    if e.kind == "body" then
                        local b = get_body_info(e.player, e.id)
                        local sides = PartTarget.scaleSides(MGE.Shape.nameOf(b.shape),
                            { b.sides.x, b.sides.y, b.sides.z }, scale.factors)
                        drawBodyHighlight(e.player, e.id, Highlight.previewColor, 1, nil, sides)
                    end
                end
                return
            end
            local moving = {}
            for _, e in ipairs(PartTarget and PartTarget.preview or {}) do
                if e.kind == "joint" and e.preview then
                    moving[e.player .. ":" .. e.id] = true
                    local c = Highlight.previewColor
                    set_color(c[1], c[2], c[3], 0.6)
                    draw_sphere(e.preview[1], e.preview[2], e.preview[3], (get_joint_radius(e.player, e.id) or 0.1) + 0.02)
                end
            end
            local exists = {}
            for _, part in ipairs(MGE.PartList and MGE.PartList.selected() or {}) do
                if exists[part.player] == nil then
                    exists[part.player] = Players ~= nil and Players.exists(part.player)
                end
                if exists[part.player] then
                    local id = Players.partId(part.player, part.kind, part.name)
                    if part.kind == "joint" then
                        local x, y, z
                        if id then x, y, z = get_joint_pos(part.player, id) end
                        if x and not moving[part.player .. ":" .. id] then
                            local c = Highlight.color
                            set_color(c[1], c[2], c[3], 0.6)
                            draw_sphere(x, y, z, (get_joint_radius(part.player, id) or 0.1) + 0.02)
                        end
                    else
                        if id then drawBodyHighlight(part.player, id, Highlight.color) end
                    end
                end
            end
            return
        end
        if Main.jointsShown() then
            drawVideo(false)
            if Main.linkSlot() or MGE.Joints.draft then
                drawLinkHighlights(Main.selectedSlot())
            else
                drawJointHighlights(Main.selectedJointList())
            end
            return
        end
        local atmo = Main.listTab == "atmo"
        drawVideo(atmo)
        startRoom(countGameObjects())
        local WorldSelect = MGE.WorldSelect
        local hover = WorldSelect and WorldSelect.picking and WorldSelect.hover
        local hoverFill, hoverN = takeRoom(hover and 1 or 0)
        collectEdited(boxes or {}, anchors or {}, not atmo)
        local shown, details = planEdited()
        local left = frameRoom
        drawAtmo(atmo, nil, collectObjects(), function(used)
            details = left == math.huge and shown or details + math.max(math.min(shown - details, left - used), 0)
            drawEdited(shown, details, false)
        end)
        drawEdited(shown, details, true)
        if hover and hoverN > 0 then
            if hover.kind == "atmo" then
                local g = MGE.AtmoLayer.ghost(hover)
                if g then
                    local d = g.shape == "box" and g.sides or { 2 * g.radius, 2 * g.radius, 2 * g.radius }
                    Highlight.drawBox({ pos = g.pos, sides = d, frame = g.frame }, HOVER_COLOR, 0.25, not hoverFill)
                end
            else
                drawObjectHighlight(hover.id - 1, HOVER_COLOR, hoverFill)
            end
        end
    end)
    if not ok and not Highlight.errorShown then
        Highlight.errorShown = true
        MGE.say("highlight error: " .. tostring(err))
    end
    local ghosts = not Main.window.displayed or Main.listTab == "atmo"
    if ghosts and not MGE.isPlacing() and MGE.Playable and MGE.Playable.drawGhosts then
        MGE.Playable.drawGhosts(ghostOnScreen)
    end
end)
