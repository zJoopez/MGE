local NS = ATMOPLAY_LOADING

local Pool = NS.Pool
local Colliders = NS.Colliders

local Driver = {
    PARK_Z = -100000,
    FIRST_FRAME = 1,
}

function Driver.matrixTB(frame)
    return {
        r0 = frame[1][1], r1 = frame[1][2], r2 = frame[1][3], r3 = 0,
        r4 = frame[2][1], r5 = frame[2][2], r6 = frame[2][3], r7 = 0,
        r8 = frame[3][1], r9 = frame[3][2], r10 = frame[3][3], r11 = 0,
    }
end

local function near(a, b)
    a, b = tonumber(a), tonumber(b)
    if not a or not b then return false end
    return math.abs(a - b) <= 1e-5 * math.max(1, math.abs(a), math.abs(b))
end

local function sameRot(id, tb)
    local ok, m = pcall(get_obj_rot, id)
    if not ok or type(m) ~= "table" then return false end
    for k = 0, 10 do
        local value = m["r" .. k]
        if value == nil then value = m[k + 1] end
        if k ~= 3 and k ~= 7 and not near(value, tb["r" .. k]) then return false end
    end
    return true
end

local function place(entry, c)
    local id = entry.id - 1
    c.matrixTB = c.matrixTB or Driver.matrixTB(c.frame)
    local px, py, pz = get_obj_pos(id)
    if not (near(px, c.pos[1]) and near(py, c.pos[2]) and near(pz, c.pos[3]) and sameRot(id, c.matrixTB)) then
        set_obj_pos(id, c.pos[1], c.pos[2], c.pos[3])
        set_obj_rot_m(id, c.matrixTB)
    end
    local ok, x, y, z = pcall(get_obj_sides, id)
    if not (ok and near(x, c.sides[1]) and near(y, c.sides[2]) and near(z, c.sides[3])) then
        set_obj_sides(id, c.sides[1], c.sides[2], c.sides[3])
    end
end

local function park(entry)
    set_obj_pos(entry.id - 1, entry.id, 0, Driver.PARK_Z)
end

local function playerCenters(count)
    local centers = {}
    count = count or 2
    for player = 0, count - 1 do
        local s, n = { 0, 0, 0 }, 0
        for _, part in pairs(BODYPARTS) do
            local ok, info = pcall(get_body_info, player, part)
            if ok and info and info.pos then
                s[1], s[2], s[3], n = s[1] + info.pos.x, s[2] + info.pos.y, s[3] + info.pos.z, n + 1
            end
        end
        if n > 0 then centers[#centers + 1] = { s[1] / n, s[2] / n, s[3] / n } end
    end
    return centers
end

function Driver.new(pool)
    return { pool = pool, lastFrame = nil, wasReplay = true, fromFrame = Driver.FIRST_FRAME }
end

function Driver.dynamicIds(skip)
    local ids = {}
    for id = 0, 255 do
        if not (skip and skip[id + 1]) then
            local okPos, x = pcall(get_obj_pos, id)
            if okPos and x then
                local ok, flag = pcall(get_obj_flag, id)
                if ok and Colliders.isDynamicFlag(flag) then ids[#ids + 1] = id end
            end
        end
    end
    return ids
end

function Driver.reset(d)
    Pool.reset(d.pool)
    d.lastFrame = nil
end

function Driver.drive(d, ws)
    local frame = ws.match_frame
    if frame < (d.fromFrame or 0) then return end
    if d.lastFrame ~= nil and frame < d.lastFrame then Driver.reset(d) end
    d.lastFrame = frame
    local known = d.centersAt and d.centersAt(frame)
    local centers
    if known then
        centers = {}
        for i, c in ipairs(known) do centers[i] = c end
    else
        centers = playerCenters(ws.num_players)
    end
    for _, id in ipairs(d.follow or {}) do
        local x, y, z = get_obj_pos(id)
        if x then centers[#centers + 1] = { x, y, z } end
    end
    if d.moreCenters then
        for _, c in ipairs(d.moreCenters()) do centers[#centers + 1] = c end
    end
    local changes = Pool.step(d.pool, centers)
    if d.onDrive then d.onDrive(changes, ws) end
    for _, change in ipairs(changes) do
        if change.collider then place(change.entry, change.collider) else park(change.entry) end
    end
end

function Driver.matchBegin(d, ws)
    Driver.reset(d)
    d.wasReplay = ws.replay_mode > 0
    if not d.wasReplay then Driver.drive(d, ws) end
end

function Driver.draw(d, ws)
    if ws.replay_mode > 0 then
        d.wasReplay = true
        return
    end
    if d.wasReplay then
        d.wasReplay = false
        Driver.reset(d)
    end
    if ws.match_frame ~= d.lastFrame then Driver.drive(d, ws) end
end

function Driver.active(d)
    local active = 0
    for _, entry in ipairs(d.pool.entries) do
        if entry.target then active = active + 1 end
    end
    return active
end

NS.Driver = Driver
return Driver
