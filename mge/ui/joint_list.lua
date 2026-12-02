local joint_list = {}
MGE.JointList = joint_list

local Main = MGE.Main
local ModData = MGE.ModData
local Joints = MGE.Joints
local ScrollList = MGE.ScrollList

local function slots()
    local list = {}
    for id = 1, MGE.MAX_ENV_JOINTS do list[id] = { id = id, joint = Joints.find(id) } end
    return list
end

local function allSelected()
    local joints = ModData.parsed.env_obj_joint
    if #joints == 0 then return false end
    for _, joint in ipairs(joints) do
        if not Main.selectedJoints[joint.id] then return false end
    end
    return true
end

function joint_list.newJoint()
    local id = Joints.nextId()
    if not id then
        Joints.haveRoom(1)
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

function joint_list.duplicate()
    local ids = Joints.duplicate(Main.selectedJoints)
    if ids then Main.selectJointsOnly(ids) end
end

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

local pickPage = 1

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

function joint_list.create(view)
    local barIcons = Main.setListActions({
        { label = "Select all joints, or only the current slot (Ctrl + A)", icon = MGE.scriptPath .. "textures/selectall.tga", wide = true,
            onClick = function() Main.toggleSelectAllJoints() end },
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
        onClick = function(slot, additive) Main.selectJoint(slot.id, additive) end,
        popup = function(slot)
            if not slot.joint then return "Joint " .. slot.id .. ": empty, link 2 objects under Place" end
            return "Joint " .. slot.id .. ": objects " .. tostring(slot.joint.obj1) .. " and " .. tostring(slot.joint.obj2)
        end,
    })
end

return joint_list
