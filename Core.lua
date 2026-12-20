-- P13Tweaks: core (saved settings, option registry, slash commands)
local ADDON_NAME, ns = ...

ns.name = "P13Tweaks"
-- Version from the .toc ("## Version:"). It's bumped on every update so you and a friend can compare.
-- Version.lua (loaded first) sets ns.version; the .toc value is only a fallback.
ns.version = ns.version or (C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON_NAME, "Version"))
    or (GetAddOnMetadata and GetAddOnMetadata(ADDON_NAME, "Version")) or "?"
ns.options = {}   -- ordered list of option definitions
ns.customPages = {}   -- tab page id -> function(page, y, width) that draws a tab's own content (see Options.lua LAYOUT)

-- Print a message with the addon's colored prefix.
function ns:Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99" .. ns.name .. "|r: " .. tostring(msg))
end

-- Register an option. Feature files call this to show up in the options window.
--   key      unique saved-variable key
--   type     "toggle", "toggleNumber", "text" or "info" (see Options.lua)
--   label    text shown in the window (tooltip title for toggleNumber)
--   tooltip  optional hover text
--   default  default value
--   onChange optional function(value) called when the user changes it
--   numberKey / numberDefault  toggleNumber / toggleSlider: the second saved value
--   inputKey / inputDefault    toggleText only: the second saved value
--            (changing either also calls onChange)
function ns:RegisterOption(def)
    assert(def.key and def.type and def.label, "option needs key, type and label")
    table.insert(self.options, def)
end

-- Per-frame "has anything changed?" check without building a string (a signature string made every
-- frame by several map layers was a steady stream of garbage). `store` is a table the caller keeps;
-- returns true when every value equals what the last call stored. Pass numbers pre-rounded
-- (math.floor(x * 1e5)) where tiny differences should not count.
function ns.SigSame(store, ...)
    local n = select("#", ...)
    local same = store.n == n
    for i = 1, n do
        local v = select(i, ...)
        if store[i] ~= v then same = false; store[i] = v end
    end
    store.n = n
    return same
end

function ns:Get(key)
    return P13TweaksDB[key]
end

