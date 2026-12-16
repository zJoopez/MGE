-- atmoplay/format.lua: header, pool objects, atmo lines, the drawn part of the atmo
local T = ...
local Format = ATMOPLAY.Format

T.test("header line round trip", function()
    local line = Format.headerLine({ rule = 1, radius = 4 })
    T.eq(line, "#atmoplay v2 rule=1 radius=4", "written")
    local h = Format.parseHeader(line)
    T.eq(h.version, 2, "version")
    T.eq(h.rule, 1, "rule")
    T.eq(h.radius, 4, "radius")
    T.eq(Format.parseHeader("#atmoplay v1 radius=2.5").radius, 2.5, "fractional radius")
    T.eq(Format.parseHeader(Format.POOL_MARKER), nil, "the pool marker isn't a header")
    T.eq(Format.parseHeader(Format.NOTE), nil, "the note isn't a header")
    T.eq(Format.parseHeader("env_obj 1"), nil, "an object isn't a header")
end)

T.test("reads pool objects, header and atmo of a playable mod", function()
    local file = Format.read(T.lines([[
#atmoplay note: something
gamerule
    matchframes 500
env_obj 1
    shape box
    flag 0
env_obj 49
   #atmoplay pool
   shape sphere
   flag 8
env_obj 50
   shape cylinder
   friction 10000
   #atmoplay pool
player 0
#atmoplay v2 rule=1 radius=4
#@ shader dark
#@ env_obj a
#@    shape box
#@
#@ env_obj b]]))
    T.eq(file.header and file.header.radius, 4, "header found")
    T.eq(#file.pool, 2, "two pool objects (env_obj 1 has no marker)")
    T.eq(file.pool[1].id, 49, "first pool id")
    T.eq(file.pool[1].shape, "sphere", "first pool shape")
    T.eq(file.pool[1].friction, nil, "no friction line")
    T.eq(file.pool[2].id, 50, "marker after the props still counts")
    T.eq(file.pool[2].friction, "10000", "friction as written")
    T.eq(#file.atmo, 5, "atmo lines")
    T.eq(file.atmo[1], "shader dark", "prefix removed")
    T.eq(file.atmo[3], "   shape box", "indentation after the prefix kept")
    T.eq(file.atmo[4], "", "an empty atmo line")
end)

T.test("a mod without header isn't playable", function()
    local file = Format.read(T.lines("env_obj 1\n    shape box\n#@ env_obj stray"))
    T.eq(file.header, nil, "no header")
    T.eq(#file.atmo, 0, "#@ lines before a header aren't atmo")
end)


T.test("mod paths: under data/mod, found by find_mod, or a full path (a mod opened from outside the game)", function()
    local folder = "../data/mod/"
    local full = "C:\\Users\\me\\Downloads\\duel.tbm"
    T.ok(Format.isFullPath(full) and Format.isFullPath("d:/mods/x.tbm"), "drive paths are full")
    T.ok(not Format.isFullPath("modmaker/x.tbm") and not Format.isFullPath("x.tbm") and not Format.isFullPath(nil),
        "names under data/mod aren't")
    T.eq(Format.modFile("modmaker/x.tbm", folder), "../data/mod/modmaker/x.tbm", "under data/mod")
    T.eq(Format.modFile(full, folder), "../" .. full, "a full path from the root")

    local exists = { ["../data/mod/modmaker/x.tbm"] = true, ["../" .. full] = true }
    local realExists, realFind = Files.Exists, find_mod
    Files.Exists = function(path) return exists[path] == true end
    find_mod = function(name) return name == "y.tbm" and "sub/y.tbm" or nil end
    local ok, err = pcall(function()
        T.eq(Format.resolveModPath("modmaker/x.tbm", folder), "modmaker/x.tbm", "a file at the path")
        T.eq(Format.resolveModPath("y.tbm", folder), "sub/y.tbm", "find_mod's")
        T.eq(Format.resolveModPath(full, folder), full, "a full path that exists")
        T.eq(Format.resolveModPath("E:\\gone.tbm", folder), nil, "a full path that doesn't: no find_mod guess")
        T.eq(Format.resolveModPath("classic", folder), nil, "built-in classic")
        -- an update that makes io.open throw on full paths: not found, loading goes on
        Files.Exists = function(path)
            if path == "../" .. full then error("invalid access") end
            return exists[path] == true
        end
        T.eq(Format.resolveModPath(full, folder), nil, "a full path whose open throws: not found")
        T.eq(Format.resolveModPath("modmaker/x.tbm", folder), "modmaker/x.tbm", "other mods still found")
    end)
    Files.Exists, find_mod = realExists, realFind
    assert(ok, err)
end)

T.test("a file reader opens the file for each read; Format.batch keeps it open, also through an error", function()
    local text = "0123456789abcdef"
    local realOpen, opened, holding = io.open, 0, 0
    io.open = function(path)
        if path ~= "data/mod/f.tbm" then return nil end
        opened, holding = opened + 1, holding + 1
        local at = 0
        return {
            seek = function(_, whence, offset)
                at = whence == "end" and #text or offset
                return at
            end,
            read = function(_, n)
                local out = text:sub(at + 1, at + n)
                at = at + #out
                return out
            end,
            close = function() holding = holding - 1 end,
        }
    end
    local ok, err = pcall(function()
        local read, size = Format.fileReader("data/mod/f.tbm")
        T.eq(size, 16)
        opened = 0
        T.eq(read(3, 4) .. read(11, 2), "2345ab")
        T.eq(opened, 2, "an open a read")
        opened = 0
        local a, b = Format.batch(read, function()
            return read(1, 2), Format.batch(read, function() return read(15, 9) end)
        end)
        T.eq(a .. " " .. b, "01 ef")
        T.eq(opened .. " " .. holding, "1 0", "one open for the batch, nested too; closed after")
        T.ok(not pcall(Format.batch, read, function()
            read(1, 1)
            error("x")
        end), "the error goes on")
        T.eq(holding, 0, "closed after an error")
        T.eq(read(16, 1), "f", "reads open it again")
        T.eq(Format.batch((Format.reader("xyz")), function() return "text" end), "text", "a text reader: fn runs")
    end)
    io.open = realOpen
    assert(ok, err)
end)

T.test("the mod's own objects (not Atmo Play's) with their visible lines", function()
    local file = Format.read(T.lines([[
env_obj 1
    shape box
env_obj 2
    visible 0
env_obj 3
    use_model 1
env_obj 49
   #atmoplay pool
   shape sphere
#atmoplay v1 rule=1 radius=4]]))
    T.eq(#file.own, 3, "own: the unmarked ones")
    T.eq(file.own[1].id, 1, "in file order")
    T.eq(file.own[2].visible, "0", "visible line kept")
    T.eq(file.own[3].id, 3, "a model too: the game draws it")
end)

T.test("pooled mod objects: marked blocks read with their lines, kept by split without the marker", function()
    local lines = {
        "env_obj 3", "    " .. Format.REAL_MARKER, "    shape box", "    pos 1 2 3", "    color 3 0.5 0.5 2",
        "    flag 8", "    visible 0",
        "env_obj 4", "    shape box", "    pos 0 0 0",
        "", Format.headerLine({ rule = 1, radius = 4 }), "#@ env_obj wall", "#@    pos 0 0 0",
    }
    local file = Format.read(lines)
    T.eq(#file.real, 1, "one marked object")
    T.eq(file.real[1].id, 3, "its id")
    T.eq(file.real[1].props.pos, "1 2 3", "its lines")
    T.eq(file.real[1].visible, "0", "its visible line")
    T.eq(#file.own, 1, "the game draws only the other one")
    T.eq(file.own[1].id, 4, "4")
    local split = Format.split(lines)
    T.eq(#split.pool, 0, "not a pool block")
    T.ok(T.find(split.lines, "env_obj 3") ~= nil, "the block kept")
    T.eq(T.find(split.lines, "    " .. Format.REAL_MARKER), nil, "without its marker")
    T.ok(T.find(split.lines, "    flag 8") ~= nil, "with its lines")
    local copies = Format.copyEntities(file.real)
    T.eq(copies[1].name, Format.COPY_PREFIX .. "3", "a name no atmo entity has")
    T.eq(copies[1].props.color, "2 0.5 0.5 1", "colors clamped as an atmo reads them")
    T.eq(file.real[1].props.color, "3 0.5 0.5 2", "the file's object unchanged")
end)

T.test("draw-only: a header without a rule", function()
    T.ok(Format.isDrawOnly(Format.parseHeader(Format.headerLine({}))), "no rule")
    T.eq(Format.headerLine({}), "#atmoplay v2 mode=draw", "mode=draw for released Atmo Play")
    T.ok(Format.isDrawOnly(Format.parseHeader("#atmoplay v1 mode=draw")), "an older drawn mod's header")
    T.ok(not Format.isDrawOnly(Format.parseHeader(Format.headerLine({ rule = 1, radius = 4 }))), "with a rule: pools")
end)

T.test("v1 playable mods: collide lines that play the same", function()
    local atmo = {
        "shader A Day", "",
        "env_obj wall", "   shape box", "   flag 8", "",                         -- static: was solid
        "env_obj crate", "   shape box", "   flag 0", "   prop_collide 1 0 1", "", -- prop: player, atmo
        "env_obj ball", "   flag 0", "   prop_collide 0 0 0",                     -- prop: never real
        "env_obj old", "   flag 0", "   prop_real 0",                            -- older keys: hits on
        "env_obj plain", "   flag 0",                                            -- no line: all on
        "env_obj set", "   flag 0", "   collide 0 1", "   prop_collide 1 1 1",     -- has collide: kept as is
        "env_obj bare",
    }
    local out = Format.upgradeAtmo(Format.parseHeader("#atmoplay v1 rule=1 radius=4"), atmo)
    local function block(name)
        local lines, inside = {}, false
        for _, line in ipairs(out) do
            if line:match("^env_obj ") then inside = line == "env_obj " .. name
            elseif inside and line ~= "" then lines[#lines + 1] = line end
        end
        return table.concat(lines, "|")
    end
    T.eq(block("wall"), "   shape box|   flag 8|   collide 1 1", "static solid, indent kept")
    T.eq(block("crate"), "   shape box|   flag 0|   collide 1 1", "Dynamic or Atmo -> Objects")
    T.eq(block("ball"), "   flag 0|   collide 0 0", "all off")
    T.eq(block("old"), "   flag 0|   collide 0 1", "prop_real off, hits on")
    T.eq(block("plain"), "   flag 0|   collide 1 1", "missing: on")
    T.eq(block("set"), "   flag 0|   collide 0 1|   prop_collide 1 1 1", "an existing collide wins")
    T.eq(block("bare"), "    collide 1 1", "no flag: static")
    T.eq(out[1], "shader A Day", "other lines kept")
    T.eq(out[2], "", "blank kept")
    T.eq(#Format.upgradeAtmo(Format.parseHeader(Format.headerLine({ rule = 1 })), atmo), #atmo, "v2: unchanged")
    T.eq(#Format.upgradeAtmo(Format.parseHeader("#atmoplay v1 mode=draw"), atmo), #atmo, "v1 drawn: unchanged")
end)

T.test("v1 playable mods: read and split upgrade the atmo", function()
    local lines = { "env_obj 1", "    shape box", "#atmoplay v1 rule=1 radius=4", "#@ env_obj a", "#@    flag 8" }
    T.eq(Format.read(lines).atmo[3], "   collide 1 1", "Atmo Play")
    T.eq(Format.split(lines).atmo[3], "   collide 1 1", "MGE")
end)
