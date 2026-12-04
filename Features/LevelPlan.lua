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

-- Per-character saved bits: goal, style, and trainers opened (name -> highest level you were then).
local function Me()
    if type(P13TweaksDB.levelPlanChars) ~= "table" then P13TweaksDB.levelPlanChars = {} end
    local c = P13TweaksDB.levelPlanChars[CharKey()]
    if not c then c = { trained = {} }; P13TweaksDB.levelPlanChars[CharKey()] = c end
    c.trained = c.trained or {}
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

local function SpellKnown(id)
    if IsPlayerSpell and IsPlayerSpell(id) then return true end
    if IsSpellKnown and IsSpellKnown(id) then return true end
    return false
end

-- Highest level you've opened one of your class trainers at.
local function TrainedLevel()
    local best = 0
    for _, level in pairs(Me().trained) do
        if type(level) == "number" and level > best then best = level end
    end
    return best
end

local function TaskDone(t)
    if t.kind == "accept" then return OnQuest(t.q) or QuestDone(t.q) end
    if t.kind == "turnin" then return QuestDone(t.q) end
    if t.kind == "complete" then return QuestDone(t.q) or QuestReady(t.q) end
    if t.kind == "level" then return UnitLevel("player") >= t.level end
    if t.kind == "train" then
        if t.spell and SpellKnown(t.spell) then return true end
        return TrainedLevel() >= (t.level or 1)   -- any class trainer of yours counts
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

local function PlayerWorld()
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return end
    local x, y = pos:GetXY()
    return WorldPos(map, x * 100, y * 100)
end

-- Asks LevelPlanQuests for quest steps from where you are; the result arrives later (Update runs again).
-- Not keyed on position or level: walking and levelling up mustn't reshuffle the plan. quest.gen goes up
-- when it should be worked out again (see Update and the events).
local quest = { key = nil, steps = nil, endState = nil, minutes = nil, working = false, err = nil, gen = 0, planned = {} }
local function QuestSteps(from)
    local key = table.concat({ from.goal, from.cont or "?", quest.gen }, ":")
    if quest.key == key then return quest.steps, quest.working, quest.err, quest.endState, quest.minutes end
    quest.key, quest.steps, quest.endState, quest.minutes, quest.err, quest.working = key, nil, nil, nil, nil, true
    if not ns.GenerateQuestPlan then quest.working, quest.err = false, "the quest planner didn't load"; return end
    from.milestones = Milestones()
    from.trainedLevel = TrainedLevel()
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
    from.milestones = Milestones()
    ns.GenerateGrindPlan(from, function(steps, minutes)
        if grind.key ~= key then return end   -- settings changed meanwhile
        grind.working = false
        if steps then grind.steps, grind.minutes = steps, minutes else grind.err = minutes end
        Update()
    end)
    return nil, true
end

