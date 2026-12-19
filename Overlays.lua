--[[
    Xius Flight Map — Player arrow, coordinates, and optional map layers
    Boss entrances, interiors, group members, gathering spots, learned NPCs,
    and the other faction's capitals. Uses game map data, not a third-party list.
]]

local _, ns = ...

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local string_format = string.format
local CreateFrame = CreateFrame

local Safe = ns.Safe
local Data = ns.Data
local Theme = ns.Theme
local Tiles = ns.TileEngine
local Overlays = {}
ns.Overlays = Overlays

local CITY_MAPS = {
    [1453] = "Alliance", -- Stormwind
    [1455] = "Alliance", -- Ironforge
    [1457] = "Alliance", -- Darnassus
    [1947] = "Alliance", -- Exodar
    [1454] = "Horde", -- Orgrimmar
    [1456] = "Horde", -- Thunder Bluff
    [1458] = "Horde", -- Undercity
    [1954] = "Horde", -- Silvermoon
    [1955] = "Neutral", -- Shattrath
}

local state = {
    viewport = nil,
    layer = nil,
    player = nil,
    coord = nil,
    pool = {},
    active = {},
    route = nil,
    detailMap = nil,
    ticker = nil,
}

local function DB()
    return ns.db or ns.InitDB()
end

local function PlayerFaction()
    if type(UnitFactionGroup) ~= "function" then
        return nil
    end
    local ok, faction = pcall(UnitFactionGroup, "player")
    return ok and Safe.String(faction) or nil
end

local function MapName(mapID)
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            return Safe.String(info.name, "") or ""
        end
    end
    return ""
end

local function Project(mapID, x, y)
    return Tiles.ZonePosToCanvas(mapID, x, y)
end

