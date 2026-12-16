-- Created by joopez
-- Project: Mod Group Editor v.1.0
-- Built for Toribash v.5.76

-- All shared state lives in MGE (modules register on it), so quitting only clears MGE.

---@class MGE
---@field scriptPath string set by mge.lua
---@field modName string
---@field modPath string?
---@field modFolder string
---@field workPath string the working copy, under data/mod
---@field workSpellings string[] the /lm texts MGE.apply alternates
---@field hookname string
---@field say fun(text: any) chat + footer message
---@field onMessage fun(text: string)? footer flash, set by ui/main.lua
---@field running boolean? startup finished, blocks a second instance
---@field quitting boolean? makes quit run once
---@field cameraChanged boolean? camera set to look-at mode, reset on quit
---@field reloadPending boolean? next match_begin comes from our own apply
---@field keptSelection table<integer, boolean>? selected ids restored after our own apply
---@field keptKeys table<integer, integer>? each object's selKey by id, given back after our own apply (the reload
---parses new objects; selection back / forward finds them by it)
---@field focusAfterReload boolean? look at the selection after the reload (asset import)
---@field loadedGamerules table<string, string>? gamerules the mod loaded with, see syncGamerules
---@field onQuit function[] module cleanup callbacks
---@field Main Main ui/main.lua
---@field Editor table ui/editor.lua
---@field Widgets Widgets ui/widgets.lua
---@field WorldSelect WorldSelect utils/world_select.lua
---@field Camera Camera utils/camera.lua
---@field FileHandler table utils/file_handler.lua
---@field ModData ModData utils/mod_export.lua
---@field History History utils/history.lua
---@field SelectionHistory SelectionHistory utils/selection_history.lua
---@field Joints Joints utils/joints.lua
---@field Mat3 Mat3 utils/mat3.lua
---@field Transforms table utils/transforms.lua
---@field JointPoses table utils/joint_poses.lua
---@field JointBalls table utils/joint_balls.lua
---@field ShapeGen table utils/shape_gen.lua
---@field Gizmo Gizmo utils/gizmo.lua
---@field AtmoLayer AtmoLayer objects over the game's limit, utils/atmo_layer.lua
---@field Atmo Atmo the atmo layer's file state, utils/atmo.lua
---@field Playable Playable playable atmo mods, utils/playable.lua
---@field Events MGEEvents the mod objects' events, utils/events.lua
---@field AtmoPlay table MGE's own copy of Atmo Play's modules (../atmoplay/)
---@field Video MGEVideo video screens, utils/video.lua
---@field Players Players start positions (engageplayerpos), utils/players.lua
---@field PartImport PartImport object assets as body parts, utils/part_import.lua
---@field BodyParts BodyParts player sections' body / joint blocks, utils/body_parts.lua
---@field PartTarget PartTarget the Parts list's gizmo target, utils/part_target.lua
---@field GizmoMath GizmoMath utils/gizmo_math.lua
---@field Contact table utils/contact.lua
---@field Highlight table utils/highlight.lua
---@field EditorRows EditorRows ui/editor_rows.lua
---@field POS_ORIGIN number[] dojo center, set by utils/mod_export.lua
---@field ScrollList ScrollList ui/scroll_list.lua
---@field FLAGS table
---@field SHAPE table get_obj_shape values
---@field Shape Shape shape names and size math, utils/shape.lua
---@field MAX_ENV_OBJECTS integer
---@field MAX_NONSTATIC_OBJECTS integer
---@field MAX_ENV_JOINTS integer env_obj_joint ids 1-24
---@field MIN_SIDE number smallest side written, zero sides crash physics
---@field MapConv table map converter, nil until MGE.loadMapConv
---@field loadMapConv fun(): table
---@field isPlacing fun(): boolean
---@field saveOverlay UIElement? the name prompt (ui/save_overlay.lua)
---@field askName fun(ctx: MgeNamePrompt) opens the name prompt
---@field confirmOverlay UIElement? opened by MGE.confirm
---@field confirm fun(message: string, onConfirm: fun(), onCancel: fun()?): boolean
---@field pickerOverlay UIElement? ui/file_picker.lua
---@field colorOverlay UIElement? ui/color_picker.lua
---@field Align Align ui/align_overlay.lua
---@field ColorPicker table ui/color_picker.lua
---@field Config table utils/config.lua
---@field settingsOverlay UIElement? ui/settings_overlay.lua
---@field groupsOverlay UIElement? ui/groups_overlay.lua
---@field Groups Groups utils/groups.lua
---@field GroupsOverlay GroupsOverlay ui/groups_overlay.lua
---@field mapOverlay UIElement? ui/map_overlay.lua
---@field eventsOverlay UIElement? the Events editor (ui/event_editor.lua)
---@field eventsListOverlay UIElement? the Events editor's lists (body parts)
---@field EventsUI EventsUI ui/editor_events.lua
---@field EventEditor EventEditor ui/event_editor.lua
---@field EventView EventView ui/event_view.lua
---@field MapPlace table? ui/map_place.lua
---@field closeTopOverlay fun(): boolean
---@field overlayOpen fun(): boolean
---@field apply fun() writes and reloads the working copy, not a save
---@field applyNextFrame fun() MGE.apply on the next frame (from match_begin, which runs inside /lm)
---@field save fun()
---@field renameProject fun()
---@field saveName string? name set on World > Core, until a save or another mod
---@field askExportName fun(title: string, write: fun(name: string))
---@field EXPORT_PREFIX string
---@field DEFAULT_NAME string
---@field setSource fun(path: string?, text: string?)
---@field saveTarget fun(): string
---@field hasUnsavedChanges fun(): boolean
---@field saveFolder string
---@field sourcePath string? file the data belongs to, under data/mod
---@field savedText string? that file's text, for unsaved-changes checks
---@field savedRate integer? that file's events rate (its header), for the same
---@field FilePicker table ui/file_picker.lua
---@field Assets table ui/assets.lua
---@field PartImportOverlay PartImportOverlay ui/part_import_overlay.lua
MGE = MGE or { scriptPath = "mge/" }
MGE.hookname = "mge"
MGE.onQuit = {}

