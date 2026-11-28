-- P13Tweaks feature: play a sound when you leave combat.
-- The game says when combat starts (PLAYER_REGEN_DISABLED) and ends (PLAYER_REGEN_ENABLED).
-- If your pet is still fighting when you drop out, we wait (checking a few times a second) until
-- it's out too. Fights shorter than the chosen number of seconds stay quiet, and so does dying.
local ADDON_NAME, ns = ...

local DEFAULT_MIN = 3        -- seconds a fight must last before its end plays the sound
local PET_WAIT_MAX = 15      -- stop waiting on a pet that stays "in combat" longer than this
-- A soft chime, different from the auction-bell ding the spell features use.
local SOUND = (SOUNDKIT and SOUNDKIT.IG_PLAYER_INVITE) or 880

local fightStart        -- GetTime() when the current fight began, nil when not fighting
local waitTicker        -- polls the pet after you've left combat

local function StopWaiting()
    if waitTicker then waitTicker:Cancel(); waitTicker = nil end
end

local function PetFighting()
    return UnitExists("pet") and not UnitIsDead("pet") and UnitAffectingCombat("pet")
end

local function Finish(started)
    StopWaiting()
    fightStart = nil
    if not ns:Get("combatEndSound") then return end
    if UnitIsDeadOrGhost("player") then return end
    local min = tonumber(ns:Get("combatEndMin")) or DEFAULT_MIN
    if GetTime() - started < min then return end
    PlaySound(SOUND, "Master")
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        StopWaiting()                       -- back in a fight before the pet finished: one long fight
        fightStart = fightStart or GetTime()
    else
        local started = fightStart
        fightStart = nil
        if not started then return end
        if not PetFighting() then Finish(started); return end
        local left = PET_WAIT_MAX
        StopWaiting()
        waitTicker = C_Timer.NewTicker(0.25, function()
            left = left - 0.25
            if not PetFighting() or left <= 0 then Finish(started) end
        end)
        fightStart = started                -- kept so re-entering combat continues the same fight
    end
end)

ns:RegisterOption({
    key = "combatEndSound",
    type = "toggleNumber",
    label = "Sound when you leave combat",
    before = "Chime when combat ends, after fights of at least",
    after = "seconds",
    numberKey = "combatEndMin",
    numberDefault = DEFAULT_MIN,
    tooltip = "Plays a soft chime the moment you (and your pet) are out of combat, so you know it's safe to eat, drink or move on.\n\nFights shorter than the number of seconds stay quiet (one-shot critters and the like). No sound if you died.",
    default = true,
})
