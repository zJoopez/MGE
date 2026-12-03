-- don't start a second instance, show the running one instead
if MGE and MGE.running then
    echo("^04[MGE] already running, F1 shows/hides the window")
    local Main = MGE.Main
    if Main and Main.window and not Main.window.displayed then
        Main.window:show(false)
        -- a frame later: this /ls fires "unload" after this runs
        if MGE.hideGameHudNextFrame then MGE.hideGameHudNextFrame() end
        Main.updateWindow()
    end
    return
end
-- leftovers from a start that failed halfway (hooks, window)
if MGE and MGE.quit then pcall(MGE.quit) end

-- this build's id, matched against build.txt beside each copy; tools/package.ps1 stamps both
local BUILD = "dev"

-- The game gives scripts no chunk names, so this file can't know its own path. Its folder is the copy
-- under data/script (or one level down: a zip unzipped into its own folder) whose build.txt names BUILD
---@return string? id nil: no MGE here, "": no build.txt
local function buildOf(dir)
    local file = io.open(dir .. "mge/main.lua", "r")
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
    -- copies of the same build run the same code
    for _, dir in ipairs(matching) do
        if dir == "mge/" then return dir end
    end
    if matching[1] then
        if #matching > 1 then echo("^04[MGE] ^07two copies of this version, running " .. matching[1]) end
        return matching[1]
    end
    -- build.txt missing or from another version: files mixed from two downloads
    local dir = others[1] or "mge/"
    echo("^04[MGE] ^07couldn't tell which copy this is, running " .. dir .. ". Unzip MGE again.")
    return dir
end

MGE = { scriptPath = findRoot() .. "mge/" }
dofile(MGE.scriptPath .. "main.lua")

--- /ls mge/mge.lua (or its folder's name: /ls mgeDev/mge.lua)
