-- The Atmo list's Video tab, on the selection: Add screen, the boxes' video, its On / Loop and Sound
-- (utils/video.lua). Undo steps without reloads
local Rows = MGE.EditorRows
local ModData = MGE.ModData
local History = MGE.History
local Video = MGE.Video

---An edit of the screens' lines: one undo step
---@param changed boolean
local function videoEdited(changed)
    if not changed then return Rows.refreshProperties() end
    History.commit()
    Rows.afterAtmoEdit()
end

---@param onPick fun(name: string)
local function pickVideo(onPick)
    MGE.FilePicker.open({
        title = "Pick Video",
        root = "data/script/" .. Video.FOLDER:gsub("/$", ""),
        rootLabel = "videos", -- MGE's assets/videos and the players' (Video.FOLDERS)
        extension = "",
        keepExtension = true,
        list = function() return {}, Video.list() end,
        selected = Video.names(ModData.getSelectedAtmo())[1] or Video.names()[1],
        confirmLabel = "Use video",
        emptyText = "No videos: drag one onto tools/video_convert.cmd",
        onConfirm = onPick,
    })
end

---A screen in the picked video's shape, in front of the camera and facing it, one undo step
local function addScreen()
    pickVideo(function(name)
        local _, dir = MGE.Camera.viewRay()
        local screen = Video.newScreen(name, dir)
        Video.attach({ screen }, name)
        MGE.Assets.addAtmo({ screen }, true)
    end)
end

---The selected boxes' video: pick or remove
---@param holder UIElement
---@param boxes FileParserEnvObj[]
local function buildPick(holder, boxes)
    local shared, any
    for _, obj in ipairs(boxes) do
        local name = obj.props.video or false
        if shared == nil then shared = name elseif shared ~= name then shared = "mixed" end
        any = any or name
    end
    Rows.createPickRow("Video", holder, "The video on the selected boxes' front (-y),\n" ..
        "shown by Atmo Play. Each different video\ncosts frame time.", shared or "Pick video",
        function()
            pickVideo(function(name) videoEdited(Video.attach(ModData.getSelectedAtmo(), name)) end)
        end,
        function() if any then videoEdited(Video.detach(boxes)) end end, "No video (remove)")
end

---On / off, Loop and Sound of the videos the selected screens show
---@param holder UIElement
---@param boxes FileParserEnvObj[]
---@param names string[]
local function buildSettings(holder, boxes, names)
    local on, loop = true, true
    for _, name in ipairs(names) do
        on = on and Video.isPlaying(name)
        loop = loop and Video.loops(name)
    end
    Rows.createToggleButtonRow("Playback", holder, {
        { label = "On", active = on, onClick = function() videoEdited(Video.setPlaying(boxes, not on)) end },
        { label = "Loop", active = loop, onClick = function() videoEdited(Video.setLoop(boxes, not loop)) end },
    }, "On: plays from the start (here and in game);\noff: the screen stays black. Loop: starts over at\nits end. For all its screens.")
    if #names == 1 then
        local name = names[1]
        Rows.createToggleButtonRow("Sound", holder, {
            { label = "From this video", active = Video.soundName() == name,
                onClick = function() videoEdited(Video.setSound(name)) end },
        }, "One video of the mod is heard: the game\nplays one track at a time.")
    end
end

---@param holder UIElement
---@param selected FileParserEnvObj[] the selected atmo objects
local function buildVideo(holder, selected)
    Rows.begin()
    if not Rows.atmoShown() then return end
    Rows.createToggleButtonRow("Screen", holder, { { label = "Add screen", active = false, onClick = addScreen } },
        "Adds a box showing a converted video,\nin its shape, facing the camera.")
    local boxes = {}
    for _, obj in ipairs(selected) do
        if Video.canShow(obj) then boxes[#boxes + 1] = obj end
    end
    if #boxes > 0 then buildPick(holder, boxes) end
    local names = Video.names(boxes)
    if #names > 0 then buildSettings(holder, boxes, names) end
    if #boxes == 0 then Rows.createNote(holder, "Add a screen, or select one") end
    local all = Video.names()
    if #all > 1 then Rows.createNote(holder, string.format("%d videos, sound: %s", #all, Video.soundName())) end
end

---@type EditorPanelModule
return {
    blocks = { { name = "video", build = buildVideo, panel = "video", row = 0, rows = 8 } },
}
