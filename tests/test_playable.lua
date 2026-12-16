-- utils/playable.lua: when a mod is playable (solid atmo or props), the mod's static objects that join the pool
-- (marked, never moved), the playable mod's text (pool, header, "#@ " atmo) and reading it back, opening one (pool
-- ids free), hiding the pooled objects in fights. Atmo Play's format.lua and colliders.lua (atmoplay/) read the
-- text too: the writer and the reader must agree
local T = ...
local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local Atmo = MGE.Atmo
local Playable = MGE.Playable

local function setup(objects, joints)
    ModData.parsed = { env_obj = objects, env_obj_joint = joints or {}, atmo = {}, ignores = { "version 15" },
        trailer = {} }
    ModData.freeIds = { nonStatic = {}, static = {} }
    local used = {}
    for _, obj in ipairs(objects) do used[obj.id] = true end
    for id = 1, MGE.MAX_ENV_OBJECTS do
        if not used[id] then table.insert(id <= MGE.MAX_NONSTATIC_OBJECTS and ModData.freeIds.nonStatic or ModData.freeIds.static, id) end
    end
    ModData.jointIds = {}
    MGE.History.reset()
end
MGE.apply = function() end
get_obj_flag = function() return 0 end
get_obj_color = function() return 1, 1, 1, 1 end

