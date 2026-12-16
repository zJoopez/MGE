-- The Players list (docs/players-parts.md): a map of the classic tori seen from behind (its left on the left),
-- every body part a clickable shape (the Joints tab: the joints, bodies faint; bodies while its Link row picks),
-- and a player switch. The tab
-- decides what acts on what: Player
-- (whole players: switch, world clicks, keys, gizmo), Parts / Joints (parts and joints; Shift adds,
-- selections can span players). The map keeps the classic proportions whatever the mod's layout: a picker
-- (custom layouts like a car body overlap too much to click). A mod's extra limbs (5.78+) are a list of names
-- beside it (Joints tab: the extra joints). Mirror: edits also change the l_ / r_ twins

local PartList = {
    mirror = true, -- Mirror on the action bar (config.cfg: partsMirror)
}
MGE.PartList = PartList
do -- Config.apply ran before this module loaded
    local saved = MGE.Config and MGE.Config.values and MGE.Config.values.partsMirror
    if saved ~= nil then PartList.mirror = saved end
end

local Main = MGE.Main
local ModData = MGE.ModData
local BodyParts = MGE.BodyParts
local Widgets = MGE.Widgets

-- selection: Main.selectedParts["<player>:<body>"] / ["<player>:j:<joint>"] = true (body and joint names
-- overlap: chest, r_pecs, l_pecs); the map's player is Main.selectedPlayer
Main.selectedParts = Main.selectedParts or {}

---@param player integer
---@param name string lower case
---@param kind "body"|"joint"?
---@return string
local function key(player, name, kind)
    return player .. (kind == "joint" and ":j:" or ":") .. name
end

---@return boolean the Joints tab: the map, extras list, world clicks and Ctrl + A take joints
function PartList.jointTabs()
    return Main.activeTabs.players == "partsJoints"
end

-- the open group of the Parts and Joints pages, "" all closed (ui/editor_parts.lua)
PartList.openGroup = { parts = "transform", partsJoints = "place" }

---A group header clicked: opens it (closing the others), or closes the open one
---@param tab "parts"|"partsJoints"
---@param id string
function PartList.toggleGroup(tab, id)
    PartList.openGroup[tab] = PartList.openGroup[tab] ~= id and id or ""
    if PartList.linkPick then
        PartList.linkPick = nil
        Main.updateWindow() -- the map goes back to joints
    else
        MGE.EditorRows.refreshBlocks({ tab })
    end
end

---Sort key: the game's index, extra limbs after the classic parts
---@param player integer
---@param kind string
---@param name string
---@return integer
local function partId(player, kind, name)
    local ids = kind == "joint" and JOINTS or BODYPARTS
    local id = ids and ids[name:upper()]
    if not id and MGE.Players then id = MGE.Players.partId(player, kind --[[@as "body"|"joint"]], name) end
    return id or 999
end


---@class SelectedPart
---@field player integer
---@field name string lower case
---@field kind "body"|"joint"

