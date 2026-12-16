-- Selection highlights (based on rph's replayhacks_selection.lua), previews and the atmo layer
require("toriui.uielement3d") -- Utils3D.MatrixToMatrixTB

local ModData = MGE.ModData
local SHAPE = MGE.SHAPE

---@class HighlightBox
---@field pos number[]
---@field sides number[]
---@field frame number[][] rotation, columns are the box's axes in world space
---@field rotTB MatrixTB? ready draw rotation (moved props), used instead of frame
---@field shape string? "sphere" (x: radius) or "cylinder" (x: radius, y: length); else a box

local Highlight = {
    color = { 0.0, 0.333, 1.0 },
    fillAlpha = 0.25,
    previewColor = { 1.0, 0.6, 0.0 },
    previewAlpha = 0.2,
    ---@type (fun(): HighlightBox[]?, number[][]?)? Generate tab: boxes and joint anchors to draw this frame
    preview = nil,
    ---@type fun()? map placement view's drawing (ui/map_place.lua)
    placement = nil,
    lastPreview = 0, -- the last frame's preview pieces
    errorShown = false,
}
MGE.Highlight = Highlight

-- row-major rotation (as get_obj_rot gives it) for draw_*_m
local toMatrixTB = MGE.Mat3.toTB
Highlight.toMatrixTB = toMatrixTB

-- Converted rotations by frame table: frames are never changed in place, so each converts once.
-- Weak keys let dropped boxes go
local rotCache = setmetatable({}, { __mode = "k" })

---A box's rotation for draw_*_m: a moved prop's ready one (Playable.movedGhost), else its frame's
---@param box HighlightBox|AtmoGhost
---@return MatrixTB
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

---A box, or a sphere / pill by its shape; sign -1 turns it inside out (the outline pass)
---@param shape string?
---@param p number[]
---@param s number[]
---@param rot MatrixTB
---@param sign number
---@param more number added to each size
local function drawShape(shape, p, s, rot, sign, more)
    if shape == "sphere" then
        draw_sphere_m(p[1], p[2], p[3], sign * (s[1] + more), rot)
    elseif shape == "cylinder" then
        draw_capsule_m(p[1], p[2], p[3], sign * (s[2] + more), sign * (s[1] + more), rot)
    else
        draw_box_m(p[1], p[2], p[3], sign * (s[1] + more), sign * (s[2] + more), sign * (s[3] + more), rot)
    end
end

---A box that isn't an object: translucent fill plus an outline (negative-size pass) unless outline is
---false. fillAlpha 0 draws only the outline
---@param box HighlightBox
---@param color number[]
---@param fillAlpha number
---@param outline boolean?
---@param grow number? added to each side of the fill
function Highlight.drawBox(box, color, fillAlpha, outline, grow)
    local p, s, c = box.pos, box.sides, color
    grow = grow or 0
    local rot, shape = rotOf(box), box.shape
    if fillAlpha > 0 then
        setColor(c, fillAlpha)
        drawShape(shape, p, s, rot, 1, grow)
    end
    if outline ~= false then
        setColor(c, 1.0)
        drawShape(shape, p, s, rot, -1, 0.02)
    end
end

---The Generate tab's preview boxes
---@param box HighlightBox
---@param fillOnly boolean? short of Max draws (takeRoom)
local function drawPreviewBox(box, fillOnly)
    Highlight.drawBox(box, Highlight.previewColor, Highlight.previewAlpha, not fillOnly)
end

---get_obj_rot returns a flat array, draw_*_m expects a MatrixTB (r0..r15)
---@param id integer 0-based object id
---@return MatrixTB?
local function getObjRotTB(id)
    local rot = get_obj_rot(id)
    if type(rot) ~= "table" then return nil end
    return Utils3D.MatrixToMatrixTB(rot)
end

local colorByLine = {}

---An atmo object's color clamped to 0-1 (atmos allow up to 2). One shared, read-only table per color
---line: parsed once, and setColor's caching compares tables
---@param obj FileParserEnvObj
---@return number[]
local function colorOf(obj)
    local line = obj.props.color or "1 1 1 1"
    local c = colorByLine[line]
    if c then return c end
    c = MGE.FileHandler.numbers(line, 1)
    for k = 1, 4 do c[k] = math.min(math.max(c[k] or 1, 0), 1) end
    colorByLine[line] = c
    return c
end

-- The Atmo list draws atmo shapes this much larger: an atmo copy exactly on a see-through real object
-- would lose the depth test to it. Less than the selection highlight's margin
local GROW = 0.01

---Selection highlight: a slightly larger translucent fill, then a bigger inverted shell as outline
---(2 draws). fillOnly: the fill alone, when full ones don't fit the frame's draws
---@param shape "box"|"sphere"|"cylinder"
---@param x number
---@param y number
---@param z number
---@param sx number box x side, sphere and pill radius
---@param sy number box y side, pill length
---@param sz number box z side
---@param rot MatrixTB?
---@param color number[]
---@param fillOnly boolean?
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
    else -- cylinder (pill)
        draw_capsule_m(x, y, z, sy + 0.01, sx + 0.01, rot)
        if fillOnly then return end
        set_color(c[1], c[2], c[3], 1.0)
        draw_capsule_m(x, y, z, -(sy + 0.02), -(sx + 0.02), rot)
    end
end

-- selected atmo objects (Atmo list) are at least this opaque
local SELECTED_ALPHA = 0.75
-- and their own color this much toward the highlight color, so a color edit shows while selected
local SELECTED_TINT = 0.5

-- tinted colors by colorOf's shared table (shared too: drawAtmo sets a color only when the table changes)
local tintOf = setmetatable({}, { __mode = "k" })

---@param c number[] colorOf's
---@return number[]
local function tinted(c)
    local t = tintOf[c]
    if t then return t end
    local h, k = Highlight.color, SELECTED_TINT
    t = { c[1] + (h[1] - c[1]) * k, c[2] + (h[2] - c[2]) * k, c[3] + (h[3] - c[3]) * k, c[4] }
    tintOf[c] = t
    return t
end

---@type CameraProjection? this frame's view, measured at the start of draw3d
local view = nil

-- Atmo Play's on-screen tests (a sphere at x y z, radius r, against the view); true without a view
local sphereOnScreen, sphereAllOnScreen = MGE.AtmoPlay.Drawer.onScreen, MGE.AtmoPlay.Drawer.allOnScreen

---Whether a ghost's bounding sphere (or a cell's) can overlap the screen this frame (with a margin). True without a view
---@param g { pos: number[], radius: number? }
---@return boolean
local function onScreen(g)
    local p = g.pos
    return sphereOnScreen(view, p[1], p[2], p[3], g.radius or 0)
