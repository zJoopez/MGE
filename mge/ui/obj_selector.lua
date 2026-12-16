local obj_selector = {}
MGE.ObjSelector = obj_selector -- its grid is shared with the joint lists

local Main = MGE.Main
local ModData = MGE.ModData
local ScrollList = MGE.ScrollList
local Widgets = MGE.Widgets

local GRID_COLUMNS = 6
local GRID_GAP = MGE.Widgets.GAP

-- cell colors: selected lighter, the text stays white
local CELL_TEXT = { 1, 1, 1, 1 }
local CELL_SELECTED_TEXT = CELL_TEXT
local CELL_DIMMED_TEXT = { 1, 1, 1, 0.35 } -- e.g. an empty joint slot
local CELL_DIMMED_BG = { 0, 0, 0, 0.15 }
local CELL_RESERVED_BG = { 0.42, 0.3, 0.08, 1 } -- an id a joint's helper uses (hidden ball, its lock)

---@param cell UIElement
---@param selected boolean?
---@param dimmed boolean?
---@param reserved boolean?
local function styleCell(cell, selected, dimmed, reserved)
    if reserved then
        cell.bgColor, cell.hoverColor, cell.uiColor = CELL_RESERVED_BG, CELL_RESERVED_BG, CELL_TEXT
    elseif selected then
        cell.bgColor = Widgets.SELECTED_COLOR
        cell.hoverColor = Widgets.SELECTED_COLOR
        cell.uiColor = CELL_SELECTED_TEXT
    else
        cell.bgColor = dimmed and CELL_DIMMED_BG or TB_MENU_DEFAULT_BG_COLOR
        cell.hoverColor = Widgets.HOVER_COLOR
        cell.uiColor = dimmed and CELL_DIMMED_TEXT or CELL_TEXT
    end
    cell.pressedColor = TB_MENU_DEFAULT_DARKEST_COLOR
end

---@class GridListOptions
---@field label fun(item: any): string cell text
---@field isSelected fun(item: any): boolean?
---@field onClick fun(item: any, additive: boolean) changes the selection, the cells are restyled after
---@field popup (fun(item: any): string?)? hover text of a cell
---@field isDimmed (fun(item: any): boolean?)? drawn faint while not selected
---@field isReserved (fun(item: any): boolean?)? taken by a helper: its own color
---@field columns integer? cells per row, default GRID_COLUMNS
---@field emptyText string? shown when there are no items

---Grid list: a button per item, selected ones pale. Clicks restyle the cells in place (a rebuild would
---reset the scroll)
---@param view UIElement
---@param rect { x: number, y: number, w: number, h: number }
---@param items any[]
---@param opts GridListOptions
---@param toReload UIElement? see ScrollList.create
---@return fun() restyles the cells (for selections changed elsewhere)
function obj_selector.grid(view, rect, items, opts, toReload)
    local columns = opts.columns or GRID_COLUMNS
    local gridRows = {}
    for i, item in ipairs(items) do
        local r = math.ceil(i / columns)
        gridRows[r] = gridRows[r] or {}
        table.insert(gridRows[r], item)
    end
    local function restyle(item, cell)
        styleCell(cell, opts.isSelected(item), opts.isDimmed and opts.isDimmed(item),
            opts.isReserved and opts.isReserved(item))
    end

    ---@type table<any, UIElement> cells on this page
    local cells = {}
    local function restyleAll()
        for item, cell in pairs(cells) do
            if not cell.destroyed then restyle(item, cell) end
        end
    end
    ScrollList.create(view, rect, gridRows, function(rowElement, rowItems)
        local cellW = (rowElement.size.w - GRID_GAP * (columns + 1)) / columns
        for c, item in ipairs(rowItems) do
            local cell = rowElement:addChild({
                -- GRID_GAP between cells and rows
                pos = { GRID_GAP + (c - 1) * (cellW + GRID_GAP), GRID_GAP / 2 },
                size = { cellW, rowElement.size.h - GRID_GAP },
                interactive = true,
                -- colors on creation: toriui sets up the hover animation from them
                bgColor = TB_MENU_DEFAULT_BG_COLOR,
                hoverColor = Widgets.HOVER_COLOR,
                pressedColor = TB_MENU_DEFAULT_DARKEST_COLOR,
            }, true)
            cells[item] = cell
            restyle(item, cell)
            cell:addAdaptedText(opts.label(item), nil, nil, MGE.Widgets.FONT, CENTERMID, MGE.Widgets.TEXT_SCALE, nil, nil)
            local text = opts.popup and opts.popup(item)
            if text then Widgets.popupBelow(cell, text) end
            cell:addMouseUpHandler(function()
                opts.onClick(item, get_keyboard_shift() ~= 0)
                restyleAll()
            end)
        end
    end, toReload, opts.emptyText, true)
    return restyleAll
end

