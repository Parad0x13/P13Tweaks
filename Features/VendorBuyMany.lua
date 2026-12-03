-- P13Tweaks feature: Shift + click a vendor item and buy MORE than one stack.
-- The game's own "how many?" box stops at one stack and isn't a real text field (you can't click into it or
-- select the number). When the game opens it for a vendor item, we close it and open our own small box instead:
-- a normal text field, a Max button (as many as you can afford, that fit in your bags, and the vendor has),
-- the total cost, and Buy / Cancel. The amount is bought as several stack-sized purchases one after another.
--
-- How it hooks in (checked against the game's own Vanilla + Mainline MerchantFrame.lua/.xml): the vendor button's
-- OnClick calls the global MerchantItemButton_OnModifiedClick, which opens StackSplitFrame for Shift + click. We run
-- right after it; if it opened the box for this button, we swap in ours. That keeps all of the game's own rules
-- (Shift + click with the chat box open still links the item to chat, because then no box is opened).
local ADDON_NAME, ns = ...

local STEP = 0.3              -- seconds between purchases
local C = C_Container

-- Diagnostics: last few events in P13TweaksDB.vendorBuyLog (read from the WTF file after a /reload)
local function Log(fmt, ...)
    if not P13TweaksDB then return end
    local log = P13TweaksDB.vendorBuyLog or {}
    P13TweaksDB.vendorBuyLog = log
    table.insert(log, date("%H:%M:%S ") .. fmt:format(...))
    while #log > 30 do table.remove(log, 1) end
end

local function ItemInfo(index)
    -- price (for one bundle), bundle size, number in stock (-1 = unlimited), has an item/currency cost
    -- The older GetMerchantItemInfo first: it is what Forever's own vendor code (Vanilla MerchantFrame.lua) uses.
    if GetMerchantItemInfo then
        local _, _, price, stackCount, numAvailable, _, _, extendedCost = GetMerchantItemInfo(index)
        if price then return price, stackCount, numAvailable, extendedCost end
    end
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, index)
        if ok and type(info) == "table" then
            return info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
        end
    end
end

