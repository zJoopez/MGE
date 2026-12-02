MGE = MGE or { scriptPath = "mge/" }
MGE.hookname = "mge"
MGE.onQuit = {}

function MGE.say(text)
    text = tostring(text)
    echo("^04[MGE] " .. text)
    if MGE.onMessage then pcall(MGE.onMessage, text) end
end
MGE.workPath = "modmaker/mge-work.tbm"
MGE.workSpellings = { "modmaker/mge-work.tbm", "modmaker//mge-work.tbm" }
MGE.modName = get_game_rules().mod
MGE.modPath = find_mod(get_game_rules().mod)
MGE.modFolder = "../data/mod/"

local function loadModule(path)
    return dofile(MGE.scriptPath .. path)
end

function MGE.isPlacing()
    return (MGE.MapPlace ~= nil and MGE.MapPlace.active == true) or (MGE.Align ~= nil and MGE.Align.active == true)
end

local MAPCONV_MODULES = dofile(MGE.scriptPath .. "mapconv/modules.lua")

function MGE.loadMapConv()
    if MGE.MapConv and MGE.MapConv.loaded then return MGE.MapConv end
    MGE.MapConv = nil
    for _, path in ipairs(MAPCONV_MODULES) do loadModule(path) end
    MGE.MapConv.loaded = true
    return MGE.MapConv
end

runCmd("reset")
loadModule("utils/config.lua")
MGE.Config.load()
loadModule("utils/mat3.lua")
loadModule("utils/file_handler.lua")
loadModule("utils/mod_export.lua")
loadModule("utils/shape.lua")
loadModule("utils/history.lua")
loadModule("utils/selection_history.lua")
loadModule("utils/atmo_layer.lua")
loadModule("utils/atmo.lua")
MGE.AtmoPlay = { scriptPath = MGE.scriptPath .. "../atmoplay/" }
for _, module in ipairs({ "mat3.lua", "format.lua", "colliders.lua", "pool.lua", "driver.lua", "flight.lua", "dynamics.lua", "drawer.lua", "video.lua" }) do
    ATMOPLAY_LOADING = MGE.AtmoPlay
    local ok, err = pcall(dofile, MGE.AtmoPlay.scriptPath .. module)
    ATMOPLAY_LOADING = nil
    if not ok then error(err, 0) end
end
loadModule("utils/playable.lua")
loadModule("utils/video.lua")
loadModule("utils/joints.lua")
loadModule("utils/highlight.lua")
loadModule("utils/world_select.lua")
loadModule("utils/camera.lua")
loadModule("utils/transforms.lua")
loadModule("utils/shape_gen.lua")
loadModule("utils/body_parts.lua")
loadModule("utils/players.lua")
loadModule("utils/part_target.lua")
loadModule("utils/contact.lua")
loadModule("utils/gizmo_math.lua")
loadModule("utils/gizmo.lua")
MGE.Config.apply()

local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local History = MGE.History
local Atmo = MGE.Atmo

local function resolveModPath(name)
    name = tostring(name or "")
    if name == "" or not name:match("%.tbm$") then return nil end
    if Files.Exists(MGE.modFolder .. name) then return name end
    return find_mod(name)
end

function MGE.updateSource()
    if MGE.Players then MGE.Players.forgetParts() end
    MGE.modName = get_game_rules().mod
    MGE.modPath = resolveModPath(MGE.modName)
    ModData.reloadObjects()
end

function MGE.loadMod(name)
    runCmd("lm " .. name)
end

local function readGamerules()
    local values = {}
    for name in pairs(get_game_rules()) do
        if name ~= "mod" then values[name] = tostring(get_gamerule(name)) end
    end
    return values
end

function MGE.snapshotGamerules()
    MGE.loadedGamerules = readGamerules()
end

function MGE.syncGamerules()
    local current = readGamerules()
    local changed, names = {}, {}
    for name, value in pairs(current) do
        if value ~= (MGE.loadedGamerules or {})[name] then
            changed[name] = value
            table.insert(names, name)
        end
    end
    if #names == 0 then return false end
    FileHandler.setGamerules(ModData.parsed, changed, current)
    MGE.loadedGamerules = current
    table.sort(names)
    MGE.say("gamerules: " .. table.concat(names, ", "))
    return true
end

function MGE.dataKey()
    return FileHandler.modText(ModData.parsed) .. (MGE.Playable.isOn() and "\n#playable" or "")
end

MGE_SOURCE = MGE_SOURCE

MGE_ATMO = MGE_ATMO