---A grid page, under a pager row when there are several
---@param view UIElement
---@param items any[]
---@param page integer
---@param pageSize integer
---@param onPage fun(page: integer) the pager: keep the page and rebuild
---@param opts GridListOptions
---@return integer page clamped
function obj_selector.pagedGrid(view, items, page, pageSize, onPage, opts)
    local list, shown, pageCount = ScrollList.paginate(items, page, pageSize)
    local pagerH = pageCount > 1 and ScrollList.rowHeight or 0
    if pageCount > 1 then
        local pagerRow = view:addChild({ pos = { 0, 0 }, size = { view.size.w, pagerH } })
        ScrollList.createPager(pagerRow, { x = 0, y = 0, w = view.size.w, h = pagerH }, shown, pageCount, onPage)
    end
    obj_selector.grid(view, { x = 0, y = pagerH, w = view.size.w, h = view.size.h - pagerH }, list, opts)
    return shown
end

---The Objects list, or with mode "atmo" the Atmo list (A1, A2...): same grid and bar
---@param view UIElement
---@param fullList FileParserEnvObj[] the objects, or the atmo objects (ui/main.lua)
---@param mode "atmo"?
local function create(view, fullList, mode)
    local atmo = mode == "atmo"

    -- the ids helpers' hidden balls take, in id order among the objects
    local items, reserved = fullList, not atmo and MGE.JointBalls and MGE.JointBalls.reserved() or {}
    if next(reserved) then
        items = {}
        local ids = {}
        for id in pairs(reserved) do ids[#ids + 1] = id end
        table.sort(ids)
        local k = 1
        for _, obj in ipairs(fullList) do
            while ids[k] and ids[k] < obj.id do
                items[#items + 1], k = { id = ids[k], reservedFor = reserved[ids[k]] }, k + 1
            end
            items[#items + 1] = obj
        end
        for i = k, #ids do items[#items + 1] = { id = ids[i], reservedFor = reserved[ids[i]] } end
    end

    local list = atmo and "atmo" or "objects"
    Main.pages[list] = obj_selector.pagedGrid(view, items, Main.pages[list], Main.pageSize, function(page)
        Main.pages[list] = page
        Main.updateWindow()
    end, {
        label = function(obj) return (atmo and "A" or "") .. tostring(obj.id) end,
        emptyText = atmo and "Atmo has no objects\nTry adding some"
            or "Mod has no objects\nTry adding some",
        isSelected = function(obj) return obj.selected end,
        isReserved = function(obj) return obj.reservedFor ~= nil end,
        popup = function(obj)
            return obj.reservedFor and "Object " .. obj.id .. ": hidden ball for the helper of joint " ..
                table.concat(obj.reservedFor, ", ") or nil
        end,
        onClick = function(obj, additive)
            if obj.reservedFor then return end
            local selected = ModData.clickSelect(obj, additive)
            Main.onSelectionChanged()
            if selected then Main.selectionMade() end
        end,
    })

    -- Select all is lit while everything is selected; long lists are checked every few frames only
    local RECHECK_FRAMES, LONG_LIST = 10, 500
    local lit, sinceCheck = false, RECHECK_FRAMES
    local function allSelected()
        if #fullList == 0 then return false end
        sinceCheck = sinceCheck + 1
        if #fullList > LONG_LIST and sinceCheck < RECHECK_FRAMES then return lit end
        sinceCheck = 0
        lit = true
        for _, obj in ipairs(fullList) do
            if not obj.selected then lit = false break end
        end
        return lit
    end

    -- the list's action bar (MGE.Editor loads after this module: looked up on click)
    local barIcons = Main.setListActions({
        { label = "Select / deselect all (Ctrl + A)", icon = MGE.scriptPath .. "textures/selectall.tga", wide = true,
            onClick = function() if atmo then Main.toggleSelectAllAtmo() else Main.toggleSelectAll() end end },
        { label = "Groups: name the selection to select it again later", icon = "../textures/menu/general/folder.tga",
            wide = true, onClick = function() MGE.GroupsOverlay.open() end },
        { label = atmo and "New atmo box (Ctrl + N)" or "New (Ctrl + N)", icon = "../textures/menu/general/buttons/addsign.tga",
            wide = true, onClick = function() if atmo then MGE.Assets.newAtmo() else MGE.Assets.newObject() end end },
        { label = "Duplicate (Ctrl + D)", icon = MGE.scriptPath .. "textures/duplicate.tga", wide = true,
            onClick = function() MGE.Editor.duplicate() end },
        { label = atmo and "Import an .atmo" or "Import", icon = MGE.scriptPath .. "textures/import.tga", wide = true,
            onClick = function() if atmo then MGE.Assets.openAtmoImport() else MGE.Assets.openImport() end end },
        { label = atmo and "Export the selected as an .atmo" or "Export", icon = MGE.scriptPath .. "textures/export.tga",
            wide = true, onClick = function() if atmo then MGE.Assets.exportAtmo() else MGE.Assets.export() end end },
        { label = "Delete (Del)", icon = "../textures/menu/general/buttons/trash.tga", wide = true,
            onClick = function() MGE.Editor.deleteSelected() end },
    })
    Main.lightWhile(barIcons[1], allSelected)
end

obj_selector.create = create

return obj_selector
