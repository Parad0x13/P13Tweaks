-- Farming Watch mode: stand in one place and let P13Tweaks observe everything around you.
-- Starts by itself after 5 s standing still and stops when you move (see Auto below). While watching, every SAMPLE
-- seconds each enemy nameplate is checked: alive or dead, fighting or not, and (out of combat) its
-- distance band from you: ~10 yd, ~28 yd, or beyond (CheckInteractDistance). No direction (that would
-- need nameplate screen positions - "step 2", not wanted yet).
--
-- Per mob (GUID):
--   appeared   first seen while you had stood still long enough that it must have just spawned
--              (Witness.lua CanWitness)
--   movement   stationary  no band change in 30+ s of watching it out of combat
--              wanders     band changes, never left nameplate range
--              patrols     left nameplate range alive and came back, or jumped between ~10 yd and beyond
--   death      seen going from alive to dead; by you (your engaged kill, Loot.lua) or by others
--              (corpse tapped by someone else, or not your kill). Death times are kept for the session
--              (ns.SeenDeath) so a later witnessed respawn there gets a respawn time even when another
--              player made the kill.
-- Per kind of mob: most alive at the same moment (= at least that many spawn locations in range),
-- mobs seen, the above counts, respawn times measured during the watch.
-- Results: P13TweaksDB.farm.watches = { { map, t, dur, moved, mobs = { [npcID] = {...} } }, ... } (newest MAX_KEEP),
-- summarised in chat and on the Zone page. Moving more than MOVE_WARN yards marks the watch as moved
-- (its "appeared" and movement results are less reliable).

local _, ns = ...

local SAMPLE = 0.5
local MOVE_WARN = 15
local GONE_GAP = 2         -- seconds without its nameplate = it left range
local STILL_SECS = 30
local MAX_KEEP = 20
local AUTO_KEEP_SECS = 30   -- automatic watches shorter than this are not kept

local W                    -- the watch in progress, or nil
local deaths = {}          -- guid -> time() it was seen dying (this session)

function ns.SeenDeath(guid) return guid and deaths[guid] end
function ns.Watching() return W ~= nil end

local function Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function Flag(fn, ...)
    local ok, v = pcall(fn, ...)
    if not ok or Secret(v) then return nil end
    return v and true or false
end

local function Band(unit)
    if InCombatLockdown() then return nil end
    if Flag(CheckInteractDistance, unit, 3) then return 10 end
    if Flag(CheckInteractDistance, unit, 4) then return 28 end
    return 99
end

local function Here()
    local X, Y = UnitPosition("player")
    if not X or Secret(X, Y) then return nil end
    return X, Y
end

local function RespawnCounts()
    local c = {}
    for npc, list in pairs(ns.DB.respawns or {}) do c[npc] = #list end
    return c
end

local function Sample()
    local now, t = GetTime(), time()
    local X, Y = Here()
    if X and W.X and (X - W.X) ^ 2 + (Y - W.Y) ^ 2 > MOVE_WARN * MOVE_WARN then W.moved = true end
    local alive, inView = {}, 0
    for i = 1, 40 do
        local unit = "nameplate" .. i
        if UnitExists(unit) then
            local guid = UnitGUID(unit)
            if guid and not Secret(guid) then
                local kind, _, _, _, _, npc = strsplit("-", guid)
                if (kind == "Creature" or kind == "Vehicle") and npc and not (ns.DB.ignore and ns.DB.ignore[npc])
                    and Flag(UnitCanAttack, "player", unit) then
                    inView = inView + 1
                    local dead = Flag(UnitIsDead, unit)
                    local m = W.mobs[guid]
                    if not m then
                        local b = Band(unit)
                        m = { npc = npc, first = now, changes = 0, gone = 0,
                            appeared = not dead and now - W.start > 10 and b and b <= 28 and ns.CanWitness(b) or nil }
                        W.mobs[guid] = m
                    end
                    if m.lastSeen and now - m.lastSeen > GONE_GAP and not m.dead then m.gone = m.gone + 1 end
                    m.lastSeen = now
                    if dead then
                        if m.wasAlive and not m.dead then
                            m.dead = t
                            deaths[guid] = t
                            local kr = ns.KillOf and ns.KillOf(guid)
                            if Flag(UnitIsTapDenied, unit) or not (kr and kr.engaged) then
                                m.killer = "others"
                            else
                                m.killer = "you"
                            end
                        end
                    else
                        m.wasAlive = true
                        alive[npc] = (alive[npc] or 0) + 1
                        if not Flag(UnitAffectingCombat, unit) then
                            local b = Band(unit)
                            if b then
                                if m.band and b ~= m.band then
                                    m.changes = m.changes + 1
                                    if math.abs(b - m.band) > 80 then m.jump = true end   -- ~10 yd <-> beyond
                                end
                                m.band = b
                                m.calmSecs = (m.calmSecs or 0) + SAMPLE
                            end
                        end
                    end
                end
            end
        end
    end
    for npc, n in pairs(alive) do W.maxAlive[npc] = math.max(W.maxAlive[npc] or 0, n) end
    W.inView = inView
