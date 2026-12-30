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
function ns.KillXP(L, M)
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
---------------------------------------------------------------------------

local LOOT_S = 3            -- seconds to loot
local REST_S = 25           -- seconds to eat / drink back from empty to full (estimate)
local READY = 10            -- kills before the measurements are used
local FIGHT_UP, LOSS_UP = 1.12, 1.25   -- per mob level: longer fights, more lost (guess for levels not measured yet)

local function KillStats()
    local key = (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?")
    if type(P13TweaksDB.killTimes) ~= "table" then P13TweaksDB.killTimes = {} end
    local s = P13TweaksDB.killTimes[key]
    if not s then s = { d = {}, deaths = {} }; P13TweaksDB.killTimes[key] = s end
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

-- Seconds one kill costs at your level L against a level M mob: fight, loot, eating and drinking.
function ns.KillSeconds(L, M)
    if not Model().ready then return KILL_SECONDS end
    local d = math.max(-8, math.min(5, M - L))
    local function At(k)
        local fight, loss = Expect(k)
        return fight + LOOT_S + math.min(loss or 0.3, 1) * REST_S
    end
    local lo = math.floor(d)
    local a = At(lo)
    return lo == d and a or a + (At(lo + 1) - a) * (d - lo)
end

-- The level you chose for mobs, relative to yours - or nil when the plan works it out from your kills.
local function ChosenLevel()
    return ns:Get("levelPlanMobPick") and (tonumber(ns:Get("levelPlanMobAim")) or 1) or nil
end

-- How many levels above you mobs may be when it's automatic: 1 to begin with; 2 and 3 once your kills say you
-- can take them (little lost, or the level below it done 5 times without trouble); less after dying to them.
local function AutoReach()
    local m = Model()
    if not m.ready then return 1 end
    local function Deadly(d)
        local died, b = m.s.deaths[d] or 0, m.s.d[d]
        return died > 0 and died / (died + (b and b.n or 0)) > 0.1
    end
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
local lastTarget
local fight              -- { start, last, ended, n, level, hp, mp, diffs }
local castAt             -- when your last cast with a cast time began: an opener starts before combat does

local function LookAtTarget()
    local name, level, kind = UnitName("target"), UnitLevel("target"), UnitClassification("target")
    if IsSecret(name) or IsSecret(level) or IsSecret(kind) then return end
    if not name or type(level) ~= "number" then return end
    if UnitIsPlayer("target") then return end
    seen[name] = kind == "normal" and level > 0 and level or false
    lastTarget = name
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

-- Called by KillsToLevel for every kill that gives XP.
function ns.NoteKill(mob)
    local f, now = fight, GetTime()
    if not f or (f.ended and now - f.ended > 1.5) then return end
    local stop = f.ended or now
    local secs = stop - (f.last or f.start)
    f.last, f.n = stop, f.n + 1
    local level = mob and seen[mob]
    if not level or not Alone() or secs > 180 then return end   -- (3 minutes: away from the keyboard)
    local d = math.max(-8, math.min(5, level - f.level))
    local was = Model().ready
    local s = KillStats()
    local b = s.d[d] or { n = 0, ln = 0 }
    s.d[d] = b
    b.n = b.n + 1
    b.fight = Average(b.fight, b.n, math.max(secs, 0))
    f.diffs[#f.diffs + 1] = b
    model = nil
    if not was and Model().ready and ns.KillTimesReady then ns.KillTimesReady() end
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
    lost = math.max(lost, 0) / f.n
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
rec:SetScript("OnEvent", function(_, event)
    if not P13TweaksDB then return end
    local now = GetTime()
    if event == "PLAYER_TARGET_CHANGED" then
        pcall(LookAtTarget)
    elseif event == "UNIT_SPELLCAST_START" then
        if not InCombatLockdown() then castAt = now end
    elseif event == "PLAYER_REGEN_DISABLED" then
        pcall(LookAtTarget)
        local ok, hp, mp = pcall(Condition)
        fight = { start = castAt and now - castAt < 5 and castAt or now, n = 0, level = UnitLevel("player"), diffs = {},
                  hp = ok and hp or nil, mp = ok and mp or nil }
        castAt = nil
    elseif event == "PLAYER_REGEN_ENABLED" then
        local f = fight
        if not f then return end
        f.ended = now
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

ns:RegisterCommand("killspeed", "how fast you kill mobs of each level, and which gives the most XP per minute", function()
    local m, L = Model(), UnitLevel("player")
    if m.n == 0 then ns:Print("No kills measured yet. Kill some mobs on your own (not in a group or dungeon) and try again."); return end
    local best, bestRate
    for d = -5, 5 do
        local b = m.s.d[d]
        if b and ns.KillXP(L, L + d) > 0 then
            local secs = b.fight + LOOT_S + math.min(b.loss or 0.3, 1) * REST_S + 8   -- 8: walking to the next one
            local rate = ns.KillXP(L, L + d) / secs * 60
            if b.n >= 5 and (not bestRate or rate > bestRate) then best, bestRate = d, rate end
            ns:Print(("Level %d (%+d): %d kills, %.0f s a fight, %s, about %d XP a minute%s"):format(L + d, d, b.n, b.fight,
                b.loss and ("%d%% health or mana lost"):format(b.loss * 100 + 0.5) or "loss unknown", rate,
                m.s.deaths[d] and (", died " .. m.s.deaths[d] .. "x") or ""))
        end
    end
    if best then ns:Print(("Best so far: level %d mobs."):format(L + best)) end
    if not m.ready then ns:Print(("The plan starts using this after %d kills (%d so far)."):format(READY, m.n)) end
end)

---------------------------------------------------------------------------
-- Mob cache: every hostile non-elite spawn on one continent in a level band, in world yards
---------------------------------------------------------------------------

local cache      -- { cont, lo, hi, spawns = { {wx, wy, map, x, y, minL, maxL, name}, ... } }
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
                                        s[#s + 1] = { w.x, w.y, map, x, y, minL, maxL, name or "?" }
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

-- Best spot for level L from (wx, wy) counting only mobs of levels lo to hi: returns the spot and the
-- seconds it takes.
local function BestSpotIn(L, wx, wy, need, rested, lo, hi)
    local cells, secsFor = {}, {}
    for _, s in ipairs(cache.spawns) do
        local minL, maxL = s[6], s[7]
        if maxL <= hi and minL >= lo then
            local M = (minL + maxL) / 2
            local xp = ns.KillXP(L, M)
            if xp > 0 then
                local key = math.floor(s[1] / CELL) .. ":" .. math.floor(s[2] / CELL)
                local c = cells[key]
                secsFor[M] = secsFor[M] or ns.KillSeconds(L, M)
                if not c then c = { n = 0, xp = 0, secs = 0, wx = 0, wy = 0, maps = {}, names = {}, levels = {} }; cells[key] = c end
                c.n, c.xp, c.wx, c.wy = c.n + 1, c.xp + xp, c.wx + s[1], c.wy + s[2]
                c.secs = c.secs + secsFor[M]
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
            local t = walk + kills * (c.secs / c.n + (CELL / math.sqrt(c.n)) / RUN_SPEED)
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
    local steps = {}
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
            run.step.title = ("Level %d to %d"):format(run.from, L + 1)
        else
            run = { from = L, map = map, at = at, kills = spot.kills }
            run.task = { kind = "level", level = L + 1, map = map, at = at, names = names, mobs = mobs }
            run.step = { title = ("Level %d to %d"):format(L, L + 1), tasks = { run.task } }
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
