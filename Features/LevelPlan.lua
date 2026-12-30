-- P13Tweaks: leveling plan window. You pick a goal (a level, e.g. "Level 4 - Frostbolt") and a style
-- ("Quests + mobs" or "Mobs only"); the window shows the current step as a checklist and puts a map
-- waypoint on the next thing to do. Both styles are worked out in game for whatever character you're on:
--   Quests + mobs: LevelPlanQuests.lua, from QuestieDB quests and the character's real state; when quests
--                  run out before the goal, it carries on with mobs.
--   Mobs only:     LevelPlanGrind.lua, from QuestieDB mob data.
-- Nothing is remembered as "progress": every task is checked against the character's real state
-- (quest log, completed quests, known spells, level) each time, so it works from wherever you are.
-- The plan is worked out again when the goal or style changes, when it runs out before the goal, and
-- when you take or drop a quest it didn't expect - not while you walk around.
local ADDON_NAME, ns = ...

local CHECK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:13:13|t"
local GOLD, GREY, RED, GREEN, R = "|cffffd200", "|cff888888", "|cffff5555", "|cff33ff99", "|r"
local WIDTH = 300
local STYLES = { quests = "Quests + mobs", mobs = "Mobs only" }

local function CharKey()
    local name, realm = UnitFullName("player")
    realm = (realm and realm ~= "") and realm or GetRealmName() or "?"
    return (name or "?") .. "-" .. realm
end

-- Per-character saved bits: goal and style.
local function Me()
    if type(P13TweaksDB.levelPlanChars) ~= "table" then P13TweaksDB.levelPlanChars = {} end
    local c = P13TweaksDB.levelPlanChars[CharKey()]
    if not c then c = {}; P13TweaksDB.levelPlanChars[CharKey()] = c end
    return c
end

---------------------------------------------------------------------------
-- Character state
---------------------------------------------------------------------------

local function QuestDone(q)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(q) end
    return IsQuestFlaggedCompleted and IsQuestFlaggedCompleted(q) or false
end

local function OnQuest(q)
    if C_QuestLog and C_QuestLog.IsOnQuest then return C_QuestLog.IsOnQuest(q) end
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then return C_QuestLog.GetLogIndexForQuestID(q) ~= nil end
    return GetQuestLogIndexByID and (GetQuestLogIndexByID(q) or 0) > 0 or false
end

local function QuestReady(q)   -- in the log with every objective done
    if not OnQuest(q) then return false end
    if C_QuestLog and C_QuestLog.IsComplete then return C_QuestLog.IsComplete(q) and true or false end
    return false
end

local function HaveItem(id)
    local count = (C_Item and C_Item.GetItemCount and C_Item.GetItemCount(id)) or (GetItemCount and GetItemCount(id)) or 0
    return count > 0
end

-- The game's own objective progress for a quest in your log (nil when not in the log). These are what
-- the hand-in checks: items you destroy or put in the bank stop counting.
--   counted objectives: "3/8" (always shown);
--   one-time objectives (x/1): nothing once done; while not done, what's left in words when the quest has
--   more than one objective and the line doesn't already name it, e.g. "still to do: Receive the Boosted
--   Rest buff" (a bare "0/1" says nothing). lineText = the plan line, to avoid repeating it.
local function Progress(q, lineText)
    if not (OnQuest(q) and C_QuestLog and C_QuestLog.GetQuestObjectives) then return end
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q)
    if not ok or type(objs) ~= "table" then return end
    local line = (lineText or ""):lower()
    local counts, left = {}, {}
    for _, o in ipairs(objs) do
        local need = o.numRequired or 0
        if need > 1 then
            counts[#counts + 1] = ("%d/%d"):format(math.min(o.numFulfilled or 0, need), need)
        elseif #objs > 1 and not o.finished and o.text and o.text ~= "" then
            -- the game writes the count before ("0/1 Geomancy...") or after ("...: 0/1"); drop it
            local words = o.text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
            if words ~= "" and not line:find(words:lower(), 1, true) then left[#left + 1] = words end
        end
    end
    local parts = counts
    if #left > 0 then parts[#parts + 1] = "still to do: " .. table.concat(left, "; ") end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- One objective of a quest in your log, found by name (`what` = the item / mob / object the plan line is
-- about): returns finished (true/false) and "n/m" when it's counted - or nil when no objective matches.
local function Objective(q, what)
    if not (what and OnQuest(q) and C_QuestLog and C_QuestLog.GetQuestObjectives) then return end
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q)
    if not ok or type(objs) ~= "table" then return end
    local w = what:lower()
    for _, o in ipairs(objs) do
        if o.text and o.text:lower():find(w, 1, true) then
            local need = o.numRequired or 0
            local count = need > 1 and ("%d/%d"):format(math.min(o.numFulfilled or 0, need), need) or nil
            return o.finished and true or false, count
        end
    end
end

local function TaskDone(t)
    if t.kind == "accept" then return OnQuest(t.q) or QuestDone(t.q) end
    if t.kind == "turnin" then return QuestDone(t.q) end
    if t.kind == "complete" then
        if QuestDone(t.q) or QuestReady(t.q) then return true end
        local done = Objective(t.q, t.what)   -- one objective's line: ticked when that objective is done
        return done or false
    end
    if t.kind == "level" then return UnitLevel("player") >= t.level end
    if t.kind == "travel" or t.kind == "hearth" then
        local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
        local pos = map and C_Map.GetPlayerMapPosition(map, "player")
        if not pos then return false end   -- on the zeppelin / in a loading screen
        local px, py = pos:GetXY()
        local c, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(px, py))
        if c == t.cont then return true end   -- arrived
        -- hearthed: you're at the inn
        return t.kind == "hearth" and w and math.sqrt((w.x - t.wx) ^ 2 + (w.y - t.wy) ^ 2) < 250 or false
    end
    return false
end

-- "If you get X, right-click it" lines never hold a step up.
local function IsOptional(t) return t.optional end

local function StepDone(step)
    for _, t in ipairs(step.tasks) do
        if not IsOptional(t) and not TaskDone(t) then return false end
    end
    return true
end

local function Milestones()
    local _, classFile = UnitClass("player")
    return ns.LevelMilestones and ns.LevelMilestones[classFile] or {}
end

local function GoalLabel(level)
    local m = Milestones()[level]
    return "Level " .. level .. (m and (" - " .. m) or "")
end

-- The goal this character is working towards: the one you picked, until you reach it; then the next
-- class milestone (or the next level). nil only at max level.
local function Goal()
    local me = Me()
    local L = UnitLevel("player")
    if me.goal and me.goal > L then return me.goal end
    local nextM
    for level in pairs(Milestones()) do
        if level > L and (not nextM or level < nextM) then nextM = level end
    end
    if nextM then return nextM end
    if L < (ns.XP_NEED and #ns.XP_NEED + 1 or 60) then return L + 1 end
end

---------------------------------------------------------------------------
-- Building the plan: quest steps (cut at the goal) + generated mob steps
---------------------------------------------------------------------------

local grind = { key = nil, steps = nil, minutes = nil, working = false, err = nil }
local Update   -- forward

local function WorldPos(map, x, y)
    local c, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x / 100, y / 100))
    if w then return c, w.x, w.y end
end

-- Asks LevelPlanQuests for quest steps from where you are; the result arrives later (Update runs again).
-- Not keyed on position or level: walking and levelling up mustn't reshuffle the plan. quest.gen goes up
-- when it should be worked out again (see Update and the events).
local quest = { key = nil, steps = nil, endState = nil, minutes = nil, working = false, err = nil, gen = 0, planned = {},
                readySeen = {},    -- quests in your log that were already finished when the plan was made
                earlySeen = {} }   -- planned quests finished before their step (each replans once)

-- Quests in your log with every objective done.
local function ReadyInLog()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return out end
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local q = info and not info.isHeader and info.questID
        if q and q > 0 and QuestReady(q) then out[q] = true end
    end
    return out
