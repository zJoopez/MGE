local PartList = {
    mirror = true,
}
MGE.PartList = PartList
do
    local saved = MGE.Config and MGE.Config.values and MGE.Config.values.partsMirror
    if saved ~= nil then PartList.mirror = saved end
end

local Main = MGE.Main
local ModData = MGE.ModData
local BodyParts = MGE.BodyParts
local Widgets = MGE.Widgets

Main.selectedParts = Main.selectedParts or {}

local function key(player, name, kind)
    return player .. (kind == "joint" and ":j:" or ":") .. name
end

function PartList.jointTabs()
    return Main.activeTabs.players == "partsJoints"
end

PartList.openGroup = { parts = "transform", partsJoints = "place" }

function PartList.toggleGroup(tab, id)
    PartList.openGroup[tab] = PartList.openGroup[tab] ~= id and id or ""
    if PartList.linkPick then
        PartList.linkPick = nil
        Main.updateWindow()
    else
        MGE.EditorRows.refreshBlocks({ tab })
    end
end

local function partId(player, kind, name)
    local ids = kind == "joint" and JOINTS or BODYPARTS
    local id = ids and ids[name:upper()]
    if not id and MGE.Players then id = MGE.Players.partId(player, kind  , name) end
    return id or 999
end

function PartList.selected(kind)
    local list = {}
    local count = Main.getPlayerCount()
    for k in pairs(Main.selectedParts) do
        local player, name = k:match("^(%d+):(.+)$")
        local joint = name and name:match("^j:(.+)$")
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

function PartList.byPlayer(kind)
    local out = {}
    for _, part in ipairs(PartList.selected(kind or "body")) do
        out[part.player] = out[part.player] or {}
        table.insert(out[part.player], part.name)
    end
    return out
end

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

function PartList.follow()
    local Camera, Players = MGE.Camera, MGE.Players
    if not Camera or not Camera.followMoves or not Players then return end
    local points, exists = {}, {}
    for _, part in ipairs(PartList.selected()) do
        if exists[part.player] == nil then exists[part.player] = Players.exists(part.player) end
        if exists[part.player] then
            local id = Players.partId(part.player, part.kind, part.name)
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
    Camera.focusOn(c, radius + 0.3)
end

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

function PartList.showPlayer(player)
    if Main.selectedPlayer == player then return end
    Main.selectedPlayer = player
    Main.updateWindow()
    MGE.Camera.followPlayer({ player })
end

local function isTurned(R)
    for i = 1, 3 do
        for j = 1, 3 do
            if math.abs(R[i][j] - (i == j and 1 or 0)) > 1e-6 then return true end
        end
    end
    return false
end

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
        local headAfter = BodyParts.vector(section, "body", "head", "pos")
        if frame and frame.worst <= maxMiss and isTurned(frame.R) and headBefore and headAfter
            and (headBefore[1] ~= headAfter[1] or headBefore[2] ~= headAfter[2] or headBefore[3] ~= headAfter[3]) then
            targets = targets or {}
            targets[player] = BodyParts.toWorld(frame, BodyParts.placed(section, "groin")  )
        end
    end
    local function write()
        for player, section in pairs(edited) do BodyParts.write(parsed, player, section) end
    end
    if targets and Players and Players.editKeepingPlace then
        Players.editKeepingPlace(write, targets)
        return
    end
    write()
    MGE.History.commit()
    MGE.apply()
end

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

function PartList.resetSelected()
    PartList.edit(function(section, _, bodies, mirrorX, joints)
        BodyParts.reset(section, bodies, joints, mirrorX ~= nil)
    end, "extra limbs have no default body to reset to: left as they are")
end

local function sayProblems(problems)
    if #problems > 0 then MGE.say(problems[1] .. (#problems > 1 and (" (+" .. (#problems - 1) .. " more)") or "")) end