end

---Whether a sphere at x y z with radius r can show this frame (props' ghosts, the mod's objects)
local function shows(x, y, z, r) return sphereOnScreen(view, x, y, z, r) end

-- Atmo drawing: at most AtmoLayer.maxDraws on-screen ghosts a frame, the nearest (solid near to far, see-through
-- far to near). Objects list: translucent ghosts in AtmoLayer.color. Atmo list: own colors, selected ones tinted
-- toward the highlight color (color only, so thousands selected all show), where a drag has them

-- drawAtmo's on-screen ghosts this frame (reused): ghost, color, alpha, grow, distance, draw order
local visG, visC, visA, visGrow, visDist, visOrder = {}, {}, {}, {}, {}, {}
local visN = 0
local sortDist = visDist -- orderNearestIn's distances, for its comparator
local function nearerSort(i, j) return sortDist[i] < sortDist[j] end

-- orderNearest's buckets: sorting thousands with table.sort was most of a frame
local BUCKETS = 256
local bucketCount, bucketEnd, visKey, boundary = {}, {}, {}, {}

---order[1..n]: indices of dist[1..n] (squared distances) near to far by buckets, exactly sorted in the bucket
---holding the most-th, so order[1..most] are exactly the nearest most
---@param dist number[]
---@param order integer[]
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
        bucketEnd[b] = at -- next free slot while placing; one past the bucket's end after
        at = at + bucketCount[b]
    end
    for i = 1, n do
        local b = visKey[i]
        local slot = bucketEnd[b]
        order[slot] = i
        bucketEnd[b] = slot + 1
    end
    if most >= n then return end
    -- the bucket holding the most-th: sorted exactly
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