-- Top-up: when a step's only thing left is training at a level you don't have yet (e.g. a drop never
-- came and its quests' XP is missing), mob lines from where you stand to that level, shown above it.
local topup = { key = nil, tasks = nil, working = false }
local function TopUpTasks(level)
    local c, wx, wy = PlayerWorld()
    if not c then return end
    local key = table.concat({ UnitLevel("player"), level, c }, ":")
    if topup.key == key then return topup.tasks end
    topup.key, topup.tasks, topup.working = key, nil, true
    if not ns.GenerateGrindPlan then return end
    ns.GenerateGrindPlan({ level = UnitLevel("player"), xp = UnitXP("player"),
        rested = GetXPExhaustion and GetXPExhaustion() or 0, cont = c, wx = wx, wy = wy, goal = level, noTrain = true },
        function(steps)
            if topup.key ~= key then return end
            topup.working = false
            local tasks = {}
            for _, s in ipairs(steps or {}) do
                for _, t in ipairs(s.tasks) do if t.kind == "level" and t.at then tasks[#tasks + 1] = t end end
            end
            topup.tasks = tasks
            Update()
        end)
end

-- The lines to show for a step, with any top-up put before the training.
local function StepLines(step, isCurrent)
    local out, trainShort = {}, nil
    for _, t in ipairs(step.tasks) do
        out[#out + 1] = t
        if t.kind == "train" and t.level and UnitLevel("player") < t.level and not TaskDone(t) then trainShort = t end
    end
    if not (isCurrent and trainShort) then return out end
    for _, t in ipairs(out) do   -- anything else still to do gives XP first
        if t ~= trainShort and not IsOptional(t) and not TaskDone(t) then return out end
    end
    local extra = TopUpTasks(trainShort.level)
    if not extra or #extra == 0 then return out end
    local merged = {}
    for _, t in ipairs(out) do
        if t == trainShort then for _, e in ipairs(extra) do merged[#merged + 1] = e end end
        merged[#merged + 1] = t
    end
    return merged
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
f:SetScript("OnDragStart", function(self) self:StartMoving() end)
f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, relPoint, x, y = self:GetPoint()
    P13TweaksDB.levelPlanPos = { point, relPoint, x, y }
end)

-- The header is the goal: click it to change goal or style.
local headerBtn = CreateFrame("Button", nil, f)
headerBtn:SetPoint("TOPLEFT", 6, -4)
headerBtn:SetSize(WIDTH - 66, 18)
local header = headerBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
header:SetPoint("LEFT", 4, 0)
header:SetWidth(WIDTH - 70)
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

local function TaskText(t)
    local q = t.name and (GOLD .. t.name .. R) or ""
    local s
    if t.kind == "accept" and t.item and not OnQuest(t.q) and not QuestDone(t.q) and HaveItem(t.item) then
        -- the quest starts from an item and it's in your bags now: say exactly what to do
        return GREEN .. "Right-click the " .. (t.name or "item") .. " in your bags to start its quest" .. R
    end
    if t.text and t.kind == "complete" and t.name then
        s = q .. ": " .. t.text   -- which quest it's for
    elseif t.text then
        s = t.text
    elseif t.kind == "accept" then
        s = "Take " .. q .. " from " .. (t.npc or "?")
    elseif t.kind == "turnin" then
        s = "Hand in " .. q .. " to " .. (t.npc or "?")
    elseif t.kind == "complete" then
        s = "Finish " .. q
    elseif t.kind == "train" then
        s = "Train " .. (t.name or "new spells") .. " at " .. (t.npc or "your trainer")
    elseif t.kind == "level" then
        s = "Level " .. t.level
    end
    if t.kind == "complete" and t.q then
        local p = Progress(t.q, t.text)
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
    for _, l in ipairs(lines) do l:Hide(); l.task = nil end
    prev:SetEnabled(false)
    nextB:SetEnabled(false)
    f:SetHeight(30 + stepTitle:GetStringHeight() + 10)
    f:Show()
end

Update = function(browsing)
    if not P13TweaksDB or not ns:Get("levelPlan") then f:Hide(); return end
    local plan = ActivePlan()
    if not plan then
        if Me().opened then
            header:SetText("Leveling plan")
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
        if again then
            quest.gen, quest.lastGen = quest.gen + 1, GetTime()
            C_Timer.After(0, Update)
        end
    end
    if current ~= lastCurrent then viewIndex = nil; lastCurrent = current end   -- moved on: follow it
    if not browsing and viewIndex == current then viewIndex = nil end
    local shown = math.min(math.max(viewIndex or current, 1), math.max(#steps, 1))
    if viewIndex then viewIndex = shown end

    header:SetText(plan.title)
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
    local target
    local n = 0
    for _, t in ipairs(StepLines(step, shown == current)) do
      do
        local done = TaskDone(t)
        local optional = IsOptional(t)
        n = n + 1
        local l = Line(n)
        l.task = t
        l.text:SetText((done and (CHECK .. " " .. GREY) or "  - ") .. TaskText(t) .. (done and R or ""))
        -- drop-dependent lines look like any other: they're part of the plan, they just can't hold it up
        if done then l.text:SetTextColor(0.6, 0.6, 0.6) else l.text:SetTextColor(1, 1, 1) end
        local h = l.text:GetStringHeight() + 3
        l:SetSize(WIDTH - 20, h)
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", 10, y)
        l:Show()
        y = y - h
        -- the waypoint goes to the first thing not done yet (a required one before optional ones)
        if not done and t.at and (not target or (IsOptional(target) and not optional)) then target = t end
      end
    end
    for i = n + 1, #lines do lines[i]:Hide(); lines[i].task = nil end
    f:SetHeight(-y + 10)
    f:Show()
    if shown == current and target then SetWaypoint(target.map, target.at) end
end
ns.UpdateLevelPlan = function() Update() end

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
    "PLAYER_LEVEL_UP", "SPELLS_CHANGED", "TRAINER_SHOW", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e)
end
ev:SetScript("OnEvent", function(_, event, arg1)
    if not P13TweaksDB then return end
    if event == "PLAYER_ENTERING_WORLD" then Place() end
    if (event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED") and type(arg1) == "number" and arg1 > 0 then
        quest.recheck = quest.recheck or {}
        quest.recheck[arg1] = true
    end
    if event == "TRAINER_SHOW" then
        local name = UnitName("npc")
        -- class trainers only (a profession trainer doesn't mean you trained your spells)
        if name and not (IsTradeskillTrainer and IsTradeskillTrainer()) then
            local c = Me()
            c.trained[name] = math.max(c.trained[name] or 0, UnitLevel("player"))
        end
    end
    if event == "PLAYER_LEVEL_UP" then grind.key, topup.key = nil, nil end   -- replan the mob parts from the new level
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

ns:RegisterOption({
    key = "levelPlanProfQuests", type = "toggle", default = false,
    label = "Leveling plan: include profession quests",
    tooltip = "Lets the leveling plan use profession quests - ones that need a profession, or that you hand in to a "
        .. "profession trainer (e.g. \"Camping 101: Cooking\"). Off: they're left out. Also in the plan's title menu.",
    onChange = function() quest.key = nil; Update() end,
})

ns:RegisterCommand("plan", "show or hide the leveling plan window (click its title to choose a goal)", function()
    Me().opened = true
    ns:Set("levelPlan", not (ns:Get("levelPlan") and f:IsShown()))
    Update()   -- ns:Set with an unchanged value doesn't run onChange
end)
