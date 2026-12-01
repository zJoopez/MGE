-- utils/camera.lua: NaN never reaches the game's camera (a NaN camera stays stuck in the default mode)
local T = ...
local NAN = 0 / 0

-- the real module, without replacing the stub other tests put in MGE.Camera
local Real
local function loadCamera()
    if Real then return Real end
    local stub, quits = MGE.Camera, #MGE.onQuit
    dofile(MGE.scriptPath .. "utils/camera.lua")
    Real, MGE.Camera = MGE.Camera, stub
    while #MGE.onQuit > quits do table.remove(MGE.onQuit) end
    return Real
end

---Runs fn(state) with the engine's camera stubbed; state: game camera, last placed pos / lookat, hooks, echoes
local function withCamera(gamePos, gameLookat, fn)
    local names = { "get_camera_info", "set_camera_mode", "set_camera_lookat", "set_camera_pos",
        "get_camera_mode", "add_hook", "remove_hooks", "echo" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local savedPlacing = MGE.isPlacing
    local state = { hooks = {}, echoes = {} }
    get_camera_info = function()
        return { pos = { x = gamePos[1], y = gamePos[2], z = gamePos[3] },
            lookat = { x = gameLookat[1], y = gameLookat[2], z = gameLookat[3] } }
    end
    set_camera_mode = function(m) state.mode = m end
    get_camera_mode = function() return state.mode end
    set_camera_lookat = function(x, y, z) state.lookat = { x, y, z } end
    set_camera_pos = function(x, y, z) state.pos = { x, y, z } end
    add_hook = function(event, _, f) state.hooks[event] = f end
    remove_hooks = function() state.hooks = {} end
    echo = function(text) table.insert(state.echoes, text) end
    MGE.isPlacing = function() return true end
    local Camera = loadCamera()
    Camera.release()
    local ok, err = pcall(fn, state, Camera)
    Camera.release()
    for _, n in ipairs(names) do _G[n] = saved[n] end
    MGE.isPlacing = savedPlacing
    if not ok then error(err, 0) end
end

local function finiteList(v)
    if not v then return false end
    for k = 1, 3 do
        if not (v[k] > -math.huge and v[k] < math.huge) then return false end
    end
    return true
end

T.test("camera: a NaN game camera starts from the default view", function()
    withCamera({ NAN, NAN, NAN }, { 0, 0, 0 }, function(s, Camera)
        Camera.focusOn({ 1, 2, 3 }, 1)
        T.ok(finiteList(s.pos), "placed pos finite")
        T.nearList(s.lookat, { 1, 2, 3 }, 1e-9, "looks at the target")
        T.eq(#s.echoes, 1, "one warning")
    end)
end)

T.test("camera: a NaN target or radius is ignored", function()
    withCamera({ 10, 0, 5 }, { 0, 0, 0 }, function(s, Camera)
        Camera.focusOn({ NAN, 0, 0 }, 1)
        T.ok(not Camera.isControlling(), "NaN center: no control taken")
        Camera.focusOn({ 0, 0, 1 }, 1)
        Camera.focusOn({ 5, 5, 1 }, NAN, true)
        T.nearList(s.lookat, { 0, 0, 1 }, 1e-9, "NaN radius: keeps the old target")
        T.eq(#s.echoes, 2, "a warning each")
    end)
end)

T.test("camera: NaN view values reset in the camera hook, target kept", function()
    withCamera({ 10, 0, 5 }, { 0, 0, 0 }, function(s, Camera)
        Camera.focusOn({ 0, 0, 1 }, 1)
        Camera.yaw, Camera.distance = NAN, NAN
        T.eq(s.hooks.camera(), 1, "still MGE's camera")
        T.ok(finiteList(s.pos), "pos finite after reset")
        T.nearList(s.lookat, { 0, 0, 1 }, 1e-9, "target kept")
        T.eq(Camera.distance, Camera.resetDistance, "reset distance")
        Camera.target = { NAN, 0, 0 }
        s.hooks.camera()
        T.nearList(s.lookat, { 0, 0, 1 }, 1e-9, "NaN target: the last good one")
        s.hooks.mouse_button_down(5, 0, 0) -- wheel out stays finite
        T.ok(Camera.distance > 0 and Camera.distance < math.huge, "zoom finite")
        T.eq(#s.echoes, 2, "a warning per reset")
    end)
end)
