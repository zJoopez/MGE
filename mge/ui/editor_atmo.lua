local Rows = MGE.EditorRows
local ModData = MGE.ModData
local History = MGE.History
local sharedChoice = Rows.sharedChoice

local Colliders = MGE.AtmoPlay.Colliders
local Flight = MGE.AtmoPlay.Flight

local function setCollision(which, on)
    local changed = false
    for _, obj in ipairs(ModData.getSelectedAtmo()) do
        local t = { Colliders.collision(obj.props) }
        t[which] = on
        local line = nil
        if not (t[1] and t[2] and t[3]) then
            line = string.format("%d %d %d", t[1] and 1 or 0, t[2] and 1 or 0, t[3] and 1 or 0)
        end
        if obj.props.prop_collide ~= line or obj.props.prop_hits or obj.props.prop_real then
            obj.props.prop_collide, obj.props.prop_hits, obj.props.prop_real = line, nil, nil
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    Rows.afterAtmoEdit()
end

local function hasThrust(obj)
    return Flight.parseThrust(obj.props.thrust) ~= nil
end

local function startsActive(obj)
    return Colliders.startsActive(obj.props, hasThrust(obj))
end

local function setActive(on)
    local changed = false
    for _, obj in ipairs(ModData.getSelectedAtmo()) do
        local line = nil
        if on ~= hasThrust(obj) then line = on and "1" or "0" end
        if obj.props.prop_motion ~= line then
            obj.props.prop_motion = line
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    Rows.afterAtmoEdit()
end

local function buildAtmoRows(holder, selected)
    if not Rows.atmoShown() then return end
    local items = {}
    for which, label in ipairs({ "Player", "Dynamic", "Atmo" }) do
        local lit = sharedChoice(selected, function(obj) return (select(which, Colliders.collision(obj.props))) end)
            == true
        items[which] = { label = label, active = lit, onClick = function() setCollision(which, not lit) end }
    end
    Rows.createToggleButtonRow("Collision", holder, items,
        "Props in Atmo Play. Player / Dynamic: becomes\nreal near players / dynamic objects (both off:\n" ..
        "never real). Atmo: hits other flying props.")
    local active = sharedChoice(selected, startsActive) == true
    Rows.createToggleButtonRow("Motion", holder, {
        { label = "Active", active = active, onClick = function() setActive(not active) end },
    }, "Props in Atmo Play. Active: moves from the first\nframe. Off: still until something reaches it.\n" ..
        "Default: on with thrust.")
end

Rows.object.atmo = buildAtmoRows

return {}
