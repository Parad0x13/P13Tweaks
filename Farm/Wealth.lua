-- Farming wealth: what each zone is worth to farm, for ranking zones.
--
-- Prices (as P13Tweaks FarmSession.lua): vendor = the item's sell price from C_Item.GetItemInfo (11th
-- value); auction = TradeSkillMaster's DBRegionSaleAvg, else Auctionator; an item with no auction
-- price counts at its vendor price. P13TweaksDB.farm.priceMode = "vendor" | "ah".
--
-- Value per kill of a mob (all its sampled kills, all zones, after any "use only kills since"): each kill's
-- coin (the mob's average where a kill's coin is unknown) plus its items (quest items left out) at the
-- chosen prices. Mean and a 95% range of the mean (mean +- 1.96 sd / sqrt(n)), so rare valuable drops
-- show up as a wide range. Second loot (skinning etc.) is valued separately, per kill that had it, and
-- added only when P13TweaksDB.farm.wealthExtra is on.
--
-- A zone, from its spawn locations (Survey.lua / Precision.lua):
--   supply       kills per hour the zone can produce = sum over mobs of locations * 3600 / respawn
--                (witnessed respawn time, Witness.lua; DEFAULT_RESPAWN when not seen yet)
--   holds        value of every mob in the zone once = sum of locations * value per kill
--   per kill     average value per kill, weighted by each mob's number of locations (mobs with no
--                sampled kills are left out of the average; "known" says what share of locations count)
--   gold/hour    min(your kill pace, supply) * per kill   (range from the per-kill ranges)
-- Your kill pace, per character (kills are tagged r.char = "Name-Realm" from 0.26 on): kill times
-- split into farming sessions at gaps over SESSION_GAP; sessions with 5+ kills count; pace = kills /
-- session time. Needs MIN_FARM_TIME of farming, else DEFAULT_PACE (shown as assumed).

local _, ns = ...

local TSM_SOURCE = "DBRegionSaleAvg"
local DEFAULT_RESPAWN = 300
local DEFAULT_PACE = 60
local SESSION_GAP = 300
local MIN_SESSION_KILLS = 5
local MIN_FARM_TIME = 600
local CACHE_SECONDS = 20

------------------------------------------------------------------------------------------------------
-- Prices

local function VendorPrice(id)
    for _, fn in ipairs({ C_Item and C_Item.GetItemInfo, GetItemInfo }) do
        if type(fn) == "function" then
            local ok, name, v = pcall(function(i) local r = { fn(i) } return r[1], r[11] end, id)
            if ok and name and type(v) == "number" then return v end
        end
    end
    return nil
end

local function AHPrice(id, link)
    link = link or (ns.DB and ns.DB.itemLinks and ns.DB.itemLinks[id])
    if TSM_API and TSM_API.GetCustomPriceValue and TSM_API.ToItemString then
        local ok, v = pcall(function()
            local s = TSM_API.ToItemString(link or ("item:" .. id))
            return s and TSM_API.GetCustomPriceValue(TSM_SOURCE, s)
        end)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if api and link and api.GetAuctionPriceByItemLink then
        local ok, v = pcall(api.GetAuctionPriceByItemLink, "P13Tweaks", link)
        if ok and type(v) == "number" and v > 0 then return v end
    end
    return nil
end

-- Raw prices for one item in copper (nil = not known): vendor sell price, and the auction price only
-- (no vendor fallback). Used by the Farming Monitor (Monitor.lua).
ns.VendorPrice = VendorPrice
ns.AHPrice = AHPrice

-- TradeSkillMaster's region sale average for an item (copper), or nil when TSM has none / isn't loaded.
function ns.RegionSalePrice(id)
    if not (TSM_API and TSM_API.GetCustomPriceValue and TSM_API.ToItemString) then return nil end
    local link = ns.DB.itemLinks[id]
    local ok, v = pcall(function()
        local s = TSM_API.ToItemString(link or ("item:" .. id))
        return s and TSM_API.GetCustomPriceValue(TSM_SOURCE, s)
    end)
    if ok and type(v) == "number" and v > 0 then return v end
end

function ns.AHSourceName()
    if TSM_API and TSM_API.GetCustomPriceValue then return "TSM regional sale average" end
    if Auctionator and Auctionator.API and Auctionator.API.v1 then return "Auctionator" end
    return nil
end

local priceCache, priceAt = {}, 0
-- Price of one item in copper for the mode, or nil if not known yet (item not cached).
function ns.ItemPrice(id, mode)
    if GetTime() - priceAt > 60 then priceCache, priceAt = {}, GetTime() end
    local key = mode .. id
    local v = priceCache[key]
    if v == nil then
        local vendor = VendorPrice(id)
        if mode == "ah" then v = AHPrice(id) or vendor else v = vendor end
        priceCache[key] = v or false
    end
    return v or nil
end

------------------------------------------------------------------------------------------------------
-- Value per kill of one kind of mob

local mobCache = {}

