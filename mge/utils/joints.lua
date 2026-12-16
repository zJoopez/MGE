-- env_obj_joint helpers. Env joints have no live setters: edits go to props and show after a reload.

---@class Joints
local Joints = {}
MGE.Joints = Joints
local ModData = MGE.ModData

---@param value string?
---@return number, number, number
local function parseVector(value)
    local x, y, z = tostring(value or ""):match("(%S+)%s+(%S+)%s+(%S+)")
    return tonumber(x) or 0, tonumber(y) or 0, tonumber(z) or 0
end

---@return string
local function formatVector(x, y, z)
    return MGE.FileHandler.formatNumbers(x, y, z)
end

---@param objects { id: integer }[]
---@return table<integer, boolean>
function Joints.idSet(objects)
    local set = {}
    for _, obj in ipairs(objects) do set[obj.id] = true end
    return set
end

---Joints whose both linked objects are in ids
---@param ids table<integer, boolean>
---@param joints FileParserEnvObjJoint[]?
---@return FileParserEnvObjJoint[]
function Joints.getLinked(ids, joints)
    local linked = {}
    for _, joint in ipairs(joints or ModData.parsed.env_obj_joint) do
        if ids[joint.obj1] and ids[joint.obj2] then
            table.insert(linked, joint)
        end
    end
    return linked
end

---Whether any joint has one of the objects at either end
---@param ids table<integer, boolean>
---@return boolean
function Joints.anyTouching(ids)
    for _, joint in ipairs(ModData.parsed.env_obj_joint) do
        if ids[joint.obj1] or ids[joint.obj2] then return true end
    end
    return false
end

---Object ids that are linked to any joint in the list
---@param joints FileParserEnvObjJoint[]
---@return table<integer, boolean>
function Joints.getObjectIds(joints)
    local ids = {}
    for _, joint in ipairs(joints or {}) do
        ids[joint.obj1] = true
        ids[joint.obj2] = true
    end
    return ids
end

---Unused joint ids (1-MAX_ENV_JOINTS), lowest first. The last ones stay back for the joints' balls (joint_balls.lua)
---@return integer[]
function Joints.freeIds()
    local used = {}
    for _, joint in ipairs(ModData.parsed.env_obj_joint) do
        if joint.id then used[joint.id] = true end
    end
    local free = {}
    for id = 1, MGE.MAX_ENV_JOINTS do
        if not used[id] then table.insert(free, id) end
    end
    for _ = 1, MGE.JointBalls and MGE.JointBalls.count() or 0 do table.remove(free) end
    return free
end

---Lowest unused joint id, nil when all MAX_ENV_JOINTS ids are taken
---@return integer?
function Joints.nextId()
    return Joints.freeIds()[1]
end

---Prints a message and returns false if `count` more joints don't fit the joint limit
---@param count integer
---@return boolean
function Joints.haveRoom(count)
    local free = #Joints.freeIds()
    if count <= free then return true end
    MGE.say("not enough joints: " .. count .. " needed, " .. free .. " free")
    return false
end

---Copy of a joint with new ids and its own props
---@param joint FileParserEnvObjJoint
---@param id integer
---@param obj1 integer
---@param obj2 integer
---@return FileParserEnvObjJoint
function Joints.copy(joint, id, obj1, obj2)
    return { kind = "env_obj_joint", id = id, obj1 = obj1, obj2 = obj2, props = ModData.copy(joint.props),
        lines = joint.lines }
end

---Copies joints linked between objects in idMap (old id -> new id) and adds them to the mod
---@param joints FileParserEnvObjJoint[]
---@param idMap table<integer, integer>
---@param jointIds integer[]? ids for the copies in order (free ones only); missing: lowest free id
---@return integer count
function Joints.copyLinked(joints, idMap, jointIds)
    local count = 0
    for _, joint in ipairs(joints) do
        local obj1, obj2 = idMap[joint.obj1], idMap[joint.obj2]
        local wanted = jointIds and jointIds[count + 1]
        -- callers check haveRoom first; nil only guards the limit
        local id = wanted and not Joints.find(wanted) and wanted or Joints.nextId()
        if obj1 and obj2 and id then
            table.insert(ModData.parsed.env_obj_joint, Joints.copy(joint, id, obj1, obj2))
            count = count + 1
        end
    end
    return count
