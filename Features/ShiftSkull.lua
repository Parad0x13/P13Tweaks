-- P13Tweaks feature: shift-click an enemy to put the skull raid marker on it (the game's own marker, so your
-- teammates see it whether or not they have P13Tweaks). Shift-click it again to take the skull off.
--
-- SetRaidTarget is protected on Forever: calling it from addon code (0.35.9 did, from GLOBAL_MOUSE_DOWN) gets
-- "P13Tweaks has been blocked from an action only available to the Blizzard UI". So the marking is done by a
-- secure action button (SecureActionButtonTemplate, type "raidtarget" - SECURE_ACTIONS.raidtarget in the game's
-- SecureTemplates.lua calls SetRaidTarget itself), and Shift + left mouse button is bound to click it with an
-- override binding. The click is then a real hardware click going through Blizzard's secure code.
-- The binding only sees clicks on the 3D world (not on UI frames); while it's on, shift-left-click in the world
-- marks instead of targeting. Bindings can't change in combat, so turning the option on/off waits until after.
-- The game allows one skull at a time: marking a new enemy moves it. In a raid you need lead or assist.
local ADDON_NAME, ns = ...

local KEY = "SHIFT-BUTTON1"
local SKULL = 8

local btn = CreateFrame("Button", "P13TweaksShiftSkullButton", UIParent, "SecureActionButtonTemplate")
-- Enemies only: for a unit you can attack the click is renamed "enemy" (harmbutton), and only "type-enemy" is
-- set - anything else under the mouse (a friend, the ground) finds no type and nothing happens.
btn:SetAttribute("unit", "mouseover")
btn:SetAttribute("harmbutton", "enemy")
btn:SetAttribute("type-enemy", "raidtarget")
btn:SetAttribute("marker", SKULL)
btn:SetAttribute("action", "toggle")
-- act on the press (the mouse is surely still over the enemy); the secure handler runs the action only
-- once per click, on down or up as this says, so registering both is safe
btn:SetAttribute("useOnKeyDown", true)
btn:RegisterForClicks("AnyDown", "AnyUp")

local owner = CreateFrame("Frame")
local wanted   -- binding state to apply once out of combat

local function Apply()
    if InCombatLockdown() then
        owner:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    owner:UnregisterEvent("PLAYER_REGEN_ENABLED")
    ClearOverrideBindings(owner)
    if wanted then SetOverrideBindingClick(owner, true, KEY, btn:GetName(), "LeftButton") end
end

local function Refresh()
    wanted = ns:Get("shiftSkull") and true or false
    Apply()
end

ns:RegisterOption({
    key = "shiftSkull",
    type = "toggle",
    label = "Shift-click an enemy to mark it with a skull",
    tooltip = "Hold Shift and left-click an enemy in the world to put the skull raid marker over its head for your "
        .. "whole group (they don't need P13Tweaks). Shift-click it again to remove it. Only one enemy can have the "
        .. "skull at a time. In a raid you need to be leader or assistant. Changes made in combat apply after it.",
    default = true,
    onChange = Refresh,
})

owner:RegisterEvent("PLAYER_LOGIN")
owner:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then Refresh() else Apply() end
end)