---Chat message, also flashed in the footer (the HUD is off while MGE shows)
---@param text any
function MGE.say(text)
    text = tostring(text)
    echo("^04[MGE] " .. text)
    if MGE.onMessage then pcall(MGE.onMessage, text) end
end
-- The game caches a loaded mod by the text typed after /lm; another spelling of the same file reads it
-- again (measured in game). So apply alternates two spellings; "//" works on every system
MGE.workPath = "modmaker/mge-work.tbm"
MGE.workSpellings = { "modmaker/mge-work.tbm", "modmaker//mge-work.tbm" }
MGE.modName = get_game_rules().mod
MGE.modPath = find_mod(get_game_rules().mod)
MGE.modFolder = "../data/mod/"

local function loadModule(path)
    return dofile(MGE.scriptPath .. path)
end

---The map placement view hides the window, but its gizmo and camera keep working
---@return boolean
function MGE.isPlacing()
    return (MGE.MapPlace ~= nil and MGE.MapPlace.active == true) or (MGE.Align ~= nil and MGE.Align.active == true)
        or (MGE.EventView ~= nil and MGE.EventView.active == true)
end

-- map converter: pure Lua, needs mat3 / file_handler / mod_export
local MAPCONV_MODULES = dofile(MGE.scriptPath .. "mapconv/modules.lua")

---Loads the map converter on first use. Throws on a failed module; the next call retries
---@return table MapConv
function MGE.loadMapConv()
    if MGE.MapConv and MGE.MapConv.loaded then return MGE.MapConv end
    MGE.MapConv = nil -- a failed earlier try left it half built
    for _, path in ipairs(MAPCONV_MODULES) do loadModule(path) end
    MGE.MapConv.loaded = true
    return MGE.MapConv
end

runCmd("reset") --Fixes sync if there are unsaved rotations
-- config first: the window needs the UI size
loadModule("utils/config.lua")
MGE.Config.load()
-- Atmo Play's modules in MGE's own namespace, so a running Atmo Play keeps its own. First: MGE's mat3, file_handler,
-- atmo_layer, highlight and world_select build on them
MGE.AtmoPlay = { scriptPath = MGE.scriptPath .. "../atmoplay/" }
for _, module in ipairs({ "mat3.lua", "format.lua", "colliders.lua", "pool.lua", "driver.lua", "events.lua", "flight.lua", "dynamics.lua", "drawer.lua", "video.lua" }) do
    ATMOPLAY_LOADING = MGE.AtmoPlay
    local ok, err = pcall(dofile, MGE.AtmoPlay.scriptPath .. module)
    ATMOPLAY_LOADING = nil
    if not ok then error(err, 0) end
