-- Atmo Play: makes big atmo maps solid. Load it once (/ls atmoplay/atmoplay.lua), then load playable mods (/lm,
-- made by MGE's World > Playable): their atmo is drawn and pools of hidden objects follow the players. Its window has
-- the options and Quit. Developed in MGE's repo (docs/atmo-play-plan.md).

---@class ATMOPLAY
---@field scriptPath string the modules' folder under data/script
---@field running boolean
---@field Mat3 AtmoPlayMat3
---@field Format AtmoPlayFormat
---@field Colliders AtmoPlayColliders
---@field Pool AtmoPlayPool
---@field Driver AtmoPlayDriverModule
---@field Runtime AtmoPlayRuntime
---@field quit fun()

-- a /ls while it runs restarts it: the old one puts things back and hands on the player's atmo
local playerAtmo = nil
if ATMOPLAY then
    local runtime = ATMOPLAY.Runtime
    if runtime and runtime.playerAtmo then
        local ok, name = pcall(runtime.playerAtmo)
        if ok then playerAtmo = name end
    end
    if ATMOPLAY.quit then pcall(ATMOPLAY.quit) end
end

-- this build's id, matched against build.txt beside each copy; tools/package.ps1 stamps both
local BUILD = "dev"

-- The game gives scripts no chunk names, so this file can't know its own path. Its folder is the copy
-- under data/script (or one level down: a zip unzipped into its own folder) whose build.txt names BUILD.
-- The modules are in its atmoplay/ subfolder
---@return string? id nil: no Atmo Play here, "": no build.txt
local function buildOf(dir)
    local file = io.open(dir .. "atmoplay/runtime.lua", "r")
    if not file then return nil end
    file:close()
    file = io.open(dir .. "build.txt", "r")
    if not file then return "" end
    local id = file:read("*l") or ""
    file:close()
    return id
end

local function findRoot()
    local matching, others = {}, {}
    local function check(dir)
        local id = buildOf(dir)
        if id == BUILD then matching[#matching + 1] = dir elseif id then others[#others + 1] = dir end
    end
    for _, name in ipairs(get_folders("data/script") or {}) do
        if not name:match("^%.") then
            check(name .. "/")
            for _, sub in ipairs(get_folders("data/script/" .. name) or {}) do check(name .. "/" .. sub .. "/") end
        end
    end
    -- the same build in atmoplay.zip and mge.zip runs the same code: the player's own copy first
    for _, dir in ipairs(matching) do
        if dir == "atmoplay/" then return dir end
    end
    if matching[1] then return matching[1] end
    local dir = others[1] or "atmoplay/"
    echo("^04[Atmo Play] ^07couldn't tell which copy this is, running " .. dir .. ". Unzip Atmo Play again.")
    return dir
end

ATMOPLAY = { scriptPath = findRoot() .. "atmoplay/", running = false }

-- modules register on ATMOPLAY_LOADING while they load (MGE loads the same ones into its own table)
local ok, err = pcall(function()
    for _, module in ipairs({ "mat3.lua", "format.lua", "colliders.lua", "pool.lua", "driver.lua", "flight.lua", "dynamics.lua", "drawer.lua", "video.lua", "runtime.lua", "ui.lua" }) do
        ATMOPLAY_LOADING = ATMOPLAY
        dofile(ATMOPLAY.scriptPath .. module)
    end
    -- dev builds only: the release zip has no debuglog.lua
    local file = io.open(ATMOPLAY.scriptPath .. "debuglog.lua", "r")
    if file then
        file:close()
        ATMOPLAY_LOADING = ATMOPLAY
        dofile(ATMOPLAY.scriptPath .. "debuglog.lua")
    end
end)
ATMOPLAY_LOADING = nil
if not ok then
    echo("^04[Atmo Play] ^07couldn't start: " .. tostring(err))
    ATMOPLAY = nil
    return
end

function ATMOPLAY.quit()
    if not ATMOPLAY then return end
    ATMOPLAY.running = false
    pcall(ATMOPLAY.Runtime.quit)
    ATMOPLAY = nil
end

local started, startErr = pcall(ATMOPLAY.Runtime.start, playerAtmo)
if not started then
    echo("^04[Atmo Play] ^07couldn't start: " .. tostring(startErr))
    ATMOPLAY.quit()
    return
end
ATMOPLAY.running = true