end
local function QuestSteps(from)
    local key = table.concat({ from.goal, from.cont or "?", quest.gen }, ":")
    if quest.key == key then return quest.steps, quest.working, quest.err, quest.endState, quest.minutes end
    quest.key, quest.steps, quest.endState, quest.minutes, quest.err, quest.working = key, nil, nil, nil, nil, true
    if not ns.GenerateQuestPlan then quest.working, quest.err = false, "the quest planner didn't load"; return end
    from.profQuests = ns:Get("levelPlanProfQuests") and true or false
    ns.GenerateQuestPlan(from, function(steps, endState, minutes)
        if quest.key ~= key then return end   -- settings changed meanwhile
        quest.working = false
        if steps then
            quest.steps, quest.endState, quest.minutes = steps, endState, minutes
            wipe(quest.planned)
            for _, s in ipairs(steps) do
                for _, t in ipairs(s.tasks) do if t.q then quest.planned[t.q] = true end end
            end
            quest.readySeen = ReadyInLog()
            wipe(quest.earlySeen)
        else
            quest.err = endState
        end
        Update()
    end)
    return nil, true
end

-- Asks LevelPlanGrind for mob steps from a starting point; the result arrives later (Update is called again).
local function GrindSteps(from)
    -- Not the position: walking around mustn't replan. It's replanned on level-up (the level changes,
    -- and PLAYER_LEVEL_UP clears the key) or when the goal/style changes - from wherever you are then.
    -- After a quest plan it starts where that ends, so that plan's version is part of the key.
    local key = table.concat({ from.level, from.goal, from.cont or "?", from.fromQuests and ("q" .. quest.gen) or "-" }, ":")
    if grind.key == key then return grind.steps, grind.working, grind.err, grind.minutes end
    grind.key, grind.steps, grind.minutes, grind.err, grind.working = key, nil, nil, nil, true
    if not ns.GenerateGrindPlan then grind.working, grind.err = false, "the plan generator didn't load"; return end
    ns.GenerateGrindPlan(from, function(steps, minutes)
        if grind.key ~= key then return end   -- settings changed meanwhile
        grind.working = false
        if steps then grind.steps, grind.minutes = steps, minutes else grind.err = minutes end
        Update()
    end)
    return nil, true
end

