-- Dev probe: where a frame's time goes. Load it first, then the script to measure:
--   /ls mgeDev/tools/frame_timing.lua
--   /ls mgeDev/mge.lua          (hooks added after the probe are timed)
-- Every 2 s chat shows the frame time and the biggest costs in ms a frame: each hook (event:set) added after the
-- probe, UI drawing by globalid (UIElement / UIElement3D drawVisuals); also appended to data/script/frame_timing.log
-- with what was on screen (MGE's list / tab or F1, Max draws, preview, selection; Atmo Play's Max draws and video).
-- /ftime stops it.
if FRAME_TIMING and FRAME_TIMING.stop then FRAME_TIMING.stop() end

local clock = os.clock
local probe = { sums = {}, frames = 0, last = nil, frameSum = 0, started = clock() }
FRAME_TIMING = probe
local HOOKS, LOG = "frame_timing", "frame_timing.log"

local function log(line)
    local file = io.open(LOG, "a")
    if not file then return end
    file:write(line, "\n")
    file:close()
end
log("-- started " .. os.date("%Y-%m-%d %H:%M:%S"))

local function add(name, ms)
    probe.sums[name] = (probe.sums[name] or 0) + ms
end

local function timed(name, fn)
    return function(...)
        local t = clock()
        local a, b, c = fn(...)
        add(name, (clock() - t) * 1000)
        return a, b, c
    end
end

-- hooks added from now on
probe.addHook = add_hook
add_hook = function(event, set, fn)
    if type(fn) == "function" and set ~= HOOKS then fn = timed(event .. ":" .. tostring(set), fn) end
    return probe.addHook(event, set, fn)
end

-- UI drawing, by globalid
local wrapped = {}
for _, cls in ipairs({ "UIElement", "UIElement3D" }) do
    local C = rawget(_G, cls)
    if C and C.drawVisuals then
        local orig = C.drawVisuals
        wrapped[cls] = orig
        C.drawVisuals = function(object, globalid)
            local gid = type(object) == "table" and (object.globalid or globalid) or object
            local t = clock()
            orig(object, globalid)
            add(cls .. " " .. tostring(gid), (clock() - t) * 1000)
        end
    end
end

-- What was on screen: sampled 4 times a second, the log line gets the most seen (and "changed" if it did)
local seen, sampled = {}, 0

---MGE's view (list / tab or F1), Max draws, preview pieces and selection; Atmo Play's Max draws and video
local function context()
    local parts = {}
    local mge = rawget(_G, "MGE")
    if type(mge) == "table" and mge.running and mge.Main and mge.Main.window then
        local Main, AtmoLayer = mge.Main, mge.AtmoLayer
        local where = Main.window.displayed
            and (tostring(Main.listTab) .. "/" .. tostring(Main.activeTabs and Main.activeTabs[Main.listTab])) or "F1"
        parts[#parts + 1] = "MGE " .. where .. " max " .. tostring(AtmoLayer and AtmoLayer.maxDraws)
        local preview = mge.Highlight and mge.Highlight.lastPreview or 0
        if preview > 0 then parts[#parts + 1] = "preview " .. preview end
        local parsed, selected = mge.ModData and mge.ModData.parsed, 0
        for _, list in ipairs({ parsed and parsed.env_obj or {}, parsed and parsed.atmo or {} }) do
            for _, obj in ipairs(list) do if obj.selected then selected = selected + 1 end end
        end
        if selected > 0 then parts[#parts + 1] = "selected " .. selected end
    end
    local atmo = rawget(_G, "ATMOPLAY")
    local settings = type(atmo) == "table" and atmo.Runtime and atmo.Runtime.settings
    if settings then
        parts[#parts + 1] = "AP max " .. tostring(settings.maxDraws) .. " video " .. (settings.video and "on" or "off")
    end
    return table.concat(parts, ", ")
end

local function sample()
    local key = context()
    seen[key] = (seen[key] or 0) + 1
end

---The most seen context this window
local function seenMost()
    local best, most, kinds = "", 0, 0
    for key, n in pairs(seen) do
        kinds = kinds + 1
        if n > most then best, most = key, n end
    end
    seen = {}
    if best == "" then return "" end
    return "[" .. best .. (kinds > 1 and ", changed" or "") .. "] "
end

local function report()
    local n = probe.frames
    if n == 0 then return end
    local list = {}
    for name, ms in pairs(probe.sums) do list[#list + 1] = { name = name, ms = ms / n } end
    table.sort(list, function(a, b) return a.ms > b.ms end)
    local parts = {}
    for i = 1, math.min(6, #list) do parts[#parts + 1] = string.format("%s %.2f", list[i].name, list[i].ms) end
    local line = string.format("%.1f ms a frame (%.0f fps): %s", probe.frameSum / n, 1000 / (probe.frameSum / n),
        table.concat(parts, ", "))
    echo("^04[ftime] ^07" .. line)
    log(os.date("%H:%M:%S ") .. seenMost() .. line)
    probe.sums, probe.frames, probe.frameSum = {}, 0, 0
end

probe.addHook("draw2d", HOOKS, function()
    local now = clock()
    if probe.last then
        probe.frames = probe.frames + 1
        probe.frameSum = probe.frameSum + (now - probe.last) * 1000
    end
    probe.last = now
    if now - sampled >= 0.25 then
        sampled = now
        sample()
    end
    if now - probe.started >= 2 then
        probe.started = now
        report()
    end
end)

function probe.stop()
    remove_hooks(HOOKS)
    if probe.addHook then add_hook = probe.addHook end
    for cls, orig in pairs(wrapped) do rawget(_G, cls).drawVisuals = orig end
    FRAME_TIMING = nil
    echo("^04[ftime] ^07stopped (hooks added meanwhile stay wrapped until their script reloads)")
end

probe.addHook("command", HOOKS, function(text)
    if text == "ftime" then
        probe.stop()
        return 1
    end
end)

echo("^04[ftime] ^07timing: now /ls the script to measure; /ftime stops")
