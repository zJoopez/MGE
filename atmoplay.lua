local playerAtmo = nil
if ATMOPLAY then
    local runtime = ATMOPLAY.Runtime
    if runtime and runtime.playerAtmo then
        local ok, name = pcall(runtime.playerAtmo)
        if ok then playerAtmo = name end
    end
    if ATMOPLAY.quit then pcall(ATMOPLAY.quit) end
end

local function isRoot(dir)
    local file = io.open(dir .. "atmoplay/runtime.lua", "r")
    if file then file:close() end
    return file ~= nil
end

local function findRoot()
    local info = debug and debug.getinfo and debug.getinfo(1, "S")
    local source = (info and info.source or ""):gsub("^@", ""):gsub("\\", "/")
    source = source:match("data/script/(.*)$") or source:gsub("^%./", "")
    local dir = source:match("^(.*)atmoplay%.lua$")
    if dir and isRoot(dir) then return dir end
    for _, name in ipairs(get_folders and get_folders("data/script") or {}) do
        if isRoot(name .. "/") then return name .. "/" end
    end
    return "atmoplay/"
end

ATMOPLAY = { scriptPath = findRoot() .. "atmoplay/", running = false }

local ok, err = pcall(function()
    for _, module in ipairs({ "mat3.lua", "format.lua", "colliders.lua", "pool.lua", "driver.lua", "flight.lua", "dynamics.lua", "drawer.lua", "video.lua", "runtime.lua", "ui.lua" }) do
        ATMOPLAY_LOADING = ATMOPLAY
        dofile(ATMOPLAY.scriptPath .. module)
    end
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