local function Acquire()
    local btn = state.pool[#state.pool]
    if btn then
        state.pool[#state.pool] = nil
        return btn
    end
    btn = CreateFrame("Button", nil, state.layer)
    btn:SetSize(16, 16)
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    btn.icon = icon
    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", btn, "BOTTOM", 0, 0)
    btn.label = label
    btn:SetScript("OnEnter", function(self)
        if not self.tip then
            return
        end
        local pal = Theme.GetPalette()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.tip, pal.gold[1], pal.gold[2], pal.gold[3])
        if self.tip2 then
            GameTooltip:AddLine(self.tip2, pal.ink[1], pal.ink[2], pal.ink[3], true)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    btn:SetScript("OnClick", function(self)
        if self.followUnit and DB().followOnClick ~= false and ns.State then
            if ns.State.followUnit == self.followUnit then
                ns.State.followUnit = nil
            else
                ns.State.followUnit = self.followUnit
            end
            return
        end
        if self.detailMap and Overlays.OpenDetail then
            Overlays.OpenDetail(self.detailMap, self.tip)
            return
        end
        if self.gps and ns.GPS then
            ns.GPS.SetWaypoint(self.gps.mapID, self.gps.x, self.gps.y, self.tip)
        end
    end)
    return btn
end

local function ReleaseAll()
    for i = #state.active, 1, -1 do
        local btn = state.active[i]
        btn:Hide()
        btn.gps = nil
        btn.detailMap = nil
        btn.followUnit = nil
        state.pool[#state.pool + 1] = btn
        state.active[i] = nil
    end
end

local function Place(cam, vw, vh, cx, cy, size, texture, tip, tip2, gps, detailMap)
    if not (cx and cy and cam) then
        return
    end
    local vx = cam.panX + cx * cam.scale
    local vy = cam.panY + cy * cam.scale
    if vx < -20 or vy < -20 or vx > vw + 20 or vy > vh + 20 then
        return
    end
    local btn = Acquire()
    btn:SetSize(size, size)
    btn.icon:SetTexture(texture)
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", state.layer, "TOPLEFT", vx, -vy)
    btn.tip = tip
    btn.tip2 = tip2
    btn.gps = gps
    btn.detailMap = detailMap
    btn.followUnit = nil
    btn.label:SetText("")
    btn:Show()
    state.active[#state.active + 1] = btn
    return btn
end

local function ScanMaps(callback)
    local roots = {}
    local display = Tiles.GetDisplayMapID()
    if display == 947 then
        roots[1], roots[2] = 1414, 1415
    elseif display == 1945 or (Data.CONTINENTS[display] and Data.CONTINENTS[display].notOnAzeroth) then
        roots[1] = 1945
    else
        roots[1] = ns.State.continentID or 1415
    end
    for _, root in ipairs(roots) do
        callback(root)
        if C_Map and C_Map.GetMapChildrenInfo then
            local ok, kids = pcall(C_Map.GetMapChildrenInfo, root)
            if ok and type(kids) == "table" and not Safe.IsSecret(kids) then
                for _, child in ipairs(kids) do
                    local id = type(child) == "table" and Safe.Number(child.mapID) or nil
                    if id then
                        callback(id)
                    end
                end
            end
        end
    end
end

local function AddBosses(cam, vw, vh)
    if DB().showBosses == false then
        return
    end
    if not (C_EncounterJournal and C_EncounterJournal.GetDungeonEntrancesForMap) then
        return
    end
    ScanMaps(function(mapID)
        local ok, list = pcall(C_EncounterJournal.GetDungeonEntrancesForMap, mapID)
        if not ok or type(list) ~= "table" or Safe.IsSecret(list) then
            return
        end
        for _, info in ipairs(list) do
            if type(info) == "table" and not Safe.IsSecret(info) and info.position and info.position.GetXY then
                local okXY, x, y = pcall(info.position.GetXY, info.position)
                x = okXY and Safe.Number(x) or nil
                y = okXY and Safe.Number(y) or nil
                if x and y then
                    local cx, cy = Project(mapID, x, y)
                    local name = Safe.String(info.name, "Dungeon") or "Dungeon"
                    local detailMap = nil
                    local journalID = Safe.Number(info.journalInstanceID)
                    if journalID and type(EJ_GetInstanceInfo) == "function" then
                        local okI, _, _, _, _, _, _, areaMap = pcall(EJ_GetInstanceInfo, journalID)
                        areaMap = okI and Safe.Number(areaMap) or nil
                        if areaMap and areaMap > 0 then
                            detailMap = areaMap
                        end
                    end
                    Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(16),
                        "Interface\\Icons\\INV_Misc_Head_Dragon_01",
                        name, detailMap and "Dungeon entrance. Click to open its map." or "Dungeon entrance. Click to set GPS.",
                        detailMap and nil or { mapID = mapID, x = x, y = y }, detailMap)
                end
            end
        end
    end)
end

local function CityCenter(mapID, parentID)
    if not (C_Map and C_Map.GetMapRectOnMap) then
        return nil
    end
    local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, mapID, parentID)
    l, r, t, b = ok and Safe.Number(l), ok and Safe.Number(r), ok and Safe.Number(t), ok and Safe.Number(b)
    if l and r and t and b and r > l and b > t then
        return (l + r) * 0.5, (t + b) * 0.5
    end
    return nil
end

local function AddCities(cam, vw, vh, otherOnly)
    local faction = PlayerFaction()
    ScanMaps(function(mapID)
        if not CITY_MAPS[mapID] then
            return
        end
        local side = CITY_MAPS[mapID]
        if otherOnly then
            if not faction or side == "Neutral" or side == faction then
                return
            end
        elseif side ~= "Neutral" and faction and side ~= faction then
            return
        end
        local parent = ns.State.continentID or 1415
        local mx, my = CityCenter(mapID, parent)
        if not mx then
            mx, my = CityCenter(mapID, 947)
            parent = 947
        end
        if not mx then
            return
        end
        local cx, cy = Project(parent, mx, my)
        local name = MapName(mapID)
        Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(14),
            "Interface\\Icons\\INV_Misc_Map_01",
            name, otherOnly and "Other faction city. Click to view its map." or "City map. Click to open.",
            nil, mapID)
    end)
end

local function AddMapLinks(cam, vw, vh)
    if not (C_Map and C_Map.GetMapLinksForMap) then
        return
    end
    ScanMaps(function(mapID)
        local ok, links = pcall(C_Map.GetMapLinksForMap, mapID)
        if not ok or type(links) ~= "table" or Safe.IsSecret(links) then
            return
        end
        for _, link in ipairs(links) do
            if type(link) == "table" and not Safe.IsSecret(link) and link.position and link.position.GetXY then
                local linked = Safe.Number(link.linkedUiMapID)
                if linked and linked > 0 and not CITY_MAPS[linked] then
                    local okXY, x, y = pcall(link.position.GetXY, link.position)
                    x = okXY and Safe.Number(x) or nil
                    y = okXY and Safe.Number(y) or nil
                    if x and y then
                        local cx, cy = Project(mapID, x, y)
                        local name = Safe.String(link.name, "") or MapName(linked)
                        Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(14),
                            "Interface\\Icons\\INV_Misc_Map_01",
                            name ~= "" and name or "Interior",
                            "Click to open this map.",
                            nil, linked)
                    end
                end
            end
        end
    end)
