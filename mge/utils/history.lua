-- Undo/redo: copies of ModData.parsed (atmo included) taken after each change (History.commit).
-- Live-settable differences are applied to world objects; structural ones reload the mod.
-- Atmo changes only need the restored copy (MGE draws the atmo from it).

local ModData = MGE.ModData

---@class History
---@field states FileParserResult[]
---@field index integer current state in states
---@field limit integer max stored states
local History = {
    states = {},
    index = 0,
    limit = 50,
}

---@param obj FileParserEnvObj|FileParserEnvObjJoint
local function copyObject(obj)
    local copy = ModData.copy(obj)
    copy.props = ModData.copy(obj.props)
    -- lines, ignores and trailer are only ever replaced, never modified: safe to share
    return copy
end

---A stored atmo copy still matches the live object (selection doesn't count)
---@param stored FileParserEnvObj
---@param obj FileParserEnvObj
---@return boolean
local function sameAtmo(stored, obj)
    if stored.id ~= obj.id or stored.atmoName ~= obj.atmoName or stored.lines ~= obj.lines or
        stored.selKey ~= obj.selKey then return false end
    local a, b = stored.props, obj.props
    for key, value in pairs(b) do
        if a[key] ~= value then return false end
    end
    for key in pairs(a) do
        if b[key] == nil then return false end
    end
    return true
end

---@param parsed FileParserResult
---@param previous FileParserResult? the step before: its still-matching atmo copies are shared, not
---copied again (stored steps are never changed). Copying thousands of atmo objects per edit was slow
---@return FileParserResult
local function copyParsed(parsed, previous)
    local copy = { ignores = parsed.ignores, trailer = parsed.trailer, env_obj = {}, env_obj_joint = {}, atmo = {},
        sharedPlayers = parsed.sharedPlayers,
        playable = parsed.playable } -- never changed in place
    -- keyed before copying: undo's copies carry the keys selection back / forward stored
    ModData.keyObjects(parsed.env_obj)
    ModData.keyObjects(parsed.atmo)
    for i, obj in ipairs(parsed.env_obj or {}) do copy.env_obj[i] = copyObject(obj) end
    for i, obj in ipairs(parsed.env_obj_joint or {}) do copy.env_obj_joint[i] = copyObject(obj) end
    local before = previous and previous.atmo or {}
    for i, obj in ipairs(parsed.atmo or {}) do
        local stored = before[i]
        copy.atmo[i] = (stored and sameAtmo(stored, obj)) and stored or copyObject(obj)
    end
    return copy
end

-- props applyLive can set on world objects; other differences need a reload.
-- flag is live except for the static bit
local LIVE_KEYS = {
    pos = true, rot = true, sides = true, color = true, mass = true, bounce = true, flag = true, visible = true,
}

---@param props table<string, string>
---@return boolean
local function isStaticFlag(props)
    return bit.band(tonumber(props.flag) or 0, MGE.FLAGS.STATIC) ~= 0
end

---Same keys, and same values except for `live` keys. A key on one side only is still a difference:
---applyLive can set values but not remove a prop
---@param a table<string, string>
---@param b table<string, string>
---@param live table<string, boolean>?
local function sameProps(a, b, live)
    for key, value in pairs(a) do
        if b[key] == nil then return false end
        if not (live and live[key]) and b[key] ~= value then return false end
    end
    for key in pairs(b) do
        if a[key] == nil then return false end
    end
    return true
end

---Same table or same lines (every reload parses new tables)
---@param a string[]?
---@param b string[]?
---@return boolean
local function sameLines(a, b)
    if a == b then return true end
    if not a or not b or #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

---Same object line entries: keys in the same order, same raw lines (events lines among them). Shared when unchanged.
---Group lines don't count: only MGE reads them, the game needs no reload
---@param a table[]?
---@param b table[]?
---@return boolean
local function sameEntries(a, b)
    if a == b then return true end
    if not a or not b then return false end
    local isGroup = MGE.Groups.isEntry
    local i, j = 1, 1
    while true do
        while a[i] and isGroup(a[i]) do i = i + 1 end
        while b[j] and isGroup(b[j]) do j = j + 1 end
        if not a[i] or not b[j] then return not a[i] and not b[j] end
        if a[i].key ~= b[j].key or a[i].raw ~= b[j].raw then return false end
        i, j = i + 1, j + 1
    end
end

---The atmo's events lines in list order, as one string ("" without any)
---@param atmo FileParserEnvObj[]?
---@return string
local function atmoEvents(atmo)
    local out = {}
    for _, obj in ipairs(atmo or {}) do
        if obj.props.events then out[#out + 1] = tostring(obj.selKey) .. ":" .. obj.props.events end
    end
    return table.concat(out, "\n")
end

---True when only live-applicable changes differ, so undo can skip the reload
---@param a FileParserResult
---@param b FileParserResult
---@return boolean
local function sameObjects(a, b)
    if #a.env_obj ~= #b.env_obj or #a.env_obj_joint ~= #b.env_obj_joint then return false end
    -- player model replaced (setPlayerLines swaps these tables)
    if not sameLines(a.ignores, b.ignores) or not sameLines(a.trailer, b.trailer) then return false end
    -- a joint's end moved or turned: the game would drag the joint along live, a reload keeps it on its pos line
    local jointEnds = {}
    for _, joint in ipairs(a.env_obj_joint) do
        jointEnds[joint.obj1], jointEnds[joint.obj2] = true, true
    end
    for i, obj in ipairs(a.env_obj) do
        local other = b.env_obj[i]
        if obj.id ~= other.id or not sameProps(obj.props, other.props, LIVE_KEYS) then return false end
        if jointEnds[obj.id] and (obj.props.pos ~= other.props.pos or obj.props.rot ~= other.props.rot) then
            return false
        end
        -- set_obj_flag can't switch static/dynamic, only a reload does
        if isStaticFlag(obj.props) ~= isStaticFlag(other.props) then return false end
        -- events lines: test fights and the working copy (pool) take them at a reload
        if not sameEntries(obj.lines, other.lines) then return false end
    end
    -- the events' update rate, the same way
    if (a.playable and a.playable.eventrate) ~= (b.playable and b.playable.eventrate) then return false end
    -- joints can't change live
    for i, obj in ipairs(a.env_obj_joint) do
        local other = b.env_obj_joint[i]
        if obj.id ~= other.id or obj.obj1 ~= other.obj1 or obj.obj2 ~= other.obj2 or
            not sameProps(obj.props, other.props) then return false end
    end
    -- props' events: test fights take them at a reload (only props with events count: adds stay live)
    if atmoEvents(a.atmo) ~= atmoEvents(b.atmo) then return false end
    -- else atmo doesn't count: it's not in the world, the restored copy is all there is
    return true
end
History.sameObjects = sameObjects -- tests

---@param value string?
---@return number[]
local function parseNumbers(value) return MGE.FileHandler.numbers(value, 0) end

---Applies the LIVE_KEYS props to the world objects
---@param parsed FileParserResult
local function applyLive(parsed)
    for _, obj in ipairs(parsed.env_obj) do
        local id = obj.id - 1
        if get_obj_pos(id) ~= nil then
            local p = obj.props
            if p.pos then
                local v = parseNumbers(p.pos)
                set_obj_pos(id, v[1] or 0, v[2] or 0, v[3] or 0)
            end
            if p.rot then
                local v = parseNumbers(p.rot)
                set_obj_rot(id, math.rad(v[1] or 0), math.rad(v[2] or 0), math.rad(v[3] or 0))
            end
            if p.sides then
                local cur = { get_obj_sides(id) }
                local v = parseNumbers(p.sides)
                local s = {}
                for i = 1, 3 do
                    -- zero sides crash physics
                    s[i] = math.max(math.abs(v[i] or cur[i] or 1), MGE.MIN_SIDE)
                end
                set_obj_sides(id, s[1], s[2], s[3])
            end
            if p.color then
                local v = parseNumbers(p.color)
                set_obj_color(id, v[1] or 1, v[2] or 1, v[3] or 1, v[4] or 1)
            end
            if p.mass then
                set_obj_mass(id, math.max(tonumber(p.mass) or 1, 0.0001)) -- zero mass breaks physics
            end
            if p.bounce then
                set_obj_bounce(id, math.max(tonumber(p.bounce) or 0, 0))
            end
            if p.flag then
                set_obj_flag(id, tonumber(p.flag) or 0)
            end
            if p.visible then
                -- keeps see-through (hidden) while the Atmo list shows
                local setVis = MGE.AtmoLayer and MGE.AtmoLayer.setObjectVis or set_obj_vis
                setVis(id, tonumber(p.visible) or 1)
            end
        end
    end
end

-- Merged steps: while mergeKey is set, a commit with the last commit's key replaces that state. A mouse
-- wheel scroll over a number field is one undo step; endMerge, other commits, undo or redo end it
---@type string? set by the caller around a commit that may merge
History.mergeKey = nil
---@type string? key of the last commit, nil when it can't be merged into
History.lastMerge = nil

---@param key string
function History.endMerge(key)
    if History.lastMerge == key then History.lastMerge = nil end
end

---New history from the current data (after loading a mod)
function History.reset()
    History.states = { copyParsed(ModData.parsed) }
    History.index = 1
    History.lastMerge = nil
end

---Stores the current data as a new state, after each change
function History.commit()
    -- menu-changed gamerules join this step, or undo/redo would drop them
    if MGE.syncGamerules then MGE.syncGamerules() end
    local key = History.mergeKey
    if key and key == History.lastMerge and History.index == #History.states and History.index > 1 then
        History.states[History.index] = copyParsed(ModData.parsed, History.states[History.index])
        return
    end
    History.lastMerge = key
    for i = #History.states, History.index + 1, -1 do
        table.remove(History.states, i) -- drop redo states
    end
    table.insert(History.states, copyParsed(ModData.parsed, History.states[History.index]))
    if #History.states > History.limit then
        table.remove(History.states, 1)
    end
    History.index = #History.states
end

---@param index integer
local function restore(index)
    local state = History.states[index]
    if not state then return end
    History.index = index
    History.lastMerge = nil
    local current = ModData.parsed
    ModData.parsed = copyParsed(state) -- later edits mustn't change the stored state

    -- selection isn't history: keep the current one
    local selected = {}
    for _, obj in ipairs(current.env_obj) do selected[obj.id] = obj.selected end
    for _, obj in ipairs(ModData.parsed.env_obj) do obj.selected = selected[obj.id] end
    -- atmo objects have no ids: by selKey (undo shifts the list: a deleted one comes back in between)
    ModData.keyObjects(current.atmo)
    local atmoSelected = {}
    for _, obj in ipairs(current.atmo or {}) do
        if obj.selected then atmoSelected[obj.selKey] = true end
    end
    for _, obj in ipairs(ModData.parsed.atmo) do obj.selected = obj.selKey and atmoSelected[obj.selKey] or nil end

    if sameObjects(current, ModData.parsed) then
        applyLive(ModData.parsed)
        -- a playable mod whose pools no longer fit reloads; else refresh the window
        local Main = MGE.Main -- created after this module loads
        local reloaded = MGE.Playable ~= nil and MGE.Playable.reloadIfSplitChanged()
        if Main and not reloaded then Main.updateWindow() end
    else
        MGE.apply()
    end
end

function History.canUndo() return History.index > 1 end
function History.canRedo() return History.index < #History.states end

function History.undo()
    if not History.canUndo() then
        MGE.say("nothing to undo")
        return
    end
    restore(History.index - 1)
end

function History.redo()
    if not History.canRedo() then
        MGE.say("nothing to redo")
        return
    end
    restore(History.index + 1)
end

MGE.History = History