end

---Removes joints linked to any of the ids (deleted objects)
---@param ids table<integer, boolean>
function Joints.removeLinkedToAny(ids)
    local joints = ModData.parsed.env_obj_joint
    for i = #joints, 1, -1 do
        if ids[joints[i].obj1] or ids[joints[i].obj2] then
            table.remove(joints, i)
        end
    end
end

---Moves joint anchor: fn receives x, y, z and returns new x, y, z
---@param joint FileParserEnvObjJoint
---@param fn fun(x: number, y: number, z: number): number, number, number
function Joints.transformPos(joint, fn)
    if not joint.props.pos then return end
    joint.props.pos = formatVector(fn(parseVector(joint.props.pos)))
end

---A dynamic object takes a joint's axis line in its own frame (the game turns it with the object's rot), a static one
---as a world direction (tools/objjoint_probe.lua)
---@param joint FileParserEnvObjJoint
---@return boolean an end is static: the line is a world direction
function Joints.axisInWorld(joint)
    for _, id in ipairs({ joint.obj1, joint.obj2 }) do
        local obj = Joints.objectById(id)
        if obj and ModData.isStatic(obj, true) then return true end
    end
    return false
end

---Rotates joint axis direction: fn receives x, y, z and returns new x, y, z
---@param joint FileParserEnvObjJoint
---@param fn fun(x: number, y: number, z: number): number, number, number
function Joints.transformAxis(joint, fn)
    local axis = Joints.axisOf(joint)
    if axis then joint.props.axis = formatVector(fn(axis[1], axis[2], axis[3])) end
end

---@param joint FileParserEnvObjJoint
---@return boolean the joint can't turn: no range line, or both limits the same (measured: such a joint holds, and
---without an axis line it does at any angle)
function Joints.isLocked(joint)
    local range = MGE.FileHandler.numbers(joint.props.range)
    return (range[1] or 0) == (range[2] or 0)
end

---@param joint FileParserEnvObjJoint
---@return number[]? its axis line; a hinge without one turns about x in the game. nil: a lock without one
function Joints.axisOf(joint)
    if joint.props.axis then return { parseVector(joint.props.axis) } end
    return not Joints.isLocked(joint) and { 1, 0, 0 } or nil
end

-- Joint list buttons: each is one undo step and a reload; joints stay in id order

local function sortJoints()
    table.sort(ModData.parsed.env_obj_joint, function(a, b) return (a.id or 0) < (b.id or 0) end)
end

---@param ids table<integer, boolean>|integer[] joint ids, as a set or a list
---@return table<integer, boolean>
local function asSet(ids)
    local set = {}
    for k, v in pairs(ids) do
        if v == true then set[k] = true elseif type(v) == "number" then set[v] = true end
    end
    return set
end

---@param id integer? object id (1-based)
---@return FileParserEnvObj? the mod's object with that id
function Joints.objectById(id)
    for _, obj in ipairs(ModData.parsed.env_obj) do
        if obj.id == id then return obj end
    end
    return nil
end

---@param id integer? joint id
---@return FileParserEnvObjJoint?
function Joints.find(id)
    for _, joint in ipairs(ModData.parsed.env_obj_joint) do
        if joint.id == id then return joint end
    end
    return nil
end

---@param obj1 FileParserEnvObj
---@param obj2 FileParserEnvObj
---@return number[]
local function midpointOf(obj1, obj2)
    local a, b = MGE.Transforms.positionOf(obj1), MGE.Transforms.positionOf(obj2)
    return { (a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2 }
end

---Anchor halfway between two objects, as a pos line value
---@param obj1 FileParserEnvObj
---@param obj2 FileParserEnvObj
---@return string
function Joints.midpoint(obj1, obj2)
    local m = midpointOf(obj1, obj2)
    return formatVector(m[1], m[2], m[3])
end

---Halfway between a joint's two objects (where joints without a pos line start).
---nil when an object is gone
---@param joint FileParserEnvObjJoint
---@return number[]?
function Joints.jointMidpoint(joint)
    local a, b = Joints.objectById(joint.obj1), Joints.objectById(joint.obj2)
    if not a or not b then return nil end
    return midpointOf(a, b)
end

---The game doesn't join two static objects, so a new link between two makes both dynamic (static bit
---cleared). Call before fitLinkedIds and History.commit
---@param obj1 integer object id
---@param obj2 integer object id
local function unstaticLinked(obj1, obj2)
    local a, b = Joints.objectById(obj1), Joints.objectById(obj2)
    if not a or not b or not ModData.isStatic(a, true) or not ModData.isStatic(b, true) then return end
    local STATIC = MGE.FLAGS.STATIC
    for _, obj in ipairs({ a, b }) do
        local flag = tonumber(obj.props.flag) or get_obj_flag(obj.id - 1) or 0
        obj.props.flag = tostring(flag - bit.band(flag, STATIC))
    end
    MGE.say("objects " .. obj1 .. ", " .. obj2 .. " made dynamic (joints need it)")
