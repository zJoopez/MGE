-- Core page (Objects and Atmo lists): the selection's rows in collapsible groups. Transform: Pos, Rot, Scale, Color,
-- Shape, Align. Physics: Mass, Friction, Bounce, Hardness, Flags. Misc: Visible, Model, Ids, Layer. Thrust: Frames,
-- Direction, Axes. On the Atmo list Core has Transform's rows and Layer, no groups; what only Atmo Play reads (the
-- game's atmo is drawn only) is on the Atmo Play page: Physics, Props (Visible, Collision, Motion), Thrust, Video. Rows from other
-- modules come through Rows.object; on the Atmo list they edit atmo lines only
local Rows = MGE.EditorRows
local ModData = MGE.ModData
local getSelected = ModData.getEditSelection
local atmoShown = Rows.atmoShown
local inwuts = Rows.inputs
local readInputs = Rows.readInputs
local sharedChoice = Rows.sharedChoice
local createInputRow = Rows.createInputRow
local createChoiceRow = Rows.createChoiceRow

local Transforms = MGE.Transforms

-- a transform field applies only itself (only = its index)
local function positionSelected(only) Transforms.positionTo(readInputs(inwuts.position, only)) end
local function angleSelected(only) Transforms.angleTo(readInputs(inwuts.angle, only)) end
local function sizeSelected(only) Transforms.sizeTo(readInputs(inwuts.size, only)) end
local shownPosition, groupAngles, groupExtents = Transforms.shownPosition, Transforms.groupAngles, Transforms.groupExtents

-- the Pos / Rot / Scale names, lit for the active gizmo tool
local transformLabels, highlightTransformLabels = Rows.gizmoLabels()

---Pos / Rot / Scale rows; placeholders show the selection's center, angles (degrees) and size
---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildMeasuredRows(holder, selected)
    local zeros = { 0, 0, 0 }
    local any = #selected > 0
    local _
    inwuts.position, _, transformLabels.move = createInputRow("Pos", holder, function(_, i) positionSelected(i) end,
        any and shownPosition(selected) or zeros,
        "Moves the selection's center to X, Y, Z.")
    local angles = any and groupAngles(selected) or { 0, 0, 0 }
    for i = 1, 3 do angles[i] = math.deg(angles[i]) end
    inwuts.angle, _, transformLabels.rotate = createInputRow("Rot", holder, function(_, i) angleSelected(i) end,
        angles, "Turns the selection to the angles (degrees).", nil, { angle = true })
    inwuts.size, _, transformLabels.scale = createInputRow("Scale", holder, function(_, i) sizeSelected(i) end,
        any and groupExtents(selected) or zeros,
        "Sets the selection's size along its axes.")
    highlightTransformLabels()
end

-- color without a line or live value, and placeholders without a selection (0-255)
local COLOR_DEFAULTS = { 0, 0, 0, 255 }

---An object's color r g b a (1 is 255): its line, else the live color, else COLOR_DEFAULTS
---@param obj FileParserEnvObj
---@return number[]
local function colorUnits(obj)
    local c = MGE.FileHandler.numbers(obj.props.color)
    if #c < 4 and obj.kind ~= "atmo" then -- atmo objects only have their line
        local r, g, b, a = MGE.AtmoLayer.liveColor(obj.id - 1)
        if r then c = { tonumber(r), tonumber(g), tonumber(b), tonumber(a) } end
    end
    local out = {}
    for i = 1, 4 do out[i] = c[i] or COLOR_DEFAULTS[i] / 255 end
    return out
end

---@return integer[] the color as 0-255 r g b a (the fields)
---@param obj FileParserEnvObj
---@return integer[]
local function colorOf(obj)
    local out = colorUnits(obj)
    for i = 1, 4 do out[i] = math.floor(out[i] * 255 + 0.5) end
    return out
end

---Sets each object's color (1 is 255) live and in its line, one undo step
---@param objects FileParserEnvObj[]
---@param colorFor fun(obj: FileParserEnvObj): number[]
local function setColors(objects, colorFor)
    for _, v in ipairs(objects) do
        local color = colorFor(v)
        if v.kind ~= "atmo" then set_obj_color(v.id - 1, color[1], color[2], color[3], color[4]) end
        Transforms.writeVector(v, "color", color)
    end
    Rows.commitEdit(false, true)
end

---Sets the typed channels (0-255) on the selection; empty fields keep each object's own
local function adjustColor()
    local selectedObjects = getSelected()
    if #selectedObjects == 0 then return end
    local typed = readInputs(inwuts.color)
    if not (typed[1] or typed[2] or typed[3] or typed[4]) then return end
    setColors(selectedObjects, function(v)
        local current, color = colorOf(v), {}
        for i = 1, 4 do
            -- the game accepts up to 500 (brighter)
            color[i] = math.max(0, math.min(500, typed[i] or current[i])) / 255
        end
        return color
    end)