function ns:Set(key, value)
    P13TweaksDB[key] = value
    for _, def in ipairs(self.options) do
        if (def.key == key or def.numberKey == key or def.inputKey == key) and def.onChange then
            def.onChange(value)
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1)
    if arg1 == ADDON_NAME then
        P13TweaksDB = P13TweaksDB or {}
        P13TweaksDB.welcomeMessage, P13TweaksDB.mapExtraZoom = nil, nil  -- removed options
        P13TweaksDB.herbArrow, P13TweaksDB.herbArrowPos, P13TweaksDB.herbs = nil, nil, nil  -- removed herb arrow
        P13TweaksDB.targetMarker, P13TweaksDB.targetMarkerIcon = nil, nil  -- removed target arrow
        P13TweaksDB.priorityTarget, P13TweaksDB.priorityTargetQuestInfo = nil, nil  -- removed quest target key
        P13TweaksDB.priorityTargetNames, P13TweaksDB.priorityTargetQuests = nil, nil
        P13TweaksDB.tileTestLog, P13TweaksDB.flightDebugLog, P13TweaksDB.taxiDebug = nil, nil, nil  -- removed test/debug logs
        -- removed foliage test slider: put back the graphics settings it had turned down
        if type(P13TweaksDB.foliageSaved) == "table" then
            for cvar, v in pairs(P13TweaksDB.foliageSaved) do
                if SetCVar then pcall(SetCVar, cvar, tostring(v)) end
            end
        end
        P13TweaksDB.foliageSaved, P13TweaksDB.foliageTest = nil, nil
        P13TweaksDB.mapDragLog = nil
        P13TweaksDB.levelRec = nil  -- removed leveling recorder (option and its recordings)
        P13TweaksDB.questShareButton = nil  -- removed quest-log button
        P13TweaksDB.mapCenterButton, P13TweaksDB.mapCenterKey = nil, nil  -- removed map Center button (middle-click does it)
        -- removed map Overlay feature: if a /reload left the game's "fade map while moving" setting off, put it back
        if P13TweaksDB.mapOverlaySavedFade then pcall(SetCVar, "mapFade", P13TweaksDB.mapOverlaySavedFade) end
        P13TweaksDB.mapOverlay, P13TweaksDB.mapOverlayAlpha, P13TweaksDB.mapOverlayAlpha20 = nil, nil, nil
        P13TweaksDB.mapOverlaySavedFade = nil
        P13TweaksDB.fishMap, P13TweaksDB.fishMapView, P13TweaksDB.fishLog = nil, nil, nil  -- removed fishing map
        P13TweaksDB.cookingProfit, P13TweaksDB.cookRecipes, P13TweaksDB.cookDebug = nil, nil, nil  -- removed cooking profit (moved to TSM)
        P13TweaksDB.pinLog, P13TweaksDB.pinMethods = nil, nil  -- removed arrow-flicker diagnostics (bug solved)
        P13TweaksDB.mapTerrainTrim, P13TweaksDB.hiddenTiles, P13TweaksDB.mapDebugTiles = nil, nil, nil  -- removed tile heuristics (data now comes from the client)
        P13TweaksDB.mapRegions = nil
        P13TweaksDB.mapQuestMax = nil  -- removed: quest log on the maximized map
        P13TweaksDB.farmHeatNpc = nil  -- replaced by farmHeatSel (0.31.25)
        P13TweaksDB.mapTerrainSeeThrough = nil  -- removed see-through tiles (the tile pictures have no transparency)
        -- One-time: show EVERY terrain tile exactly as the client draws it, so the new tile data can be checked
        -- (nothing see-through, blue sea behind so tile edges show, full opacity). Each can be switched back in
        -- /p13 > Map > Look afterwards.
        if not P13TweaksDB.terrainReviewV1 then
            P13TweaksDB.terrainReviewV1 = true
            P13TweaksDB.mapTerrain = true
            P13TweaksDB.mapTerrainBlackSea = false
            P13TweaksDB.mapTerrainAlpha = 100
        end
        for _, def in ipairs(ns.options) do
            if P13TweaksDB[def.key] == nil then
                P13TweaksDB[def.key] = def.default
            end
            if def.numberKey and P13TweaksDB[def.numberKey] == nil then
                P13TweaksDB[def.numberKey] = def.numberDefault
            end
            if def.inputKey and P13TweaksDB[def.inputKey] == nil then
                P13TweaksDB[def.inputKey] = def.inputDefault
            end
        end
        ns:CreateOptionsUI()
        self:UnregisterEvent("ADDON_LOADED")
    end
end)

