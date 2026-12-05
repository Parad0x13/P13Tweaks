-- Rotation finder (/p13 > Rotation tab, /p13 rotation): for a class and level, the order of button presses that kills
-- a same-level mob fastest with that class's TRAINER spells (no talents), and how long it takes.
--
-- Spell numbers: Features/RotationData.lua, generated from the Forever client's own spell tables
-- (tools/gen_rotation_data.py). Mob health: not in the client or QuestieDB (its health fields are empty), so it is
-- learned as you play: every normal hostile mob you target, mouse over or see a nameplate for is saved with its level
-- and real max health (P13TweaksDB.mobHP, all characters). The panel uses the median for the level.
--
-- What it assumes (shown in the panel): average hits (no crits, misses, glancing blows), no mob armour, your own
-- weapons (many abilities can't be used without one), your base stats only for your own class at your own level
-- (otherwise no attack power), rage only from hits you land, highest rank of each spell. Server-side formulas
-- (paladin seals/Judgement, Execute's extra rage) and pets aren't counted.
local ADDON_NAME, ns = ...

local CLASSES = { { 1, "Warrior" }, { 2, "Paladin" }, { 3, "Hunter" }, { 4, "Rogue" }, { 5, "Priest" },
    { 7, "Shaman" }, { 8, "Mage" }, { 9, "Warlock" }, { 11, "Druid" } }
local CLASS_NAME = {}
for _, c in ipairs(CLASSES) do CLASS_NAME[c[1]] = c[2] end
local BATTLE_STANCE = 65536
local ENERGY_PER_SEC = 10
local BEAM, DEPTH = 40, 60

local band = bit and bit.band or function(a, b)
    local r, k = 0, 1
    while a > 0 and b > 0 do
        if a % 2 == 1 and b % 2 == 1 then r = r + k end
        a, b, k = math.floor(a / 2), math.floor(b / 2), k * 2
    end
    return r
end

---------------------------------------------------------------------------
-- Solver (pure: no WoW API, so it can be tested outside the game)
---------------------------------------------------------------------------

-- Per hit / per tick amount at character level L ("pl" grows the numbers until the rank's top level).
local function Scaled(r, base, pl, L)
    base = base or 0
    if pl and r.ml and r.ml > r.l then base = base + pl * (math.min(L, r.ml) - r.l) end
    return base
end

-- The trainer spells a class can press at level L: highest rank of each, with what this character can use.
local function PickSpells(classID, L, gear)
    local best = {}
    for _, r in ipairs(ns.RotationData[classID] or {}) do
        local ok = r.l <= L and not r.proc and not r.auto
        if ok and r.fin and classID ~= 4 then ok = false end              -- needs a dodge etc. (Overpower)
        if ok and r.bh and not r.op then ok = false end                   -- from behind: a mob fighting you faces you
        if ok and r.form then
            if classID == 1 then ok = band(r.form, BATTLE_STANCE) ~= 0    -- warriors plan in Battle Stance
            else ok = classID == 4 and r.op == 1 end                       -- rogue Stealth openers only
        end
        if ok and r.eq == "m" and not gear.main then ok = false end
        if ok and r.eq == "d" and not (gear.main and gear.main.dagger) then ok = false end
        if ok and r.eq == "r" and not gear.ranged then ok = false end
        if ok and gear.rangedOnly and r.eq ~= "r" and (r.eq or r.ns) then ok = false end  -- hunter at range
        if ok and (not best[r.n] or best[r.n].l < r.l) then best[r.n] = r end
    end
    return best
end

-- Turn a spell rank into what the solver needs (seconds, average damage).
local function Plan(r, L, P)
    local p = { r = r, name = r.n, cost = r.c or 0, ptype = r.pt or 0, gcd = (r.g or 0) / 1000,
        cast = (r.ct or 0) / 1000, chan = (r.ch or 0) / 1000, cd = (r.cd or 0) / 1000,
        cdKey = r.cat and ("c" .. r.cat) or r.n, ns = r.ns, op = r.op, ex = r.ex, fin = r.fin, direct = 0, perCP = 0,
        gainCP = 0, gainRage = 0 }
    if r.cpct and P.baseMana then p.cost = math.floor(P.baseMana * r.cpct / 100) end
    local wAdd, wPct, wNorm, weapon = 0, 1, false, false
    for _, fx in ipairs(r.fx or {}) do
        local k = fx[1]
        if k == "d" then
            p.direct = p.direct + Scaled(r, fx.b, fx.pl, L) + (fx.apc or 0) * P.ap
            p.perCP = p.perCP + (fx.pr or 0)
        elseif k == "w" then weapon = true; wAdd = wAdd + (fx.add or 0); wNorm = wNorm or fx.norm == 1
        elseif k == "wp" then weapon = true; wPct = wPct * (fx.pct or 100) / 100
        elseif k == "dot" or k == "tick" then
            p[k] = { amt = Scaled(r, fx.t, fx.pl, L), n = fx.n or 1, every = (fx.p or 3000) / 1000 }
        elseif k == "cp" then p.gainCP = p.gainCP + (fx.n or 1)
        elseif k == "rage" then p.gainRage = p.gainRage + (fx.n or 0)
        end
    end
    if weapon then
        local w = (r.eq == "r") and P.rangedHit or P.mainHit
        local hit = wNorm and w.norm or w.plain
        p.direct = p.direct + (hit + wAdd) * wPct
    end
    return p
end

local function Copy(s)
    local c = {}
    for k, v in pairs(s) do c[k] = v end
    c.cd, c.dot, c.ev, c.seq = {}, {}, {}, {}
    for k, v in pairs(s.cd) do c.cd[k] = v end
    for k, v in pairs(s.dot) do c.dot[k] = v end
    for i, v in ipairs(s.ev) do c.ev[i] = v end
    for i, v in ipairs(s.seq) do c.seq[i] = v end
    return c
end

local function AddEvent(s, time, dmg)
    s.ev[#s.ev + 1] = { time, dmg }
    s.sum = s.sum + dmg
end

-- Move the clock to `to`: energy ticks up, auto attacks land (a queued next-swing ability replaces one swing).
local function AdvanceTo(s, P, to)
    if to < s.t then return end   -- (to == s.t still lets a swing that is due right now land)
    if P.ptype == 3 then s.res = math.min(100, s.res + ENERGY_PER_SEC * (to - s.t)) end
    if P.swing then
        while s.swing <= to do
            local q = s.ns
            if q and (q.ptype == 0 and (not s.mana or s.mana >= q.cost) or q.ptype ~= 0 and s.res >= q.cost) then
                if q.ptype == 0 then s.manaUsed = s.manaUsed + q.cost; if s.mana then s.mana = s.mana - q.cost end
                else s.res = s.res - q.cost end
                AddEvent(s, s.swing, q.direct)
            else
                AddEvent(s, s.swing, P.white)
                if P.ptype == 1 then s.res = math.min(100, s.res + P.ragePerHit) end
            end
            s.ns = nil
            s.swing = s.swing + P.swing
        end
    end
    s.t = to
end

local function Landed(s, t)
    local n = 0
    for _, e in ipairs(s.ev) do if e[1] <= t then n = n + e[2] end end
    return n
end

local function CanPay(s, p)
    if p.ptype == 0 then return not s.mana or s.mana >= p.cost end
    return s.res >= p.cost
end

-- Press p as soon as it can be pressed from state s; returns the new state (or nil if it can't be pressed).
local function Press(s, p, P)
    if p.op and #s.seq > 0 then return nil end
    if p.ns and s.ns then return nil end
    if p.fin and s.cp == 0 then return nil end
    local c = Copy(s)
    AdvanceTo(c, P, math.max(c.t, c.cd[p.cdKey] or 0))
    if p.dot and (c.dot[p.name] or 0) > c.t then return nil end
    if not CanPay(c, p) and not p.ns then
        if p.ptype == 3 then
            AdvanceTo(c, P, c.t + (p.cost - c.res) / ENERGY_PER_SEC)
        elseif p.ptype == 1 and P.swing and P.ragePerHit > 0 then
            for _ = 1, 30 do
                if c.res >= p.cost then break end
                AdvanceTo(c, P, c.swing)
            end
        end
        if not CanPay(c, p) then return nil end
    end
    if p.ex and Landed(c, c.t) < 0.8 * P.hp then return nil end
    local start = c.t
    local entry = { t = start, name = p.name, rank = p.r, dmg = p.direct }
    c.seq[#c.seq + 1] = entry
    if p.ns then           -- Heroic Strike, Raptor Strike: replaces the next auto attack, paid when it lands
        c.ns = p
        entry.swing = true
        return c
    end
    if p.ptype == 0 then
        c.manaUsed = c.manaUsed + p.cost
        if c.mana then c.mana = c.mana - p.cost end
    else
        c.res = c.res - p.cost
    end
    local busy = math.max(p.cast, p.chan)
    local landAt = start + p.cast
    local direct = p.direct
    if p.fin then direct = direct + p.perCP * c.cp end
    if direct > 0 then AddEvent(c, landAt, direct) end
    if p.tick then
        for k = 1, p.tick.n do AddEvent(c, start + k * p.tick.every, p.tick.amt) end
    end
    if p.dot then
        local n = p.dot.n + (p.fin and c.cp or 0)    -- Rupture: one more tick per combo point
        for k = 1, n do AddEvent(c, landAt + k * p.dot.every, p.dot.amt) end
        c.dot[p.name] = landAt + n * p.dot.every
    end
    entry.dmg = direct + (p.tick and p.tick.amt * p.tick.n or 0)
        + (p.dot and p.dot.amt * (p.dot.n + (p.fin and c.cp or 0)) or 0)
    if p.fin then entry.cp = c.cp; c.cp = 0 end
    c.cp = math.min(5, c.cp + p.gainCP)
    if p.gainRage > 0 then c.res = math.min(100, c.res + p.gainRage) end
    if p.cd > 0 then c.cd[p.cdKey] = start + p.cd end
    if busy > 0 and P.swing and c.swing < start + busy then c.swing = start + busy end  -- no swings while casting
    AdvanceTo(c, P, start + math.max(busy, p.gcd))
    return c
end

-- Let one auto attack land (lets rage build, or a queued Heroic Strike go off).
local function WaitSwing(s, P)
    if not P.swing then return nil end
    local c = Copy(s)
    AdvanceTo(c, P, c.swing)
    return c
end

-- When the mob dies if you stop pressing buttons now (auto attacks keep going).
local function Finish(s, P)
    local ev, sum = {}, 0
    for i, e in ipairs(s.ev) do ev[i] = e; sum = sum + e[2] end
    if P.swing then
        local t, q, rage, n = s.swing, s.ns, s.res, 0
        local last = 0
        for _, e in ipairs(ev) do if e[1] > last then last = e[1] end end
        while (sum < P.hp or t <= last) and n < 2000 do
            local dmg = P.white
            if q and (q.ptype ~= 0 and rage >= q.cost or q.ptype == 0) then dmg = q.direct end
            q = nil
            ev[#ev + 1] = { t, dmg }
            sum = sum + dmg
            t, n = t + P.swing, n + 1
        end
    end
    if sum < P.hp then return math.huge end
    table.sort(ev, function(a, b) return a[1] < b[1] end)
    local got = 0
    for _, e in ipairs(ev) do
        got = got + e[2]
        if got >= P.hp then return e[1] end
    end
    return math.huge
end

-- opts: hp, ap, rap, mana (nil = not checked), baseMana, main/ranged = { lo, hi, speed, dagger, twoHand, name }
function ns.RotationSolve(classID, L, opts)
    local gear = { main = opts.main, ranged = opts.ranged }
    if classID == 3 and opts.ranged then gear.rangedOnly = true end
    local spells = PickSpells(classID, L, gear)
    local ptype = (classID == 1) and 1 or (classID == 4) and 3 or 0
    local P = { hp = opts.hp, ap = opts.ap or 0, ptype = ptype, baseMana = opts.baseMana }
    local function Hits(w, ap, normSpeed)
        local avg = (w.lo + w.hi) / 2
        return { plain = avg + ap / 14 * w.speed, norm = avg + ap / 14 * normSpeed }
    end
    local main = opts.main or { lo = 1, hi = 2, speed = 2.0 }
    P.mainHit = Hits(main, P.ap, main.dagger and 1.7 or main.twoHand and 3.3 or 2.4)
    if opts.ranged then P.rangedHit = Hits(opts.ranged, opts.rap or 0, 2.8) end
    if gear.rangedOnly then
        P.swing, P.white = opts.ranged.speed, P.rangedHit.plain
    else
        P.swing, P.white = main.speed, P.mainHit.plain
    end
    local conv = 0.0091107836 * L * L + 3.225598133 * L + 4.2652911
    P.ragePerHit = (ptype == 1) and (7.5 * P.white / conv) or 0

    local plans = {}
    for _, r in pairs(spells) do plans[#plans + 1] = Plan(r, L, P) end
    table.sort(plans, function(a, b) return a.name < b.name end)
    -- fastest damage any single press gives: for the beam's "how close to done" estimate
    local rate = P.white / P.swing
    for _, p in ipairs(plans) do
        local d = p.direct + (p.dot and p.dot.amt * p.dot.n or 0) + (p.tick and p.tick.amt * p.tick.n or 0)
        local tm = math.max(p.gcd, p.cast, p.chan, 1)
        if d / tm > rate then rate = d / tm end
    end

    local init = { t = 0, res = (ptype == 3) and 100 or 0, cp = 0, cd = {}, dot = {}, ev = {}, seq = {}, sum = 0,
        swing = 0, mana = opts.mana, manaUsed = 0 }
    local best = { time = Finish(init, P), state = init }
    local beam = { init }
    for _ = 1, DEPTH do
        local kids = {}
        for _, s in ipairs(beam) do
            for _, p in ipairs(plans) do
                local c = Press(s, p, P)
                if c then kids[#kids + 1] = c end
            end
            local w = WaitSwing(s, P)
            if w then kids[#kids + 1] = w end
        end
        local keep = {}
        for _, c in ipairs(kids) do
            local f = Finish(c, P)
            if f < best.time or (f == best.time and #c.seq < #best.state.seq) then best = { time = f, state = c } end
            if c.t < best.time then
                c.est = c.t + math.max(0, P.hp - c.sum) / rate
                keep[#keep + 1] = c
            end
        end
        if #keep == 0 then break end
        table.sort(keep, function(a, b) return a.est < b.est end)
        beam = {}
        for i = 1, math.min(BEAM, #keep) do beam[i] = keep[i] end
    end
    -- presses that start after the mob is already dead don't count
    local seq = {}
    for _, e in ipairs(best.state.seq) do
        if e.t < best.time then seq[#seq + 1] = e end
    end
    return { time = best.time, seq = seq, manaUsed = best.state.manaUsed, plans = plans, P = P,
        autos = P.swing ~= nil }
end

ns.RotationClasses = CLASSES

if not CreateFrame then return end   -- (outside the game: only the solver above is loaded, for testing)

---------------------------------------------------------------------------
-- Mob health, learned as you play (P13TweaksDB.mobHP[level][npcID] = max health)
---------------------------------------------------------------------------

local IsSecret = issecretvalue or function() return false end

local function MobDB()
    P13TweaksDB.mobHP = P13TweaksDB.mobHP or {}
    return P13TweaksDB.mobHP
end

local function NoteMob(unit)
    if not P13TweaksDB or not ns:Get("rotationMobHP") then return end
    if not UnitExists(unit) or UnitIsPlayer(unit) or UnitPlayerControlled(unit) or not UnitCanAttack("player", unit) then return end
    if UnitClassification(unit) ~= "normal" then return end
    -- in combat the game hides other units' numbers ("secret values"); those can't be compared, so skip
    local L, hp = UnitLevel(unit), UnitHealthMax(unit)
    if not L or not hp or IsSecret(L) or IsSecret(hp) then return end
    if L < 1 or hp <= 1 then return end
    local guid = UnitGUID(unit)
    if not guid or IsSecret(guid) then return end
    local id = tonumber(guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)"))
    if not id then return end
    local db = MobDB()
    db[L] = db[L] or {}
    db[L][id] = hp
end

-- Median max health of the level-L normal mobs seen so far, and how many that is.
local function MobHP(L)
    local t = P13TweaksDB and MobDB()[L]
    if not t then return nil, 0 end
    local v = {}
    for _, hp in pairs(t) do v[#v + 1] = hp end
    if #v == 0 then return nil, 0 end
    table.sort(v)
    return v[math.floor((#v + 1) / 2)], #v
end

---------------------------------------------------------------------------
-- Your weapons and base stats
---------------------------------------------------------------------------

local GetInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant

-- slot 16 main hand, 18 ranged: damage and speed read from the item's own tooltip.
local function ReadWeapon(slot)
    local id = GetInventoryItemID("player", slot)
    if not id or not GetInstant then return nil end
    local _, _, _, equipLoc, _, classID, subID = GetInstant(id)
    if classID ~= 2 then return nil end
    if slot == 18 and not (subID == 2 or subID == 3 or subID == 18) then return nil end   -- bows, guns, crossbows
    local tip = C_TooltipInfo and C_TooltipInfo.GetInventoryItem("player", slot)
    local lo, hi, speed, name
    for i, ln in ipairs(tip and tip.lines or {}) do
        if i == 1 then name = ln.leftText end
        for _, txt in ipairs({ ln.leftText or "", ln.rightText or "" }) do
            if not lo then
                local a, b = txt:match("(%d+) %- (%d+) .*Damage")
                if a then lo, hi = tonumber(a), tonumber(b) end
            end
            local sp = not speed and txt:match("Speed (%d+[%.,]%d+)")
            if sp then speed = tonumber((sp:gsub(",", "."))) end
        end
    end
    if not (lo and hi and speed) then return nil end
    return { lo = lo, hi = hi, speed = speed, name = name or "?", dagger = subID == 15,
        twoHand = equipLoc == "INVTYPE_2HWEAPON" }
end

local MANA_CLASSES = { [2] = true, [3] = true, [5] = true, [7] = true, [8] = true, [9] = true, [11] = true }

-- Attack power from your base stats (no gear) with the classic formulas, and your mana pool. Only known for
-- your own class at your own level (the game only tells us yours).
local function MyStats(classID, L)
    local _, _, myClass = UnitClass("player")
    if classID ~= myClass or L ~= UnitLevel("player") then return nil end
    local function Base(i)   -- effective minus gear/buff bonuses (and penalties) = the bare stat
        local _, eff, pos, neg = UnitStat("player", i)
        return (eff or 0) - (pos or 0) - (neg or 0)
    end
    local str, agi = Base(1), Base(2)
    local ap
    if classID == 1 or classID == 2 then ap = L * 3 + str * 2 - 20
    elseif classID == 3 or classID == 4 then ap = L * 2 + str + agi - 20
    elseif classID == 7 then ap = L * 2 + str * 2 - 20
    elseif classID == 11 then ap = str * 2 - 20
    else ap = str - 10 end
    local rap = (classID == 3) and (L * 2 + agi * 2 - 10) or (agi - 10)
    local mana = MANA_CLASSES[classID] and UnitPowerMax("player", 0) or nil
    return { ap = math.max(0, ap), rap = math.max(0, rap), mana = (mana and mana > 0) and mana or nil }
end

---------------------------------------------------------------------------
-- The Rotation tab
---------------------------------------------------------------------------

local sel = {}        -- class, level, typed health (nil = learned)
local ui = {}
local rankNo = {}     -- spell id -> rank number
for _, list in pairs(ns.RotationData or {}) do
    local count = {}
    for _, r in ipairs(list) do
        count[r.n] = (count[r.n] or 0) + 1
        rankNo[r.id] = count[r.n]
    end
end

local function MaxLevel()
    return (GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60
end

local function ClassIndex(id)
    for i, c in ipairs(CLASSES) do if c[1] == id then return i end end
    return 1
end

local function Grey(s) return "|cff999999" .. s .. "|r" end

local function Refresh()
    if not (ui.result and ui.page and ui.page:IsVisible()) then return end
    local cls, L = sel.class, sel.level
    ui.classBtn:SetText(CLASS_NAME[cls])
    ui.level:SetText(tostring(L))
    local hp, seen = MobHP(L)
    local hpNote
    if sel.hp then
        hp, hpNote = sel.hp, "typed in"
    elseif hp then
        hpNote = ("median of %d level-%d mob%s you've seen"):format(seen, L, seen == 1 and "" or "s")
    end
    if not ui.hp:HasFocus() then ui.hp:SetText(sel.hp and tostring(sel.hp) or "") end
    if not hp then
        ui.result:SetText(("No level-%d mobs seen yet, so their health isn't known.\n\nTarget (or mouse over) a normal "
            .. "level-%d mob once, or type its health in the box above."):format(L, L))
        ui.content:SetHeight(ui.result:GetStringHeight() + 10)
        return
    end
    local stats = MyStats(cls, L)
    local main, ranged = ReadWeapon(16), ReadWeapon(18)
    local opts = { hp = hp, ap = stats and stats.ap or 0, rap = stats and stats.rap or 0, mana = stats and stats.mana,
        baseMana = stats and stats.mana, main = main, ranged = ranged }
    local res = ns.RotationSolve(cls, L, opts)

    local out = {}
    out[#out + 1] = ("Level %d %s vs a level-%d mob with |cffffffff%d|r health %s"):format(L, CLASS_NAME[cls], L, hp, Grey("(" .. hpNote .. ")"))
    if res.time == math.huge then
        out[#out + 1] = "\nCan't kill it with these spells (out of mana, or nothing that does damage)."
    else
        local mana = (res.manaUsed > 0) and ((" · %d mana"):format(res.manaUsed)
            .. (opts.mana and Grey((" of %d"):format(opts.mana)) or "")) or ""
        out[#out + 1] = ("|cff33ff99Dies in %.1f s|r%s\n"):format(res.time, mana)
        for i, e in ipairs(res.seq) do
            local what = e.name .. Grey((" (rank %d)"):format(rankNo[e.rank.id] or 1))
            if e.swing then what = what .. Grey(" - on your next swing") end
            if e.cp then what = what .. Grey((" - %d combo point%s"):format(e.cp, e.cp == 1 and "" or "s")) end
            out[#out + 1] = ("%2d.  %s  %s  %s"):format(i, Grey(("%5.1f s"):format(e.t)), what,
                Grey(("~%d"):format(math.floor(e.dmg + 0.5))))
        end
        if #res.seq == 0 then out[#out + 1] = "Just auto attack: no spell kills it faster." end
        if res.autos then out[#out + 1] = Grey("Keep auto attacking all the way through.") end
    end

    local notes = {}
    local w = res.P.swing and (cls == 3 and ranged and ranged or main)
    notes[#notes + 1] = w and ("Weapon: %s (%d-%d, speed %.2f)."):format(w.name, w.lo, w.hi, w.speed)
        or "No weapon: fists (1-2, speed 2.00); abilities that need a weapon are left out."
    if stats then
        notes[#notes + 1] = ("Your base stats, no gear: %d attack power%s."):format(stats.ap,
            cls == 3 and (", %d ranged"):format(stats.rap) or "")
    else
        notes[#notes + 1] = "Attack power and mana aren't counted: the game only tells us yours, for your own class and level."
    end
    if cls == 1 then notes[#notes + 1] = "Battle Stance. Rage only from your own hits (getting hit gives more)." end
    if cls == 2 then notes[#notes + 1] = "Seals and Judgement aren't counted: the server works out their damage." end
    if cls == 3 then notes[#notes + 1] = "Your pet isn't counted." .. (ranged and "" or " No bow/gun/crossbow: melee only.") end
    if cls == 11 then notes[#notes + 1] = "Caster form only (Cat and Bear forms aren't planned)." end
    if cls == 9 then notes[#notes + 1] = "Your demon isn't counted." end
    notes[#notes + 1] = "Trainer spells only (no talents), highest rank. Average hits: no crits, misses or mob armour."
    out[#out + 1] = "\n" .. Grey(table.concat(notes, "\n"))
    ui.result:SetText(table.concat(out, "\n"))
    ui.content:SetHeight(ui.result:GetStringHeight() + 10)
end

local pending
local function Queue()
    if pending then return end
    pending = true
    C_Timer.After(0.05, function() pending = false; Refresh() end)
end

local function SetLevel(L)
    sel.level = math.max(1, math.min(MaxLevel(), L))
    sel.hp = nil
    Queue()
end

ns.customPages.rotation = function(parent, top, width)
    ui.page = parent
    local _, _, myClass = UnitClass("player")
    sel.class = sel.class or myClass or 1
    sel.level = sel.level or UnitLevel("player") or 1

    local cb = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    cb:SetSize(100, 22)
    cb:SetPoint("TOPLEFT", 16, top)
    cb:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    cb:SetScript("OnClick", function(_, button)
        local i = ClassIndex(sel.class) + (button == "RightButton" and -1 or 1)
        sel.class = CLASSES[(i - 1) % #CLASSES + 1][1]
        Queue()
    end)
    cb:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Class")
        GameTooltip:AddLine("Click for the next class, right-click for the one before.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    cb:SetScript("OnLeave", GameTooltip_Hide)
    ui.classBtn = cb

    local lvlLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    lvlLabel:SetPoint("LEFT", cb, "RIGHT", 14, 0)
    lvlLabel:SetText("Level")
    local lv = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    lv:SetSize(30, 20)
    lv:SetPoint("LEFT", lvlLabel, "RIGHT", 8, 0)
    lv:SetAutoFocus(false)
    lv:SetNumeric(true)
    lv:SetMaxLetters(2)
    lv:SetScript("OnEnterPressed", function(self) self:ClearFocus(); SetLevel(tonumber(self:GetText()) or sel.level) end)
    lv:SetScript("OnEditFocusLost", function(self) SetLevel(tonumber(self:GetText()) or sel.level) end)
    lv:EnableMouseWheel(true)
    lv:SetScript("OnMouseWheel", function(_, d) SetLevel(sel.level + d) end)
    ui.level = lv

    local hpLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    hpLabel:SetPoint("LEFT", lv, "RIGHT", 14, 0)
    hpLabel:SetText("Mob health")
    local hpBox = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    hpBox:SetSize(54, 20)
    hpBox:SetPoint("LEFT", hpLabel, "RIGHT", 8, 0)
    hpBox:SetAutoFocus(false)
    hpBox:SetNumeric(true)
    hpBox:SetMaxLetters(6)
    local function TakeHP(self) local v = tonumber(self:GetText()); sel.hp = (v and v > 0) and v or nil; Queue() end
    hpBox:SetScript("OnEnterPressed", function(self) self:ClearFocus(); TakeHP(self) end)
    hpBox:SetScript("OnEditFocusLost", TakeHP)
    hpBox:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Mob health")
        GameTooltip:AddLine("Leave empty to use the typical health of the mobs of this level you've seen "
            .. "(learned as you target, mouse over or see their nameplates). Type a number to try another.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    hpBox:SetScript("OnLeave", GameTooltip_Hide)
    ui.hp = hpBox

    local tb = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    tb:SetSize(110, 22)
    tb:SetPoint("LEFT", hpBox, "RIGHT", 10, 0)
    tb:SetText("Use my target")
    tb:SetScript("OnClick", function()
        if not UnitExists("target") or UnitIsPlayer("target") then
            ns:Print("Rotation: target a mob first.")
            return
        end
        NoteMob("target")
        sel.level = math.max(1, math.min(MaxLevel(), UnitLevel("target") or sel.level))
        local hp = UnitHealthMax("target")
        sel.hp = (hp and hp > 1) and hp or nil
        Queue()
    end)

    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, top - 34)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width - 50, 10)
    scroll:SetScrollChild(content)
    local text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("TOPLEFT", 0, 0)
    text:SetWidth(width - 56)
    text:SetJustifyH("LEFT")
    text:SetSpacing(3)
    ui.result, ui.content = text, content

    parent:HookScript("OnShow", Queue)
    Queue()
end

ns:RegisterOption({
    key = "rotationMobHP", type = "toggle", default = true,
    label = "Learn mob health as you play",
    tooltip = "The Rotation tab needs to know how much health a mob of each level has. The game files don't say (the "
        .. "server decides), so this notes the level and health of every normal hostile mob you target, mouse over or "
        .. "see a nameplate for. Shared by all your characters.",
})

ns:RegisterCommand("rotation", "open the Rotation tab (fastest way to kill a same-level mob for any class and level)", function()
    local f = ns.optionsFrame
    if not f and ns.ToggleOptions then ns:ToggleOptions(); f = ns.optionsFrame end
    if f then
        f:Show()
        if ns.SelectOptionsTab then ns.SelectOptionsTab("Rotation") end
    end
end)

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
ev:RegisterEvent("NAME_PLATE_UNIT_ADDED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:SetScript("OnEvent", function(_, event, arg)
    if event == "PLAYER_TARGET_CHANGED" then NoteMob("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then NoteMob("mouseover")
    elseif event == "NAME_PLATE_UNIT_ADDED" then NoteMob(arg)
    elseif event == "PLAYER_LEVEL_UP" then
        local _, _, myClass = UnitClass("player")
        if sel.class == myClass then sel.level = tonumber(arg) or sel.level; sel.hp = nil end
    end
end)
