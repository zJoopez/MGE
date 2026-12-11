-- Groups overlay (the Objects / Atmo list's Groups button): the shown list's named groups (utils/groups.lua).
-- A name selects its group and closes (Shift adds it to the selection); the name field makes and renames them.
-- Every change is one undo step without a reload. Works by name on the current lists (undo swaps the objects)

local Widgets = MGE.Widgets
local ScrollList = MGE.ScrollList
local Groups = MGE.Groups
local ModData = MGE.ModData
local px = Widgets.px

---@class GroupsOverlay
local GroupsOverlay = {}
MGE.GroupsOverlay = GroupsOverlay

local EDIT = "../textures/menu/general/buttons/edit.tga"
local TRASH = "../textures/menu/general/buttons/trash.tga"

---@param atmo boolean
---@return FileParserEnvObj[]
local function objectsOf(atmo)
    return atmo and ModData.parsed.atmo or ModData.parsed.env_obj
end

---@param atmo boolean
---@return FileParserEnvObj[]
local function selectedOf(atmo)
    local out = {}
    for _, obj in ipairs(objectsOf(atmo)) do
        if obj.selected then out[#out + 1] = obj end
    end
    return out
end

---@param n integer
---@return string
local function count(n) return n .. (n == 1 and " object" or " objects") end

---Opens the overlay for the shown list (Atmo or Objects) unless an overlay is open
function GroupsOverlay.open()
    if MGE.overlayOpen() then return end
    local Main = MGE.Main
    local atmo = Main.listTab == "atmo"
    local w, h = math.min(px(460), WIN_W - 20), math.min(px(420), WIN_H - 20)
    local pad, titleH, fieldH, buttonH = px(10), px(44), px(30), px(36)
    local overlay, box = Widgets.overlay("groupsOverlay", { w = w, h = h, title = atmo and "Atmo groups" or "Groups",
        titleH = titleH, pad = pad, camera = true })
    disable_camera_movement()
    local function close() overlay:kill() end
    -- the overlay blocks list scrolling (UIScrollbarIgnore): allow it over the box, as the file picker does
    box:addCustomDisplay(function()
        UIScrollbarIgnore = not (MOUSE_X >= box.pos.x and MOUSE_X <= box.pos.x + box.size.w and
            MOUSE_Y >= box.pos.y and MOUSE_Y <= box.pos.y + box.size.h)
    end)
    local innerW = w - pad * 2

    -- the name field and New
    local newW = px(160)
    local fieldBg = box:addChild({
        pos = { pad, titleH },
        size = { innerW - newW - pad, fieldH },
        bgColor = Widgets.BAR_COLOR,
        rounded = 4,
    }, true)
    local input = TBMenu:spawnTextField2(fieldBg, {}, nil, "Name", {
        fontId = Widgets.FONT,
        textScale = Widgets.TEXT_SCALE_SMALL,
        textAlign = CENTERMID,
        darkerMode = true,
    })
    Widgets.closeOnEscape(input)
    ---@return string
    local function typed() return Groups.clean(input.textfieldstr[1]) end

    local listY = titleH + fieldH + pad
    local footY = h - pad - buttonH
    local hint = box:addChild({ pos = { pad, footY - pad / 2 - Widgets.INFO_HEIGHT },
        size = { innerW, Widgets.INFO_HEIGHT } })
    local listHolder = box:addChild({ pos = { pad, listY }, size = { innerW, hint.shift.y - pad / 2 - listY } })
    Widgets.button(box, { x = w - pad - px(120), y = footY, w = px(120), h = buttonH }, "Close", close)

    local rebuild ---@type fun()
    ---One undo step, no reload; the Objects list's also go into the working copy (the atmo keeps itself)
    ---@param fn fun(): boolean false: nothing changed
    local function edit(fn)
        local wasApplied = not atmo and MGE.dataKey() == MGE.appliedKey
        if not fn() then return end
        MGE.History.commit()
        if not atmo then MGE.writeQuietly(wasApplied) end
        if not overlay.destroyed then rebuild() end
    end

    ---@param name string
    ---@return boolean taken (says so)
    local function taken(name)
        if not Groups.exists(objectsOf(atmo), name) then return false end
        MGE.say("there's already a group named " .. name)
        return true
    end

    ---@return FileParserEnvObj[]? the selection, nil (says so) without one
    local function selection()
        local selected = selectedOf(atmo)
        if #selected > 0 then return selected end
        MGE.say("select objects first")
        return nil
    end

    ---Selects the group: only it, or added to the selection
    ---@param name string
    ---@param additive boolean
    local function pick(name, additive)
        for _, obj in ipairs(objectsOf(atmo)) do
            obj.selected = (Groups.has(obj, name) or (additive and obj.selected)) and true or nil
        end
        close()
        Main.updateWindow()
        Main.selectionMade()
    end

    -- the field names a new group, or renames the one whose pencil is lit
    local renaming = nil ---@type string?
    local actionHolder = box:addChild({ pos = { w - pad - newW, titleH }, size = { newW, fieldH } })
    local action ---@type fun()

    ---@param name string? the group being renamed, nil: New
    local function setRenaming(name)
        if overlay.destroyed then return end
        renaming = name
        actionHolder:kill(true)
        local button = Widgets.button(actionHolder, { x = 0, y = 0, w = newW, h = fieldH },
            name and "Rename" or "New from selection", function() action() end, Widgets.TEXT_SCALE_SMALL)
        Widgets.popupBelow(button, name and ("Renames " .. name .. " to the typed name\n(Enter too; its pencil again: cancel)")
            or "A group of the selected objects,\nnamed as typed (Enter too)")
        Widgets.infoText(hint, name and ("Renaming " .. name .. ": edit the name above, then Enter")
            or "Click a name to select its group (Shift: add to the selection)")
        rebuild()
    end

    action = function()
        local name = typed()
        if name == "" then return MGE.say("type a name first") end
        local from = renaming
        if from then
            if name ~= from and taken(name) then return end
            input:clearTextfield()
            setRenaming(nil)
            edit(function() return name ~= from and Groups.rename(objectsOf(atmo), from, name) > 0 end)
            return
        end
        if taken(name) then return end
        local selected = selection()
        if not selected then return end
        input:clearTextfield()
        edit(function() return Groups.add(selected, name) > 0 end)
    end
    input:addEnterAction(function() action() end)

    rebuild = function()
        listHolder:kill(true)
        local groups = Groups.list(objectsOf(atmo))
        ScrollList.create(listHolder, { x = 0, y = 0, w = innerW, h = listHolder.size.h }, groups,
            function(row, group)
                local rh, gap = row.size.h, Widgets.GAP
                local textW = px(58)
                local buttonsW = textW * 2 + rh * 2 + gap * 3
                local countW = px(80)
                -- lit while the whole group is selected
                local all = true
                for _, obj in ipairs(group.members) do
                    if not obj.selected then
                        all = false
                        break
                    end
                end
                if all then row.bgColor = ScrollList.selectedColor end
                row:addChild({ pos = { 5, 0 }, size = { row.size.w - buttonsW - countW - 15, rh } })
                    :addAdaptedText(group.name, nil, nil, Widgets.FONT, LEFTMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
                row:addChild({ pos = { row.size.w - buttonsW - countW - 5, 0 }, size = { countW, rh } })
                    :addAdaptedText(count(#group.members), nil, nil, Widgets.FONT, RIGHTMID, Widgets.TEXT_SCALE_SMALL,
                        nil, nil)
                row:addMouseUpHandler(function() pick(group.name, get_keyboard_shift() ~= 0) end)
                local holder = row:addChild({ pos = { row.size.w - buttonsW, 0 }, size = { buttonsW, rh } })
                local buttons = Widgets.buttonRow(holder, 0, rh, {
                    { label = "Add", onClick = function()
                        local selected = selection()
                        if selected then edit(function() return Groups.add(selected, group.name) > 0 end) end
                    end },
                    { label = "Remove", onClick = function()
                        local selected = selection()
                        if not selected then return end
                        edit(function()
                            if Groups.remove(selected, group.name) > 0 then return true end
                            MGE.say("none of the selected objects are in " .. group.name)
                            return false
                        end)
                    end },
                    { icon = EDIT, label = "Rename: puts the name above to edit, then Enter\n(again: cancel)",
                        onClick = function()
                            input:clearTextfield()
                            if renaming == group.name then return setRenaming(nil) end
                            input.textfieldstr[1], input.textfieldindex = group.name, #group.name
                            setRenaming(group.name)
                        end },
                    { icon = TRASH, label = "Delete the group (its objects stay)", onClick = function()
                        MGE.confirm("Delete group " .. group.name .. "?\nIts objects stay. Undo brings it back.",
                            function()
                                if renaming == group.name then
                                    input:clearTextfield()
                                    setRenaming(nil)
                                end
                                edit(function() return Groups.remove(objectsOf(atmo), group.name) > 0 end)
                            end)
                    end },
                }, gap, Widgets.TEXT_SCALE_SMALL, Widgets.PANEL_STYLE)
                Widgets.popupBelow(buttons[1], "Add the selected objects to this group")
                Widgets.popupBelow(buttons[2], "Take the selected objects out of this group")
                if renaming == group.name then Widgets.light(buttons[3], true) end
            end, nil, "No groups yet\nSelect objects, type a name, then New from selection")
    end
    setRenaming(nil) -- the New button, then the list
end

return GroupsOverlay