-- Taint scan: which variables were last written by an addon, so the next blocked action can be traced
-- to the exact variable. issecurevariable(table, key) gives (isSecure, addonThatWroteIt). Looks at every
-- field of the pet bar, its buttons and their parts, the mixins and helpers the pet bar update uses, and
-- every global written by P13Tweaks. Saved to P13TweaksDB.taintScan (read from the SavedVariables file).
-- Made for the pet bar block (PetActionButtonN:SetShown blocked in combat after a pet ability, v0.31.91
-- and again in 0.35.41/0.35.45).
function ns.TaintScan(trigger)
    if not issecurevariable then return nil end
    local found, seen = {}, {}
    local function Check(t, key, label)
        local ok, secure, by = pcall(issecurevariable, t, key)
        if ok and not secure then
            local line = label .. " <- " .. tostring(by)
            if not seen[line] then seen[line] = true; table.insert(found, line) end
        end
    end
    local function Fields(t, label)
        if type(t) ~= "table" then return end
        for k in pairs(t) do
            if type(k) == "string" or type(k) == "number" then Check(t, k, label .. "." .. tostring(k)) end
        end
    end
    -- Globals the pet bar update reads (Blizzard_ActionBar/Shared/PetActionBar.lua + ActionBar.lua).
    local GLOBALS = { "PetActionBar", "PetHasActionBar", "UnitIsVisible", "GetPetActionInfo", "GetPetActionCooldown",
        "GetPetActionSlotUsable", "IsPetAttackAction", "CooldownFrame_Set", "CooldownFrame_Clear", "GameTooltip",
        "PET_ACTION_HIGHLIGHT_MARKS", "SharedActionButton_RefreshSpellHighlight", "Spell", "SpellMixin",
        "SpellEventListener", "C_ActionBar", "C_Spell", "tInvert", "TOOLTIP_UPDATE_TIME", "GetCVarBool", "GetCVar",
        "ActionButton_UpdateRangeIndicator", "NUM_PET_ACTION_SLOTS", "CastPetAction", "table", "pairs", "ipairs",
        "PET_DEFENSIVE_TEXTURE", "PET_AGGRESSIVE_TEXTURE", "PET_DEFENSIVEASSIST_TEXTURE", "PET_PASSIVE_TEXTURE",
        "PET_ASSIST_TEXTURE", "PET_ATTACK_TEXTURE", "PET_FOLLOW_TEXTURE", "PET_WAIT_TEXTURE", "PET_DISMISS_TEXTURE",
        "PET_MOVE_TO_TEXTURE", "PET_ACTION_ATTACK", "PET_ACTION_FOLLOW", "PET_ACTION_WAIT", "PET_ACTION_MOVE_TO",
        "PET_MODE_AGGRESSIVE", "PET_MODE_DEFENSIVE", "PET_MODE_PASSIVE", "PET_MODE_ASSIST", "PET_MODE_DEFENSIVEASSIST",
        "PET_ACTION_DISMISS", "KeybindFrames_InQuickKeybindMode", "IsModifiedClick", "GetBindingKey", "GetBindingText",
        "GameTooltip_SetDefaultAnchor", "MainMenuBar", "EventRegistry" }
    for _, g in ipairs(GLOBALS) do Check(_G, g, "_G." .. g) end
    -- Every field of the bar, the mixins, and each button with its parts.
    for _, m in ipairs({ "PetActionBar", "PetActionBarMixin", "ActionBarMixin", "PetActionButtonMixin",
        "BaseActionButtonMixin", "SmallActionButtonMixin", "ActionButtonMixin", "QuickKeybindButtonTemplateMixin",
        "SpellMixin", "Spell", "SpellEventListener", "AutoCastOverlayMixin", "C_ActionBar", "C_Spell", "table",
        "GameTooltip", "PET_ACTION_HIGHLIGHT_MARKS" }) do
        Fields(_G[m], m)
    end
    for i = 1, 10 do
        local b = _G["PetActionButton" .. i]
        if b then
            local n = "PetActionButton" .. i
            Fields(b, n)
            Fields(b.container, n .. ".container")
            Fields(b.cooldown, n .. ".cooldown")
            Fields(b.icon, n .. ".icon")
            Fields(b.AutoCastOverlay, n .. ".AutoCastOverlay")
            Fields(b.Flash, n .. ".Flash")
            Fields(b.HotKey, n .. ".HotKey")
        end
    end
    if PetActionBar then
        Fields(PetActionBar.actionButtons, "PetActionBar.actionButtons")
        Fields(PetActionBar.shownButtonContainers, "PetActionBar.shownButtonContainers")
    end
    -- Any global P13Tweaks wrote (a leaked variable, or one of the game's own overwritten).
    for k in pairs(_G) do
        if type(k) == "string" then
            local ok, secure, by = pcall(issecurevariable, _G, k)
            if ok and not secure and by == ADDON_NAME then
                local line = "_G." .. k .. " <- " .. ADDON_NAME
                if not seen[line] then seen[line] = true; table.insert(found, line) end
            end
        end
    end
    table.sort(found)
    while #found > 300 do table.remove(found) end
    if P13TweaksDB then
        P13TweaksDB.taintScan = { when = date("%Y-%m-%d %H:%M:%S"), version = ns.version, trigger = trigger,
            combat = InCombatLockdown and InCombatLockdown() or nil, found = found }
    end
    return found
end

-- Second taint scan, for the quest tracker. Error seen 2026-12-20 (v0.35.52): "GetAuraDataByIndex(): Auras
-- cannot be accessed when secret while tainted by 'P13Tweaks'" from EDIT_MODE_LAYOUTS_UPDATED ->
-- EditModeManager:InvokeOnAnyEditModeSystemAnchorChanged -> EditModeObjectiveTrackerSystemMixin ->
-- ObjectiveTrackerFrame:Update -> ScenarioObjectiveTracker:LayoutContents -> ShouldShowMawBuffs (Blizzard_MawBuffs)
-- -> C_UnitAuras.GetAuraDataByIndex. P13 has no code touching the tracker, so something it wrote is read on
-- that path. Looks at the tracker frame, its modules (with their blocks), the Maw buffs block, the Edit Mode
-- manager and its system frames, their mixins and the globals that path reads. Every tainted entry is kept
-- (any addon). Last 5 scans in P13TweaksDB.taintScanTracker, newest last.
function ns.TaintScanTracker(trigger)
    if not issecurevariable then return nil end
    local found, seen = {}, {}
    local function Add(line) if not seen[line] then seen[line] = true; found[#found + 1] = line end end
    local function Check(t, key, label)
        local ok, secure, by = pcall(issecurevariable, t, key)
        if ok and not secure then Add(label .. " <- " .. tostring(by)) end
    end
    local function Fields(t, label)
        if type(t) ~= "table" then return end
        for k in pairs(t) do
            if type(k) == "string" or type(k) == "number" then Check(t, k, label .. "." .. tostring(k)) end
        end
    end
    for _, g in ipairs({ "ShouldShowMawBuffs", "IsOnGroundFloorInJailersTower", "IsInJailersTower", "C_Scenario",
        "C_UnitAuras", "InputUtil", "ObjectiveTrackerFrame", "ObjectiveTrackerManager", "ScenarioObjectiveTracker",
        "QuestObjectiveTracker", "OBJECTIVE_TRACKER_UPDATE_MOVED", "EditModeManagerFrame", "secureexecuterange",
        "ObjectiveTrackerModuleState", "SmartNavigation", "ipairs", "pairs", "table", "pcall", "C_EditMode",
        "C_QuestLog", "C_SuperTrack", "C_TaskQuest", "C_ContentTracking", "GetQuestBlockNavAnchor" }) do
        Check(_G, g, "_G." .. g)
    end
    for _, m in ipairs({ "ObjectiveTrackerFrame", "ObjectiveTrackerManager", "ObjectiveTrackerFrameMixin",
        "ObjectiveTrackerContainerMixin", "ObjectiveTrackerModuleMixin", "ScenarioObjectiveTrackerMixin",
        "QuestObjectiveTrackerMixin", "EditModeSystemMixin", "EditModeObjectiveTrackerSystemMixin",
        "EditModeManagerFrame", "EditModeManagerFrameMixin", "MawBuffsContainerMixin", "C_UnitAuras", "C_Scenario",
        "C_QuestLog", "C_SuperTrack", "InputUtil" }) do
        Fields(_G[m], m)
    end
    local otf = _G.ObjectiveTrackerFrame
    if type(otf) == "table" then
        Fields(otf.Header, "ObjectiveTrackerFrame.Header")
        Fields(otf.modules, "ObjectiveTrackerFrame.modules")
        if type(otf.topPaddingProviders) == "table" then
            for p in pairs(otf.topPaddingProviders) do
                Check(otf.topPaddingProviders, p, "ObjectiveTrackerFrame.topPaddingProviders[" .. tostring(type(p) == "table" and p.GetName and p:GetName() or p) .. "]")
            end
        end
        for i, mod in ipairs(type(otf.modules) == "table" and otf.modules or {}) do
            local n = "module" .. i .. "(" .. tostring(mod.GetName and mod:GetName() or "?") .. ")"
            Fields(mod, n)
            Fields(mod.Header, n .. ".Header")
            Fields(mod.ContentsFrame, n .. ".ContentsFrame")
            if type(mod.usedBlocks) == "table" then
                for tmpl, blocks in pairs(mod.usedBlocks) do
                    if type(blocks) == "table" then
                        for key, block in pairs(blocks) do
                            Fields(block, n .. ".block[" .. tostring(key) .. "]")
                        end
                    end
                end
            end
        end
    end
    local sot = _G.ScenarioObjectiveTracker
    if type(sot) == "table" and sot.MawBuffsBlock then
        Fields(sot.MawBuffsBlock, "ScenarioObjectiveTracker.MawBuffsBlock")
        Fields(sot.MawBuffsBlock.Container, "ScenarioObjectiveTracker.MawBuffsBlock.Container")
    end
    local em = _G.EditModeManagerFrame
    if type(em) == "table" and type(em.registeredSystemFrames) == "table" then
        for i, sf in ipairs(em.registeredSystemFrames) do
            Check(em.registeredSystemFrames, i, "EditModeManagerFrame.registeredSystemFrames[" .. i .. "]")
            Fields(sf, "system(" .. tostring(sf.GetName and sf:GetName() or i) .. ")")
        end
    end
    -- Any global P13Tweaks wrote.
    for k in pairs(_G) do
        if type(k) == "string" then
            local ok, secure, by = pcall(issecurevariable, _G, k)
            if ok and not secure and by == ADDON_NAME then Add("_G." .. k .. " <- " .. ADDON_NAME) end
        end
    end
    table.sort(found)
    while #found > 400 do table.remove(found) end
    if P13TweaksDB then
        P13TweaksDB.taintScanTracker = P13TweaksDB.taintScanTracker or {}
        local list = P13TweaksDB.taintScanTracker
        list[#list + 1] = { when = date("%Y-%m-%d %H:%M:%S"), version = ns.version, trigger = trigger,
            combat = InCombatLockdown and InCombatLockdown() or nil, found = found }
        while #list > 5 do table.remove(list, 1) end
    end
    return found
end

-- Runs by itself 2 s after each Edit Mode layout update (the moment the error happened), and 30 s after
-- entering the world, so a scan from the session of the error is on disk after the next /reload.
do
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("EDIT_MODE_LAYOUTS_UPDATED")
    ev:RegisterEvent("PLAYER_ENTERING_WORLD")
    ev:SetScript("OnEvent", function(_, event)
        C_Timer.After(event == "PLAYER_ENTERING_WORLD" and 30 or 2, function()
            pcall(ns.TaintScanTracker, event)
        end)
    end)
end

-- When the game blocks one of our actions ("P13Tweaks has been blocked from an action only available to the
-- Blizzard UI"), say which function it was and keep the last few in P13TweaksDB.blockedLog (with the call
-- stack), so it can be read from the SavedVariables file afterwards.
do
    local lastScan = 0
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("ADDON_ACTION_BLOCKED")
    ev:RegisterEvent("ADDON_ACTION_FORBIDDEN")
    ev:SetScript("OnEvent", function(_, event, addon, func)
        -- Any addon: the game's red "Interface action failed because of an AddOn" doesn't say which one,
        -- so keep the last 20 of everyone's in P13TweaksDB.blockedAny (addon, function, when, stack).
        local f = tostring(func)
        local pinNoise = (f:find("SetPassThroughButtons", 1, true) or f:find("SetPropagateMouseClicks", 1, true))
            and debugstack and (debugstack(2) or ""):find("Blizzard_MapCanvas", 1, true)
        if P13TweaksDB and not pinNoise then
            P13TweaksDB.blockedAny = P13TweaksDB.blockedAny or {}
            table.insert(P13TweaksDB.blockedAny, { when = date("%Y-%m-%d %H:%M:%S"), addon = tostring(addon),
                event = event, func = tostring(func), combat = InCombatLockdown and InCombatLockdown() or nil,
                stack = debugstack and debugstack(2, 12, 0) or nil })
            while #P13TweaksDB.blockedAny > 20 do table.remove(P13TweaksDB.blockedAny, 1) end
        end
        if addon ~= ADDON_NAME then return end
        local entry = { when = date("%Y-%m-%d %H:%M:%S"), event = event, func = tostring(func),
            version = ns.version, stack = debugstack and debugstack(2) or nil }
        -- Known and harmless: our map features set the world map's zone (WorldMapFrame:SetMapID), so in combat
        -- the game's own quest pins inherit the blame when they set which mouse buttons pass through them. The
        -- call is skipped, the map works; only right-click-through on those pins is lost until combat ends.
        -- SetPropagateMouseClicks is the same pin setup (which clicks fall through to the map), same cause.
        -- Not logged either: they come in bursts and pushed real ones (PerformEmote) out of the log.
        if (entry.func:find("SetPassThroughButtons", 1, true) or entry.func:find("SetPropagateMouseClicks", 1, true))
            and entry.stack and entry.stack:find("Blizzard_MapCanvas", 1, true) then
            return
        end
        if P13TweaksDB then
            P13TweaksDB.blockedLog = P13TweaksDB.blockedLog or {}
            table.insert(P13TweaksDB.blockedLog, entry)
            while #P13TweaksDB.blockedLog > 10 do table.remove(P13TweaksDB.blockedLog, 1) end
        end
        -- Pet bar block: scan right away (once per burst - the game sends one event per button) so the
        -- tainted variable is caught while it's still tainted.
        if entry.func:find("PetAction", 1, true) and GetTime() - lastScan > 5 then
            lastScan = GetTime()
            local ok, found = pcall(ns.TaintScan, entry.func)
            if ok and found then
                ns:Print(("taint scan saved (%d suspect variables). /reload so it's written to disk."):format(#found))
            end
        end
        ns:Print("|cffff5555the game blocked|r " .. entry.func .. " (" .. event .. "). Saved for diagnosis - please mention it.")
    end)
end

-- Small buttons in a row along the bottom-left of the world map picture. Features add theirs
-- with ns:AddMapButton(button, order); shown ones are laid out left to right by `order`.
ns.mapButtons = {}

-- How far up the row must sit to clear things another addon lays along the bottom of the map (e.g. a
-- "Player: x, y   Cursor: x, y" coordinates strip, which covered our buttons). Looks for any shown, low
-- frame on the map window or its map area that overlaps the bottom-left stretch where our row goes and
-- isn't ours - also the game's own coordinate texts (Leatrix Maps moves them into the map's bottom edge
-- as narrow frames of their own, which the old "wide bar only" test skipped).
local function BottomBarClearance(sc)
    local scL, scB, scR = sc:GetLeft(), sc:GetBottom(), sc:GetRight()
    if not (scL and scB and scR) then return 0 end
    local ours, rowW = {}, 0
    for _, b in ipairs(ns.mapButtons) do
        ours[b] = true
        if b:IsShown() then rowW = rowW + (b:GetWidth() or 0) + 4 end
    end
    if rowW == 0 then return 0 end
    local lift = 0
    local function One(c)
        if c and c ~= sc and not ours[c] and c ~= WorldMapFrame.BorderFrame and c.IsShown and c:IsShown()
            and c:IsVisible() then
            local l, r, b, t = c:GetLeft(), c:GetRight(), c:GetBottom(), c:GetTop()
            if l and r and b and t then
                -- (scale differences: compare in the map area's units)
                local k = c:GetEffectiveScale() / sc:GetEffectiveScale()
                l, r, b, t = l * k, r * k, b * k, t * k
                if (t - b) < 60 and l < scL + 6 + rowW and r > scL and b < scB + 10 and t > scB then
                    lift = math.max(lift, t - scB)
                end
            end
        end
    end
    local function Check(...)
        for i = 1, select("#", ...) do pcall(One, (select(i, ...))) end
    end
    Check(WorldMapFrame:GetChildren())
    Check(sc:GetChildren())
    if WorldMapFrame.BorderFrame then Check(WorldMapFrame.BorderFrame:GetChildren()) end
    for _, o in ipairs(WorldMapFrame.overlayFrames or {}) do
        if o.PlayerCoords then Check(o.PlayerCoords, o.CursorCoords, o.CrosshairCoords) end
    end
    ns.mapButtonLift = lift   -- (for debugging)
    return lift
end

function ns.LayoutMapButtons()
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    if not sc then return end
    local x, y = 6, 6 + BottomBarClearance(sc)
    for _, b in ipairs(ns.mapButtons) do
        b:ClearAllPoints()
        if b:IsShown() then
            b:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", x, y)
            x = x + b:GetWidth() + 4
        end
    end
end
-- the other addon's bar may only appear (or move) once the map is open: lay the row again then
do
    local hooked
    local function Hook()
        if hooked or not WorldMapFrame then return end
        hooked = true
        WorldMapFrame:HookScript("OnShow", function()
            C_Timer.After(0, ns.LayoutMapButtons)
            C_Timer.After(0.5, ns.LayoutMapButtons)
        end)
        WorldMapFrame:HookScript("OnSizeChanged", function() C_Timer.After(0, ns.LayoutMapButtons) end)
    end
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_LOGIN")
    ev:SetScript("OnEvent", Hook)
end

-- Icon layers on the world map (flight points, town icons, quest hints, route) place themselves from their
-- own OnUpdate, whose order against the map's is not fixed: right after we change the zoom or the map level
-- they would be drawn for one frame at the OLD scale (one giant icon = a flicker). Each layer registers its
-- placement function here; the map code calls ns.RefreshMapLayers() in the same frame as the change.
local layerRefreshers = {}
function ns.AddMapLayerRefresh(fn) layerRefreshers[#layerRefreshers + 1] = fn end
function ns.RefreshMapLayers()
    ns.layersStamp = GetTime()   -- (a layer's own per-frame check can skip itself if this already ran this frame)
    for i = 1, #layerRefreshers do pcall(layerRefreshers[i]) end
end

function ns:AddMapButton(button, order)
    button.p13Order = order or 0
    table.insert(self.mapButtons, button)
    table.sort(self.mapButtons, function(a, b) return a.p13Order < b.p13Order end)
    -- re-lay the row whenever a button is shown or hidden
    hooksecurefunc(button, "Show", ns.LayoutMapButtons)
    hooksecurefunc(button, "Hide", ns.LayoutMapButtons)
    hooksecurefunc(button, "SetShown", ns.LayoutMapButtons)
    ns.LayoutMapButtons()
end

-- Extra "/p13 <word>" commands that features can add. Plain /p13 opens the options.
ns.commands = {}
function ns:RegisterCommand(word, help, func)
    self.commands[word:lower()] = { help = help, func = func }
end

ns:RegisterCommand("taintscan", "save which game variables an addon changed (for blocked-action reports)", function()
    local found = ns.TaintScan("command")
    if not found then ns:Print("this client has no taint check."); return end
    local ok2, found2 = pcall(ns.TaintScanTracker, "command")
    found2 = ok2 and found2 or {}
    ns:Print(("taint scan saved (%d pet bar + %d quest tracker suspect variables). /reload so it's written to disk."):format(#found, #found2))
end)

SLASH_P13TWEAKS1 = "/p13"
SLASH_P13TWEAKS2 = "/p13tweaks"
SlashCmdList["P13TWEAKS"] = function(msg)
    local word, rest = strtrim(msg or ""):match("^(%S*)%s*(.-)$")
    word = (word or ""):lower()
    if word == "" then
        ns:ToggleOptions()
    elseif ns.commands[word] then
        ns.commands[word].func(rest)
    else
        ns:Print("commands: /p13 (options)")
        for w, c in pairs(ns.commands) do ns:Print("  /p13 " .. w .. " - " .. c.help) end
    end
end
