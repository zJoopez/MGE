-- Named groups of objects for quick reselection (ui/groups_overlay.lua). Each member carries one
-- "#mge group <name>" comment line per group (FileHandler keeps it as a raw line; the game, its atmo loader and
-- Atmo Play skip it), so groups follow their objects through Reindex, Delete, undo and To atmo / To objects.
-- The Objects and Atmo lists each have their own. Copies join no group, except that copying a whole group
-- makes a new one of the copies (Groups.copyWhole)

---@class Groups
local Groups = {
    LINE = "#mge group",
    MAX_NAME = 32, -- characters a typed name keeps
}
MGE.Groups = Groups

---@param raw string?
---@return string? name nil: not a group line
function Groups.nameOf(raw)
    local name = raw and raw:match("^#mge group%s+(.-)%s*$")
    if name == "" then return nil end
    return name
end

---@param entry { key: string?, raw: string? }
---@return boolean
function Groups.isEntry(entry)
    return Groups.nameOf(entry.raw) ~= nil
end

---@param obj FileParserEnvObj
---@return string[] its groups, in line order
function Groups.of(obj)
    local names = {}
    for _, entry in ipairs(obj.lines or {}) do
        local name = Groups.nameOf(entry.raw)
        if name then names[#names + 1] = name end
    end
    return names
end

---@param obj FileParserEnvObj
---@param name string
---@return boolean
function Groups.has(obj, name)
    for _, entry in ipairs(obj.lines or {}) do
        if Groups.nameOf(entry.raw) == name then return true end
    end
    return false
end

---Gives obj.lines a new table (History shares the old one): other lines in place, then one line per name
---@param obj FileParserEnvObj
---@param names string[]
local function setNames(obj, names)
    local lines = {}
    for _, entry in ipairs(obj.lines or {}) do
        if not Groups.isEntry(entry) then lines[#lines + 1] = entry end
    end
    for _, name in ipairs(names) do lines[#lines + 1] = { raw = Groups.LINE .. " " .. name } end
    obj.lines = lines
end

---@class ObjectGroup
---@field name string
---@field members FileParserEnvObj[] in list order

---The groups among the objects, by exact name, sorted ignoring case
---@param objects FileParserEnvObj[]
---@return ObjectGroup[]
function Groups.list(objects)
    local byName, out = {}, {}
    for _, obj in ipairs(objects) do
        for _, name in ipairs(Groups.of(obj)) do
            local group = byName[name]
            if not group then
                group = { name = name, members = {} }
                byName[name], out[#out + 1] = group, group
            end
            -- a line written twice (hand edits) counts once
            if group.members[#group.members] ~= obj then group.members[#group.members + 1] = obj end
        end
    end
    table.sort(out, function(a, b)
        local la, lb = a.name:lower(), b.name:lower()
        if la ~= lb then return la < lb end
        return a.name < b.name
    end)
    return out
end

---@param objects FileParserEnvObj[]
---@param name string
---@return boolean
function Groups.exists(objects, name)
    for _, obj in ipairs(objects) do
        if Groups.has(obj, name) then return true end
    end
    return false
end

---Puts the objects in the group
---@param objects FileParserEnvObj[]
---@param name string
---@return integer added the ones that weren't in it
function Groups.add(objects, name)
    local added = 0
    for _, obj in ipairs(objects) do
        if not Groups.has(obj, name) then
            local names = Groups.of(obj)
            names[#names + 1] = name
            setNames(obj, names)
            added = added + 1
        end
    end
    return added
end

---Takes the objects out of the group (out of every one, the group gone)
---@param objects FileParserEnvObj[]
---@param name string
---@return integer removed
function Groups.remove(objects, name)
    local removed = 0
    for _, obj in ipairs(objects) do
        if Groups.has(obj, name) then
            local names = {}
            for _, n in ipairs(Groups.of(obj)) do
                if n ~= name then names[#names + 1] = n end
            end
            setNames(obj, names)
            removed = removed + 1
        end
    end
    return removed
end

---@param objects FileParserEnvObj[]
---@param from string
---@param to string
---@return integer renamed members (ones already in `to` just leave `from`)
function Groups.rename(objects, from, to)
    local renamed = 0
    if from == to then return 0 end
    for _, obj in ipairs(objects) do
        if Groups.has(obj, from) then
            local names, seen = {}, {}
            for _, n in ipairs(Groups.of(obj)) do
                if n == from then n = to end
                if not seen[n] then seen[n], names[#names + 1] = true, n end
            end
            setNames(obj, names)
            renamed = renamed + 1
        end
    end
    return renamed
end

---A copy joins no group
---@param obj FileParserEnvObj
function Groups.strip(obj)
    if #Groups.of(obj) > 0 then setNames(obj, {}) end
end

---base, or with the next free number ("Walls 2", a copy of "Walls 2": "Walls 3")
---@param objects FileParserEnvObj[]
---@param base string
---@param taken table<string, boolean>? names in use, when the caller has them
---@return string
function Groups.freeName(objects, base, taken)
    if not taken then
        taken = {}
        for _, group in ipairs(Groups.list(objects)) do taken[group.name] = true end
    end
    if not taken[base] then return base end
    local root, n = base:match("^(.-) (%d+)$")
    root, n = root or base, tonumber(n) or 1
    repeat n = n + 1 until not taken[root .. " " .. n]
    return root .. " " .. n
end

---After a duplicate (copies stripped): every group copied whole gets a new group of the copies
---@param sources FileParserEnvObj[]
---@param copies FileParserEnvObj[] copies[i] is the copy of sources[i]
---@param objects FileParserEnvObj[] the list both are in
---@return string[] names of the new groups
function Groups.copyWhole(sources, copies, objects)
    local copyOf = {}
    for i, source in ipairs(sources) do copyOf[source] = copies[i] end
    local made, groups, taken = {}, Groups.list(objects), {}
    for _, group in ipairs(groups) do taken[group.name] = true end
    for _, group in ipairs(groups) do
        local whole = true
        for _, obj in ipairs(group.members) do
            if not copyOf[obj] then
                whole = false
                break
            end
        end
        if whole then
            local name = Groups.freeName(objects, group.name, taken)
            taken[name] = true
            for _, obj in ipairs(group.members) do Groups.add({ copyOf[obj] }, name) end
            made[#made + 1] = name
        end
    end
    return made
end

---A typed name as a group's: one line, spaces trimmed and joined, at most MAX_NAME characters
---@param text string?
---@return string "" when nothing is left
function Groups.clean(text)
    local name = (tostring(text or ""):gsub("%c", " "))
    name = (name:gsub("%s+", " ")):match("^%s*(.-)%s*$")
    local len = utf8 and utf8.len(name)
    if len and len > Groups.MAX_NAME then
        name = (utf8.sub(name, 1, Groups.MAX_NAME):gsub("%s+$", ""))
    end
    return name
end

return Groups
