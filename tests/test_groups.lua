-- utils/groups.lua: named groups as "#mge group" comment lines on their members, kept through the mod file and
-- the atmo text, skipped by Atmo Play; group edits need no reload on undo; copies of a whole group get a new one
local T = ...
local FileHandler = MGE.FileHandler
local Groups = MGE.Groups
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
    pos 1 0 0
    #mge group Walls
env_obj 2
    shape box
    pos 2 0 0
    #mge group Walls
    #mge group doors
env_obj 3
    shape box
    pos 3 0 0
]]

local function names(group) return group.name .. ":" .. #group.members end

T.test("groups: read from the lines, listed by name, added, removed, renamed; lines tables replaced", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    local a, b, c = parsed.env_obj[1], parsed.env_obj[2], parsed.env_obj[3]
    T.eq(table.concat(Groups.of(b), ","), "Walls,doors", "b's groups in line order")
    local list = Groups.list(parsed.env_obj)
    T.eq(names(list[1]) .. " " .. names(list[2]), "doors:1 Walls:2", "listed by name, case ignored")
    T.ok(Groups.exists(parsed.env_obj, "Walls") and not Groups.exists(parsed.env_obj, "walls"), "names are exact")

    local before = c.lines
    T.eq(Groups.add({ a, c }, "Walls"), 1, "only c was out of it")
    T.ok(c.lines ~= before, "a new lines table (undo shares the old one)")
    T.eq(c.lines[#c.lines].raw, "#mge group Walls", "the line at the end")
    T.eq(c.props.pos, "3 0 0", "props untouched")

    T.eq(Groups.remove({ b, c }, "Walls"), 2, "removed")
    T.eq(table.concat(Groups.of(b), ","), "doors", "b keeps its other group")
    T.eq(#Groups.of(c), 0, "c in none")

    Groups.add({ b }, "Walls")
    T.eq(Groups.rename(parsed.env_obj, "doors", "Walls"), 1, "renamed into a group b is in")
    T.eq(table.concat(Groups.of(b), ","), "Walls", "merged: once")
    T.eq(Groups.rename(parsed.env_obj, "Walls", "Side"), 2, "a and b")
    T.eq(names(Groups.list(parsed.env_obj)[1]), "Side:2", "one group left")

    Groups.strip(a)
    T.eq(#Groups.of(a), 0, "a copy joins no group")
    T.eq(Groups.nameOf("#mge group   "), nil, "a line without a name isn't one")
    T.eq(Groups.nameOf("#mge groups x"), nil, "nor another word")
    b.lines = { { raw = "#mge group Twice" }, { raw = "#mge group Twice" } }
    local twice = Groups.list({ b })
    T.eq(#twice == 1 and #twice[1].members, 1, "a line written twice: one member")
end)

T.test("groups: typed names cleaned; free names count up", function()
    T.eq(Groups.clean("  Big \t walls \n "), "Big walls", "trimmed, one line, single spaces")
    T.eq(#Groups.clean(string.rep("x", 50)), Groups.MAX_NAME, "cut to the limit")
    T.eq(Groups.clean(nil), "", "nothing typed")
    local parsed = FileHandler.parseLines(splitLines(MOD))
    T.eq(Groups.freeName(parsed.env_obj, "Roof"), "Roof", "free as it is")
    T.eq(Groups.freeName(parsed.env_obj, "Walls"), "Walls 2", "taken: numbered")
    Groups.add({ parsed.env_obj[3] }, "Walls 2")
    T.eq(Groups.freeName(parsed.env_obj, "Walls 2"), "Walls 3", "a numbered one counts on")
end)

T.test("groups: copies of a whole group make a new group, partial copies none", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    local list = parsed.env_obj
    local a, b = list[1], list[2]
    -- duplicate a and b: Walls is copied whole, doors (only b) too, nothing else
    local copies = {}
    for i, obj in ipairs({ a, b }) do
        local copy = MGE.ModData.copy(obj)
        copy.id = 10 + i
        Groups.strip(copy)
        list[#list + 1], copies[i] = copy, copy
    end
    local made = Groups.copyWhole({ a, b }, copies, list)
    T.eq(table.concat(made, ","), "doors 2,Walls 2", "both copied whole")
    T.eq(table.concat(Groups.of(copies[2]), ","), "doors 2,Walls 2", "b's copy in both new ones")
    T.eq(table.concat(Groups.of(b), ","), "Walls,doors", "the originals keep theirs")

    -- only a: Walls isn't whole
    local copy = MGE.ModData.copy(a)
    Groups.strip(copy)
    list[#list + 1] = copy
    T.eq(#Groups.copyWhole({ a }, { copy }, list), 0, "a part of a group: no new group")
    T.eq(#Groups.of(copy), 0, "the copy in none")
end)

T.test("groups: the line survives the mod text and the atmo text; Atmo Play skips it", function()
    local parsed = FileHandler.parseLines(splitLines(MOD))
    local text = FileHandler.modText(parsed)
    T.ok(text:find("\n   #mge group doors", 1, true) ~= nil, "written in its object")
    local again = FileHandler.parseLines(splitLines(text))
    T.eq(table.concat(Groups.of(again.env_obj[2]), ","), "Walls,doors", "read back")

    local read = Format.read(splitLines(text))
    T.eq(#read.own, 3, "Atmo Play: the mod's own objects")
    T.eq(read.own[2].pos, "2 0 0", "their lines read as before")

    local file = MGE.Atmo.parse(splitLines("env_obj lamp\n    shape sphere\n    pos 0 0 5\n    size 1 1 1\n"))
    local lamp = file.objects[1]
    Groups.add({ lamp }, "Lights")
    local atmoText = MGE.Atmo.text(file)
    T.ok(atmoText:find("#mge group Lights", 1, true) ~= nil, "written in the atmo object")
    T.eq(table.concat(Groups.of(MGE.Atmo.parse(splitLines(atmoText)).objects[1]), ","), "Lights", "read back")
end)

T.test("groups: undo of a group edit needs no reload (only MGE reads the lines)", function()
    local a, b = FileHandler.parseLines(splitLines(MOD)), FileHandler.parseLines(splitLines(MOD))
    T.ok(MGE.History.sameObjects(a, b), "the same")
    Groups.add({ b.env_obj[3] }, "Walls")
    Groups.remove({ b.env_obj[1] }, "Walls")
    T.ok(MGE.History.sameObjects(a, b), "groups changed: still the same for the game")
    b.env_obj[3].lines[#b.env_obj[3].lines + 1] = { raw = "#atmoplay events 0 move 1 0 0" }
    T.ok(not MGE.History.sameObjects(a, b), "another line still counts")
end)