end

---The game ignores joints to objects above id 48, so a new link to one reindexes all objects right
---away. Call before History.commit (same undo step)
---@param jointId integer for the message
---@param obj1 integer
---@param obj2 integer
local function fitLinkedIds(jointId, obj1, obj2)
    local max = MGE.MAX_NONSTATIC_OBJECTS
    if not max or (obj1 <= max and obj2 <= max) then return end
    ModData.refreshJointIds()
    local _, left = ModData.reindex()
    if left > 0 then
        MGE.say("joint " .. jointId .. ": " .. left .. " objects still above id " .. max ..
            " (joints need 1-" .. max .. "): make some static")
    end
end

-- new joints are visible: shown in game and clickable from any list
Joints.NEW_VISIBLE = "1"

-- Joints panel edits: each is one undo step and a reload

---Numbers in a prop value, missing ones 0 ("3.6 -3.6" for range, "0 0 1" for axis)
---@param value string?
---@param count integer
---@return number[]
function Joints.parseNumbers(value, count)
    local numbers, i = {}, 0
    for word in tostring(value or ""):gmatch("%S+") do
        i = i + 1
        if i > count then break end
        numbers[i] = tonumber(word) or 0
    end
    for k = i + 1, count do numbers[k] = 0 end
    return numbers
end

---Camera follow: frames the anchors after they moved, like moving objects
---@param joints FileParserEnvObjJoint[]
local function followAnchors(joints)
    local Camera = MGE.Camera
    if not Camera or not Camera.followMoves then return end
    local target = Joints.target(joints)
    if not target then return end
    local center = target.pivot()
    local radius = 0.5
    for _, joint in ipairs(target.joints) do
        local p = Joints.parseNumbers(joint.props.pos, 3)
        local d = math.sqrt((p[1] - center[1]) ^ 2 + (p[2] - center[2]) ^ 2 + (p[3] - center[3]) ^ 2)
        radius = math.max(radius, d + 0.5)
    end
    Camera.focusOn(center, radius)
end

---Writes a prop on joints, one undo step for all of them
---@param joints FileParserEnvObjJoint[]
---@param key string
---@param valueOf fun(joint: FileParserEnvObjJoint): string? new value, nil leaves that joint as it is
---@return boolean changed
function Joints.setProps(joints, key, valueOf)
    local changed = false
    for _, joint in ipairs(joints) do
        local value = valueOf(joint)
        if value ~= nil and joint.props[key] ~= value then
            joint.props[key] = value
            changed = true
        end
    end
    if not changed then return false end
    MGE.History.commit()
    MGE.apply()
    return true
end

---Moves anchors (one undo step) and lets camera follow frame them
---@param joints FileParserEnvObjJoint[]
---@param posOf fun(joint: FileParserEnvObjJoint): string? new pos line, nil leaves that joint as it is
---@return boolean changed
function Joints.moveAnchors(joints, posOf)
    local changed = Joints.setProps(joints, "pos", posOf)
    if changed then followAnchors(joints) end
    return changed
end

---Sets one number of a prop on joints (x of pos, low of range...), the other numbers stay
---@param joints FileParserEnvObjJoint[]
---@param key string
---@param index integer
---@param count integer numbers in the prop
---@param value number
---@return boolean changed
function Joints.setComponent(joints, key, index, count, value)
    return Joints.setProps(joints, key, function(joint)
        local numbers = Joints.parseNumbers(joint.props[key], count)
        numbers[index] = value
        return MGE.FileHandler.formatNumbers(unpack(numbers))
    end)
end

