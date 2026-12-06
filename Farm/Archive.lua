-- Farming archives: named snapshots of the recorded farm data, kept in P13TweaksDB.farmArchives (the farm
-- data itself is P13TweaksDB.farm; both in WTF\Account\<account>\SavedVariables\P13Tweaks.lua).
--
-- An archive holds a full copy of the data (DATA_KEYS); settings (map options, ignore list, kill
-- goal, tracker position...) are not part of it. P13TweaksDB.farmArchives[i] =
--   { name, t = time saved, ver = game version, auto = true for automatic ones,
--     sum = { zones, mobs, sightings, kills }, data = { zones, cells, points, kills, ... } }
--
-- Save     copies the current data into a new archive.
-- Restore  replaces the current data with a copy of the archive (the archive itself is kept).
-- Merge    adds the archive's data to the current data: mobs are matched by GUID, so the same mob in
--          both counts once (the closer of its two positions is kept); kills likewise (a looted
--          record wins over an unlooted one); visited squares are combined; spawn points are then
--          rebuilt from all sightings. Mobs on the ignore list are left out.
-- Before every restore, merge, reset and ignore, the current data is saved as an automatic archive
-- ("Auto: before ..."); only the newest MAX_AUTO automatic ones are kept, hand-made ones are never
-- removed except by Delete.

local _, ns = ...

local DATA_KEYS = { "zones", "total", "cells", "points", "recent", "kills", "itemLinks", "nextPoint", "pointsVer", "since",
    "respawns", "watches" }
local MAX_AUTO = 5

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end

local function Summary(d)
    local s = { zones = 0, mobs = 0, sightings = 0, kills = 0 }
    for _, z in pairs(d.zones or {}) do
        s.zones = s.zones + 1
        for _, m in pairs(z.mobs or {}) do
            s.mobs = s.mobs + 1
            s.sightings = s.sightings + (m.count or 0)
        end
    end
    for _, r in ipairs(d.kills or {}) do
        if r.dead or r.looted then s.kills = s.kills + 1 end
    end
    return s
end

function ns.Archives() return P13TweaksDB and P13TweaksDB.farmArchives end

-- Saves the current data. keep = an archive that must not be pruned (the one being restored/merged).
function ns.ArchiveSave(name, auto, keep)
    local list = ns.Archives()
    local data = {}
    for _, k in ipairs(DATA_KEYS) do data[k] = Copy(ns.DB[k]) end
    local a = { name = name, t = time(), ver = ns.GameVersion(), auto = auto or nil, sum = Summary(data), data = data }
    table.insert(list, a)
    if auto then
        local autos = 0
        for _, x in ipairs(list) do if x.auto then autos = autos + 1 end end
        local i = 1
        while autos > MAX_AUTO and i <= #list do
            local x = list[i]
            if x.auto and x ~= a and x ~= keep then
                table.remove(list, i)
                autos = autos - 1
            else
                i = i + 1
            end
        end
    end
    return a
end

-- Called by Core.lua before anything that removes data.
function ns.AutoArchive(what, keep)
    if ns.Archives() and ns.DB then ns.ArchiveSave("Auto: before " .. what, true, keep) end
end

local function Reinit()
    local DB = ns.DB
    DB.zones = DB.zones or {}
    DB.total = DB.total or 0
    DB.kills = DB.kills or {}
    DB.itemLinks = DB.itemLinks or {}
    ns.SurveyInit()
    ns.LootInit()
    ns.Changed()
end

function ns.ArchiveRestore(a)
    ns.AutoArchive("restoring \"" .. a.name .. "\"", a)
    for _, k in ipairs(DATA_KEYS) do ns.DB[k] = Copy(a.data[k]) end
    Reinit()
end

local SPAWN_POS = { "x", "y", "wx", "wy", "inst", "err", "near" }