end
loadModule("utils/mat3.lua")
loadModule("utils/file_handler.lua")
loadModule("utils/mod_export.lua")
loadModule("utils/joint_balls.lua") -- before the mod is read
loadModule("utils/groups.lua")
loadModule("utils/shape.lua") -- after mod_export (MGE.SHAPE)
loadModule("utils/history.lua")
loadModule("utils/selection_history.lua")
loadModule("utils/atmo_layer.lua") -- after history
loadModule("utils/atmo.lua")
loadModule("utils/playable.lua") -- after atmo_layer and history
loadModule("utils/events.lua")
loadModule("utils/video.lua") -- after atmo
loadModule("utils/joints.lua")
loadModule("utils/highlight.lua")
loadModule("utils/world_select.lua")
loadModule("utils/camera.lua")
loadModule("utils/transforms.lua")
loadModule("utils/joint_poses.lua")
loadModule("utils/shape_gen.lua")
loadModule("utils/body_parts.lua")
loadModule("utils/players.lua") -- after highlight, history and body_parts
loadModule("utils/part_target.lua")
loadModule("utils/contact.lua")
loadModule("utils/part_import.lua")
loadModule("utils/gizmo_math.lua")
loadModule("utils/gizmo.lua") -- after world_select, highlight and transforms
MGE.Config.apply() -- saved settings over the modules' defaults

local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local History = MGE.History
local Atmo = MGE.Atmo

---@return string?
local function resolveModPath(name) return MGE.AtmoPlay.Format.resolveModPath(name, MGE.modFolder) end

function MGE.updateSource()
    if MGE.Players then MGE.Players.forgetParts() end -- extra limbs are read again
    MGE.modName = get_game_rules().mod
    MGE.modPath = resolveModPath(MGE.modName)
    ModData.reloadObjects()
    if ModData.missing then MGE.say("can't find this mod's file, so it can't be edited: load a mod again") end
end

function MGE.loadMod(name)
    runCmd("lm " .. name)
end

---@return table<string, string> gamerule values by name, as the game would write them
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

---Puts rules changed in the game's menu into the mod data, so saves keep them. Only changed ones
---@return boolean changed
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
    MGE.loadedGamerules = current -- one message per change
    table.sort(names)
    MGE.say("gamerules: " .. table.concat(names, ", "))
    return true
end

---What the game would get from the data now: compared with MGE.appliedKey (what it has) to see unapplied edits
---@return string
function MGE.dataKey()
    return FileHandler.modText(ModData.parsed) .. (MGE.Playable.isOn() and "\n#playable" or "")
end

-- Saving: edits go to a working copy the game loads (MGE.apply). Only Save writes the mod, always into
-- data/mod/modmaker/ so other mods are never replaced. Replacing a file that isn't the source asks first.

