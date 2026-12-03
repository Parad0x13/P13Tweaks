-- P13Tweaks feature: Ctrl + right-click a bag item while a vendor window is open to sell ALL stacks of that item.
-- A normal right-click still sells just the one stack. The vendor only remembers 12 sold things for buyback,
-- so at most 12 stacks are sold per Ctrl + right-click; you can always buy them back from the Buyback tab.
local ADDON_NAME, ns = ...

local MAX_STACKS = 12     -- the vendor's buyback list holds 12
local STEP = 0.08         -- seconds between sales
local MAX_BAG = 5         -- bags 0 (backpack) ... 4, plus 5 if the client has a reagent bag

local C = C_Container
local function SlotInfo(bag, slot)
    if C and C.GetContainerItemInfo then return C.GetContainerItemInfo(bag, slot) end
    if GetContainerItemInfo then
        local _, count, locked, _, _, _, link, _, noValue, id = GetContainerItemInfo(bag, slot)
        if not link then return nil end
        return { stackCount = count, isLocked = locked, hyperlink = link, hasNoValue = noValue, itemID = id }
    end
end
local function UseSlot(bag, slot)
    if C and C.UseContainerItem then C.UseContainerItem(bag, slot) else UseContainerItem(bag, slot) end
end

local function MouseFocus()
    if GetMouseFoci then local t = GetMouseFoci(); return t and t[1] end
    if GetMouseFocus then return GetMouseFocus() end
end

-- Which bag and slot is this button? ONLY real bag item buttons count. (An earlier version guessed from any
-- frame's ID and its parent's ID, so a Ctrl + right-click on a vendor item or an action button could be read
-- as "bag 0, slot N" and sell whatever sat there.)
local function Name(f) return f and f.GetName and f:GetName() or "" end
local function SlotOf(f)
    if not f or not f.GetID then return nil end
    -- never anything on the vendor window itself
    if Name(f):find("^Merchant") then return nil end
    if MerchantFrame and f.IsDescendantOf then
        local ok, inside = pcall(f.IsDescendantOf, f, MerchantFrame)
        if ok and inside then return nil end
    end
    local slot = f:GetID()
    local bag
    if Name(f):find("^ContainerFrame%d+Item%d+$") then
        -- default bags: the button's ID is the slot, its bag frame's ID is the bag
        bag = (f.GetBagID and f:GetBagID()) or (f:GetParent() and f:GetParent():GetID())
    elseif f.GetBagID then
        bag = f:GetBagID()                       -- newer bag item buttons (and addons built on them)
    elseif f.GetBag then
        bag = f:GetBag()                         -- Bagnon-style item buttons
    end
    if type(bag) == "number" and type(slot) == "number" and slot > 0 and bag >= 0 and bag <= MAX_BAG then
        return bag, slot
    end
end

local busy = false

local function NumSlots(bag)
    return (C and C.GetContainerNumSlots and C.GetContainerNumSlots(bag)) or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
end

-- Every OTHER sellable stack of itemID, in the order they would be sold: { {bag, slot, count}, ... }, link
local function FindOtherStacks(itemID, firstBag, firstSlot)
    local list, link = {}, nil
    for bag = 0, MAX_BAG do
        for slot = 1, NumSlots(bag) do
            if not (bag == firstBag and slot == firstSlot) then
                local info = SlotInfo(bag, slot)
                if info and info.itemID == itemID and not info.isLocked and not info.hasNoValue then
                    table.insert(list, { bag, slot, info.stackCount or 1 })
                    link = link or info.hyperlink
                end
            end
        end
    end
    return list, link
end

-- Sell the other stacks of the item the mouse was on. `first` is the clicked slot, which the game's own
-- right-click handling is already selling, so it counts as stack number one.
-- Diagnostics: the last few events, saved in P13TweaksDB.vendorSellLog (read from the WTF file after a /reload)
local function Log(fmt, ...)
    if not P13TweaksDB then return end
    local log = P13TweaksDB.vendorSellLog or {}
    P13TweaksDB.vendorSellLog = log
    table.insert(log, date("%H:%M:%S ") .. fmt:format(...))
    while #log > 30 do table.remove(log, 1) end
end
ns.VendorSellLog = Log

