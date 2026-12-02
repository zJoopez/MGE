local Transforms = {}
MGE.Transforms = Transforms

local ModData = MGE.ModData
local History = MGE.History
local Joints = MGE.Joints
local Mat3 = MGE.Mat3
local FileHandler = MGE.FileHandler
local SHAPE = MGE.SHAPE
local Shape = MGE.Shape
local POS_ORIGIN = MGE.POS_ORIGIN

local pickGroupFrame

Transforms.onChanged = function() end

Transforms.inPlace = false

Transforms.fileAngles = true
local function angleSign() return Transforms.fileAngles and -1 or 1 end

local function inWorld(obj)
    if obj.kind == "atmo" then return false end
    return get_obj_pos(obj.id - 1) ~= nil
end

local function present(obj)
    return obj.kind == "atmo" or inWorld(obj)
end

local function positionOf(obj)
    if obj.kind == "atmo" and MGE.AtmoLayer then
        local g = MGE.AtmoLayer.ghost(obj)
        if g and g.pos[3] then return { g.pos[1], g.pos[2], g.pos[3] } end
        if not g then return { 0, 0, 0 } end
    end
    local x, y, z = (obj.props.pos or ""):match("(%S+)%s+(%S+)%s+(%S+)")
    x, y, z = tonumber(x), tonumber(y), tonumber(z)
    if x and y and z then return { x, y, z } end
    if obj.kind == "atmo" then return { 0, 0, 0 } end
    return { get_obj_pos(obj.id - 1) }
end

