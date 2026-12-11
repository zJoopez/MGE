-- utils/events.lua (MGE): an object's events line read and written as a raw comment line, saved and read back
-- by Atmo Play, objects with events kept out of the pool (MGE and the offline builder), the header written for them
local T = ...
local FileHandler = MGE.FileHandler
local ModData = MGE.ModData
local Events = MGE.Events
local Format = MGE.AtmoPlay.Format

local function splitLines(text)
    local lines = {}
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    return lines
end

local MOD = [[
version 15
env_obj 1
    shape box
    pos 4 6 0.25
    flag 8
    #atmoplay events 0 move 0~5 0 0; 100 pos 1 2 3
env_obj 2
    shape box
    pos 6 6 0.25
    flag 8
]]

T.test("events (MGE): read, written, removed; the lines table replaced (undo shares it)", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    local a, b = parsed.env_obj[1], parsed.env_obj[2]
    T.eq(Events.textOf(a), "0 move 0~5 0 0; 100 pos 1 2 3", "read without its prefix")
    T.eq(Events.textOf(b), nil, "none")
    local before = b.lines
    T.ok(Events.setText(b, "  5 vel 0 0 1  "), "set")
    T.ok(b.lines ~= before, "a new lines table")
    T.eq(Events.textOf(b), "5 vel 0 0 1", "trimmed")
    T.ok(not Events.setText(b, "5 vel 0 0 1"), "the same: no change")
    T.ok(Events.setText(a, ""), "blank removes")
    T.eq(Events.textOf(a), nil, "gone")
    local text = FileHandler.modText(parsed)
    T.ok(text:find(Format.EVENTS_LINE .. " 5 vel 0 0 1", 1, true) ~= nil, "saved with the object")
    local again = FileHandler.parseLines(splitLines(text))
    T.eq(Events.textOf(again.env_obj[2]), "5 vel 0 0 1", "read back")
    T.eq(#Events.errors("5 fly 0 0 1; 3 pos 1 2"), 2, "problems listed")
end)

T.test("events (MGE): kept out of the pool; the save carries a header for Atmo Play even without atmo", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    ModData.parsed = parsed
    ModData.jointIds = {}
    local savedState = MGE.Atmo.state
    MGE.Atmo.state = { name = nil, header = {} }
    parsed.atmo = {}
    local savedFlag = get_obj_flag
    get_obj_flag = function() return 8 end
    local ok, err = pcall(function()
        T.ok(not MGE.Playable.poolable(parsed.env_obj[1]), "with events: not poolable")
        T.ok(MGE.Playable.poolable(parsed.env_obj[2]), "without: poolable")
        T.ok(Events.any(), "the mod has events")
        local text = MGE.Atmo.bundledText(FileHandler.modText(parsed))
        local file = Format.read(splitLines(text))
        T.ok(file.header ~= nil and Format.isDrawOnly(file.header), "a drawn-only header")
        T.eq(file.own[1].events, "0 move 0~5 0 0; 100 pos 1 2 3", "Atmo Play reads the events")
        Events.setText(parsed.env_obj[1], "")
        T.eq(MGE.Atmo.bundledText("mod"), "mod", "no events, no atmo: the mod as is")
    end)
    get_obj_flag = savedFlag
    MGE.Atmo.state = savedState
    if not ok then error(err, 0) end
end)

T.test("events: the offline builder leaves an object with events out of the pool", function()
    local base = { "env_obj 60", "    shape box", "    pos 0 0 -0.1", "    sides 6 6 0.2", "    flag 8",
        "    bounce 0.5", "    " .. Format.EVENTS_LINE .. " 10 move 0 0 1" }
    local atmo = { "env_obj floor", "   collide 1 1", "   shape box", "   pos 0 0 -0.1", "   sides 6 6 0.2",
        "   bounce 0.5" }
    local lines, stats = MGE.AtmoPlay.Builder.build(base, atmo, { maxId = 56 })
    T.ok(lines ~= nil, "built")
    T.eq(stats.pooled, 0, "not pooled")
    T.eq(T.find(lines, "    " .. Format.REAL_MARKER), nil, "no marker")
    T.ok(T.find(lines, "    " .. Format.EVENTS_LINE .. " 10 move 0 0 1") ~= nil, "its events kept")
    base[7] = "    " .. Format.EVENTS_LINE
    lines, stats = MGE.AtmoPlay.Builder.build(base, atmo, { maxId = 56 })
    T.eq(stats.pooled, 1, "a blank events line: no events, pooled (as MGE's Events.has)")
    T.eq(Format.eventsText(Format.EVENTS_LINE .. "X 1 pos 0 0 0"), nil, "not an events line")
end)

T.test("events (MGE): undo reloads when events lines or the rate differ (fights take them at a reload)", function()
    local a, b = FileHandler.parseLines(splitLines(MOD)), FileHandler.parseLines(splitLines(MOD))
    T.ok(MGE.History.sameObjects(a, b), "the same: no reload")
    Events.setText(b.env_obj[1], "5 move 0 0 1")
    T.ok(not MGE.History.sameObjects(a, b), "other events: a reload")
    b = FileHandler.parseLines(splitLines(MOD))
    b.playable = { eventrate = 3 }
    T.ok(not MGE.History.sameObjects(a, b), "another rate: a reload")
end)

T.test("events (MGE): ids moved by Reindex (and joint links) move in other objects' events too", function()
    local saved = { parsed = ModData.parsed, free = ModData.freeIds, joints = ModData.jointIds }
    local ok, err = pcall(function()
        ModData.parsed = FileHandler.parseLines(splitLines([[
version 15
env_obj 3
    shape box
    flag 8
env_obj 50
    shape box
    flag 0
env_obj 60
    shape box
    flag 8
    #atmoplay events touch any #3 move 0 0 1; inside #50 box 0 0 0 1 1 1 pos 0 0 0; 5 shoot #3 z 4
]]))
        ModData.freeIds, ModData.jointIds = { nonStatic = {}, static = {} }, {}
        local prop = { kind = "atmo", props = { flag = "0", events = "5 shoot #3 10" }, lines = {} }
        ModData.parsed.atmo = { prop }
        ModData.reindex()
        T.eq(prop.props.events, "5 shoot #50 10", "a prop's gun followed too")
        local byId = {}
        for _, obj in ipairs(ModData.parsed.env_obj) do byId[obj.id] = obj end
        T.ok(byId[3] and byId[3].props.flag == "0", "the dynamic one took id 3")
        T.eq(Events.textOf(byId[60]), "touch any #50 move 0 0 1; inside #3 box 0 0 0 1 1 1 pos 0 0 0; 5 shoot #50 z 4",
            "swapped ids followed")
    end)
    ModData.parsed, ModData.freeIds, ModData.jointIds = saved.parsed, saved.free, saved.joints
    if not ok then error(err, 0) end
end)

T.test("events (MGE): test fights run them from frame 1 (editing at frame 0 shows the file); the fire log gets the seed",
    function()
    ModData.parsed = FileHandler.parseLines(splitLines(MOD))
    ModData.jointIds = {}
    local names = { "get_world_state", "set_obj_pos", "get_obj_pos", "get_obj_flag", "get_obj_sides", "get_obj_rot" }
    local saved, calls, frame = {}, {}, 0
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    get_world_state = function() return { match_frame = frame, replay_mode = 0 } end
    local logs = {}
    set_obj_pos = function(id, x, y, z)
        local list = id == 48 and logs or calls -- #49: the working copy's fire log (Playable.logId)
        -- %.10g: seeds reach 1048575, %g would write 1e+06 and up with an exponent
        list[#list + 1] = string.format("pos %d %.10g %.10g %.10g", id, x, y, z)
    end
    get_obj_pos = function() return 4, 6, 0.25 end
    get_obj_flag = function() return 8 end
    get_obj_sides = function() return 1, 1, 1 end
    get_obj_rot = function() return nil end
    local ok, err = pcall(function()
        Events.setText(ModData.parsed.env_obj[1], "0 move 1 0 0; 100 pos 1 2 3")
        Events.onMatchBegin()
        Events.draw()
        T.eq(#calls, 0, "frame 0: nothing")
        T.ok(logs[1] ~= nil and logs[1]:match("^pos 48 0 0 %-%d+$") ~= nil, "the seed on the log: " .. tostring(logs[1]))
        frame = 1
        Events.draw()
        T.eq(table.concat(calls, "|"), "pos 0 5 6 0.25", "frame 0's move at frame 1")
        frame = 100
        Events.draw()
        T.eq(calls[2], "pos 0 1 2 3", "frame 100")
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    if not ok then error(err, 0) end
end)

T.test("events (MGE): the panel's items: specs with ranges, written back the same", function()
    local text = "80~120 move 1~5 0 -2; 0 pos 4 6 1.5; 7 fly 1 2 3"
    local items = Events.items(text)
    T.eq(#items, 3, "three parts")
    T.eq(Events.mid(items[1].frame), 100, "frame center")
    T.eq(Events.spread(items[1].frame), 20, "frame spread")
    T.eq(Events.mid(items[1].values[1]), 3, "x center")
    T.eq(Events.spread(items[1].values[1]), 2, "x spread")
    T.eq(items[3].raw, "7 fly 1 2 3", "an unreadable part kept")
    T.eq(Events.format(items), text, "written back as read")
    items[2].frame = Events.range(0, 5, 0, true)
    items[2].values[3] = Events.range(1.5, 0.25)
    T.eq(Events.format(items), "80~120 move 1~5 0 -2; 0~5 pos 4 6 1.25~1.75; 7 fly 1 2 3",
        "a frame range starts at 0 at the lowest; a value spread")
    T.eq(Events.format({}), "", "none")
end)

T.test("events (MGE): every When and Do written back as read", function()
    local parts = {
        "50 every 20~30 x5 move 0 0 1",
        "enter p1 box 1 -2.5 0.5 2 2 1.25 3 each wait 5~10 chase near head 4~6 for 200",
        "enter any box 0 0 1 2 2 2 rot 0 0 90",
        "touch p2 #3 face p1 l_hand for 100~150",
        "inside #5 box 0 0 0 4 4 4 each orbit 1 -2 3",
        "inside #5 box 1 1 1 1 1 1 sides 1 1 1",
        "points any 1000 vel 0 0 5",
        "dismember p1 2 wait 30 spin 0 0 8",
        "after 1 bob 0 0 2 100~120 for 300",
        "touch any chase p3 1",
        "0 face p1 head -y for 100",
        "0 face near z tilt",
        "30 every 20 shoot #5 y 15~18",
        "touch any shoot #2 3",
    }
    for _, part in ipairs(parts) do
        local items = Events.items(part)
        T.ok(not items[1].raw, "read: " .. part)
        T.eq(Events.format(items), part, "written back")
    end
    T.eq(Events.format(Events.items("at 5 move 0 0 1; enter near box 0 0 0 1 1 1 1 pos 1 2 3; touch any chase any chest 4")),
        "5 move 0 0 1; enter any box 0 0 0 1 1 1 pos 1 2 3; touch any chase near chest 4", "short forms: one spelling")
end)

T.test("events (MGE): the update rate kept with the header params; the save writes it, a drawn mod reads it", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    ModData.parsed = parsed
    ModData.jointIds = {}
    local savedState = MGE.Atmo.state
    MGE.Atmo.state = { name = nil, header = {} }
    parsed.atmo = {}
    local savedFlag = get_obj_flag
    get_obj_flag = function() return 8 end
    local ok, err = pcall(function()
        T.eq(Events.rate(), 1, "default 1")
        local before = parsed.playable
        T.ok(Events.setRate(3.4), "set")
        T.eq(Events.rate(), 3, "whole")
        T.ok(parsed.playable ~= before, "a new params table (undo shares it)")
        T.eq(parsed.playable.rule, MGE.Playable.DEFAULT_RULE, "the pool params kept")
        T.ok(not Events.setRate(3), "the same: no change")
        local file = Format.read(splitLines(MGE.Atmo.bundledText(FileHandler.modText(parsed))))
        T.eq(tonumber(file.header.eventrate), 3, "a drawn mod's header carries it")
        T.ok(Events.setRate(0), "below 1")
        T.eq(Events.rate(), 1, "is 1")
        T.eq(parsed.playable.eventrate, nil, "1 isn't kept")
        T.ok(not MGE.Atmo.bundledText(FileHandler.modText(parsed)):find("eventrate", 1, true), "nor written")
    end)
    get_obj_flag = savedFlag
    MGE.Atmo.state = savedState
    if not ok then error(err, 0) end
end)

T.test("events (MGE): replay growth: a line per moved object and per dynamic, each updating frame", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    ModData.parsed = parsed
    ModData.jointIds = {}
    local names = { "get_obj_pos", "get_obj_flag", "get_game_rules" }
    local saved = {}
    for _, name in ipairs(names) do saved[name] = rawget(_G, name) end
    local flags = { [0] = 8, [1] = 8, [5] = 0, [6] = 0 } -- two statics, two dynamics
    get_obj_pos = function(id) if flags[id] then return 0, 0, 0 end return nil end
    get_obj_flag = function(id) return flags[id] end
    get_game_rules = function() return { matchframes = "500" } end
    local ok, err = pcall(function()
        T.eq(Events.replayGrowth(1), nil, "no ongoing actions")
        Events.setText(parsed.env_obj[1], "enter any box 0 0 1 2 2 2 chase near 4")
        T.eq(Events.replayGrowth(1), 500 * 3 * Events.REPLAY_LINE, "the chaser and two dynamics, every frame")
        T.eq(Events.replayGrowth(4), 125 * 3 * Events.REPLAY_LINE, "every 4th")
    end)
    for _, name in ipairs(names) do rawset(_G, name, saved[name]) end
    if not ok then error(err, 0) end
end)

T.test("events (MGE): kinds an object takes", function()
    local parsed = FileHandler.parseLines(splitLines(MOD .. "env_obj 3\n    shape box\n    flag 0\n"))
    ModData.parsed = parsed
    ModData.jointIds = { [2] = true }
    local savedFlag = get_obj_flag
    get_obj_flag = function() return 8 end
    local ok, err = pcall(function()
        T.eq(table.concat(Events.kindsFor(parsed.env_obj[1]), " "), "pos move rot sides chase face orbit bob", "static")
        T.eq(table.concat(Events.kindsFor(parsed.env_obj[3]), " "),
            "pos move rot sides vel spin chase face orbit bob shoot", "dynamic: shots too")
        T.eq(table.concat(Events.kindsFor(parsed.env_obj[2]), " "), "", "static and joint-linked: nothing")
    end)
    get_obj_flag = savedFlag
    ModData.jointIds = {}
    if not ok then error(err, 0) end
end)
