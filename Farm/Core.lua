-- P13Tweaks farming (Farm/*.lua; was the separate 0xFarm addon until 0.33): logs every creature you see
-- (nameplates, target, mouseover) once per GUID. Data: P13TweaksDB.farm (ns.DB) and P13TweaksDB.farmArchives.
--
-- A creature GUID is Creature-0-server-instance-zoneUID-npcID-spawnUID; the full GUID identifies one
-- individual mob, so a mob seen again is not counted twice. A respawned mob gets a new GUID.
--
-- Addons can't read a creature's position, only the player's. Each mob stores where YOU were, plus
-- err = how far away it can have been: ~10 yd or ~28 yd (CheckInteractDistance 3 / 4, out of combat
-- only), else nameplate range, else 100. Whenever it is seen closer than before, its position and err
-- are replaced (near = err <= 10). last = when it was last seen alive (Survey.lua uses it to tell
-- mobs alive at the same time apart).
--
-- On this client GUIDs, names and positions can be "secret" values that may not be compared or used
-- as table keys; anything secret is skipped.

local ADDON, ns = ...
local DB

local function Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function Round(v, d)
    if not v then return nil end
    local m = 10 ^ (d or 0)
    return math.floor(v * m + 0.5) / m
end

local function Say(msg) ns:Print(msg) end

-- Where the player is: map id + map % coords, and world yards + instance id.
local function Where()
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return nil end
    local mx, my
    local p = C_Map.GetPlayerMapPosition(map, "player")
    if p then mx, my = p:GetXY() end
    local wx, wy, _, inst = UnitPosition("player")
    if Secret(mx, my) then mx, my = nil, nil end
    if Secret(wx, wy, inst) then wx, wy, inst = nil, nil, nil end
    return map, mx, my, wx, wy, inst
end

local function InRange(unit, index)
    local ok, r = pcall(CheckInteractDistance, unit, index)
    return ok and r == true
end

-- How far away (yards) the unit can be at most, and whether the distance checks ran (they don't in
-- combat; then "far" says nothing about it being beyond 28 yd).
local function ErrorYards(unit)
    local ok, plate = pcall(C_NamePlate.GetNamePlateForUnit, unit)
    local far = 100
    if ok and plate then far = math.max(tonumber(GetCVar("nameplateMaxDistance")) or 41, 20) end
    if InCombatLockdown() then return far, false end
    if InRange(unit, 3) then return 10, true end   -- duel range
    if InRange(unit, 4) then return 28, true end   -- follow range
    return far, true
end

local function SetPos(s, mx, my, wx, wy, inst)
    s.x, s.y = Round(mx and mx * 100, 2), Round(my and my * 100, 2)
    s.wx, s.wy, s.inst = Round(wx, 1), Round(wy, 1), inst
end

-- Only mobs you can attack, and not critters: friendly NPCs (quest givers, vendors, your own guards)
-- are skipped. Checked at each sighting, so a mob that turns hostile later is recorded from then on.
-- Opposite-faction guards are attackable and can't be told apart from other hostile mobs, so they stay.
-- Creature types are localized: the critter check matches the English client only.
local NOT_FARMABLE_TYPES = { ["Critter"] = true, ["Non-combat Pet"] = true, ["Wild Pet"] = true }

-- Returns farmable, creature type (e.g. "Beast"; nil if unknown). Mobs on the ignore list
-- (P13TweaksDB.farm.ignore[npcID], set from a mob's page) are never farmable.
local function Farmable(unit, npc)
    if DB.ignore and DB.ignore[npc] then return false end
    local ok, can = pcall(UnitCanAttack, "player", unit)
    if not ok or Secret(can) or not can then return false end
    local ctype = UnitCreatureType(unit)
    if Secret(ctype) then ctype = nil end
    if ctype and NOT_FARMABLE_TYPES[ctype] then return false, ctype, "critter" end
    return true, ctype
end

-- Whether any data for this kind of mob is stored (sightings in any zone, or kills).
local function HasData(npc)
    for _, zone in pairs(DB.zones) do
        if zone.mobs[npc] then return true end
    end
    for _, r in ipairs(DB.kills or {}) do
        if r.npc == npc then return true end
    end
    return false
end

-- Removes one kind of mob from every zone: sightings, spawn points and kills.
local function RemoveMob(npc)
    for map, zone in pairs(DB.zones) do
        local mob = zone.mobs[npc]
        if mob then
            zone.count = zone.count - mob.count
            DB.total = DB.total - mob.count
            zone.mobs[npc] = nil
        end
        if DB.points and DB.points[map] then DB.points[map][npc] = nil end
    end
    if DB.respawns then DB.respawns[npc] = nil end
    if DB.kills then
        local keep = {}
        for _, r in ipairs(DB.kills) do
            if r.npc ~= npc then keep[#keep + 1] = r end
        end
        DB.kills = keep
        ns.LootInit()   -- rebuild its GUID index
    end
end

-- Ignore list: the mob's data is removed and it is never recorded again (until un-ignored).
-- why = text for the chat message (nil = ignored by hand).
function ns.IgnoreMob(npc, name, why)
    ns.AutoArchive("ignoring " .. (name or npc))
    DB.ignore = DB.ignore or {}
    DB.ignore[npc] = name or true
    RemoveMob(npc)
    if ns.heat and ns.heat.npc == npc then ns.heat, ns.heatKey = nil, nil end
    ns.Changed()
    if why then
        Say(("removed %s: %s. It is on the ignore list now (Options page: un-ignore)."):format(name or npc, why))
    else
        Say(("ignoring %s from now on (its data was removed). Options page: un-ignore."):format(name or npc))
    end
end

-- Removes one mob's data everywhere without ignoring it (it keeps being recorded).
function ns.ResetMob(npc, name)
    ns.AutoArchive("resetting " .. (name or npc))
    RemoveMob(npc)
    ns.Changed()
end

function ns.UnignoreAll()
    DB.ignore = {}
    ns.Changed()
end

-- Removes mob types logged by versions before 0.8 that turned out not to be attackable.
local function PurgeUnfarmable()
    local removed = 0
    for map, zone in pairs(DB.zones) do
        for npc, mob in pairs(zone.mobs) do
            if mob.hostile == false or (DB.ignore and DB.ignore[npc]) then
                zone.count = zone.count - mob.count
                DB.total = DB.total - mob.count
                zone.mobs[npc] = nil
                if DB.points and DB.points[map] then DB.points[map][npc] = nil end
                removed = removed + 1
            end
        end
    end
    if removed > 0 then
        Say(("removed %d kinds of non-attackable NPCs from the data."):format(removed))
    end
end

local function Record(unit, src)
    if not UnitExists(unit) or UnitIsPlayer(unit) or UnitPlayerControlled(unit) then return end
    local guid = UnitGUID(unit)
    if not guid or Secret(guid) then return end
    local kind, _, _, _, _, npc = strsplit("-", guid)
    if (kind ~= "Creature" and kind ~= "Vehicle") or not npc then return end
    local farmable, ctype, why = Farmable(unit, npc)
    if not farmable then
        -- recorded earlier (before the critter check, or while the game called it something else),
        -- now reported as a critter: clean it out
        if why == "critter" and HasData(npc) then
            local name = UnitName(unit)
            if not name or Secret(name) then name = nil end
            ns.IgnoreMob(npc, name, "the game reports it as a " .. ctype)
        end
        return
    end

    local map, mx, my, wx, wy, inst = Where()
    if not map then return end
    local err, checked = ErrorYards(unit)
    local dead = UnitIsDead(unit)
    if Secret(dead) then dead = false end
    -- a precision clue needs the mob standing at its spot: alive and not fighting (Precision.lua)
    local okC, fighting = pcall(UnitAffectingCombat, unit)
    local still = not dead and okC and not Secret(fighting) and not fighting

    local zone = DB.zones[map]
    if not zone then
        local info = C_Map.GetMapInfo(map)
        zone = { name = info and info.name or ("map " .. map), count = 0, mobs = {} }
        DB.zones[map] = zone
    end

    local mob = zone.mobs[npc]
    if not mob then
        mob = { count = 0, spawns = {} }
        zone.mobs[npc] = mob
    end
    if ctype then mob.ctype = ctype end   -- creature type as the game reports it ("Beast", "Humanoid"...)
    if not mob.name then
        local name = UnitName(unit)
        if name and not Secret(name) and name ~= "" and name ~= UNKNOWNOBJECT then mob.name = name end
    end
    local lvl = UnitLevel(unit)
    if lvl and not Secret(lvl) and lvl > 0 then
        mob.minLvl = math.min(mob.minLvl or lvl, lvl)
        mob.maxLvl = math.max(mob.maxLvl or lvl, lvl)
    end
    if mob.hostile == nil then
        local h = UnitCanAttack("player", unit)
        if not Secret(h) then mob.hostile = h and true or false end
    end
    if not mob.class then
        local c = UnitClassification(unit)
        if c and not Secret(c) then mob.class = c end
    end

    local s = mob.spawns[guid]
    if s and not s.lvl and lvl and not Secret(lvl) and lvl ~= 0 then s.lvl = lvl end
    if s then
        if not dead then s.last = time() end
        if err < (s.err or 45) then   -- seen closer than before
            SetPos(s, mx, my, wx, wy, inst)
            s.err, s.near = err, err <= 10
            ns.Upgrade(map, npc, s, mob)
        end
        ns.AddClue(map, npc, guid, s, err, checked, still, wx, wy, inst)
        return
    end

    local now = time()
    s = { t = now, last = now, src = src, err = err, near = err <= 10, ver = ns.GameVersion() }
    if lvl and not Secret(lvl) and lvl ~= 0 then s.lvl = lvl end   -- -1 = "??"
    SetPos(s, mx, my, wx, wy, inst)
    mob.spawns[guid] = s
    mob.count = mob.count + 1
    zone.count = zone.count + 1
    DB.total = DB.total + 1
    -- decide before Observe: did it just appear (spawn) rather than come into range? (Witness.lua)
    local appeared = src == "nameplate" and not dead and ns.CanWitness(err)
    local isNewPoint = ns.Observe(map, npc, guid, s, mob)
    if appeared then ns.WitnessSpawn(map, npc, guid, s, mob, isNewPoint) end
    ns.AddClue(map, npc, guid, s, err, checked, still, wx, wy, inst)
    if DB.announce and isNewPoint then
        Say(("new spawn location: %s (%s)  @ %.1f, %.1f  ±%d yd"):format(mob.name or "?", npc,
            s.x or 0, s.y or 0, err))
    end
end

-- Every second: mark the map cell you're in (Survey.lua), then, out of combat, re-check visible
-- nameplates (keeps each mob's last-seen time current and catches mobs that are now closer).
local function Sweep()
    if not DB then return end
    ns.MarkHere()
    ns.LootTick()
    if InCombatLockdown() then return end
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then Record(unit, "nameplate") end
    end
end

------------------------------------------------------------------------------------------------------
-- Export window

local exportFrame
local function ShowText(text)
    if not exportFrame then
        local f = CreateFrame("Frame", "P13FarmExport", UIParent, "BackdropTemplate")
        f:SetSize(700, 420)
        f:SetPoint("CENTER")
        f:SetFrameStrata("FULLSCREEN_DIALOG")   -- above the /p13 window (DIALOG), where it's opened from
        f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 } })
        f:SetBackdropColor(0, 0, 0, 0.9)
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)

        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10)
        title:SetText("Farming export - Ctrl+A, Ctrl+C")

        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -2, -2)

        local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 12, -32)
        sf:SetPoint("BOTTOMRIGHT", -32, 12)
        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetAutoFocus(false)
        eb:SetFontObject(ChatFontNormal)
        eb:SetWidth(650)
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        sf:SetScrollChild(eb)
        f.edit = eb
        tinsert(UISpecialFrames, "P13FarmExport")
        exportFrame = f
    end
    exportFrame.edit:SetText(text)
    exportFrame:Show()
    exportFrame.edit:SetFocus()
    exportFrame.edit:HighlightText()
end

local function Csv(v)
    if v == nil then return "" end
    v = tostring(v)
    if v:find('[,"]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
end

local function Export(onlyMap)
    local rows = { "mapID,zone,npcID,name,minLvl,maxLvl,class,hostile,mapX,mapY,worldX,worldY,instance,near,source,firstSeen,guid" }
    for map, zone in pairs(DB.zones) do
        if not onlyMap or map == onlyMap then
            for npc, mob in pairs(zone.mobs) do
                for guid, s in pairs(mob.spawns) do
                    rows[#rows + 1] = table.concat({ map, Csv(zone.name), npc, Csv(mob.name), Csv(mob.minLvl),
                        Csv(mob.maxLvl), Csv(mob.class), Csv(mob.hostile), Csv(s.x), Csv(s.y), Csv(s.wx),
                        Csv(s.wy), Csv(s.inst), Csv(s.near), Csv(s.src), Csv(s.t), guid }, ",")
                end
            end
        end
    end
    ShowText(table.concat(rows, "\n"))
end

local function ExportPoints(onlyMap)
    local rows = { "mapID,zone,pointID,npcID,name,confidence,accuracyYards,mobsSeen,mapX,mapY,worldX,worldY,instance,firstSeen,lastSeen" }
    for map, pts in pairs(DB.points) do
        if not onlyMap or map == onlyMap then
            local zone = DB.zones[map]
            for npc, list in pairs(pts) do
                local mob = zone and zone.mobs[npc]
                for id, p in pairs(list) do
                    rows[#rows + 1] = table.concat({ map, Csv(zone and zone.name), id, npc, Csv(mob and mob.name),
                        ns.Confidence(p), Csv(ns.PointAcc(p)), #p.gl, Csv(Round(p.x, 2)), Csv(Round(p.y, 2)),
                        Csv(Round(p.wx, 1)), Csv(Round(p.wy, 1)), Csv(p.inst), Csv(p.first), Csv(p.last) }, ",")
                end
            end
        end
    end
    ShowText(table.concat(rows, "\n"))
end

------------------------------------------------------------------------------------------------------
-- Slash commands

local function Pct(a, b) return b > 0 and math.floor(a / b * 100 + 0.5) or 0 end

local function ZoneSummary()
    local map = C_Map.GetBestMapForUnit("player")
    local zone = map and DB.zones[map]
    if not zone then Say("nothing logged in this zone yet.") return end
    local st = ns.Stats(map)
    Say(("%s (map %d)"):format(zone.name, map))
    print(("   covered %d%% (%d of %d squares)  |  done %d%% of visited  |  revisit now: %d")
        :format(Pct(st.visited, st.zoneCells), st.visited, st.zoneCells, Pct(st.done, st.visited), st.ready))
    print(("   %d spawn locations: |cff4dff4d%d confirmed|r, |cffffffff%d likely|r, |cffff8000%d candidates|r  |  %d mobs seen%s")
        :format(st.points, st.confirmed, st.likely, st.candidate, zone.count,
        st.recentN > 0 and ("  |  last %d: %d%% repeats"):format(st.recentN, Pct(st.repeats, st.recentN)) or ""))

    local points = DB.points[map] or {}
    local list = {}
    for npc, mob in pairs(zone.mobs) do
        local e = { npc = npc, mob = mob, pts = 0, confirmed = 0, likely = 0, candidate = 0 }
        for _, p in pairs(points[npc] or {}) do
            e.pts = e.pts + 1
            local c = ns.Confidence(p)
            e[c] = e[c] + 1
        end
        list[#list + 1] = e
    end
    table.sort(list, function(a, b) return a.pts > b.pts end)
    for _, e in ipairs(list) do
        local m = e.mob
        local lvl = m.minLvl and (m.minLvl == m.maxLvl and m.minLvl or (m.minLvl .. "-" .. m.maxLvl)) or "?"
        print(("   %3d locations  %s [%s] lvl %s  (%d/%d/%d, %d seen)"):format(e.pts, m.name or "?", e.npc, lvl,
            e.confirmed, e.likely, e.candidate, m.count))
    end
end

-- Clears one map's data, or everything (map = nil).
local function ResetData(map)
    ns.AutoArchive(map and ("resetting " .. ((DB.zones[map] and DB.zones[map].name) or ("map " .. map))) or "resetting all data")
    if not map then
        DB.zones, DB.total, DB.respawns = {}, 0, {}
        ns.ResetAll()
        ns.ResetLoot()
        return
    end
    if DB.zones[map] then
        DB.total = DB.total - DB.zones[map].count
        DB.zones[map] = nil
    end
    ns.ResetMap(map)
    ns.ResetLoot(map)
end

-- for UI.lua
ns.ShowText, ns.Export, ns.ExportPoints, ns.ResetData = ShowText, Export, ExportPoints, ResetData

-- /p13 farm [command] (the old /0xfarm)
ns:RegisterCommand("farm", "farming tab; farm zone | drops | export [points|loot] [all] | map | grid | announce | reset [all]", function(msg)
    local cmd, arg = strsplit(" ", strtrim(msg or ""):lower(), 2)
    if cmd == "" then
        ns.ToggleUI()
    elseif cmd == "zone" then
        ZoneSummary()
    elseif cmd == "export" then
        arg = arg or ""
        local only = not arg:find("all") and C_Map.GetBestMapForUnit("player") or nil
        if arg:find("points") then
            ExportPoints(only)
        elseif arg:find("loot") then
            ShowText(ns.LootCsv(only))
        else
            Export(only)
        end
    elseif cmd == "drops" or cmd == "loot" then
        ns.ShowDrops()
    elseif cmd == "announce" then
        DB.announce = not DB.announce
        Say("chat announcements " .. (DB.announce and "on" or "off"))
    elseif cmd == "map" then
        ns:Set("farmShowMap", not DB.showMap)
        Say("world map overlay " .. (DB.showMap and "on" or "off"))
    elseif cmd == "grid" then
        ns:Set("farmShowGrid", not DB.showGrid)
        Say("visited cells on the map " .. (DB.showGrid and "shown" or "hidden"))
    elseif cmd == "reset" then
        if arg == "all" then
            ResetData(nil)
            Say("all data cleared.")
        else
            local map = C_Map.GetBestMapForUnit("player")
            if map then ResetData(map) end
            Say("this zone's data cleared.")
        end
    else
        Say("/p13 farm opens the Farming tab. Also: /p13 farm zone | drops | export [points|loot] [all] | map | grid | announce | reset [all]")
    end
end)

------------------------------------------------------------------------------------------------------
-- /p13 > Farming > Map checkboxes (0.35.3). The farm code reads P13TweaksDB.farm.<farmKey>; the option keys
-- are a mirror of it, copied from the farm data when it loads and written back on every change.

local MAP_OPTIONS = {
    { key = "farmShowMap", farmKey = "showMap", default = true,
      label = "Show the farming survey on the world map",
      tooltip = "Draws the farming survey on the world map: where to go next to finish mapping the zone, and the spawn locations found so far. (/p13 farm map)" },
    { key = "farmShowGrid", farmKey = "showGrid", default = false,
      label = "Also shade visited squares",
      tooltip = "Shades the squares you've been through: green = done, grey = waiting for respawns. (/p13 farm grid)" },
    { key = "farmWealthHeat", farmKey = "wealthHeat", default = false,
      label = "Wealth heatmap (gold per hour)",
      tooltip = "Colours the confirmed spawn locations by how much gold per hour their mobs are worth, on the world map and the minimap." },
}
for _, o in ipairs(MAP_OPTIONS) do
    ns:RegisterOption({
        key = o.key, type = "toggle", label = o.label, tooltip = o.tooltip, default = o.default,
        onChange = function(v)
            if not DB then return end
            DB[o.farmKey] = v and true or false
            ns.Changed()
            ns:RefreshOptions()
        end,
    })
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg ~= ADDON then return end
        -- Farm data lives in P13TweaksDB.farm / .farmArchives since 0.34.0. Data from the old 0xFarm addon
        -- (globals OxFarmDB / OxFarmArchives) was moved there in the saved file; this catches any leftover.
        P13TweaksDB = P13TweaksDB or {}
        if not P13TweaksDB.farm and type(OxFarmDB) == "table" then P13TweaksDB.farm = OxFarmDB end
        if not P13TweaksDB.farmArchives and type(OxFarmArchives) == "table" then P13TweaksDB.farmArchives = OxFarmArchives end
        OxFarmDB, OxFarmArchives = nil, nil
        P13TweaksDB.farm = P13TweaksDB.farm or {}
        DB = P13TweaksDB.farm
        DB.zones = DB.zones or {}
        DB.total = DB.total or 0
        if DB.announce == nil then DB.announce = true end
        if DB.showMap == nil then DB.showMap = true end
        for _, o in ipairs(MAP_OPTIONS) do P13TweaksDB[o.key] = DB[o.farmKey] and true or false end
        ns.DB = DB
        ns.ArchiveInit()
        PurgeUnfarmable()
        ns.SurveyInit()
        ns.LootInit()
        ns.GuideInit()
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        C_Timer.NewTicker(1, Sweep)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        Record(arg, "nameplate")
    elseif event == "PLAYER_TARGET_CHANGED" then
        Record("target", "target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        Record("mouseover", "mouseover")
    elseif event == "PLAYER_ENTERING_WORLD" then
        if GetCVar("nameplateShowEnemies") ~= "1" then
            Say("enemy nameplates are off - turn them on (V key) so mobs are logged without targeting.")
        end
    end
end)