---visOrder[1..n]: the atmo's (orderNearestIn)
local function orderNearest(n, most) orderNearestIn(visDist, visOrder, n, most) end
-- Squared-distance cutoff from last frame's maxDraws-th (with a margin). A pass that finds too few under
-- it reruns without one, so the drawn ones are always the nearest
local visCut = math.huge
local CUT_MARGIN = 2 -- squared: ~1.4x the distance, room for camera movement
local pendingDist = 0 -- nearEnough's distance for addVisible

---Cheap test before onScreen; keeps the squared distance for addVisible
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

-- Selected ghosts on screen (Atmo list): counted first (they always fit), drawn last in list order, unsorted
local selG, selC, selA, selGrow = {}, {}, {}, {}
local selN = 0

-- Each atmo object's ghost, kept per undo state: every atmo change commits a new state (drags preview through
-- AtmoLayer.live without touching lines), so the per-object cache checks (~0.7 ms on 5k) run once per edit. With them,
-- the ghosts binned by x / y cell (Atmo Play's drawer's): off-screen cells are skipped whole
local ready = { list = nil, count = 0, state = nil, ghosts = {}, cells = {} }
local CELL = 16

---@class AtmoGhostCell
---@field indices integer[] list indices of its ghosts
---@field pos number[] a sphere round its ghosts
---@field radius number

---@param ghosts (AtmoGhost|false)[]
---@return AtmoGhostCell[]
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

---@param list FileParserEnvObj[]
---@return (AtmoGhost|false)[] ghosts by list index, false without a pos line
---@return AtmoGhostCell[] cells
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