local function SellRest(itemID, firstBag, firstSlot)
    local queue, link = FindOtherStacks(itemID, firstBag, firstSlot)
    -- With Ctrl held the game treats the right-click as a "modified click" and may NOT sell the clicked stack.
    -- If it is still there (and not mid-sale), sell it ourselves as stack number one.
    local first = SlotInfo(firstBag, firstSlot)
    local firstStill = first and first.itemID == itemID and not first.isLocked
    if firstStill then
        table.insert(queue, 1, { firstBag, firstSlot, first.stackCount or 1 })
        link = link or first.hyperlink
    end
    local room = firstStill and MAX_STACKS or MAX_STACKS - 1
    local n = math.min(#queue, room)
    Log("sell: item %s bag %d slot %d, clicked stack %s, %d to sell", tostring(itemID), firstBag, firstSlot,
        firstStill and "still there (we sell it)" or "already gone (game sold it)", n)
    if n == 0 then return end
    busy = true
    for i = 1, n do
        C_Timer.After(i * STEP, function()
            -- sell only if the vendor is still open AND that slot still holds the same item (bags can change)
            local b, s = queue[i][1], queue[i][2]
            local now = SlotInfo(b, s)
            if MerchantFrame and MerchantFrame:IsShown() and now and now.itemID == itemID and not now.isLocked then
                UseSlot(b, s)
            end
            if i == n then busy = false end
        end)
    end
    ns:Print(("Sold %d stacks of %s (the Buyback tab keeps the last %d)%s"):format(firstStill and n or n + 1,
        link or "that item", MAX_STACKS, #queue > room and " - more remain in your bags" or ""))
end

local gm = CreateFrame("Frame")
if pcall(gm.RegisterEvent, gm, "GLOBAL_MOUSE_DOWN") then
    gm:SetScript("OnEvent", function(_, _, button)
        if button ~= "RightButton" or busy then return end
        if not IsControlKeyDown() or IsShiftKeyDown() or IsAltKeyDown() then return end   -- Ctrl alone only
        if not ns:Get("vendorSellAll") then return end
        if not (MerchantFrame and MerchantFrame:IsShown()) then return end
        local focus = MouseFocus()
        local bag, slot = SlotOf(focus)
        Log("click: mouse on %s -> %s", focus and focus.GetName and tostring(focus:GetName()) or tostring(focus),
            bag and ("bag " .. bag .. " slot " .. slot) or "not a bag slot, ignored")
        if not bag then return end
        local info = SlotInfo(bag, slot)
        if not (info and info.itemID) or info.hasNoValue then return end
        -- look after the game's own right-click sale has started, so the clicked stack isn't counted twice
        local id = info.itemID
        C_Timer.After(0.15, function() SellRest(id, bag, slot) end)
    end)
end

-- ===== Visual hint: while a vendor is open and Ctrl (alone) is held over a sellable bag item, every stack that
-- a Ctrl + right-click would sell glows orange with a coin, and the tooltip says how many stacks and for how much.
-- Nothing is shown at any other time.
local marks = {}   -- button -> overlay frame
local function Mark(btn, hovered)
    local m = marks[btn]
    if not m then
        m = CreateFrame("Frame", nil, btn)
        m:SetAllPoints(btn)
        m:SetFrameLevel(btn:GetFrameLevel() + 5)
        local glow = m:CreateTexture(nil, "OVERLAY")
        glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
        glow:SetBlendMode("ADD")
        glow:SetPoint("CENTER")
        local w = btn:GetWidth() or 37
        glow:SetSize(w * 1.8, w * 1.8)
        m.glow = glow
        local coin = m:CreateTexture(nil, "OVERLAY")
        coin:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
        coin:SetSize(13, 13)
        coin:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 1, 1)
        m.coin = coin
        marks[btn] = m
    end
    if hovered then m.glow:SetVertexColor(1, 0.35, 0.1) else m.glow:SetVertexColor(1, 0.6, 0.1) end
    m:Show()
end
local function ClearMarks()
    for _, m in pairs(marks) do m:Hide() end
end

-- the visible default bag buttons, by "bag:slot" (bag-addon buttons are only found when hovered)
local function BagButtons()
    local map = {}
    for f = 1, 13 do
        for i = 1, 40 do
            local b = _G["ContainerFrame" .. f .. "Item" .. i]
            if not b then break end
            if b:IsVisible() then
                local bag, slot = SlotOf(b)
                if bag then map[bag .. ":" .. slot] = b end
            end
        end
    end
    return map
end

local function Money(c)
    if GetMoneyString then return GetMoneyString(c, true) end
    if GetCoinTextureString then return GetCoinTextureString(c) end
    return tostring(c)
end

local hint = { key = nil, line = nil }   -- what is shown now

-- a small label under the hovered item (NOT a tooltip line: the game rebuilds bag tooltips constantly, and
-- adding a line each time made the tooltip jump around)
local label = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
label:SetFrameStrata("TOOLTIP")
label:Hide()
if label.SetBackdrop then
    label:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1 })
    label:SetBackdropColor(0, 0, 0, 0.85)
    label:SetBackdropBorderColor(1, 0.55, 0.1, 1)