end

---@type UIElement? the Color row's name button, lit while picking (rebuilt with the panel)
local colorLabel = nil
local colorPicking = false -- not WorldSelect.picking: Align picks too

---Pick from world: the next clicked object gives the selection its color. Color name or Esc cancels
local function pickFromWorld()
    MGE.WorldSelect.startPick(function(source)
        local color = colorUnits(source)
        local now = getSelected() -- may have changed meanwhile
        if #now == 0 then return end
        setColors(now, function() return color end)
    end, function()
        colorPicking = false
        Rows.setHighlighted(colorLabel, false)
    end)
    colorPicking = true
    Rows.setHighlighted(colorLabel, true)
    MGE.say("click an object to copy its color (Esc cancels)")
end

---The Color name: opens the color picker on the first selected color (or cancels a running pick)
local function pickColor()
    local WorldSelect = MGE.WorldSelect
    if WorldSelect.picking then
        WorldSelect.cancelPick()
        return
    end
    local targets = getSelected()
    if #targets == 0 then
        MGE.say("select the objects to color first")
        return
    end
    MGE.ColorPicker.open({
        color = colorUnits(targets[1]),
        onApply = function(color)
            local now = getSelected()
            if #now == 0 then return end
            setColors(now, function() return color end)
        end,
        onPickWorld = pickFromWorld,
    })
end

---Color row (placeholders per channel, "mixed" where objects differ)
---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildColor(holder, selected)
    local colors = {}
    for _, obj in ipairs(selected) do colors[obj] = colorOf(obj) end
    local colorHints = {}
    for i = 1, 4 do
        colorHints[i] = sharedChoice(selected, function(obj) return tostring(colors[obj][i]) end)
            or tostring(COLOR_DEFAULTS[i])
    end
    local _
    inwuts.color, _, colorLabel = createInputRow("Color", holder, function() adjustColor() end, colorHints,
        "RGBA 0-255 (up to 500: brighter), empty fields\nkeep each object's own. Click the name: color picker.",
        pickColor, { whole = true, step = 5 }) -- half steps round back to the same 0-255 value
    Rows.setHighlighted(colorLabel, colorPicking)
end

-- Shape applies by reloading; visibility live

---@param obj FileParserEnvObj
---@return string
local function getShape(obj)
    if obj.kind == "atmo" then -- as Atmo Play and the ghost read it; a custom model lights none
        return MGE.AtmoPlay.Colliders.shapeOf(obj.props.shape) or "custom"
    end
    return MGE.Shape.word(obj.props.shape) or MGE.Shape.nameOf(get_obj_shape(obj.id - 1))
end

---@param obj FileParserEnvObj
---@return boolean
local function isVisible(obj)
    local vis = tonumber(obj.props.visible)
    if vis == nil and obj.kind == "atmo" then return true end
    if vis == nil then
        local live = get_obj_vis(obj.id - 1)
        if type(live) == "boolean" then return live end
        vis = tonumber(live) or 1
    end
    return vis ~= 0
end

---Shows or hides the selection live (atmo: the line only)
---@param visible boolean
local function setVisible(visible)
    local value = visible and "1" or "0"
    local atmo = atmoShown()
    local changed = false
    for _, v in ipairs(getSelected()) do
        if v.props.visible ~= value then
            v.props.visible = value
            if not atmo then set_obj_vis(v.id - 1, visible and 1 or 0) end
            changed = true
        end
    end
    if not changed then return end
    Rows.commitEdit(atmo, true)
end

---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildShape(holder, selected)
    createChoiceRow("Shape", holder, {
        { label = "Box", value = "box" },
        { label = "Sphere", value = "sphere" },
        { label = "Pill", value = "cylinder" },
    }, sharedChoice(selected, getShape), function(shape) Rows.setSelectedProp("shape", shape) end,
        "Sides are kept, so the size may look different.")
end

---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildVisible(holder, selected)
    createChoiceRow("Visible", holder, {
        { label = "Shown", value = true },
        { label = "Hidden", value = false },
    }, sharedChoice(selected, isVisible), setVisible,
        atmoShown() and "Hidden: solid in Atmo Play but not drawn\n(invisible walls). The game's atmo ignores it."
            or "Hidden objects still collide.")
end

---Align: picks an object, then the Align view (ui/align_overlay.lua)
---@param holder UIElement
local function buildAlign(holder)
    Rows.createToggleButtonRow("Align", holder, { { label = "Align to object", active = MGE.Align and MGE.Align.picking,
        onClick = function() MGE.Align.pick() end } }, "Click, then click an object in the world:\na top bar lines the " ..
        "selection up with it,\npreviewed. Each or Group.")
