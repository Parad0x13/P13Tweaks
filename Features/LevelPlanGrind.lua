-- P13Tweaks: "mobs only" leveling plan generator (used by LevelPlan.lua).
-- For each level from where you are to your goal, finds the spot (a ~200-yard square) with the
-- fastest XP among mobs you can safely kill, from QuestieDB: every hostile, non-elite mob's level and
-- spawn points. Time per spot = walk there + kills needed x (time per kill + walk between mobs).
-- Time per kill is measured from your own fights (below), by mob level; which levels to fight follows from that,
-- or from the slider in /p13 (levelPlanMobPick / levelPlanMobAim).
-- Kill XP uses the classic formula and XP per level the classic table (Forever matched it at level 1).
-- Work is spread over several frames (coroutine), so the game doesn't freeze while it thinks.
local ADDON_NAME, ns = ...

-- XP to go from level i to i+1 (classic)
local XP_NEED = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400,
    16000, 17700, 19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800,
    117500, 123200, 129100, 135100, 141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000,
    202300, 209800 }
ns.XP_NEED = XP_NEED

local CELL = 200          -- yards: size of a "spot"
local KILL_SECONDS = 20   -- fight + loot + a bit of drinking, per kill (estimate, until yours are measured)
local RUN_SPEED = 7       -- yards per second on foot
local MIN_SPAWNS = 5      -- fewer mobs than this in a spot = you'd wait for respawns
local AMBIENT = { [31] = true, [188] = true }   -- critters / ambient faction templates

-- Classic: mobs at or below this level give no XP.
local function Gray(L)
    if L <= 5 then return 0 end
    if L <= 39 then return L - 5 - math.floor(L / 10) end
    return L - 1 - math.floor(L / 5)
end
local function ZeroDiff(L)
    if L <= 7 then return 5 elseif L <= 9 then return 6 elseif L <= 11 then return 7 elseif L <= 15 then return 8
    elseif L <= 19 then return 9 elseif L <= 29 then return 11 elseif L <= 39 then return 12 elseif L <= 44 then return 13
    elseif L <= 49 then return 14 elseif L <= 54 then return 15 else return 16 end
end
local function FormulaXP(L, M)
    if M <= Gray(L) then return 0 end
    local base = L * 5 + 45
    if M >= L then return base * (1 + 0.05 * math.min(M - L, 4)) end
    return math.max(0, base * (1 - (L - M) / ZeroDiff(L)))
end

---------------------------------------------------------------------------
-- How long YOUR kills take, by how far the mob is above or below your level (asked for 2026-12-29: the
-- mobs picked were too easy). Solo, outdoors, normal mobs only. Saved per character:
--   P13TweaksDB.killTimes["Name-Realm"] = { d = { [level difference] = { n, fight = seconds, loss = 0-1, ln } },
--                                           deaths = { [level difference] = n } }
-- fight = combat start (or the previous kill of the same fight) to the kill; loss = the larger share of health
-- or mana the fight cost, per kill, which has to be eaten / drunk back. Both are running averages that follow
-- the last ~10 kills, so new gear and spells count. No combat log: this client doesn't let addons use it.
-- Since 0.38.0 (asked for: "is it just level, or mob type?") also:
--   .d[...].xr / xn  = real XP (without rested bonus) compared to the formula: 1 = the same; xn = kills
--   .mobs[name]      = the same figures per kind of mob, plus d = its usual level difference, lv = its level,
--                      passive = true when it doesn't attack first, kind = creature type
--   .xp["yours:its"] = { n, lowest, highest } real XP, to check the formula with
--   .gaps            = time between fights, summed over n kills: walk, still (standing: looting, eating);
--                      rest / loss = standing time beyond looting against the health or mana it had to win back
---------------------------------------------------------------------------

local LOOT_S = 3            -- seconds to loot
local REST_S = 25           -- seconds to eat / drink back from empty to full (until yours is measured)
local WALK_S = 8            -- seconds to the next mob (until yours is measured)
local ENOUGH = 5            -- kills of one level or kind before its own figures count
local READY = 10            -- kills before the measurements are used
local FIGHT_UP, LOSS_UP = 1.12, 1.25   -- per mob level: longer fights, more lost (guess for levels not measured yet)

local function KillStats()
    local key = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
    if type(P13TweaksDB.killTimes) ~= "table" then P13TweaksDB.killTimes = {} end
    local s = P13TweaksDB.killTimes[key]
    if not s then s = { d = {}, deaths = {} }; P13TweaksDB.killTimes[key] = s end
    s.mobs, s.xp = s.mobs or {}, s.xp or {}
    s.gaps = s.gaps or { n = 0, walk = 0, still = 0, rest = 0, loss = 0 }
    return s
end

local model   -- worked out from the stats when needed; nil after every new kill
local function Model()
    if model then return model end
    local s = KillStats()
    local n = 0
    for _, b in pairs(s.d) do n = n + b.n end
    model = { s = s, n = n, ready = n >= READY }
    return model