local function loadSourceAtmo()
    local loaded = ModData.loadedPlayable
    ModData.parsed.playable = loaded and {
        rule = tonumber(loaded.header.rule) or MGE.Playable.DEFAULT_RULE,
        radius = tonumber(loaded.header.radius) or MGE.Playable.DEFAULT_RADIUS,
        dradius = tonumber(loaded.header.dradius),
    } or nil
    MGE.savedPlayable = loaded ~= nil
    Atmo.load(MGE.modPath, loaded and loaded.atmo or ModData.loadedAtmo)
    if MGE.EditorRows then MGE.EditorRows.refreshBlocks({ "playable" }) end
end

local function isSaveOutput(path)
    local name = tostring(path):gsub("^.*[/\\]", "")
    return name:lower() == (MGE.workPath:gsub("^.*[/\\]", "")):lower()
end

local function writeText(path, text)
    return FileHandler.writeText(MGE.modFolder .. path, text)
end

function MGE.apply()
    local spelling = MGE.modName == MGE.workSpellings[1] and MGE.workSpellings[2] or MGE.workSpellings[1]
    MGE.syncGamerules()
    local parsed = ModData.parsed
    local written
    if MGE.Playable.isOn() then
        written = writeText(MGE.workPath, MGE.Playable.workingText(parsed))
    else
        written = FileHandler.WriteMod(parsed, MGE.modFolder .. MGE.workPath)
    end
    if not written then
        MGE.say("couldn't write " .. MGE.workPath .. ": the game shows the last applied state")
        return
    end
    MGE.appliedKey = MGE.dataKey()
    MGE.reloadPending = true
    MGE.keptSelection, MGE.keptKeys = {}, {}
    for _, obj in ipairs(ModData.parsed.env_obj) do
        if obj.selected then MGE.keptSelection[obj.id] = true end
        MGE.keptKeys[obj.id] = obj.selKey
    end
    for i, obj in ipairs(ModData.parsed.atmo) do
        if obj.selected then MGE.keptSelection[-i] = true end
    end
    MGE.loadMod(spelling)
end

local function splitModPath(path)
    local folder, file = tostring(path or ""):match("^(.-)([^/\\]*)$")
    return folder or "", ((file or ""):gsub("%.tbm$", ""))
end

MGE.saveFolder = "modmaker/"

MGE.DEFAULT_NAME = "mge"

MGE.EXPORT_PREFIX = "exp_"

