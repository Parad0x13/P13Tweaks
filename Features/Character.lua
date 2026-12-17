-- P13Tweaks feature: the "Character" tab in /p13. Sections: Class, Progression (the former "Character
-- Progression" tab, drawn by CharProgress.lua since 0.35.0), Food & drink, Gear, Professions.
--
-- Food & drink: pick a food type (bread, meat, cheese...). The vendor tiers are listed with the
-- matching water/juice tier next to each food ("Haunch of Meat / Ice Cold Milk"); the row for your
-- level is highlighted, with how many of each you carry. Click a food or drink to mark its nearest
-- vendor; the buttons mark the nearest seller of your food, of any food, or of your drink.
-- Item names, icons and required levels are read from the game client (GetItemInfo); the level in
-- the table below is only shown until the client has the item loaded.
-- The pick is saved per character in P13TweaksDB.charSupplies["Name-Realm"].food.
local ADDON_NAME, ns = ...

---------------------------------------------------------------------------
-- Data: vendor tiers, { itemID, fallback required level }; food and drink tiers line up by index
---------------------------------------------------------------------------

local FOOD = {
    { key = "bread",  label = "Bread",  where = "Sold by bakers, innkeepers and general goods vendors.", items = {
        { 4540, 1 }, { 4541, 5 }, { 4542, 15 }, { 4544, 25 }, { 4601, 35 }, { 8950, 45 } } },
    { key = "meat",   label = "Meat",   where = "Sold by butchers and some innkeepers.", items = {
        { 117, 1 }, { 2287, 5 }, { 3770, 15 }, { 3771, 25 }, { 4599, 35 }, { 8952, 45 } } },
    { key = "cheese", label = "Cheese", where = "Sold by cheese and wine vendors and some innkeepers.", items = {
        { 2070, 1 }, { 414, 5 }, { 422, 15 }, { 1707, 25 }, { 3927, 35 }, { 8932, 45 } } },
    { key = "fruit",  label = "Fruit",  where = "Sold by fruit vendors and some innkeepers.", items = {
        { 4536, 1 }, { 4537, 5 }, { 4538, 15 }, { 4539, 25 }, { 4602, 35 }, { 8953, 45 } } },
    { key = "fungus", label = "Mushrooms", where = "Sold by mushroom vendors (mostly Undercity and Horde towns).", items = {
        { 4604, 1 }, { 4605, 5 }, { 4606, 15 }, { 4607, 25 }, { 4608, 35 }, { 8948, 45 } } },
    { key = "fish",   label = "Fish",   where = "Sold by fishmongers and some innkeepers.", items = {
        { 787, 1 }, { 4592, 5 }, { 4593, 15 }, { 4594, 25 }, { 21552, 35 }, { 8957, 45 } } },
}

local DRINK = { where = "Drinks: sold by innkeepers, food & drink and general goods vendors.", items = {
    { 159, 1 }, { 1179, 5 }, { 1205, 15 }, { 1708, 25 }, { 1645, 35 }, { 8766, 45 } } }

local DEFAULT_FOOD = "bread"

---------------------------------------------------------------------------
-- Item info from the client
---------------------------------------------------------------------------

local GetInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local GetCount = GetItemCount or (C_Item and C_Item.GetItemCount)

-- name, icon, required level (nil name = not loaded yet; the client then sends GET_ITEM_INFO_RECEIVED)
local function ItemData(id, fallbackLevel)
    local name, _, _, _, minLevel, _, _, _, _, icon = GetInfo(id)
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return name, icon or "Interface\\Icons\\INV_Misc_QuestionMark", (name and minLevel) or fallbackLevel
end

-- index of the best tier the player can use in a line
local function CurrentTier(line)
    local lvl, best = UnitLevel("player"), 1
    for i, it in ipairs(line.items) do
        local _, _, req = ItemData(it[1], it[2])
        if req <= lvl then best = i end
    end
    return best
end

---------------------------------------------------------------------------
-- Nearest vendor (QuestieDB: item "vendors" -> NPC spawns), marked with the game's map waypoint
---------------------------------------------------------------------------

-- The nearest friendly NPC selling any of the given items:
-- { name, sub, uiMap, x, y, dist, itemID } plus a note, or nil + reason.
local function NearestVendor(itemIDs)
    local lib = _G.LibQuestieDB
    if not (lib and lib.Item and lib.Item.Get and lib.Npc and lib.Npc.Get) then
        return nil, "Vendor locations need the QuestieDB addon."
    end
    local vendors, sells = {}, {}   -- npc ids, and npc id -> the item they sell
    for _, itemID in ipairs(itemIDs) do
        local ok, list = pcall(lib.Item.Get, itemID, "vendors")
        if ok and type(list) == "table" then
            for _, npcID in ipairs(list) do
                if not sells[npcID] then vendors[#vendors + 1] = npcID; sells[npcID] = itemID end
            end
        end
    end
    if #vendors == 0 then
        return nil, "QuestieDB doesn't know anyone who sells this."
    end
    local Get = lib.Npc.Get
    local myFaction = (UnitFactionGroup("player") or ""):sub(1, 1)
    local areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local myCont, myPos
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if pos then myCont, myPos = C_Map.GetWorldPosFromMapPos(map, pos) end

    local best, other
    for _, npcID in ipairs(vendors) do
        local _, friendly = pcall(Get, npcID, "friendlyToFaction")
        local _, spawns = pcall(Get, npcID, "spawns")
        if type(friendly) == "string" and friendly:find(myFaction, 1, true) and type(spawns) == "table" then
            local _, name = pcall(Get, npcID, "name")
            local _, sub = pcall(Get, npcID, "subName")
            for area, points in pairs(spawns) do
                local uiMap = areaMap[area]
                if uiMap and uiMap ~= 0 then
                    for _, pt in ipairs(points) do
                        local x, y = pt[1], pt[2]
                        if x and y and x >= 0 and y >= 0 then
                            local c = { name = name or "?", sub = type(sub) == "string" and sub or nil,
                                        uiMap = uiMap, x = x, y = y, itemID = sells[npcID] }
                            local cont, wpos = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(x / 100, y / 100))
                            if myCont and cont == myCont and wpos then
                                local dx, dy = wpos.x - myPos.x, wpos.y - myPos.y
                                c.dist = math.sqrt(dx * dx + dy * dy)
                                if not best or c.dist < best.dist then best = c end
                            elseif not other then
                                other = c
                            end
                        end
                    end
                end
            end
        end
    end
    if best then return best end
    if other then
        return other, myCont and "Nobody on this continent sells it - this vendor is elsewhere."
            or "Can't tell where you are right now (dungeon?), so this may not be the nearest."
    end
    return nil, "No vendor friendly to your faction sells this."
end

local MarkAt

-- itemIDs: one item id, or a list (then the nearest seller of any of them); what = label for "not found"
local function MarkVendor(itemIDs, what)
    if type(itemIDs) ~= "table" then itemIDs = { itemIDs } end
    local c, note = NearestVendor(itemIDs)
    if not c then
        ns:Print((what or GetInfo(itemIDs[1]) or ("item " .. itemIDs[1])) .. ": " .. note); return
    end
    MarkAt(c, GetInfo(c.itemID) or ("item " .. c.itemID), note)
end

-- put the map waypoint on a vendor c = { name, sub, uiMap, x, y, dist? } and say so in chat
MarkAt = function(c, itemName, note)
    local info = C_Map.GetMapInfo(c.uiMap)
    local where = ("%s%s - %s %.1f, %.1f"):format(c.name, c.sub and (" <" .. c.sub .. ">") or "",
        info and info.name or ("map " .. c.uiMap), c.x, c.y)
    if c.dist then where = where .. (" (~%d yd)"):format(c.dist) end
    local placed = false
    if C_Map.SetUserWaypoint and UiMapPoint and (not C_Map.CanSetUserWaypointOnMap or C_Map.CanSetUserWaypointOnMap(c.uiMap)) then
        placed = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(c.uiMap, c.x / 100, c.y / 100))
        if placed and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
            pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
        end
    end
    ns:Print(itemName .. (placed and " - marked on the map: " or " - nearest seller: ") .. where)
    if note then ns:Print("|cffffd200" .. note .. "|r") end
end

---------------------------------------------------------------------------
-- Nearest herb bag seller ("Mark closest Herb Bag Vendor" in the portrait menu, /p13 herbbag):
-- herb bags (item class 1 Container, subclass 2 Herb Bag) that QuestieDB lists a vendor for,
-- keeping only the biggest ones (most slots). Read once in small steps so the game doesn't stutter.
---------------------------------------------------------------------------
local HERB_BAG = 2
local herbBags, herbScanning   -- { {id, ilvl}, ... } of vendor-sold herb bags

-- slot count from the item's tooltip ("24 Slot Herb Bag"), or nil if the game hasn't loaded it yet
local function BagSlots(id)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
    if not (ok and data and data.lines) then return end
    for _, l in ipairs(data.lines) do
        local n = l.leftText and l.leftText:match("(%d+) Slot")
        if n then return tonumber(n) end
    end
end

local function MarkHerbBagSeller()
    if herbBags then
        if #herbBags == 0 then
            ns:Print("|cffffd200No vendor sells herb bags (QuestieDB) - tailors make them. Try the Auction House.|r")
            if ns.GuideToNpc then ns.GuideToNpc("AUCTION", "Auction House") end
            return
        end
        -- the biggest: most slots (from the tooltip), item level when the slot count isn't known
        local bestSlots, bestIlvl = 0, 0
        for _, b in ipairs(herbBags) do
            b.slots = b.slots or BagSlots(b.id)
            if (b.slots or 0) > bestSlots then bestSlots = b.slots end
            if b.ilvl > bestIlvl then bestIlvl = b.ilvl end
        end
        local ids = {}
        for _, b in ipairs(herbBags) do
            if (bestSlots > 0 and b.slots == bestSlots) or (bestSlots == 0 and b.ilvl == bestIlvl) then
                ids[#ids + 1] = b.id
            end
        end
        MarkVendor(ids, "Herb bag")
        ns:Print("|cffffd200Bigger herb bags often need reputation with the seller's faction.|r")
        return
    end
    local lib = _G.LibQuestieDB
    if not (lib and lib.Item and lib.Item.GetAllIds and lib.Item.Get) then
        ns:Print("Vendor locations need the QuestieDB addon."); return
    end
    if herbScanning then return end
    herbScanning = true
    ns:Print("Looking up herb bag sellers...")
    local ids, Get, list, i = lib.Item.GetAllIds(), lib.Item.Get, {}, 1
    local function Step()
        local stop = math.min(i + 999, #ids)
        for j = i, stop do
            local id = ids[j]
            local _, cls = pcall(Get, id, "class")
            if cls == 1 then
                local _, sc = pcall(Get, id, "subClass")
                local okV, vendors = pcall(Get, id, "vendors")
                if sc == HERB_BAG and okV and type(vendors) == "table" and #vendors > 0 then
                    local _, ilvl = pcall(Get, id, "itemLevel")
                    list[#list + 1] = { id = id, ilvl = tonumber(ilvl) or 0 }
                    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
                end
            end
        end
        i = stop + 1
        if i <= #ids then C_Timer.After(0, Step); return end
        herbBags, herbScanning = list, false
        C_Timer.After(0.5, MarkHerbBagSeller)   -- a moment for the bags' tooltips (slot counts) to load
    end
    Step()
end
ns.MarkHerbBagSeller = MarkHerbBagSeller
ns:RegisterCommand("herbbag", "waypoint to the nearest vendor who sells the biggest herb bag", MarkHerbBagSeller)

---------------------------------------------------------------------------
-- Saved pick (per character)
---------------------------------------------------------------------------

local function CharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName() or "?") end

local function Picks()
    if type(P13TweaksDB.charSupplies) ~= "table" then P13TweaksDB.charSupplies = {} end
    local k = CharKey()
    P13TweaksDB.charSupplies[k] = P13TweaksDB.charSupplies[k] or {}
    return P13TweaksDB.charSupplies[k]
end

local function PickedFood()
    local want = Picks().food or DEFAULT_FOOD
    for _, line in ipairs(FOOD) do
        if line.key == want then return line end
    end
    return FOOD[1]
end

---------------------------------------------------------------------------
-- Page
---------------------------------------------------------------------------

local ROW_H, ICON = 22, 16
local LVL_W = 40                       -- level column; the rest of a row is split between food and drink
local page, content, contentW
local ui                               -- widgets, built on the first Refresh
local menu                             -- the food type list

local Refresh

local listMenu   -- the general pick list (plans, trees, stats)
local function CloseMenu()
    if menu then menu:Hide() end
    if listMenu then listMenu:Hide() end
end

-- A simple pick list under `anchor`: entries = { { text, value, checked, sep (a line above) } };
-- onPick(value) when one is clicked. Clicking the same anchor again closes it.
local function ShowList(anchor, entries, onPick, width)
    if not listMenu then
        listMenu = CreateFrame("Frame", nil, UIParent)
        listMenu:SetFrameStrata("FULLSCREEN_DIALOG")
        listMenu:EnableMouse(true)
        local bg = listMenu:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.07, 0.98)
        local edge = listMenu:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0.28, 0.28, 0.34, 1)
        listMenu.items = {}
    end
    if listMenu:IsShown() and listMenu.anchor == anchor then listMenu:Hide(); return end
    listMenu.anchor = anchor
    local yy = 0
    for i, e in ipairs(entries) do
        local b = listMenu.items[i]
        if not b then
            b = CreateFrame("Button", nil, listMenu)
            b:SetHeight(ROW_H)
            local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.08)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", 8, 0); b.text:SetPoint("RIGHT", -8, 0); b.text:SetJustifyH("LEFT"); b.text:SetWordWrap(false)
            b.line = b:CreateTexture(nil, "BORDER"); b.line:SetHeight(1)
            b.line:SetPoint("TOPLEFT", 4, 0); b.line:SetPoint("TOPRIGHT", -4, 0); b.line:SetColorTexture(1, 1, 1, 0.12)
            listMenu.items[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -yy); b:SetPoint("TOPRIGHT", 0, -yy)
        b.text:SetText((e.checked and "|cff4dff66> |r" or "   ") .. e.text)
        b.line:SetShown(e.sep and true or false)
        b:SetScript("OnClick", function() listMenu:Hide(); onPick(e.value) end)
        b:Show()
        yy = yy + ROW_H
    end
    for j = #entries + 1, #listMenu.items do listMenu.items[j]:Hide() end
    listMenu:SetSize(math.max(width or 0, anchor:GetWidth(), 160), yy)
    listMenu:ClearAllPoints()
    listMenu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    listMenu:Show()