-- Returns how many sightings and kills were new.
function ns.ArchiveMerge(a)
    ns.AutoArchive("merging \"" .. a.name .. "\"", a)
    local DB, src = ns.DB, a.data
    local ignore = DB.ignore or {}
    local added = { sightings = 0, kills = 0 }
    DB.zones = DB.zones or {}
    DB.total = DB.total or 0

    for map, z in pairs(src.zones or {}) do
        local dz = DB.zones[map]
        if not dz then
            dz = { name = z.name, count = 0, mobs = {} }
            DB.zones[map] = dz
        end
        for npc, m in pairs(z.mobs or {}) do
            if not ignore[npc] then
                local dm = dz.mobs[npc]
                if not dm then
                    dm = { count = 0, spawns = {} }
                    dz.mobs[npc] = dm
                end
                for _, f in ipairs({ "name", "ctype", "class", "hostile" }) do
                    if dm[f] == nil then dm[f] = m[f] end
                end
                if m.minLvl then
                    dm.minLvl = math.min(dm.minLvl or m.minLvl, m.minLvl)
                    dm.maxLvl = math.max(dm.maxLvl or m.maxLvl, m.maxLvl)
                end
                for guid, s in pairs(m.spawns or {}) do
                    local ds = dm.spawns[guid]
                    if not ds then
                        dm.spawns[guid] = Copy(s)
                        dm.count = dm.count + 1
                        dz.count = dz.count + 1
                        DB.total = DB.total + 1
                        added.sightings = added.sightings + 1
                    else
                        if (s.err or 45) < (ds.err or 45) then
                            for _, f in ipairs(SPAWN_POS) do ds[f] = s[f] end
                        end
                        ds.t = math.min(ds.t or s.t or 0, s.t or ds.t or 0)
                        ds.last = math.max(ds.last or 0, s.last or 0)
                        ds.lvl = ds.lvl or s.lvl
                        ds.ver = ds.ver or s.ver
                    end
                end
            end
        end
    end

    DB.kills = DB.kills or {}
    local have = {}
    for _, r in ipairs(DB.kills) do have[r.guid] = r end
    for _, r in ipairs(src.kills or {}) do
        if not ignore[r.npc] then
            local h = have[r.guid]
            if not h then
                local c = Copy(r)
                DB.kills[#DB.kills + 1] = c
                have[r.guid] = c
                added.kills = added.kills + 1
            elseif not (h.looted or h.empty) and (r.looted or r.empty) then
                for k, v in pairs(Copy(r)) do h[k] = v end
            end
        end
    end

    DB.cells = DB.cells or {}
    for map, cells in pairs(src.cells or {}) do
        local dc = DB.cells[map] or {}
        DB.cells[map] = dc
        for k, c in pairs(cells) do
            local d = dc[k]
            if not d then
                dc[k] = Copy(c)
            else
                d.v = math.max(d.v or 1, c.v or 1)
                d.last = math.max(d.last or 0, c.last or 0)
                d.visitT = math.max(d.visitT or 0, c.visitT or 0)
                d.secs = math.max(d.secs or 0, c.secs or 0)
                if c.lastDisc then d.lastDisc = math.max(d.lastDisc or 0, c.lastDisc) end
                d.done = d.done or c.done
            end
        end
    end

    DB.itemLinks = DB.itemLinks or {}
    for id, link in pairs(src.itemLinks or {}) do DB.itemLinks[id] = DB.itemLinks[id] or link end

    -- respawn times: both lists together, each respawn (by the GUID of the mob that appeared) once
    DB.respawns = DB.respawns or {}
    for npc, list in pairs(src.respawns or {}) do
        if not ignore[npc] then
            local d = DB.respawns[npc] or {}
            DB.respawns[npc] = d
            local seen = {}
            for _, v in ipairs(d) do if type(v) == "table" and v.g then seen[v.g] = true end end
            for _, v in ipairs(list) do
                if not (type(v) == "table" and v.g and seen[v.g]) then d[#d + 1] = Copy(v) end
            end
        end
    end

    DB.pointsVer = nil   -- spawn points are rebuilt from the merged sightings
    Reinit()
    return added
end

function ns.ArchiveDelete(a)
    local list = ns.Archives()
    for i, x in ipairs(list) do
        if x == a then
            table.remove(list, i)
            return
        end
    end
end

-- (Core.lua has already moved archives saved by older versions, global OxFarmArchives, in here.)
function ns.ArchiveInit()
    P13TweaksDB.farmArchives = P13TweaksDB.farmArchives or {}
end