end

local function AddPlaceNames(cam, vw, vh)
    if DB().showPlaceNames == false or not (C_Map and C_Map.GetMapChildrenInfo) then
        return
    end
    local bw, bh = Tiles.GetDimensions()
    local base = math_min(vw / math_max(1, bw), vh / math_max(1, bh))
    if cam.scale < base * 1.35 then
        return
    end
    ScanMaps(function(mapID)
        local ok, kids = pcall(C_Map.GetMapChildrenInfo, mapID)
        if not ok or type(kids) ~= "table" or Safe.IsSecret(kids) then
            return
        end
        for _, child in ipairs(kids) do
            local zoneID = type(child) == "table" and Safe.Number(child.mapID) or nil
            if zoneID then
                local mx, my = CityCenter(zoneID, mapID)
                if mx then
                    local cx, cy = Project(mapID, mx, my)
                    local name = Safe.String(child.name, "") or MapName(zoneID)
                    local pin = Place(cam, vw, vh, cx, cy, 8,
                        "Interface\\Buttons\\WHITE8X8",
                        name, nil, nil, nil)
                    if pin then
                        pin.icon:SetVertexColor(1, 1, 1, 0)
                        pin.label:SetText(name)
                    end
                end
            end
        end
    end)
end

local function AddGathering(cam, vw, vh)
    if DB().showGathering == false or not ns.Services then
        return
    end
    for _, node in ipairs(ns.Services.Gathering()) do
        local cx, cy = Project(node.mapID, node.x, node.y)
        local icon = (node.kind == "mine") and "Interface\\Icons\\Trade_Mining" or "Interface\\Icons\\Trade_Herbalism"
        Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(12), icon,
            (node.kind == "mine") and "Mining node" or "Herb",
            node.zone, { mapID = node.mapID, x = node.x, y = node.y }, nil)
    end
end

local function AddNPCs(cam, vw, vh)
    if DB().showNPCs == false or not ns.Services then
        return
    end
    for _, rec in ipairs(ns.Services.List()) do
        local cx, cy = Project(rec.mapID, rec.x, rec.y)
        local icon = (rec.kind == "trainer") and "Interface\\Icons\\INV_Misc_Book_09" or "Interface\\Icons\\INV_Misc_Bag_10"
        Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(13), icon,
            rec.name, rec.zone, { mapID = rec.mapID, x = rec.x, y = rec.y }, nil)
    end
end

