-- Name prompt (asset export, project name, World > Export, renaming a part); from the game's replay save

---@class MgeNamePrompt
---@field title string
---@field placeholder string
---@field defaultName string?
---@field sanitize fun(text: string): string the typed text as the name ("": nothing happens)
---@field validate (fun(name: string): boolean, string?)? refuses a name, with the message shown
---@field onSave fun(name: string): boolean? false keeps the prompt open

---Opens the name prompt unless an overlay is open
---@param ctx MgeNamePrompt
function MGE.askName(ctx)
    if MGE.overlayOpen() then return end
    local Widgets = MGE.Widgets
    local px = Widgets.px
    -- title, name field, buttons, 10 px between
    local w, titleH, buttonH = WIN_W / 2, px(50), px(40)
    local overlay, box = Widgets.overlay("saveOverlay", { w = w, h = titleH + 10 + buttonH + 10 + buttonH + 10,
        title = ctx.title, titleH = titleH, pad = 10, camera = true })
    local function close() overlay:kill() end

    local saveButton = Widgets.button(box, { x = w / 2 + 5, y = -titleH, w = w / 2 - 15, h = buttonH },
        TB_MENU_LOCALIZED.BUTTONSAVE)
    Widgets.button(box, { x = 10, y = -titleH, w = w / 2 - 15, h = buttonH }, TB_MENU_LOCALIZED.BUTTONCANCEL, close)

    local fieldBg = box:addChild({
        pos = { 10, titleH + 10 },
        size = { w - 20, buttonH },
        bgColor = Widgets.BAR_COLOR,
        rounded = 4
    }, true)
    local input = TBMenu:spawnTextField2(fieldBg, {}, nil, ctx.placeholder, {
        fontId = Widgets.FONT,
        textScale = Widgets.TEXT_SCALE,
        textAlign = CENTERMID,
        darkerMode = true
    })

    local function save(text)
        local name = ctx.sanitize(text or "")
        if name == "" then return end
        if ctx.validate then
            local ok, err = ctx.validate(name)
            if not ok then
                TBMenu:showStatusMessage(err or "Invalid name")
                return
            end
        end
        if ctx.onSave(name) ~= false then close() end
    end

    Widgets.closeOnEscape(input)
    input:addEnterAction(function() save(input.textfieldstr[1]) end)
    saveButton:addMouseHandlers(nil, function() save(input.textfieldstr[1]) end)

    if ctx.defaultName then input.textfieldstr[1] = ctx.defaultName end
    input.btnDown()
    input.keyboard = true
    disable_camera_movement()
end