-- Move gizmo on the Joints tab: a drag only offsets the drawn anchors (posPreview); the release
-- writes the pos lines

---@class JointPosPreview
---@field ids table<integer, boolean> joints being dragged
---@field offset number[]

---@type JointPosPreview?
Joints.posPreview = nil

---A joint's anchor as drawn (pos line plus any drag), nil without a pos line
---@param joint FileParserEnvObjJoint
---@return number[]?
function Joints.anchorOf(joint)
    if not joint.props.pos then return nil end
    local p = Joints.parseNumbers(joint.props.pos, 3)
    local preview = Joints.posPreview
    if preview and preview.ids[joint.id] then
        local o = preview.offset
        p = { p[1] + o[1], p[2] + o[2], p[3] + o[3] }
    end
    return p
end

---Gizmo target for anchors: Move only, around their average. Joints without a pos line are left out
---@param joints FileParserEnvObjJoint[]
---@return GizmoTarget?
function Joints.target(joints)
    local list, ids = {}, {}
    local sx, sy, sz = 0.0, 0.0, 0.0
    for _, joint in ipairs(joints) do
        if joint.props.pos then
            local p = Joints.parseNumbers(joint.props.pos, 3)
            table.insert(list, joint)
            ids[joint.id] = true
            sx, sy, sz = sx + p[1], sy + p[2], sz + p[3]
        end
    end
    if #list == 0 then return nil end
    local n = #list
    local pivot = { sx / n, sy / n, sz / n } -- fixed while dragging
    local t = { joints = list } ---@type table
    function t.pivot() return pivot end
    function t.frame() return MGE.Mat3.IDENTITY end
    function t.previewMove(offset) Joints.posPreview = { ids = ids, offset = offset } end
    function t.previewRotate() end -- Move only
    function t.restoreLive() Joints.posPreview = nil end
    function t.moveBy(offset)
        t.restoreLive()
        Joints.moveAnchors(list, function(joint)
            local p = Joints.parseNumbers(joint.props.pos, 3)
            return formatVector(p[1] + offset[1], p[2] + offset[2], p[3] + offset[3])
        end)
    end
    function t.rotateByMatrix() t.restoreLive() end
    return t --[[@as GizmoTarget]]
end

---Pos row: moves the anchors so their center's axis becomes `value`. A joint without a pos line (the
---game locks its objects) starts from its objects' midpoint, which makes it a hinge there
---@param joints FileParserEnvObjJoint[]
---@param index integer 1-3
---@param value number
---@return boolean changed
function Joints.setPosAxis(joints, index, value)
    local target = Joints.target(joints)
    local delta = target and value - target.pivot()[index] or 0
    return Joints.moveAnchors(joints, function(joint)
        local p
        if joint.props.pos then
            p = Joints.parseNumbers(joint.props.pos, 3)
            p[index] = p[index] + delta
        else
            p = Joints.jointMidpoint(joint)
            if not p then return nil end
            p[index] = value
        end
        return formatVector(p[1], p[2], p[3])
    end)
end

---@param a FileParserEnvObj
---@param b FileParserEnvObj
---@param where "start"|"in"|"center"|"out"|"end"
---@return number[]? point nil: in / out of one shared center, or a surface out of reach
---@return FileParserEnvObj? away the object not in the world (surfaces are read from the game)
local function linePoint(a, b, where)
    local T = MGE.Transforms
    if where ~= "start" and where ~= "end" then
        if not T.inWorld(a) then return nil, a end
        if not T.inWorld(b) then return nil, b end
    end
    local ends = { a, b }
    return MGE.Contact.linePoint(T.positionOf(a), T.positionOf(b), where,
        function(i, d) return T.surfaceDistance(ends[i], d) end), nil
end

---Where Align puts a joint, on the line between its two objects (Contact.linePoint)
---@param joint FileParserEnvObjJoint
---@param where "start"|"in"|"center"|"out"|"end" start: its first object
---@return number[]? point
---@return string? why not
function Joints.alignPoint(joint, where)
    local a, b = Joints.objectById(joint.obj1), Joints.objectById(joint.obj2)
    if not a or not b then return nil, "joint " .. tostring(joint.id) .. ": its objects are gone" end
    local point, away = linePoint(a, b, where)
    if away then return nil, "joint " .. tostring(joint.id) .. ": object " .. away.id .. " isn't in the world" end
    if not point then return nil, "joint " .. tostring(joint.id) .. ": its objects share a center" end
    return point, nil
