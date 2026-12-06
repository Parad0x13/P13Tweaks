-- Farming map overlay: shows where to go next (data and rules in Survey.lua).
--
--   yellow cells  = new ground: unvisited cells next to visited ones
--   purple cells  = visited but not done, and away long enough for respawns: come back now
--   with /p13 farm grid: green = done, grey = visited, not done, respawns not due yet
--   dots          = spawn points: green confirmed (a respawn seen there), white likely (one mob, seen
--                   within ~10 yd), orange candidate (one mob, only seen from further away)
--
-- Drawing as in P13Tweaks FarmHeat.lua: a layer frame on WorldMapFrame.ScrollContainer.Child, points at
-- (x * width, -y * height); redrawn only when the map, its size, the data or the 30 s clock changes.

local _, ns = ...

local WHITE = "Interface\\Buttons\\WHITE8X8"
local DOT_PX = 9          -- spawn dot size on screen (pixels)
local DOT = "Interface\\AddOns\\P13Tweaks\\Media\\Dot.tga"     -- round dot (made for 0.22.1)
local COLORS = { confirmed = { 0.3, 1, 0.3 }, likely = { 1, 1, 1 }, candidate = { 1, 0.5, 0 } }

local layer, legend
local pool, used = {}, 0
local lastSig

local function Tex(drawLayer, r, g, b, a, file)
    used = used + 1
    local t = pool[used]
    if not t then
        t = layer:CreateTexture(nil, "ARTWORK")
        pool[used] = t
    end
    t:SetTexture(file or WHITE)
    t:SetDrawLayer(drawLayer)
    t:SetVertexColor(r, g, b, a)   -- (transparency goes in the colour: SetAlpha here made the squares solid, 0.25.1)
    t:ClearAllPoints()
    t:Show()
    return t
end

-- Spawn location dots drawn on the shown map, for the hover tooltip: { x, y (0-1), npc, p }
local drawn, drawnMap = {}, nil

local function Clear()
    for i = 1, used do pool[i]:Hide() end
    used = 0
    if legend then legend:Hide() end
    drawn, drawnMap = {}, nil
end

