-- Farming point precision: every distance check is a clue where a mob is; a spawn point's position is
-- where all its clues agree, and its accuracy (p.acc, yards) is how big that area is.
--
-- A clue is your world position plus a distance band the mob was in (CheckInteractDistance, out of combat):
--   within ~10 yd            -> 0 .. 10
--   within ~28 yd, not 10    -> 10 .. 28
--   nameplate only           -> 28 .. nameplate range (only if that range is over 28)
-- Clues are only taken from a living mob that is not in combat (a chasing mob is off its spot), and
-- for each mob only after you moved MOVE yards or its band changed. A point keeps its newest MAX_CLUES
-- clues (p.c = { { X, Y, lo, hi }, ... }, world yards, in the point's instance), from every mob seen
-- at it, so clues from different respawns home in on the spawn spot itself.
--
-- Solving (when a clue is added, with 2+ clues): candidate spots on a grid inside the tightest clue's
-- circle; the spots that agree with the most clues (all of them, normally; fewer if a mob wandered or
-- a patrol was mistaken for it) form the area. Position = their centre, p.acc = the distance from the
-- centre to the farthest of them (at least FLOOR). Band edges get SLACK yards of give.
-- p.acc replaces the single-sighting estimate p.err wherever a point's accuracy is used (ns.PointAcc).

local _, ns = ...

local MAX_CLUES = 24
local MOVE = 5
local SLACK = 2
local FLOOR = 1
local GRID_STEPS = 25   -- grid points across the circle's radius

local lastClue = {}     -- guid -> { X, Y, hi } (this session only)

-- A spawn point's accuracy in yards: from its clues if solved, else its best single sighting.
function ns.PointAcc(p)
    return p.acc or p.err or 45
end

local function ToMapPos(map, inst, X, Y)
    if not (C_Map.GetMapPosFromWorldPos and CreateVector2D) then return nil end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, inst, CreateVector2D(X, Y), map)
    if ok and pos then
        local x, y = pos:GetXY()
        if x and y then return x * 100, y * 100 end
    end
end

function ns.SolvePoint(map, p)
    local cs = p.c
    if not cs or #cs < 2 then return end
    local a = cs[1]
    for _, c in ipairs(cs) do
        if c.hi < a.hi then a = c end
    end
    local R = a.hi + SLACK
    local step = math.max(0.5, R / GRID_STEPS)
    local best, xs, ys = -1, {}, {}
    for gx = -R, R, step do
        for gy = -R, R, step do
            if gx * gx + gy * gy <= R * R then
                local X, Y = a.X + gx, a.Y + gy
                local ok = 0
                for _, c in ipairs(cs) do
                    local d = math.sqrt((X - c.X) ^ 2 + (Y - c.Y) ^ 2)
                    if d >= c.lo - SLACK and d <= c.hi + SLACK then ok = ok + 1 end
                end
                if ok > best then
                    best, xs, ys = ok, {}, {}
                end
                if ok == best then
                    xs[#xs + 1], ys[#ys + 1] = X, Y
                end
            end
        end
    end
    if #xs == 0 then return end
    local cx, cy = 0, 0
    for i = 1, #xs do cx, cy = cx + xs[i], cy + ys[i] end
    cx, cy = cx / #xs, cy / #xs
    local r = 0
    for i = 1, #xs do r = math.max(r, math.sqrt((xs[i] - cx) ^ 2 + (ys[i] - cy) ^ 2)) end
    p.acc = math.max(FLOOR, math.floor(r * 10 + 0.5) / 10)
    p.disagree = #cs - best > 0 and (#cs - best) or nil   -- clues that didn't fit (wanderer / patrol)
    p.wx, p.wy = math.floor(cx * 10 + 0.5) / 10, math.floor(cy * 10 + 0.5) / 10
    local x, y = ToMapPos(map, p.inst, cx, cy)
    if x then p.x, p.y = math.floor(x * 100 + 0.5) / 100, math.floor(y * 100 + 0.5) / 100 end
end

-- Called by Core.lua on every sighting of a mob (s = its record, s.p = its spawn point).
-- err / checked = ErrorYards; still = alive and not in combat; wx, wy, inst = your world position.
function ns.AddClue(map, npc, guid, s, err, checked, still, wx, wy, inst)
    if not (checked and still and wx and s.p) or err >= 100 then return end
    local lo, hi
    if err <= 10 then
        lo, hi = 0, 10
    elseif err <= 28 then
        lo, hi = 10, 28
    else
        lo, hi = 28, err   -- err = nameplate range here
        if hi <= lo + 2 then return end
    end
    local last = lastClue[guid]
    if last and last.hi == hi and (last.X - wx) ^ 2 + (last.Y - wy) ^ 2 < MOVE * MOVE then return end
    lastClue[guid] = { X = wx, Y = wy, hi = hi }

    local pts = ns.DB.points[map] and ns.DB.points[map][npc]
    local p = pts and pts[s.p]
    if not p or (p.inst and p.inst ~= inst) then return end
    p.c = p.c or {}
    p.c[#p.c + 1] = { X = math.floor(wx * 10 + 0.5) / 10, Y = math.floor(wy * 10 + 0.5) / 10, lo = lo, hi = hi }
    while #p.c > MAX_CLUES do table.remove(p.c, 1) end
    local before = ns.PointAcc(p)
    ns.SolvePoint(map, p)
    if ns.PointAcc(p) ~= before then ns.Changed() end
end

-- Merging two points (Survey.lua TryMerge): q's clues join p's.
function ns.MergeClues(map, p, q)
    if not q.c then return end
    p.c = p.c or {}
    for _, c in ipairs(q.c) do p.c[#p.c + 1] = c end
    while #p.c > MAX_CLUES do table.remove(p.c, 1) end
    ns.SolvePoint(map, p)
end

-- Accuracy summary for a zone (or one mob in it): { n, median, best, within5 }.
function ns.AccuracyStats(map, onlyNpc)
    local list = {}
    for npc, pts in pairs(ns.DB.points[map] or {}) do
        if not onlyNpc or npc == onlyNpc then
            for _, p in pairs(pts) do list[#list + 1] = ns.PointAcc(p) end
        end
    end
    if #list == 0 then return nil end
    table.sort(list)
    local within5 = 0
    for _, a in ipairs(list) do if a <= 5 then within5 = within5 + 1 end end
    return { n = #list, median = list[math.floor((#list + 1) / 2)], best = list[1], within5 = within5 }
end
