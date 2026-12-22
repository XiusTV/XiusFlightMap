--[[
    Xius Maps — Lightweight World Map Pins
    Flight points, clickable dungeon/raid entrances, and optional town services.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_abs = math.abs
local math_floor = math.floor
local math_max = math.max
local math_min = math.min
local math_sqrt = math.sqrt
local table_remove = table.remove
local format = string.format

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local UnitFactionGroup = UnitFactionGroup
local UnitLevel = UnitLevel

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local PIN_SIZE_FLIGHT = 28
local PIN_SIZE_PORTAL = 20
local PIN_SIZE_TOWN = 14
local PIN_SIZE_TRANSIT = 22
local MAX_TRANSIT_LINES = 1600
local TOWN_TEX = {
    Innkeeper = "Interface\\Minimap\\Tracking\\Innkeeper",
    Banker = "Interface\\Minimap\\Tracking\\Banker",
    Repair = "Interface\\Minimap\\Tracking\\Repair",
    Trainer = "Interface\\Minimap\\Tracking\\Class",
    Vendor = "Interface\\Minimap\\Tracking\\Ammunition",
    Auctioneer = "Interface\\Minimap\\Tracking\\Auctioneer",
}
local MAX_FLIGHT_HOVER_LINES = 300
local SIDES = { Neutral = 0, Horde = 1, Alliance = 2 }
local PORTAL_FALLBACK = ns.Data.OCEAN_ROOT .. "maelstrom1.blp"
local TRANSIT_COLORS = {
    ship = { 0.36, 0.86, 1.00 },
    zeppelin = { 1.00, 0.64, 0.22 },
}
local FACTION_COLORS = {
    Alliance = { 0.38, 0.72, 1.00 },
    Horde = { 1.00, 0.36, 0.32 },
    Neutral = { 1.00, 0.86, 0.36 },
}

local WORLD_LABELS = {
    { text = "KALIMDOR",         u = 0.235, v = 0.440, minZ = 0.8, maxZ = 2.2, large = true,  color = { 0.96, 0.88, 0.66 } },
    { text = "EASTERN KINGDOMS", u = 0.755, v = 0.435, minZ = 0.8, maxZ = 2.2, large = true,  color = { 0.96, 0.88, 0.66 } },
    { text = "THE MAELSTROM",    u = 0.499, v = 0.5105, minZ = 0.8, maxZ = 2.4, large = false, color = { 0.58, 0.82, 0.96 } },
    { text = "ZEPHRAS ISLE",     u = 0.365, v = 0.630,  minZ = 0.8, maxZ = 5.0, large = false, color = { 0.96, 0.90, 0.72 } },
    { text = "Darnassus",        u = 0.165, v = 0.165, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
    { text = "Orgrimmar",        u = 0.292, v = 0.382, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
    { text = "Thunder Bluff",    u = 0.195, v = 0.482, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
    { text = "Undercity",        u = 0.724, v = 0.270, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
    { text = "Ironforge",        u = 0.748, v = 0.501, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
    { text = "Stormwind",        u = 0.715, v = 0.650, minZ = 1.0, maxZ = 4.5, large = false, color = { 1.0, 0.96, 0.85 } },
}

local ZONE_LEVELS = {
    -- Eastern Kingdoms
    [1429] = { 1, 10 },  -- Elwynn Forest
    [1426] = { 1, 10 },  -- Dun Morogh
    [1420] = { 1, 10 },  -- Tirisfal Glades
    [1436] = { 10, 20 }, -- Westfall
    [1432] = { 10, 20 }, -- Loch Modan
    [1421] = { 10, 20 }, -- Silverpine Forest
    [1433] = { 15, 25 }, -- Redridge Mountains
    [1431] = { 18, 30 }, -- Duskwood
    [1437] = { 20, 30 }, -- Wetlands
    [1424] = { 20, 30 }, -- Hillsbrad Foothills
    [1416] = { 30, 40 }, -- Alterac Mountains
    [1417] = { 30, 40 }, -- Arathi Highlands
    [1434] = { 30, 45 }, -- Stranglethorn Vale
    [1418] = { 35, 45 }, -- Badlands
    [1435] = { 35, 45 }, -- Swamp of Sorrows
    [1425] = { 40, 50 }, -- The Hinterlands
    [1427] = { 43, 50 }, -- Searing Gorge
    [1419] = { 45, 55 }, -- Blasted Lands
    [1428] = { 50, 58 }, -- Burning Steppes
    [1422] = { 51, 58 }, -- Western Plaguelands
    [1423] = { 53, 60 }, -- Eastern Plaguelands
    [1430] = { 55, 60 }, -- Deadwind Pass
    -- Kalimdor
    [1411] = { 1, 10 },  -- Durotar
    [1412] = { 1, 10 },  -- Mulgore
    [1438] = { 1, 10 },  -- Teldrassil
    [1439] = { 10, 20 }, -- Darkshore
    [1413] = { 10, 25 }, -- The Barrens
    [1442] = { 15, 27 }, -- Stonetalon Mountains
    [1440] = { 18, 30 }, -- Ashenvale
    [1441] = { 25, 35 }, -- Thousand Needles
    [1443] = { 30, 40 }, -- Desolace
    [1445] = { 35, 45 }, -- Dustwallow Marsh
    [1444] = { 40, 50 }, -- Feralas
    [1446] = { 40, 50 }, -- Tanaris
    [1447] = { 45, 55 }, -- Azshara
    [1448] = { 48, 55 }, -- Felwood
    [1449] = { 48, 55 }, -- Un'Goro Crater
    [1452] = { 53, 60 }, -- Winterspring
    [1451] = { 55, 60 }, -- Silithus
    [1450] = { 50, 60 }, -- Moonglade
}

local flightPool = {}
local portalPool = {}
local townPool = {}
local transitPool = {}
local transitLinePool = {}
local activeTransitLines = {}
local flightHoverLines = {}
local lastPinCtx = { active = false }
local lastHubCoords = {}
local transitState = { host = nil, cw = 0, ch = 0, zoom = 0, showPaths = false }
local DrawTransitPathsFor
local splineSamples = {}
local transitCtrl = {}
local hoveredTransitHub = nil
local hoveredTransitRoute = nil
local labelPool = {}
local zoneLabelPool = {}
local zoneNameCache = {}
local flightLists = {}
local townCache
local servicePin

local function Recycle(pool)
    for _, obj in pairs(pool) do
        obj:Hide()
    end
end

local function AcquireTransitLine(parent)
    local line = table_remove(transitLinePool)
    if not line then
        if not parent.CreateLine then
            return nil
        end
        line = parent:CreateLine(nil, "BORDER")
    end
    return line
end

local function HideTransitLines()
    for i = #activeTransitLines, 1, -1 do
        local line = activeTransitLines[i]
        line:Hide()
        transitLinePool[#transitLinePool + 1] = line
        activeTransitLines[i] = nil
    end
end

local function HideFlightHoverLines()
    for i = 1, #flightHoverLines do
        flightHoverLines[i]:Hide()
    end
end

local function NormFlightName(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
    local comma = s:find(",", 1, true)
    if comma and comma > 1 then
        s = s:sub(1, comma - 1):gsub("%s+$", "")
    end
    return s
end

local function DrawFlightHoverPaths(title)
    HideFlightHoverLines()
    local FP = ns.FlightPaths
    if not (lastPinCtx and FP and FP.nodes and FP.paths and title) then
        return
    end
    local key = NormFlightName(title)
    if not key then
        return
    end
    local parent, host, cw, ch, invScale = lastPinCtx.parent, lastPinCtx.host, lastPinCtx.cw, lastPinCtx.ch, lastPinCtx.invScale
    if not (parent and parent.CreateLine and host) then
        return
    end
    local matchIDs = {}
    for id, node in pairs(FP.nodes) do
        if NormFlightName(node[1]) == key then
            matchIDs[id] = node[2]
        end
    end
    if not next(matchIDs) then
        return
    end
    local lineIdx = 0
    local thick = 2.0 * invScale
    for _, path in ipairs(FP.paths) do
        local contIdx = matchIDs[path[1]]
        local pts = path[5]
        if contIdx and type(pts) == "table" and #pts >= 4 then
            local prevU, prevV
            for k = 1, #pts - 1, 2 do
                if lineIdx >= MAX_FLIGHT_HOVER_LINES then
                    return
                end
                local u, v = Geometry.WorldCoordsToHost(contIdx, pts[k], pts[k + 1], host)
                if u and v then
                    if prevU and prevV then
                        if math_max(prevU, u) >= -0.05 and math_min(prevU, u) <= 1.05
                            and math_max(prevV, v) >= -0.05 and math_min(prevV, v) <= 1.05 then
                            lineIdx = lineIdx + 1
                            local ln = flightHoverLines[lineIdx]
                            if not ln then
                                ln = parent:CreateLine(nil, "ARTWORK", nil, 4)
                                flightHoverLines[lineIdx] = ln
                            end
                            ln:SetThickness(thick)
                            ln:SetColorTexture(1.0, 0.85, 0.25, 0.88)
                            ln:SetStartPoint("TOPLEFT", parent, prevU * cw, -prevV * ch)
                            ln:SetEndPoint("TOPLEFT", parent, u * cw, -v * ch)
                            ln:Show()
                        end
                    end
                    prevU, prevV = u, v
                else
                    prevU, prevV = nil, nil
                end
            end
        end
    end
end

function WM.GetTownServices()
    return townCache or nil
end

local function UpdateTransitLineHighlight()
    for i = 1, #activeTransitLines do
        local line = activeTransitLines[i]
        local baseA = line._baseAlpha or 0.86
        local baseW = line._baseW or 2.0
        local isCasing = line._isCasing
        if hoveredTransitRoute then
            local rt = hoveredTransitRoute
            if (line._routeA == rt.a and line._routeB == rt.b) or (line._routeA == rt.b and line._routeB == rt.a) then
                line:SetThickness(baseW * (isCasing and 1.35 or 1.45))
                line:SetColorTexture(line._r, line._g, line._b, isCasing and 0.88 or 1.0)
            else
                line:SetThickness(baseW)
                line:SetColorTexture(line._r, line._g, line._b, isCasing and 0.12 or 0.18)
            end
        elseif hoveredTransitHub then
            if line._routeA == hoveredTransitHub or line._routeB == hoveredTransitHub then
                line:SetThickness(baseW * (isCasing and 1.35 or 1.45))
                line:SetColorTexture(line._r, line._g, line._b, isCasing and 0.88 or 1.0)
            else
                line:SetThickness(baseW)
                line:SetColorTexture(line._r, line._g, line._b, isCasing and 0.12 or 0.18)
            end
        else
            line:SetThickness(baseW)
            line:SetColorTexture(line._r, line._g, line._b, baseA)
        end
    end
end

local function AcquireButton(pool, parent, kind)
    for i = 1, #pool do
        if not pool[i]:IsShown() then
            return pool[i]
        end
    end
    local btn = CreateFrame("Button", nil, parent)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
    if kind == "portal" then
        local tex = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetAllPoints(btn)
        btn.tex = tex
    elseif kind == "flight" then
        local tex = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetAllPoints(btn)
        btn.tex = tex

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetTexture(ns.Data.ICON_ROOT .. "flight_lit.blp", "CLAMP", "CLAMP", "LINEAR")
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.75)
        btn.hl = hl
    elseif kind == "transit" then
        local tex = btn:CreateTexture(nil, "ARTWORK", nil, 1)
        tex:SetAllPoints(btn)
        btn.tex = tex

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetBlendMode("ADD")
        btn.hl = hl
    else
        local tex = btn:CreateTexture(nil, "ARTWORK")
        tex:SetAllPoints(btn)
        btn.tex = tex
    end
    btn._kind = kind

    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self._kind == "flight" then
            DrawFlightHoverPaths(self._title)
            GameTooltip:SetText(self._title or "Flight Point", 1, 0.82, 0)
            GameTooltip:AddLine(self._known and "Discovered" or "Undiscovered", self._known and 0.35 or 0.7, self._known and 0.9 or 0.7, self._known and 0.35 or 0.7)
            GameTooltip:AddLine("Hover shows real flight paths", 0.75, 0.75, 0.75)
        elseif self._kind == "portal" then
            GameTooltip:SetText(self._title or "Instance", self._raid and 0.35 or 1, self._raid and 1 or 0.82, self._raid and 0.45 or 0)
            if self._range then
                GameTooltip:AddLine(self._range, 0.85, 0.85, 0.85)
            end
            GameTooltip:AddLine("Click to open Dungeon Map", 0.55, 0.85, 1)
        elseif self._kind == "town" then
            GameTooltip:SetText(self._title or "Service", 1, 0.82, 0)
            if self._sub then
                GameTooltip:AddLine(self._sub, 0.85, 0.85, 0.85)
            end
        elseif self._kind == "transit" then
            local hub = self._hub
            hoveredTransitHub = self._hubID
            hoveredTransitRoute = self._route
            local db = ns.GetDB()
            if db.world and db.world.showTransitPaths then
                UpdateTransitLineHighlight()
            elseif DrawTransitPathsFor then
                HideTransitLines()
                DrawTransitPathsFor(self._hubID, self._route)
            end
            if hub then
                local dest = self._dest
                if dest then
                    local prefix = (hub.kind == "zeppelin") and "Zeppelin to " or "Boat to "
                    GameTooltip:SetText(prefix .. (dest.name or dest.short or "destination"), 1, 0.82, 0)
                    GameTooltip:AddLine(hub.name or "Transit", 0.75, 0.9, 1)
                else
                    GameTooltip:SetText(hub.name or "Transit", 1, 0.82, 0)
                    local fc = FACTION_COLORS[hub.faction] or { 0.85, 0.85, 0.85 }
                    GameTooltip:AddLine((hub.faction or "Neutral") .. " Transit", fc[1], fc[2], fc[3])
                    local T = ns.Transit
                    if T and T.GetRoutes and T.GetHubs then
                        local hubs = T.GetHubs()
                        for _, rt in ipairs(T.GetRoutes()) do
                            if rt.kind == "ship" or rt.kind == "zeppelin" then
                                local destID
                                if rt.a == hub.id then
                                    destID = rt.b
                                elseif (not rt.oneWay) and rt.b == hub.id then
                                    destID = rt.a
                                end
                                local other = destID and hubs[destID]
                                if other then
                                    local dc = rt.color or TRANSIT_COLORS[rt.kind] or { 0.85, 0.85, 0.85 }
                                    local prefix = (rt.kind == "zeppelin") and "Zeppelin to " or "Boat to "
                                    GameTooltip:AddLine(prefix .. other.name, dc[1], dc[2], dc[3])
                                end
                            end
                        end
                    end
                end
            end
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        if self._kind == "flight" then
            HideFlightHoverLines()
        elseif self._kind == "transit" and hoveredTransitHub == self._hubID then
            hoveredTransitHub = nil
            hoveredTransitRoute = nil
            local db = ns.GetDB()
            if db.world and db.world.showTransitPaths then
                UpdateTransitLineHighlight()
            else
                HideTransitLines()
            end
        end
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    if kind == "portal" then
        btn:SetScript("OnClick", function(self)
            if self._instanceID and ns.Dungeon and ns.Dungeon.Open then
                ns.Dungeon.Open(self._instanceID, self._floor)
            end
        end)
    end
    pool[#pool + 1] = btn
    return btn
end

local function NodeServesPlayer(node, playerFaction)
    local f = Safe.Number(node.faction)
    if f ~= nil then
        return f == SIDES.Neutral or (f == SIDES.Alliance and playerFaction == "Alliance") or (f == SIDES.Horde and playerFaction == "Horde")
    end
    local atlas = Safe.String(node.atlasName, "") or ""
    if atlas:find("Alliance", 1, true) then
        return playerFaction == "Alliance"
    elseif atlas:find("Horde", 1, true) then
        return playerFaction == "Horde"
    end
    return true
end

local function GetFlightList(contMapID)
    if flightLists[contMapID] then
        return flightLists[contMapID]
    end
    if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then
        return {}
    end
    local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, contMapID)
    if not ok or type(nodes) ~= "table" or Safe.IsSecret(nodes) then
        return {}
    end
    local playerFaction = Safe.String(UnitFactionGroup and UnitFactionGroup("player"), "Alliance")
    local FP = ns.FlightPaths
    local list = {}
    for _, node in ipairs(nodes) do
        if type(node) == "table" and not Safe.IsSecret(node) and NodeServesPlayer(node, playerFaction) then
            local name = Safe.String(node.name, "Flight Point")
            local pos = node.position
            if pos and not Safe.IsSecret(pos) and (not (FP and FP.IsValidNode) or FP.IsValidNode(name, contMapID, playerFaction)) then
                local u, v = Safe.Number(pos.x), Safe.Number(pos.y)
                if u and v then
                    list[#list + 1] = {
                        name = name,
                        u = u,
                        v = v,
                        known = not node.isUndiscovered,
                    }
                end
            end
        end
    end
    if #list > 0 then
        flightLists[contMapID] = list
    end
    return list
end

local function DrawFlights(parent, host, cw, ch, invScale)
    local sz = PIN_SIZE_FLIGHT * invScale
    for _, contMapID in ipairs({ 1415, 1414 }) do
        local list = GetFlightList(contMapID)
        for i = 1, #list do
            local item = list[i]
            local u, v = Geometry.Convert(contMapID, host, item.u, item.v)
            if u and v and u >= 0 and u <= 1 and v >= 0 and v <= 1 then
                local btn = AcquireButton(flightPool, parent, "flight")
                btn:SetSize(sz, sz)
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", parent, "TOPLEFT", u * cw, -v * ch)
                btn._title = item.name
                btn._known = item.known
                btn.tex:SetTexture(ns.Data.ICON_ROOT .. "flight_crisp.tga", "CLAMP", "CLAMP", "LINEAR")
                btn.tex:SetTexCoord(0, 1, 0, 1)
                if btn.tex.SetDesaturated then
                    pcall(btn.tex.SetDesaturated, btn.tex, not item.known)
                end
                if item.known then
                    btn.tex:SetVertexColor(1, 1, 1, 1)
                else
                    btn.tex:SetVertexColor(0.58, 0.62, 0.70, 0.85)
                end
                btn:Show()
            end
        end
    end
end

local function DrawPortalButton(parent, host, cw, ch, sz, instanceID, e, title, floor)
    local u, v = Geometry.WorldCoordsToHost(e.c, e.x, e.y, host)
    if not (u and v and u >= 0 and u <= 1 and v >= 0 and v <= 1) then
        return
    end
    local btn = AcquireButton(portalPool, parent, "portal")
    btn:SetSize(sz, sz)
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", parent, "TOPLEFT", u * cw, -v * ch)
    btn._instanceID = instanceID
    btn._floor = floor
    btn._title = title
    btn._raid = e.raid and true or false
    if e.lo and e.hi then
        btn._range = (e.lo == e.hi) and format("%s (Level %d)", e.raid and "Raid" or "Dungeon", e.lo)
            or format("%s (Level %d-%d)", e.raid and "Raid" or "Dungeon", e.lo, e.hi)
    else
        btn._range = e.raid and "Raid" or "Dungeon"
    end
    local atlasName = e.raid and "Raid" or "Dungeon"
    if btn.tex.SetAtlas and pcall(btn.tex.SetAtlas, btn.tex, atlasName, false) and btn.tex:GetTexture() then
        btn.tex:SetTexCoord(0, 1, 0, 1)
        btn.tex:SetVertexColor(1, 1, 1, 1)
    else
        btn.tex:SetTexture(PORTAL_FALLBACK)
        btn.tex:SetTexCoord(0, 1, 0, 1)
        if e.raid then
            btn.tex:SetVertexColor(0.22, 0.96, 0.40, 1)
        else
            btn.tex:SetVertexColor(0.25, 0.78, 1.0, 1)
        end
    end
    btn:Show()
end

local function DrawPortals(parent, host, cw, ch, invScale)
    local entrances = ns.DungeonEntrances
    if type(entrances) ~= "table" then
        return
    end
    local sz = PIN_SIZE_PORTAL * invScale
    local wings = ns.DungeonWingPortals
    local wingIDs = {}
    if type(wings) == "table" then
        for i = 1, #wings do
            wingIDs[wings[i].id] = true
        end
    end
    for instanceID, e in pairs(entrances) do
        if not wingIDs[instanceID] then
            local meta = ns.DungeonData and ns.DungeonData[instanceID]
            pcall(DrawPortalButton, parent, host, cw, ch, sz, instanceID, e, (meta and meta.name) or ("Instance " .. instanceID), nil)
        end
    end
    if type(wings) == "table" then
        for i = 1, #wings do
            local portal = wings[i]
            pcall(DrawPortalButton, parent, host, cw, ch, sz, portal.id, portal, portal.name, portal.floor)
        end
    end
end

local function TownLabel(rec)
    local title = string.lower((rec and rec.title) or "")
    if title:find("innkeeper", 1, true) then
        return "Innkeeper", "town"
    end
    if title:find("banker", 1, true) then
        return "Banker", "town"
    end
    if title:find("repair", 1, true) then
        return "Repair", "town"
    end
    if title:find("auctioneer", 1, true) then
        return "Auctioneer", "town"
    end
    if rec and rec.kind == "trainer" then
        return "Trainer", "service"
    end
    return "Vendor", "service"
end

local function LoadTownServicesOptional()
    if townCache ~= nil then
        return townCache or nil
    end
    if not (ns.Services and ns.Services.List) then
        return nil
    end
    local list = ns.Services.List()
    if type(list) ~= "table" then
        return nil
    end
    local services = {}
    for i = 1, #list do
        local rec = list[i]
        if rec and rec.mapID and rec.x and rec.y then
            local label, group = TownLabel(rec)
            services[#services + 1] = {
                mapID = rec.mapID,
                x = rec.x,
                y = rec.y,
                name = rec.name,
                title = rec.title,
                label = label,
                group = group,
                kind = rec.kind,
                faction = rec.faction,
            }
        end
    end
    townCache = services
    return townCache
end

local function SyncDuplicateTownsfolk()
end

function WM.SyncDuplicateTownsfolk()
    if lastPinCtx.active then
        SyncDuplicateTownsfolk(lastPinCtx.showFlights, lastPinCtx.showTowns, lastPinCtx.showServices)
    else
        SyncDuplicateTownsfolk(false, false, false)
    end
end

local function ServiceVisible(rec, showTowns, showServices)
    if type(rec) ~= "table" then
        return false
    end
    if rec.group == "town" or rec.kind == "town" then
        return showTowns and true or false
    end
    return showServices and true or false
end

local function PlaceTownButton(parent, host, cw, ch, invScale, rec, drawn)
    local mapID = Safe.Number(rec.mapID)
    local x, y = Safe.Number(rec.x), Safe.Number(rec.y)
    if not (mapID and x and y) then
        return drawn
    end
    local u, v = Geometry.Convert(mapID, host, x, y)
    if not (u and v and u >= -0.02 and u <= 1.02 and v >= -0.02 and v <= 1.02) then
        return drawn
    end
    local btn = AcquireButton(townPool, parent, "town")
    local sz = PIN_SIZE_TOWN * invScale
    btn:SetSize(sz, sz)
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", parent, "TOPLEFT", u * cw, -v * ch)
    btn._title = rec.name
    btn._sub = rec.label or rec.title
    btn._service = rec
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:SetScript("OnClick", function(self, button)
        local service = self._service
        if not (service and service.mapID and service.x and service.y) then
            return
        end
        local navigate = button == "RightButton" or (IsControlKeyDown and IsControlKeyDown())
        if navigate and ns.GPS and ns.GPS.SetWaypoint then
            ns.GPS.SetWaypoint(service.mapID, service.x, service.y, service.name)
        end
        if WM.FocusMapPoint then
            WM.FocusMapPoint(service.mapID, service.x, service.y)
        end
    end)
    local icon = TOWN_TEX[rec.label]
    if not icon and ns.Services and ns.Services.TypeIcon and (rec.kind == "shop" or rec.kind == "trainer") then
        icon = ns.Services.TypeIcon(rec)
    end
    btn.tex:SetTexture(icon or "Interface\\Minimap\\Tracking\\Repair")
    btn.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    btn.tex:SetVertexColor(1, 1, 1, 1)
    btn:Show()
    return drawn + 1
end

local function DrawTowns(parent, host, cw, ch, invScale, showTowns, showServices)
    local drawn = 0
    local seen = {}
    local function remember(rec)
        local key = string.lower(rec.name or "") .. ":" .. tostring(rec.mapID or 0) .. ":" .. string.format("%.3f:%.3f", rec.x or 0, rec.y or 0)
        if seen[key] then
            return false
        end
        seen[key] = true
        return true
    end
    if showTowns or showServices then
        local services = LoadTownServicesOptional()
        if type(services) == "table" then
            for i = 1, #services do
                local rec = services[i]
                if ServiceVisible(rec, showTowns, showServices) and remember(rec) then
                    drawn = PlaceTownButton(parent, host, cw, ch, invScale, rec, drawn)
                    if drawn >= 450 then
                        return drawn
                    end
                end
            end
        end
    end
    if showServices and ns.Services and ns.Services.List then
        local faction = UnitFactionGroup and UnitFactionGroup("player") or nil
        local list = ns.Services.List()
        if type(list) == "table" then
            for i = 1, #list do
                local rec = list[i]
                local side = rec and rec.faction
                local allowed = (not side or side == "" or side == "Neutral" or not faction or side == faction)
                if allowed and rec and rec.mapID and rec.x and rec.y and remember(rec) then
                    local pin = {
                        mapID = rec.mapID,
                        x = rec.x,
                        y = rec.y,
                        name = rec.name,
                        title = rec.title,
                        label = rec.kind == "trainer" and "Trainer" or "Vendor",
                        group = "service",
                        kind = rec.kind,
                        faction = rec.faction,
                    }
                    drawn = PlaceTownButton(parent, host, cw, ch, invScale, pin, drawn)
                    if drawn >= 450 then
                        return drawn
                    end
                end
            end
        end
    end
    return drawn
end

local function DrawWorldLabels(parent, host, cw, ch, zoom, invScale)
    for i = 1, #WORLD_LABELS do
        local spec = WORLD_LABELS[i]
        if zoom >= spec.minZ and zoom <= spec.maxZ then
            local u, v = Geometry.Convert(Geometry.WorldMapID(), host, spec.u, spec.v)
            if u and v and u >= -0.05 and u <= 1.05 and v >= -0.05 and v <= 1.05 then
                local fs = labelPool[i]
                if not fs then
                    fs = parent:CreateFontString(nil, "OVERLAY", spec.large and "GameFontNormalLarge" or "GameFontNormalSmall")
                    fs:SetShadowOffset(1, -1)
                    fs:SetShadowColor(0, 0, 0, 0.95)
                    labelPool[i] = fs
                end
                local fsScale = math_max(0.04, math_min(2.5, invScale))
                fs:SetText(spec.text)
                fs:SetTextColor(spec.color[1], spec.color[2], spec.color[3], spec.large and 0.92 or 0.88)
                fs:SetScale(fsScale)
                fs:ClearAllPoints()
                fs:SetPoint("CENTER", parent, "TOPLEFT", (u * cw) / fsScale, -(v * ch) / fsScale)
                fs:Show()
            end
        end
    end
end

local function LevelRangeColor(pl, lo, hi)
    if pl >= hi + 3 then
        return "|cff9d9d9d"
    elseif pl >= hi - 2 then
        return "|cff40c040"
    elseif pl + 5 <= lo then
        return "|cffff4040"
    elseif pl + 2 <= lo then
        return "|cffff8040"
    end
    return "|cffffd100"
end

local function GetZoneName(zoneID)
    local cached = zoneNameCache[zoneID]
    if cached ~= nil then
        return cached or nil
    end
    local name
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, zoneID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            name = Safe.String(info.name)
        end
    end
    zoneNameCache[zoneID] = name or false
    return name
end

local function DrawZoneLabels(parent, host, cw, ch, zoom, invScale)
    if zoom < 1.50 or zoom > 6.0 then
        return
    end
    local pl = Safe.Number(UnitLevel and UnitLevel("player"), 60) or 60
    local fsScale = math_max(0.04, math_min(2.5, invScale))
    for zoneID, range in pairs(ZONE_LEVELS) do
        local l, r, t, b = Geometry.GetWorldRect(zoneID)
        if l and r and t and b then
            local cx, cy = (l + r) * 0.5, (t + b) * 0.5
            local u, v = Geometry.Convert(Geometry.WorldMapID(), host, cx, cy)
            if u and v and u >= -0.08 and u <= 1.08 and v >= -0.08 and v <= 1.08 then
                local name = GetZoneName(zoneID)
                if name then
                    local fs = zoneLabelPool[zoneID]
                    if not fs then
                        fs = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                        fs:SetJustifyH("CENTER")
                        fs:SetShadowOffset(1, -1)
                        fs:SetShadowColor(0, 0, 0, 0.95)
                        zoneLabelPool[zoneID] = fs
                    end
                    local colorHex = LevelRangeColor(pl, range[1], range[2])
                    fs:SetText(format("%s\n%s(%d-%d)|r", name, colorHex, range[1], range[2]))
                    fs:SetTextColor(1.0, 0.92, 0.68, 0.92)
                    fs:SetScale(fsScale)
                    fs:ClearAllPoints()
                    fs:SetPoint("CENTER", parent, "TOPLEFT", (u * cw) / fsScale, -(v * ch) / fsScale)
                    fs:Show()
                end
            end
        end
    end
end

local function UpdateTransitLineThickness(invScale)
    local coreW = math_max(0.55, 2.0 * invScale)
    local outlineW = coreW + math_max(0.7, 1.8 * invScale)
    for i = 1, #activeTransitLines do
        local line = activeTransitLines[i]
        local w = line._isCasing and outlineW or coreW
        line._baseW = w
        line:SetThickness(w)
    end
end

local function DrawDashedSpline(parent, ctrl, nCtrl, r, g, b, baseAlpha, baseCoreW, invScale, cw, ch, worldPxW, routeA, routeB)
    if nCtrl < 2 or #activeTransitLines >= MAX_TRANSIT_LINES then
        return
    end
    local nSamp = 0
    local samplesPerSeg = 12
    for i = 1, nCtrl - 1 do
        local p0 = ctrl[(i > 1) and (i - 1) or 1]
        local p1 = ctrl[i]
        local p2 = ctrl[i + 1]
        local p3 = ctrl[(i + 2 <= nCtrl) and (i + 2) or nCtrl]
        for s = 0, samplesPerSeg - 1 do
            local t = s / samplesPerSeg
            local t2 = t * t
            local t3 = t2 * t
            local x = 0.5 * ((2 * p1.x) + (-p0.x + p2.x) * t + (2 * p0.x - 5 * p1.x + 4 * p2.x - p3.x) * t2 + (-p0.x + 3 * p1.x - 3 * p2.x + p3.x) * t3)
            local y = 0.5 * ((2 * p1.y) + (-p0.y + p2.y) * t + (2 * p0.y - 5 * p1.y + 4 * p2.y - p3.y) * t2 + (-p0.y + 3 * p1.y - 3 * p2.y + p3.y) * t3)
            nSamp = nSamp + 1
            local pt = splineSamples[nSamp]
            if not pt then
                pt = {}
                splineSamples[nSamp] = pt
            end
            pt.x, pt.y = x, y
        end
    end
    nSamp = nSamp + 1
    local lastPt = splineSamples[nSamp]
    if not lastPt then
        lastPt = {}
        splineSamples[nSamp] = lastPt
    end
    lastPt.x, lastPt.y = ctrl[nCtrl].x, ctrl[nCtrl].y
    if nSamp < 2 then
        return
    end

    local dashLen = 0.012 * worldPxW
    local gapLen = 0.006 * worldPxW
    local cycle = dashLen + gapLen
    if cycle <= 0.05 then
        return
    end
    local minStep = math_max(1e-3, cycle * 0.05)
    local minSeg = math_max(0.25, 0.0002 * worldPxW)
    local coreW = math_max(0.55, baseCoreW * invScale)
    local outlineW = coreW + math_max(0.7, 1.8 * invScale)
    local outlineA = math_min(0.85, baseAlpha * 0.78)
    local minX, maxX = -3.0 * cw, 4.0 * cw
    local minY, maxY = -3.0 * ch, 4.0 * ch

    local acc = 0
    for i = 1, nSamp - 1 do
        if #activeTransitLines >= MAX_TRANSIT_LINES then
            return
        end
        local ax, ay = splineSamples[i].x, splineSamples[i].y
        local bx, by = splineSamples[i + 1].x, splineSamples[i + 1].y
        local dx, dy = bx - ax, by - ay
        local segLen = math_sqrt(dx * dx + dy * dy)
        if segLen >= minSeg then
            if math_max(ax, bx) < minX or math_min(ax, bx) > maxX
                or math_max(ay, by) < minY or math_min(ay, by) > maxY then
                acc = acc + segLen
            else
                local pos = 0
                local steps = 0
                while pos < segLen and steps < 120 and #activeTransitLines < MAX_TRANSIT_LINES do
                    steps = steps + 1
                    local phase = acc % cycle
                    local take = segLen - pos
                    if phase < dashLen then
                        local rem = dashLen - phase
                        if take > rem then
                            take = rem
                        end
                        if take < minStep then
                            take = minStep
                        end
                        local t0 = pos / segLen
                        local t1 = math_min(1, (pos + take) / segLen)
                        local x0, y0 = ax + dx * t0, ay + dy * t0
                        local x1, y1 = ax + dx * t1, ay + dy * t1
                        local bg = AcquireTransitLine(parent)
                        if bg then
                            bg:SetDrawLayer("BORDER", 0)
                            bg:SetThickness(outlineW)
                            bg:SetColorTexture(0.02, 0.04, 0.07, outlineA)
                            bg:SetStartPoint("TOPLEFT", parent, x0, -y0)
                            bg:SetEndPoint("TOPLEFT", parent, x1, -y1)
                            bg._routeA, bg._routeB = routeA, routeB
                            bg._isCasing = true
                            bg._baseAlpha, bg._baseW = outlineA, outlineW
                            bg._r, bg._g, bg._b = 0.02, 0.04, 0.07
                            bg:Show()
                            activeTransitLines[#activeTransitLines + 1] = bg
                        end
                        local fg = AcquireTransitLine(parent)
                        if fg then
                            fg:SetDrawLayer("BORDER", 1)
                            fg:SetThickness(coreW)
                            fg:SetColorTexture(r, g, b, baseAlpha)
                            fg:SetStartPoint("TOPLEFT", parent, x0, -y0)
                            fg:SetEndPoint("TOPLEFT", parent, x1, -y1)
                            fg._routeA, fg._routeB = routeA, routeB
                            fg._isCasing = false
                            fg._baseAlpha, fg._baseW = baseAlpha, coreW
                            fg._r, fg._g, fg._b = r, g, b
                            fg:Show()
                            activeTransitLines[#activeTransitLines + 1] = fg
                        end
                    else
                        local rem = cycle - phase
                        if take > rem then
                            take = rem
                        end
                        if take < minStep then
                            take = minStep
                        end
                    end
                    pos = pos + take
                    acc = acc + take
                end
            end
        end
    end
end

DrawTransitPathsFor = function(filterHubID, filterRoute)
    local T = ns.Transit
    if not (lastPinCtx.active and T and T.GetRoutes) then
        return
    end
    local parent, host, cw, ch, invScale = lastPinCtx.parent, lastPinCtx.host, lastPinCtx.cw, lastPinCtx.ch, lastPinCtx.invScale
    local worldID = Geometry.WorldMapID()
    local wu0 = Geometry.Convert(worldID, host, 0, 0.5)
    local wu1 = Geometry.Convert(worldID, host, 1, 0.5)
    local worldPxW = (wu0 and wu1 and wu1 ~= wu0) and (math_abs(wu1 - wu0) * cw) or cw
    for _, rt in ipairs(T.GetRoutes()) do
        local routeMatch = (not filterRoute) or rt == filterRoute
        if (rt.kind == "ship" or rt.kind == "zeppelin") and routeMatch and (not filterHubID or rt.a == filterHubID or rt.b == filterHubID) then
            local pa, pb = lastHubCoords[rt.a], lastHubCoords[rt.b]
            if pa and pb and pa.active and pb.active then
                local nCtrl = 0
                local function pushCtrl(x, y)
                    nCtrl = nCtrl + 1
                    local pt = transitCtrl[nCtrl]
                    if not pt then
                        pt = {}
                        transitCtrl[nCtrl] = pt
                    end
                    pt.x, pt.y = x, y
                end
                pushCtrl(pa.x, pa.y)
                if rt.wp then
                    for i = 1, #rt.wp do
                        local wp = rt.wp[i]
                        local wu, wv = Geometry.Convert(worldID, host, wp[1], wp[2])
                        if wu and wv then
                            pushCtrl(wu * cw, wv * ch)
                        end
                    end
                end
                pushCtrl(pb.x, pb.y)
                local col = rt.color or TRANSIT_COLORS[rt.kind] or { 0.7, 0.9, 1.0 }
                local alpha = filterHubID and 0.98 or 0.86
                DrawDashedSpline(parent, transitCtrl, nCtrl, col[1], col[2], col[3], alpha, 2.0, invScale, cw, ch, worldPxW, rt.a, rt.b)
            end
        end
    end
end

local function DrawTransit(parent, host, cw, ch, zoom, invScale, showPaths, hadHover)
    local T = ns.Transit
    if not (T and T.GetHubs and T.GetRoutes) then
        for _, pt in pairs(lastHubCoords) do
            pt.active = false
        end
        HideTransitLines()
        transitState.showPaths = false
        return
    end
    local hubs = T.GetHubs()
    local iconRoot = ns.Data.ICON_ROOT
    local sz = PIN_SIZE_TRANSIT * invScale
    for _, pt in pairs(lastHubCoords) do
        pt.active = false
    end
    local minU = (zoom < 3.0) and -1.5 or -0.04
    local maxU = (zoom < 3.0) and 2.5 or 1.04
    local minV = (zoom < 3.0) and -1.5 or -0.04
    local maxV = (zoom < 3.0) and 2.5 or 1.04

    for id, hub in pairs(hubs) do
        if hub.kind == "ship" or hub.kind == "zeppelin" then
            local u, v
            if hub.worldU and hub.worldV then
                u, v = Geometry.Convert(Geometry.WorldMapID(), host, hub.worldU, hub.worldV)
            elseif hub.m and hub.v and hub.u then
                u, v = Geometry.WorldCoordsToHost(hub.m, -hub.v, -hub.u, host)
            end
            if u and v then
                local pt = lastHubCoords[id]
                if not pt then
                    pt = {}
                    lastHubCoords[id] = pt
                end
                pt.x, pt.y, pt.active = u * cw, v * ch, true
                if hub.kind == "zeppelin" and u >= minU and u <= maxU and v >= minV and v <= maxV then
                    local btn = AcquireButton(transitPool, parent, "transit")
                    btn:SetSize(sz, sz)
                    btn:ClearAllPoints()
                    btn:SetPoint("CENTER", parent, "TOPLEFT", u * cw, -v * ch)
                    btn._hubID = id
                    btn._hub = hub
                    btn._route = nil
                    btn._dest = nil
                    btn.tex:SetTexture(iconRoot .. "zeppelin.blp", "CLAMP", "CLAMP", "TRILINEAR")
                    btn.tex:SetTexCoord(0, 1, 0, 1)
                    btn.tex:SetVertexColor(1, 1, 1, 1)
                    if btn.hl then
                        btn.hl:SetTexture(iconRoot .. "zeppelin_lit.blp", "CLAMP", "CLAMP", "TRILINEAR")
                    end
                    btn:Show()
                end
            end
        end
    end

    local fallbackCount = {}
    if T.EachDeparture then
        T.EachDeparture(function(hubID)
            fallbackCount[hubID] = (fallbackCount[hubID] or 0) + 1
        end)
    end
    local fallbackIndex = {}
    if T.EachDeparture then
        T.EachDeparture(function(hubID, destID, rt)
            local hub = hubs[hubID]
            local dest = hubs[destID]
            if not hub then
                return
            end
            if not dest then
                return
            end
            local u, v
            local docked = false
            if T.DockPoint then
                local cont, wx, wy = T.DockPoint(rt, hubID)
                if cont and wx and wy then
                    u, v = Geometry.WorldCoordsToHost(cont, wx, wy, host)
                    docked = u and v
                end
            end
            if not docked then
                if hub.worldU and hub.worldV then
                    u, v = Geometry.Convert(Geometry.WorldMapID(), host, hub.worldU, hub.worldV)
                elseif hub.m and hub.v and hub.u then
                    u, v = Geometry.WorldCoordsToHost(hub.m, -hub.v, -hub.u, host)
                end
            end
            if not (u and v and u >= minU and u <= maxU and v >= minV and v <= maxV) then
                return
            end
            local ox = 0
            if not docked then
                fallbackIndex[hubID] = (fallbackIndex[hubID] or 0) + 1
                local count = fallbackCount[hubID] or 1
                ox = (fallbackIndex[hubID] - (count + 1) / 2) * (sz * 0.95)
            end
            local btn = AcquireButton(transitPool, parent, "transit")
            btn:SetSize(sz, sz)
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", parent, "TOPLEFT", u * cw + ox, -v * ch)
            btn._hubID = hubID
            btn._hub = hub
            btn._route = rt
            btn._dest = dest
            btn.tex:SetTexture(iconRoot .. "ship.blp", "CLAMP", "CLAMP", "TRILINEAR")
            btn.tex:SetTexCoord(0, 1, 0, 1)
            btn.tex:SetVertexColor(1, 1, 1, 1)
            if btn.hl then
                btn.hl:SetTexture(iconRoot .. "ship_lit.blp", "CLAMP", "CLAMP", "TRILINEAR")
            end
            btn:Show()
        end)
    end

    if showPaths then
        local needRebuild = hadHover
            or not transitState.showPaths
            or transitState.host ~= host
            or transitState.cw ~= cw
            or transitState.ch ~= ch
            or #activeTransitLines == 0
        if needRebuild then
            HideTransitLines()
            DrawTransitPathsFor(nil)
            transitState.host = host
            transitState.cw = cw
            transitState.ch = ch
            transitState.zoom = zoom
            transitState.showPaths = true
        else
            UpdateTransitLineThickness(invScale)
        end
    elseif transitState.showPaths or #activeTransitLines > 0 then
        HideTransitLines()
        transitState.showPaths = false
    end
end

local DrawServiceMark
local explorePool = {}
local exploreCache = {}
local exploreHighlight
local exploreActiveKey

function WM.ClearExploreCache()
    for k in pairs(exploreCache) do
        exploreCache[k] = nil
    end
end

local function HideExplorePins()
    for i = 1, #explorePool do
        explorePool[i]:Hide()
    end
    if exploreHighlight then
        exploreHighlight:Hide()
    end
end

local function GetZoneExploreData(zoneID)
    local cached = exploreCache[zoneID]
    if cached ~= nil then
        return cached or nil
    end
    local artByMap = ns.FogArtByMap
    local overlaysByArt = ns.FogOverlays
    if not (artByMap and overlaysByArt) then
        exploreCache[zoneID] = false
        return nil
    end
    local artID = artByMap[zoneID]
    local pieces = artID and overlaysByArt[artID]
    if type(pieces) ~= "table" or #pieces == 0 then
        exploreCache[zoneID] = false
        return nil
    end
    local explored = {}
    local exploredFileIDs = {}
    if C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures then
        local ok, list = pcall(C_MapExplorationInfo.GetExploredMapTextures, zoneID)
        if ok and type(list) == "table" and not Safe.IsSecret(list) then
            for i = 1, #list do
                local item = list[i]
                if type(item) == "table" and not Safe.IsSecret(item) and not item.isShownByMouseOver then
                    local ox = Safe.Number(item.offsetX)
                    local oy = Safe.Number(item.offsetY)
                    if ox and oy then
                        explored[#explored + 1] = { ox, oy }
                    end
                    local fids = item.fileDataIDs
                    if type(fids) == "table" and not Safe.IsSecret(fids) then
                        for k = 1, #fids do
                            local fid = Safe.Number(fids[k])
                            if fid then
                                exploredFileIDs[fid] = true
                            end
                        end
                    end
                end
            end
        end
    end
    local zoneName = "Zone"
    if C_Map and C_Map.GetMapInfo then
        local okI, info = pcall(C_Map.GetMapInfo, zoneID)
        if okI and type(info) == "table" and not Safe.IsSecret(info) then
            zoneName = Safe.String(info.name, zoneName) or zoneName
        end
    end
    local total = #pieces
    local done = 0
    local missing = {}
    for i = 1, total do
        local p = pieces[i]
        local pw, ph, ox, oy, fids = p[1], p[2], p[3], p[4], p[5]
        if pw and ph and ox and oy then
            local found = false
            for j = 1, #explored do
                local e = explored[j]
                if math_abs(e[1] - ox) <= 4 and math_abs(e[2] - oy) <= 4 then
                    found = true
                    break
                end
            end
            if not found and type(fids) == "table" then
                for k = 1, #fids do
                    if exploredFileIDs[fids[k]] then
                        found = true
                        break
                    end
                end
            end
            if found then
                done = done + 1
            else
                missing[#missing + 1] = p
            end
        end
    end
    if #missing == 0 then
        exploreCache[zoneID] = false
        return nil
    end
    local rec = {
        zoneID = zoneID,
        zoneName = zoneName,
        done = done,
        total = total,
        pct = math_floor((done / total) * 100 + 0.5),
        missing = missing,
    }
    exploreCache[zoneID] = rec
    return rec
end

local function PositionExploreHighlight(parent, host, cw, ch, zoneID, ox, oy, pw, ph, level)
    local u1, v1 = Geometry.Convert(zoneID, host, ox / 1002, oy / 668)
    local u2, v2 = Geometry.Convert(zoneID, host, (ox + pw) / 1002, (oy + ph) / 668)
    if not (u1 and v1 and u2 and v2) then
        return
    end
    if not exploreHighlight then
        exploreHighlight = CreateFrame("Frame", nil, parent)
        local fill = exploreHighlight:CreateTexture(nil, "ARTWORK")
        fill:SetAllPoints()
        fill:SetColorTexture(1.0, 0.84, 0.20, 0.22)
        exploreHighlight.fill = fill
    end
    if exploreHighlight:GetParent() ~= parent then
        exploreHighlight:SetParent(parent)
    end
    local left = math_min(u1, u2) * cw
    local top = math_min(v1, v2) * ch
    local w = math_max(4, math_abs(u2 - u1) * cw)
    local h = math_max(4, math_abs(v2 - v1) * ch)
    exploreHighlight:ClearAllPoints()
    exploreHighlight:SetPoint("TOPLEFT", parent, "TOPLEFT", left, -top)
    exploreHighlight:SetSize(w, h)
    if level then
        exploreHighlight:SetFrameLevel(math_max(1, level - 1))
    end
    exploreHighlight:Show()
end

local function DrawExplorePins(parent, host, cw, ch, invScale)
    HideExplorePins()
    if not (parent and host and ns.FogArtByMap and ns.FogOverlays) then
        exploreActiveKey = nil
        return
    end
    local sz = 16 * (invScale or 1)
    local btnIdx = 0
    for zoneID in pairs(ns.FogArtByMap) do
        if zoneID ~= 947 and zoneID ~= 1414 and zoneID ~= 1415 and Geometry.IsZoneHost(zoneID) then
            local rec = GetZoneExploreData(zoneID)
            if rec then
                local missing = rec.missing
                for i = 1, #missing do
                    local p = missing[i]
                    local pw, ph, ox, oy = p[1], p[2], p[3], p[4]
                    local zu = (ox + pw * 0.5) / 1002
                    local zv = (oy + ph * 0.5) / 668
                    local hu, hv = Geometry.Convert(zoneID, host, zu, zv)
                    if hu and hv and hu >= -2.0 and hu <= 3.0 and hv >= -2.0 and hv <= 3.0 then
                        btnIdx = btnIdx + 1
                        local btn = explorePool[btnIdx]
                        if not btn then
                            btn = CreateFrame("Button", nil, parent)
                            btn:EnableMouse(true)
                            btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                            local outer = btn:CreateTexture(nil, "ARTWORK")
                            outer:SetAllPoints(btn)
                            outer:SetTexture(ns.Data.ICON_ROOT .. "badge_circle.tga")
                            outer:SetVertexColor(0.10, 0.08, 0.04, 0.92)
                            btn.outer = outer
                            local ring = btn:CreateTexture(nil, "OVERLAY", nil, 1)
                            ring:SetPoint("CENTER", btn, "CENTER", 0, 0)
                            ring:SetTexture(ns.Data.ICON_ROOT .. "badge_circle.tga")
                            ring:SetVertexColor(1.00, 0.84, 0.20, 1)
                            btn.ring = ring
                            local core = btn:CreateTexture(nil, "OVERLAY", nil, 2)
                            core:SetPoint("CENTER", btn, "CENTER", 0, 0)
                            core:SetTexture(ns.Data.ICON_ROOT .. "badge_circle.tga")
                            core:SetVertexColor(0.20, 0.14, 0.04, 1)
                            btn.core = core
                            local pip = btn:CreateTexture(nil, "OVERLAY", nil, 3)
                            pip:SetPoint("CENTER", btn, "CENTER", 0, 0)
                            pip:SetTexture(ns.Data.ICON_ROOT .. "badge_circle.tga")
                            pip:SetVertexColor(1.00, 0.92, 0.45, 1)
                            btn.pip = pip
                            btn:SetScript("OnEnter", function(self)
                                GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                                GameTooltip:SetText("Unexplored Area", 1, 0.84, 0.20)
                                GameTooltip:AddLine(format("%s  %.1f, %.1f", self._zoneName or "Zone", (self._zu or 0) * 100, (self._zv or 0) * 100), 0.9, 0.9, 0.9)
                                GameTooltip:AddLine(format("Explored: %d/%d (%d%%)", self._done or 0, self._total or 0, self._pct or 0), 0.45, 0.85, 1)
                                GameTooltip:AddLine("Left-click: Show discovery area", 0.78, 0.78, 0.78)
                                GameTooltip:AddLine("Right-click: Set GPS waypoint", 0.78, 0.78, 0.78)
                                GameTooltip:Show()
                            end)
                            btn:SetScript("OnLeave", function()
                                GameTooltip:Hide()
                            end)
                            btn:SetScript("OnClick", function(self, button)
                                if button == "RightButton" then
                                    if ns.GPS and ns.GPS.SetWaypoint and self._zoneID and self._zu and self._zv then
                                        ns.GPS.SetWaypoint(self._zoneID, self._zu, self._zv, (self._zoneName or "Zone") .. " Discovery")
                                    end
                                    return
                                end
                                if exploreActiveKey == self._key then
                                    exploreActiveKey = nil
                                    if exploreHighlight then exploreHighlight:Hide() end
                                else
                                    exploreActiveKey = self._key
                                    PositionExploreHighlight(self:GetParent(), self._host, self._cw, self._ch, self._zoneID, self._ox, self._oy, self._pw, self._ph, self:GetFrameLevel())
                                end
                            end)
                            explorePool[btnIdx] = btn
                        end
                        if btn:GetParent() ~= parent then
                            btn:SetParent(parent)
                        end
                        btn:SetSize(sz, sz)
                        if btn.ring then btn.ring:SetSize(sz * 0.84, sz * 0.84) end
                        if btn.core then btn.core:SetSize(sz * 0.56, sz * 0.56) end
                        if btn.pip then btn.pip:SetSize(sz * 0.30, sz * 0.30) end
                        btn:ClearAllPoints()
                        btn:SetPoint("CENTER", parent, "TOPLEFT", hu * cw, -hv * ch)
                        local parentLevel = 1
                        if parent and parent.GetFrameLevel then
                            parentLevel = parent:GetFrameLevel() or 1
                        end
                        btn:SetFrameLevel(parentLevel + 10)
                        btn._host = host
                        btn._zoneID = zoneID
                        btn._zoneName = rec.zoneName
                        btn._zu = zu
                        btn._zv = zv
                        btn._ox = ox
                        btn._oy = oy
                        btn._pw = pw
                        btn._ph = ph
                        btn._cw = cw
                        btn._ch = ch
                        btn._done = rec.done
                        btn._total = rec.total
                        btn._pct = rec.pct
                        btn._key = format("%d:%d:%d", zoneID, ox, oy)
                        btn:Show()
                        if exploreActiveKey == btn._key then
                            PositionExploreHighlight(parent, host, cw, ch, zoneID, ox, oy, pw, ph, btn:GetFrameLevel())
                        end
                    end
                end
            end
        end
    end
end

function WM.UpdatePins(parent, map, host, cw, ch)
    Recycle(flightPool)
    Recycle(portalPool)
    Recycle(townPool)
    Recycle(transitPool)
    HideFlightHoverLines()
    local hadHover = (hoveredTransitHub ~= nil)
    hoveredTransitHub = nil
    hoveredTransitRoute = nil
    Recycle(labelPool)
    Recycle(zoneLabelPool)
    HideExplorePins()
    local db = ns.GetDB()
    local w = db.world
    if not w or w.enabled == false or not host or not map then
        lastPinCtx.active = false
        for _, pt in pairs(lastHubCoords) do
            pt.active = false
        end
        HideTransitLines()
        transitState.showPaths = false
        if servicePin then
            servicePin:Hide()
        end
        SyncDuplicateTownsfolk(false, false, false)
        return
    end
    local container = map:GetCanvasContainer()
    local scale = Safe.Number(container and container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local invScale = math_max(0.004, math_min(4.0, 1 / math_max(0.05, scale)))
    local zoom = Geometry.GetZoom(map)
    lastPinCtx.active = true
    lastPinCtx.parent = parent
    lastPinCtx.map = map
    lastPinCtx.host = host
    lastPinCtx.cw = cw
    lastPinCtx.ch = ch
    lastPinCtx.zoom = zoom
    lastPinCtx.invScale = invScale

    DrawWorldLabels(parent, host, cw, ch, zoom, invScale)
    DrawZoneLabels(parent, host, cw, ch, zoom, invScale)
    if w.showTransit ~= false then
        DrawTransit(parent, host, cw, ch, zoom, invScale, w.showTransitPaths == true, hadHover)
    else
        HideTransitLines()
        transitState.showPaths = false
    end
    if w.showFlights ~= false and zoom >= 1.55 then
        DrawFlights(parent, host, cw, ch, invScale)
    end
    if w.showPortals ~= false and zoom >= 1.1 then
        DrawPortals(parent, host, cw, ch, invScale)
    end
    local closeView = Geometry.IsZoneHost(host) or zoom >= 3.2
    local showTowns = w.showTowns ~= false and closeView
    local showServices = w.showServices ~= false and closeView
    if showTowns or showServices then
        DrawTowns(parent, host, cw, ch, invScale, showTowns, showServices)
    end
    lastPinCtx.showFlights = w.showFlights ~= false and zoom >= 1.55
    lastPinCtx.showTowns = showTowns
    lastPinCtx.showServices = showServices
    SyncDuplicateTownsfolk(lastPinCtx.showFlights, lastPinCtx.showTowns, lastPinCtx.showServices)
    if w.showExplorePins == true then
        DrawExplorePins(parent, host, cw, ch, invScale)
    end
    DrawServiceMark(parent, host, cw, ch, invScale)
    if WM.UpdateOverlays then
        WM.UpdateOverlays(parent, map, host, cw, ch, zoom, invScale)
    end
end

DrawServiceMark = function(parent, host, cw, ch, invScale)
    local db = ns.GetDB()
    local w = db and db.world
    local mark = WM.serviceMark
    if not w or w.showServices == false or not mark or not mark.mapID or not mark.x or not mark.y or not parent or not host then
        if servicePin then
            servicePin:Hide()
        end
        return
    end
    local u, v = Geometry.Convert(mark.mapID, host, mark.x, mark.y)
    if not (u and v and u >= 0 and u <= 1 and v >= 0 and v <= 1) then
        if servicePin then
            servicePin:Hide()
        end
        return
    end
    if not servicePin then
        servicePin = CreateFrame("Button", "XiusMapsServiceMark", parent)
        servicePin:EnableMouse(true)
        servicePin:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        servicePin:SetScript("OnClick", function(self, button)
            if button ~= "RightButton" then
                return
            end
            local mark = WM.serviceMark
            local wp = ns.GPS and ns.GPS.GetWaypoint and ns.GPS.GetWaypoint()
            if mark and wp and ns.GPS.Clear then
                ns.GPS.Clear()
                return
            end
            if mark and mark.mapID and mark.x and mark.y and ns.GPS and ns.GPS.SetWaypoint then
                ns.GPS.SetWaypoint(mark.mapID, mark.x, mark.y, mark.name)
            end
        end)
        local icon = servicePin:CreateTexture(nil, "ARTWORK")
        icon:SetAllPoints()
        servicePin.icon = icon
        local ring = servicePin:CreateTexture(nil, "OVERLAY")
        ring:SetPoint("TOPLEFT", -3, 3)
        ring:SetPoint("BOTTOMRIGHT", 3, -3)
        ring:SetTexture(ns.Data.ICON_ROOT .. "badge_circle.tga")
        ring:SetVertexColor(1, 0.82, 0.2, 1)
        servicePin.ring = ring
        local label = servicePin:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        label:SetPoint("TOP", servicePin, "BOTTOM", 0, -1)
        servicePin.label = label
        servicePin:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(self._name or "Service", 1, 0.82, 0)
            if self._title and self._title ~= "" then
                GameTooltip:AddLine(self._title, 0.9, 0.9, 0.9)
            end
            if self._typeName and self._typeName ~= "" then
                GameTooltip:AddLine(self._typeName, 1, 0.86, 0.4)
            end
            GameTooltip:AddLine("Right-click to navigate, or to clear.", 0.8, 0.8, 0.8)
            GameTooltip:Show()
        end)
        servicePin:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end
    if servicePin:GetParent() ~= parent then
        servicePin:SetParent(parent)
    end
    local size = 22 * (invScale or 1)
    servicePin:SetSize(size, size)
    servicePin:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 12)
    servicePin:ClearAllPoints()
    servicePin:SetPoint("CENTER", parent, "TOPLEFT", u * cw, -v * ch)
    if servicePin.icon then
        servicePin.icon:SetTexture(mark.icon or "Interface\\Icons\\INV_Misc_Bag_10")
        servicePin.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    if servicePin.label then
        servicePin.label:SetText(mark.typeName or "")
    end
    servicePin._name = mark.name
    servicePin._title = mark.title
    servicePin._typeName = mark.typeName
    servicePin:Show()
end