end

---Where Create puts a new joint: Align's Center (halfway between the facing surfaces); halfway between the
---centers when an object isn't in the world
---@param a FileParserEnvObj
---@param b FileParserEnvObj
---@return number[]
function Joints.newAnchor(a, b)
    return linePoint(a, b, "center") or midpointOf(a, b)
end

---Align: moves joints' anchors to Joints.alignPoint (a locked one becomes a hinge there), one undo step
---@param joints FileParserEnvObjJoint[]
---@param where "start"|"in"|"center"|"out"|"end"
---@return boolean changed
function Joints.alignAnchors(joints, where)
    return Joints.moveAnchors(joints, function(joint)
        local p, why = Joints.alignPoint(joint, where)
        if not p then
            MGE.say(why)
            return nil
        end
        return formatVector(p[1], p[2], p[3])
    end)
end

-- Link row: a slot's two objects as a draft. A side is picked (its button), then an object clicked in the world
-- or the list. The mod changes only on Create / Update; another slot drops the draft

---@class JointDraft
---@field jointId integer the slot (joint id) the draft is for
---@field obj1 integer?
---@field obj2 integer?
---@field was1 integer? the joint's link when the draft began
---@field was2 integer?

---@type JointDraft?
Joints.draft = nil
---@type "obj1"|"obj2"|nil the side the next object click goes into
Joints.linkPick = nil
---Set by ui/editor_joints.lua: called when the draft or the picked side changes
---@type fun()
Joints.onDraftChanged = function() end

---The slot's draft: the edited one, else its saved link, which also wins once undo or a reindex changed it.
---Reading doesn't keep it (the highlight reads every frame)
---@param slotId integer
---@return JointDraft
function Joints.draftFor(slotId)
    local joint = Joints.find(slotId)
    local was1, was2 = joint and joint.obj1, joint and joint.obj2
    local draft = Joints.draft
    if draft and draft.jointId == slotId and draft.was1 == was1 and draft.was2 == was2 then return draft end
    return { jointId = slotId, obj1 = was1, obj2 = was2, was1 = was1, was2 = was2 }
end

---The slot's draft, kept for changing it (a draft for another slot is dropped)
---@param slotId integer
---@return JointDraft
function Joints.editDraft(slotId)
    local draft = Joints.draftFor(slotId)
    Joints.draft = draft
    return draft
end

---Drops the draft: the saved link shows again
function Joints.resetDraft()
    Joints.draft, Joints.linkPick = nil, nil
end

---@param draft JointDraft
---@param objId integer
---@return boolean
function Joints.draftHas(draft, objId)
    return draft.obj1 == objId or draft.obj2 == objId
end

---Picks a side (again: off)
---@param side "obj1"|"obj2"
function Joints.togglePick(side)
    Joints.linkPick = Joints.linkPick ~= side and side or nil
    Joints.onDraftChanged()
end

---An object clicked while picking: into that side of the slot's draft (the other side's object: they trade
---places). An empty other side is picked next
---@param slotId integer
---@param objId integer
---@return boolean used
function Joints.pickDraft(slotId, objId)
    local side = Joints.linkPick
    if not side or not Joints.objectById(objId) then return false end
    local draft = Joints.editDraft(slotId)
    local other = side == "obj1" and "obj2" or "obj1"
    if draft[other] == objId then draft[other] = draft[side] end
    draft[side] = objId
    Joints.linkPick = not draft[other] and other or nil
    Joints.onDraftChanged()
    return true
end

---@param joint FileParserEnvObjJoint
---@param obj1 integer
---@param obj2 integer
---@return boolean the joint links these two, in either order
local function linksPair(joint, obj1, obj2)
    return (joint.obj1 == obj1 and joint.obj2 == obj2) or (joint.obj1 == obj2 and joint.obj2 == obj1)
end