---Whether a sphere is all on screen with room to spare (a sphere projects bigger toward the screen's edges), so a
---cell's ghosts skip their own test
---@param c { pos: number[], radius: number }
---@return boolean
local function allOnScreen(c)
    if not view then return true end
    local p = c.pos
    return sphereAllOnScreen(view, p[1], p[2], p[3], c.radius)
end

---Collects ghosts that can show: selected ones into sel (up to `most`), the rest under the cutoff into vis
---@param full boolean
---@param plain boolean?
---@param most number
local function collectAtmo(full, plain, most)
    local AtmoLayer = MGE.AtmoLayer
    local list = ModData.parsed.atmo or {}
    local ghosts, cells = readyGhosts(list)
    -- props moved in a fight (playable mods) are drawn where they are now, not in their cells
    local moved = MGE.Playable and MGE.Playable.moving() and MGE.Playable.movedGhost -- none: a call per object saved
    visN, selN = 0, 0
    local selecting = full and not plain -- F1's play view draws the selection as the rest
    local grow = selecting and GROW or 0 -- F1's play view: as in game
    local faintColor, faintAlpha = AtmoLayer.color, AtmoLayer.alpha
    if selecting then -- selected ones first, in list order, where a drag has them
        local live = AtmoLayer.live -- a gizmo drag in progress
        for i, atmoObj in ipairs(list) do
            if selN >= most then return end -- selected ones fill every draw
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
    ---An unselected ghost that's near enough and on screen (unless its cell is all on screen)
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
    -- a playable mod's pooled objects while hidden in a fight: drawn where the data has them, like the atmo
    local hiddenReal = MGE.Playable and MGE.Playable.hiddenReal()
    for _, obj in ipairs(hiddenReal or {}) do
        local g = AtmoLayer.ghost(obj)
        if g and obj.props.visible ~= "0" and nearEnough(g) and onScreen(g) then
            if full then
                local c = colorOf(obj)
                addVisible(g, c, c[4], grow)
            else
                addVisible(g, faintColor, faintAlpha)
            end
        end
    end
    -- a test fight's shots: their ammo's look where they fly
    if moved and MGE.Playable.shotGhosts then
        for _, sg in ipairs(MGE.Playable.shotGhosts(ghosts)) do
            local g = sg.ghost
            if nearEnough(g) and onScreen(g) then
                if full then
                    local c = colorOf(list[sg.index])
                    addVisible(g, c, c[4], grow)
                else
                    addVisible(g, faintColor, faintAlpha)
                end
            end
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
    -- by cell: off-screen and too far ones skipped whole. Inline (a call per ghost was a third of it)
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
                    local g = ghosts[i] --[[@as AtmoGhost]] -- cells hold only ghosts
                    local q = g.pos
                    local gx, gy, gz = q[1] - ex, q[2] - ey, q[3] - ez
                    local dist = gx * gx + gy * gy + gz * gz
                    if dist < cut and (inside or sphereOnScreen(view, q[1], q[2], q[3], g.radius or 0)) then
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

-- The mod's objects: the game draws them (countGameObjects keeps them their share of Max draws), except on the Atmo
-- list, where MGE draws them faint (AtmoLayer.setObjectsSeeThrough) with Atmo Play's Drawer helpers. Reused each frame
local objectsOn, objectIds = {}, {}

---The objects MGE draws that are on screen, into objectsOn nearest first
---@return integer count
local function collectObjects()
    local hidden = MGE.AtmoLayer.hiddenObjects()
    if not hidden then return 0 end
    local Playable = MGE.Playable
    local n = 0
    for id in pairs(hidden) do
        if not (Playable and Playable.isHiddenReal(id)) then -- drawn as the atmo where the data has it
            n = n + 1
            objectIds[n] = id
        end
    end
    for i = #objectIds, n + 1, -1 do objectIds[i] = nil end
    return MGE.AtmoPlay.Drawer.collectObjects(objectIds, view and view.eye, shows, objectsOn)
end

---Objects the game draws on screen: drawAtmo leaves them their share of Max draws
---@return integer
local function countGameObjects()
    local Shape, hidden = MGE.Shape, MGE.AtmoLayer.hiddenObjects() or {}
    local Playable = MGE.Playable
    local n = 0
    for _, obj in ipairs(ModData.parsed.env_obj) do
        local id = obj.id - 1
        if obj.props.visible ~= "0" and not hidden[id] and not (Playable and Playable.isHiddenReal(id)) then
            local x, y, z = get_obj_pos(id)
            if x then
                local sx, sy, sz = get_obj_sides(id)
                if shows(x, y, z, Shape.radius(sx, sy, sz, Shape.nameOf(get_obj_shape(id)))) then n = n + 1 end
            end
        end
    end
    return n
end

---Draws objectsOn[1..n] faint (at most AtmoLayer.seeThroughAlpha)
---@param n integer
local function drawObjects(n)
    local Drawer, alpha = MGE.AtmoPlay.Drawer, MGE.AtmoLayer.seeThroughAlpha
    for k = 1, n do Drawer.drawObject(objectsOn[k], alpha) end
end

-- This frame's Max draws left (startRoom): the game's objects, then what's edited (planEdited: previews and
-- highlights, plain), then drawAtmo, then the edited ones' detail (outlines, anchor halos) with what's left
local frameRoom = math.huge

---@param full boolean
---@param plain boolean? with full: as when played (window hidden), no selection highlight
---@param objects integer? the objects MGE draws faint on screen (collectObjects, Atmo list): the room the atmo
---leaves, nearest first, drawn last (the atmo shows inside them)
---@param beforeDraw fun(used: integer)? called once planned, before anything is drawn, with the draws it takes
local function drawAtmo(full, plain, objects, beforeDraw)
    local most = frameRoom
    if not view then visCut = math.huge end
    collectAtmo(full, plain, most)
    local room = most - math.min(selN, most) -- draws left for the unselected
    if visN < room and visCut < math.huge then -- cutoff left too few: retry without it
        visCut = math.huge
        collectAtmo(full, plain, most)
        room = most - math.min(selN, most)
    end
    local n = visN
    for i = #visOrder, n + 1, -1 do visOrder[i] = nil end
    if view and room > 0 then orderNearest(n, room) end
    if n > room then n = room end
    -- next frame's cutoff: this frame's room-th with a margin (none if fewer show, 0 if selected fill it)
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
    -- one function call per shape (up to Max draws a frame): the rotation kept on the ghost (AtmoLayer.ghost's
    -- are rebuilt when their lines change; liveGhost's and moved props' copies are new or set it), set_color
    -- only on change (thousands of shapes mostly share a color)
    local lastC, lastA, lastK = nil, nil, 1
    local setColorNow, box, sphere, capsule = set_color, draw_box_m, draw_sphere_m, draw_capsule_m
    local function draw(g, c, alpha, grow, k)
        local shape = g.shape
        if shape == "box" and alpha <= 0 then return end -- drawBox draws no fill at 0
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
        else -- pill: x radius, y length
            capsule(p[1], p[2], p[3], s[2], s[1] + grow / 2, rot)
        end
    end
    -- solid ones near to far: the nearest fill the depth first, so what they cover isn't shaded (less work for the
    -- graphics card); then see-through ones far to near: they write depth, drawn first they hid what's behind.
    -- Faint ghosts (other lists, all see-through) go near to far: the near ones hide the rest, else a thousand
    -- stack into fog. Settings > Shade: fading by distance, Atmo Play's formula (selected ones keep the plain
    -- highlight color)
    local Drawer = MGE.AtmoPlay.Drawer
    local factors = view and MGE.AtmoLayer.shade and Drawer.shadeFactors(Drawer.SHADE_STRENGTH) or nil
    local limits, band, shadeBand = Drawer.shadeLimits(), 0, Drawer.shadeBand -- near to far: a step from the last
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
    -- selected last (see-through, they'd hide what's behind), tinted; their own color while the picker is open
    local own = MGE.colorOverlay ~= nil
    for k = 1, math.min(selN, most) do
        local c = selC[k]
        draw(selG[k], own and c or tinted(c), selA[k], selGrow[k], 1)
    end
    drawObjects(objectsShown)
    visN, selN = 0, 0
