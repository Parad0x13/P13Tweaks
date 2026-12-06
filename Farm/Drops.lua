-- Farming drop-table completeness: how much of a mob's drop table has been seen, split by kind of drop.
--
-- Kinds (from the game's item info; cached in P13TweaksDB.farm.itemInfo[itemID] = { q = quality, k = kind }):
--   quest  quest items (item class 12): drop only while on the quest
--   world  gear (anything equippable), recipes (class 9), and anything green or better: random drops
--          from shared pools chosen by mob LEVEL in classic, not from the mob's own table
--   own    everything else (junk, cloth, trade goods...): the mob's own table
-- Quality comes from C_Item.GetItemInfo (ns.ItemInfo), or from the colour of the saved item link while the
-- item isn't cached.
--
-- Own table, per mob (incidence data: does a kill contain the item or not):
--   chance a kill brings an item never seen before ~ Q1 / T          (Good-Turing)
--   estimated number of item types      ~ S + (T-1)/T * Q1^2/(2 Q2)  (Chao2; Q1(Q1-1)/2 if Q2 = 0)
--   T = sampled kills, S = item types seen, Q1 / Q2 = item types seen in exactly 1 / 2 kills.
-- World drops: all sampled kills of ANY mob at the same levels are pooled; per quality, the share of
-- kills with at least one such item (Wilson 95% range) and how many different ones were seen.
-- Coin range per level: with n kills, about (n-1)/(n+1) of future drops fall between the lowest and
-- highest seen.

local _, ns = ...

local QUALITY_BY_COLOR = { ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5 }
ns.QUALITY_NAME = { [0] = "Grey", "White", "Green", "Blue", "Purple", "Orange" }
ns.QUALITY_COLOR = { [0] = "|cff9d9d9d", "|cffffffff", "|cff1eff00", "|cff0070dd", "|cffa335ee", "|cffff8000" }
local NOT_GEAR = { [""] = true, ["INVTYPE_NON_EQUIP"] = true, ["INVTYPE_NON_EQUIP_IGNORE"] = true, ["INVTYPE_BAG"] = true }

-- Item name and quality. Forever's global GetItemInfo exists but errors when called (seen 0.20), so the
-- modern C_Item.GetItemInfo comes first, and any failure just means "not known yet".
function ns.ItemInfo(id)
    for _, fn in ipairs({ C_Item and C_Item.GetItemInfo, GetItemInfo }) do
        if type(fn) == "function" then
            local ok, name, _, quality = pcall(fn, id)
            if ok and name then return name, quality end
        end
    end
    return nil, nil
end

local function Instant(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return nil end
    local ok, _, _, _, equipLoc, _, classID = pcall(fn, id)
    if ok then return equipLoc, classID end
end

-- quality (0-5 or nil), kind ("own" | "world" | "quest" | nil while unknown)
function ns.ItemKind(id)
    local DB = ns.DB
    DB.itemInfo = DB.itemInfo or {}
    local c = DB.itemInfo[id]
    if c then return c.q, c.k end
    local _, q = ns.ItemInfo(id)
    if not q then
        local link = DB.itemLinks[id]
        local hex = link and link:match("|c%x%x(%x%x%x%x%x%x)")
        q = hex and QUALITY_BY_COLOR[hex:lower()]
    end
    local equipLoc, classID = Instant(id)
    if q == nil or classID == nil then return q, nil end   -- not known yet: ask again later
    local kind
    if classID == 12 then
        kind = "quest"
    elseif (equipLoc and not NOT_GEAR[equipLoc]) or classID == 9 or q >= 2 then
        kind = "world"
    else
        kind = "own"
    end
    DB.itemInfo[id] = { q = q, k = kind }
    return q, kind
end

-- Completeness of one mob's own drop table.
function ns.OwnCompleteness(npc)
    local st = ns.DropStats(npc)
    local T = st.sampled
    local S, Q1, Q2 = 0, 0, 0
    for id, it in pairs(st.items) do
        local _, kind = ns.ItemKind(id)
        if kind == "own" or kind == nil then
            S = S + 1
            if it.k == 1 then Q1 = Q1 + 1 elseif it.k == 2 then Q2 = Q2 + 1 end
        end
    end
    local est = S
    if T > 1 then
        local f = (T - 1) / T
        est = S + (Q2 > 0 and f * Q1 * Q1 / (2 * Q2) or f * Q1 * (Q1 - 1) / 2)
    end
    return { T = T, S = S, Q1 = Q1, Q2 = Q2, pNew = T > 0 and Q1 / T or 1, est = est }
end

-- World drops pooled over every mob at levels lo..hi:
-- T = sampled kills, byQ[quality] = { k = kills with one, n = different items }
local poolCache, poolVer = {}, -1
function ns.WorldPool(lo, hi)
    if poolVer ~= ns.Version() then poolCache, poolVer = {}, ns.Version() end
    local key = lo .. "-" .. hi
    if poolCache[key] then return poolCache[key] end
    local T, byQ, seen = 0, {}, {}
    for _, r in ipairs(ns.DB.kills) do
        if (r.looted or r.empty) and r.lvl and r.lvl >= lo and r.lvl <= hi then
            T = T + 1
            local got = {}
            for id in pairs(r.items or {}) do
                local q, kind = ns.ItemKind(id)
                if kind == "world" and q then
                    got[q] = true
                    seen[q] = seen[q] or {}
                    seen[q][id] = true
                end
            end
            for q in pairs(got) do
                byQ[q] = byQ[q] or { k = 0, n = 0 }
                byQ[q].k = byQ[q].k + 1
            end
        end
    end
    for q, set in pairs(seen) do
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        byQ[q].n = n
    end
    local res = { T = T, byQ = byQ }
    poolCache[key] = res
    return res
end

-- Share of future coin drops expected inside the lowest..highest seen, after n kills.
function ns.RangeCoverage(n)
    return n > 1 and (n - 1) / (n + 1) or 0
end
