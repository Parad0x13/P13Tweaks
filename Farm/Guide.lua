-- Farming guide: a small tracker that says what to do next to finish mapping the zone you're in.
--
-- Goals (per zone):
--   Spawns  average of: explored (visited squares / visited + unexplored edge), done (done / visited
--           squares), confirmed (confirmed / all spawn points), and repeats (share of the last new mobs
--           that were repeats, against a 90% goal; counts only after 20 of them).
--   Drops   average over the zone's mob types of: kills (sampled kills in this zone / the kill goal,
--           P13TweaksDB.farm.killTarget, default 100) and levels (each level the mob was seen at, up to
--           min(20, kill goal / number of levels) kills each).
--
-- Tasks, each at a place in the world:
--   at a spawn point of a mob type below its kill goal: kill it (value = how much is still missing, 0..1)
--     plus 0.6 if the point is a candidate (getting within 10 yd pins it down)
--     plus 0.4 if the point is likely and respawns are due (seeing a new mob there confirms it)
--   an unexplored edge square: explore (0.5); a square due for a revisit: revisit (0.4)
-- Score = value / (distance + 60 yd). The best one is "Next"; (it is not marked on the map)
-- (Map.lua reads ns.guide). (The distance to the task was shown until 0.28; removed on request.)
-- (A direction arrow was removed in 0.12 at the user's request; world X = north, Y = west, as
-- UnitPosition and C_Map.GetWorldPosFromMapPos give them.)

local _, ns = ...

local LEVEL_TARGET = 20
local REPEAT_GOAL, REPEAT_MIN = 0.9, 20
local VALUE = { pin = 0.6, confirm = 0.4, explore = 0.5, revisit = 0.4, sharpen = 0.3 }
local SHARP_YD = 6   -- spawn points less accurate than this get a "sharpen" task (Precision.lua)
local PAD = 60

ns.guide, ns.guideKey = nil, nil

local frame, nextText, lastText, alsoText, titleText
local bars = {}
local target   -- { X, Y, inst } of the Next task

local function Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function PlayerWorld()
    local X, Y, _, inst = UnitPosition("player")
    if not X or Secret(X, Y, inst) then return nil end
    return X, Y, inst
end

-- World position of a cell's centre, cached.
local worldCache = {}
local function CellWorld(map, k)
    local c = worldCache[map]
    if not c then
        c = {}
        worldCache[map] = c
    end
    local v = c[k]
    if v == nil then
        v = false
        if C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local cx, cy = ns.CellXY(k)
            local ok, inst, pos = pcall(C_Map.GetWorldPosFromMapPos, map,
                CreateVector2D((cx + 0.5) / ns.GRID, (cy + 0.5) / ns.GRID))
            if ok and inst and pos then
                local X, Y = pos:GetXY()
                v = { X = X, Y = Y, inst = inst, x = (cx + 0.5) / ns.GRID * 100, y = (cy + 0.5) / ns.GRID * 100 }
            end
        end
        c[k] = v
    end
    return v or nil
end

-- DropStats cached until the data changes.
local statsCache, statsVer = {}, -1
-- Progress toward a kill goal as a whole percentage, at most 100 (shown instead of "24/100", 0.31.1).
local function KillPct(k, goal) return math.min(100, math.floor(k / goal * 100)) end
ns.KillPct = KillPct

-- The same percentage, coloured by how far along it is: red under 34%, orange under 67%, yellow under
-- 100%, green at 100% (0.31.2).
local function KillPctText(k, goal)
    local pct = KillPct(k, goal)
    local col = pct >= 100 and "4dff4d" or pct >= 67 and "ffd100" or pct >= 34 and "ff8000" or "ff4040"
    return ("|cff%s%d%%|r"):format(col, pct)
end
ns.KillPctText = KillPctText

local function Drops(npc, map)
    if statsVer ~= ns.Version() then statsCache, statsVer = {}, ns.Version() end
    local key = npc .. ":" .. map
    local st = statsCache[key]
    if not st then
        st = ns.DropStats(npc, map)
        statsCache[key] = st
    end
    return st
end