-- { mean, lo, hi, n, missing = items with no price yet, extra = mean second-loot value, extraN }
function ns.MobValue(npc, mode)
    mode = mode or ns.DB.priceMode or "vendor"
    local key = npc .. mode
    local c = mobCache[key]
    if c and c.ver == ns.Version() and GetTime() - c.at < CACHE_SECONDS then return c.res end

    local st = ns.DropStats(npc)
    local avgCoin = st.coinN > 0 and st.coinSum / st.coinN or 0
    local since = ns.DB.since and ns.DB.since[npc]
    local vals, missing, extraSum, extraN = {}, 0, 0, 0
    for _, r in ipairs(ns.DB.kills) do
        if r.npc == npc and (r.looted or r.empty) and (not since or (r.dead or r.t or 0) >= since) then
            local v = r.empty and 0 or (r.coin or avgCoin)
            for id, q in pairs(r.items or {}) do
                local _, kind = ns.ItemKind(id)
                if kind ~= "quest" then
                    local p = ns.ItemPrice(id, mode)
                    if p then v = v + p * q else missing = missing + 1 end
                end
            end
            vals[#vals + 1] = v
            if r.extra and next(r.extra) then
                local e = 0
                for id, q in pairs(r.extra) do e = e + (ns.ItemPrice(id, mode) or 0) * q end
                extraSum, extraN = extraSum + e, extraN + 1
            end
        end
    end
    local res = nil
    local n = #vals
    if n > 0 then
        local sum = 0
        for _, v in ipairs(vals) do sum = sum + v end
        local mean = sum / n
        local var = 0
        for _, v in ipairs(vals) do var = var + (v - mean) ^ 2 end
        local se = n > 1 and math.sqrt(var / (n - 1) / n) or mean
        res = { mean = mean, lo = math.max(0, mean - 1.96 * se), hi = mean + 1.96 * se, n = n, missing = missing,
            extra = extraN > 0 and extraSum / extraN or nil, extraN = extraN }
    end
    mobCache[key] = { ver = ns.Version(), at = GetTime(), res = res }
    return res
end

------------------------------------------------------------------------------------------------------
-- Your kill pace

function ns.CharKey()
    local name, realm = UnitName("player"), GetRealmName and GetRealmName() or ""
    return tostring(name) .. "-" .. tostring(realm)
end

-- kills per hour while farming, number of sessions used, measured (true) or assumed (false)
function ns.KillPace(char)
    char = char or ns.CharKey()
    local times = {}
    for _, r in ipairs(ns.DB.kills) do
        if r.char == char and (r.dead or r.looted) then times[#times + 1] = r.dead or r.t end
    end
    table.sort(times)
    local kills, secs, sessions = 0, 0, 0
    local first, last, n = nil, nil, 0
    local function Close()
        if n >= MIN_SESSION_KILLS and last > first then
            kills, secs, sessions = kills + (n - 1), secs + (last - first), sessions + 1
        end
    end
    for _, t in ipairs(times) do
        if last and t - last > SESSION_GAP then
            Close()
            first, n = nil, 0
        end
        first = first or t
        last, n = t, n + 1
    end
    if first then Close() end
    if secs >= MIN_FARM_TIME then return kills / secs * 3600, sessions, true end
    return DEFAULT_PACE, sessions, false
end

------------------------------------------------------------------------------------------------------
-- A zone

local zoneCache = {}

function ns.ZoneWealth(map)
    local DB = ns.DB
    local mode = DB.priceMode or "vendor"
    local key = map .. mode .. tostring(DB.wealthExtra)
    local c = zoneCache[key]
    if c and c.ver == ns.Version() and GetTime() - c.at < CACHE_SECONDS then return c.res end

    local zone = DB.zones[map]
    local w = { supply = 0, holds = 0, locs = 0, knownLocs = 0, wSum = 0, loSum = 0, hiSum = 0, mobs = {},
        assumedRespawn = 0 }
    for npc, pts in pairs(DB.points[map] or {}) do
        local L = 0
        for _ in pairs(pts) do L = L + 1 end
        local est = ns.RespawnEstimate and ns.RespawnEstimate(npc)
        local R = est and est.median or DEFAULT_RESPAWN
        if not est then w.assumedRespawn = w.assumedRespawn + L end
        w.locs = w.locs + L
        w.supply = w.supply + L * 3600 / R
        local v = ns.MobValue(npc, mode)
        local m = { npc = npc, name = (zone and zone.mobs[npc] and zone.mobs[npc].name) or ns.NpcName(npc),
            locs = L, respawn = R, respawnKnown = est ~= nil, value = v }
        if v then
            local mean, lo, hi = v.mean, v.lo, v.hi
            if DB.wealthExtra and v.extra then mean, lo, hi = mean + v.extra, lo + v.extra, hi + v.extra end
            m.mean, m.lo, m.hi = mean, lo, hi
            w.knownLocs = w.knownLocs + L
            w.wSum, w.loSum, w.hiSum = w.wSum + L * mean, w.loSum + L * lo, w.hiSum + L * hi
            w.holds = w.holds + L * mean
        end
        w.mobs[#w.mobs + 1] = m
    end
    table.sort(w.mobs, function(a, b) return (a.mean or -1) > (b.mean or -1) end)
    if w.knownLocs > 0 then
        w.perKill = w.wSum / w.knownLocs
        w.perKillLo, w.perKillHi = w.loSum / w.knownLocs, w.hiSum / w.knownLocs
        w.pace, w.sessions, w.measured = ns.KillPace()
        local kph = math.min(w.pace, w.supply)
        w.kph = kph
        w.goldHr, w.goldHrLo, w.goldHrHi = kph * w.perKill, kph * w.perKillLo, kph * w.perKillHi
    end
    w.known = w.locs > 0 and w.knownLocs / w.locs or 0
    w.name = zone and zone.name or ("map " .. map)
    zoneCache[key] = { ver = ns.Version(), at = GetTime(), res = w }
    return w
end

-- All zones with spawn locations, best gold/hour first (zones without value data last).
function ns.WealthRanking()
    local list = {}
    for map in pairs(ns.DB.points or {}) do
        local w = ns.ZoneWealth(map)
        if w.locs > 0 then
            w.map = map
            list[#list + 1] = w
        end
    end
    table.sort(list, function(a, b) return (a.goldHr or -1) > (b.goldHr or -1) end)
    return list
end
