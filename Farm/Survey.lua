-- Farming survey: coverage cells, spawn points, and how complete and how certain each is.
--
-- Cells: each map is a GRID x GRID grid (map %). P13TweaksDB.farm.cells[mapID][key] =
--   { v = visits, visitT = start of the latest visit, last = last second you were in it,
--     secs = seconds spent in it this visit, lastDisc = time of the last new spawn point found from it,
--     done = true once surveyed }
-- A visit starts when you enter a cell after being away from it for REVISIT seconds (about a respawn
-- timer). A cell is done when a second-or-later visit has lasted DWELL seconds without finding a new
-- spawn point. Finding one later clears done again.
--
-- Spawn points: P13TweaksDB.farm.points[mapID][npcID][pointID] =
--   { id, x, y (map %), wx, wy, inst (world yards), err = how far off the position may be (yards),
--     k = sightings averaged into the position, gl = GUIDs of the mobs seen here (oldest first),
--     apart = { [pointID] = true } points proven to be different spawns, first, last }
--
-- Every sighting has an error band: where YOU stood, and the mob was within err yards of you
-- (CheckInteractDistance: ~10 yd, ~28 yd, else nameplate range, else 100). A new mob (new GUID) is the
-- same spawn as a known point of that NPC when the two positions are within errA + errB + WANDER
-- yards, and the point's last mob is not still alive (seen within ALIVE seconds). Two mobs alive at
-- the same time can't come from one spawn, so then it is a new point, and the two are marked apart.
--
-- Confidence: confirmed = a second mob was seen there after the first was gone (a respawn);
-- likely = one mob, seen within ~10 yd; candidate = one mob, only seen from further away.
-- When a point's position gets better it absorbs other points of the same NPC that now overlap it,
-- unless their mobs were ever alive at the same time.
--
-- Recent: P13TweaksDB.farm.recent[mapID] = the last RECENT outcomes (true = new point, false = repeat).

local _, ns = ...

local GRID = 40
local REVISIT = 300
local DWELL = 5
local WANDER = 5       -- yards a mob may roam from its spawn
local ALIVE = 60       -- seconds a mob counts as still alive after it was last seen
local RECENT = 50
local MAX_GL = 20      -- GUIDs kept per point
ns.GRID, ns.REVISIT = GRID, REVISIT

local version = 0
function ns.Changed() version = version + 1 end
function ns.Version() return version end

function ns.CellKey(x, y)
    local cx = math.min(GRID - 1, math.max(0, math.floor(x * GRID)))
    local cy = math.min(GRID - 1, math.max(0, math.floor(y * GRID)))
    return cx * GRID + cy
end
function ns.CellXY(k) return math.floor(k / GRID), k % GRID end

local function Sub(t, key)
    local v = t[key]
    if not v then
        v = {}
        t[key] = v
    end
    return v
end

local function Readable(...)
    if not issecretvalue then return true end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return false end
    end
    return true
end

-- Whether a cell's centre belongs to this map (or one of its sub-maps), cached.
local zoneCache = {}
function ns.InZone(map, cx, cy)
    local c = Sub(zoneCache, map)
    local k = cx * GRID + cy
    local v = c[k]
    if v == nil then
        v = true
        local ok, info = pcall(C_Map.GetMapInfoAtPosition, map, (cx + 0.5) / GRID, (cy + 0.5) / GRID)
        if ok and info and info.mapID ~= map and info.parentMapID ~= map then v = false end
        c[k] = v
    end
    return v
end

