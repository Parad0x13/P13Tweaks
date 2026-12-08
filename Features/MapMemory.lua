-- P13Tweaks feature: the world map reopens on the same map, zoom and pan you left it at.
local ADDON_NAME, ns = ...

local function Scroll() return WorldMapFrame.ScrollContainer end

-- The window comes in two sizes (maximized / windowed) and each remembers its own view: the scale number only
-- means something at one pane size, and you will have left each one somewhere different.
local function Mode() return (WorldMapFrame.IsMaximized and WorldMapFrame:IsMaximized()) and "max" or "win" end

-- A map the world map can draw: SetMapID on a map with no art errors inside Blizzard's map code
-- (MapCanvas_ScrollContainerMixin 'layers' nil), so such a map is never saved or reopened.
local function Drawable(uiMap)
    if not uiMap or uiMap == 0 or not C_Map.GetMapInfo(uiMap) then return false end
    local ok, layers = pcall(C_Map.GetMapArtLayers, uiMap)
    return ok and type(layers) == "table" and #layers > 0
end

-- The nearest map to uiMap that can be drawn: itself, another floor of it (map group), one of its
-- child maps, else its parent, grandparent... (Inside Shadowfang Keep the game picks map 310, which has
-- no art on Forever: the map opened blank.) What was found goes in P13TweaksDB.mapFallbackLog for debugging.
local function DrawableNear(uiMap)
    if Drawable(uiMap) then return uiMap end
    local log = { at = date("%Y-%m-%d %H:%M:%S"), map = uiMap, tried = {} }
    local function Try(id)
        if not id or id == 0 then return end
        local ok = Drawable(id)
        log.tried[#log.tried + 1] = id .. (ok and "+" or "-")
        return ok and id or nil
    end
    local found
    local group = C_Map.GetMapGroupID and C_Map.GetMapGroupID(uiMap)
    if group and C_Map.GetMapGroupMembersInfo then
        for _, m in ipairs(C_Map.GetMapGroupMembersInfo(group) or {}) do
            found = found or Try(m.mapID)
        end
    end
    if not found and C_Map.GetMapChildrenInfo then
        for _, m in ipairs(C_Map.GetMapChildrenInfo(uiMap) or {}) do found = found or Try(m.mapID) end
    end
    local info = C_Map.GetMapInfo(uiMap)
    local parent = info and info.parentMapID
    while not found and parent and parent ~= 0 do
        found = Try(parent)
        local pi = C_Map.GetMapInfo(parent)
        parent = pi and pi.parentMapID
    end
    log.found = found
    P13TweaksDB.mapFallbackLog = log
    return found
end

local function Save()
    local sc = Scroll()
    if not ns:Get("mapRemember") or not sc then return end
    if not Drawable(WorldMapFrame:GetMapID()) then return end
    if IsInInstance() and not C_Map.GetBestMapForUnit("player") then return end   -- (FixBlankMap's pick, not yours)
    local scale = sc:GetCanvasScale()
    -- What part of the map was on screen, as a fraction of the map (width, height): the scale number alone
    -- only means something at the window size it was taken at (maximized, the pane is far bigger).
    local W, H = sc.Child and sc.Child:GetWidth(), sc.Child and sc.Child:GetHeight()
    local vw, vh
    if scale and scale > 0 and scale < math.huge and W and W > 0 and H and H > 0 and sc:GetWidth() > 0 then
        vw, vh = sc:GetWidth() / (scale * W), sc:GetHeight() / (scale * H)
    end
    local state = {
        mapID = WorldMapFrame:GetMapID(),
        scale = scale,
        vw = vw, vh = vh,
        x = sc:GetNormalizedHorizontalScroll(),
        y = sc:GetNormalizedVerticalScroll(),
        playerMap = C_Map.GetBestMapForUnit("player"),
    }
    P13TweaksDB.mapStates = P13TweaksDB.mapStates or {}
    P13TweaksDB.mapStates[Mode()] = state   -- this size's own view
    P13TweaksDB.mapState = state            -- and the latest of either (used when this size has none yet)
end

-- The zoom that shows the saved area in the window as it is NOW: the whole area you had on screen fits,
-- at any window size. (Same window size as when saved: exactly the saved scale.)
local function ScaleToRestore(s, sc)
    local W, H = sc.Child and sc.Child:GetWidth(), sc.Child and sc.Child:GetHeight()
    local pw, ph = sc:GetWidth(), sc:GetHeight()
    if s.vw and s.vh and s.vw > 0 and s.vh > 0 and W and W > 0 and H and H > 0 and pw and pw > 0 and ph and ph > 0 then
        return math.min(pw / (s.vw * W), ph / (s.vh * H))
    end
    return s.scale   -- (saved by an older version)
end

-- The map opened on one that can't be drawn (blank map, e.g. inside Shadowfang Keep): switch to the nearest
-- one that can, else the zone you were last in outdoors. Done whether or not mapRemember is on.
-- Returns true if it switched (the saved view is then left alone).
local function FixBlankMap()
    if not WorldMapFrame:IsShown() or (InCombatLockdown and InCombatLockdown()) then return false end
    local cur = WorldMapFrame:GetMapID()
    -- Inside a dungeon the game has no map for (Shadowfang Keep: no best map, the map opened on Azeroth):
    -- show the zone its entrance is in, at the game's own zoom (not the saved outdoor one).
    if IsInInstance() and not C_Map.GetBestMapForUnit("player") then
        local to = ns.DungeonEntranceMap and ns.DungeonEntranceMap(select(8, GetInstanceInfo()))
        if not Drawable(to) then to = P13TweaksDB.mapLastPlayerMap end
        if Drawable(to) then
            if cur ~= to then WorldMapFrame:SetMapID(to) end
            return true
        end
    end
    if not cur or Drawable(cur) then return false end
    local to = DrawableNear(cur)
    if not to then
        if Drawable(P13TweaksDB.mapLastPlayerMap) then to = P13TweaksDB.mapLastPlayerMap end
        if P13TweaksDB.mapFallbackLog then P13TweaksDB.mapFallbackLog.lastOutdoor = to end
    end
    if to then WorldMapFrame:SetMapID(to) return true end
    return false
end

local function Restore()
    P13TweaksDB.mapDungeonDebug = nil   -- (0.35.30's temporary log)
    if FixBlankMap() then return end
    local sc = Scroll()
    -- the view this window size was left at (exactly); if it has none yet, the latest one of the other size
    local s = P13TweaksDB.mapStates and P13TweaksDB.mapStates[Mode()]
    local exact = s ~= nil
    s = s or P13TweaksDB.mapState
    if not ns:Get("mapRemember") or not s or not s.mapID or not sc then return end
    if not WorldMapFrame:IsShown() or not s.scale then return end

    -- In a cave or dungeon that has its own map: leave the game's cave map alone (our saved
    -- zoom belongs to an outdoor map and would make no sense on it).
    local here = C_Map.GetBestMapForUnit("player")
    local info = here and C_Map.GetMapInfo(here)
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    -- In combat, don't switch maps: our SetMapID makes the game blame us when its own map pins set up which
    -- clicks pass through (SetPropagateMouseClicks / SetPassThroughButtons are combat-locked) and it skips
    -- that. The map opens on Blizzard's pick (your zone) instead; zoom and pan are still put back.
    local inCombat = InCombatLockdown and InCombatLockdown()
    if info and info.mapType and info.mapType > zoneType then
        if not inCombat and WorldMapFrame:GetMapID() ~= here and Drawable(here) then WorldMapFrame:SetMapID(here) end
        return
    end

    -- Same zone as when closed: reopen the map you were looking at.
    -- Changed zones: keep the map Blizzard picked (your new zone), but still keep the zoom.
    if not inCombat and s.playerMap and s.playerMap == C_Map.GetBestMapForUnit("player") and WorldMapFrame:GetMapID() ~= s.mapID and Drawable(s.mapID) then
        WorldMapFrame:SetMapID(s.mapID)  -- note: changing map resets zoom, so zoom after
    end

    -- Your saved pan if this is the map you left, otherwise the middle of the map.
    local x, y = 0.5, 0.5
    if WorldMapFrame:GetMapID() == s.mapID and s.x and s.y then
        x, y = s.x, s.y
    end
    sc:InstantPanAndZoom(exact and s.scale or ScaleToRestore(s, sc), x, y, true)
    -- InstantPanAndZoom clamps the pan to the game's own narrow limits (zoomed out, only a little around the
    -- middle), so the map opened off from where you left it. Open the limits up the same way the map-level
    -- switches do and put the scroll exactly back.
    if ns.WidenMapLimits then ns.WidenMapLimits(sc) end
    if sc.SetNormalizedHorizontalScroll and sc.SetNormalizedVerticalScroll then
        sc:SetNormalizedHorizontalScroll(x)
        sc:SetNormalizedVerticalScroll(y)
    end
    if ns.SyncPlayerPin then ns.SyncPlayerPin() end
    -- tell the tile-map zoom this was a placement, not a request to glide there
    if ns.AdoptMapView then ns.AdoptMapView() end
    if ns.RefreshMapLayers then ns.RefreshMapLayers() end
end

ns:RegisterOption({
    key = "mapRemember",
    type = "toggle",
    label = "Remember map zoom and position",
    tooltip = "The world map reopens on the map, zoom and pan you left it at. If you've changed zones since, it opens on your new zone at the same zoom. In a cave or dungeon with its own map, it opens on that map instead.",
    default = true,
})

-- The last map you were on that can be drawn (normally the zone outside a dungeon), for FixBlankMap.
local zoneWatch = CreateFrame("Frame")
zoneWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
zoneWatch:RegisterEvent("ZONE_CHANGED_NEW_AREA")
zoneWatch:RegisterEvent("ZONE_CHANGED")
zoneWatch:SetScript("OnEvent", function()
    local here = C_Map.GetBestMapForUnit("player")
    if P13TweaksDB and Drawable(here) then P13TweaksDB.mapLastPlayerMap = here end
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function()
    local sc = Scroll()
    if not (sc and sc.InstantPanAndZoom and sc.GetNormalizedHorizontalScroll) then return end
    WorldMapFrame:HookScript("OnHide", Save)
    -- Wait one frame so Blizzard finishes its own open/reset first, then apply ours. The map pane can still be
    -- changing size for a moment after that (maximized / windowed is applied as the window opens, and the
    -- full-screen stretch in MapFrameDrag resizes it and makes the map re-fit, which resets the view): every
    -- time the pane changes size in the first second, put the view back again, worked out for the new size.
    local openedAt = 0
    local pending = false
    local function RestoreSoon()
        if pending then return end
        pending = true
        C_Timer.After(0, function() pending = false; Restore() end)
    end
    WorldMapFrame:HookScript("OnShow", function()
        openedAt = GetTime()
        RestoreSoon()
        C_Timer.After(0.3, function() if WorldMapFrame:IsShown() then Restore() end end)
    end)
    sc:HookScript("OnSizeChanged", function()
        if WorldMapFrame:IsShown() and GetTime() - openedAt < 1 then RestoreSoon() end
    end)
    -- the full-screen stretch tells the map to re-fit (MapFrameDrag): that resets the view, so put it back
    ns.RestoreMapViewIfOpening = function()
        if WorldMapFrame:IsShown() and GetTime() - openedAt < 1 then RestoreSoon() end
    end
end)
