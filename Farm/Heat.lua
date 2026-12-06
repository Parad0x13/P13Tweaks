-- Farming heatmap: where one kind of mob is most likely to be found right now, from the data so far.
-- Click the "Next:" line in the guide tracker to show it for that mob (click again to hide it).
-- Drawn as soft spots on the world map (by Map.lua, via ns.HeatPoints) and on the minimap (here).
--
-- Each spawn point of the mob gets a weight:
--   confidence     confirmed 1.0, likely 0.7, candidate 0.4
--   history        +25% for each extra mob seen there (up to 8): spots that keep producing mobs
--   right now      if its last mob was killed and the mob's respawn time is known (Witness.lua):
--                  x0.25 until it should be back, x1.3 once it is due; otherwise x0.25 if killed less
--                  than Survey's REVISIT ago, x1.3 if its last mob was seen alive in the last minute
--   witnessed      x1.1 if a spawn was seen happening at the point
-- then scaled so the best spot is 1. Spot size = the point's position error (+5 yd roaming), at
-- least 30 yd. Colour: yellow (low) to red (high), as in P13Tweaks FarmHeat.lua (Media/Blob.tga is its
-- soft-spot texture).
--
-- Minimap projection as in P13Tweaks FarmHeat.lua: world X = north, Y = west; minimap widths in yards
-- per zoom level are the standard values. Indoors is taken from IsIndoors() (P13Tweaks uses a more
-- exact zoom trick; fine outdoors, where farming happens).

local _, ns = ...

ns.BLOB = "Interface\\AddOns\\P13Tweaks\\Media\\Blob.tga"
local CONF_W = { confirmed = 1, likely = 0.7, candidate = 0.4 }
local MIN_YD = 30
local WANDER = 5
local MINI_SIZE = {
    outdoor = { [0] = 466 + 2 / 3, 400, 333 + 1 / 3, 266 + 2 / 3, 200, 133 + 1 / 3 },
    indoor = { [0] = 300, 240, 180, 120, 80, 50 },
}
local EDGE = 0.97
local MIN_MINI_PX = 6

-- ns.heat = { map, npcs = { [npcID] = weight }, label = what it shows, npc = the mob (one-mob heatmap),
-- item = itemID (item heatmap: every mob in the zone that dropped it, weighted by its drop rate) }
ns.heat, ns.heatKey = nil, nil

function ns.ToggleHeat(map, npc)
    local key = map .. ":" .. npc
    if ns.heatKey == key then
        ns.heat, ns.heatKey = nil, nil
    else
        local zone = ns.DB.zones[map]
        local m = zone and zone.mobs[npc]
        ns.heat = { map = map, npcs = { [npc] = 1 }, npc = npc, label = (m and m.name) or ns.NpcName(npc) }
        ns.heatKey = key
    end
    ns.Changed()
end

-- Heatmap of every mob that drops an item: npcs = { [npcID] = its drop rate of the item }.
function ns.ToggleItemHeat(map, itemID, npcs, label)
    local key = map .. ":item:" .. itemID
    if ns.heatKey == key then
        ns.heat, ns.heatKey = nil, nil
    else
        ns.heat = { map = map, npcs = npcs, item = itemID, label = label }
        ns.heatKey = key
    end
    ns.Changed()
end

function ns.HeatColor(w)
    return 1, 0.95 - 0.9 * w, 0.1 * (1 - w), 0.3 + 0.45 * w
end

-- { { x, y (map %), wx, wy, inst, yd = spot size in yards, w = 0..1 }, ... } for the shown mob, or nil.
-- Wealth heatmap (P13TweaksDB.farm.wealthHeat, Options page): every CONFIRMED spawn location of the map, weighted
-- by the gold per hour it can produce = its mob's value per kill (Wealth.lua; + skinning/gathering when
-- included) * 3600 / its respawn time (witnessed, else WEALTH_RESPAWN). Locations whose mob has no value
-- yet (never looted) are left out. Spots are wide (WEALTH_YD+) so neighbouring locations blend into areas.
local WEALTH_RESPAWN, WEALTH_YD = 300, 50

local function WealthPoints(map)
    local DB = ns.DB
    local list, maxW = {}, 0
    for npc, pts in pairs(DB.points[map] or {}) do
        local v = ns.MobValue and ns.MobValue(npc)
        if v then
            local value = v.mean + ((DB.wealthExtra and v.extra) or 0)
            local est = ns.RespawnEstimate and ns.RespawnEstimate(npc)
            local perHour = value * 3600 / (est and est.median or WEALTH_RESPAWN)
            for _, p in pairs(pts) do
                if ns.Confidence(p) == "confirmed" and perHour > 0 then
                    list[#list + 1] = { x = p.x, y = p.y, wx = p.wx, wy = p.wy, inst = p.inst,
                        yd = math.max(WEALTH_YD, 2 * (ns.PointAcc(p) + WANDER)), w = perHour }
                    if perHour > maxW then maxW = perHour end
                end
            end
        end
    end
    for _, e in ipairs(list) do e.w = maxW > 0 and e.w / maxW or 0 end
    return list
end

-- What to draw as a heatmap on a map: the clicked mob's heatmap (ns.heat) if it is for this map, else
-- the wealth heatmap when it is switched on, else nil.
function ns.HeatPoints(map)
    local DB = ns.DB
    if not DB then return nil end
    if ns.heat and (not map or ns.heat.map == map) then return ns.MobHeatPoints() end
    if DB.wealthHeat and map then return WealthPoints(map) end
    return nil