end
-- Fight seconds and share lost against a mob `d` levels above you: the average of what was measured, each level
-- scaled to this one. The nearer the level and the more kills of it, the more it counts (this level itself most),
-- so slow fights with one much harder kind don't spoil the figures for the others.
local function Expect(d)
    local w, fight, lw, loss = 0, 0, 0, 0
    for k, b in pairs(Model().s.d) do
        local near = 1 / (1 + 4 * (d - k) ^ 2)
        local c = math.min(b.n, 30) * near
        w, fight = w + c, fight + c * b.fight * FIGHT_UP ^ (d - k)
        if b.loss then
            c = math.min(b.ln, 30) * near
            lw, loss = lw + c, loss + c * b.loss * LOSS_UP ^ (d - k)
        end
    end
    return fight / w, lw > 0 and loss / lw or nil
end

-- XP for a kill at your level L of a level M mob (name: optional). The formula, corrected by what your kills of that
-- kind, or else of that level difference, really gave (differences up to 3% are only rounding).
function ns.KillXP(L, M, name)
    local xp = FormulaXP(L, M)
    if xp <= 0 or not P13TweaksDB then return xp end
    local s = Model().s
    local b = name and s.mobs[name]
    if not (b and (b.xn or 0) >= ENOUGH) then b = s.d[math.floor(M - L + 0.5)] end
    if b and (b.xn or 0) >= ENOUGH and math.abs(b.xr - 1) > 0.03 then xp = xp * b.xr end
    return xp
end

