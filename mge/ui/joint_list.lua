-- The Objects list on its Joints tab: all MAX_ENV_JOINTS slots in a grid (empty ones faint). One slot is always
-- current and selected; Shift + click adds slots. An empty slot opens the page's Place group, where Create makes the
-- joint. While a Link side is picking, the objects show instead

local joint_list = {}
MGE.JointList = joint_list -- for the shortcuts

local Main = MGE.Main
local ModData = MGE.ModData
local Joints = MGE.Joints
local ScrollList = MGE.ScrollList

---@class JointSlot
---@field id integer
---@field joint FileParserEnvObjJoint? nil for an empty slot
---@field reservedFor integer[]? the joints whose helper's ball this slot locks

---@return JointSlot[] every slot in id order
local function slots()
    local list = {}
    local _, reserved = MGE.JointBalls.reserved()
    for id = 1, MGE.MAX_ENV_JOINTS do list[id] = { id = id, joint = Joints.find(id), reservedFor = reserved[id] } end
    return list
end

---@return boolean every joint is selected (false without joints)
local function allSelected()
    local joints = ModData.parsed.env_obj_joint
    if #joints == 0 then return false end
    for _, joint in ipairs(joints) do
        if not Main.selectedJoints[joint.id] then return false end
    end
    return true
end

---New: the lowest empty slot with up to two selected objects already picked
function joint_list.newJoint()
    local id = Joints.nextId()
    if not id then
        Joints.haveRoom(1) -- says they're full
        return
    end
    Main.selectJointsOnly({ id })
    Joints.resetDraft()
    local draft = Joints.editDraft(id)
    local objects = ModData.getSelected()
    if #objects >= 1 and #objects <= 2 then
        draft.obj1 = objects[1].id
        draft.obj2 = objects[2] and objects[2].id or nil
    end
    Main.openGroups.objJoints = "place"
    Main.updateWindow()
end

---Duplicate: copies in the lowest empty slots, selected
function joint_list.duplicate()
    local ids = Joints.duplicate(Main.selectedJoints)
    if not ids then return end
    Main.selectJointsOnly(ids)
    Main.updateWindow() -- the reload refreshed it with the old selection
end

---Delete: asks first; the emptied slots stay selected
function joint_list.deleteSelected()
    local joints = Main.selectedJointList()
    local count = #joints
    if count == 0 or (MGE.confirmOverlay and not MGE.confirmOverlay.destroyed) then return end
    local message = "Delete " .. (count == 1 and "joint " .. joints[1].id or count .. " selected joints") ..
        "?\nUndo can bring them back."
    MGE.confirm(message, function()
        Joints.resetDraft()
        Joints.remove(Main.selectedJoints)
    end)
end

-- the object grid's page while picking
local pickPage = 1

---The objects, while a Link side is picking: a click picks into it (lit: the draft's; static ones faint)
---@param view UIElement
---@param slot integer
local function createObjects(view, slot)
    local objects = {}
    for _, obj in ipairs(ModData.parsed.env_obj) do table.insert(objects, obj) end
    table.sort(objects, function(a, b) return a.id < b.id end)
    local max = MGE.MAX_NONSTATIC_OBJECTS
    pickPage = MGE.ObjSelector.pagedGrid(view, objects, pickPage, Main.pageSize, function(page)
        pickPage = page
        Main.updateWindow()
    end, {
        label = function(obj) return tostring(obj.id) end,
        emptyText = "Mod has no objects\nLinking needs 2",
        isSelected = function(obj) return Joints.draftHas(Joints.draftFor(slot), obj.id) end,
        isDimmed = function(obj) return ModData.isStatic(obj, true) end,
        onClick = function(obj) Joints.pickDraft(slot, obj.id) end,
        popup = function(obj)
            return "Object " .. obj.id .. (ModData.isStatic(obj, true) and " (static)" or "") ..
                (obj.id > max and "\nAbove id " .. max .. ": linking it reindexes it down" or "")
        end,
    })
end

---@param view UIElement list area, emptied by the caller
function joint_list.create(view)
    -- no New (new joints are empty slots) or Import / Export (joints export with their objects)
    local barIcons = Main.setListActions({
        { label = "Select all joints, or only the current slot (Ctrl + A)", icon = MGE.scriptPath .. "textures/selectall.tga", wide = true,
            onClick = function() Main.toggleSelectAllJoints() end },
        { label = "Duplicate selected joints (Ctrl + D)", icon = MGE.scriptPath .. "textures/duplicate.tga", wide = true,
            onClick = joint_list.duplicate },
        { label = "Delete selected joints (Del)", icon = "../textures/menu/general/buttons/trash.tga", wide = true,
            onClick = joint_list.deleteSelected },
    })
    Main.lightWhile(barIcons[1], allSelected)

    local picking = Main.linkSlot()
    if picking then return createObjects(view, picking) end
    MGE.ObjSelector.grid(view, { x = 0, y = 0, w = view.size.w, h = view.size.h }, slots(), {
        label = function(slot) return tostring(slot.id) end,
        isSelected = function(slot) return Main.selectedJoints[slot.id] end,
        isDimmed = function(slot) return slot.joint == nil end,
        isReserved = function(slot) return slot.reservedFor ~= nil end,
        onClick = function(slot, additive) if not slot.reservedFor then Main.selectJoint(slot.id, additive) end end,
        popup = function(slot)
            if slot.reservedFor then
                return "Joint " .. slot.id .. ": kept for the helper of joint " .. table.concat(slot.reservedFor, ", ")
            end
            if not slot.joint then return "Joint " .. slot.id .. ": empty, link 2 objects under Place" end
            return "Joint " .. slot.id .. ": objects " .. tostring(slot.joint.obj1) .. " and " .. tostring(slot.joint.obj2)
        end,
    })
end

return joint_list
