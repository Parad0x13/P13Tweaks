-- Farming drift check: has a mob's loot changed (a patch or a silent server hotfix)?
--
-- Every kill record carries the game version it was made on (r.ver = "1.60.1.71139", GetBuildInfo,
-- set in Loot.lua from 0.13 on). For one kind of mob, its sampled kills (all zones, oldest first, after
-- any "use only kills since" cut in P13TweaksDB.farm.since[npcID]) are split into before / after at every
-- STEP kills (keeping at least MIN_BEFORE / MIN_AFTER on each side) and at every change of game
-- version. For each item, a two-proportion z-test compares its drop rate before and after the split;
-- |z| >= Z_LIMIT counts as a real change. Z_LIMIT is strict (about 1 in 4000 by chance per test)
-- because many splits and items are tested. That also covers items that stopped dropping (after = 0)
-- and new ones (before = 0). The split with the strongest change is reported, with the date of the
-- first kill after it.
--
-- Big changes to common drops are found after ~100-200 kills; small changes and rare drops can't be
-- told from chance with one player's kills. Coin is not checked (its mix of levels varies too much).

local _, ns = ...

local MIN_BEFORE, MIN_AFTER = 60, 40
local STEP = 5
local Z_LIMIT = 3.5
local CACHE_SECONDS = 30

local cache = {}   -- npc -> { at = GetTime(), n = #kills, res = result or false }

local function KillTime(r) return r.dead or r.t or 0 end

-- Sampled kills of this mob, oldest first.
local function Kills(npc)
    local since = ns.DB.since and ns.DB.since[npc]
    local list = {}
    for _, r in ipairs(ns.DB.kills) do
        if r.npc == npc and ns.IsKill(r) and ns.Sampled(r) and (not since or KillTime(r) >= since) then
            list[#list + 1] = r
        end
    end
    table.sort(list, function(a, b) return KillTime(a) < KillTime(b) end)
    return list
end

local function ZTest(k1, n1, k2, n2)
    local p = (k1 + k2) / (n1 + n2)
    if p <= 0 or p >= 1 then return 0 end
    local se = math.sqrt(p * (1 - p) * (1 / n1 + 1 / n2))
    return (k2 / n2 - k1 / n1) / se
end

local function Check(npc)
    local list = Kills(npc)
    local n = #list
    if n < MIN_BEFORE + MIN_AFTER then return false end

    -- running count of kills that dropped each item
    local prefix = {}
    for _, r in ipairs(list) do
        for id in pairs(r.items or {}) do prefix[id] = prefix[id] or true end
    end
    for id in pairs(prefix) do
        local c, pre = 0, { [0] = 0 }
        for i, r in ipairs(list) do
            if r.items and r.items[id] then c = c + 1 end
            pre[i] = c
        end
        prefix[id] = pre
    end

    local splits = {}
    for s = MIN_BEFORE, n - MIN_AFTER, STEP do splits[#splits + 1] = s end
    for i = MIN_BEFORE + 1, n - MIN_AFTER + 1 do
        if list[i].ver and list[i - 1].ver and list[i].ver ~= list[i - 1].ver then splits[#splits + 1] = i - 1 end
    end

    local best
    for _, s in ipairs(splits) do
        local n1, n2 = s, n - s
        local findings, score = {}, 0
        for id, pre in pairs(prefix) do
            local k1 = pre[s]
            local k2 = pre[n] - k1
            local z = ZTest(k1, n1, k2, n2)
            if math.abs(z) >= Z_LIMIT then
                findings[#findings + 1] = { id = id, k1 = k1, n1 = n1, k2 = k2, n2 = n2, z = z }
                score = math.max(score, math.abs(z))
            end
        end
        if #findings > 0 and (not best or score > best.score) then
            local first, prev = list[s + 1], list[s]
            table.sort(findings, function(a, b) return math.abs(a.z) > math.abs(b.z) end)
            best = { score = score, findings = findings, since = KillTime(first), ver = first.ver,
                newVersion = first.ver ~= nil and prev.ver ~= nil and first.ver ~= prev.ver }
        end
    end
    return best or false
end

-- The strongest loot change found for this mob, or nil:
-- { since = time, ver = game version after the change, newVersion = the change lines up with a new
--   game version, findings = { { id = itemID, k1, n1 (before), k2, n2 (after), z }, ... } }
function ns.DriftCheck(npc)
    if not (ns.DB and npc) then return nil end
    local c = cache[npc]
    local n = #ns.DB.kills
    if not c or c.n ~= n or GetTime() - c.at > CACHE_SECONDS then
        c = { at = GetTime(), n = n, res = Check(npc) }
        cache[npc] = c
    end
    return c.res or nil
end

-- Use only this mob's kills from `t` on (nil = all kills again).
function ns.SetSince(npc, t)
    ns.DB.since = ns.DB.since or {}
    ns.DB.since[npc] = t
    cache[npc] = nil
    ns.Changed()
end