local function AddGroup(cam, vw, vh)
    if DB().showGroup == false then
        return
    end
    local n = 0
    if type(GetNumGroupMembers) == "function" then
        local ok, count = pcall(GetNumGroupMembers)
        n = ok and Safe.Number(count, 0) or 0
    end
    local raid = type(IsInRaid) == "function" and IsInRaid()
    for i = 1, n do
        local unit = raid and ("raid" .. i) or ("party" .. i)
        if type(UnitIsUnit) == "function" and UnitIsUnit(unit, "player") then
            -- skip self; the player arrow covers that
        else
            local cx, cy = Tiles.UnitCanvasPos(unit)
            if cx then
                local name = UnitName and Safe.String(select(2, pcall(UnitName, unit)), unit) or unit
                local pin = Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(16),
                    "Interface\\Minimap\\PartyMemberBlip",
                    name, "Group member. Click to follow.", nil, nil)
                if pin then
                    pin.followUnit = unit
                    if type(SetPortraitTexture) == "function" and pin.icon then
                        pcall(SetPortraitTexture, pin.icon, unit)
                    end
                end
            end
        end
    end
end

local function RefreshPlayer(cam, vw, vh)
    local db = DB()
    local arrow = state.player
    if not arrow then
        return
    end
    if db.showPlayerArrow == false then
        arrow:Hide()
    else
        local cx, cy, facing = Tiles.UnitCanvasPos("player")
        if cx and cy then
            local vx = cam.panX + cx * cam.scale
            local vy = cam.panY + cy * cam.scale
            local scale = Safe.Number(db.playerArrowScale, 1) or 1
            local size = Data.ScaleOverlayIcon(18) * scale
            arrow:SetSize(size, size)
            arrow:ClearAllPoints()
            arrow:SetPoint("CENTER", state.layer, "TOPLEFT", vx, -vy)
            if facing and arrow.tex.SetRotation then
                arrow.tex:SetRotation(-facing)
            end
            arrow:Show()
        else
            arrow:Hide()
        end
    end
    if state.coord then
        if db.showCoords == false then
            state.coord:Hide()
        else
            local _, _, _, mapID, mx, my = Tiles.UnitCanvasPos("player")
            local cursor = ""
            if state.viewport and state.viewport.GetLeft then
                local cxp, cyp = Safe.Cursor()
                local es = Safe.Number(state.viewport:GetEffectiveScale(), 1) or 1
                local left = Safe.Number(state.viewport:GetLeft())
                local top = Safe.Number(state.viewport:GetTop())
                if cxp and left and top then
                    local vx = (cxp / es) - left
                    local vy = top - (cyp / es)
                    local canvasX = (vx - cam.panX) / math_max(0.01, cam.scale)
                    local canvasY = (vy - cam.panY) / math_max(0.01, cam.scale)
                    local _, wx, wy = Tiles.CanvasToWaypoint(canvasX, canvasY)
                    if wx then
                        cursor = string_format("Cursor %.1f, %.1f   ", wx * 100, wy * 100)
                    end
                end
            end
            if mx then
                state.coord:SetText(cursor .. string_format("Player %.1f, %.1f", mx * 100, my * 100))
            else
                state.coord:SetText(cursor)
            end
            state.coord:Show()
        end
    end
end

local function RefreshRoute(cam)
    local line = state.route
    if not line then
        return
    end
    local wp = ns.GPS and ns.GPS.GetWaypoint()
    if not wp or DB().gpsRouteLine == false then
        line:Hide()
        return
    end
    local pcx, pcy = Tiles.UnitCanvasPos("player")
    local dcx, dcy = Project(wp.mapID, wp.x, wp.y)
    if not (pcx and dcx) then
        line:Hide()
        return
    end
    local x1 = cam.panX + pcx * cam.scale
    local y1 = cam.panY + pcy * cam.scale
    local x2 = cam.panX + dcx * cam.scale
    local y2 = cam.panY + dcy * cam.scale
    if line.SetStartPoint then
        line:SetThickness(2)
        line:SetColorTexture(0.95, 0.82, 0.35, 0.9)
        line:SetStartPoint("TOPLEFT", state.layer, x1, -y1)
        line:SetEndPoint("TOPLEFT", state.layer, x2, -y2)
        line:Show()
    end
end

