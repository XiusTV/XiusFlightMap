--[[
    Xius Maps — Flight — GPS
    Right-click the map, or Ctrl-left-click it, to start navigation.
    Left-clicking a trainer or shop only shows where they are.
    Guidance routes with the flight master you can use, plus hearthstone,
    boats, zeppelins, and the tram. The arrow points at that next step.
]]

local _, ns = ...

local pcall = pcall
local pairs = pairs
local ipairs = ipairs
local type = type
local math_floor = math.floor
local math_sqrt = math.sqrt
local math_pi = math.pi
local math_atan2 = math.atan2 or math.atan
local string_format = string.format
local string_lower = string.lower
local CreateFrame = CreateFrame
local UIParent = UIParent

local Safe = ns.Safe
local GPS = {}
ns.GPS = GPS

local ARROW_TEX = "Interface\\Minimap\\MinimapArrow"
local FLIGHT_TEX = "Interface\\Minimap\\Tracking\\FlightMaster"
local PIN_TEX = "Interface\\Minimap\\MiniMap-QuestArrow"

local RUN_SPEED = 14
local FLY_SPEED = 32
local BOARD_FLIGHT = 18
local ARRIVE_STEP = 28
local NEAR_MASTER = 45
local LONG_WALK = 700

local state = {
    waypoint = nil,
    arrow = nil,
    popup = nil,
    ticker = nil,
    worldPin = nil,
    steps = nil,
    guide = nil,
    facing = 0,
}

local routedAt = 0
local routeFromX, routeFromY, routeFromCont
local routeHearthReady
local routeTaxiOpen

local function DB()
    return ns.flightDB or (ns.InitDB() and ns.flightDB)
end

local function WorldOf(mapID, x, y)
    if not (mapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    continent = ok and Safe.Number(continent) or nil
    if not (continent and pos and not Safe.IsSecret(pos)) then
        return nil
    end
    local wx, wy = Safe.XY(pos)
    if not (wx and wy) then
        return nil
    end
    return continent, wx, wy
end

local function PlayerMapID()
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        if ok then
            return Safe.Number(mapID)
        end
    end
    return nil
end

local function ContinentIndex(value, mapID)
    value = Safe.Number(value)
    if value == 0 or value == 1 then
        return value
    end
    mapID = Safe.Number(mapID) or PlayerMapID()
    if mapID and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, continent = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(0.5, 0.5))
        continent = ok and Safe.Number(continent) or nil
        if continent == 0 or continent == 1 then
            return continent
        end
    end
    return nil
end

local function PlayerWorld()
    -- Map position uses the same world yards as the pin, so routing stays consistent.
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local mapID = PlayerMapID()
        if mapID then
            local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if okP and pos then
                local x, y = Safe.XY(pos)
                if x and y then
                    local continent, wx, wy = WorldOf(mapID, x, y)
                    continent = ContinentIndex(continent, mapID)
                    if continent and wx and wy then
                        return continent, wx, wy
                    end
                end
            end
        end
    end
    if type(UnitPosition) == "function" then
        local ok, py, px, _, inst = pcall(UnitPosition, "player")
        py = ok and Safe.Number(py) or nil
        px = ok and Safe.Number(px) or nil
        inst = ok and Safe.Number(inst) or nil
        inst = ContinentIndex(inst, PlayerMapID())
        if inst and px and py then
            return inst, px, py
        end
    end
    return nil
end

local function PlayerFacing()
    if type(GetPlayerFacing) == "function" then
        local ok, facing = pcall(GetPlayerFacing)
        facing = ok and Safe.Number(facing) or nil
        if facing then
            state.facing = facing
            return facing
        end
    end
    return state.facing or 0
end

local function SavePoint(frame, key)
    local db = DB()
    if not (frame and frame.GetPoint) then
        return
    end
    local ok, pt, _, rel, x, y = pcall(frame.GetPoint, frame, 1)
    if ok and pt and x and y then
        db[key] = { pt, rel or pt, math_floor(x + 0.5), math_floor(y + 0.5) }
    end
end

local function RestorePoint(frame, key, fallbackX, fallbackY)
    local saved = DB()[key]
    frame:ClearAllPoints()
    if type(saved) == "table" and saved[1] and saved[3] and saved[4] then
        frame:SetPoint(saved[1], UIParent, saved[2] or saved[1], saved[3], saved[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", fallbackX, fallbackY)
    end
end

local function EnsureUiVersion()
    local db = DB()
    if db.gpsUiVersion ~= 3 then
        db.gpsUiVersion = 3
        db.gpsArrowPos = nil
        db.gpsPopupPos = nil
    end
end

local function SkinTooltip(f)
    if f.SetBackdrop then
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(f)
        end
        f:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropColor(0, 0, 0, 0.9)
        f:SetBackdropBorderColor(1, 1, 1, 1)
        return
    end
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.02, 0.02, 0.03, 0.82)
end

local function PlacePopup()
    local popup = state.popup
    if not popup then
        return
    end
    local saved = DB().gpsPopupPos
    popup:ClearAllPoints()
    if type(saved) == "table" and saved[1] and saved[3] and saved[4] then
        popup:SetPoint(saved[1], UIParent, saved[2] or saved[1], saved[3], saved[4])
    elseif state.arrow then
        popup:SetPoint("TOP", state.arrow, "BOTTOM", 0, -4)
    else
        popup:SetPoint("CENTER", UIParent, "CENTER", 0, 92)
    end
end

local function EnsureArrow()
    if state.arrow then
        return state.arrow
    end
    EnsureUiVersion()
    local f = CreateFrame("Button", "XiusMapsGPSArrow", UIParent)
    f:SetSize(56, 72)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("RightButtonUp")
    RestorePoint(f, "gpsArrowPos", 0, 168)

    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(42, 42)
    tex:SetPoint("TOP", f, "TOP", 0, -2)
    tex:SetTexture(ARROW_TEX)
    f.tex = tex

    local dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dist:SetPoint("TOP", tex, "BOTTOM", 0, -1)
    dist:SetTextColor(1, 0.82, 0)
    dist:SetShadowOffset(1, -1)
    dist:SetShadowColor(0, 0, 0, 1)
    f.dist = dist

    f:SetScript("OnDragStart", function(self)
        if DB().gpsLockArrow then
            return
        end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePoint(self, "gpsArrowPos")
        if not DB().gpsPopupPos then
            PlacePopup()
        end
    end)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GPS.Clear()
        end
    end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("GPS", 1, 0.82, 0.2)
        GameTooltip:AddLine("Drag to move. Right-click to clear.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    f:Hide()
    state.arrow = f
    return f
end

local function EnsurePopup()
    if state.popup then
        return state.popup
    end
    EnsureUiVersion()
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Button", "XiusMapsGPSPopup", UIParent, template)
    f:SetSize(220, 52)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("RightButtonUp")
    SkinTooltip(f)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("LEFT", f, "LEFT", 10, 0)
    icon:SetTexture(FLIGHT_TEX)
    icon:Hide()
    f.icon = icon

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 32, -8)
    title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -8)
    title:SetJustifyH("LEFT")
    title:SetTextColor(1, 0.82, 0)
    title:SetShadowOffset(1, -1)
    title:SetShadowColor(0, 0, 0, 1)
    f.title = title

    local detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    detail:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    detail:SetJustifyH("LEFT")
    detail:SetShadowOffset(1, -1)
    detail:SetShadowColor(0, 0, 0, 1)
    f.detail = detail

    f:SetScript("OnDragStart", function(self)
        if DB().gpsLockPopup then
            return
        end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePoint(self, "gpsPopupPos")
    end)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GPS.Clear()
        end
    end)
    f:Hide()
    state.popup = f
    PlacePopup()
    return f
