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

local ARROW_TEX = "Interface\\AddOns\\XiusMaps\\Art\\gps_arrow.tga"
local FLIGHT_TEX = "Interface\\Minimap\\Tracking\\FlightMaster"
local DOT_TEX = "Interface\\COMMON\\Indicator-Yellow"

local RUN_SPEED = 14
local ROAD_MULT = 1.03
local OFFROAD_MULT = 0.58
local FLY_SPEED = 32
local BOARD_FLIGHT = 12
local TELEPORT_CAST = 10
local TELEPORT_MARGIN = 15
local ARRIVE_STEP = 28
local ARRIVE_ROAD = 65
local NEAR_MASTER = 45
local REAGENT_RUNE = 17031
local REAGENT_FREE_PERK = 1225503
local MINIMAP_OUTDOOR = { 233.33, 200, 166.67, 133.33, 100, 66.67 }
local MINIMAP_INDOOR = { 150, 120, 90, 60, 40, 25 }

local MAGE_TELEPORTS = {
    { spellID = 3561, name = "Stormwind",     faction = "Alliance", continent = 0, wx = -8832.8, wy =   478.6 },
    { spellID = 3562, name = "Ironforge",     faction = "Alliance", continent = 0, wx = -4821.8, wy = -1155.4 },
    { spellID = 3565, name = "Darnassus",     faction = "Alliance", continent = 1, wx =  9951.9, wy =  2280.3 },
    { spellID = 3567, name = "Orgrimmar",     faction = "Horde",    continent = 1, wx =  1677.6, wy = -4315.7 },
    { spellID = 3563, name = "Undercity",     faction = "Horde",    continent = 0, wx =  1568.6, wy =   268.0 },
    { spellID = 3566, name = "Thunder Bluff", faction = "Horde",    continent = 1, wx = -1197.2, wy =    29.7 },
}

local wipe = wipe or function(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end

local scratch = {
    nodes = {},
    byStatic = {},
    hubs = {},
    regionCache = {},
    roadNodes = {},
    graph = {},
    ids = {},
    flightIds = {},
    best = {},
    prev = {},
    prevStep = {},
    open = {},
    chain = {},
}

local state = {
    waypoint = nil,
    arrow = nil,
    popup = nil,
    ticker = nil,
    evFrame = nil,
    worldPin = nil,
    worldDotHost = nil,
    worldDots = {},
    minimapDotHost = nil,
    minimapDots = {},
    steps = nil,
    guide = nil,
    guideIndex = 1,
    totalETA = 0,
    facing = 0,
    routeDirty = true,
}

local routeFromX, routeFromY, routeFromCont
local routeHearthReady
local routeTaxiOpen
local routeSpeed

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
    if not frame or not frame.GetPoint then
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

local function SkinGPSCard(f)
    if f.SetBackdrop then
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(f)
        end
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        f:SetBackdropColor(0.06, 0.05, 0.04, 0.88)
        f:SetBackdropBorderColor(0.80, 0.64, 0.30, 0.95)
        return
    end
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.05, 0.04, 0.88)
end

local function FormatETA(sec)
    sec = Safe.Number(sec, 0) or 0
    if sec <= 0 then
        return ""
    end
    sec = math_floor(sec + 0.5)
    if sec >= 3600 then
        local h = math_floor(sec / 3600)
        local m = math_floor((sec % 3600) / 60)
        return string_format("%dh %02dm", h, m)
    elseif sec >= 60 then
        return string_format("%dm %02ds", math_floor(sec / 60), sec % 60)
    end
    return string_format("%ds", sec)
end

local function PlayerGroundSpeed()
    if type(GetUnitSpeed) == "function" then
        local ok, cur, run = pcall(GetUnitSpeed, "player")
        if ok then
            local r = Safe.Number(run)
            local c = Safe.Number(cur)
            local spd = (r and r >= 7) and r or (c and c >= 7 and c) or nil
            if spd then
                if spd < 7 then spd = 7 end
                if spd > 15 then spd = 15 end
                return spd
            end
        end
    end
    if type(IsMounted) == "function" then
        local ok, m = pcall(IsMounted)
        if ok and Safe.Flag(m) then
            return 14
        end
    end
    return RUN_SPEED
end

local function IsSpellKnownSafe(spellID)
    if not spellID then
        return false
    end
    if C_SpellBook and C_SpellBook.IsSpellKnown then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and Safe.Flag(known) then
            return true
        end
    end
    if type(IsPlayerSpell) == "function" then
        local ok, known = pcall(IsPlayerSpell, spellID)
        if ok and Safe.Flag(known) then
            return true
        end
    end
    if type(IsSpellKnown) == "function" then
        local ok, known = pcall(IsSpellKnown, spellID)
        if ok and Safe.Flag(known) then
            return true
        end
    end
    return false
end

