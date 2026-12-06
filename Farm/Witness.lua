-- Farming witnessed spawns and respawn timers.
--
-- (Forever scrambles creature GUIDs: unlike retail/classic, their last part does not encode the spawn
-- time - tested on 447 sightings, 2026-12-01 - so spawns can only be seen happening.)
--
-- A mob "appeared" rather than you walking up to it when: its nameplate just showed up (new GUID),
-- it is within err yards of you (CheckInteractDistance: 10 or 28, out of combat only), and for the
-- last WINDOW seconds you have stayed within (nameplate range - err - MARGIN) yards of where you are
-- now, with enemy nameplates on and no loading screen. Then that spot was inside your nameplate range
-- the whole time, so a mob already standing there would have had a nameplate before. Its first-seen
-- time is its spawn time (to about a second).
--
-- A witnessed appearance at a known spawn point whose previous mob is gone is a witnessed respawn.
-- If you saw that previous mob die (r.deadSeen, Loot.lua), the gap is a respawn time:
-- P13TweaksDB.farm.respawns[npcID] = { { s = seconds, g = GUID of the mob that appeared }, ... } (newest RESPAWN_KEEP). Appearances at a new point are
-- only marked on the sighting (s.spawnSeen): they may be patrols walking in.
--
-- Position history: UnitPosition every 0.5 s, the last 30 samples.

local _, ns = ...

local WINDOW = 10
local MARGIN = 3
local SAMPLE = 0.5
local KEEP = 30
local MAX_GAP = 2           -- a longer gap between samples = loading screen: history restarts
local RESPAWN_KEEP = 50
local MIN_RESPAWN, MAX_RESPAWN = 10, 3 * 3600

local hist = {}

local function Secret(...)
    if not issecretvalue then return false end
    for i = 1, select("#", ...) do
        if issecretvalue((select(i, ...))) then return true end
    end
    return false
end

local function Here()
    local X, Y, _, inst = UnitPosition("player")
    if not X or Secret(X, Y, inst) then return nil end
    return X, Y, inst
end

local sampler = CreateFrame("Frame")
local acc = 0
sampler:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < SAMPLE then return end
    acc = 0
    local X, Y, inst = Here()
    local now = GetTime()
    local last = hist[#hist]
    if not X or (last and now - last.t > MAX_GAP) then hist = {} end
    if X then
        hist[#hist + 1] = { t = now, X = X, Y = Y, inst = inst, plates = GetCVar("nameplateShowEnemies") == "1" }
        if #hist > KEEP then table.remove(hist, 1) end
    end
end)

function ns.NameplateRange()
    return tonumber(GetCVar("nameplateMaxDistance")) or 20
end

-- Could a mob that is now within err yards have been missed before? (false = it just appeared)
function ns.CanWitness(err)
    if InCombatLockdown() or not err or err > 28 then return false end
    local allow = ns.NameplateRange() - err - MARGIN
    if allow <= 0 then return false end
    local X, Y, inst = Here()
    if not X then return false end
    local now = GetTime()
    local prevT = now
    for i = #hist, 1, -1 do
        local h = hist[i]
        if prevT - h.t > MAX_GAP then return false end
        if now - h.t > WINDOW then return true end   -- the whole window checked
        if not h.plates or h.inst ~= inst then return false end
        if (h.X - X) ^ 2 + (h.Y - Y) ^ 2 > allow * allow then return false end
        prevT = h.t
    end
    return false   -- not enough history yet
end

local function Clock(secs)
    secs = math.floor(secs + 0.5)
    return ("%d:%02d"):format(math.floor(secs / 60), secs % 60)
end
ns.Clock = Clock

-- Called by Core.lua for a new mob first seen on a nameplate when CanWitness said yes.
function ns.WitnessSpawn(map, npc, guid, s, mob, isNewPoint)
    local DB = ns.DB
    s.spawnSeen = true
    if isNewPoint then return end
    local pts = DB.points[map] and DB.points[map][npc]
    local p = pts and s.p and pts[s.p]
    if not p then return end
    local prevG = p.gl[#p.gl - 1]
    if not prevG or prevG == guid then return end
    p.witness = (p.witness or 0) + 1
    p.lastSpawn = s.t
    -- when did the previous mob die? your kill (seen dying), or a death Watch mode saw (any killer)
    local kr = ns.KillOf(prevG)
    local died = (kr and kr.dead and kr.deadSeen and kr.dead) or (ns.SeenDeath and ns.SeenDeath(prevG))
    if died and s.t > died then
        local secs = s.t - died
        if secs >= MIN_RESPAWN and secs <= MAX_RESPAWN then
            DB.respawns = DB.respawns or {}
            local list = DB.respawns[npc] or {}
            DB.respawns[npc] = list
            list[#list + 1] = { s = secs, g = guid }   -- g: the mob that appeared (merges skip duplicates)
            if #list > RESPAWN_KEEP then table.remove(list, 1) end
            if DB.announce then
                print(("|cff33ff99P13Tweaks|r: respawn seen: %s came back after %s"):format(mob.name or npc, Clock(secs)))
            end
        end
    end
    ns.Changed()
end

-- { median, lo, hi, n } in seconds from the witnessed respawns of this mob, or nil.
function ns.RespawnEstimate(npc)
    local list = ns.DB and ns.DB.respawns and ns.DB.respawns[npc]
    if not list or #list == 0 then return nil end
    local s = {}
    for i, v in ipairs(list) do s[i] = type(v) == "table" and v.s or v end
    table.sort(s)
    local n = #s
    local median = n % 2 == 1 and s[(n + 1) / 2] or (s[n / 2] + s[n / 2 + 1]) / 2
    return { median = median, lo = s[1], hi = s[n], n = n }
end

-- Seconds until this spawn point's mob should be back (negative = due), or nil when unknown:
-- needs the point's last mob to have been killed and a respawn estimate for the mob.
function ns.PointEta(npc, p)
    local kr = ns.KillOf(p.gl[#p.gl])
    if not (kr and kr.dead) then return nil end
    local est = ns.RespawnEstimate(npc)
    if not est then return nil end
    return kr.dead + est.median - time()
end
