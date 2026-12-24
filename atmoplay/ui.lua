-- Atmo Play's window: the game's movable window, as in the other joopez scripts. Detail, Ghosts, Distant, Max draws,
-- Shade, Video and Music, the current choices lit (nothing redrawn per frame). The cross quits Atmo Play, F1
-- (runtime.lua) hides it. Only atmoplay.lua loads this
local NS = ATMOPLAY_LOADING

---@class AtmoPlayUI
local UI = {
    W = 260,
    BAR_H = 35, -- TBMenu:spawnMoveableWindow's bar
    FRAME = 2, -- and its frame
    ROW_H = 24,
    GAP = 2,
    -- margins, title and footer as in Replay Focus
    PAD = 10,
    TOP = 15,
    BOTTOM = 6,
    TITLE_H = 35,
    FOOT_GAP = 10,
    FOOT_H = 15,
    LABEL_W = 70,
    TEXT_SCALE = 0.6,
    window = nil, ---@type UIElement?
    pos = nil, ---@type number[]? where it was dragged to
    dragging = false, ---@type boolean the bar held (the camera's mouse movement is off)
}

---Where the window goes, kept on the screen
---@param h number the window's height
---@return number[]
function UI.position(h)
    local p = UI.pos or NS.Runtime.settings.uiPos or { 10, 120 }
    local x = math.max(0, math.min(p[1], (WIN_W or 1920) - UI.W))
    local y = math.max(0, math.min(p[2], (WIN_H or 1080) - h))
    return { x, y }
end

local function mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t, 1 }
end

---The game's menu colors (they follow its theme), buttons as in account_manager
local function colors()
    return {
        bg = TB_MENU_DEFAULT_DARKER_COLOR,
        hover = TB_MENU_DEFAULT_LIGHTER_COLOR,
        pressed = TB_MENU_DEFAULT_DARKEST_COLOR,
        active = mix(TB_MENU_DEFAULT_LIGHTER_COLOR, TB_MENU_DEFAULT_LIGHTEST_COLOR, 0.5), -- above hover
    }
end

---A button: the label without override, so the button keeps drawing its background and hover
local function button(parent, x, y, w, h, label, onClick, c)
    local btn = parent:addChild({
        pos = { x, y },
        size = { w, h },
        interactive = true,
        bgColor = c.bg,
        hoverColor = c.hover,
        pressedColor = c.pressed,
        shapeType = ROUNDED,
        rounded = 4,
    })
    btn:addAdaptedText(label, nil, nil, FONTS.LMEDIUM, CENTERMID, UI.TEXT_SCALE)
    btn:addMouseUpHandler(onClick)
    return btn
end

---Runs a setter, then lights the current choices
local function run(set, value)
    set(value)
    UI.refresh()
end

---A line of text
local function text(parent, y, w, label, align, scale)
    local line = parent:addChild({ pos = { 0, y }, size = { w, UI.ROW_H } })
    line:addAdaptedText(true, label, nil, nil, FONTS.LMEDIUM, align, scale)
end