---Selected parts by player, bodies then joints, by id
---@param kind "body"|"joint"? only these
---@return SelectedPart[]
function PartList.selected(kind)
    local list = {}
    local count = Main.getPlayerCount()
    for k in pairs(Main.selectedParts) do
        local player, name = k:match("^(%d+):(.+)$")
        local joint = name and name:match("^j:(.+)$") -- a body's name may start with j too
        local partKind = joint and "joint" or "body"
        name, player = joint or name, tonumber(player)
        if player and player < count and (not kind or kind == partKind) then
            list[#list + 1] = { player = player, name = name, kind = partKind }
        end
    end
    table.sort(list, function(a, b)
        if a.player ~= b.player then return a.player < b.player end
        if a.kind ~= b.kind then return a.kind == "body" end
        local ia, ib = partId(a.player, a.kind, a.name), partId(b.player, b.kind, b.name)
        if ia ~= ib then return ia < ib end
        return a.name < b.name
    end)
    return list
end

---Selected names per player
---@param kind "body"|"joint"? default body
---@return table<integer, string[]>
function PartList.byPlayer(kind)
    local out = {}
    for _, part in ipairs(PartList.selected(kind or "body")) do
        out[part.player] = out[part.player] or {}
        table.insert(out[part.player], part.name)
    end
    return out
end

---Like a click on an object: only this part (clicking the only selected one deselects it); Shift toggles it
---@param player integer
---@param name string
---@param additive boolean?
---@param kind "body"|"joint"? default body
---@param keepList boolean? the list stays (the extras list follows the selection itself and keeps its scroll)
function PartList.select(player, name, additive, kind, keepList)
    name = name:lower()
    local k = key(player, name, kind)
    if additive then
        Main.selectedParts[k] = not Main.selectedParts[k] or nil
    else
        local only = Main.selectedParts[k] == true
        for other in pairs(Main.selectedParts) do
            if other ~= k then only = false end
        end
        Main.selectedParts = only and {} or { [k] = true }
    end
    local switched = Main.selectedPlayer ~= player
    Main.selectedPlayer = player
    if keepList and not switched then Main.onSelectionChanged() else Main.updateWindow() end
    if Main.selectedParts[k] then
        PartList.follow()
    elseif switched then
        MGE.Camera.followPlayer({ player })
    end
end

---Points the camera at the selected parts and joints (camera follow on), keeping the zoom. Call when something
---got selected
function PartList.follow()
    local Camera, Players = MGE.Camera, MGE.Players
    if not Camera or not Camera.followMoves or not Players then return end
    local points, exists = {}, {}
    for _, part in ipairs(PartList.selected()) do
        if exists[part.player] == nil then exists[part.player] = Players.exists(part.player) end
        if exists[part.player] then
            local id = Players.partId(part.player, part.kind, part.name) -- extra limbs too
            if part.kind == "joint" then
                local x, y, z
                if id then x, y, z = get_joint_pos(part.player, id) end
                if x then points[#points + 1] = { x, y, z } end
            else
                local b = id and get_body_info(part.player, id)
                if b then points[#points + 1] = { b.pos.x, b.pos.y, b.pos.z } end
            end
        end
    end
    if #points == 0 then return end
    local c = { 0, 0, 0 }
    for _, p in ipairs(points) do c = { c[1] + p[1] / #points, c[2] + p[2] / #points, c[3] + p[3] / #points } end
    local radius = 0
    for _, p in ipairs(points) do
        radius = math.max(radius, math.sqrt((p[1] - c[1]) ^ 2 + (p[2] - c[2]) ^ 2 + (p[3] - c[3]) ^ 2))
    end
    Camera.focusOn(c, radius + 0.3) -- a part's own size
end

---Adds parts to the selection (box select). The map keeps its player when one of them is on it
---@param parts SelectedPart[]
function PartList.add(parts)
    local onShown = false
    for _, part in ipairs(parts) do
        Main.selectedParts[key(part.player, part.name, part.kind)] = true
        if part.player == Main.selectedPlayer then onShown = true end
    end
    if parts[1] and not onShown then Main.selectedPlayer = parts[1].player end
    Main.updateWindow()
    if parts[1] then PartList.follow() end
end

---Ctrl + A: all of the shown player's bodies (on the Joints tab: joints), extra limbs too, or none when all
---are selected
function PartList.toggleSelectAll()
    local kind = PartList.jointTabs() and "joint" or "body"
    local player, all = Main.selectedPlayer, true
    local names = {}
    for name in pairs(kind == "joint" and BodyParts.DEFAULTS.joint or BodyParts.DEFAULTS.body) do names[name] = true end
    local Players = MGE.Players
    if Players and Players.exists(player) then
        for _, part in ipairs(Players.parts(player, kind)) do names[part.name] = true end
    end
    for name in pairs(names) do
        if not Main.selectedParts[key(player, name, kind)] then all = false break end
    end
    for name in pairs(names) do Main.selectedParts[key(player, name, kind)] = (not all) or nil end
    Main.updateWindow()
    if not all then PartList.follow() end
end

---@param player integer
function PartList.showPlayer(player)
    if Main.selectedPlayer == player then return end
    Main.selectedPlayer = player
    Main.updateWindow()
    MGE.Camera.followPlayer({ player })
end

---@param R number[][]
---@return boolean the frame turns the fighter (a head edit then moves its body, see PartList.edit)
local function isTurned(R)
    for i = 1, 3 do
        for j = 1, 3 do
            if math.abs(R[i][j] - (i == j and 1 or 0)) > 1e-6 then return true end
        end
    end
    return false
end

---Applies an edit to every player with selected parts (Mirror: mirrorX set, the twins get it mirrored), one
---undo step and a reload
---@param apply fun(section: BodySection, player: integer, bodies: string[], mirrorX: number?, joints: string[])
---@param classicOnly string? extra limbs left out, this said in chat (Reset: they have no default)
function PartList.edit(apply, classicOnly)
    local bodies, joints = PartList.byPlayer("body"), PartList.byPlayer("joint")
    local skipped = 0
    if classicOnly then
        for kind, byPlayer in pairs({ body = bodies, joint = joints }) do
            for player, names in pairs(byPlayer) do
                local kept = {}
                for _, name in ipairs(names) do
                    if BodyParts.isClassic(kind, name) then kept[#kept + 1] = name else skipped = skipped + 1 end
                end
                byPlayer[player] = #kept > 0 and kept or nil
            end
        end
    end
    if skipped > 0 then MGE.say(classicOnly .. " (" .. skipped .. ")") end
    local players = {}
    for p in pairs(bodies) do players[p] = true end
    for p in pairs(joints) do players[p] = true end
    if not next(players) then return end
    local parsed = ModData.parsed
    local Players, PartTarget = MGE.Players, MGE.PartTarget
    local maxMiss = PartTarget and PartTarget.MAX_MISS or 0.02
    local edited, targets = {}, nil
    for player in pairs(players) do
        local section = BodyParts.section(parsed, player)
        local headBefore = BodyParts.vector(section, "body", "head", "pos")
        local frame = Players and Players.exists and Players.exists(player) and BodyParts.measureFrame(player, section)
            or nil
        apply(section, player, bodies[player] or {}, PartList.mirror and BodyParts.mirrorX(section) or nil,
            joints[player] or {})
        edited[player] = section
        -- the game turns a fighter about its head (docs/players-parts.md): a head edit on a turned fighter moves
        -- its body too. Its groin is measured after the reload and the fighter moved back to where it belongs
        local headAfter = BodyParts.vector(section, "body", "head", "pos")
        if frame and frame.worst <= maxMiss and isTurned(frame.R) and headBefore and headAfter
            and (headBefore[1] ~= headAfter[1] or headBefore[2] ~= headAfter[2] or headBefore[3] ~= headAfter[3]) then
            targets = targets or {}
            targets[player] = BodyParts.toWorld(frame, BodyParts.placed(section, "groin") --[[@as number[] ]])
        end
    end
    local function write()
        for player, section in pairs(edited) do BodyParts.write(parsed, player, section) end
    end
    if targets and Players and Players.editKeepingPlace then
        Players.editKeepingPlace(write, targets) -- one undo step after the correction
        return
    end
    write()
    MGE.History.commit()
    MGE.apply()
end

---Players were renumbered (map[old] = new, false: deleted): part selections follow their player, and the
---parts' selection history is dropped (its steps hold the old numbers)
---@param map table<integer, integer|false>
function PartList.renumber(map)
    local parts = {}
    for k in pairs(Main.selectedParts) do
        local p, rest = k:match("^(%d+):(.+)$")
        local new = p and map[tonumber(p)]
        if new then parts[new .. ":" .. rest] = true end
    end
    Main.selectedParts = parts
    if MGE.SelectionHistory then MGE.SelectionHistory.resetLayer("parts") end
end

---Reset (the part tabs' bar): the selected parts and joints back to the default body (Mirror: their twins too),
---one undo step. Extra limbs have no default: removing their lines would remove the limb
function PartList.resetSelected()
    PartList.edit(function(section, _, bodies, mirrorX, joints)
        BodyParts.reset(section, bodies, joints, mirrorX ~= nil)
    end, "extra limbs have no default body to reset to: left as they are")
end

---Says the first problem of several (one chat line)
---@param problems string[]
local function sayProblems(problems)
    if #problems > 0 then MGE.say(problems[1] .. (#problems > 1 and (" (+" .. (#problems - 1) .. " more)") or "")) end
end

---+Limb (Ctrl + N on the part tabs): a new extra body and its joint on each selected body (Mirror: on the twin
---too, the pair sharing its number); the new bodies get selected. One undo step
function PartList.addLimbs()
    if not next(PartList.byPlayer("body")) then
        MGE.say("select the body parts to hang a limb on")
        return
    end
    local created, problems = {}, {}
    PartList.edit(function(section, player, bodies, mirrorX)
        local parents, seen = {}, {}
        for _, n in ipairs(bodies) do
            if not seen[n] then parents[#parents + 1], seen[n] = n, true end
        end
        if mirrorX then
            for _, n in ipairs(bodies) do
                local twin = BodyParts.mirrorTwin(n, section, "body")
                if twin and not seen[twin] then parents[#parents + 1], seen[twin] = twin, true end
            end
        end
        local pairN = {} -- "hand" -> N: l_hand's and r_hand's limbs share it
        for _, parent in ipairs(parents) do
            local rest = parent:match("^[lr]_(.+)$")
            local body, joint, n = BodyParts.limbNames(section, parent, rest and pairN[rest])
            if rest then pairN[rest] = pairN[rest] or n end
            local made, _, why = BodyParts.addLimb(section, parent, body, joint)
            if made then
                created[#created + 1] = { player = player, name = made }
            else
                problems[#problems + 1] = "P" .. player .. " " .. parent .. ": " .. tostring(why)
            end
        end
    end)
    sayProblems(problems)
    if #created == 0 then return end
    Main.selectedParts = {}
    for _, c in ipairs(created) do Main.selectedParts[key(c.player, c.name, "body")] = true end
    Main.updateWindow()
end

---Connect: a new extra joint between the two selected bodies of each fighter, the parent the one nearer the
---fighter. One undo step
function PartList.connectSelected()
    local any = false
    for _, names in pairs(PartList.byPlayer("body")) do
        if #names == 2 then any = true end
    end
    if not any then
        MGE.say("select two bodies of a fighter to connect (Shift adds)")
        return
    end
    local problems = {}
    PartList.edit(function(section, player, bodies)
        if #bodies ~= 2 then return end
        local joint, why = BodyParts.connect(section, bodies[1], bodies[2])
        if not joint then problems[#problems + 1] = "P" .. player .. ": " .. tostring(why) end
    end)
    sayProblems(problems)
end

---Cut off on the selected hands and feet (Mirror doesn't count: usually one is wanted), or put back when all of them
---are cut off. One undo step
function PartList.cutSelected()
    local state = PartList.cutState()
    if not state.any then
        MGE.say(state.why or "select a foot or a hand to cut off")
        return
    end
    local done, problems = {}, {}
    PartList.edit(function(section, player, bodies)
        for _, name in ipairs(bodies) do
            local ok, why
            if state.back then ok, why = BodyParts.putBack(section, name) else ok, why = BodyParts.cutOff(section, name) end
            if ok then
                done[#done + 1] = state.back and name or (name .. " is loose, " .. ok .. " took its place")
            else
                problems[#problems + 1] = "P" .. player .. ": " .. tostring(why)
            end
        end
    end)
    sayProblems(problems)
    if #done == 0 then return end
    MGE.say(table.concat(done, ", ") .. (state.back and " put back" or ": move it away from there"))
    Main.updateWindow()
end

local cutStateKey, cutState = nil, {}

---What the Cut off button would do: any: at least one selected part can be cut (or put back), back: every selected
---cuttable part is cut off already, why: the first refusal. Asked every frame: kept until the selection or data change
---@return { any: boolean, back: boolean, why: string? }
function PartList.cutState()
    local keys = { tostring(MGE.History.index), tostring(ModData.parsed) }
    for _, part in ipairs(PartList.selected()) do
        if part.kind == "body" then keys[#keys + 1] = key(part.player, part.name) end
    end
    local now = table.concat(keys, ",")
    if now == cutStateKey then return cutState end
    local cut, back, why = 0, 0, nil
    for player, names in pairs(PartList.byPlayer("body")) do
        local section = BodyParts.section(ModData.parsed, player)
        for _, name in ipairs(names) do
            local plan, refused = BodyParts.cutPlan(section, name)
            if not plan then why = why or refused elseif plan.copy then back = back + 1 else cut = cut + 1 end
        end
    end
    cutStateKey, cutState = now, { any = cut + back > 0, back = cut == 0 and back > 0, why = why }
    return cutState
end

---Delete (Del on the part tabs): the selected extra limbs, with what hangs only from them (a confirmation lists
---those first). Classic parts stay. One undo step
function PartList.deleteSelected()
    local bodies, joints = PartList.byPlayer("body"), PartList.byPlayer("joint")
    local players = {}
    for p in pairs(bodies) do players[p] = true end
    for p in pairs(joints) do players[p] = true end
    local plans, classic, more = {}, 0, {}
    for player in pairs(players) do
        local section = BodyParts.section(ModData.parsed, player)
        local eb, ej, asked = {}, {}, {}
        for kind, list in pairs({ body = bodies[player] or {}, joint = joints[player] or {} }) do
            for _, name in ipairs(list) do
                if BodyParts.isClassic(kind, name) then
                    classic = classic + 1
                else
                    table.insert(kind == "body" and eb or ej, name)
                    asked[kind .. ":" .. name] = true
                end
            end
        end
        if #eb + #ej > 0 then
            local plan, why = BodyParts.removePlan(section, eb, ej)
            if not plan then
                MGE.say("P" .. player .. ": " .. tostring(why))
                return
            end
            plans[player] = plan
            for kind, list in pairs({ body = plan.bodies, joint = plan.joints }) do
                for _, name in ipairs(list) do
                    if not asked[kind .. ":" .. name] then more[#more + 1] = "P" .. player .. " " .. name end
                end
            end
        end
    end
    if not next(plans) then
        MGE.say(classic > 0 and "classic parts can't be deleted (Reset puts them back)" or "select the extra limbs to delete")
        return
    end
    local function run()
        local count = 0
        PartList.edit(function(section, player)
            local plan = plans[player]
            if not plan then return end
            BodyParts.removeParts(section, plan)
            count = count + #plan.bodies + #plan.joints
            for _, n in ipairs(plan.bodies) do Main.selectedParts[key(player, n, "body")] = nil end
            for _, n in ipairs(plan.joints) do Main.selectedParts[key(player, n, "joint")] = nil end
        end)
        Main.updateWindow()
        MGE.say("deleted " .. count .. " extra part" .. (count == 1 and "" or "s") ..
            (classic > 0 and " (classic parts stay)" or ""))
    end
    if #more == 0 then return run() end
    table.sort(more)
    local shown = {}
    for i = 1, math.min(#more, 8) do shown[i] = more[i] end
    MGE.confirm("Also deleted, they hang only from what you selected:\n" .. table.concat(shown, ", ") ..
        (#more > 8 and (" +" .. (#more - 8) .. " more") or "") .. "\nDelete?", run)
end

---The extras list's pencil: renames an extra part (its connect mentions too)
---@param part SelectedPart
function PartList.renamePrompt(part)
    MGE.askName({
        title = "Rename P" .. part.player .. " " .. part.name,
        placeholder = "Name: letters, digits, _ and -",
        defaultName = part.name,
        sanitize = function(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""):lower()) end,
        validate = function(name)
            if name == part.name then return true end
            return BodyParts.checkName(BodyParts.section(ModData.parsed, part.player), name)
        end,
        onSave = function(name)
            if name == part.name then return true end
            Main.selectedParts = { [key(part.player, part.name, part.kind)] = true } -- only this part's fighter
            local renamed = false
            PartList.edit(function(section)
                local ok, why = BodyParts.rename(section, part.kind, part.name, name)
                if not ok then MGE.say(tostring(why)) end
                renamed = ok
            end)
            if renamed then Main.selectedParts = { [key(part.player, name, part.kind)] = true } end
            Main.updateWindow()
            return true
        end,
    })
end

---------------------------------------------------------------------------------------------------- Link row

---@class LinkDraft
---@field player integer
---@field joint string
---@field a string? the connect line's bodies (their order doesn't matter in game)
---@field b string?
---@field now string[]? the joint's link when the draft started

-- the Joints page's Link row: a draft of the one selected joint's two bodies; nothing changes until Update. A
-- re-wired classic joint can also go straight back to its classic bodies (Classic)
PartList.linkDraft = nil ---@type LinkDraft?
-- "a" / "b": the next map, extras list or world click on a body picks it into the draft
PartList.linkPick = nil ---@type "a"|"b"|nil

---@param a string[]?
---@param b string[]?
---@return boolean the same connect line
local function sameLink(a, b)
    if not a or not b then return a == b end
    return a[1] == b[1] and a[2] == b[2]
end

---The draft of the one selected joint (a new one when the joint or its link changed), nil without exactly one
---@return LinkDraft?
function PartList.linkDraftFor()
    local list = PartList.selected("joint")
    local one = #list == 1 and list[1] or nil
    if not one then
        PartList.linkDraft, PartList.linkPick = nil, nil
        return nil
    end
    local d = PartList.linkDraft
    local same = d ~= nil and d.player == one.player and d.joint == one.name
    -- the file's link (else the classic layout), not the game's: right after Update the reload hasn't run yet
    local now = BodyParts.linkOf(nil, one.name, BodyParts.section(ModData.parsed, one.player))
    if same and sameLink(d.now, now) then return d end -- else undo, Reset or a rename changed it
    PartList.linkDraft = { player = one.player, joint = one.name, a = now and now[1], b = now and now[2], now = now }
    if not same then PartList.linkPick = nil end
    return PartList.linkDraft
end

---@param d LinkDraft
---@return "extra"|"rewired"|"classic" an extra joint, a classic one on other bodies, a classic one on its own
function PartList.linkKind(d)
    if not BodyParts.isClassic("joint", d.joint) then return "extra" end
    local now = d.now
    return (now and not BodyParts.isHomeLink(d.joint, now[1], now[2])) and "rewired" or "classic"
end

---@return boolean a body click goes to the Link draft (the Link row shown, Pick on)
function PartList.picking()
    return PartList.linkPick ~= nil and PartList.linkDraft ~= nil and PartList.jointTabs()
        and PartList.openGroup.partsJoints == "place"
end

---What the map and the extras list show and click: bodies on the part tabs and while picking, else joints
---@return "body"|"joint"
function PartList.mapKind()
    if PartList.jointTabs() and not PartList.picking() then return "joint" end
    return "body"
end

---Lit on the map / extras list: the selection, or the draft's two bodies while picking
---@return boolean|"faint" faint: the body the pick replaces
local function isLit(player, name, kind)
    if PartList.picking() and kind == "body" then
        local d = PartList.linkDraft --[[@as LinkDraft]]
        if d.player ~= player then return false end
        local side = PartList.linkPick
        if d[side] == name then return "faint" end
        return d[side == "a" and "b" or "a"] == name
    end
    return Main.selectedParts[key(player, name, kind)] == true
end

---Pick a side on (again: off); the map and extras list switch to bodies
---@param side "a"|"b"
function PartList.toggleLinkPick(side)
    local d = PartList.linkDraftFor()
    if not d then return MGE.say("select one joint to link") end
    PartList.linkPick = PartList.linkPick ~= side and side or nil
    Main.updateWindow()
end

---A body clicked while picking: into the draft (the other side's body: the two trade places)
---@param player integer
---@param name string
function PartList.offerLink(player, name)
    local d, side = PartList.linkDraft, PartList.linkPick
    if not d or not side then return end
    if player ~= d.player then return MGE.say("pick a body of P" .. d.player) end
    name = name:lower()
    local other = side == "a" and "b" or "a"
    if d[other] == name then d[other] = d[side] end
    d[side] = name
    PartList.linkPick = nil
    Main.updateWindow()
end

---@param d LinkDraft
---@return boolean the draft names another pair than the joint has (either order)
local function draftDiffers(d)
    local now = d.now
    return d.a ~= nil and d.b ~= nil and not (now and ((now[1] == d.a and now[2] == d.b) or
        (now[1] == d.b and now[2] == d.a)))
end

---@return boolean the Update button reads Classic: a re-wired classic joint, its draft untouched
function PartList.linkRestores()
    local d = PartList.linkDraft
    return d ~= nil and PartList.linkKind(d) == "rewired" and not draftDiffers(d)
end

---@return boolean Update would act: the draft on another pair, or Classic
function PartList.linkChanged()
    local d = PartList.linkDraft
    return d ~= nil and (draftDiffers(d) or PartList.linkRestores())
end

---Update: writes the draft (Classic: a re-wired classic joint back to its classic bodies). Mirror: the twin joint
---too (with the twin bodies; Classic: its own classic pair), when they exist. One undo step
function PartList.updateLink()
    local d = PartList.linkDraftFor()
    if not d then return MGE.say("select one joint to link") end
    if PartList.linkRestores() then
        local home = BodyParts.LINKS[d.joint]
        d.a, d.b = home[1], home[2]
    end
    if not (d.a and d.b) then return MGE.say("pick the joint's two bodies") end
    if not draftDiffers(d) then return MGE.say(d.joint .. " already links " .. d.a .. " and " .. d.b) end
    local restoring = BodyParts.isHomeLink(d.joint, d.a, d.b)
    local ok0, why0 = BodyParts.linkCheck(BodyParts.section(ModData.parsed, d.player), d.joint, d.a, d.b)
    if not ok0 then return MGE.say(tostring(why0)) end
    local saved = Main.selectedParts
    Main.selectedParts = { [key(d.player, d.joint, "joint")] = true } -- only this joint's fighter
    local done, problems = false, {}
    PartList.edit(function(section, _, _, mirrorX)
        local ok, why = BodyParts.setLink(section, d.joint, d.a, d.b)
        if not ok then
            problems[#problems + 1] = tostring(why)
            return
        end
        done = true
        local twin = mirrorX and BodyParts.twin(d.joint, section, "joint")
        if not twin then return end
        local home = restoring and BodyParts.LINKS[twin]
        local function twinBody(n) -- nil: a sided body without its twin
            if n:match("^[lr]_") then return BodyParts.twin(n, section, "body") end
            return n
        end
        local ta, tb
        if home then ta, tb = home[1], home[2] else ta, tb = twinBody(d.a), twinBody(d.b) end
        if not (ta and tb) then
            problems[#problems + 1] = "Mirror: " .. twin .. " left as it is (no twin body)"
            return
        end
        local tok, twhy = BodyParts.setLink(section, twin, ta, tb)
        if not tok then problems[#problems + 1] = "Mirror: " .. twin .. ": " .. tostring(twhy) end
    end)
    Main.selectedParts = saved
    sayProblems(problems)
    if done then
        PartList.linkDraft, PartList.linkPick = nil, nil -- the next build reads the new link
        MGE.say(restoring and (d.joint .. " connects its classic bodies again")
            or (d.joint .. " now connects " .. d.a .. " and " .. d.b))
    end
    Main.updateWindow()
end

---Align (Joints page): the selected joints' pos on the line between their two bodies (Contact.linePoint).
---Mirror: twins by their own bodies
---@param where "start"|"in"|"center"|"out"|"end"
function PartList.alignSelected(where)
    if not next(PartList.byPlayer("joint")) then return MGE.say("select the joints to align") end
    local problems = {}
    PartList.edit(function(section, _, _, mirrorX, joints)
        if #joints == 0 then return end
        for _, p in ipairs(BodyParts.alignJoints(section, joints, where, mirrorX ~= nil)) do
            problems[#problems + 1] = p
        end
    end)
    sayProblems(problems)
end

---A new mod: nothing selected, player 0 shown
function PartList.reset()
    Main.selectedParts = {}
    PartList.linkDraft, PartList.linkPick = nil, nil
end

---------------------------------------------------------------------------------------------------- the map

---@class PartMapItem
---@field name string
---@field kind "body"|"joint"
---@field shape string "box"|"sphere"|"cylinder"
---@field u number center, map units (screen right = the player's -x: seen from behind)
---@field v number center (up = z)
---@field hw number half width
---@field hh number half height (pill: of its middle part)
---@field r number sphere / pill radius
---@field depth number file y: larger is nearer the viewer behind the player

---A body as a map item
---@param name string
---@param p number[] pos
---@param s number[] sides
---@param shape string
---@return PartMapItem
local function bodyItem(name, p, s, shape)
    local item = { name = name, kind = "body", shape = shape, u = -p[1], v = p[3], depth = p[2], r = 0 }
    if shape == "sphere" then
        item.r = math.abs(s[1])
        item.hw, item.hh = item.r, item.r
    elseif shape == "cylinder" then
        item.r = math.abs(s[1])
        item.hw, item.hh = item.r, math.abs(s[2]) / 2
    else
        item.hw, item.hh = math.abs(s[1]) / 2, math.abs(s[3]) / 2
    end
    return item
end

---A joint as a map item
---@param name string
---@param p number[] pos
---@param r number radius
---@return PartMapItem
local function jointItem(name, p, r)
    return { name = name, kind = "joint", shape = "sphere", u = -p[1], v = p[3], depth = p[2], r = r, hw = r, hh = r }
end

---@param list PartMapItem[]
local function farToNear(list)
    table.sort(list, function(a, b)
        if a.depth ~= b.depth then return a.depth < b.depth end
        return a.name < b.name
    end)
end

---The classic tori's bodies projected onto the back view, its joints after them
---@return PartMapItem[] far to near, then the joints (drawn on top, hit first)
local function mapItems()
    local section = BodyParts.parseSection({}) -- no lines: every value classic
    local items = {}
    for name in pairs(BodyParts.DEFAULTS.body) do
        items[#items + 1] = bodyItem(name, BodyParts.vector(section, "body", name, "pos") or { 0, 0, 0 },
            BodyParts.vector(section, "body", name, "sides") or { 0.1, 0.1, 0.1 }, BodyParts.shape(section, name) or "box")
    end
    farToNear(items)
    local joints = {}
    for name in pairs(BodyParts.DEFAULTS.joint) do
        joints[#joints + 1] = jointItem(name, BodyParts.vector(section, "joint", name, "pos") or { 0, 0, 0 },
            math.abs(BodyParts.jointNumber(section, name, "radius") or 0.1))
    end
    farToNear(joints)
    for _, j in ipairs(joints) do items[#items + 1] = j end
    return items
end

---Map units -> pixels inside rect, the whole body fitting
---@param items PartMapItem[]
---@param rect { x: number, y: number, w: number, h: number }
---@return fun(u: number, v: number): number, number toScreen
---@return number scale pixels per unit
local function fit(items, rect)
    local u0, u1, v0, v1 = math.huge, -math.huge, math.huge, -math.huge
    for _, it in ipairs(items) do
        local extraV = it.shape == "cylinder" and it.r or 0
        u0, u1 = math.min(u0, it.u - it.hw), math.max(u1, it.u + it.hw)
        v0, v1 = math.min(v0, it.v - it.hh - extraV), math.max(v1, it.v + it.hh + extraV)
    end
    local pad = 0.05
    u0, u1, v0, v1 = u0 - pad, u1 + pad, v0 - pad, v1 + pad
    local scale = math.min(rect.w / math.max(u1 - u0, 1e-3), rect.h / math.max(v1 - v0, 1e-3))
    local ox = rect.x + (rect.w - (u1 - u0) * scale) / 2
    local oy = rect.y + (rect.h - (v1 - v0) * scale) / 2
    return function(u, v) return ox + (u - u0) * scale, oy + (v1 - v) * scale end, scale
end

---@param it PartMapItem
---@param mx number map units
---@param mv number
---@return boolean
local function hits(it, mx, mv)
    local du, dv = math.abs(mx - it.u), math.abs(mv - it.v)
    if it.shape == "sphere" then return du * du + dv * dv <= it.r * it.r end
    if it.shape == "cylinder" then
        if du <= it.r and dv <= it.hh then return true end
        local cv = dv - it.hh
        return cv > 0 and du * du + cv * cv <= it.r * it.r
    end
    return du <= it.hw and dv <= it.hh
end

-- the map's geometry, for tests
PartList.mapItems, PartList.fitMap, PartList.hitsItem = mapItems, fit, hits

local COLOR = { 0.8, 0.8, 0.8, 0.45 }
local FAINT = { 0.8, 0.8, 0.8, 0.15 } -- bodies behind the Joints tab's joints
local JOINT_COLOR = { 1, 0.75, 0.3, 0.55 }
local HOVER = { 1, 1, 1, 0.75 }
local MIN_PX = 3 -- tiny parts stay visible and clickable

local classicItems = nil ---@type PartMapItem[]? the same for every player and mod: made once

---@param el UIElement the map
---@param player integer whose parts it selects
local function buildMap(el, player)
    classicItems = classicItems or mapItems()
    local items = classicItems
    local rect = { x = 0, y = 0, w = el.size.w, h = el.size.h }
    local toScreen, scale = fit(items, rect)
    local hovered = nil ---@type PartMapItem?
    -- joints only on the Joints tab (on top they made some parts hard to click), bodies faint behind them there
    local jointsTab = PartList.jointTabs()
    local pickKind = PartList.mapKind() -- bodies while the Link row picks

    ---The nearest part of the tab's kind under a screen point (absolute), near to far
    ---@return PartMapItem?
    local function partAt(x, y)
        local lx, ly = x - el.pos.x, y - el.pos.y
        local ax, ay = toScreen(0, 0) -- map units back from pixels
        local u, v = (lx - ax) / scale, (ay - ly) / scale
        local grow = MIN_PX / scale
        for i = #items, 1, -1 do -- near first
            local it = items[i]
            if it.kind == pickKind then
                local big = { shape = it.shape, u = it.u, v = it.v, hw = math.max(it.hw, grow), hh = it.hh,
                    r = math.max(it.r, grow) }
                if it.shape == "box" then big.hh = math.max(it.hh, grow) end
                if hits(big, u, v) then return it end
            end
        end
        return nil
    end

    ---@param it PartMapItem
    ---@param c number[] color
    local function drawItem(it, c)
        set_color(c[1], c[2], c[3], c[4])
        local cx, cy = toScreen(it.u, it.v)
        cx, cy = cx + el.pos.x, cy + el.pos.y
        local hw, hh, r = math.max(it.hw * scale, MIN_PX), it.hh * scale, math.max(it.r * scale, MIN_PX)
        if it.shape == "sphere" then
            draw_disk(cx, cy, 0, r, 24, 1, 0, 360, 0)
        elseif it.shape == "cylinder" then
            draw_quad(cx - r, cy - hh, r * 2, hh * 2)
            -- angles as the game's chat pills: 0 down, 90 right, 180 up
            draw_disk(cx, cy - hh, 0, r, 16, 1, 90, 180, 0)
            draw_disk(cx, cy + hh, 0, r, 16, 1, -90, 180, 0)
        else
            hh = math.max(hh, MIN_PX)
            draw_quad(cx - hw, cy - hh, hw * 2, hh * 2)
        end
    end

    el:addCustomDisplay(true, function()
        if el.hoverState == BTN_NONE then hovered = nil end
        local Highlight = MGE.Highlight
        local sel = Highlight and Highlight.color or { 0, 0.333, 1 }
        for _, it in ipairs(items) do
            if it.kind == pickKind or jointsTab then -- other tabs: no joints
                local c
                local lit = it.kind == pickKind and isLit(player, it.name, it.kind)
                if it.kind ~= pickKind then
                    c = FAINT
                elseif lit == true then
                    c = { sel[1], sel[2], sel[3], 0.9 }
                elseif it == hovered then
                    c = HOVER
                elseif lit == "faint" then
                    c = { sel[1], sel[2], sel[3], 0.4 }
                else
                    c = it.kind == "joint" and JOINT_COLOR or COLOR
                end
                drawItem(it, c)
            end
        end
        if hovered then
            set_color(1, 1, 1, 0.9)
            draw_text(hovered.name .. (hovered.kind == "joint" and " (joint)" or ""), el.pos.x + 2,
                el.pos.y + el.size.h - 16, FONTS.SMALL)
        end
    end)
    el:addMouseHandlers(nil, function(_, x, y)
        local it = partAt(x, y)
        if not it then return end
        if PartList.picking() then return PartList.offerLink(player, it.name) end
        PartList.select(player, it.name, get_keyboard_shift() ~= 0, it.kind)
    end, function(x, y)
        hovered = partAt(x, y)
    end)
    el.killAction = function() hovered = nil end
end

---The part tabs' player switch: whose parts the map shows and selects
---@param holder UIElement
---@param count integer
local function buildPlayerSwitch(holder, count)
    local items = {}
    for p = 0, count - 1 do
        items[#items + 1] = { label = "P" .. p, onClick = function() PartList.showPlayer(p) end }
    end
    local buttons = Widgets.buttonRow(holder, 0, holder.size.h, items, Widgets.GAP, Widgets.TAB_TEXT_SCALE,
        Widgets.PANEL_STYLE)
    for p, btn in ipairs(buttons) do
        if p - 1 == Main.selectedPlayer then btn.bgColor = Widgets.ACTIVE_COLOR end
    end
end

---The shown fighter's extra limb counts (5.78+), "" when it has none and the game can't load them
---@param section BodySection
---@return string
local function countsLine(section)
    local nb, nj = #BodyParts.extraNames(section, "body"), #BodyParts.extraNames(section, "joint")
    if nb + nj == 0 and not rawget(_G, "get_num_bodies") then return "" end
    return "Extra bodies " .. nb .. "/" .. BodyParts.MAX_EXTRA .. ", joints " .. nj .. "/" .. BodyParts.MAX_EXTRA
end

---The Player tab's list: a row a player, its model beside it; a click selects it (Shift adds). The body map is
---the part tabs' (it lit parts while the tab acts on whole players)
---@param view UIElement
---@param count integer
local function buildPlayerRows(view, count)
    local ids = {}
    for p = 0, count - 1 do ids[#ids + 1] = p end
    local FAINT_TEXT = { 1, 1, 1, 0.55 }
    MGE.ScrollList.create(view, { x = 0, y = 0, w = view.size.w, h = view.size.h }, ids, function(row, p)
        local gap = Widgets.GAP
        local h = row.size.h - gap
        local cell = Widgets.button(row, { x = gap, y = gap / 2, w = row.size.w - gap * 2, h = h }, "", function()
            Main.selectPlayer(p, get_keyboard_shift() ~= 0)
        end, Widgets.TEXT_SCALE_SMALL, Widgets.PANEL_STYLE)
        if Main.selectedPlayers[p] then cell.bgColor = Widgets.ACTIVE_COLOR end
        local pad = Widgets.px(6)
        local nameW = (cell.size.w - pad * 3) * 0.3
        cell:addChild({ pos = { pad, 0 }, size = { nameW, h } }):addAdaptedText("P" .. p, nil, nil, Widgets.FONT,
            LEFTMID, Widgets.TEXT_SCALE_SMALL, nil, nil)
        local model = cell:addChild({ pos = { pad * 2 + nameW, 0 }, size = { cell.size.w - nameW - pad * 3, h } })
        model.uiColor = FAINT_TEXT
        model:addAdaptedText(MGE.PlayerList.describeModel(p), nil, nil, Widgets.FONT, RIGHTMID,
            Widgets.TEXT_SCALE_SMALL * 0.85, nil, nil)
    end, nil, nil, true)
end

local ICON_ON, ICON_OFF = { 1, 1, 1, 1 }, { 1, 1, 1, 0.3 } -- an icon whose action can't run now is faint

---The list's buttons: the Player tab's act on players, the part tabs' on parts
---@param playerTab boolean
local function buildActions(playerTab)
    if playerTab then
        local L = MGE.PlayerList
        local icons = Main.setListActions({
            { label = "Select / deselect all players (Ctrl + A)", icon = MGE.scriptPath .. "textures/selectall.tga",
                wide = true, onClick = function() Main.toggleSelectAllPlayers() end },
            { label = "New player (Ctrl + N), at most " .. MGE.Players.MAX,
                icon = "../textures/menu/general/buttons/addsign.tga", wide = true, onClick = L.newPlayer },
            { label = "Duplicate selected players (Ctrl + D)", icon = MGE.scriptPath .. "textures/duplicate.tga",
                wide = true, onClick = L.duplicate },
            { label = "Import model to the selected players", icon = MGE.scriptPath .. "textures/import.tga",
                wide = true, onClick = function() MGE.Assets.openImport() end },
            { label = "Export the first selected player's model", icon = MGE.scriptPath .. "textures/export.tga",
                wide = true, onClick = L.exportFirst },
            { label = "Delete selected players (Del)", icon = "../textures/menu/general/buttons/trash.tga", wide = true,
                onClick = L.deleteSelected },
        })
        Main.lightWhile(icons[1], L.allSelected)
        return
    end
    local jointsTab = PartList.jointTabs()
    local tex = MGE.scriptPath .. "textures/"
    local items = { -- icons, the label their hover text
        { label = "Select / deselect all of the shown player's parts (Ctrl + A; on Joints: its joints)",
            icon = tex .. "selectall.tga", wide = true, onClick = PartList.toggleSelectAll },
        { label = "Mirror: edits also change the left / right twin\n(mirrored across the body's middle).",
            icon = tex .. "mirror.tga", wide = true, onClick = function()
                PartList.mirror = not PartList.mirror
                if MGE.Config then MGE.Config.save() end
                Main.updateWindow()
            end },
        { label = "Reset: the selected parts and joints back to the\ndefault body (Mirror: their twins too).\n" ..
            "Extra limbs have no default: they stay.\nOne undo step.", icon = tex .. "reset.tga", wide = true,
            onClick = PartList.resetSelected },
    }
    -- extra limbs (5.78+): +Limb and Connect take bodies, so not on the Joints tab
    if not jointsTab then
        items[#items + 1] = { label = "+Limb (Ctrl + N): a new extra body and joint on each\nselected body, at most " ..
            BodyParts.MAX_EXTRA .. " each per fighter.\nMirror: on the twin too.", icon = tex .. "addlimb.tga", wide = true,
            onClick = PartList.addLimbs }
        items[#items + 1] = { label = "Connect: a new extra joint between the two\nselected bodies of a fighter.",
            icon = tex .. "connect.tga", wide = true, onClick = PartList.connectSelected }
        items[#items + 1] = { label = "Cut off: the selected foot or hand comes loose, a copy\ntakes its place. " ..
            "Lit: it is cut off, a click puts it back.\nOther parts can't: loose, they fall through the ground.\n" ..
            "Mirror doesn't count here. Game bug: the copy sinks into\nthe dojo floor, objects hold it.",
            icon = tex .. "cutoff.tga", wide = true, popupLeft = true, onClick = PartList.cutSelected }
        items[#items + 1] = { label = "Import an object asset as body parts: hung on a part,\nor loose with a " ..
            "cut-off hand or foot", icon = tex .. "import.tga", wide = true, popupLeft = true,
            onClick = function() MGE.Assets.openPartsImport() end }
    end
    items[#items + 1] = { label = "Delete (Del): the selected extra limbs and what\nhangs only from them.\n" ..
        "Classic parts stay (Reset).", icon = "../textures/menu/general/buttons/trash.tga", wide = true, popupLeft = true,
        onClick = PartList.deleteSelected }
    local icons = Main.setListActions(items)
    Main.lightWhile(icons[2], function() return PartList.mirror end)
    if not jointsTab then
        local cut = icons[6]
        Main.lightWhile(cut, function()
            local state = PartList.cutState()
            local image = cut.child and cut.child[1]
            if image then image.imageColor = state.any and ICON_ON or ICON_OFF end
            return state.any and state.back
        end)
    end
end

---The shown fighter's extra limbs (5.78+) of a kind beside the map (the map only has the classic tori), one a row in
---file order: the name selects like the map (Shift adds), lit when selected, with what it hangs from (a joint: its
---two bodies) faint beside it; the pencil renames it. The lighting follows the selection every frame, so a click keeps the scroll
---@param side UIElement
---@param rect { x: number, y: number, w: number, h: number }
---@param player integer
---@param kind "body"|"joint"
---@param names string[]
---@param section BodySection the player's, for the hover text
local function buildExtraList(side, rect, player, kind, names, section)
    ---A body: the other end of the joint it turns about (else of one naming it first); a joint: its two bodies
    ---@return string? short beside the name
    ---@return string? hover
    local function linkText(name)
        if kind == "joint" then
            local l = BodyParts.linkOf(nil, name, section)
            if not l then return nil end
            return l[1] .. ", " .. l[2], "connects " .. l[1] .. " and " .. l[2]
        end
        local pivot = BodyParts.pivot(section, name)
        local l = pivot and BodyParts.linkOf(nil, pivot, section)
        if l then return l[1], "hangs from " .. l[1] .. " by " .. pivot end
        for _, joint in ipairs(BodyParts.extraNames(section, "joint")) do
            local x = BodyParts.linkOf(nil, joint, section)
            if x and x[1] == name then return x[2], "joined to " .. x[2] .. " by " .. joint end
        end
        return nil
    end
    local FAINT_TEXT = { 1, 1, 1, 0.55 }
    MGE.ScrollList.create(side, rect, names, function(row, name)
        local gap = Widgets.GAP
        local h = row.size.h - gap
        local nameW = row.size.w - h - gap * 3
        local cell = Widgets.button(row, { x = gap, y = gap / 2, w = nameW, h = h }, "", function()
            if PartList.picking() then return PartList.offerLink(player, name) end
            PartList.select(player, name, get_keyboard_shift() ~= 0, kind, true)
        end, Widgets.TEXT_SCALE_SMALL, Widgets.PANEL_STYLE)
        -- on the row, drawn before the button (which draws its text): however the selection changed
        row:addCustomDisplay(false, function()
            local lit, bg = isLit(player, name, kind), Widgets.PANEL_STYLE.bg
            cell.bgColor = lit == "faint" and Widgets.mix(bg, Widgets.ACTIVE_COLOR, 0.4)
                or lit and Widgets.ACTIVE_COLOR or bg
        end)
        local short, hover = linkText(name)
        local pad = Widgets.px(6)
        local leftW = short and (nameW - pad * 3) * 0.55 or nameW - pad * 2
        cell:addChild({ pos = { pad, 0 }, size = { leftW, h } }):addAdaptedText(name, nil, nil, Widgets.FONT, LEFTMID,
            Widgets.TEXT_SCALE_SMALL, nil, nil)
        if short then
            local from = cell:addChild({ pos = { pad * 2 + leftW, 0 }, size = { nameW - leftW - pad * 3, h } })
            from.uiColor = FAINT_TEXT
            from:addAdaptedText(short, nil, nil, Widgets.FONT, RIGHTMID, Widgets.TEXT_SCALE_SMALL * 0.85, nil, nil)
        end
        if hover then Widgets.popupBelow(cell, hover) end
        local edit = Widgets.iconButton(row, { x = gap * 2 + nameW, y = gap / 2, w = h, h = h },
            "../textures/menu/general/buttons/edit.tga", function()
                PartList.renamePrompt({ player = player, name = name, kind = kind })
            end, Widgets.PANEL_STYLE)
        Widgets.popupBelow(edit, "Rename " .. name)
    end, nil, nil, true)
end

---The Players list: the player switch as a top row (like other lists' pager), the map below it; beside the map
---the Player tab's model info, or the part tabs' extra limbs and their counts (the selection shows lit)
---@param view UIElement list area, emptied by the caller
function PartList.create(view)
    if PartList.linkPick then PartList.linkDraftFor() end -- a changed selection ends the pick before the map shows
    local count = Main.getPlayerCount() -- keeps Main.selectedPlayer in range
    local playerTab = Main.activeTabs.players == "player"
    buildActions(playerTab)
    if playerTab then return buildPlayerRows(view, count) end

    local gap = Widgets.px(6)
    local top = 0
    if count > 1 then
        buildPlayerSwitch(view:addChild({ pos = { 0, 0 }, size = { view.size.w, Widgets.LIST_ROW_H } }), count)
        top = Widgets.LIST_ROW_H + Widgets.GAP
    end
    local h = view.size.h - top
    local mapW = math.min(h, view.size.w * 0.5)
    local map = view:addChild({ pos = { 0, top }, size = { mapW, h }, interactive = true })
    buildMap(map, Main.selectedPlayer)
    local side = view:addChild({ pos = { mapW + gap, top }, size = { view.size.w - mapW - gap, h } })
    -- part tabs: the shown fighter's extra limbs of the tab's kind as a list, the counts at the bottom
    local kind = PartList.mapKind()
    local section = ModData.parsed and BodyParts.section(ModData.parsed, Main.selectedPlayer) or nil
    if not section then return end
    local extras = BodyParts.extraNames(section, kind)
    local counts = countsLine(section)
    local countsH = counts ~= "" and Widgets.px(14) or 0 -- a small line, under the list's text size
    if #extras > 0 then
        local rowH = MGE.ScrollList.rowHeight
        local room = math.max(rowH, math.floor((side.size.h - countsH) / rowH) * rowH)
        buildExtraList(side, { x = 0, y = 0, w = side.size.w, h = math.min(#extras * rowH, room) }, Main.selectedPlayer,
            kind, extras, section)
    end
    if countsH > 0 then
        side:addChild({ pos = { 0, side.size.h - countsH }, size = { side.size.w, countsH } }):addAdaptedText(counts,
            nil, nil, Widgets.FONT, LEFTMID, Widgets.TEXT_SCALE_SMALL * 0.8, nil, nil)
    end
end

return PartList