---Links every listed slot to the two objects (joints keep their anchor, empty slots get new joints at
---Joints.newAnchor). One undo step
---@param slotIds integer[]
---@param obj1 integer object id
---@param obj2 integer object id
---@return integer changed slots that changed, 0 when none did or the objects can't be linked (says why)
function Joints.linkSlots(slotIds, obj1, obj2)
    if obj1 == obj2 then
        MGE.say("a joint links two different objects")
        return 0
    end
    local a, b = Joints.objectById(obj1), Joints.objectById(obj2)
    if not a or not b then
        MGE.say("the picked objects are gone, pick them again")
        return 0
    end
    local changed, anchor, room = 0, nil, #Joints.freeIds()
    for _, id in ipairs(slotIds) do
        if not Joints.find(id) then room = room - 1 end
    end
    if room < 0 then
        MGE.say("not enough joints: each helper in use keeps one")
        return 0
    end
    for _, id in ipairs(slotIds) do
        local joint = Joints.find(id)
        if joint then
            if not linksPair(joint, obj1, obj2) then
                joint.obj1, joint.obj2 = obj1, obj2
                changed = changed + 1
            end
        elseif id >= 1 and id <= MGE.MAX_ENV_JOINTS then
            if not anchor then
                local p = Joints.newAnchor(a, b)
                anchor = formatVector(p[1], p[2], p[3])
            end
            table.insert(ModData.parsed.env_obj_joint, { kind = "env_obj_joint", id = id, obj1 = obj1, obj2 = obj2,
                lines = {}, props = { pos = anchor, visible = Joints.NEW_VISIBLE } })
            changed = changed + 1
        end
    end
    if changed == 0 then return 0 end
    sortJoints()
    unstaticLinked(obj1, obj2)
    fitLinkedIds(slotIds[1], obj1, obj2)
    MGE.History.commit()
    MGE.apply()
    return changed
end

---What Create / Update would do with the slot's draft for the listed slots
---@param slotId integer the current slot, its draft
---@param slotIds integer[]? the slots Create / Update links, default only slotId
---@return "incomplete"|"new"|"changed"|"unchanged" new: the current slot is empty
function Joints.draftState(slotId, slotIds)
    local draft = Joints.draftFor(slotId)
    if not draft.obj1 or not draft.obj2 then return "incomplete" end
    local any = false
    for _, id in ipairs(slotIds or { slotId }) do
        local joint = Joints.find(id)
        if not joint or not linksPair(joint, draft.obj1, draft.obj2) then any = true end
    end
    if not any then return "unchanged" end
    return Joints.find(slotId) and "changed" or "new"
end

---Create / Update: links the listed slots to the slot's draft, then drops the draft
---@param slotId integer the current slot, its draft
---@param slotIds integer[]? the slots to link, default only slotId
---@return boolean done
function Joints.commitDraft(slotId, slotIds)
    local state = Joints.draftState(slotId, slotIds)
    if state == "incomplete" or state == "unchanged" then return false end
    local draft = Joints.draftFor(slotId)
    local done = Joints.linkSlots(slotIds or { slotId }, draft.obj1, draft.obj2) > 0
    if done then Joints.resetDraft() end
    return done
end

---Copies of joints (same objects and lines), new ids
---@param ids table<integer, boolean>|integer[] joint ids
---@return integer[]? new ids in the order of the copied ids, nil when nothing was copied
function Joints.duplicate(ids)
    local set = asSet(ids)
    local sources = {}
    for _, joint in ipairs(ModData.parsed.env_obj_joint) do
        if set[joint.id] then table.insert(sources, joint) end
    end
    if #sources == 0 or not Joints.haveRoom(#sources) then return nil end
    table.sort(sources, function(a, b) return a.id < b.id end)
    local newIds = {}
    for _, joint in ipairs(sources) do
        local id = Joints.nextId()
        table.insert(ModData.parsed.env_obj_joint, Joints.copy(joint, id, joint.obj1, joint.obj2))
        table.insert(newIds, id)
    end
    sortJoints()
    MGE.History.commit()
    MGE.apply()
    return newIds
end

---Removes joints; the others keep their ids
---@param ids table<integer, boolean>|integer[] joint ids
---@return integer removed
function Joints.remove(ids)
    local set = asSet(ids)
    local joints, removed = ModData.parsed.env_obj_joint, 0
    for i = #joints, 1, -1 do
        if set[joints[i].id] then
            table.remove(joints, i)
            removed = removed + 1
        end
    end
    if removed == 0 then return 0 end
    MGE.History.commit()
    MGE.apply()
    return removed
end
