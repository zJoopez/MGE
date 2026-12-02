-- utils/file_handler.lua: number formatting, mod parsing and writing back
local T = ...
local FileHandler = MGE.FileHandler

T.test("formatNumber", function()
    T.eq(FileHandler.formatNumber(1), "1", "integer")
    T.eq(FileHandler.formatNumber(1.5), "1.5", "trailing zeros dropped")
    T.eq(FileHandler.formatNumber(0.0001), "0.0001", "small sides kept")
    T.eq(FileHandler.formatNumber(-0.00000000001), "0", "negative zero")
    T.eq(FileHandler.formatNumber(1e-12), "0", "below the decimals")
    T.ok(not FileHandler.formatNumber(123456789.25):find("e"), "never an exponent")
    T.eq(FileHandler.formatNumbers(1, 2.5, -3), "1 2.5 -3", "formatNumbers")
end)

local MOD = table.concat({
    "#comment at the top",
    "gamerule",
    "    matchframes 500",
    "",
    "env_obj 1",
    "    shape box",
    "    pos 1 2 3",
    "    # a note kept in place",
    "    sides 0.5 0.5 0.5",
    "    flag 1",
    "env_obj 2",
    "    shape sphere",
    "    pos 4 5 6",
    "    pos 7 8 9",
    "    #mge_frame 1 0 0 0 1 0 0 0 1",
    "env_obj_joint 1 1 2",
    "    pos 2 2 2",
    "player 0",
    "    body head",
    "",
}, "\n")