end

---drawShapeHighlight on a game object
---@param id integer 0-based object id
---@param color number[]? defaults to Highlight.color
---@param fillOnly boolean?
local function drawObjectHighlight(id, color, fillOnly)
    local x, y, z = get_obj_pos(id)
    if x == nil then return end
    local sx, sy, sz = get_obj_sides(id)
    local shape = get_obj_shape(id)
    drawShapeHighlight(MGE.Shape.nameOf(shape), x, y, z, sx, sy, sz, getObjRotTB(id), color or Highlight.color, fillOnly)
end

---Full highlights (2 draws) when all fit in room, else fills alone (1 draw) on as many as fit
---@param count integer selected shapes
---@param room integer draws they have
---@return boolean fillOnly
---@return integer drawn how many get one
local function highlightPlan(count, room)
    room = math.max(0, room)
    if count * 2 <= room then return false, count end
    return true, math.min(count, room)
end

---A frame's room: Max draws less the shapes the game draws itself (countGameObjects)
---@param reserved integer
local function startRoom(reserved)
    local most = MGE.AtmoLayer.maxDraws
    if not (most and most > 0) then most = math.huge end
    frameRoom = math.max(most - reserved, 0)
end

---Room for count previews or highlights, taken before the atmo's (highlightPlan: outlines while all fit)
---@param count integer
---@return boolean fillOnly
---@return integer drawn
local function takeRoom(count)
    local fillOnly, drawn = highlightPlan(count, frameRoom)
    frameRoom = frameRoom - drawn * (fillOnly and 1 or 2)
    return fillOnly, drawn
end

---One body part's highlight: a translucent fill and an outline, scaled by f around where `at` puts it
---@param player integer 0-based
---@param id integer body part
---@param c number[] color
---@param f number? scale, default 1
---@param at (fun(x: number, y: number, z: number): table)?
---@param sides number[]? drawn instead of the live sides (a parts scale preview)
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

---The object highlight on a player's body parts and joints. With scale (a scale drag), drawn scaled
---around the pivot in the preview color: bodies can't be resized live
---@param player integer 0-based
---@param scale { pivot: number[], factor: number }?
local function drawPlayerHighlight(player, scale)
    local c = scale and Highlight.previewColor or Highlight.color
    local f = scale and scale.factor or 1
    ---@param x number
    ---@param y number
    ---@param z number
    ---@return table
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
-- the halo's radius: what a click on an anchor hits (WorldSelect.pickJoint)
Highlight.anchorPickRadius = JOINT_ANCHOR_RADIUS * 2

