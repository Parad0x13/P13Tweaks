-- P13Tweaks: "quests + mobs" leveling plan generator (used by LevelPlan.lua). Nothing is written by hand:
-- the plan is worked out in game, from the character's real state, with QuestieDB's data:
--   * which quests this character can take now (race, class, level, pre-quests, exclusive choices,
--     professions, already done), and those in the quest log (with their objectives' real progress);
--   * where each quest starts and ends, where its mobs / objects / drops are (densest spawn area);
--   * quest XP as measured on Forever (QuestieDB's QuestXP table), kill XP (classic formula), drop rates;
--   * danger: mobs well above your level near a quest's places rule it out.
-- Each round it builds batches of quests that share a hub and an area, times them (walking 7 yd/s,
-- ~20 s per kill, ~6 s per pickup, ~5 s per talk), and takes the batch with the most XP per second
-- (follow-up quests count half, so a cheap step that opens a good chain isn't skipped). Repeats until
-- the goal level, or until nothing beats grinding - then the mob planner (LevelPlanGrind.lua) carries on.
-- No trainer visits (left out on purpose for now). Work is spread over frames (coroutine).
local ADDON_NAME, ns = ...

local RUN, KILL_S, PICK_S, TALK_S = 7, 20, 6, 5   -- yards/second, seconds per kill / pickup / talk
local CELL = 250            -- yards: spawns in the same square count as one area
local DCELL = 35            -- yards: danger grid (a place looks ~35-70 yards around itself)
local DANGER = 3            -- mobs this many levels above you (elites count +3) near a quest's places rule it out
-- A quest's own target mobs (non-elite) may average up to this many levels above you. Was 2: that ruled out
-- Young Crocolisk Skins at 19 (crocs 21-22, average 21.5) right outside Menethil, which the player was
-- already killing, and sent the plan to Redridge instead. Now the same limit as DANGER.
local TOO_HARD = 3
-- Both limits follow the mob level you chose in /p13, if you did (LevelPlanGrind.lua).
local function TooHardBy() return ns.MobLimit and ns.MobLimit(TOO_HARD) or TOO_HARD end
local function DangerBy() return math.max(DANGER, TooHardBy()) end
-- Seconds for one kill: measured from your own fights once there are enough (LevelPlanGrind.lua).
local function KillS(L, M) return ns.KillSeconds and ns.KillSeconds(L, M) or KILL_S end
-- What grinding is reckoned at when quests are held against it: never faster than the old fixed time, so
-- killing quickly doesn't turn a quest plan into a grind (mobs are the last resort).
local function GrindS(L) return math.max(KillS(L, L), KILL_S) + 8 end
local NEAR_START, NEAR_AREA, NEAR_END = 250, 450, 300   -- batch: how close quests must be to the anchor
local HANDIN_NEAR = 150     -- yards: things this close (taking, handing in, objectives) are done before setting off
local SAME_SPOT = 30        -- yards: an objective this close to the last person you talked to stays in their step
local AMBIENT = { [31] = true, [188] = true }
local MAX_ROUNDS = 80
local ZONE_BIAS = 1.3       -- a batch in another zone must give 30% more XP per second than the best one in yours
-- Finish what you started: a quest in your log is worth up to COMMIT x its XP more, in proportion to how much
-- of it is done (half done: +25%) - so a replan (a ding, a new goal) doesn't drop work the plan asked for.
local COMMIT = 0.5
-- Started quests the plan still leaves out become an optional line ("Optional: finish ...") when finishing
-- them from somewhere the plan goes anyway takes at most this many seconds.
local LEFTOVER_S = 180
-- Killing mobs is the last resort: a batch of quests is taken while its real XP rate is at least QUEST_FIRST x
-- what grinding would give (so a somewhat slower quest route still wins). When nothing makes even that, the
-- plan grinds ONE level (LevelPlanGrind) and looks for quests again - higher-level quests open up as you go.
local QUEST_FIRST = 0.6

-- QuestieDB friendlyToFaction: "A" / "H" = that faction's own NPC; "AH" = neutral to both (wolves, boars:
-- you can attack them, they just don't attack first). Only your own faction's NPCs count as friendly.
local function OwnFaction(friendly)
    if type(friendly) ~= "string" then return false end
    local myF = (UnitFactionGroup("player") or ""):sub(1, 1)
    return myF ~= "" and friendly:find(myF, 1, true) ~= nil and not (friendly:find("A", 1, true) and friendly:find("H", 1, true))
end

local function Lib()
    local lib = _G.LibQuestieDB
    if lib and lib.Quest and lib.Quest.Get and lib.Npc and lib.Item and lib.Object then return lib end
end
local function G(entity, id, field)
    local ok, v = pcall(entity.Get, id, field)
    if ok then return v end
end

local budgetStart = 0
local function Breathe()   -- pause for a frame every ~8 ms of work
    if debugprofilestop() - budgetStart > 8 then
        coroutine.yield()
        budgetStart = debugprofilestop()
    end
end

---------------------------------------------------------------------------
-- Positions: QuestieDB zone + x/y (0-100) -> world yards on a continent
---------------------------------------------------------------------------

local xform = {}   -- uiMap -> { cont, ox, oy, xx, xy, yx, yy } (world = o + x * X + y * Y), or false
local function Xform(map)
    local t = xform[map]
    if t == nil then
        t = false
        local c0, w0 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 0))
        local c1, w1 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(1, 0))
        local c2, w2 = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(0, 1))
        if c0 and w0 and w1 and w2 then
            t = { cont = c0, ox = w0.x, oy = w0.y, xx = w1.x - w0.x, xy = w1.y - w0.y, yx = w2.x - w0.x, yy = w2.y - w0.y }
        end
        xform[map] = t
    end
    return t
end

local areaMap
local function World(zone, x, y)   -- -> wx, wy, map, cont
    local map = areaMap[zone]
    if not map or map == 0 or not x or not y or x < 0 or y < 0 then return end
    local t = Xform(map)
    if not t then return end
    local u, v = x / 100, y / 100
    return t.ox + u * t.xx + v * t.yx, t.oy + u * t.xy + v * t.yy, map, t.cont
end