end
label.text = label:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
label.text:SetPoint("CENTER")
label.text:SetTextColor(1, 0.6, 0.15)
local function ShowLabel(btn, text)
    label.text:SetText(text)
    label:SetSize(label.text:GetStringWidth() + 12, label.text:GetStringHeight() + 8)
    label:ClearAllPoints()
    label:SetPoint("TOP", btn, "BOTTOM", 0, -4)
    label:Show()
end

local function Refresh()
    local btn, bag, slot, info
    if ns:Get("vendorSellAll") and MerchantFrame and MerchantFrame:IsShown() and not busy
        and IsControlKeyDown() and not IsShiftKeyDown() and not IsAltKeyDown() then
        btn = MouseFocus()
        bag, slot = SlotOf(btn)
        info = bag and SlotInfo(bag, slot)
        if not (info and info.itemID) or info.hasNoValue or info.isLocked then
            if btn ~= hint.lastMiss then   -- log each new thing under the mouse once, for diagnosis
                hint.lastMiss = btn
                Log("ctrl held, no hint: mouse on %s, bag/slot %s, item %s", tostring(btn and btn.GetName and btn:GetName()),
                    bag and (bag .. "/" .. slot) or "none", info and tostring(info.itemID) or "none")
            end
            btn = nil
        end
    else
        btn = nil
    end
    if not btn then
        if hint.key or hint.line then
            ClearMarks(); label:Hide(); hint.key, hint.line = nil, nil
        end
        return
    end
    local key = bag .. ":" .. slot .. ":" .. info.itemID .. ":" .. (info.stackCount or 1)
    if key == hint.key then return end      -- unchanged: nothing to redraw
    hint.key = key
    ClearMarks()
    local others = FindOtherStacks(info.itemID, bag, slot)
    local n = math.min(#others, MAX_STACKS - 1)
    local items = info.stackCount or 1
    local buttons = n > 0 and BagButtons() or {}
    for i = 1, n do
        local o = others[i]
        items = items + o[3]
        local b = buttons[o[1] .. ":" .. o[2]]
        if b then Mark(b, false) end
    end
    Mark(btn, true)
    local GII = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    local price = GII and select(11, GII(info.itemID))
    local line = ("Right-click sells %d stack%s (%d)"):format(n + 1, n == 0 and "" or "s", items)
    if price and price > 0 then line = line .. "  " .. Money(price * items) end
    if #others > n then line = line .. "  (more stay)" end
    hint.line = line
    ShowLabel(btn, line)
    Log("hint: mouse on %s, bag %d slot %d, %d stacks marked", tostring(btn.GetName and btn:GetName()), bag, slot, n + 1)
end

local watch = CreateFrame("Frame")
watch:Hide()
local acc = 0
watch:SetScript("OnUpdate", function(_, dt)
    acc = acc + dt
    if acc < 0.05 then return end
    acc = 0
    Refresh()
end)
watch:RegisterEvent("MERCHANT_SHOW")
watch:RegisterEvent("MERCHANT_CLOSED")
watch:RegisterEvent("BAG_UPDATE_DELAYED")
watch:SetScript("OnEvent", function(_, event)
    if event == "MERCHANT_SHOW" then
        watch:Show()
    elseif event == "MERCHANT_CLOSED" then
        watch:Hide(); ClearMarks(); label:Hide(); hint.key, hint.line = nil, nil
    else
        hint.key = nil   -- bags changed: recount on the next check
    end
end)

ns:RegisterOption({
    key = "vendorSellAll",
    type = "toggle",
    label = "Vendor: Ctrl + right-click sells every stack of that item",
    tooltip = "While a vendor window is open, Ctrl + right-click an item in your bags to sell ALL stacks of that same item (up to 12 stacks, the most the vendor's Buyback tab can hold, so you can always buy them back). A plain right-click still sells one stack. Holding Ctrl over a bag item at a vendor makes every stack that would be sold glow orange with a coin, and a small label under the item shows how many and for how much.",
    default = true,
})
