-- Farming Monitor (0.35.37): /p13 > Farming > "Show Farming Monitor".
-- A small window that counts everything you get while it is open: looted items (and items handed to you,
-- e.g. quest rewards or opened containers) and coin. For the session it shows the time, the coin, the item
-- list, and two estimates of what it's worth:
--   Vendor   coin + every item at its vendor sell price
--   AH       coin + every item at its auction price (TSM regional sale average, else Auctionator, as
--            Wealth.lua); an item with no auction price counts at its vendor price
-- "By mob" / "By item" (button, 0.35.39, choice saved in P13TweaksDB.farmMonitorView) switches the list to
-- one row per kind of mob you killed this session, from the farm kill records (Loot.lua): kills, and the
-- coin + items (second loot included) their corpses gave at vendor and AH prices; hover for per kill.
-- Restart (button in the window) starts a new session from zero. Closing the window ends the session.
-- The session is saved (P13TweaksDB.farmMonitorData, clock from time()) so a /reload keeps it running.
-- Left out: crafted items (made from things you already had) and anything that arrives while a vendor,
-- mailbox, trade or auction house window is open (purchases, mail, sales).

local _, ns = ...

local REFRESH = 1          -- seconds between window updates (clock)
local PRICE_REFRESH = 5    -- seconds between price look-ups
local ROW_H = 16
local W, H = 360, 340

local data                 -- P13TweaksDB.farmMonitorData
local win, lines, rows, content, scroll = nil, {}, {}, nil, nil
local lastMoney

------------------------------------------------------------------------------------------------------
-- Helpers

local function Coins(copper)
    copper = math.floor((copper or 0) + 0.5)
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd700" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cffc7c7cf" .. s .. "s|r" end
    if c > 0 or #parts == 0 then parts[#parts + 1] = "|cffeda55f" .. c .. "c|r" end
    return table.concat(parts, " ")
end

local function Clock(seconds)
    seconds = math.max(0, math.floor(seconds))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
end

local function Secret(v) return issecretvalue and issecretvalue(v) end

-- A window that means incoming items/coin aren't farmed (buying, mail, trading, auctions).
local function Busy()
    for _, name in ipairs({ "MerchantFrame", "MailFrame", "TradeFrame", "AuctionHouseFrame", "AuctionFrame", "SendMailFrame" }) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return true end
    end
    return false
end

------------------------------------------------------------------------------------------------------
-- Session

local function NewSession()
    data = { started = time(), coin = 0, items = {}, order = {} }
    P13TweaksDB.farmMonitorData = data
    lastMoney = GetMoney()
end

-- Prices for one item entry; looked up again every PRICE_REFRESH seconds (items may not be cached yet).
local function Price(it)
    it.vendor = ns.VendorPrice and ns.VendorPrice(it.id) or nil
    it.ah = ns.AHPrice and ns.AHPrice(it.id, it.link) or nil
end

-- vendorTotal, ahTotal, itemCount, items with no auction price, items with no price at all
local function Totals()
    local v, a, n, noAH, noPrice = data.coin, data.coin, 0, 0, 0
    for _, id in ipairs(data.order) do
        local it = data.items[id]
        n = n + it.count
        if it.vendor then v = v + it.vendor * it.count end
        if it.ah then a = a + it.ah * it.count
        elseif it.vendor then a = a + it.vendor * it.count; noAH = noAH + it.count end
        if not it.vendor and not it.ah then noPrice = noPrice + it.count end
    end
    return v, a, n, noAH, noPrice
end

------------------------------------------------------------------------------------------------------
-- The two list views. Each entry: { label, vendor = copper or nil, ah = copper or nil, link | mob }

local function ByValue(x, y)
    local wx, wy = x.ah or x.vendor or 0, y.ah or y.vendor or 0
    if wx ~= wy then return wx > wy end
    return x.order < y.order
end

-- By item: everything you got, most valuable first.
local function ItemList()
    local list = {}
    for _, id in ipairs(data.order) do
        local it = data.items[id]
        list[#list + 1] = { label = it.count .. "x " .. it.link, link = it.link, order = it.first,
            vendor = it.vendor and it.vendor * it.count,
            ah = (it.ah or it.vendor) and (it.ah or it.vendor) * it.count }
    end
    table.sort(list, ByValue)
    return list
end

-- Prices for items that dropped from kills but aren't in the item list (left on the corpse etc).
local otherPrices = {}
local function UnitPrices(id)
    local it = data.items[id]
    if it then return it.vendor, it.ah end
    local c = otherPrices[id]
    if not c then
        c = { ns.VendorPrice and ns.VendorPrice(id) or false, ns.AHPrice and ns.AHPrice(id) or false }
        otherPrices[id] = c
    end
    return c[1] or nil, c[2] or nil
