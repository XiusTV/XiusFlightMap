--[[
    Xius Maps — Core Namespace, Defaults, Secret-Safe Helpers, Theme & Slash Commands
    Unifies Performance-Mode World Map, Dungeon Maps & Routing, and Flight Master Map.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local math_huge = math.huge
local string_lower = string.lower

ns.name = addonName

ns.Safe = {}
ns.Data = {}
ns.Theme = {}
ns.State = {}
ns.UI = {}
ns.WorldMap = {}
ns.Dungeon = {}
ns.Flight = {}
ns.Options = {}

local Safe = ns.Safe
local Data = ns.Data
local Theme = ns.Theme

Data.DEFAULTS = {
    world = {
        enabled = true,
        showFlights = true,
        showTransit = true,
        showTransitPaths = false,
        showPortals = true,
        showTowns = true,
        showCaves = true,
        revealFog = true,
        shopGroup = "typezone",
        trainerGroup = "typezone",
        showServices = true,
    },
    dungeon = {
        enabled = true,
        showBosses = true,
        showRoutes = true,
        scale = 1.0,
        pos = nil,
    },
    flight = {
        enabled = true,
        theme = "warm",
        viewMode = "continent",
        showLabels = true,
        showRoutes = true,
        showTransit = true,
        showQuests = true,
        showDungeons = true,
        showUnknownNodes = true,
        showFlightTimer = true,
        centerOnCurrent = false,
        width = 475,
        height = 790,
        pos = nil,
        flightTimes = {},
        flightTimerPos = nil,
        activeFlight = nil,
        seaStyle = "painted",
        showSeaDecor = false,
        showPlayerArrow = true,
        playerArrowScale = 1.0,
        showCoords = true,
        followPlayer = false,
        followOnClick = true,
        openOnPlayer = false,
        showPlaceNames = true,
        showZoom = true,
        zoomStep = 1.25,
        combatOpacity = 1.0,
        showGuidePanel = false,
        guideTab = "quests",
        questsThisZoneOnly = false,
        showBosses = true,
        showGathering = true,
        showNPCs = false,
        showInteriors = true,
        showGroup = true,
        showOtherFaction = false,
        gpsEnabled = true,
        gpsArrow = true,
        gpsArrowScale = 1.0,
        gpsPopup = true,
        gpsPopupScale = 0.85,
        gpsAutoClear = true,
        gpsArriveYards = 12,
        gpsRouteLine = true,
        gpsPathDots = true,
        gpsLockArrow = false,
        gpsLockPopup = false,
        services = {},
        gathering = {},
        trainerOpen = {},
        gpsArrowPos = nil,
        gpsPopupPos = nil,
        gpsWaypoint = nil,
    },
}

local function CopyDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then
                dst[k] = {}
            end
            CopyDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
end

function ns.InitDB()
    if type(_G.XiusMapsDB) ~= "table" then
        _G.XiusMapsDB = {}
    end
    CopyDefaults(_G.XiusMapsDB, Data.DEFAULTS)
    local world = _G.XiusMapsDB.world
    if type(world) == "table" and not world._serviceGroupV2 then
        world._serviceGroupV2 = true
        if world.shopGroup == nil or world.shopGroup == "zone" then
            world.shopGroup = "typezone"
        end
        if world.trainerGroup == nil or world.trainerGroup == "type" then
            world.trainerGroup = "typezone"
        end
    end
    if type(_G.XiusMapsDB.flight.flightTimes) ~= "table" then
        _G.XiusMapsDB.flight.flightTimes = {}
    end
    local flight = _G.XiusMapsDB.flight
    if type(flight) == "table" and not flight._flightServicesOffV1 then
        flight._flightServicesOffV1 = true
        flight.showNPCs = false
    end
    if type(flight.services) ~= "table" then
        flight.services = {}
    end
    if type(flight.gathering) ~= "table" then
        flight.gathering = {}
    end
    if type(flight.trainerOpen) ~= "table" then
        flight.trainerOpen = {}
    end
    local arrowScale = tonumber(flight.playerArrowScale) or 1
    if arrowScale < 1 then arrowScale = 1 end
    if arrowScale > 3 then arrowScale = 3 end
    flight.playerArrowScale = arrowScale
    local gpsScale = tonumber(flight.gpsArrowScale) or 1
    if gpsScale < 0.6 then gpsScale = 0.6 end
    if gpsScale > 2 then gpsScale = 2 end
    flight.gpsArrowScale = gpsScale
    local popupScale = tonumber(flight.gpsPopupScale) or 0.85
    if popupScale < 0.7 then popupScale = 0.7 end
    if popupScale > 1.6 then popupScale = 1.6 end
    flight.gpsPopupScale = popupScale
    local arrive = tonumber(flight.gpsArriveYards) or 12
    if arrive < 6 then arrive = 6 end
    if arrive > 40 then arrive = 40 end
    flight.gpsArriveYards = arrive
    local combat = tonumber(flight.combatOpacity) or 1
    if combat < 0.3 then combat = 0.3 end
    if combat > 1 then combat = 1 end
    flight.combatOpacity = combat
    local zoomStep = tonumber(flight.zoomStep) or 1.25
    if zoomStep < 1.1 then zoomStep = 1.1 end
    if zoomStep > 1.6 then zoomStep = 1.6 end
    flight.zoomStep = zoomStep
    -- The painted dark sea is the map look. Parchment stays available, but it
    -- is no longer forced on over the earlier detailed ocean.
    if not flight._paintedSeaRestoreV1 then
        flight.seaStyle = "painted"
        flight.showSeaDecor = false
        flight._paintedSeaRestoreV1 = true
    end
    if flight.seaStyle ~= "parchment" then
        flight.seaStyle = "painted"
    end
    -- Flight map keeps quest markers on the map and does not open a quest list.
    flight.showGuidePanel = false
    -- Quest markers stay on the flight map. Turn them on once after the
    -- earlier change that hid every quest marker on this map.
    if not flight._mapQuestIconsV1 then
        flight.showQuests = true
        flight._mapQuestIconsV1 = true
    end
    -- Shop and trainer icons belong on the world map. Hide them on the flight
    -- map unless the player turns them back on.
    if not flight._flightNPCPinsOffV1 then
        flight.showNPCs = false
        flight._flightNPCPinsOffV1 = true
    end
    ns.db = _G.XiusMapsDB
    ns.flightDB = flight
    return ns.db
end

function ns.GetDB()
    return ns.db or ns.InitDB()
end

---------------------------------------------------------------------------
-- Secret-Value Guards
---------------------------------------------------------------------------

local _secretSvc
local function SecretSvc()
    if _secretSvc == nil then
        local core = _G.XiusCore or _G.XiusUI
        _secretSvc = (type(core) == "table" and type(core.UseService) == "function" and core:UseService("SecretValue")) or false
    end
    return _secretSvc or nil
end

---@secret-guard v is-secret
function Safe.IsSecret(v)
    local svc = SecretSvc()
    if svc then
        if type(v) == "table" and svc.IsSecretTable then
            return svc:IsSecretTable(v)
        end
        return svc:IsSecret(v)
    end
    if type(issecretvalue) == "function" then
        local ok, sec = pcall(issecretvalue, v)
        if ok and sec then
            return true
        end
    end
    if type(issecrettable) == "function" then
        local ok, sec = pcall(issecrettable, v)
        if ok and sec then
            return true
        end
    end
    if type(canaccessvalue) == "function" then
        local ok, can = pcall(canaccessvalue, v)
        if ok and not can then
            return true
        end
    end
    return false
end

function Safe.Flag(v)
    if v == nil or Safe.IsSecret(v) then
        return false
    end
    local ok, flagged = pcall(function()
        return v and true or false
    end)
    return ok and flagged or false
end

function Safe.XY(pos)
    if pos == nil or Safe.IsSecret(pos) then
        return nil, nil
    end
    local okGet, getter = pcall(function()
        return pos.GetXY
    end)
    if not okGet or type(getter) ~= "function" then
        return nil, nil
    end
    local ok, x, y = pcall(getter, pos)
    if not ok then
        return nil, nil
    end
    return Safe.Number(x), Safe.Number(y)
end

function Safe.Number(v, fallback)
    local svc = SecretSvc()
    if svc then
        return svc:ReadableNumber(v, fallback)
    end
    if Safe.IsSecret(v) then
        return fallback
    end
    local n = tonumber(v)
    if type(n) == "number" and n == n and n > -math_huge and n < math_huge then
        return n
    end
    return fallback
end

function Safe.String(v, fallback)
    local svc = SecretSvc()
    if svc and svc.SafeString then
        return svc:SafeString(v, fallback)
    end
    if Safe.IsSecret(v) or type(v) ~= "string" then
        return fallback
    end
    return v
end

function Safe.Width(frame, fallback)
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" and type(core.SafeFrameSize) == "function" then
        local w = core:SafeFrameSize(frame, fallback, fallback)
        return w
    end
    if type(frame) ~= "table" or type(frame.GetWidth) ~= "function" then
        return fallback
    end
    local ok, w = pcall(frame.GetWidth, frame)
    return ok and Safe.Number(w, fallback) or fallback
end

function Safe.Height(frame, fallback)
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" and type(core.SafeFrameSize) == "function" then
        local _, h = core:SafeFrameSize(frame, fallback, fallback)
        return h
    end
    if type(frame) ~= "table" or type(frame.GetHeight) ~= "function" then
        return fallback
    end
    local ok, h = pcall(frame.GetHeight, frame)
    return ok and Safe.Number(h, fallback) or fallback
end

function Safe.Cursor()
    if type(GetCursorPosition) ~= "function" then
        return nil, nil
    end
    local ok, x, y = pcall(GetCursorPosition)
    if not ok then
        return nil, nil
    end
    return Safe.Number(x), Safe.Number(y)
end

---------------------------------------------------------------------------
-- Shared Map Geometry, Asset Paths & Continent Bounds
---------------------------------------------------------------------------

Data.TILE_SIZE = 512
Data.TEX_ROOT = "Interface\\AddOns\\XiusMaps\\Textures\\"
Data.TILE_ROOT = Data.TEX_ROOT .. "Tiles\\"
Data.ICON_ROOT = Data.TEX_ROOT .. "Icons\\"
Data.OCEAN_ROOT = Data.TEX_ROOT .. "Ocean\\"
Data.SEA_ROOT = Data.TEX_ROOT .. "Sea\\"
Data.MASK_ROOT = Data.TEX_ROOT .. "Masks\\"
Data.DUNGEON_ART_ROOT = Data.TEX_ROOT .. "Dungeons\\"
Data.WHITE = "Interface\\Buttons\\WHITE8X8"

Data.OVERLAY_ICON_SCALE = 1.2

function Data.ScaleOverlayIcon(px)
    local n = tonumber(px) or 0
    return math_floor(n * Data.OVERLAY_ICON_SCALE + 0.5)
end

Data.WORLD = {
    size = { 12288, 8192 },
    maps = {
        [0] = { ku = 0.275, kv = 0.2749, au = 8964.303, av = 2720.5567 },
        [1] = { ku = 0.2738, kv = 0.2738, au = 2388.663, av = 4059.4369 },
    },
}

Data.CONTINENTS = {
    [1415] = {
        id = 1415,
        name = "Eastern Kingdoms",
        map = 0,
        layer = "EK",
        u0 = -16000.0,
        v0 = -7466.6001,
        u1 = 19199.9004,
        v1 = 16000.0,
        focusU0 = -5650.0,
        focusV0 = -8100.0,
        focusU1 = 10460.0,
        focusV1 = 16700.0,
        azerothRect = { minX = 0.555, maxX = 0.960, minY = 0.070, maxY = 0.915 },
    },
    [1414] = {
        id = 1414,
        name = "Kalimdor",
        map = 1,
        layer = "KA",
        u0 = -17066.5996,
        v0 = -12799.9004,
        u1 = 19733.2109,
        v1 = 11733.2998,
        focusU0 = -7650.0,
        focusV0 = -13400.0,
        focusU1 = 10550.0,
        focusV1 = 12400.0,
        azerothRect = { minX = 0.030, maxX = 0.455, minY = 0.080, maxY = 0.925 },
    },
    [1945] = {
        id = 1945,
        name = "Outland",
        map = 530,
        u0 = -10000.0,
        v0 = -10000.0,
        u1 = 10000.0,
        v1 = 10000.0,
        notOnAzeroth = true,
    },
}

Data.LAYERS = {
    EK = {
        kind = "continent",
        map = 0,
        u0 = -4949.9998,
        v0 = -7466.6001,
        u1 = 9762.0215,
        v1 = 16000.0,
        levels = { { 7356, 11733 }, { 3678, 5867 }, { 1839, 2934 }, { 920, 1467 }, { 460, 734 }, { 230, 367 } },
        first = 2,
    },
    KA = {
        kind = "continent",
        map = 1,
        u0 = -6941.6665,
        v0 = -12799.9004,
        u1 = 9847.916,
        v1 = 11733.2998,
        levels = { { 8395, 12267 }, { 4198, 6134 }, { 2099, 3067 }, { 1050, 1534 }, { 525, 767 }, { 263, 384 } },
        first = 2,
    },
}

local rectCache = {}
local azerothRectCache = {}
local WORLD_UI_MAP = 947

function Data.GetContinentRect(uiMapID)
    local base = Data.CONTINENTS[uiMapID]
    if not base then
        return nil
    end
    if rectCache[uiMapID] then
        return rectCache[uiMapID]
    end
    local rect = {
        id = base.id,
        name = base.name,
        map = base.map,
        layer = base.layer,
        u0 = base.u0,
        v0 = base.v0,
        u1 = base.u1,
        v1 = base.v1,
        focusU0 = base.focusU0,
        focusV0 = base.focusV0,
        focusU1 = base.focusU1,
        focusV1 = base.focusV1,
    }
    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok0, c0, p0 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(0, 0))
        local ok1, c1, p1 = pcall(C_Map.GetWorldPosFromMapPos, uiMapID, CreateVector2D(1, 1))
        if ok0 and ok1 and not Safe.IsSecret(c0) and not Safe.IsSecret(p0) and not Safe.IsSecret(p1)
            and c0 == base.map and p0 and p1 then
            local x0, y0 = Safe.XY(p0)
            local x1, y1 = Safe.XY(p1)
            if x0 and y0 and x1 and y1 and (-y1 > -y0) and (-x1 > -x0) then
                rect.u0, rect.v0 = -y0, -x0
                rect.u1, rect.v1 = -y1, -x1
            end
        end
    end
    rectCache[uiMapID] = rect
    return rect
end

function Data.GetPaintedAzerothRect(uiMapID)
    local base = Data.CONTINENTS[uiMapID]
    if not (base and base.azerothRect) then
        return nil
    end
    local a = base.azerothRect
    return { minX = a.minX, maxX = a.maxX, minY = a.minY, maxY = a.maxY }
end

function Data.GetAzerothRect(uiMapID)
    local base = Data.CONTINENTS[uiMapID]
    if not base then
        return nil
    end
    if azerothRectCache[uiMapID] then
        return azerothRectCache[uiMapID]
    end
    local painted = Data.GetPaintedAzerothRect(uiMapID)
    local rect
    if C_Map and C_Map.GetMapRectOnMap then
        local ok, l, r, t, b = pcall(C_Map.GetMapRectOnMap, uiMapID, WORLD_UI_MAP)
        if ok then
            l, r, t, b = Safe.Number(l), Safe.Number(r), Safe.Number(t), Safe.Number(b)
            if l and r and t and b and r > l and b > t then
                local span = r - l
                if span <= 0.55 then
                    rect = { minX = l, maxX = r, minY = t, maxY = b }
                end
            end
        end
    end
    if not rect then
        rect = painted
    end
    azerothRectCache[uiMapID] = rect
    return rect
end

---------------------------------------------------------------------------
-- Visual Theme (Warm Bronze / Default UI & Black Modes)
---------------------------------------------------------------------------

local PALETTES = {
    warm = {
        look = "warm",
        top = { 0.16, 0.11, 0.06, 1 },
        bot = { 0.09, 0.06, 0.035, 1 },
        backing = { 0.04, 0.03, 0.02, 0.94 },
        foot = { 0.07, 0.05, 0.03, 1 },
        line = { 0.62, 0.48, 0.24, 0.65 },
        footLine = { 0.62, 0.48, 0.24, 0.45 },
        card = { 0.184, 0.141, 0.078, 0.94 },
        sunk = { 0.047, 0.035, 0.024, 0.94 },
        edge = { 0.490, 0.373, 0.180, 0.95 },
        edgeHi = { 0.847, 0.690, 0.384, 1 },
        ink = { 0.945, 0.902, 0.812, 1 },
        dim = { 0.706, 0.647, 0.529, 1 },
        mute = { 0.553, 0.502, 0.412, 1 },
        gold = { 1.0, 0.827, 0.420, 1 },
        goldHex = "|cffFFD36B",
        blue = { 0.561, 0.878, 1.0, 1 },
        ok = { 0.373, 0.827, 0.435, 1 },
        warn = { 1.0, 0.800, 0.200, 1 },
        bad = { 1.0, 0.435, 0.373, 1 },
        btn = { 0.15, 0.10, 0.055, 0.95 },
        btnHover = { 0.25, 0.17, 0.09, 1 },
        btnActive = { 0.34, 0.22, 0.10, 1 },
    },
    black = {
        look = "black",
        top = { 0.05, 0.05, 0.05, 1 },
        bot = { 0.02, 0.02, 0.02, 1 },
        backing = { 0.0, 0.0, 0.0, 0.95 },
        foot = { 0.03, 0.03, 0.03, 1 },
        line = { 0.25, 0.25, 0.25, 0.65 },
        footLine = { 0.25, 0.25, 0.25, 0.45 },
        card = { 0.102, 0.102, 0.102, 0.94 },
        sunk = { 0.020, 0.020, 0.020, 0.94 },
        edge = { 0.23, 0.23, 0.23, 0.95 },
        edgeHi = { 0.62, 0.62, 0.62, 1 },
        ink = { 0.93, 0.93, 0.93, 1 },
        dim = { 0.68, 0.68, 0.68, 1 },
        mute = { 0.48, 0.48, 0.48, 1 },
        gold = { 0.95, 0.80, 0.38, 1 },
        goldHex = "|cffF2CC61",
        blue = { 0.561, 0.878, 1.0, 1 },
        ok = { 0.373, 0.827, 0.435, 1 },
        warn = { 1.0, 0.800, 0.200, 1 },
        bad = { 1.0, 0.435, 0.373, 1 },
        btn = { 0.08, 0.08, 0.08, 0.95 },
        btnHover = { 0.16, 0.16, 0.16, 1 },
        btnActive = { 0.24, 0.24, 0.24, 1 },
    },
}

function Theme.ResolveLook()
    local fdb = ns.flightDB
    local pref = fdb and fdb.theme or "warm"
    if pref == "black" then
        return "black"
    end
    return "warm"
end

function Theme.GetPalette()
    return PALETTES[Theme.ResolveLook()] or PALETTES.warm
end

function Theme.ApplyGradient(tex, orient, a, b)
    tex:SetTexture(Data.WHITE)
    local from, to = a, b
    if CreateColor and tex.SetGradient and pcall(
        tex.SetGradient, tex, orient,
        CreateColor(from[1], from[2], from[3], from[4] or 1),
        CreateColor(to[1], to[2], to[3], to[4] or 1)
    ) then
        return
    end
    if tex.SetGradientAlpha and pcall(
        tex.SetGradientAlpha, tex, orient,
        from[1], from[2], from[3], from[4] or 1,
        to[1], to[2], to[3], to[4] or 1
    ) then
        return
    end
    tex:SetVertexColor((a[1] + b[1]) / 2, (a[2] + b[2]) / 2, (a[3] + b[3]) / 2, ((a[4] or 1) + (b[4] or 1)) / 2)
end

local BLIZZARD_ICONS = {
    cross = { tex = "Interface\\Buttons\\UI-StopButton", tc = { 0, 1, 0, 1 } },
    reset = { tex = "Interface\\Buttons\\UI-RefreshButton", tc = { 0, 1, 0, 1 } },
    search = { tex = "Interface\\Common\\UI-Searchbox-Icon", tc = { 0, 1, 0, 1 } },
    spot = { tex = "Interface\\Minimap\\Tracking\\FlightMaster", tc = { 0.08, 0.92, 0.08, 0.92 } },
    ring = { tex = "Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", tc = { 0, 1, 0, 1 } },
    dot = { tex = "Interface\\Buttons\\UI-RadioButton", tc = { 0.25, 0.5, 0, 1 } },
}

function Theme.SetSign(tex, name, color)
    local icon = BLIZZARD_ICONS[name]
    if not icon then
        return false
    end
    tex:SetTexture(icon.tex)
    local tc = icon.tc
    tex:SetTexCoord(tc[1], tc[2], tc[3], tc[4])
    if color then
        tex:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    end
    return true
end

function Theme.FormatCoin(copper)
    copper = Safe.Number(copper, 0) or 0
    if copper <= 0 then
        return "Free"
    end
    local g = math_floor(copper / 10000)
    local s = math_floor((copper % 10000) / 100)
    local c = copper % 100
    local out = ""
    if g > 0 then
        out = out .. g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:0:0|t "
    end
    if s > 0 or g > 0 then
        out = out .. s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:0:0|t "
    end
    out = out .. c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:0:0|t"
    return out
end

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cffFFD100[Xius Maps]|r " .. tostring(msg))
    end
end

function ns.ApplyWorldSettings()
    if ns.WorldMap and ns.WorldMap.ClearFogCache then
        ns.WorldMap.ClearFogCache()
    end
    if ns.WorldMap and ns.WorldMap.Refresh then
        ns.WorldMap.Refresh()
    end
    if ns.WorldMap and ns.WorldMap.RefreshQuestPane then
        ns.WorldMap.RefreshQuestPane()
    end
end

function ns.ApplyDungeonSettings()
    if ns.Dungeon and ns.Dungeon.Refresh then
        ns.Dungeon.Refresh()
    end
end

function ns.ApplyFlightSettings()
    if ns.Flight and ns.Flight.ApplySettings then
        ns.Flight.ApplySettings()
    end
    if ns.GPS and ns.GPS.Update then
        ns.GPS.Update()
    end
end

---------------------------------------------------------------------------
-- Initialization & Unified Slash Commands
---------------------------------------------------------------------------

local initFrame = CreateFrame("Frame")
initFrame:RegisterEvent("ADDON_LOADED")
initFrame:RegisterEvent("PLAYER_LOGIN")
initFrame:SetScript("OnEvent", function(self, event, loadedName)
    if event == "ADDON_LOADED" then
        if loadedName ~= addonName then
            return
        end
        self:UnregisterEvent("ADDON_LOADED")
        ns.InitDB()
        if ns.FlightTimes and ns.FlightTimes.Init then
            ns.FlightTimes.Init()
        end
        if ns.Options and ns.Options.Setup then
            ns.Options.Setup()
        end
        return
    end
    if event == "PLAYER_LOGIN" then
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

SLASH_XIUSMAPS1 = "/xmaps"
SlashCmdList.XIUSMAPS = function(msg)
    local arg = string_lower((msg or ""):match("^%s*(.-)%s*$") or "")
    if arg == "dungeon" or arg == "dungeons" or arg == "d" then
        if ns.Dungeon and ns.Dungeon.Toggle then
            ns.Dungeon.Toggle()
        end
    elseif arg == "flight" or arg == "f" then
        if ns.Flight and ns.Flight.HandleSlash then
            ns.Flight.HandleSlash("")
        end
    elseif arg == "reset" then
        if ns.Dungeon and ns.Dungeon.ResetPosition then
            ns.Dungeon.ResetPosition()
        end
        if ns.Flight and ns.Flight.HandleSlash then
            ns.Flight.HandleSlash("reset")
        end
        ns.Print("Window positions reset.")
    elseif arg == "world" or arg == "w" then
        if _G.ToggleWorldMap then
            pcall(_G.ToggleWorldMap)
        end
    elseif arg == "search" or arg == "find" or arg == "s" then
        if ns.WorldMap and ns.WorldMap.ToggleSearch then
            ns.WorldMap.ToggleSearch()
        end
    else
        if ns.Options and ns.Options.Open then
            ns.Options.Open()
        else
            ns.Print("Commands: /xmaps [dungeon|flight|world|reset], /xdmap, /xfm")
        end
    end
end

SLASH_XIUSMAPSDUNGEON1 = "/xdmap"
SLASH_XIUSMAPSDUNGEON2 = "/xdungeons"
SlashCmdList.XIUSMAPSDUNGEON = function(msg)
    if ns.Dungeon and ns.Dungeon.Toggle then
        ns.Dungeon.Toggle(msg)
    end
end