-- Seconds a kill costs without the walk to it: the fight, looting, and winning back what it took.
local function Cost(fight, loss)
    local g = Model().s.gaps
    if not loss and g.n >= READY then return fight + math.max(g.still / g.n, LOOT_S) end   -- (health can't be read)
    local rest = g.loss >= 1 and math.max(5, math.min(60, g.rest / g.loss)) or REST_S
    return fight + LOOT_S + math.min(loss or 0.3, 1) * rest
end
local function WalkSeconds()
    local g = Model().s.gaps
    return g.n >= READY and g.walk / g.n or WALK_S
end

-- Seconds one kill costs at your level L against a level M mob: fight, loot, eating and drinking.
-- name: optional; a kind you've killed often enough goes by its own figures.
function ns.KillSeconds(L, M, name)
    if not Model().ready then return KILL_SECONDS end
    local d = math.max(-8, math.min(5, M - L))
    local b = name and Model().s.mobs[name]
    if b and b.n >= ENOUGH then
        return Cost(b.fight * FIGHT_UP ^ (d - b.d), b.loss and b.loss * LOSS_UP ^ (d - b.d))
    end
    local function At(k) return Cost(Expect(k)) end
    local lo = math.floor(d)
    local a = At(lo)
    return lo == d and a or a + (At(lo + 1) - a) * (d - lo)
end

-- The level you chose for mobs, relative to yours - or nil when the plan works it out from your kills.
local function ChosenLevel()
    return ns:Get("levelPlanMobPick") and (tonumber(ns:Get("levelPlanMobAim")) or 1) or nil
end

local function Deadly(d)   -- mobs d levels above you kill you in more than 1 of 10 fights
    local s = Model().s
    local died, b = s.deaths[d] or 0, s.d[d]
    return died > 0 and died / (died + (b and b.n or 0)) > 0.1
end

-- How many levels above you mobs may be when it's automatic: 1 to begin with; 2 and 3 once your kills say you
-- can take them (little lost, or the level below it done 5 times without trouble); less after dying to them.
local function AutoReach()
    local m = Model()
    if not m.ready then return 1 end
    local reach = 0
    for d = 1, 3 do
        local _, loss = Expect(d)
        local below = m.s.d[d - 1]
        local fine = d == 1 and (loss or 0) <= 0.8
            or d > 1 and ((loss and loss <= 0.35) or (below and below.n >= 5 and (loss or 0) <= 0.6))
        if not fine or Deadly(d) then break end
        reach = d
    end
    if reach == 0 and Deadly(0) then reach = -1 end
    return reach
end

-- For the quest planner: a quest's own mobs may average this many levels above you.
function ns.MobLimit(default)
    local a = ChosenLevel()
    return a and math.max(1, a + 1) or default
end

-- Recording ----------------------------------------------------------------

local IsSecret = issecretvalue or function() return false end
local seen = {}          -- mob name -> its level when last targeted (false: elite, rare...)
local npcId = {}         -- mob name -> its NPC number
local about = {}         -- mob name -> { passive, kind } from the first time it was targeted
local lastTarget
local fight              -- { start, last, ended, n, level, hp, mp, diffs, lost }
local gap                -- time since the last fight: { f = that fight, start, last, walk, still, ticker }
local castAt             -- when your last cast with a cast time began: an opener starts before combat does

local function LookAtTarget()
    local name, level, kind = UnitName("target"), UnitLevel("target"), UnitClassification("target")
    if IsSecret(name) or IsSecret(level) or IsSecret(kind) then return end
    if not name or type(level) ~= "number" then return end
    if UnitIsPlayer("target") then return end
    seen[name] = kind == "normal" and level > 0 and level or false
    lastTarget = name
    local guid = UnitGUID("target")
    if guid and not IsSecret(guid) then npcId[name] = tonumber((select(6, strsplit("-", guid)))) end
    if not about[name] then
        local react, creature = UnitReaction("target", "player"), UnitCreatureType("target")
        if IsSecret(react) or IsSecret(creature) or not react then return end
        about[name] = { passive = react >= 4, kind = creature }   -- 4 = neutral (yellow name)
    end
end

local function Share(now, max)
    if IsSecret(now) or IsSecret(max) or type(now) ~= "number" or type(max) ~= "number" or max <= 0 then return end
    return now / max
end
local function Condition()   -- your health and mana, 0-1 (mana nil for classes without)
    local power = UnitPowerType("player")
    local mana = not IsSecret(power) and power == 0
    return Share(UnitHealth("player"), UnitHealthMax("player")), mana and Share(UnitPower("player", 0), UnitPowerMax("player", 0)) or nil
end

local function Alone() return not IsInGroup() and not IsInInstance() end
local function Average(old, n, new) return old and old + (new - old) * math.max(1 / n, 0.1) or new end

-- Between fights: is the time spent walking, or standing (looting, eating, drinking)? Thrown away when it's not
-- plain grinding: mounted, in town, in a group, dead, talking to someone, or longer than 2 minutes.
local function DropGap()
    if gap then gap.ticker:Cancel(); gap = nil end
end
local function StartGap(f)
    DropGap()
    local now = GetTime()
    local g = { f = f, start = now, last = now, walk = 0, still = 0 }
    gap = g
    g.ticker = C_Timer.NewTicker(0.25, function()
        local t = GetTime()
        local dt = t - g.last
        g.last = t
        local speed = GetUnitSpeed("player")
        if IsSecret(speed) or type(speed) ~= "number" or t - g.start > 120 or IsMounted() or IsResting()
            or UnitOnTaxi("player") or UnitIsDeadOrGhost("player") or not Alone() then
            DropGap()
        elseif speed > 0 then g.walk = g.walk + dt
        else g.still = g.still + dt end
    end)
end
-- The next fight began (at `start`; an opener's cast time belongs to that fight): the gap counts for the last one.
local function UseGap(start)
    local g = gap
    DropGap()
    if not g then return end
    local f = g.f
    if f.n == 0 or #f.diffs == 0 or UnitLevel("player") ~= f.level then return end
    local still = math.max(0, g.still - (GetTime() - start))
    local t = KillStats().gaps
    t.n, t.walk, t.still = t.n + f.n, t.walk + g.walk, t.still + still
    if f.lost then
        t.rest, t.loss = t.rest + math.max(0, still - LOOT_S * f.n), t.loss + f.lost
    end
    if t.n > 100 then for k, v in pairs(t) do t[k] = v / 2 end end   -- older ones count less and less
    model = nil
end

-- Fast respawns ("hyperspawns") -------------------------------------------
-- Two sources: respawns seen happening (Farm/Witness.lua, per kind of mob), and places where you killed more mobs
-- than have spawn points there. With N points and K kills in T seconds each point gave at most 1 + T/respawn mobs,
-- so respawn <= N x T / (K - N). Moving to another copy of the zone (layer) can refill a place once, hence K must be
-- well over 2N. Other players' kills only make it look slower. Places are kept for all your characters:
--   P13TweaksDB.hotspots = { { cont, wx, wy, map, x, y, zone, names, ids = { [npc] = true }, points, kills, secs, respawn, at } }

local FAST_S = 120          -- a respawn this quick counts as fast
local SPOT_R = 100          -- yards around the first kill that are one place
local WANDER = 40           -- mobs killed there may belong to points this much further out
local VISIT_GAP = 300       -- this long without a kill there: a new visit
local SEEN_ENOUGH = 3       -- respawns seen before a kind's own time counts
local CLASSIC_RESPAWN = 300 -- for kinds not measured, until enough others are

local visit                 -- { cont, wx, wy, map, x, y, start, last, kills, ids, names, points, told }

local function SpawnPoints(id, cont, wx, wy, radius)   -- QuestieDB's points of this NPC near a place
    local lib = _G.LibQuestieDB
    if not (lib and lib.Npc and lib.Npc.Get) then return end
    local ok, spawns = pcall(lib.Npc.Get, id, "spawns")
    if not ok or type(spawns) ~= "table" then return end
    local areaMap, n = ns.LoadAreaMap and ns.LoadAreaMap() or {}, 0
    for zone, pts in pairs(spawns) do
        local map = areaMap[zone]
        if map and map ~= 0 and type(pts) == "table" then
            for _, pt in ipairs(pts) do
                if pt[1] and pt[2] and pt[1] >= 0 and pt[2] >= 0 then
                    local c, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(pt[1] / 100, pt[2] / 100))
                    if c == cont and w and (w.x - wx) ^ 2 + (w.y - wy) ^ 2 <= radius * radius then n = n + 1 end
                end
            end
        end
    end
    return n
end

local function SaveHotspot(v, respawn)
    local list = P13TweaksDB.hotspots or {}
    P13TweaksDB.hotspots = list
    local h
    for _, o in ipairs(list) do
        if o.cont == v.cont and (o.wx - v.wx) ^ 2 + (o.wy - v.wy) ^ 2 <= SPOT_R * SPOT_R then h = o; break end
    end
    local isNew = not h
    if h and h.kills - h.points > v.kills - v.points then return end   -- an earlier visit says more
    if not h then h = {}; list[#list + 1] = h end
    local names = {}
    for name in pairs(v.names) do names[#names + 1] = name end
    table.sort(names)
    h.cont, h.wx, h.wy, h.map, h.x, h.y = v.cont, v.wx, v.wy, v.map, v.x, v.y
    local info = C_Map.GetMapInfo(v.map)
    h.zone, h.names, h.ids = info and info.name or "?", table.concat(names, ", "), v.ids
    h.points, h.kills, h.secs, h.respawn, h.at = v.points, v.kills, v.last - v.start, respawn, time()
    if isNew then
        ns:Print(("Fast respawns here: %s come back within about %d seconds. The leveling plan will count on that."):format(h.names, respawn))
    end
end

local function NoteSpot(mob)
    local id = npcId[mob]
    if not id or ns:Get("levelPlanRespawn") == false then return end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    if IsSecret(x) or IsSecret(y) then return end
    local cont, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
    if not (cont and w) then return end
    local now, v = GetTime(), visit
    if not v or v.cont ~= cont or now - v.last > VISIT_GAP or (v.wx - w.x) ^ 2 + (v.wy - w.y) ^ 2 > SPOT_R * SPOT_R then
        v = { cont = cont, wx = w.x, wy = w.y, map = map, x = x * 100, y = y * 100, start = now, kills = 0,
              ids = {}, names = {}, points = 0 }
        visit = v
    end
    if v.ids[id] == nil then
        local n = SpawnPoints(id, cont, v.wx, v.wy, SPOT_R + WANDER)
        v.ids[id] = n ~= nil and n > 0   -- false: its points aren't known, so its kills say nothing
        if v.ids[id] then v.points = v.points + n end
    end
    v.last = now
    if not v.ids[id] then return end
    v.kills, v.names[mob] = v.kills + 1, true
    if v.kills >= 2 * v.points + 5 then
        local respawn = v.points * (now - v.start) / (v.kills - v.points)
        if respawn <= FAST_S then SaveHotspot(v, respawn) end
    end
end

-- The respawn seconds of a kind of mob if it was seen often enough, else nil.
local function SeenRespawn(id)
    local est = ns.RespawnEstimate and ns.RespawnEstimate(tostring(id))
    return est and est.n >= SEEN_ENOUGH and est.median or nil
end
-- For kinds not measured: the middle one of those that are.
local function TypicalRespawn()
    local list = {}
    for id in pairs(ns.DB and ns.DB.respawns or {}) do
        local r = SeenRespawn(id)
        if r then list[#list + 1] = r end
    end
    table.sort(list)
    return #list >= 10 and list[math.ceil(#list / 2)] or CLASSIC_RESPAWN
end

-- Called by KillsToLevel for every kill that gives XP (xp: without the rested bonus).
function ns.NoteKill(mob, xp)
    local f, now = fight, GetTime()
    if not f or (f.ended and now - f.ended > 1.5) then return end
    local stop = f.ended or now
    local secs = stop - (f.last or f.start)
    f.last, f.n = stop, f.n + 1
    local level = mob and seen[mob]
    if not level or not Alone() or secs > 180 then return end   -- (3 minutes: away from the keyboard)
    pcall(NoteSpot, mob)
    local d = math.max(-8, math.min(5, level - f.level))
    local was = Model().ready
    local s = KillStats()
    local b = s.d[d] or { n = 0, ln = 0 }
    s.d[d] = b
    b.n = b.n + 1
    b.fight = Average(b.fight, b.n, math.max(secs, 0))
    f.diffs[#f.diffs + 1] = b
    local m = s.mobs[mob] or { n = 0, ln = 0 }
    s.mobs[mob] = m
    m.n, m.lv = m.n + 1, level
    m.fight, m.d = Average(m.fight, m.n, math.max(secs, 0)), Average(m.d, m.n, d)
    if about[mob] then m.passive, m.kind = about[mob].passive, about[mob].kind end
    f.diffs[#f.diffs + 1] = m
    -- Real XP: only when it's sure which mob it was (the first of the fight, and your target).
    local should = FormulaXP(f.level, level)
    if xp and f.n == 1 and mob == lastTarget then
        local key = f.level .. ":" .. level
        local r = s.xp[key]
        if r then r[1], r[2], r[3] = r[1] + 1, math.min(r[2], xp), math.max(r[3], xp)
        else s.xp[key] = { 1, xp, xp } end
        if should > 0 then
            for _, e in ipairs({ b, m }) do
                e.xn = (e.xn or 0) + 1
                e.xr = Average(e.xr, e.xn, xp / should)
            end
        end
    end
    model = nil
    if not was and Model().ready then
        if ns.KillTimesReady then ns.KillTimesReady() end
        ns.TellFastest()
    end
end

-- A moment after combat: what the fight cost, shared over its kills.
local function CloseFight(f)
    if fight ~= f or not f.ended or UnitIsDeadOrGhost("player") or UnitLevel("player") ~= f.level then return end
    if f.n == 0 or #f.diffs == 0 then return end
    local hp, mp = Condition()
    local lost
    if hp and f.hp then lost = f.hp - hp end
    if mp and f.mp then lost = math.max(lost or 0, f.mp - mp) end
    if not lost then return end
    f.lost = math.max(lost, 0)
    lost = f.lost / f.n
    for _, b in ipairs(f.diffs) do
        b.ln = b.ln + 1
        b.loss = Average(b.loss, b.ln, lost)
    end
    model = nil
end

local rec = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_TARGET_CHANGED", "PLAYER_DEAD" }) do
    rec:RegisterEvent(e)
end
rec:RegisterUnitEvent("UNIT_SPELLCAST_START", "player")
rec:RegisterEvent("PLAYER_LEVEL_UP")
-- Doing something else than grinding: the time since the last fight says nothing.
local BUSY = {}
for _, e in ipairs({ "MERCHANT_SHOW", "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "MAIL_SHOW",
    "TRAINER_SHOW", "BANKFRAME_OPENED", "TAXIMAP_OPENED", "AUCTION_HOUSE_SHOW", "PLAYER_ENTERING_WORLD" }) do
    BUSY[e] = pcall(rec.RegisterEvent, rec, e)
end
rec:SetScript("OnEvent", function(_, event)
    if not P13TweaksDB then return end
    if ns:Get("levelPlanMeasure") == false then fight = nil; DropGap(); return end
    local now = GetTime()
    if BUSY[event] then
        DropGap()
    elseif event == "PLAYER_LEVEL_UP" then
        C_Timer.After(4, function() ns.TellFastest() end)   -- (after the game's own level-up lines)
    elseif event == "PLAYER_TARGET_CHANGED" then
        pcall(LookAtTarget)
    elseif event == "UNIT_SPELLCAST_START" then
        if not InCombatLockdown() then castAt = now end
    elseif event == "PLAYER_REGEN_DISABLED" then
        pcall(LookAtTarget)
        local ok, hp, mp = pcall(Condition)
        fight = { start = castAt and now - castAt < 5 and castAt or now, n = 0, level = UnitLevel("player"), diffs = {},
                  hp = ok and hp or nil, mp = ok and mp or nil }
        castAt = nil
        pcall(UseGap, fight.start)
    elseif event == "PLAYER_REGEN_ENABLED" then
        local f = fight
        if not f then return end
        f.ended = now
        StartGap(f)
        C_Timer.After(1.2, function() pcall(CloseFight, f) end)   -- (the kill's XP message can come just after)
    elseif event == "PLAYER_DEAD" then
        local level = fight and not fight.ended and lastTarget and seen[lastTarget]
        if level and Alone() then
            local s, d = KillStats(), math.max(-8, math.min(5, level - fight.level))
            s.deaths[d] = (s.deaths[d] or 0) + 1
            model = nil
        end
    end
end)

-- How many kills have been measured, and whether that's enough to plan with (for the plan's menu).
function ns.KillTimesCount() local m = Model(); return m.n, READY end

-- What the measurements say at your level now. Two lists, most XP a minute first (walking and resting included):
-- levels { d, b, rate } and kinds { name, b, rate }. Those that give no XP any more are left out.
local function Ranking()
    local s, L = Model().s, UnitLevel("player")
    local walk, levels, kinds = WalkSeconds(), {}, {}
    for d, b in pairs(s.d) do
        local xp = ns.KillXP(L, L + d)
        if xp > 0 then levels[#levels + 1] = { d = d, b = b, rate = xp / (Cost(b.fight, b.loss) + walk) * 60 } end
    end
    for name, b in pairs(s.mobs) do
        local d = b.lv - L
        local xp = ns.KillXP(L, b.lv, name)
        if xp > 0 then
            local secs = Cost(b.fight * FIGHT_UP ^ (d - b.d), b.loss and b.loss * LOSS_UP ^ (d - b.d)) + walk
            kinds[#kinds + 1] = { name = name, d = d, b = b, rate = xp / secs * 60 }
        end
    end
    local function Faster(a, b) return a.rate > b.rate end
    table.sort(levels, Faster)
    table.sort(kinds, Faster)
    return levels, kinds
end
local function First(list)   -- the best one measured often enough that doesn't keep killing you
    for _, e in ipairs(list) do if e.b.n >= ENOUGH and not Deadly(e.d) then return e end end
end

-- One line in chat, by itself: once there are enough kills, and at every level.
function ns.TellFastest()
    if ns:Get("levelPlanMeasure") == false or not Model().ready then return end
    local L = UnitLevel("player")
    local levels, kinds = Ranking()
    local level, kind = First(levels), First(kinds)
    if not level then return end
    ns:Print(("Fastest XP from mobs for you so far: level %d mobs, about %d XP a minute%s. (/p13 killspeed for more)"):format(L + level.d,
        level.rate, kind and ("; best kind: %s (level %d), about %d"):format(kind.name, kind.b.lv, kind.rate) or ""))
end

ns:RegisterCommand("killspeed", "which mobs give you the most XP per minute, by level and by kind", function()
    local m, L = Model(), UnitLevel("player")
    if m.n == 0 then ns:Print("No kills measured yet. Kill some mobs on your own (not in a group or dungeon) and try again."); return end
    local lines = {}
    local function Say(text, ...)
        lines[#lines + 1] = select("#", ...) > 0 and text:format(...) or text
        ns:Print(lines[#lines])
    end
    local function Figures(b)
        return ("%d kill%s, %.0f s a fight, %s"):format(b.n, b.n == 1 and "" or "s", b.fight,
            b.loss and ("%d%% health or mana lost"):format(b.loss * 100 + 0.5) or "loss unknown")
    end
    local levels, kinds = Ranking()
    Say("By level, most XP a minute first:")
    for _, e in ipairs(levels) do
        Say("  Level %d (%+d): about %d XP a minute (%s%s)", L + e.d, e.d, e.rate, Figures(e.b),
            m.s.deaths[e.d] and (", died " .. m.s.deaths[e.d] .. "x") or "")
    end
    Say("By kind of mob (top 5):")
    for i = 1, math.min(5, #kinds) do
        local e = kinds[i]
        Say("  %s (level %d%s): about %d XP a minute (%s)", e.name, e.b.lv, e.b.passive and ", passive" or "", e.rate, Figures(e.b))
    end
    -- Passive against aggressive, each kind counted by its kills
    local sum = { [true] = { 0, 0 }, [false] = { 0, 0 } }
    for _, e in ipairs(kinds) do
        local t = sum[e.b.passive]
        if t then t[1], t[2] = t[1] + e.b.n, t[2] + e.b.n * e.rate end
    end
    if sum[true][1] >= ENOUGH and sum[false][1] >= ENOUGH then
        Say("Passive mobs: about %d XP a minute. Aggressive: about %d.", sum[true][2] / sum[true][1], sum[false][2] / sum[false][1])
    end
    -- Does the kind of mob change the XP itself?
    local checked, odd = 0, {}
    for name, b in pairs(m.s.mobs) do
        if (b.xn or 0) >= 3 then
            checked = checked + 1
            if math.abs(b.xr - 1) > 0.03 then odd[#odd + 1] = ("%s %+d%%"):format(name, (b.xr - 1) * 100) end
        end
    end
    if checked > 0 then
        table.sort(odd)
        Say(#odd == 0 and "XP per kill: all %d kinds checked gave what their level says, whatever their type."
            or "XP per kill: of %d kinds checked, these differ from what their level says: " .. table.concat(odd, ", "):gsub("%%", "%%%%"), checked)
    end
    local spots = {}
    for _, h in ipairs(P13TweaksDB.hotspots or {}) do spots[#spots + 1] = h end
    table.sort(spots, function(a, b) return a.respawn < b.respawn end)
    if #spots > 0 then Say("Fast respawn places found (top 5 of %d):", #spots) end
    for i = 1, math.min(5, #spots) do
        local h = spots[i]
        Say("  %s %.0f, %.0f: %s, back within about %d s (%d kills from %d spawn points)", h.zone, h.x, h.y, h.names, h.respawn, h.kills, h.points)
    end
    if not m.ready then Say("The plan starts using this after %d kills (%d so far).", READY, m.n) end
    P13TweaksDB.killspeedDebug = lines   -- written to disk by a /reload
end)

ns:RegisterOption({
    key = "levelPlanMeasure", type = "toggle", default = true,
    label = "Find the fastest mobs to level on",
    tooltip = "Works by itself while you play. When you're on your own it times your fights and the walking and resting between them, "
        .. "and notes the XP you really get, for each level and each kind of mob. The leveling plan uses it, and a "
        .. "line in chat tells you the fastest mobs so far each time you level up.\n\n/p13 killspeed shows everything measured.",
})

ns:RegisterOption({
    key = "levelPlanRespawn", type = "toggle", default = true,
    label = "Leveling plan: use fast respawn places",
    tooltip = "Finds places where mobs come back quickly, by itself: from respawns you've seen, and when you kill more mobs "
        .. "in one place than have spawn points there. The mobs-only plan then prefers places that won't run out of mobs, "
        .. "and marks steps with \"fast respawns\".\n\nNeeds \"Find the fastest mobs to level on\" for finding new places. "
        .. "/p13 killspeed lists the ones found.",
    onChange = function() if ns.KillTimesReady then ns.KillTimesReady() end end,
})

---------------------------------------------------------------------------
-- Mob cache: every hostile non-elite spawn on one continent in a level band, in world yards
---------------------------------------------------------------------------

-- (respawn = seconds, nil when not used; fast = measured to be quick. Set by SetRespawns for every plan.)
local cache      -- { cont, lo, hi, spawns = { {wx, wy, map, x, y, minL, maxL, name, id, respawn =, fast =}, ... } }
local job        -- running coroutine
local waiting = {}

local function Covers(cont, lo, hi)
    return cache and cache.cont == cont and cache.lo <= lo and cache.hi >= hi
end

local function BuildCache(cont, lo, hi)
    local lib = _G.LibQuestieDB
    if not (lib and lib.Npc and lib.Npc.GetAllIds and lib.Npc.Get) then return nil, "needs the QuestieDB addon" end
    local areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local Get = lib.Npc.Get
    local myF = (UnitFactionGroup("player") or ""):sub(1, 1)
    local out = { cont = cont, lo = lo, hi = hi, spawns = {} }
    local ids = lib.Npc.GetAllIds()
    for i, id in ipairs(ids) do
        if i % 400 == 0 then coroutine.yield() end
        local okA, minL = pcall(Get, id, "minLevel")
        local okB, maxL = pcall(Get, id, "maxLevel")
        if okA and okB and type(minL) == "number" and type(maxL) == "number" and minL > 0 and maxL >= lo and minL <= hi then
            local _, rank = pcall(Get, id, "rank")
            local _, friendly = pcall(Get, id, "friendlyToFaction")
            local _, fac = pcall(Get, id, "factionID")
            local _, flags = pcall(Get, id, "npcFlags")
            -- "AH" = neutral to both factions (wolves, boars): fine to grind. "A"/"H" alone = that faction's own.
            local own = type(friendly) == "string" and friendly:find(myF, 1, true)
                and not (friendly:find("A", 1, true) and friendly:find("H", 1, true))
            if (rank == nil or rank == 0) and not own
                and not AMBIENT[fac] and (flags == nil or flags == 0) then
                local _, spawns = pcall(Get, id, "spawns")
                local _, name = pcall(Get, id, "name")
                if type(spawns) == "table" then
                    for zone, pts in pairs(spawns) do
                        local map = areaMap[zone]
                        if map and map ~= 0 and type(pts) == "table" then
                            for _, pt in ipairs(pts) do
                                local x, y = pt[1], pt[2]
                                if x and y and x >= 0 and y >= 0 then
                                    local c, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x / 100, y / 100))
                                    if c == cont and w then
                                        local s = out.spawns
                                        s[#s + 1] = { w.x, w.y, map, x, y, minL, maxL, name or "?", id }
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

-- A mob's level for the plan's lines: "level 7" or "level 5-6"; nil when QuestieDB doesn't have it.
function ns.MobLevelText(lo, hi)
    if type(lo) ~= "number" or type(hi) ~= "number" or lo <= 0 or hi < lo then return end
    return lo == hi and ("level %d"):format(lo) or ("level %d-%d"):format(lo, hi)
end

-- How quickly each spawn comes back: a fast place you found, else its kind's seen respawns, else the usual time.
local function SetRespawns()
    local on = ns:Get("levelPlanRespawn") ~= false
    local usual, kinds = on and TypicalRespawn(), {}
    local spots = {}
    for _, h in ipairs(on and P13TweaksDB.hotspots or {}) do
        if h.cont == cache.cont then spots[#spots + 1] = h end
    end
    for i, s in ipairs(cache.spawns) do
        if i % 3000 == 0 then coroutine.yield() end
        s.respawn, s.fast = nil, nil
        if on then
            local id = s[9]
            if kinds[id] == nil then kinds[id] = SeenRespawn(id) or false end
            local r = kinds[id] or nil
            for _, h in ipairs(spots) do
                if h.ids[id] and (s[1] - h.wx) ^ 2 + (s[2] - h.wy) ^ 2 <= (SPOT_R + WANDER) ^ 2 then
                    r = math.min(r or h.respawn, h.respawn)
                end
            end
            s.respawn, s.fast = r or usual, r ~= nil and r <= FAST_S
        end
    end
end

-- Best spot for level L from (wx, wy) counting only mobs of levels lo to hi: returns the spot and the
-- seconds it takes.
local function BestSpotIn(L, wx, wy, need, rested, lo, hi)
    local cells, secsFor = {}, {}
    for _, s in ipairs(cache.spawns) do
        local minL, maxL = s[6], s[7]
        if maxL <= hi and minL >= lo then
            local M = (minL + maxL) / 2
            local xp = ns.KillXP(L, M, s[8])
            if xp > 0 then
                local key = math.floor(s[1] / CELL) .. ":" .. math.floor(s[2] / CELL)
                local c = cells[key]
                local byLevel = secsFor[s[8]]
                if not byLevel then byLevel = {}; secsFor[s[8]] = byLevel end
                byLevel[M] = byLevel[M] or ns.KillSeconds(L, M, s[8])
                if not c then c = { n = 0, xp = 0, secs = 0, supply = 0, fast = 0, wx = 0, wy = 0, maps = {}, names = {}, levels = {} }; cells[key] = c end
                c.n, c.xp, c.wx, c.wy = c.n + 1, c.xp + xp, c.wx + s[1], c.wy + s[2]
                c.secs = c.secs + byLevel[M]
                if s.respawn then c.supply = c.supply + 1 / s.respawn end   -- mobs coming back per second
                if s.fast then c.fast = c.fast + 1 end
                local m = c.maps[s[3]]
                if not m then m = { n = 0, x = 0, y = 0 }; c.maps[s[3]] = m end
                m.n, m.x, m.y = m.n + 1, m.x + s[4], m.y + s[5]
                c.names[s[8]] = (c.names[s[8]] or 0) + 1
                local lv = c.levels[s[8]]   -- { lowest, highest } of the mobs with this name here
                if not lv then c.levels[s[8]] = { minL, maxL }
                else lv[1], lv[2] = math.min(lv[1], minL), math.max(lv[2], maxL) end
            end
        end
    end
    local best, bestT
    for _, c in pairs(cells) do
        if c.n >= MIN_SPAWNS then
            local cx, cy = c.wx / c.n, c.wy / c.n
            local perKill = c.xp / c.n
            local bonus = math.min(rested, need / 2)          -- rested XP doubles kill XP until it's used up
            local kills = math.ceil((need - bonus) / perKill)
            local walk = math.sqrt((cx - wx) ^ 2 + (cy - wy) ^ 2) / RUN_SPEED
            local work = kills * (c.secs / c.n + (CELL / math.sqrt(c.n)) / RUN_SPEED)
            -- the ones standing there first, then no faster than they come back
            if c.supply > 0 then work = math.max(work, (kills - c.n) / c.supply) end
            local t = walk + work
            if not bestT or t < bestT then
                best, bestT = { cell = c, wx = cx, wy = cy, kills = kills, bonus = bonus }, t
            end
        end
    end
    return best, bestT
end

-- Best spot for level L. You chose a mob level: mobs within one level of it, reaching down a level at a time
-- when there's no such spot (never higher than asked). Automatic: every "only mobs from level X up" is tried,
-- so skipping the easy mobs in a place wins when that's more XP for the time. Pauses between tries.
local function BestSpot(L, wx, wy, need, rested)
    local bottom = Gray(L) + 1   -- the lowest level that still gives XP
    local aim = ChosenLevel()
    if aim then
        local hi = math.max(L + aim + 1, bottom + 1)
        for lo = math.max(math.min(L + aim - 1, hi - 1), bottom), bottom, -1 do
            local spot, t = BestSpotIn(L, wx, wy, need, rested, lo, hi)
            if spot then return spot, t end
            coroutine.yield()
        end
        return
    end
    local hi = math.max(L + AutoReach(), bottom)
    local best, bestT
    for lo = bottom, hi do
        local spot, t = BestSpotIn(L, wx, wy, need, rested, lo, hi)
        if spot and (not bestT or t < bestT) then best, bestT = spot, t end
        coroutine.yield()
    end
    return best, bestT
end

local function Describe(spot)
    local c = spot.cell
    local map, mx = nil, -1
    for m, v in pairs(c.maps) do if v.n > mx then map, mx = m, v.n end end
    local v = c.maps[map]
    local names = {}
    for n, k in pairs(c.names) do names[#names + 1] = { n, k } end
    table.sort(names, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
    local list, mobs = {}, {}   -- the names alone, and each with its level (a line each in the window)
    for i = 1, math.min(3, #names) do
        local name = names[i][1]
        list[i] = name
        mobs[i] = { name = name, lvText = ns.MobLevelText(c.levels[name][1], c.levels[name][2]) }
    end
    return map, { math.floor(v.x / v.n * 10 + 0.5) / 10, math.floor(v.y / v.n * 10 + 0.5) / 10 },
        table.concat(list, ", "), mobs
end

-- args: { level, xp (into that level), rested, cont, wx, wy, goal }
-- Returns steps in LevelPlanData's format, or nil + reason.
local function Plan(a)
    SetRespawns()
    local steps = {}
    local function Title(run, to)
        return ("Level %d to %d%s"):format(run.from, to, run.fast and " (fast respawns)" or "")
    end
    local L, x, rested, wx, wy = a.level, a.xp or 0, a.rested or 0, a.wx, a.wy
    local run   -- the step being extended while consecutive levels use the same spot
    local minutes = 0
    while L < a.goal do
        local need = XP_NEED[L] - x
        local spot, secs = BestSpot(L, wx, wy, need, rested)
        if not spot then
            steps[#steps + 1] = { title = "Level " .. L, tasks = { { kind = "level", level = L + 1,
                text = "No good spot found nearby for level " .. L .. " - quests or a dungeon may be better here." } } }
            break
        end
        rested = rested - spot.bonus
        minutes = minutes + secs / 60
        local map, at, names, mobs = Describe(spot)
        -- (same place but other mobs, now that you're higher: a step of its own)
        local same = run and run.map == map and run.task.names == names and math.abs(run.at[1] - at[1]) < 3 and math.abs(run.at[2] - at[2]) < 3
        if same then
            run.task.level = L + 1
            run.kills = run.kills + spot.kills
            run.step.title = Title(run, L + 1)
        else
            run = { from = L, map = map, at = at, kills = spot.kills, fast = spot.cell.fast * 2 >= spot.cell.n }
            run.task = { kind = "level", level = L + 1, map = map, at = at, names = names, mobs = mobs }
            run.step = { title = Title(run, L + 1), tasks = { run.task } }
            steps[#steps + 1] = run.step
        end
        run.task.kills = run.kills   -- the window writes the line from mobs and this (TaskText)
        run.task.text = ("Kill %s around here (about %d kills)"):format(run.task.names, run.kills)
        -- XP per kill here: the window counts the kills again from your real XP while you're at it
        run.task.perKill = spot.cell.xp / spot.cell.n
        wx, wy, L, x = spot.wx, spot.wy, L + 1, 0
        coroutine.yield()
    end
    return steps, minutes
end

-- Starts (or reuses) the work and calls done(steps, minutes) or done(nil, reason) when finished.
function ns.GenerateGrindPlan(a, done)
    if not a.cont then done(nil, "can't tell where you are (inside a dungeon?)"); return end
    -- (+4: mobs up to 5 levels above you, the most the slider allows, at the last level before the goal)
    local lo, hi = math.max(1, Gray(a.level) + 1), math.min(63, a.goal + 4)
    table.insert(waiting, { a = a, done = done })
    if job then return end
    job = coroutine.create(function()
        while #waiting > 0 do
            local w = table.remove(waiting, 1)
            local wlo, whi = math.max(1, Gray(w.a.level) + 1), math.min(63, w.a.goal + 4)
            if not Covers(w.a.cont, wlo, whi) then
                local built, err = BuildCache(w.a.cont, math.min(wlo, lo), math.max(whi, hi))
                if not built then w.done(nil, err) else cache = built end
            end
            if cache then
                -- no pcall here: Plan pauses between levels (coroutine.yield), which can't cross a pcall
                -- in WoW's Lua. An error ends the job and is printed by the ticker below.
                local steps, minutes = Plan(w.a)
                w.done(steps, minutes)
            end
        end
    end)
    local ticker
    ticker = C_Timer.NewTicker(0, function()
        local ok, err = coroutine.resume(job)
        if not ok then
            ns:Print("Leveling plan: " .. tostring(err))
            wipe(waiting)
        end
        if coroutine.status(job) == "dead" then
            ticker:Cancel()
            job = nil
        end
    end)
end