---------------------------------------------------------------------------
-- Other continents: the quest plan is also worked out from the far end of each zeppelin / boat you can
-- take (QuestieDB's zeppelin masters and shipmasters), and with your hearthstone if your inn is in a city.
-- The whole trip is timed (walk to the dock, ~4 min wait and ride) and the faster way to the goal wins.
---------------------------------------------------------------------------

local CROSSING_S = 240      -- seconds: waiting for the zeppelin / boat and the ride
local HEARTH_S = 15         -- seconds: casting the hearthstone and the loading screen
local HEARTH_ITEM = 6948
local KILL_WALK_S = 8       -- grinding: seconds from one mob to the next, on top of the kill itself
local HANDIN_DETOUR = 600   -- yards: a finished quest is handed in on the way to the dock if it adds at most this
local EARLY_NEAR = 80       -- yards: a later step's hand-in this close to the current step is shown in it once finished
-- Staying put wins unless the other continent is clearly quicker: its time (trip, hand-ins on the way and the
-- trip back for quests left here included) must be under AWAY_BIAS x the time here.
local AWAY_BIAS = 0.75

local function Points(npc)   -- an NPC's spawns as { map, x, y, cont, wx, wy }
    local out, areaMap = {}, ns.LoadAreaMap and ns.LoadAreaMap() or {}
    for zone, pts in pairs(npc.spawns or {}) do
        local map = areaMap[zone]
        local p = type(pts) == "table" and pts[1]
        if map and map ~= 0 and p and p[1] and p[1] >= 0 then
            local c, wx, wy = WorldPos(map, p[1], p[2])
            if c then out[#out + 1] = { map = map, x = p[1], y = p[2], cont = c, wx = wx, wy = wy } end
        end
    end
    return out
end

local docks
local function Docks()
    if docks then return docks end
    local list = ns.GetTownNpcs and ns.GetTownNpcs("DOCK")
    if not list then return {} end
    docks = {}
    for _, npc in ipairs(list) do
        for _, p in ipairs(Points(npc)) do
            p.name, p.kind = npc.name, npc.sub
            docks[#docks + 1] = p
        end
    end
    return docks
end

-- Where your hearthstone takes you, if it's ready and the inn can be found (an inn in a city whose map
-- has the bind location's name, e.g. Orgrimmar). nil otherwise.
local function HearthPoint()
    local bind = GetBindLocation and GetBindLocation()
    if not bind or bind == "" then return end
    local start, dur = 0, 0
    if C_Container and C_Container.GetItemCooldown then start, dur = C_Container.GetItemCooldown(HEARTH_ITEM)
    elseif GetItemCooldown then start, dur = GetItemCooldown(HEARTH_ITEM) end
    if (start or 0) > 0 and (dur or 0) > 2 and start + dur - GetTime() > 120 then return end
    for _, npc in ipairs(ns.GetTownNpcs and ns.GetTownNpcs("INN") or {}) do
        for _, p in ipairs(Points(npc)) do
            local info = C_Map.GetMapInfo and C_Map.GetMapInfo(p.map)
            if info and info.name == bind then p.name, p.bind = npc.name, bind; return p end
        end
    end
end

local function MapName(map)
    local info = map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
    return info and info.name or "?"
end

-- Ways to another continent from (cont, wx, wy): one per place you'd arrive at, the quickest way there.
-- { cont, arrive = dock, seconds, tasks = { travel lines } }
local function Crossings(cont, wx, wy)
    local hearth = HearthPoint()
    local best = {}
    for _, a in ipairs(Docks()) do
        if a.cont == cont then
            -- on foot, or hearth first when that's quicker
            local walk = math.sqrt((a.wx - wx) ^ 2 + (a.wy - wy) ^ 2) / 7
            local viaHearth
            if hearth and hearth.cont == cont then
                local t = HEARTH_S + math.sqrt((a.wx - hearth.wx) ^ 2 + (a.wy - hearth.wy) ^ 2) / 7
                if t < walk then walk, viaHearth = t, true end
            end
            for _, b in ipairs(Docks()) do
                if b.cont ~= cont and b.kind == a.kind then
                    local key = b.cont .. ":" .. math.floor(b.wx / 300) .. ":" .. math.floor(b.wy / 300)
                    local secs = walk + CROSSING_S
                    if not best[key] or secs < best[key].seconds then
                        local tasks = {}
                        if viaHearth then
                            tasks[#tasks + 1] = { kind = "hearth", text = "Use your hearthstone (to " .. hearth.bind .. ")",
                                cont = b.cont, wx = hearth.wx, wy = hearth.wy, map = hearth.map, at = { hearth.x, hearth.y } }
                        end
                        local what = a.kind == "Shipmaster" and "boat" or "zeppelin"
                        tasks[#tasks + 1] = { kind = "travel", cont = b.cont, map = a.map, at = { a.x, a.y }, npc = a.name,
                            text = ("Take the %s to %s (%s)"):format(what, MapName(b.map), a.name) }
                        best[key] = { cont = b.cont, arrive = b, depart = a, viaHearth = viaHearth, seconds = secs, tasks = tasks }
                    end
                end
            end
        end
    end
    -- the hearthstone itself goes to another continent
    if hearth and hearth.cont ~= cont then
        local key = hearth.cont .. ":" .. math.floor(hearth.wx / 300) .. ":" .. math.floor(hearth.wy / 300)
        best[key] = { cont = hearth.cont, arrive = hearth, seconds = HEARTH_S,
            tasks = { { kind = "hearth", text = "Use your hearthstone (to " .. hearth.bind .. ")", cont = hearth.cont,
                        wx = hearth.wx, wy = hearth.wy } } }
    end
    local out = {}
    for _, c in pairs(best) do out[#out + 1] = c end
    return out
end

-- Total XP from level 1 (to compare where plans end).
local function TotalXP(level, xp)
    local t = xp or 0
    for l = 1, level - 1 do t = t + (ns.XP_NEED[l] or 0) end
    return t
end
-- Seconds to the goal: the quest plan, then mobs for whatever's left.
local function SecondsToGoal(minutes, endState, goal)
    -- the plan knows when it reaches the goal: quests after the ding don't count
    if endState and endState.goalMinutes then return endState.goalMinutes * 60 end
    local s = (minutes or 0) * 60
    if endState and endState.level < goal then
        local left = TotalXP(goal, 0) - TotalXP(endState.level, endState.xp)
        local perKill = ns.KillXP and ns.KillXP(endState.level, endState.level) or (endState.level * 5 + 45)
        s = s + left / math.max(perKill, 1) * ((ns.KillSeconds and ns.KillSeconds(endState.level, endState.level) or 20) + KILL_WALK_S)
    end
    return s
end

local away = { key = nil, best = nil, working = false, pending = 0 }
-- The best plan that starts with a trip to another continent: { travel, steps, endState, minutes, seconds },
-- or nil (none, or still working - then the second result is true).
local function AwayPlan(from)
    if not (ns.GetTownNpcs and ns.XP_NEED and from.cont and from.wx) then return end
    local key = table.concat({ from.goal, from.cont, quest.gen }, ":")
    if away.key == key then return away.best, away.working end
    away.key, away.best, away.working, away.pending = key, nil, false, 0
    -- Quests you'd leave behind here: ones this continent's plan uses (or keeps for after the goal) that
    -- aren't finished. Going away means coming back for them, so the trip back is charged.
    local leftBehind = false
    local homeUsed = quest.endState and quest.endState.diag and quest.endState.diag.used or {}
    for q in pairs(ns.UnfinishedLogQuestsOn and ns.UnfinishedLogQuestsOn(from.cont) or {}) do
        if quest.planned[q] or homeUsed[q] then leftBehind = true; break end
    end
    local ready = ns.ReadyHandIns and ns.ReadyHandIns(from.cont, from.level) or {}
    for _, c in ipairs(Crossings(from.cont, from.wx, from.wy)) do
        local b = c.arrive
        -- Finished quests are handed in on the way to the dock first (nearest first, each one only if it
        -- adds at most HANDIN_DETOUR yards to the walk). Their XP is yours before you board.
        local level, xp, pre, extra = from.level, from.xp, {}, 0
        if c.depart and not c.viaHearth and #ready > 0 then
            local px, py, dock, left = from.wx, from.wy, c.depart, {}
            for _, h in ipairs(ready) do left[#left + 1] = h end
            local function D(ax, ay, bx, by) return math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end
            while #left > 0 do
                local bestI, bestD
                for i, h in ipairs(left) do
                    local detour = D(px, py, h.wx, h.wy) + D(h.wx, h.wy, dock.wx, dock.wy) - D(px, py, dock.wx, dock.wy)
                    if detour <= HANDIN_DETOUR and (not bestD or detour < bestD) then bestI, bestD = i, detour end
                end
                if not bestI then break end
                local h = table.remove(left, bestI)
                extra = extra + bestD / 7 + 5
                pre[#pre + 1] = { kind = "turnin", q = h.q, name = h.name, npc = h.npc, map = h.map, at = { h.x, h.y } }
                px, py = h.wx, h.wy
                xp = xp + h.xp
                while ns.XP_NEED[level] and xp >= ns.XP_NEED[level] do xp = xp - ns.XP_NEED[level]; level = level + 1 end
            end
        end
        if #pre > 0 then
            for i = #pre, 1, -1 do table.insert(c.tasks, 1, pre[i]) end
        end
        local back = leftBehind and c.seconds or 0
        -- (when the hand-ins alone reach the goal there's no reason to go anywhere: the plan here does them too)
        if level < from.goal then
            local args = { level = level, xp = xp, rested = from.rested, cont = b.cont, wx = b.wx, wy = b.wy,
                           map = b.map, x = b.x, y = b.y, goal = from.goal,
                           profQuests = ns:Get("levelPlanProfQuests") and true or false }
            away.working, away.pending = true, away.pending + 1
            ns.GenerateQuestPlan(args, function(steps, endState, minutes)
                if away.key ~= key then return end
                away.pending = away.pending - 1
                if steps then
                    local secs = c.seconds + extra + back + SecondsToGoal(minutes, endState, from.goal)
                    if not away.best or secs < away.best.seconds then
                        away.best = { travel = c, steps = steps, endState = endState, seconds = secs, back = back,
                                      minutes = minutes + (c.seconds + extra) / 60 }
                    end
                end
                if away.pending == 0 then
                    away.working = false
                    if away.best then   -- its quests count as planned (taking one mustn't look like going off the plan)
                        for _, t in ipairs(away.best.travel.tasks) do if t.q then quest.planned[t.q] = true end end
                        for _, s in ipairs(away.best.steps) do
                            for _, t in ipairs(s.tasks) do if t.q then quest.planned[t.q] = true end end
                        end
                    end
                    Update()
                end
            end)
        end
    end
    return nil, away.working
end

-- Returns { title, steps, note } for this character, or nil when there's no goal.
local function ActivePlan()
    local goal = Goal()
    if not goal then return end
    local style = Me().style or "quests"
    local plan = { title = GoalLabel(goal), steps = {} }   -- the style isn't shown (less clutter); it's ticked in the menu

    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    local c, wx, wy, px, py
    if pos then
        px, py = pos:GetXY()
        px, py = px * 100, py * 100
        c, wx, wy = WorldPos(map, px, py)
    end
    local here = { level = UnitLevel("player"), xp = UnitXP("player"), rested = GetXPExhaustion and GetXPExhaustion() or 0,
                   cont = c, wx = wx, wy = wy, goal = goal }

    local grindFrom
    if style == "quests" then
        local qf = { map = map, x = px, y = py }
        for k, v in pairs(here) do qf[k] = v end
        local steps, working, err, endState, minutes = QuestSteps(qf)
        -- the same from the other side of a zeppelin / boat: when that's quicker to the goal, it's the plan
        local alt, altWorking = nil, false
        if steps then alt, altWorking = AwayPlan(here) end
        if alt and alt.seconds < AWAY_BIAS * SecondsToGoal(minutes, endState, goal) then
            local handIns = alt.travel.tasks[1] and alt.travel.tasks[1].kind == "turnin"
            plan.steps[1] = { title = (handIns and "Hand in, then travel to " or "Travel to ") .. MapName(alt.travel.arrive.map),
                              tasks = alt.travel.tasks }
            steps, endState, minutes = alt.steps, alt.endState, alt.minutes
        elseif altWorking then
            plan.note = GREY .. "(checking the other continent too...)" .. R
        end
        if steps then
            for _, s in ipairs(steps) do plan.steps[#plan.steps + 1] = s end
            plan.minutes = minutes
            if endState and endState.level < goal then
                -- quests ran out before the goal: mobs from where they end
                grindFrom = { level = endState.level, xp = endState.xp, rested = 0, cont = endState.cont,
                              wx = endState.wx, wy = endState.wy, goal = goal, fromQuests = true }
            end
        elseif working then
            plan.working = true
        else
            plan.note = "Couldn't plan quests (" .. tostring(err) .. ") - using mobs."
            grindFrom = here
        end
    else
        grindFrom = here
    end

    if grindFrom and grindFrom.level < goal then
        local steps, working, err, minutes = GrindSteps(grindFrom)
        if steps then
            for _, s in ipairs(steps) do plan.steps[#plan.steps + 1] = s end
            if minutes and minutes > 0 then plan.minutes = minutes end
        elseif working then
            plan.working = true
        elseif err then
            plan.note = "Couldn't plan the mob part: " .. err
        end
    end
    return plan
end

---------------------------------------------------------------------------
-- Waypoint
---------------------------------------------------------------------------

local lastWaypoint
local function SetWaypoint(map, at, force)
    if not (at and map) or (not force and not ns:Get("levelPlanWaypoint")) then return end
    local key = map .. ":" .. at[1] .. ":" .. at[2]
    if key == lastWaypoint and not force then return end
    lastWaypoint = key
    if C_Map.SetUserWaypoint and UiMapPoint then
        local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(map, at[1] / 100, at[2] / 100))
        if ok and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
    end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------

local f = CreateFrame("Frame", "P13TweaksLevelPlan", UIParent, "BackdropTemplate")
f:SetSize(WIDTH, 100)
f:SetFrameStrata("MEDIUM")
f:SetClampedToScreen(true)
f:SetMovable(true)
f:EnableMouse(true)
f:RegisterForDrag("LeftButton")
if f.SetBackdrop then
    f:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    f:SetBackdropColor(0, 0, 0, 0.75)
    f:SetBackdropBorderColor(1, 0.82, 0, 0.9)
end
f:Hide()
-- (the title's drag runs these two directly, so what a drag needs is in them, not in hooks)
f:SetScript("OnDragStart", function(self) self.dragging = true; self.PlaceTargets(); self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    self.dragging = nil
    self.PlaceTargets()
    local point, _, relPoint, x, y = self:GetPoint()
    P13TweaksDB.levelPlanPos = { point, relPoint, x, y }
end)

-- The header is the goal: click it to change goal or style.
local headerBtn = CreateFrame("Button", nil, f)
headerBtn:SetPoint("TOPLEFT", 6, -4)
headerBtn:SetSize(WIDTH - 66, 18)
local header = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
header:SetPoint("LEFT", 4, 0)
header:SetWidth(WIDTH - 140)   -- leaves room for the hand-in-later and abandon markers and the arrows
header:SetJustifyH("LEFT")
header:SetWordWrap(false)
headerBtn:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
headerBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Your goal", 1, 1, 1)
    GameTooltip:AddLine("Click to choose a different goal, or how to get there (quests and mobs, or mobs only).", nil, nil, nil, true)
    GameTooltip:Show()
end)
headerBtn:SetScript("OnLeave", GameTooltip_Hide)
-- Only the title text is the button (the rest of the header row drags the window), and dragging the text
-- itself moves the window too.
headerBtn:RegisterForDrag("LeftButton")
headerBtn:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
headerBtn:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
local function SetHeader(text)
    header:SetText(text)
    local w = math.min(header:GetStringWidth() or 0, WIDTH - 140)
    headerBtn:SetWidth(math.max(w, 20) + 8)
end

local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetSize(22, 22)
close:SetPoint("TOPRIGHT", 0, 0)
close:SetScript("OnClick", function()
    ns:Set("levelPlan", false)
    ns:Print("Leveling plan hidden - /p13 plan shows it again.")
end)

local viewIndex   -- step being looked at with the arrows (nil = the current step)
local lastCurrent
local function Arrow(dir, x)
    local b = CreateFrame("Button", nil, f)
    b:SetSize(18, 18)
    b:SetPoint("TOPRIGHT", x, -3)
    local tex = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
    b:SetNormalTexture(tex)
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end
local prev, nextB = Arrow(-1, -40), Arrow(1, -22)

local stepTitle = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
stepTitle:SetPoint("TOPLEFT", headerBtn, "BOTTOMLEFT", 4, -4)
stepTitle:SetWidth(WIDTH - 20)
stepTitle:SetJustifyH("LEFT")

local lines = {}
local function Line(i)
    if not lines[i] then
        local b = CreateFrame("Button", nil, f)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("TOPLEFT")
        -- fixed width (not anchored to the right edge) so wrapped lines report their real height
        -- straight away; otherwise a two-line entry measured as one and the next line overlapped it
        b.text:SetWidth(WIDTH - 20)
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(true)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b:SetScript("OnClick", function(self)
            if self.task and self.task.at then SetWaypoint(self.task.map, self.task.at, true) end
        end)
        b:SetScript("OnEnter", function(self)
            local t = self.task
            if not (t and t.at) then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(t.npc or t.name or "", 1, 1, 1)
            GameTooltip:AddLine(("%.1f, %.1f - click for a waypoint"):format(t.at[1], t.at[2]), 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        lines[i] = b
    end
    return lines[i]
end

---------------------------------------------------------------------------
-- Targeting the mobs to kill: click their line, or press the "P13 Target" macro
-- Addon code can't target; only a real click or key press through the game's secure code can. So each mob line
-- gets an invisible secure button on top of it that runs /targetexact (the nearest mob with that name), and the
-- macro is an ordinary one in your macro list whose text is rewritten as the plan moves on.
-- The buttons are NOT children of (or anchored to) the window: that would make the window itself protected and
-- it couldn't change in combat. They're placed by screen position, hidden in combat (the macro still works).
---------------------------------------------------------------------------

local TARGET_MACRO, MACRO_MAX = "P13 Target", 255
local macroNames = {}   -- what the macro looks for now, in order

-- The names a task's mobs go by (nil: nothing to kill).
local function MobNames(t)
    if t.mobNames then return t.mobNames end
    if t.kind == "level" and t.mobs then
        local out = {}
        for i, m in ipairs(t.mobs) do out[i] = m.name end
        return out
    end
end

-- One /targetexact per name, as many as fit. [noharm][dead] = only when you don't have a living enemy
-- targeted yet, so pressing it over and over never takes you off the one you're fighting, and a corpse
-- doesn't get in the way. `click`: you picked this mob, so the first name is always looked for.
local function TargetText(names, click)
    local body = ""
    for i, name in ipairs(names) do
        local line = "/targetexact " .. ((click and i == 1) and "" or "[noharm][dead]") .. name
        if body ~= "" then line = "\n" .. line end
        if #body + #line > MACRO_MAX then break end
        body = body .. line
    end
    return body
end

local function MacroIndex()
    local i = GetMacroIndexByName and GetMacroIndexByName(TARGET_MACRO) or 0
    return i > 0 and i or nil
end
local function Skipped(name)
    local skip = Me().targetSkip
    return skip and skip[name] or false
end

-- Points the macro at the mobs of `step` that aren't done yet: each line's main mob first, then the others
-- that drop the same item. Left alone in combat (can't change then), while the macro window is open (it would
-- write its own copy back), and on steps with nothing to kill.
local function UpdateMacro(step)
    if not step or not ns:Get("levelPlanTarget") then return end
    local names, seen, any = {}, {}, false
    for rank = 1, 8 do
        for _, t in ipairs(step.tasks) do
            local list = not TaskDone(t) and MobNames(t)
            local name = list and list[rank]
            if name then
                any = true
                if not seen[name] and not Skipped(name) then seen[name] = true; names[#names + 1] = name end
            end
        end
    end
    if not any then return end
    macroNames = names
    local index = MacroIndex()
    if not index or InCombatLockdown() or (MacroFrame and MacroFrame:IsShown()) then return end
    local body = #names > 0 and TargetText(names) or "# every mob is left out"
    if GetMacroBody(index) ~= body then EditMacro(index, TARGET_MACRO, nil, body) end
end

-- Makes the macro if there isn't one yet and puts it on the mouse, ready to drop on an action bar.
local function TakeMacro()
    if InCombatLockdown() then ns:Print("The target macro can't be made in combat - try again after it."); return end
    if not ns:Get("levelPlanTarget") then ns:Print("Turn on \"Leveling plan: target the mobs to kill\" in /p13 first."); return end
    if MacroFrame and MacroFrame:IsShown() then ns:Print("Close the macro window first, then try again."); return end
    local index = MacroIndex()
    if not index then
        local body = #macroNames > 0 and TargetText(macroNames) or "/targetenemy [noharm][dead]"
        -- this character's own macros, or the account's when those are full
        if not pcall(CreateMacro, TARGET_MACRO, "Ability_Hunter_SniperShot", body, true) or not MacroIndex() then
            pcall(CreateMacro, TARGET_MACRO, "Ability_Hunter_SniperShot", body, false)
        end
        index = MacroIndex()
        if not index then ns:Print("Couldn't make the target macro - your macro list may be full."); return end
    end
    PickupMacro(index)
    ns:Print("The \"" .. TARGET_MACRO .. "\" macro is on your mouse: click an action bar slot to put it there. It follows the plan by itself.")
end

local targets = {}   -- the secure buttons, one per mob line on show
local function TargetButton(i)
    if targets[i] then return targets[i] end
    local b = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    b:SetAttribute("type1", "macro")
    b:SetAttribute("useOnKeyDown", false)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("PostClick", function(self, button)
        local l = self.row
        if not (l and l.names) then return end
        if button == "RightButton" then
            if not MacroIndex() then return end
            local me = Me()
            me.targetSkip = me.targetSkip or {}
            local off = not Skipped(l.names[1]) or nil
            for _, name in ipairs(l.names) do me.targetSkip[name] = off end
            Update(true)
        elseif not l.mobRow and l.task and l.task.at then
            SetWaypoint(l.task.map, l.task.at, true)   -- as clicking any other line does
        end
    end)
    b:SetScript("OnEnter", function(self)
        local l = self.row
        if not (l and l.names) then return end
        l:LockHighlight()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(l.names[1], 1, 1, 1)
        GameTooltip:AddLine("Click: target the nearest one" .. ((not l.mobRow and l.task and l.task.at) and ", and set the waypoint" or ""), 0.8, 0.8, 0.8)
        if MacroIndex() then
            GameTooltip:AddLine(Skipped(l.names[1]) and "Right-click: put it back in the target macro"
                or "Right-click: leave it out of the target macro", 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        if self.row then self.row:UnlockHighlight() end
        GameTooltip:Hide()
    end)
    targets[i] = b
    return b
end

local function HideTargets(from)
    for i = from or 1, #targets do targets[i]:Hide() end
end

-- Lays the secure buttons over the mob lines as they stand on the screen now.
local function PlaceTargets()
    if InCombatLockdown() then return end
    local n = 0
    if f:IsVisible() and not f.dragging and ns:Get("levelPlanTarget") then
        for _, l in ipairs(lines) do
            local x, y = l:GetLeft(), l:GetBottom()
            if l:IsShown() and l.names and x and y then
                n = n + 1
                local b = TargetButton(n)
                local s = l:GetEffectiveScale() / UIParent:GetEffectiveScale()
                b.row = l
                b:SetAttribute("macrotext1", TargetText(l.names, true))
                b:ClearAllPoints()
                b:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * s, y * s)
                b:SetSize(l:GetWidth() * s, l:GetHeight() * s)
                b:SetFrameStrata(f:GetFrameStrata())
                b:SetFrameLevel(f:GetFrameLevel() + 10)
                b:Show()
            end
        end
    end
    HideTargets(n + 1)
end
f:HookScript("OnShow", PlaceTargets)
f:HookScript("OnHide", PlaceTargets)
f.PlaceTargets = PlaceTargets   -- for the drag scripts above

-- sameQuest: the line above is about the same quest, so its name isn't repeated
-- Returns the line; for several kinds of mob also a list of theirs, to go under it ({ name, text }).
local function TaskText(t, isCurrent, sameQuest)
    local q = t.name and (GOLD .. t.name .. R) or ""
    local s
    local showLv = ns:Get("levelPlanMobLevels")   -- the level of the mobs to kill, after their name
    if t.kind == "level" and t.names and t.kills then
        local kills = t.kills
        if t.perKill and t.perKill > 0 and isCurrent and UnitLevel("player") < t.level then
            -- the step you're on: count the kills from your real XP now (the plan's count was a guess made
            -- when it was worked out; quests may have given more or less since). Rested XP doubles kill XP.
            local left = TotalXP(t.level, 0) - TotalXP(UnitLevel("player"), UnitXP("player"))
            local rested = math.min(GetXPExhaustion and GetXPExhaustion() or 0, left / 2)
            kills = math.max(1, math.ceil((left - rested) / t.perKill))
        end
        local mobs = {}
        for i, m in ipairs(t.mobs or {}) do
            mobs[i] = { name = m.name, text = m.name .. (showLv and m.lvText and (" (" .. m.lvText .. ")") or "") }
        end
        if #mobs > 1 then   -- several kinds of mob: one under the other, any mix of them counts
            return ("Kill about %d of these around here:"):format(kills), mobs
        end
        return ("Kill %s around here (about %d kills)"):format(mobs[1] and mobs[1].text or t.names, kills)
    end
    if t.kind == "accept" and t.item and not OnQuest(t.q) and not QuestDone(t.q) and HaveItem(t.item) then
        -- the quest starts from an item and it's in your bags now: say exactly what to do
        return GREEN .. "Right-click the " .. (t.name or "item") .. " in your bags to start its quest" .. R
    end
    if t.text and t.kind == "complete" and t.name then
        s = sameQuest and t.text or (q .. ": " .. t.text)   -- which quest it's for
        if showLv and t.lvText then s = s .. " (" .. t.lvText .. ")" end
    elseif t.text then
        s = t.text
    elseif t.kind == "accept" then
        s = "Take " .. q .. " from " .. (t.npc or "?")
    elseif t.kind == "turnin" then
        s = "Hand in " .. q .. " to " .. (t.npc or "?")
    elseif t.kind == "complete" then
        s = "Finish " .. q
    elseif t.kind == "level" then
        s = "Level " .. t.level
    end
    if t.leftover and t.q then   -- optional "finish what you started" line: how far along it is
        local p = Progress(t.q)
        if p then s = s .. "  (" .. p .. ")" end
    end
    if t.kind == "complete" and t.q then
        -- a line for one objective shows that objective's count; otherwise (no match) the quest's
        local found, count = Objective(t.q, t.what)
        local p
        if found ~= nil then p = count else p = Progress(t.q, t.text) end
        if p then s = s .. "  " .. GOLD .. "(" .. p .. ")" .. R end
    end
    if t.kind ~= "level" and t.level and UnitLevel("player") < t.level then s = s .. RED .. " (needs level " .. t.level .. ")" .. R end
    return s
end

local function Place()
    f:ClearAllPoints()
    local p = P13TweaksDB.levelPlanPos
    if p then f:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else f:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120) end
end

local pending = false
local function Queue()
    if pending then return end
    pending = true
    C_Timer.After(0.3, function() pending = false; Update() end)
end

prev:SetScript("OnClick", function() viewIndex = math.max(1, (viewIndex or lastCurrent or 1) - 1); Update(true) end)
nextB:SetScript("OnClick", function() viewIndex = (viewIndex or lastCurrent or 1) + 1; Update(true) end)

-- Shows a message instead of a checklist.
local function ShowMessage(text)
    stepTitle:SetText(text)
    for _, l in ipairs(lines) do l:Hide(); l.task, l.names = nil, nil end
    PlaceTargets()
    prev:SetEnabled(false)
    nextB:SetEnabled(false)
    f:SetHeight(30 + stepTitle:GetStringHeight() + 10)
    f:Show()
end

---------------------------------------------------------------------------
-- Quests you can abandon: in your log, but the quest plan has no use for them before your goal.
-- Only with "Quests + mobs" and once the plan is worked out (mobs-only uses no quests at all, so
-- every quest would show). Quests the planner kept for after the goal ("still in the log at the end
-- of the plan") are not counted: they're useful, just not yet.
---------------------------------------------------------------------------

local drop = { set = {}, n = 0 }

local function KeptForLater(q)
    local function Used(es) return es and es.diag and es.diag.used and es.diag.used[q] end
    return Used(quest.endState) or (away.best and Used(away.best.endState))
end

-- Finished quests the plan doesn't use are never "abandon": a finished quest always pays out. They're
-- listed apart ("hand in when you pass by"), each with where it goes and why the plan isn't going there.
local later = { set = {}, n = 0 }
local whereCache = { key = nil, byQ = {} }   -- finished quests' hand-ins on this continent (per plan version)

local function LaterInfo(q, title)
    if whereCache.key ~= quest.key then
        whereCache.key, whereCache.byQ = quest.key, {}
        local cont = quest.endState and quest.endState.cont
        for _, h in ipairs(cont and ns.ReadyHandIns and ns.ReadyHandIns(cont, UnitLevel("player")) or {}) do
            whereCache.byQ[h.q] = h
        end
    end
    local h = whereCache.byQ[q]
    local skipped = quest.endState and quest.endState.diag and quest.endState.diag.skipped and quest.endState.diag.skipped[q]
    local where = h and ("%s, %s"):format(h.npc or "?", MapName(h.map)) or nil
    local why
    if skipped and skipped:find("continent") then why = "its hand-in is on another continent"
    elseif skipped then why = "the plan can't place it (" .. skipped .. ")"
    else why = "not worth a special trip before your goal" end
    return { title = title, where = where, why = why, xp = h and h.xp }
end

local function ComputeDrop(plan)
    wipe(drop.set); drop.n = 0
    wipe(later.set); later.n = 0
    if not ns:Get("levelPlanAbandon") or not plan or plan.working or (Me().style or "quests") ~= "quests" or not quest.steps or quest.working then return end
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then return end
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local q = info and not info.isHeader and info.questID
        -- (a finished quest the plan doesn't hand in is always listed, even when it's "kept for later":
        -- otherwise it would show nowhere and you'd wonder why the plan ignores it)
        if q and q > 0 and not quest.planned[q] then
            local title = info.title or ("quest " .. q)
            if QuestReady(q) then
                later.set[q] = LaterInfo(q, title)
                later.n = later.n + 1
            elseif not KeptForLater(q) then
                drop.set[q] = title
                drop.n = drop.n + 1
            end
        end
    end
end

-- In the plan window: the game's "quest ready" mark with a count, left of the X; only there when needed.
local laterBtn = CreateFrame("Button", nil, f)
laterBtn:SetSize(16, 16)
-- (placed in UpdateDrop: right-aligned, just left of the X when that's showing, else where the X would be)
laterBtn:SetNormalTexture("Interface\\GossipFrame\\ActiveQuestIcon")
laterBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
laterBtn.count = laterBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
laterBtn.count:SetPoint("RIGHT", laterBtn, "LEFT", -1, 0)   -- count on the left, like the X's
laterBtn:Hide()
laterBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Finished - hand in when you pass by", 1, 1, 1)
    GameTooltip:AddLine("Keep these: they pay out whenever you hand them in. The plan just isn't going that way before your goal.", nil, nil, nil, true)
    local list = {}
    for _, v in pairs(later.set) do list[#list + 1] = v end
    table.sort(list, function(a, b) return a.title < b.title end)
    for _, v in ipairs(list) do
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(v.title .. (v.xp and ("  (+%d XP)"):format(math.floor(v.xp)) or ""), 1, 0.82, 0)
        if v.where then GameTooltip:AddLine("  Hand in: " .. v.where, 0.9, 0.9, 0.9) end
        GameTooltip:AddLine("  Why not now: " .. v.why, 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end)
laterBtn:SetScript("OnLeave", GameTooltip_Hide)

-- In the plan window: a small "X" with a count, left of the arrows; only there when there's something to drop.
local dropBtn = CreateFrame("Button", nil, f)
dropBtn:SetSize(16, 16)
dropBtn:SetPoint("TOPRIGHT", -60, -4)
dropBtn:SetNormalTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
dropBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
dropBtn.count = dropBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
dropBtn.count:SetPoint("RIGHT", dropBtn, "LEFT", -1, 0)
dropBtn:Hide()
dropBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Quests you can abandon", 1, 1, 1)
    GameTooltip:AddLine("Your plan doesn't use these before your goal:", nil, nil, nil, true)
    local names = {}
    for _, name in pairs(drop.set) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do GameTooltip:AddLine("  " .. name, 1, 0.82, 0) end
    GameTooltip:AddLine("They're marked with an X in your quest log. Click to open it.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end)
dropBtn:SetScript("OnLeave", GameTooltip_Hide)
dropBtn:SetScript("OnClick", function()
    if ToggleQuestLog then ToggleQuestLog() end
end)

-- In the game's quest log (Mainline QuestMapFrame): an X in the empty space left of the quest's name.
-- Only reads Blizzard's title buttons and adds our own texture; never calls into their code.
local function MarkQuestLog()
    local pool = QuestScrollFrame and QuestScrollFrame.titleFramePool
    if not pool then return end
    for button in pool:EnumerateActive() do
        local can = button.questID and drop.set[button.questID] ~= nil
        if can and not button.p13Drop and button.Text then
            local t = button:CreateTexture(nil, "OVERLAY")
            t:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
            t:SetSize(14, 14)
            t:SetPoint("TOPRIGHT", button.Text, "TOPLEFT", -3, 1)
            button.p13Drop = t
        end
        if button.p13Drop then button.p13Drop:SetShown(can) end
    end
end
if hooksecurefunc and QuestLogQuests_Update then hooksecurefunc("QuestLogQuests_Update", MarkQuestLog) end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("QuestMapLogTitleButton.OnEnter", function(_, _, questID)
        if questID and drop.set[questID] and GameTooltip:IsShown() then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("P13 leveling plan: not needed before your goal - you can abandon it.", 1, 0.4, 0.4, true)
            GameTooltip:Show()
        elseif questID and later.set[questID] and GameTooltip:IsShown() then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("P13 leveling plan: keep it and hand it in when you pass by - " .. later.set[questID].why .. ".", 1, 0.82, 0, true)
            GameTooltip:Show()
        end
    end, dropBtn)
end

local function UpdateDrop(plan)
    ComputeDrop(plan)
    dropBtn.count:SetText(drop.n > 1 and drop.n or "")
    dropBtn:SetShown(drop.n > 0)
    laterBtn.count:SetText(later.n > 1 and later.n or "")
    laterBtn:SetShown(later.n > 0)
    laterBtn:ClearAllPoints()
    if drop.n > 0 then
        -- left of the X and its count
        local gap = (dropBtn.count:GetText() or "") ~= "" and (dropBtn.count:GetStringWidth() + 4) or 3
        laterBtn:SetPoint("RIGHT", dropBtn, "LEFT", -gap, 0)
    else
        laterBtn:SetPoint("TOPRIGHT", -60, -4)
    end
    MarkQuestLog()
end

Update = function(browsing)
    if not P13TweaksDB or not ns:Get("levelPlan") then f:Hide(); wipe(drop.set); drop.n = 0; wipe(later.set); later.n = 0; MarkQuestLog(); return end
    local plan = ActivePlan()
    UpdateDrop(plan)
    if not plan then
        if Me().opened then
            SetHeader("Leveling plan")
            ShowMessage("Click the title above to choose a goal.")
        else
            f:Hide()
        end
        return
    end
    local steps = plan.steps

    local current = #steps + 1
    for i, step in ipairs(steps) do
        if not StepDone(step) then current = i; break end
    end
    -- Work the quest plan out again (from where you are now) when it ran out before the goal, or when a
    -- quest it didn't expect was taken, or one it counted on was dropped. Not more than every 10 seconds.
    if (Me().style or "quests") == "quests" and quest.steps and not plan.working and GetTime() - (quest.lastGen or 0) > 10 then
        local level = UnitLevel("player")
        local again = #steps > 0 and current > #steps and level < Goal()
        -- off the plan's pace: 2+ levels from what it expected for this step, or the next thing to do is
        -- taking a quest you're still too low for (the earlier lines of a step can level you first, so
        -- only the first line not done yet counts)
        local cs = steps[current]
        if cs and cs.expect and math.abs(level - cs.expect) >= 2 then again = true end
        if cs then
            for _, t in ipairs(cs.tasks) do
                if not IsOptional(t) and not TaskDone(t) then
                    if t.kind == "accept" and t.level and level < t.level then again = true end
                    break
                end
            end
        end
        for q in pairs(quest.recheck or {}) do
            -- (only quests from QUEST_ACCEPTED / QUEST_REMOVED land here, so "not on it" means dropped)
            if (OnQuest(q) and not quest.planned[q]) or (quest.planned[q] and not OnQuest(q) and not QuestDone(q)) then
                again = true
            end
        end
        quest.recheck = nil
        -- a quest the plan wasn't counting on is now finished (e.g. its items dropped while you did
        -- something else): its hand-in may be worth it, so work the plan out again. Once per quest.
        for q in pairs(ReadyInLog()) do
            if not quest.planned[q] and not quest.readySeen[q] then
                quest.readySeen[q] = true
                again = true
            end
        end
        -- a quest the plan counts on was finished sooner than planned (its objective lines are still in a later
        -- step - kills along the way, its mobs near another step): work the plan out again so the hand-in
        -- moves up and the leftover lines go. Once per quest.
        for i = current + 1, #steps do
            for _, t in ipairs(steps[i].tasks) do
                if t.kind == "complete" and t.q and not quest.earlySeen[t.q] and QuestReady(t.q) then
                    quest.earlySeen[t.q] = true
                    again = true
                end
            end
        end
        if again then
            quest.gen, quest.lastGen = quest.gen + 1, GetTime()
            C_Timer.After(0, Update)
        end
    end
    UpdateMacro(steps[current])
    if current ~= lastCurrent then viewIndex = nil; lastCurrent = current end   -- moved on: follow it
    if not browsing and viewIndex == current then viewIndex = nil end
    local shown = math.min(math.max(viewIndex or current, 1), math.max(#steps, 1))
    if viewIndex then viewIndex = shown end

    SetHeader(plan.title)
    local goal = Goal()

    if #steps == 0 or (current > #steps and not viewIndex) then
        if UnitLevel("player") >= goal then
            ShowMessage(CHECK .. " Goal reached! Click the title to pick your next one.")
        elseif plan.working then
            ShowMessage(GREY .. "Working out the best places to level..." .. R)
        else
            ShowMessage(plan.note or "Nothing left in this plan - click the title to pick another goal.")
        end
        return
    end

    prev:SetEnabled(shown > 1)
    nextB:SetEnabled(shown < #steps)
    local step = steps[shown]
    local title = step.title .. GREY .. ("   %d/%d"):format(shown, #steps) .. R
    if shown ~= current then title = title .. GREY .. (shown < current and "  (done)" or "  (later)") .. R end
    if step.milestone then title = title .. "\n" .. GOLD .. step.milestone .. R end
    if plan.note then title = title .. "\n" .. GREY .. plan.note .. R end
    if plan.working then title = title .. "\n" .. GREY .. "(still working out the rest...)" .. R end
    stepTitle:SetText(title)

    local y = -4 - 18 - 4 - stepTitle:GetStringHeight() - 6
    -- Hand-ins planned for a later step whose quest is already finished, at someone right by this step's
    -- people or places: shown here too, so you hand them in now (display only - the step itself is unchanged).
    local list = step.tasks
    if shown == current then
        list = {}
        for _, t in ipairs(step.tasks) do list[#list + 1] = t end
        local here = {}
        for _, t in ipairs(step.tasks) do
            if t.map and t.at then
                local c, wx, wy = WorldPos(t.map, t.at[1], t.at[2])
                if c then here[#here + 1] = { c, wx, wy } end
            end
        end
        local seenQ = {}
        for i = current + 1, #steps do
            for _, t in ipairs(steps[i].tasks) do
                if t.kind == "turnin" and t.q and not seenQ[t.q] and t.map and t.at and QuestReady(t.q) then
                    local c, wx, wy = WorldPos(t.map, t.at[1], t.at[2])
                    for _, h in ipairs(here) do
                        if c == h[1] and math.sqrt((wx - h[2]) ^ 2 + (wy - h[3]) ^ 2) < EARLY_NEAR then
                            seenQ[t.q] = true
                            list[#list + 1] = t
                            break
                        end
                    end
                end
            end
        end
    end

    local target
    local n = 0
    local prevTask
    -- names: the mobs a click on this line targets; mobRow: one mob's own line under "Kill about N of these"
    local function Put(t, text, grey, names, mobRow)
        n = n + 1
        local l = Line(n)
        l.task, l.names, l.mobRow = t, names, mobRow
        if names and Skipped(names[1]) then text = text .. GREY .. "  (not in macro)" .. R end
        l.text:SetText(text)
        if grey then l.text:SetTextColor(0.6, 0.6, 0.6) else l.text:SetTextColor(1, 1, 1) end
        local h = l.text:GetStringHeight() + 3
        l:SetSize(WIDTH - 20, h)
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 10, y)
        l:Show()
        y = y - h
    end
    for _, t in ipairs(list) do
        local done = TaskDone(t)
        local optional = IsOptional(t)
        local sameQuest = prevTask and prevTask.kind == "complete" and t.kind == "complete" and prevTask.q == t.q
        prevTask = t
        local text, mobs = TaskText(t, shown == current, sameQuest)
        -- drop-dependent lines look like any other: they're part of the plan, they just can't hold it up
        -- ...except the optional "finish what you started" leftovers, which are grey: extra, not the plan
        local grey = done or t.leftover
        Put(t, (done and (CHECK .. " " .. GREY) or "  - ") .. text .. (done and R or ""), grey,
            not done and not mobs and MobNames(t) or nil)
        for _, m in ipairs(mobs or {}) do Put(t, "      - " .. m.text, grey, not done and { m.name } or nil, true) end
        -- the waypoint goes to the first thing not done yet (a required one before optional ones)
        if not done and t.at and (not target or (IsOptional(target) and not optional)) then target = t end
    end
    for i = n + 1, #lines do lines[i]:Hide(); lines[i].task, lines[i].names = nil, nil end
    f:SetHeight(-y + 10)
    f:Show()
    PlaceTargets()
    if shown == current and target then SetWaypoint(target.map, target.at) end
end
ns.UpdateLevelPlan = function() Update() end

-- A plain-text copy of the plan as it stands, for the character snapshot (so Claude can read what the
-- generator made). Colour codes and icons are stripped.
ns.LevelPlanDump = function()
    local plan = ActivePlan()
    if not plan then return { none = true } end
    local function Plain(s)
        return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""))
    end
    local out = { goal = Goal(), style = Me().style or "quests", title = plan.title, minutes = plan.minutes,
                  working = plan.working or nil, note = plan.note, steps = {},
                  questDiag = quest.endState and quest.endState.diag, questEnd = quest.endState and quest.endState.level,
                  homeSeconds = quest.steps and SecondsToGoal(quest.minutes, quest.endState, Goal()) or nil,
                  awaySeconds = away.best and away.best.seconds or nil,
                  awayBackSeconds = away.best and away.best.back or nil,
                  homeGoalMinutes = quest.endState and quest.endState.goalMinutes or nil,
                  awayTo = away.best and MapName(away.best.travel.arrive.map) or nil,
                  awayWorking = away.working or nil, docks = #Docks(), hearth = HearthPoint() and HearthPoint().name or nil }
    local function Steps(list, into)
        for _, step in ipairs(list or {}) do
            local s = { title = Plain(step.title), expect = step.expect, milestone = step.milestone, done = StepDone(step) or nil, lines = {} }
            for _, t in ipairs(step.tasks) do
                local text, mobs = TaskText(t)
                local line = Plain(text)
                for i, m in ipairs(mobs or {}) do line = line .. (i > 1 and ", " or " ") .. m.text end
                if t.at then line = line .. (" @ %s %.1f,%.1f"):format(tostring(t.map), t.at[1], t.at[2]) end
                if t.q then line = line .. " [q" .. t.q .. "]" end
                if TaskDone(t) then line = "(done) " .. line end
                s.lines[#s.lines + 1] = line
            end
            into[#into + 1] = s
        end
    end
    Steps(plan.steps, out.steps)
    -- the other-continent plan too (shown or not), with why it would leave quests out
    if away.best then
        out.awaySteps = {}
        Steps({ { title = "Travel", tasks = away.best.travel.tasks } }, out.awaySteps)
        Steps(away.best.steps, out.awaySteps)
        out.awayEnd = away.best.endState and away.best.endState.level
        out.awayDiag = away.best.endState and away.best.endState.diag
        out.awayQuestMinutes = away.best.minutes
    end
    return out
end

---------------------------------------------------------------------------
-- Goal / style menu
---------------------------------------------------------------------------

local function GoalChoices()
    local L = UnitLevel("player")
    local set, list = {}, {}
    local function Add(level) if level > L and level <= 60 and not set[level] then set[level] = true; list[#list + 1] = level end end
    for level in pairs(Milestones()) do Add(level) end
    Add(L + 1)
    for _, level in ipairs({ 10, 15, 20, 30, 40, 50, 60 }) do Add(level) end
    table.sort(list)
    return list
end

local function SetGoal(level) Me().goal = level; grind.key, quest.key = nil, nil; viewIndex = nil; Update() end
local function SetStyle(style) Me().style = style; grind.key, quest.key = nil, nil; viewIndex = nil; Update() end

-- Works the whole plan out again from where you stand now, same goal and style. The plan already does
-- this by itself when you go off it; this is for when you know better (hearthed, flew somewhere, skipped
-- a step on purpose).
local function Recalculate()
    quest.gen, quest.lastGen = quest.gen + 1, GetTime()
    grind.key, quest.key = nil, nil
    viewIndex = nil
    Update()
end

headerBtn:SetScript("OnClick", function(self)
    local goal, style = Goal(), Me().style or "quests"
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(self, function(_, root)
            root:CreateTitle("Goal")
            for _, level in ipairs(GoalChoices()) do
                root:CreateRadio(GoalLabel(level), function() return goal == level end, function() SetGoal(level) end)
            end
            root:CreateDivider()
            root:CreateTitle("How")
            for _, key in ipairs({ "quests", "mobs" }) do
                root:CreateRadio(STYLES[key], function() return style == key end, function() SetStyle(key) end)
            end
            root:CreateCheckbox("Include profession quests", function() return ns:Get("levelPlanProfQuests") end,
                function() ns:Set("levelPlanProfQuests", not ns:Get("levelPlanProfQuests")) end)
            local pick = root:CreateButton("Level of mobs to kill")
            local n, need = 0, 0
            if ns.KillTimesCount then n, need = ns.KillTimesCount() end
            pick:CreateRadio(n >= need and "Automatic - from how fast you kill" or ("Automatic - measuring your kills (%d of %d)"):format(n, need),
                function() return not ns:Get("levelPlanMobPick") end, function() ns:Set("levelPlanMobPick", false) end)
            for a = 4, -2, -1 do
                pick:CreateRadio(a == 0 and "Around your level" or ("Around %d level%s %s you"):format(math.abs(a), math.abs(a) == 1 and "" or "s", a > 0 and "above" or "below"),
                    function() return ns:Get("levelPlanMobPick") and ns:Get("levelPlanMobAim") == a end,
                    function() P13TweaksDB.levelPlanMobAim = a; ns:Set("levelPlanMobPick", true) end)
            end
            root:CreateDivider()
            root:CreateButton("Recalculate from here", Recalculate)
            if ns:Get("levelPlanTarget") then root:CreateButton("Get the target macro for your action bar", TakeMacro) end
        end)
    else
        -- no menu API: cycle the style, which is the more common change
        SetStyle(style == "quests" and "mobs" or "quests")
    end
end)

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local ev = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "QUEST_REMOVED", "QUEST_LOG_UPDATE",
    "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UI_SCALE_CHANGED",
    "DISPLAY_SIZE_CHANGED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if not P13TweaksDB then return end
    -- combat is starting (this comes just before secure buttons lock): the lines can move in combat and the
    -- buttons over them can't, so they go; the update after combat puts them back and catches the macro up
    if event == "PLAYER_REGEN_DISABLED" then HideTargets(); return end
    if event == "PLAYER_ENTERING_WORLD" then Place() end
    if (event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED") and type(arg1) == "number" and arg1 > 0 then
        quest.recheck = quest.recheck or {}
        quest.recheck[arg1] = true
    end
    if event == "PLAYER_LEVEL_UP" then grind.key = nil end   -- replan the mob parts from the new level
    Queue()
end)

---------------------------------------------------------------------------
-- Options and command
---------------------------------------------------------------------------

ns:RegisterOption({
    key = "levelPlan", type = "toggle", default = true,
    label = "Show the leveling plan",
    tooltip = "A small window with the current step of your leveling plan: what to pick up, kill and hand in, ticked off "
        .. "by itself as you go. Click its title to choose your goal (a level, or a class milestone like Frostbolt) and how "
        .. "to get there: quests and mobs, or mobs only. Use the arrows to look at other steps; click a line for a map "
        .. "waypoint. Drag to move.\n\n"
        .. "Plans are worked out in game for whatever character you're on, from QuestieDB's quests and mobs (needs "
        .. "QuestieDB): what you can take, where it all is, the XP each quest gives on Forever. It reads your quest log "
        .. "and level each time, so it picks up wherever you are, and works the plan out again if you go off it.\n\nAlso: /p13 plan",
    onChange = function() Update() end,
})

ns:RegisterOption({
    key = "levelPlanWaypoint", type = "toggle", default = true,
    label = "Leveling plan: waypoint to the next thing to do",
    tooltip = "Puts the game's map waypoint (and the arrow on your screen) on the next quest giver, hand-in or area in the plan, "
        .. "moving it as you tick things off. Off: clicking a line in the plan still sets one.",
})

-- Your kills have now been timed often enough to plan with: work the mobs-only plan out again, once.
ns.KillTimesReady = function()
    if (Me().style or "quests") == "mobs" then grind.key = nil; Queue() end
end

local mobPickTimer = 0   -- dragging the slider changes it several times: replan once it rests
ns:RegisterOption({
    key = "levelPlanMobPick", type = "toggleSlider", default = false,
    label = "Leveling plan: choose the level of mobs to kill",
    before = "Leveling plan: I choose the mobs' level, compared to mine",
    numberKey = "levelPlanMobAim", numberDefault = 1, min = -2, max = 4, step = 1, format = "%+d",
    tooltip = "Off: the plan works it out. It times your fights when you're on your own (how long they take, how much "
        .. "health or mana they cost) and picks the mobs that give you the most XP for the time. It starts with mobs up to 1 level "
        .. "above you and goes higher when your fights go well.\n\nOn: it looks for mobs around the level you set (0 = yours), "
        .. "and lower ones only when there's no good spot with those.\n\nQuests: mobs well above the level you set are "
        .. "left out, but easy ones aren't, since the quest itself gives most of the XP.\n\n/p13 killspeed shows what has been measured.",
    onChange = function()
        mobPickTimer = mobPickTimer + 1
        local mine = mobPickTimer
        C_Timer.After(0.5, function()
            if mine == mobPickTimer then grind.key, quest.key, away.key = nil, nil, nil; Update() end
        end)
    end,
})

ns:RegisterOption({
    key = "levelPlanMobLevels", type = "toggle", default = true,
    label = "Leveling plan: show the level of mobs to kill",
    tooltip = "Puts the level (or level range) after the name of each mob the plan tells you to kill, "
        .. "e.g. \"Kill 10 Young Wolf (level 1-2)\".",
    onChange = function() Update() end,
})

ns:RegisterOption({
    key = "levelPlanTarget", type = "toggle", default = true,
    label = "Leveling plan: target the mobs to kill",
    tooltip = "Click a mob's line in the plan window (out of combat) to target the nearest one.\n\n"
        .. "There's also a macro for your action bar: click the plan's title and choose \"Get the target macro\" (or type "
        .. "/p13 target). Press it as often as you like: it targets a mob the current step wants, and never takes you off "
        .. "a living enemy. It follows the plan by itself. Right-click a mob's line to leave that mob out of it.",
    onChange = function() Update() end,
})

ns:RegisterCommand("target", "put the leveling plan's target macro on your mouse, to drop on an action bar", TakeMacro)

ns:RegisterOption({
    key = "levelPlanProfQuests", type = "toggle", default = false,
    label = "Leveling plan: include profession quests",
    tooltip = "Lets the leveling plan use profession quests - ones that need a profession, or that you hand in to a "
        .. "profession trainer (e.g. \"Camping 101: Cooking\"). Off: they're left out. Also in the plan's title menu.",
    onChange = function() quest.key, away.key = nil, nil; Update() end,
})

ns:RegisterOption({
    key = "levelPlanAbandon", type = "toggle", default = true,
    label = "Leveling plan: mark quests you can abandon",
    tooltip = "With \"Quests + mobs\": quests in your log that the plan doesn't use before your goal get an X - in "
        .. "your quest log (with a note in their tooltip) and in the plan window's title row, where hovering lists them. "
        .. "Finished quests are never marked for abandoning: the plan lists them apart (the yellow ? in its title row) "
        .. "with where to hand each in and why it isn't going there yet.",
    onChange = function() Update() end,
})

ns:RegisterCommand("plan", "show or hide the leveling plan window (click its title to choose a goal); /p13 plan recalc works it out again from here", function(rest)
    if rest and rest:lower():match("^%s*recalc") then
        Recalculate()
        ns:Print("Leveling plan: working it out again from where you are.")
        return
    end
    Me().opened = true
    ns:Set("levelPlan", not (ns:Get("levelPlan") and f:IsShown()))
    Update()   -- ns:Set with an unchanged value doesn't run onChange
end)
