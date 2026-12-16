-- Gizmo target for the Parts list (docs/players-parts.md). Previews move the selected bodies and their Mirror
-- twins with set_body_*; selected joints are drawn by the highlight (joints alone: Move, and Scale for their radius).
-- The release rewrites their lines in each player's frame (BodyParts.measureFrame, fitted at frame 0), one undo step
-- and a reload. Bodies can't be resized live: Scale previews through the highlight (PartTarget.scalePreview).
-- In place (Transforms.inPlace) and Shift's snapping work as on objects

local Mat3 = MGE.Mat3
local BodyParts = MGE.BodyParts

---@class PartTarget
local PartTarget = {
    ---@type { entries: table[] }? a scale drag in progress: entries carry .scaled (drawn by the highlight)
    scalePreview = nil,
    ---@type table[]? a move / rotate drag's entries: joints carry .preview (drawn by the highlight)
    preview = nil,
    MAX_MISS = 0.02, -- a fitted frame missing more: the bodies aren't where the mod puts them
}
MGE.PartTarget = PartTarget

-- the mirror across the player frame's x plane
local S = { { -1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }

---Rows like the game's matrix, columns the part's axes in the world
local function bodyRot(b) return Mat3.fromTB(b.rot) end

---The world mirror that swaps a player's twins (across its frame's x = cx plane)
---@param frame BodyFrame
---@param cx number
local function reflector(frame, cx)
    local M = Mat3.mul(frame.R, Mat3.mul(S, Mat3.transpose(frame.R)))
    return {
        matrix = M,
        point = function(w) return BodyParts.toWorld(frame, BodyParts.mirrorPos(BodyParts.toFile(frame, w), cx)) end,
        vector = function(v) return Mat3.apply(M, v) end,
        rotation = function(W) return Mat3.mul(M, Mat3.mul(W, M)) end,
    }
end

---Sides scaled along the part's own axes, like objects (Transforms.applySideFactors)
---@param shape string
---@param s number[]
---@param f number[]
---@return number[]
function PartTarget.scaleSides(shape, s, f)
    return MGE.Transforms.applySideFactors(s, f, shape == "sphere", shape == "cylinder")
end

---A joint's radius under scale factors: a ball, as spheres
---@param factors number[]
---@return number
local function ballFactor(factors) return math.abs(factors[1] * factors[2] * factors[3]) ^ (1 / 3) end

local MIN_RADIUS = 0.01

---The map that scales along the frame's axes (its columns)
---@param frame number[][]
---@param f number[]
---@return number[][]
local function scaleMap(frame, f)
    return Mat3.mul(Mat3.mul(frame, { { f[1], 0, 0 }, { 0, f[2], 0 }, { 0, 0, f[3] } }), Mat3.transpose(frame))
end

---Sides scaled along a frame's axes, as objects' (Transforms.sideFactors)
---@param shape string
---@param s number[]
---@param rot number[][] columns: the part's axes
---@param frame number[][] columns: the scale's axes
---@param factors number[]
---@return number[]
local function sidesAlong(shape, s, rot, frame, factors)
    return PartTarget.scaleSides(shape, s, MGE.Transforms.sideFactors(Mat3.transpose(rot), frame, factors))
end

---A part's size along its own axes (Shape.extents)
---@param shape string
---@param s number[]
---@return number[]
function PartTarget.extents(shape, s)
    return MGE.Shape.extents(s, shape)
end

---Sides that give the typed size along the part's own axes, solved like objects' Scale row
---@param shape string
---@param s number[]
---@param typed (number?)[] x y z sizes, nil axes don't change
---@return number[]? sides nil when nothing changes
---@return integer? axis one it can't reach (sides nil then)
---@return number? reached that axis' size
function PartTarget.sizeSides(shape, s, typed)
    local scale, axis, reached = MGE.Transforms.solveScale(function(f)
        return PartTarget.extents(shape, f and PartTarget.scaleSides(shape, s, f) or s)
    end, typed)
    if not scale or axis then return nil, axis, reached end
    return PartTarget.scaleSides(shape, s, scale)
end

local warnedKey = nil