end

local function OpenMenu(anchor)
    if not menu then
        menu = CreateFrame("Frame", nil, UIParent)
        menu:SetFrameStrata("FULLSCREEN_DIALOG")
        menu:EnableMouse(true)
        local bg = menu:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.05, 0.05, 0.07, 0.98)
        local edge = menu:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0.28, 0.28, 0.34, 1)
        menu.items = {}
    end
    if menu:IsShown() then menu:Hide(); return end
    local picked = PickedFood()
    for i, line in ipairs(FOOD) do
        local b = menu.items[i]
        if not b then
            b = CreateFrame("Button", nil, menu)
            b:SetHeight(ROW_H)
            b.hl = b:CreateTexture(nil, "HIGHLIGHT"); b.hl:SetAllPoints(); b.hl:SetColorTexture(1, 1, 1, 0.08)
            b.icon = b:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(ICON, ICON); b.icon:SetPoint("LEFT", 6, 0)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            b.text:SetPoint("LEFT", b.icon, "RIGHT", 6, 0); b.text:SetPoint("RIGHT", -6, 0); b.text:SetJustifyH("LEFT")
            menu.items[i] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
        b:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
        local tier = line.items[CurrentTier(line)]
        local name, icon = ItemData(tier[1], tier[2])
        b.icon:SetTexture(icon)
        local on = picked == line
        b.text:SetText((on and "|cff33ff99" or "") .. line.label .. (on and "|r" or "")
            .. "  |cff9d9d9d" .. (name or "...") .. "|r")
        b:SetScript("OnClick", function()
            Picks().food = line.key
            menu:Hide()
            Refresh()
        end)
        b:Show()
    end
    for j = #FOOD + 1, #menu.items do menu.items[j]:Hide() end
    menu:SetSize(math.max(anchor:GetWidth(), 220), #FOOD * ROW_H)
    menu:ClearAllPoints()
    menu:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
    menu:Show()
end

local function MakeDropdownButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(140, ROW_H)
    local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.06)
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.text:SetPoint("LEFT", 8, 0); b.text:SetPoint("RIGHT", -22, 0); b.text:SetJustifyH("LEFT")
    local arrow = b:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetRotation(-math.pi / 2)
    arrow:SetSize(14, 14); arrow:SetPoint("RIGHT", -6, 0)
    b:SetScript("OnClick", function(self) OpenMenu(self) end)
    return b
end

