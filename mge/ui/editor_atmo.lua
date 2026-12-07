-- The Atmo list's rows in the Atmo Play page's Props group: how atmo objects behave in Atmo Play. Collision
-- (`collide <player> <objects>`, no line: both off): Player / Objects make an object real near players / near the
-- mod's dynamic objects and carried props, and drawn flights hit it with Objects on; both off: only drawn. Motion
-- (`prop_motion`, props): Active moves from the first frame, off waits to be reached; default: active with thrust.
-- Undo steps (a Collision change reloads when the pools change)
local Rows = MGE.EditorRows
local ModData = MGE.ModData
local sharedChoice = Rows.sharedChoice

local Colliders = MGE.AtmoPlay.Colliders
local Flight = MGE.AtmoPlay.Flight

---Sets one Collision toggle (1 player, 2 objects) on the selected atmo objects, one undo step. No line when both
---are off
---@param which integer
---@param on boolean
local function setCollision(which, on)
    local changed = false
    for _, obj in ipairs(ModData.getSelectedAtmo()) do
        local t = { Colliders.collision(obj.props) }
        t[which] = on
        local line = nil -- both off: no line
        if t[1] or t[2] then line = Colliders.collideLine(t[1], t[2]) end
        if obj.props.collide ~= line then
            obj.props.collide = line
            changed = true
        end
    end
    if not changed then return end
    Rows.commitEdit(true)
end

---Whether an atmo object's thrust pushes (zero force or step: no)
local function hasThrust(obj)
    return Flight.parseThrust(obj.props.thrust) ~= nil
end

---Whether an atmo object starts active (its prop_motion, else whether it has a thrust)
local function startsActive(obj)
    return Colliders.startsActive(obj.props, hasThrust(obj))
end

---Sets Motion's Active on the selected atmo objects (no line for the default), one undo step
---@param on boolean
local function setActive(on)
    local changed = false
    for _, obj in ipairs(ModData.getSelectedAtmo()) do
        local line = nil -- the default: no line
        if on ~= hasThrust(obj) then line = on and "1" or "0" end
        if obj.props.prop_motion ~= line then
            obj.props.prop_motion = line
            changed = true
        end
    end
    if not changed then return end
    Rows.commitEdit(true)
end

---Collision and Motion rows (nothing on the Objects list)
---@param holder UIElement
---@param selected FileParserEnvObj[] the selected atmo objects
local function buildAtmoRows(holder, selected)
    if not Rows.atmoShown() then return end
    -- lit when all selected have it on; a click sets all
    local items = {}
    for which, label in ipairs({ "Player", "Objects" }) do
        local lit = sharedChoice(selected, function(obj) return (select(which, Colliders.collision(obj.props))) end)
            == true
        items[which] = { label = label, active = lit, onClick = function() setCollision(which, not lit) end }
    end
    Rows.createToggleButtonRow("Collision", holder, items,
        "Solid in Atmo Play near players / near moving\nobjects and props (flying props hit it).\n" ..
        "Both off: only drawn.")
    local active = sharedChoice(selected, startsActive) == true
    Rows.createToggleButtonRow("Motion", holder, {
        { label = "Active", active = active, onClick = function() setActive(not active) end },
    }, "Props in Atmo Play. Active: moves from the first\nframe. Off: still until something reaches it.\n" ..
        "Default: on with thrust.")
end

Rows.object.atmo = buildAtmoRows

---@type EditorPanelModule
return {}
