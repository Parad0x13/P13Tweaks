-- P13Tweaks feature: "is this an upgrade for one of my teammates?"
--
-- Every group member with P13Tweaks sends their class, level, the stat weights their own "P13: upgrade"
-- tooltip uses (CharProgress.lua: their talent plan / RestedXP / built-in), and a score for each slot they
-- wear. With that, any item you hover is scored for each teammate exactly like their own tooltip would score
-- it, and compared with what they wear in that slot:
--   * a line on the item tooltip: "P13: upgrade for Bob +12% over their Hands"
--   * a small green person icon on bag slots holding an upgrade for someone
--   * a chat line when such an item lands in your bags (once per item and teammate per session)
-- Teammates without P13Tweaks can't show up: the game doesn't let addons read their weights or talents.
--
-- Who can wear what (armor type, weapon types) is the classic rule set (mail / plate from level 40);
-- an item the class can't use is never suggested. Items above their level say "once they're level N".
--
-- Messages (prefix P13Gear), stamp = a number that ties one send together:
--   W^stamp^k=v,k=v...   weights (several messages if long); ITEM_MOD_ is sent as "~", _SHORT as "!"
--   G^stamp^version^CLASS^level^dualWield(0/1)^twoHand(0/1)^score1,...,score18   (commits that send)
--   R                    "please send me yours" (after a /reload or joining)
--   X                    "I turned this off": forget me
local ADDON_NAME, ns = ...

local PREFIX = "P13Gear"
local ICON = "Interface\\FriendsFrame\\UI-Toast-FriendOnlineIcon"
local GREEN_T, GREY_T = "|cff40ff40", "|cff9d9d9d"

local members = {}   -- short name -> { class, level, dual, twoHand, eq = { [inv] = score or false }, w, version }
local building = {}  -- short name -> { stamp, w } (weights arriving)
local stamp = 0      -- changes on every send of mine

local function On() return ns:Get("partyGear") end

local GetInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)

---------------------------------------------------------------------------
-- Who can wear what (classic rules). Armor class 4, weapon class 2; subclass ids from the client.
---------------------------------------------------------------------------

local ARMOR, WEAPON = 4, 2
-- armor subclasses: 0 misc (rings, necks, trinkets, held in off-hand), 1 cloth, 2 leather, 3 mail, 4 plate,
-- 6 shield, 7 libram, 8 idol, 9 totem.  [sub] = true, or the level it becomes wearable.
local ARMOR_OK = {
    WARRIOR = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = 40, [6] = true },
    PALADIN = { [0] = true, [1] = true, [2] = true, [3] = true, [4] = 40, [6] = true, [7] = true },
    HUNTER  = { [0] = true, [1] = true, [2] = true, [3] = 40 },
    ROGUE   = { [0] = true, [1] = true, [2] = true },
    PRIEST  = { [0] = true, [1] = true },
    SHAMAN  = { [0] = true, [1] = true, [2] = true, [3] = 40, [6] = true, [9] = true },
    MAGE    = { [0] = true, [1] = true },
    WARLOCK = { [0] = true, [1] = true },
    DRUID   = { [0] = true, [1] = true, [2] = true, [8] = true },
}
-- weapon subclasses: 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword,
-- 8 2H sword, 10 staff, 13 fist, 14 misc, 15 dagger, 16 thrown, 18 crossbow, 19 wand
local function Set(...) local t = { [14] = true }; for i = 1, select("#", ...) do t[select(i, ...)] = true end; return t end
local WEAPON_OK = {
    WARRIOR = Set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
    PALADIN = Set(0, 1, 4, 5, 6, 7, 8),
    HUNTER  = Set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
    ROGUE   = Set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST  = Set(4, 10, 15, 19),
    SHAMAN  = Set(0, 1, 4, 5, 10, 13, 15),
    MAGE    = Set(7, 10, 15, 19),
    WARLOCK = Set(7, 10, 15, 19),
    DRUID   = Set(4, 5, 10, 13, 15),
}

-- true, or the level they can wear it from (mail/plate), or false
local function CanWear(class, classID, subID)
    if classID == ARMOR then
        local ok = ARMOR_OK[class] and ARMOR_OK[class][subID]
        return ok or false
    elseif classID == WEAPON then
        return (WEAPON_OK[class] and WEAPON_OK[class][subID]) and true or false
    end
    return false