---A row: its label left, buttons sharing the rest, lit while get() is their value
---@param choices { [1]: string, [2]: any }[] label, value
---@param nearest boolean? numbers: light the choice nearest the value (atmoplay.cfg can hold one between them)
local function choiceRow(parent, y, label, set, get, choices, c, nearest)
    local function lit(value)
        local current = get()
        if not nearest or type(current) ~= "number" or current <= 0 then return current == value end
        local best, bestRatio = nil, math.huge
        for _, choice in ipairs(choices) do
            local ratio = math.abs(math.log(choice[2] / current))
            if ratio < bestRatio then best, bestRatio = choice[2], ratio end
        end
        return best == value
    end
    text(parent, y, UI.LABEL_W, label, LEFTMID, UI.TEXT_SCALE)
    local x0 = UI.LABEL_W
    local w = (parent.size.w - x0 - UI.GAP * (#choices - 1)) / #choices
    for i, choice in ipairs(choices) do
        local value = choice[2]
        local btn = button(parent, x0 + (i - 1) * (w + UI.GAP), y, w, UI.ROW_H, choice[1],
            function() run(set, value) end, c)
        UI.lit[#UI.lit + 1] = { btn = btn, isOn = function() return lit(value) end }
    end
end

---The game's music volume, which videos play at
local function musicRow(parent, y)
    text(parent, y, UI.LABEL_W, "Music", LEFTMID, UI.TEXT_SCALE)
    local holder = parent:addChild({ pos = { UI.LABEL_W, y }, size = { parent.size.w - UI.LABEL_W, UI.ROW_H } })
    UI.music = NS.Video.musicSlider(holder, nil, true)
end

---Gives the camera's mouse back if the window hides or dies mid-drag: no mouse-up comes
local function stopDrag()
    if not UI.dragging then return end
    UI.dragging = false
    pcall(enable_mouse_camera_movement)
end

---Builds the window (hidden until UI.show)
local function build()
    local c = colors()
    local Runtime = NS.Runtime
    local settings = Runtime.settings
    local onOff = { { "On", true }, { "Off", false } }
    local draws = {}
    for i, n in ipairs({ 5000, 2000, 1000, 512 }) do draws[i] = { tostring(n), n } end
    -- label, setter, Runtime.settings field, choices, narrow (choiceRow's last argument)
    local rows = {
        { "Detail", Runtime.setFlight, "flight", { { "Low", "simple" }, { "Medium", "shapes" }, { "High", "full" } } },
        { "Ghosts", Runtime.setGhosts, "ghosts", onOff },
        { "Distant", Runtime.setFarProps, "pauseFar", { { "Move", false }, { "Pause", true } } },
        -- the nearest this many atmo shapes a frame: steadier fps on big maps
        { "Max draws", Runtime.setMaxDraws, "maxDraws", draws, true },
        -- distance shading: same-colored faces at different depths tell apart
        { "Shade", Runtime.setShade, "shade", onOff },
        { "Video", Runtime.setVideo, "video", onOff },
    }
    local step = UI.ROW_H + UI.GAP
    local footY = UI.TITLE_H + step * #rows + UI.ROW_H + UI.FOOT_GAP -- title, the rows, Music
    local contentH = footY + UI.FOOT_H * 2
    local h = UI.FRAME * 2 + UI.BAR_H + UI.TOP + contentH + UI.BOTTOM
    local pos = UI.position(h)
    local window, area, mover = TBMenu:spawnMoveableWindow({ x = pos[1], y = pos[2], w = UI.W, h = h },
        TB_MENU_HUB_GLOBALID)
    UI.window, UI.lit, UI.colors = window, {}, c
    -- the cross kills the window, which quits Atmo Play (UI.close takes this off first)
    window.killAction = function()
        UI.window = nil
        stopDrag()
        Runtime.stop()
    end

    -- the game's drag, but left button only and keeping where it ends in atmoplay.cfg
    local function endDrag()
        if not UI.dragging then return end
        stopDrag()
        if UI.pos then Runtime.setWindowPos(UI.pos[1], UI.pos[2]) end
    end
    mover:addMouseHandlers(function(btn, x, y)
        if btn ~= 1 then return end -- toriui leaves a right press in BTN_DN
        disable_mouse_camera_movement()
        UI.dragging = true
        mover.pressedPos.x, mover.pressedPos.y = x - window.pos.x, y - window.pos.y
    end, endDrag, function(x, y)
        if UI.dragging and mover.hoverState == BTN_DN then
            local nx = math.max(0, math.min(x - mover.pressedPos.x, WIN_W - window.size.w))
            local ny = math.max(0, math.min(y - mover.pressedPos.y, WIN_H - window.size.h))
            window:moveTo(nx, ny)
            UI.pos = { nx, ny }
        end
    end, nil, endDrag)

    local content = area:addChild({
        pos = { UI.PAD, UI.TOP },
        size = { area.size.w - UI.PAD * 2, contentH },
    })
    local w = content.size.w
    local title = content:addChild({ size = { w, 30 } })
    title:addAdaptedText(true, "Atmo Play", nil, nil, FONTS.MEDIUM, CENTER, 0.9)
    local y = UI.TITLE_H
    for _, row in ipairs(rows) do
        local field = row[3]
        choiceRow(content, y, row[1], row[2], function() return settings[field] end, row[4], c, row[5])
        y = y + step
    end
    musicRow(content, y)
    for i, line in ipairs({ "F1 shows/hides window", "script by joopez" }) do
        local foot = content:addChild({ pos = { 0, footY + (i - 1) * UI.FOOT_H }, size = { w, UI.FOOT_H } })
        foot:addAdaptedText(true, line, nil, nil, FONTS.SMALL, CENTER, 0.8)
    end

    window:hide(true)
end

local function alive(e) return e ~= nil and not e.destroyed end

---The current choices lit
function UI.refresh()
    if UI.closed then return end -- Atmo Play stopped
    local c = UI.colors
    for _, l in ipairs(UI.lit or {}) do
        if alive(l.btn) then l.btn.bgColor = l.isOn() and c.active or c.bg end
    end
    -- Settings or /music volume may have changed it
    if alive(UI.music) then UI.music.setValue(NS.Video.musicVolume() or 0) end
end

---@return boolean
function UI.shown()
    return alive(UI.window) and UI.window.displayed == true
end

function UI.show()
    UI.closed = false
    if not alive(UI.window) then
        local ok, err = pcall(build)
        if not ok then
            echo("^04[Atmo Play] ^07the window couldn't open: " .. tostring(err))
            UI.window = nil
            return
        end
    end
    UI.window:show(true)
    UI.refresh()
end

function UI.hide()
    stopDrag()
    if alive(UI.window) then UI.window:hide(true) end
end

---F1
function UI.toggle()
    if UI.shown() then UI.hide() else UI.show() end
end

---Atmo Play stopping: the window goes
function UI.close()
    stopDrag()
    local window = UI.window
    UI.window, UI.lit, UI.music, UI.closed = nil, nil, nil, true
    if alive(window) then
        window.killAction = nil
        pcall(function() window:kill() end)
    end
end

NS.UI = UI
return UI
