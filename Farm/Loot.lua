-- Farming loot: what each kill dropped, with the mob's level, for drop-rate estimates.
--
-- P13TweaksDB.farm.kills = list of kill records:
--   { guid, t, map, npc, lvl (-1 = "??"), engaged = fought you, dead = time seen dead,
--     looted = its loot window was opened, empty = it died with nothing to loot (CanLootUnit),
--     coin = copper (nil = unknown: it had coin you didn't pick up), items = { [itemID] = qty },
--     extra = { [itemID] = qty } (a second loot of the corpse: skinning and the like) }
-- P13TweaksDB.farm.itemLinks[itemID] = item link (for names)
--
-- Kills without a combat log (blocked for addons on this client): every second, your target and the
-- mobs on nameplates that are targeting you or your pet count as engaged; an engaged mob seen dead
-- (or whose nameplate goes away dead) is a kill, unless someone else tagged it (UnitIsTapDenied).
-- Looting a mob also makes it a kill.
--
-- Rates must count kills that dropped nothing, or they come out too high. A corpse with nothing on it
-- has no loot window, so 2 s after a kill CanLootUnit says whether it has loot: no -> empty (a sampled
-- kill with no drops). A kill with loot you never opened is left out of the rates.
-- Sampled kills = looted or empty.
--
-- What dropped is read when the loot window opens (before auto-loot empties it), so items you leave
-- on the corpse still count. Each item slot's sources (GetLootSourceInfo: GUID + quantity pairs) tell
-- which corpse it came from when several are looted at once. Coin is the money you actually gain
-- from the moment a window with coin opens until 0.5 s after it closes (PLAYER_MONEY), split between
-- the corpses that had coin by their source quantity.
-- Opening the same corpse again: items already recorded = a reopen (ignored); anything new = extra
-- (skinning etc). Pickpocketing (loot from your living target) and fishing are ignored.

local _, ns = ...

local EMPTY_CHECK = 2
local STALE = 3600   -- engaged-but-never-died records older than this are dropped at load

local index = {}     -- guid -> kill record

local function Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function CreatureGUID(unit)
    if not UnitExists(unit) then return nil end
    local guid = UnitGUID(unit)
    if not guid or Secret(guid) then return nil end
    local kind, _, _, _, _, npc = strsplit("-", guid)
    if (kind == "Creature" or kind == "Vehicle") and npc then return guid, npc end
end

local function SafeLevel(unit)
    local ok, lvl = pcall(UnitLevel, unit)
    if ok and lvl and not Secret(lvl) and lvl ~= 0 then return lvl end
end

local function Flag(fn, unit, ...)
    local ok, v = pcall(fn, unit, ...)
    if not ok or Secret(v) then return nil end
    return v and true or false
end

-- The sighting record for this mob (Core.lua), searching the current map first.
local function FindSpawn(guid)
    local DB = ns.DB
    local npc = select(6, strsplit("-", guid))
    local here = C_Map.GetBestMapForUnit("player")
    local zone = here and DB.zones[here]
    local mob = zone and zone.mobs[npc]
    if mob and mob.spawns[guid] then return mob.spawns[guid], here, npc end
    for map, z in pairs(DB.zones) do
        local m = z.mobs[npc]
        if m and m.spawns[guid] then return m.spawns[guid], map, npc end
    end
    return nil, here, npc
end

-- "1.60.1.71139": game version and build, stored on every kill (and sighting) for the drift check.
local gameVersion
function ns.GameVersion()
    if not gameVersion then
        local v, b = GetBuildInfo()
        gameVersion = tostring(v) .. "." .. tostring(b)
    end
    return gameVersion
end

local function KillRec(guid, create, unit)
    local r = index[guid]
    if r or not create then return r end
    local s, map, npc = FindSpawn(guid)
    r = { guid = guid, t = time(), map = map, npc = npc, lvl = (s and s.lvl) or (unit and SafeLevel(unit)),
        ver = ns.GameVersion(), char = ns.CharKey and ns.CharKey() }   -- char: for your kill pace (Wealth.lua)
    table.insert(ns.DB.kills, r)
    index[guid] = r
    return r
end

------------------------------------------------------------------------------------------------------
-- Kills

local function CheckEmpty(r)
    C_Timer.After(EMPTY_CHECK, function()
        if r.looted or r.empty ~= nil or not CanLootUnit then return end
        local ok, hasLoot = pcall(CanLootUnit, r.guid)
        if ok and hasLoot == false and not Secret(hasLoot) then r.empty = true end
    end)
end

local function SeeDead(unit, guid)
    local r = index[guid]
    if not r or r.dead or not (r.engaged or r.looted) then return end
    if Flag(UnitIsTapDenied, unit) then
        r.engaged = nil   -- someone else's kill
        return
    end
    r.dead = time()
    r.deadSeen = true   -- time of death known to ~1 s (not just "dead by the time it was looted")
    CheckEmpty(r)
end

local function Check(unit, isTarget)
    local guid = CreatureGUID(unit)
    if not guid then return end
    if Flag(UnitIsDead, unit) then
        SeeDead(unit, guid)
        return
    end
    if Flag(UnitIsTapDenied, unit) then return end
    local fighting
    if isTarget then
        fighting = Flag(UnitAffectingCombat, unit)
    else
        fighting = Flag(UnitIsUnit, unit .. "target", "player") or Flag(UnitIsUnit, unit .. "target", "pet")
    end
    if fighting then
        local r = KillRec(guid, true, unit)
        r.engaged = true
        r.lvl = r.lvl or SafeLevel(unit)
    end
end

-- Every second, also in combat (Core.lua's ticker).
function ns.LootTick()
    if not ns.DB then return end
    Check("target", true)
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then Check(unit, false) end
    end
end

------------------------------------------------------------------------------------------------------
-- Loot windows

local done = {}        -- [slot] = true: slots already read in the open window
local bucketOf = {}    -- guid -> "items" | "extra" | false, decided once per window
local coinWeights      -- { [record] = weight } corpses in this window that had coin
local lastMoney

local function Sources(slot)
    local out = {}
    if not GetLootSourceInfo then return out end
    local res = { pcall(GetLootSourceInfo, slot) }
    if not res[1] then return out end
    for i = 2, #res, 2 do
        local g, q = res[i], res[i + 1]
        if type(g) == "string" and not Secret(g) then
            local kind = strsplit("-", g)
            if kind == "Creature" or kind == "Vehicle" then
                out[#out + 1] = { guid = g, qty = (not Secret(q) and tonumber(q)) or 1 }
            end
        end
    end
    return out
end

local function IsMoneySlot(slot)
    local t = GetLootSlotType and GetLootSlotType(slot)
    local money = Enum and Enum.LootSlotType and Enum.LootSlotType.Money or 2
    return t == money
end

-- Is everything in this window from `guid` already in its record? (= the corpse was reopened)
local function AllKnown(guid, r, n)
    for slot = 1, n do
        if not IsMoneySlot(slot) then
            local link = GetLootSlotLink(slot)
            local id = link and tonumber(link:match("item:(%d+)"))
            for _, src in ipairs(Sources(slot)) do
                if src.guid == guid and not (id and r.items and r.items[id]) then return false end
            end
        end
    end
    return true
end

local function Bucket(guid, n)
    local b = bucketOf[guid]
    if b ~= nil then return b end
    local tg = UnitGUID("target")
    if tg and not Secret(tg) and tg == guid and Flag(UnitIsDead, "target") == false then
        b = false   -- pickpocket
    else
        local r = KillRec(guid, true)
        if not r.looted then
            r.looted, r.items = true, {}
            r.dead = r.dead or time()
            b = "items"
        elseif not r.extra and not AllKnown(guid, r, n) then
            r.extra = {}
            b = "extra"
        else
            b = false
        end
    end
    bucketOf[guid] = b
    return b
end

local function ReadWindow()
    if not ns.DB or (IsFishingLoot and IsFishingLoot()) then return end
    local n = GetNumLootItems() or 0
    for slot = 1, n do
        if not done[slot] then
            local srcs = Sources(slot)
            if #srcs > 0 then
                done[slot] = true
                if IsMoneySlot(slot) then
                    for _, src in ipairs(srcs) do
                        if Bucket(src.guid, n) == "items" then
                            coinWeights = coinWeights or {}
                            local r = index[src.guid]
                            coinWeights[r] = (coinWeights[r] or 0) + src.qty
                            r.coin = nil   -- unknown until the money arrives
                            r.hasCoin = true
                        end
                    end
                else
                    local link = GetLootSlotLink(slot)
                    local id = link and tonumber(link:match("item:(%d+)"))
                    if id then
                        ns.DB.itemLinks[id] = link
                        for _, src in ipairs(srcs) do
                            local b = Bucket(src.guid, n)
                            if b then
                                local r = index[src.guid]
                                r[b][id] = (r[b][id] or 0) + src.qty
                            end
                        end
                    end
                end
            end
        end
    end
    -- corpses opened in this window with no coin slot dropped no coin
    for guid, b in pairs(bucketOf) do
        local r = index[guid]
        if b == "items" and r and not r.hasCoin then r.coin = 0 end
    end
    if coinWeights and not lastMoney then lastMoney = GetMoney() end
    ns.Changed()
end

-- All coin gained while watching is split again between the window's corpses on every payment, so it
-- works whether the coin arrives in one payment or one per corpse.
local function OnMoney()
    if not (lastMoney and coinWeights) then return end
    local gain = GetMoney() - lastMoney
    if gain <= 0 then return end
    local total = 0
    for _, w in pairs(coinWeights) do total = total + w end
    for r, w in pairs(coinWeights) do
        r.coin = math.floor(gain * w / total + 0.5)
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("LOOT_READY")
ev:RegisterEvent("LOOT_OPENED")
ev:RegisterEvent("LOOT_CLOSED")
ev:RegisterEvent("PLAYER_MONEY")
ev:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
ev:SetScript("OnEvent", function(_, event, arg)
    if not ns.DB then return end
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        ReadWindow()
    elseif event == "PLAYER_MONEY" then
        OnMoney()
    elseif event == "LOOT_CLOSED" then
        done, bucketOf = {}, {}
        -- coin can arrive just after the window closes (auto-loot): keep watching for a moment
        C_Timer.After(0.5, function()
            if not next(done) then lastMoney, coinWeights = nil, nil end
        end)
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        local guid = CreatureGUID(arg)
        if guid and Flag(UnitIsDead, arg) then SeeDead(arg, guid) end
    end
end)

------------------------------------------------------------------------------------------------------
-- Statistics

local function IsKill(r) return r.dead or r.looted end
local function Sampled(r) return r.looted or r.empty end

-- 95% Wilson interval for k successes in n tries.
local function Wilson(k, n)
    if n == 0 then return 0, 1 end
    local z = 1.96
    local p = k / n
    local d = 1 + z * z / n
    local c = (p + z * z / (2 * n)) / d
    local h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / d
    return math.max(0, c - h), math.min(1, c + h)
end

local function Coins(c)
    c = math.floor((c or 0) + 0.5)
    local g, s, cu = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return ("%dg %ds %dc"):format(g, s, cu) end
    if s > 0 then return ("%ds %dc"):format(s, cu) end
    return cu .. "c"
end

local function ItemName(id)
    local name = ns.ItemInfo and ns.ItemInfo(id)   -- Drops.lua (safe on Forever)
    if name then return name end
    local link = ns.DB.itemLinks[id]
    return link and link:match("%[(.-)%]") or ("item " .. id)
end

local function NpcName(npc)
    for _, z in pairs(ns.DB.zones) do
        local m = z.mobs[npc]
        if m and m.name then return m.name end
    end
    return "npc " .. npc
end

-- Drop statistics for one kind of mob (all maps, or one).
function ns.DropStats(npc, map)
    local st = { kills = 0, sampled = 0, coinN = 0, coinSum = 0, items = {}, extra = {}, byLvl = {} }
    local since = ns.DB.since and ns.DB.since[npc]   -- "use only kills since" (Drift.lua)
    st.since = since
    for _, r in ipairs(ns.DB.kills) do
        if r.npc == npc and (not map or r.map == map) and IsKill(r)
            and (not since or (r.dead or r.t or 0) >= since) then
            st.kills = st.kills + 1
            if Sampled(r) then
                st.sampled = st.sampled + 1
                local lv = r.lvl or 0
                local L = st.byLvl[lv]
                if not L then
                    L = { n = 0, coinN = 0, coinSum = 0 }
                    st.byLvl[lv] = L
                end
                L.n = L.n + 1
                local coin = r.empty and 0 or r.coin
                if coin then
                    st.coinN, st.coinSum = st.coinN + 1, st.coinSum + coin
                    L.coinN, L.coinSum = L.coinN + 1, L.coinSum + coin
                    L.coinMin = math.min(L.coinMin or coin, coin)
                    L.coinMax = math.max(L.coinMax or coin, coin)
                end
                for id, q in pairs(r.items or {}) do
                    local it = st.items[id] or { k = 0, qty = 0 }
                    it.k, it.qty = it.k + 1, it.qty + q
                    st.items[id] = it
                end
                for id, q in pairs(r.extra or {}) do st.extra[id] = (st.extra[id] or 0) + q end
            end
        end
    end
    return st
end

local function Say(msg) ns:Print(msg) end

local function Detail(npc)
    local st = ns.DropStats(npc)
    Say(("%s [%s]: %d kills, %d sampled (looted or seen empty)"):format(NpcName(npc), npc, st.kills, st.sampled))
    if st.sampled == 0 then return end
    print(("   coin: avg %s per kill (%d kills with known coin)"):format(Coins(st.coinSum / math.max(st.coinN, 1)), st.coinN))
    local lvls = {}
    for lv in pairs(st.byLvl) do lvls[#lvls + 1] = lv end
    table.sort(lvls)
    for _, lv in ipairs(lvls) do
        local L = st.byLvl[lv]
        print(("   lvl %s: %d kills, avg coin %s"):format(lv == 0 and "?" or (lv == -1 and "??" or lv), L.n,
            L.coinN > 0 and Coins(L.coinSum / L.coinN) or "?"))
    end
    local list = {}
    for id, it in pairs(st.items) do list[#list + 1] = { id = id, k = it.k, qty = it.qty } end
    table.sort(list, function(a, b) return a.k > b.k end)
    for _, e in ipairs(list) do
        local lo, hi = Wilson(e.k, st.sampled)
        print(("   %s: %d%% (%d-%d%%), %d of %d kills, %.1f per drop"):format(ItemName(e.id),
            math.floor(e.k / st.sampled * 100 + 0.5), math.floor(lo * 100), math.ceil(hi * 100), e.k, st.sampled,
            e.qty / e.k))
    end
    local ex = {}
    for id, q in pairs(st.extra) do ex[#ex + 1] = ("%s x%d"):format(ItemName(id), q) end
    if #ex > 0 then print("   second loot (skinning etc): " .. table.concat(ex, ", ")) end
    if st.sampled < 30 then print("   (fewer than 30 sampled kills: rates are rough)") end
end

local function ZoneDrops()
    local map = C_Map.GetBestMapForUnit("player")
    local npcs = {}
    for _, r in ipairs(ns.DB.kills) do
        if r.map == map and IsKill(r) then npcs[r.npc] = true end
    end
    local list = {}
    for npc in pairs(npcs) do list[#list + 1] = { npc = npc, st = ns.DropStats(npc, map) } end
    if #list == 0 then
        Say("no kills recorded in this zone yet. Target a mob for its drops anywhere.")
        return
    end
    table.sort(list, function(a, b) return a.st.sampled > b.st.sampled end)
    Say("drops in this zone (target a mob for details):")
    for _, e in ipairs(list) do
        local st, best, bestK = e.st, nil, 0
        for id, it in pairs(st.items) do
            if it.k > bestK then best, bestK = id, it.k end
        end
        print(("   %s: %d sampled kills, avg coin %s%s"):format(NpcName(e.npc), st.sampled,
            st.coinN > 0 and Coins(st.coinSum / st.coinN) or "?",
            best and (", top: %s %d%%"):format(ItemName(best), math.floor(bestK / st.sampled * 100 + 0.5)) or ""))
    end
end

function ns.ShowDrops()
    local _, npc = CreatureGUID("target")
    if npc then Detail(npc) else ZoneDrops() end
end

-- CSV of every kill.
function ns.LootCsv(onlyMap)
    local rows = { "time,mapID,npcID,name,level,sampled,empty,coin,items,secondLoot,gameVersion" }
    local function Items(t)
        local parts = {}
        for id, q in pairs(t or {}) do parts[#parts + 1] = id .. ":" .. q end
        return table.concat(parts, ";")
    end
    for _, r in ipairs(ns.DB.kills) do
        if IsKill(r) and (not onlyMap or r.map == onlyMap) then
            rows[#rows + 1] = table.concat({ r.t, r.map or "", r.npc, '"' .. NpcName(r.npc):gsub('"', '""') .. '"',
                r.lvl or "", Sampled(r) and "true" or "false", r.empty and "true" or "false",
                r.empty and 0 or (r.coin or ""), Items(r.items), Items(r.extra), r.ver or "" }, ",")
        end
    end
    return table.concat(rows, "\n")
end

function ns.ResetLoot(map)
    local DB = ns.DB
    if not map then
        DB.kills = {}
    else
        local keep = {}
        for _, r in ipairs(DB.kills) do
            if r.map ~= map then keep[#keep + 1] = r end
        end
        DB.kills = keep
    end
    index = {}
    for _, r in ipairs(DB.kills) do index[r.guid] = r end
end

function ns.LootInit()
    local DB = ns.DB
    DB.kills = DB.kills or {}
    DB.itemLinks = DB.itemLinks or {}
    local now, keep = time(), {}
    for _, r in ipairs(DB.kills) do
        if IsKill(r) or now - (r.t or 0) < STALE then keep[#keep + 1] = r end
    end
    DB.kills = keep
    index = {}
    for _, r in ipairs(DB.kills) do index[r.guid] = r end
end

-- for UI.lua
ns.Coins, ns.ItemName, ns.NpcName, ns.Wilson = Coins, ItemName, NpcName, Wilson
ns.IsKill, ns.Sampled = IsKill, Sampled
function ns.KillOf(guid) return guid and index[guid] end

-- The most recent kill (by time of death, or first sight for kills only known from looting).
function ns.LastKill()
    local best, bestT
    local kills = ns.DB and ns.DB.kills or {}
    for i = #kills, math.max(1, #kills - 50), -1 do
        local r = kills[i]
        if IsKill(r) then
            local t = r.dead or r.t or 0
            if not bestT or t > bestT then best, bestT = r, t end
        end
    end
    return best
end