function MGE.projectName(name)
    local prefix = MGE.EXPORT_PREFIX
    while name:sub(1, #prefix) == prefix do name = name:sub(#prefix + 1) end
    return name
end

function MGE.saveTarget()
    if MGE.saveName then return MGE.saveFolder .. MGE.saveName .. ".tbm" end
    local path = MGE.sourcePath
    if not path then return MGE.saveFolder .. MGE.DEFAULT_NAME .. ".tbm" end
    local folder, name = splitModPath(path)
    local project = MGE.projectName(name)
    if project == "" then project = MGE.DEFAULT_NAME end
    if folder == MGE.saveFolder and project == name then return path end
    return MGE.saveFolder .. project .. ".tbm"
end

function MGE.saveTargetName()
    local _, name = splitModPath(MGE.saveTarget())
    return name
end

function MGE.cleanModName(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.tbm$", "")
    return (MGE.projectName(name):gsub("^%s+", ""))
end

function MGE.checkModName(name)
    if name:find("[^%w%-_ ]") or not name:find("[%w]") then
        return false, "letters, digits, spaces, dashes and underscores only"
    end
    if isSaveOutput(name .. ".tbm") then
        return false, name .. " is MGE's working copy, pick another name"
    end
    return true, nil
end

local function askName(title, placeholder, defaultName, onName)
    if MGE.overlayOpen() then return end
    MGE.saveOverlayContext = {
        title = title,
        placeholder = placeholder,
        defaultName = defaultName,
        sanitize = MGE.cleanModName,
        validate = MGE.checkModName,
        onSave = function(name)
            onName(name)
            return true
        end,
    }
    dofile(MGE.scriptPath .. "ui/save_overlay.lua")
end

function MGE.renameProject()
    askName("Mod name (" .. MGE.saveFolder .. "<name>)", "Mod name", MGE.saveTargetName(), function(name)
        if name ~= MGE.saveTargetName() then
            MGE.saveName = name
            if Files.Exists(MGE.modFolder .. MGE.saveTarget()) then MGE.say(MGE.saveTarget() .. " exists: Save asks first") end
        end
        if MGE.EditorRows then MGE.EditorRows.refreshBlocks({ "miscFile" }) end
    end)
end

function MGE.setSource(path, text)
    MGE.sourcePath = path
    MGE.savedText = path and (text or FileHandler.modText(ModData.parsed)) or nil
    MGE_SOURCE = path and { path = path, text = MGE.savedText } or nil
end

function MGE.hasUnsavedChanges()
    return MGE.savedText == nil or MGE.savedText ~= FileHandler.modText(ModData.parsed) or Atmo.hasChanges()
        or (ModData.parsed.playable ~= nil) ~= (MGE.savedPlayable == true)
end

local function modText()
    MGE.syncGamerules()
    local parsed = ModData.parsed
    if parsed.playable then return MGE.Playable.text(parsed, Atmo.currentText()) end
    return Atmo.bundledText(FileHandler.modText(parsed)), nil
end

local function writeMod(path)
    local text, plan = modText()
    if not writeText(path, text) then
        MGE.say("couldn't save " .. path)
        return
    end
    MGE.setSource(path)
    MGE.saveName = nil
    MGE.savedPlayable = plan ~= nil
    MGE.say("saved")
    Atmo.markSaved()
    MGE.apply()
end

function MGE.exportVideoMod()
    if not MGE.Video.names()[1] then
        MGE.say("no video screens")
        return
    end
    MGE.askExportName("Export with video (" .. MGE.saveFolder .. MGE.EXPORT_PREFIX .. "<name>_video)", function(name)
        local path = MGE.saveFolder .. name .. "_video.tbm"
        local items, notes, complete = MGE.Video.exportPlan(Atmo.videos(MGE.sourcePath))
        for _, item in ipairs(items) do
            if item.entry and item.entry.file == path then
                MGE.say("its video is read from " .. path .. ": export under another name")
                return
            end
        end
        if not items[1] then
            for _, note in ipairs(notes) do MGE.say(note) end
            return
        end
        local function write()
            MGE.Video.startExport(MGE.modFolder .. path, modText(), items, function(ok)
                if ok then MGE.say("exported " .. path .. (complete and "" or ", some videos left out")) end
            end)
        end
        local question = MGE.Video.exportQuestion(items, notes, complete)
        if question then MGE.confirm(question, write) else write() end
    end)
end

function MGE.askExportName(title, write)
    askName(title, "File name (" .. MGE.EXPORT_PREFIX .. " is added)", MGE.saveTargetName(), function(name)
        write(MGE.EXPORT_PREFIX .. name)
    end)
end

function MGE.exportCleanMod()
    local function pathOf(name) return MGE.saveFolder .. name .. ".tbm" end
    MGE.askExportName("Export mod without atmo (" .. MGE.saveFolder .. MGE.EXPORT_PREFIX .. "<name>)",
        function(name)
            local path = pathOf(name)
            MGE.syncGamerules()
            if FileHandler.WriteMod(ModData.parsed, MGE.modFolder .. path) then
                MGE.say("exported " .. path)
            else
                MGE.say("couldn't write " .. path)
            end
        end)
end

local function wouldReplace(path)
    return path ~= MGE.sourcePath and Files.Exists(MGE.modFolder .. path)
end

local confirmActions = nil
local enterField = nil

local function releaseEnterField()
    local field = enterField
    if not field then return end
    enterField = nil
    if field.menuKeyboardId then field:disableMenuKeyboard() end
    for i = #UIKeyboardHandler, 1, -1 do
        if UIKeyboardHandler[i] == field then table.remove(UIKeyboardHandler, i) end
    end
end

function MGE.confirm(message, onConfirm, onCancel)
    if MGE.confirmOverlay and not MGE.confirmOverlay.destroyed then return false end
    local actions
    local function finish(action)
        return function()
            if confirmActions == actions then confirmActions = nil end
            MGE.confirmOverlay = nil
            releaseEnterField()
            if action then action() end
        end
    end
    actions = { confirm = finish(onConfirm), cancel = finish(onCancel), frame = UIElement and UIElement.frameIndex }
    confirmActions = actions
    local overlay = TBMenu:showConfirmationWindow(message, actions.confirm, actions.cancel)
    MGE.confirmOverlay = overlay
    local field = overlay:addChild({ pos = { 0, 0 }, size = { 1, 1 }, textfield = true, textfieldsingleline = true })
    enterField = field
    field:addCustomDisplay(function()
        if enterField == field then field.keyboard = true end
    end)
    field:addEnterAction(function()
        if UIElement.frameIndex == actions.frame or overlay.destroyed then return end
        overlay:kill()
        actions.confirm()
    end)
    for _, v in ipairs(UIKeyboardHandler) do v.keyboard = v.permanentListener end
    field.keyboard = true
    field:enableMenuKeyboard()
    return true
end

function MGE.save()
    if MGE.Video.writing() then
        MGE.say("wait for the video export to finish, then save")
        return
    end
    local target = MGE.saveTarget()
    local videoPlan = MGE.Video.prepareSave(target)
    local video = MGE.Video.saveWarning(videoPlan)
    local function write() writeMod(target) end
    if wouldReplace(target) then
        local _, name = splitModPath(target)
        local _, sourceName = splitModPath(MGE.sourcePath)
        local fromExport = sourceName ~= MGE.projectName(sourceName)
        MGE.confirm(name .. ".tbm already exists in " .. MGE.saveFolder .. ". Overwrite it?\n" ..
            (fromExport and ("You loaded the export " .. sourceName .. ".tbm: this replaces the project " ..
                "with it.\n") or "") .. (video and video .. "\n" or "") ..
            "(World > Core > Name saves under another name)", write)
    elseif video then
        MGE.confirm(video .. "\nSave anyway?", write)
    else
        write()
    end
end

local OVERLAY_KEYS = { "confirmOverlay", "colorOverlay", "saveOverlay", "pickerOverlay", "settingsOverlay", "mapOverlay" }

local function topOverlay()
    for _, key in ipairs(OVERLAY_KEYS) do
        local overlay = MGE[key]
        if overlay and not overlay.destroyed then return key, overlay end
    end
    return nil, nil
end

function MGE.quit(fromWindow)
    if MGE.quitting then return end
    MGE.quitting = true

    remove_hooks(MGE.hookname)
    for _, callback in ipairs(MGE.onQuit or {}) do
        pcall(callback)
    end
    pcall(releaseEnterField)
    for _, key in ipairs(OVERLAY_KEYS) do
        local overlay = MGE[key]
        if overlay and not overlay.destroyed then
            pcall(function() overlay:kill() end)
        end
    end
    local window = MGE.Main and MGE.Main.window
    if window and MGE.Widgets then pcall(MGE.Widgets.releaseKeyboard, window) end
    if not fromWindow and window and not window.destroyed then
        window.killAction = nil
        pcall(function() window:kill() end)
    end
    if MGE.cameraChanged then set_camera_mode(0) end

    MGE = nil
end

add_hook("match_begin", MGE.hookname, function()
    local path, name = MGE.modPath, get_game_rules().mod
    local newPath = resolveModPath(name)
    local switchedMod = path ~= newPath and not (isSaveOutput(path) and isSaveOutput(newPath))
    local kept = not switchedMod and not MGE.reloadPending and ModData.parsed ~= nil
    if kept then
        if MGE.Players then MGE.Players.forgetParts() end
        MGE.modName, MGE.modPath = name, newPath
    else
        MGE.updateSource()
    end
    if MGE.Align then MGE.Align.drop() end
    if switchedMod then
        set_camera_mode(0)
        MGE.Video.close()
        MGE.Playable.loadedKey = nil
        if not isSaveOutput(MGE.modPath) then
            MGE.saveName = nil
            MGE.setSource(MGE.modPath)
            loadSourceAtmo()
            Atmo.applyShader()
        end
    end
    if switchedMod or MGE.reloadPending then MGE.snapshotGamerules() end

    MGE.PartTarget.reset()
    local pending = false
    if kept then
        pending = MGE.dataKey() ~= MGE.appliedKey
        if MGE.syncGamerules() then
            History.commit()
            if not pending then MGE.appliedKey = MGE.dataKey() end
        end
        MGE.Main.updateWindow()
    elseif MGE.reloadPending then
        for _, obj in ipairs(ModData.parsed.env_obj) do
            obj.selected = MGE.keptSelection and MGE.keptSelection[obj.id] or nil
            obj.selKey = MGE.keptKeys and MGE.keptKeys[obj.id] or obj.selKey
        end
        for i, obj in ipairs(ModData.parsed.atmo) do
            obj.selected = MGE.keptSelection and MGE.keptSelection[-i] or nil
        end
        MGE.Main.updateWindow()
        if MGE.focusAfterReload then MGE.Camera.followSelection() end
    else
        History.reset()
        MGE.SelectionHistory.reset()
        MGE.Main.resetWindow()
    end
    MGE.reloadPending = false
    MGE.keptSelection, MGE.keptKeys = nil, nil
    MGE.focusAfterReload = nil
    MGE.AtmoLayer.reapplySeeThrough()
    MGE.Playable.onMatchBegin()
    if not kept then
        MGE.appliedKey = MGE.dataKey()
    elseif pending and get_world_state().replay_mode == 0 then
        MGE.apply()
    end
end)

local TOOL_KEYS = {
    [string.byte("q")] = "move",
    [string.byte("w")] = "rotate",
    [string.byte("e")] = "scale",
}

local KEY_DELETE = 127

local function listAction(action)
    local tab, actions = MGE.Main.listTab, nil
    if tab == "misc" then return end
    if MGE.Main.partsShown() then
        local L = MGE.PartList
        local jointsTab = L.jointTabs()
        actions = { new = not jointsTab and L.addLimbs or nil, delete = L.deleteSelected }
        if actions[action] then actions[action]() end
        return
    end
    if tab == "players" then
        local L = MGE.PlayerList
        actions = { new = L.newPlayer, duplicate = L.duplicate, delete = L.deleteSelected }
    elseif MGE.Main.jointsShown() then
        local L = MGE.JointList
        actions = { new = L.newJoint, duplicate = L.duplicate, delete = L.deleteSelected }
    elseif tab == "atmo" then
        actions = { new = MGE.Assets.newAtmo, duplicate = MGE.Editor.duplicate, delete = MGE.Editor.deleteSelected }
    else
        actions = { new = MGE.Assets.newObject, duplicate = MGE.Editor.duplicate, delete = MGE.Editor.deleteSelected }
    end
    actions[action]()
end
local OBJECT_KEYS = {
    [string.byte("n")] = function() listAction("new") end,
    [string.byte("d")] = function() listAction("duplicate") end,
}

local function overlayOpen()
    if topOverlay() then return true end
    return TB_MENU_POPUPS_DISABLED == true
end
MGE.overlayOpen = overlayOpen

local KEY_ESCAPE = 27
local KEY_RETURN, KEY_KEYPAD_ENTER = 13, 271
local escFrame = nil

function MGE.closeTopOverlay()
    local frame = UIElement and UIElement.frameIndex
    if frame and frame == escFrame then return true end
    local key, overlay = topOverlay()
    if overlay then
        overlay:kill()
        if key == "confirmOverlay" then
            local actions = confirmActions
            MGE.confirmOverlay = nil
            if actions then actions.cancel() end
        end
        escFrame = frame
        return true
    end
    if MGE.WorldSelect and MGE.WorldSelect.cancelPick() then
        MGE.say("pick cancelled")
        escFrame = frame
        return true
    end
    if MGE.Align and MGE.Align.active then
        MGE.Align.cancel()
        escFrame = frame
        return true
    end
    if MGE.isPlacing() then
        MGE.MapPlace.cancel()
        escFrame = frame
        return true
    end
    return false
end

local consumedKeys = {}
local function onKeyDown(key)
    if key == KEY_ESCAPE then
        if MGE.closeTopOverlay() then return 1 end
        return
    end
    if (key == KEY_RETURN or key == KEY_KEYPAD_ENTER) and topOverlay() == "colorOverlay" then
        if MGE.ColorPicker.confirm then MGE.ColorPicker.confirm() end
        return 1
    end
    if TB_MENU_INPUT_ISACTIVE then return end
    local shift, ctrl = get_keyboard_shift() ~= 0, get_keyboard_ctrl() ~= 0
    if get_keyboard_alt() ~= 0 then
        if not shift and not ctrl and TOOL_KEYS[key] and (MGE.isPlacing() or MGE.Main.window.displayed)
            and not (MGE.Align and MGE.Align.active) then
            MGE.Gizmo.toggle(TOOL_KEYS[key])
            return 1
        end
        return
    end
    if MGE.isPlacing() then return end
    if not MGE.Main.window.displayed then return end
    if key == KEY_DELETE and not shift and not ctrl then
        if not overlayOpen() then listAction("delete") end
        return 1
    elseif ctrl and not shift and OBJECT_KEYS[key] then
        if not overlayOpen() then OBJECT_KEYS[key]() end
        return 1
    end
    if shift and (key == string.byte("z") or key == string.byte("y")) then
        local back = key == string.byte("z")
        if ctrl then
            if not overlayOpen() then MGE.SelectionHistory.step(back and -1 or 1) end
        elseif back then
            History.undo()
        else
            History.redo()
        end
        return 1
    elseif ctrl and not shift and key == string.byte("s") then
        MGE.save()
        return 1
    elseif ctrl and not shift and key == string.byte("a") then
        local tab = MGE.Main.listTab
        if MGE.Main.partsShown() then
            MGE.PartList.toggleSelectAll()
        elseif tab == "players" then
            MGE.Main.toggleSelectAllPlayers()
        elseif MGE.Main.jointsShown() then
            MGE.Main.toggleSelectAllJoints()
        elseif tab == "atmo" then
            MGE.Main.toggleSelectAllAtmo()
        elseif tab ~= "misc" then
            MGE.Main.toggleSelectAll()
        end
        return 1
    end
end
add_hook("key_down", MGE.hookname, function(key)
    local result = onKeyDown(key)
    consumedKeys[key] = result == 1 or nil
    return result
end)

MGE_HUD_BEFORE = MGE_HUD_BEFORE or get_option("hud")

function MGE.hideGameHud(hidden)
    set_option("hud", hidden and 0 or (MGE_HUD_BEFORE or 1))
end
table.insert(MGE.onQuit, function()
    MGE.hideGameHud(false)
    MGE_HUD_BEFORE = nil
end)
add_hook("unload", MGE.hookname, function() MGE.hideGameHudNextFrame() end)
local HUD_START_HOOK = MGE.hookname .. "_hudStart"
function MGE.hideGameHudNextFrame()
    add_hook("draw2d", HUD_START_HOOK, function()
        remove_hooks(HUD_START_HOOK)
        if MGE and MGE.Main and MGE.Main.window and MGE.Main.window.displayed then MGE.hideGameHud(true) end
    end)
end
table.insert(MGE.onQuit, function() remove_hooks(HUD_START_HOOK) end)
MGE.hideGameHudNextFrame()

local HUD_MENU_HOOK = MGE.hookname .. "_hudMenu"
local menuWasOpen = TB_MENU_MAIN_ISOPEN == 1
add_hook("draw2d", HUD_MENU_HOOK, function()
    local open = TB_MENU_MAIN_ISOPEN == 1
    if menuWasOpen and not open and MGE.Main and MGE.Main.window and MGE.Main.window.displayed then
        MGE.hideGameHud(true)
    end
    menuWasOpen = open
end)
table.insert(MGE.onQuit, function() remove_hooks(HUD_MENU_HOOK) end)

add_hook("key_up", MGE.hookname, function(key)
    if consumedKeys[key] then
        consumedKeys[key] = nil
        return 1
    end
    if key ~= 282 then return end
    if MGE.isPlacing() then return end
    local Main = MGE.Main
    if Main.window.displayed then
        Main.window:hide(false)
        MGE.hideGameHud(false)
        MGE.AtmoLayer.setObjectsSeeThrough(false)
    else
        Main.window:show(false)
        MGE.hideGameHud(true)
        MGE.AtmoLayer.setObjectsSeeThrough(Main.listTab == "atmo")
        Main.updateWindow()
    end
end)

MGE.updateSource()
MGE.snapshotGamerules()
if MGE.modPath and not isSaveOutput(MGE.modPath) then
    MGE.setSource(MGE.modPath)
    loadSourceAtmo()
else
    if MGE_SOURCE then MGE.setSource(MGE_SOURCE.path, MGE_SOURCE.text) end
    if MGE_ATMO then
        local ok, objects = pcall(MGE_ATMO.objects)
        local okState, state = pcall(MGE_ATMO.state)
        if ok and type(objects) == "table" then ModData.parsed.atmo = objects end
        if okState and type(state) == "table" then Atmo.state = state end
        local okPlayable, playable = pcall(MGE_ATMO.playable or function() end)
        if okPlayable and type(playable) == "table" then ModData.parsed.playable = playable end
    end
end
History.reset()
MGE.appliedKey = MGE.dataKey()
MGE_ATMO = {
    objects = function() return ModData.parsed.atmo end,
    state = function() return Atmo.state end,
    playable = function() return ModData.parsed.playable end,
}
MGE.AtmoLayer.unloadGameAtmo()
MGE.Playable.onMatchBegin()
Atmo.rememberShader()
Atmo.applyShader()
table.insert(MGE.onQuit, function()
    Atmo.applyShader(true)
    MGE_SHADER_BEFORE = nil
end)
loadModule("ui/main.lua")
MGE.running = true