end

-- By mob: your kills since the session started (the farm kill records, Loot.lua), one row per kind of
-- mob, with the coin and items its corpses gave (second loot such as skinning included).
local nameCache = {}
local function MobList()
    local kills = ns.DB and ns.DB.kills
    if not kills then return {} end
    local me = ns.CharKey and ns.CharKey()
    local mobs, list = {}, {}
    for i = #kills, 1, -1 do
        local r = kills[i]
        if (r.t or 0) >= data.started and (r.dead or r.looted) and (not r.char or r.char == me) then
            local m = mobs[r.npc]
            if not m then
                nameCache[r.npc] = nameCache[r.npc] or (ns.NpcName and ns.NpcName(r.npc)) or ("npc " .. r.npc)
                m = { name = nameCache[r.npc], npc = r.npc, kills = 0, coin = 0, items = {}, order = 0 }
                mobs[r.npc] = m
                list[#list + 1] = m
            end
            m.map = m.map or r.map   -- the newest kill's map (walking backwards): where to heatmap it
            m.kills = m.kills + 1
            m.order = -(r.t or 0)
            m.coin = m.coin + (r.coin or 0)
            for _, t in ipairs({ r.items, r.extra }) do
                for id, q in pairs(t or {}) do
                    id = tonumber(id) or id
                    m.items[id] = (m.items[id] or 0) + q
                end
            end
        end
    end
    local out = {}
    for _, m in ipairs(list) do
        m.vendor, m.ah = m.coin, m.coin
        for id, q in pairs(m.items) do
            local v, a = UnitPrices(id)
            m.vendor = m.vendor + (v or 0) * q
            m.ah = m.ah + (a or v or 0) * q
        end
        -- The mob whose heatmap is showing is orange.
        local shown = ns.heat and ns.heat.npc == m.npc and ns.heat.map == m.map
        out[#out + 1] = { label = (shown and "|cffff8000" .. m.name .. "|r" or m.name) .. " |cffffffffx" .. m.kills .. "|r",
            mob = m, order = m.order,
            vendor = m.vendor, ah = m.ah }
    end
    table.sort(out, ByValue)
    return out
end

------------------------------------------------------------------------------------------------------
-- Window

local Update   -- defined below (row clicks call it)
local monitorHeatKey   -- ns.heatKey of the heatmap the monitor turned on (cleared when the window closes)

local function Row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, content)
    r:SetSize(W - 52, ROW_H)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", 0, 0); r.name:SetWidth(170); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
    r.vendor = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.vendor:SetPoint("LEFT", 172, 0); r.vendor:SetWidth(64); r.vendor:SetJustifyH("RIGHT")
    r.ah = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.ah:SetPoint("LEFT", 240, 0); r.ah:SetWidth(66); r.ah:SetJustifyH("RIGHT")
    r:SetScript("OnEnter", function(self)
        if self.link then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            pcall(GameTooltip.SetHyperlink, GameTooltip, self.link)
            GameTooltip:Show()
        elseif self.mob then
            local m = self.mob
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:AddLine(m.name)
            GameTooltip:AddDoubleLine("Kills", m.kills, 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Per kill (vendor)", Coins(m.vendor / m.kills), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Per kill (AH)", Coins(m.ah / m.kills), 1, 1, 1, 1, 1, 1)
            GameTooltip:AddDoubleLine("Coin", Coins(m.coin), 1, 1, 1, 1, 1, 1)
            if next(m.items) then
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("Dropped")
                for id, q in pairs(m.items) do
                    local link = (data and data.items[id] and data.items[id].link) or (ns.DB and ns.DB.itemLinks and ns.DB.itemLinks[id])
                    GameTooltip:AddLine(q .. "x " .. (link or ("item " .. id)), 1, 1, 1)
                end
            end
            if m.map then
                GameTooltip:AddLine(" ")
                local on = ns.heat and ns.heat.npc == m.npc and ns.heat.map == m.map
                GameTooltip:AddLine(on and "Click to hide its heatmap" or "Click to heatmap where it's known to spawn", 0.2, 1, 0.6)
            end
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Mob rows: click toggles that mob's heatmap (Heat.lua, world map + minimap) on the map it was killed on.
    r:SetScript("OnClick", function(self)
        local m = self.mob
        if not (m and m.map and ns.ToggleHeat) then return end
        ns.ToggleHeat(m.map, m.npc)
        monitorHeatKey = ns.heatKey   -- nil when this click turned it off
        Update()
        if self:IsMouseOver() then self:GetScript("OnEnter")(self) end
    end)
    rows[i] = r
    return r
end

function Update()
    if not (win and win:IsShown() and data) then return end
    local elapsed = time() - data.started
    local v, a, n, noAH, noPrice = Totals()
    local src = ns.AHSourceName and ns.AHSourceName()
    lines[1]:SetText("Time |cffffffff" .. Clock(elapsed) .. "|r      Items |cffffffff" .. n .. "|r      Coin " .. Coins(data.coin))
    lines[2]:SetText("Vendor estimate  " .. Coins(v))
    if src then
        local s = "AH estimate  " .. Coins(a)
        if noAH > 0 then s = s .. " |cff999999(" .. noAH .. " at vendor price)|r" end
        lines[3]:SetText(s)
    else
        lines[3]:SetText("AH estimate  |cff999999needs TradeSkillMaster or Auctionator|r")
    end
    if elapsed >= 60 then
        lines[4]:SetText("Per hour  " .. Coins(v * 3600 / elapsed) .. " vendor" ..
            (src and ("  /  " .. Coins(a * 3600 / elapsed) .. " AH") or ""))
    else
        lines[4]:SetText("Per hour  |cff999999...|r")
    end

    local list = (P13TweaksDB.farmMonitorView == "mob") and MobList() or ItemList()
    for i, e in ipairs(list) do
        local r = Row(i)
        r.link, r.mob = e.link, e.mob
        r.name:SetText(e.label)
        r.vendor:SetText(e.vendor and Coins(e.vendor) or "|cff999999?|r")
        r.ah:SetText(e.ah and Coins(e.ah) or "|cff999999-|r")
        r:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    content:SetHeight(math.max(1, #list * ROW_H))
    win.empty:SetShown(#list == 0)
end

local function RefreshPrices()
    if not data then return end
    for _, id in ipairs(data.order) do Price(data.items[id]) end
    otherPrices = {}
end

local function IsMobView() return P13TweaksDB.farmMonitorView == "mob" end

local function BuildWindow()
    win = CreateFrame("Frame", "P13TweaksFarmMonitor", UIParent, "BasicFrameTemplateWithInset")
    win:SetSize(W, H)
    win:SetFrameStrata("MEDIUM")
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetClampedToScreen(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        P13TweaksDB.farmMonitorPos = { point, relPoint, x, y }
    end)
    local p = P13TweaksDB.farmMonitorPos
    if p then win:SetPoint(p[1], UIParent, p[2], p[3], p[4]) else win:SetPoint("CENTER", UIParent, "CENTER", 300, 100) end

    local title = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    title:SetPoint("TOP", 0, -5)
    title:SetText("Farming Monitor")

    for i = 1, 4 do
        local fs = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        fs:SetPoint("TOPLEFT", 14, -32 - (i - 1) * 18)
        fs:SetJustifyH("LEFT")
        lines[i] = fs
    end

    -- Column headers
    local y = -32 - 4 * 18 - 6
    local function Head(text, x, w, justify)
        local fs = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", 14 + x, y); fs:SetWidth(w); fs:SetJustifyH(justify); fs:SetText(text)
        return fs
    end
    local firstHead = Head("Item", 0, 170, "LEFT"); Head("Vendor", 172, 64, "RIGHT"); Head("AH", 240, 66, "RIGHT")

    scroll = CreateFrame("ScrollFrame", nil, win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, y - 16)
    scroll:SetPoint("BOTTOMRIGHT", -32, 40)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(W - 52, 1)
    scroll:SetScrollChild(content)

    win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    win.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 0, -4)
    win.empty:SetText("Nothing yet - go loot something.")

    local restart = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    restart:SetSize(90, 22)
    restart:SetPoint("BOTTOMLEFT", 12, 12)
    restart:SetText("Restart")
    restart:SetScript("OnClick", function() NewSession(); Update() end)

    -- Toggle between the item list and the per-mob (kills) list; the choice is remembered.
    local view = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    view:SetSize(90, 22)
    view:SetPoint("LEFT", restart, "RIGHT", 6, 0)
    local function ShowView()
        local mob = IsMobView()
        view:SetText(mob and "By item" or "By mob")
        firstHead:SetText(mob and "Mob (kills)" or "Item")
        win.empty:SetText(mob and "No kills yet." or "Nothing yet - go loot something.")
    end
    view:SetScript("OnClick", function()
        P13TweaksDB.farmMonitorView = IsMobView() and "item" or "mob"
        ShowView()
        scroll:SetVerticalScroll(0)
        Update()
    end)
    view:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(IsMobView() and "Show the list by item" or "Show the list by kind of mob: kills, and what their corpses gave")
        GameTooltip:Show()
    end)
    view:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ShowView()

    local note = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    note:SetPoint("LEFT", view, "RIGHT", 10, 0)
    note:SetPoint("RIGHT", win, "RIGHT", -12, 0)
    note:SetJustifyH("LEFT")
    local tsm, auc = TSM_API and true, Auctionator and true
    note:SetText(tsm and "AH: TSM" or auc and "AH: Auctionator" or "")

    local sinceTick, sinceRefresh = 0, 0
    win:SetScript("OnUpdate", function(self, elapsed)
        sinceTick, sinceRefresh = sinceTick + elapsed, sinceRefresh + elapsed
        if sinceTick >= REFRESH then
            sinceTick = 0
            if sinceRefresh >= PRICE_REFRESH then sinceRefresh = 0; RefreshPrices() end
            Update()
        end
    end)
    -- The X closes it: that ends the session and unticks the option.
    -- (Writes the setting directly, not via ns:Set, so the option's onChange doesn't close /p13.)
    win:SetScript("OnHide", function()
        data, P13TweaksDB.farmMonitorData = nil, nil
        -- A heatmap turned on from the monitor goes away with it (one from the tracker/Zone page stays).
        if ns.heatKey and ns.heatKey == monitorHeatKey then
            ns.heat, ns.heatKey = nil, nil
            if ns.Changed then ns.Changed() end
        end
        monitorHeatKey = nil
        if ns:Get("farmMonitor") then P13TweaksDB.farmMonitor = false; ns:RefreshOptions() end
    end)
end

-- Show (keep = continue a saved session, else start a new one) or hide the window.
local function SetShown(on, keep)
    if on then
        if not win then BuildWindow() end
        data = keep and P13TweaksDB.farmMonitorData or nil
        if not (data and data.started and data.items and data.order) then NewSession() end
        lastMoney = GetMoney()
        RefreshPrices()
        win:Show()
        Update()
    else
        if win then win:Hide() end
        data, P13TweaksDB.farmMonitorData = nil, nil
    end
end

------------------------------------------------------------------------------------------------------
-- Recording

local function AddItem(link, count)
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return end
    local it = data.items[id]
    if not it then
        it = { id = id, link = link, count = 0, first = #data.order + 1 }
        data.items[id] = it
        data.order[#data.order + 1] = id
    end
    it.count = it.count + (count or 1)
    Price(it)
    Update()
end

-- Chat patterns built from the game's own strings, "_MULTIPLE" (with a count) first.
local PATTERNS = {}
for _, key in ipairs({ "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
    local fmt = _G[key]
    if type(fmt) == "string" then
        local pat = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
        pat = pat:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
        PATTERNS[#PATTERNS + 1] = "^" .. pat .. "$"
    end
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("CHAT_MSG_LOOT")
ev:RegisterEvent("PLAYER_MONEY")
ev:SetScript("OnEvent", function(self, event, msg)
    if event == "PLAYER_LOGIN" then
        if ns:Get("farmMonitor") then SetShown(true, true) end
        return
    end
    if not data then return end
    if event == "PLAYER_MONEY" then
        local now = GetMoney()
        local d = now - (lastMoney or now)
        lastMoney = now
        if d > 0 and not Busy() then data.coin = data.coin + d; Update() end
    elseif event == "CHAT_MSG_LOOT" then
        if type(msg) ~= "string" or Secret(msg) or Busy() then return end
        for _, pat in ipairs(PATTERNS) do
            local link, n = msg:match(pat)
            if link then AddItem(link, tonumber(n) or 1); return end
        end
    end
end)

------------------------------------------------------------------------------------------------------
-- Option and command

ns:RegisterOption({
    key = "farmMonitor",
    type = "toggle",
    label = "Show Farming Monitor",
    tooltip = "Opens a small window that counts everything you loot (items and coin) while it is open, with what it's worth at vendor prices and at auction-house prices (TradeSkillMaster or Auctionator; items without an auction price count at vendor price), plus per hour. Hover an item for its tooltip. Restart starts again from zero; closing the window ends the session. (/p13 monitor)",
    default = false,
    -- Ticking or unticking it closes the /p13 window, so the monitor isn't hidden behind it.
    onChange = function(v)
        SetShown(v and true or false, false)
        if ns.optionsFrame and ns.optionsFrame:IsShown() then ns.optionsFrame:Hide() end
    end,
})

ns:RegisterCommand("monitor", "Farming Monitor: /p13 monitor (show/hide), /p13 monitor restart", function(arg)
    arg = strtrim(arg or ""):lower()
    if arg == "restart" and data then NewSession(); Update(); return end
    ns:Set("farmMonitor", not ns:Get("farmMonitor"))
    ns:RefreshOptions()
end)