-- 0..1 drop-data progress for one mob type in this zone, plus its sampled kills and the goal.
local function MobProgress(map, npc, mob)
    local goal = ns.DB.killTarget or 100
    local st = Drops(npc, map)
    local kp = math.min(1, st.sampled / goal)
    local lvlProg = kp
    if mob.minLvl and mob.minLvl > 0 and mob.maxLvl then
        local n = mob.maxLvl - mob.minLvl + 1
        local per = math.min(LEVEL_TARGET, math.ceil(goal / n))
        local sum = 0
        for lv = mob.minLvl, mob.maxLvl do
            local L = st.byLvl[lv]
            sum = sum + math.min(1, (L and L.n or 0) / per)
        end
        lvlProg = sum / n
    end
    return (kp + lvlProg) / 2, st.sampled, goal
end

-- The mob you have targeted (alive or dead): { npc, map = your current map, r = its kill record if it was
-- killed }, or nil. (Until 0.24 this line showed the last mob killed.)
local function Selected()
    local guid = UnitGUID("target")
    if not guid or Secret(guid) then return nil end
    local kind, _, _, _, _, npc = strsplit("-", guid)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not npc then return nil end
    return { npc = npc, map = C_Map.GetBestMapForUnit("player"), r = ns.KillOf and ns.KillOf(guid) }
end
ns.GuideSelected = Selected

-- The "Currently Selected" line: does the targeted kind of mob still need kills in this zone?
local function LastKillText()
    local sel = Selected()
    if not sel then return "|cffffd100Currently Selected:|r |cff9d9d9dnothing (target a mob)|r" end
    local r = sel.r or {}
    local zone = sel.map and ns.DB.zones[sel.map]
    local mob = zone and zone.mobs[sel.npc]
    local name = (mob and mob.name) or UnitName("target") or ns.NpcName(sel.npc)
    if Secret(name) then name = ns.NpcName(sel.npc) end
    local text = "|cffffd100Currently Selected:|r " .. name
    if not mob then return text .. " |cff9d9d9d(not recorded in this zone)|r" end
    local npcId, mapId = sel.npc, sel.map
    local st = Drops(npcId, mapId)
    local goal = ns.DB.killTarget or 100
    if st.sampled < goal then
        text = text .. " - " .. KillPctText(st.sampled, goal)
    else
        -- kill goal met: any level it spawns at still short?
        local short
        if mob and mob.minLvl and mob.minLvl > 0 and mob.maxLvl then
            local per = math.min(LEVEL_TARGET, math.ceil(goal / (mob.maxLvl - mob.minLvl + 1)))
            for lv = mob.minLvl, mob.maxLvl do
                local n = st.byLvl[lv] and st.byLvl[lv].n or 0
                if n < per then
                    short = ("level %d at %s"):format(lv, KillPctText(n, per))
                    break
                end
            end
        end
        if short then
            text = text .. " - " .. KillPctText(st.sampled, goal) .. ", " .. short
        else
            text = text .. " - " .. KillPctText(st.sampled, goal)
        end
    end
    local est = ns.RespawnEstimate(npcId)
    if est and r.dead then
        local eta = r.dead + est.median - time()
        if eta > 0 then text = text .. (" |cff9d9d9d· back in ~%s|r"):format(ns.Clock(eta)) end
    end
    if ns.DriftCheck(npcId) then text = text .. " |cffff4040drops changed?|r" end
    -- this one was killed but not looted yet: it only counts once looted (or seen empty)
    if r.dead and not (r.looted or r.empty) and time() - r.dead > 3 then
        text = text .. " |cff9d9d9d(loot it to count)|r"
    end
    return text
end