local function sidesOf(obj)
    if obj.kind == "atmo" then
        local g = MGE.AtmoLayer and MGE.AtmoLayer.ghost(obj)
        if g then
            local s = g.fileSides
            return s[1] or 1, s[2] or 1, s[3] or 1
        end
        local s = {}
        for n in tostring(obj.props.sides or ""):gmatch("%S+") do s[#s + 1] = tonumber(n) end
        return s[1] or 1, s[2] or 1, s[3] or 1
    end
    return get_obj_sides(obj.id - 1)
end

local function shapeIdOf(obj)
    if obj.kind == "atmo" then
        return Shape.ID[MGE.AtmoLayer.shapeOf(obj)] or SHAPE.BOX
    end
    return get_obj_shape(obj.id - 1)
end

local function worldOnly(objects)
    local out = {}
    for _, obj in ipairs(objects) do
        if obj.kind ~= "atmo" then out[#out + 1] = obj end
    end
    return out
end

local function getSelected() return ModData.getEditSelection() end

local function rotDegrees(obj)
    local x, y, z = (obj.props.rot or ""):match("(%S+)%s+(%S+)%s+(%S+)")
    return { tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0 }
end

local function rotLine(obj)
    local d = rotDegrees(obj)
    return { math.rad(d[1]), math.rad(d[2]), math.rad(d[3]) }
end

local function applyFileRotation(obj)
    if not inWorld(obj) then return end
    local r = rotLine(obj)
    set_obj_rot(obj.id - 1, r[1], r[2], r[3])
end

local orientationByRot, orientationCount = {}, 0

local function orientationOf(obj)
    local line = obj.props.rot or ""
    local m = orientationByRot[line]
    if m then return m end
    m = Mat3.fromRotLine(rotDegrees(obj))
    if orientationCount >= 4096 then orientationByRot, orientationCount = {}, 0 end
    orientationByRot[line], orientationCount = m, orientationCount + 1
    return m
end

local function writeVectorProperty(obj, key, values)
    obj.props[key] = FileHandler.formatNumbers(unpack(values))
end

local function finishTransform(selected, posFn, axisFn)
    local linked = Joints.getLinked(Joints.idSet(worldOnly(selected)))
    for _, joint in ipairs(linked) do
        if posFn then Joints.transformPos(joint, posFn) end
        if axisFn then Joints.transformAxis(joint, axisFn) end
    end
    History.commit()
    if #linked > 0 then MGE.apply() end
end

local function getSelectionPivot(selectedObjects)
    local total = #selectedObjects
    if total == 0 then return 0, 0, 0 end

    local sumX, sumY, sumZ, count = 0, 0, 0, 0
    for _, obj in ipairs(selectedObjects) do
        if present(obj) then
            local p = positionOf(obj)
            sumX, sumY, sumZ, count = sumX + p[1], sumY + p[2], sumZ + p[3], count + 1
        end
    end
    if count == 0 then return 0, 0, 0 end

    return sumX / count, sumY / count, sumZ / count
end

local function moveBy(selectedObjects, offsets)
    local function move(x, y, z) return x + offsets[1], y + offsets[2], z + offsets[3] end
    for _, v in ipairs(selectedObjects) do
        local p = positionOf(v)
        local pos = { move(p[1], p[2], p[3]) }
        if inWorld(v) then set_obj_pos(v.id - 1, pos[1], pos[2], pos[3]) end
        applyFileRotation(v)
        writeVectorProperty(v, "pos", pos)
    end

    if MGE.Camera.followMoves then MGE.Camera.focus(selectedObjects) end
    finishTransform(selectedObjects, move)
    Transforms.onChanged()
end

local function fileState(obj)
    local c, p = obj.fileState, obj.props
    if c and c.pos == p.pos and c.rot == p.rot then return c end
    c = { pos = p.pos, rot = p.rot, at = positionOf(obj), r = rotLine(obj) }
    obj.fileState = c
    return c
end

function Transforms.previewMove(selectedObjects, offset)
    for _, v in ipairs(selectedObjects) do
        if inWorld(v) then
            local c = fileState(v)
            local p, r, id = c.at, c.r, v.id - 1
            set_obj_pos(id, p[1] + offset[1], p[2] + offset[2], p[3] + offset[3])
            set_obj_rot(id, r[1], r[2], r[3])
        end
    end
end

function Transforms.restoreLive(selectedObjects, baseSides)
    Transforms.previewMove(selectedObjects, { 0, 0, 0 })
    for _, v in ipairs(selectedObjects) do
        local s = baseSides and baseSides[v.id]
        if s and inWorld(v) then set_obj_sides(v.id - 1, s[1], s[2], s[3]) end
    end
end

function Transforms.liveSides(selectedObjects)
    local out = {}
    for _, v in ipairs(selectedObjects) do
        if inWorld(v) then out[v.id] = { get_obj_sides(v.id - 1) } end
    end
    return out
end

function Transforms.positionTo(typed)
    local selectedObjects = getSelected()
    if #selectedObjects == 0 then return end
    local pivot = { getSelectionPivot(selectedObjects) }
    local offsets = {}
    for i = 1, 3 do offsets[i] = typed[i] and typed[i] + POS_ORIGIN[i] - pivot[i] or 0 end
    moveBy(selectedObjects, offsets)
end

function Transforms.shownPosition(selectedObjects)
    local pivot = { getSelectionPivot(selectedObjects) }
    for i = 1, 3 do pivot[i] = pivot[i] - POS_ORIGIN[i] end
    return pivot
end

local function rotBy(selectedObjects, W, pivot)
    pivot = pivot or { getSelectionPivot(selectedObjects) }
    local rotByLine = {}

    local inPlace = Transforms.inPlace
    for _, v in ipairs(selectedObjects) do
        local pos = positionOf(v)
        local dx, dy, dz = pos[1] - pivot[1], pos[2] - pivot[2], pos[3] - pivot[3]
        local outPos = inPlace and { pos[1], pos[2], pos[3] } or {
            pivot[1] + W[1][1] * dx + W[1][2] * dy + W[1][3] * dz,
            pivot[2] + W[2][1] * dx + W[2][2] * dy + W[2][3] * dz,
            pivot[3] + W[3][1] * dx + W[3][2] * dy + W[3][3] * dz,
        }
        local line = v.props.rot or ""
        local outRot = rotByLine[line]
        if not outRot then
            outRot = Mat3.toRotLine(Mat3.mul(W, orientationOf(v)))
            rotByLine[line] = outRot
        end
        if inWorld(v) then
            set_obj_rot(v.id - 1, math.rad(outRot[1]), math.rad(outRot[2]), math.rad(outRot[3]))
            set_obj_pos(v.id - 1, outPos[1], outPos[2], outPos[3])
        end

        writeVectorProperty(v, "rot", outRot)
        writeVectorProperty(v, "pos", outPos)
    end
    finishTransform(selectedObjects, not inPlace and function(x, y, z)
        local p = Mat3.apply(W, { x - pivot[1], y - pivot[2], z - pivot[3] })
        return pivot[1] + p[1], pivot[2] + p[2], pivot[3] + p[3]
    end or nil, function(x, y, z)
        local a = Mat3.apply(W, { x, y, z })
        return a[1], a[2], a[3]
    end)
    Transforms.onChanged()
end

local axesByOrientation = setmetatable({}, { __mode = "k" })

local function getLocalAxes(obj)
    local m = orientationOf(obj)
    local axes = axesByOrientation[m]
    if not axes then
        axes = Mat3.transpose(m)
        axesByOrientation[m] = axes
    end
    return axes
end

local function groupScaleMatrix(frame, scale)
    return Mat3.mul(Mat3.mul(frame, { { scale[1], 0, 0 }, { 0, scale[2], 0 }, { 0, 0, scale[3] } }), Mat3.transpose(frame))
end

local scaleSidesAlong

local function scaleSides(obj, sides, frame, scale, shapeName)
    return scaleSidesAlong(getLocalAxes(obj), sides, frame, scale, shapeName or nil, obj)
end

local function sideFactors(axes, frame, scale)
    local logScale = {}
    for j = 1, 3 do logScale[j] = math.log(math.max(math.abs(scale[j]), 1e-9)) end
    local f = {}
    for i = 1, 3 do
        local a, sum = axes[i], 0
        for j = 1, 3 do
            local along = a[1] * frame[1][j] + a[2] * frame[2][j] + a[3] * frame[3][j]
            sum = sum + along * along * logScale[j]
        end
        f[i] = math.exp(sum)
    end
    return f
end

local function applySideFactors(sides, f, sphere, capsule)
    local out
    if sphere then
        local r = sides[1] * (f[1] * f[2] * f[3]) ^ (1 / 3)
        out = { r, r, r }
    elseif capsule then
        out = { sides[1] * math.sqrt(f[1] * f[2]), sides[2] * f[3], sides[3] }
    else
        out = { sides[1] * f[1], sides[2] * f[2], sides[3] * f[3] }
    end
    for i = 1, 3 do out[i] = math.max(math.abs(out[i]), MGE.MIN_SIDE) end
    return out
end
Transforms.sideFactors = sideFactors
Transforms.applySideFactors = applySideFactors

scaleSidesAlong = function(axes, sides, frame, scale, shapeName, obj)
    local f = sideFactors(axes, frame, scale)
    local name = shapeName or obj and Shape.nameOf(shapeIdOf(obj))
    return applySideFactors(sides, f, name == "sphere", name == "cylinder")
end

local function sameFrame(a, b)
    for i = 1, 3 do
        for j = 1, 3 do
            if math.abs(a[i][j] - b[i][j]) > 1e-4 then return false end
        end
    end
    return true
end

pickGroupFrame = function(objects)
    local byLine, lines = {}, {}
    for _, obj in ipairs(objects) do
        local line = obj.props.rot or ""
        local entry = byLine[line]
        if entry then
            entry.weight = entry.weight + 1
        else
            entry = { obj = obj, weight = 1 }
            byLine[line] = entry
            lines[#lines + 1] = line
        end
    end
    local groups, byKey = {}, {}
    for _, line in ipairs(lines) do
        local entry = byLine[line]
        local frame = orientationOf(entry.obj)
        local key = string.format("%d %d %d %d %d %d %d %d %d",
            math.floor(frame[1][1] * 1000 + 0.5), math.floor(frame[1][2] * 1000 + 0.5), math.floor(frame[1][3] * 1000 + 0.5),
            math.floor(frame[2][1] * 1000 + 0.5), math.floor(frame[2][2] * 1000 + 0.5), math.floor(frame[2][3] * 1000 + 0.5),
            math.floor(frame[3][1] * 1000 + 0.5), math.floor(frame[3][2] * 1000 + 0.5), math.floor(frame[3][3] * 1000 + 0.5))
        local group
        for _, g in ipairs(byKey[key] or {}) do
            if sameFrame(g.frame, frame) then group = g break end
        end
        if group then
            group.weight = group.weight + entry.weight
        else
            group = { frame = frame, weight = entry.weight }
            groups[#groups + 1] = group
            byKey[key] = byKey[key] or {}
            table.insert(byKey[key], group)
        end
    end
    local best = groups[1]
    for _, g in ipairs(groups) do
        if g.weight > best.weight then best = g end
    end
    return best and best.frame or Mat3.IDENTITY
end

local function rotationTo(frame, target)
    local wanted = Mat3.mul(Mat3.rotX(target[1]), Mat3.mul(Mat3.rotY(target[2]), Mat3.rotZ(target[3])))
    return Mat3.mul(wanted, Mat3.transpose(frame))
end

local function planScale(selectedObjects, scale, pivot, frame)
    pivot = pivot or { getSelectionPivot(selectedObjects) }

    frame = frame or pickGroupFrame(selectedObjects)
    local map = groupScaleMatrix(frame, scale)
    local function scalePos(x, y, z)
        if Transforms.inPlace then return x, y, z end
        local rel = Mat3.apply(map, { x - pivot[1], y - pivot[2], z - pivot[3] })
        return pivot[1] + rel[1], pivot[2] + rel[2], pivot[3] + rel[3]
    end

    local factorsByLine = {}
    local function scaleSidesCached(v, sides)
        local line = v.props.rot or ""
        local f = factorsByLine[line]
        if not f then
            f = Transforms.sideFactors(getLocalAxes(v), frame, scale)
            factorsByLine[line] = f
        end
        local shape = shapeIdOf(v)
        return Transforms.applySideFactors(sides, f, shape == SHAPE.SPHERE, shape == SHAPE.CAPSULE)
    end

    local planned = {}
    for _, v in ipairs(selectedObjects) do
        if present(v) then
            local p = positionOf(v)
            table.insert(planned, {
                obj = v,
                pos = { scalePos(p[1], p[2], p[3]) },
                sides = scaleSidesCached(v, { sidesOf(v) }),
            })
        end
    end
    return planned, scalePos
end

local function scaleBy(selectedObjects, scale, pivot, frame)
    local planned, scalePos = planScale(selectedObjects, scale, pivot, frame)
    for _, p in ipairs(planned) do
        local id = p.obj.id - 1
        if inWorld(p.obj) then
            set_obj_pos(id, p.pos[1], p.pos[2], p.pos[3])
            set_obj_sides(id, p.sides[1], p.sides[2], p.sides[3])
        end
        applyFileRotation(p.obj)
        writeVectorProperty(p.obj, "pos", p.pos)
        writeVectorProperty(p.obj, "sides", p.sides)
    end
    if MGE.Camera.followMoves then MGE.Camera.focus(selectedObjects) end
    finishTransform(selectedObjects, not Transforms.inPlace and scalePos or nil)
    Transforms.onChanged()
end

local function groupBounds(selectedObjects, axes, scale)
    local placed = {}
    if scale then
        for _, p in ipairs((planScale(selectedObjects, scale))) do placed[p.obj] = p end
    end
    local min, max = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
    for _, v in ipairs(selectedObjects) do
        local x, y, z
        local sx, sy, sz
        if present(v) then
            local pos = positionOf(v)
            x, y, z = pos[1], pos[2], pos[3]
            sx, sy, sz = sidesOf(v)
        end
        local p = placed[v]
        if p then
            x, y, z = p.pos[1], p.pos[2], p.pos[3]
            sx, sy, sz = p.sides[1], p.sides[2], p.sides[3]
        end
        if x then
            local name = Shape.nameOf(shapeIdOf(v))
            local localAxes = getLocalAxes(v)
            for i, a in ipairs(axes) do
                local half = Shape.halfAlong(sx, sy, sz, name, localAxes, a)
                local c = x * a[1] + y * a[2] + z * a[3]
                min[i] = math.min(min[i], c - half)
                max[i] = math.max(max[i], c + half)
            end
        end
    end
    return min, max
end

local function groupExtents(selectedObjects, scale)
    local min, max = groupBounds(selectedObjects, Mat3.transpose(pickGroupFrame(selectedObjects)), scale)
    local extents = {}
    for i = 1, 3 do extents[i] = max[i] > min[i] and max[i] - min[i] or 0 end
    return extents
end

function Transforms.solveScale(extentsAt, typed)
    local current = extentsAt(nil)
    local targets, changed = {}, false
    for i = 1, 3 do
        if typed[i] and typed[i] > 0 and current[i] > 1e-9 then
            targets[i], changed = typed[i], true
        end
    end
    if not changed then return nil end

    local scale = { 1, 1, 1 }
    local previous = {}
    for _ = 1, 50 do
        local extents = extentsAt(scale)
        local done = true
        for i = 1, 3 do
            if targets[i] and extents[i] > 1e-9 then
                local logScale, logSize = math.log(scale[i]), math.log(extents[i])
                local miss = math.log(targets[i]) - logSize
                if math.abs(miss) > 1e-10 then
                    done = false
                    local response = 1
                    local p = previous[i]
                    if p and math.abs(logScale - p.scale) > 1e-12 then
                        response = math.min(math.max((logSize - p.size) / (logScale - p.scale), 0.05), 2)
                    end
                    previous[i] = { scale = logScale, size = logSize }
                    scale[i] = math.min(math.max(math.exp(logScale + miss / response), 1e-4), 1e4)
                end
            end
        end
        if done then break end
    end
    local reached = extentsAt(scale)
    for i = 1, 3 do
        if targets[i] and math.abs(reached[i] - targets[i]) > math.max(targets[i] * 0.01, 1e-4) then
            return scale, i, reached[i]
        end
    end
    return scale
end

function Transforms.sizeTo(typed)
    local selectedObjects = getSelected()
    if #selectedObjects == 0 then return end
    local scale, axis, reached = Transforms.solveScale(function(s) return groupExtents(selectedObjects, s) end, typed)
    if not scale then return end
    if axis then
        MGE.say(string.format("can't scale the group to %g on %s: it gets to %.3g%s", typed[axis],
            ({ "x", "y", "z" })[axis], reached, Transforms.inPlace and " (In place keeps the spacing)" or ""))
        return
    end
    scaleBy(selectedObjects, scale)
end

function Transforms.groupAngles(selectedObjects)
    local sign = angleSign()
    local x, y, z = Mat3.toEulerXYZ(pickGroupFrame(selectedObjects))
    return { sign * x, sign * y, sign * z }
end

function Transforms.angleTo(typed)
    local selectedObjects = getSelected()
    if #selectedObjects == 0 then return end
    local frame = pickGroupFrame(selectedObjects)
    local target = Transforms.groupAngles(selectedObjects)
    local changed = false
    for i = 1, 3 do
        if typed[i] then target[i], changed = math.rad(typed[i]), true end
    end
    if not changed then return end
    local sign = angleSign()
    rotBy(selectedObjects, rotationTo(frame, { sign * target[1], sign * target[2], sign * target[3] }))
end

Transforms.writeVector = writeVectorProperty
Transforms.getSelectionPivot = getSelectionPivot
Transforms.positionOf = positionOf
Transforms.moveBy = moveBy
Transforms.groupFrame = function(selectedObjects) return pickGroupFrame(selectedObjects) end

local function inWorldOnly(objects)
    local out = {}
    for _, v in ipairs(objects) do
        if inWorld(v) then out[#out + 1] = v end
    end
    return out
end

function Transforms.previewRotate(selectedObjects, rotation, pivot)
    local world = inWorldOnly(selectedObjects)
    if #world == 0 then return end
    pivot = pivot or { getSelectionPivot(selectedObjects) }
    for _, v in ipairs(world) do
        if not Transforms.inPlace then
            local p = fileState(v).at
            local rel = Mat3.apply(rotation, { p[1] - pivot[1], p[2] - pivot[2], p[3] - pivot[3] })
            set_obj_pos(v.id - 1, pivot[1] + rel[1], pivot[2] + rel[2], pivot[3] + rel[3])
        end
        local r = Mat3.toRotLine(Mat3.mul(rotation, orientationOf(v)))
        set_obj_rot(v.id - 1, math.rad(r[1]), math.rad(r[2]), math.rad(r[3]))
    end
end

function Transforms.rotateByMatrix(selectedObjects, rotation, pivot)
    rotBy(selectedObjects, rotation, pivot)
end

function Transforms.previewScale(selectedObjects, scale, baseSides, pivot, frame)
    local world = inWorldOnly(selectedObjects)
    if #world == 0 then return end
    pivot = pivot or { getSelectionPivot(selectedObjects) }
    frame = frame or pickGroupFrame(selectedObjects)
    for _, v in ipairs(world) do
        local s = baseSides[v.id]
        if s then set_obj_sides(v.id - 1, s[1], s[2], s[3]) end
    end
    for _, p in ipairs((planScale(world, scale, pivot, frame))) do
        if inWorld(p.obj) then
            local id = p.obj.id - 1
            set_obj_pos(id, p.pos[1], p.pos[2], p.pos[3])
            set_obj_sides(id, p.sides[1], p.sides[2], p.sides[3])
            applyFileRotation(p.obj)
        end
    end
end
Transforms.orientationOf = orientationOf
Transforms.scaleSidesFor = scaleSides
Transforms.scaleSidesAlong = function(...) return scaleSidesAlong(...) end

local WORLD_AXES = { { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }

local function contactShape(obj)
    local p = positionOf(obj)
    local sx, sy, sz = sidesOf(obj)
    local shape, axes = shapeIdOf(obj), getLocalAxes(obj)
    if shape == SHAPE.SPHERE then return { kind = "round", c = p, a = { 0, 0, 0 }, r = sx } end
    if shape == SHAPE.CAPSULE then
        local z = axes[3]
        return { kind = "round", c = p, a = { z[1] * sy / 2, z[2] * sy / 2, z[3] * sy / 2 }, r = sx }
    end
    local aligned = true
    for i = 1, 3 do
        local a = axes[i]
        local big = math.max(math.abs(a[1]), math.abs(a[2]), math.abs(a[3]))
        if big < 1 - 1e-6 then aligned = false end
    end
    if aligned then return nil end
    return { kind = "box", c = p, axes = axes, half = { sx / 2, sy / 2, sz / 2 } }
end

function Transforms.surfaceDistance(obj, d)
    local axes, l = getLocalAxes(obj), {}
    for i = 1, 3 do l[i] = axes[i][1] * d[1] + axes[i][2] * d[2] + axes[i][3] * d[3] end
    return MGE.Contact.exitDistance(Shape.nameOf(shapeIdOf(obj)), { sidesOf(obj) }, l)
end

local function boxOf(list)
    local min, max = groupBounds(list, WORLD_AXES)
    if min[1] > max[1] then return nil end
    return { min = min, max = max, shape = #list == 1 and contactShape(list[1]) or nil }
end

function Transforms.alignOffset(objects, ref, axes, mode)
    local min, max = groupBounds(objects, WORLD_AXES)
    local rmin, rmax = groupBounds({ ref }, WORLD_AXES)
    if min[1] > max[1] or rmin[1] > rmax[1] then return nil end
    local offset = { 0, 0, 0 }
    for i = 1, 3 do
        if axes[i] then
            if mode == "min" then
                offset[i] = rmin[i] - min[i]
            elseif mode == "max" then
                offset[i] = rmax[i] - max[i]
            elseif mode == "center" then
                offset[i] = (rmin[i] + rmax[i] - min[i] - max[i]) / 2
            elseif mode == "touch" then
                offset[i] = rmax[i] - min[i]
            else
                offset[i] = rmin[i] - max[i]
            end
        end
    end
    local lit = (axes[1] and 1 or 0) + (axes[2] and 1 or 0) + (axes[3] and 1 or 0)
    if (mode == "touch" or mode == "-touch") and lit == 1 then
        local i = axes[1] and 1 or axes[2] and 2 or 3
        local towards = { 0, 0, 0 }
        towards[i] = mode == "touch" and -1 or 1
        local refBox, first = boxOf({ ref }), nil
        for _, obj in ipairs(objects) do
            local box = boxOf({ obj })
            local t = box and MGE.GizmoMath.firstContact(box, refBox, offset, towards)
            if t and (not first or t < first) then first = t end
        end
        if first then offset[i] = offset[i] + towards[i] * first end
    end
    return offset
end

local SNAP_MOVERS = 64

function Transforms.snapBoxes(selection, withAtmo)
    local movers, selected = {}, {}
    for _, obj in ipairs(selection) do
        selected[obj] = true
        if #selection <= SNAP_MOVERS then
            local box = boxOf({ obj })
            if box then
                box.obj = obj
                movers[#movers + 1] = box
            end
        end
    end
    if #selection > SNAP_MOVERS then movers[1] = boxOf(selection) end
    local obstacles = {}
    local function collect(list)
        for _, obj in ipairs(list or {}) do
            local box = not selected[obj] and boxOf({ obj })
            if box then
                for _, m in ipairs(movers) do
                    if MGE.GizmoMath.overlaps(m, box) and MGE.Contact.collides(m, box, { 0, 0, 0 }) then
                        m.skip = m.skip or {}
                        m.skip[box] = true
                    end
                end
                obstacles[#obstacles + 1] = box
            end
        end
    end
    collect(ModData.parsed.env_obj)
    if withAtmo then collect(ModData.parsed.atmo) end
    return movers, obstacles
end

function Transforms.alignOffsets(objects, ref, axes, mode, each)
    local out = {}
    local group = not each and Transforms.alignOffset(objects, ref, axes, mode) or nil
    for _, obj in ipairs(objects) do
        out[obj] = (each and Transforms.alignOffset({ obj }, ref, axes, mode)) or group or { 0, 0, 0 }
    end
    return out
end

function Transforms.previewMoves(objects, offsets)
    for _, v in ipairs(objects) do
        if inWorld(v) then
            local p, o = positionOf(v), offsets[v] or { 0, 0, 0 }
            set_obj_pos(v.id - 1, p[1] + o[1], p[2] + o[2], p[3] + o[3])
            applyFileRotation(v)
        end
    end
end

function Transforms.moveEach(objects, offsets)
    local byId, moved = {}, false
    for _, v in ipairs(objects) do
        local o = offsets[v]
        if o and (math.abs(o[1]) + math.abs(o[2]) + math.abs(o[3]) > 1e-6) then
            local p = positionOf(v)
            local pos = { p[1] + o[1], p[2] + o[2], p[3] + o[3] }
            if inWorld(v) then set_obj_pos(v.id - 1, pos[1], pos[2], pos[3]) end
            applyFileRotation(v)
            writeVectorProperty(v, "pos", pos)
            moved = true
        end
        if v.kind ~= "atmo" then byId[v.id] = o or { 0, 0, 0 } end
    end
    if not moved then return end
    if MGE.Camera.followMoves then MGE.Camera.focus(objects) end
    local linked = Joints.getLinked(Joints.idSet(worldOnly(objects)))
    for _, joint in ipairs(linked) do
        local a, b = byId[joint.obj1], byId[joint.obj2]
        Joints.transformPos(joint, function(x, y, z)
            return x + (a[1] + b[1]) / 2, y + (a[2] + b[2]) / 2, z + (a[3] + b[3]) / 2
        end)
    end
    History.commit()
    if #linked > 0 then MGE.apply() end
    Transforms.onChanged()
end

function Transforms.bounds(objects) return groupBounds(objects, WORLD_AXES) end

Transforms.groupExtents = groupExtents
Transforms.rotBy = rotBy
Transforms.scaleBy = scaleBy

return Transforms