local function Place()
    local DB = ns.DB
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    local child = sc and sc.Child
    if not (DB and layer and child and WorldMapFrame:IsShown()) then return end
    local map = WorldMapFrame:GetMapID()
    local scale, W, H = sc:GetCanvasScale(), child:GetWidth(), child:GetHeight()
    if not (map and scale and scale > 0 and W and W > 0 and H and H > 0) then return end
    local now = time()
    local sig = ("%d:%d:%d:%d:%d:%d:%s:%s:%s"):format(map, scale * 1e4, W * 10, H * 10, ns.Version(),
        math.floor(now / 30), tostring(DB.showMap), tostring(DB.showGrid),
        tostring(ns.heatKey) .. tostring(DB.wealthHeat) .. tostring(DB.wealthExtra) .. tostring(DB.priceMode))
    if sig == lastSig then return end
    lastSig = sig

    Clear()
    -- heatmap (Heat.lua): drawn first, under everything else on this layer, and also when the survey
    -- overlay is off (0.35.2: it used to sit behind the overlay check, so it showed only on the minimap)
    local heatList = ns.HeatPoints(map)   -- a clicked mob's or item's heatmap, or the wealth heatmap
    if heatList then
        local across = ns.MapYardsAcross(map)
        for _, e in ipairs(heatList) do
            if e.x and e.y then
                local size = math.max(across and e.yd / across * W or 0, 14 / scale)
                local r, g, b, a = ns.HeatColor(e.w)
                local t = Tex("BACKGROUND", r, g, b, a, ns.BLOB)
                t:SetSize(size, size)
                t:SetPoint("CENTER", layer, "TOPLEFT", e.x / 100 * W, -e.y / 100 * H)
            end
        end
    end

    local cells = DB.cells[map]
    if not DB.showMap or not cells or not next(cells) then return end


    local GRID = ns.GRID
    local cw, ch = W / GRID, H / GRID
    local function Cell(k, drawLayer, r, g, b, a)
        local cx, cy = ns.CellXY(k)
        local t = Tex(drawLayer, r, g, b, a)
        t:SetSize(cw, ch)
        t:SetPoint("TOPLEFT", layer, "TOPLEFT", cx * cw, -cy * ch)
    end

    -- targets: new ground and cells due for a revisit
    local targets = {}
    local frontier = ns.Frontier(map, cells)
    for _, k in ipairs(frontier) do targets[#targets + 1] = k end
    local revisit = 0
    for k, c in pairs(cells) do
        if not c.done and now - c.last >= ns.REVISIT then
            targets[#targets + 1] = k
            revisit = revisit + 1
        end
    end

    -- (a separate cyan "nearest square" was drawn here until 0.22.3; it disagreed with the guide's Next,
    -- so the only "go here" marker is now the guide's labelled ring below)
    local nearest

    local done = 0
    for k, c in pairs(cells) do
        if c.done then
            done = done + 1
            if DB.showGrid then Cell(k, "BACKGROUND", 0.2, 0.9, 0.2, 0.2) end
        elseif now - c.last >= ns.REVISIT then
            if k ~= nearest then Cell(k, "BORDER", 0.7, 0.3, 1, 0.35) end
        elseif DB.showGrid then
            Cell(k, "BACKGROUND", 0.6, 0.6, 0.7, 0.15)
        end
    end
    for _, k in ipairs(frontier) do
        if k ~= nearest then Cell(k, "BORDER", 1, 0.85, 0, 0.3) end
    end

    local count = { confirmed = 0, likely = 0, candidate = 0 }
    local dot = DOT_PX / scale   -- the same size on screen at any zoom (was growing with the map, 0.22)

    -- (The guide's Next task is not marked on the map: the user didn't want it highlighted, 0.22.4.
    -- Earlier versions drew rings around the Next mob's spawns, then one labelled ring on its target.)
    drawnMap = map
    for npc, list in pairs(DB.points[map] or {}) do
        for _, p in pairs(list) do
            if p.x and p.y then
                local c = ns.Confidence(p)
                count[c] = count[c] + 1
                local col = COLORS[c]
                local t = Tex("OVERLAY", col[1], col[2], col[3], 0.95, DOT)
                t:SetSize(dot, dot)
                t:SetPoint("CENTER", layer, "TOPLEFT", p.x / 100 * W, -p.y / 100 * H)
                drawn[#drawn + 1] = { x = p.x / 100, y = p.y / 100, npc = npc, p = p, t = t, size = dot, col = col }
            end
        end
    end

    local visited = 0
    for _ in pairs(cells) do visited = visited + 1 end
    legend:SetText(("|cff33ff99Farming|r  |cffffd900new ground|r %d   |cffb34dffrevisit now|r %d   "
        .. "done %d%%     spawn locations: |cff4dff4dconfirmed|r %d   |cfffffffflikely|r %d   "
        .. "|cffff8000candidate|r %d")
        :format(#frontier, revisit, math.floor(done / visited * 100 + 0.5), count.confirmed, count.likely,
        count.candidate))
    legend:Show()
end

local function EnsureLayer()
    if layer then return true end
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    if not (sc and sc.Child and sc.GetCanvasScale) then return false end
    layer = CreateFrame("Frame", nil, sc.Child)
    layer:SetAllPoints(sc.Child)
    layer:SetFrameLevel(sc.Child:GetFrameLevel() + 17)   -- above the terrain, under the icon layers
    legend = WorldMapFrame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    legend:SetPoint("BOTTOMLEFT", sc, "BOTTOMLEFT", 6, 6)
    legend:Hide()


    local poll = CreateFrame("Frame", nil, WorldMapFrame)
    poll:SetScript("OnUpdate", function()
        Place()
        ns.MapHover()
    end)
    poll:SetScript("OnHide", function() ns.MapHover(true) end)
    return true
end

------------------------------------------------------------------------------------------------------
-- Hover tooltip: the dots are plain textures (no mouse), so the cursor is checked against the drawn
-- dots every frame; within HOVER_PX screen pixels of one, a tooltip names the mob and its location.

local HOVER_PX = 8
local hovered   -- the dot whose tooltip is showing (nil = we don't own the tooltip)

local CONF_TEXT = {
    confirmed = "|cff4dff4dConfirmed|r - a respawn was seen here",
    likely = "|cffffffffLikely|r - one mob seen here from within ~10 yd",
    candidate = "|cffff8000Candidate|r - one mob seen here, only from a distance",
}

local function Ago(t)
    local s = time() - (t or 0)
    if s < 90 then return s .. " s ago" end
    if s < 5400 then return math.floor(s / 60 + 0.5) .. " min ago" end
    if s < 172800 then return math.floor(s / 3600 + 0.5) .. " h ago" end
    return math.floor(s / 86400 + 0.5) .. " days ago"
end

-- Cursor position on the map picture (0-1), or nil.
local function CursorOnMap(sc)
    if sc.GetNormalizedCursorPosition then
        local ok, x, y = pcall(sc.GetNormalizedCursorPosition, sc)
        if ok and x and y then return x, y end
    end
    local child = sc.Child
    local left, top = child:GetLeft(), child:GetTop()
    if not (left and top) then return nil end
    local cx, cy = GetCursorPosition()
    local s = child:GetEffectiveScale()
    return (cx / s - left) / child:GetWidth(), (top - cy / s) / child:GetHeight()
end

local function FillTooltip(d)
    local DB, p, npc = ns.DB, d.p, d.npc
    local zone = DB.zones[drawnMap]
    local mob = zone and zone.mobs[npc]
    local name = (mob and mob.name) or ns.NpcName(npc)
    local lvl = ""
    if mob and mob.minLvl then
        local function One(l) return l == -1 and "??" or tostring(l) end
        lvl = mob.minLvl == mob.maxLvl and (" (level " .. One(mob.minLvl) .. ")")
            or (" (level " .. One(mob.minLvl) .. "-" .. One(mob.maxLvl) .. ")")
    end
    GameTooltip:SetText(name .. lvl, 1, 0.82, 0)
    GameTooltip:AddLine(CONF_TEXT[ns.Confidence(p)], 1, 1, 1, true)
    GameTooltip:AddLine(("Accuracy: about ±%s yd"):format(ns.PointAcc(p)), 0.8, 0.8, 0.8)
    GameTooltip:AddLine(("Mobs seen here: %d, last %s"):format(#p.gl, Ago(p.last)), 0.8, 0.8, 0.8)
    local eta = ns.PointEta and ns.PointEta(npc, p)
    if eta and eta > 0 then
        GameTooltip:AddLine("Killed - back in about " .. ns.Clock(eta), 0.6, 0.9, 1)
    end
    local goal = DB.killTarget or 100
    local k = ns.DropStats(npc, drawnMap).sampled
    GameTooltip:AddLine("Kills here: " .. ns.KillPctText(k, goal) .. " of the goal", 0.8, 0.8, 0.8)
end

-- While a dot is hovered, every location of the same mob is drawn a bit bigger and the rest a bit
-- fainter (npc = nil puts them all back).
local HL_GROW, HL_FADE = 1.4, 0.45
local function Highlight(npc)
    for _, d in ipairs(drawn) do
        local c = d.col
        if not npc then
            d.t:SetSize(d.size, d.size)
            d.t:SetVertexColor(c[1], c[2], c[3], 0.95)
        elseif d.npc == npc then
            d.t:SetSize(d.size * HL_GROW, d.size * HL_GROW)
            d.t:SetVertexColor(c[1], c[2], c[3], 0.95)
        else
            d.t:SetSize(d.size, d.size)
            d.t:SetVertexColor(c[1], c[2], c[3], 0.95 * HL_FADE)
        end
    end
end

function ns.MapHover(hide)
    local sc = WorldMapFrame and WorldMapFrame.ScrollContainer
    local best
    if not hide and sc and drawnMap and #drawn > 0 and sc:IsMouseOver() then
        local x, y = CursorOnMap(sc)
        if x then
            local child, scale = sc.Child, sc:GetCanvasScale()
            local px, py = child:GetWidth() * scale, child:GetHeight() * scale   -- map size on screen
            local bd = HOVER_PX * HOVER_PX
            for _, d in ipairs(drawn) do
                local dx, dy = (d.x - x) * px, (d.y - y) * py
                local dist = dx * dx + dy * dy
                if dist <= bd then best, bd = d, dist end
            end
        end
    end
    if best then
        if best ~= hovered then
            GameTooltip:SetOwner(WorldMapFrame, "ANCHOR_CURSOR")
            FillTooltip(best)
            GameTooltip:Show()
            if not hovered or hovered.npc ~= best.npc or hovered.t ~= best.t then Highlight(best.npc) end
            hovered = best
        end
    elseif hovered then
        if GameTooltip:GetOwner() == WorldMapFrame then GameTooltip:Hide() end
        Highlight(nil)
        hovered = nil
    end
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function()
    if not EnsureLayer() then
        -- the world map is load-on-demand on some clients
        local f = CreateFrame("Frame")
        f:RegisterEvent("ADDON_LOADED")
        f:SetScript("OnEvent", function(self) if EnsureLayer() then self:UnregisterAllEvents() end end)
    end
end)
