-- config.cfg next to main.lua (gitignored, so updates keep it): Settings values and the color palette,
-- one "key value" a line (see Config.ENTRIES; palette lines are r g b a 0-255).
-- load runs before the window is built (UI size), apply once modules exist, save on Settings close and
-- on UI size / palette changes. Unknown keys and bad values are skipped
local Config = {}
MGE.Config = Config

-- Snap steps for the wheel over number fields and the gizmo's Ctrl snap (Shift: fine / 1 degree).
-- Kept here: the editor rows load after the config is applied
---@type number
Config.wheelStep = 0.5
---@type number
Config.wheelFineStep = 0.05
---@type number
Config.rotateStep = 15
-- Align and Shift-drag snapping: each selected object by itself (else the selection as one)
---@type boolean
Config.snapEach = true

---@class MgeConfigEntry
---@field key string
---@field kind "number"|"boolean"
---@field get fun(): number|boolean
---@field set fun(value: number|boolean)
---@field min number? smallest accepted (inclusive)
---@field max number? largest accepted
---@field whole boolean?

---The settings in the file, in this order. get / set reach the modules once they're loaded
---@type MgeConfigEntry[]
Config.ENTRIES = {
    { key = "uiScale", kind = "number", min = 0.5, max = 3,
        get = function() return tonumber(MGE_UI_SCALE) or (MGE.Widgets and MGE.Widgets.UI_SCALE) or 1.3 end,
        set = function(v) if MGE_UI_SCALE == nil then MGE_UI_SCALE = v end end }, -- a restart's choice wins
    { key = "cameraFollow", kind = "boolean",
        get = function() return MGE.Camera.followMoves end, set = function(v) MGE.Camera.followMoves = v end },
    { key = "inPlace", kind = "boolean",
        get = function() return MGE.Transforms.inPlace end, set = function(v) MGE.Transforms.inPlace = v end },
    { key = "rotateStep", kind = "number", min = 1e-6, max = 180,
        get = function() return Config.rotateStep end, set = function(v) Config.rotateStep = v --[[@as number]] end },
    { key = "maxDraws", kind = "number", min = 1, max = 100000, whole = true,
        get = function() return MGE.AtmoLayer.maxDraws end, set = function(v) MGE.AtmoLayer.maxDraws = v end },
    { key = "atmoShade", kind = "boolean",
        get = function() return MGE.AtmoLayer.shade end, set = function(v) MGE.AtmoLayer.shade = v end },
    { key = "wheelStep", kind = "number", min = 1e-6, max = 1000,
        get = function() return Config.wheelStep end, set = function(v) Config.wheelStep = v --[[@as number]] end },
    { key = "wheelFineStep", kind = "number", min = 1e-6, max = 1000,
        get = function() return Config.wheelFineStep end, set = function(v) Config.wheelFineStep = v --[[@as number]] end },
    { key = "propFlight", kind = "number", min = 1, max = 3, whole = true,
        get = function()
            for i, level in ipairs(MGE.AtmoPlay.Dynamics.LEVELS) do
                if level == MGE.Playable.flightLevel then return i end
            end
            return 2
        end,
        set = function(v) MGE.Playable.setFlightLevel(MGE.AtmoPlay.Dynamics.LEVELS[v]) end },
    { key = "propGhosts", kind = "boolean",
        get = function() return MGE.Playable.ghosts end, set = function(v) MGE.Playable.setGhosts(v) end },
    { key = "propPauseFar", kind = "boolean",
        get = function() return MGE.Playable.pauseFar end, set = function(v) MGE.Playable.setPauseFar(v) end },
    -- Align and Shift-drag snapping: every selected object by itself, or the selection as one
    { key = "snapEach", kind = "boolean",
        get = function() return Config.snapEach end, set = function(v) Config.snapEach = v --[[@as boolean]] end },
    -- the Players list's Mirror: applied before the UI loads, so ui/part_list.lua reads it from Config.values
    { key = "partsMirror", kind = "boolean",
        get = function() return MGE.PartList and MGE.PartList.mirror end,
        set = function(v) if MGE.PartList then MGE.PartList.mirror = v end end },
    -- the player's replaycache while props have it off; on load: the game closed first, give it back
    { key = "replayCache", kind = "number", min = 0, max = 100, whole = true,
        get = function() return MGE.Playable.cacheBefore() end,
        set = function(v)
            if MGE.Playable.cacheBefore() == nil then MGE.Playable.giveCacheBack(v) end
            Config.values.replayCache = MGE.Playable.cacheBefore()
            -- out of the file too, or each start gives it back again (apply saves once all are set)
            if Config.values.replayCache == nil then Config.saveAfterApply = true end
        end },
}

---@param key string
---@return MgeConfigEntry
function Config.entry(key)
    for _, e in ipairs(Config.ENTRIES) do
        if e.key == key then return e end
    end
    error("no config entry " .. key)
