local Rows = MGE.EditorRows
local ModData = MGE.ModData
local History = MGE.History
local FileHandler = MGE.FileHandler
local getSelected = ModData.getEditSelection
local atmoShown = Rows.atmoShown
local inwuts = Rows.inputs
local sharedChoice = Rows.sharedChoice
local createInputRow = Rows.createInputRow
local createChoiceRow = Rows.createChoiceRow
local readInputs = Rows.readInputs

local THRUST_DEFAULT = { frames = 1, dir = { 0, 0, 0 }, space = 0 }

local function parseThrust(line)
    if not line then return nil end
    local n = {}
    for v in line:gmatch("%S+") do table.insert(n, tonumber(v) or 0) end
    return {
        frames = math.floor(n[1] or THRUST_DEFAULT.frames),
        dir = { n[2] or 0, n[3] or 0, n[4] or 0 },
        space = (n[5] or THRUST_DEFAULT.space) ~= 0 and 1 or 0,
    }
end

local function getThrust(obj)
    return parseThrust(obj.props.thrust)
end

local thrustBeforeOff = {}

local function offKey(obj)
    return (obj.kind == "atmo" and "a" or "o") .. tostring(obj.id)
end

local function rememberedThrust(obj)
    local kept = thrustBeforeOff[offKey(obj)]
    if kept and kept.pos == obj.props.pos and kept.sides == obj.props.sides then return kept.thrust end
    return nil
end

local function formatThrust(thrust)
    return thrust.frames .. " " .. FileHandler.formatNumbers(thrust.dir[1], thrust.dir[2], thrust.dir[3]) ..
        " " .. thrust.space
end

local function thrustRows(holder, items, opts)
    local any = #items > 0
    local function shown(it) return opts.read(it) or THRUST_DEFAULT end
    inwuts[opts.frames] = createInputRow("Frames", holder, function()
        local typed = readInputs(inwuts[opts.frames], 1)[1]
        if not typed or not any then return end
        opts.edit(function(thrust)
            thrust.frames = math.max(1, math.floor(typed + 0.5))
            return thrust
        end)
    end, Rows.sharedHints(items, 1, function(it) return shown(it).frames end, Rows.numberHint, { "1" }),
        "Pushes every N frames, 1: every frame.", nil, { whole = true })
    inwuts[opts.dir] = createInputRow("Direction", holder, function(_, i)
        local typed = readInputs(inwuts[opts.dir], i)[i]
        if not typed or not any then return end
        opts.edit(function(thrust)
            thrust.dir[i] = typed
            return thrust
        end)
    end, Rows.sharedHints(items, 3, function(it) return shown(it).dir end, Rows.numberHint, { "0", "0", "0" }),
        opts.dirHelp)
    local current = sharedChoice(items, function(it)
        local thrust = opts.read(it)
        return thrust and thrust.space or "off"
    end)
    createChoiceRow("Axes", holder,
        { { label = "Off", value = "off" }, { label = "World", value = 0 }, { label = opts.own, value = 1 } }, current,
        function(space)
            if not any then return end
            opts.edit(function(thrust)
                if space == "off" then return nil end
                thrust.space = space
                return thrust
            end)
        end, opts.axesHelp)
end

Rows.thrust = { parse = parseThrust, format = formatThrust, DEFAULT = THRUST_DEFAULT, rows = thrustRows }

local function editThrust(edit)
    local changed = false
    for _, v in ipairs(getSelected()) do
        local had = getThrust(v)
        local current = had or parseThrust(rememberedThrust(v)) or THRUST_DEFAULT
        local thrust = edit({ frames = current.frames, dir = { current.dir[1], current.dir[2], current.dir[3] },
            space = current.space })
        local value = thrust and formatThrust(thrust) or nil
        if value ~= (had and formatThrust(had) or nil) then
            if not value and had then
                thrustBeforeOff[offKey(v)] = { thrust = formatThrust(had), pos = v.props.pos, sides = v.props.sides }
            elseif value then
                thrustBeforeOff[offKey(v)] = nil
            end
            v.props.thrust = value
            changed = true
        end
    end
    if not changed then return end
    History.commit()
    if atmoShown() then Rows.afterAtmoEdit() else MGE.apply() end
end

local function buildThrust(holder, selected)
    thrustRows(holder, selected, {
        read = getThrust,
        edit = editThrust,
        frames = "thrustFrames",
        dir = "thrustDir",
        own = "Object",
        dirHelp = "Push along the axes below. Turns thrust on if it's off.",
        axesHelp = "Off: no thrust. World: world axes.\nObject: turns with the object." ..
            (atmoShown() and "\nAtmo: only props (not Static) fly, in Atmo Play." or ""),
    })
end

Rows.object.thrust = buildThrust

return {
    inputs = { rebuilt = { "thrustFrames", "thrustDir" } },
}