end

local function HideGuidance()
    if state.arrow then
        state.arrow:Hide()
    end
    if state.popup then
        state.popup:Hide()
    end
end

local HEARTH_ALIAS = {
    ["lion's pride inn"] = "stormwind",
    ["goldshire"] = "stormwind",
    ["stormwind city"] = "stormwind",
    ["trade district"] = "stormwind",
    ["the grotto"] = "ironforge",
    ["ironforge"] = "ironforge",
    ["deepwater tavern"] = "menethil",
    ["menethil harbor"] = "menethil",
    ["scarlet raven tavern"] = "darkshire",
    ["darkshire"] = "darkshire",
    ["lakeshire inn"] = "lakeshire",
    ["lakeshire"] = "lakeshire",
    ["sentinel hill"] = "sentinel hill",
    ["booty bay"] = "booty bay",
    ["the salty sailor"] = "booty bay",
    ["southshore"] = "southshore",
    ["theramore isle"] = "theramore",
    ["theramore"] = "theramore",
    ["auberdine"] = "auberdine",
    ["astranaar"] = "astranaar",
    ["rut'theran village"] = "rut'theran village",
    ["darnassus"] = "rut'theran village",
    ["dolanaar"] = "rut'theran village",
    ["gadgetzan"] = "gadgetzan",
    ["cenarion hold"] = "cenarion hold",
    ["everlook"] = "everlook",
    ["marshal's refuge"] = "marshal's refuge",
    ["nijel's point"] = "nijel's point",
    ["feathermoon stronghold"] = "feathermoon",
    ["thalanaar"] = "thalanaar",
    ["stonetalon peak"] = "stonetalon peak",
    ["talrendis point"] = "talrendis point",
    ["talonbranch glade"] = "talonbranch glade",
    ["nighthaven"] = "moonglade",
    ["moonglade"] = "moonglade",
    ["morgan's vigil"] = "morgan's vigil",
    ["nethergarde keep"] = "nethergarde keep",
    ["refuge pointe"] = "refuge pointe",
    ["aerie peak"] = "aerie peak",
    ["chillwind camp"] = "chillwind camp",
    ["light's hope chapel"] = "light's hope chapel",
    ["thorium point"] = "thorium point",
    ["thelsamar"] = "thelsamar",
    ["orgrimmar"] = "orgrimmar",
    ["valley of strength"] = "orgrimmar",
    ["thunder bluff"] = "thunder bluff",
    ["the crossroads"] = "crossroads",
    ["crossroads"] = "crossroads",
    ["ratchet"] = "ratchet",
    ["camp taurajo"] = "camp taurajo",
    ["freewind post"] = "freewind post",
    ["sun rock retreat"] = "sun rock retreat",
    ["shadowprey village"] = "shadowprey village",
    ["camp mojache"] = "camp mojache",
    ["brackenwall village"] = "brackenwall village",
    ["zoram'gar outpost"] = "zoram'gar outpost",
    ["splintertree post"] = "splintertree post",
    ["bloodvenom post"] = "bloodvenom post",
    ["valormok"] = "valormok",
    ["undercity"] = "undercity",
    ["the sepulcher"] = "the sepulcher",
    ["tarren mill"] = "tarren mill",
    ["hammerfall"] = "hammerfall",
    ["revantusk village"] = "revantusk village",
    ["grom'gol"] = "grom'gol",
    ["kargath"] = "kargath",
    ["stonard"] = "stonard",
    ["flame crest"] = "flame crest",
}

local function Faction()
    if type(UnitFactionGroup) == "function" then
        local ok, faction = pcall(UnitFactionGroup, "player")
        if ok then
            return Safe.String(faction, "Alliance") or "Alliance"
        end
    end
    return "Alliance"
end

local function PlayerClass()
    if type(UnitClass) == "function" then
        local ok, _, class = pcall(UnitClass, "player")
        if ok then
            return Safe.String(class)
        end
    end
    return nil
end

local function Dist(a, b)
    if not (a and b and a.wx and b.wx and a.continent and a.continent == b.continent) then
        return nil
    end
    local dx, dy = a.wx - b.wx, a.wy - b.wy
    return math_sqrt(dx * dx + dy * dy)
end