end

-- "Classes: Hunter, Rogue" on class-restricted items (read from the item's own tooltip text)
local classLineCache = {}
local CLASSES_PREFIX = (ITEM_CLASSES_ALLOWED or "Classes: %s"):gsub("%%s.*$", "")
local function ClassRestriction(link)
    local hit = classLineCache[link]
    if hit ~= nil then return hit or nil end
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or not data or not data.lines then return nil end
    local found = false
    for _, l in ipairs(data.lines) do
        local t = type(l.leftText) == "string" and l.leftText
        if t and t:sub(1, #CLASSES_PREFIX) == CLASSES_PREFIX then found = t:sub(#CLASSES_PREFIX + 1); break end
    end
    classLineCache[link] = found
    return found or nil
end
local function ClassAllowed(link, class)
    local list = ClassRestriction(link)
    if not list then return true end
    local m = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    local f = LOCALIZED_CLASS_NAMES_FEMALE and LOCALIZED_CLASS_NAMES_FEMALE[class]
    if m and list:find(m, 1, true) then return true end
    if f and list:find(f, 1, true) then return true end
    return false
end

---------------------------------------------------------------------------
-- The verdict for one teammate
---------------------------------------------------------------------------

-- nil, or { pct (nil = their slot is empty / has nothing for them), slotName, needLevel }
local function ForMember(link, m)
    if not (m.w and m.class and m.eq) then return nil end
    local _, _, quality, _, minLevel, _, _, _, loc, _, _, classID, subID = GetInfo(link)
    if not loc then return nil end
    local slots = ns.GearSlotsOf and ns.GearSlotsOf[loc]
    if not slots or (quality or 0) < 1 then return nil end
    local wear = CanWear(m.class, classID, subID)
    if not wear then return nil end
    if not ClassAllowed(link, m.class) then return nil end
    local needLevel = math.max(minLevel or 0, type(wear) == "number" and wear or 0)
    if needLevel <= (m.level or 0) then needLevel = nil end
    local score = ns.GearScoreWith(link, m.w, m.class)
    if not score or score <= 0 then return nil end
    -- compare with the weakest slot it can go in (same rules as their own tooltip)
    local worst, worstInv
    for _, inv in ipairs(slots) do
        if not ((inv == 17 and loc == "INVTYPE_WEAPON" and not m.dual) or (loc == "INVTYPE_WEAPONOFFHAND" and not m.dual)) then
            local sc = m.eq[inv] or 0
            if inv == 17 and m.twoHand then sc = math.huge end
            if sc ~= math.huge and (not worst or sc < worst) then worst, worstInv = sc, inv end
        end
    end
    if loc == "INVTYPE_2HWEAPON" then worst, worstInv = (m.eq[16] or 0) + (m.eq[17] or 0), 16 end
    if not worstInv or not (score > worst * (ns.GearUpgradeFactor or 1.05) + 0.5) then return nil end
    local pct = worst > 0 and math.floor((score / worst - 1) * 100 + 0.5) or nil
    if pct and pct >= 200 then pct = nil end   -- "+2321%" says nothing
    return { pct = pct, slotName = (ns.GearSlotNames or {})[worstInv] or "slot", needLevel = needLevel, empty = worst <= 0 }
end

local function NameColor(m)
    local c = RAID_CLASS_COLORS and m.class and RAID_CLASS_COLORS[m.class]
    return c and c.colorStr and ("|c" .. c.colorStr) or "|cffffffff"
end

local function Describe(who, m, v)
    local what
    if v.empty then what = "they have nothing in " .. v.slotName
    elseif v.pct then what = ("+%d%% over their %s"):format(v.pct, v.slotName)
    else what = "big upgrade over their " .. v.slotName end
    return NameColor(m) .. who .. "|r (" .. what .. (v.needLevel and (", once they're level " .. v.needLevel) or "") .. ")"
end

-- every teammate it's an upgrade for: { { who, m, v }, ... } (best first)
local function UpgradesFor(link)
    local out = {}
    if not (link and ns.GearScoreWith) then return out end
    for who, m in pairs(members) do
        local ok, v = pcall(ForMember, link, m)
        if ok and v then out[#out + 1] = { who, m, v } end
    end
    table.sort(out, function(a, b) return (a[3].pct or 999) > (b[3].pct or 999) end)
    return out
end

-- Soulbound and no longer tradeable: no use to anyone else
local TRADE_PREFIX = (BIND_TRADE_TIME_REMAINING or "You may trade this item"):match("^([^%%]+)") or "You may trade"
local function StuckWithMe(lines)
    local bound, trade = false, false
    for _, l in ipairs(lines or {}) do
        local t = type(l.leftText) == "string" and l.leftText
        if t then
            if t == (ITEM_SOULBOUND or "Soulbound") or t == (ITEM_ACCOUNTBOUND or "Account Bound") then bound = true end
            if t:sub(1, #TRADE_PREFIX) == TRADE_PREFIX then trade = true end
        end
    end
    return bound and not trade
end

local function BagLines(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    return ok and data and data.lines or nil
end

-- Better for me (my own "P13: upgrade" verdict): then it isn't offered to a teammate - no bag icon, no chat
-- line, and the tooltip line goes grey. (User: a belt Pawn called an upgrade for them got the teammate icon.)
local function MineToo(link, lines)
    if not ns.IsMyUpgrade then return false end
    local ok, mine = pcall(ns.IsMyUpgrade, link, lines)
    return ok and mine or false
end

---------------------------------------------------------------------------
-- Tooltip
---------------------------------------------------------------------------

local function OnItemTooltip(tooltip, data)
    if not (On() and ns:Get("partyGearTooltip")) or not next(members) then return end
    local ok, _, link = pcall(tooltip.GetItem, tooltip)
    if not ok or not link then return end
    local ups = UpgradesFor(link)
    if #ups == 0 then return end
    local stuck = StuckWithMe(data and data.lines)
    local mine = not stuck and MineToo(link, data and data.lines)
    for _, u in ipairs(ups) do
        tooltip:AddLine(((stuck or mine) and GREY_T or GREEN_T) .. "P13: upgrade for |r" .. Describe(u[1], u[2], u[3])
            .. (stuck and (GREY_T .. " - but it's soulbound|r") or "")
            .. (mine and (GREY_T .. " - but it's an upgrade for you too|r") or ""))
    end
    tooltip:Show()
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
        if tooltip == GameTooltip or tooltip == ItemRefTooltip then pcall(OnItemTooltip, tooltip, data) end
    end)
else
    GameTooltip:HookScript("OnTooltipSetItem", function(self) pcall(OnItemTooltip, self, nil) end)
end

---------------------------------------------------------------------------
-- Bag icon (drawn through BagQuestIcon.lua's slot walk: game bags and Bagnon)
---------------------------------------------------------------------------

local icons = setmetatable({}, { __mode = "k" })
local bagCache = {}   -- "bag:slot" -> { link, any }  (cleared when anything changes)

local function BagHasUpgrade(bag, slot)
    local link = C_Container and C_Container.GetContainerItemLink and C_Container.GetContainerItemLink(bag, slot)
    if not link then return false end
    local key = bag .. ":" .. slot
    local c = bagCache[key]
    if c and c.link == link then return c.any end
    local any = false
    if #UpgradesFor(link) > 0 then
        local lines = BagLines(bag, slot)
        any = not StuckWithMe(lines) and not MineToo(link, lines)
    end
    bagCache[key] = { link = link, any = any }
    return any
end

local function IconHook(b, bag, slot)
    local show = bag and On() and ns:Get("partyGearIcon") and next(members) and BagHasUpgrade(bag, slot)
    local t = icons[b]
    if show and not t then
        t = b:CreateTexture(nil, "OVERLAY", nil, 7)
        t:SetTexture(ICON)
        t:SetSize(16, 16)
        t:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", -1, -1)
        t:SetVertexColor(0.3, 1, 0.4)
        icons[b] = t
    end
    if t then t:SetShown(show and true or false) end
end
ns.bagButtonHooks = ns.bagButtonHooks or {}
table.insert(ns.bagButtonHooks, IconHook)

local function RefreshIcons()
    wipe(bagCache)
    if ns.RefreshBagMarks then pcall(ns.RefreshBagMarks) end
end

---------------------------------------------------------------------------
-- Chat alert: once per item and teammate per session
---------------------------------------------------------------------------

local alerted = {}
local function ScanBags()
    if not (On() and ns:Get("partyGearChat")) or not next(members) then return end
    if not (C_Container and C_Container.GetContainerNumSlots) then return end
    local lines = {}
    for bag = 0, 4 do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local link = C_Container.GetContainerItemLink(bag, slot)
            if link then
                local ups = UpgradesFor(link)
                local lines = #ups > 0 and BagLines(bag, slot)
                if #ups > 0 and not StuckWithMe(lines) and not MineToo(link, lines) then
                    local fresh = {}
                    for _, u in ipairs(ups) do
                        local key = link .. "|" .. u[1]
                        if not alerted[key] then alerted[key] = true; fresh[#fresh + 1] = Describe(u[1], u[2], u[3]) end
                    end
                    if #fresh > 0 then lines[#lines + 1] = link .. " in your bags is an upgrade for " .. table.concat(fresh, ", ") end
                end
            end
        end
    end
    for i = 1, math.min(#lines, 5) do ns:Print(lines[i]) end
    if #lines > 5 then ns:Print(("...and %d more - look for the green person icon in your bags."):format(#lines - 5)) end
end

---------------------------------------------------------------------------
-- Sending mine
---------------------------------------------------------------------------

local function Channel()
    if LE_PARTY_CATEGORY_INSTANCE and LE_PARTY_CATEGORY_HOME
        and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) and not IsInGroup(LE_PARTY_CATEGORY_HOME) then
        return "INSTANCE_CHAT"
    end
    if IsInRaid() then return "RAID" end
    if IsInGroup() then return "PARTY" end
end
local SendRaw = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
local function Send(msg)
    local ch = Channel()
    if ch then pcall(SendRaw, PREFIX, msg, ch) end
end

local function EncodeKey(k) return (k:gsub("^ITEM_MOD_", "~"):gsub("_SHORT", "!")) end
local function DecodeKey(k) return (k:gsub("^~", "ITEM_MOD_"):gsub("!", "_SHORT")) end

local timers = {}
local function Later(key, delay, fn)
    if timers[key] then return end
    timers[key] = C_Timer.NewTimer(delay, function() timers[key] = nil; fn() end)
end

local lastSent, tries = nil, 0
local SendMine
SendMine = function(force)
    if not (On() and Channel()) or not ns.GearWeights then return end
    local w = ns.GearWeights()
    if not w then return end
    local _, class = UnitClass("player")
    -- scores of what I wear, with my own weights (item data not loaded yet: try again shortly)
    local scores, pending = {}, false
    for inv = 1, 18 do
        local link = GetInventoryItemLink("player", inv)
        local sc = link and ns.GearScoreWith(link, w, class)
        if link and not sc then pending = true end
        scores[inv] = sc and ("%.1f"):format(sc) or ""
    end
    if pending and tries < 5 then tries = tries + 1; Later("send", 2, function() SendMine(force) end); return end
    tries = 0
    local main = GetInventoryItemLink("player", 16)
    local twoHand = main and select(9, GetInfo(main)) == "INVTYPE_2HWEAPON"
    local keys = {}
    for k, v in pairs(w) do if type(v) == "number" and v ~= 0 then keys[#keys + 1] = k end end
    table.sort(keys)
    local pairsTxt = {}
    for _, k in ipairs(keys) do pairsTxt[#pairsTxt + 1] = EncodeKey(k) .. "=" .. ("%.3g"):format(w[k]) end
    local dual = ns.CanDualWield and ns.CanDualWield()
    local body = table.concat(pairsTxt, ",") .. "|" .. ("%s^%d^%d^%d^%s"):format(class, UnitLevel("player") or 0,
        dual and 1 or 0, twoHand and 1 or 0, table.concat(scores, ","))
    if body == lastSent and not force then return end
    lastSent = body
    stamp = (stamp % 9999) + 1
    local chunk = {}
    local len = 0
    local function Flush()
        if #chunk > 0 then Send("W^" .. stamp .. "^" .. table.concat(chunk, ",")) end
        chunk, len = {}, 0
    end
    for _, p in ipairs(pairsTxt) do
        if len + #p + 1 > 230 then Flush() end
        chunk[#chunk + 1] = p
        len = len + #p + 1
    end
    Flush()
    Send(("G^%d^%s^%s^%d^%d^%d^%s"):format(stamp, ns.version or "?", class, UnitLevel("player") or 0,
        dual and 1 or 0, twoHand and 1 or 0, table.concat(scores, ",")))
end

---------------------------------------------------------------------------
-- Receiving
---------------------------------------------------------------------------

local function Short(sender) return Ambiguate and Ambiguate(sender, "short") or (sender:match("^[^-]+") or sender) end
local function IsMe(sender)
    local me = UnitName("player")
    return sender == me or Short(sender) == me and (not sender:find("-", 1, true)
        or sender == me .. "-" .. ((GetNormalizedRealmName and GetNormalizedRealmName()) or ""))
end

local function Changed()
    RefreshIcons()
    Later("scan", 1, ScanBags)
end

local function OnMessage(msg, sender)
    if IsMe(sender) or not On() then return end
    local who = Short(sender)
    local kind = msg:sub(1, 1)
    if kind == "R" then
        Later("send", 1 + math.random() * 2, function() SendMine(true) end)
    elseif kind == "X" then
        members[who], building[who] = nil, nil
        Changed()
    elseif kind == "W" then
        local st, data = msg:match("^W%^(%d+)%^(.*)$")
        if not st then return end
        local b = building[who]
        if not b or b.stamp ~= st then b = { stamp = st, w = {} }; building[who] = b end
        for k, v in data:gmatch("([^,=]+)=([^,]+)") do b.w[DecodeKey(k)] = tonumber(v) end
    elseif kind == "G" then
        local st, ver, class, level, dual, twoHand, scores = msg:match("^G%^(%d+)%^([^%^]*)%^(%u+)%^(%d+)%^(%d)%^(%d)%^(.*)$")
        if not st then return end
        local b = building[who]
        local m = members[who] or {}
        if b and b.stamp == st then m.w = b.w end
        building[who] = nil
        m.version, m.class, m.level = ver, class, tonumber(level)
        m.dual, m.twoHand = dual == "1", twoHand == "1"
        m.eq = {}
        local inv = 0
        for s in (scores .. ","):gmatch("([^,]*),") do
            inv = inv + 1
            m.eq[inv] = tonumber(s)   -- (nil = empty slot)
        end
        if m.w then members[who] = m end
        Changed()
    end
end

-- teammates who left the group are forgotten; someone new joining = send mine again
local known = {}
local function OnRoster()
    local now, newcomer = {}, false
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
        local unit = IsInRaid() and ("raid" .. i) or (i == 1 and "player" or ("party" .. (i - 1)))
        local name = UnitName(unit)
        if name and not UnitIsUnit(unit, "player") then
            now[name] = true
            if not known[name] then newcomer = true end
        end
    end
    known = now
    local gone = false
    for who, m in pairs(members) do
        if not m.demo and not now[who] then members[who] = nil; gone = true end
    end
    if gone then Changed() end
    if newcomer then Later("send", 2, function() SendMine(true) end) end
end

---------------------------------------------------------------------------
-- Options, commands, events
---------------------------------------------------------------------------

ns:RegisterOption({
    key = "partyGear", type = "toggle", default = true,
    label = "Tell me when an item is an upgrade for a teammate",
    tooltip = "Group members who also have P13Tweaks share how they score gear (their talent plan's stat values) and what they wear. "
        .. "Item tooltips then say who an item would be an upgrade for:\n|cff40ff40P13: upgrade for|r Bob (+12% over their Hands)\n\n"
        .. "Only gear their class can wear is suggested (classic rules: mail and plate from level 40). Soulbound items you can't trade are left out.\n\n"
        .. "/p13 gear lists the teammates sharing; /p13 geardemo adds a pretend one to try it alone.",
    onChange = function(on)
        if on then lastSent = nil; Send("R"); SendMine(true)
        else Send("X"); wipe(members); wipe(building) end
        Changed()
    end,
})
ns:RegisterOption({
    key = "partyGearTooltip", type = "toggle", default = true,
    label = "... on item tooltips",
    tooltip = "Adds \"P13: upgrade for Bob (+12% over their Hands)\" to item tooltips.",
})
ns:RegisterOption({
    key = "partyGearIcon", type = "toggle", default = true,
    label = "... with a green icon on the item in my bags",
    tooltip = "A small green person icon in the bottom-left corner of bag slots holding an upgrade for a teammate. Works in the game's bags and in Bagnon.",
    onChange = function() RefreshIcons() end,
})
ns:RegisterOption({
    key = "partyGearChat", type = "toggle", default = true,
    label = "... in chat when one lands in my bags",
    tooltip = "Prints a line like \"[Item] in your bags is an upgrade for Bob (+12% over their Hands)\" - once per item and teammate each session.",
    onChange = function(on) if on then ScanBags() end end,
})

ns:RegisterCommand("gear", "list teammates sharing their gear for upgrade hints", function()
    if not next(members) then
        ns:Print(Channel() and "Nobody in your group is sharing gear yet (they need P13Tweaks " .. ns.version .. " or newer)."
            or "You're not in a group. (/p13 geardemo adds a pretend teammate.)")
        return
    end
    for who, m in pairs(members) do
        local n = 0
        for _ in pairs(m.w or {}) do n = n + 1 end
        ns:Print(("%s%s|r: level %d %s, %d stat values%s"):format(NameColor(m), who, m.level or 0, m.class or "?", n,
            m.demo and " (pretend)" or (" - v" .. tostring(m.version))))
    end
end)

ns:RegisterCommand("geardemo", "add (or remove) a pretend teammate who wears weaker gear than you", function()
    if members["Demo Ann"] then
        members["Demo Ann"] = nil
        ns:Print("Pretend teammate removed.")
    else
        local w = ns.GearWeights and ns.GearWeights()
        if not w then ns:Print("Can't read your gear scoring yet - try again in a moment."); return end
        local _, class = UnitClass("player")
        local eq = {}
        for inv = 1, 18 do
            local link = GetInventoryItemLink("player", inv)
            local sc = link and ns.GearScoreWith(link, w, class)
            -- empty hands, feet and back; everything else 40% weaker than yours
            if sc and inv ~= 10 and inv ~= 8 and inv ~= 15 then eq[inv] = sc * 0.6 end
        end
        local main = GetInventoryItemLink("player", 16)
        members["Demo Ann"] = { demo = true, class = class, level = UnitLevel("player"), w = w, eq = eq,
            dual = ns.CanDualWield and ns.CanDualWield(), twoHand = main and select(9, GetInfo(main)) == "INVTYPE_2HWEAPON" }
        ns:Print("Added pretend teammate Demo Ann: your class and level, gear 40% weaker than yours, nothing on hands, feet or back. "
            .. "Hover gear in your bags. Type /p13 geardemo again to remove her.")
    end
    wipe(alerted)
    Changed()
end)

if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
    C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
elseif RegisterAddonMessagePrefix then
    RegisterAddonMessagePrefix(PREFIX)
end

local frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "CHAT_MSG_ADDON", "PLAYER_EQUIPMENT_CHANGED",
    "PLAYER_LEVEL_UP", "TRAIT_CONFIG_UPDATED", "PLAYER_TALENT_UPDATE", "CHARACTER_POINTS_CHANGED",
    "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED" }) do
    pcall(frame.RegisterEvent, frame, e)
end
frame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
    if event == "CHAT_MSG_ADDON" then
        if a1 == PREFIX and a2 and a4 then pcall(OnMessage, a2, a4) end
    elseif event == "PLAYER_ENTERING_WORLD" then
        OnRoster()
        if On() and Channel() then
            Later("hello", 3, function() Send("R"); SendMine(true) end)
        end
    elseif event == "GROUP_ROSTER_UPDATE" then
        OnRoster()
    elseif event == "BAG_UPDATE_DELAYED" then
        wipe(bagCache)
        Later("scan", 1, ScanBags)
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- (a slot scored before its item had loaded was cached as "no"; BagQuestIcon redraws the slots after this)
        if next(members) then wipe(bagCache); Later("scan", 1, ScanBags) end
    else
        -- my gear, level or talents changed (the weights are re-read at most every 10 s, so wait that long)
        -- (also redraw the icons: what's an upgrade for me - and so not offered - depends on what I wear)
        if next(members) then Later("mine", event == "PLAYER_EQUIPMENT_CHANGED" and 0.5 or 11, RefreshIcons) end
        Later("send", event == "PLAYER_EQUIPMENT_CHANGED" and 2 or 11, function() SendMine(false) end)
    end
end)
