-- Farming survey goal: when to stop surveying a zone. The zone is marked "Survey goal met" when every
-- check below passes. They ask whether new information has stopped arriving, not whether every square
-- was walked (water and cliffs stay unexplored forever) or every mob killed (a rare spawn would block it).
--
--   1 discovery   of the last 50 new mobs (Survey's recent list, must be full), >= 95% were repeats
--   2 found       spawn points found / estimated total >= 97%  (Chao1: S + f1^2 / (2 f2), f1 / f2 =
--                 points seen with exactly 1 / 2 mobs; f1 (f1 - 1) / 2 when f2 = 0)
--   3 done        squares done (revisited after respawn, nothing new) >= 85% of visited squares
--   4 confirmed   spawn points confirmed >= 90%
--   5 kills       every main mob has the kill goal in sampled kills in this zone
--   6 drops       every main mob's own drop table: chance of a new item per kill < 5% (Drops.lua)
-- Main mobs: 3+ spawn points in the zone, or 5%+ of its points. Also needed: 5+ spawn points.
--
-- The first time a zone meets the goal, P13TweaksDB.farm.goalMet[mapID] = time and chat says so; if it stops
-- meeting it (e.g. a new spawn point turns up), the mark is cleared and chat says why.

local _, ns = ...

ns.GOAL = { repeats = 0.95, recentNeeded = 50, found = 0.97, done = 0.85, confirmed = 0.90, newItem = 0.05,
    mainPoints = 3, mainShare = 0.05, minPoints = 5 }
local G = ns.GOAL
local CACHE_SECONDS = 10

local cache = {}   -- map -> { at, ver, res }

local function Pct(x) return math.floor(x * 100 + 0.5) end

local function Check(map)
    local DB = ns.DB
    local st = ns.Stats(map)
    local checks = {}
    local function Add(ok, label, text) checks[#checks + 1] = { ok = ok and true or false, label = label, text = text } end

    -- 1 discovery
    local rep = st.recentN > 0 and st.repeats / st.recentN or 0
    Add(st.recentN >= G.recentNeeded and rep >= G.repeats, "Spawn discovery has stopped",
        st.recentN >= G.recentNeeded and ("last %d new mobs: %d%% repeats (goal %d%%)"):format(st.recentN, Pct(rep), Pct(G.repeats))
        or ("need %d new mobs seen to judge (%d so far)"):format(G.recentNeeded, st.recentN))

    -- 2 found (Chao1 over spawn points)
    local f1, f2, S = 0, 0, 0
    local perNpc = {}
    for npc, pts in pairs(DB.points[map] or {}) do
        local n = 0
        for _, p in pairs(pts) do
            S, n = S + 1, n + 1
            if #p.gl == 1 then f1 = f1 + 1 elseif #p.gl == 2 then f2 = f2 + 1 end
        end
        perNpc[npc] = n
    end
    local est = S + (f2 > 0 and f1 * f1 / (2 * f2) or f1 * (f1 - 1) / 2)
    local found = est > 0 and S / est or 0
    Add(S >= G.minPoints and found >= G.found, "Spawn locations found",
        ("%d of ~%d estimated (%d%%, goal %d%%)"):format(S, math.floor(est + 0.5), Pct(found), Pct(G.found)))

    -- 3 done squares
    local done = st.visited > 0 and st.done / st.visited or 0
    Add(done >= G.done, "Squares revisited after respawn",
        ("%d%% of visited squares done (goal %d%%)"):format(Pct(done), Pct(G.done)))

    -- 4 confirmed points
    local conf = st.points > 0 and st.confirmed / st.points or 0
    Add(st.points > 0 and conf >= G.confirmed, "Spawn locations confirmed",
        ("%d of %d (%d%%, goal %d%%)"):format(st.confirmed, st.points, Pct(conf), Pct(G.confirmed)))

    -- 5 + 6 main mobs: kills and own drop tables
    local goal = DB.killTarget or 100
    local zone = DB.zones[map]
    local mains, shortKills, shortDrops = 0, {}, {}
    for npc, n in pairs(perNpc) do
        if n >= G.mainPoints or (S > 0 and n / S >= G.mainShare) then
            mains = mains + 1
            local name = (zone and zone.mobs[npc] and zone.mobs[npc].name) or ns.NpcName(npc)
            local k = ns.DropStats(npc, map).sampled
            if k < goal then shortKills[#shortKills + 1] = ("%s %s"):format(name, ns.KillPctText(k, goal)) end
            local c = ns.OwnCompleteness(npc)
            if c.T == 0 or c.pNew >= G.newItem then
                shortDrops[#shortDrops + 1] = ("%s %d%%"):format(name, Pct(c.T > 0 and c.pNew or 1))
            end
        end
    end
    Add(mains > 0 and #shortKills == 0, "Main mobs at the kill goal",
        #shortKills == 0 and ("all %d main mobs have %d+ kills"):format(mains, goal)
        or ("%d of %d still short: %s"):format(#shortKills, mains, table.concat(shortKills, ", ")))
    Add(mains > 0 and #shortDrops == 0, "Main mobs' own drops complete",
        #shortDrops == 0 and ("all under %d%% chance of a new item per kill"):format(Pct(G.newItem))
        or ("chance of a new item per kill still %d%%+: %s"):format(Pct(G.newItem), table.concat(shortDrops, ", ")))

    local met = true
    for _, c in ipairs(checks) do met = met and c.ok end
    return { met = met, checks = checks }
end

-- { met = bool, checks = { { ok, label, text }, ... }, since = time first met or nil } for a zone.
function ns.ZoneGoal(map)
    if not (ns.DB and map) then return nil end
    local c = cache[map]
    if not c or c.ver ~= ns.Version() or GetTime() - c.at > CACHE_SECONDS then
        c = { at = GetTime(), ver = ns.Version(), res = Check(map) }
        cache[map] = c

        -- remember / announce changes
        local DB = ns.DB
        DB.goalMet = DB.goalMet or {}
        local name = DB.zones[map] and DB.zones[map].name or ("map " .. map)
        if c.res.met and not DB.goalMet[map] then
            DB.goalMet[map] = time()
            print(("|cff33ff99P13Tweaks|r: |cff4dff4dSurvey goal met for %s!|r Nothing more is needed here."):format(name))
        elseif not c.res.met and DB.goalMet[map] then
            DB.goalMet[map] = nil
            local why = ""
            for _, ch in ipairs(c.res.checks) do
                if not ch.ok then
                    why = ch.label:lower()
                    break
                end
            end
            print(("|cff33ff99P13Tweaks|r: Survey goal for %s is no longer met (%s)."):format(name, why))
        end
    end
    c.res.since = ns.DB.goalMet and ns.DB.goalMet[map]
    return c.res
end

-- One traffic-light status for a zone (map overlay badge, tracker title, minimap button):
-- green = goal met, yellow = close (4-5 of 6 checks), red = in progress; nil = no data for the zone.
-- Returns hex colour, short label, checks passed, checks total.
ns.STATUS_COLOR = { done = "4dff4d", close = "ffd100", progress = "ff4040" }
function ns.SurveyStatus(map)
    local DB = ns.DB
    if not (DB and map and (DB.zones[map] or (DB.cells and DB.cells[map]))) then return nil end
    local g = ns.ZoneGoal(map)
    if not g then return nil end
    local passed = 0
    for _, c in ipairs(g.checks) do if c.ok then passed = passed + 1 end end
    local total = #g.checks
    if g.met then return ns.STATUS_COLOR.done, "Complete", passed, total end
    if passed >= total - 2 then return ns.STATUS_COLOR.close, "Close", passed, total end
    return ns.STATUS_COLOR.progress, "In progress", passed, total
end