---A joint's anchor: solid core plus translucent halo (readable inside objects). Faint: unselected
---@param faint boolean?
---@param noHalo boolean? short of Max draws: the core alone
local function drawAnchor(x, y, z, faint, noHalo)
    local c = Highlight.previewColor
    set_color(c[1], c[2], c[3], faint and 0.35 or 1.0)
    draw_sphere(x, y, z, JOINT_ANCHOR_RADIUS)
    if noHalo then return end
    set_color(c[1], c[2], c[3], faint and 0.1 or 0.3)
    draw_sphere(x, y, z, JOINT_ANCHOR_RADIUS * 2)
end

---A joint's anchor, where a Move drag has it (Joints.anchorOf)
---@param joint FileParserEnvObjJoint
---@param faint boolean?
local function drawJointAnchor(joint, faint)
    local p = MGE.Joints.anchorOf(joint)
    if p then drawAnchor(p[1], p[2], p[3], faint) end
end

-- What's edited this frame on the Objects / Atmo list (Generate's preview pieces and joint anchors, the selected
-- objects): on screen only, nearest first. Each is one plain draw (fill, anchor core) taken before the atmo; its
-- detail (outline, anchor halo) is one more, for the nearest DETAIL_FIRST before the atmo and the rest only with
-- what the atmo leaves: better plain highlights than missing scenery. Reused each frame
local edKind, edRef, edDist, edOrder = {}, {}, {}, {}
local edN = 0
local DETAIL_FIRST = 16

---Adds an edited shape if it can show; x y z its center, r its bounding radius
---@param kind "box"|"anchor"|"object"
local function addEdited(kind, ref, x, y, z, r)
    if not shows(x, y, z, r) then return end
    edN = edN + 1
    edKind[edN], edRef[edN] = kind, ref
    local e = view and view.eye
    edDist[edN] = e and (x - e[1]) ^ 2 + (y - e[2]) ^ 2 + (z - e[3]) ^ 2 or 0
end

---Collects this frame's edited shapes
---@param boxes HighlightBox[]
---@param anchors number[][]
---@param selected boolean the selected objects too (not on the Atmo list: its selection is drawAtmo's)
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

---Takes the plain draws (nearest first) and the first details from frameRoom
---@return integer shown
---@return integer details
local function planEdited()
    local shown = math.min(edN, frameRoom)
    if view and shown > 0 then orderNearestIn(edDist, edOrder, edN, shown) end
    frameRoom = frameRoom - shown
    local details = math.min(shown, DETAIL_FIRST, frameRoom)
    frameRoom = frameRoom - details
    return shown, details
end

---Draws the edited shapes among edOrder[1..shown], detail on the nearest `details`. The preview before the atmo
---(drawn after see-through atmo it hid behind it), the selected objects' highlights after
---@param objects boolean the selected objects, else the preview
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

---Joints tab: selected joints' objects highlighted and anchors bright; other anchors faint (clickable)
---@param joints FileParserEnvObjJoint[] the selected ones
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

local HOVER_COLOR = { 1.0, 1.0, 1.0 } -- what a click would pick (or take out)

---The Link row's draft: picked objects highlighted, the hovered one white, the anchor (where Create puts a new
---joint). Other selected joints' anchors bright, unselected faint
---@param slot integer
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
        local a, b = Joints.objectById(draft.obj1), Joints.objectById(draft.obj2)
        local T = MGE.Transforms
        if a and b and T.inWorld(a) and T.inWorld(b) then -- else not drawn: nothing to show it on
            local p = Joints.newAnchor(a, b)
            drawAnchor(p[1], p[2], p[3])
        end
    end
end

---The video screens, before the atmo (opaque: see-through atmo drawn before them hid them, it writes depth)
---@param shown boolean false: atmo shows as ghosts here, and so do the screens (MGE.Video.draw)
local function drawVideo(shown)
    if not MGE.Video then return end
    local ok, err = pcall(MGE.Video.draw, shown)
    if not ok and not Highlight.errorShown then
        Highlight.errorShown = true
        MGE.say("video error: " .. tostring(err))
    end
end