-- Unvisited cells next to visited ones (and inside the zone): new ground to explore.
function ns.Frontier(map, cells)
    local list, seen = {}, {}
    for k in pairs(cells) do
        local cx, cy = ns.CellXY(k)
        for dx = -1, 1 do
            for dy = -1, 1 do
                local nx, ny = cx + dx, cy + dy
                if nx >= 0 and nx < GRID and ny >= 0 and ny < GRID then
                    local nk = nx * GRID + ny
                    if not cells[nk] and not seen[nk] then
                        seen[nk] = true
                        if ns.InZone(map, nx, ny) then list[#list + 1] = nk end
                    end
                end
            end
        end
    end
    return list
end

------------------------------------------------------------------------------------------------------
-- Where you are (every second, from Core.lua's ticker)

ns.here = nil   -- { map =, k = }

function ns.MarkHere()
    local DB = ns.DB
    local map = C_Map.GetBestMapForUnit("player")
    if not map then return end
    local p = C_Map.GetPlayerMapPosition(map, "player")
    if not p then return end
    local x, y = p:GetXY()
    if not (x and y and Readable(x, y)) or (x == 0 and y == 0) then return end

    local cells = Sub(DB.cells, map)
    local k = ns.CellKey(x, y)
    local now = time()
    local c = cells[k]
    if not c then
        c = { v = 1, visitT = now, last = now, secs = 0 }
        cells[k] = c
        ns.Changed()
    elseif now - c.last > REVISIT then
        c.v = c.v + 1
        c.visitT, c.secs = now, 0
        ns.Changed()
    end
    c.last = now
    c.secs = c.secs + 1
    if not c.done and c.v >= 2 and c.secs >= DWELL and not (c.lastDisc and c.lastDisc >= c.visitT) then
        c.done = true
        ns.Changed()
    end
    if not ns.here or ns.here.map ~= map or ns.here.k ~= k then
        ns.here = { map = map, k = k }
        ns.Changed()
    end
end

------------------------------------------------------------------------------------------------------
-- Spawn points

local function Err(s) return s.err or (s.near and 10 or 45) end

local function Dist(a, b)
    if a.wx and b.wx and a.inst == b.inst then
        return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2)
    end
    if a.x and b.x then   -- no world position: map % at a rough 40 yards per 1%
        return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 40
    end
end

-- Whether mob `guid` was (probably) alive at time `at`.
local function Alive(mob, guid, at)
    local o = guid and mob.spawns[guid]
    return o and (o.t or 0) <= at and (o.last or o.t or 0) >= at - ALIVE or false
end

-- Whether any mob of point p was alive at the same time as any mob of point q.
local function Coexisted(mob, p, q)
    for _, a in ipairs(p.gl) do
        local sa = mob.spawns[a]
        if sa then
            for _, b in ipairs(q.gl) do
                local sb = mob.spawns[b]
                if sb and sa.t <= (sb.last or sb.t) + ALIVE and sb.t <= (sa.last or sa.t) + ALIVE then
                    return true
                end
            end
        end
    end
    return false
end

local function SetPointPos(p, s, err)
    p.x, p.y, p.wx, p.wy, p.inst = s.x, s.y, s.wx, s.wy, s.inst
    p.err, p.k = err, 1
    p.acc = nil   -- a single better sighting; Precision.lua re-solves from all clues on the next clue
end

-- A point's accuracy in yards: from its distance clues if solved (Precision.lua), else best sighting.
local function Acc(p) return p.acc or p.err or 45 end

local function AvgPointPos(p, s)
    local k = p.k or 1
    local function Avg(a, b)
        if a and b then return (a * k + b) / (k + 1) end
        return a or b
    end
    p.x, p.y = Avg(p.x, s.x), Avg(p.y, s.y)
    if p.inst == s.inst then p.wx, p.wy = Avg(p.wx, s.wx), Avg(p.wy, s.wy) end
    p.k = k + 1
end

local function MarkApart(pts, a, b)
    local pa, pb = pts[a], pts[b]
    if pa then Sub(pa, "apart")[b] = true end
    if pb then Sub(pb, "apart")[a] = true end
end

function ns.Confidence(p)
    if #p.gl >= 2 then return "confirmed" end
    if Acc(p) <= 10 then return "likely" end
    return "candidate"
end

-- p's position got better: absorb other points of this NPC that now overlap it.
local function TryMerge(map, npc, p, mob)
    local pts = ns.DB.points[map][npc]
    for id, q in pairs(pts) do
        if q ~= p and not (p.apart and p.apart[id]) then
            local d = Dist(p, q)
            if d and d <= Acc(p) + Acc(q) + WANDER then
                if Coexisted(mob, p, q) then
                    MarkApart(pts, p.id, id)
                else
                    for _, g in ipairs(q.gl) do p.gl[#p.gl + 1] = g end
                    table.sort(p.gl, function(a, b)
                        local sa, sb = mob.spawns[a], mob.spawns[b]
                        return (sa and sa.t or 0) < (sb and sb.t or 0)
                    end)
                    while #p.gl > MAX_GL do table.remove(p.gl, 1) end
                    p.first, p.last = math.min(p.first, q.first), math.max(p.last, q.last)
                    if Acc(q) < Acc(p) then
                        SetPointPos(p, q, q.err)
                        p.acc = q.acc
                    end
                    if ns.MergeClues then ns.MergeClues(map, p, q) end
                    for o in pairs(q.apart or {}) do
                        local other = pts[o]
                        if other and other.apart then other.apart[id] = nil end
                        MarkApart(pts, p.id, o)
                    end
                    for _, s in pairs(mob.spawns) do
                        if s.p == id then s.p = p.id end
                    end
                    pts[id] = nil
                end
            end
        end
    end
end

-- A mob with a GUID not seen before. quiet = rebuilding from old data (no stats, no cell effects).
-- Returns true when it is a new spawn point.
function ns.Observe(map, npc, guid, s, mob, quiet)
    local DB = ns.DB
    local pts = Sub(Sub(DB.points, map), npc)
    local err = Err(s)
    s.err = err

    local best, bd, blocked
    for id, p in pairs(pts) do
        local d = Dist(p, s)
        if d and d <= Acc(p) + err + WANDER then
            if Alive(mob, p.gl[#p.gl], s.t) then
                blocked = blocked or {}
                blocked[#blocked + 1] = id
            elseif not bd or d < bd then
                best, bd = id, d
            end
        end
    end

    local p
    if best then
        p = pts[best]
        p.gl[#p.gl + 1] = guid
        if #p.gl > MAX_GL then table.remove(p.gl, 1) end
        p.last = s.t
        if err < Acc(p) then
            SetPointPos(p, s, err)
            TryMerge(map, npc, p, mob)
        elseif not p.acc and err == p.err then
            AvgPointPos(p, s)
        end
    else
        DB.nextPoint = (DB.nextPoint or 0) + 1
        p = { id = DB.nextPoint, gl = { guid }, first = s.t, last = s.t }
        SetPointPos(p, s, err)
        pts[p.id] = p
        for _, o in ipairs(blocked or {}) do MarkApart(pts, p.id, o) end
    end
    s.p = p.id

    if s.x and s.y then
        local cells = Sub(DB.cells, map)
        local k = ns.CellKey(s.x / 100, s.y / 100)
        local c = cells[k]
        if not c then
            c = { v = 1, visitT = s.t, last = s.t, secs = 0 }
            cells[k] = c
        end
        if not best and not quiet then
            c.lastDisc = s.t
            c.done = nil
        end
    end

    if not quiet then
        local r = Sub(DB.recent, map)
        r[#r + 1] = not best
        if #r > RECENT then table.remove(r, 1) end
    end
    ns.Changed()
    return not best
end

-- A known mob was seen closer than before (s.err just got smaller): improve its point.
function ns.Upgrade(map, npc, s, mob)
    local pts = ns.DB.points[map] and ns.DB.points[map][npc]
    local p = pts and s.p and pts[s.p]
    if not p then return end
    if s.err < Acc(p) or (not p.acc and s.err == p.err and (p.k or 1) <= 1) then
        SetPointPos(p, s, s.err)
        TryMerge(map, npc, p, mob)
        ns.Changed()
    end
end

------------------------------------------------------------------------------------------------------

function ns.Stats(map)
    local DB = ns.DB
    local st = { visited = 0, done = 0, ready = 0, zoneCells = 0, points = 0, confirmed = 0, likely = 0,
        candidate = 0, recentN = 0, repeats = 0 }
    local now = time()
    for _, c in pairs(DB.cells[map] or {}) do
        st.visited = st.visited + 1
        if c.done then
            st.done = st.done + 1
        elseif now - c.last >= REVISIT then
            st.ready = st.ready + 1
        end
    end
    for cx = 0, GRID - 1 do
        for cy = 0, GRID - 1 do
            if ns.InZone(map, cx, cy) then st.zoneCells = st.zoneCells + 1 end
        end
    end
    st.zoneCells = math.max(st.zoneCells, st.visited)
    for _, pts in pairs(DB.points[map] or {}) do
        for _, p in pairs(pts) do
            st.points = st.points + 1
            local c = ns.Confidence(p)
            st[c] = st[c] + 1
        end
    end
    for _, isNew in ipairs(DB.recent[map] or {}) do
        st.recentN = st.recentN + 1
        if not isNew then st.repeats = st.repeats + 1 end
    end
    return st
end

function ns.ResetMap(map)
    local DB = ns.DB
    DB.cells[map], DB.points[map], DB.recent[map] = nil, nil, nil
    ns.Changed()
end

function ns.ResetAll()
    local DB = ns.DB
    DB.cells, DB.points, DB.recent = {}, {}, {}
    ns.Changed()
end

local POINTS_VERSION = 2

-- Called once at load: sets up the tables and converts data from older versions.
function ns.SurveyInit()
    local DB = ns.DB
    DB.cells = DB.cells or {}
    DB.points = DB.points or {}
    DB.recent = DB.recent or {}
    if DB.cover then   -- 0.2: cover[map][key] = time
        for map, cov in pairs(DB.cover) do
            local cells = Sub(DB.cells, map)
            for k, t in pairs(cov) do
                cells[k] = cells[k] or { v = 1, visitT = t, last = t, secs = 0 }
            end
        end
        DB.cover = nil
    end
    if DB.pointsVer ~= POINTS_VERSION then   -- rebuild points from the logged mobs, oldest first
        DB.points, DB.nextPoint, DB.pointsBuilt = {}, 0, nil
        for map, zone in pairs(DB.zones) do
            local all = {}
            for npc, mob in pairs(zone.mobs) do
                for guid, s in pairs(mob.spawns) do
                    s.err = Err(s)
                    s.last = s.last or s.t
                    all[#all + 1] = { npc, guid, s, mob }
                end
            end
            table.sort(all, function(a, b) return (a[3].t or 0) < (b[3].t or 0) end)
            for _, e in ipairs(all) do ns.Observe(map, e[1], e[2], e[3], e[4], true) end
        end
        DB.pointsVer = POINTS_VERSION
    end
end
