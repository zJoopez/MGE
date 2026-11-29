-- The Atmo list's rows in the Core page's Misc group: how props behave in
-- Atmo Play. Collision (`prop_collide <player> <dynamic> <atmo>`): Player / Dynamic make a prop real near
-- those (both off: never real, no pool object); Atmo: flying props hit each other. Motion
-- (`prop_motion`): Active moves from the first frame, off waits to be reached; default: active with
-- thrust. Undo steps without reloads
local Rows = MGE.EditorRows
local ModData = MGE.ModData
local History = MGE.History
local sharedChoice = Rows.sharedChoice

local Colliders = MGE.AtmoPlay.Colliders
local Flight = MGE.AtmoPlay.Flight

---Sets one Collision toggle (1 player, 2 dynamic, 3 atmo) on the selected atmo objects, one undo step.
---No line when all are on; legacy prop_hits / prop_real lines go
---@param which integer
---@param on boolean
local function setCollision(which, on)
    local changed = false
    for _, obj in ipairs(ModData.getSelectedAtmo()) do
        local t = { Colliders.collision(obj.props) }
        t[which] = on
        local line = nil -- all on: no line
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
    History.commit()
    Rows.afterAtmoEdit()
end

local Video = MGE.Video

---An edit of the screens' lines: one undo step
---@param changed boolean
local function videoEdited(changed)
    if not changed then return Rows.refreshProperties() end
    History.commit()
    Rows.afterAtmoEdit()
end

local function pickVideo()
    local current = Video.current()
    MGE.FilePicker.open({
        title = "Pick Video",
        root = "custom",
        rootLabel = "custom",
        extension = "",
        keepExtension = true,
        list = function() return {}, Video.list() end,
        selected = current,
        confirmLabel = "Use video",
        emptyText = "No videos: make one with tools/video_convert.ps1",
        onConfirm = function(name) videoEdited(Video.attach(ModData.getSelectedAtmo(), name)) end,
    })
end

---Video rows on selected boxes: the video, Loop, Preview
---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildVideoRows(holder, selected)
    local boxes = {}
    for _, obj in ipairs(selected) do
        if Video.canShow(obj) then boxes[#boxes + 1] = obj end
    end
    if #boxes == 0 then return end
    local shared = sharedChoice(boxes, function(obj) return obj.props.video or false end)
    Rows.createPickRow("Video", holder, "Shows a converted video on the box's front (-y)\nwith Atmo Play. " ..
        "One video a mod; Save puts it\nin the file.", shared == "mixed" and "mixed" or shared or "Pick video",
        pickVideo, function() videoEdited(Video.detach(boxes)) end, "No video (remove)")
    local any = false
    for _, obj in ipairs(boxes) do any = any or obj.props.video ~= nil end
    if not any then return end
    local _, loop = Video.current()
    Rows.createToggleButtonRow("Repeat", holder, {
        { label = "Loop", active = loop, onClick = function() videoEdited(Video.setLoop(not loop)) end },
    }, "The video starts over at its end.\nPlayers can change it in Atmo Play.")
    local state = Video.previewState()
    local items = {}
    for i, choice in ipairs({ { "Play", "playing" }, { "Pause", "paused" }, { "Stop", "stopped" } }) do
        items[i] = { label = choice[1], active = state == choice[2], onClick = function()
            Video.preview(choice[2])
            Rows.refreshProperties()
        end }
    end
    Rows.createToggleButtonRow("Preview", holder, items,
        "Plays the video here. Sound uses the game's\nmusic player (/music volume).")
end

---Collision and Motion rows (nothing on the Objects list)
---@param holder UIElement
---@param selected FileParserEnvObj[] the selected atmo objects
local function buildAtmoRows(holder, selected)
    if not Rows.atmoShown() then return end
    -- lit when all selected have it on; a click sets all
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
    buildVideoRows(holder, selected)
end

Rows.object.atmo = buildAtmoRows

---@type EditorPanelModule
return {}