local function MarkButton(parent, text, tipTitle, tip, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(84, ROW_H)
    b:SetText(text)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(tipTitle, 1, 1, 1)
        GameTooltip:AddLine(tip, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", onClick)
    return b
end

-- one half of a tier row: icon, name, bag count; click marks the nearest vendor
local function MakeItemCell(parent)
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(ROW_H)
    local hl = c:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetSize(ICON, ICON); c.icon:SetPoint("LEFT", 2, 0)
    c.count = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.count:SetPoint("RIGHT", -4, 0); c.count:SetJustifyH("RIGHT")
    c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.name:SetPoint("LEFT", c.icon, "RIGHT", 4, 0); c.name:SetPoint("RIGHT", c.count, "LEFT", -2, 0)
    c.name:SetJustifyH("LEFT"); c.name:SetWordWrap(false)
    c:SetScript("OnClick", function(self) if self.itemID then MarkVendor(self.itemID) end end)
    c:SetScript("OnEnter", function(self)
        if not self.itemID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(self.itemID)
        GameTooltip:AddLine("Click: mark the nearest vendor on the map", 0.2, 1, 0.6)
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    return c
end

local function MakeTierRow(parent)
    local r = CreateFrame("Frame", nil, parent)
    r:SetHeight(ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints()
    r.lvl = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.lvl:SetPoint("LEFT", 4, 0); r.lvl:SetWidth(LVL_W - 4); r.lvl:SetJustifyH("LEFT")
    r.food = MakeItemCell(r)
    r.drink = MakeItemCell(r)
    r.sep = r:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    r.sep:SetText("/")
    return r
end

-- fill one cell; shade: 1 = your tier, 2 = outgrown, 3 = not yet
local function FillCell(c, it, shade)
    local name, icon = ItemData(it[1], it[2])
    c.itemID = it[1]
    c.icon:SetTexture(icon)
    c.icon:SetDesaturated(shade == 3)
    c.name:SetText(name or "(loading...)")
    if shade == 1 then c.name:SetTextColor(0.2, 1, 0.6)
    elseif shade == 2 then c.name:SetTextColor(0.75, 0.75, 0.75)
    else c.name:SetTextColor(0.5, 0.5, 0.5) end
    local have = GetCount and GetCount(it[1]) or 0
    if have > 0 then c.count:SetText("|cffffffffx" .. have .. "|r")
    elseif shade == 1 then c.count:SetText("|cffff6060x0|r")
    else c.count:SetText("") end
end

-- Section header shared by every section: a bar with "- Name" on the left and a short summary
-- (the section's key answer) on the right; click folds the section away (saved per character
-- as Picks()[foldKey]), so a folded tab reads as a list of one-line summaries.
-- Section order: the user can move sections up and down (arrows on each header); saved per
-- character in Picks().order. Section ids are listed in DEFAULT_ORDER; unknown/missing ids are fixed up.
local DEFAULT_ORDER = { "class", "progress", "food", "gear", "profs" }
local placing = { index = 1, count = 1 }   -- which section is being drawn (for the arrows' enabled state)
local editingOrder = false                 -- the move arrows only show while "Edit order" is on

local function SectionOrder()
    local saved, out, seen = Picks().order, {}, {}
    local known = {}
    for _, id in ipairs(DEFAULT_ORDER) do known[id] = true end
    for _, id in ipairs(type(saved) == "table" and saved or {}) do
        if known[id] and not seen[id] then out[#out + 1] = id; seen[id] = true end
    end
    -- a section missing from a saved order (added in a later version) goes right after the one it follows in
    -- DEFAULT_ORDER, so "progress" (0.35.0) lands under Class for everyone
    for i, id in ipairs(DEFAULT_ORDER) do
        if not seen[id] then
            local at = #out + 1
            local prev = DEFAULT_ORDER[i - 1]
            if i == 1 then at = 1 end
            for j, v in ipairs(out) do if v == prev then at = j + 1 end end
            table.insert(out, at, id)
            seen[id] = true
        end
    end
    return out
end

local function MoveSection(id, delta)
    local order = SectionOrder()
    for i, v in ipairs(order) do
        if v == id then
            local j = i + delta
            if j >= 1 and j <= #order then order[i], order[j] = order[j], order[i] end
            break
        end
    end
    Picks().order = order
    CloseMenu()
    Refresh()
end

local function ArrowButton(parent, up, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(18, 18)
    local base = up and "Interface\\Buttons\\Arrow-Up-" or "Interface\\Buttons\\Arrow-Down-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    b:SetScript("OnClick", onClick)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(up and "Move this section up" or "Move this section down", 1, 1, 1)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

local function MakeHeader(label, foldKey, id)
    local h = CreateFrame("Button", nil, content)
    h:SetSize(contentW, 20)
    local bg = h:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.05)
    local hl = h:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.05)
    h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h.text:SetPoint("LEFT", 6, 0)
    -- move arrows on the far right, the summary to their left
    -- ▲ then ▼, with ▼ at the far right; the summary sits left of the leftmost one
    h.downBtn = ArrowButton(h, false, function() MoveSection(id, 1) end)
    h.downBtn:SetPoint("RIGHT", -2, 0)
    h.upBtn = ArrowButton(h, true, function() MoveSection(id, -1) end)
    h.upBtn:SetPoint("RIGHT", h.downBtn, "LEFT", 0, 0)
    h.leftmost = h.upBtn
    h.summary = h:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h.summary:SetPoint("RIGHT", h.leftmost, "LEFT", -6, 0)
    h:SetScript("OnClick", function()
        Picks()[foldKey] = not Picks()[foldKey]
        CloseMenu()
        Refresh()
    end)
    -- place at y; returns folded, and the y below the header
    function h:Place(y, summary)
        local folded = Picks()[foldKey] and true or false
        self:ClearAllPoints(); self:SetPoint("TOPLEFT", 0, y)
        self.text:SetText((folded and "+ " or "- ") .. label)
        self.summary:SetText(summary or "")
        -- (both arrows always look the same; moving the top section up just does nothing)
        self.upBtn:SetShown(editingOrder); self.downBtn:SetShown(editingOrder)
        self.summary:ClearAllPoints()
        if editingOrder then self.summary:SetPoint("RIGHT", self.leftmost, "LEFT", -6, 0)
        else self.summary:SetPoint("RIGHT", self, "RIGHT", -6, 0) end
        return folded, y - 24
    end
    return h
end

local SECTION_GAP = 14

local function BuildUI()
    ui = { rows = {} }
    ui.title = MakeHeader("Food & drink", "foodFolded", "food")
    ui.body = {}   -- everything hidden when folded
    ui.dropdown = MakeDropdownButton(content)
    ui.markAny = MarkButton(content, "Mark any", "Mark nearest vendor of any food",
        "Puts the map waypoint on the closest vendor (friendly to you) who sells any food at your level - bread, cheese, whatever is closest.\n\n"
        .. "To mark a particular food or drink, click it in the list.",
        function()
            local ids = {}
            for _, l in ipairs(FOOD) do ids[#ids + 1] = l.items[CurrentTier(l)][1] end
            MarkVendor(ids, "Any food")
        end)
    ui.where = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.where:SetJustifyH("LEFT")
    ui.whereDrink = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.whereDrink:SetJustifyH("LEFT")
    ui.body = { ui.dropdown, ui.markAny, ui.where, ui.whereDrink }
end

local function RefreshFood(y)
    local lvl = UnitLevel("player")
    local line = PickedFood()
    local curF, curD = CurrentTier(line), CurrentTier(DRINK)

    -- header summary (always visible): what you should be eating and drinking now
    local fName = ItemData(line.items[curF][1], line.items[curF][2])
    local dName = ItemData(DRINK.items[curD][1], DRINK.items[curD][2])
    local folded
    folded, y = ui.title:Place(y, (fName or "...") .. " / " .. (dName or "..."))
    for _, w in ipairs(ui.body) do w:SetShown(not folded) end
    if folded then
        for _, r in ipairs(ui.rows) do r:Hide() end
        return y
    end
    ui.dropdown:ClearAllPoints(); ui.dropdown:SetPoint("TOPLEFT", 0, y)
    ui.dropdown.text:SetText(line.label)
    ui.markAny:ClearAllPoints(); ui.markAny:SetPoint("LEFT", ui.dropdown, "RIGHT", 6, 0)
    y = y - ROW_H - 6

    local half = math.floor((contentW - LVL_W - 12) / 2)
    for i, it in ipairs(line.items) do
        local r = ui.rows[i] or MakeTierRow(content)
        ui.rows[i] = r
        r:ClearAllPoints(); r:SetPoint("TOPLEFT", 0, y); r:SetWidth(contentW)
        r.food:ClearAllPoints(); r.food:SetPoint("LEFT", LVL_W, 0); r.food:SetWidth(half)
        r.sep:ClearAllPoints(); r.sep:SetPoint("LEFT", r.food, "RIGHT", 2, 0)
        r.drink:ClearAllPoints(); r.drink:SetPoint("LEFT", r.food, "RIGHT", 10, 0); r.drink:SetWidth(half)

        local _, _, req = ItemData(it[1], it[2])
        local shade = (i == curF) and 1 or (req > lvl and 3 or 2)
        FillCell(r.food, it, shade)
        local d = DRINK.items[i]
        if d then
            local _, _, dreq = ItemData(d[1], d[2])
            FillCell(r.drink, d, (i == curD) and 1 or (dreq > lvl and 3 or 2))
            r.drink:Show(); r.sep:Show()
        else
            r.drink:Hide(); r.sep:Hide()
        end

        r.lvl:SetText("Lv " .. req)
        if shade == 1 then
            r.bg:SetColorTexture(0.2, 1, 0.6, 0.12); r.lvl:SetTextColor(1, 1, 1)
        elseif shade == 3 then
            r.bg:SetColorTexture(0, 0, 0, 0)
            if i == curF + 1 then r.lvl:SetTextColor(1, 0.82, 0) else r.lvl:SetTextColor(0.5, 0.5, 0.5) end
        else
            r.bg:SetColorTexture(0, 0, 0, 0); r.lvl:SetTextColor(0.75, 0.75, 0.75)
        end
        r:Show()
        y = y - ROW_H
    end
    for j = #line.items + 1, #ui.rows do ui.rows[j]:Hide() end

    ui.where:ClearAllPoints(); ui.where:SetPoint("TOPLEFT", 4, y - 4); ui.where:SetWidth(contentW - 8)
    ui.where:SetText(line.label .. ": " .. line.where:gsub("^%u", string.lower))
    ui.whereDrink:ClearAllPoints(); ui.whereDrink:SetPoint("TOPLEFT", ui.where, "BOTTOMLEFT", 0, -2)
    ui.whereDrink:SetWidth(contentW - 8)
    ui.whereDrink:SetText(DRINK.where)
    return y - 4 - 32
end

---------------------------------------------------------------------------
-- Gear: what is equipped in each slot
---------------------------------------------------------------------------

-- Laid out like the character sheet: its left side, its right side, then weapons.
-- (A slot the client doesn't have - the ranged slot on Mists - is left out.)
local GEAR_LEFT  = { "HeadSlot", "NeckSlot", "ShoulderSlot", "BackSlot", "ChestSlot", "ShirtSlot", "TabardSlot", "WristSlot" }
local GEAR_RIGHT = { "HandsSlot", "WaistSlot", "LegsSlot", "FeetSlot", "Finger0Slot", "Finger1Slot", "Trinket0Slot", "Trinket1Slot" }
local GEAR_WEAPONS = { "MainHandSlot", "SecondaryHandSlot", "RangedSlot", "AmmoSlot" }
-- weapons go in two columns: main hand / off hand, then ranged / ammo
local WEAPON_RIGHT = { SecondaryHandSlot = true, AmmoSlot = true }
local SLOT_LABEL = {
    HeadSlot = "Head", NeckSlot = "Neck", ShoulderSlot = "Shoulders", BackSlot = "Back", ChestSlot = "Chest",
    ShirtSlot = "Shirt", TabardSlot = "Tabard", WristSlot = "Wrists", HandsSlot = "Hands", WaistSlot = "Waist",
    LegsSlot = "Legs", FeetSlot = "Feet", Finger0Slot = "Ring", Finger1Slot = "Ring", Trinket0Slot = "Trinket",
    Trinket1Slot = "Trinket", MainHandSlot = "Main hand", SecondaryHandSlot = "Off hand", RangedSlot = "Ranged",
    AmmoSlot = "Ammo",
}
-- not counted in the average item level / empty count (cosmetic, or used up)
local COSMETIC = { ShirtSlot = true, TabardSlot = true, AmmoSlot = true }

local SLOT_H, SLOT_ICON = 34, 28

local slotInfo = {}   -- slot name -> { id, emptyTexture } (false if the client has no such slot)
local function SlotInfo(name)
    if slotInfo[name] == nil then
        local ok, id, empty = pcall(GetInventorySlotInfo, name)
        slotInfo[name] = (ok and id) and { id = id, empty = empty } or false
    end
    return slotInfo[name]
end

-- vendor upgrade search results: inventory slot id -> { id, link, pct (nil = slot was empty), vendor = {...} }
local upgrades = {}

-- What a vendor charges for an item. Exact when you've had a vendor selling it open (recorded from the
-- merchant window into P13TweaksDB.vendorPrices, the game's own price incl. reputation discount);
-- otherwise an estimate: 4x what a vendor pays you for it (GetItemInfo's sell price), the usual
-- classic buy/sell ratio. The client's own buy prices (ItemSparse.db2) are encrypted in this client.
-- Returns copper, exact (true/false), or nil.
local function VendorPrice(itemID)
    local saved = P13TweaksDB.vendorPrices and P13TweaksDB.vendorPrices[itemID]
    if saved then return saved, true end
    local sell = select(11, GetInfo(itemID))
    if sell and sell > 0 then return sell * 4, false end
end

local function Money(copper)
    if GetCoinTextureString then return GetCoinTextureString(copper) end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    return (g > 0 and (g .. "g ") or "") .. ((g > 0 or s > 0) and (s .. "s ") or "") .. c .. "c"
end

-- "1g 20s" / "~1g 20s" / nil
local function PriceText(itemID)
    local p, exact = VendorPrice(itemID)
    if not p then return nil end
    return (exact and "" or "~") .. Money(p), exact
end
local upgradeState = { status = nil, zone = nil }   -- what the search line under the Gear header says

local function MakeSlotCell(parent)
    local c = CreateFrame("Button", nil, parent)
    c:SetHeight(SLOT_H)
    local hl = c:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
    -- upgrade mark: green wash behind the cell and "+12%" on the right
    c.upBg = c:CreateTexture(nil, "BACKGROUND"); c.upBg:SetAllPoints(); c.upBg:SetColorTexture(0.2, 1, 0.3, 0.13)
    c.upText = c:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    c.upText:SetPoint("TOPRIGHT", -4, -3); c.upText:SetTextColor(0.3, 1, 0.4)
    c.upPrice = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.upPrice:SetPoint("BOTTOMRIGHT", -4, 3)
    c.border = c:CreateTexture(nil, "BORDER")
    c.border:SetSize(SLOT_ICON + 2, SLOT_ICON + 2); c.border:SetPoint("LEFT", 2, 0)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(SLOT_ICON, SLOT_ICON); c.icon:SetPoint("CENTER", c.border, "CENTER")
    c.name = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.name:SetPoint("TOPLEFT", c.border, "TOPRIGHT", 6, -2); c.name:SetPoint("RIGHT", -4, 0)
    c.name:SetJustifyH("LEFT"); c.name:SetWordWrap(false)
    c.sub = c:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    c.sub:SetPoint("BOTTOMLEFT", c.border, "BOTTOMRIGHT", 6, 2); c.sub:SetPoint("RIGHT", -4, 0)
    c.sub:SetJustifyH("LEFT"); c.sub:SetWordWrap(false)
    c:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if not GameTooltip:SetInventoryItem("player", self.slotID) then
            local id = GetInventoryItemID and GetInventoryItemID("player", self.slotID)
            if id then GameTooltip:SetItemByID(id)   -- (the ammo slot on Forever)
            else GameTooltip:SetText(self.label .. ": empty", 0.6, 0.6, 0.6) end
        end
        local up = upgrades[self.slotID]
        if up then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Vendor upgrade: " .. up.link .. (up.pct and (" (+" .. up.pct .. "%)") or " (slot is empty)"), 0.3, 1, 0.4)
            GameTooltip:AddLine("Sold by " .. up.vendor.name .. (up.vendor.sub and (" <" .. up.vendor.sub .. ">") or "")
                .. (" at %.1f, %.1f"):format(up.vendor.x, up.vendor.y), 1, 1, 1)
            local price, exact = PriceText(up.id)
            if price then
                GameTooltip:AddLine("Price: " .. price .. (exact and "" or "  |cff9d9d9d(estimate - exact once you've opened this vendor)|r"), 1, 1, 1)
            end
            GameTooltip:AddLine("Click: mark the vendor on the map", 0.3, 1, 0.4)
        end
        GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
    -- click: mark the upgrade's vendor; shift-click links the item in chat, like the character sheet
    c:SetScript("OnClick", function(self)
        local link = GetInventoryItemLink("player", self.slotID)
        if IsModifiedClick("CHATLINK") then
            if link then ChatEdit_InsertLink(link) end
            return
        end
        local up = upgrades[self.slotID]
        if up then
            local price = PriceText(up.id)
            MarkAt(up.vendor, up.link .. (price and (" (" .. price .. ")") or ""))
        end
    end)
    return c
end

-- r, g, b for an item quality. (Forever has no global GetItemQualityColor, so try the newer API,
-- then the game's colour table, then the standard colours.)
local QUALITY_RGB = {
    [0] = { 0.62, 0.62, 0.62 }, [1] = { 1, 1, 1 }, [2] = { 0.12, 1, 0 }, [3] = { 0, 0.44, 0.87 },
    [4] = { 0.64, 0.21, 0.93 }, [5] = { 1, 0.5, 0 }, [6] = { 0.9, 0.8, 0.5 }, [7] = { 0, 0.8, 1 },
}
local function QualityColor(q)
    local f = (C_Item and C_Item.GetItemQualityColor) or _G.GetItemQualityColor
    if f then
        local ok, r, g, b = pcall(f, q)
        if ok and r then return r, g, b end
    end
    local c = _G.ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    if c and c.r then return c.r, c.g, c.b end
    c = QUALITY_RGB[q] or QUALITY_RGB[1]
    return c[1], c[2], c[3]
end

-- The item link in an equipment slot. The ammo slot gives no link on Forever, only an item ID,
-- so fall back to the ID (as "item:<id>", which GetItemInfo accepts too).
local function SlotLink(slotID)
    local link = GetInventoryItemLink("player", slotID)
    if link then return link end
    local id = GetInventoryItemID and GetInventoryItemID("player", slotID)
    if id then return select(2, GetInfo(id)) or ("item:" .. id) end
end

-- fill a slot cell; returns the item level (nil when empty or not loaded)
local function FillSlot(c, name)
    local info = SlotInfo(name)
    c.slotID, c.label = info.id, SLOT_LABEL[name] or name
    local up = upgrades[info.id]
    c.upBg:SetShown(up and true or false)
    c.upText:SetText(up and (up.pct and ("+" .. up.pct .. "%") or "upgrade") or "")
    c.name:SetPoint("RIGHT", up and -50 or -4, 0)
    local price = up and PriceText(up.id)
    c.upPrice:SetText(price or "")
    c.sub:SetPoint("RIGHT", price and -(c.upPrice:GetStringWidth() + 8) or -4, 0)
    local link = SlotLink(info.id)
    if not link then
        c.icon:SetTexture(info.empty or "Interface\\PaperDoll\\UI-Backpack-EmptySlot")
        c.icon:SetDesaturated(false)
        c.border:SetColorTexture(0.25, 0.25, 0.28, 1)
        c.name:SetText(c.label); c.name:SetTextColor(0.5, 0.5, 0.5)
        c.sub:SetText("empty")
        return nil
    end
    c.icon:SetTexture(GetInventoryItemTexture("player", info.id) or select(10, GetInfo(link))
        or "Interface\\Icons\\INV_Misc_QuestionMark")
    c.icon:SetDesaturated(false)
    local itemName, _, quality, ilvl = GetInfo(link)
    quality = (GetInventoryItemQuality and GetInventoryItemQuality("player", info.id)) or quality or 1
    local r, g, b = QualityColor(quality)
    c.border:SetColorTexture(r, g, b, 1)
    c.name:SetText(itemName or link:match("%[(.-)%]") or "?"); c.name:SetTextColor(r, g, b)
    local parts = { c.label }
    if name == "AmmoSlot" then
        -- ammo: how many are left (in the slot's stack plus your bags/quiver)
        local count = GetInventoryItemCount and GetInventoryItemCount("player", info.id)
        if count then parts[#parts + 1] = "|cffffffff" .. count .. " left|r" end
    elseif ilvl and ilvl > 0 then
        parts[#parts + 1] = "ilvl " .. ilvl
    end
    local cur, max
    if GetInventoryItemDurability then cur, max = GetInventoryItemDurability(info.id) end
    if cur and max and max > 0 and cur < max then
        local pct = math.floor(cur / max * 100 + 0.5)
        local col = pct <= 20 and "|cffff4040" or (pct <= 50 and "|cffffd200" or "|cffbbbbbb")
        parts[#parts + 1] = col .. "durability " .. pct .. "%|r"
    end
    c.sub:SetText(table.concat(parts, "  -  "))
    return ilvl
end

---------------------------------------------------------------------------
-- Vendor upgrade search: gear sold by vendors in your current zone that scores higher for you
-- (same scoring as the "P13: upgrade" tooltips, from CharProgress.lua) than what's in its slot.
-- QuestieDB knows who sells each item; its item list is indexed once per session, a few
-- hundred items per frame, then every search only looks at that short list.
---------------------------------------------------------------------------

local vendorGear          -- { { id, req, vendors }, ... } armor and weapons that some vendor sells
local indexing = false
local searchToken = 0     -- a newer search (or an equipment change) cancels an older one

-- the zone map containing a map (a city or zone; sub-zone maps are walked up to it)
local zoneCache = {}
local function ZoneOf(uiMap)
    if not uiMap then return nil end
    local hit = zoneCache[uiMap]
    if hit then return hit[1], hit[2] end
    local start = uiMap
    local info = C_Map.GetMapInfo(uiMap)
    local zoneType = (Enum and Enum.UIMapType and Enum.UIMapType.Zone) or 3
    while info and info.mapType and info.mapType > zoneType and info.parentMapID and info.parentMapID ~= 0 do
        uiMap = info.parentMapID
        info = C_Map.GetMapInfo(uiMap)
    end
    zoneCache[start] = { uiMap, info and info.name }
    return uiMap, info and info.name
end

local function BuildVendorGear(done)
    if vendorGear then return done() end
    local lib = _G.LibQuestieDB
    if not (lib and lib.Item and lib.Item.GetAllIds and lib.Item.Get) then return done("Needs the QuestieDB addon.") end
    if indexing then return end
    indexing = true
    local ids, Get, list, i = lib.Item.GetAllIds(), lib.Item.Get, {}, 1
    local function Step()
        local stop = math.min(i + 399, #ids)
        for j = i, stop do
            local id = ids[j]
            local okV, vendors = pcall(Get, id, "vendors")
            if okV and type(vendors) == "table" and #vendors > 0 then
                local _, cls = pcall(Get, id, "class")
                if cls == 2 or cls == 4 then   -- weapon, armor
                    local _, req = pcall(Get, id, "requiredLevel")
                    list[#list + 1] = { id = id, req = tonumber(req) or 0, vendors = vendors }
                end
            end
        end
        i = stop + 1
        upgradeState.status = ("Reading vendor lists... %d%%"):format(math.floor(i / math.max(#ids, 1) * 100))
        if page and page:IsVisible() then Refresh() end
        if i <= #ids then C_Timer.After(0, Step) else vendorGear, indexing = list, false; done() end
    end
    Step()
end

-- the game colours what you can't use red on the tooltip (armor type, weapon skill, class)
local function IsRed(c) return c and c.r and c.r > 0.9 and c.g < 0.25 and c.b < 0.25 end
local function CanUse(link)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return true end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, link)
    if not ok or not data or not data.lines then return true end
    for _, l in ipairs(data.lines) do
        if IsRed(l.leftColor) or IsRed(l.rightColor) then return false end
    end
    return true
end

-- a friendly vendor of this NPC list standing in zone map `zone` (nearest to you), or nil
local function VendorInZone(vendors, zone)
    local lib = _G.LibQuestieDB
    local Get = lib.Npc.Get
    local myFaction = (UnitFactionGroup("player") or ""):sub(1, 1)
    local areaMap = ns.LoadAreaMap and ns.LoadAreaMap() or {}
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    local myCont, myPos
    if pos then myCont, myPos = C_Map.GetWorldPosFromMapPos(map, pos) end
    local best
    for _, npcID in ipairs(vendors) do
        local _, friendly = pcall(Get, npcID, "friendlyToFaction")
        local _, spawns = pcall(Get, npcID, "spawns")
        if type(friendly) == "string" and friendly:find(myFaction, 1, true) and type(spawns) == "table" then
            for area, points in pairs(spawns) do
                local uiMap = areaMap[area]
                if uiMap and uiMap ~= 0 and ZoneOf(uiMap) == zone then
                    for _, pt in ipairs(points) do
                        if pt[1] and pt[2] and pt[1] >= 0 then
                            local _, name = pcall(Get, npcID, "name")
                            local _, sub = pcall(Get, npcID, "subName")
                            local c = { name = name or "?", sub = type(sub) == "string" and sub or nil,
                                        uiMap = uiMap, x = pt[1], y = pt[2], dist = math.huge }
                            local cont, wpos = C_Map.GetWorldPosFromMapPos(uiMap, CreateVector2D(pt[1] / 100, pt[2] / 100))
                            if myCont and cont == myCont and wpos then
                                local dx, dy = wpos.x - myPos.x, wpos.y - myPos.y
                                c.dist = math.sqrt(dx * dx + dy * dy)
                            end
                            if not best or c.dist < best.dist then best = c end
                        end
                    end
                end
            end
        end
    end
    if best and best.dist == math.huge then best.dist = nil end
    return best
end

local function SearchUpgrades()
    if not ns.GearScore then
        upgradeState.status = "Needs the gear scoring from the Progression section (CharProgress.lua)."; Refresh(); return
    end
    searchToken = searchToken + 1
    local token = searchToken
    wipe(upgrades)
    upgradeState.status = "Searching..."
    Refresh()
    BuildVendorGear(function(err)
        if token ~= searchToken then return end
        if err then upgradeState.status = err; Refresh(); return end
        local zone, zoneName = ZoneOf(C_Map.GetBestMapForUnit("player"))
        upgradeState.zone = zoneName
        if not zone then upgradeState.status = "Can't tell which zone you're in."; Refresh(); return end
        -- 1) items you're high enough level for, sold in this zone
        local lvl, cands = UnitLevel("player"), {}
        for _, it in ipairs(vendorGear) do
            if it.req <= lvl then
                local v = VendorInZone(it.vendors, zone)
                if v then cands[#cands + 1] = { id = it.id, vendor = v }; GetInfo(it.id) end
            end
        end
        -- 2) once the client has the items loaded (a few tries), score them against what you wear
        local tries = 0
        local function Score()
            if token ~= searchToken then return end
            tries = tries + 1
            local pending = false
            for _, c in ipairs(cands) do
                if not c.done then
                    local _, link, _, _, _, _, _, _, loc = GetInfo(c.id)
                    if not link then pending = true
                    else
                        c.link, c.loc = link, loc
                        c.score = ns.GearScore(link)
                        if c.score == nil then pending = true else c.done = true end
                    end
                end
            end
            if pending and tries < 5 then C_Timer.After(1, Score); upgradeState.status = "Searching... (loading items)"; Refresh(); return end

            local slotsOf, dual = ns.GearSlotsOf or {}, ns.CanDualWield and ns.CanDualWield()
            local function Equipped(inv)
                local l = GetInventoryItemLink("player", inv)
                return l and (ns.GearScore(l) or 0), l and select(9, GetInfo(l))
            end
            local mainScore, mainLoc = Equipped(16)
            for _, c in ipairs(cands) do
                local slots = c.done and c.loc and slotsOf[c.loc]
                if slots and c.score > 0 and CanUse(c.link) then
                    for _, inv in ipairs(slots) do
                        local skip = (inv == 17 and c.loc == "INVTYPE_WEAPON" and not dual)
                            or (inv == 17 and mainLoc == "INVTYPE_2HWEAPON")
                        if not skip then
                            local worst = Equipped(inv)
                            if c.loc == "INVTYPE_2HWEAPON" then worst = (mainScore or 0) + (Equipped(17) or 0) end
                            local empty = worst == nil
                            worst = worst or 0
                            if c.score > worst * (ns.GearUpgradeFactor or 1.05) + 0.5 then
                                local pct = (not empty and worst > 0) and math.floor((c.score / worst - 1) * 100 + 0.5) or nil
                                local old = upgrades[inv]
                                if not old or c.score > old.score then
                                    upgrades[inv] = { id = c.id, link = c.link, score = c.score, pct = pct, vendor = c.vendor }
                                end
                            end
                        end
                    end
                end
            end
            -- a ring/trinket/one-hander can be the best pick for both of its slots: keep it in one
            for _, pair in ipairs({ { 11, 12 }, { 13, 14 }, { 16, 17 } }) do
                local a, b = upgrades[pair[1]], upgrades[pair[2]]
                if a and b and a.link == b.link then
                    if (a.pct or 999) >= (b.pct or 999) then upgrades[pair[2]] = nil else upgrades[pair[1]] = nil end
                end
            end
            local n = 0
            for _ in pairs(upgrades) do n = n + 1 end
            upgradeState.status = n > 0
                and ("|cff4dff66%d slot%s can be upgraded from vendors in %s|r - click a green slot to mark the vendor."):format(n, n == 1 and "" or "s", zoneName or "this zone")
                or ("No vendor in %s sells an upgrade for you (%d pieces of gear checked)."):format(zoneName or "this zone", #cands)
            Refresh()
        end
        Score()
    end)
end

local gear   -- { header, cells = { [slotName] = cell } }

local function RefreshGear(y)
    if not gear then
        gear = { header = MakeHeader("Gear", "gearFolded", "gear"), cells = {} }
        gear.search = MarkButton(content, "Search for upgrades", "Search vendors for upgrades",
            "Looks through the gear sold by vendors in the zone you're in (friendly to you, your level or lower, "
            .. "that you can use) and scores it like the P13 upgrade tooltips do. Slots where a vendor has "
            .. "something better turn green; click one to mark that vendor on the map.\n\nNeeds QuestieDB. "
            .. "The first search of a session takes a few seconds.", SearchUpgrades)
        gear.search:SetWidth(150)
        gear.status = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        gear.status:SetJustifyH("LEFT")
    end
    local all = {}
    for _, list in ipairs({ GEAR_LEFT, GEAR_RIGHT, GEAR_WEAPONS }) do
        for _, name in ipairs(list) do
            if SlotInfo(name) then
                all[#all + 1] = name
                gear.cells[name] = gear.cells[name] or MakeSlotCell(content)
            end
        end
    end

    -- header summary: average item level of what's worn, and how many slots are empty
    local sum, n, empty = 0, 0, 0
    for _, name in ipairs(all) do
        if not COSMETIC[name] then
            local link = GetInventoryItemLink("player", SlotInfo(name).id)
            if link then
                local ilvl = select(4, GetInfo(link))
                if ilvl and ilvl > 0 then sum, n = sum + ilvl, n + 1 end
            elseif not (name == "SecondaryHandSlot" and GetInventoryItemLink("player", SlotInfo("MainHandSlot").id)
                        and select(9, GetInfo(GetInventoryItemLink("player", SlotInfo("MainHandSlot").id))) == "INVTYPE_2HWEAPON") then
                empty = empty + 1   -- (an empty off hand next to a two-hander isn't missing anything)
            end
        end
    end
    local nUp = 0
    for _ in pairs(upgrades) do nUp = nUp + 1 end
    local summary = (n > 0 and ("avg item level " .. math.floor(sum / n + 0.5)) or "nothing equipped")
        .. (empty > 0 and ("  -  " .. empty .. " empty") or "")
        .. (nUp > 0 and ("  -  |cff4dff66" .. nUp .. " upgrade" .. (nUp == 1 and "" or "s") .. "|r") or "")
    local folded
    folded, y = gear.header:Place(y, summary)
    gear.search:SetShown(not folded); gear.status:SetShown(not folded)
    if folded then
        for _, c in pairs(gear.cells) do c:Hide() end
        return y
    end
    gear.search:ClearAllPoints(); gear.search:SetPoint("TOPLEFT", 0, y)
    gear.status:ClearAllPoints()
    gear.status:SetPoint("LEFT", gear.search, "RIGHT", 8, 0); gear.status:SetPoint("RIGHT", content, "RIGHT", 0, 0)
    gear.status:SetText(upgradeState.status or "|cff9d9d9dFinds better gear sold in this zone.|r")
    gear.status:SetWordWrap(true)
    if gear.status.SetMaxLines then gear.status:SetMaxLines(2) end
    y = y - ROW_H - 8

    local colW = math.floor((contentW - 6) / 2)
    local function Column(list, x, top)
        local cy = top
        for _, name in ipairs(list) do
            local c = gear.cells[name]
            if c then
                c:ClearAllPoints(); c:SetPoint("TOPLEFT", x, cy); c:SetWidth(colW)
                FillSlot(c, name); c:Show()
                cy = cy - SLOT_H
            end
        end
        return cy
    end
    local yl = Column(GEAR_LEFT, 0, y)
    local yr = Column(GEAR_RIGHT, colW + 6, y)
    y = math.min(yl, yr) - 6
    -- weapons: main hand / off hand side by side, ranged / ammo under them
    local wl, wr = {}, {}
    for _, name in ipairs(GEAR_WEAPONS) do
        if WEAPON_RIGHT[name] then wr[#wr + 1] = name else wl[#wl + 1] = name end
    end
    yl = Column(wl, 0, y)
    yr = Column(wr, colW + 6, y)
    return math.min(yl, yr)
end

---------------------------------------------------------------------------
-- Professions: each one you've learned - rank, skill bar, what's next, and a tip for where you are.
-- Skill and cap come from the game (GetProfessionInfo via ProfCap.lua). The tips below are
-- classic guide knowledge (skill ranges, rank requirements), NOT yet confirmed for WoW Forever.
-- Recipe counts are recorded whenever you open a profession window.
---------------------------------------------------------------------------

local RANK_BY_CAP = { [75] = "Apprentice", [150] = "Journeyman", [225] = "Expert", [300] = "Artisan", [375] = "Master" }
-- the next rank after a cap: name, skill needed, character level needed, and how you get it if not from a trainer
local NEXT_RANK = {
    [75]  = { "Journeyman", 50, 10 },
    [150] = { "Expert", 125, 20 },
    [225] = { "Artisan", 200, 35 },
}
local NEXT_RANK_SPECIAL = {   -- skillLine -> cap -> how that rank is learned
    [356] = { [150] = "a book: \"Expert Fishing - The Bass and You\" from Old Man Heming, Booty Bay",
              [225] = "a quest from Nat Pagle, Dustwallow Marsh (needs skill 225)" },
    [185] = { [150] = "a book: \"Expert Cookbook\" from Shandrina (Ashenvale) or Wulmort Jinglepocket (Ironforge)",
              [225] = "a quest from Dirge Quikcleave, Gadgetzan (needs skill 225, level 35)" },
    [129] = { [150] = "a book: \"Expert First Aid - Under Wraps\" from Deneb Walker (Arathi) or Balai Lok'Wein (Dustwallow)",
              [225] = "the quest \"Triage\" from Doctor Gustaf VanHowzen (Theramore) or Gregory Victor (Hammerfall)" },
}

-- Where to level gathering at your skill: { up to skill, what, where }
local GATHER_TIPS = {
    [186] = {   -- Mining
        { 65,  "Copper",           "Elwynn Forest, Dun Morogh, Durotar, Mulgore" },
        { 125, "Tin",              "Westfall, Redridge, Darkshore, The Barrens" },
        { 175, "Iron & Silver",    "Arathi Highlands, Desolace, Stranglethorn Vale" },
        { 245, "Mithril & Truesilver", "Badlands, Searing Gorge, Tanaris, Hinterlands" },
        { 300, "Thorium",          "Un'Goro Crater, Burning Steppes, Winterspring" },
    },
    [182] = {   -- Herbalism
        { 70,  "Peacebloom, Silverleaf, Earthroot", "any starting zone" },
        { 115, "Mageroyal, Briarthorn, Bruiseweed", "Westfall, Darkshore, The Barrens" },
        { 170, "Kingsblood, Liferoot, Wild Steelbloom", "Wetlands, Hillsbrad, Stonetalon" },
        { 230, "Fadeleaf, Goldthorn, Khadgar's Whisker", "Arathi Highlands, Stranglethorn, Swamp of Sorrows" },
        { 300, "Sungrass, Golden Sansam, Dreamfoil", "Feralas, Un'Goro Crater, Felwood" },
    },
    [356] = {   -- Fishing
        { 75,  "fish anywhere",  "starting zones' lakes and rivers" },
        { 150, "fish anywhere",  "Westfall, Redridge, The Barrens, Wetlands" },
        { 225, "fish anywhere",  "Stranglethorn Vale, Desolace, Dustwallow Marsh" },
        { 300, "fish anywhere",  "Tanaris, Feralas, Azshara" },
    },
}

-- First Aid: the bandage to make at each skill (needs skill, name, cloth)
local BANDAGES = {
    { 1, "Linen Bandage", "Linen Cloth" }, { 40, "Heavy Linen Bandage", "Linen Cloth" },
    { 80, "Wool Bandage", "Wool Cloth" }, { 115, "Heavy Wool Bandage", "Wool Cloth" },
    { 150, "Silk Bandage", "Silk Cloth" }, { 180, "Heavy Silk Bandage", "Silk Cloth" },
    { 210, "Mageweave Bandage", "Mageweave Cloth" }, { 240, "Heavy Mageweave Bandage", "Mageweave Cloth" },
    { 260, "Runecloth Bandage", "Runecloth" }, { 290, "Heavy Runecloth Bandage", "Runecloth" },
}

local GATHERING = { [186] = true, [182] = true, [393] = true }
local SECONDARY_PROF = { [356] = true, [185] = true, [129] = true }

-- highest beast level you can skin (classic rule: up to level 10 = skill (level-10)*10, else level*5)
local function SkinLevel(skill)
    if skill >= 100 then return math.floor(skill / 5) end
    return math.min(math.floor(skill / 10) + 10, 20)
end

-- tip lines for one profession (plain strings, colour codes allowed)
local function ProfTips(p)
    local out = {}
    local lvl = UnitLevel("player")
    -- what's next for the rank
    local nr = NEXT_RANK[p.max]
    if nr then
        local how = NEXT_RANK_SPECIAL[p.skillLine] and NEXT_RANK_SPECIAL[p.skillLine][p.max]
        local ready = p.level >= nr[2] and lvl >= nr[3]
        local need = {}
        if p.level < nr[2] then need[#need + 1] = "skill " .. nr[2] end
        if lvl < nr[3] then need[#need + 1] = "level " .. nr[3] end
        out[#out + 1] = (ready and "|cff4dff66" or "|cffffd200") .. "Next rank: " .. nr[1]
            .. (ready and " - you can learn it now" or (" - needs " .. table.concat(need, " and "))) .. "|r"
            .. (how and ("\n    |cff9d9d9dLearned from " .. how .. "|r") or "")
    elseif p.level >= p.max then
        out[#out + 1] = "|cff4dff66Maxed out.|r"
    end
    -- where/what at your skill
    local tips = GATHER_TIPS[p.skillLine]
    if tips then
        for _, t in ipairs(tips) do
            if p.level < t[1] then
                out[#out + 1] = (p.skillLine == 356 and "Fish in: " or (t[2] .. ": ")) .. t[3]
                    .. "  |cff9d9d9d(good until about " .. t[1] .. ")|r"
                break
            end
        end
    end
    if p.skillLine == 393 then
        out[#out + 1] = "You can skin beasts up to about level " .. SkinLevel(p.level) .. "."
    end
    if p.skillLine == 129 then
        local best
        for _, b in ipairs(BANDAGES) do if p.level >= b[1] then best = b end end
        local nextB
        for _, b in ipairs(BANDAGES) do if p.level < b[1] then nextB = b; break end end
        if best then out[#out + 1] = "Best bandage: " .. best[2] .. " (" .. best[3] .. ")" end
        if nextB then out[#out + 1] = "|cff9d9d9dNext: " .. nextB[2] .. " at " .. nextB[1] .. "|r" end
    end
    -- crafting: recipes recorded from the profession window
    if not GATHERING[p.skillLine] and p.skillLine ~= 356 then
        local rec = Picks().recipes and Picks().recipes[p.name]
        if rec then
            out[#out + 1] = ("Recipes known: %d%s"):format(rec.known,
                rec.canMake and rec.canMake > 0 and ("  -  |cff4dff66%d you can make now|r"):format(rec.canMake) or "")
        else
            out[#out + 1] = "|cff9d9d9dOpen the " .. p.name .. " window once to record your recipes.|r"
        end
    end
    return out
end

-- record recipe counts while a profession window is open (old TradeSkill / Craft API, or C_TradeSkillUI)
local function RecordRecipes()
    local name, known, canMake
    -- newer profession window (C_TradeSkillUI)
    local T = C_TradeSkillUI
    if T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.IsTradeSkillReady and T.IsTradeSkillReady() then
        local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
        name = info and info.professionName
        if not name and T.GetTradeSkillLine then name = select(2, T.GetTradeSkillLine()) end
        if name and not (T.IsTradeSkillLinked and T.IsTradeSkillLinked()) then   -- (not someone else's linked window)
            known, canMake = 0, 0
            for _, id in ipairs(T.GetAllRecipeIDs() or {}) do
                local r = T.GetRecipeInfo(id)
                if r and r.learned then
                    known = known + 1
                    if (r.numAvailable or 0) > 0 then canMake = canMake + 1 end
                end
            end
        else
            name = nil
        end
    end
    if not name and GetTradeSkillLine and GetNumTradeSkills then
        local n = GetTradeSkillLine()
        if n and n ~= "UNKNOWN" then
            name, known, canMake = n, 0, 0
            for i = 1, GetNumTradeSkills() do
                local _, kind, avail = GetTradeSkillInfo(i)
                if kind and kind ~= "header" and kind ~= "subheader" then
                    known = known + 1
                    if (avail or 0) > 0 then canMake = canMake + 1 end
                end
            end
        end
    end
    if name then
        local r = Picks()
        r.recipes = r.recipes or {}
        r.recipes[name] = { known = known, canMake = canMake, t = time() }
    end
end
local function RecordCrafts()   -- Enchanting uses the Craft window in classic
    if not (GetCraftDisplaySkillLine and GetNumCrafts) then return end
    local name = GetCraftDisplaySkillLine()
    if not name then return end
    local known, canMake = 0, 0
    for i = 1, GetNumCrafts() do
        local _, _, kind, avail = GetCraftInfo(i)
        if kind and kind ~= "header" then
            known = known + 1
            if (avail or 0) > 0 then canMake = canMake + 1 end
        end
    end
    local r = Picks()
    r.recipes = r.recipes or {}
    r.recipes[name] = { known = known, canMake = canMake, t = time() }
end

local profs   -- { header, note, blocks = { [i] = block } }

local function MakeProfBlock()
    local b = {}
    b.icon = content:CreateTexture(nil, "ARTWORK"); b.icon:SetSize(22, 22)
    b.name = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.rank = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    b.bar = CreateFrame("StatusBar", nil, content)
    b.bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    b.bar:SetHeight(12)
    local bg = b.bar:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.5)
    b.barText = b.bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.barText:SetPoint("CENTER")
    b.trainer = MarkButton(content, "Trainer", "Mark nearest trainer",
        "Puts the map waypoint on the closest trainer who can teach your next rank of this profession.",
        function() if b.prof and ns.GuideToProfTrainer then ns.GuideToProfTrainer(b.prof) end end)
    b.trainer:SetWidth(70)
    -- Mining only: where to smelt (shown in RefreshProfs)
    b.forge = MarkButton(content, "Forge", "Mark nearest forge",
        "Puts the map waypoint on the closest forge, where you can smelt ore. Prefers a forge in a town of your side.",
        function() if ns.GuideToForge then ns.GuideToForge() end end)
    b.forge:SetWidth(60)
    b.tips = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.tips:SetJustifyH("LEFT"); b.tips:SetSpacing(2)
    b.all = { b.icon, b.name, b.rank, b.bar, b.trainer, b.forge, b.tips }
    return b
end

local function RefreshProfs(y)
    if not profs then
        profs = { header = MakeHeader("Professions", "profsFolded", "profs"), blocks = {} }
        profs.note = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        profs.note:SetJustifyH("LEFT")
    end
    local list = ns.ProfessionList and ns.ProfessionList() or {}
    -- primaries first, then secondaries (fishing, cooking, first aid)
    table.sort(list, function(a, b)
        local sa, sb = SECONDARY_PROF[a.skillLine] and 1 or 0, SECONDARY_PROF[b.skillLine] and 1 or 0
        if sa ~= sb then return sa < sb end
        return a.name < b.name
    end)
    -- no header summary: the section itself already shows each profession's skill
    local folded
    folded, y = profs.header:Place(y)
    profs.note:SetShown(not folded)
    if folded then
        for _, b in ipairs(profs.blocks) do for _, w in ipairs(b.all) do w:Hide() end end
        return y
    end

    for i, p in ipairs(list) do
        local b = profs.blocks[i] or MakeProfBlock()
        profs.blocks[i] = b
        b.prof = p
        b.icon:ClearAllPoints(); b.icon:SetPoint("TOPLEFT", 2, y - 2)
        b.icon:SetTexture(p.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        b.name:ClearAllPoints(); b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, 0)
        b.name:SetText(p.name)
        b.rank:ClearAllPoints(); b.rank:SetPoint("LEFT", b.name, "RIGHT", 6, 0)
        b.rank:SetText(RANK_BY_CAP[p.max] or "")
        b.trainer:ClearAllPoints(); b.trainer:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
        local isMining = p.skillLine == 186
        b.forge:ClearAllPoints(); b.forge:SetPoint("RIGHT", b.trainer, "LEFT", -4, 0)
        b.bar:ClearAllPoints()
        b.bar:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 6, 0)
        b.bar:SetPoint("RIGHT", isMining and b.forge or b.trainer, "LEFT", -8, 0)
        b.bar:SetMinMaxValues(0, p.max); b.bar:SetValue(p.level)
        local atCap = p.level >= p.max
        if atCap and NEXT_RANK[p.max] then b.bar:SetStatusBarColor(1, 0.25, 0.25)       -- capped: go train
        elseif p.max - p.level <= 10 and NEXT_RANK[p.max] then b.bar:SetStatusBarColor(1, 0.65, 0.1)
        else b.bar:SetStatusBarColor(0.2, 0.7, 1) end
        b.barText:SetText(p.level .. " / " .. p.max .. (atCap and NEXT_RANK[p.max] and "  - at cap" or ""))
        b.trainer:SetEnabled(NEXT_RANK[p.max] and not (NEXT_RANK_SPECIAL[p.skillLine] and NEXT_RANK_SPECIAL[p.skillLine][p.max]) and true or false)
        y = y - 28
        local tips = ProfTips(p)
        b.tips:ClearAllPoints(); b.tips:SetPoint("TOPLEFT", 30, y); b.tips:SetWidth(contentW - 34)
        b.tips:SetText(table.concat(tips, "\n"))
        for _, w in ipairs(b.all) do w:Show() end
        b.forge:SetShown(isMining)
        y = y - (b.tips:GetStringHeight() or 0) - 10
    end
    for j = #list + 1, #profs.blocks do for _, w in ipairs(profs.blocks[j].all) do w:Hide() end end

    profs.note:ClearAllPoints(); profs.note:SetPoint("TOPLEFT", 4, y); profs.note:SetWidth(contentW - 8)
    profs.note:SetText(#list == 0 and "You haven't learned any professions yet - a class trainer's city has trainers for all of them."
        or "Skill ranges, places and rank requirements are classic guide knowledge, not yet confirmed for WoW Forever.")
    return y - (profs.note:GetStringHeight() or 12) - 4
end

---------------------------------------------------------------------------
-- Class: your talent plan and points, stat priority, trainer, and the class's own supplies
-- (reagents, ammo, soul shards, pet). Plan/talent state comes from Character Progression
-- (ns.ClassSummary in CharProgress.lua). Reagent levels are classic knowledge, NOT yet
-- confirmed for WoW Forever.
---------------------------------------------------------------------------

-- class token -> { { itemID, level you start needing it, what for, vendor = false if no vendor sells it } }
local REAGENTS = {
    MAGE    = { { 17056, 12, "Slow Fall" }, { 17031, 20, "Teleport spells" }, { 17032, 40, "Portal spells" },
                { 17020, 56, "Arcane Brilliance" } },
    PRIEST  = { { 17056, 34, "Levitate" }, { 17028, 48, "Prayer of Fortitude" }, { 17029, 60, "Prayer of Fortitude (rank 2)" } },
    SHAMAN  = { { 17030, 30, "Reincarnation" } },
    PALADIN = { { 17033, 30, "Divine Intervention" }, { 21177, 52, "Greater Blessings" } },
    ROGUE   = { { 5140, 22, "Vanish" }, { 5530, 34, "Blind" } },
    DRUID   = { { 17034, 20, "Rebirth" }, { 17021, 50, "Gift of the Wild" } },
    WARLOCK = { { 6265, 10, "summoning demons, Healthstones, Soulstones", vendor = false } },
}
local PET_HAPPY = { "|cffff4040unhappy|r (does less damage - feed it)", "|cffffd200content|r", "|cff4dff66happy|r" }

-- Custom plan editor: name, main tree, up to 6 stats in order. Saved through ns.SaveCustomPlan
-- (CharProgress.lua), which also makes it your plan.
local MAX_CUSTOM_STATS = 6
local editor
local ConfirmDeletePlan   -- (below)

local function StatName(key)
    for _, s in ipairs(ns.CustomPlanStats or {}) do if s[1] == key then return s[2] end end
    return "(none)"
end

local function DropButton(parent, w)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(w, ROW_H)
    local bg = b:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.07)
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 8, 0); b.text:SetPoint("RIGHT", -20, 0); b.text:SetJustifyH("LEFT")
    local arrow = b:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow"); arrow:SetRotation(-math.pi / 2)
    arrow:SetSize(12, 12); arrow:SetPoint("RIGHT", -5, 0)
    return b
end

local function OpenPlanEditor()
    CloseMenu()
    if not editor then
        local f = CreateFrame("Frame", nil, UIParent)
        f:SetSize(300, 120 + MAX_CUSTOM_STATS * 26 + 40)
        f:SetFrameStrata("DIALOG")
        f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        local bg = f:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.06, 0.06, 0.08, 0.98)
        local edge = f:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
        edge:SetColorTexture(0.28, 0.28, 0.34, 1)
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOPLEFT", 12, -10); title:SetText("Custom plan")
        local function Label(text, y)
            local l = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            l:SetPoint("TOPLEFT", 12, y); l:SetText(text)
            return l
        end
        Label("Name", -38)
        f.name = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        f.name:SetSize(180, 20); f.name:SetPoint("TOPLEFT", 100, -34)
        f.name:SetAutoFocus(false); f.name:SetMaxLetters(40)
        f.name:SetScript("OnEscapePressed", f.name.ClearFocus)
        f.name:SetScript("OnEnterPressed", f.name.ClearFocus)
        Label("Main tree", -66)
        f.tree = DropButton(f, 180); f.tree:SetPoint("TOPLEFT", 96, -62)
        f.tree:SetScript("OnClick", function(self)
            local entries = {}
            for _, n in ipairs(ns.TalentTreeNames and ns.TalentTreeNames() or {}) do
                entries[#entries + 1] = { text = n, value = n, checked = f.treeValue == n }
            end
            ShowList(self, entries, function(v) f.treeValue = v; f.tree.text:SetText(v) end)
        end)
        Label("Stats, most important first", -98)
        f.stats = {}
        for i = 1, MAX_CUSTOM_STATS do
            local n = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            n:SetPoint("TOPLEFT", 16, -118 - (i - 1) * 26); n:SetText(i .. ".")
            local b = DropButton(f, 200); b:SetPoint("TOPLEFT", 36, -114 - (i - 1) * 26)
            b:SetScript("OnClick", function(self)
                local entries = { { text = "|cff9d9d9d(none)|r", value = false, checked = not f.statValues[i] } }
                for _, s in ipairs(ns.CustomPlanStats or {}) do
                    entries[#entries + 1] = { text = s[2], value = s[1], checked = f.statValues[i] == s[1] }
                end
                ShowList(self, entries, function(v)
                    f.statValues[i] = v or nil
                    self.text:SetText(v and StatName(v) or "|cff9d9d9d(none)|r")
                end)
            end)
            f.stats[i] = b
        end
        f.err = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.err:SetPoint("BOTTOMLEFT", 12, 40); f.err:SetTextColor(1, 0.4, 0.4)
        local save = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        save:SetSize(90, 22); save:SetPoint("BOTTOMRIGHT", -12, 10); save:SetText("Save")
        local cancel = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        cancel:SetSize(90, 22); cancel:SetPoint("RIGHT", save, "LEFT", -6, 0); cancel:SetText("Cancel")
        cancel:SetScript("OnClick", function() CloseMenu(); f:Hide() end)
        f.delete = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        f.delete:SetSize(80, 22); f.delete:SetPoint("BOTTOMLEFT", 12, 10); f.delete:SetText("Delete")
        f.delete:SetScript("OnClick", function() CloseMenu(); ConfirmDeletePlan(strtrim(f.name:GetText() or "")) end)
        save:SetScript("OnClick", function()
            local stats, seen = {}, {}
            for i = 1, MAX_CUSTOM_STATS do
                local v = f.statValues[i]
                if v and not seen[v] then stats[#stats + 1] = v; seen[v] = true end
            end
            if #stats == 0 then f.err:SetText("Pick at least one stat."); return end
            if ns.SaveCustomPlan then
                ns.SaveCustomPlan({ name = strtrim(f.name:GetText() or ""), tree = f.treeValue, stats = stats })
            end
            CloseMenu(); f:Hide()
            Refresh()
        end)
        f:SetScript("OnHide", CloseMenu)
        editor = f
    end
    -- fill from the saved custom plan (or empty)
    local _, _, c = ns.PlanOptions and ns.PlanOptions()
    c = type(c) == "table" and c or {}
    editor.name:SetText(c.name or "")
    local trees = ns.TalentTreeNames and ns.TalentTreeNames() or {}
    editor.treeValue = c.tree or trees[1]
    editor.tree.text:SetText(editor.treeValue or "?")
    editor.statValues = {}
    for i = 1, MAX_CUSTOM_STATS do
        local v = c.stats and c.stats[i]
        editor.statValues[i] = v
        editor.stats[i].text:SetText(v and StatName(v) or "|cff9d9d9d(none)|r")
    end
    editor.err:SetText("")
    editor.delete:SetShown(type(c.stats) == "table" and #c.stats > 0)   -- only for a plan that exists
    -- the P13 window closes while you make your plan; the editor opens in the middle of the screen
    if ns.optionsFrame then ns.optionsFrame:Hide() end
    editor:ClearAllPoints()
    editor:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    editor:Show()
end

-- "Delete your custom plan?" (Yes / No)
StaticPopupDialogs["P13TWEAKS_DELETE_PLAN"] = {
    text = "Delete your custom plan \"%s\"?\n\nIf it's the plan you're using, P13 goes back to the plan that matches your talents.",
    button1 = YES or "Yes", button2 = NO or "No",
    OnAccept = function()
        if ns.DeleteCustomPlan then ns.DeleteCustomPlan() end
        if editor then editor:Hide() end
        Refresh()
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}
ConfirmDeletePlan = function(name)
    StaticPopup_Show("P13TWEAKS_DELETE_PLAN", (name and name ~= "") and name or "My plan")
end

-- Class > Plan > Change: the built-in plans for your class, your custom plan, and create/edit/delete it
local function ShowPlanMenu(anchor)
    if not ns.PlanOptions then return end
    local list, pick, custom = ns.PlanOptions()
    local entries = {}
    for _, p in ipairs(list) do
        entries[#entries + 1] = { text = p.name .. (p.role and ("  |cff9d9d9d" .. p.role .. "|r") or ""), value = p.index, checked = pick == p.index }
    end
    local hasCustom = type(custom) == "table" and type(custom.stats) == "table" and #custom.stats > 0
    if hasCustom then
        entries[#entries + 1] = { text = "Custom: " .. ((custom.name and custom.name ~= "") and custom.name or "My plan"),
            value = "custom", checked = pick == "custom", sep = true }
    end
    entries[#entries + 1] = { text = "|cffffd200" .. (hasCustom and "Edit custom plan..." or "Create a custom plan...") .. "|r",
        value = "edit", sep = not hasCustom }
    if hasCustom then
        entries[#entries + 1] = { text = "|cffff6060Delete custom plan...|r", value = "delete" }
    end
    ShowList(anchor, entries, function(v)
        if v == "edit" then OpenPlanEditor(); return end
        if v == "delete" then ConfirmDeletePlan(custom.name); return end
        ns.SetPlan(v)
        Refresh()
    end, 300)
end

-- What your class trainer teaches, recorded each time you have a class trainer's window open (the game
-- only lists a trainer's spells while their window is open): every spell/rank with the level it needs,
-- its cost, and whether you know it. Saved per character in Picks().trainer = { list, at (your level), t }.
local recordingTrainer = false

local function IsClassTrainer()
    if IsTradeskillTrainer then
        local ok, trade = pcall(IsTradeskillTrainer)
        if ok then return not trade end
    end
    local className = UnitClass("player") or ""
    local ok, data = pcall(C_TooltipInfo.GetUnit, "npc")
    if ok and data and data.lines then
        for i = 2, math.min(#data.lines, 3) do
            local t = data.lines[i].leftText
            if type(t) == "string" and className ~= "" and t:find(className, 1, true) then return true end
        end
    end
    return false
end

-- copy trainer service i's tooltip into s.tip = { {left, right, r, g, b}, ... } (and s.spellID if the game gives it)
local scanTip
local function TrainerTooltip(i, s)
    local tip = {}
    if C_TooltipInfo and C_TooltipInfo.GetTrainerService then
        local data = C_TooltipInfo.GetTrainerService(i)
        if data and data.lines then
            if type(data.id) == "number" and data.id > 0 then s.spellID = data.id end
            for _, ln in ipairs(data.lines) do
                local c = ln.leftColor
                tip[#tip + 1] = { ln.leftText or "", ln.rightText, c and c.r or 1, c and c.g or 1, c and c.b or 1 }
            end
        end
    end
    if #tip == 0 and GameTooltip.SetTrainerService then
        scanTip = scanTip or CreateFrame("GameTooltip", "P13TweaksTrainerScanTip", UIParent, "GameTooltipTemplate")
        scanTip:SetOwner(UIParent, "ANCHOR_NONE")
        scanTip:SetTrainerService(i)
        for n = 1, scanTip:NumLines() do
            local L, R = _G["P13TweaksTrainerScanTipTextLeft" .. n], _G["P13TweaksTrainerScanTipTextRight" .. n]
            local text = L and L:GetText()
            if text then
                local r, g, b = L:GetTextColor()
                local right = R and R:IsShown() and R:GetText() or nil
                tip[#tip + 1] = { text, right, r, g, b }
            end
        end
        scanTip:Hide()
    end
    if #tip > 0 then s.tip = tip end
end

local lastTrainerRead = 0
local function RecordTrainer(force)
    if recordingTrainer or not (GetNumTrainerServices and GetTrainerServiceInfo) then return end
    -- (changing the filters below makes the game send TRAINER_UPDATE again: don't let that re-read in a loop)
    if not force and GetTime() - lastTrainerRead < 1 then return end
    if not IsClassTrainer() then return end
    recordingTrainer, lastTrainerRead = true, GetTime()
    -- list everything (learned and not-yet-learnable too), then put the window's filters back.
    -- Forever's filters take true/false (a number errors); older clients took 1/0.
    local filters = {}
    local function SetFilter(t, on)
        if not pcall(SetTrainerServiceTypeFilter, t, on) then pcall(SetTrainerServiceTypeFilter, t, on and 1 or 0) end
    end
    if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
        for _, t in ipairs({ "available", "unavailable", "used" }) do
            local ok, v = pcall(GetTrainerServiceTypeFilter, t)
            if ok then filters[t] = (v == true or v == 1); SetFilter(t, true) end
        end
    end
    local KINDS = { available = true, unavailable = true, used = true, header = true }
    local list = {}
    local ok = pcall(function()
        for i = 1, GetNumTrainerServices() do
            -- Forever: name, type, icon, level, rank, category; older clients: name, rank, type
            local name, a, b, c, d = GetTrainerServiceInfo(i)
            local kind, rank, level, icon
            if KINDS[a] then kind, rank, level, icon = a, d, c, b else kind, rank = b, a end
            if not icon and GetTrainerServiceIcon then icon = GetTrainerServiceIcon(i) end
            if name and KINDS[kind] and kind ~= "header" then
                if type(level) ~= "number" then
                    level = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(i) or 0
                end
                local s = {
                    name = name, rank = (type(rank) == "string" and rank ~= "") and rank or nil, used = kind == "used",
                    level = level or 0, icon = icon,
                    cost = GetTrainerServiceCost and GetTrainerServiceCost(i) or 0,
                }
                -- the trainer's hover text, kept so it can be shown away from the trainer (only for spells
                -- still to learn: the ones you know already aren't listed)
                if kind ~= "used" then pcall(TrainerTooltip, i, s) end
                list[#list + 1] = s
            end
        end
    end)
    for t, v in pairs(filters) do SetFilter(t, v) end
    recordingTrainer = false
    if ok and #list > 0 then
        Picks().trainer = { list = list, at = UnitLevel("player"), t = time() }
        if page and page:IsVisible() then Refresh() end
    end
end

-- from the last visit: what you can learn now (not known, level reached), what comes next, total cost
local function TrainerOffer()
    local rec = Picks().trainer
    if not (rec and rec.list) then return nil end
    local lvl = UnitLevel("player")
    local now, cost, nextLevel = {}, 0, nil
    for _, s in ipairs(rec.list) do
        if not s.used then
            if (s.level or 0) <= lvl then
                now[#now + 1] = s; cost = cost + (s.cost or 0)
            elseif not nextLevel or s.level < nextLevel then
                nextLevel = s.level
            end
        end
    end
    local soon = {}
    if nextLevel then
        for _, s in ipairs(rec.list) do
            if not s.used and s.level == nextLevel then soon[#soon + 1] = s end
        end
    end
    table.sort(now, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.name < b.name end)
    return { now = now, cost = cost, nextLevel = nextLevel, soon = soon, at = rec.at }
end

local cls   -- { header, rows = { { label, text, button } }, note, spellRows, spellHeads }

-- one spell drawn like a row of the class trainer window: 36px icon, name (GameFontNormal) with the rank
-- under it, cost at the right (or "Requires level N" in red), and the trainer's own tooltip on hover
local SPELL_ROW_H = 42
local function SpellRow(i)
    cls.spellRows = cls.spellRows or {}
    local b = cls.spellRows[i]
    if b then return b end
    b = CreateFrame("Button", nil, content)
    b:SetHeight(SPELL_ROW_H)
    local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(36, 36); b.icon:SetPoint("LEFT", 2, 0)
    b.name = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.name:SetJustifyH("LEFT"); b.name:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 6, -3)
    b.sub = b:CreateFontString(nil, "OVERLAY", "SystemFont_Shadow_Small")
    b.sub:SetJustifyH("LEFT"); b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -4)
    b.cost = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.cost:SetJustifyH("RIGHT"); b.cost:SetPoint("TOPRIGHT", -4, -6)
    b:SetScript("OnEnter", function(self)
        local s = self.spell
        if not s then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if s.tip then
            for _, ln in ipairs(s.tip) do
                if ln[2] and ln[2] ~= "" then
                    GameTooltip:AddDoubleLine(ln[1], ln[2], ln[3], ln[4], ln[5], 1, 1, 1)
                else
                    GameTooltip:AddLine(ln[1], ln[3], ln[4], ln[5], true)
                end
            end
        elseif s.spellID then
            GameTooltip:SetSpellByID(s.spellID)
        else
            GameTooltip:SetText(s.name, 1, 1, 1)
            if s.rank then GameTooltip:AddLine(s.rank, 0.6, 0.6, 0.6) end
            GameTooltip:AddLine("Visit your trainer again to see its full description here.", 0.6, 0.6, 0.6, true)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cls.spellRows[i] = b
    return b
end

local function SpellHead(i)
    cls.spellHeads = cls.spellHeads or {}
    local h = cls.spellHeads[i]
    if h then return h end
    h = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    h:SetJustifyH("LEFT")
    cls.spellHeads[i] = h
    return h
end

-- lay out a row's spell list from y at x; returns the y below it
local function PlaceSpells(items, x, y, w)
    local nr, nh = 0, 0
    for _, it in ipairs(items or {}) do
        if it.spell then
            nr = nr + 1
            local b, s = SpellRow(nr), it.spell
            b.spell = s
            b:ClearAllPoints(); b:SetPoint("TOPLEFT", x, y); b:SetWidth(w)
            b.icon:SetTexture(s.icon or 134400)   -- (question-mark icon if none was saved)
            b.icon:SetDesaturated(it.tooLow and true or false)
            b.name:SetText(s.name)
            if it.tooLow then b.name:SetTextColor(1, 0.25, 0.25) else b.name:SetTextColor(1, 0.82, 0) end
            b.sub:SetText(s.rank or "")
            if it.tooLow then
                b.cost:SetText(("|cffff4040Requires level %d|r"):format(s.level or 0))
            else
                b.cost:SetText((s.cost or 0) > 0 and Money(s.cost) or "")
            end
            b:Show()
            y = y - SPELL_ROW_H
        else
            nh = nh + 1
            local h = SpellHead(nh)
            h:ClearAllPoints(); h:SetPoint("TOPLEFT", x, y - 6); h:SetWidth(w)
            h:SetText(it.head); h:Show()
            y = y - (h:GetStringHeight() or 12) - 8
        end
    end
    for j = nr + 1, #(cls.spellRows or {}) do cls.spellRows[j]:Hide(); cls.spellRows[j].spell = nil end
    for j = nh + 1, #(cls.spellHeads or {}) do cls.spellHeads[j]:Hide() end
    return y
end

local function ClassRow(i)
    local r = cls.rows[i]
    if r then return r end
    r = {}
    r.label = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.label:SetJustifyH("LEFT"); r.label:SetWidth(84)
    r.text = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.text:SetJustifyH("LEFT")
    r.button = MarkButton(content, "Mark", "", "", function(self) if r.onClick then r.onClick(self) end end)
    r.button:SetWidth(64)
    r.button:SetScript("OnEnter", function(self)
        if not r.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(r.tip[1], 1, 1, 1)
        GameTooltip:AddLine(r.tip[2], nil, nil, nil, true)
        GameTooltip:Show()
    end)
    cls.rows[i] = r
    return r
end

local function RefreshClass(y)
    if not cls then
        cls = { header = MakeHeader("Class", "classFolded", "class"), rows = {} }
        cls.note = content:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        cls.note:SetJustifyH("LEFT")
    end
    local className, token = UnitClass("player")
    local color = (RAID_CLASS_COLORS and token and RAID_CLASS_COLORS[token]) or { r = 1, g = 1, b = 1 }
    local s = ns.ClassSummary and ns.ClassSummary() or {}
    local lvl = UnitLevel("player")

    local summary = ("|cff%02x%02x%02x%s|r"):format(color.r * 255, color.g * 255, color.b * 255, className or "?")
    if s.top then summary = summary .. "  -  " .. s.top end
    if (s.unspent or 0) > 0 then
        summary = summary .. ("  -  |cffffd200%d talent point%s to spend|r"):format(s.unspent, s.unspent == 1 and "" or "s")
    end
    if not TrainerOffer() and s.trainerDue then
        summary = summary .. "  -  |cffffd200trainer|r"
    end
    local folded
    folded, y = cls.header:Place(y, summary)

    -- rows: { label, text, button = { text, tip = {title, text}, onClick } }
    local rows = {}
    rows[#rows + 1] = { "Plan", s.build and (s.build .. (s.role and ("  |cff9d9d9d(" .. s.role .. ")|r") or ""))
        or "|cff9d9d9dNo plan for this class yet.|r",
        button = { "Change", { "Change your plan", "Pick one of the plans for your class, or make your own (a name, a main tree and your stats in order). "
                   .. "Gear scores, upgrade tooltips and the vendor upgrade search all follow your plan." },
                   function(self) ShowPlanMenu(self) end } }
    local talentText
    if lvl < 10 then
        talentText = "|cff9d9d9dTalents start at level 10.|r"
    else
        talentText = ((s.unspent or 0) > 0 and ("|cffffd200%d point%s to spend.|r "):format(s.unspent, s.unspent == 1 and "" or "s") or "All points spent. ")
        if s.next then
            talentText = talentText .. ("Next in your plan: |cffffffff%s|r %d/%d"):format(s.next.name, s.next.have, s.next.target)
                .. (s.next.locked and ("  |cff9d9d9d(needs %d more point%s in its tree first)|r"):format(s.next.locked, s.next.locked == 1 and "" or "s") or "")
        elseif s.custom then
            talentText = talentText .. "|cff9d9d9dYour custom plan doesn't list talents - spend them as you like.|r"
        elseif s.build then
            talentText = talentText .. "|cff4dff66Your plan is complete.|r"
        end
    end
    rows[#rows + 1] = { "Talents", talentText,
        button = lvl >= 10 and { "Talents", { "Open talents", "Opens the game's talent window." }, function()
            if ToggleTalentFrame then ToggleTalentFrame()
            elseif PlayerSpellsUtil and PlayerSpellsUtil.ToggleClassTalentFrame then PlayerSpellsUtil.ToggleClassTalentFrame() end
        end } or nil }
    if s.stats then rows[#rows + 1] = { "Best stats", s.stats } end
    local offer = TrainerOffer()
    local trainerText
    local trainerSpells
    if offer then
        -- the spells themselves are drawn below this text as trainer-window rows (see SpellRow)
        trainerSpells = {}
        if #offer.now > 0 then
            trainerText = ""
            for _, sp in ipairs(offer.now) do trainerSpells[#trainerSpells + 1] = { spell = sp } end
        else
            trainerText = "|cff4dff66Nothing new to learn right now.|r"
        end
        if offer.nextLevel then
            trainerSpells[#trainerSpells + 1] = { head = ("|cff9d9d9dAt level %d:|r"):format(offer.nextLevel) }
            for _, sp in ipairs(offer.soon) do trainerSpells[#trainerSpells + 1] = { spell = sp, tooLow = true } end
        end
        trainerSpells[#trainerSpells + 1] = { head = ("|cff9d9d9d(from your last trainer visit, at level %d)|r"):format(offer.at or 0) }
    else
        trainerText = (s.trainerDue and "|cffffd200New spells are likely waiting|r - you've levelled since your last visit."
            or "Probably up to date.")
            .. "\n|cff9d9d9dTalk to your class trainer once and P13 will list exactly what you can learn.|r"
    end
    rows[#rows + 1] = { "Trainer", trainerText, spells = trainerSpells,
        button = { "Mark", { "Mark nearest class trainer", "Puts the map waypoint on the closest " .. (className or "class") .. " trainer." },
                   function() if ns.GuideToNpc then ns.GuideToNpc("CLASS", (className or "Class") .. " trainer") end end } }
    -- the class's own supplies
    if token == "HUNTER" then
        local ammo = GetInventoryItemCount and GetInventoryItemID and GetInventoryItemID("player", 0)
            and GetInventoryItemCount("player", 0) or 0
        rows[#rows + 1] = { "Ammo", (ammo > 0 and ("%d left"):format(ammo) or "|cffff4040none loaded|r")
            .. (ammo > 0 and ammo < 400 and "  |cffffd200- running low|r" or ""),
            button = { "Mark", { "Mark nearest ammo vendor", "Puts the map waypoint on the closest bowyer, gunsmith or ammo seller." },
                       function() if ns.GuideToAmmo then ns.GuideToAmmo() elseif ns.GuideToNpc then ns.GuideToNpc("AMMO", "Ammo vendor") end end } }
        rows[#rows + 1] = { "Pet trainer", "",
            button = { "Mark", { "Mark nearest pet trainer", "Puts the map waypoint on the closest pet trainer." },
                       function()
                           if ns.GuideToNpc and not ns.GuideToNpc("PET", "Pet trainer") then
                               ns:Print("No pet trainer found for your faction in QuestieDB.")
                           end
                       end } }
        local stableButton = { "Stable", { "Mark nearest stable master", "Puts the map waypoint on the closest stable master, where you can store pets." },
                               function()
                                   if ns.GuideToNpc and not ns.GuideToNpc("STABLE", "Stable master") then
                                       ns:Print("No stable master found for your faction in QuestieDB.")
                                   end
                               end }
        if UnitExists("pet") then
            local happy = GetPetHappiness and GetPetHappiness()
            rows[#rows + 1] = { "Pet", ("%s, level %d"):format(UnitName("pet") or "?", UnitLevel("pet") or 0)
                .. (happy and PET_HAPPY[happy] and (" - " .. PET_HAPPY[happy]) or "")
                .. ((UnitLevel("pet") or 0) < lvl - 3 and "  |cffffd200(falling behind your level)|r" or ""),
                button = stableButton }
        elseif lvl >= 10 then
            rows[#rows + 1] = { "Pet", "|cff9d9d9dNo pet out.|r", button = stableButton }
        end
    end
    for _, rg in ipairs(REAGENTS[token] or {}) do
        local name = GetInfo(rg[1]) or ("item " .. rg[1])
        local have = GetCount and GetCount(rg[1]) or 0
        local needed = lvl >= rg[2]
        local text = ("%s: %s"):format(name, have > 0 and ("|cffffffff" .. have .. "|r") or (needed and "|cffff4040none|r" or "none"))
            .. "  |cff9d9d9d(" .. rg[3] .. (needed and "" or (", from level " .. rg[2])) .. ")|r"
        rows[#rows + 1] = { "Reagent", text, button = rg.vendor ~= false and {
            "Mark", { "Mark nearest vendor", "Puts the map waypoint on the closest vendor (friendly to you) who sells " .. name .. "." },
            function() MarkVendor(rg[1]) end } or nil }
    end

    cls.note:SetShown(not folded)
    if folded then
        for _, r in ipairs(cls.rows) do r.label:Hide(); r.text:Hide(); r.button:Hide() end
        PlaceSpells(nil)
        return y
    end
    local spellItems
    for i, row in ipairs(rows) do
        local r = ClassRow(i)
        r.label:ClearAllPoints(); r.label:SetPoint("TOPLEFT", 4, y - 4)
        r.label:SetText(row[1])
        r.text:ClearAllPoints(); r.text:SetPoint("TOPLEFT", 90, y - 4)
        r.text:SetWidth(contentW - 90 - (row.button and 70 or 4))
        r.text:SetText(row[2])
        if row.button then
            r.button:ClearAllPoints(); r.button:SetPoint("TOPRIGHT", content, "TOPRIGHT", 0, y)
            r.button:SetText(row.button[1]); r.tip, r.onClick = row.button[2], row.button[3]
            r.button:Show()
        else
            r.button:Hide()
        end
        r.label:Show(); r.text:Show()
        y = y - math.max((r.text:GetStringHeight() or 12) + 8, row.button and 24 or 18)
        if row.spells then
            spellItems = row.spells
            y = PlaceSpells(row.spells, 90, y + 2, contentW - 90 - 4) - 6
        end
    end
    if not spellItems then PlaceSpells(nil) end
    for j = #rows + 1, #cls.rows do local r = cls.rows[j]; r.label:Hide(); r.text:Hide(); r.button:Hide() end
    cls.note:ClearAllPoints(); cls.note:SetPoint("TOPLEFT", 4, y - 2); cls.note:SetWidth(contentW - 8)
    cls.note:SetText(REAGENTS[token] and "Reagent levels are classic knowledge, not yet confirmed for WoW Forever." or "")
    return y - (REAGENTS[token] and 16 or 0)
end

-- Progression: the whole former "Character Progression" tab (CharProgress.lua draws it into `holder`).
local progress
local function RefreshProgress(y)
    if not progress then
        progress = { header = MakeHeader("Progression", "progressFolded", "progress"), holder = CreateFrame("Frame", nil, content) }
        progress.holder:SetHeight(10)
    end
    local folded = Picks().progressFolded and true or false
    local h = 0
    if folded or not ns.CharProgressDraw then
        progress.holder:Hide()
    else
        -- drawn before the header is placed, so the header's summary is up to date
        progress.holder:ClearAllPoints()
        progress.holder:SetPoint("TOPLEFT", 0, y - 24)
        progress.holder:Show()
        h = ns.CharProgressDraw(progress.holder, contentW) or 0
    end
    local todo = ns.charProgressTodo
    local _, below = progress.header:Place(y, todo == nil and "" or todo == 0 and "nothing urgent"
        or (todo .. " thing" .. (todo == 1 and "" or "s") .. " to do now"))
    return folded and below or (below - h)
end

Refresh = function()
    if not content then return end
    if not ui then BuildUI() end
    local draw = { class = RefreshClass, progress = RefreshProgress, food = RefreshFood, gear = RefreshGear, profs = RefreshProfs }
    local order = SectionOrder()
    -- small toolbar: "Edit order" switches the sections' move arrows on and off
    if not ui.editOrder then
        local b = CreateFrame("Button", nil, content)
        b:SetSize(80, 16)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        b.text:SetPoint("RIGHT")
        local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.06)
        b:SetScript("OnClick", function() editingOrder = not editingOrder; CloseMenu(); Refresh() end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(editingOrder and "Done reordering" or "Edit order", 1, 1, 1)
            GameTooltip:AddLine(editingOrder and "Hide the move arrows." or "Show arrows on each section's header to move it up or down.", nil, nil, nil, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        b:SetPoint("TOPRIGHT", content, "TOPRIGHT", -4, -2)
        ui.editOrder = b
    end
    ui.editOrder.text:SetText(editingOrder and "|cff4dff66Done|r" or "Edit order")
    local y = -20
    placing.count = #order
    for i, id in ipairs(order) do
        placing.index = i
        y = draw[id](y)
        if i < #order then y = y - SECTION_GAP end
    end
    content:SetHeight(-y + 8)
end
ns.RefreshCharacter = Refresh

ns.customPages.character = function(parent, top, width)
    page = parent
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 16, top)
    scroll:SetPoint("BOTTOMRIGHT", -30, 8)
    content = CreateFrame("Frame", nil, scroll)
    contentW = width - 50
    content:SetSize(contentW, 10)
    scroll:SetScrollChild(content)
    parent:HookScript("OnShow", function() C_Timer.After(0, Refresh) end)
    parent:HookScript("OnHide", function() CloseMenu(); editingOrder = false end)
    if parent:IsVisible() then C_Timer.After(0, Refresh) end
end

---------------------------------------------------------------------------
-- Command, events
---------------------------------------------------------------------------

ns:RegisterCommand("char", "open the Character tab (food and drink)", function()
    local f = ns.optionsFrame
    if f then
        f:Show()
        if ns.SelectOptionsTab then ns.SelectOptionsTab("Character") end
    end
end)

-- refresh while the tab is open: item data arriving, level-ups, bag changes (batched to one per frame)
local pending = false
local ev = CreateFrame("Frame")
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("PLAYER_LEVEL_UP")
ev:RegisterEvent("BAG_UPDATE_DELAYED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:RegisterEvent("UPDATE_INVENTORY_DURABILITY")
ev:RegisterUnitEvent("UNIT_INVENTORY_CHANGED", "player")   -- (ammo being used up)
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_UPDATE")
ev:RegisterEvent("SKILL_LINES_CHANGED")
-- class section: talents, pet, trainer visits (registered only where the client has them)
for _, e in ipairs({ "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
                     "UNIT_PET", "UNIT_HAPPINESS", "TRAINER_CLOSED", "TRAINER_SHOW", "TRAINER_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end
-- profession window events differ between clients (Forever has the newer ones): register what exists
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
                     "TRADE_SKILL_DATA_SOURCE_CHANGED", "CRAFT_SHOW", "CRAFT_UPDATE" }) do
    pcall(ev.RegisterEvent, ev, e)
end

-- remember what this vendor charges for each item (per single item), for the upgrade prices
local function RecordMerchantPrices()
    local n = GetMerchantNumItems and GetMerchantNumItems() or 0
    if n == 0 then return end
    P13TweaksDB.vendorPrices = P13TweaksDB.vendorPrices or {}
    for i = 1, n do
        local id = GetMerchantItemID and GetMerchantItemID(i)
        local price, qty
        if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
            local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
            if ok and type(info) == "table" then price, qty = info.price, info.stackCount end
        end
        if not price and GetMerchantItemInfo then
            local _, _, p, q = GetMerchantItemInfo(i)
            price, qty = p, q
        end
        if id and price and price > 0 then
            P13TweaksDB.vendorPrices[id] = math.floor(price / math.max(qty or 1, 1) + 0.5)
        end
    end
end

ev:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" or event == "MERCHANT_UPDATE" then
        pcall(RecordMerchantPrices)
        return
    end
    if event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
        -- (the list can still be filling in on TRAINER_SHOW: read again a moment later)
        if event == "TRAINER_SHOW" then
            pcall(RecordTrainer, true)
            C_Timer.After(0.3, function() pcall(RecordTrainer, true) end)   -- (the list can still be filling in)
        elseif GetTime() - lastTrainerRead > 0.5 then
            -- a real change (you learned something), not the echo of our own filter switching: read again shortly
            C_Timer.After(0.3, function() pcall(RecordTrainer, true) end)
        end
    end
    if event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE"
        or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then pcall(RecordRecipes) end
    if event == "CRAFT_SHOW" or event == "CRAFT_UPDATE" then pcall(RecordCrafts) end
    -- upgrade marks are only true for the gear you had and the zone you were in when you searched
    if (event == "PLAYER_EQUIPMENT_CHANGED" or event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_LEVEL_UP")
        and (next(upgrades) or upgradeState.zone) then
        searchToken = searchToken + 1
        wipe(upgrades)
        upgradeState.zone = nil
        upgradeState.status = event == "ZONE_CHANGED_NEW_AREA" and "New zone - search again for its vendors."
            or "Your gear or level changed - search again."
    end
    if event == "PLAYER_LOGIN" then
        -- ask the client for every item now, so names are ready when the tab is opened
        for _, line in ipairs(FOOD) do
            for _, it in ipairs(line.items) do GetInfo(it[1]) end
        end
        for _, it in ipairs(DRINK.items) do GetInfo(it[1]) end
        return
    end
    if pending or not (page and page:IsVisible()) then return end
    pending = true
    C_Timer.After(0, function() pending = false; Refresh() end)
end)
