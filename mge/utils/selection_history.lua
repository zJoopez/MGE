local ModData = MGE.ModData

local SelectionHistory = {
    limit = 50,
    layers = {},
}

local function listOf(layer)
    local parsed = ModData.parsed or {}
    return (layer == "atmo" and parsed.atmo or parsed.env_obj) or {}
end

local function current(layer)
    if layer == "parts" then
        local keys = {}
        for k in pairs(MGE.Main.selectedParts or {}) do keys[#keys + 1] = k end
        table.sort(keys)
        return keys
    end
    ModData.keyObjects(listOf(layer))
    local keys = {}
    for _, obj in ipairs(listOf(layer)) do
        if obj.selected then keys[#keys + 1] = obj.selKey end
    end
    return keys
end

local function same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local function recordLayer(layer)
    local h = SelectionHistory.layers[layer]
    if not h then
        h = { states = {}, index = 0 }
        SelectionHistory.layers[layer] = h
    end
    local now = current(layer)
    local top = h.states[h.index]
    if top and same(top, now) then return end
    for i = #h.states, h.index + 1, -1 do h.states[i] = nil end
    h.states[#h.states + 1] = now
    if #h.states > SelectionHistory.limit then table.remove(h.states, 1) end
    h.index = #h.states
end

function SelectionHistory.record()
    recordLayer("objects")
    recordLayer("atmo")
    if MGE.Main and MGE.Main.selectedParts then recordLayer("parts") end
end

function SelectionHistory.reset()
    SelectionHistory.layers = {}
end

function SelectionHistory.resetLayer(layer)
    SelectionHistory.layers[layer] = nil
end

local function apply(layer, keys)
    local wanted = {}
    for _, key in ipairs(keys) do wanted[key] = true end
    if layer == "parts" then
        MGE.Main.selectedParts = wanted
        return
    end
    for _, obj in ipairs(listOf(layer)) do
        obj.selected = wanted[obj.selKey] or nil
    end
end

function SelectionHistory.move(layer, step)
    recordLayer(layer)
    local h = SelectionHistory.layers[layer]
    local target = h.index + step
    if not h.states[target] then return false end
    h.index = target
    apply(layer, h.states[target])
    return true, #h.states[target]
end

function SelectionHistory.step(step)
    local Main = MGE.Main
    local tab = Main.listTab
    local objects = tab == "atmo" or (tab == "objects" and not Main.jointsShown())
    local layer = objects and tab or (Main.partsShown() and "parts") or nil
    if not layer then
        MGE.say("no selection history on this list")
        return
    end
    local moved, count = SelectionHistory.move(layer, step)
    if not moved then
        MGE.say(step < 0 and "no earlier selection" or "no later selection")
        return
    end
    Main.updateWindow()
    if count > 0 then
        if layer == "parts" then MGE.PartList.follow() else Main.selectionMade() end
    end
end

MGE.SelectionHistory = SelectionHistory