add_hook("draw3d", MGE.hookname, function()
    local Main = MGE.Main -- created after this module loads
    if not Main or not Main.window then return end
    local ok, err = pcall(function()
        -- measured in draw3d: it uses get_screen_pos
        view = MGE.WorldSelect and MGE.WorldSelect.measureProjection() or nil
        -- called every frame even when not drawn: that's how Generate notices it was left
        local boxes, anchors
        if Highlight.preview then boxes, anchors = Highlight.preview() end
        Highlight.lastPreview = boxes and #boxes or 0 -- tools/frame_timing.lua logs it
        if Highlight.placement then Highlight.placement() end -- map placement, on any list
        -- the Align and Events views hide the window but show the editing scene
        if not Main.window.displayed and not (MGE.Align and MGE.Align.active)
            and not (MGE.EventView and MGE.EventView.active) then
            -- window hidden (F1): the atmo as in game. The placement view draws alone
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
            drawAtmo(false) -- faint ghosts
            -- selected players, or the scaled ones during a scale drag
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
            if scale then -- a scale drag: the parts, joints and twins at their new size and place
                for _, e in ipairs(scale.entries) do
                    local to, c = e.scaled, Highlight.previewColor
                    if to and e.kind == "joint" then
                        set_color(c[1], c[2], c[3], 0.6)
                        draw_sphere(to.pos[1], to.pos[2], to.pos[3], to.radius + 0.02)
                    elseif to then
                        drawBodyHighlight(e.player, e.id, c, 1, function()
                            return { x = to.pos[1], y = to.pos[2], z = to.pos[3] }
                        end, to.sides)
                    end
                end
                return
            end
            -- joints in a move / rotate drag: where they'll be (bodies move live)
            local moving = {}
            for _, e in ipairs(PartTarget and PartTarget.preview or {}) do
                if e.kind == "joint" and e.preview then
                    moving[e.player .. ":" .. e.id] = true
                    local c = Highlight.previewColor
                    set_color(c[1], c[2], c[3], 0.6)
                    draw_sphere(e.preview[1], e.preview[2], e.preview[3], (get_joint_radius(e.player, e.id) or 0.1) + 0.02)
                end
            end
            local exists = {} -- per player once a frame: Players.exists reads the gamerules and a body
            for _, part in ipairs(MGE.PartList and MGE.PartList.selected() or {}) do
                if exists[part.player] == nil then
                    exists[part.player] = Players ~= nil and Players.exists(part.player)
                end
                if exists[part.player] then
                    local id = Players.partId(part.player, part.kind, part.name) -- extra limbs too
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
            -- picking or an edited draft: the draft instead
            if Main.linkSlot() or MGE.Joints.draft then
                drawLinkHighlights(Main.selectedSlot())
            else
                drawJointHighlights(Main.selectedJointList())
            end
            return
        end
        -- the game caps shapes a frame (Max draws): the game's objects, the hovered pick, what's edited (on screen,
        -- nearest first, plain), the atmo and on the Atmo list MGE's faint objects, then the edited ones' detail
        local atmo = Main.listTab == "atmo"
        drawVideo(atmo)
        startRoom(countGameObjects())
        -- a pick in progress (color picker): the hovered object in white
        local WorldSelect = MGE.WorldSelect
        local hover = WorldSelect and WorldSelect.picking and WorldSelect.hover
        local hoverFill, hoverN = takeRoom(hover and 1 or 0)
        collectEdited(boxes or {}, anchors or {}, not atmo)
        local shown, details = planEdited()
        local left = frameRoom
        drawAtmo(atmo, nil, collectObjects(), function(used)
            -- the detail the atmo leaves room for (all of it with Max draws off)
            details = left == math.huge and shown or details + math.max(math.min(shown - details, left - used), 0)
            drawEdited(shown, details, false)
        end)
        drawEdited(shown, details, true)
        if hover and hoverN > 0 then
            if hover.kind == "atmo" then -- picks that take atmo (Align): its ids are the atmo list's own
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
    if not ok and not Highlight.errorShown then -- report once
        Highlight.errorShown = true
        MGE.say("highlight error: " .. tostring(err))
    end
    -- playable mods' prop ghosts (where the turn takes them), on the Atmo list and in the play view.
    -- Last: drawn earlier, a ghost fills the depth and its prop shows faded through it
    local ghosts = not Main.window.displayed or Main.listTab == "atmo"
    if ghosts and not MGE.isPlacing() and MGE.Playable and MGE.Playable.drawGhosts then
        MGE.Playable.drawGhosts(shows) -- catches its own errors
    end
end)
