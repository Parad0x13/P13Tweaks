-- P13Tweaks: character snapshot for leveling plans.
-- One button (or /p13 snapshot) saves where this character stands right now, so a leveling plan can
-- start from it: level/XP/rested, every completed quest, the quest log with objective progress,
-- position, hearthstone, professions and reputations. One snapshot per character, replaced each time.
-- Nothing is tracked while playing. Saved in P13TweaksDB.levelSnapshot["Name-Realm"].
local ADDON_NAME, ns = ...

local function CharKey()
    local name, realm = UnitFullName("player")
    realm = (realm and realm ~= "") and realm or GetRealmName() or "?"
    return (name or "?") .. "-" .. realm
end

-- Every completed quest ID, sorted (Mainline API, or the classic one).
local function CompletedQuests()
    local ids = {}
    if C_QuestLog and C_QuestLog.GetAllCompletedQuestIDs then
        local ok, list = pcall(C_QuestLog.GetAllCompletedQuestIDs)
        if ok and type(list) == "table" then
            for _, id in ipairs(list) do ids[#ids + 1] = id end
        end
    end
    if #ids == 0 and GetQuestsCompleted then
        local ok, map = pcall(GetQuestsCompleted)
        if ok and type(map) == "table" then
            for id, done in pairs(map) do if done then ids[#ids + 1] = id end end
        end
    end
    table.sort(ids)
    return ids
end

-- The quest log: { {q, title, level, complete, objectives = { {text, type, n, of, done} } } }
local function QuestLog()
    local out = {}
    local function Objectives(qid)
        local objs = {}
        if C_QuestLog and C_QuestLog.GetQuestObjectives then
            local ok, list = pcall(C_QuestLog.GetQuestObjectives, qid)
            if ok and type(list) == "table" then
                for _, o in ipairs(list) do
                    objs[#objs + 1] = { text = o.text, type = o.type, n = o.numFulfilled, of = o.numRequired, done = o.finished or nil }
                end
            end
        end
        return objs
    end
    local function Complete(qid)
        if C_QuestLog and C_QuestLog.IsComplete then
            local ok, v = pcall(C_QuestLog.IsComplete, qid)
            if ok then return v or nil end
        end
    end
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        for i = 1, C_QuestLog.GetNumQuestLogEntries() do
            local info = C_QuestLog.GetInfo(i)
            if info and not info.isHeader and info.questID and info.questID > 0 then
                out[#out + 1] = { q = info.questID, title = info.title, level = info.level,
                                  complete = Complete(info.questID), objectives = Objectives(info.questID) }
            end
        end
    elseif GetNumQuestLogEntries and GetQuestLogTitle then
        for i = 1, GetNumQuestLogEntries() do
            local title, level, _, isHeader, _, isComplete, _, qid = GetQuestLogTitle(i)
            if not isHeader and qid and qid > 0 then
                out[#out + 1] = { q = qid, title = title, level = level, complete = (isComplete == 1) or nil,
                                  objectives = Objectives(qid) }
            end
        end
    end
    return out
end

local function Professions()
    local out = {}
    if GetProfessions and GetProfessionInfo then
        for _, idx in pairs({ GetProfessions() }) do
            local ok, name, _, level, max, _, _, skillLine = pcall(GetProfessionInfo, idx)
            if ok and name then out[#out + 1] = { name = name, level = level, max = max, id = skillLine } end
        end
    end
    return out
end

-- Reputations with a standing (a few quests need one). Classic API first, then Mainline.
local function Reputations()
    local out = {}
    if GetNumFactions and GetFactionInfo then
        for i = 1, GetNumFactions() do
            local ok, name, _, standing, _, _, value, _, _, isHeader, _, _, _, _, factionID = pcall(GetFactionInfo, i)
            if ok and name and not isHeader then out[#out + 1] = { name = name, id = factionID, standing = standing, value = value } end
        end
    elseif C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
        for i = 1, C_Reputation.GetNumFactions() do
            local ok, f = pcall(C_Reputation.GetFactionDataByIndex, i)
            if ok and f and not f.isHeader then
                out[#out + 1] = { name = f.name, id = f.factionID, standing = f.reaction, value = f.currentStanding }
            end
        end
    end
    return out
end

local function Save()
    if type(P13TweaksDB.levelSnapshot) ~= "table" then P13TweaksDB.levelSnapshot = {} end
    local map = C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    local x, y
    if pos then
        x, y = pos:GetXY()
        x, y = math.floor(x * 10000 + 0.5) / 100, math.floor(y * 10000 + 0.5) / 100
    end
    local _, classFile = UnitClass("player")
    local _, raceFile = UnitRace("player")
    local completed = CompletedQuests()
    local log = QuestLog()
    P13TweaksDB.levelSnapshot[CharKey()] = {
        t = time(), version = ns.version,
        class = classFile, race = raceFile, faction = UnitFactionGroup("player"),
        level = UnitLevel("player"), xp = UnitXP("player"), xpMax = UnitXPMax("player"),
        rested = GetXPExhaustion and GetXPExhaustion() or nil, money = GetMoney(),
        map = map, x = x, y = y, zone = GetZoneText(), subzone = GetSubZoneText(),
        hearth = GetBindLocation and GetBindLocation() or nil,
        completed = completed, log = log,
        professions = Professions(), reputations = Reputations(),
    }
    ns:Print(("Snapshot saved: level %d, %d completed quests, %d in your quest log. /reload (or log out) to write it to disk.")
        :format(UnitLevel("player"), #completed, #log))
    if ns.optionsFrame and ns.optionsFrame:IsShown() and ns.RefreshOptions then pcall(ns.RefreshOptions, ns) end
end

local function LastSaved()
    local s = P13TweaksDB.levelSnapshot and P13TweaksDB.levelSnapshot[CharKey()]
    if not s then return "No snapshot of this character yet." end
    return ("Last: level %d, %s"):format(s.level or 0, date("%d %b %H:%M", s.t))
end

ns:RegisterOption({
    key = "levelSnapshotButton", type = "button", label = "Save character snapshot", buttonText = "Save snapshot",
    tooltip = "Saves where this character stands right now, for making a leveling plan: level and XP (and rested XP), "
        .. "every quest you've completed, your quest log with each objective's progress, where you are, your hearthstone, "
        .. "professions and reputations.\n\nOne snapshot per character, replaced each time you press it. Nothing is tracked "
        .. "while you play. Do a /reload afterwards so it's written to disk.\n\nAlso: /p13 snapshot",
    onClick = Save,
    note = LastSaved,
})

ns:RegisterCommand("snapshot", "save this character's state (quests done, quest log, level) for a leveling plan", Save)