end

---------------------------------------------------------------------------------------------------- the page

local function buildPhysics(holder, selected)
    Rows.buildPropertyRows(holder, selected)
    Rows.object.flags(holder, selected)
end

local PHYSICS = { id = "physics", label = "Physics", contents = "Mass, Friction, Bounce, Hardness, Flags",
    build = buildPhysics }
local THRUST = { id = "thrust", label = "Thrust", contents = "Frames, Direction, Axes",
    build = function(holder, selected) Rows.object.thrust(holder, selected) end }

---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildTransform(holder, selected)
    buildMeasuredRows(holder, selected)
    buildColor(holder, selected)
    buildShape(holder, selected)
    buildAlign(holder)
end

---@type RowGroup[]
local GROUPS = {
    { id = "transform", label = "Transform", contents = "Pos, Rot, Scale, Color, Shape, Align",
        build = buildTransform },
    PHYSICS,
    { id = "misc", label = "Misc", contents = "Visible, Model, Ids, Layer",
        build = function(holder, selected)
            buildVisible(holder, selected)
            Rows.object.model(holder, selected)
            Rows.object.ids(holder, selected)
            Rows.object.layer(holder, selected)
        end },
    THRUST,
}

-- the Objects list's Atmo Play page: what only Atmo Play reads
---@type RowGroup[]
local OBJECT_ATMO_PLAY_GROUPS = {
    { id = "events", label = "Events", contents = "Changes when something happens, random ranges",
        build = function(holder, selected) Rows.object.events(holder, selected) end },
}

-- the Atmo list's Atmo Play page: what only Atmo Play reads
---@type RowGroup[]
local ATMO_PLAY_GROUPS = {
    PHYSICS,
    { id = "props", label = "Props", contents = "Visible, Collision, Motion",
        build = function(holder, selected)
            buildVisible(holder, selected)
            Rows.object.atmo(holder, selected)
        end },
    THRUST,
    { id = "video", label = "Video", contents = "Add screen, Video, Playback, Sound",
        build = function(holder, selected) Rows.object.video(holder, selected) end },
    { id = "events", label = "Events", contents = "Props shot out of a mod object when something happens",
        build = function(holder, selected) Rows.object.atmoEvents(holder, selected) end },
}

-- each page's input lists (closed groups have none); the Atmo list's Core has no physics / thrust fields
local THRUST_INPUTS = { "thrustFrames", "thrustDir" }
local INPUTS = { "position", "angle", "size", "color" }
local ATMO_INPUTS = { "position", "angle", "size", "color" }
local ATMO_PLAY_INPUTS = {}
for _, list in ipairs({ Rows.PROPERTY_INPUTS, THRUST_INPUTS }) do
    for _, name in ipairs(list) do
        INPUTS[#INPUTS + 1] = name
        ATMO_PLAY_INPUTS[#ATMO_PLAY_INPUTS + 1] = name
    end
end
local REBUILT = { "position", "angle", "size", "color" }
for _, name in ipairs(Rows.PROPERTY_INPUTS) do REBUILT[#REBUILT + 1] = name end

---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildPage(holder, selected)
    Rows.begin()
    if atmoShown() then -- what the game's atmo shows too, no groups
        for _, name in ipairs(ATMO_INPUTS) do inwuts[name] = {} end
        buildTransform(holder, selected)
        Rows.object.layer(holder, selected)
        return
    end
    for _, name in ipairs(INPUTS) do inwuts[name] = {} end
    local Main = MGE.Main
    Rows.groups(holder, GROUPS, Main.openGroups.core, function(id) Main.toggleGroup("core", id) end, selected)
end

---@param holder UIElement
---@param selected FileParserEnvObj[]
local function buildAtmoPlayPage(holder, selected)
    Rows.begin()
    local Main = MGE.Main
    if not atmoShown() then
        Rows.groups(holder, OBJECT_ATMO_PLAY_GROUPS, Main.openGroups.objAtmoplay,
            function(id) Main.toggleGroup("objAtmoplay", id) end, selected)
        return
    end
    for _, name in ipairs(ATMO_PLAY_INPUTS) do inwuts[name] = {} end
    Rows.groups(holder, ATMO_PLAY_GROUPS, Main.openGroups.atmoplay,
        function(id) Main.toggleGroup("atmoplay", id) end, selected)
end

---@type EditorPanelModule
return {
    blocks = {
        { name = "core", build = buildPage, panel = "core", row = 0, rows = MGE.Widgets.PANEL_ROWS },
        { name = "atmoplay", build = buildAtmoPlayPage, panel = "atmoplay", row = 0, rows = MGE.Widgets.PANEL_ROWS },
    },
    inputs = { rebuilt = REBUILT },
}