local function ZoneProgress(map, frontier)
    local DB = ns.DB
    local st = ns.Stats(map)
    local explore = st.visited / math.max(1, st.visited + #frontier)
    local done = st.done / math.max(1, st.visited)
    local conf = st.points > 0 and st.confirmed / st.points or 0
    local rep = st.recentN >= REPEAT_MIN and math.min(1, st.repeats / st.recentN / REPEAT_GOAL) or 0
    local spawns = (explore + done + conf + rep) / 4

    local zone = DB.zones[map]
    local sum, n = 0, 0
    for npc, mob in pairs(zone and zone.mobs or {}) do
        sum = sum + (MobProgress(map, npc, mob))
        n = n + 1
    end
    return spawns, n > 0 and sum / n or 0
end

-- All tasks in this zone, best first, plus counts per kind.
local function Tasks(map, X, Y, inst, frontier)
    local DB = ns.DB
    local list = {}
    local counts = { kill = 0, pin = 0, confirm = 0, sharpen = 0, explore = 0, revisit = 0 }
    local function Add(value, w, npc, text)
        if not (w.X and w.inst == inst) then return end
        local d = math.sqrt((w.X - X) ^ 2 + (w.Y - Y) ^ 2)
        list[#list + 1] = { score = value / (d + PAD), dist = d, X = w.X, Y = w.Y, inst = w.inst, x = w.x, y = w.y,
            npc = npc, text = text }
    end

    local zone = DB.zones[map]
    local now = time()
    for npc, pts in pairs(DB.points[map] or {}) do
        local mob = zone and zone.mobs[npc]
        if mob then
            local prog, k, goal = MobProgress(map, npc, mob)
            local killV = 1 - prog
            if killV > 0 then counts.kill = counts.kill + 1 end
            local name = mob.name or ("npc " .. npc)
            for _, p in pairs(pts) do
                local conf = ns.Confidence(p)
                local pin = conf == "candidate"
                local check = conf == "likely" and now - (p.last or 0) >= ns.REVISIT
                -- not a candidate, but its position is still rough (Precision.lua): walk around it
                local acc = ns.PointAcc(p)
                local sharpen = not pin and acc > SHARP_YD
                if pin then counts.pin = counts.pin + 1 end
                if check then counts.confirm = counts.confirm + 1 end
                if sharpen then counts.sharpen = counts.sharpen + 1 end
                local v = killV + (pin and VALUE.pin or 0) + (check and VALUE.confirm or 0)
                    + (sharpen and VALUE.sharpen or 0)
                if v > 0 then
                    local text
                    if killV > 0 then
                        text = ("Kill %s (%s)"):format(name, KillPctText(k, goal))
                        if pin then text = text .. " + get within 10 yd" end
                        if check then text = text .. " + confirm its spawn" end
                        if sharpen then text = text .. (" + circle it (±%d yd)"):format(acc) end
                    elseif pin then
                        text = ("Get within 10 yd of a %s spawn"):format(name)
                    elseif check then
                        text = ("Check a %s spawn for a respawn"):format(name)
                    else
                        text = ("Walk around a %s spawn to sharpen it (±%d yd)"):format(name, acc)
                    end
                    -- its mob was killed and isn't back yet (known respawn time): worth less for now
                    local eta = ns.PointEta(npc, p)
                    if eta and eta > 0 then
                        v = v * 0.3
                        text = text .. (" - back in %s"):format(ns.Clock(eta))
                    end
                    Add(v, { X = p.wx, Y = p.wy, inst = p.inst, x = p.x, y = p.y }, npc, text)
                end
            end
        end
    end

    local cells = DB.cells[map] or {}
    for _, k in ipairs(frontier) do
        local w = CellWorld(map, k)
        if w then
            counts.explore = counts.explore + 1
            Add(VALUE.explore, w, nil, "Explore new ground")
        end
    end
    for k, c in pairs(cells) do
        if not c.done and now - c.last >= ns.REVISIT then
            local w = CellWorld(map, k)
            if w then
                counts.revisit = counts.revisit + 1
                Add(VALUE.revisit, w, nil, "Revisit this area (respawns are due)")
            end
        end
    end
    table.sort(list, function(a, b) return a.score > b.score end)
    return list, counts
end

------------------------------------------------------------------------------------------------------
-- Tracker frame

local function SetBar(b, frac)
    frac = math.max(0, math.min(1, frac or 0))
    b.fill:SetWidth(math.max(1, b.bg:GetWidth() * frac))
    b.text:SetText(("%s %d%%"):format(b.label, math.floor(frac * 100 + 0.5)))
end

local function NewBar(label, x)
    local b = { label = label }
    b.bg = frame:CreateTexture(nil, "BACKGROUND")
    b.bg:SetPoint("TOPLEFT", x, -28)
    b.bg:SetSize(140, 14)
    b.bg:SetColorTexture(0.15, 0.15, 0.18, 0.9)
    b.fill = frame:CreateTexture(nil, "ARTWORK")
    b.fill:SetPoint("TOPLEFT", b.bg, "TOPLEFT")
    b.fill:SetHeight(14)
    b.fill:SetColorTexture(0.2, 0.75, 0.45, 0.9)
    b.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("CENTER", b.bg, "CENTER")
    return b
end

local function SavePos()
    local p, _, rp, x, y = frame:GetPoint()
    ns.DB.guidePos = { p, rp, x, y }
end

local function Build()
    frame = CreateFrame("Frame", "P13FarmGuide", UIParent, "BackdropTemplate")
    frame:SetSize(330, 124)
    local pos = ns.DB.guidePos
    if pos then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("RIGHT", UIParent, "RIGHT", -80, 120)
    end
    frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    frame:SetBackdropColor(0.04, 0.05, 0.07, 0.85)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePos()
    end)
    frame:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then ns.ToggleUI() end
    end)

    titleText = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleText:SetPoint("TOPLEFT", 10, -10)
    titleText:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
    titleText:SetJustifyH("LEFT")
    titleText:SetWordWrap(false)

    bars.spawns = NewBar("Spawns", 10)
    bars.drops = NewBar("Drops", 178)

    nextText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    nextText:SetPoint("TOPLEFT", 10, -50)
    nextText:SetWidth(250)
    nextText:SetJustifyH("LEFT")
    nextText:SetWordWrap(true)
    nextText:SetMaxLines(2)

    -- click the Next line: heatmap of that mob on the world map and minimap (Heat.lua)
    local nextBtn = CreateFrame("Button", nil, frame)
    nextBtn:SetPoint("TOPLEFT", nextText, "TOPLEFT")
    nextBtn:SetPoint("BOTTOMRIGHT", nextText, "BOTTOMRIGHT")
    local hl = nextBtn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    nextBtn:SetScript("OnClick", function()
        local g = ns.guide
        if g and g.npc then ns.ToggleHeat(g.map, g.npc) end
    end)
    nextBtn:SetScript("OnEnter", function(self)
        local g = ns.guide
        if not (g and g.npc) then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Where is it likely?", 0.2, 1, 0.6)
        GameTooltip:AddLine("Click to show a heatmap of this mob on the world map and minimap:", 1, 1, 1, true)
        GameTooltip:AddLine("red = most likely to find one now (confirmed spawns, mobs seen recently)", 1, 0.3, 0.1, true)
        GameTooltip:AddLine("yellow = less certain spawns, or killed recently and not back yet", 1, 0.9, 0.1, true)
        GameTooltip:AddLine("Click again to hide it.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    nextBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    lastText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    lastText:SetPoint("TOPLEFT", nextText, "BOTTOMLEFT", 0, -4)
    lastText:SetWidth(310)
    lastText:SetJustifyH("LEFT")
    lastText:SetWordWrap(false)

    -- click the Currently Selected line: heatmap of that mob (as for Next)
    local lastBtn = CreateFrame("Button", nil, frame)
    lastBtn:SetPoint("TOPLEFT", lastText, "TOPLEFT")
    lastBtn:SetPoint("BOTTOMRIGHT", lastText, "BOTTOMRIGHT")
    local lhl = lastBtn:CreateTexture(nil, "HIGHLIGHT")
    lhl:SetAllPoints()
    lhl:SetColorTexture(1, 1, 1, 0.08)
    lastBtn:SetScript("OnClick", function()
        local r = Selected()
        if r and r.map and r.npc then ns.ToggleHeat(r.map, r.npc) end
    end)
    lastBtn:SetScript("OnEnter", function(self)
        local r = Selected()
        if not (r and r.map) then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Where is " .. ns.NpcName(r.npc) .. " likely?", 0.2, 1, 0.6)
        GameTooltip:AddLine("Click to show its heatmap on the world map and minimap (click again to hide).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    lastBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

    alsoText = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    alsoText:SetPoint("BOTTOMLEFT", 10, 9)
    alsoText:SetWidth(310)
    alsoText:SetJustifyH("LEFT")
    alsoText:SetWordWrap(false)

    frame:Hide()
end

local function SetGuide(g)
    local key = g and (g.map .. ":" .. tostring(g.npc) .. ":" .. tostring(g.x) .. ":" .. tostring(g.y) .. ":"
        .. tostring(g.text)) or nil
    ns.guide = g
    ns.guideKey = key
end

local function Refresh()
    local DB = ns.DB
    if not (DB and DB.showGuide) then
        if frame then frame:Hide() end
        target = nil
        SetGuide(nil)
        return
    end
    local map = C_Map.GetBestMapForUnit("player")
    local X, Y, inst = PlayerWorld()
    if not (map and X and (DB.cells[map] or DB.zones[map])) then
        if frame then frame:Hide() end
        target = nil
        SetGuide(nil)
        return
    end
    if not frame then Build() end

    local frontier = ns.Frontier(map, DB.cells[map] or {})
    local spawns, drops = ZoneProgress(map, frontier)
    local tasks, counts = Tasks(map, X, Y, inst, frontier)
    local zone = DB.zones[map]
    local heatName = ""
    if ns.heat and ns.heat.map == map then
        heatName = "   |cffff8000heatmap: " .. (ns.heat.label or "?") .. "|r"
    end
    -- (the zone name and its survey status, e.g. "Elwynn Forest In progress 0/6", were shown here until
    -- 0.25.3; removed at the user's request)
    -- while watching (Watch.lua), its monitor sits right of "Farming" in the title (0.31.3; it used to
    -- replace the Next line)
    local watching = ns.WatchStatus and ns.WatchStatus()
    titleText:SetText("|cff33ff99Farming|r" .. (watching and ("   |cff00e5ff" .. watching .. "|r") or "") .. heatName)
    SetBar(bars.spawns, spawns)
    SetBar(bars.drops, drops)

    local top = tasks[1]
    local goal = ns.ZoneGoal(map)
    if goal and goal.met then
        nextText:SetText("|cff4dff4dSurvey goal met here.|r Move on to another zone.")
        target = nil
        SetGuide(nil)
    elseif top then
        nextText:SetText("|cffffd100Next:|r " .. top.text)
        target = { X = top.X, Y = top.Y, inst = top.inst }
        SetGuide({ map = map, npc = top.npc, x = top.x, y = top.y, text = top.text })
    else
        nextText:SetText("|cff4dff4dThis zone meets your goals.|r")
        target = nil
        SetGuide(nil)
    end

    lastText:SetText(LastKillText())

    local also = {}
    if goal and not goal.met then
        local passed = 0
        for _, c in ipairs(goal.checks) do if c.ok then passed = passed + 1 end end
        also[#also + 1] = ("goal %d/%d checks"):format(passed, #goal.checks)
    end
    if counts.kill > 0 then also[#also + 1] = counts.kill .. " mobs need kills" end
    if counts.pin > 0 then also[#also + 1] = counts.pin .. " to pin down" end
    if counts.confirm > 0 then also[#also + 1] = counts.confirm .. " to confirm" end
    if counts.sharpen > 0 then also[#also + 1] = counts.sharpen .. " to sharpen" end
    if counts.explore > 0 then also[#also + 1] = counts.explore .. " squares to explore" end
    if counts.revisit > 0 then also[#also + 1] = counts.revisit .. " to revisit" end
    alsoText:SetText(#also > 0 and ("Also: " .. table.concat(also, " · ")) or "")

    frame:Show()
end

-- Driver (separate from the tracker so it keeps running while the tracker is hidden).
local driver = CreateFrame("Frame")
local acc = 0
driver:SetScript("OnUpdate", function(_, dt)
    if not ns.DB then return end
    acc = acc + dt
    if acc >= 1 then
        acc = 0
        Refresh()
    end
end)

function ns.GuideInit()
    local DB = ns.DB
    if DB.showGuide == nil then DB.showGuide = true end
    -- the kill goal is fixed at 100 kills per mob (0.31: the option to change it was removed; it was
    -- 50 in 0.18-0.22). Any other saved value is reset.
    DB.killTarget = 100
end
