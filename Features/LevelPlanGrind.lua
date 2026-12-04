-- P13Tweaks: "mobs only" leveling plan generator (used by LevelPlan.lua).
-- For each level from where you are to your goal, finds the spot (a ~200-yard square) with the
-- fastest XP among mobs you can safely kill, from QuestieDB: every hostile, non-elite mob's level and
-- spawn points. Time per spot = walk there + kills needed x (time per kill + walk between mobs).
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
local KILL_SECONDS = 20   -- fight + loot + a bit of drinking, per kill (estimate)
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
-- Nearest class trainer to a world position (for milestone training stops)
---------------------------------------------------------------------------

local function NearestTrainer(cont, wx, wy)
    local list = ns.GetTownNpcs and ns.GetTownNpcs("CLASS")
    if not list then return end
    local areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local best, bestD
    for _, t in ipairs(list) do
        for zone, pts in pairs(t.spawns or {}) do
            local map = areaMap[zone]
            if map and map ~= 0 then
                for _, pt in ipairs(pts) do
                    if pt[1] and pt[1] >= 0 then
                        local c, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(pt[1] / 100, pt[2] / 100))
                        if c == cont and w then
                            local d = math.sqrt((w.x - wx) ^ 2 + (w.y - wy) ^ 2)
                            if not bestD or d < bestD then
                                best, bestD = { npc = t.name, map = map, at = { pt[1], pt[2] }, wx = w.x, wy = w.y }, d
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end
ns.NearestTrainer = NearestTrainer

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

-- Best spot for level L from (wx, wy): returns the spot and the seconds it takes.
local function BestSpot(L, wx, wy, need, rested)
    local cells = {}
    for _, s in ipairs(cache.spawns) do
        local minL, maxL = s[6], s[7]
        if maxL <= L + 1 and minL > Gray(L) then   -- safe to fight solo, and still gives XP
            local xp = ns.KillXP(L, (minL + maxL) / 2)
            if xp > 0 then
                local key = math.floor(s[1] / CELL) .. ":" .. math.floor(s[2] / CELL)
                local c = cells[key]
                if not c then c = { n = 0, xp = 0, wx = 0, wy = 0, maps = {}, names = {} }; cells[key] = c end
                c.n, c.xp, c.wx, c.wy = c.n + 1, c.xp + xp, c.wx + s[1], c.wy + s[2]
                local m = c.maps[s[3]]
                if not m then m = { n = 0, x = 0, y = 0 }; c.maps[s[3]] = m end
                m.n, m.x, m.y = m.n + 1, m.x + s[4], m.y + s[5]
                c.names[s[8]] = (c.names[s[8]] or 0) + 1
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
            local t = walk + kills * (KILL_SECONDS + (CELL / math.sqrt(c.n)) / RUN_SPEED)
            if not bestT or t < bestT then
                best, bestT = { cell = c, wx = cx, wy = cy, kills = kills, bonus = bonus }, t
            end
        end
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
    table.sort(names, function(a, b) return a[2] > b[2] end)
    local list = {}
    for i = 1, math.min(3, #names) do list[i] = names[i][1] end
    return map, { math.floor(v.x / v.n * 10 + 0.5) / 10, math.floor(v.y / v.n * 10 + 0.5) / 10 }, table.concat(list, ", ")
end

-- args: { level, xp (into that level), rested, cont, wx, wy, goal, class, milestones = { [level] = "name" },
--         noTrain = true (just the mobs, no trainer stops - for topping up XP before a training step) }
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
        local map, at, names = Describe(spot)
        local same = run and run.map == map and math.abs(run.at[1] - at[1]) < 3 and math.abs(run.at[2] - at[2]) < 3
        if same then
            run.task.level = L + 1
            run.kills = run.kills + spot.kills
            run.step.title = ("Level %d to %d"):format(run.from, L + 1)
        else
            run = { from = L, map = map, at = at, kills = spot.kills }
            run.task = { kind = "level", level = L + 1, map = map, at = at, names = names }
            run.step = { title = ("Level %d to %d"):format(L, L + 1), tasks = { run.task } }
            steps[#steps + 1] = run.step
        end
        run.task.text = ("Kill %s around here (about %d kills)"):format(run.task.names, run.kills)
        wx, wy, L, x = spot.wx, spot.wy, L + 1, 0
        coroutine.yield()
        -- training stops: milestones, and the goal itself
        local milestone = a.milestones and a.milestones[L]
        if not a.noTrain and (milestone or L == a.goal) then
            local tr = NearestTrainer(a.cont, wx, wy)
            if tr then
                run.step.tasks[#run.step.tasks + 1] = { kind = "train", level = L, npc = tr.npc, map = tr.map, at = tr.at,
                    name = milestone or ("your level " .. L .. " spells") }
                if milestone then run.step.milestone = "Milestone: level " .. L .. " - " .. milestone end
                run = nil   -- after a trip to the trainer, start a new step
                wx, wy = tr.wx, tr.wy
            end
        end
    end
    return steps, minutes
end

-- Starts (or reuses) the work and calls done(steps, minutes) or done(nil, reason) when finished.
function ns.GenerateGrindPlan(a, done)
    if not a.cont then done(nil, "can't tell where you are (inside a dungeon?)"); return end
    local lo, hi = math.max(1, Gray(a.level) + 1), math.min(63, a.goal + 1)
    table.insert(waiting, { a = a, done = done })
    if job then return end
    job = coroutine.create(function()
        while #waiting > 0 do
            local w = table.remove(waiting, 1)
            local wlo, whi = math.max(1, Gray(w.a.level) + 1), math.min(63, w.a.goal + 1)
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