end

local function Summarise()
    local per = {}
    for _, m in pairs(W.mobs) do
        local s = per[m.npc]
        if not s then
            s = { seen = 0, stationary = 0, wanders = 0, patrols = 0, brief = 0, diedYou = 0, diedOthers = 0,
                appeared = 0, maxAlive = W.maxAlive[m.npc] or 0 }
            per[m.npc] = s
        end
        s.seen = s.seen + 1
        if m.appeared then s.appeared = s.appeared + 1 end
        if m.dead then
            if m.killer == "you" then s.diedYou = s.diedYou + 1 else s.diedOthers = s.diedOthers + 1 end
        end
        if m.gone > 0 or m.jump then
            s.patrols = s.patrols + 1
        elseif m.changes > 0 then
            s.wanders = s.wanders + 1
        elseif (m.calmSecs or 0) >= STILL_SECS then
            s.stationary = s.stationary + 1
        else
            s.brief = s.brief + 1
        end
    end
    local after = RespawnCounts()
    for npc, s in pairs(per) do
        s.respawns = math.max(0, (after[npc] or 0) - (W.respawnsBefore[npc] or 0))
    end
    return per
end

-- The zone's spawn location data at a moment, to show what a watch improved:
-- { locs, confirmed, median accuracy, acc = { [pointID] = accuracy }, respawns = respawn times known }
local function Snapshot(map)
    local snap = { locs = 0, confirmed = 0, acc = {}, respawns = 0 }
    local accs = {}
    for _, pts in pairs(map and ns.DB.points[map] or {}) do
        for id, p in pairs(pts) do
            snap.locs = snap.locs + 1
            if ns.Confidence(p) == "confirmed" then snap.confirmed = snap.confirmed + 1 end
            local a = ns.PointAcc(p)
            snap.acc[id] = a
            accs[#accs + 1] = a
        end
    end
    table.sort(accs)
    snap.median = accs[math.floor((#accs + 1) / 2)]
    for _, list in pairs(ns.DB.respawns or {}) do snap.respawns = snap.respawns + #list end
    return snap
end

-- What changed between two snapshots: { newLocs, newlyConfirmed, sharpened, medianBefore, medianAfter, respawns }
local function Compare(a, b)
    local d = { newLocs = b.locs - a.locs, newlyConfirmed = b.confirmed - a.confirmed, sharpened = 0,
        medianBefore = a.median, medianAfter = b.median, respawns = b.respawns - a.respawns }
    for id, acc in pairs(b.acc) do
        local before = a.acc[id]
        if before and acc <= before - 1 then d.sharpened = d.sharpened + 1 end
    end
    return d
end

-- One line describing a watch's improvements (for chat and the Zone page).
function ns.WatchGainText(d)
    if not d then return nil end
    local parts = {}
    if d.medianBefore and d.medianAfter and d.medianAfter < d.medianBefore then
        parts[#parts + 1] = ("location accuracy ±%s -> ±%s yd"):format(d.medianBefore, d.medianAfter)
    end
    if d.sharpened > 0 then parts[#parts + 1] = ("%d location%s sharpened"):format(d.sharpened, d.sharpened == 1 and "" or "s") end
    if d.newLocs > 0 then parts[#parts + 1] = ("%d new location%s"):format(d.newLocs, d.newLocs == 1 and "" or "s") end
    if d.newlyConfirmed > 0 then parts[#parts + 1] = ("%d newly confirmed"):format(d.newlyConfirmed) end
    if d.respawns > 0 then parts[#parts + 1] = ("%d respawn time%s"):format(d.respawns, d.respawns == 1 and "" or "s") end
    if #parts == 0 then return "no change to the spawn data" end
    return table.concat(parts, ", ")
end

-- auto = started because you stood still (Auto below): no chat message, stops when you move.
function ns.WatchStart(auto)
    if W or not ns.DB then return end
    local X, Y = Here()
    W = { start = GetTime(), t = time(), map = C_Map.GetBestMapForUnit("player"), X = X, Y = Y, mobs = {},
        maxAlive = {}, respawnsBefore = RespawnCounts(), inView = 0, auto = auto or nil }
    W.before = Snapshot(W.map)
    if not auto then
        print("|cff33ff99P13Tweaks|r: watching. Stand still here (out of combat is best); move away to stop.")
    end
    ns.Changed()
end

function ns.WatchStop()
    if not W then return end
    local per = Summarise()
    local dur = GetTime() - W.start
    local auto = W.auto
    local rec = { map = W.map, t = W.t, dur = math.floor(dur), moved = W.moved or nil, mobs = per,
        gain = Compare(W.before, Snapshot(W.map)), auto = auto }
    W = nil
    local DB = ns.DB
    -- automatic watches: short ones are not kept, and chat gets one line only when something was gained
    if auto then
        if dur >= AUTO_KEEP_SECS then
            DB.watches = DB.watches or {}
            table.insert(DB.watches, rec)
            while #DB.watches > MAX_KEEP do table.remove(DB.watches, 1) end
            local g = rec.gain
            if g.sharpened + g.newLocs + g.newlyConfirmed + g.respawns > 0 then
                print(("|cff33ff99P13Tweaks|r: watched %s: %s"):format(ns.Clock(dur), ns.WatchGainText(g)))
            end
        end
        ns.Changed()
        return
    end
    DB.watches = DB.watches or {}
    table.insert(DB.watches, rec)
    while #DB.watches > MAX_KEEP do table.remove(DB.watches, 1) end

    print(("|cff33ff99P13Tweaks|r: watch finished: %s%s"):format(ns.Clock(dur),
        rec.moved and " |cffff8000(you moved, so appearances and movement are less certain)|r" or ""))
    print("   |cffffd100Gained:|r " .. ns.WatchGainText(rec.gain))
    local zone = rec.map and DB.zones[rec.map]
    for npc, s in pairs(per) do
        local name = (zone and zone.mobs[npc] and zone.mobs[npc].name) or ns.NpcName(npc)
        print(("   %s: at least %d spawn location%s (%d alive at once), %d seen - %d still, %d wander, %d patrol"
            .. "%s%s%s"):format(name, s.maxAlive, s.maxAlive == 1 and "" or "s", s.maxAlive, s.seen, s.stationary,
            s.wanders, s.patrols,
            (s.diedYou + s.diedOthers > 0) and (" - died: %d by you, %d by others"):format(s.diedYou, s.diedOthers) or "",
            s.appeared > 0 and (" - %d spawned"):format(s.appeared) or "",
            s.respawns > 0 and (" - %d respawn time%s"):format(s.respawns, s.respawns == 1 and "" or "s") or ""))
    end
    ns.Changed()
end

-- For the tracker: "Watching 2:31 - 7 mobs in view", or nil.
function ns.WatchStatus()
    if not W then return nil end
    local seen = 0
    for _ in pairs(W.mobs) do seen = seen + 1 end
    return ("Watching %s - %d in view, %d seen%s"):format(ns.Clock(GetTime() - W.start), W.inView or 0, seen,
        W.moved and " |cffff8000(you moved)|r" or "")
end

-- The newest watch result for a zone, or nil.
function ns.LastWatch(map)
    local list = ns.DB and ns.DB.watches
    for i = #(list or {}), 1, -1 do
        if list[i].map == map then return list[i] end
    end
end

-- Watching is automatic only (0.32: the manual start / stop and the option to turn it off were removed): standing within STILL_YD of one spot for
-- AUTO_START seconds starts a watch; moving AUTO_STOP_YD from where it started stops it. Not while dead,
-- on a flight path or in an instance without positions.
local AUTO_START, STILL_YD, AUTO_STOP_YD = 5, 1, 3
local anchorX, anchorY, stillSince

local function Auto(now)
    local X, Y = Here()
    if not X or UnitIsDeadOrGhost("player") or (UnitOnTaxi and UnitOnTaxi("player")) then
        anchorX, stillSince = nil, nil
        if W and W.auto then ns.WatchStop() end
        return
    end
    if W and W.auto and W.X and (X - W.X) ^ 2 + (Y - W.Y) ^ 2 > AUTO_STOP_YD * AUTO_STOP_YD then
        ns.WatchStop()
    end
    if not anchorX or (X - anchorX) ^ 2 + (Y - anchorY) ^ 2 > STILL_YD * STILL_YD then
        anchorX, anchorY, stillSince = X, Y, now
    elseif not W and now - stillSince >= AUTO_START then
        ns.WatchStart(true)
    end
end

local ticker = CreateFrame("Frame")
local acc = 0
ticker:SetScript("OnUpdate", function(_, dt)
    if not ns.DB then return end
    acc = acc + dt
    if acc >= SAMPLE then
        acc = 0
        Auto(GetTime())
        if W then Sample() end
    end
end)