T.test("ParseMod", function()
    T.files["mod.tbm"] = MOD
    local p = FileHandler.ParseMod("mod.tbm")
    T.eq(#p.env_obj, 2, "objects")
    T.eq(#p.env_obj_joint, 1, "joints")
    T.eq(p.ignores[1], "#comment at the top", "header kept")
    T.eq(#p.ignores, 4, "lines before the first object, blank line included")
    T.eq(p.trailer[1], "player 0", "player section after the objects")
    T.eq(#p.trailer, 2, "trailing blank line trimmed")

    local a, b = p.env_obj[1], p.env_obj[2]
    T.eq(a.id, 1, "id")
    T.eq(a.props.pos, "1 2 3", "pos")
    T.eq(a.props.sides, "0.5 0.5 0.5", "sides")
    T.eq(a.lines[3].raw, "# a note kept in place", "comment kept between props")
    T.eq(b.props.pos, "7 8 9", "duplicate key: the later value wins")
    local posLines = 0
    for _, line in ipairs(b.lines) do
        if line.key == "pos" then posLines = posLines + 1 end
        T.ok(not (line.raw or ""):find("#mge_frame"), "old frame tag dropped")
    end
    T.eq(posLines, 1, "duplicate key written once")

    local j = p.env_obj_joint[1]
    T.eq(j.id, 1, "joint id")
    T.eq(j.obj1, 1, "joint obj1")
    T.eq(j.obj2, 2, "joint obj2")
end)

T.test("ParseMod missing file", function()
    local p = FileHandler.ParseMod("nope.tbm")
    T.eq(#p.env_obj, 0, "no objects")
    T.ok(p.ignores and p.trailer, "lists still there")
end)

T.test("modText round trip", function()
    T.files["mod.tbm"] = MOD
    local text = FileHandler.modText(FileHandler.ParseMod("mod.tbm"))
    T.ok(text:find("env_obj 1\n   shape box\n   pos 1 2 3\n   # a note kept in place\n", 1, true),
        "props in original order, comment in place")
    T.ok(text:find("env_obj_joint 1 1 2", 1, true), "joint header")
    T.ok(text:find("player 0", 1, true) > text:find("env_obj_joint", 1, true), "trailer after the objects")
    T.files["again.tbm"] = text
    T.eq(FileHandler.modText(FileHandler.ParseMod("again.tbm")), text, "a second round changes nothing")
end)

T.test("the #! line: first in every mod written, never twice", function()
    T.eq(FileHandler.modText({ ignores = { "version 15" }, env_obj = {}, env_obj_joint = {} }),
        "#!/usr/bin/toribash\nversion 15", "added when missing")
    T.eq(FileHandler.modText({ ignores = { "version 15", "#!/usr/bin/toribash " }, env_obj = {}, env_obj_joint = {} }),
        "#!/usr/bin/toribash\nversion 15", "one moved first, not two")
    T.eq(FileHandler.withNote("#!/usr/bin/toribash\nversion 15", "#n"), "#!/usr/bin/toribash\n#n\nversion 15",
        "a note after it")
    T.eq(FileHandler.withNote("version 15", "#n"), "#!/usr/bin/toribash\n#n\nversion 15", "added before a note")
end)

T.test("new props in key order", function()
    local obj = { kind = "env_obj", id = 3, lines = {}, props = { mass = "1", shape = "box", pos = "0 0 0", zzz = "x" } }
    local text = FileHandler.modText({ ignores = {}, env_obj = { obj }, env_obj_joint = {} })
    -- each object block ends with a blank line
    T.eq(text, "#!/usr/bin/toribash\nenv_obj 3\n   shape box\n   pos 0 0 0\n   mass 1\n   zzz x\n", "KEY_ORDER, then unknown keys")
end)

-- Shared player parts (fatkido.tbm: body/joint lines outside player sections, every player gets them):
-- read as every player's own section, written back shared while they're all the same, as full sections for
-- every player once they differ (FileHandler.splitSharedPlayers)
local SHARED = table.concat({
    "#!/usr/bin/toribash",
    "gamerule",
    "   matchframes 350",
    "",
    "# for all players",
    "",
    "   body chest",
    "      pos 1 0.9 2.2",
    "      sides 0.6 0.15 0.26",
    "",
    "   body head",
    "      sides 0.16 0 0",
    "",
}, "\n")

local function count(text, pattern)
    local n = 0
    for _ in text:gmatch(pattern) do n = n + 1 end
    return n
end

T.test("shared player parts: read per player, written back shared", function()
    T.files["fat.tbm"] = SHARED
    local p = FileHandler.ParseMod("fat.tbm")
    FileHandler.splitSharedPlayers(p, 2)
    T.ok(p.sharedPlayers, "remembered as shared")
    T.eq(FileHandler.getSharedPlayerLines(p), nil, "no shared lines left in the data")
    local zero, one = FileHandler.getPlayerLines(p, 0), FileHandler.getPlayerLines(p, 1)
    T.ok(zero and one, "both players have a section")
    T.eq(table.concat(zero, "|"), table.concat(one, "|"), "the same model")
    T.eq(#zero, 5, "both parts with their lines")
    local text = FileHandler.modText(p)
    T.eq(count(text, "player %d"), 0, "all the same: no player sections written")
    T.eq(count(text, "body chest"), 1, "the shared parts once")
    -- reading what was written gives the same again
    T.files["again.tbm"] = text
    local p2 = FileHandler.ParseMod("again.tbm")
    FileHandler.splitSharedPlayers(p2, 2)
    T.eq(FileHandler.modText(p2), text, "a second round changes nothing")
end)

T.test("shared player parts between objects, blank lines around them: the first save is already final", function()
    -- as crouchingtigerkatana.tbm: unindented parts after the objects, a blank line between each
    T.files["kat.tbm"] = table.concat({
        "env_obj 1", "shape box", "pos 0 0 1", "", "",
        "body stomach", "\tforce 0 5 1", "",
        "body breast", "\tforce 0 5 1", "",
        "env_obj 2", "shape box", "pos 1 0 1", "",
    }, "\n")
    local p = FileHandler.ParseMod("kat.tbm")
    FileHandler.splitSharedPlayers(p, 2)
    local first = FileHandler.modText(p)
    T.files["kat2.tbm"] = first
    local p2 = FileHandler.ParseMod("kat2.tbm")
    FileHandler.splitSharedPlayers(p2, 2)
    T.eq(FileHandler.modText(p2), first, "a second save writes the same")
    T.eq(count(first, "body stomach"), 1, "the parts once")
end)

T.test("shared player parts: one player changed, every player written in full", function()
    T.files["fat.tbm"] = SHARED
    local p = FileHandler.ParseMod("fat.tbm")
    FileHandler.splitSharedPlayers(p, 2)
    FileHandler.renumberPlayers(p, { [1] = false }) -- player 1 reset to the default body
    local text = FileHandler.modText(p)
    T.eq(count(text, "player 0"), 1, "player 0 written")
    T.eq(count(text, "player 1"), 0, "player 1 on the default body")
    T.eq(count(text, "body chest"), 1, "player 0's model in its section, nothing shared left")
    local p2 = FileHandler.ParseMod("fat.tbm")
    FileHandler.splitSharedPlayers(p2, 2)
    FileHandler.setPlayerLines(p2, 1, { "   body head", "      sides 0.3 0 0" })
    text = FileHandler.modText(p2)
    T.eq(count(text, "player 0"), 1, "differing models: player 0's section")
    T.eq(count(text, "player 1"), 1, "and player 1's")
    T.eq(count(text, "body chest"), 1, "player 0's full model (player 1's has no chest)")
end)

T.test("shared player parts: a player's own section wins for its parts", function()
    T.files["mixed.tbm"] = SHARED .. "\nplayer 1\n   body head\n      sides 0.5 0 0\n"
    local p = FileHandler.ParseMod("mixed.tbm")
    FileHandler.splitSharedPlayers(p, 2)
    local one = table.concat(FileHandler.getPlayerLines(p, 1), "|")
    T.ok(one:find("body chest", 1, true), "the shared chest")
    T.ok(one:find("sides 0.5 0 0", 1, true), "its own head")
    T.ok(not one:find("sides 0.16 0 0", 1, true), "not the shared head")
end)

T.test("player sections as written stay as they are", function()
    local text = "player 0\n   body head\n      sides 0.3 0 0\n\nplayer 1\n   body head\n      sides 0.3 0 0\n"
    T.files["own.tbm"] = text
    local p = FileHandler.ParseMod("own.tbm")
    FileHandler.splitSharedPlayers(p, 2)
    T.ok(not p.sharedPlayers, "no shared parts: nothing changes")
    T.eq(count(FileHandler.modText(p), "player %d"), 2, "the same models still in their own sections")
end)

T.test("ensureVersion: a mod without a version line gets the modmaker's", function()
    T.files["old.tbm"] = "#!/usr/bin/toribash\ngamerule\n   engageplayerpos 0\n"
    local p = FileHandler.ParseMod("old.tbm")
    T.ok(FileHandler.ensureVersion(p), "added")
    local lines = {}
    for line in (FileHandler.modText(p) .. "\n"):gmatch("([^\n]*)\n") do lines[#lines + 1] = line end
    T.eq(lines[1], "#!/usr/bin/toribash", "the #! line stays first")
    T.eq(lines[2], "version " .. FileHandler.MOD_VERSION, "version right after it")
    T.ok(not FileHandler.ensureVersion(p), "not added twice")
    T.files["plain.tbm"] = "gamerule\n   sumo 1\n"
    local q = FileHandler.ParseMod("plain.tbm")
    FileHandler.ensureVersion(q)
    T.ok(FileHandler.modText(q):match("^#!/usr/bin/toribash\nversion " .. FileHandler.MOD_VERSION .. "\n"),
        "no #! line: added, version after it")
    T.files["v12.tbm"] = "#!/usr/bin/toribash\nversion 12\ngamerule\n   sumo 1\n"
    local r = FileHandler.ParseMod("v12.tbm")
    T.ok(not FileHandler.ensureVersion(r), "a mod's own version is kept")
    T.eq(count(FileHandler.modText(r), "version"), 1, "one version line")
end)

T.test("model_name: one ../ from mod_assets/<mod name>/, whatever the mod's folder", function()
    local ModData = MGE.ModData
    T.eq(ModData.toModelName("Noki/PinTori"), "../Noki/PinTori", "as Bowling_Noki.tbm writes it")
    T.eq(ModData.fromModelName("../Noki/PinTori"), "Noki/PinTori", "read")
    T.eq(ModData.fromModelName("../../Noki/PinUke"), "Noki/PinUke", "older MGE's extra ../ skipped")
    T.eq(ModData.fromModelName("../../../events/sakura"), "events/sakura", "above mod_assets skipped")
    T.eq(ModData.fromModelName("env_obj1"), nil, "the mod's own folder: unknown")
    T.eq(ModData.fromModelName(""), nil, "empty")
end)

-- extra limbs (Toribash 5.78+, docs/extra-limbs-plan.md): `env_obj 0` marks them, it's never an object.
-- One fixture per layout seen in accepted uploads (data/mod/new/)
local LIMBS_GAME = table.concat({ -- the game's Mod Maker (magg-multiaxisv4, Run-The-Route v4)
    "#!/usr/bin/toribash",
    "version 15",
    "gamerule",
    "   matchframes 500",
    "env_obj 1",
    "   shape box",
    "   flag 8",
    "",
    "player 0",
    "   body head",
    "      sides 0.2 0 0",
    "   joint neck",
    "      connect neck_base head",
    "   # extra limbs (Toribash 5.78+); env_obj 0 makes older versions skip them",
    "   env_obj 0",
    "   body neck_base",
    "      sides 0.05 0.05 0.05",
    "   joint neck_turn",
    "      connect neck_base chest",
    "      radius 0.1",
    "   env_obj 0",
    "   friction 10000.000000",
    "   hardness 0.000000",
    "player 1",
    "   body head",
    "      sides 0.2 0 0",
    "   env_obj 0",
    "   body tail",
    "      sides 0.1 0.1 0.1",
    "   env_obj 0",
    "   friction 10000.000000",
    "   hardness 0.000000",
}, "\n")

local LIMBS_EACH = table.concat({ -- a marker before every part, closing one after the sections (jointupdate)
    "version 15",
    "player 0",
    "   env_obj 0",
    "   body jaw",
    "      shape cylinder",
    "   env_obj 0",
    "   joint jaw_joint",
    "      connect head jaw",
    "   env_obj 0",
    "   body head",
    "      #percentage 0.03",
    "      flag 16",
    "",
    "env_obj 0",
    "   friction 10000",
    "   hardness 0",
}, "\n")

local LIMBS_SHARED = table.concat({ -- no sections, unindented shared limbs after the marker (xl_tail)
    "# Extra limbs example",
    "env_obj 0",
    "",
    "body tail1",
    "shape box",
    "sides 0.08 0.16 0.08",
    "",
    "joint tail_base",
    "connect groin tail1",
    "radius 0.07",
}, "\n")

T.test("extra limbs: env_obj 0 is a marker, not an object", function()
    T.ok(FileHandler.isLimbMarker("   env_obj 0"), "indented")
    T.ok(FileHandler.isLimbMarker("env_obj 0"), "unindented")
    T.ok(not FileHandler.isLimbMarker("env_obj 10"), "a real object")
    T.ok(not FileHandler.isLimbMarker("   body env_obj"), "a part")
    for name, text in pairs({ game = LIMBS_GAME, each = LIMBS_EACH, shared = LIMBS_SHARED }) do
        T.files[name] = text
        local p = FileHandler.ParseMod(name)
        for _, obj in ipairs(p.env_obj) do T.ok(obj.id >= 1, name .. ": no id-0 object") end
        T.eq(#p.env_obj, name == "game" and 1 or 0, name .. ": only the real objects")
        local want = text:match("^#!/usr/bin/toribash\n") and text or "#!/usr/bin/toribash\n" .. text
        T.eq(FileHandler.modText(p), want, name .. ": written back as read (the #! line added)")
    end
end)

T.test("extra limbs: a player section holds its limbs, markers and the ground's values", function()
    T.files["game.tbm"] = LIMBS_GAME
    local p = FileHandler.ParseMod("game.tbm")
    local zero = FileHandler.getPlayerLines(p, 0)
    T.eq(zero[#zero], "   hardness 0.000000", "section ends after the closing marker's lines")
    local markers = 0
    for _, line in ipairs(zero) do if FileHandler.isLimbMarker(line) then markers = markers + 1 end end
    T.eq(markers, 2, "both markers")
    T.ok(table.concat(zero, "\n"):find("body neck_base", 1, true), "the extra body")
    T.eq(#FileHandler.getPlayerLines(p, 1), 8, "player 1 in full")
    T.eq(FileHandler.getSharedPlayerLines(p), nil, "nothing shared")

    T.files["each.tbm"] = LIMBS_EACH
    local q = FileHandler.ParseMod("each.tbm")
    local each = FileHandler.getPlayerLines(q, 0)
    T.eq(each[#each], "      flag 16", "an unindented marker ends the section")
    T.eq(FileHandler.getSharedPlayerLines(q), nil, "the closing marker isn't a shared part")
    FileHandler.splitSharedPlayers(q, 2)
    T.ok(not q.sharedPlayers, "so nothing is split")
end)

T.test("extra limbs: renumber, replace and split keep the markers", function()
    T.files["game.tbm"] = LIMBS_GAME
    local p = FileHandler.ParseMod("game.tbm")
    FileHandler.renumberPlayers(p, { [0] = false })
    local text = FileHandler.modText(p)
    T.eq(count(text, "env_obj 0"), 2, "player 0's markers gone with it, player 1's kept")
    T.eq(count(text, "player 1"), 1, "player 1 kept")

    p = FileHandler.ParseMod("game.tbm")
    FileHandler.setPlayerLines(p, 0, FileHandler.getPlayerLines(p, 0))
    T.eq(FileHandler.modText(p), LIMBS_GAME, "a section set to its own lines changes nothing")

    -- shared parts plus a player's own limbs: the own markers stay with them
    T.files["mixed.tbm"] = SHARED .. "\nplayer 1\n   body head\n   env_obj 0\n   body tail\n" ..
        "      sides 0.1 0.1 0.1\n   env_obj 0\n   friction 1\n"
    local m = FileHandler.ParseMod("mixed.tbm")
    FileHandler.splitSharedPlayers(m, 2)
    local one = table.concat(FileHandler.getPlayerLines(m, 1), "\n")
    T.eq(count(one, "env_obj 0"), 2, "own markers kept")
    T.ok(one:find("env_obj 0\n   friction 1$"), "the ground's value after the closing marker")
    T.ok(one:find("body chest", 1, true), "the shared chest")

    -- unindented shared limbs: every player gets them, the marker stays once before them
    T.files["shared.tbm"] = LIMBS_SHARED
    local s = FileHandler.ParseMod("shared.tbm")
    FileHandler.splitSharedPlayers(s, 2)
    T.ok(table.concat(FileHandler.getPlayerLines(s, 1), "\n"):find("connect groin tail1", 1, true), "split")
    local written = FileHandler.modText(s)
    T.eq(count(written, "env_obj 0"), 1, "one marker")
    T.ok(written:find("env_obj 0", 1, true) < written:find("body tail1", 1, true), "before the limbs")
    T.files["again.tbm"] = written
    local s2 = FileHandler.ParseMod("again.tbm")
    FileHandler.splitSharedPlayers(s2, 2)
    T.eq(FileHandler.modText(s2), written, "a second round changes nothing")
end)

T.test("isStatic: an object the game doesn't have reads as static, no error", function()
    local ModData, saved = MGE.ModData, get_obj_flag
    get_obj_flag = function() error("index out of range") end
    local ok, static = pcall(ModData.isStatic, { id = 3, props = {} }, true)
    T.ok(ok and static == true, "missing in the game: static")
    ok, static = pcall(ModData.isStatic, { id = 0, props = {} }, true)
    T.ok(ok and static == true, "id 0 never asks the game")
    get_obj_flag = function() return 0 end
    T.eq(ModData.isStatic({ id = 3, props = {} }, true), false, "the game's flag when it has the object")
    get_obj_flag = saved
end)
