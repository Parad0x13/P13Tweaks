-- /p13 > Farming tab (/p13 farm): survey and drop data per zone, mob details, options. (Until 0.33 this was
-- the separate 0xFarm addon's own window.)
--
-- Pages:
--   zone     survey progress for the chosen zone (< > to switch between zones with data) and a table of
--            its mobs: level, spawn points by confidence, mobs seen, kills, avg coin, most common drop.
--            Click a mob for its page.
--   mob      one kind of mob: its spawn points in the zone, kills, coin by level, every drop with its
--            rate and 95% range (item tooltip on hover). Drops are counted over all zones.
--   options  map overlay / grid / chat toggles, exports, reset.
-- The open page redraws when the data changes (ns.Version) and every 5 s (revisit timers).

local _, ns = ...

local WIDTH = 620   -- = the Farming tab's width in Options.lua LAYOUT
local ROW_H = 16
local GRAY, GREEN, WHITE, ORANGE, GOLD = "|cff9d9d9d", "|cff4dff4d", "|cffffffff", "|cffff8000", "|cffffd100"

local win, scroll, content, zoneText, backBtn, optionsPane, resetPane
local page, selMap, selNpc = "zone", nil, nil
local ITEMS_SHOWN = 10          -- Zone page Items table: how many before "+ N more"
local itemsExpanded = false
local itemSearch, itemFilter, searchDrawn = nil, "", false   -- Zone page Items search box and its text
local rows, used = {}, 0
local rowTop = 0   -- pixels above the first row (the Options page's panels)
local rowBottom = 0   -- pixels below the last row (the Options page's reset panel)
local lastVersion, lastDraw = -1, 0

local function Pct(a, b) return b > 0 and math.floor(a / b * 100 + 0.5) or 0 end

local function LevelText(lo, hi)
    local function One(l) return l == -1 and "??" or tostring(l) end
    if not lo then return "?" end
    if lo == hi then return One(lo) end
    return One(lo) .. "-" .. One(hi)
end

------------------------------------------------------------------------------------------------------
-- Rows

local function NewRow()
    used = used + 1
    local r = rows[used]
    if not r then
        r = CreateFrame("Button", nil, content)
        r:SetHeight(ROW_H)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        r.cols = {}
        rows[used] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(rowTop + (used - 1) * ROW_H))
    r:SetPoint("RIGHT", content, "RIGHT")
    r:SetScript("OnClick", nil)
    r:SetScript("OnEnter", nil)
    r:SetScript("OnLeave", nil)
    r:EnableMouse(false)
    for _, c in pairs(r.cols) do c:Hide() end
    r:Show()
    return r
end

local function Col(r, i, x, width, text, font, justify)
    local c = r.cols[i]
    if not c then
        c = r:CreateFontString(nil, "OVERLAY")
        c:SetWordWrap(false)
        r.cols[i] = c
    end
    c:SetFontObject(font or "GameFontHighlightSmall")
    c:ClearAllPoints()
    c:SetPoint("LEFT", r, "LEFT", x, 0)
    c:SetWidth(width)
    c:SetJustifyH(justify or "LEFT")
    c:SetText(text or "")
    c:Show()
end

local function Line(text, font)
    local r = NewRow()
    Col(r, 1, 4, WIDTH - 70, text, font)
    return r
end

local function Heading(text) return Line(text, "GameFontNormal") end
local function Gap() NewRow() end

local function Clickable(r, onClick, tooltip)
    r:EnableMouse(true)
    r:SetScript("OnClick", onClick)
    if tooltip then
        r:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
            tooltip()
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
end

local function EndRows()
    for i = used + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(rowTop + used * ROW_H + rowBottom, 1))
end

------------------------------------------------------------------------------------------------------
-- Confirmation popup (an own frame: Blizzard's StaticPopup can spread addon taint)

local confirmFrame
function ns.Confirm(text, yesText, onYes)
    local f = confirmFrame
    if not f then
        f = CreateFrame("Frame", "P13FarmConfirm", UIParent, "BackdropTemplate")
        f:SetSize(400, 140)
        f:SetPoint("CENTER", 0, 140)
        f:SetFrameStrata("FULLSCREEN_DIALOG")
        f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropColor(0.08, 0.06, 0.06, 0.98)
        f:EnableMouse(true)
        f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        f.text:SetPoint("TOPLEFT", 18, -18)
        f.text:SetPoint("TOPRIGHT", -18, -18)
        f.text:SetJustifyH("LEFT")
        f.text:SetWordWrap(true)
        f.yes = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.yes:SetSize(170, 24)
        f.yes:SetPoint("BOTTOMLEFT", 18, 16)
        f.no = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.no:SetSize(120, 24)
        f.no:SetPoint("BOTTOMRIGHT", -18, 16)
        f.no:SetText(CANCEL or "Cancel")
        f.no:SetScript("OnClick", function() f:Hide() end)
        tinsert(UISpecialFrames, "P13FarmConfirm")
        confirmFrame = f
    end
    f.text:SetText(text)
    f.yes:SetText(yesText)
    f.yes:SetScript("OnClick", function()
        f:Hide()
        onYes()
    end)
    f:SetHeight(math.max(120, f.text:GetStringHeight() + 76))
    f:Show()
end

local function Say(msg) ns:Print(msg) end

------------------------------------------------------------------------------------------------------
-- Data

local function ZoneName(map)
    local z = ns.DB.zones[map]
    if z then return z.name end
    local info = C_Map.GetMapInfo(map)
    return info and info.name or ("map " .. map)
end

-- Maps with any data, sorted by name.
local function Maps()
    local DB, set, list = ns.DB, {}, {}
    for map in pairs(DB.zones) do set[map] = true end
    for map in pairs(DB.cells) do set[map] = true end
    for map in pairs(set) do list[#list + 1] = map end
    table.sort(list, function(a, b) return ZoneName(a) < ZoneName(b) end)
    return list
end

local function PointCounts(map, npc)
    local e = { pts = 0, confirmed = 0, likely = 0, candidate = 0 }
    local pts = ns.DB.points[map] and ns.DB.points[map][npc]
    for _, p in pairs(pts or {}) do
        e.pts = e.pts + 1
        local c = ns.Confidence(p)
        e[c] = e[c] + 1
    end
    return e
end

local function TopDrop(st)
    local best, bestK = nil, 0
    for id, it in pairs(st.items) do
        if it.k > bestK then best, bestK = id, it.k end
    end
    if not best then return "" end
    return ("%s %d%%"):format(ns.ItemName(best), Pct(bestK, st.sampled))
end

------------------------------------------------------------------------------------------------------
-- Pages

local function DrawZone()
    local DB = ns.DB
    local maps = Maps()
    if not selMap or (not DB.zones[selMap] and not DB.cells[selMap]) then
        local here = C_Map.GetBestMapForUnit("player")
        selMap = (here and (DB.zones[here] or DB.cells[here]) and here) or maps[1]
    end
    if not selMap then
        zoneText:SetText("No data yet")
        Line("Nothing logged yet. Walk around with enemy nameplates on (V) and P13Tweaks starts recording.")
        return
    end
    zoneText:SetText(ZoneName(selMap))

    -- the survey goal checklist (Goal.lua)
    local goal = ns.ZoneGoal(selMap)
    if goal then
        local passed = 0
        for _, c in ipairs(goal.checks) do if c.ok then passed = passed + 1 end end
        if goal.met then
            Heading(("|cff4dff4dSurvey goal met|r %s(since %s) - nothing more is needed in this zone|r")
                :format(GRAY, date("%b %d %H:%M", goal.since or time())))
        else
            Heading(("Survey goal: %d of %d checks met"):format(passed, #goal.checks))
        end
        for _, c in ipairs(goal.checks) do
            local r = NewRow()
            Col(r, 1, 4, 48, c.ok and (GREEN .. "done|r") or (ORANGE .. "not yet|r"))
            Col(r, 2, 56, 190, c.label)
            Col(r, 3, 250, WIDTH - 316, GRAY .. c.text .. "|r")
        end
        Gap()
    end

    local st = ns.Stats(selMap)
    Heading("Survey")
    Line(("Covered %s%d%%|r (%d of %d squares)     Done %s%d%%|r of visited     Revisit now: %s%d|r")
        :format(WHITE, Pct(st.visited, st.zoneCells), st.visited, st.zoneCells, WHITE, Pct(st.done, st.visited),
        GOLD, st.ready))
    Line(("Spawn locations %s%d|r:  %s%d confirmed|r  ·  %s%d likely|r  ·  %s%d candidates|r")
        :format(WHITE, st.points, GREEN, st.confirmed, WHITE, st.likely, ORANGE, st.candidate))
    local acc = ns.AccuracyStats(selMap)   -- Precision.lua
    if acc then
        Line(("Spawn location accuracy: median %s±%s yd|r, best ±%s yd, %d%% within ±5 yd")
            :format(WHITE, acc.median, acc.best, Pct(acc.within5, acc.n)))
    end
    if st.recentN > 0 then
        Line(("Last %d new mobs: %s%d%% repeats|r  %s(90%%+ means little left to find)|r")
            :format(st.recentN, WHITE, Pct(st.repeats, st.recentN), GRAY))
    end

    -- mobs: everything sighted or killed here
    local zone = DB.zones[selMap]
    local npcs = {}
    for npc in pairs(zone and zone.mobs or {}) do npcs[npc] = true end
    local kills, sampled, coinN, coinSum = 0, 0, 0, 0
    for _, r in ipairs(DB.kills) do
        if r.map == selMap and ns.IsKill(r) then
            npcs[r.npc] = true
            kills = kills + 1
            if ns.Sampled(r) then
                sampled = sampled + 1
                local c = r.empty and 0 or r.coin
                if c then coinN, coinSum = coinN + 1, coinSum + c end
            end
        end
    end

    Gap()
    -- (watch status and results were shown here until 0.33.2; now only in the tracker's title)
    Gap()
    Heading("Farming")
    Line(("Kills %s%d|r (%d sampled)     Avg coin per kill: %s%s|r"):format(WHITE, kills, sampled, WHITE,
        coinN > 0 and ns.Coins(coinSum / coinN) or "?"))
    local w = ns.ZoneWealth(selMap)   -- Wealth.lua
    if w.goldHr then
        Line(("Worth to you: %s%s per hour|r (%s - %s), %s per kill  %s(Wealth tab ranks all zones)|r"):format(GOLD,
            ns.Coins(w.goldHr), ns.Coins(w.goldHrLo), ns.Coins(w.goldHrHi), ns.Coins(w.perKill), GRAY))
    end

    Gap()
    local h = NewRow()
    local hdr = { { 4, 150, "Mob" }, { 158, 44, "Level" }, { 206, 96, "Locations c/l/?" }, { 306, 40, "Seen" },
        { 350, 44, "Kills" }, { 398, 66, "Avg coin" }, { 468, 120, "Top drop" } }
    for i, c in ipairs(hdr) do Col(h, i, c[1], c[2], GOLD .. c[3] .. "|r") end

    local list = {}
    for npc in pairs(npcs) do
        local mob = zone and zone.mobs[npc]
        list[#list + 1] = { npc = npc, mob = mob, pc = PointCounts(selMap, npc), st = ns.DropStats(npc, selMap) }
    end
    table.sort(list, function(a, b)
        if a.pc.pts ~= b.pc.pts then return a.pc.pts > b.pc.pts end
        return a.st.kills > b.st.kills
    end)
    for _, e in ipairs(list) do
        local r = NewRow()
        local m, pc, ds = e.mob, e.pc, e.st
        Col(r, 1, 4, 150, (ns.DriftCheck(e.npc) and "|cffff4040!|r " or "") .. ((m and m.name) or ns.NpcName(e.npc)))
        Col(r, 2, 158, 44, m and LevelText(m.minLvl, m.maxLvl) or "?")
        Col(r, 3, 206, 96, ("%d  %s%d|r/%s%d|r/%s%d|r"):format(pc.pts, GREEN, pc.confirmed, WHITE, pc.likely,
            ORANGE, pc.candidate))
        Col(r, 4, 306, 40, m and m.count or 0)
        Col(r, 5, 350, 44, ds.kills)
        Col(r, 6, 398, 66, ds.coinN > 0 and ns.Coins(ds.coinSum / ds.coinN) or GRAY .. "-|r")
        Col(r, 7, 468, 120, TopDrop(ds))
        Clickable(r, function()
            selNpc, page = e.npc, "mob"
            ns.RefreshUI(true)
        end)
    end
    Gap()
    Line(GRAY .. "Click a mob for its drops. Locations: confirmed / likely / candidates.|r  |cffff4040!|r" .. GRAY .. " = its drops look different lately.|r")

    -- Items: everything the zone's mobs dropped (its sampled kills), most valuable first (Wealth.lua prices).
    -- Click one: heatmap of every mob here that drops it, weighted by how often each drops it (Heat.lua).
    local mode = DB.priceMode or "vendor"
    local items, npcKills = {}, {}
    for _, r in ipairs(DB.kills) do
        if r.map == selMap and (r.looted or r.empty) and not (DB.ignore and DB.ignore[r.npc]) then
            npcKills[r.npc] = (npcKills[r.npc] or 0) + 1
            for id, q in pairs(r.items or {}) do
                local it = items[id]
                local _, kind = ns.ItemKind(id)
                if kind == "quest" then
                    -- quest items are left out of the Items table (0.34.2)
                elseif not it then
                    it = { id = id, drops = 0, qty = 0, by = {} }
                    items[id] = it
                end
                if it then
                    it.drops, it.qty = it.drops + 1, it.qty + q
                    it.by[r.npc] = (it.by[r.npc] or 0) + 1
                end
            end
        end
    end
    -- worth: TSM's region sale average when it has one, else the vendor price (0.34.1)
    local ilist = {}
    for _, it in pairs(items) do
        local rsa = ns.RegionSalePrice(it.id)
        it.price, it.fromAH = rsa or ns.ItemPrice(it.id, "vendor") or 0, rsa ~= nil
        ilist[#ilist + 1] = it
    end
    table.sort(ilist, function(a, b)
        if a.price ~= b.price then return a.price > b.price end
        return a.drops > b.drops
    end)
    if #ilist > 0 then
        Gap()
        Heading(("Items  %s(gold = region sale average, grey = vendor price; click one for a heatmap of its mobs)|r")
            :format(GRAY))
        -- search box (0.35.0): filters by item name or by the mob that drops it; persistent frame, re-anchored
        -- to its row on every redraw so it keeps focus while typing
        Gap()
        local sr = NewRow()
        Col(sr, 1, 4, 50, GOLD .. "Search:|r")
        if not itemSearch then
            local eb = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
            eb:SetSize(200, 20)
            eb:SetAutoFocus(false)
            eb:SetMaxLetters(40)
            eb:SetText(itemFilter)
            eb:SetScript("OnTextChanged", function(self, userInput)
                if not userInput then return end
                itemFilter = self:GetText() or ""
                ns.RefreshUI(true)
            end)
            eb:SetScript("OnEnterPressed", eb.ClearFocus)
            eb:SetScript("OnEscapePressed", function(self)
                self:SetText("")
                itemFilter = ""
                self:ClearFocus()
                ns.RefreshUI(true)
            end)
            eb.hint = eb:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            eb.hint:SetPoint("LEFT", eb, "RIGHT", 8, 0)
            eb.hint:SetText("item or mob name  (Esc clears)")
            itemSearch = eb
        end
        itemSearch:ClearAllPoints()
        itemSearch:SetPoint("LEFT", sr, "LEFT", 62, 0)
        itemSearch:SetFrameLevel(sr:GetFrameLevel() + 2)
        if not itemSearch:IsShown() then itemSearch:Show() end
        searchDrawn = true
        Gap()   -- breathing room: the box is taller than a row
        local ih = NewRow()
        local ihdr = { { 4, 220, "Item" }, { 228, 80, "Worth" }, { 312, 50, "Drops" }, { 366, 220, "Dropped by" } }
        for i, c in ipairs(ihdr) do Col(ih, i, c[1], c[2], GOLD .. c[3] .. "|r") end
        -- mob names and drop rates per item, then the search filter
        local query = strtrim(itemFilter):lower()
        local matched = {}
        for _, it in ipairs(ilist) do
            local link = DB.itemLinks[it.id]
            local byNames, rates = {}, {}
            for npc, k in pairs(it.by) do
                local zm = DB.zones[selMap] and DB.zones[selMap].mobs[npc]
                local rate = k / math.max(npcKills[npc] or 1, 1)
                rates[npc] = rate
                byNames[#byNames + 1] = { name = (zm and zm.name) or ns.NpcName(npc), rate = rate }
            end
            table.sort(byNames, function(a, b) return a.rate > b.rate end)
            local names = {}
            for _, b in ipairs(byNames) do names[#names + 1] = b.name end
            local label = (link and link:match("%[(.-)%]")) or ns.ItemName(it.id)
            local ok = query == "" or (label or ""):lower():find(query, 1, true)
            if not ok then
                for _, n in ipairs(names) do
                    if (n or ""):lower():find(query, 1, true) then ok = true; break end
                end
            end
            if ok then
                it.link, it.byNames, it.rates, it.names, it.label = link, byNames, rates, names, label
                matched[#matched + 1] = it
            end
        end
        if #matched == 0 then
            Line(GRAY .. "No items match \"" .. strtrim(itemFilter) .. "\".|r")
        end
        -- the 10 most valuable, the rest behind "+ N more" (0.34.3); a search shows every match
        local searching = query ~= ""
        local shown = (itemsExpanded or searching) and #matched or math.min(ITEMS_SHOWN, #matched)
        for idx, it in ipairs(matched) do
          if idx <= shown then
            local link, byNames, rates, names = it.link, it.byNames, it.rates, it.names
            local q = ns.ItemKind(it.id)
            local active = ns.heat and ns.heat.item == it.id and ns.heat.map == selMap
            local r = NewRow()
            Col(r, 1, 4, 220, (active and "|cff00e5ff> |r" or "") .. (link or ((ns.QUALITY_COLOR[q or 1] or "")
                .. ns.ItemName(it.id) .. "|r")))
            Col(r, 2, 228, 80, it.price <= 0 and (GRAY .. "-|r")
                or ((it.fromAH and GOLD or GRAY) .. ns.Coins(it.price) .. "|r"))
            Col(r, 3, 312, 50, it.drops)
            Col(r, 4, 366, 220, table.concat(names, ", "))
            local label = it.label
            Clickable(r, function()
                if IsModifiedClick("CHATLINK") and link then
                    ChatEdit_InsertLink(link)
                    return
                end
                ns.ToggleItemHeat(selMap, it.id, rates, label)
                ns.RefreshUI(true)
            end, function()
                if link then GameTooltip:SetHyperlink(link) else GameTooltip:SetText(label) end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine(it.fromAH and ("Region sale average: " .. ns.Coins(it.price))
                    or ("Vendor price: " .. ns.Coins(it.price) .. " (no region sale average)"), 1, 0.82, 0)
                GameTooltip:AddLine("Dropped here by:", 1, 0.82, 0)
                for _, b in ipairs(byNames) do
                    GameTooltip:AddDoubleLine(b.name, ("%d%% of kills"):format(math.floor(b.rate * 100 + 0.5)),
                        1, 1, 1, 1, 1, 1)
                end
                GameTooltip:AddLine(active and "Click to hide the heatmap." or "Click: heatmap of these mobs on the map.",
                    0.6, 0.6, 0.6)
            end)
          end
        end
        if not searching and #matched > ITEMS_SHOWN then
            local more = Line(itemsExpanded and (GOLD .. "- Show fewer|r")
                or (GOLD .. ("+ %d more item%s|r"):format(#matched - ITEMS_SHOWN, #matched - ITEMS_SHOWN == 1 and "" or "s")))
            Clickable(more, function()
                itemsExpanded = not itemsExpanded
                ns.RefreshUI(true)
            end)
        end
    end
end

-- Reset / ignore at the bottom of a mob's page, each behind a confirmation popup.
local function MobActions(npc)
    local name = ns.NpcName(npc)
    Gap()
    Heading("Manage this mob")
    local r1 = Line(ORANGE .. "Reset its data|r" .. GRAY .. "  (removes its sightings, spawn locations and kills; keeps recording it)|r")
    Clickable(r1, function()
        ns.Confirm(("Reset all data for |cffffd100%s|r?\n\nIts sightings, spawn locations and kills are removed in every zone. "
            .. "It keeps being recorded from now on.\n\n|cff9d9d9dYour current data is saved first as an automatic archive "
            .. "(Options page, Archives), so this can be undone.|r"):format(name), "Reset " .. name, function()
            ns.ResetMob(npc, name)
            Say("reset all data for " .. name .. ".")
            page = "zone"
            ns.RefreshUI(true)
        end)
    end)
    local r2 = Line(ORANGE .. "Ignore it|r" .. GRAY .. "  (for critters, guards and other unfarmable mobs: removes its data and stops recording it)|r")
    Clickable(r2, function()
        ns.Confirm(("Ignore |cffffd100%s|r?\n\nAll its data is removed and it is no longer recorded. Use this only for mobs "
            .. "you can't farm (critters, guards...).\n\n|cff9d9d9dYour current data is saved first as an automatic archive "
            .. "(Options page, Archives). Options page: un-ignore.|r"):format(name), "Ignore " .. name, function()
            ns.IgnoreMob(npc, name)
            page = "zone"
            ns.RefreshUI(true)
        end)
    end)
end

local function DrawMob()
    local DB = ns.DB
    local npc = selNpc
    local zone = selMap and DB.zones[selMap]
    local mob = zone and zone.mobs[npc]
    zoneText:SetText(ns.NpcName(npc))

    Heading(("%s  %s[%s]|r"):format(ns.NpcName(npc), GRAY, npc))
    if mob then
        local pc = PointCounts(selMap, npc)
        Line(("Level %s%s|r%s     Spawn locations in %s: %s%d|r (%s%d|r/%s%d|r/%s%d|r)     Seen: %d")
            :format(WHITE, LevelText(mob.minLvl, mob.maxLvl), mob.class and mob.class ~= "normal" and (" " .. mob.class) or "",
            zone.name, WHITE, pc.pts, GREEN, pc.confirmed, WHITE, pc.likely, ORANGE, pc.candidate, mob.count))
    end

    Line(("%sCreature type: %s|r"):format(GRAY, (mob and mob.ctype) or "unknown (seen before 0.14)"))
    local acc = selMap and ns.AccuracyStats(selMap, npc)   -- Precision.lua
    if acc then
        Line(("Spawn location accuracy: median %s±%s yd|r, best ±%s yd  %s(more sightings from different sides sharpen it)|r")
            :format(WHITE, acc.median, acc.best, GRAY))
    end

    -- respawn time from witnessed respawns (Witness.lua)
    local est = ns.RespawnEstimate(npc)
    if est then
        Line(("Respawn time: %s~%s|r  (median of %d seen respawn%s%s)"):format(WHITE, ns.Clock(est.median), est.n,
            est.n == 1 and "" or "s", est.n > 1 and (", " .. ns.Clock(est.lo) .. " - " .. ns.Clock(est.hi)) or ""))
    else
        Line(GRAY .. ("Respawn time: not seen yet. Kill one, then stay within about %d yd of its spawn location, out of combat, "
            .. "until it comes back.|r"):format(math.max(5, ns.NameplateRange() - 13)))
    end

    local st = ns.DropStats(npc)
    Line(("Kills %s%d|r, sampled %s%d|r (looted or seen empty), all zones"):format(WHITE, st.kills, WHITE, st.sampled))
    local val = ns.MobValue(npc)   -- Wealth.lua
    if val then
        Line(("Value per kill: %s%s|r (%s - %s, %s prices)%s"):format(GOLD, ns.Coins(val.mean), ns.Coins(val.lo),
            ns.Coins(val.hi), (DB.priceMode == "ah") and "auction" or "vendor",
            val.extra and ("  + skinning/gathering %s per kill that had it"):format(ns.Coins(val.extra)) or ""))
    end

    -- loot change check (Drift.lua)
    local function When(t) return date("%b %d %H:%M", t) end
    if st.since then
        local r = Line(("%sUsing only kills since %s.|r  %sClick to use all kills again.|r")
            :format(GOLD, When(st.since), GRAY))
        Clickable(r, function() ns.SetSince(npc, nil) end)
    end
    local d = ns.DriftCheck(npc)
    if d then
        Line(("|cffff4040Drops look different since %s%s:|r"):format(When(d.since),
            d.newVersion and (" (new game version " .. tostring(d.ver) .. ")") or " (no game update: a hotfix?)"))
        for i = 1, math.min(4, #d.findings) do
            local f = d.findings[i]
            Line(("   %s: %d%% before (%d/%d) -> %d%% after (%d/%d)"):format(DB.itemLinks[f.id] or ns.ItemName(f.id),
                Pct(f.k1, f.n1), f.k1, f.n1, Pct(f.k2, f.n2), f.k2, f.n2))
        end
        local r = Line(("   %sClick here to use only kills since %s (older kills are kept, just not counted)|r")
            :format(GOLD, When(d.since)))
        Clickable(r, function() ns.SetSince(npc, d.since) end)
    end
    if st.sampled == 0 then
        Gap()
        Line(GRAY .. "No sampled kills yet: kill and loot some to see drops.|r")
        MobActions(npc)
        return
    end

    Gap()
    Heading("Coin")
    Line(("Average %s%s|r per kill (%d kills with known coin)"):format(WHITE, ns.Coins(st.coinSum / math.max(st.coinN, 1)), st.coinN))
    local lvls = {}
    for lv in pairs(st.byLvl) do lvls[#lvls + 1] = lv end
    table.sort(lvls)
    for _, lv in ipairs(lvls) do
        local L = st.byLvl[lv]
        local range = ""
        if L.coinMin and L.coinN > 1 then
            range = ("  range %s - %s %s(~%d%% of drops fall in it)|r"):format(ns.Coins(L.coinMin), ns.Coins(L.coinMax),
                GRAY, math.floor(ns.RangeCoverage(L.coinN) * 100))
        end
        Line(("   level %s:  %d kills,  avg %s%s"):format(lv == 0 and "?" or LevelText(lv, lv), L.n,
            L.coinN > 0 and ns.Coins(L.coinSum / L.coinN) or "?", range))
    end

    -- sort this mob's items by kind (Drops.lua)
    local own, world, quest = {}, {}, {}
    for id, it in pairs(st.items) do
        local q, kind = ns.ItemKind(id)
        local e = { id = id, k = it.k, qty = it.qty, q = q }
        if kind == "world" then
            world[#world + 1] = e
        elseif kind == "quest" then
            quest[#quest + 1] = e
        else
            own[#own + 1] = e
        end
    end
    local function ByKills(a, b) return a.k > b.k end
    table.sort(own, ByKills)
    table.sort(world, ByKills)
    local function ItemText(e)
        return DB.itemLinks[e.id] or ((ns.QUALITY_COLOR[e.q or 1] or "") .. ns.ItemName(e.id) .. "|r")
    end

    -- the mob's own drop table: how complete?
    Gap()
    Heading("Its own drops (junk, cloth, trade goods)")
    local c = ns.OwnCompleteness(npc)
    local status
    if c.T >= 30 and c.pNew < 0.01 then
        status = GREEN .. "looks complete|r"
    elseif c.pNew < 0.05 then
        status = GOLD .. "nearly complete|r"
    else
        status = ORANGE .. "still finding new items|r"
    end
    Line(("%d item types seen, ~%d estimated  ·  chance a kill brings a new one: %s%d%%|r  ·  %s")
        :format(c.S, math.floor(c.est + 0.5), WHITE, math.floor(c.pNew * 100 + 0.5), status))

    local h = NewRow()
    local hdr = { { 4, 230, "Item" }, { 238, 50, "Rate" }, { 292, 80, "95% range" }, { 376, 70, "Kills" },
        { 450, 60, "Per drop" } }
    for i, col in ipairs(hdr) do Col(h, i, col[1], col[2], GOLD .. col[3] .. "|r") end
    local list = own
    for _, e in ipairs(list) do
        local r = NewRow()
        local link = DB.itemLinks[e.id]
        local lo, hi = ns.Wilson(e.k, st.sampled)
        Col(r, 1, 4, 230, ItemText(e))
        Col(r, 2, 238, 50, Pct(e.k, st.sampled) .. "%")
        Col(r, 3, 292, 80, ("%d-%d%%"):format(math.floor(lo * 100), math.ceil(hi * 100)))
        Col(r, 4, 376, 70, ("%d/%d"):format(e.k, st.sampled))
        Col(r, 5, 450, 60, ("x%.1f"):format(e.qty / e.k))
        if link then
            Clickable(r, function() if IsModifiedClick("CHATLINK") then ChatEdit_InsertLink(link) end end,
                function() GameTooltip:SetHyperlink(link) end)
        end
    end
    if #list == 0 then Line(GRAY .. "None recorded yet.|r") end

    -- random world drops: pooled over every mob at this mob's levels
    local lo, hi = mob and mob.minLvl, mob and mob.maxLvl
    if not lo then   -- not seen in this zone: the levels of its kills
        for lv in pairs(st.byLvl) do
            if lv > 0 then lo, hi = math.min(lo or lv, lv), math.max(hi or lv, lv) end
        end
    end
    if lo and hi and lo > 0 then
        local pool = ns.WorldPool(lo, hi)
        Gap()
        Heading(("Random world drops (gear, recipes) at level %s"):format(LevelText(lo, hi)))
        Line(GRAY .. ("Shared by every mob of these levels, so all their kills count: %d sampled kills."):format(pool.T) .. "|r")
        for q = 0, 4 do
            local b = pool.byQ[q]
            if b or q >= 2 then
                local k = b and b.k or 0
                local plo, phi = ns.Wilson(k, pool.T)
                local qn = ns.QUALITY_COLOR[q] .. ns.QUALITY_NAME[q] .. "|r"
                if k > 0 then
                    Line(("   %s: %s%.1f%%|r of kills (%.1f-%.1f%%), %d different item%s seen"):format(qn, WHITE,
                        k / pool.T * 100, plo * 100, phi * 100, b.n, b.n == 1 and "" or "s"))
                elseif pool.T > 0 then
                    Line(("   %s: none in %d kills %s(under %.1f%%)|r"):format(qn, pool.T, GRAY, phi * 100))
                end
            end
        end
        if #world > 0 then
            local names = {}
            for i = 1, math.min(8, #world) do names[#names + 1] = ItemText(world[i]) end
            Line("   From this mob: " .. table.concat(names, ", ") .. (#world > 8 and (" +" .. (#world - 8)) or ""))
        end
    end

    if #quest > 0 then
        Gap()
        Heading("Quest items (only while on the quest; not counted as value)")
        local names = {}
        for _, e in ipairs(quest) do names[#names + 1] = ("%s %d%%"):format(ItemText(e), Pct(e.k, st.sampled)) end
        Line(table.concat(names, ", "))
    end

    local ex = {}
    for id, q in pairs(st.extra) do ex[#ex + 1] = ("%s x%d"):format(DB.itemLinks[id] or ns.ItemName(id), q) end
    if #ex > 0 then
        Gap()
        Heading("Second loot (skinning etc)")
        Line(table.concat(ex, ", "))
    end
    if st.sampled < 30 then
        Gap()
        Line(ORANGE .. "Fewer than 30 sampled kills: rates are rough.|r")
    end
    MobActions(npc)
end

------------------------------------------------------------------------------------------------------
-- Wealth page (Wealth.lua): zones ranked by what they are worth to farm

local function DrawWealth()
    local DB = ns.DB
    zoneText:SetText("Wealth")
    local mode = DB.priceMode or "vendor"
    Heading("Where to farm: zones ranked by gold per hour for this character")
    local pr = Line(("Prices: %s%s|r  %s(click to use %s prices)|r"):format(WHITE,
        mode == "ah" and ("auction house - " .. (ns.AHSourceName() or "no auction addon found, vendor prices used"))
            or "vendor", GRAY, mode == "ah" and "vendor" or "auction house"))
    Clickable(pr, function()
        DB.priceMode = mode == "ah" and "vendor" or "ah"
        ns.Changed()
        ns.RefreshUI(true)
    end)
    local ex = Line(("Skinning / gathering from mobs: %s|r  %s(click to %s)|r"):format(
        DB.wealthExtra and (GREEN .. "included") or (WHITE .. "not included"), GRAY,
        DB.wealthExtra and "leave it out" or "include it"))
    Clickable(ex, function()
        DB.wealthExtra = not DB.wealthExtra
        ns.Changed()
        ns.RefreshUI(true)
    end)
    local pace, sessions, measured = ns.KillPace()
    local who = UnitName("player") or "you"
    if measured then
        Line(("Your pace (%s): %s%d kills per hour|r, measured over %d farming session%s"):format(who, WHITE,
            pace, sessions, sessions == 1 and "" or "s"))
    else
        Line(("Your pace (%s): %s%d kills per hour (assumed)|r  %s- farm 10+ minutes on this character to measure it|r")
            :format(who, WHITE, pace, GRAY))
    end

    Gap()
    local list = ns.WealthRanking()
    if #list == 0 then
        Line(GRAY .. "No zones with spawn locations yet.|r")
        return
    end
    local h = NewRow()
    local hdr = { { 4, 150, "Zone" }, { 158, 96, "Gold / hour" }, { 258, 70, "Per kill" }, { 332, 76, "Supply / hr" },
        { 412, 84, "Holds" }, { 500, 56, "Known" } }
    for i, c in ipairs(hdr) do Col(h, i, c[1], c[2], GOLD .. c[3] .. "|r") end
    for _, w in ipairs(list) do
        local r = NewRow()
        Col(r, 1, 4, 150, w.name)
        Col(r, 2, 158, 96, w.goldHr and (GOLD .. ns.Coins(w.goldHr) .. "|r") or (GRAY .. "no kills yet|r"))
        Col(r, 3, 258, 70, w.perKill and ns.Coins(w.perKill) or "-")
        Col(r, 4, 332, 76, ("%d kills"):format(w.supply))
        Col(r, 5, 412, 84, w.holds > 0 and ns.Coins(w.holds) or "-")
        Col(r, 6, 500, 56, Pct(w.known * 100, 100) .. "%")
        Clickable(r, function()
            selMap, page = w.map, "zone"
            ns.RefreshUI(true)
        end, function()
            GameTooltip:SetText(w.name)
            if w.goldHr then
                GameTooltip:AddLine(("Gold per hour: %s (likely %s - %s)"):format(ns.Coins(w.goldHr), ns.Coins(w.goldHrLo),
                    ns.Coins(w.goldHrHi)), 1, 0.82, 0)
                GameTooltip:AddLine(("At %d kills per hour: %s"):format(w.kph, w.kph < w.pace
                    and "the zone can't respawn mobs faster than this" or "your pace"), 0.8, 0.8, 0.8, true)
            end
            GameTooltip:AddLine(("%d spawn locations, about %d kills per hour possible"):format(w.locs, w.supply), 0.8, 0.8, 0.8)
            if w.assumedRespawn > 0 then
                GameTooltip:AddLine(("%d of them with a respawn time not seen yet (5 min assumed)"):format(w.assumedRespawn),
                    0.6, 0.6, 0.6, true)
            end
            local shown = 0
            for _, m in ipairs(w.mobs) do
                if m.mean and shown < 4 then
                    shown = shown + 1
                    GameTooltip:AddDoubleLine(("%s (%d)"):format(m.name, m.locs), ns.Coins(m.mean) .. " per kill",
                        1, 1, 1, 1, 0.82, 0)
                end
            end
            GameTooltip:AddLine("Click for the zone page.", 0.6, 0.6, 0.6)
        end)
    end
    Gap()
    Line(GRAY .. "Gold / hour = the lower of your pace and the zone's supply, times its average value per kill.|r")
    Line(GRAY .. "Supply = kills per hour its spawn locations can produce.  Holds = every mob in it, killed once.|r")
    Line(GRAY .. "Known = share of its spawn locations whose mobs you have looted (only those count).|r")
end

------------------------------------------------------------------------------------------------------
-- Archive page

local selArchive
local archivePane, archiveName, archiveSel

local function DrawArchive()
    local list = ns.Archives() or {}
    if selArchive then
        local found
        for _, a in ipairs(list) do if a == selArchive then found = true end end
        if not found then selArchive = nil end
    end
    archiveSel:SetText(selArchive and ("Selected: |cffffd100" .. selArchive.name .. "|r") or (GRAY .. "Click an archive below to select it.|r"))

    if #list == 0 then
        Line(GRAY .. "No archives yet. Type a name above and click Save to keep a copy of your current data.|r")
        return
    end
    local h = NewRow()
    local hdr = { { 4, 220, "Name" }, { 228, 100, "Saved" }, { 332, 92, "Game version" }, { 428, 40, "Zones" },
        { 470, 40, "Mobs" }, { 512, 46, "Kills" } }
    for i, c in ipairs(hdr) do Col(h, i, c[1], c[2], GOLD .. c[3] .. "|r") end
    for i = #list, 1, -1 do   -- newest first
        local a = list[i]
        local r = NewRow()
        local mark = a == selArchive and "|cff00e5ff> |r" or ""
        Col(r, 1, 4, 220, mark .. (a.auto and GRAY or WHITE) .. a.name .. "|r")
        Col(r, 2, 228, 100, date("%b %d %H:%M", a.t))
        Col(r, 3, 332, 92, a.ver or "?")
        Col(r, 4, 428, 40, a.sum and a.sum.zones or "?")
        Col(r, 5, 470, 40, a.sum and a.sum.mobs or "?")
        Col(r, 6, 512, 46, a.sum and a.sum.kills or "?")
        Clickable(r, function()
            selArchive = a
            ns.RefreshUI(true)
        end, function()
            GameTooltip:SetText(a.name)
            if a.sum then
                GameTooltip:AddLine(("%d zones, %d kinds of mob, %d mobs seen, %d kills"):format(a.sum.zones, a.sum.mobs,
                    a.sum.sightings, a.sum.kills), 1, 1, 1)
            end
            if a.auto then GameTooltip:AddLine("Automatic (only the newest 5 are kept)", 0.6, 0.6, 0.6) end
        end)
    end
    Gap()
    Line(GRAY .. "Restore = replace your current data with the archive.  Merge = add the archive to your current data|r")
    Line(GRAY .. "(mobs and kills seen in both count once).  Grey names are automatic archives made before resets.|r")
end

local function BuildArchivePane(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetPoint("TOPLEFT", optionsPane, "BOTTOMLEFT", 0, -6)
    p:SetWidth(WIDTH - 50)
    p:SetHeight(84)
    p:Hide()
    local head = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetPoint("TOPLEFT", 8, -2)
    head:SetText("Archives  |cff9d9d9d(saved copies of your data: restore, merge or delete)|r")

    local eb = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
    eb:SetSize(250, 20)
    eb:SetPoint("TOPLEFT", 8, -24)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(60)
    eb:SetScript("OnEscapePressed", eb.ClearFocus)
    eb:SetScript("OnEnterPressed", eb.ClearFocus)
    archiveName = eb
    local save = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    save:SetSize(170, 22)
    save:SetPoint("LEFT", eb, "RIGHT", 8, 0)
    save:SetText("Save current data")
    save:SetScript("OnClick", function()
        local name = strtrim(eb:GetText() or "")
        if name == "" then name = "Archive " .. date("%b %d %H:%M") end
        selArchive = ns.ArchiveSave(name)
        eb:SetText("")
        eb:ClearFocus()
        Say("saved archive \"" .. name .. "\".")
        ns.RefreshUI(true)
    end)
    local hint = p:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", save, "RIGHT", 8, 0)
    hint:SetText("(name optional)")

    local function Act(text, x, w, fn)
        local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        b:SetSize(w, 22)
        b:SetPoint("TOPLEFT", x, -54)
        b:SetText(text)
        b:SetScript("OnClick", function()
            if not selArchive then
                Say("select an archive in the list first.")
                return
            end
            fn(selArchive)
        end)
    end
    Act("Restore", 4, 90, function(a)
        ns.Confirm(("Restore |cffffd100%s|r?\n\nYour current data is replaced by this archive (the archive itself is kept)."
            .. "\n\n|cff9d9d9dYour current data is saved first as an automatic archive, so this can be undone.|r"):format(a.name),
            "Restore", function()
                ns.ArchiveRestore(a)
                Say("restored \"" .. a.name .. "\".")
                ns.RefreshUI(true)
            end)
    end)
    Act("Merge into current", 98, 150, function(a)
        ns.Confirm(("Merge |cffffd100%s|r into your current data?\n\nMobs and kills that are in both count once; spawn locations "
            .. "are rebuilt from all sightings. Ignored mobs are left out.\n\n|cff9d9d9dYour current data is saved first as an "
            .. "automatic archive, so this can be undone.|r"):format(a.name), "Merge", function()
                local added = ns.ArchiveMerge(a)
                Say(("merged \"%s\": %d new mob sightings, %d new kills."):format(a.name, added.sightings, added.kills))
                ns.RefreshUI(true)
            end)
    end)
    Act("Delete", 252, 80, function(a)
        ns.Confirm(("Delete the archive |cffffd100%s|r?\n\nThis cannot be undone. Your current data is not affected."):format(a.name),
            "Delete", function()
                ns.ArchiveDelete(a)
                selArchive = nil
                ns.RefreshUI(true)
            end)
    end)
    archiveSel = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    archiveSel:SetPoint("TOPLEFT", 340, -58)
    archiveSel:SetPoint("RIGHT", p, "RIGHT", -4, 0)
    archiveSel:SetJustifyH("LEFT")
    archiveSel:SetWordWrap(false)
    return p
end

------------------------------------------------------------------------------------------------------
-- Options pane

local exportAll = false

local function BuildOptions(parent)
    local p = CreateFrame("Frame", nil, parent)
    p:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
    p:SetWidth(WIDTH - 50)
    p:Hide()

    local y = -4
    local function Check(label, key)
        local cb = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
        cb:SetPoint("TOPLEFT", 4, y)
        cb:SetSize(24, 24)
        local t = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        t:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        t:SetText(label)
        cb:SetScript("OnShow", function(self) self:SetChecked(ns.DB[key] and true or false) end)
        cb:SetScript("OnClick", function(self)
            ns.DB[key] = self:GetChecked() and true or false
            ns.Changed()
        end)
        y = y - 26
        return cb
    end
    local function Label(text)
        local t = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        t:SetPoint("TOPLEFT", 8, y - 6)
        t:SetText(text)
        y = y - 24
    end
    local function Button(text, x, w, onClick)
        local b = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", x, y)
        b:SetSize(w, 22)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end

    Label("Map")
    Check("Show the survey overlay on the world map", "showMap")
    Check("Also shade visited squares (green = done, grey = waiting for respawns)", "showGrid")
    Check("Wealth heatmap: confirmed spawn locations by gold per hour (map and minimap)", "wealthHeat")
    Label("Interface")
    Check("Chat message for each new spawn location", "announce")
    Check("Show the guide tracker (what to do next in this zone)", "showGuide")

    Label("Export (opens a box to copy from)")
    local allBox = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
    allBox:SetPoint("TOPLEFT", 4, y)
    allBox:SetSize(24, 24)
    allBox:SetScript("OnClick", function(self) exportAll = self:GetChecked() and true or false end)
    local allText = p:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    allText:SetPoint("LEFT", allBox, "RIGHT", 4, 0)
    allText:SetText("All zones (otherwise the zone shown on the Zone page)")
    y = y - 30
    local function Scope() return not exportAll and selMap or nil end
    Button("Sightings", 8, 130, function() ns.Export(Scope()) end)
    Button("Spawn locations", 146, 130, function() ns.ExportPoints(Scope()) end)
    Button("Kills & loot", 284, 130, function() ns.ShowText(ns.LootCsv(Scope())) end)
    y = y - 32

    -- everything below goes into a second panel, placed under the archive list (0.33.1)
    p:SetHeight(-y + 4)
    local main = p
    p = CreateFrame("Frame", nil, parent)
    p:SetWidth(WIDTH - 50)
    p:Hide()
    y = -4

    Label("Reset  |cff9d9d9d(your data is saved as an automatic archive first; a single mob: its page)|r")
    Button("Reset this zone's data", 8, 200, function()
        if not selMap then return end
        local zname = ns.DB.zones[selMap] and ns.DB.zones[selMap].name or ("map " .. selMap)
        ns.Confirm(("Reset all data for |cffffd100%s|r?\n\nIts sightings, spawn locations, visited squares and kills are removed."
            .. "\n\n|cff9d9d9dYour current data is saved first as an automatic archive (Options page, Archives), so this can be undone.|r")
            :format(zname), "Reset " .. zname, function()
                ns.ResetData(selMap)
                Say("reset all data for " .. zname .. ".")
                selMap = nil
                page = "zone"
                ns.RefreshUI(true)
            end)
    end)
    Button("Reset ALL data", 216, 200, function()
        ns.Confirm("Reset |cffff4040ALL|r farming data, in every zone?\n\nSettings and archives are kept."
            .. "\n\n|cff9d9d9dYour current data is saved first as an automatic archive (Options page, Archives), so this can be undone.|r",
            "Reset everything", function()
                ns.ResetData(nil)
                Say("all data cleared.")
                selMap = nil
                page = "zone"
                ns.RefreshUI(true)
            end)
    end)
    y = y - 28
    -- ignored mobs (set from a mob's page): un-ignore them all
    local function IgnoredText()
        local names = {}
        for npc, name in pairs(ns.DB.ignore or {}) do names[#names + 1] = type(name) == "string" and name or npc end
        table.sort(names)
        return #names, table.concat(names, ", ")
    end
    local unignore = Button("", 8, 200, function(self)
        ns.UnignoreAll()
        self:SetText("Un-ignore all mobs (0)")
    end)
    unignore:SetScript("OnShow", function(self) self:SetText(("Un-ignore all mobs (%d)"):format((IgnoredText()))) end)
    unignore:SetScript("OnEnter", function(self)
        local n, names = IgnoredText()
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Ignored mobs")
        GameTooltip:AddLine(n > 0 and names or "none", 1, 1, 1, true)
        GameTooltip:AddLine("They start being recorded again; their old data stays removed.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    unignore:SetScript("OnLeave", function() GameTooltip:Hide() end)
    p:SetHeight(-y + 28)
    return main, p
end

------------------------------------------------------------------------------------------------------
-- Window

function ns.RefreshUI(force)
    if not (win and win:IsVisible()) then return end
    local now = GetTime()
    if not force and ns.Version() == lastVersion and now - lastDraw < 5 then return end
    lastVersion, lastDraw = ns.Version(), now

    backBtn:SetShown(page == "mob")
    win.prev:SetShown(page == "zone")
    win.next:SetShown(page == "zone")
    -- the Options page: its settings and the archive controls sit above the rows (the archive list)
    local opts = page == "options"
    optionsPane:SetShown(opts)
    archivePane:SetShown(opts)
    rowTop = opts and (optionsPane:GetHeight() + 6 + archivePane:GetHeight() + 4) or 0
    rowBottom = opts and (resetPane:GetHeight() + 10) or 0
    resetPane:SetShown(opts)
    scroll:Show()
    searchDrawn = false   -- DrawZone sets it when it places the Items search box
    used = 0
    if opts then
        zoneText:SetText("Options")
        DrawArchive()
        resetPane:ClearAllPoints()   -- under the archive list
        resetPane:SetPoint("TOPLEFT", content, "TOPLEFT", 0, -(rowTop + used * ROW_H + 10))
    elseif page == "wealth" then
        DrawWealth()
    elseif page == "mob" and selNpc then
        DrawMob()
    else
        DrawZone()
    end
    -- hide the search box only when this page didn't draw it: hiding an EditBox drops its keyboard focus,
    -- so a hide-then-show on every redraw would hand keys back to the game while typing
    if itemSearch and not searchDrawn then itemSearch:Hide() end
    EndRows()
end

-- Opening the tab: show the zone you're in, and leave a mob's page.
local function OnShown()
    local here = C_Map.GetBestMapForUnit("player")
    if here and (ns.DB.zones[here] or ns.DB.cells[here]) then selMap = here end
    if page == "mob" then page = "zone" end
    ns.RefreshUI(true)
end

-- Built inside the /p13 Farming tab's page (until 0.33 this was its own window, WIDTH x HEIGHT).
local function Build(parent)
    win = CreateFrame("Frame", nil, parent)
    win:SetPoint("TOPLEFT", 0, -4)
    win:SetPoint("BOTTOMRIGHT", 0, 0)

    local TOP = -8   -- the row of page buttons (was -36 under the old window's title)
    local function TabButton(text, x, onClick)
        local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
        b:SetPoint("TOPLEFT", x, TOP)
        b:SetSize(78, 22)
        b:SetText(text)
        b:SetScript("OnClick", onClick)
        return b
    end
    TabButton("Zone", 12, function() page = "zone"; ns.RefreshUI(true) end)
    TabButton("Wealth", 94, function() page = "wealth"; ns.RefreshUI(true) end)
    TabButton("Options", 176, function() page = "options"; ns.RefreshUI(true) end)
    backBtn = TabButton("< Back", 258, function() page = "zone"; ns.RefreshUI(true) end)

    local function Step(dir)
        local maps = Maps()
        if #maps == 0 then return end
        local i = 1
        for j, m in ipairs(maps) do if m == selMap then i = j end end
        selMap = maps[(i - 1 + dir) % #maps + 1]
        ns.RefreshUI(true)
    end
    win.prev = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.prev:SetSize(24, 22)
    win.prev:SetPoint("TOPRIGHT", -200, TOP)
    win.prev:SetText("<")
    win.prev:SetScript("OnClick", function() Step(-1) end)
    win.next = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    win.next:SetSize(24, 22)
    win.next:SetPoint("TOPRIGHT", -14, TOP)
    win.next:SetText(">")
    win.next:SetScript("OnClick", function() Step(1) end)
    zoneText = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    zoneText:SetPoint("LEFT", win.prev, "RIGHT", 4, 0)
    zoneText:SetPoint("RIGHT", win.next, "LEFT", -4, 0)
    zoneText:SetWordWrap(false)

    scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, TOP - 30)
    scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(WIDTH - 50, 1)
    scroll:SetScrollChild(content)

    optionsPane, resetPane = BuildOptions(content)
    archivePane = BuildArchivePane(content)

    local poll = 0
    win:SetScript("OnUpdate", function(_, dt)
        poll = poll + dt
        if poll >= 1 then
            poll = 0
            ns.RefreshUI(false)
        end
    end)
    -- (win stays shown; it is visible whenever the Farming tab is, and its OnShow fires each time)
    win:SetScript("OnShow", OnShown)
end

-- /p13 > Farming. Built the first time the tab is shown: when /p13's window is made (ADDON_LOADED),
-- the farm data (ns.DB, Core.lua) may not be set up yet.
ns.customPages.farm = function(parent)
    parent:HookScript("OnShow", function()
        if win or not ns.DB then return end
        Build(parent)
        OnShown()
    end)
end

-- Opens /p13 on the Farming tab, or closes it if that's what is showing (/p13 farm, shift-click on the
-- P13 minimap button, right-click on the farm tracker).
function ns.ToggleUI()
    local f = ns.optionsFrame
    if not f then return end
    if f:IsShown() and win and win:IsVisible() then
        f:Hide()
        return
    end
    f:Show()
    if ns.SelectOptionsTab then ns.SelectOptionsTab("Farming") end
end