local function SpellReady(spellID)
    if not IsSpellKnownSafe(spellID) then
        return false
    end
    local start, duration
    if C_Spell and C_Spell.GetSpellCooldown then
        local ok, info = pcall(C_Spell.GetSpellCooldown, spellID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            start = Safe.Number(info.startTime)
            duration = Safe.Number(info.duration)
        end
    end
    if start == nil and type(GetSpellCooldown) == "function" then
        local ok, a, b = pcall(GetSpellCooldown, spellID)
        if ok then
            start, duration = Safe.Number(a), Safe.Number(b)
        end
    end
    if not start or start == 0 or not duration or duration <= 1.5 then
        return true
    end
    local now = (GetTime and Safe.Number(GetTime(), 0)) or 0
    return (start + duration) <= now
end

local function HasTeleportRune()
    if IsSpellKnownSafe(REAGENT_FREE_PERK) then
        return true
    end
    if C_Item and C_Item.GetItemCount then
        local ok, cnt = pcall(C_Item.GetItemCount, REAGENT_RUNE, false, false)
        if ok and (Safe.Number(cnt, 0) or 0) > 0 then
            return true
        end
    end
    return false
end

local function EnsureArrow()
    if state.arrow then
        return state.arrow
    end
    EnsureUiVersion()
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local f = CreateFrame("Button", "XiusMapsGPSArrow", UIParent, template)
    f:SetSize(238, 54)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("RightButtonUp")
    RestorePoint(f, "gpsArrowPos", 0, 168)
    SkinGPSCard(f)

    -- Subtle warm top highlight strip
    local topGlow = f:CreateTexture(nil, "BORDER")
    topGlow:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -4)
    topGlow:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)
    topGlow:SetHeight(1)
    topGlow:SetColorTexture(0.95, 0.78, 0.34, 0.35)

    -- Clean rotating gold chevron on the left (no circular border)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(28, 28)
    tex:SetPoint("LEFT", f, "LEFT", 14, 0)
    tex:SetTexture(ARROW_TEX)
    f.tex = tex

    -- Subtle vertical divider between compass and text
    local sep = f:CreateTexture(nil, "BORDER")
    sep:SetWidth(1)
    sep:SetPoint("TOPLEFT", f, "TOPLEFT", 54, -9)
    sep:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 54, 9)
    sep:SetColorTexture(0.78, 0.62, 0.30, 0.35)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -10)
    icon:SetTexture(FLIGHT_TEX)
    icon:Hide()
    f.icon = icon

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -9)
    title:SetPoint("TOPRIGHT", f, "TOPRIGHT", -22, -9)
    title:SetJustifyH("LEFT")
    title:SetWordWrap(false)
    title:SetTextColor(1, 0.84, 0.22)
    title:SetShadowOffset(1, -1)
    title:SetShadowColor(0, 0, 0, 1)
    f.title = title

    local detail = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    detail:SetPoint("TOPLEFT", f, "TOPLEFT", 62, -26)
    detail:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    detail:SetJustifyH("LEFT")
    detail:SetWordWrap(false)
    detail:SetTextColor(0.92, 0.90, 0.85)
    detail:SetShadowOffset(1, -1)
    detail:SetShadowColor(0, 0, 0, 1)
    f.detail = detail

    local dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dist:SetPoint("TOPLEFT", detail, "BOTTOMLEFT", 0, -1)
    dist:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    dist:SetJustifyH("LEFT")
    dist:SetTextColor(0.65, 0.88, 1)
    dist:SetShadowOffset(1, -1)
    dist:SetShadowColor(0, 0, 0, 1)
    f.dist = dist

    -- Compact close button in top-right corner
    local closeBtn = CreateFrame("Button", nil, f)
    closeBtn:SetSize(14, 14)
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)
    local closeTxt = closeBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    closeTxt:SetPoint("CENTER", 0, 0)
    closeTxt:SetText("x")
    closeTxt:SetTextColor(0.75, 0.65, 0.45)
    closeBtn:SetScript("OnEnter", function()
        closeTxt:SetTextColor(1, 0.35, 0.30)
    end)
    closeBtn:SetScript("OnLeave", function()
        closeTxt:SetTextColor(0.75, 0.65, 0.45)
    end)
    closeBtn:SetScript("OnClick", function()
        GPS.Clear()
    end)

    f:SetScript("OnDragStart", function(self)
        if DB().gpsLockArrow then
            return
        end
        self:StartMoving()
    end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePoint(self, "gpsArrowPos")
    end)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GPS.Clear()
        end
    end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Xius GPS", 1, 0.82, 0.2)
        GameTooltip:AddLine("Left-Drag: Move  |  Right-Click: Clear", 0.85, 0.85, 0.85)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    f:Hide()
    state.arrow = f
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

local function RunDijkstra(graph, allowTeleports)
    local best = wipe(scratch.best)
    local prev = wipe(scratch.prev)
    local prevStep = wipe(scratch.prevStep)
    local open = wipe(scratch.open)
    best.player = 0
    open.player = true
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
        local edges = graph[pick]
        if edges then
            for i = 1, #edges do
                local edge = edges[i]
                if allowTeleports or not edge.isTeleport then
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
    end
    local total = best.dest
    if not total then
        return nil, nil
    end
    local chain = wipe(scratch.chain)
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
    return steps, total
end