function Overlays.Init(viewport)
    if state.layer or not viewport then
        return
    end
    state.viewport = viewport
    local layer = CreateFrame("Frame", nil, viewport)
    layer:SetAllPoints(viewport)
    layer:SetFrameLevel(viewport:GetFrameLevel() + 28)
    layer:EnableMouse(false)
    state.layer = layer

    local arrow = CreateFrame("Button", nil, layer)
    arrow:SetSize(18, 18)
    arrow:EnableMouse(true)
    local tex = arrow:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\Minimap\\MinimapArrow")
    arrow.tex = tex
    arrow:SetScript("OnClick", function()
        if DB().followOnClick == false or not ns.State then
            return
        end
        if ns.State.followUnit == "player" then
            ns.State.followUnit = nil
        else
            ns.State.followUnit = "player"
        end
    end)
    arrow:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("You")
        GameTooltip:AddLine("Click to follow.", 1, 1, 1)
        GameTooltip:Show()
    end)
    arrow:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    arrow:Hide()
    state.player = arrow

    local coord = viewport:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    coord:SetPoint("BOTTOMLEFT", viewport, "BOTTOMLEFT", 8, 6)
    coord:SetTextColor(1, 0.9, 0.55)
    state.coord = coord

    if layer.CreateLine then
        state.route = layer:CreateLine(nil, "OVERLAY")
        state.route:Hide()
    end

    local ticker = CreateFrame("Frame")
    ticker.acc = 0
    ticker:SetScript("OnUpdate", function(self, elapsed)
        if not (ns.UI and ns.UI.frame and ns.UI.frame:IsShown()) then
            return
        end
        self.acc = self.acc + (Safe.Number(elapsed, 0.05) or 0.05)
        if self.acc < 0.12 then
            return
        end
        self.acc = 0
        Overlays.Refresh()
        local unit = ns.State and ns.State.followUnit
        if not unit and DB().followPlayer then
            unit = "player"
        end
        if unit and ns.UI and ns.UI.FollowUnit then
            ns.UI.FollowUnit(unit)
        end
    end)
    state.ticker = ticker
end

function Overlays.GetDetailMap()
    return state.detailMap
end

function Overlays.OpenDetail(mapID, title)
    if not mapID or not Tiles.ShowNativeMap then
        return
    end
    state.detailMap = mapID
    Tiles.ShowNativeMap(mapID)
    if ns.UI and ns.UI.titleText and title then
        ns.UI.titleText:SetText(title)
    end
    if ns.UI and ns.UI.ResetView then
        ns.UI.ResetView(true, false)
    end
end

function Overlays.CloseDetail()
    if not state.detailMap then
        return false
    end
    state.detailMap = nil
    return true
end

function Overlays.Refresh(cam, vw, vh)
    if not state.layer then
        return
    end
    cam = cam or (ns.State and ns.State.cam)
    if not cam then
        return
    end
    if not vw then
        vw = Safe.Width(state.viewport, 860) or 860
        vh = Safe.Height(state.viewport, 560) or 560
    end
    ReleaseAll()
    RefreshPlayer(cam, vw, vh)
    AddBosses(cam, vw, vh)
    if DB().showInteriors ~= false then
        AddCities(cam, vw, vh, false)
    end
    if DB().showOtherFaction then
        AddCities(cam, vw, vh, true)
    end
    if DB().showInteriors ~= false then
        AddMapLinks(cam, vw, vh)
    end
    AddPlaceNames(cam, vw, vh)
    AddGathering(cam, vw, vh)
    AddNPCs(cam, vw, vh)
    AddGroup(cam, vw, vh)
    local wp = ns.GPS and ns.GPS.GetWaypoint()
    if wp then
        local cx, cy = Project(wp.mapID, wp.x, wp.y)
        Place(cam, vw, vh, cx, cy, Data.ScaleOverlayIcon(16),
            "Interface\\Icons\\INV_Misc_Note_01",
            wp.title or "Destination", "GPS destination", nil, nil)
    end
    RefreshRoute(cam)
end

function Overlays.Clear()
    ReleaseAll()
    if state.player then
        state.player:Hide()
    end
    if state.route then
        state.route:Hide()
    end
end