---@param parts SelectedPart[]
---@param key string
---@return table? target
local function build(parts, key)
    local PartList, Players = MGE.PartList, MGE.Players
    local info, entries, selected = {}, {}, {}
    local anyBody = false
    for _, part in ipairs(parts) do
        if not info[part.player] and Players.exists(part.player) then
            local section = BodyParts.section(MGE.ModData.parsed, part.player)
            local frame = BodyParts.measureFrame(part.player, section)
            if not frame or frame.worst > PartTarget.MAX_MISS then
                if warnedKey ~= key then
                    warnedKey = key
                    MGE.say("gizmo off: P" .. part.player .. " moved, go back to frame 0")
                end
                return nil
            end
            info[part.player] = { frame = frame, section = section,
                reflect = reflector(frame, BodyParts.mirrorX(section)) }
        end
        local id = Players.partId(part.player, part.kind, part.name) -- extra limbs too
        if info[part.player] and id then
            selected[part.player .. part.kind .. part.name] = true
            entries[#entries + 1] = { player = part.player, id = id, name = part.name, kind = part.kind }
            if part.kind == "body" then anyBody = true end
        end
    end
    if #entries == 0 then return nil end
    -- joints alone don't turn; Scale sizes their radius, so only the white cube
    if not anyBody and MGE.Gizmo and MGE.Gizmo.mode == "rotate" then return nil end
    if PartList.mirror then
        for i = 1, #entries do
            local e = entries[i]
            local twin = BodyParts.mirrorTwin(e.name, info[e.player].section, e.kind)
            local twinId = twin and Players.partId(e.player, e.kind, twin) -- an extra limb may have none
            if twinId and not selected[e.player .. e.kind .. twin] then
                entries[#entries + 1] = { player = e.player, id = twinId, name = twin, kind = e.kind, twin = true,
                    source = e }
            end
        end
    end

    ---@return number[]
    local function livePos(e)
        if e.kind == "joint" then return { get_joint_pos(e.player, e.id) } end
        local b = get_body_info(e.player, e.id)
        return { b.pos.x, b.pos.y, b.pos.z }
    end
    local pivot, n = { 0, 0, 0 }, 0
    for _, e in ipairs(entries) do
        if not e.twin then
            local p = livePos(e)
            pivot, n = { pivot[1] + p[1], pivot[2] + p[2], pivot[3] + p[3] }, n + 1
        end
    end
    pivot = { pivot[1] / n, pivot[2] / n, pivot[3] / n }
    local axes = Mat3.IDENTITY
    for _, e in ipairs(entries) do
        if e.kind == "body" then
            axes = bodyRot(get_body_info(e.player, e.id))
            break
        end
    end

    local t = { parts = entries, scalable = true, uniformScaleOnly = not anyBody }
    function t.pivot() return { pivot[1], pivot[2], pivot[3] } end
    function t.frame() return axes end
    function t.begin()
        for _, e in ipairs(entries) do
            e.pos = livePos(e)
            if e.kind == "body" then
                local b = get_body_info(e.player, e.id)
                e.rot, e.shape, e.sides = bodyRot(b), MGE.Shape.nameOf(b.shape), { b.sides.x, b.sides.y, b.sides.z }
            end
        end
    end
    -- bodies move live; joints are drawn at e.preview by the highlight (set_joint_pos moves only the ball, not the hinge)
    local function place(e, p, m)
        if e.kind == "joint" then
            e.preview = p
            PartTarget.preview = entries
            return
        end
        set_body_pos(e.player, e.id, p[1], p[2], p[3])
        set_body_rotation_m(e.player, e.id, MGE.Highlight.toMatrixTB(m))
    end
    function t.previewMove(offset)
        for _, e in ipairs(entries) do
            if e.pos then
                local o = e.twin and info[e.player].reflect.vector(offset) or offset
                place(e, { e.pos[1] + o[1], e.pos[2] + o[2], e.pos[3] + o[3] }, e.rot)
            end
        end
    end
    function t.previewRotate(W)
        for _, e in ipairs(entries) do
            if e.pos then
                local r = info[e.player].reflect
                local w = e.twin and r.rotation(W) or W
                local c = MGE.Transforms.inPlace and e.pos or e.twin and r.point(pivot) or pivot
                place(e, Mat3.turnAbout(w, e.pos, c), e.rot and Mat3.mul(w, e.rot))
            end
        end
    end
    function t.previewScale(factors)
        local map = not MGE.Transforms.inPlace and scaleMap(axes, factors) or nil
        for _, e in ipairs(entries) do
            if e.pos then
                local r, p = info[e.player].reflect, e.pos
                if map and e.twin then
                    p = r.point(Mat3.turnAbout(map, r.point(p), pivot))
                elseif map then
                    p = Mat3.turnAbout(map, p, pivot)
                end
                if e.kind == "joint" then
                    e.scaled = { pos = p, radius = (get_joint_radius(e.player, e.id) or 0.1) * ballFactor(factors) }
                else
                    local frame = e.twin and Mat3.mul(r.matrix, axes) or axes
                    e.scaled = { pos = p, sides = sidesAlong(e.shape, e.sides, e.rot, frame, factors) }
                end
            end
        end
        PartTarget.scalePreview = { entries = entries }
    end
    function t.restoreLive()
        PartTarget.scalePreview, PartTarget.preview = nil, nil
        for _, e in ipairs(entries) do
            e.preview, e.scaled = nil, nil
            if e.pos and e.kind == "body" then place(e, e.pos, e.rot) end
        end
    end
    ---Commits a position edit: the bodies, the joints between them and the selected joints, in one go
    ---@param posFn (fun(fr: BodyFrame, player: integer): fun(p: number[], name: string, kind: string?): number[])?
    ---@param rotFn (fun(fr: BodyFrame): fun(r: number[]): number[])?
    ---@param axisFn (fun(fr: BodyFrame): fun(a: number[]): number[])? the same joints' axes
    local function editPositions(posFn, rotFn, axisFn)
        PartList.edit(function(section, player, bodies, mirrorX, joints)
            local fr = info[player] and info[player].frame
            if not fr then return end
            local p, r = posFn and posFn(fr, player), rotFn and rotFn(fr)
            BodyParts.transform(section, player, bodies, { pos = p, rot = r, axis = axisFn and axisFn(fr) }, mirrorX,
                joints)
        end)
    end
    function t.moveBy(offset)
        t.restoreLive()
        editPositions(function(fr)
            local d = Mat3.apply(Mat3.transpose(fr.R), offset)
            return function(p) return { p[1] + d[1], p[2] + d[2], p[3] + d[3] } end
        end)
    end

    ---Shift's snapping, as objects' (Transforms.snapBoxes): the selected bodies against the mod's objects and every
    ---other body. Twins count for neither: they move the other way
    local function snapBoxes()
        local Contact, GizmoMath = MGE.Contact, MGE.GizmoMath
        local movers, own = {}, {}
        for _, e in ipairs(entries) do
            if e.kind == "body" then
                own[e.player .. ":" .. e.id] = true
                if not e.twin then -- as grabbed: the preview moved the live ones
                    local box = Contact.snapBox(e.shape, e.pos, e.sides, Mat3.transpose(e.rot))
                    box.obj = e
                    movers[#movers + 1] = box
                end
            end
        end
        local _, obstacles = MGE.Transforms.snapBoxes({})
        for player = 0, MGE.Main.getPlayerCount() - 1 do
            for _, part in ipairs(Players.exists(player) and Players.parts(player, "body") or {}) do
                if not own[player .. ":" .. part.id] then
                    local b = get_body_info(player, part.id)
                    obstacles[#obstacles + 1] = Contact.snapBox(MGE.Shape.nameOf(b.shape),
                        { b.pos.x, b.pos.y, b.pos.z }, { b.sides.x, b.sides.y, b.sides.z }, Mat3.transpose(bodyRot(b)))
                end
            end
        end
        for _, m in ipairs(movers) do
            for _, o in ipairs(obstacles) do
                if GizmoMath.overlaps(m, o) and Contact.collides(m, o, { 0, 0, 0 }) then
                    m.skip = m.skip or {}
                    m.skip[o] = true
                end
            end
        end
        return movers, obstacles
    end
    if anyBody then t.snapBoxes = snapBoxes end

    ---Each body its own offset (Settings > Snapping: Each), a joint the average of its bodies'
    ---@param offsets table<table, number[]> by entry, world
    ---@return fun(player: integer, name: string, kind: string?): number[] world, a twin's as its source's
    local function offsetsBy(offsets)
        local by, any = {}, { 0, 0, 0 }
        for _, e in ipairs(entries) do
            local o = offsets[e.source or e]
            if o then by[e.player .. ":" .. e.name], any = o, o end
        end
        return function(player, name, kind)
            if kind ~= "joint" then return by[player .. ":" .. name] or { 0, 0, 0 } end
            local link = BodyParts.linkOf(player, name, info[player].section) or {}
            local a, b = by[player .. ":" .. tostring(link[1])], by[player .. ":" .. tostring(link[2])]
            a, b = a or b or any, b or a or any
            return { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2 }
        end
    end
    function t.previewMoves(offsets)
        local of = offsetsBy(offsets)
        for _, e in ipairs(entries) do
            if e.pos then
                local o = of(e.player, e.name, e.kind)
                if e.twin then o = info[e.player].reflect.vector(o) end
                place(e, { e.pos[1] + o[1], e.pos[2] + o[2], e.pos[3] + o[3] }, e.rot)
            end
        end
    end
    function t.moveEach(offsets)
        t.restoreLive()
        local far = 0
        for _, o in pairs(offsets) do far = math.max(far, math.abs(o[1]) + math.abs(o[2]) + math.abs(o[3])) end
        if far < 1e-6 then return end
        local of = offsetsBy(offsets)
        editPositions(function(fr, player)
            local back = Mat3.transpose(fr.R)
            return function(p, name, kind)
                local d = Mat3.apply(back, of(player, name, kind))
                return { p[1] + d[1], p[2] + d[2], p[3] + d[3] }
            end
        end)
    end
    function t.rotateByMatrix(W)
        t.restoreLive()
        editPositions(not MGE.Transforms.inPlace and function(fr)
            local wf, pf = BodyParts.rotationToFile(fr, W), BodyParts.toFile(fr, pivot)
            return function(p) return Mat3.turnAbout(wf, p, pf) end
        end or nil, function(fr)
            local wf = BodyParts.rotationToFile(fr, W)
            return function(r) return BodyParts.rotLine(Mat3.mul(wf, BodyParts.rotMatrix(r))) end
        end, function(fr) -- as objects' joints: they turn with the parts they link, in place too
            local wf = BodyParts.rotationToFile(fr, W)
            return function(a) return Mat3.apply(wf, a) end
        end)
    end
    function t.scaleBy(factors)
        t.restoreLive()
        local inPlace = MGE.Transforms.inPlace
        PartList.edit(function(section, player, bodies, mirrorX, joints)
            local fr = info[player] and info[player].frame
            if not fr then return end
            -- the scale's axes in the player frame, a twin's seen in the mirror
            local own, frame = {}, Mat3.mul(Mat3.transpose(fr.R), axes)
            local twinFrame = Mat3.mul(S, frame)
            for _, n in ipairs(bodies) do own[n:lower()] = true end
            local function sides(s, name)
                local rot = BodyParts.rotMatrix(BodyParts.vector(section, "body", name, "rot") or { 0, 0, 0 })
                return sidesAlong(BodyParts.shape(section, name) or "box", s, rot, own[name] and frame or twinFrame,
                    factors)
            end
            local pos = nil
            if not inPlace then
                local map, c = scaleMap(frame, factors), BodyParts.toFile(fr, pivot)
                pos = function(p) return Mat3.turnAbout(map, p, c) end
            end
            -- the selected joints' radius, and (not in place) the radius of those between scaled parts
            local sized = BodyParts.transform(section, player, bodies, { pos = pos, sides = sides, grip = sides },
                mirrorX, joints)
            for _, n in ipairs(BodyParts.withTwins(joints, mirrorX ~= nil, section, "joint")) do sized[n] = true end
            for n in pairs(sized) do
                local r = (BodyParts.jointNumber(section, n, "radius") or 0.1) * ballFactor(factors)
                BodyParts.setJointNumber(section, { n }, "radius", math.max(r, MIN_RADIUS))
            end
        end)
    end
    return t
end

local cached, cachedKey = nil, nil

---The Parts list's gizmo target, nil without a selection or while the bodies aren't at the loaded pose
---@return table?
function PartTarget.get()
    if MGE.reloadPending then return nil end
    local parts = MGE.PartList.selected()
    if #parts == 0 then return nil end
    local keys = {}
    for i, p in ipairs(parts) do keys[i] = p.player .. ":" .. p.kind .. ":" .. p.name end
    local ws = get_world_state()
    local key = table.concat(keys, ",") .. "|" .. tostring(MGE.History.index) .. "|" .. tostring(ws.match_frame) ..
        "|" .. tostring(MGE.PartList.mirror) .. "|" .. tostring(MGE.Gizmo and MGE.Gizmo.mode)
    if key ~= cachedKey then
        cachedKey = key
        cached = build(parts, key)
    end
    return cached
end

---Forgets the cached target (a reload placed the bodies again)
function PartTarget.reset()
    cached, cachedKey = nil, nil
    PartTarget.scalePreview, PartTarget.preview = nil, nil
end

return PartTarget