local function BuildRoute(dest, simOpts)
    local inst, px, py
    if type(simOpts) == "table" and simOpts.player then
        inst, px, py = simOpts.player.continent, simOpts.player.wx, simOpts.player.wy
    else
        inst, px, py = PlayerWorld()
    end
    if not (inst and px and py and dest and dest.wx and dest.continent) then
        return nil, nil
    end
    local faction = (simOpts and simOpts.faction) or Faction()
    local class = (simOpts and simOpts.class) or PlayerClass()
    local groundSpeed = (simOpts and simOpts.groundSpeed) or PlayerGroundSpeed()
    local roadSpeed = groundSpeed * ROAD_MULT
    local offroadSpeed = groundSpeed * OFFROAD_MULT
    local live = (simOpts and simOpts.skipLive) and {} or LiveTaxi(faction)
    local liveAnswered = #live > 0
    local knownLive = 0
    for i = 1, #live do
        if live[i].discovered then
            knownLive = knownLive + 1
        end
    end
    -- If the taxi map reports every point as unknown, discovery is not usable yet.
    local trustDiscovery = liveAnswered and knownLive > 0
    local nodes = wipe(scratch.nodes)
    local byStatic = wipe(scratch.byStatic)
    local hubs = wipe(scratch.hubs)
    local regionCache = wipe(scratch.regionCache)
    local roadNodes = wipe(scratch.roadNodes)
    local graph = wipe(scratch.graph)
    local ids = wipe(scratch.ids)
    local flightIds = wipe(scratch.flightIds)
    local FP = ns.FlightPaths
    local FT = ns.FlightTimes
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
                    if point and not blocked then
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
    local playerMap = (simOpts and simOpts.player and simOpts.player.mapID) or PlayerMapID()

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

    local function Walk(a, b)
        local from, to = nodes[a], nodes[b]
        local yards = Dist(from, to)
        if yards and Region(from) == Region(to) then
            local label = to.name or "the pin"
            if b == "dest" then
                label = dest.title or "the pin"
            end
            local step = CopyStep("walk", "Walk to " .. DisplayName(label), to, from)
            local extra = 0
            if to.kind == "flight" then
                step.stop = "flight"
                step.text = "Flight Master"
                step.detail = DisplayName(to.name)
                if yards > NEAR_MASTER then
                    extra = BOARD_FLIGHT
                end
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
            elseif to.kind == "road" then
                step.stop = "road"
                step.text = "Follow Road"
                step.detail = DisplayName(to.name)
            end
            local walkSpeed = yards > 420 and offroadSpeed or groundSpeed
            local cost = (yards / walkSpeed) + extra
            step.cost = cost
            AddEdge(graph, a, b, cost, step)
        end
    end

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

    -- Add Azeroth highway & mountain-pass waypoint graph so long ground legs follow roads and tunnels.
    local rg = ns.RoadGraph
    if rg and type(rg.nodes) == "table" and type(rg.links) == "table" then
        if not state.roadWorldCache then
            local cache = {}
            for rKey, rec in pairs(rg.nodes) do
                local rc, rwx, rwy = WorldOf(rec[1], rec[2] / 100, rec[3] / 100)
                if rc and rwx and rwy then
                    cache[rKey] = {
                        id = "road:" .. rKey,
                        continent = rc,
                        wx = rwx,
                        wy = rwy,
                        mapID = rec[1],
                        x = rec[2] / 100,
                        y = rec[3] / 100,
                        name = rec[4],
                        kind = "road",
                    }
                end
            end
            state.roadWorldCache = cache
        end
        for rKey, pt in pairs(state.roadWorldCache) do
            nodes[pt.id] = pt
            roadNodes[rKey] = pt
        end
        for i = 1, #rg.links do
            local lk = rg.links[i]
            local ra, rb = roadNodes[lk[1]], roadNodes[lk[2]]
            if ra and rb then
                local yards = Dist(ra, rb)
                if yards then
                    local cost = yards / roadSpeed
                    local sAB = CopyStep("walk", "Follow Road", rb, ra)
                    sAB.stop = "road"
                    sAB.detail = DisplayName(rb.name)
                    sAB.cost = cost
                    local sBA = CopyStep("walk", "Follow Road", ra, rb)
                    sBA.stop = "road"
                    sBA.detail = DisplayName(ra.name)
                    sBA.cost = cost
                    AddEdge(graph, ra.id, rb.id, cost, sAB)
                    AddEdge(graph, rb.id, ra.id, cost, sBA)
                end
            end
        end
        -- Snap a point perpendicularly onto its closest mid-segment highway point so routes enter/exit roads cleanly.
        local function SnapPointToRoad(srcId, snapId)
            local p = nodes[srcId]
            if not (p and p.wx and p.wy and p.continent) then
                return
            end
            local pReg = Region(p)
            local bestD, bestRa, bestRb, bestX, bestY, bestT
            for i = 1, #rg.links do
                local lk = rg.links[i]
                local ra, rb = roadNodes[lk[1]], roadNodes[lk[2]]
                if ra and rb and ra.continent == p.continent and Region(ra) == pReg then
                    local dx, dy = rb.wx - ra.wx, rb.wy - ra.wy
                    local lenSq = dx * dx + dy * dy
                    if lenSq > 1 then
                        local t = ((p.wx - ra.wx) * dx + (p.wy - ra.wy) * dy) / lenSq
                        if t < 0 then t = 0 elseif t > 1 then t = 1 end
                        local sx, sy = ra.wx + t * dx, ra.wy + t * dy
                        local d = math_sqrt((p.wx - sx) * (p.wx - sx) + (p.wy - sy) * (p.wy - sy))
                        if d <= 2200 and (not bestD or d < bestD) then
                            bestD, bestRa, bestRb, bestX, bestY, bestT = d, ra, rb, sx, sy, t
                        end
                    end
                end
            end
            if bestRa and bestRb and bestT and bestT > 0.05 and bestT < 0.95 then
                local snapPt = AttachMap({
                    id = snapId,
                    continent = p.continent,
                    wx = bestX,
                    wy = bestY,
                    name = (bestRa and bestRa.name) or "Road",
                    kind = "road",
                })
                nodes[snapId] = snapPt
                local dA = Dist(snapPt, bestRa) or 0
                local dB = Dist(snapPt, bestRb) or 0
                local sA = CopyStep("walk", "Follow Road", bestRa, snapPt)
                sA.stop = "road"; sA.detail = DisplayName(bestRa and bestRa.name); sA.cost = dA / roadSpeed
                local sB = CopyStep("walk", "Follow Road", bestRb, snapPt)
                sB.stop = "road"; sB.detail = DisplayName(bestRb and bestRb.name); sB.cost = dB / roadSpeed
                local sFromA = CopyStep("walk", "Follow Road", snapPt, bestRa)
                sFromA.stop = "road"; sFromA.detail = DisplayName(snapPt and snapPt.name); sFromA.cost = dA / roadSpeed
                local sFromB = CopyStep("walk", "Follow Road", snapPt, bestRb)
                sFromB.stop = "road"; sFromB.detail = DisplayName(snapPt and snapPt.name); sFromB.cost = dB / roadSpeed
                AddEdge(graph, snapId, bestRa.id, sA.cost, sA)
                AddEdge(graph, snapId, bestRb.id, sB.cost, sB)
                AddEdge(graph, bestRa.id, snapId, sFromA.cost, sFromA)
                AddEdge(graph, bestRb.id, snapId, sFromB.cost, sFromB)
                Walk(srcId, snapId)
                Walk(snapId, srcId)
            end
        end
        SnapPointToRoad("player", "snap:player")
        SnapPointToRoad("dest", "snap:dest")

        -- Connect each non-road node (player, dest, flight masters, hubs) to its nearest 4 road nodes within 2200 yd.
        for i = 1, #ids do
            local nid = ids[i]
            local npt = nodes[nid]
            if npt and npt.kind ~= "road" then
                local nReg = Region(npt)
                local near = {}
                for _, rpt in pairs(roadNodes) do
                    if rpt.continent == npt.continent and Region(rpt) == nReg then
                        local d = Dist(npt, rpt)
                        if d and d <= 2200 then
                            near[#near + 1] = { pt = rpt, d = d }
                        end
                    end
                end
                table.sort(near, function(a, b) return a.d < b.d end)
                for k = 1, math.min(4, #near) do
                    local rpt = near[k].pt
                    Walk(nid, rpt.id)
                    Walk(rpt.id, nid)
                end
            end
        end
    end

    local linked = {}
    if FP and type(FP.paths) == "table" then
        for _, path in ipairs(FP.paths) do
            local a = byStatic[path[1]]
            local b = byStatic[path[2]]
            if a and b and nodes[a.id] and nodes[b.id] then
                local savedSec = FT and FT.GetSaved and FT.GetSaved(a.name, b.name) or nil
                local yards = Safe.Number(path[3], 0) or 0
                local cost = savedSec or (yards / FLY_SPEED)
                local fly = CopyStep("fly", "Fly to " .. DisplayName(b.name), b, a)
                fly.detail = DisplayName(b.name)
                fly.cost = cost
                fly.pathPoints = path[5]
                AddEdge(graph, a.id, b.id, cost, fly)
                linked[a.id] = true
                linked[b.id] = true
            end
        end
    end

    if not (simOpts and simOpts.skipLive) then
        AddLiveTaxiEdges(graph, nodes)
    end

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
                local cost = nearest[n].yards / FLY_SPEED
                local outFly = CopyStep("fly", "Fly to " .. DisplayName(other.name), other, node)
                outFly.detail = DisplayName(other.name)
                outFly.cost = cost
                local backFly = CopyStep("fly", "Fly to " .. DisplayName(node.name), node, other)
                backFly.detail = DisplayName(node.name)
                backFly.cost = cost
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
                local sAB = CopyStep(kind, "Take " .. verb .. " to " .. DisplayName(b.name), b, a)
                sAB.cost = cost
                AddEdge(graph, a.id, b.id, cost, sAB)
                if not route.oneWay then
                    local sBA = CopyStep(kind, "Take " .. verb .. " to " .. DisplayName(a.name), a, b)
                    sBA.cost = cost
                    AddEdge(graph, b.id, a.id, cost, sBA)
                end
            end
        end
    end

    -- Helper to inject a player teleport edge and connect its landing point to all reachable nodes in that region.
    local hasAnyTeleport = false
    local function AddTeleportOption(teleId, label, destPoint, castCost)
        if not destPoint then
            return
        end
        hasAnyTeleport = true
        local tNode = AttachMap({
            id = teleId,
            continent = destPoint.continent,
            wx = destPoint.wx,
            wy = destPoint.wy,
            mapID = destPoint.mapID,
            x = destPoint.x,
            y = destPoint.y,
            name = destPoint.name,
            kind = "teleport",
        })
        nodes[teleId] = tNode
        local step = CopyStep("teleport", label, tNode, start)
        step.detail = DisplayName(tNode and tNode.name)
        step.cost = castCost
        graph.player = graph.player or {}
        graph.player[#graph.player + 1] = { to = teleId, cost = castCost, step = step, isTeleport = true }
        for id in pairs(nodes) do
            if id ~= "player" and id ~= teleId then
                Walk(teleId, id)
            end
        end
    end

    -- 1. Hearthstone (itemID 6948)
    local hearth = (simOpts and simOpts.hearthNode) or (not simOpts and HearthPoint(nodes)) or nil
    if hearth then
        AddTeleportOption("tele:hearth", "Use Hearthstone", hearth, TELEPORT_CAST)
    end

    -- 2. Shaman: Astral Recall (spellID 556)
    local astralReady = (simOpts and simOpts.astralReady) or (not simOpts and class == "SHAMAN" and SpellReady(556))
    if astralReady and hearth then
        AddTeleportOption("tele:astral", "Cast Astral Recall", hearth, TELEPORT_CAST)
    end

    -- 3. Druid: Teleport: Moonglade (spellID 18960)
    local moongladeReady = (simOpts and simOpts.moongladeReady) or (not simOpts and class == "DRUID" and SpellReady(18960))
    if moongladeReady then
        local moonNode = nodes["fly:62"] or nodes["fly:63"] or nodes["fly:49"] or nodes["fly:69"]
            or { continent = 1, wx = 7793.6, wy = -2403.5, name = "Nighthaven, Moonglade" }
        AddTeleportOption("tele:moonglade", "Teleport: Moonglade", moonNode, TELEPORT_CAST)
    end

    -- 4. Mage: City Teleports (requires spell known, off cooldown, and Rune of Teleportation or Legacy no-reagent perk)
    if class == "MAGE" then
        local hasRune = (simOpts and simOpts.hasRune) or (not simOpts and HasTeleportRune())
        if hasRune then
            for i = 1, #MAGE_TELEPORTS do
                local tp = MAGE_TELEPORTS[i]
                if tp.faction == faction then
                    local ready = (simOpts and simOpts.mageTeleports and simOpts.mageTeleports[tp.spellID])
                        or (not simOpts and SpellReady(tp.spellID))
                    if ready then
                        AddTeleportOption("tele:mage:" .. tp.spellID, "Teleport: " .. tp.name, tp, TELEPORT_CAST)
                    end
                end
            end
        end
    end

    local baseSteps, baseCost = RunDijkstra(graph, false)
    if hasAnyTeleport then
        local teleSteps, teleCost = RunDijkstra(graph, true)
        if teleSteps and teleCost and (not baseCost or (teleCost + TELEPORT_MARGIN) < baseCost) then
            return teleSteps, teleCost
        end
    end
    return baseSteps, baseCost
end

function GPS.PlanRoute(dest, simOpts)
    return BuildRoute(dest, simOpts)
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

local function HidePathDots()
    for i = 1, #state.worldDots do
        state.worldDots[i]:Hide()
    end
    if state.worldDotHost then
        state.worldDotHost:Hide()
    end
    for i = 1, #state.minimapDots do
        state.minimapDots[i]:Hide()
    end
    if state.minimapDotHost then
        state.minimapDotHost:Hide()
    end
end

local function HideWorldPin()
    if state.worldPin then
        state.worldPin:Hide()
    end
    HidePathDots()
end

local function CanvasPoint(mapID, continent, wx, wy, cw, ch)
    if not (mapID and continent and wx and wy and cw and ch and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil, nil
    end
    local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, continent, CreateVector2D(wx, wy), mapID)
    if not ok or not pos or Safe.IsSecret(pos) then
        return nil, nil
    end
    local x, y = Safe.XY(pos)
    if not (x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1) then
        return nil, nil
    end
    return x * cw, -y * ch
end

local function UpdateWorldPathDots(map, canvas, mapID, cw, ch, invScale)
    local db = DB()
    local wp = state.waypoint
    if db.gpsEnabled == false or db.gpsPathDots == false or not wp then
        for i = 1, #state.worldDots do
            state.worldDots[i]:Hide()
        end
        if state.worldDotHost then
            state.worldDotHost:Hide()
        end
        return
    end
    if not state.worldDotHost then
        local host = CreateFrame("Frame", "XiusMapsGPSWorldDots", canvas)
        host:SetAllPoints(canvas)
        state.worldDotHost = host
    end
    local host = state.worldDotHost
    if host:GetParent() ~= canvas then
        host:SetParent(canvas)
        host:SetAllPoints(canvas)
    end
    host:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 76)
    host:Show()

    local inst, px, py = PlayerWorld()
    local segs = {}
    local teleOrigin
    if type(state.steps) == "table" and #state.steps > 0 then
        local curC, curX, curY = inst, px, py
        local startIdx = state.guideIndex or 1
        for i = startIdx, #state.steps do
            local st = state.steps[i]
            if st and st.continent and st.wx and st.wy then
                if st.kind == "teleport" or st.kind == "hearth" then
                    if curC and curX and curY then
                        teleOrigin = { c = curC, wx = curX, wy = curY }
                    end
                    if curC == st.continent and curX and curY then
                        segs[#segs + 1] = { c = st.continent, ax = curX, ay = curY, bx = st.wx, by = st.wy, kind = "teleport" }
                    end
                    curC, curX, curY = st.continent, st.wx, st.wy
                else
                    local fromC = st.fromContinent or curC
                    local fromX = st.fromWx or curX
                    local fromY = st.fromWy or curY
                    if (st.kind == "fly" or st.kind == "ship" or st.kind == "zeppelin" or st.kind == "tram") and curC and curX and curY and fromC == curC then
                        local ddx, ddy = fromX - curX, fromY - curY
                        if (ddx * ddx + ddy * ddy) > 900 then
                            segs[#segs + 1] = { c = curC, ax = curX, ay = curY, bx = fromX, by = fromY, kind = "walk" }
                        end
                    end
                    if st.kind == "fly" and type(st.pathPoints) == "table" and #st.pathPoints >= 4 then
                        local pts = st.pathPoints
                        local stepN = #pts >= 24 and 4 or 2
                        local prevX, prevY = fromX, fromY
                        for p = 1, #pts - 1, stepN do
                            local nx, ny = pts[p], pts[p + 1]
                            if prevX and prevY and nx and ny then
                                segs[#segs + 1] = { c = st.continent, ax = prevX, ay = prevY, bx = nx, by = ny, kind = "fly" }
                            end
                            prevX, prevY = nx, ny
                        end
                        if prevX and prevY then
                            segs[#segs + 1] = { c = st.continent, ax = prevX, ay = prevY, bx = st.wx, by = st.wy, kind = "fly" }
                        end
                    elseif fromC == st.continent and fromX and fromY then
                        segs[#segs + 1] = { c = st.continent, ax = fromX, ay = fromY, bx = st.wx, by = st.wy, kind = st.kind }
                    end
                    curC, curX, curY = st.continent, st.wx, st.wy
                end
            end
        end
    elseif inst and px and py and wp.continent == inst then
        segs[1] = { c = inst, ax = px, ay = py, bx = wp.wx, by = wp.wy, kind = "walk" }
    end

    local spacing = 14 * invScale
    local dotSize = 5.5 * invScale
    local used = 0
    local maxDots = 96

    if teleOrigin then
        local ox, oy = CanvasPoint(mapID, teleOrigin.c, teleOrigin.wx, teleOrigin.wy, cw, ch)
        if ox and oy then
            used = used + 1
            local tdot = state.worldDots[used]
            if not tdot then
                tdot = host:CreateTexture(nil, "OVERLAY")
                tdot:SetTexture(DOT_TEX)
                state.worldDots[used] = tdot
            end
            tdot:SetSize(11 * invScale, 11 * invScale)
            tdot:SetVertexColor(0.78, 0.42, 1.0, 0.96)
            tdot:ClearAllPoints()
            tdot:SetPoint("CENTER", host, "TOPLEFT", ox, oy)
            tdot:Show()
        end
    end

    for i = 1, #segs do
        local seg = segs[i]
        local ax, ay = CanvasPoint(mapID, seg.c, seg.ax, seg.ay, cw, ch)
        local bx, by = CanvasPoint(mapID, seg.c, seg.bx, seg.by, cw, ch)
        if ax and bx then
            local dx, dy = bx - ax, by - ay
            local segLen = math_sqrt(dx * dx + dy * dy)
            local segSpace = (seg.kind == "teleport" or seg.kind == "ship" or seg.kind == "zeppelin" or seg.kind == "tram") and (spacing * 1.35) or spacing
            if segLen >= segSpace * 1.1 then
                local count = math_floor(segLen / segSpace)
                if count >= 1 then
                    for s = 1, count - 1 do
                        if used >= maxDots then
                            break
                        end
                        local frac = s / count
                        used = used + 1
                        local dot = state.worldDots[used]
                        if not dot then
                            dot = host:CreateTexture(nil, "OVERLAY")
                            dot:SetTexture(DOT_TEX)
                            state.worldDots[used] = dot
                        end
                        dot:SetSize(dotSize, dotSize)
                        if seg.kind == "teleport" then
                            dot:SetVertexColor(0.78, 0.42, 1.0, 0.90)
                        elseif seg.kind == "ship" or seg.kind == "zeppelin" or seg.kind == "tram" then
                            dot:SetVertexColor(0.32, 0.85, 1.0, 0.90)
                        elseif seg.kind == "fly" then
                            dot:SetVertexColor(1.0, 0.72, 0.14, 0.92)
                        else
                            dot:SetVertexColor(1.0, 0.88, 0.30, 0.94)
                        end
                        dot:ClearAllPoints()
                        dot:SetPoint("CENTER", host, "TOPLEFT", ax + dx * frac, ay + dy * frac)
                        dot:Show()
                    end
                end
            end
        end
        if used >= maxDots then
            break
        end
    end
    for i = used + 1, #state.worldDots do
        state.worldDots[i]:Hide()
    end
end

local function UpdateMinimapPathDots(guide, inst, px, py)
    local db = DB()
    local mm = _G.Minimap
    if db.gpsEnabled == false or db.gpsPathDots == false or not (mm and mm.IsVisible and mm:IsVisible() and guide and guide.wx and px and inst and guide.continent == inst) then
        for i = 1, #state.minimapDots do
            state.minimapDots[i]:Hide()
        end
        if state.minimapDotHost then
            state.minimapDotHost:Hide()
        end
        return
    end
    if not state.minimapDotHost then
        local host = CreateFrame("Frame", "XiusMapsGPSMinimapDots", mm)
        host:SetAllPoints(mm)
        host:SetFrameLevel((mm.GetFrameLevel and mm:GetFrameLevel() or 1) + 6)
        state.minimapDotHost = host
    end
    local host = state.minimapDotHost
    host:Show()

    local zoom = (mm.GetZoom and Safe.Number(mm:GetZoom(), 0) or 0) + 1
    local indoors = false
    if _G.GetCVar then
        local okZ, cz = pcall(_G.GetCVar, "minimapZoom")
        local okIZ, ciz = pcall(_G.GetCVar, "minimapInsideZoom")
        if okZ and okIZ and Safe.Number(cz) ~= Safe.Number(ciz) then
            indoors = (zoom - 1) == Safe.Number(ciz)
        end
    end
    local radiusYards = (indoors and MINIMAP_INDOOR[zoom] or MINIMAP_OUTDOOR[zoom]) or 133.33
    local mmW = Safe.Number(mm.GetWidth and mm:GetWidth(), 140) or 140
    local maxRadius = mmW * 0.44
    local pxPerYard = maxRadius / radiusYards

    -- World +X = North (screen +Y), +Y = West (screen -X)
    local sx = -(guide.wy - py) * pxPerYard
    local sy = (guide.wx - px) * pxPerYard
    if _G.GetCVar then
        local okR, rot = pcall(_G.GetCVar, "rotateMinimap")
        if okR and Safe.String(rot) == "1" then
            local f = PlayerFacing()
            local c, s = math.cos(f), math.sin(f)
            sx, sy = sx * c - sy * s, sx * s + sy * c
        end
    end

    local distPx = math_sqrt(sx * sx + sy * sy)
    local used = 0
    if distPx >= 14 then
        local ux, uy = sx / distPx, sy / distPx
        local clamped = distPx > maxRadius and maxRadius or distPx
        local stepPx = 10
        local d = 12
        while d <= clamped - 4 and used < 11 do
            used = used + 1
            local dot = state.minimapDots[used]
            if not dot then
                dot = host:CreateTexture(nil, "OVERLAY")
                dot:SetTexture(DOT_TEX)
                state.minimapDots[used] = dot
            end
            dot:SetSize(6, 6)
            dot:SetVertexColor(1, 0.86, 0.28, 0.9)
            dot:ClearAllPoints()
            dot:SetPoint("CENTER", host, "CENTER", ux * d, uy * d)
            dot:Show()
            d = d + stepPx
        end
        if distPx <= maxRadius then
            used = used + 1
            local endDot = state.minimapDots[used]
            if not endDot then
                endDot = host:CreateTexture(nil, "OVERLAY")
                endDot:SetTexture(DOT_TEX)
                state.minimapDots[used] = endDot
            end
            endDot:SetSize(9, 9)
            endDot:SetVertexColor(1, 0.95, 0.45, 1)
            endDot:ClearAllPoints()
            endDot:SetPoint("CENTER", host, "CENTER", sx, sy)
            endDot:Show()
        end
    end
    for i = used + 1, #state.minimapDots do
        state.minimapDots[i]:Hide()
    end
end

local function UpdateWorldPin()
    local db = DB()
    local wp = state.waypoint
    local map = _G.WorldMapFrame
    if db.gpsEnabled == false or not (wp and map and map.IsShown and map:IsShown() and map.GetCanvas and wp.continent and wp.wx and wp.wy) then
        if state.worldPin then
            state.worldPin:Hide()
        end
        for i = 1, #state.worldDots do
            state.worldDots[i]:Hide()
        end
        if state.worldDotHost then
            state.worldDotHost:Hide()
        end
        return
    end
    local canvas = map:GetCanvas()
    if not canvas then
        if state.worldPin then
            state.worldPin:Hide()
        end
        return
    end
    if not state.worldPin then
        local pin = CreateFrame("Frame", "XiusMapsGPSWorldPin", canvas)
        pin:SetSize(16, 16)
        local ring = pin:CreateTexture(nil, "OVERLAY")
        ring:SetAllPoints()
        ring:SetTexture(DOT_TEX)
        ring:SetVertexColor(1, 0.82, 0.18, 0.95)
        pin.ring = ring
        local core = pin:CreateTexture(nil, "OVERLAY", nil, 1)
        core:SetSize(8, 8)
        core:SetPoint("CENTER")
        core:SetTexture(DOT_TEX)
        core:SetVertexColor(1, 0.98, 0.72, 1)
        pin.core = core
        state.worldPin = pin
    end
    local pin = state.worldPin
    if pin:GetParent() ~= canvas then
        pin:SetParent(canvas)
    end
    pin:SetFrameLevel((canvas.GetFrameLevel and canvas:GetFrameLevel() or 1) + 80)
    local mapID = Safe.Number(map:GetMapID())
    local cw = Safe.Number(canvas:GetWidth())
    local ch = Safe.Number(canvas:GetHeight())
    local zoomScale = Safe.Number(map.GetCanvasScale and map:GetCanvasScale(), nil)
        or Safe.Number(map.ScrollContainer and map.ScrollContainer.GetCanvasScale and map.ScrollContainer:GetCanvasScale(), nil)
        or Safe.Number(canvas.GetScale and canvas:GetScale(), 1)
        or 1
    if zoomScale < 0.25 then
        zoomScale = 1
    end
    local invScale = 1 / zoomScale
    if invScale < 0.08 then
        invScale = 0.08
    elseif invScale > 1.25 then
        invScale = 1.25
    end
    if not wp then
        pin:Hide()
        return
    end
    UpdateWorldPathDots(map, canvas, mapID, cw, ch, invScale)
    if C_Map and C_Map.HasUserWaypoint and C_Map.HasUserWaypoint() and (wp.title == "Map pin" or not wp.title) then
        pin:Hide()
        return
    end
    local px, py = CanvasPoint(mapID, wp.continent, wp.wx, wp.wy, cw, ch)
    if not (px and py) then
        pin:Hide()
        return
    end
    pin:SetScale(1)
    pin:SetSize(12 * invScale, 12 * invScale)
    if pin.core then
        pin.core:SetSize(6 * invScale, 6 * invScale)
    end
    pin:ClearAllPoints()
    pin:SetPoint("CENTER", canvas, "TOPLEFT", px, py)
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
    guide.detail = step.detail or step.text
    if step.kind == "hearth" or step.kind == "teleport" then
        guide.text = step.text or "Use Hearthstone"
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
        state.guideIndex = 1
        state.totalETA = 0
        return
    end
    local inst, px, py = PlayerWorld()
    local hearthReady = HearthReady()
    local taxiOpen = TaxiWindowOpen()
    local curSpeed = PlayerGroundSpeed()
    local drifted = false
    if not state.steps or routeFromCont ~= inst then
        drifted = true
    elseif routeFromX and px then
        local dx, dy = px - routeFromX, py - routeFromY
        drifted = (dx * dx + dy * dy) > 62500 -- > 250 yd since last route build
    end
    if state.routeDirty or drifted or routeHearthReady ~= hearthReady or routeTaxiOpen ~= taxiOpen or (routeSpeed and math.abs(routeSpeed - curSpeed) >= 2.5) then
        state.routeDirty = false
        routeFromX, routeFromY, routeFromCont = px, py, inst
        routeHearthReady = hearthReady
        routeTaxiOpen = taxiOpen
        routeSpeed = curSpeed
        local steps = BuildRoute(wp)
        state.steps = steps
    end
    local player = { continent = inst, wx = px, wy = py }
    state.guide = nil
    state.guideIndex = 1
    if state.steps then
        for i = 1, #state.steps do
            local step = state.steps[i]
            if step.kind == "hearth" or step.kind == "teleport" then
                local yards = Dist(player, step)
                if not yards or yards > 80 then
                    state.guide = GuideFromStep(step, player)
                    state.guideIndex = i
                    break
                end
            else
                local target = step
                local ride = step.kind == "fly" or step.kind == "ship" or step.kind == "zeppelin" or step.kind == "tram"
                if ride and step.fromWx then
                    local arriveYards = Dist(player, step)
                    if arriveYards and arriveYards <= ARRIVE_STEP then
                        target = nil
                    end
                else
                    local yards = Dist(player, step)
                    local close = (step.stop == "road" and ARRIVE_ROAD) or (step.stop and ARRIVE_STEP) or 22
                    if yards and yards <= close then
                        target = nil
                    end
                end
                if target then
                    state.guide = GuideFromStep(step, player)
                    state.guideIndex = i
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
        state.guideIndex = state.steps and (#state.steps + 1) or 1
    end
    -- Compute live total ETA across remaining steps
    local eta = 0
    local gYards = Dist(player, state.guide)
    if state.guide.kind == "teleport" or state.guide.kind == "hearth" then
        eta = TELEPORT_CAST
    elseif gYards then
        local spd = (state.guide.kind == "fly") and FLY_SPEED or curSpeed
        eta = gYards / (spd > 1 and spd or RUN_SPEED)
    end
    if state.steps then
        for i = (state.guideIndex or 1) + 1, #state.steps do
            eta = eta + (Safe.Number(state.steps[i].cost, 0) or 0)
        end
    end
    state.totalETA = eta
end

function GPS.Clear()
    state.waypoint = nil
    state.steps = nil
    state.guide = nil
    if state.ticker then
        state.ticker:Hide()
    end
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
    state.routeDirty = true
    routeHearthReady = nil
    routeTaxiOpen = nil
    routeSpeed = nil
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
    if not guide or not guide.wx or not guide.wy or not px or not py or (guide.continent and inst and guide.continent ~= inst) then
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
    UpdateMinimapPathDots(guide, inst, px, py)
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
    if state.popup then
        state.popup:Hide()
    end
    if db.gpsArrow ~= false then
        local card = EnsureArrow()
        card:SetScale(scale)
        card:Show()
        if rot and card.tex.SetRotation and not onTaxi then
            card.tex:SetRotation(rot)
        end
        if yards and yards <= 60 then
            card.tex:SetVertexColor(0.45, 1, 0.55, 1)
        else
            card.tex:SetVertexColor(1, 1, 1, 1)
        end

        local flying = guide and (guide.kind == "fly" or guide.text == "Flight Master")
        if card.icon then
            card.icon:SetShown(flying and true or false)
        end
        local heading = (guide and guide.text) or wp.title or "Destination"
        local detail = (guide and guide.detail) or (wp.title or "Map pin")
        if detail == "Map pin" and wp.mapID and C_Map and C_Map.GetMapInfo then
            local okM, info = pcall(C_Map.GetMapInfo, wp.mapID)
            local zName = okM and type(info) == "table" and not Safe.IsSecret(info) and Safe.String(info.name) or nil
            if zName and zName ~= "" then
                detail = zName
                if heading == "Walk to Map pin" then
                    heading = "Head to " .. zName
                end
            end
        end
        if card.title then
            card.title:ClearAllPoints()
            card.title:SetPoint("TOPLEFT", card, "TOPLEFT", flying and 80 or 62, -9)
            card.title:SetPoint("TOPRIGHT", card, "TOPRIGHT", -22, -9)
            card.title:SetText(heading)
        end
        if card.detail then
            card.detail:SetText(detail)
        end
        if card.dist then
            local totalText = FormatETA(state.totalETA)
            if onTaxi then
                card.dist:SetText(totalText ~= "" and ("In flight  -  ETA ~" .. totalText) or "In flight")
            elseif guide and (guide.kind == "teleport" or guide.kind == "hearth") then
                card.dist:SetText(totalText ~= "" and ("Teleport  -  ETA ~" .. totalText) or "Cast teleport")
            elseif yards then
                if totalText ~= "" then
                    card.dist:SetText(string_format("%d yd  -  ETA ~%s", math_floor(yards + 0.5), totalText))
                else
                    card.dist:SetText(string_format("%d yd", math_floor(yards + 0.5)))
                end
            else
                card.dist:SetText(totalText ~= "" and ("ETA ~" .. totalText) or "")
            end
        end
    elseif state.arrow then
        state.arrow:Hide()
    end
end

function GPS.Start()
    if not state.evFrame then
        local ef = CreateFrame("Frame")
        local evs = { "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "SPELL_UPDATE_COOLDOWN", "TAXIMAP_OPENED", "TAXIMAP_CLOSED" }
        for i = 1, #evs do
            pcall(ef.RegisterEvent, ef, evs[i])
        end
        if ef.RegisterUnitEvent then
            pcall(ef.RegisterUnitEvent, ef, "UNIT_AURA", "player")
        end
        ef:SetScript("OnEvent", function()
            if state.waypoint then
                state.routeDirty = true
            end
        end)
        state.evFrame = ef
    end
    if state.ticker then
        if state.waypoint then
            state.ticker:Show()
        end
        return
    end
    local f = CreateFrame("Frame")
    f.acc = 0
    f:SetScript("OnUpdate", function(self, elapsed)
        if not state.waypoint then
            self:Hide()
            return
        end
        self.acc = self.acc + (Safe.Number(elapsed, 0.05) or 0.05)
        if self.acc < 0.08 then
            return
        end
        self.acc = 0
        GPS.Update()
    end)
    if not state.waypoint then
        f:Hide()
    end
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
end