end

---@type table<string, number|boolean> values read from the file, by key
Config.values = {}
---@type boolean? an entry's set changed the file's value: apply writes the file once all are set
Config.saveAfterApply = nil
---@type number[][] the color picker's saved colors, r g b a with 1 for 255
Config.palette = {}

---@param entry MgeConfigEntry
---@param text string
---@return number|boolean|nil value, nil when it isn't a valid one
local function parseValue(entry, text)
    if entry.kind == "boolean" then
        if text == "1" or text == "true" then return true end
        if text == "0" or text == "false" then return false end
        return nil
    end
    local n = tonumber(text)
    if not n or n ~= n then return nil end
    if entry.whole then n = math.floor(n) end
    if (entry.min and n < entry.min) or (entry.max and n > entry.max) then return nil end
    return n
end

---@param c number[] r g b a, 1 is 255
---@return string "r g b a" 0-255
function Config.colorText(c)
    local n = {}
    for i = 1, 4 do n[i] = math.floor(math.max(0, math.min(1, c[i] or 1)) * 255 + 0.5) end
    return table.concat(n, " ")
end

---@param text string "r g b a" 0-255
---@return number[]? r g b a with 1 for 255, nil unless four numbers
function Config.parseColor(text)
    local n = {}
    for num in text:gmatch("%S+") do n[#n + 1] = tonumber(num) end
    if #n ~= 4 or not (n[1] and n[2] and n[3] and n[4]) then return nil end
    local c = {}
    for i = 1, 4 do c[i] = math.max(0, math.min(255, n[i])) / 255 end
    return c
end

---Reads a config text
---@param text string?
---@return table<string, number|boolean> values, number[][] palette
function Config.parse(text)
    local byKey = {}
    for _, entry in ipairs(Config.ENTRIES) do byKey[entry.key] = entry end
    local values, palette = {}, {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        local key, rest = line:match("^%s*(%S+)%s*(.-)%s*$")
        if key == "palette" then
            local c = Config.parseColor(rest)
            if c then palette[#palette + 1] = c end
        elseif key and byKey[key] then
            local v = parseValue(byKey[key], rest)
            if v ~= nil then values[key] = v end
        end
    end
    return values, palette
end

---@param values table<string, number|boolean>
---@param palette number[][]
---@return string
function Config.format(values, palette)
    local lines = {}
    for _, entry in ipairs(Config.ENTRIES) do
        local v = values[entry.key]
        if entry.kind == "boolean" and v ~= nil then
            lines[#lines + 1] = entry.key .. " " .. (v and "1" or "0")
        elseif type(v) == "number" then
            lines[#lines + 1] = entry.key .. " " .. string.format("%.10g", v)
        end
    end
    for _, c in ipairs(palette) do lines[#lines + 1] = "palette " .. Config.colorText(c) end
    return table.concat(lines, "\n") .. "\n"
end

---@return string path from data/script (the game's io.open)
function Config.path() return MGE.scriptPath .. "config.cfg" end

---@param path string
---@return string? text, nil without the file
local function readFile(path)
    local ok, file = pcall(io.open, path, "r")
    if not ok or not file then return nil end
    local text = file:read("*a")
    file:close()
    return text
end

---Reads config.cfg. The UI size goes straight to MGE_UI_SCALE (read by ui/widgets.lua), the rest waits
---for Config.apply. Imports a legacy assets/palette.txt
function Config.load()
    Config.values, Config.palette = Config.parse(readFile(Config.path()))
    if #Config.palette == 0 then
        local old = readFile(MGE.scriptPath .. "assets/palette.txt")
        if old then
            for line in old:gmatch("[^\r\n]+") do
                local c = Config.parseColor(line)
                if c then Config.palette[#Config.palette + 1] = c end
            end
        end
    end
    if Config.values.uiScale ~= nil and MGE_UI_SCALE == nil then MGE_UI_SCALE = Config.values.uiScale end
end

---Puts the values read on the modules (after they're loaded: their defaults stay for anything not in the file)
function Config.apply()
    for _, entry in ipairs(Config.ENTRIES) do
        local v = Config.values[entry.key]
        if v ~= nil then pcall(entry.set, v) end
    end
    if Config.saveAfterApply then
        Config.saveAfterApply = nil
        Config.save()
    end
end

---Writes every setting's current value and the palette
function Config.save()
    for _, entry in ipairs(Config.ENTRIES) do
        local ok, v = pcall(entry.get)
        if ok and v ~= nil then Config.values[entry.key] = v end
    end
    local ok, file = pcall(io.open, Config.path(), "w")
    if not ok or not file then
        MGE.say("couldn't save the settings to " .. Config.path())
        return
    end
    file:write(Config.format(Config.values, Config.palette))
    file:close()
end

return Config
