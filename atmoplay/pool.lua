-- The pool rule: which pool object stands in for which collider each fight frame. Pure and deterministic
-- (centers plus the previous assignment); driver.lua applies the changes. The header names the rule.
-- Rule 1 (stable nearest), per group: colliders within `radius` of any center, nearest first (ties by
-- index), as many as the group's pool. Objects keep still-wanted colliders; the rest take unheld ones
-- nearest first, or park. Fewer moves means fewer set_obj_* calls and replay lines

local NS = ATMOPLAY_LOADING

local Colliders = NS.Colliders

---@class AtmoPlayPoolEntry
---@field id integer env_obj id as the file writes it
---@field group string
---@field target AtmoPlayCollider? nil when parked
---@field dirty boolean reported by the next step even when its target stays (after a reset)

---@class AtmoPlayPoolChange
---@field entry AtmoPlayPoolEntry
---@field collider AtmoPlayCollider|false false: park it

---@class AtmoPlayPoolState
---@field rule integer
---@field radius number
---@field entries AtmoPlayPoolEntry[] by id
---@field groups table<string, AtmoPlayPoolEntry[]> by id
---@field targets table<string, AtmoPlayCollider[]> colliders per group, by index
---@field groupKeys string[] sorted
---@field cellSize number? grid cell edge (2 x radius); nil without the grid
---@field cells table<string, table<integer, AtmoPlayCollider[]>>? per group, x/y cell -> the colliders a center there can reach

---@class AtmoPlayPool
local Pool = {
    RULES = { [1] = "stable nearest" },
    DEFAULT_RULE = 1,
    DEFAULT_RADIUS = 4,
}

---A grid cell's key: one number, cells -32768..32767 per axis
---@return integer
local function cellKey(x, y)
    return (x + 32768) * 65536 + (y + 32768)
end
Pool.cellKey = cellKey