-- Densest area of a spawn table on the continent: a point { wx, wy, map, x, y } and the number of spawns.
-- With an anchor (a quest's giver), the area with enough of them that's closest to it wins instead.
local function Cluster(spawns, cont, anchor)
    if type(spawns) ~= "table" then return end
    local cells, total = {}, 0
    for zone, pts in pairs(spawns) do
        if type(pts) == "table" then
            for _, p in ipairs(pts) do
                local wx, wy, map, c = World(zone, p[1], p[2])
                if c == cont then
                    total = total + 1
                    local key = math.floor(wx / CELL) .. ":" .. math.floor(wy / CELL)
                    local cell = cells[key]
                    if not cell then cell = { n = 0, sx = 0, sy = 0, pts = {} }; cells[key] = cell end
                    cell.n, cell.sx, cell.sy = cell.n + 1, cell.sx + wx, cell.sy + wy
                    cell.pts[#cell.pts + 1] = { wx, wy, map, p[1], p[2] }
                end
            end
        end
    end
    local best, bestScore
    for _, cell in pairs(cells) do
        local score = cell.n
        if anchor then   -- 8 mobs close by beat a crowd far away
            local d = math.sqrt((cell.sx / cell.n - anchor[1]) ^ 2 + (cell.sy / cell.n - anchor[2]) ^ 2)
            score = math.min(cell.n, 8) / (1 + d / 400)
        end
        if not bestScore or score > bestScore then best, bestScore = cell, score end
    end
    if not best then return end
    local cx, cy = best.sx / best.n, best.sy / best.n
    local rep, repD
    for _, p in ipairs(best.pts) do
        local d = (p[1] - cx) ^ 2 + (p[2] - cy) ^ 2
        if not repD or d < repD then rep, repD = p, d end
    end
    return rep, total
end

local function Dist(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end

---------------------------------------------------------------------------
-- Route stops: { kind = "accept"|"do"|"turnin", model, area, rank = place in its quest's own order }
---------------------------------------------------------------------------

local function Where(stop)
    if stop[1] == "accept" then return stop[2].start elseif stop[1] == "do" then return stop[3].pt end
    return stop[2].finish
end
local function PathLen(order, p0)
    local d, p = 0, p0
    for _, s in ipairs(order) do local w = Where(s); d = d + Dist(p, w); p = w end
    return d
end
local function InOrder(order)   -- every quest still goes take -> objectives -> hand in
    local last = {}
    for _, s in ipairs(order) do
        if (last[s[2]] or 0) > s.rank then return false end
        last[s[2]] = s.rank
    end
    return true
end
-- Walk length, plus a little for every place a hand-in waits: when two orders walk the same, hand in
-- first (don't carry a finished quest around a loop that comes back past its giver anyway).
local function Cost(order, p0)
    local c = PathLen(order, p0)
    for i, s in ipairs(order) do if s[1] == "turnin" then c = c + 3 * i end end
    return c
end
-- Moves runs of 1-3 stops to other places in the route while that makes it cheaper (a few passes).
local function Improve(order, p0)
    local best = Cost(order, p0)
    for _ = 1, 4 do
        local improved = false
        for len = 1, 3 do
            for i = 1, #order - len + 1 do
                local seg = {}
                for k = 1, len do seg[k] = table.remove(order, i) end
                local placed = false
                for j = 1, #order + 1 do
                    if j ~= i then
                        for k = len, 1, -1 do table.insert(order, j, seg[k]) end
                        local d = InOrder(order) and Cost(order, p0)
                        if d and d < best - 1 then
                            best, improved, placed = d, true, true
                            break
                        end
                        for _ = 1, len do table.remove(order, j) end
                    end
                end
                if not placed then
                    for k = len, 1, -1 do table.insert(order, i, seg[k]) end
                end
                Breathe()
            end
        end
        if not improved then break end
    end
end

---------------------------------------------------------------------------
-- Data caches (kept between plans; the danger grid per continent)
---------------------------------------------------------------------------

local npcCache, objCache = {}, {}
local function NpcInfo(lib, id, cont)
    local key = cont .. ":" .. id
    local e = npcCache[key]
    if e == nil then
        e = false
        local pt, n = Cluster(G(lib.Npc, id, "spawns"), cont)
        if pt then
            local rank = G(lib.Npc, id, "rank") or 0
            local friendly = G(lib.Npc, id, "friendlyToFaction")
            local flags = G(lib.Npc, id, "npcFlags")
            local minL, maxL = G(lib.Npc, id, "minLevel") or 1, G(lib.Npc, id, "maxLevel") or 1
            e = { pt = pt, n = n, name = G(lib.Npc, id, "name") or "?", minL = minL, maxL = maxL,
                  lvText = ns.MobLevelText(G(lib.Npc, id, "minLevel"), G(lib.Npc, id, "maxLevel")),
                  M = (minL + maxL) / 2, elite = rank == 1 or rank == 2 or rank == 3, boss = rank == 3,
                  friendly = OwnFaction(friendly) or (flags or 0) ~= 0 }
        end
        npcCache[key] = e
    end
    return e or nil
end
local function ObjInfo(lib, id, cont)
    local key = cont .. ":" .. id
    local e = objCache[key]
    if e == nil then
        e = false
        local pt, n = Cluster(G(lib.Object, id, "spawns"), cont)
        if pt then e = { pt = pt, n = n, name = G(lib.Object, id, "name") or "?" } end
        objCache[key] = e
    end
    return e or nil
end

local dangerGrid = {}   -- cont -> { ["cx:cy"] = { [effective level] = spawns of hostile mobs at that level } }
local function BuildDanger(lib, cont)
    if dangerGrid[cont] then return dangerGrid[cont] end
    local grid = {}
    local myF = (UnitFactionGroup("player") or ""):sub(1, 1)   -- neutral ("AH") mobs don't attack first: not danger
    local ids = lib.Npc.GetAllIds and lib.Npc.GetAllIds() or {}
    for _, id in ipairs(ids) do
        Breathe()
        local maxL = G(lib.Npc, id, "maxLevel")
        local fac = G(lib.Npc, id, "factionID")
        if type(maxL) == "number" and maxL > 0 and fac and not AMBIENT[fac] and (G(lib.Npc, id, "npcFlags") or 0) == 0 then
            local friendly = G(lib.Npc, id, "friendlyToFaction")
            if not (type(friendly) == "string" and friendly:find(myF, 1, true)) then
                local rank = G(lib.Npc, id, "rank") or 0
                local eff = maxL + ((rank == 1 or rank == 2 or rank == 3) and 3 or 0)
                local spawns = G(lib.Npc, id, "spawns")
                if type(spawns) == "table" then
                    for zone, pts in pairs(spawns) do
                        if type(pts) == "table" then
                            for _, p in ipairs(pts) do
                                local wx, wy, _, c = World(zone, p[1], p[2])
                                if c == cont then
                                    local key = math.floor(wx / DCELL) .. ":" .. math.floor(wy / DCELL)
                                    -- per cell: how many spawns there are of each danger level
                                    local cell = grid[key]
                                    if not cell then cell = {}; grid[key] = cell end
                                    cell[eff] = (cell[eff] or 0) + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    dangerGrid[cont] = grid
    return grid
end
-- The danger at a place: the highest level that has at least DANGER_MIN spawns around it. A lone spawn - a
-- rare, a wandering elite, an event NPC (Forever's level-60 "Harvest Golem V000-A" near Brill, the Fallen
-- Hero at the Bulwark) - doesn't make a whole area off limits; a camp of them does.
local DANGER_MIN = 3
local function DangerAt(grid, pt)
    local cx, cy = math.floor(pt[1] / DCELL), math.floor(pt[2] / DCELL)
    local counts = {}
    for dx = -1, 1 do
        for dy = -1, 1 do
            local cell = grid[(cx + dx) .. ":" .. (cy + dy)]
            if cell then for eff, n in pairs(cell) do counts[eff] = (counts[eff] or 0) + n end end
        end
    end
    local worst = 0
    for eff, n in pairs(counts) do
        if n >= DANGER_MIN and eff > worst then worst = eff end
    end
    return worst
end

local dropRates   -- itemID -> { npcID -> percent } (QuestieDB's Wowhead drop table), loaded once
local function DropRate(item, npc)
    if dropRates == nil then
        dropRates = false
        local lib = _G.LibQuestieDB
        local mod = lib and lib.Support and lib.Support.Get and lib.Support.Get("QuestieClassicItemDrops")
        local src = mod and mod.wowheadData
        if type(src) == "string" and loadstring then
            local fn = loadstring(src)
            local ok, t = pcall(fn or error)
            if ok and type(t) == "table" then dropRates = t end
        elseif type(src) == "table" then
            dropRates = src
        end
    end
    local t = dropRates and dropRates[item]
    return t and t[npc]
end

local function QuestXPTable()
    local lib = _G.LibQuestieDB
    local mod = lib and lib.Support and lib.Support.Get and lib.Support.Get("QuestXP")
    return mod and mod.db or {}
end

---------------------------------------------------------------------------
-- Quest models
---------------------------------------------------------------------------

local function Esc(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
-- "Bring 8 Torn Murloc Fins" + "Torn Murloc Fin" -> 8 (tries the whole name, then shorter starts of it)
local function CountFor(text, name)
    if not (text and name) then return 1 end
    local words = {}
    for w in name:lower():gmatch("%S+") do words[#words + 1] = w end
    for n = #words, 1, -1 do
        local prefix = Esc(table.concat(words, " ", 1, n))
        local num = text:match("(%d+)%s+" .. prefix) or text:match("(%d+)%s+[%a%s]-" .. prefix)
        if num then return tonumber(num) end
    end
    return 1
end

-- Profession quests (left out unless the "profession quests" option is on): they need a profession skill,
-- or QuestieDB files them under a profession, or you hand them in to a trainer (e.g. "Camping 101: Cooking"
-- to Tomas the cook) and they aren't class quests.
local PROFESSION_SORTS = { [-373] = true, [-371] = true, [-324] = true, [-304] = true, [-264] = true, [-201] = true,
    [-182] = true, [-181] = true, [-121] = true, [-101] = true, [-24] = true }
local TRAINER_FLAG = 16
-- Holiday and world-event quests (QuestieDB's zoneOrSort, src/corrections/enum/quests.lua): their givers only
-- appear while the event runs, so they're never planned - e.g. "Investigate the Scourge of the Undercity"
-- (Scourge Invasion, -368) was sent as a step with nobody there to give it.
local EVENT_SORTS = { [-404] = true, [-402] = true, [-378] = true, [-376] = true, [-375] = true, [-374] = true,
    [-370] = true, [-369] = true, [-368] = true, [-367] = true, [-366] = true, [-365] = true, [-364] = true,
    [-284] = true, [-241] = true, [-41] = true, [-25] = true, [-22] = true, [-21] = true,
    [-662] = true, [-644] = true, [-641] = true }
local function IsProfessionQuest(lib, q, classes)
    if G(lib.Quest, q, "requiredSkill") then return true end
    if PROFESSION_SORTS[G(lib.Quest, q, "zoneOrSort") or 0] then return true end
    if (classes or 0) == 0 then
        local fin = G(lib.Quest, q, "finishedBy")
        for _, id in ipairs(fin and fin[1] or {}) do
            local flags = G(lib.Npc, id, "npcFlags") or 0
            if bit.band(flags, TRAINER_FLAG) ~= 0 then return true end
        end
    end
    return false
end

local function QuestDone(q)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(q) end
    return IsQuestFlaggedCompleted and IsQuestFlaggedCompleted(q) or false
end

local function Skills()
    local out = {}
    if not (GetProfessions and GetProfessionInfo) then return out end
    local list = { GetProfessions() }
    for i = 1, 6 do
        local idx = list[i]
        if idx then
            local ok, _, _, rank, _, _, _, line = pcall(GetProfessionInfo, idx)
            if ok and line then out[line] = rank or 0 end
        end
    end
    return out
end

-- Builds the model of one quest for this character on this continent, or nil if it can't be planned.
-- model = { id, name, req, ql, xp, pre1, preG, ex, maxL, start (point) / startName, item (starts from an
--           item: itemID) , finish / finishName, areas = { area, ... }, next, danger }
-- area  = { pt, kind = "kill"|"pick"|"go", n, M, maxM, elite, mobs = { npcID = true }, what, desc,
--           lvText (kill: the named mob's level, "level 5-6"; desc ends with that mob's name) }
local function BuildModel(lib, q, cont, who, xpdb, inLog)
    local name = G(lib.Quest, q, "name")
    if not name then return nil, "not in QuestieDB" end
    local entry = xpdb[q]
    local ql = G(lib.Quest, q, "questLevel") or 1
    if ql <= 0 then ql = who.level end
    local xp = entry and entry[2] or (ql * 80)   -- not measured on Forever yet: rough estimate
    local m = { id = q, name = name, req = G(lib.Quest, q, "requiredLevel") or 1, ql = ql, xp = xp,
        pre1 = G(lib.Quest, q, "preQuestSingle"), preG = G(lib.Quest, q, "preQuestGroup"),
        ex = G(lib.Quest, q, "exclusiveTo"), maxL = G(lib.Quest, q, "requiredMaxLevel"),
        next = G(lib.Quest, q, "nextQuestInChain"), areas = {} }
    local text = table.concat(G(lib.Quest, q, "objectivesText") or {}, " "):lower()

    -- start: an NPC or object (else an item that drops from mobs)
    local st = G(lib.Quest, q, "startedBy") or {}
    for _, id in ipairs(st[1] or {}) do
        local n = NpcInfo(lib, id, cont)
        if n then m.start, m.startName = n.pt, n.name; break end
    end
    if not m.start then
        for _, id in ipairs(st[2] or {}) do
            local o = ObjInfo(lib, id, cont)
            if o then m.start, m.startName = o.pt, o.name; break end
        end
    end
    if not m.start and st[3] and st[3][1] then
        m.item = st[3][1]
        m.itemName = G(lib.Item, m.item, "name") or "item"
        m.itemMobs = {}
        for _, npc in ipairs(G(lib.Item, m.item, "npcDrops") or {}) do m.itemMobs[npc] = true end
    end
    -- (a quest you already have doesn't need its start: taken on one continent, handed in on another)
    if not m.start and not m.item and not inLog then return nil, "start not on this continent" end

    local fin = G(lib.Quest, q, "finishedBy") or {}
    for _, id in ipairs(fin[1] or {}) do
        local n = NpcInfo(lib, id, cont)
        if n then m.finish, m.finishName = n.pt, n.name; break end
    end
    if not m.finish then
        for _, id in ipairs(fin[2] or {}) do
            local o = ObjInfo(lib, id, cont)
            if o then m.finish, m.finishName = o.pt, o.name; break end
        end
    end
    if not m.finish then return nil, "hand-in not on this continent" end

    local obj = G(lib.Quest, q, "objectives") or {}
    if (obj[4] and #obj[4] > 0) or (obj[5] and #obj[5] > 0) or (obj[6] and #obj[6] > 0) then return nil, "objective type not modelled" end   -- reputation / kill credit / spell: not modelled
    -- where to do each objective: the area of those spawns that suits this quest (near its giver)
    local anchor = m.start or m.finish
    local function Near(entity, id, fallback)
        local pt = Cluster(G(entity, id, "spawns"), cont, anchor) or fallback
        return pt, math.sqrt((pt[1] - anchor[1]) ^ 2 + (pt[2] - anchor[2]) ^ 2)
    end
    for _, o in ipairs(obj[1] or {}) do   -- creatures
        local n = NpcInfo(lib, o[1], cont)
        if not n then return nil, "mob " .. tostring(o[1]) .. " not on this continent" end
        if n.friendly then
            m.areas[#m.areas + 1] = { pt = n.pt, kind = "go", n = 0, what = n.name, desc = "Talk to " .. n.name }
        else
            local count = CountFor(text, n.name)
            m.areas[#m.areas + 1] = { pt = (Near(lib.Npc, o[1], n.pt)), kind = "kill", n = count, M = n.M, maxM = n.maxL,
                elite = n.elite, boss = n.boss, mobs = { [o[1]] = true }, what = n.name, desc = ("Kill %d %s"):format(count, n.name),
                lvText = n.lvText, mobNames = { n.name } }
        end
    end
    local usedObj = {}
    for _, o in ipairs(obj[2] or {}) do   -- objects to use (the same one listed twice counts once)
        local ob = ObjInfo(lib, o[1], cont)
        if not ob then return nil, "object " .. tostring(o[1]) .. " not on this continent" end
        if not usedObj[o[1]] then
            usedObj[o[1]] = true
            m.areas[#m.areas + 1] = { pt = (Near(lib.Object, o[1], ob.pt)), kind = "pick", n = 1, what = ob.name, desc = "Use the " .. ob.name }
        end
    end
    for _, o in ipairs(obj[3] or {}) do   -- items: from the mobs that suit best (enough of them, near the giver) or objects
        local itemName = G(lib.Item, o[1], "name") or "?"
        local need = CountFor(text, itemName)
        local best, bestScore, mobs = nil, nil, {}
        for _, npc in ipairs(G(lib.Item, o[1], "npcDrops") or {}) do
            local n = NpcInfo(lib, npc, cont)
            if n and not n.friendly then
                mobs[npc] = true
                local pt, d = Near(lib.Npc, npc, n.pt)
                local score = math.min(n.n, 8) / (1 + d / 400)
                if not bestScore or score > bestScore then best, bestScore = { id = npc, info = n, pt = pt }, score end
            end
        end
        if best then
            local rate = (DropRate(o[1], best.id) or 60) / 100
            local kills = math.max(need, math.ceil(need / math.max(rate, 0.05)))
            local names, seen = { best.info.name }, { [best.info.name] = true }   -- the named mob, then the others that drop it
            for _, npc in ipairs(G(lib.Item, o[1], "npcDrops") or {}) do
                local n = mobs[npc] and NpcInfo(lib, npc, cont)
                if n and not seen[n.name] then seen[n.name] = true; names[#names + 1] = n.name end
            end
            m.areas[#m.areas + 1] = { pt = best.pt, kind = "kill", n = kills, M = best.info.M, maxM = best.info.maxL,
                elite = best.info.elite, boss = best.info.boss, mobs = mobs, what = itemName, item = o[1], need = need,
                desc = ("Get %d %s from %s"):format(need, itemName, best.info.name), lvText = best.info.lvText,
                mobNames = names }
        else
            local ob, obId
            for _, oid in ipairs(G(lib.Item, o[1], "objectDrops") or {}) do
                ob, obId = ObjInfo(lib, oid, cont), oid
                if ob then break end
            end
            if not ob then
                -- nowhere known to get it: a quest you already have may have it done (then only the hand-in
                -- is left); FitToLog drops the place if so, and the quest is left out if not
                if not inLog then return nil, "no source for item " .. tostring(o[1]) .. " on this continent" end
                m.areas[#m.areas + 1] = { kind = "unknown", what = itemName, n = 0 }
            else
                m.areas[#m.areas + 1] = { pt = (Near(lib.Object, obId, ob.pt)), kind = "pick", n = need, what = itemName, item = o[1],
                    desc = need > 1 and ("Collect %d %s"):format(need, itemName) or ("Collect the " .. itemName) }
            end
        end
    end
    local trig = G(lib.Quest, q, "triggerEnd")
    if type(trig) == "table" and trig[1] then
        local placed
        for zone, pts in pairs(type(trig[2]) == "table" and trig[2] or {}) do
            local p = pts[1]
            if p then
                local wx, wy, map, c = World(zone, p[1], p[2])
                if c == cont then
                    m.areas[#m.areas + 1] = { pt = { wx, wy, map, p[1], p[2] }, kind = "go", n = 0, what = trig[1], desc = trig[1] }
                    placed = true
                    break
                end
            end
        end
        if not placed then return nil, "explore spot not on this continent" end
    end
    return m
end

-- A quest in your log: drop objectives already finished, use the game's counts for the rest.
local function FitToLog(m, q)
    local copy = {}
    for k, v in pairs(m) do copy[k] = v end
    copy.areas, copy.start, copy.inLog = {}, nil, true
    if C_QuestLog.IsComplete and C_QuestLog.IsComplete(q) then copy.progress = 1; return copy end
    local ok, objs = pcall(C_QuestLog.GetQuestObjectives, q)
    -- how far along you are (0-1, the average of the objectives): work already put in (see Commitment)
    if ok and type(objs) == "table" and #objs > 0 then
        local sum = 0
        for _, o in ipairs(objs) do
            local need = o.numRequired or 0
            sum = sum + ((o.finished and 1) or (need > 0 and math.min((o.numFulfilled or 0) / need, 1)) or 0)
        end
        copy.progress = sum / #objs
    end
    for _, a in ipairs(m.areas) do
        local keep = a
        if ok and type(objs) == "table" then
            for _, o in ipairs(objs) do
                local t = (o.text or ""):lower()
                if a.what and t:find(a.what:lower(), 1, true) then
                    if o.finished then keep = nil
                    elseif o.numRequired and o.numRequired > 0 then
                        local left = o.numRequired - (o.numFulfilled or 0)
                        keep = {}
                        for k, v in pairs(a) do keep[k] = v end
                        if a.need and a.need > 0 then keep.n = math.ceil(a.n * left / a.need) else keep.n = left end
                    end
                    break
                end
            end
        end
        if keep then copy.areas[#copy.areas + 1] = keep end
    end
    return copy
end

---------------------------------------------------------------------------
-- Planning
---------------------------------------------------------------------------

local function QuestXPAt(m, L)
    local d = L - m.ql
    if d <= 5 then return m.xp end
    local f = ({ [6] = 0.8, [7] = 0.6, [8] = 0.4, [9] = 0.2 })[d] or 0.1
    return m.xp * f
end
local function KillXP(L, a) return (ns.KillXP and ns.KillXP(L, a.M) or 0) * (a.elite and 2 or 1) end

local function Plan(a)
    budgetStart = debugprofilestop()
    local lib = Lib()
    if not lib then return nil, "needs the QuestieDB addon" end
    if not ns.XP_NEED then return nil, "the plan generator didn't load" end
    areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local cont, goal, XP_NEED = a.cont, a.goal, ns.XP_NEED
    local _, _, raceID = UnitRace("player")
    local _, _, classID = UnitClass("player")
    local raceBit = raceID and 2 ^ (raceID - 1) or 0
    local classBit = classID and 2 ^ (classID - 1) or 0
    local skills = Skills()
    local who = { level = a.level }
    local xpdb = QuestXPTable()
    local grid = BuildDanger(lib, cont)

    -- the highest level of hostile mobs around a quest's places (its start, objectives and hand-in)
    -- (only the places you go out to - objectives - count: quest givers and hand-ins stand in towns and camps
    -- of your own side, and the NPCs around them were ruling out every quest in Brill and the Sepulcher)
    local function SetDanger(m)
        local pts = {}
        for _, ar in ipairs(m.areas) do if ar.pt then pts[#pts + 1] = ar.pt end end
        m.danger = 0
        for _, p in ipairs(pts) do m.danger = math.max(m.danger, DangerAt(grid, p)) end
    end

    -- 1. every quest this character could do on the way to the goal
    local models, itemStarts, buildFail = {}, {}, {}
    local lowQL = a.level - 9
    for _, q in ipairs(lib.Quest.GetAllIds and lib.Quest.GetAllIds() or {}) do
        Breathe()
        local req = G(lib.Quest, q, "requiredLevel") or 1
        local ql = G(lib.Quest, q, "questLevel") or 1
        if req <= goal and (ql <= 0 or (ql >= lowQL and ql <= goal + 3)) and not QuestDone(q) then
            local races = G(lib.Quest, q, "requiredRaces") or 0
            local classes = G(lib.Quest, q, "requiredClasses") or 0
            races = races % 4294967296
            local ok = (races == 0 or bit.band(races, raceBit) ~= 0) and (classes == 0 or bit.band(classes, classBit) ~= 0)
            if ok and bit.band(G(lib.Quest, q, "specialFlags") or 0, 1) ~= 0 then ok = false end   -- repeatable
            if ok and G(lib.Quest, q, "requiredMinRep") then ok = false end
            if ok and EVENT_SORTS[G(lib.Quest, q, "zoneOrSort") or 0] then ok = false end   -- holiday / world event
            if ok then
                local sk = G(lib.Quest, q, "requiredSkill")
                if sk and sk[1] and (skills[sk[1]] or -1) < (sk[2] or 1) then ok = false end
            end
            if ok and not a.profQuests and IsProfessionQuest(lib, q, classes) then ok = false end
            if ok then
                local sp = G(lib.Quest, q, "requiredSpell")
                if sp and sp > 0 and not (IsPlayerSpell and IsPlayerSpell(sp)) then ok = false end
                if sp and sp < 0 and IsPlayerSpell and IsPlayerSpell(-sp) then ok = false end
            end
            if ok then
                local m, why = BuildModel(lib, q, cont, who, xpdb)
                if m then
                    SetDanger(m)
                    models[q] = m
                    if m.item then itemStarts[#itemStarts + 1] = m end
                elseif a.map and areaMap[G(lib.Quest, q, "zoneOrSort") or 0] == a.map then
                    -- a quest of the zone you're in that can't be modelled: why (saved with /p13 snapshot)
                    buildFail[q] = (G(lib.Quest, q, "name") or "?") .. ": " .. tostring(why)
                end
            end
        end
    end

    -- 2. the quest log
    local st = { L = a.level, x = a.xp or 0, pos = { a.wx, a.wy, a.map, a.x, a.y }, done = {}, active = {}, hinted = {} }
    local nLog = C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetNumQuestLogEntries() or 0
    -- why quests in your log are left out, and why the plan fell back on mobs (saved with /p13 snapshot)
    local diag = { skipped = {}, used = {}, noQuests = {}, buildFail = buildFail, rejected = {} }
    for i = 1, nLog do
        local info = C_QuestLog.GetInfo(i)
        local q = info and not info.isHeader and info.questID
        if q and q > 0 then
            local m, why = models[q], nil
            if not m then
                m, why = BuildModel(lib, q, cont, who, xpdb, true)
                if m then SetDanger(m) end
            end
            if m then
                local fit = FitToLog(m, q)
                local unknown
                for _, ar in ipairs(fit.areas) do if ar.kind == "unknown" then unknown = ar.what end end
                if unknown then
                    diag.skipped[q] = "no known source for " .. tostring(unknown)
                else
                    st.active[q] = fit
                    -- what's still to do decides the danger (a finished quest only needs its hand-in)
                    SetDanger(fit)
                end
            else
                diag.skipped[q] = why or "?"
            end
        end
    end

    local function Done(q) return st.done[q] or QuestDone(q) end
    local function Active(q) return st.active[q] ~= nil end
    -- mobs to kill that are too much for you right now (a boss, more than TOO_HARD levels up, an elite above you)
    local function TooHard(m)
        for _, ar in ipairs(m.areas) do
            if ar.kind == "kill" and (ar.boss or ar.M > st.L + TooHardBy() or (ar.elite and ar.maxM > st.L)) then return true end
        end
        return false
    end
    local function Available(m)
        if Done(m.id) or Active(m.id) then return false end
        if m.req > st.L or (m.maxL and m.maxL > 0 and st.L > m.maxL) then return false end
        if m.item then return false end   -- starts from a drop: shown as a hint, planned once you have it
        for _, e in ipairs(m.ex or {}) do if Done(e) or Active(e) then return false end end
        if m.pre1 and #m.pre1 > 0 then
            local any = false
            for _, p in ipairs(m.pre1) do if Done(p) then any = true; break end end
            if not any then return false end
        end
        for _, p in ipairs(m.preG or {}) do if not Done(p) then return false end end
        if m.danger > st.L + DangerBy() then return false end
        return not TooHard(m)
    end
    -- The same checks as Available, saying which one fails (for the snapshot's diagnostics).
    local function WhyNot(m)
        if Done(m.id) then return "done" end
        if Active(m.id) then return "in your log" end
        if m.req > st.L then return "needs level " .. m.req end
        if m.maxL and m.maxL > 0 and st.L > m.maxL then return "only up to level " .. m.maxL end
        if m.item then return "starts from a drop" end
        for _, e in ipairs(m.ex or {}) do if Done(e) or Active(e) then return "excluded by " .. e end end
        if m.pre1 and #m.pre1 > 0 then
            local any = false
            for _, p in ipairs(m.pre1) do if Done(p) then any = true; break end end
            if not any then return "needs quest " .. table.concat(m.pre1, "/") end
        end
        for _, p in ipairs(m.preG or {}) do if not Done(p) then return "needs quest " .. p end end
        if m.danger > st.L + DangerBy() then return ("danger: level %d mobs near its places"):format(m.danger) end
        for _, ar in ipairs(m.areas) do
            if ar.kind == "kill" and (ar.boss or ar.M > st.L + TooHardBy() or (ar.elite and ar.maxM > st.L)) then
                return ("too hard: %s (level %s%s%s)"):format(ar.what or "?", tostring(ar.M), ar.elite and ", elite" or "", ar.boss and ", boss" or "")
            end
        end
        return "available"
    end
    -- what doing a quest opens up: its chain (3 deep) and every quest that lists it as a pre-quest
    local unlocks = {}
    for _, m in pairs(models) do
        for _, p in ipairs(m.pre1 or {}) do unlocks[p] = unlocks[p] or {}; unlocks[p][m.id] = m.xp end
        for _, p in ipairs(m.preG or {}) do unlocks[p] = unlocks[p] or {}; unlocks[p][m.id] = m.xp end
    end
    local bonusCache = {}
    local function ChainBonus(m)
        if bonusCache[m.id] then return bonusCache[m.id] end
        -- only follow-ups this plan could really do (known here, level in reach of the goal)
        local seen, b = {}, 0
        local nxt, depth = m.next, 3
        while nxt and nxt > 0 and depth > 0 and not seen[nxt] do
            seen[nxt] = true
            local f = models[nxt]
            if not f or f.req > goal then break end
            b = b + f.xp
            nxt = f.next
            depth = depth - 1
        end
        for q, xp in pairs(unlocks[m.id] or {}) do
            local f = models[q]
            if not seen[q] and f and f.req <= goal and not QuestDone(q) then seen[q] = true; b = b + xp end
        end
        bonusCache[m.id] = b / 3   -- counts a third: it isn't XP yet, and doing it costs time too
        return bonusCache[m.id]
    end
    -- the "finish what you started" extra for a quest already in your log (see COMMIT)
    local function Commitment(m)
        return (m.inLog and m.progress or 0) * COMMIT * m.xp
    end
    local function SoloCost(m, pos, L)
        local t, xp, p = 0, QuestXPAt(m, L), pos
        if m.start and not m.inLog then t = t + Dist(p, m.start) / RUN + TALK_S; p = m.start end
        for _, ar in ipairs(m.areas) do
            t = t + Dist(p, ar.pt) / RUN; p = ar.pt
            if ar.kind == "kill" then t = t + ar.n * KillS(L, ar.M); xp = xp + ar.n * KillXP(L, ar)
            elseif ar.kind == "pick" then t = t + ar.n * PICK_S
            else t = t + TALK_S end
        end
        return t + Dist(p, m.finish) / RUN + TALK_S, xp
    end

    -- Walks a batch's stops (nearest ready stop next). sim = only measure. Returns time, xp, tasks.
    local function Route(batch, sim)
        local p, t, xpGot, L, x = st.pos, 0, 0, st.L, st.x
        local tGoal   -- seconds into this route when the goal level is reached (nil: not in this route)
        local function Gain(n)
            xpGot, x = xpGot + n, x + n
            while XP_NEED[L] and x >= XP_NEED[L] do x = x - XP_NEED[L]; L = L + 1 end
            if not tGoal and L >= goal then tGoal = t end
        end
        local seqs = {}
        for _, m in ipairs(batch) do
            local seq = {}
            if m.start and not m.inLog then seq[#seq + 1] = { "accept", m } end
            for _, ar in ipairs(m.areas) do seq[#seq + 1] = { "do", m, ar } end
            seq[#seq + 1] = { "turnin", m }
            for i, s in ipairs(seq) do s.rank = i end
            seqs[#seqs + 1] = seq
        end
        local killed, tasks, hinted = {}, {}, st.hinted
        -- Whatever can be done right here goes first (nearest first: take, hand in, a campfire next to
        -- you...), before setting off anywhere - the loop may come back this way, but don't wait for it.
        local fixed, q = {}, p
        while true do
            local bestSeq, bestD
            for _, seq in ipairs(seqs) do
                local s = seq[1]
                if s then
                    local d = Dist(q, Where(s))
                    if d < HANDIN_NEAR and (not bestD or d < bestD) then bestSeq, bestD = seq, d end
                end
            end
            if not bestSeq then break end
            local stop = table.remove(bestSeq, 1)
            fixed[#fixed + 1] = stop
            q = Where(stop)
        end
        -- the rest: nearest ready stop next; for the real plan, then moved around while that shortens the walk
        local order, from = {}, q
        while true do
            local bestSeq, bestD
            for _, seq in ipairs(seqs) do
                if seq[1] then
                    local d = Dist(q, Where(seq[1]))
                    if not bestD or d < bestD then bestSeq, bestD = seq, d end
                end
            end
            if not bestSeq then break end
            local stop = table.remove(bestSeq, 1)
            order[#order + 1] = stop
            q = Where(stop)
        end
        if not sim then Improve(order, from) end
        for i = #fixed, 1, -1 do table.insert(order, 1, fixed[i]) end
        for _, stop in ipairs(order) do
            local kind, m, ar = stop[1], stop[2], stop[3]
            local w = Where(stop)
            t = t + Dist(p, w) / RUN
            p = w
            if kind == "accept" then
                t = t + TALK_S
                if not sim then
                    st.active[m.id] = m
                    -- level: the quest's required level (the window shows "needs level N" while you're below it)
                    tasks[#tasks + 1] = { kind = "accept", q = m.id, name = m.name, npc = m.startName, map = w[3], at = { w[4], w[5] },
                        level = (m.req or 1) > 1 and m.req or nil, expL = L }
                end
            elseif kind == "do" then
                if ar.kind == "kill" then
                    local key = {}
                    for id in pairs(ar.mobs) do key[#key + 1] = id end
                    table.sort(key)
                    key = table.concat(key, ",")
                    local have = killed[key] or 0
                    local extra = math.max(0, ar.n - have)
                    killed[key] = math.max(have, ar.n)
                    t = t + extra * KillS(L, ar.M)
                    for _ = 1, extra do Gain(KillXP(L, ar)) end
                elseif ar.kind == "pick" then
                    t = t + ar.n * PICK_S
                else
                    t = t + TALK_S
                end
                if not sim then
                    -- one line per objective (its own place, count and tick); `what` = the item / mob / object
                    -- name, matched against the game's objective text to tell when this one is done
                    tasks[#tasks + 1] = { kind = "complete", q = m.id, name = m.name, map = w[3], at = { w[4], w[5] },
                        text = ar.desc, lvText = ar.lvText, mobNames = ar.mobNames, what = ar.what, expL = L }
                    -- quests that start from something these mobs drop: a "right-click it" hint
                    if ar.kind == "kill" then
                        for _, im in ipairs(itemStarts) do
                            if not hinted[im.id] and not Done(im.id) and not Active(im.id) and im.req <= L then
                                for id in pairs(ar.mobs) do
                                    if im.itemMobs[id] then
                                        hinted[im.id] = true
                                        tasks[#tasks + 1] = { kind = "accept", q = im.id, name = im.itemName, item = im.item, optional = true,
                                            map = w[3], at = { w[4], w[5] },
                                            text = ("If you get a %s, right-click it"):format(im.itemName) }
                                        break
                                    end
                                end
                            end
                        end
                    end
                end
            else
                t = t + TALK_S
                Gain(QuestXPAt(m, L))
                if not sim then
                    st.done[m.id] = true
                    st.active[m.id] = nil
                    tasks[#tasks + 1] = { kind = "turnin", q = m.id, name = m.name, npc = m.finishName, map = w[3], at = { w[4], w[5] }, expL = L }
                    -- What this hand-in unlocks right here (the same NPC, or someone beside them): take it now,
                    -- while you're standing there, rather than in a later batch after walking off somewhere -
                    -- if it's worth doing at all (at least the questing bar). Its objectives are planned later.
                    local bar = QUEST_FIRST * 0.6 * (ns.KillXP and ns.KillXP(L, L) or (5 * L + 45)) / GrindS(L)
                    for q2 in pairs(unlocks[m.id] or {}) do
                        local m2 = models[q2]
                        if m2 and m2.start and m2.req <= L and Dist(m2.start, w) < HANDIN_NEAR and Available(m2) then
                            local t2, xp2 = SoloCost(m2, m2.start, L)
                            if xp2 / math.max(t2, 1) >= bar then
                                t = t + TALK_S
                                tasks[#tasks + 1] = { kind = "accept", q = m2.id, name = m2.name, npc = m2.startName,
                                    map = m2.start[3], at = { m2.start[4], m2.start[5] }, expL = L }
                                -- from here on it's a quest in your log (no start to walk to)
                                local c = {}
                                for k, v in pairs(m2) do c[k] = v end
                                c.start, c.inLog, c.progress = nil, true, 0
                                st.active[q2] = c
                            end
                        end
                    end
                end
            end
        end
        return t, xpGot, p, L, x, tasks, tGoal
    end

    local steps, minutes = {}, 0
    local cur, lastW   -- the step being filled, and where its last task is (kept across batches)

    -- Splits tasks into steps: talking to people vs. out in the field - but everything at one spot stays
    -- in one step (e.g. hand in to Sam, take his next quest, sit at the campfire beside him, hand it in).
    -- A new step starts when you'd go somewhere else, or after 8 lines.
    local function MapWorld(map, at)
        local t = map and at and Xform(map)
        if t then return { t.ox + at[1] / 100 * t.xx + at[2] / 100 * t.yx, t.oy + at[1] / 100 * t.xy + at[2] / 100 * t.yy } end
    end
    local function AddSteps(tasks)
        for _, tk in ipairs(tasks) do
            local kind = (tk.kind == "complete" or tk.item) and "field" or "town"
            local w = MapWorld(tk.map, tk.at)
            local here = lastW and w and Dist(lastW, w) < SAME_SPOT
            if not cur or #cur.tasks >= 8 or (kind ~= cur.kind and not here) then
                -- expect = the level the plan thinks you're at when you start this step
                cur = { tasks = {}, names = {}, seen = {}, kind = kind, expect = tk.expL }
                steps[#steps + 1] = cur
            elseif kind ~= cur.kind then
                cur.mixed = true
            end
            cur.tasks[#cur.tasks + 1] = tk
            local label = kind == "town" and tk.npc or tk.name
            if label and not cur.seen[label] and not tk.item then cur.seen[label] = true; cur.names[#cur.names + 1] = label end
            if kind == "town" and tk.npc and not cur.seenNpc then cur.seenNpc, cur.npcs = {}, {} end
            if kind == "town" and tk.npc and not cur.seenNpc[tk.npc] then cur.seenNpc[tk.npc] = true; cur.npcs[#cur.npcs + 1] = tk.npc end
            lastW = w or lastW
        end
    end

    -- Picks the next batch of quests (nil: nothing beats grinding).
    local function ChooseBatch()
        local L = st.L
        local grindRate = QUEST_FIRST * 0.6 * (ns.KillXP and ns.KillXP(L, L) or (5 * L + 45)) / GrindS(L)
        -- A quest's worth is judged once you're there (its own start -> objectives -> hand-in): the trip
        -- to it is shared by every quest done in that place, so it's counted for the whole batch below,
        -- not against each quest alone - otherwise from a city every quest looked worse than grinding.
        -- `seed` = the rate with a third of the trip, to pick which places to try batches around.
        local function Rates(m)
            local here = m.start and not m.inLog and m.start or (m.areas[1] and m.areas[1].pt) or m.finish
            local t, xp = SoloCost(m, here, L)
            local trip = Dist(st.pos, here) / RUN
            local bonus = ChainBonus(m) + Commitment(m)
            return (xp + bonus) / math.max(t, 1), (xp + bonus) / math.max(t + trip / 3, 1)
        end
        local cands, extras = {}, {}   -- extras: too slow on their own, but maybe on the way
        for _, m in pairs(models) do
            if Available(m) then
                local rate, seed = Rates(m)
                if rate >= grindRate then cands[#cands + 1] = { rate = rate, seed = seed, m = m }
                else extras[#extras + 1] = { rate = rate, m = m } end
            end
            Breathe()
        end
        -- quests already in your log: only when they're worth the time too (a level-22 quest across the
        -- map gives a fraction of its XP at 30 - mobs near you beat it), and not against mobs too high
        for _, m in pairs(st.active) do
            local rate, seed = Rates(m)
            if rate >= grindRate and not TooHard(m) and m.danger <= L + DangerBy() then
                cands[#cands + 1] = { rate = rate, seed = seed, m = m }
            end
        end
        if #cands == 0 then
            local top = extras[1] and extras[1].rate or 0
            for _, e in ipairs(extras) do top = math.max(top, e.rate) end
            diag.noQuests[#diag.noQuests + 1] = ("level %d: no quest beats the bar (%d available, best %.2f XP/s, bar %.2f)")
                :format(L, #extras, top, grindRate)
            -- the 25 nearest quests and what keeps each one out (once per level)
            if not diag.rejected[L] then
                local near = {}
                for _, m in pairs(models) do
                    local p = m.start or (m.areas[1] and m.areas[1].pt) or m.finish
                    if p then near[#near + 1] = { d = Dist(st.pos, p), m = m } end
                end
                table.sort(near, function(x, y) return x.d < y.d end)
                local out = {}
                for i = 1, math.min(25, #near) do
                    local m = near[i].m
                    out[i] = ("%s [q%d] %d yd: %s"):format(m.name, m.id, math.floor(near[i].d), WhyNot(m))
                end
                diag.rejected[L] = out
            end
            return nil
        end
        table.sort(cands, function(x, y) return x.seed > y.seed end)

        local function MakeBatch(best)
            local anchorS = best.start or st.pos
            local anchorO = best.areas[1] and best.areas[1].pt or best.finish
            local batch = { best }
            for _, c in ipairs(cands) do
                local m = c.m
                if m ~= best then
                    local nearS = (not m.start or m.inLog) or Dist(m.start, anchorS) < NEAR_START or Dist(m.start, st.pos) < 200
                    local nearO = true
                    for _, ar in ipairs(m.areas) do
                        if math.min(Dist(ar.pt, anchorO), Dist(ar.pt, best.finish), Dist(ar.pt, st.pos)) >= NEAR_AREA then nearO = false; break end
                    end
                    local nearE = math.min(Dist(m.finish, best.finish), Dist(m.finish, anchorS), Dist(m.finish, st.pos)) < NEAR_END
                    if nearS and nearO and nearE then batch[#batch + 1] = m end
                end
            end
            return batch
        end
        local function Value(b)   -- time, XP + what it opens up, XP alone (plus the started-work extra)
            local t, xp = Route(b, true)
            local raw = xp
            for _, m in ipairs(b) do
                local c = Commitment(m)
                xp, raw = xp + ChainBonus(m) + c, raw + c
            end
            return t, xp, raw
        end
        -- a batch, trip there and all, must still beat killing mobs (which also needs a walk - hence the 0.6
        -- in grindRate) on its real XP; the best of those wins. None: grinding takes over from here.
        -- Stay where you are unless elsewhere is clearly better: a batch in another zone than the one you're
        -- in has to beat the best batch in this zone by ZONE_BIAS (the walk is counted already, but a new
        -- zone also means new paths, flight points, mobs you don't know - things the numbers don't see).
        local here = st.pos[3]
        local function ZoneOf(m)
            local p = (m.start and not m.inLog and m.start) or (m.areas[1] and m.areas[1].pt) or m.finish
            return p and p[3]
        end
        local best, bestRate, homeBest, homeRate
        for i = 1, math.min(20, #cands) do
            local b = MakeBatch(cands[i].m)
            local t, xp, raw = Value(b)   -- the trip there included
            local rate = xp / math.max(t, 1)
            if raw / math.max(t, 1) >= grindRate then
                if not bestRate or rate > bestRate then best, bestRate = b, rate end
                if here and ZoneOf(b[1]) == here and (not homeRate or rate > homeRate) then homeBest, homeRate = b, rate end
            end
            Breathe()
        end
        if not best then
            diag.noQuests[#diag.noQuests + 1] = ("level %d: %d quests pass, but no batch of them does once the walk is counted (bar %.2f XP/s)")
                :format(L, #cands, grindRate)
            return nil
        end
        if homeBest and best ~= homeBest and homeRate * ZONE_BIAS >= bestRate then best = homeBest end
        -- on the way: any other good quest whose extra XP is worth at least half the batch's rate for the
        -- extra time it adds to the route (e.g. a breadcrumb to the town you're heading to anyway)
        local inBatch = {}
        for _, m in ipairs(best) do inBatch[m] = true end
        local t0, xp0, raw0 = Value(best)
        -- worth adding: at least half the batch's real XP rate, and at least what killing mobs would give
        local bar = math.max(0.5 * raw0 / math.max(t0, 1), grindRate / 0.6)
        table.sort(extras, function(x, y) return x.rate > y.rate end)
        local tries = {}
        for i = 1, math.min(30, #cands) do tries[#tries + 1] = cands[i].m end
        for i = 1, math.min(30, #extras) do tries[#tries + 1] = extras[i].m end
        local stops = { st.pos }   -- places the batch goes anyway
        local function AddStops(m)
            if m.start and not m.inLog then stops[#stops + 1] = m.start end
            for _, ar in ipairs(m.areas) do stops[#stops + 1] = ar.pt end
            stops[#stops + 1] = m.finish
        end
        for _, m in ipairs(best) do AddStops(m) end
        local function OnTheWay(m)
            local pts = { m.finish }
            if m.start and not m.inLog then pts[#pts + 1] = m.start end
            for _, ar in ipairs(m.areas) do pts[#pts + 1] = ar.pt end
            for _, p in ipairs(pts) do
                local near = false
                for _, s in ipairs(stops) do if Dist(p, s) < NEAR_AREA then near = true; break end end
                if not near then return false end
            end
            return true
        end
        for _, m in ipairs(tries) do
            if not inBatch[m] and OnTheWay(m) then
                best[#best + 1] = m
                local t1, xp1 = Value(best)
                if (xp1 - xp0) / math.max(t1 - t0, 1) >= bar then
                    inBatch[m], t0, xp0 = true, t1, xp1
                    AddStops(m)
                else
                    best[#best] = nil
                end
                Breathe()
            end
        end
        return best
    end

    local rounds = 0
    local goalMinutes
    while st.L < goal and rounds < MAX_ROUNDS do
        rounds = rounds + 1
        -- finished quests handed in right where you stand are a round of their own, so whatever they
        -- unlock there (e.g. the giver's next quest) is seen by the next round
        local best = {}
        for _, m in pairs(st.active) do
            if #m.areas == 0 and Dist(m.finish, st.pos) < HANDIN_NEAR then best[#best + 1] = m end
        end
        if #best == 0 then best = ChooseBatch() end
        if not best then
            -- No quest worth it at this level: grind ONE level (the mob planner picks the spot), then look for
            -- quests again - quests too high for you now are often fine one level up.
            local gSteps, gMin, waited
            if ns.GenerateGrindPlan then
                ns.GenerateGrindPlan({ level = st.L, xp = st.x, rested = 0, cont = cont, wx = st.pos[1], wy = st.pos[2],
                    goal = st.L + 1 }, function(s, m) gSteps, gMin, waited = s, m, true end)
                -- the mob planner works on its own ticker; give up after 30 s (an error there never calls back)
                local giveUp = GetTime() + 30
                while not waited and GetTime() < giveUp do coroutine.yield() end
                budgetStart = debugprofilestop()
            end
            local task = type(gSteps) == "table" and gSteps[1] and gSteps[1].tasks[1]
            if not (task and task.map and task.at and type(gMin) == "number") then break end   -- no spot: stop here
            local w = MapWorld(task.map, task.at)
            if not w then break end
            task.expL = st.L
            for _, s in ipairs(gSteps) do steps[#steps + 1] = s end
            cur, lastW = nil, nil   -- quests after this start a new step
            minutes = minutes + gMin
            st.L, st.x = st.L + 1, 0
            st.pos = { w[1], w[2], task.map, task.at[1], task.at[2] }
            if not goalMinutes and st.L >= goal then goalMinutes = minutes end
            diag.noQuests[#diag.noQuests] = diag.noQuests[#diag.noQuests] and (diag.noQuests[#diag.noQuests] .. " -> one level of mobs")
        else
            local t, _, p, L2, x2, tasks, tGoal = Route(best, false)
            -- the time to the goal is what plans are compared on: a batch's quests after the ding (e.g. the rest
            -- of a long collection quest) don't make the way to the goal any slower
            if tGoal and not goalMinutes then goalMinutes = minutes + tGoal / 60 end
            minutes = minutes + t / 60
            st.pos, st.L, st.x = p, L2, x2
            AddSteps(tasks)
        end
    end

    -- Leftovers: quests you've started that the plan still doesn't finish. When one can be finished from a
    -- place the plan goes anyway in LEFTOVER_S or less, it's offered there as an optional line - it never
    -- holds a step up, and doing it doesn't count as going off the plan.
    for q, m in pairs(st.active) do
        if m.inLog and (m.progress or 0) > 0 and not TooHard(m) and m.danger <= st.L + DangerBy() then
            local bestS, bestI, bestT
            for si, s in ipairs(steps) do
                for ti, tk in ipairs(s.tasks) do
                    local w = MapWorld(tk.map, tk.at)
                    if w then
                        local t = SoloCost(m, w, st.L)
                        if not bestT or t < bestT then bestS, bestI, bestT = si, ti, t end
                    end
                end
            end
            if bestT and bestT <= LEFTOVER_S then
                local first = m.areas[1] and m.areas[1].pt or m.finish
                local left = "hand it in to " .. (m.finishName or "?")
                if #m.areas > 0 then left = "the rest, then " .. left end
                table.insert(steps[bestS].tasks, bestI + 1, { kind = "turnin", optional = true, leftover = true,
                    q = q, name = m.name, npc = m.finishName, map = first[3], at = { first[4], first[5] },
                    text = ("Optional: finish %s - %s (+%d XP)"):format(m.name, left, math.floor(QuestXPAt(m, st.L))) })
            end
        end
    end

    -- titles
    for _, s in ipairs(steps) do
        if not s.title then
            local n = (s.mixed and s.npcs) or s.names   -- one spot, talking + an objective: name the people
            local list = table.concat(n, ", ", 1, math.min(2, #n)) .. (#n > 2 and ", ..." or "")
            if s.mixed and s.npcs then
                s.title = "Talk to " .. list
            elseif s.kind == "town" then
                s.title = #n > 0 and ("Talk to " .. list) or "Quests"
            else
                s.title = #n > 0 and list or "Objectives"
            end
        end
        s.names, s.seen, s.kind, s.mixed, s.npcs, s.seenNpc = nil, nil, nil, nil, nil, nil
    end
    for q in pairs(st.active) do diag.used[q] = "still in the log at the end of the plan" end
    diag.rounds = rounds
    return steps, { level = st.L, xp = st.x, cont = cont, wx = st.pos[1], wy = st.pos[2], diag = diag,
                    goalMinutes = goalMinutes }, minutes
end

-- Finished quests in your log that hand in on continent `cont`, for LevelPlan's other-continent plans (hand
-- them in on the way to the dock). Quick and synchronous (no coroutine: BuildModel doesn't pause).
-- -> { { q, name, npc, map, x, y, wx, wy, xp }, ... }  (xp = what it gives at `level`)
function ns.ReadyHandIns(cont, level)
    local out, lib = {}, Lib()
    if not (lib and cont and C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.IsComplete) then return out end
    areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local xpdb, who = QuestXPTable(), { level = level }
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local q = info and not info.isHeader and info.questID
        if q and q > 0 and C_QuestLog.IsComplete(q) then
            local m = BuildModel(lib, q, cont, who, xpdb, true)
            if m and m.finish then
                local f = m.finish
                out[#out + 1] = { q = q, name = m.name, npc = m.finishName, map = f[3], x = f[4], y = f[5],
                                  wx = f[1], wy = f[2], xp = QuestXPAt(m, level) }
            end
        end
    end
    return out
end

-- Quests in your log whose hand-in is on continent `cont` and that aren't finished: what a trip elsewhere
-- leaves behind (you'd come back for them). -> { [questID] = true }
function ns.UnfinishedLogQuestsOn(cont)
    local out, lib = {}, Lib()
    if not (lib and cont and C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then return out end
    areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local xpdb, who = QuestXPTable(), { level = UnitLevel("player") }
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
        local info = C_QuestLog.GetInfo(i)
        local q = info and not info.isHeader and info.questID
        if q and q > 0 and not (C_QuestLog.IsComplete and C_QuestLog.IsComplete(q)) then
            local m = BuildModel(lib, q, cont, who, xpdb, true)
            if m and m.finish then out[q] = true end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Runner
---------------------------------------------------------------------------

local job, waiting, current = nil, {}, nil
-- args: { level, xp, cont, wx, wy, map, x, y, goal, profQuests }
-- Calls done(steps, endState, minutes) or done(nil, reason) when finished.
function ns.GenerateQuestPlan(a, done)
    if not a.cont then done(nil, "can't tell where you are (inside a dungeon?)"); return end
    table.insert(waiting, { a = a, done = done })
    if job then return end
    job = coroutine.create(function()
        while #waiting > 0 do
            current = table.remove(waiting, 1)
            -- no pcall: Plan pauses (coroutine.yield), which can't cross a pcall in WoW's Lua
            local steps, endState, minutes = Plan(current.a)
            local w = current
            current = nil
            if steps then w.done(steps, endState, minutes) else w.done(nil, endState) end
        end
    end)
    local ticker
    ticker = C_Timer.NewTicker(0, function()
        local ok, err = coroutine.resume(job)
        if not ok then
            ns:Print("Leveling plan: " .. tostring(err))
            if current then current.done(nil, "an error - see chat") end
            for _, w in ipairs(waiting) do w.done(nil, "an error - see chat") end
            current = nil
            wipe(waiting)
        end
        if coroutine.status(job) == "dead" then
            ticker:Cancel()
            job = nil
        end
    end)
end