local function NumSlots(bag)
    return (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
end
local function FreeSlots(bag)
    if C and C.GetContainerNumFreeSlots then return C.GetContainerNumFreeSlots(bag) end
    if GetContainerNumFreeSlots then return GetContainerNumFreeSlots(bag) end
    return 0, 0
end
local function SlotInfo(bag, slot)
    if C and C.GetContainerItemInfo then return C.GetContainerItemInfo(bag, slot) end
    if GetContainerItemInfo then
        local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
        if link then return { stackCount = count, itemID = id } end
    end
end

-- How many of this item fit in your bags: empty slots in bags that can hold it (normal bags, or a matching
-- special bag such as a quiver for arrows), plus the room left on stacks of it you already carry.
local function BagRoom(itemID)
    local GII = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    local stackSize = GII and select(8, GII(itemID))
    if not stackSize or stackSize < 1 then return nil end   -- not known yet: don't limit by bag room
    local GIF = GetItemFamily or (C_Item and C_Item.GetItemFamily)
    local family = GIF and GIF(itemID) or 0
    local room = 0
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local free, bagType = FreeSlots(bag)
        bagType = bagType or 0
        if free and free > 0 and (bagType == 0 or (family and bit.band(family, bagType) > 0)) then
            room = room + free * stackSize
        end
        for slot = 1, NumSlots(bag) do
            local info = SlotInfo(bag, slot)
            if info and info.itemID == itemID and (info.stackCount or 0) < stackSize then
                room = room + stackSize - info.stackCount
            end
        end
    end
    return room
end

local function Money(c)
    if GetMoneyString then return GetMoneyString(c, true) end
    if GetCoinTextureString then return GetCoinTextureString(c) end
    return tostring(c)
end

-- the most you can buy of vendor item `index`, in items (whole bundles)
local function MostYouCanBuy(index)
    local price, bundle, avail = ItemInfo(index)
    bundle = math.max(bundle or 1, 1)
    if not price or price <= 0 then return 0, bundle, 0 end
    local most = math.floor(GetMoney() / (price / bundle))
    if avail and avail >= 0 then most = math.min(most, avail * bundle) end
    local itemID = GetMerchantItemID and GetMerchantItemID(index)
    local room = itemID and BagRoom(itemID)
    if room then most = math.min(most, room) end
    return math.floor(most / bundle) * bundle, bundle, price / bundle
end

-- ===== buying in pieces
local buyToken = 0
local function BuyMany(index, total)
    local itemID = GetMerchantItemID and GetMerchantItemID(index)
    local link = GetMerchantItemLink and GetMerchantItemLink(index)
    local price, bundle = ItemInfo(index)
    bundle = math.max(bundle or 1, 1)
    local per = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or bundle
    per = math.max(math.floor(per / bundle) * bundle, bundle)   -- whole bundles per purchase
    local pieces, left = {}, total
    while left > 0 do
        local q = math.min(per, left)
        table.insert(pieces, q)
        left = left - q
    end
    buyToken = buyToken + 1
    local token = buyToken
    local unit = (price or 0) / bundle
    Log("buy: index %d item %s, %d in %d pieces of up to %d", index, tostring(itemID), total, #pieces, per)
    for i, q in ipairs(pieces) do
        C_Timer.After((i - 1) * STEP, function()
            if token ~= buyToken then return end
            -- stop if the vendor closed, the page changed under us, or the money ran out
            if not (MerchantFrame and MerchantFrame:IsShown()) or (itemID and GetMerchantItemID(index) ~= itemID)
                or GetMoney() < unit * q then
                buyToken = buyToken + 1
                ns:Print("Bulk buy stopped early (vendor closed, page changed, or not enough money).")
                return
            end
            BuyMerchantItem(index, q)
        end)
    end
    ns:Print(("Buying %d x %s%s, %s."):format(total, link or "item",
        #pieces > 1 and (" in " .. #pieces .. " purchases") or "", Money(math.floor(unit * total + 0.5))))
end

StaticPopupDialogs["P13TWEAKS_BUYMANY"] = {
    text = "Buy %s?",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function(_, data) if data then BuyMany(data.index, data.total) end end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- ===== our "how many?" box
local box = CreateFrame("Frame", "P13TweaksBuyManyBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
box:SetSize(200, 104)
box:SetFrameStrata("DIALOG")
box:EnableMouse(true)
box:Hide()
if box.SetBackdrop then
    box:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    box:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
    box:SetBackdropBorderColor(0.8, 0.7, 0.4, 1)
end
table.insert(UISpecialFrames, "P13TweaksBuyManyBox")   -- Esc closes it

box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
box.title:SetPoint("TOPLEFT", 10, -9)
box.title:SetPoint("TOPRIGHT", -10, -9)
box.title:SetJustifyH("LEFT")
box.title:SetWordWrap(false)

local edit = CreateFrame("EditBox", nil, box, "InputBoxTemplate")
edit:SetSize(70, 20)
edit:SetPoint("TOPLEFT", 16, -30)
edit:SetAutoFocus(false)
edit:SetNumeric(true)
edit:SetMaxLetters(6)

local maxBtn = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
maxBtn:SetSize(50, 20)
maxBtn:SetPoint("LEFT", edit, "RIGHT", 6, 0)
maxBtn:SetText("Max")

box.cost = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
box.cost:SetPoint("TOPLEFT", 12, -56)
box.cost:SetPoint("TOPRIGHT", -10, -56)
box.cost:SetJustifyH("LEFT")

local buyBtn = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
buyBtn:SetSize(84, 22)
buyBtn:SetPoint("BOTTOMRIGHT", box, "BOTTOM", -2, 8)
buyBtn:SetText("Buy")
local cancelBtn = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
cancelBtn:SetSize(84, 22)
cancelBtn:SetPoint("BOTTOMLEFT", box, "BOTTOM", 2, 8)
cancelBtn:SetText(CANCEL or "Cancel")

-- read the field: the amount, and whether it can be bought as typed
local function Amount()
    local n = tonumber(edit:GetText()) or 0
    local bundle = box.bundle or 1
    if n <= 0 then return 0, false, "Type how many to buy" end
    if n % bundle ~= 0 then return n, false, ("Sold in bundles of %d"):format(bundle) end
    if n > (box.most or 0) then return n, false, ("Too many: you can buy up to %d"):format(box.most or 0) end
    return n, true
end

local function Update()
    local n, ok, why = Amount()
    if ok then
        box.cost:SetText(("Cost: %s   (up to %d)"):format(Money(math.floor((box.unit or 0) * n + 0.5)), box.most or 0))
        buyBtn:Enable()
    else
        box.cost:SetText("|cffff6040" .. why .. "|r")
        buyBtn:Disable()
    end
end

local function Buy()
    local n, ok = Amount()
    if not ok then return end
    local index = box.index
    box:Hide()
    local cost = math.floor((box.unit or 0) * n + 0.5)
    -- same rule as the game: ask first when it costs 150 gold or more
    if cost >= (MERCHANT_HIGH_PRICE_COST or 1500000) then
        local link = GetMerchantItemLink(index) or "item"
        StaticPopup_Show("P13TWEAKS_BUYMANY", ("%d x %s for %s"):format(n, link, Money(cost)), nil, { index = index, total = n })
    else
        BuyMany(index, n)
    end
end

edit:SetScript("OnTextChanged", Update)
edit:SetScript("OnEnterPressed", Buy)
edit:SetScript("OnEscapePressed", function() box:Hide() end)
edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)   -- typing replaces the number
maxBtn:SetScript("OnClick", function() edit:SetText(tostring(box.most or 0)); edit:SetFocus(); edit:HighlightText() end)
buyBtn:SetScript("OnClick", Buy)
cancelBtn:SetScript("OnClick", function() box:Hide() end)
box:SetScript("OnHide", function() edit:ClearFocus() end)

local function OpenBox(btn, gameMax)
    local index = btn:GetID()
    local most, bundle, unit = MostYouCanBuy(index)
    Log("box: index %d, price/item %s, bundle %s, most %s, game's own limit %s", index, tostring(unit), tostring(bundle),
        tostring(most), tostring(gameMax))
    -- never offer less than the game itself did (e.g. if the price or bag room couldn't be read)
    if gameMax and gameMax > most then most = gameMax end
    if most < 1 then
        -- still nothing: fall back to one stack rather than not opening at all
        most = math.max((GetMerchantItemMaxStack and GetMerchantItemMaxStack(index)) or 1, bundle or 1)
    end
    box.index, box.most, box.bundle, box.unit = index, most, bundle, unit
    local name = GetMerchantItemInfo and GetMerchantItemInfo(index)
    box.title:SetText(name or "Buy how many?")
    box:ClearAllPoints()
    box:SetPoint("BOTTOMLEFT", btn, "TOPLEFT", 0, 2)
    edit:SetText(tostring(bundle))
    box:Show()
    edit:SetFocus()
    edit:HighlightText()
    Update()
    return true
end

-- ===== swap our box in right after the game opens its own
local hooked = false
local function TryHook()
    if hooked or not MerchantItemButton_OnModifiedClick then return end
    hooked = true
    Log("hooked MerchantItemButton_OnModifiedClick")
    hooksecurefunc("MerchantItemButton_OnModifiedClick", function(btn)
        if not ns:Get("vendorBuyMany") then return end
        local f = StackSplitFrame
        local opened = f and f:IsShown() and f.owner == btn
        local index = btn.GetID and btn:GetID()
        local _, _, _, extended = ItemInfo(index or 0)
        Log("shift-click: index %s, game box opened %s, extended cost %s", tostring(index), tostring(opened), tostring(extended))
        if not opened then return end
        if not (MerchantFrame and MerchantFrame.selectedTab == 1) then
            Log("skipped: merchant tab is %s, not 1", tostring(MerchantFrame and MerchantFrame.selectedTab))
            return
        end
        -- leave items paid with tokens/currency to the game. (NOT showNonrefundablePrompt: Forever runs the Mainline
        -- MerchantFrame, which sets it to "not refundable", true for nearly every ordinary item.)
        if extended or btn.extendedCost then
            Log("skipped: item has a token/currency cost")
            return
        end
        local ok, shown = pcall(OpenBox, btn, f.maxStack)
        if ok and shown then
            f:Hide()
        else
            Log("box error: %s", tostring(shown))
            ns:Print("Bulk buy box couldn't open (" .. tostring(shown) .. ") - the game's own box is used instead.")
        end
    end)
end
TryHook()

local ev = CreateFrame("Frame")
ev:RegisterEvent("MERCHANT_SHOW")
ev:RegisterEvent("MERCHANT_CLOSED")
ev:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then TryHook() else box:Hide() end
end)

ns:RegisterOption({
    key = "vendorBuyMany",
    type = "toggle",
    label = "Vendor: Shift + click buys more than one stack",
    tooltip = "Shift + click an item on a vendor to get a \"how many?\" box you can type in, that goes past one stack: up to what you can afford, what fits in your bags, and what the vendor has (the Max button fills that in). Shows the total cost, and buys the amount as several stack-sized purchases in a row. Asks first if it costs 150 gold or more.",
    default = true,
})