local function object(id, props)
    props = props or {}
    props.pos = props.pos or (id .. " 0 0")
    local lines = {}
    for key in pairs(props) do lines[#lines + 1] = { key = key } end
    table.sort(lines, function(a, b) return a.key < b.key end)
    return { kind = "env_obj", id = id, lines = lines, props = props }
end

local function splitLines(text)
    local lines = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    if lines[#lines] == "" then lines[#lines] = nil end
    return lines
end

---A small mod: 60 static (the wall's group: pooled), 2 dynamic, 61 static but joint-linked, 62 a static model; and an
---atmo: a solid wall and ball, an animated spinner, a model tree
local function smallMod()
    local static = object(60, { flag = "8", sides = "4 4 0.5", friction = "10000" })
    local dynamic = object(2, { flag = "0" })
    local linked = object(61, { flag = "8" })
    local model = object(62, { flag = "8", use_model = "1", model_name = "tree" })
    setup({ dynamic, static, linked, model }, { { kind = "env_obj_joint", id = 1, obj1 = 2, obj2 = 61, props = {}, lines = {} } })
    ModData.parsed.atmo = Atmo.parse(splitLines([[
env_obj wall
   shape box
   pos 10 0 1
   size 1 4 2
   friction 10000
   collide 1 1
env_obj ball
   shape sphere
   pos 12 0 1
   size 0.5 0 0
   collide 1 1
env_obj spinner
   pos 14 0 1
   rotate 0 0 1
   collide 1 1
env_obj tree
   shape custom tree
   pos 16 0 0
   collide 1 1]])).objects
    Atmo.state = { name = nil, header = { "shader dark" } }
    ModData.refreshJointIds()
    MGE.History.reset()
    return static, dynamic, linked, model
end

---The real apply's playable part: the working copy records its split, a mod without pools ""
local function applyLike()
    if Playable.isOn() then Playable.workingText(ModData.parsed) else Playable.loadedKey = "" end
end

T.test("pooled objects: static, not joint-linked, not a model, of a solid atmo group; nothing moves", function()
    local static, dynamic, linked, model = smallMod()
    T.ok(Playable.poolable(static), "static: poolable")
    T.ok(not Playable.poolable(dynamic), "dynamic: no")
    T.ok(not Playable.poolable(linked), "joint-linked: no")
    T.ok(not Playable.poolable(model), "model: no")
    T.ok(Playable.isOn(), "solid atmo: playable")
    local colliders = Playable.colliders(ModData.parsed.atmo)
    local real = Playable.realObjects(ModData.parsed, colliders)
    T.eq(#real, 1, "one pooled object")
    T.eq(real[1], static, "the static one (the wall's group)")
    T.eq(#ModData.parsed.env_obj, 4, "every object stays an object")
    T.eq(#ModData.parsed.atmo, 4, "the atmo unchanged")
    -- another group than the atmo's: it would only stand in for itself
    local other = object(70, { flag = "8", friction = "5" })
    table.insert(ModData.parsed.env_obj, other)
    T.eq(#Playable.realObjects(ModData.parsed, colliders), 1, "a group the atmo hasn't stays out")
end)

T.test("playable only with solid atmo or props: no collide line is drawn only", function()
    setup({ object(60, { flag = "8" }) })
    ModData.parsed.atmo = Atmo.parse(splitLines([[
env_obj wall
   shape box
   pos 10 0 1]])).objects
    Atmo.state = { name = nil, header = {} }
    T.ok(not Playable.isOn(), "no collide line: drawn only, not playable")
    local bundled = Atmo.bundledText(FileHandler.modText(ModData.parsed))
    local file = MGE.AtmoPlay.Format.read(splitLines(bundled))
    T.ok(file.header ~= nil, "a drawn mod has the header")
    T.ok(MGE.AtmoPlay.Format.isDrawOnly(file.header), "without a rule: drawn only")
    T.eq(#file.real, 0, "nothing marked")
    ModData.parsed.atmo[1].props.collide = "1 0"
    T.ok(Playable.isOn(), "Player on: playable")
    ModData.parsed.atmo[1].props.collide = nil
    ModData.parsed.atmo[1].props.flag = "0"
    T.ok(Playable.isOn(), "a prop (even never real): playable, it flies drawn")
end)

T.test("the playable text: pool on free static ids, the pooled object marked, header, atmo; read back", function()
    smallMod()
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    local lines = splitLines(text)
    T.eq(lines[1], "#!/usr/bin/toribash", "the #! line first (the mod upload asks for it)")
    T.eq(lines[2], Playable.NOTE, "the note after it")
    -- solid: wall, ball (spinner animated, tree a model); the pooled object's copy joins them
    T.eq(plan.solid, 2, "two solid atmo objects")
    T.eq(plan.atmo, 4, "four atmo objects")
    T.eq(#plan.real, 1, "one pooled object")
    T.eq(#plan.objects, 2, "pool capped at the solid count with the copy, the pooled object counted in")
    T.eq(plan.freeIds, MGE.MAX_ENV_OBJECTS - MGE.MAX_NONSTATIC_OBJECTS - 3, "static ids minus 60, 61 and 62")
    T.eq(plan.objects[1].id, MGE.MAX_NONSTATIC_OBJECTS + 1, "the first free static id")
    local groups = {}
    for _, p in ipairs(plan.objects) do groups[p.group] = (groups[p.group] or 0) + 1 end
    T.eq(groups["box|10000"], 1, "the wall's group: one besides the pooled object")
    T.eq(groups["sphere|"], 1, "the ball")

    local split = Playable.split(lines)
    T.eq(split.header and split.header.radius, 4, "header read")
    T.eq(#split.pool, 2, "pool blocks found")
    for _, line in ipairs(split.lines) do
        T.ok(not line:match("^%s*#atmoplay") and not line:match("^#@"), "no Atmo Play lines left: " .. line)
    end
    local parsed = FileHandler.parseLines(split.lines)
    local ids = {}
    for _, obj in ipairs(parsed.env_obj) do ids[#ids + 1] = obj.id end
    T.eq(table.concat(ids, ","), "2,60,61,62", "the mod's objects, the pooled one too, no pool")
    T.eq(#parsed.env_obj_joint, 1, "the joint")
    T.eq(#split.realObjects, 1, "the marked object")
    T.eq(split.realObjects[1].id, 60, "is 60")
    T.eq(split.realObjects[1].friction, "10000", "with its lines")
    local atmo = Atmo.parse(split.atmo)
    T.eq(#atmo.objects, 4, "the atmo read back")
    T.eq(atmo.header[1], "shader dark", "with its shader line")
end)

T.test("a pooled object without a flag line gets one written (Atmo Play reads lines); the data keeps none", function()
    local static = smallMod()
    static.props.flag = nil
    get_obj_flag = function() return 8 end
    local text = Playable.text(ModData.parsed, Atmo.currentText())
    get_obj_flag = function() return 0 end
    local file = MGE.AtmoPlay.Format.read(splitLines(text))
    T.eq(#file.real, 1, "marked")
    T.eq(file.real[1].flag, "8", "its flag from the game")
    T.eq(static.props.flag, nil, "the data unchanged")
end)

T.test("Atmo Play reads MGE's playable mods the same way", function()
    smallMod()
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    local ok, err = pcall(function()
        -- Atmo Play's modules as tests/run.lua loaded them (atmoplay/)
        local file = ATMOPLAY.Format.read(splitLines(text))
        T.eq(file.header and file.header.radius, 4, "Atmo Play: header")
        T.eq(#file.pool, #plan.objects, "Atmo Play: pool objects")
        T.eq(#file.real, #plan.real, "Atmo Play: pooled objects")
        T.eq(#file.atmo, #Playable.split(splitLines(text)).atmo, "Atmo Play: atmo lines")
        local parsed = ATMOPLAY.Colliders.parse(file.atmo)
        local colliders, stats = ATMOPLAY.Colliders.build(parsed)
        T.eq(stats.collidable, plan.solid, "Atmo Play: the same solid objects")
        local copies = ATMOPLAY.Colliders.build({ entities = ATMOPLAY.Format.copyEntities(file.real) },
            { solid = true, firstIndex = #parsed.entities + 1 })
        T.eq(#copies, 1, "Atmo Play: the pooled object's copy, solid without a collide line")
        T.eq(copies[1].index, #parsed.entities + 1, "after the atmo's")
        local groups = {}
        for _, c in ipairs(colliders) do groups[c.group] = true end
        for _, p in ipairs(file.pool) do
            local key = ATMOPLAY.Colliders.groupKey(ATMOPLAY.Colliders.shapeOf(p.shape) or "box", p)
            T.ok(groups[key], "pool group " .. key .. " has colliders in Atmo Play")
        end
        T.ok(groups[copies[1].group], "the pooled object's group is the wall's")
    end)
    if not ok then error(err) end
end)

T.test("bounce and flag bits: their own pool group, written on the pool objects (set live, replays don't keep them)", function()
    smallMod()
    for _, obj in ipairs(ModData.parsed.atmo) do
        if obj.props.shape == "sphere" then obj.props.bounce, obj.props.flag = "10", "24" end -- bouncy, nogrip
    end
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    local groups = {}
    for _, p in ipairs(plan.objects) do groups[p.group] = true end
    T.ok(groups["sphere|||10|16"], "the bouncy nogrip ball: its own group")
    local file = ATMOPLAY.Format.read(splitLines(text))
    local found = false
    for _, p in ipairs(file.pool) do
        if p.bounce == "10" then
            found = true
            T.eq(p.flag, "24", "static + nogrip on its pool object")
        end
    end
    T.ok(found, "a pool object written with bounce 10")
    local colliders = ATMOPLAY.Colliders.build(file.atmo)
    local pool = ATMOPLAY.Pool.new(file.pool, colliders, file.header)
    T.ok(pool and pool.targets["sphere|||10|16"] and #pool.targets["sphere|||10|16"] == 1,
        "Atmo Play: the ball has its pool object")
end)

T.test("hardness: its own pool group, written on the pool objects, read back by Atmo Play", function()
    smallMod()
    for _, obj in ipairs(ModData.parsed.atmo) do
        if obj.props.shape == "sphere" then obj.props.hardness = "2" else obj.props.hardness = "0.000000" end
    end
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    local groups = {}
    for _, p in ipairs(plan.objects) do groups[p.group] = (groups[p.group] or 0) + 1 end
    T.eq(groups["sphere||2"], 1, "the ball's hardness is its own group")
    T.eq(groups["box|10000"], 1, "hardness 0 (the default) changes nothing: the wall's group as before")
    local file = ATMOPLAY.Format.read(splitLines(text))
    local hard = 0
    for _, p in ipairs(file.pool) do
        if p.hardness then
            hard = hard + 1
            T.eq(p.hardness, "2", "the hardness line on the pool object")
        end
    end
    T.eq(hard, 1, "one pool object with a hardness line")
    local colliders = ATMOPLAY.Colliders.build(file.atmo)
    local pool = ATMOPLAY.Pool.new(file.pool, colliders, file.header)
    T.ok(pool and pool.targets["sphere||2"] and #pool.targets["sphere||2"] == 1, "Atmo Play: the ball has its pool object")
end)

T.test("the split check classifies objects as Atmo Play does (without building colliders)", function()
    smallMod()
    local atmo = ModData.parsed.atmo
    -- a few more kinds: a prop, a hardness, a skipped (random) one, a drawn one
    atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = { shape = "box", pos = "1 2 3", flag = "0", collide = "1 1" } }
    atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = { shape = "sphere", pos = "1 2 3", hardness = "2", collide = "1 1" } }
    atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = { shape = "box", pos = "1 2 3", rpos = "1 1 1", collide = "1 1" } }
    atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = { shape = "box", pos = "1 2 3" } }
    local colliders, props = Playable.colliders(atmo) -- the full way: the atmo's text, Colliders.build
    local counts = {}
    for _, c in ipairs(colliders) do counts["s " .. c.group] = (counts["s " .. c.group] or 0) + 1 end
    for _, p in ipairs(props) do counts["p " .. p.group] = (counts["p " .. p.group] or 0) + 1 end
    local parts = {}
    for group, n in pairs(counts) do parts[#parts + 1] = group .. "=" .. n end
    table.sort(parts)
    T.eq(Playable.poolSplitKey(atmo), table.concat(parts, ";"), "the same groups and counts")
end)

T.test("atmo edits reload a playable mod only when its pools no longer fit; all drawn again: no pools", function()
    smallMod()
    local applied, savedApply = 0, MGE.apply
    MGE.apply = function()
        applied = applied + 1
        applyLike()
    end
    local ok, err = pcall(function()
        MGE.apply() -- writes the working copy: its pools' key
        applied = 0
        T.ok(Playable.loadedKey ~= nil and Playable.loadedKey ~= "", "the working copy recorded its split")
        T.eq(Playable.reloadIfSplitChanged(), false, "nothing changed")
        local atmo = ModData.parsed.atmo
        atmo[1].props.pos = "9 9 9"
        atmo[1].props.mass = "5"
        T.eq(Playable.reloadIfSplitChanged(), false, "moved, heavier: the next fight reads it")
        -- a duplicate (as the Atmo list's Duplicate makes it): one more of its group
        atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = ModData.copy(atmo[1].props), lines = atmo[1].lines }
        T.eq(Playable.reloadIfSplitChanged(), true, "a copy: new pools")
        T.eq(applied, 1, "reloaded once")
        T.eq(Playable.reloadIfSplitChanged(), false, "the reload recorded the new split")
        atmo[1].props.friction = "123"
        T.eq(Playable.reloadIfSplitChanged(), true, "another friction: another group")
        atmo[1].props.bounce = "5"
        T.eq(Playable.reloadIfSplitChanged(), true, "another bounce: another group (written in the mod)")
        for _, obj in ipairs(atmo) do obj.props.collide = nil end
        applied = 0
        T.eq(Playable.reloadIfSplitChanged(), true, "every collide line off: the pools go")
        T.ok(not Playable.isOn(), "drawn only now")
        T.eq(Playable.loadedKey, "", "the plain write recorded no pools")
        atmo[1].props.collide = "1 1"
        T.eq(Playable.reloadIfSplitChanged(), true, "solid again: the pools come back")
        T.eq(applied, 2, "two reloads")
    end)
    MGE.apply = savedApply
    if not ok then error(err) end
end)

T.test("opening a playable mod: pool left out, its ids free, the pooled object kept, atmo and params from the file", function()
    smallMod()
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    local saved = { modPath = MGE.modPath, modName = MGE.modName, modFolder = MGE.modFolder,
        get_obj_pos = get_obj_pos, get_game_rules = get_game_rules }
    local ok, err = pcall(function()
        MGE.modFolder, MGE.modPath, MGE.modName = "mods/", "modmaker/arena.tbm", "modmaker/arena.tbm"
        T.files["mods/modmaker/arena.tbm"] = text
        -- the world after /lm (0-based): the mod's objects 2, 60, 61, 62 and the pool
        local world = { [1] = true, [59] = true, [60] = true, [61] = true }
        for _, p in ipairs(plan.objects) do world[p.id - 1] = true end
        get_obj_pos = function(i) if world[i] then return 0, 0, 0 end end
        get_game_rules = function() return { numplayers = 2 } end
        ModData.parsed.playable = nil
        ModData.reloadObjects()
        T.ok(ModData.loadedPlayable ~= nil, "seen as playable")
        T.eq(#ModData.parsed.env_obj, 4, "the pool isn't in the data, the pooled object is")
        local free = {}
        for _, id in ipairs(ModData.freeIds.static) do free[id] = true end
        for _, p in ipairs(plan.objects) do T.ok(free[p.id], "pool id " .. p.id .. " is free") end
        T.ok(not free[60] and not free[61] and not free[62], "the mod's objects' ids aren't")
        for _, obj in ipairs(ModData.parsed.env_obj) do
            for _, line in ipairs(obj.lines or {}) do
                T.ok(not (line.raw and line.raw:find("#atmoplay", 1, true)), "no marker in the data")
            end
        end
        T.eq(#ModData.loadedPlayable.atmo, #Playable.split(splitLines(text)).atmo, "the atmo lines kept for Atmo.load")
        Atmo.load(MGE.modPath, ModData.loadedPlayable.atmo)
        T.eq(#ModData.parsed.atmo, 4, "the atmo layer from the mod")
        T.ok(not Atmo.hasChanges(), "and counts as saved")
    end)
    MGE.modPath, MGE.modName, MGE.modFolder = saved.modPath, saved.modName, saved.modFolder
    get_obj_pos, get_game_rules = saved.get_obj_pos, saved.get_game_rules
    if not ok then error(err) end
end)

T.test("no atmo: not playable, nothing written for Atmo Play", function()
    setup({ object(2, { flag = "0" }) })
    Atmo.state = { name = nil, header = {} }
    T.ok(not Playable.isOn(), "not playable")
    T.eq(Atmo.bundledText("mod"), "mod", "the mod as is")
end)

T.test("the working copy carries the pool; MGE moves it like Atmo Play; pooled objects hidden from frame 1", function()
    local static = smallMod()
    local names = { "get_world_state", "get_body_info", "BODYPARTS", "set_obj_pos", "set_obj_sides", "set_obj_rot_m",
        "set_obj_flag", "set_obj_bounce", "set_obj_vis", "get_obj_vis", "get_obj_pos", "set_obj_color", "get_obj_bounce" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local ok, err = pcall(function()
        local moves, vis = {}, {}
        local frame = 0
        get_world_state = function() return { match_frame = frame, replay_mode = 0, num_players = 1 } end
        BODYPARTS = { HEAD = 0 }
        get_body_info = function() return { pos = { x = 10, y = 0, z = 1 } } end -- next to the wall
        set_obj_pos = function(id, x, y, z) moves[#moves + 1] = { id = id, x = x } end
        get_obj_pos = function() return 0, 0, 0 end
        set_obj_sides, set_obj_rot_m, set_obj_flag, set_obj_bounce = function() end, function() end, function() end, function() end
        set_obj_vis = function(id, v) vis[id] = v end
        get_obj_vis = function(id) return vis[id] or 1 end
        set_obj_color = function() end
        get_obj_bounce = function() return 0.5 end
        local text = Playable.workingText(ModData.parsed)
        local split = Playable.split(splitLines(text))
        T.ok(split.header ~= nil, "the working copy has the header (the reload frees the pool's ids)")
        T.eq(#split.pool, 2, "and the pool")
        T.eq(#split.poolObjects, 2, "with shapes for the driver")
        T.eq(#split.realObjects, 1, "and the pooled object")
        T.eq(#split.atmo, 1, "but not the atmo (one empty #@ line): MGE draws it")
        -- the reload of that working copy: the driver takes the pool the file has
        ModData.loadedPlayable = split
        Playable.onMatchBegin()
        Playable.preDraw()
        T.eq(#moves, 0, "nothing moved at match_begin (frame 0: Driver.FIRST_FRAME)")
        T.eq(vis[59], nil, "frame 0 (editing): the pooled object shown, untouched")
        T.eq(Playable.hiddenReal(), nil, "nothing for Highlight to draw")
        local poolId = split.poolObjects[1].id - 1
        T.eq(vis[poolId], 0, "frame 0: the grey pool hidden (MGE draws the atmo)")
        frame = 1
        Playable.preDraw()
        T.eq(vis[59], 0, "frame 1: hidden")
        vis[poolId] = 1 -- a replay shows the file's visibility
        Playable.preDraw()
        T.eq(vis[poolId], 0, "the grey pool hidden again")
        T.ok(Playable.isHiddenReal(59), "known as hidden")
        T.eq(Playable.hiddenReal() and Playable.hiddenReal()[1], static, "Highlight draws it where the data has it")
        Playable.draw()
        local placed = false
        for _, m in ipairs(moves) do
            if math.abs(m.x - 10) < 1e-9 then placed = true end
        end
        T.ok(placed, "the wall's pool object placed on the fight's first frame")
        vis[59] = 1 -- a replay showed the file's visibility
        Playable.preDraw()
        T.eq(vis[59], 0, "hidden again")
        frame = 0
        Playable.preDraw()
        T.eq(vis[59], 1, "back at frame 0: shown")
        frame = 1
        Playable.preDraw()
        Playable.onMatchBegin()
        T.eq(vis[59], 1, "a reload shows it")
        ModData.loadedPlayable = nil
        Playable.onMatchBegin()
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    if not ok then error(err) end
end)

T.test("props (dynamic atmo objects): a dynamic pool on free ids 1-48 and a parking platform", function()
    smallMod()
    -- the dynamic object 2 has a joint: unlink it, then To atmo makes it a prop (its flag 0 goes along)
    ModData.parsed.env_obj_joint = {}
    ModData.refreshJointIds()
    for _, obj in ipairs(ModData.parsed.env_obj) do obj.selected = obj.id == 2 or nil end
    MGE.AtmoLayer.moveIn()
    local prop = ModData.parsed.atmo[#ModData.parsed.atmo]
    T.eq(prop.props.collide, nil, "To atmo: drawn only")
    prop.props.collide = "1 1" -- as Flags or the Collision row would set it
    local colliders, props = Playable.colliders(ModData.parsed.atmo)
    T.eq(#props, 1, "one prop")
    T.eq(#colliders, 2, "the static colliders unchanged")
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    T.eq(plan.props, 1, "plan counts the prop")
    T.eq(#plan.dynamic, 1, "one dynamic pool object (no more than props)")
    T.eq(plan.dynamic[1].id, 1, "on the first free id up to 48")
    T.eq(plan.park, MGE.MAX_NONSTATIC_OBJECTS + 1, "the platform on the first free static id")
    T.eq(plan.objects[1].id, MGE.MAX_NONSTATIC_OBJECTS + 2, "the static pool after it")
    local file = MGE.AtmoPlay.Format.read(splitLines(text))
    T.eq(#file.dynamic, 1, "Atmo Play reads the dynamic pool")
    T.eq(file.park, plan.park, "and the platform")
    T.eq(#file.pool, #plan.objects, "and the static pool")
    local split = Playable.split(splitLines(text))
    local parsed = FileHandler.parseLines(split.lines)
    local ids = {}
    for _, obj in ipairs(parsed.env_obj) do ids[#ids + 1] = obj.id end
    T.eq(table.concat(ids, ","), "60,61,62", "MGE's data: the mod's objects only")
    -- the dynamic pool object's lines: dynamic, on the platform, faint by its alpha but "visible 1" (the game
    -- shows move predictions only for visible objects)
    local block = text:match("env_obj 1\n(.-)\n\n") or text:match("env_obj 1\n(.-)env_obj")
    T.ok(block and block:match("flag 0"), "dynamic")
    local alpha = MGE.AtmoPlay.Dynamics.POOL_ALPHA
    T.ok(alpha > 0 and alpha < 1, "faint, not see-through")
    T.ok(block and block:find("color 1 1 1 " .. alpha, 1, true) and not block:match("visible 0"), "faint, not hidden")
    -- static pool objects: grey and shown, for replays without Atmo Play (it hides them)
    local first = plan.objects[1].id
    local static = text:match("env_obj " .. first .. "\n(.-)env_obj")
    T.ok(static and static:find("color " .. MGE.AtmoPlay.Format.POOL_COLOR, 1, true) ~= nil, "static pool: grey")
    T.eq(file.pool[1].visible, "1", "static pool: shown")
    -- written at the prop's own size and mass, parked on the platform at that size: taking it resizes nothing
    local object, propCollider = file.dynamic[1], props[1]
    local s = {}
    for n in object.sides:gmatch("%S+") do s[#s + 1] = tonumber(n) end
    T.near(s[1], propCollider.sides[1], 1e-6, "the prop's size")
    T.eq(tonumber(object.mass), propCollider.mass, "the prop's mass line, as the prop has one or not")
    local spot = {}
    for n in object.pos:gmatch("%S+") do spot[#spot + 1] = tonumber(n) end
    local top = MGE.AtmoPlay.Dynamics.PARK_Z + MGE.AtmoPlay.Dynamics.PLATFORM_SIDES[3] / 2
    T.near(spot[3], top + propCollider.sides[3] / 2 + 0.01, 1e-6, "resting on the platform at its height")
    local dyn = MGE.AtmoPlay.Dynamics.new(file.dynamic, props, {})
    T.near(dyn.entries[1].home.pos[3], spot[3], 1e-6, "Atmo Play parks it there")
    T.near(dyn.entries[1].sides[1], propCollider.sides[1], 1e-6, "and knows its size")
end)

T.test("dynamic pool looks: each group's most common prop; the parking layout fits them", function()
    local Dynamics = MGE.AtmoPlay.Dynamics
    local props = {
        { group = "box|", sides = { 1, 1, 1 }, mass = 2 },
        { group = "box|", sides = { 1, 1, 1 }, mass = 2 },
        { group = "box|", sides = { 3, 1, 1 } },
        { group = "sphere|", sides = { 0.5, 0, 0 }, bounce = 0.4 },
    }
    local looks = Playable.propLooks(props)
    T.eq(looks["box|"].sides[1], 1, "the common box size")
    T.eq(looks["box|"].mass, 2, "with its mass")
    T.eq(looks["sphere|"].bounce, 0.4, "the sphere's bounce")
    local spots, platform = Dynamics.parkLayout({
        { id = 1, shape = "box", sides = { 1, 1, 1 } },
        { id = 2, shape = "box", sides = { 6, 6, 6 } },
        { id = 3, shape = "sphere", sides = { 0.5, 0, 0 } },
    })
    local r2 = math.sqrt(108) / 2
    T.ok(spots[2][1] - spots[1][1] >= math.sqrt(3) / 2 + r2, "neighbours apart by their sizes")
    T.ok(spots[3][1] - spots[2][1] >= r2 + 0.5, "the sphere after the big box")
    T.ok(platform.sides[1] / 2 >= spots[3][1] + 0.5 and -platform.sides[1] / 2 <= spots[1][1] - 0.5, "all on the platform")
    T.ok(platform.sides[2] >= 2 * r2, "wide enough for the big box")
    local top = Dynamics.PARK_Z + Dynamics.PLATFORM_SIDES[3] / 2
    T.near(spots[3][3], top + 0.5 + 0.01, 1e-9, "the sphere rests on it")
end)

T.test("a prop that never becomes real (no collide line) gets no dynamic pool object; the split check sees it", function()
    smallMod()
    ModData.parsed.env_obj_joint = {}
    ModData.refreshJointIds()
    for _, obj in ipairs(ModData.parsed.env_obj) do obj.selected = obj.id == 2 or nil end
    MGE.AtmoLayer.moveIn()
    local prop = ModData.parsed.atmo[#ModData.parsed.atmo]
    prop.props.collide = "1 1"
    local before = Playable.poolSplitKey(ModData.parsed.atmo)
    prop.props.collide = nil
    T.ok(Playable.poolSplitKey(ModData.parsed.atmo) ~= before, "the split changed: the working copy reloads")
    local _, props = Playable.colliders(ModData.parsed.atmo)
    T.eq(#props, 1, "still a prop (it flies drawn)")
    T.eq(props[1].noReal, true, "that never becomes real")
    local _, plan = Playable.text(ModData.parsed, Atmo.currentText())
    T.eq(#plan.dynamic, 0, "no dynamic pool object for it")
end)

T.test("the pool plan is reused while the atmo, pooled objects and free ids stay, made again when one changes", function()
    local static = smallMod()
    local colliders, props = Playable.colliders(ModData.parsed.atmo)
    local plan = Playable.poolPlan(ModData.parsed, colliders, props)
    T.eq(Playable.poolPlan(ModData.parsed, colliders, props), plan, "nothing changed: the same plan")
    ModData.parsed.env_obj[#ModData.parsed.env_obj + 1] = { kind = "env_obj", id = 200, props = { shape = "box" },
        lines = {} }
    local fewer = Playable.poolPlan(ModData.parsed, colliders, props)
    T.ok(fewer ~= plan and fewer.freeIds == plan.freeIds - 1, "an id taken: planned again")
    static.props.pos = "30 0 0"
    local movedReal = Playable.poolPlan(ModData.parsed, colliders, props)
    T.ok(movedReal ~= fewer, "the pooled object moved: planned again")
    ModData.parsed.atmo[1].props.pos = "50 50 50"
    local moved, movedProps = Playable.colliders(ModData.parsed.atmo)
    T.ok(moved ~= colliders, "an atmo line edited: colliders built again")
    T.ok(Playable.poolPlan(ModData.parsed, moved, movedProps) ~= movedReal, "and planned again")
end)

T.test("the split key, counted again only for changed objects, matches a full count after every kind of edit", function()
    smallMod()
    local atmo = ModData.parsed.atmo
    local function full()
        local copy = {}
        for i, obj in ipairs(atmo) do copy[i] = obj end -- another list: counted from scratch
        return Playable.poolSplitKey(copy)
    end
    local function check(label)
        T.eq(Playable.poolSplitKey(atmo), full(), label)
    end
    check("as opened")
    atmo[1].props.flag = "0" -- a solid object becomes a prop
    check("a flag edited")
    atmo[1].props.collide = nil
    check("a prop that never becomes real")
    atmo[2].props.collide = nil
    check("a static object drawn only")
    atmo[#atmo] = nil
    check("the last object deleted")
    table.remove(atmo, 1)
    check("one deleted from the middle (the rest renumbered)")
    atmo[#atmo + 1] = { kind = "atmo", id = #atmo + 1, props = { shape = "box", pos = "9 9 9", sides = "1 1 1", flag = "8",
        collide = "1 1" }, lines = {} }
    check("one added")
end)

T.test("undo / redo of a collision edit that makes the atmo solid reloads (pools come and go)", function()
    setup({ object(2, { flag = "0" }) })
    ModData.parsed.atmo = Atmo.parse(splitLines([[
env_obj wall
   shape box
   pos 10 0 1
   size 1 4 2
   friction 10000]])).objects
    Atmo.state = { name = nil, header = {} }
    MGE.History.reset()
    local applied, savedApply = 0, MGE.apply
    MGE.apply = function()
        applied = applied + 1
        applyLike()
    end
    local ok, err = pcall(function()
        MGE.apply()
        T.ok(not Playable.isOn(), "drawn only at first")
        applied = 0
        ModData.parsed.atmo[1].props.collide = "1 1"
        MGE.History.commit()
        T.ok(Playable.reloadIfSplitChanged(), "solid: reloads with pools")
        T.ok(Playable.isOn(), "playable")
        MGE.History.undo()
        T.ok(not Playable.isOn(), "undone: drawn only")
        T.eq(applied, 2, "undo reloads (the pool goes)")
        MGE.History.redo()
        T.ok(Playable.isOn(), "redone: playable")
        T.eq(applied, 3, "redo reloads (the pool comes back)")
    end)
    MGE.apply = savedApply
    if not ok then error(err) end
end)

T.test("atmo events: the fire log on the first free static id, hidden, parked; read back, split off", function()
    smallMod()
    local first = MGE.MAX_NONSTATIC_OBJECTS + 1
    T.eq(Playable.logId(ModData.parsed), nil, "no events: no log")
    ModData.parsed.atmo[1].props.events = "10 move 0 0 1"
    ModData.parsed.atmo[1].lines[#ModData.parsed.atmo[1].lines + 1] = { key = "events" }
    T.eq(Playable.logId(ModData.parsed), first, "the first free static id")
    local text, plan = Playable.text(ModData.parsed, Atmo.currentText())
    T.eq(plan.log, first, "the plan takes it before the pool")
    T.eq(plan.objects[1].id, first + 1, "the pool after it")
    local lines = splitLines(text)
    local file = MGE.AtmoPlay.Format.read(lines)
    T.eq(file.log, first, "Atmo Play finds the log")
    local split = Playable.split(lines)
    T.eq(#split.pool, #plan.objects + 1, "the log leaves with the pool")
    local ids = {}
    for _, obj in ipairs(FileHandler.parseLines(split.lines).env_obj) do ids[#ids + 1] = obj.id end
    T.eq(table.concat(ids, ","), "2,60,61,62", "the mod's own objects only")
    local log = nil
    for _, obj in ipairs(FileHandler.parseLines(lines).env_obj) do
        if obj.id == first then log = obj end
    end
    T.ok(log ~= nil, "the log object is written")
    T.eq(log and log.props.visible, "0", "hidden")
    T.eq(log and log.props.flag, tostring(MGE.AtmoPlay.Colliders.STATIC_FLAG), "static")
    T.eq(log and log.props.pos, "0 0 " .. MGE.AtmoPlay.Driver.PARK_Z, "parked")

    ModData.parsed.atmo[1].props.events = nil
    ModData.parsed.atmo[2].props.flag = "0"
    ModData.parsed.atmo[2].props.events = "10 shoot 0 0 1"
    T.eq(Playable.logId(ModData.parsed), first, "a prop's events: a log too (replays match its takes by it)")
end)

T.test("a drawn mod with atmo static events: Save adds the log (withLog), the data keeps none", function()
    setup({ object(60, { flag = "8" }) })
    ModData.parsed.atmo = Atmo.parse(splitLines([[
env_obj door
   shape box
   pos 10 0 1
   events 5 move 0 0 1]])).objects
    Atmo.state = { name = nil, header = {} }
    T.ok(not Playable.isOn(), "drawn only")
    local first = MGE.MAX_NONSTATIC_OBJECTS + 1
    local withLog = Playable.withLog(ModData.parsed)
    T.ok(withLog ~= ModData.parsed, "a copy")
    T.eq(#ModData.parsed.env_obj, 1, "the data keeps its objects")
    T.eq(#withLog.env_obj, 2, "the copy has the log")
    local file = MGE.AtmoPlay.Format.read(splitLines(Atmo.bundledText(FileHandler.modText(withLog))))
    T.eq(file.log, first, "Atmo Play finds it")
    ModData.parsed.atmo[1].props.events = nil
    T.eq(Playable.withLog(ModData.parsed), ModData.parsed, "no events: the data itself")
end)

T.test("test fights: an event-moved atmo static's ghost follows its state (flat sides floored); others stay", function()
    local Mat3 = MGE.AtmoPlay.Mat3
    T.ok(not Playable.moving(), "nothing moving")
    local st = { pos = { 1, 2, 3 }, frame = Mat3.rotZ(0), rot = { 0, 0, 0 }, sides = { 2, 2, 2 } }
    Playable.setMovers({ { index = 2, state = st } })
    T.ok(Playable.moving(), "a mover: moving")
    local g = { shape = "box", pos = { 0, 0, 0 }, sides = { 2, 2, 2 }, radius = 1 }
    local other = { shape = "box", pos = { 5, 5, 5 }, sides = { 1, 1, 1 } }
    T.eq(Playable.movedGhost(1, other), other, "not a mover: its own ghost")
    local ghost = Playable.movedGhost(2, g)
    T.ok(ghost ~= g, "a copy")
    T.nearList(ghost.pos, { 1, 2, 3 }, 1e-9, "at the state")
    T.nearList(g.pos, { 0, 0, 0 }, 1e-9, "the atmo's ghost unchanged")
    st.pos, st.sides = { 4, 4, 4 }, { 0, 3, 3 }
    ghost = Playable.movedGhost(2, g)
    T.nearList(ghost.pos, { 4, 4, 4 }, 1e-9, "moved on")
    T.nearList(ghost.sides, { 0.01, 3, 3 }, 1e-9, "flat side floored")
    T.ok(ghost.radius > 2, "radius of the new sides")
    Playable.setMovers(nil)
    T.ok(not Playable.moving(), "fight over")
    T.eq(Playable.movedGhost(2, g), g, "its own ghost again")
end)

T.test("opening a drawn mod with a fire log: the log left out of the data, its id free", function()
    setup({ object(60, { flag = "8" }) })
    ModData.parsed.atmo = Atmo.parse(splitLines([[
env_obj door
   shape box
   pos 10 0 1
   events 5 move 0 0 1]])).objects
    Atmo.state = { name = nil, header = {} }
    local log = Playable.logId(ModData.parsed)
    local text = Atmo.bundledText(FileHandler.modText(Playable.withLog(ModData.parsed)))
    local saved = { modPath = MGE.modPath, modName = MGE.modName, modFolder = MGE.modFolder,
        get_obj_pos = get_obj_pos, get_game_rules = get_game_rules }
    local ok, err = pcall(function()
        MGE.modFolder, MGE.modPath, MGE.modName = "mods/", "modmaker/door.tbm", "modmaker/door.tbm"
        T.files["mods/modmaker/door.tbm"] = text
        local world = { [59] = true, [log - 1] = true }
        get_obj_pos = function(i) if world[i] then return 0, 0, 0 end end
        get_game_rules = function() return { numplayers = 2 } end
        ModData.reloadObjects()
        T.ok(ModData.loadedAtmo ~= nil, "seen as drawn")
        T.eq(#ModData.parsed.env_obj, 1, "only the mod's object")
        T.eq(ModData.parsed.env_obj[1].id, 60, "60")
        local free = {}
        for _, id in ipairs(ModData.freeIds.static) do free[id] = true end
        T.ok(free[log], "the log's id is free")
        T.ok(not free[60], "60 isn't")
    end)
    MGE.modPath, MGE.modName, MGE.modFolder = saved.modPath, saved.modName, saved.modFolder
    get_obj_pos, get_game_rules = saved.get_obj_pos, saved.get_game_rules
    if not ok then error(err) end
end)