---@type { path: string, text: string }? the source, kept over a script restart (the working copy doesn't say which mod it is)
MGE_SOURCE = MGE_SOURCE

---@type { objects: fun(): FileParserEnvObj[], state: fun(): table, playable: (fun(): PlayableParams?)? }?
---the atmo layer, kept over a script restart like MGE_SOURCE; functions so they give the old instance's latest
MGE_ATMO = MGE_ATMO

---The mod's atmo, from inside it (playable or drawn mod), and a playable mod's pool params
local function loadSourceAtmo()
    local loaded = ModData.loadedPlayable
    local header = ModData.loadedHeader or {} -- a drawn mod's has only the events' rate
    local rate = tonumber(header.eventrate)
    ModData.parsed.playable = (loaded or rate) and {
        rule = tonumber(header.rule) or MGE.Playable.DEFAULT_RULE,
        radius = tonumber(header.radius) or MGE.Playable.DEFAULT_RADIUS,
        dradius = tonumber(header.dradius), -- props' reach: none means Atmo Play's default
        eventrate = rate and math.max(1, math.floor(rate)) or nil,
    } or nil
    if MGE.sourcePath then -- the file's rate is saved (setSource ran before the header was read)
        MGE.savedRate = MGE.Events.rate()
        if MGE_SOURCE then MGE_SOURCE.rate = MGE.savedRate end
    end
    Atmo.load(MGE.modPath, loaded and loaded.atmo or ModData.loadedAtmo)
end

---@param path string?
---@return boolean
local function isSaveOutput(path)
    local name = tostring(path):gsub("^.*[/\\]", "")
    return name:lower() == (MGE.workPath:gsub("^.*[/\\]", "")):lower()
end

---@param path string under data/mod
---@param text string
---@return boolean written
local function writeText(path, text)
    return FileHandler.writeText(MGE.modFolder .. path, text)
end

---@return boolean written
local function writeWorkingCopy()
    local parsed = ModData.parsed
    if MGE.Playable.isOn() then
        return writeText(MGE.workPath, MGE.Playable.workingText(parsed)) -- carries the pool, MGE moves it in fights
    end
    return FileHandler.WriteMod(MGE.Playable.withLog(parsed), MGE.modFolder .. MGE.workPath) -- atmo events' log
end

---Quit: the working copy gets the atmo behind Atmo Play's header, so Atmo Play draws it after MGE (this fight's
---replay) and a start after a game restart reads it back. Only the atmo lines change: objects and pool stay as the
---game loaded them (the game skips # lines: no reload). The next write of the working copy drops them again
---@return boolean written
function MGE.writeAtmoToWorkingCopy()
    if not isSaveOutput(MGE.modPath) then return false end -- a real mod is loaded: it has its own atmo
    if Atmo.contentCount() == 0 and not MGE.Events.any() then return false end
    local Format = MGE.AtmoPlay.Format
    local lines = FileHandler.readLines(MGE.modFolder .. MGE.workPath)
    if not lines then return false end
    local out, header = {}, nil
    for _, line in ipairs(lines) do
        line = line:gsub("\r$", "")
        if Format.parseHeader(line) then
            header = line -- a playable mod's, kept: it matches the pool
            break
        end
        out[#out + 1] = line
    end
    if not header then -- a drawn mod's working copy is a plain mod
        local params = ModData.parsed.playable
        out[#out + 1] = ""
        header = Format.headerLine({ eventrate = params and params.eventrate })
    end
    out[#out + 1] = header
    Atmo.appendHidden(out, Atmo.currentText())
    return writeText(MGE.workPath, table.concat(out, "\n"))
end

---Asked before anything is written. Without the mod's file (deleted, renamed, unreadable for a moment) the data is empty
---while the game shows the mod: an edit or a save would put the empty data in its place. Reads the file again instead;
---the edit just made went into the empty data and is dropped
---@return boolean ok the data is the loaded mod's
function MGE.sourceRead()
    if not ModData.missing then return true end
    MGE.updateSource()
    if not ModData.missing then
        if not isSaveOutput(MGE.modPath) then MGE.setSource(MGE.modPath) end
        loadSourceAtmo()
        MGE.snapshotGamerules()
        MGE.say("read the mod's file again: now repeat what you did")
    end
    History.reset()
    MGE.SelectionHistory.reset()
    MGE.appliedKey = MGE.dataKey()
    MGE.Main.updateWindow()
    return false
end

---Writes the working copy without a reload, for edits only MGE reads (group lines): the file keeps them over a
---script restart. Counts as applied only if nothing else was waiting (live moves still go in at the next restart)
---@param wasApplied boolean the data matched the working copy before this edit
function MGE.writeQuietly(wasApplied)
    if not MGE.sourceRead() then return end
    local loaded = MGE.Playable.loadedKey -- what the game has: no reload, no change
    local written = writeWorkingCopy()
    MGE.Playable.loadedKey = loaded
    if written and wasApplied then MGE.appliedKey = MGE.dataKey() end
end

---Writes the working copy and reloads it, so the game shows the edits
function MGE.apply()
    if not MGE.sourceRead() then return end
    local spelling = MGE.modName == MGE.workSpellings[1] and MGE.workSpellings[2] or MGE.workSpellings[1]
    MGE.syncGamerules()
    local written = writeWorkingCopy()
    -- no pools: solid atmo added later reloads with them
    if not MGE.Playable.isOn() then MGE.Playable.loadedKey = "" end
    -- reloading the old working copy would put it in the data: the edit would drop out, still in the history
    if not written then
        MGE.say("couldn't write " .. MGE.workPath .. ": the game shows the last applied state")
        return
    end
    MGE.appliedKey = MGE.dataKey()
    MGE.reloadPending = true -- keeps history and selection over our own reload
    MGE.keptSelection, MGE.keptKeys = {}, {}
    for _, obj in ipairs(ModData.parsed.env_obj) do
        if obj.selected then MGE.keptSelection[obj.id] = true end
        MGE.keptKeys[obj.id] = obj.selKey
    end
    for i, obj in ipairs(ModData.parsed.atmo) do -- atmo by list index, negative
        if obj.selected then MGE.keptSelection[-i] = true end
    end
    MGE.loadMod(spelling)
end

---@param path string? under data/mod
---@return string folder "" or "folder/"
---@return string name without .tbm
local function splitModPath(path)
    local folder, file = tostring(path or ""):match("^(.-)([^/\\]*)$")
    return folder or "", ((file or ""):gsub("%.tbm$", ""))
end

MGE.saveFolder = "modmaker/"

-- Save's name without a source (built-in classic)
MGE.DEFAULT_NAME = "mge"

-- Exports are named exp_<name>; project names never start with it, so an export only replaces an export
MGE.EXPORT_PREFIX = "exp_"

---@param name string
---@return string name without EXPORT_PREFIX
function MGE.projectName(name)
    local prefix = MGE.EXPORT_PREFIX
    while name:sub(1, #prefix) == prefix do name = name:sub(#prefix + 1) end
    return name
end

---Where Save writes: the World > Core name, else the source if it's in saveFolder, else a copy there
---@return string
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

---@return string Save's name without folder and .tbm
function MGE.saveTargetName()
    local _, name = splitModPath(MGE.saveTarget())
    return name
end

---Trimmed, without .tbm and EXPORT_PREFIX
---@param name string
---@return string
function MGE.cleanModName(name)
    name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%.tbm$", "")
    return (MGE.projectName(name):gsub("^%s+", ""))
end

---@param name string cleaned (MGE.cleanModName)
---@return boolean ok
---@return string? why not
function MGE.checkModName(name)
    if name:find("[^%w%-_ ]") or not name:find("[%w]") then
        return false, "letters, digits, spaces, dashes and underscores only"
    end
    if isSaveOutput(name .. ".tbm") then
        return false, name .. " is MGE's working copy, pick another name"
    end
    return true, nil
end

---Asks for a mod name (MGE.askName); onName gets the cleaned, checked name
---@param title string
---@param placeholder string
---@param defaultName string
---@param onName fun(name: string)
local function askName(title, placeholder, defaultName, onName)
    MGE.askName({
        title = title,
        placeholder = placeholder,
        defaultName = defaultName,
        sanitize = MGE.cleanModName,
        validate = MGE.checkModName,
        onSave = function(name)
            onName(name)
            return true -- close the prompt (a confirmation may follow)
        end,
    })
end

---World > Core's Name: Save writes modmaker/<name>.tbm from now on (nothing written yet)
function MGE.renameProject()
    askName("Mod name (" .. MGE.saveFolder .. "<name>)", "Mod name", MGE.saveTargetName(), function(name)
        if name ~= MGE.saveTargetName() then
            MGE.saveName = name
            if Files.Exists(MGE.modFolder .. MGE.saveTarget()) then MGE.say(MGE.saveTarget() .. " exists: Save asks first") end
        end
        if MGE.EditorRows then MGE.EditorRows.refreshBlocks({ "miscFile" }) end
    end)
end

---The data belongs to path now (loaded or just written) and counts as saved
---@param path string? under data/mod, nil: no file
---@param text string? the file's text, default the current data's
---@param rate integer? the file's events rate (in its header, not the text), default the current data's
function MGE.setSource(path, text, rate)
    MGE.sourcePath = path
    MGE.savedText = path and (text or FileHandler.modText(ModData.parsed)) or nil
    MGE.savedRate = path and (rate or MGE.Events.rate()) or nil
    MGE_SOURCE = path and { path = path, text = MGE.savedText, rate = MGE.savedRate } or nil
end

---@return boolean the data or atmo differs from the source (always true without one)
function MGE.hasUnsavedChanges()
    return MGE.savedText == nil or MGE.savedText ~= FileHandler.modText(ModData.parsed) or Atmo.hasChanges()
        or MGE.savedRate ~= MGE.Events.rate()
end

---The mod as Save writes it (no video: World > Export > +Video writes the copy with it)
---@return string text
---@return table? plan a playable mod's pool plan
local function modText()
    MGE.syncGamerules()
    local parsed = ModData.parsed
    if MGE.Playable.isOn() then return MGE.Playable.text(parsed, Atmo.currentText()) end -- mod, pool and atmo
    return Atmo.bundledText(FileHandler.modText(MGE.Playable.withLog(parsed))), nil -- the mod with its atmo inside
end

---Writes the mod to path, which becomes the source, then applies. No video goes in (versions stay small; World >
---Export > +Video writes the copy with it)
---@param path string
local function writeMod(path)
    local text, plan = modText()
    if not writeText(path, text) then
        MGE.say("couldn't save " .. path)
        return
    end
    MGE.setSource(path)
    MGE.saveName = nil
    MGE.say("saved")
    Atmo.markSaved()
    MGE.apply()
end

---World > Export > +Video: the mod with its screens' videos packed in, one file to share (written fresh: only the
---videos in use)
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
        -- a video left out (it plays only where its folder is), a mod big enough to freeze each load: asked, a chat
        -- line was easy to miss
        local question = MGE.Video.exportQuestion(items, notes, complete)
        if question then MGE.confirm(question, write) else write() end
    end)
end

---World > Export's name prompt: write gets the name with EXPORT_PREFIX. Doesn't rename the project
---@param title string
---@param write fun(name: string) name with the prefix
function MGE.askExportName(title, write)
    if not MGE.sourceRead() then return end
    askName(title, "File name (" .. MGE.EXPORT_PREFIX .. " is added)", MGE.saveTargetName(), function(name)
        write(MGE.EXPORT_PREFIX .. name)
    end)
end

---World > Export > Mod: the mod without its atmo and pools, as modmaker/exp_<name>.tbm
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

---@param path string
---@return boolean writing would replace a file other than the source
local function wouldReplace(path)
    return path ~= MGE.sourcePath and Files.Exists(MGE.modFolder .. path)
end

---@type { confirm: fun(), cancel: fun()?, frame: integer? }? the open confirmation's actions
local confirmActions = nil
---@type UIElement? the open confirmation's hidden Enter field
local enterField = nil

---Takes the hidden Enter field out of toriui's keyboard list (kill alone leaves the menu keyboard on: shortcuts stop)
local function releaseEnterField()
    local field = enterField
    if not field then return end
    enterField = nil
    if field.menuKeyboardId then field:disableMenuKeyboard() end
    for i = #UIKeyboardHandler, 1, -1 do
        if UIKeyboardHandler[i] == field then table.remove(UIKeyboardHandler, i) end
    end
end

---The game's confirmation popup: Continue / Enter confirms, Cancel / Esc cancels. Does nothing while one is open
---@param message string
---@param onConfirm fun()
---@param onCancel fun()?
---@return boolean shown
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
    -- frame: the Enter that opened it doesn't also confirm it
    actions = { confirm = finish(onConfirm), cancel = finish(onCancel), frame = UIElement and UIElement.frameIndex }
    confirmActions = actions
    local overlay = TBMenu:showConfirmationWindow(message, actions.confirm, actions.cancel)
    MGE.confirmOverlay = overlay
    -- Enter: the game opens chat on any Enter but one a focused text field takes, so a hidden one confirms
    -- (on the release, as fields do)
    local field = overlay:addChild({ pos = { 0, 0 }, size = { 1, 1 }, textfield = true, textfieldsingleline = true })
    enterField = field
    -- a click anywhere unfocuses every field (toriui's handleMouseDn): take the focus back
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

---Save / Ctrl + S: writes MGE.saveTarget(), asking first when that replaces a file that isn't the source
function MGE.save()
    if not MGE.sourceRead() then return end
    if MGE.Video.writing() then -- the export may be copying video out of the file Save would write
        MGE.say("wait for the video export to finish, then save")
        return
    end
    local target = MGE.saveTarget()
    -- what Save leaves out of the video (it writes none): asked first
    local videoPlan = MGE.Video.prepareSave(target)
    local video = MGE.Video.saveWarning(videoPlan)
    local function write() writeMod(target) end
    if wouldReplace(target) then
        local _, name = splitModPath(target)
        local _, sourceName = splitModPath(MGE.sourcePath)
        -- a loaded export saves over its project, which has the atmo the export lacks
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

-- MGE's overlay fields, topmost first (Esc closes in this order). New overlays only need adding here
local OVERLAY_KEYS = { "confirmOverlay", "colorOverlay", "saveOverlay", "pickerOverlay", "settingsOverlay", "mapOverlay",
    "eventsListOverlay", "eventsOverlay", "groupsOverlay", "partImportOverlay" }

---@return string? key its MGE field
---@return UIElement? overlay
local function topOverlay()
    for _, key in ipairs(OVERLAY_KEYS) do
        local overlay = MGE[key]
        if overlay and not overlay.destroyed then return key, overlay end
    end
    return nil, nil
end

---Removes hooks, UI and the MGE global. Safe to call twice and on a partial start
---@param fromWindow boolean? called by the main window's killAction (already closing)
function MGE.quit(fromWindow)
    if MGE.quitting then return end
    MGE.quitting = true

    pcall(MGE.writeAtmoToWorkingCopy)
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
    -- else our inputs stay in toriui's keyboard list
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
    -- switching between the working copy's two spellings isn't a mod switch; a mod whose file couldn't be read counts
    -- as one: it may be there now
    local switchedMod = ModData.missing == true
        or path ~= newPath and not (isSaveOutput(path) and isSaveOutput(newPath))
    -- the same mod restarted by the game (rules applied in its menu, a new fight): MGE's data stays, history too.
    -- Reading the file again would drop edits only MGE and the game objects have (moves)
    local kept = not switchedMod and not MGE.reloadPending and ModData.parsed ~= nil
    if kept then
        if MGE.Players then MGE.Players.forgetParts() end -- extra limbs are read again
        MGE.modName, MGE.modPath = name, newPath
    else
        MGE.updateSource()
    end
    if MGE.Align then MGE.Align.drop() end -- its objects are gone
    if switchedMod then
        set_camera_mode(0)
        MGE.Video.close() -- another mod: its videos start from the beginning (saving keeps them playing)
        MGE.Playable.loadedKey = nil
        -- a real mod file: the data belongs to it now, with its atmo
        if not isSaveOutput(MGE.modPath) then
            MGE.saveName = nil
            MGE.setSource(MGE.modPath)
            loadSourceAtmo()
            Atmo.applyShader()
        end
    end
    -- New baseline on a mod load. A restart by the game's rules menu keeps the old one: the change is taken
    -- into the data below (kept)
    if switchedMod or MGE.reloadPending then MGE.snapshotGamerules() end

    MGE.PartTarget.reset() -- the bodies stand anew
    local pending = false -- edits the game didn't load (moves are live only, the file has them from the next apply)
    if kept then
        pending = MGE.dataKey() ~= MGE.appliedKey
        -- rules from the game's menu: in the data as an undo step (the game has them already)
        if MGE.syncGamerules() then
            History.commit()
            if not pending then MGE.appliedKey = MGE.dataKey() end
        end
        MGE.Main.updateWindow()
    elseif MGE.reloadPending then
        -- our own apply: same objects, restore selection and list page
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
        -- new mod or game restart: older states no longer match
        History.reset()
        MGE.SelectionHistory.reset()
        MGE.Main.resetWindow()
    end
    MGE.reloadPending = false
    MGE.keptSelection, MGE.keptKeys = nil, nil
    MGE.focusAfterReload = nil
    MGE.AtmoLayer.reapplySeeThrough() -- the reload restored file colors
    MGE.Playable.onMatchBegin()
    MGE.Events.onMatchBegin()
    if not kept then
        MGE.appliedKey = MGE.dataKey() -- what the game loaded
    elseif pending and get_world_state().replay_mode == 0 then
        MGE.applyNextFrame() -- the game loaded the file without MGE's newer edits: they go back in (not in replays)
    end
end)

-- /lm runs match_begin inside it: an /lm from match_begin would load the mod again mid-load
local APPLY_HOOK = MGE.hookname .. "_apply"
function MGE.applyNextFrame()
    add_hook("draw2d", APPLY_HOOK, function()
        remove_hooks(APPLY_HOOK)
        if not (MGE and MGE.running) or get_world_state().replay_mode ~= 0 then return end
        if MGE.dataKey() ~= MGE.appliedKey then MGE.apply() end -- not if a reload in between took them
    end)
end
table.insert(MGE.onQuit, function() remove_hooks(APPLY_HOOK) end)

-- Alt + Q / W / E toggle the gizmo tools. Alt: the game binds Shift on some of these
local TOOL_KEYS = {
    [string.byte("q")] = "move",
    [string.byte("w")] = "rotate",
    [string.byte("e")] = "scale",
}

local KEY_DELETE = 127 -- SDLK_DELETE

-- Ctrl + N / D and Delete: the shown list's New, Duplicate and Delete
---@param action "new"|"duplicate"|"delete"
local function listAction(action)
    local tab, actions = MGE.Main.listTab, nil
    if tab == "misc" then return end
    if MGE.Main.partsShown() then -- part tabs: extra limbs (+Limb takes bodies: not on the Joints tab)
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

---An MGE overlay or a game overlay (TB_MENU_POPUPS_DISABLED) is open: shortcuts wait, gizmo isn't drawn
---@return boolean
local function overlayOpen()
    if topOverlay() then return true end
    return TB_MENU_POPUPS_DISABLED == true
end
MGE.overlayOpen = overlayOpen

local KEY_ESCAPE = 27
local KEY_RETURN, KEY_KEYPAD_ENTER = 13, 271
local escFrame = nil -- frame of the last Esc close

---Esc: closes the topmost overlay, else cancels a pick or the placement view. Esc reaches both the key
---hook and a focused field (Widgets.closeOnEscape), so a second call in the same frame does nothing
---@return boolean handled
function MGE.closeTopOverlay()
    local frame = UIElement and UIElement.frameIndex
    if frame and frame == escFrame then return true end
    local key, overlay = topOverlay()
    if overlay then
        overlay:kill()
        -- kill doesn't call the confirmation's Cancel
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
    if MGE.EventView and MGE.EventView.active then
        MGE.EventView.back()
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

-- Shortcuts: Shift+Z / Y undo / redo (the game owns Ctrl+Z/Y), Ctrl+Shift+Z / Y selection back / forward,
-- Ctrl+S save, Ctrl+A select all,
-- Alt+Q/W/E gizmo, Ctrl+N/D new / duplicate, Delete, Esc closes overlays, Enter confirms.
-- Handled keys swallow their key_up too (consumedKeys): the game acts on releases as well
---@type table<integer, boolean>
local consumedKeys = {}
local function onKeyDown(key)
    -- before the text field check: the name prompt focuses its field
    if key == KEY_ESCAPE then
        if MGE.closeTopOverlay() then return 1 end
        return
    end
    -- the confirmation's Enter: its hidden field (MGE.confirm)
    if (key == KEY_RETURN or key == KEY_KEYPAD_ENTER) and topOverlay() == "colorOverlay" then
        if MGE.ColorPicker.confirm then MGE.ColorPicker.confirm() end
        return 1
    end
    if TB_MENU_INPUT_ISACTIVE then return end
    local shift, ctrl = get_keyboard_shift() ~= 0, get_keyboard_ctrl() ~= 0
    if get_keyboard_alt() ~= 0 then
        -- also in the placement view (window hidden)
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
        elseif MGE.EventEditor and MGE.EventEditor.isOpen() then
            MGE.say("close the events editor first") -- closing writes its copy over what undo brings back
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
    -- a press passed on clears a mark whose release never came (focus lost before it)
    consumedKeys[key] = result == 1 or nil
    return result
end)

-- The game's HUD is hidden while MGE's window shows. The player's setting is kept in a global so a
-- restart while hidden doesn't take "hidden" as theirs
MGE_HUD_BEFORE = MGE_HUD_BEFORE or get_option("hud")

---@param hidden boolean
function MGE.hideGameHud(hidden)
    set_option("hud", hidden and 0 or (MGE_HUD_BEFORE or 1))
end
table.insert(MGE.onQuit, function()
    MGE.hideGameHud(false)
    MGE_HUD_BEFORE = nil
end)
-- "unload" fires whenever the game loads one of its own scripts (Esc menu, mods window...) and MGE keeps
-- running, so it only re-hides the HUD next frame. Only quit restores it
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

-- The game's Esc menu turns the HUD on; hide it again when the menu closes. Only on that change, so a
-- typed /opt hud 1 stays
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
    if key ~= 282 then return end --F1
    if MGE.isPlacing() then return end -- the placement view shows it again when it ends
    local Main = MGE.Main
    -- hidden = play view: objects in their own colors, not see-through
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

---start
MGE.updateSource()
MGE.snapshotGamerules()
-- Only a start on the working copy (script restart after editing) restores the source and atmo from before;
-- built-in classic (no file) starts fresh like any mod
if not isSaveOutput(MGE.modPath) then
    MGE.setSource(MGE.modPath)
    loadSourceAtmo()
else
    if MGE_SOURCE then MGE.setSource(MGE_SOURCE.path, MGE_SOURCE.text, MGE_SOURCE.rate) end
    if not MGE_ATMO then
        loadSourceAtmo() -- after a game restart: the atmo the last Quit wrote into the working copy
    else
        local ok, objects = pcall(MGE_ATMO.objects)
        local okState, state = pcall(MGE_ATMO.state)
        if ok and type(objects) == "table" then ModData.parsed.atmo = objects end
        if okState and type(state) == "table" then Atmo.state = state end
        local okPlayable, playable = pcall(MGE_ATMO.playable or function() end)
        if okPlayable and type(playable) == "table" then ModData.parsed.playable = playable end
    end
end
-- first undo state after the atmo is read, or undoing to it would empty the atmo
History.reset()
MGE.appliedKey = MGE.dataKey() -- what the game has loaded
MGE_ATMO = {
    objects = function() return ModData.parsed.atmo end,
    state = function() return Atmo.state end,
    playable = function() return ModData.parsed.playable end,
}
MGE.AtmoLayer.unloadGameAtmo() -- MGE draws the atmo itself
MGE.Playable.onMatchBegin()
MGE.Events.onMatchBegin()
-- remember the player's shader, then show the mod's
Atmo.rememberShader()
Atmo.applyShader()
table.insert(MGE.onQuit, function()
    Atmo.applyShader(true)
    MGE_SHADER_BEFORE = nil
end)
loadModule("ui/main.lua")
MGE.running = true -- last, so a failed start isn't treated as running