end

function ns.MobHeatPoints()
    local h = ns.heat
    local DB = ns.DB
    if not (h and DB) then return nil end
    local zone = DB.zones[h.map]
    local now = time()
    local list, maxW = {}, 0
    for npc, mult in pairs(h.npcs or {}) do
    local mob = zone and zone.mobs[npc]
    local pts = DB.points[h.map] and DB.points[h.map][npc]
    for _, p in pairs(mob and pts or {}) do
        local w = CONF_W[ns.Confidence(p)] * (1 + 0.25 * math.min(#p.gl - 1, 8)) * mult
        local lastG = p.gl[#p.gl]
        local kr = ns.KillOf and ns.KillOf(lastG)
        local s = mob.spawns[lastG]
        local eta = ns.PointEta(npc, p)   -- from witnessed respawn times (Witness.lua)
        if eta then
            -- killed: not back yet (faded), or due again (hot)
            w = w * (eta > 0 and 0.25 or 1.3)
        elseif kr and kr.dead and now - kr.dead < ns.REVISIT then
            w = w * 0.25
        elseif s and now - (s.last or 0) < 60 then
            w = w * 1.3
        end
        if p.witness then w = w * 1.1 end   -- a spawn was seen happening here
        list[#list + 1] = { x = p.x, y = p.y, wx = p.wx, wy = p.wy, inst = p.inst,
            yd = math.max(MIN_YD, 2 * (ns.PointAcc(p) + WANDER)), w = w }
        if w > maxW then maxW = w end
    end
    end
    if #list == 0 then return nil end
    for _, e in ipairs(list) do e.w = maxW > 0 and e.w / maxW or 0 end
    return list
end

-- Yards across a map's width (map x runs west to east = world Y), cached.
local yardsCache = {}
function ns.MapYardsAcross(map)
    local v = yardsCache[map]
    if v == nil then
        v = false
        if C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local ok1, i1, a = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(0, 0.5))
            local ok2, i2, b = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(1, 0.5))
            if ok1 and ok2 and a and b and i1 == i2 then
                local _, ay = a:GetXY()
                local _, by = b:GetXY()
                v = math.abs(ay - by)
                if v <= 0 then v = false end
            end
        end
        yardsCache[map] = v
    end
    return v or nil
end

------------------------------------------------------------------------------------------------------
-- Minimap

local miniLayer, pool, used = nil, {}, 0
local lastSig

local function HideMini()
    for i = 1, used do pool[i]:Hide() end
    used = 0
end

local function UpdateMini()
    local list = Minimap:IsVisible() and ns.HeatPoints(C_Map.GetBestMapForUnit("player"))
    local X, Y, _, inst = UnitPosition("player")
    if not list or not X or (issecretvalue and (issecretvalue(X) or issecretvalue(Y))) then
        if used > 0 then HideMini() end
        lastSig = nil
        return
    end
    local rotating = GetCVar("rotateMinimap") == "1"
    local facing = 0
    if rotating then
        facing = GetPlayerFacing and GetPlayerFacing() or 0
        if issecretvalue and issecretvalue(facing) then facing = 0 end
    end
    local zoom = Minimap:GetZoom() or 0
    local sizes = IsIndoors() and MINI_SIZE.indoor or MINI_SIZE.outdoor
    local diameter = sizes[zoom] or sizes[#sizes]
    local halfPx = Minimap:GetWidth() / 2
    local sig = ("%.1f:%.1f:%.3f:%d:%.1f:%d:%s:%s:%s"):format(X, Y, facing, zoom, halfPx, ns.Version(),
        tostring(ns.heatKey), tostring(ns.DB.wealthHeat), tostring(ns.DB.wealthExtra))
    if sig == lastSig then return end
    lastSig = sig

    local k = halfPx / (diameter / 2)   -- px per yard
    local R = halfPx * EDGE
    local cosF, sinF = math.cos(facing), math.sin(facing)
    local n = 0
    for _, e in ipairs(list) do
        if e.wx and e.inst == inst then
            local x, y = -(e.wy - Y), e.wx - X   -- east right, north up
            if rotating then x, y = x * cosF + y * sinF, -x * sinF + y * cosF end
            x, y = x * k, y * k
            local dist = math.sqrt(x * x + y * y)
            local size = math.min(math.max(e.yd * k, MIN_MINI_PX), 2 * (R - dist))   -- kept inside the round edge
            if size >= MIN_MINI_PX * 0.5 then
                n = n + 1
                local t = pool[n]
                if not t then
                    t = miniLayer:CreateTexture(nil, "OVERLAY")
                    t:SetTexture(ns.BLOB)
                    pool[n] = t
                end
                t:SetSize(size, size)
                t:ClearAllPoints()
                t:SetPoint("CENTER", miniLayer, "CENTER", x, y)
                t:SetVertexColor(ns.HeatColor(e.w))
                t:Show()
            end
        end
    end
    for i = n + 1, used do pool[i]:Hide() end
    used = n
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    if not Minimap then return end
    miniLayer = CreateFrame("Frame", nil, Minimap)
    miniLayer:SetAllPoints(Minimap)
    miniLayer:SetFrameLevel(Minimap:GetFrameLevel() + 2)
    local acc = 0
    miniLayer:SetScript("OnUpdate", function(_, dt)
        acc = acc + dt
        if acc >= 0.1 then
            acc = 0
            UpdateMini()
        end
    end)
end)