---Lists collider c in every x / y cell (edge `size`) a point within `reach` of its bounding sphere can be in
local function addToCells(cells, c, reach, size)
    local r = c.radius + reach
    for x = math.floor((c.pos[1] - r) / size), math.floor((c.pos[1] + r) / size) do
        for y = math.floor((c.pos[2] - r) / size), math.floor((c.pos[2] + r) / size) do
            local key = cellKey(x, y)
            local list = cells[key]
            if not list then
                list = {}
                cells[key] = list
            end
            list[#list + 1] = c
        end
    end
end
Pool.addToCells = addToCells

---@param objects AtmoPlayPoolObject[] the mod's pool objects
---@param colliders AtmoPlayCollider[]
---@param params { rule: integer?, radius: number? }? the mod header's
---@param options { grid: boolean? }? grid = false: every collider each step (tests compare)
---@return AtmoPlayPoolState? state, string? error
function Pool.new(objects, colliders, params, options)
    params = params or {}
    local rule = params.rule or Pool.DEFAULT_RULE
    if not Pool.RULES[rule] then return nil, "unknown pool rule " .. tostring(rule) .. " (newer Atmo Play needed)" end
    local state = {
        rule = rule,
        radius = tonumber(params.radius) or Pool.DEFAULT_RADIUS,
        entries = {},
        groups = {},
        targets = {},
        groupKeys = {},
    }
    for _, object in ipairs(objects) do
        local shape = Colliders.shapeOf(object.shape) or "box"
        state.entries[#state.entries + 1] = { id = object.id, group = Colliders.groupKey(shape, object), target = nil,
            dirty = true }
    end
    table.sort(state.entries, function(a, b) return a.id < b.id end)
    for _, entry in ipairs(state.entries) do
        local list = state.groups[entry.group]
        if not list then
            list = {}
            state.groups[entry.group] = list
            state.groupKeys[#state.groupKeys + 1] = entry.group
        end
        list[#list + 1] = entry
    end
    table.sort(state.groupKeys)
    for _, collider in ipairs(colliders) do
        if state.groups[collider.group] then
            local list = state.targets[collider.group] or {}
            state.targets[collider.group] = list
            list[#list + 1] = collider
        end
    end
    for _, list in pairs(state.targets) do
        table.sort(list, function(a, b) return a.index < b.index end)
    end
    if not (options and options.grid == false) then
        -- built once (colliders an event moves: Pool.unfile / refile); x / y only
        state.cellSize = math.max(state.radius * 2, 1)
        state.cells = {}
        for group, list in pairs(state.targets) do
            local cells = {}
            state.cells[group] = cells
            for _, c in ipairs(list) do addToCells(cells, c, state.radius, state.cellSize) end
        end
    end
    return state
end

---A collider about to move (an atmo static's events): out of the grid, where it is now. Pool.refile puts it back
function Pool.unfile(state, c)
    local cells = state.cells and state.cells[c.group]
    if not cells then return end
    local size, r = state.cellSize, c.radius + state.radius
    for x = math.floor((c.pos[1] - r) / size), math.floor((c.pos[1] + r) / size) do
        for y = math.floor((c.pos[2] - r) / size), math.floor((c.pos[2] + r) / size) do
            local list = cells[cellKey(x, y)]
            for i = #(list or {}), 1, -1 do
                if list[i] == c then table.remove(list, i) end
            end
        end
    end
end

---A moved collider back in the grid; the pool objects serving it are placed again on the next step
function Pool.refile(state, c)
    local cells = state.cells and state.cells[c.group]
    if cells then addToCells(cells, c, state.radius, state.cellSize) end
    for _, entry in ipairs(state.groups[c.group] or {}) do
        if entry.target == c then entry.dirty = true end
    end
end

---An atmo static's collider to where its events put it (events.lua's state): re-filed, its pool objects placed
---again on the next step. state: nil without a pool (a drawn mod)
---@param c AtmoPlayCollider
---@param st AtmoPlayEventState
function Pool.moveTo(state, c, st)
    if state then Pool.unfile(state, c) end
    local min = Colliders.MIN_SIDE
    c.pos, c.frame, c.matrixTB = st.pos, st.frame, st.rot
    c.sides = { math.max(st.sides[1], min), math.max(st.sides[2], min), math.max(st.sides[3], min) }
    c.radius = Colliders.radius(c.shape, c.sides)
    if state then Pool.refile(state, c) end
end

---Forget the assignment: the next step assigns from scratch and reports every pool object
function Pool.reset(state)
    for _, entry in ipairs(state.entries) do
        entry.target = nil
        entry.dirty = true
    end
end

local function before(a, b)
    if a.distance ~= b.distance then return a.distance < b.distance end
    return a.collider.index < b.collider.index
end

---Keeps `list` the `limit` nearest candidates, sorted
local function insertNearest(list, candidate, limit)
    local low, high = 1, #list
    while low <= high do
        local mid = math.floor((low + high) / 2)
        if before(candidate, list[mid]) then high = mid - 1 else low = mid + 1 end
    end
    if low > limit then return end
    table.insert(list, low, candidate)
    if #list > limit then table.remove(list) end
end

---The colliders a group wants this frame, nearest first. Centers up to `players` are players, the rest objects
---(the mod's dynamic objects, carried props): a collider skips the kind its collide line has off
---@return { collider: AtmoPlayCollider, distance: number }[]
local function wanted(state, group, centers, players)
    local limit = #state.groups[group]
    local radius = state.radius
    local candidates = state.targets[group] or {}
    if state.cells then -- those registered in the centers' cells, each once
        local cells, size = state.cells[group] or {}, state.cellSize
        local seen = {}
        candidates = {}
        for _, p in ipairs(centers) do
            local cell = cells[cellKey(math.floor(p[1] / size), math.floor(p[2] / size))]
            for _, c in ipairs(cell or {}) do
                if not seen[c] then
                    seen[c] = true
                    candidates[#candidates + 1] = c
                end
            end
        end
    end
    local list = {}
    for _, collider in ipairs(candidates) do
        local reach = radius + collider.radius
        local reachSquared = reach * reach
        local best
        local from, to = 1, #centers
        if collider.noPlayer then from = players + 1 end
        if collider.noObjects then to = math.min(to, players) end
        for i = from, to do
            local p = centers[i]
            local dx, dy, dz = p[1] - collider.pos[1], p[2] - collider.pos[2], p[3] - collider.pos[3]
            if dx * dx + dy * dy + dz * dz <= reachSquared then
                local d = Colliders.distance(collider, p)
                if not best or d < best then best = d end
            end
        end
        if best and best <= radius then
            local candidate = { collider = collider, distance = best }
            if #list < limit or before(candidate, list[#list]) then insertNearest(list, candidate, limit) end
        end
    end
    return list
end

---One frame of rule 1
---@param centers number[][] players first, then objects
---@param players integer? how many of centers are players (default all)
---@return AtmoPlayPoolChange[] changes in group order, then id order
function Pool.step(state, centers, players)
    local changes = {}
    players = players or #centers
    for _, group in ipairs(state.groupKeys) do
        local entries = state.groups[group]
        local list = wanted(state, group, centers, players)
        local isWanted = {}
        for _, candidate in ipairs(list) do isWanted[candidate.collider] = true end
        local held, free = {}, {}
        for _, entry in ipairs(entries) do
            if entry.target and isWanted[entry.target] then
                held[entry.target] = true
                if entry.dirty then -- its collider moved (Pool.refile)
                    changes[#changes + 1] = { entry = entry, collider = entry.target }
                    entry.dirty = false
                end
            else
                free[#free + 1] = entry
            end
        end
        local cursor = 1
        for _, entry in ipairs(free) do
            while list[cursor] and held[list[cursor].collider] do cursor = cursor + 1 end
            local candidate = list[cursor]
            cursor = cursor + 1
            local target = candidate and candidate.collider or nil
            if target ~= entry.target or entry.dirty then
                changes[#changes + 1] = { entry = entry, collider = target or false }
            end
            entry.target = target
            entry.dirty = false
        end
    end
    return changes
end

---------------------------------------------------------------------------------------------------- making a pool

---Per group, the most colliders a player can have in reach at once, sampled at every collider's position
---@return table<string, integer> peak per group
local function demandPeaks(colliders, reach)
    local size = math.max(reach * 2, 1)
    local grid = {}
    for _, c in ipairs(colliders) do addToCells(grid, c, reach, size) end
    local peaks = {}
    for _, sample in ipairs(colliders) do
        local p, counts = sample.pos, {}
        for _, c in ipairs(grid[cellKey(math.floor(p[1] / size), math.floor(p[2] / size))] or {}) do
            local dx, dy, dz = p[1] - c.pos[1], p[2] - c.pos[2], p[3] - c.pos[3]
            local r = c.radius + reach
            if dx * dx + dy * dy + dz * dz <= r * r then counts[c.group] = (counts[c.group] or 0) + 1 end
        end
        for group, n in pairs(counts) do
            if n > (peaks[group] or 0) then peaks[group] = n end
        end
    end
    return peaks
end

---@class AtmoPlayPoolPlan
---@field objects { id: integer, group: string }[] the pool objects to write, by id
---@field groups { group: string, colliders: integer, peak: integer, pool: integer }[] most needed first

---Splits the free ids by group: one each first (most needed first), then to the highest peak / (pool + 1),
---capped at the group's colliders. Peak demand, not count: a few big floors are always near players. The mod's
---own pooled objects are members of their groups already (each group's pool counts them)
---@param colliders AtmoPlayCollider[]
---@param free integer[] free ids in the order they're handed out
---@param radius number the pool rule's radius
---@param fixed string[]? the groups of the mod's pooled objects, one per object
---@param extra table<string, integer>? more room by group (props' shots: Events.shotRoom), on its count and peak
---@return AtmoPlayPoolPlan
function Pool.plan(colliders, free, radius, fixed, extra)
    local counts, members = {}, {}
    for _, c in ipairs(colliders) do counts[c.group] = (counts[c.group] or 0) + 1 end
    for _, group in ipairs(fixed or {}) do members[group] = (members[group] or 0) + 1 end
    local peaks = demandPeaks(colliders, radius)
    local groups = {}
    for group, count in pairs(counts) do
        local more = extra and extra[group] or 0
        groups[#groups + 1] = { group = group, colliders = count + more, peak = math.max(peaks[group] or 1, 1) + more,
            pool = members[group] or 0 }
    end
    table.sort(groups, function(a, b)
        if a.peak ~= b.peak then return a.peak > b.peak end
        if a.colliders ~= b.colliders then return a.colliders > b.colliders end
        return a.group < b.group
    end)
    local slots = #free
    local added = {} -- free ids per group
    for _, g in ipairs(groups) do
        added[g] = 0
        if slots > 0 and g.pool == 0 then
            g.pool, added[g] = 1, 1
            slots = slots - 1
        end
    end
    while slots > 0 do
        local best, bestScore
        for _, g in ipairs(groups) do
            if g.pool < g.colliders then
                local score = g.peak / (g.pool + 1)
                if not best or score > bestScore then best, bestScore = g, score end
            end
        end
        if not best then break end
        best.pool, added[best] = best.pool + 1, added[best] + 1
        slots = slots - 1
    end
    local objects, nextFree = {}, 1
    for _, g in ipairs(groups) do
        for _ = 1, added[g] do
            objects[#objects + 1] = { id = free[nextFree], group = g.group }
            nextFree = nextFree + 1
        end
    end
    table.sort(objects, function(a, b) return a.id < b.id end)
    return { objects = objects, groups = groups }
end

NS.Pool = Pool
return Pool