end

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
                local twin = BodyParts.twin(n, section, "body")
                if twin and not seen[twin] then parents[#parents + 1], seen[twin] = twin, true end
            end
        end
        local pairN = {}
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

function PartList.renamePrompt(part)
    if MGE.overlayOpen and MGE.overlayOpen() then return end
    MGE.saveOverlayContext = {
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
            Main.selectedParts = { [key(part.player, part.name, part.kind)] = true }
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
    }
    dofile(MGE.scriptPath .. "ui/save_overlay.lua")
end

PartList.linkDraft = nil
PartList.linkPick = nil
PartList.alignEdge = true

local function sameLink(a, b)
    if not a or not b then return a == b end
    return a[1] == b[1] and a[2] == b[2]
end

function PartList.linkDraftFor()
    local list = PartList.selected("joint")
    local one = #list == 1 and list[1] or nil
    if not one then
        PartList.linkDraft, PartList.linkPick = nil, nil
        return nil
    end
    local d = PartList.linkDraft
    local same = d ~= nil and d.player == one.player and d.joint == one.name
    local now = BodyParts.linkOf(nil, one.name, BodyParts.section(ModData.parsed, one.player))
    if same and sameLink(d.now, now) then return d end
    PartList.linkDraft = { player = one.player, joint = one.name, a = now and now[1], b = now and now[2], now = now }
    if not same then PartList.linkPick = nil end
    return PartList.linkDraft
end

function PartList.linkKind(d)
    if not BodyParts.isClassic("joint", d.joint) then return "extra" end
    local now = d.now
    return (now and not BodyParts.isHomeLink(d.joint, now[1], now[2])) and "rewired" or "classic"
end

function PartList.picking()
    return PartList.linkPick ~= nil and PartList.linkDraft ~= nil and PartList.jointTabs()
        and PartList.openGroup.partsJoints == "place"
end

function PartList.mapKind()
    if PartList.jointTabs() and not PartList.picking() then return "joint" end
    return "body"
end

local function isLit(player, name, kind)
    if PartList.picking() and kind == "body" then
        local d = PartList.linkDraft
        if d.player ~= player then return false end
        local side = PartList.linkPick
        if d[side] == name then return "faint" end
        return d[side == "a" and "b" or "a"] == name
    end
    return Main.selectedParts[key(player, name, kind)] == true
end

function PartList.toggleLinkPick(side)
    local d = PartList.linkDraftFor()
    if not d then return MGE.say("select one joint to link") end
    PartList.linkPick = PartList.linkPick ~= side and side or nil
    Main.updateWindow()
end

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

local function draftDiffers(d)
    local now = d.now
    return d.a ~= nil and d.b ~= nil and not (now and ((now[1] == d.a and now[2] == d.b) or
        (now[1] == d.b and now[2] == d.a)))
end

function PartList.linkRestores()
    local d = PartList.linkDraft
    return d ~= nil and PartList.linkKind(d) == "rewired" and not draftDiffers(d)
end

function PartList.linkChanged()
    local d = PartList.linkDraft
    return d ~= nil and (draftDiffers(d) or PartList.linkRestores())
end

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
    Main.selectedParts = { [key(d.player, d.joint, "joint")] = true }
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
        local function twinBody(n)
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
        PartList.linkDraft, PartList.linkPick = nil, nil
        MGE.say(restoring and (d.joint .. " connects its classic bodies again")
            or (d.joint .. " now connects " .. d.a .. " and " .. d.b))
    end
    Main.updateWindow()
end

function PartList.alignSelected(where)
    if not next(PartList.byPlayer("joint")) then return MGE.say("select the joints to align") end
    local problems = {}
    PartList.edit(function(section, _, _, mirrorX, joints)
        if #joints == 0 then return end
        for _, p in ipairs(BodyParts.alignJoints(section, joints, where, PartList.alignEdge, mirrorX ~= nil)) do
            problems[#problems + 1] = p
        end
    end)
    sayProblems(problems)
end

function PartList.reset()
    Main.selectedParts = {}
    PartList.linkDraft, PartList.linkPick = nil, nil
end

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

local function jointItem(name, p, r)
    return { name = name, kind = "joint", shape = "sphere", u = -p[1], v = p[3], depth = p[2], r = r, hw = r, hh = r }
end

local function farToNear(list)
    table.sort(list, function(a, b)
        if a.depth ~= b.depth then return a.depth < b.depth end
        return a.name < b.name
    end)
end

local function mapItems()
    local section = BodyParts.parseSection({})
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

PartList.mapItems, PartList.fitMap, PartList.hitsItem = mapItems, fit, hits

local COLOR = { 0.8, 0.8, 0.8, 0.45 }
local FAINT = { 0.8, 0.8, 0.8, 0.15 }
local JOINT_COLOR = { 1, 0.75, 0.3, 0.55 }
local HOVER = { 1, 1, 1, 0.75 }
local MIN_PX = 3

local classicItems = nil

local function buildMap(el, player)
    classicItems = classicItems or mapItems()
    local items = classicItems
    local rect = { x = 0, y = 0, w = el.size.w, h = el.size.h }
    local toScreen, scale = fit(items, rect)
    local hovered = nil
    local jointsTab = PartList.jointTabs()
    local pickKind = PartList.mapKind()

    local function partAt(x, y)
        local lx, ly = x - el.pos.x, y - el.pos.y
        local ax, ay = toScreen(0, 0)
        local u, v = (lx - ax) / scale, (ay - ly) / scale
        local grow = MIN_PX / scale
        for i = #items, 1, -1 do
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

    local function drawItem(it, c)
        set_color(c[1], c[2], c[3], c[4])
        local cx, cy = toScreen(it.u, it.v)
        cx, cy = cx + el.pos.x, cy + el.pos.y
        local hw, hh, r = math.max(it.hw * scale, MIN_PX), it.hh * scale, math.max(it.r * scale, MIN_PX)
        if it.shape == "sphere" then
            draw_disk(cx, cy, 0, r, 24, 1, 0, 360, 0)
        elseif it.shape == "cylinder" then
            draw_quad(cx - r, cy - hh, r * 2, hh * 2)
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
            if it.kind == pickKind or jointsTab then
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

local function countsLine(section)
    local nb, nj = #BodyParts.extraNames(section, "body"), #BodyParts.extraNames(section, "joint")
    if nb + nj == 0 and not rawget(_G, "get_num_bodies") then return "" end
    return "Extra bodies " .. nb .. "/" .. BodyParts.MAX_EXTRA .. ", joints " .. nj .. "/" .. BodyParts.MAX_EXTRA
end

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
    local items = {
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
    if not jointsTab then
        items[#items + 1] = { label = "+Limb (Ctrl + N): a new extra body and joint on each\nselected body, at most " ..
            BodyParts.MAX_EXTRA .. " each per fighter.\nMirror: on the twin too.", icon = tex .. "addlimb.tga", wide = true,
            onClick = PartList.addLimbs }
        items[#items + 1] = { label = "Connect: a new extra joint between the two\nselected bodies of a fighter.",
            icon = tex .. "connect.tga", wide = true, onClick = PartList.connectSelected }
    end
    items[#items + 1] = { label = "Delete (Del): the selected extra limbs and what\nhangs only from them.\n" ..
        "Classic parts stay (Reset).", icon = "../textures/menu/general/buttons/trash.tga", wide = true, popupLeft = true,
        onClick = PartList.deleteSelected }
    local icons = Main.setListActions(items)
    Main.lightWhile(icons[2], function() return PartList.mirror end)
end

local function buildExtraList(side, rect, player, kind, names, section)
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

function PartList.create(view)
    if PartList.linkPick then PartList.linkDraftFor() end
    local count = Main.getPlayerCount()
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
    local kind = PartList.mapKind()
    local section = ModData.parsed and BodyParts.section(ModData.parsed, Main.selectedPlayer) or nil
    if not section then return end
    local extras = BodyParts.extraNames(section, kind)
    local counts = countsLine(section)
    local countsH = counts ~= "" and Widgets.px(14) or 0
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