local function ShortName(name)
    name = Safe.String(name, "") or ""
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    local short = name:match("^([^,]+)") or name
    return string_lower(short)
end

local function DisplayName(name)
    name = Safe.String(name, "") or ""
    local short = name:match("^([^,]+)") or name
    short = short:gsub("^%s+", ""):gsub("%s+$", "")
    if short == "" then
        return "the stop"
    end
    return short
end

local function MapPosOf(continent, wx, wy, preferMap)
    if not (continent and wx and wy and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local maps = {}
    if preferMap then
        maps[#maps + 1] = preferMap
    end
    if continent == 0 then
        maps[#maps + 1] = 1415
    elseif continent == 1 then
        maps[#maps + 1] = 1414
    end
    maps[#maps + 1] = 947
    for i = 1, #maps do
        local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), maps[i])
        if ok and pos and not Safe.IsSecret(pos) then
            local x, y = Safe.XY(pos)
            if x and y and x >= -0.05 and x <= 1.05 and y >= -0.05 and y <= 1.05 then
                return maps[i], x, y
            end
        end
    end
    return nil
end

local function AttachMap(point, preferMap)
    if not point then
        return nil
    end
    local mapID, x, y = MapPosOf(point.continent, point.wx, point.wy, preferMap or point.mapID)
    if mapID then
        point.mapID, point.x, point.y = mapID, x, y
    end
    return point
end

local function MapContains(continent, wx, wy, uiMapID)
    if not (continent and wx and wy and uiMapID and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return false
    end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), uiMapID)
    if not ok or not pos or Safe.IsSecret(pos) then
        return false
    end
    local x, y = Safe.XY(pos)
    return x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1
end

local TAXI_SIDES = { Neutral = 0, Horde = 1, Alliance = 2 }

local function TaxiServes(node, faction)
    local side = Safe.Number(node and node.faction)
    if side == nil then
        return true
    end
    if side == TAXI_SIDES.Neutral then
        return true
    end
    if side == TAXI_SIDES.Alliance then
        return faction == "Alliance"
    end
    if side == TAXI_SIDES.Horde then
        return faction == "Horde"
    end
    return true
end

local function TaxiXY(node)
    local pos = node and node.position
    if not pos or Safe.IsSecret(pos) then
        return nil, nil
    end
    local x, y = Safe.Number(pos.x), Safe.Number(pos.y)
    if (not x or not y) and pos.GetXY then
        local ok, gx, gy = pcall(pos.GetXY, pos)
        if ok then
            x, y = Safe.Number(gx), Safe.Number(gy)
        end
    end
    if x and y and (x > 1.5 or y > 1.5) and x <= 100 and y <= 100 then
        x, y = x / 100, y / 100
    end
    return x, y
end

local function CollectTaxiMap(mapID, faction, into)
    if not (mapID and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then
        return
    end
    local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
    if not ok or type(nodes) ~= "table" or Safe.IsSecret(nodes) then
        return
    end
    local FP = ns.FlightPaths
    for _, node in ipairs(nodes) do
        if type(node) == "table" and not Safe.IsSecret(node) and TaxiServes(node, faction) then
            local mx, my = TaxiXY(node)
            local name = Safe.String(node.name)
            if mx and my and name and name ~= "" and (not (FP and FP.IsValidNode) or FP.IsValidNode(name, mapID, faction)) then
                local continent, wx, wy = WorldOf(mapID, mx, my)
                if continent and wx and wy then
                    into[#into + 1] = {
                        name = name,
                        continent = continent,
                        wx = wx,
                        wy = wy,
                        mapID = mapID,
                        x = mx,
                        y = my,
                        discovered = not Safe.Flag(node.isUndiscovered),
                    }
                end
            end
        end
    end
end

local function LiveTaxi(faction)
    local list = {}
    CollectTaxiMap(1415, faction, list)
    CollectTaxiMap(1414, faction, list)
    local here = PlayerMapID()
    if here and here ~= 1414 and here ~= 1415 then
        CollectTaxiMap(here, faction, list)
    end
    return list
end

local function NodeAllowed(node, faction, class)
    if type(node) ~= "table" then
        return false
    end
    local cont = Safe.Number(node[2])
    if cont ~= 0 and cont ~= 1 then
        return false
    end
    local bits = Safe.Number(node[5], 3) or 3
    if bits == 1 and faction ~= "Alliance" then
        return false
    end
    if bits == 2 and faction ~= "Horde" then
        return false
    end
    if node[6] == "DRUID" and class ~= "DRUID" then
        return false
    end
    return true
end

local function HearthReady()
    local start, duration
    if C_Item and C_Item.GetItemCooldown then
        local ok, a, b = pcall(C_Item.GetItemCooldown, 6948)
        if ok then
            start, duration = Safe.Number(a), Safe.Number(b)
        end
    end
    if start == nil and type(GetItemCooldown) == "function" then
        local ok, a, b = pcall(GetItemCooldown, 6948)
        if ok then
            start, duration = Safe.Number(a), Safe.Number(b)
        end
    end
    if not start or start == 0 or not duration or duration == 0 then
        return true
    end
    local now = (GetTime and GetTime()) or 0
    return (start + duration) <= now
end

local function FlightNodeByShort(nodes, short)
    if not short then
        return nil
    end
    for _, node in pairs(nodes) do
        if node.kind == "flight" and ShortName(node.name) == short then
            return node
        end
    end
    return nil
end

local function HearthPoint(nodes)
    if type(GetBindLocation) ~= "function" or not HearthReady() then
        return nil
    end
    local ok, bind = pcall(GetBindLocation)
    bind = ok and Safe.String(bind) or nil
    if not bind or bind == "" then
        return nil
    end
    local needle = string_lower(bind)
    local alias = HEARTH_ALIAS[needle]
    if not alias then
        for key, short in pairs(HEARTH_ALIAS) do
            if short and needle:find(key, 1, true) then
                alias = short
                break
            end
        end
    end
    local aliased = FlightNodeByShort(nodes, alias)
    if aliased then
        return aliased
    end
    local best, bestLen
    for _, node in pairs(nodes) do
        if node.kind == "flight" then
            local short = ShortName(node.name)
            if short ~= "" and needle:find(short, 1, true) and (not bestLen or #short > bestLen) then
                best, bestLen = node, #short
            end
        end
    end
    return best
end

local function TransitAllowed(factionName, playerFaction)
    if not factionName or factionName == "Neutral" then
        return true
    end
    return factionName == playerFaction
end

local function HubPoint(hub)
    if type(hub) ~= "table" then
        return nil
    end
    if hub.worldU and hub.worldV then
        local continent, wx, wy = WorldOf(947, hub.worldU, hub.worldV)
        if continent then
            return AttachMap({
                continent = continent,
                wx = wx,
                wy = wy,
                mapID = 947,
                x = hub.worldU,
                y = hub.worldV,
                name = hub.short or hub.name,
            })
        end
    end
    local cont = Safe.Number(hub.m)
    local u, v = Safe.Number(hub.u), Safe.Number(hub.v)
    if (cont == 0 or cont == 1) and u and v then
        return AttachMap({
            continent = cont,
            wx = -v,
            wy = -u,
            name = hub.short or hub.name,
        })
    end
    return nil
end

local function AddEdge(graph, a, b, cost, step)
    if not (a and b and cost and cost >= 0) then
        return
    end
    graph[a] = graph[a] or {}
    graph[a][#graph[a] + 1] = { to = b, cost = cost, step = step }
end

local function CopyStep(kind, text, target, origin)
    return {
        kind = kind,
        text = text,
        continent = target and target.continent,
        wx = target and target.wx,
        wy = target and target.wy,
        mapID = target and target.mapID,
        x = target and target.x,
        y = target and target.y,
        name = target and target.name,
        fromContinent = origin and origin.continent,
        fromWx = origin and origin.wx,
        fromWy = origin and origin.wy,
        fromMapID = origin and origin.mapID,
        fromX = origin and origin.x,
        fromY = origin and origin.y,
        fromName = origin and origin.name,
    }
end

local function MatchLive(node, live)
    local short = ShortName(node.name)
    local best, bestYards
    for i = 1, #live do
        local taxi = live[i]
        if taxi.continent == node.continent then
            if ShortName(taxi.name) == short or string_lower(taxi.name) == string_lower(node.name or "") then
                return taxi
            end
            local yards = Dist(node, taxi)
            if yards and yards <= 280 and (not bestYards or yards < bestYards) then
                best, bestYards = taxi, yards
            end
        end
    end
    return best
end

local function FindFlightNode(nodes, name, continent, wx, wy)
    local short = ShortName(name)
    local probe = { continent = continent, wx = wx, wy = wy }
    local best, bestYards
    for _, node in pairs(nodes) do
        if node.kind == "flight" and (not continent or node.continent == continent) then
            if short ~= "" and ShortName(node.name) == short then
                return node
            end
            if wx and wy then
                local yards = Dist(node, probe)
                if yards and yards <= 280 and (not bestYards or yards < bestYards) then
                    best, bestYards = node, yards
                end
            end
        end
    end
    return best
end

local function TaxiWindowOpen()
    if type(NumTaxiNodes) ~= "function" then
        return false
    end
    local ok, count = pcall(NumTaxiNodes)
    count = ok and Safe.Number(count, 0) or 0
    return count > 0
end

local function AddLiveTaxiEdges(graph, nodes)
    if not TaxiWindowOpen() then
        return nil
    end
    local okN, count = pcall(NumTaxiNodes)
    count = okN and Safe.Number(count, 0) or 0
    local current
    local slots = {}
    for slot = 1, count do
        local okK, rawKind = pcall(TaxiNodeGetType, slot)
        local kind = okK and Safe.String(rawKind, "NONE") or "NONE"
        local okNm, rawName = pcall(TaxiNodeName, slot)
        local name = okNm and Safe.String(rawName) or nil
        local node = name and FindFlightNode(nodes, name) or nil
        slots[slot] = node
        if kind == "CURRENT" and node then
            current = node
        end
    end
    if not current then
        local inst, px, py = PlayerWorld()
        local here = { continent = inst, wx = px, wy = py }
        local bestYards
        for _, node in pairs(nodes) do
            if node.kind == "flight" then
                local yards = Dist(here, node)
                if yards and yards <= NEAR_MASTER and (not bestYards or yards < bestYards) then
                    current, bestYards = node, yards
                end
            end
        end
    end
    if not current then
        return nil
    end
    for slot = 1, count do
        local node = slots[slot]
        if node and node.id ~= current.id then
            local okK, rawKind = pcall(TaxiNodeGetType, slot)
            local kind = okK and Safe.String(rawKind, "NONE") or "NONE"
            if kind == "REACHABLE" then
                local yards = Dist(current, node) or 0
                local cost = BOARD_FLIGHT + (yards / FLY_SPEED)
                AddEdge(graph, current.id, node.id, cost, CopyStep("fly", "Fly to " .. DisplayName(node.name), node, current))
            end
        end
    end
    return current
end

local function BuildRoute(dest)
    local inst, px, py = PlayerWorld()
    if not (inst and px and py and dest and dest.wx and dest.continent) then
        return nil
    end
    local faction = Faction()
    local class = PlayerClass()
    local live = LiveTaxi(faction)
    local liveAnswered = #live > 0
    local knownLive = 0
    for i = 1, #live do
        if live[i].discovered then
            knownLive = knownLive + 1
        end
    end
    -- If the taxi map reports every point as unknown, discovery is not usable yet.
    local trustDiscovery = liveAnswered and knownLive > 0
    local nodes = {}
    local byStatic = {}
    local FP = ns.FlightPaths
    local player = { continent = inst, wx = px, wy = py }

    if FP and type(FP.nodes) == "table" then
        for id, rec in pairs(FP.nodes) do
            if NodeAllowed(rec, faction, class) then
                local wx, wy = Safe.Number(rec[3]), Safe.Number(rec[4])
                if wx and wy then
                    local point = AttachMap({
                        continent = Safe.Number(rec[2]),
                        wx = wx,
                        wy = wy,
                        name = rec[1],
                        kind = "flight",
                        id = "fly:" .. tostring(id),
                        staticId = id,
                    })
                    local taxi = liveAnswered and MatchLive(point, live) or nil
                    local near = Dist(player, point)
                    local blocked = trustDiscovery and taxi and not taxi.discovered and not (near and near <= NEAR_MASTER)
                    if not blocked then
                        if taxi and taxi.discovered then
                            local drift = Dist(point, taxi)
                            if not drift or drift <= 400 then
                                point.wx, point.wy = taxi.wx, taxi.wy
                            end
                            point.mapID, point.x, point.y = taxi.mapID, taxi.x, taxi.y
                            point.name = taxi.name or point.name
                        end
                        nodes[point.id] = point
                        byStatic[id] = point
                    end
                end
            end
        end
    end

    if liveAnswered then
        for i = 1, #live do
            local taxi = live[i]
            if (not trustDiscovery or taxi.discovered) and not FindFlightNode(nodes, taxi.name, taxi.continent, taxi.wx, taxi.wy) then
                local id = "live:" .. tostring(i)
                nodes[id] = AttachMap({
                    id = id,
                    continent = taxi.continent,
                    wx = taxi.wx,
                    wy = taxi.wy,
                    mapID = taxi.mapID,
                    x = taxi.x,
                    y = taxi.y,
                    name = taxi.name,
                    kind = "flight",
                    liveOnly = true,
                })
            end
        end
    end

    local hubs = {}
    local Transit = ns.Transit
    if Transit and Transit.GetHubs and Transit.GetRoutes then
        for id, hub in pairs(Transit.GetHubs()) do
            if TransitAllowed(hub.faction, faction) then
                local point = HubPoint(hub)
                if point then
                    point.id = "hub:" .. id
                    point.kind = hub.kind
                    hubs[id] = point
                    nodes[point.id] = point
                end
            end
        end
    end

    local feather = nodes["fly:41"] or { continent = 1, wx = -4373.8, wy = 3338.6 }
    local zephras = hubs.zephras
    local playerMap = PlayerMapID()
    local regionCache = {}

    local function Region(point)
        if not point then
            return "mainland"
        end
        local cached = point.id and regionCache[point.id]
        if cached then
            return cached
        end
        local region = "mainland"
        if zephras and Dist(point, zephras) and Dist(point, zephras) < 900 then
            region = "zephras"
        elseif point.mapID == 1438 or point.mapID == 1457 then
            region = "teldrassil"
        elseif MapContains(point.continent, point.wx, point.wy, 1438) or MapContains(point.continent, point.wx, point.wy, 1457) then
            region = "teldrassil"
        else
            local featherYards = Dist(point, feather)
            if featherYards and featherYards < 650 then
                region = "feathermoon"
            end
        end
        if point.id then
            regionCache[point.id] = region
        end
        return region
    end

    local start = AttachMap({ id = "player", continent = inst, wx = px, wy = py, name = "You", mapID = playerMap })
    local goal = {
        id = "dest",
        continent = dest.continent,
        wx = dest.wx,
        wy = dest.wy,
        mapID = dest.mapID,
        x = dest.x,
        y = dest.y,
        name = dest.title or "Map pin",
    }
    nodes.player = start
    nodes.dest = goal

    local graph = {}
    local allowLongWalk = false
    local function Walk(a, b)
        local from, to = nodes[a], nodes[b]
        local yards = Dist(from, to)
        if yards and Region(from) == Region(to) then
            local label = to.name or "the pin"
            if b == "dest" then
                label = dest.title or "the pin"
            end
            local step = CopyStep("walk", "Walk to " .. DisplayName(label), to, from)
            if to.kind == "flight" then
                step.stop = "flight"
                step.text = "Flight Master"
                step.detail = DisplayName(to.name)
            elseif to.kind == "tram" then
                step.stop = "tram"
                step.text = "Tram"
                step.detail = DisplayName(to.name)
            elseif to.kind == "zeppelin" then
                step.stop = "zeppelin"
                step.text = "Zeppelin"
                step.detail = DisplayName(to.name)
            elseif to.kind == "ship" then
                step.stop = "ship"
                step.text = "Boat"
                step.detail = DisplayName(to.name)
            end
            -- Long trips do not start as a straight walk to the pin.
            if allowLongWalk or not (a == "player" and b == "dest" and yards > LONG_WALK) then
                AddEdge(graph, a, b, yards / RUN_SPEED, step)
            end
        end
    end

    local ids = {}
    for id in pairs(nodes) do
        ids[#ids + 1] = id
    end
    for i = 1, #ids do
        for j = 1, #ids do
            if i ~= j then
                Walk(ids[i], ids[j])
            end
        end
    end

    local linked = {}
    if FP and type(FP.paths) == "table" then
        for _, path in ipairs(FP.paths) do
            local a = byStatic[path[1]]
            local b = byStatic[path[2]]
            if a and b and nodes[a.id] and nodes[b.id] then
                local yards = Safe.Number(path[3], 0) or 0
                local cost = BOARD_FLIGHT + (yards / FLY_SPEED)
                local fly = CopyStep("fly", "Fly to " .. DisplayName(b.name), b, a)
                fly.detail = DisplayName(b.name)
                AddEdge(graph, a.id, b.id, cost, fly)
                linked[a.id] = true
                linked[b.id] = true
            end
        end
    end

    AddLiveTaxiEdges(graph, nodes)

    local flightIds = {}
    for id, node in pairs(nodes) do
        if node.kind == "flight" then
            flightIds[#flightIds + 1] = id
        end
    end
    for i = 1, #flightIds do
        local id = flightIds[i]
        local node = nodes[id]
        if node.liveOnly or not linked[id] then
            local nearest = {}
            for j = 1, #flightIds do
                local other = nodes[flightIds[j]]
                if other.id ~= id and other.continent == node.continent and Region(other) == Region(node) then
                    local yards = Dist(node, other)
                    if yards then
                        nearest[#nearest + 1] = { node = other, yards = yards }
                    end
                end
            end
            table.sort(nearest, function(a, b)
                return a.yards < b.yards
            end)
            for n = 1, math.min(3, #nearest) do
                local other = nearest[n].node
                local cost = BOARD_FLIGHT + (nearest[n].yards / FLY_SPEED)
                local outFly = CopyStep("fly", "Fly to " .. DisplayName(other.name), other, node)
                outFly.detail = DisplayName(other.name)
                local backFly = CopyStep("fly", "Fly to " .. DisplayName(node.name), node, other)
                backFly.detail = DisplayName(node.name)
                AddEdge(graph, id, other.id, cost, outFly)
                AddEdge(graph, other.id, id, cost, backFly)
            end
        end
    end

    if Transit and Transit.GetRoutes then
        for _, route in ipairs(Transit.GetRoutes()) do
            local a, b = hubs[route.a], hubs[route.b]
            if a and b and TransitAllowed(route.faction, faction) then
                local kind = route.kind or "ship"
                local cost = (kind == "tram" and 70) or (kind == "zeppelin" and 150) or 190
                local verb = (kind == "tram" and "tram") or (kind == "zeppelin" and "zeppelin") or "boat"
                AddEdge(graph, a.id, b.id, cost, CopyStep(kind, "Take the " .. verb .. " to " .. DisplayName(b.name), b, a))
                if not route.oneWay then
                    AddEdge(graph, b.id, a.id, cost, CopyStep(kind, "Take the " .. verb .. " to " .. DisplayName(a.name), a, b))
                end
            end
        end
    end

    local hearth = HearthPoint(nodes)
    if hearth then
        nodes.hearth = {
            id = "hearth",
            continent = hearth.continent,
            wx = hearth.wx,
            wy = hearth.wy,
            mapID = hearth.mapID,
            x = hearth.x,
            y = hearth.y,
            name = hearth.name,
            kind = "flight",
        }
        AddEdge(graph, "player", "hearth", 16, CopyStep("hearth", "Use Hearthstone", nodes.hearth, start))
        for id in pairs(nodes) do
            if id ~= "player" and id ~= "hearth" then
                Walk("hearth", id)
            end
        end
    end

    local best, prev, prevStep = { player = 0 }, {}, {}
    local open = { player = true }
    while true do
        local pick, pickCost
        for id in pairs(open) do
            local cost = best[id]
            if cost and (not pickCost or cost < pickCost) then
                pick, pickCost = id, cost
            end
        end
        if not pick then
            break
        end
        open[pick] = nil
        if pick == "dest" then
            break
        end
        for _, edge in ipairs(graph[pick] or {}) do
            local nextCost = pickCost + edge.cost
            if not best[edge.to] or nextCost < best[edge.to] then
                best[edge.to] = nextCost
                prev[edge.to] = pick
                prevStep[edge.to] = edge.step
                open[edge.to] = true
            end
        end
    end
    if not best.dest then
        allowLongWalk = true
        Walk("player", "dest")
        best, prev, prevStep = { player = 0 }, {}, {}
        open = { player = true }
        while true do
            local pick, pickCost
            for id in pairs(open) do
                local cost = best[id]
                if cost and (not pickCost or cost < pickCost) then
                    pick, pickCost = id, cost
                end
            end
            if not pick then
                break
            end
            open[pick] = nil
            if pick == "dest" then
                break
            end
            for _, edge in ipairs(graph[pick] or {}) do
                local nextCost = pickCost + edge.cost
                if not best[edge.to] or nextCost < best[edge.to] then
                    best[edge.to] = nextCost
                    prev[edge.to] = pick
                    prevStep[edge.to] = edge.step
                    open[edge.to] = true
                end
            end
        end
    end
    if not best.dest then
        return nil
    end

    local chain = {}
    local cursor = "dest"
    while cursor and cursor ~= "player" do
        chain[#chain + 1] = prevStep[cursor]
        cursor = prev[cursor]
    end
    local steps = {}
    for i = #chain, 1, -1 do
        if chain[i] then
            steps[#steps + 1] = chain[i]
        end
    end
    return steps
end

local function Summarize(steps)
    if type(steps) ~= "table" or #steps == 0 then
        return "Walk to the pin"
    end
    local parts = {}
    for i = 1, math.min(#steps, 4) do
        parts[#parts + 1] = steps[i].text
    end
    if #steps > 4 then
        parts[#parts + 1] = "..."
    end
    return table.concat(parts, " -> ")
end

function GPS.GetGuide()
    return state.guide
end

function GPS.GetWaypoint()
    return state.waypoint
end

local function HideWorldPin()
    if state.worldPin then
        state.worldPin:Hide()
    end
end

local function UpdateWorldPin()
    local wp = state.waypoint
    local map = _G.WorldMapFrame
    if not (wp and map and map.IsShown and map:IsShown() and map.GetCanvas and wp.continent and wp.wx and wp.wy) then
        HideWorldPin()
        return
    end
    local canvas = map:GetCanvas()
    if not canvas then
        HideWorldPin()
        return
    end
    if not state.worldPin then
        local pin = CreateFrame("Frame", "XiusMapsGPSWorldPin", canvas)
        pin:SetSize(18, 18)
        local ring = pin:CreateTexture(nil, "OVERLAY")
        ring:SetAllPoints()
        ring:SetTexture(PIN_TEX)
        ring:SetVertexColor(1, 0.82, 0.2, 1)
        pin.ring = ring
        local core = pin:CreateTexture(nil, "OVERLAY", nil, 1)
        core:SetSize(6, 6)
        core:SetPoint("CENTER")
        core:SetTexture("Interface\\Buttons\\WHITE8X8")
        core:SetVertexColor(1, 0.9, 0.35, 1)
        pin.core = core
        state.worldPin = pin
    end
    local pin = state.worldPin
    if pin:GetParent() ~= canvas then
        pin:SetParent(canvas)
    end
    pin:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 80)
    local mapID = Safe.Number(map:GetMapID())
    if not (mapID and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        HideWorldPin()
        return
    end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, wp.continent, CreateVector2D(wp.wx, wp.wy), mapID)
    if not ok or not pos or Safe.IsSecret(pos) then
        HideWorldPin()
        return
    end
    local x, y = Safe.XY(pos)
    local cw = Safe.Number(canvas:GetWidth())
    local ch = Safe.Number(canvas:GetHeight())
    if not (x and y and cw and ch and x >= 0 and x <= 1 and y >= 0 and y <= 1) then
        HideWorldPin()
        return
    end
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", x * cw, -y * ch)
    pin:Show()
end

local function GuideFromStep(step, player)
    if not step then
        return nil
    end
    local ride = step.kind == "fly" or step.kind == "ship" or step.kind == "zeppelin" or step.kind == "tram"
    if ride and step.fromWx and player then
        local from = { continent = step.fromContinent, wx = step.fromWx, wy = step.fromWy }
        local yards = Dist(player, from)
        if not yards or yards > ARRIVE_STEP then
            local text
            if step.kind == "fly" then
                text = "Flight Master"
            elseif step.kind == "tram" then
                text = "Tram: " .. DisplayName(step.fromName)
            elseif step.kind == "zeppelin" then
                text = "Zeppelin: " .. DisplayName(step.fromName)
            else
                text = "Dock: " .. DisplayName(step.fromName)
            end
            return {
                kind = "walk",
                text = text,
                detail = DisplayName(step.fromName),
                continent = step.fromContinent,
                wx = step.fromWx,
                wy = step.fromWy,
                mapID = step.fromMapID,
                x = step.fromX,
                y = step.fromY,
                name = step.fromName,
            }
        end
        if step.kind == "fly" then
            return {
                kind = "fly",
                text = "Flight Master",
                detail = "Fly to " .. DisplayName(step.name),
                continent = step.fromContinent,
                wx = step.fromWx,
                wy = step.fromWy,
                mapID = step.fromMapID,
                x = step.fromX,
                y = step.fromY,
                name = step.fromName,
            }
        end
    end
    local guide = CopyStep(step.kind, step.text, step, nil)
    guide.detail = step.text
    if step.kind == "hearth" then
        guide.text = "Use Hearthstone"
        guide.detail = DisplayName(step.name)
    elseif step.kind == "walk" and step.stop == "flight" then
        guide.text = "Flight Master"
        guide.detail = DisplayName(step.name)
    elseif step.kind == "walk" and step.stop then
        guide.text = step.text
        guide.detail = step.detail or DisplayName(step.name)
    elseif step.kind == "fly" then
        guide.text = "Fly to " .. DisplayName(step.name)
        guide.detail = DisplayName(step.name)
    elseif step.kind == "walk" then
        guide.text = "Walk to " .. DisplayName(step.name)
        guide.detail = DisplayName(step.name)
    end
    return guide
end

local function RefreshRoutePlan()
    local wp = state.waypoint
    if not wp then
        state.steps = nil
        state.guide = nil
        return
    end
    local inst, px, py = PlayerWorld()
    local now = (GetTime and GetTime()) or 0
    local hearthReady = HearthReady()
    local taxiOpen = TaxiWindowOpen()
    local moved = true
    if routeFromX and px and routeFromCont == inst then
        local dx, dy = px - routeFromX, py - routeFromY
        moved = (dx * dx + dy * dy) > 225
    end
    if state.steps and not moved and routeHearthReady == hearthReady and routeTaxiOpen == taxiOpen and (now - routedAt) < 2 then
        -- Keep the current plan and refresh the step the arrow should use.
    else
        routedAt = now
        routeFromX, routeFromY, routeFromCont = px, py, inst
        routeHearthReady = hearthReady
        routeTaxiOpen = taxiOpen
        state.steps = BuildRoute(wp)
    end
    local player = { continent = inst, wx = px, wy = py }
    state.guide = nil
    if state.steps then
        for i = 1, #state.steps do
            local step = state.steps[i]
            if step.kind == "hearth" then
                if hearthReady then
                    local yards = Dist(player, step)
                    if not yards or yards > 40 then
                        state.guide = GuideFromStep(step, player)
                        break
                    end
                end
            else
                local target = step
                local ride = step.kind == "fly" or step.kind == "ship" or step.kind == "zeppelin" or step.kind == "tram"
                if ride and step.fromWx then
                    local fromYards = Dist(player, { continent = step.fromContinent, wx = step.fromWx, wy = step.fromWy })
                    if fromYards and fromYards <= ARRIVE_STEP then
                        local arriveYards = Dist(player, step)
                        if arriveYards and arriveYards <= ARRIVE_STEP then
                            target = nil
                        end
                    end
                else
                    local yards = Dist(player, step)
                    local close = step.stop and ARRIVE_STEP or 22
                    if yards and yards <= close then
                        target = nil
                    end
                end
                if target then
                    state.guide = GuideFromStep(step, player)
                    break
                end
            end
        end
    end
    if not state.guide then
        state.guide = {
            kind = "walk",
            text = "Walk to " .. DisplayName(wp.title or "the pin"),
            detail = wp.title or "Map pin",
            continent = wp.continent,
            wx = wp.wx,
            wy = wp.wy,
            mapID = wp.mapID,
            x = wp.x,
            y = wp.y,
            name = wp.title,
        }
    end
end

function GPS.Clear()
    state.waypoint = nil
    state.steps = nil
    state.guide = nil
    HideWorldPin()
    local db = DB()
    db.gpsWaypoint = nil
    HideGuidance()
    if ns.WorldMap then
        ns.WorldMap.serviceMark = nil
        if ns.WorldMap.Refresh then
            ns.WorldMap.Refresh()
        end
    end
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.Overlays then
        ns.Overlays.Refresh()
    end
end

function GPS.SetWaypoint(mapID, x, y, title)
    local db = DB()
    if db.gpsEnabled == false then
        ns.Print("GPS is turned off.")
        return false
    end
    mapID = Safe.Number(mapID)
    x = Safe.Number(x)
    y = Safe.Number(y)
    if not (mapID and x and y) then
        return false
    end
    local continent, wx, wy = WorldOf(mapID, x, y)
    if not (continent and wx and wy) then
        ns.Print("GPS could not place that pin.")
        return false
    end
    state.waypoint = {
        mapID = mapID,
        x = x,
        y = y,
        title = title or "Destination",
        continent = continent,
        wx = wx,
        wy = wy,
    }
    db.gpsWaypoint = {
        mapID = mapID,
        x = x,
        y = y,
        title = state.waypoint.title,
    }
    state.steps = nil
    routedAt = 0
    routeHearthReady = nil
    routeTaxiOpen = nil
    GPS.Start()
    GPS.Update()
    if state.guide and state.guide.text then
        ns.Print("GPS: " .. state.guide.text)
    elseif state.steps then
        ns.Print("GPS: " .. Summarize(state.steps))
    else
        ns.Print("GPS set. Right-click the arrow to clear.")
    end
    if ns.Overlays then
        ns.Overlays.Refresh()
    end
    return true
end

local function Aim(guide, inst, px, py)
    if not (guide and guide.wx and px and (not guide.continent or not inst or guide.continent == inst)) then
        return nil, nil
    end
    local dx = guide.wx - px
    local dy = guide.wy - py
    local yards = math_sqrt(dx * dx + dy * dy)
    -- World +X is north, +Y is west. Facing 0 is north and grows toward west.
    local bearing = math_atan2(dy, dx)
    local rot = bearing - PlayerFacing()
    return yards, rot
end

function GPS.Update()
    local db = DB()
    local wp = state.waypoint
    if not wp or db.gpsEnabled == false then
        HideGuidance()
        HideWorldPin()
        return
    end
    RefreshRoutePlan()
    UpdateWorldPin()
    local guide = state.guide or wp
    local inst, px, py = PlayerWorld()
    local yards, rot = Aim(guide, inst, px, py)
    local destYards
    if wp.wx and px and wp.continent and inst and wp.continent == inst then
        local dx, dy = wp.wx - px, wp.wy - py
        destYards = math_sqrt(dx * dx + dy * dy)
    end
    if destYards and db.gpsAutoClear ~= false then
        local arrive = Safe.Number(db.gpsArriveYards, 12) or 12
        if destYards <= arrive then
            ns.Print("Arrived: " .. (wp.title or "destination"))
            GPS.Clear()
            return
        end
    end

    local onTaxi = false
    if type(UnitOnTaxi) == "function" then
        local ok, taxi = pcall(UnitOnTaxi, "player")
        onTaxi = ok and taxi and true or false
    end

    local scale = Safe.Number(db.gpsArrowScale, 1) or 1
    if db.gpsArrow ~= false then
        local arrow = EnsureArrow()
        arrow:SetScale(scale)
        arrow:Show()
        if rot and arrow.tex.SetRotation and not onTaxi then
            arrow.tex:SetRotation(rot)
        end
        arrow.tex:SetVertexColor(1, 1, 1, 1)
        if onTaxi then
            arrow.dist:SetText("Flying")
        elseif yards then
            arrow.dist:SetText(string_format("%d yd", math_floor(yards + 0.5)))
        else
            arrow.dist:SetText("")
        end
    elseif state.arrow then
        state.arrow:Hide()
    end

    if db.gpsPopup ~= false then
        local popup = EnsurePopup()
        local popupScale = Safe.Number(db.gpsPopupScale, 0.85) or 0.85
        popup:SetScale(popupScale)
        local dragging = popup.IsDragging and popup:IsDragging()
        if not dragging and not db.gpsPopupPos then
            PlacePopup()
        end
        popup:Show()
        local flying = guide and (guide.kind == "fly" or guide.text == "Flight Master")
        if popup.icon then
            if flying then
                popup.icon:Show()
            else
                popup.icon:Hide()
            end
        end
        if popup.title then
            popup.title:ClearAllPoints()
            if flying then
                popup.title:SetPoint("TOPLEFT", popup, "TOPLEFT", 32, -8)
            else
                popup.title:SetPoint("TOPLEFT", popup, "TOPLEFT", 12, -8)
            end
            popup.title:SetPoint("TOPRIGHT", popup, "TOPRIGHT", -10, -8)
        end
        popup.title:SetText((guide and guide.text) or wp.title or "Destination")
        local detail = (guide and guide.detail) or (wp.title or "Map pin")
        if yards and not onTaxi then
            popup.detail:SetText(string_format("%s  (%d yd)", detail, math_floor(yards + 0.5)))
        else
            popup.detail:SetText(detail)
        end
    elseif state.popup then
        state.popup:Hide()
    end
end

function GPS.Start()
    if state.ticker then
        return
    end
    local f = CreateFrame("Frame")
    f.acc = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        if not state.waypoint then
            return
        end
        self.acc = self.acc + (Safe.Number(elapsed, 0.05) or 0.05)
        if self.acc < 0.08 then
            return
        end
        self.acc = 0
        GPS.Update()
    end)
    state.ticker = f
end

function GPS.Restore()
    local saved = DB().gpsWaypoint
    if type(saved) == "table" then
        local mapID = Safe.Number(saved.mapID)
        local x = Safe.Number(saved.x)
        local y = Safe.Number(saved.y)
        if mapID and x and y then
            GPS.SetWaypoint(mapID, x, y, Safe.String(saved.title, "Destination"))
        end
    end
end

function GPS.ResetArrow()
    local db = DB()
    db.gpsArrowPos = nil
    db.gpsPopupPos = nil
    if state.arrow then
        RestorePoint(state.arrow, "gpsArrowPos", 0, 168)
    end
    if state.popup then
        PlacePopup()
    end
end
