--[[
    Xius Maps — Flight — Core Window, Smooth Zoom/Pan, Pins, Routes & Taxi Hook
    Warm bronze & black chrome, clipped vignette viewport, smooth cursor zoom,
    search bar, continent/world view switch, and multi-hop taxi route preview.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_min = math.min
local math_max = math.max
local math_abs = math.abs
local math_floor = math.floor
local math_sqrt = math.sqrt
local math_atan2 = math.atan2
local math_exp = math.exp
local string_lower = string.lower
local string_find = string.find
local string_format = string.format
local table_remove = table.remove
local table_concat = table.concat
local table_insert = table.insert
local GetTime = GetTime
local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip

local Safe = ns.Safe
local Data = ns.Data
local Theme = ns.Theme
local Tiles = ns.TileEngine
local Transit = ns.Transit
local Quests = ns.Quests
local SeaDecor = ns.SeaDecor
local Overlays = ns.Overlays
local Guide = ns.Guide
local GPS = ns.GPS
local Services = ns.Services
local FlightTimes = ns.FlightTimes
local RouteCurves = ns.RouteCurves
local UI = ns.UI
local State = ns.State

local CONST = {
    TITLE_H = 36,
    FOOT_H = 22,
    EDGE_VIGNETTE = 28,
    EDGE_ALPHA = 0.24,
    MIN_W = 440,
    MIN_H = 560,
    MAX_W = 1600,
    MAX_H = 1100,
    WORLD_W = 900,
    WORLD_H = 600,
    -- Continent default width/height with clean blue ocean border around the landmass.
    CONT_W = 540,
    CONT_H = 760,
    CONT_MIN_ASPECT = 0.55,
    CONT_MAX_ASPECT = 0.85,
    ZOOM_STEP = 1.25,
    ZOOM_MAX_MULT = 12.0,
    GLIDE_SPEED = 14.0,
    DRAG_THRESHOLD_SQ = 25,
    RESIZE_LIGHT_DT = 0.05,
}

State.taxiOpen = false
State.takingOff = false
State.previewMode = false
State.viewMode = "continent"
State.continentID = 1415
State.nodes = {}
State.bySlot = {}
State.hoveredSlot = nil
State.searchQuery = ""
State.savedTaxiFrame = nil
State.hookedFrames = {}
State.closingFromEvent = false
State.lastTaxiMapID = nil
State.cTaxiCount = 0

State.cam = {
    panX = 0,
    panY = 0,
    scale = 1,
    targetPanX = 0,
    targetPanY = 0,
    targetScale = 1,
    minZoom = 0.5,
    maxZoom = 8.0,
    settled = true,
    dragging = false,
    dragMoved = false,
    lastClickAt = 0,
}

local SAMPLE_NODES = {
    [1415] = {
        { slot = 1, name = "Stormwind, Elwynn", x = 0.436, y = 0.660, kind = "CURRENT", cost = 0, hops = {} },
        { slot = 2, name = "Sentinel Hill, Westfall", x = 0.398, y = 0.722, kind = "REACHABLE", cost = 50, hops = { { 1, 2 } } },
        { slot = 3, name = "Lakeshire, Redridge", x = 0.492, y = 0.688, kind = "REACHABLE", cost = 85, hops = { { 1, 3 } } },
        { slot = 4, name = "Darkshire, Duskwood", x = 0.453, y = 0.772, kind = "REACHABLE", cost = 110, hops = { { 1, 2 }, { 2, 4 } } },
        { slot = 5, name = "Booty Bay, Stranglethorn", x = 0.402, y = 0.912, kind = "REACHABLE", cost = 240, hops = { { 1, 2 }, { 2, 4 }, { 4, 5 } } },
        { slot = 6, name = "Ironforge, Dun Morogh", x = 0.478, y = 0.505, kind = "REACHABLE", cost = 150, hops = { { 1, 6 } } },
        { slot = 7, name = "Menethil Harbor, Wetlands", x = 0.468, y = 0.422, kind = "REACHABLE", cost = 210, hops = { { 1, 6 }, { 6, 7 } } },
        { slot = 8, name = "Southshore, Hillsbrad", x = 0.486, y = 0.294, kind = "REACHABLE", cost = 320, hops = { { 1, 6 }, { 6, 7 }, { 7, 8 } } },
        { slot = 9, name = "Chillwind Camp, Western Plaguelands", x = 0.494, y = 0.228, kind = "DISTANT", cost = 0, hops = {} },
        { slot = 10, name = "Light's Hope Chapel, Eastern Plaguelands", x = 0.625, y = 0.182, kind = "REACHABLE", cost = 480, hops = { { 1, 6 }, { 6, 7 }, { 7, 8 }, { 8, 10 } } },
    },
    [1414] = {
        { slot = 1, name = "Orgrimmar, Durotar", x = 0.606, y = 0.382, kind = "CURRENT", cost = 0, hops = {} },
        { slot = 2, name = "The Crossroads, The Barrens", x = 0.548, y = 0.444, kind = "REACHABLE", cost = 60, hops = { { 1, 2 } } },
        { slot = 3, name = "Thunder Bluff, Mulgore", x = 0.456, y = 0.475, kind = "REACHABLE", cost = 140, hops = { { 1, 2 }, { 2, 3 } } },
        { slot = 4, name = "Ratchet, The Barrens", x = 0.582, y = 0.485, kind = "REACHABLE", cost = 95, hops = { { 1, 2 }, { 2, 4 } } },
        { slot = 5, name = "Gadgetzan, Tanaris", x = 0.576, y = 0.742, kind = "REACHABLE", cost = 340, hops = { { 1, 2 }, { 2, 4 }, { 4, 5 } } },
        { slot = 6, name = "Cenarion Hold, Silithus", x = 0.422, y = 0.756, kind = "REACHABLE", cost = 490, hops = { { 1, 2 }, { 2, 5 }, { 5, 6 } } },
        { slot = 7, name = "Bloodvenom Post, Felwood", x = 0.494, y = 0.248, kind = "REACHABLE", cost = 220, hops = { { 1, 7 } } },
        { slot = 8, name = "Everlook, Winterspring", x = 0.602, y = 0.196, kind = "REACHABLE", cost = 310, hops = { { 1, 7 }, { 7, 8 } } },
        { slot = 9, name = "Moonglade", x = 0.514, y = 0.135, kind = "DISTANT", cost = 0, hops = {} },
    },
}

---------------------------------------------------------------------------
-- Helper: Detect Continent & Suppress Native TaxiFrame Safely
---------------------------------------------------------------------------

local function ResolveContinentFromInstance()
    if type(GetInstanceInfo) ~= "function" then
        return nil
    end
    local ok, _, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
    instanceID = ok and Safe.Number(instanceID) or nil
    if instanceID == 0 then
        return 1415
    elseif instanceID == 1 then
        return 1414
    elseif instanceID == 530 then
        return 1945
    end
    return nil
end

local mapContinentCache = {}

local function ResolveContinentFromPlayer()
    local startMapID
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" and type(core.UseService) == "function" then
        local zb = core:UseService("ZoneBus")
        if zb and type(zb.Get) == "function" then
            local snap = zb:Get()
            startMapID = snap and Safe.Number(snap.mapID) or nil
        end
    end
    if not startMapID and C_Map and C_Map.GetBestMapForUnit then
        local ok, m = pcall(C_Map.GetBestMapForUnit, "player")
        startMapID = ok and Safe.Number(m) or nil
    end
    if startMapID and mapContinentCache[startMapID] then
        return mapContinentCache[startMapID]
    end
    if startMapID and C_Map and C_Map.GetMapInfo then
        local mapID = startMapID
        local hops = 0
        while mapID and mapID > 0 and hops < 8 do
            if Data.CONTINENTS[mapID] then
                mapContinentCache[startMapID] = mapID
                return mapID
            end
            local okI, info = pcall(C_Map.GetMapInfo, mapID)
            if not okI or type(info) ~= "table" or Safe.IsSecret(info) then
                break
            end
            mapID = Safe.Number(info.parentMapID, 0)
            hops = hops + 1
        end
    end
    return ResolveContinentFromInstance() or 1415
end

local function DetectTaxiContinent()
    if type(GetTaxiMapID) == "function" then
        local ok, id = pcall(GetTaxiMapID)
        id = ok and Safe.Number(id) or nil
        if id and Data.CONTINENTS[id] then
            return id
        end
    end
    return ResolveContinentFromPlayer()
end

local function ApplyFrameSuppression(tf)
    pcall(tf.SetAlpha, tf, 0)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if tf.EnableMouse then
        pcall(tf.EnableMouse, tf, false)
    end
    if tf.ClearAllPoints and tf.SetPoint and UIParent then
        pcall(tf.ClearAllPoints, tf)
        pcall(tf.SetPoint, tf, "TOPLEFT", UIParent, "TOPRIGHT", 4000, 0)
    end
end

local function SuppressOneFrame(tf, key)
    if not tf then
        return
    end
    State.savedTaxiFrame = State.savedTaxiFrame or {}
    if not State.savedTaxiFrame[key] then
        local pts = {}
        local n = tf.GetNumPoints and Safe.Number(tf:GetNumPoints(), 0) or 0
        for i = 1, n do
            pts[i] = { tf:GetPoint(i) }
        end
        State.savedTaxiFrame[key] = {
            frame = tf,
            alpha = Safe.Number(tf.GetAlpha and tf:GetAlpha(), 1) or 1,
            mouse = tf.IsMouseEnabled and tf:IsMouseEnabled() and true or false,
            points = pts,
        }
    end
    if not State.hookedFrames[key] and tf.HookScript then
        State.hookedFrames[key] = true
        pcall(tf.HookScript, tf, "OnShow", function(self)
            if State.taxiOpen or State.takingOff then
                ApplyFrameSuppression(self)
            end
        end)
    end
    ApplyFrameSuppression(tf)
end

local function SuppressNativeTaxiFrame()
    SuppressOneFrame(_G.TaxiFrame, "TaxiFrame")
    SuppressOneFrame(_G.FlightMapFrame, "FlightMapFrame")
end

local function RestoreNativeTaxiFrame()
    local core = _G.XiusCore or _G.XiusUI
    local cg = type(core) == "table" and type(core.UseService) == "function" and core:UseService("CombatGate") or nil
    if (cg and cg:InLockdown()) or (InCombatLockdown and InCombatLockdown()) then
        if cg then
            cg:Defer("XiusMaps_RestoreTaxi", function()
                if not State.taxiOpen and not State.takingOff then
                    RestoreNativeTaxiFrame()
                end
            end)
        else
            State.pendingRestoreTaxi = true
        end
        return
    end
    State.pendingRestoreTaxi = false
    local all = State.savedTaxiFrame
    if type(all) ~= "table" then
        State.savedTaxiFrame = nil
        return
    end
    for _, saved in pairs(all) do
        local tf = saved.frame
        if tf then
            pcall(tf.SetAlpha, tf, saved.alpha or 1)
            if tf.EnableMouse then
                pcall(tf.EnableMouse, tf, saved.mouse ~= false)
            end
            if tf.ClearAllPoints and tf.SetPoint then
                pcall(tf.ClearAllPoints, tf)
                if #saved.points > 0 then
                    for _, pt in ipairs(saved.points) do
                        pcall(tf.SetPoint, tf, pt[1], pt[2], pt[3], pt[4], pt[5])
                    end
                elseif UIParent then
                    pcall(tf.SetPoint, tf, "TOPLEFT", UIParent, "TOPLEFT", 16, -116)
                end
            end
        end
    end
    State.savedTaxiFrame = nil
end

---------------------------------------------------------------------------
-- Flight Node & Route Collection
---------------------------------------------------------------------------

local ResolveServerNodeCanvas
local LoadSampleNodes

local function QueryCTaxiMapNodes(continentID)
    if type(C_TaxiMap) ~= "table" or type(C_TaxiMap.GetAllTaxiNodes) ~= "function" then
        return {}, {}, 0
    end
    local function fetchFor(mapID)
        if not mapID then
            return nil
        end
        local ok, list = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
        if not ok or Safe.IsSecret(list) or type(list) ~= "table" or #list == 0 then
            return nil
        end
        return list
    end

    local queryMapID = continentID
    local list = fetchFor(continentID)
    if not list and State.lastTaxiMapID and State.lastTaxiMapID ~= continentID then
        list = fetchFor(State.lastTaxiMapID)
        if list then
            queryMapID = State.lastTaxiMapID
        end
    end
    if not list then
        return {}, {}, 0
    end

    local bySlotIndex, byNameLower = {}, {}
    local cCount = 0
    for _, info in ipairs(list) do
        if type(info) == "table" and not Safe.IsSecret(info) and type(info.position) == "table" and info.position.GetXY then
            local okXY, rx, ry = pcall(info.position.GetXY, info.position)
            local mx = okXY and Safe.Number(rx) or nil
            local my = okXY and Safe.Number(ry) or nil
            if mx and my then
                local slotIdx = Safe.Number(info.slotIndex)
                local rawName = Safe.String(info.name)
                local entry = { mx = mx, my = my, mapID = queryMapID, slotIndex = slotIdx, name = rawName }
                cCount = cCount + 1
                if slotIdx and not bySlotIndex[slotIdx] then
                    bySlotIndex[slotIdx] = entry
                end
                if rawName and rawName ~= "" then
                    local lower = string_lower(rawName)
                    if not byNameLower[lower] then
                        byNameLower[lower] = entry
                    end
                    local short = lower:match("^([^,]+)")
                    if short and short ~= "" and not byNameLower[short] then
                        byNameLower[short] = entry
                    end
                end
            end
        end
    end
    return bySlotIndex, byNameLower, cCount
end

local TAXI_SIDES = { Neutral = 0, Horde = 1, Alliance = 2 }

local function ShortNodeKey(name)
    local lower = string_lower(Safe.String(name, "") or "")
    lower = lower:gsub("^%s+", ""):gsub("%s+$", "")
    return lower:match("^([^,]+)") or lower
end

local function TaxiNodeServesPlayer(node, playerFaction)
    local f = Safe.Number(node.faction)
    if f ~= nil then
        return f == TAXI_SIDES.Neutral or (f == TAXI_SIDES.Alliance and playerFaction == "Alliance") or (f == TAXI_SIDES.Horde and playerFaction == "Horde")
    end
    local atlas = Safe.String(node.atlasName, "") or ""
    if atlas:find("Alliance", 1, true) then
        return playerFaction == "Alliance"
    elseif atlas:find("Horde", 1, true) then
        return playerFaction == "Horde"
    end
    return true
end

local function TaxiNodeXY(node)
    local pos = node and node.position
    if not pos or Safe.IsSecret(pos) then
        return nil, nil
    end
    local u, v = Safe.Number(pos.x), Safe.Number(pos.y)
    if (not u or not v) and pos.GetXY then
        local ok, x, y = pcall(pos.GetXY, pos)
        if ok then
            u = Safe.Number(x)
            v = Safe.Number(y)
        end
    end
    return u, v
end

local function EachMapTaxiNode(mapID, fn)
    if not (mapID and C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then
        return false
    end
    local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
    if not ok or type(nodes) ~= "table" or Safe.IsSecret(nodes) then
        return false
    end
    local playerFaction = "Alliance"
    if type(UnitFactionGroup) == "function" then
        local okF, faction = pcall(UnitFactionGroup, "player")
        playerFaction = (okF and Safe.String(faction, "Alliance")) or "Alliance"
    end
    local FP = ns.FlightPaths
    for _, node in ipairs(nodes) do
        if type(node) == "table" and not Safe.IsSecret(node) and TaxiNodeServesPlayer(node, playerFaction) then
            local mx, my = TaxiNodeXY(node)
            local name = Safe.String(node.name)
            if mx and my and name and name ~= "" then
                if not (FP and FP.IsValidNode) or FP.IsValidNode(name, mapID, playerFaction) then
                    fn(node, name, mx, my, mapID)
                end
            end
        end
    end
    return true
end

local function TaxiMapsForView(continentID)
    if State.viewMode == "world" then
        return { 1415, 1414 }
    end
    return { continentID or State.continentID or 1415 }
end

local function CanvasForTaxiNode(name, mapID, mx, my, continentID)
    local nameLower = string_lower(name)
    local shortLower = nameLower:match("^([^,]+)") or nameLower
    local cx, cy = ResolveServerNodeCanvas(shortLower, shortLower, continentID)
    if not (cx and cy) then
        cx, cy = ResolveServerNodeCanvas(nameLower, shortLower, continentID)
    end
    if not (cx and cy) and Tiles.MapPosToCanvas then
        cx, cy = Tiles.MapPosToCanvas(mapID, mx, my)
    end
    return cx, cy
end

-- Add discovered flight points the current taxi list did not already place.
-- Preview uses this for every known point. A flight master keeps its live routes
-- and still shows the rest of this character's discovered points.
local function MergeDiscoveredTaxiNodes(continentID, preview)
    local nodes = State.nodes or {}
    local bySlot = State.bySlot or {}
    local present = {}
    for _, node in ipairs(nodes) do
        local key = ShortNodeKey(node.name)
        if key and key ~= "" then
            present[key] = true
        end
    end
    local answered = false
    local slot = 1000
    local maps = TaxiMapsForView(continentID)
    for i = 1, #maps do
        local ok = EachMapTaxiNode(maps[i], function(node, name, mx, my, mapID)
            if Safe.Flag(node.isUndiscovered) then
                return
            end
            local key = ShortNodeKey(name)
            if not key or key == "" or present[key] then
                return
            end
            local cx, cy = CanvasForTaxiNode(name, mapID, mx, my, continentID)
            if not (cx and cy) then
                return
            end
            slot = slot + 1
            local rec = {
                slot = slot,
                name = name,
                nameLower = string_lower(name),
                x = mx,
                y = my,
                mx = mx,
                my = my,
                cx = cx,
                cy = cy,
                src = "C_TaxiMap",
                kind = "KNOWN",
                cost = 0,
                hops = {},
            }
            nodes[#nodes + 1] = rec
            bySlot[slot] = rec
            present[key] = true
        end)
        if ok then
            answered = true
        end
    end
    State.nodes = nodes
    State.bySlot = bySlot
    State.taxiDiscoveryAnswered = answered
    return answered
end

local function MarkNearestPreviewNode()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition and Tiles.MapPosToCanvas) then
        return
    end
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = okM and Safe.Number(mapID) or nil
    if not mapID then
        return
    end
    local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not okP or not pos or Safe.IsSecret(pos) then
        return
    end
    local px, py
    if pos.GetXY then
        local okXY, x, y = pcall(pos.GetXY, pos)
        if okXY then
            px, py = Safe.Number(x), Safe.Number(y)
        end
    else
        px, py = Safe.Number(pos.x), Safe.Number(pos.y)
    end
    if not (px and py) or (px == 0 and py == 0) then
        return
    end
    local pcx, pcy
    if Tiles.ZonePosToCanvas then
        pcx, pcy = Tiles.ZonePosToCanvas(mapID, px, py)
    elseif Tiles.MapPosToCanvas then
        pcx, pcy = Tiles.MapPosToCanvas(mapID, px, py)
    end
    if not (pcx and pcy) then
        return
    end
    local best, bestD
    for _, node in ipairs(State.nodes or {}) do
        if node.cx and node.cy then
            local dx, dy = node.cx - pcx, node.cy - pcy
            local d = dx * dx + dy * dy
            if not bestD or d < bestD then
                best, bestD = node, d
            end
        end
    end
    if best then
        best.kind = "CURRENT"
    end
end

local function LoadPreviewNodes(continentID)
    State.nodes = {}
    State.bySlot = {}
    local answered = MergeDiscoveredTaxiNodes(continentID, true)
    if answered and State.nodes and #State.nodes > 0 then
        MarkNearestPreviewNode()
        return State.nodes
    end
    -- Taxi discovery is unavailable. Show the old sample routes, and do not
    -- label the rest of the continent as undiscovered.
    return LoadSampleNodes(continentID)
end

local function FitLinearAxis(pairsList, srcKey, dstKey)
    local n = #pairsList
    if n < 2 then
        return nil, nil
    end
    local sumX, sumY = 0, 0
    for i = 1, n do
        sumX = sumX + pairsList[i][srcKey]
        sumY = sumY + pairsList[i][dstKey]
    end
    local meanX, meanY = sumX / n, sumY / n
    local num, den = 0, 0
    for i = 1, n do
        local dx = pairsList[i][srcKey] - meanX
        num = num + dx * (pairsList[i][dstKey] - meanY)
        den = den + dx * dx
    end
    if math_abs(den) < 1e-6 then
        return nil, nil
    end
    local a = num / den
    local b = meanY - a * meanX
    return a, b
end

function ResolveServerNodeCanvas(nameLower, shortLower, continentID)
    local FP = ns.FlightPaths
    if not (FP and FP.nodes and Tiles.YardsToCanvas and nameLower) then
        return nil, nil
    end
    local expectedMapIdx
    if continentID == 1415 then
        expectedMapIdx = 0
    elseif continentID == 1414 then
        expectedMapIdx = 1
    else
        return nil, nil
    end
    local factionBit = 1
    if type(UnitFactionGroup) == "function" then
        local okF, fStr = pcall(UnitFactionGroup, "player")
        fStr = okF and Safe.String(fStr) or nil
        if fStr == "Horde" then
            factionBit = 2
        end
    end
    local fallbackRec
    for _, rec in pairs(FP.nodes) do
        if rec[2] == expectedMapIdx and type(rec[1]) == "string" then
            local recLower = string_lower(rec[1])
            local recShort = recLower:match("^([^,]+)") or recLower
            if recLower == nameLower or (shortLower and recShort == shortLower) then
                local bits = rec[5]
                if not bits or bits == 3 or bits == factionBit then
                    local cx, cy = Tiles.YardsToCanvas(rec[2], rec[3], rec[4])
                    if cx and cy then
                        return cx, cy
                    end
                elseif not fallbackRec then
                    fallbackRec = rec
                end
            end
        end
    end
    if not fallbackRec and FP.byName then
        local id = FP.byName[nameLower] or (shortLower and FP.byName[shortLower])
        local rec = id and FP.nodes[id]
        if rec and rec[2] == expectedMapIdx then
            fallbackRec = rec
        end
    end
    if fallbackRec then
        return Tiles.YardsToCanvas(fallbackRec[2], fallbackRec[3], fallbackRec[4])
    end
    return nil, nil
end

local function ScanLiveTaxiNodes()
    local nodes = {}
    local bySlot = {}
    if type(NumTaxiNodes) ~= "function" then
        State.nodes = nodes
        State.bySlot = bySlot
        State.cTaxiCount = 0
        return nodes
    end
    local rawTaxiMapID = (type(GetTaxiMapID) == "function") and select(2, pcall(GetTaxiMapID)) or nil
    State.lastTaxiMapID = Safe.Number(rawTaxiMapID)

    local byCIdx, byCName, cCount = QueryCTaxiMapNodes(State.continentID)
    State.cTaxiCount = cCount

    local okN, count = pcall(NumTaxiNodes)
    count = okN and Safe.Number(count, 0) or 0
    local rawItems = {}
    local calPairs = {}

    for slot = 1, count do
        local okK, rawKind = pcall(TaxiNodeGetType, slot)
        local kind = okK and Safe.String(rawKind, "NONE") or "NONE"
        if kind ~= "NONE" then
            local okP, rx, ry = pcall(TaxiNodePosition, slot)
            local tx = okP and Safe.Number(rx) or nil
            local ty = okP and Safe.Number(ry) or nil
            local okNm, rawName = pcall(TaxiNodeName, slot)
            local name = okNm and Safe.String(rawName, "Flight Point " .. slot) or ("Flight Point " .. slot)
            if ns.FlightPaths and ns.FlightPaths.MarkLiveNode then
                ns.FlightPaths.MarkLiveNode(name)
            end
            local nameLower = string_lower(name)
            local shortLower = nameLower:match("^([^,]+)") or nameLower
            local okC, rawCost = pcall(TaxiNodeCost, slot)
            local cost = okC and Safe.Number(rawCost, 0) or 0

            local hops = {}
            if kind == "REACHABLE" and type(GetNumRoutes) == "function" and type(TaxiGetNodeSlot) == "function" then
                local okR, numHops = pcall(GetNumRoutes, slot)
                numHops = okR and Safe.Number(numHops, 0) or 0
                for h = 1, numHops do
                    local okS, sSlot = pcall(TaxiGetNodeSlot, slot, h, true)
                    local okE, eSlot = pcall(TaxiGetNodeSlot, slot, h, false)
                    local a = okS and Safe.Number(sSlot) or nil
                    local b = okE and Safe.Number(eSlot) or nil
                    if a and b then
                        hops[#hops + 1] = { a, b }
                    end
                end
            end

            local cx, cy, src, mx, my = nil, nil, "legacy", nil, nil
            local scx, scy = ResolveServerNodeCanvas(nameLower, shortLower, State.continentID)
            if scx and scy then
                cx, cy, src = scx, scy, "FlightPaths"
                if tx and ty and (tx ~= 0 or ty ~= 0) then
                    calPairs[#calPairs + 1] = { tx = tx, ty = ty, cx = cx, cy = cy }
                end
            else
                local cMatch = byCIdx[slot] or byCName[nameLower] or byCName[shortLower]
                if cMatch then
                    cx, cy = Tiles.MapPosToCanvas(cMatch.mapID, cMatch.mx, cMatch.my)
                    if cx and cy then
                        src = "C_TaxiMap"
                        mx, my = cMatch.mx, cMatch.my
                        if tx and ty and (tx ~= 0 or ty ~= 0) then
                            calPairs[#calPairs + 1] = { tx = tx, ty = ty, cx = cx, cy = cy }
                        end
                    end
                end
            end

            if cx or (tx and ty and (tx ~= 0 or ty ~= 0)) then
                rawItems[#rawItems + 1] = {
                    slot = slot,
                    name = name,
                    nameLower = nameLower,
                    tx = tx,
                    ty = ty,
                    mx = mx,
                    my = my,
                    cx = cx,
                    cy = cy,
                    src = src,
                    kind = kind,
                    cost = cost,
                    hops = hops,
                }
            end
        end
    end

    local ax, bx = FitLinearAxis(calPairs, "tx", "cx")
    local ay, by = FitLinearAxis(calPairs, "ty", "cy")

    for _, item in ipairs(rawItems) do
        if not item.cx or not item.cy then
            if ax and ay and item.tx and item.ty then
                item.cx = ax * item.tx + bx
                item.cy = ay * item.ty + by
                item.src = "affine"
            elseif item.tx and item.ty then
                item.cx, item.cy = Tiles.LegacyTaxiToCanvas(item.tx, item.ty)
                item.src = "legacy"
            end
        end
        if item.cx and item.cy then
            local rec = {
                slot = item.slot,
                name = item.name,
                nameLower = item.nameLower,
                x = item.mx or item.tx or 0,
                y = item.my or item.ty or 0,
                tx = item.tx,
                ty = item.ty,
                mx = item.mx,
                my = item.my,
                cx = item.cx,
                cy = item.cy,
                src = item.src,
                kind = item.kind,
                cost = item.cost,
                hops = item.hops,
            }
            nodes[#nodes + 1] = rec
            bySlot[item.slot] = rec
        end
    end

    State.nodes = nodes
    State.bySlot = bySlot
    MergeDiscoveredTaxiNodes(State.continentID, false)
    return State.nodes
end

function LoadSampleNodes(continentID)
    local src = SAMPLE_NODES[continentID] or SAMPLE_NODES[1415]
    local nodes = {}
    local bySlot = {}
    for _, item in ipairs(src) do
        local nameLower = string_lower(item.name)
        local shortLower = nameLower:match("^([^,]+)") or nameLower
        local cx, cy = ResolveServerNodeCanvas(nameLower, shortLower, continentID)
        local nodeSrc = "FlightPaths"
        if not (cx and cy) then
            cx, cy = Tiles.MapPosToCanvas(continentID, item.x, item.y)
            nodeSrc = "sample"
        end
        if cx and cy then
            local rec = {
                slot = item.slot,
                name = item.name,
                nameLower = nameLower,
                x = item.x,
                y = item.y,
                mx = item.x,
                my = item.y,
                cx = cx,
                cy = cy,
                src = nodeSrc,
                kind = item.kind,
                cost = item.cost,
                hops = item.hops,
            }
            nodes[#nodes + 1] = rec
            bySlot[rec.slot] = rec
        end
    end
    State.nodes = nodes
    State.bySlot = bySlot
    return nodes
end

---------------------------------------------------------------------------
-- Pin & Route Rendering
---------------------------------------------------------------------------

local pinPool = {}
local activePins = {}
local linePool = {}
local activeLines = {}
local RouteViz = {
    chevronPool = {},
    activeChevrons = {},
    badgePool = {},
    activeBadges = {},
    seen = {},
    vx = {},
    vy = {},
    allX = {},
    allY = {},
    chain = {},
    transferSlots = {},
}
local flightMarker

local ROUTE_UNDERLAY_W = 3.5
local ROUTE_CORE_W = 1.8

local function WipeTable(t)
    for k in pairs(t) do
        t[k] = nil
    end
end

local function AcquireRouteLine(parent)
    local line = table_remove(linePool)
    if line then
        if line.GetParent and line:GetParent() ~= parent and line.SetParent then
            line:SetParent(parent)
        end
        return line
    end
    if parent.CreateLine then
        line = parent:CreateLine(nil, "ARTWORK")
        line._isLine = true
        return line
    end
    line = parent:CreateTexture(nil, "ARTWORK")
    line:SetTexture(Data.WHITE)
    line._isLine = false
    return line
end

local function HideAllLines()
    for i = #activeLines, 1, -1 do
        local line = activeLines[i]
        line:Hide()
        linePool[#linePool + 1] = line
        activeLines[i] = nil
    end
end

local function AcquireChevron(parent)
    local tex = table_remove(RouteViz.chevronPool)
    if tex then
        if tex:GetParent() ~= parent then
            tex:SetParent(parent)
        end
        return tex
    end
    tex = parent:CreateTexture(nil, "OVERLAY", nil, 5)
    tex:SetSize(Data.ScaleOverlayIcon(11), Data.ScaleOverlayIcon(11))
    local usedAtlas = false
    if tex.SetAtlas and C_Texture and C_Texture.GetAtlasInfo then
        local okInfo, info = pcall(C_Texture.GetAtlasInfo, "common-icon-forwardarrow")
        if okInfo and info and not Safe.IsSecret(info) then
            local okSet = pcall(tex.SetAtlas, tex, "common-icon-forwardarrow", false)
            if okSet then
                usedAtlas = true
            end
        end
    end
    if not usedAtlas then
        tex:SetTexture("Interface\\MoneyFrame\\Arrow-Right-Up")
    end
    tex:SetVertexColor(1.0, 0.82, 0.0, 1.0)
    return tex
end

local function HideAllChevrons()
    local active = RouteViz.activeChevrons
    for i = #active, 1, -1 do
        local tex = active[i]
        tex:Hide()
        RouteViz.chevronPool[#RouteViz.chevronPool + 1] = tex
        active[i] = nil
    end
end

local function AcquireHopBadge(parent)
    local badge = table_remove(RouteViz.badgePool)
    if badge then
        if badge:GetParent() ~= parent then
            badge:SetParent(parent)
        end
        return badge
    end
    badge = CreateFrame("Frame", nil, parent)
    local badgeSz = Data.ScaleOverlayIcon(19)
    badge:SetSize(badgeSz, badgeSz)
    badge:EnableMouse(false)

    local ring = badge:CreateTexture(nil, "BACKGROUND", nil, 1)
    ring:SetAllPoints(badge)
    ring:SetColorTexture(1.0, 0.82, 0.0, 0.95)
    badge.ring = ring

    local fill = badge:CreateTexture(nil, "BORDER", nil, 2)
    fill:SetPoint("TOPLEFT", badge, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", badge, "BOTTOMRIGHT", -1, 1)
    fill:SetColorTexture(0.04, 0.04, 0.05, 0.94)
    badge.fill = fill

    if badge.CreateMaskTexture then
        local okM1, m1 = pcall(badge.CreateMaskTexture, badge)
        if okM1 and m1 and m1.SetTexture then
            m1:SetAllPoints(ring)
            m1:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            pcall(ring.AddMaskTexture, ring, m1)
        end
        local okM2, m2 = pcall(badge.CreateMaskTexture, badge)
        if okM2 and m2 and m2.SetTexture then
            m2:SetAllPoints(fill)
            m2:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            pcall(fill.AddMaskTexture, fill, m2)
        end
    end

    local fs = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("CENTER", 0, 0)
    fs:SetJustifyH("CENTER")
    local font = fs:GetFont()
    if font then
        fs:SetFont(font, Data.ScaleOverlayIcon(11), "OUTLINE")
    end
    fs:SetTextColor(1.0, 0.88, 0.25, 1)
    badge.text = fs
    return badge
end

local function HideAllBadges()
    local active = RouteViz.activeBadges
    for i = #active, 1, -1 do
        local badge = active[i]
        badge:Hide()
        RouteViz.badgePool[#RouteViz.badgePool + 1] = badge
        active[i] = nil
    end
end

local function DrawSegment(parent, x1, y1, x2, y2, thickness, r, g, b, a, subLevel)
    local dx = x2 - x1
    local dy = y2 - y1
    local dist = math_sqrt(dx * dx + dy * dy)
    if dist < 1 then
        return nil
    end
    local line = AcquireRouteLine(parent)
    line:SetDrawLayer("ARTWORK", subLevel or 1)
    if line._isLine then
        line:SetThickness(thickness)
        line:SetColorTexture(r, g, b, a)
        line:SetStartPoint("TOPLEFT", parent, x1, -y1)
        line:SetEndPoint("TOPLEFT", parent, x2, -y2)
    else
        line:ClearAllPoints()
        line:SetSize(dist, thickness)
        line:SetPoint("CENTER", parent, "TOPLEFT", (x1 + x2) * 0.5, -(y1 + y2) * 0.5)
        line:SetVertexColor(r, g, b, a)
        if line.SetRotation then
            line:SetRotation(-math_atan2(dy, dx))
        end
    end
    line:Show()
    activeLines[#activeLines + 1] = line
    return line
end

local function ViewportSize()
    local vp = UI.viewport
    return Safe.Width(vp, 860) or 860, Safe.Height(vp, 560) or 560
end

local function CanvasToViewport(cx, cy)
    local cam = State.cam
    return cam.panX + cx * cam.scale, cam.panY + cy * cam.scale
end

local function HopToViewport(nameA, nameB, cx0, cy0, cx1, cy1, outX, outY)
    local vx = outX or RouteViz.vx
    local vy = outY or RouteViz.vy
    WipeTable(vx)
    WipeTable(vy)
    if not RouteCurves then
        vx[1], vy[1] = CanvasToViewport(cx0, cy0)
        vx[2], vy[2] = CanvasToViewport(cx1, cy1)
        return vx, vy
    end
    local xs, ys = RouteCurves.BuildHopCanvas(nameA, nameB, cx0, cy0, cx1, cy1)
    if not xs then
        return nil, nil
    end
    for i = 1, #xs do
        vx[i], vy[i] = CanvasToViewport(xs[i], ys[i])
    end
    return vx, vy
end

local function DrawPolyline(parent, xs, ys, thickness, r, g, b, a, subLevel)
    if not (xs and ys and #xs >= 2) then
        return
    end
    for i = 1, #xs - 1 do
        DrawSegment(parent, xs[i], ys[i], xs[i + 1], ys[i + 1], thickness, r, g, b, a, subLevel)
    end
end

local function DrawTwoPassPolyline(parent, xs, ys, coreR, coreG, coreB, coreA, underlayA, subLevelBase)
    if not xs or not ys or #xs < 2 then
        return
    end
    local base = subLevelBase or 1
    DrawPolyline(parent, xs, ys, ROUTE_UNDERLAY_W, 0.04, 0.04, 0.05, underlayA or 0.85, base)
    DrawPolyline(parent, xs, ys, ROUTE_CORE_W, coreR, coreG, coreB, coreA or 1.0, base + 1)
end

local function PlaceChevronAt(parent, xs, ys, t, alpha, totalLen)
    if not (RouteCurves and RouteCurves.PointAtFraction) then
        return
    end
    local x, y, _, angle = RouteCurves.PointAtFraction(xs, ys, t, totalLen)
    if not (x and y) then
        return
    end
    local tex = AcquireChevron(parent)
    local chevSz = Data.ScaleOverlayIcon(11)
    tex:SetSize(chevSz, chevSz)
    tex:ClearAllPoints()
    tex:SetPoint("CENTER", parent, "TOPLEFT", x, -y)
    tex:SetVertexColor(1.0, 0.82, 0.0, alpha or 1.0)
    if tex.SetRotation and angle then
        tex:SetRotation(-angle)
    end
    tex:Show()
    RouteViz.activeChevrons[#RouteViz.activeChevrons + 1] = tex
end

local function DrawHopChevrons(parent, xs, ys, alpha)
    if not RouteCurves or not RouteCurves.PolylineLength or not xs or not ys or #xs < 2 then
        return
    end
    local len = RouteCurves.PolylineLength(xs, ys)
    if len < 36 then
        return
    elseif len < 72 then
        PlaceChevronAt(parent, xs, ys, 0.50, alpha, len)
    elseif len < 120 then
        PlaceChevronAt(parent, xs, ys, 0.35, alpha, len)
        PlaceChevronAt(parent, xs, ys, 0.65, alpha, len)
    else
        PlaceChevronAt(parent, xs, ys, 0.28, alpha, len)
        PlaceChevronAt(parent, xs, ys, 0.53, alpha, len)
        PlaceChevronAt(parent, xs, ys, 0.78, alpha, len)
    end
end

local function PlaceHopBadge(parent, node, stepNum)
    if not parent then
        return
    end
    if not node or not node.cx or not node.cy then
        return
    end
    local vx, vy = CanvasToViewport(node.cx, node.cy)
    local badge = AcquireHopBadge(parent)
    local badgeSz = Data.ScaleOverlayIcon(19)
    local badgeOff = Data.ScaleOverlayIcon(11)
    badge:SetSize(badgeSz, badgeSz)
    badge:ClearAllPoints()
    badge:SetPoint("CENTER", parent, "TOPLEFT", vx + badgeOff, -(vy - badgeOff))
    local badgeLevel = parent:GetFrameLevel()
    if UI.pinLayer and UI.pinLayer.GetFrameLevel then
        badgeLevel = UI.pinLayer:GetFrameLevel()
    end
    badge:SetFrameLevel(badgeLevel + 28)
    badge.text:SetText(tostring(stepNum))
    badge:Show()
    RouteViz.activeBadges[#RouteViz.activeBadges + 1] = badge
end

local function EnsureFlightMarker(parent)
    if flightMarker then
        if flightMarker:GetParent() ~= parent then
            flightMarker:SetParent(parent)
        end
        return flightMarker
    end
    local tex = parent:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetSize(Data.ScaleOverlayIcon(24), Data.ScaleOverlayIcon(24))
    if not Theme.SetSign(tex, "spot", { 1, 0.92, 0.45, 1 }) then
        tex:SetTexture("Interface\\Minimap\\Tracking\\FlightMaster")
        tex:SetVertexColor(1, 0.92, 0.45, 1)
    end
    tex:Hide()
    flightMarker = tex
    return tex
end

local function HideFlightMarker()
    if flightMarker then
        flightMarker:Hide()
    end
end

local function NodeCanvasByName(name)
    if not name then
        return nil
    end
    for _, node in ipairs(State.nodes) do
        if node.name == name and node.cx and node.cy then
            return node
        end
    end
    local FP = ns.FlightPaths
    if FP and FP.byName then
        local key = name:lower()
        local short = key:match("^([^,]+)") or key
        local id = FP.byName[key] or FP.byName[short]
        local rec = id and FP.nodes[id]
        if rec and Tiles.YardsToCanvas then
            local cx, cy = Tiles.YardsToCanvas(rec[2], rec[3], rec[4])
            if cx and cy then
                return { name = rec[1], cx = cx, cy = cy }
            end
        end
    end
    return nil
end

local function BuildChainPolylines(chain)
    local allX, allY = RouteViz.allX, RouteViz.allY
    WipeTable(allX)
    WipeTable(allY)
    for _, leg in ipairs(chain) do
        local nameA, nameB = leg[1], leg[2]
        local na = leg.na or NodeCanvasByName(nameA)
        local nb = leg.nb or NodeCanvasByName(nameB)
        if na and nb and na.cx and nb.cx then
            local xs, ys = HopToViewport(na.name or nameA, nb.name or nameB, na.cx, na.cy, nb.cx, nb.cy)
            if xs and #xs >= 2 then
                if #allX > 0 then
                    for i = 2, #xs do
                        allX[#allX + 1] = xs[i]
                        allY[#allY + 1] = ys[i]
                    end
                else
                    for i = 1, #xs do
                        allX[#allX + 1] = xs[i]
                        allY[#allY + 1] = ys[i]
                    end
                end
            end
        end
    end
    return allX, allY
end

local function ResolveHopChain(progress, hovered)
    local chain = RouteViz.chain
    WipeTable(chain)
    if progress and type(progress.hopChain) == "table" and #progress.hopChain > 0 then
        for _, hop in ipairs(progress.hopChain) do
            local na = NodeCanvasByName(hop[1])
            local nb = NodeCanvasByName(hop[2])
            chain[#chain + 1] = { hop[1], hop[2], na = na, nb = nb }
        end
        return chain
    end
    if hovered and hovered.kind == "REACHABLE" then
        for _, hop in ipairs(hovered.hops) do
            local na, nb = State.bySlot[hop[1]], State.bySlot[hop[2]]
            if na and nb then
                chain[#chain + 1] = { na.name, nb.name, na = na, nb = nb }
            end
        end
        return chain
    end
    if progress and progress.fromName and progress.toName then
        local na, nb
        for _, node in ipairs(State.nodes) do
            if node.name == progress.fromName then
                na = node
            end
            if node.name == progress.toName then
                nb = node
            end
        end
        if na and nb then
            chain[1] = { na.name, nb.name, na = na, nb = nb }
        end
    end
    return chain
end

local function SyncRouteFlightTicker(active)
    local rl = UI.routeLayer
    if not rl then
        return
    end
    if active then
        if not rl._tickerActive then
            rl._tickerActive = true
            rl._flightAcc = 0
            rl:SetScript("OnUpdate", rl._flightOnUpdate)
        end
    elseif rl._tickerActive then
        rl._tickerActive = false
        rl._flightAcc = 0
        rl:SetScript("OnUpdate", nil)
    end
end

function UI.RenderRoutes()
    HideAllLines()
    HideAllChevrons()
    HideAllBadges()
    HideFlightMarker()
    local routeLayer = UI.routeLayer
    if not routeLayer then
        return
    end
    local db = ns.flightDB
    local showBase = not db or db.showRoutes ~= false
    local pal = Theme.GetPalette()
    local scale = State.cam.scale or 1
    local progress = FlightTimes and FlightTimes.GetMapProgress and FlightTimes.GetMapProgress() or nil
    local flying = progress and progress.phase == "FLYING"
    local pending = progress and progress.phase == "PENDING"
    SyncRouteFlightTicker(flying or pending)

    local hovered = State.hoveredSlot and State.bySlot[State.hoveredSlot] or nil
    local hasHoverFocus = (hovered and hovered.kind == "REACHABLE" and not flying) and true or false

    if showBase and not flying then
        local seen = RouteViz.seen
        WipeTable(seen)
        for _, node in ipairs(State.nodes) do
            if node.kind == "REACHABLE" then
                for _, hop in ipairs(node.hops) do
                    local a, b = hop[1], hop[2]
                    local key = (a < b) and (a * 1024 + b) or (b * 1024 + a)
                    if not seen[key] then
                        seen[key] = true
                        local na, nb = State.bySlot[a], State.bySlot[b]
                        if na and nb then
                            local xs, ys = HopToViewport(na.name, nb.name, na.cx, na.cy, nb.cx, nb.cy)
                            local isDirectCurrent = (na.kind == "CURRENT" or nb.kind == "CURRENT")
                            if hasHoverFocus then
                                DrawTwoPassPolyline(routeLayer, xs, ys,
                                    0.478, 0.843, 0.941, 0.15, 0.15 * 0.85, 0)
                            elseif isDirectCurrent then
                                DrawTwoPassPolyline(routeLayer, xs, ys,
                                    0.478, 0.843, 0.941, 0.92, 0.85, 0)
                            else
                                DrawTwoPassPolyline(routeLayer, xs, ys,
                                    0.478, 0.843, 0.941, 0.45, 0.50, 0)
                            end
                        end
                    end
                end
            end
        end
    end

    if hasHoverFocus then
        local chain = ResolveHopChain(nil, hovered)
        for idx = 1, #chain do
            local leg = chain[idx]
            local na = leg.na or NodeCanvasByName(leg[1])
            local nb = leg.nb or NodeCanvasByName(leg[2])
            if na and nb and na.cx and nb.cx then
                local xs, ys = HopToViewport(na.name or leg[1], nb.name or leg[2], na.cx, na.cy, nb.cx, nb.cy)
                DrawTwoPassPolyline(routeLayer, xs, ys, 1.0, 0.82, 0.0, 1.0, 0.85, 3)
                DrawHopChevrons(routeLayer, xs, ys, 1.0)
                if idx < #chain then
                    PlaceHopBadge(UI.pinLayer or routeLayer, nb, idx)
                end
            end
        end
    end

    if progress and (flying or pending) then
        local chain = ResolveHopChain(progress, nil)
        if #chain == 0 and hovered then
            chain = ResolveHopChain(nil, hovered)
        end
        local xs, ys = BuildChainPolylines(chain)
        if xs and #xs >= 2 then
            local frac = progress.frac
            if frac and RouteCurves and RouteCurves.SplitAtFraction then
                local doneX, doneY, leftX, leftY = RouteCurves.SplitAtFraction(xs, ys, frac)
                DrawPolyline(routeLayer, doneX, doneY, ROUTE_CORE_W,
                    pal.mute[1], pal.mute[2], pal.mute[3], 0.40, 2)
                DrawTwoPassPolyline(routeLayer, leftX, leftY, 1.0, 0.82, 0.0, 1.0, 0.85, 3)
                DrawHopChevrons(routeLayer, leftX, leftY, 0.95)
                local mx, my = RouteCurves.PointAtFraction(xs, ys, frac)
                if mx and my then
                    local marker = EnsureFlightMarker(routeLayer)
                    marker:ClearAllPoints()
                    marker:SetPoint("CENTER", routeLayer, "TOPLEFT", mx, -my)
                    local mz = Data.ScaleOverlayIcon(22 + scale * 2.5)
                    marker:SetSize(mz, mz)
                    marker:Show()
                end
            else
                DrawTwoPassPolyline(routeLayer, xs, ys, 1.0, 0.82, 0.0, 1.0, 0.85, 3)
                DrawHopChevrons(routeLayer, xs, ys, 0.95)
            end
            for idx = 1, #chain - 1 do
                local nb = chain[idx].nb or NodeCanvasByName(chain[idx][2])
                if nb then
                    PlaceHopBadge(UI.pinLayer or routeLayer, nb, idx)
                end
            end
        end
    end
end

local function ShortNodeTitle(name)
    local comma = string_find(name, ",", 1, true)
    if comma and comma > 1 then
        return name:sub(1, comma - 1)
    end
    return name
end

local function NodeMatchesQuery(node, query)
    if not query or query == "" then
        return true
    end
    return string_find(node.nameLower, query, 1, true) ~= nil
end

local function FormatFooterForNode(node)
    local pal = Theme.GetPalette()
    if not node then
        local curName = "None"
        for _, n in ipairs(State.nodes) do
            if n.kind == "CURRENT" then
                curName = n.name
                break
            end
        end
        local tag = State.previewMode and " (Preview)" or ""
        return string_format("%sOrigin:|r %s%s   |cff8d8069Wheel: Zoom  Drag: Pan  Right-Click: Reset|r",
            pal.goldHex, curName, tag)
    end
    if node.kind == "CURRENT" then
        return string_format("%sCurrent Location:|r %s", pal.goldHex, node.name)
    end
    if node.kind == "KNOWN" then
        return string_format("%s%s|r  Discovered flight point", pal.goldHex, node.name)
    end
    if node.kind == "REACHABLE" then
        local hops = #node.hops
        local hopText = (hops <= 1) and "Direct" or (hops .. " hops")
        local etaText = ""
        if FlightTimes then
            local dur, measured = FlightTimes.GetRouteSummary(node, State.bySlot)
            if dur and dur > 0 then
                local prefix = measured and "" or "~"
                etaText = string_format("  %s%s", prefix, FlightTimes.FormatDuration(dur))
            end
        end
        return string_format("%s%s|r  (%s)%s  %s  |cff5fd36fClick to fly|r",
            pal.goldHex, node.name, hopText, etaText, Theme.FormatCoin(node.cost))
    end
    return string_format("|cff8d8069%s (Not connected)|r", node.name)
end

local function OnPinEnter(self)
    local node = self.node
    if not node then
        return
    end
    State.hoveredSlot = node.slot
    UI.RenderRoutes()
    UI.RefreshPinStyles()

    local dur, measured, stops
    if node.kind == "REACHABLE" and FlightTimes then
        dur, measured, stops = FlightTimes.GetRouteSummary(node, State.bySlot)
    end

    if UI.footerText then
        if node.kind == "REACHABLE" then
            local hops = #node.hops
            local hopText = (hops <= 1) and "Direct" or (hops .. " hops")
            local etaText = ""
            if dur and dur > 0 then
                etaText = string_format("  %s%s", measured and "" or "~", FlightTimes.FormatDuration(dur))
            end
            UI.footerText:SetText(string_format("%s%s|r  (%s)%s  %s  |cff5fd36fClick to fly|r",
                Theme.GetPalette().goldHex, node.name, hopText, etaText, Theme.FormatCoin(node.cost)))
        else
            UI.UpdateFooter(node)
        end
    end

    local pal = Theme.GetPalette()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 6, 0)
    GameTooltip:SetText(node.name, pal.gold[1], pal.gold[2], pal.gold[3])
    if node.kind == "CURRENT" then
        GameTooltip:AddLine("You are currently here.", pal.blue[1], pal.blue[2], pal.blue[3])
    elseif node.kind == "KNOWN" then
        GameTooltip:AddLine("Discovered flight point", pal.ok[1], pal.ok[2], pal.ok[3])
        if State.previewMode then
            GameTooltip:AddLine("Preview mode — talk to a Flight Master to fly.", pal.mute[1], pal.mute[2], pal.mute[3])
        end
    elseif node.kind == "REACHABLE" then
        local hops = #node.hops
        if hops <= 1 then
            GameTooltip:AddLine("Direct flight", pal.ok[1], pal.ok[2], pal.ok[3])
        else
            local path = {}
            for i, hop in ipairs(node.hops) do
                if i == 1 and State.bySlot[hop[1]] then
                    path[#path + 1] = ShortNodeTitle(State.bySlot[hop[1]].name)
                end
                if State.bySlot[hop[2]] then
                    path[#path + 1] = ShortNodeTitle(State.bySlot[hop[2]].name)
                end
            end
            GameTooltip:AddLine(hops .. " hops: " .. table_concat(path, " -> "), pal.ink[1], pal.ink[2], pal.ink[3], true)
        end
        if dur and dur > 0 then
            local label = measured and "Flight Time:" or "Flight Time (est.):"
            GameTooltip:AddDoubleLine(label, FlightTimes.FormatDuration(dur),
                pal.dim[1], pal.dim[2], pal.dim[3], pal.gold[1], pal.gold[2], pal.gold[3])
            if stops and #stops > 0 then
                for i, stop in ipairs(stops) do
                    if stop.eta then
                        GameTooltip:AddDoubleLine("  " .. i .. ". " .. (stop.name or ""),
                            FlightTimes.FormatDuration(stop.eta),
                            pal.ink[1], pal.ink[2], pal.ink[3], pal.mute[1], pal.mute[2], pal.mute[3])
                    end
                end
            end
        end
        GameTooltip:AddDoubleLine("Cost:", Theme.FormatCoin(node.cost), pal.dim[1], pal.dim[2], pal.dim[3], 1, 1, 1)
        GameTooltip:AddLine(State.previewMode and "Preview mode — talk to a Flight Master to fly." or "Click to fly",
            pal.ok[1], pal.ok[2], pal.ok[3])
    else
        GameTooltip:AddLine("Unreachable from this flight master.", pal.mute[1], pal.mute[2], pal.mute[3])
    end
    GameTooltip:Show()
end

local function OnPinLeave(self)
    if State.hoveredSlot == (self.node and self.node.slot) then
        State.hoveredSlot = nil
        UI.RenderRoutes()
        UI.RefreshPinStyles()
        UI.UpdateFooter(nil)
    end
    if GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function OnPinClick(self)
    local node = self.node
    if not node then
        return
    end
    if State.previewMode then
        ns.Print("Preview flight destination: " .. node.name)
        return
    end
    if node.kind == "REACHABLE" and type(TakeTaxiNode) == "function" then
        local inCombat = (InCombatLockdown and InCombatLockdown())
            or (_G.UnitAffectingCombat and Safe.Flag(pcall(_G.UnitAffectingCombat, "player") and _G.UnitAffectingCombat("player")))
        if inCombat then
            if _G.UIErrorsFrame and _G.UIErrorsFrame.AddMessage then
                pcall(_G.UIErrorsFrame.AddMessage, _G.UIErrorsFrame, "You are in combat!", 1, 0.2, 0.2)
            end
            return
        end
        if FlightTimes then
            local dur, measured, stops = FlightTimes.GetRouteSummary(node, State.bySlot)
            local fromName
            for _, n in ipairs(State.nodes) do
                if n.kind == "CURRENT" then
                    fromName = n.name
                    break
                end
            end
            local hopChain = {}
            for _, hop in ipairs(node.hops) do
                local a = State.bySlot[hop[1]]
                local b = State.bySlot[hop[2]]
                if a and b then
                    hopChain[#hopChain + 1] = { a.name, b.name }
                end
            end
            FlightTimes.PrepareFlight({
                fromName = fromName,
                toName = node.name,
                duration = dur,
                measured = measured,
                hops = #node.hops,
                hopChain = (#hopChain > 0) and hopChain or nil,
                stops = stops,
            })
        end
        State.takingOff = true
        pcall(TakeTaxiNode, node.slot)
        if C_Timer and C_Timer.After then
            C_Timer.After(0.6, function()
                if State.takingOff then
                    State.takingOff = false
                    -- If TAXIMAP_CLOSED did not fire (e.g. insufficient money or combat), keep our Flight Map open and native TaxiFrame suppressed.
                    local taxiStillOpen = (_G.TaxiFrame and _G.TaxiFrame:IsShown()) or (_G.FlightMapFrame and _G.FlightMapFrame:IsShown())
                    if taxiStillOpen then
                        State.taxiOpen = true
                        SuppressNativeTaxiFrame()
                    elseif not State.taxiOpen and not (UI.frame and UI.frame:IsShown()) then
                        RestoreNativeTaxiFrame()
                    end
                end
            end)
        end
    end
end

local function AcquirePin(parent)
    local btn = table_remove(pinPool)
    if btn then
        if btn:GetParent() ~= parent then
            btn:SetParent(parent)
        end
        return btn
    end
    btn = CreateFrame("Button", nil, parent)
    local bootSz = Data.ScaleOverlayIcon(23)
    btn:SetSize(bootSz, bootSz)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")

    local lit = btn:CreateTexture(nil, "BACKGROUND")
    lit:SetPoint("CENTER", btn, "CENTER", 0, 0)
    lit:SetSize(Data.ScaleOverlayIcon(28), Data.ScaleOverlayIcon(28))
    lit:SetTexture(Data.ICON_ROOT .. "flight_lit.blp", "CLAMP", "CLAMP", "LINEAR")
    lit:Hide()
    btn.lit = lit

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetSize(bootSz, bootSz)
    icon:SetTexture(Data.ICON_ROOT .. "flight_crisp.tga", "CLAMP", "CLAMP", "LINEAR")
    if icon.SetSnapToPixelGrid then
        pcall(icon.SetSnapToPixelGrid, icon, true)
    end
    if icon.SetTexelSnappingBias then
        pcall(icon.SetTexelSnappingBias, icon, 0)
    end
    btn.icon = icon

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOP", btn, "BOTTOM", 0, -1)
    label:SetJustifyH("CENTER")
    label:SetShadowColor(0, 0, 0, 1)
    label:SetShadowOffset(1, -1)
    if label.SetFontObject then
        label:SetFontObject("GameFontHighlightSmall")
    end
    local font, _, flags = label:GetFont()
    if font then
        label:SetFont(font, 10, flags or "OUTLINE")
    end
    btn.label = label

    btn:SetScript("OnEnter", OnPinEnter)
    btn:SetScript("OnLeave", OnPinLeave)
    btn:SetScript("OnClick", OnPinClick)
    return btn
end

function UI.RefreshPinStyles()
    local pal = Theme.GetPalette()
    local scale = math_max(0.25, State.cam.scale)
    local vw, vh = ViewportSize()
    local bw, bh = Tiles.GetDimensions()
    local base = math_min(vw / math_max(1, bw), vh / math_max(1, bh))
    local zoomMult = scale / math_max(0.01, base)
    -- Mid boots (~22–23 at 1.0x before OVERLAY_ICON_SCALE): readable, not cluttered.
    local S = Data.OVERLAY_ICON_SCALE or 1.2
    local iconSz = math_floor(math_min(25 * S, math_max(19 * S, 20.0 * S + zoomMult * 2.5 * S)) + 0.5)
    if zoomMult >= 1.8 then
        iconSz = math_min(Data.ScaleOverlayIcon(26), iconSz + Data.ScaleOverlayIcon(2))
    end
    local db = ns.flightDB
    local showLabels = not db or db.showLabels ~= false
    local query = string_lower(State.searchQuery or "")
    local dense = zoomMult < 1.45
    local hovered = State.hoveredSlot and State.bySlot[State.hoveredSlot] or nil
    local hasHoverFocus = (hovered and hovered.kind == "REACHABLE") and true or false
    local transferSlots = RouteViz.transferSlots
    WipeTable(transferSlots)
    if hasHoverFocus and hovered.hops then
        for i = 1, #hovered.hops do
            local h = hovered.hops[i]
            if h[1] then transferSlots[h[1]] = true end
            if h[2] then transferSlots[h[2]] = true end
        end
    end

    for _, btn in ipairs(activePins) do
        local node = btn.node
        local vx, vy = CanvasToViewport(node.cx, node.cy)
        if vx < -28 or vx > (vw + 28) or vy < -28 or vy > (vh + 28) then
            btn:Hide()
        else
            local isHover = (node.slot == State.hoveredSlot)
            local isOnHoverRoute = hasHoverFocus and (node.kind == "CURRENT" or transferSlots[node.slot])
            local matches = NodeMatchesQuery(node, query)
            local hasQuery = (query ~= "")
            local pinSz = iconSz
            if node.kind == "DISTANT" then
                pinSz = math_max(Data.ScaleOverlayIcon(17), iconSz - Data.ScaleOverlayIcon(3))
            elseif isHover or node.kind == "CURRENT" or node.kind == "KNOWN" then
                pinSz = math_min(Data.ScaleOverlayIcon(26), iconSz + Data.ScaleOverlayIcon(2))
            end

            btn:Show()
            btn:SetScale(1)
            btn:SetSize(pinSz, pinSz)
            btn.icon:SetSize(pinSz, pinSz)
            btn.lit:SetSize(pinSz + Data.ScaleOverlayIcon(6), pinSz + Data.ScaleOverlayIcon(6))
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", UI.pinLayer, "TOPLEFT", math_floor(vx + 0.5), -math_floor(vy + 0.5))
            btn:SetFrameLevel(UI.pinLayer:GetFrameLevel() + (isHover and 24 or (isOnHoverRoute and 18 or (node.kind == "CURRENT" and 14 or 6))))

            local dimAlpha = 1.0
            if hasQuery and not matches then
                dimAlpha = 0.22
            elseif hasHoverFocus and not isOnHoverRoute then
                dimAlpha = 0.35
            end
            btn:SetAlpha(dimAlpha)

            if node.kind == "CURRENT" then
                btn.icon:SetVertexColor(1.00, 0.94, 0.58, 1.0)
                btn.lit:SetVertexColor(pal.blue[1], pal.blue[2], pal.blue[3], 0.90)
                btn.lit:Show()
                btn.label:SetTextColor(pal.blue[1], pal.blue[2], pal.blue[3])
            elseif node.kind == "REACHABLE" or node.kind == "KNOWN" then
                if isHover or (hasQuery and matches) then
                    btn.icon:SetVertexColor(1.00, 0.94, 0.58, 1.0)
                    btn.lit:SetVertexColor(pal.gold[1], pal.gold[2], pal.gold[3], 0.90)
                    btn.lit:Show()
                    btn.label:SetTextColor(pal.gold[1], pal.gold[2], pal.gold[3])
                elseif isOnHoverRoute then
                    btn.icon:SetVertexColor(1.00, 1.00, 1.00, 1.0)
                    btn.lit:SetVertexColor(0.478, 0.843, 0.941, 0.80)
                    btn.lit:Show()
                    btn.label:SetTextColor(1.0, 0.88, 0.35)
                else
                    btn.icon:SetVertexColor(1.00, 1.00, 1.00, 1.0)
                    btn.lit:Hide()
                    btn.label:SetTextColor(pal.ink[1], pal.ink[2], pal.ink[3])
                end
            else
                btn.icon:SetVertexColor(0.60, 0.66, 0.74, 0.78)
                btn.lit:Hide()
                btn.label:SetTextColor(pal.mute[1], pal.mute[2], pal.mute[3])
            end

            btn.label:SetText(ShortNodeTitle(node.name))
            btn.label:ClearAllPoints()
            -- Dense zoom: alternate side labels so boots don't sit on the name.
            local side = ((node.slot or 0) % 2 == 0) and 1 or -1
            local lx, ly = 0, 0
            if dense and not isHover then
                lx = side * (pinSz * 0.55 + 2)
                ly = -1
                if side > 0 then
                    btn.label:SetPoint("LEFT", btn, "RIGHT", 3, ly)
                    btn.label:SetJustifyH("LEFT")
                else
                    btn.label:SetPoint("RIGHT", btn, "LEFT", -3, ly)
                    btn.label:SetJustifyH("RIGHT")
                end
            else
                if vx < 40 then
                    lx = 40 - vx
                elseif vx > (vw - 40) then
                    lx = (vw - 40) - vx
                end
                if vy > (vh - 18) then
                    btn.label:SetPoint("BOTTOM", btn, "TOP", lx, 2)
                else
                    btn.label:SetPoint("TOP", btn, "BOTTOM", lx, -1)
                end
                btn.label:SetJustifyH("CENTER")
            end
            local showLabel = isHover or (hasQuery and matches)
                or (showLabels and node.kind ~= "DISTANT")
                or (showLabels and node.kind == "DISTANT" and zoomMult >= 1.7)
                or (showLabels and node.kind == "KNOWN")
            btn.label:SetShown(showLabel)
        end
    end
end

function UI.RebuildPins()
    for i = #activePins, 1, -1 do
        local btn = activePins[i]
        btn:Hide()
        btn.node = nil
        pinPool[#pinPool + 1] = btn
        activePins[i] = nil
    end
    if not UI.pinLayer then
        return
    end
    for _, node in ipairs(State.nodes) do
        local btn = AcquirePin(UI.pinLayer)
        btn.node = node
        btn:Show()
        activePins[#activePins + 1] = btn
    end
    UI.RefreshPinStyles()
    UI.RenderRoutes()
end

---------------------------------------------------------------------------
-- Smooth Camera (Zoom + Pan + Vignette)
---------------------------------------------------------------------------

local function ClampCamera(panX, panY, scale)
    local vw, vh = ViewportSize()
    local bw, bh = Tiles.GetDimensions()
    local cw, ch = bw * scale, bh * scale
    if cw > vw then
        panX = math_min(0, math_max(vw - cw, panX))
    else
        panX = (vw - cw) * 0.5
    end
    if ch > vh then
        panY = math_min(0, math_max(vh - ch, panY))
    else
        panY = (vh - ch) * 0.5
    end
    return panX, panY
end

-- light=true: transform only (used while the resize grip is dragged).
local function ApplyCamera(light)
    local cam = State.cam
    local canvas = Tiles.GetCanvas()
    if not canvas then
        return
    end
    local vw, vh = ViewportSize()
    canvas:SetScale(cam.scale)
    canvas:ClearAllPoints()
    canvas:SetPoint("TOPLEFT", UI.viewport, "TOPLEFT", cam.panX / cam.scale, -cam.panY / cam.scale)
    if UI.zoomText then
        local showZoom = not ns.flightDB or ns.flightDB.showZoom ~= false
        UI.zoomText:SetShown(showZoom)
        if showZoom then
            local bw, bh = Tiles.GetDimensions()
            local base = math_min(vw / math_max(1, bw), vh / math_max(1, bh))
            local rel = cam.scale / math_max(0.01, base)
            UI.zoomText:SetText(string_format("%.1fx", rel))
        end
    end
    if light then
        return
    end
    Tiles.UpdateVisibleTiles(vw, vh, cam.panX, cam.panY, cam.scale)
    UI.RefreshPinStyles()
    UI.RenderRoutes()
    if Transit then
        Transit.Refresh(cam, vw, vh)
    end
    if ns.FlightExtras then
        ns.FlightExtras.Refresh(cam, vw, vh)
    end
    if Quests then
        Quests.Refresh(cam, vw, vh)
    end
    if SeaDecor then
        SeaDecor.Refresh()
    end
    if Overlays then
        Overlays.Refresh(cam, vw, vh)
    end
end

local function StopGlide()
    State.cam.settled = true
    if UI.frame then
        UI.frame:SetScript("OnUpdate", nil)
    end
end

local function OnCameraUpdate(_, elapsed)
    local cam = State.cam
    if cam.settled then
        StopGlide()
        return
    end
    elapsed = Safe.Number(elapsed, 0.016) or 0.016
    local alpha = 1 - math_exp(-CONST.GLIDE_SPEED * math_min(0.05, elapsed))
    cam.scale = cam.scale + (cam.targetScale - cam.scale) * alpha
    cam.panX = cam.panX + (cam.targetPanX - cam.panX) * alpha
    cam.panY = cam.panY + (cam.targetPanY - cam.panY) * alpha
    cam.panX, cam.panY = ClampCamera(cam.panX, cam.panY, cam.scale)

    if math_abs(cam.targetScale - cam.scale) < 0.0015
        and math_abs(cam.targetPanX - cam.panX) < 0.4
        and math_abs(cam.targetPanY - cam.panY) < 0.4 then
        cam.scale = cam.targetScale
        cam.panX = cam.targetPanX
        cam.panY = cam.targetPanY
        StopGlide()
    end
    ApplyCamera()
end

local function StartGlide()
    State.cam.settled = false
    if UI.frame then
        UI.frame:SetScript("OnUpdate", OnCameraUpdate)
    end
end

-- Contain-fit a normalized Azeroth rect into the viewport.
function UI.ZoomToRect(u0, v0, u1, v1, pad, instant)
    local vw, vh = ViewportSize()
    local bw, bh = Tiles.GetDimensions()
    if bw <= 0 or bh <= 0 then
        return
    end
    pad = pad or 1.04
    u0 = Safe.Number(u0, 0) or 0
    v0 = Safe.Number(v0, 0) or 0
    u1 = Safe.Number(u1, 1) or 1
    v1 = Safe.Number(v1, 1) or 1
    if u1 < u0 then
        u0, u1 = u1, u0
    end
    if v1 < v0 then
        v0, v1 = v1, v0
    end

    -- Use min() so the whole target rect fits (contain), not cover.
    local base = math_min(vw / bw, vh / bh)
    if base <= 0 then
        base = 0.5
    end
    local cam = State.cam
    cam.minZoom = base
    cam.maxZoom = base * CONST.ZOOM_MAX_MULT

    local rw = math_max(0.01, (u1 - u0) * bw * pad)
    local rh = math_max(0.01, (v1 - v0) * bh * pad)
    local scale = math_min(vw / rw, vh / rh)
    scale = math_min(cam.maxZoom, math_max(cam.minZoom, scale))

    local cx = ((u0 + u1) * 0.5) * bw
    local cy = ((v0 + v1) * 0.5) * bh
    local panX, panY = ClampCamera(vw * 0.5 - cx * scale, vh * 0.5 - cy * scale, scale)

    cam.targetScale = scale
    cam.targetPanX = panX
    cam.targetPanY = panY
    if instant then
        cam.scale = scale
        cam.panX = panX
        cam.panY = panY
        StopGlide()
        ApplyCamera()
    else
        StartGlide()
    end
end

function UI.ZoomToWorld(instant)
    UI.ZoomToRect(0, 0, 1, 1, 1.0, instant)
end

function UI.ZoomToContinent(instant)
    local cont = Data.CONTINENTS[State.continentID]
    if cont and cont.notOnAzeroth then
        UI.ZoomToRect(0, 0, 1, 1, 1.0, instant)
        return
    end
    local ar = (Data.GetPaintedAzerothRect and Data.GetPaintedAzerothRect(State.continentID))
        or Data.GetAzerothRect(State.continentID)
    if ar then
        UI.ZoomToRect(ar.minX, ar.minY, ar.maxX, ar.maxY, 1.02, instant)
    else
        local x0, y0, x1, y1 = Tiles.GetContinentCanvasBounds(State.continentID)
        local bw, bh = Tiles.GetDimensions()
        UI.ZoomToRect(x0 / bw, y0 / bh, x1 / bw, y1 / bh, 1.02, instant)
    end
end

-- Landmass / canvas width÷height for window sizing.
local function ContinentAspect(continentID)
    local id = continentID or State.continentID
    local cont = Data.CONTINENTS[id]
    if cont and cont.notOnAzeroth then
        return 1.05
    end
    if cont and cont.layer and Data.LAYERS[cont.layer] then
        local lv = Data.LAYERS[cont.layer].levels[1]
        if lv then
            local a = lv[1] / math_max(1, lv[2])
            return math_min(CONST.CONT_MAX_ASPECT, math_max(CONST.CONT_MIN_ASPECT, a))
        end
    end
    if Tiles.GetCanvasAspect and (State.viewMode or "continent") == "continent" then
        local a = Tiles.GetCanvasAspect()
        if a and a > 0 then
            return math_min(CONST.CONT_MAX_ASPECT, math_max(CONST.CONT_MIN_ASPECT, a))
        end
    end
    return 0.63
end

local function ScreenBudget()
    local sw, sh = 1280, 800
    if UIParent and UIParent.GetWidth then
        sw = Safe.Width(UIParent, sw) or sw
        sh = Safe.Height(UIParent, sh) or sh
    end
    -- Tall continent frames may use most of the screen height; keep width modest.
    return math_min(CONST.MAX_W, sw * 0.42), math_min(CONST.MAX_H, sh * 0.90)
end

-- Preferred outer window size: approved tall continent default; wider world view.
function UI.GetPreferredWindowSize(viewMode, continentID)
    local mode = viewMode or State.viewMode or "continent"
    local maxW, maxH = ScreenBudget()
    local chrome = CONST.TITLE_H + CONST.FOOT_H
    if mode == "world" then
        local w = math_min(maxW * 1.35, math_max(CONST.MIN_W, CONST.WORLD_W))
        local h = math_min(maxH, math_max(420, CONST.WORLD_H))
        w = math_min(CONST.MAX_W, w)
        return math_floor(w + 0.5), math_floor(h + 0.5)
    end
    local aspect = ContinentAspect(continentID)
    -- Lock the approved width, derive height from continent art aspect so 1.0x fills.
    local w = math_min(maxW, CONST.CONT_W)
    local viewportH = w / math_max(0.01, aspect)
    local h = viewportH + chrome
    if h > maxH then
        h = maxH
        viewportH = math_max(1, h - chrome)
        w = viewportH * aspect
    elseif h < CONST.CONT_H and (viewportH + chrome) <= maxH then
        -- Prefer the approved height when screen allows.
        h = math_min(maxH, CONST.CONT_H)
        viewportH = math_max(1, h - chrome)
        w = viewportH * aspect
        if w > maxW then
            w = maxW
            viewportH = w / math_max(0.01, aspect)
            h = viewportH + chrome
        end
    end
    w = math_min(maxW, math_max(CONST.MIN_W, w))
    h = math_min(maxH, math_max(CONST.MIN_H, h))
    return math_floor(w + 0.5), math_floor(h + 0.5)
end

function UI.ApplyPreferredWindowSize()
    local f = UI.frame
    if not f then
        return false
    end
    local mode = State.viewMode or (ns.flightDB and ns.flightDB.viewMode) or "continent"
    local w, h = UI.GetPreferredWindowSize(mode, State.continentID)
    local curW = Safe.Width(f)
    local curH = Safe.Height(f)
    if curW and curH and math_abs(curW - w) < 2 and math_abs(curH - h) < 2 then
        return false
    end
    -- Keep the window centered on its current center while resizing.
    local cx, cy
    if f.GetCenter then
        local ok, x, y = pcall(f.GetCenter, f)
        if ok then
            cx, cy = Safe.Number(x), Safe.Number(y)
        end
    end
    State._ignoreSizeFit = true
    f:SetSize(w, h)
    if cx and cy and f.ClearAllPoints and f.SetPoint then
        f:ClearAllPoints()
        f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx, cy)
    end
    State._ignoreSizeFit = nil
    local db = ns.flightDB
    if db then
        db.width = w
        db.height = h
    end
    return true
end

function UI.ResetView(instant, refitWindow)
    if refitWindow then
        UI.ApplyPreferredWindowSize()
    end
    if Overlays and Overlays.GetDetailMap and Overlays.GetDetailMap() then
        Overlays.CloseDetail()
        Tiles.SetMap(State.continentID, State.viewMode)
    end
    local mode = State.viewMode or Tiles.GetViewMode() or "continent"
    if mode == "world" then
        UI.ZoomToWorld(instant)
    else
        UI.ZoomToContinent(instant)
    end
end

-- Camera-only re-fit used while dragging the resize grip (no tile/route rebuild).
local function LightRefitView()
    local vw, vh = ViewportSize()
    local bw, bh = Tiles.GetDimensions()
    if bw <= 0 or bh <= 0 or vw <= 0 or vh <= 0 then
        return
    end
    local cont = Data.CONTINENTS[State.continentID]
    local mode = State.viewMode or Tiles.GetViewMode() or "continent"
    local u0, v0, u1, v1 = 0, 0, 1, 1
    local pad = 1.0
    if mode ~= "world" and not (cont and cont.notOnAzeroth) then
        local ar = (Data.GetPaintedAzerothRect and Data.GetPaintedAzerothRect(State.continentID))
            or Data.GetAzerothRect(State.continentID)
        if ar then
            u0, v0, u1, v1 = ar.minX, ar.minY, ar.maxX, ar.maxY
            pad = 1.02
        end
    end
    local base = math_min(vw / bw, vh / bh)
    if base <= 0 then
        base = 0.5
    end
    local cam = State.cam
    cam.minZoom = base
    cam.maxZoom = base * CONST.ZOOM_MAX_MULT
    local rw = math_max(0.01, (u1 - u0) * bw * pad)
    local rh = math_max(0.01, (v1 - v0) * bh * pad)
    local scale = math_min(vw / rw, vh / rh)
    scale = math_min(cam.maxZoom, math_max(cam.minZoom, scale))
    local cx = ((u0 + u1) * 0.5) * bw
    local cy = ((v0 + v1) * 0.5) * bh
    local panX, panY = ClampCamera(vw * 0.5 - cx * scale, vh * 0.5 - cy * scale, scale)
    cam.scale, cam.targetScale = scale, scale
    cam.panX, cam.targetPanX = panX, panX
    cam.panY, cam.targetPanY = panY, panY
    ApplyCamera(true)
end

function UI.FollowPlayer()
    UI.FollowUnit(State.followUnit or "player")
end

function UI.FollowUnit(unit)
    unit = unit or "player"
    local cx, cy = Tiles.UnitCanvasPos(unit)
    if not (cx and cy and UI.viewport) then
        return
    end
    local vw, vh = ViewportSize()
    local cam = State.cam
    local panX, panY = ClampCamera(vw * 0.5 - cx * cam.scale, vh * 0.5 - cy * cam.scale, cam.scale)
    if math_abs(panX - cam.panX) < 0.6 and math_abs(panY - cam.panY) < 0.6 then
        return
    end
    cam.panX, cam.targetPanX = panX, panX
    cam.panY, cam.targetPanY = panY, panY
    ApplyCamera()
end

function UI.CenterOnNode(node, zoomMult, instant)
    if not node then
        return
    end
    local vw, vh = ViewportSize()
    local bw, bh = Tiles.GetDimensions()
    local base = math_min(vw / math_max(1, bw), vh / math_max(1, bh))
    local cam = State.cam
    cam.minZoom = base
    cam.maxZoom = base * CONST.ZOOM_MAX_MULT
    local nextScale = math_min(cam.maxZoom, math_max(cam.minZoom, base * (zoomMult or 2.2)))
    local px, py = ClampCamera(vw * 0.5 - node.cx * nextScale, vh * 0.5 - node.cy * nextScale, nextScale)
    cam.targetScale = nextScale
    cam.targetPanX = px
    cam.targetPanY = py
    if instant then
        cam.scale = nextScale
        cam.panX = px
        cam.panY = py
        StopGlide()
        ApplyCamera()
    else
        StartGlide()
    end
end

local function ViewportCursorLocal()
    local cx, cy = Safe.Cursor()
    local vp = UI.viewport
    if not (cx and cy and vp and vp.GetLeft and vp.GetTop and vp.GetEffectiveScale) then
        return nil, nil
    end
    local es = Safe.Number(vp:GetEffectiveScale(), 1) or 1
    local left = Safe.Number(vp:GetLeft())
    local top = Safe.Number(vp:GetTop())
    if not (left and top and es > 0) then
        return nil, nil
    end
    return (cx / es) - left, top - (cy / es)
end

local function ZoomAtCursor(mult, mx, my)
    local cam = State.cam
    local vw, vh = ViewportSize()
    mx = mx or (vw * 0.5)
    my = my or (vh * 0.5)
    local newScale = math_min(cam.maxZoom, math_max(cam.minZoom, cam.targetScale * mult))
    local canvasX = (mx - cam.targetPanX) / cam.targetScale
    local canvasY = (my - cam.targetPanY) / cam.targetScale
    local newPanX, newPanY = ClampCamera(mx - canvasX * newScale, my - canvasY * newScale, newScale)
    cam.targetScale = newScale
    cam.targetPanX = newPanX
    cam.targetPanY = newPanY
    StartGlide()
end

---------------------------------------------------------------------------
-- Window Construction & Chrome Styling
---------------------------------------------------------------------------

local function PaintBox(frame, bg, edge)
    if not frame._xFill then
        frame._xFill = frame:CreateTexture(nil, "BACKGROUND")
        frame._xFill:SetAllPoints()
    end
    frame._xFill:SetColorTexture(bg[1], bg[2], bg[3], bg[4] or 1)
    if not frame._xEdges then
        frame._xEdges = {}
        local specs = {
            { "TOPLEFT", "TOPRIGHT", true },
            { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false },
            { "TOPRIGHT", "BOTTOMRIGHT", false },
        }
        for i, sp in ipairs(specs) do
            local line = frame:CreateTexture(nil, "BORDER")
            line:SetPoint(sp[1], frame, sp[1], 0, 0)
            line:SetPoint(sp[2], frame, sp[2], 0, 0)
            if sp[3] then
                line:SetHeight(1)
            else
                line:SetWidth(1)
            end
            frame._xEdges[i] = line
        end
    end
    for i = 1, 4 do
        frame._xEdges[i]:SetColorTexture(edge[1], edge[2], edge[3], edge[4] or 1)
    end
end

local function MakeToolbarButton(parent, width, textLabel, signName, tipTitle, tipDesc, onClick)
    local btn = CreateFrame("Button", nil, parent)
    btn:SetSize(width, 20)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
    PaintBox(btn, { 0.14, 0.10, 0.06, 0.9 }, { 0.5, 0.38, 0.18, 0.9 })
    btn._baseW = width

    if signName then
        local ic = btn:CreateTexture(nil, "ARTWORK")
        ic:SetSize(12, 12)
        if textLabel then
            ic:SetPoint("LEFT", btn, "LEFT", 5, 0)
        else
            ic:SetPoint("CENTER", btn, "CENTER", 0, 0)
        end
        Theme.SetSign(ic, signName)
        btn.signTex = ic
    end
    if textLabel then
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("CENTER", btn, "CENTER", signName and 6 or 0, 0)
        fs:SetText(textLabel)
        btn.text = fs
    end

    btn:SetScript("OnEnter", function(self)
        local pal = Theme.GetPalette()
        PaintBox(self, self._active and pal.btnActive or pal.btnHover, pal.edgeHi)
        if tipTitle then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOM", 0, -4)
            GameTooltip:SetText(tipTitle, pal.gold[1], pal.gold[2], pal.gold[3])
            if tipDesc then
                GameTooltip:AddLine(tipDesc, pal.ink[1], pal.ink[2], pal.ink[3], true)
            end
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function(self)
        UI.RefreshToolbarButton(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnClick", onClick)
    return btn
end

function UI.RefreshToolbarButton(btn)
    if not btn then
        return
    end
    local pal = Theme.GetPalette()
    PaintBox(btn, btn._active and pal.btnActive or pal.btn, btn._active and pal.edgeHi or pal.edge)
    if btn.text then
        local c = btn._active and pal.gold or pal.ink
        btn.text:SetTextColor(c[1], c[2], c[3])
    end
    if btn.signTex then
        local c = btn._active and pal.gold or pal.dim
        btn.signTex:SetVertexColor(c[1], c[2], c[3], 1)
    end
end

-- Flight-master window uses the same kind of header as the default world map:
-- portrait, title, a map dropdown, search, and the red close button.
function UI.ApplyBlizzardChrome(f, titleBar, titleText, closeBtn, searchBox)
    if not f or f._blizzardChrome then
        return
    end
    f._blizzardChrome = true

    titleText:ClearAllPoints()
    titleText:SetPoint("LEFT", titleBar, "LEFT", 8, 0)
    titleText:SetFontObject("GameFontNormal")

    if closeBtn then
        closeBtn:Hide()
    end
    local close = CreateFrame("Button", nil, titleBar, "UIPanelCloseButton")
    close:SetPoint("RIGHT", titleBar, "RIGHT", 4, 0)
    close:SetScript("OnClick", function()
        f:Hide()
    end)
    f._blizzClose = close

    for _, btn in ipairs({ UI.themeBtn, UI.questsBtn, UI.transitBtn, UI.routesBtn, UI.labelsBtn }) do
        if btn then
            btn:Hide()
        end
    end
    if UI.viewBtn then
        local previous = UI.viewBtn
        local blizzView = CreateFrame("Button", nil, titleBar, "UIPanelButtonTemplate")
        blizzView:SetSize(92, 22)
        blizzView:SetPoint("RIGHT", close, "LEFT", -2, 0)
        blizzView:SetText("Continent")
        blizzView:SetScript("OnClick", previous:GetScript("OnClick"))
        previous:Hide()
        UI.viewBtn = blizzView
    end
    if UI.resetBtn then
        UI.resetBtn:Hide()
    end
    if searchBox then
        searchBox:ClearAllPoints()
        searchBox:SetSize(120, 20)
        if UI.viewBtn then
            searchBox:SetPoint("RIGHT", UI.viewBtn, "LEFT", -8, 0)
        else
            searchBox:SetPoint("RIGHT", close, "LEFT", -8, 0)
        end
        local left = searchBox:CreateTexture(nil, "BACKGROUND")
        left:SetTexture("Interface\\Common\\Common-Input-Border")
        left:SetSize(8, 20)
        left:SetPoint("LEFT", searchBox, "LEFT", -5, 0)
        left:SetTexCoord(0, 0.0625, 0, 0.625)
        local right = searchBox:CreateTexture(nil, "BACKGROUND")
        right:SetTexture("Interface\\Common\\Common-Input-Border")
        right:SetSize(8, 20)
        right:SetPoint("RIGHT", searchBox, "RIGHT", 0, 0)
        right:SetTexCoord(0.9375, 1, 0, 0.625)
        local mid = searchBox:CreateTexture(nil, "BACKGROUND")
        mid:SetTexture("Interface\\Common\\Common-Input-Border")
        mid:SetPoint("TOPLEFT", left, "TOPRIGHT", 0, 0)
        mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT", 0, 0)
        mid:SetTexCoord(0.0625, 0.9375, 0, 0.625)
        searchBox._blizzInput = true
        if searchBox._fill then
            searchBox._fill:Hide()
        end
        if searchBox._edge then
            searchBox._edge:Hide()
        end
        titleText:SetPoint("RIGHT", searchBox, "LEFT", -8, 0)
    end

    local menu = CreateFrame("Frame", nil, f)
    menu:SetSize(180, 148)
    menu:SetFrameStrata("DIALOG")
    menu:SetPoint("TOPRIGHT", UI.viewBtn or close, "BOTTOMRIGHT", 0, -2)
    menu:EnableMouse(true)
    menu:Hide()
    local menuBg = menu:CreateTexture(nil, "BACKGROUND")
    menuBg:SetAllPoints()
    menuBg:SetColorTexture(0.05, 0.04, 0.03, 0.96)
    local items = {
        { text = "Flight point names", key = "showLabels" },
        { text = "Flight routes", key = "showRoutes" },
        { text = "Boats and zeppelins", key = "showTransit" },
        { text = "Quest markers", key = "showQuests" },
        { text = "Warm / Black window", key = "theme" },
        { text = "Settings...", key = "settings" },
    }
    for i, item in ipairs(items) do
        local row = CreateFrame("Button", nil, menu)
        row:SetSize(168, 20)
        row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
        local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", 4, 0)
        label:SetText(item.text)
        row:SetScript("OnClick", function()
            local db = ns.flightDB
            if item.key == "theme" then
                db.theme = (Theme.ResolveLook() == "black") and "warm" or "black"
            elseif item.key == "settings" then
                menu:Hide()
                if ns.MapSettings then
                    ns.MapSettings.Toggle()
                end
                return
            elseif item.key == "showQuests" then
                db.showQuests = db.showQuests == false
                if Quests and db.showQuests then
                    Quests.Scan()
                end
            else
                db[item.key] = db[item.key] == false
            end
            UI.ApplyTheme()
        end)
    end
    local menuBtn = CreateFrame("Button", nil, titleBar)
    menuBtn:SetSize(22, 22)
    menuBtn:SetPoint("RIGHT", searchBox or UI.viewBtn or close, "LEFT", -6, 0)
    local menuTex = menuBtn:CreateTexture(nil, "ARTWORK")
    menuTex:SetAllPoints()
    menuTex:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
    menuBtn:SetScript("OnClick", function()
        menu:SetShown(not menu:IsShown())
    end)
    f._mapMenu = menu
    titleText:SetPoint("RIGHT", menuBtn, "LEFT", -8, 0)
end

function UI.ApplyTheme()
    local f = UI.frame
    if not f then
        return
    end
    local pal = Theme.GetPalette()
    f._backingTex:SetColorTexture(pal.backing[1], pal.backing[2], pal.backing[3], pal.backing[4])
    Theme.ApplyGradient(f._titleGrad, "VERTICAL", pal.bot, pal.top)
    f._titleLine:SetColorTexture(pal.line[1], pal.line[2], pal.line[3], pal.line[4])
    f._footBg:SetColorTexture(pal.foot[1], pal.foot[2], pal.foot[3], pal.foot[4])
    f._footLine:SetColorTexture(pal.footLine[1], pal.footLine[2], pal.footLine[3], pal.footLine[4])

    UI.titleText:SetTextColor(pal.ink[1], pal.ink[2], pal.ink[3])
    UI.footerText:SetTextColor(pal.ink[1], pal.ink[2], pal.ink[3])
    UI.zoomText:SetTextColor(pal.gold[1], pal.gold[2], pal.gold[3])

    if UI.searchBox then
        if not UI.searchBox._blizzInput then
            PaintBox(UI.searchBox, pal.sunk, pal.edge)
        end
        UI.searchBox:SetTextColor(1, 1, 1)
    end
    if UI.themeBtn and UI.themeBtn.text then
        local look = (pal.look == "black") and "Black" or "Warm"
        UI.themeBtn.text:SetText(look)
        UI.themeBtn._active = (look == "Black")
    end
    if UI.viewBtn then
        local mode = State.viewMode or ((ns.flightDB and ns.flightDB.viewMode == "world") and "world" or "continent")
        local label = (mode == "world") and "Azeroth" or "Continent"
        if UI.viewBtn.text then
            UI.viewBtn.text:SetText(label)
            UI.viewBtn._active = (mode == "world")
        elseif UI.viewBtn.SetText then
            UI.viewBtn:SetText(label)
        end
    end
    if UI.searchBox and UI.searchBox._hint then
        local raw = Safe.String(UI.searchBox:GetText(), "") or ""
        UI.searchBox._hint:SetShown(raw == "" and not UI.searchBox:HasFocus())
    end
    if UI.labelsBtn then
        UI.labelsBtn._active = not ns.flightDB or ns.flightDB.showLabels ~= false
    end
    if UI.routesBtn then
        UI.routesBtn._active = not ns.flightDB or ns.flightDB.showRoutes ~= false
    end
    if UI.transitBtn then
        UI.transitBtn._active = not ns.flightDB or ns.flightDB.showTransit ~= false
    end
    if UI.questsBtn then
        UI.questsBtn._active = not ns.flightDB or ns.flightDB.showQuests ~= false
    end
    for _, btn in ipairs(UI.toolButtons or {}) do
        UI.RefreshToolbarButton(btn)
    end
    UI.RefreshPinStyles()
    UI.RenderRoutes()
    if Transit then
        local vw, vh = ViewportSize()
        Transit.Refresh(State.cam, vw, vh)
    end
    if ns.FlightExtras then
        local vw, vh = ViewportSize()
        ns.FlightExtras.Refresh(State.cam, vw, vh)
    end
    if Quests then
        local vw, vh = ViewportSize()
        Quests.Refresh(State.cam, vw, vh)
    end
    if SeaDecor then
        SeaDecor.Refresh()
    end
    if Overlays then
        local vw, vh = ViewportSize()
        Overlays.Refresh(State.cam, vw, vh)
    end
    if Guide then
        Guide.Refresh()
    end
    if UI.vpOcean then
        if Tiles.GetSeaStyle and Tiles.GetSeaStyle() == "parchment" and Tiles.GetDisplayMapID and (Tiles.GetDisplayMapID() == 947 or Tiles.GetDisplayMapID() == 1414 or Tiles.GetDisplayMapID() == 1415) then
            UI.vpOcean:SetColorTexture(0.72, 0.62, 0.42, 1)
        else
            UI.vpOcean:SetColorTexture(0.04, 0.08, 0.12, 1)
        end
    end
    UI.UpdateFooter(State.hoveredSlot and State.bySlot[State.hoveredSlot] or nil)
end

function UI.UpdateFooter(node)
    if UI.footerText then
        UI.footerText:SetText(FormatFooterForNode(node))
    end
end

local function SaveWindowBounds()
    local f = UI.frame
    local db = ns.flightDB
    if not (f and db) then
        return
    end
    local w = Safe.Width(f)
    local h = Safe.Height(f)
    if w and h then
        db.width = math_floor(w + 0.5)
        db.height = math_floor(h + 0.5)
    end
    if f.GetPoint then
        local ok, pt, _, relPt, x, y = pcall(f.GetPoint, f, 1)
        pt = ok and Safe.String(pt) or nil
        relPt = ok and Safe.String(relPt) or nil
        x = ok and Safe.Number(x) or nil
        y = ok and Safe.Number(y) or nil
        if pt and relPt and x and y then
            db.pos = { pt, relPt, math_floor(x + 0.5), math_floor(y + 0.5) }
        end
    end
end

function UI.CreateWindow()
    if UI.frame then
        return UI.frame
    end
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)

    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local okFrame, created = pcall(CreateFrame, "Frame", "XiusMapsFlightFrame", UIParent, template)
    local f = (okFrame and created) or CreateFrame("Frame", "XiusMapsFlightFrame", UIParent)
    local initMode = (db.viewMode == "world") and "world" or "continent"
    local initW, initH = UI.GetPreferredWindowSize(initMode, State.continentID or 1415)
    f:SetSize(initW, initH)
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(40)
    f:SetClampedToScreen(true)
    f:SetMovable(true)
    f:SetResizable(true)
    if f.SetResizeBounds then
        f:SetResizeBounds(CONST.MIN_W, CONST.MIN_H, CONST.MAX_W, CONST.MAX_H)
    elseif f.SetMinResize then
        f:SetMinResize(CONST.MIN_W, CONST.MIN_H)
        if f.SetMaxResize then
            f:SetMaxResize(CONST.MAX_W, CONST.MAX_H)
        end
    end
    if f.SetDontSavePosition then
        pcall(f.SetDontSavePosition, f, true)
    end
    if f.SetUserPlaced then
        pcall(f.SetUserPlaced, f, false)
    end
    if type(db.pos) == "table" and db.pos[1] and db.pos[3] and db.pos[4] then
        f:SetPoint(db.pos[1], UIParent, db.pos[2] or db.pos[1], db.pos[3], db.pos[4])
    else
        f:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
    f:EnableMouse(true)
    f:Hide()
    UI.frame = f
    if f.SetBackdrop then
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(f)
        end
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 32,
            insets = { left = 11, right = 12, top = 12, bottom = 11 },
        })
        f:SetBackdropColor(0, 0, 0, 0.92)
        f:SetBackdropBorderColor(1, 1, 1, 1)
    end

    if type(_G.UISpecialFrames) == "table" then
        table_insert(_G.UISpecialFrames, "XiusMapsFlightFrame")
    end

    -- 5-layer soft outer drop shadow + dark parchment/black backing
    local backing = f:CreateTexture(nil, "BACKGROUND", nil, 0)
    backing:SetAllPoints()
    f._backingTex = backing
    for i = 1, 5 do
        local sh = f:CreateTexture(nil, "BACKGROUND", nil, -8 + i)
        sh:SetColorTexture(0, 0, 0, i == 5 and 1 or 0.12)
        local out = (i == 5) and 1 or (6 - i)
        sh:SetPoint("TOPLEFT", -out, out)
        sh:SetPoint("BOTTOMRIGHT", out, -out)
    end

    -- Title bar: title left, tidy control groups on the right.
    local titleBar = CreateFrame("Frame", nil, f)
    titleBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    titleBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -12)
    titleBar:SetHeight(32)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function()
        f:StartMoving()
    end)
    titleBar:SetScript("OnDragStop", function()
        f:StopMovingOrSizing()
        if f.SetUserPlaced then
            pcall(f.SetUserPlaced, f, false)
        end
        SaveWindowBounds()
    end)
    f._titleGrad = titleBar:CreateTexture(nil, "BACKGROUND")
    f._titleGrad:SetAllPoints()
    f._titleLine = titleBar:CreateTexture(nil, "ARTWORK")
    f._titleLine:SetPoint("BOTTOMLEFT")
    f._titleLine:SetPoint("BOTTOMRIGHT")
    f._titleLine:SetHeight(1)

    local titleText = titleBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    titleText:SetPoint("LEFT", titleBar, "LEFT", 10, 0)
    titleText:SetJustifyH("LEFT")
    if titleText.SetWordWrap then
        titleText:SetWordWrap(false)
    end
    titleText:SetText("Eastern Kingdoms")
    UI.titleText = titleText

    local closeBtn = MakeToolbarButton(titleBar, 18, nil, "cross", "Close", "Close the Flight Map", function()
        f:Hide()
    end)
    closeBtn:SetPoint("RIGHT", titleBar, "RIGHT", -6, 0)

    local themeBtn = MakeToolbarButton(titleBar, 40, "Warm", nil, "Theme", "Toggle window theme: Warm / Black", function()
        local cur = Theme.ResolveLook()
        ns.flightDB.theme = (cur == "black") and "warm" or "black"
        UI.ApplyTheme()
    end)
    themeBtn:SetPoint("RIGHT", closeBtn, "LEFT", -3, 0)
    UI.themeBtn = themeBtn

    local viewBtn = MakeToolbarButton(titleBar, 48, "World", nil, "Map View", "Switch between continent map and full Azeroth", function()
        local cur = State.viewMode or ((ns.flightDB.viewMode == "world") and "world" or "continent")
        local nextMode = (cur == "world") and "continent" or "world"
        ns.flightDB.viewMode = nextMode
        State.viewMode = nextMode
        ns.OpenFlightMap(State.continentID, State.previewMode)
    end)
    viewBtn:SetPoint("RIGHT", themeBtn, "LEFT", -6, 0)
    UI.viewBtn = viewBtn

    -- Layer toggles (grouped, tighter labels).
    local questsBtn = MakeToolbarButton(titleBar, 40, "Quests", nil, "Quest Markers", "Toggle quest markers on the flight map", function()
        ns.flightDB.showQuests = (ns.flightDB.showQuests == false) and true or false
        if Quests and ns.flightDB.showQuests then
            Quests.Scan()
        end
        UI.ApplyTheme()
    end)
    questsBtn:SetPoint("RIGHT", viewBtn, "LEFT", -8, 0)
    UI.questsBtn = questsBtn

    local transitBtn = MakeToolbarButton(titleBar, 42, "Transit", nil, "Boats & Zeppelins", "Toggle boat, zeppelin, and Deeprun Tram routes", function()
        ns.flightDB.showTransit = (ns.flightDB.showTransit == false) and true or false
        UI.ApplyTheme()
    end)
    transitBtn:SetPoint("RIGHT", questsBtn, "LEFT", -2, 0)
    UI.transitBtn = transitBtn

    local routesBtn = MakeToolbarButton(titleBar, 40, "Routes", nil, "Flight Routes", "Toggle flight route lines", function()
        ns.flightDB.showRoutes = (ns.flightDB.showRoutes == false) and true or false
        UI.ApplyTheme()
    end)
    routesBtn:SetPoint("RIGHT", transitBtn, "LEFT", -2, 0)
    UI.routesBtn = routesBtn

    local labelsBtn = MakeToolbarButton(titleBar, 40, "Names", nil, "Node Labels", "Toggle flight point name labels", function()
        ns.flightDB.showLabels = (ns.flightDB.showLabels == false) and true or false
        UI.ApplyTheme()
    end)
    labelsBtn:SetPoint("RIGHT", routesBtn, "LEFT", -2, 0)
    UI.labelsBtn = labelsBtn

    local resetBtn = MakeToolbarButton(titleBar, 18, nil, "reset", "Reset View", "Restore default size and 1.0x continent fit", function()
        UI.ResetView(false, true)
    end)
    resetBtn:SetPoint("RIGHT", labelsBtn, "LEFT", -8, 0)
    UI.resetBtn = resetBtn

    local searchBox = CreateFrame("EditBox", nil, titleBar)
    searchBox:SetSize(78, 18)
    searchBox:SetPoint("RIGHT", resetBtn, "LEFT", -4, 0)
    searchBox:SetAutoFocus(false)
    searchBox:SetFontObject("GameFontHighlightSmall")
    searchBox:SetTextInsets(16, 4, 0, 0)
    searchBox:SetText("")
    local searchIcon = searchBox:CreateTexture(nil, "OVERLAY")
    searchIcon:SetSize(10, 10)
    searchIcon:SetPoint("LEFT", searchBox, "LEFT", 3, 0)
    Theme.SetSign(searchIcon, "search", { 0.7, 0.65, 0.55, 0.9 })
    local searchHint = searchBox:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    searchHint:SetPoint("LEFT", searchBox, "LEFT", 16, 0)
    searchHint:SetText("Search")
    searchBox._hint = searchHint
    local function RefreshSearchHint(box)
        local raw = Safe.String(box:GetText(), "") or ""
        if box._hint then
            box._hint:SetShown(raw == "" and not box:HasFocus())
        end
    end
    searchBox:SetScript("OnTextChanged", function(self)
        local raw = Safe.String(self:GetText(), "") or ""
        State.searchQuery = raw
        RefreshSearchHint(self)
        UI.RefreshPinStyles()
    end)
    searchBox:SetScript("OnEditFocusGained", function(self)
        RefreshSearchHint(self)
    end)
    searchBox:SetScript("OnEditFocusLost", function(self)
        RefreshSearchHint(self)
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
        RefreshSearchHint(self)
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        local q = string_lower(Safe.String(self:GetText(), "") or "")
        if q == "" then
            return
        end
        local matches = {}
        for _, node in ipairs(State.nodes) do
            if NodeMatchesQuery(node, q) then
                matches[#matches + 1] = node
            end
        end
        if #matches == 1 then
            UI.CenterOnNode(matches[1], 2.8, false)
            State.hoveredSlot = matches[1].slot
            UI.RenderRoutes()
            UI.RefreshPinStyles()
            UI.UpdateFooter(matches[1])
        elseif #matches > 1 then
            UI.CenterOnNode(matches[1], 2.0, false)
        end
    end)
    UI.searchBox = searchBox

    -- Title yields space to the control strip (no overlap / leftover mash).
    titleText:SetPoint("RIGHT", searchBox, "LEFT", -10, 0)

    UI.toolButtons = { closeBtn, themeBtn, viewBtn, questsBtn, transitBtn, routesBtn, labelsBtn, resetBtn }
    UI.ApplyBlizzardChrome(f, titleBar, titleText, closeBtn, searchBox)

    -- Footer Bar
    local foot = CreateFrame("Frame", nil, f)
    foot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 12, 11)
    foot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -12, 11)
    foot:SetHeight(CONST.FOOT_H)
    f._footBg = foot:CreateTexture(nil, "BACKGROUND")
    f._footBg:SetAllPoints()
    f._footLine = foot:CreateTexture(nil, "ARTWORK")
    f._footLine:SetPoint("TOPLEFT")
    f._footLine:SetPoint("TOPRIGHT")
    f._footLine:SetHeight(1)

    local footerText = foot:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    footerText:SetPoint("LEFT", foot, "LEFT", 10, 0)
    footerText:SetPoint("RIGHT", foot, "RIGHT", -68, 0)
    footerText:SetJustifyH("LEFT")
    if footerText.SetWordWrap then
        footerText:SetWordWrap(false)
    end
    UI.footerText = footerText

    local zoomText = foot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    zoomText:SetPoint("RIGHT", foot, "RIGHT", -22, 0)
    zoomText:SetJustifyH("RIGHT")
    zoomText:SetText("1.0x")
    UI.zoomText = zoomText

    -- Clipped Map Viewport with Canvas + Vignette
    local viewport = CreateFrame("Frame", nil, f)
    viewport:SetPoint("TOPLEFT", titleBar, "BOTTOMLEFT", 0, 0)
    viewport:SetPoint("BOTTOMRIGHT", foot, "TOPRIGHT", 0, 0)
    if viewport.SetClipsChildren then
        viewport:SetClipsChildren(true)
    end
    viewport:EnableMouse(true)
    viewport:EnableMouseWheel(true)
    local vpOcean = viewport:CreateTexture(nil, "BACKGROUND", nil, -5)
    vpOcean:SetAllPoints()
    vpOcean:SetColorTexture(0.04, 0.08, 0.12, 1)
    UI.vpOcean = vpOcean
    UI.viewport = viewport

    local canvas = Tiles.Init(viewport)
    if Transit then
        Transit.Init(viewport)
    end
    if ns.FlightExtras then
        ns.FlightExtras.Init(viewport)
    end
    if Quests then
        Quests.Init(viewport)
    end
    if SeaDecor then
        SeaDecor.Init(viewport)
    end
    if Overlays then
        Overlays.Init(viewport)
    end
    if Guide then
        Guide.Init(f, viewport)
    end
    local routeLayer = CreateFrame("Frame", nil, viewport)
    routeLayer:SetAllPoints(viewport)
    routeLayer:SetFrameLevel(viewport:GetFrameLevel() + 20)
    routeLayer:EnableMouse(false)
    routeLayer._flightAcc = 0
    routeLayer._tickerActive = false
    routeLayer._flightOnUpdate = function(self, elapsed)
        if not (FlightTimes and FlightTimes.IsFlying and FlightTimes.IsFlying()) then
            SyncRouteFlightTicker(false)
            return
        end
        if not (UI.frame and UI.frame:IsShown()) then
            return
        end
        self._flightAcc = (self._flightAcc or 0) + (Safe.Number(elapsed, 0.016) or 0.016)
        if self._flightAcc < 0.08 then
            return
        end
        self._flightAcc = 0
        UI.RenderRoutes()
    end
    UI.routeLayer = routeLayer

    local pinLayer = CreateFrame("Frame", nil, viewport)
    pinLayer:SetAllPoints(viewport)
    pinLayer:SetFrameLevel(viewport:GetFrameLevel() + 25)
    pinLayer:EnableMouse(false)
    UI.pinLayer = pinLayer

    -- 4-edge inner shadow vignette overlay
    local vignette = CreateFrame("Frame", nil, viewport)
    vignette:SetAllPoints(viewport)
    vignette:SetFrameLevel(viewport:GetFrameLevel() + 50)
    vignette:EnableMouse(false)
    for _, edge in ipairs({
        { "TOPLEFT", "BOTTOMLEFT", CONST.EDGE_VIGNETTE, nil, "HORIZONTAL", CONST.EDGE_ALPHA, 0 },
        { "TOPRIGHT", "BOTTOMRIGHT", CONST.EDGE_VIGNETTE, nil, "HORIZONTAL", 0, CONST.EDGE_ALPHA },
        { "TOPLEFT", "TOPRIGHT", nil, CONST.EDGE_VIGNETTE, "VERTICAL", 0, CONST.EDGE_ALPHA },
        { "BOTTOMLEFT", "BOTTOMRIGHT", nil, CONST.EDGE_VIGNETTE, "VERTICAL", CONST.EDGE_ALPHA, 0 },
    }) do
        local tex = vignette:CreateTexture(nil, "OVERLAY")
        tex:SetPoint(edge[1])
        tex:SetPoint(edge[2])
        if edge[3] then
            tex:SetWidth(edge[3])
        else
            tex:SetHeight(edge[4])
        end
        Theme.ApplyGradient(tex, edge[5], { 0, 0, 0, edge[6] }, { 0, 0, 0, edge[7] })
    end

    -- Smooth Cursor-Centered Zoom + Left-Drag Pan + Right-Click Reset + Double-Click Zoom
    viewport:SetScript("OnMouseWheel", function(_, delta)
        delta = Safe.Number(delta, 0) or 0
        if delta == 0 then
            return
        end
        local mx, my = ViewportCursorLocal()
        local step = (ns.flightDB and ns.flightDB.zoomStep) or CONST.ZOOM_STEP
        local mult = (delta > 0) and (step ^ delta) or (1 / (step ^ (-delta)))
        ZoomAtCursor(mult, mx, my)
    end)

    viewport:SetScript("OnMouseDown", function(_, button)
        if UI.searchBox and UI.searchBox.ClearFocus then
            UI.searchBox:ClearFocus()
        end
        if button ~= "LeftButton" and button ~= "RightButton" then
            return
        end
        local cx, cy = Safe.Cursor()
        local es = Safe.Number(viewport:GetEffectiveScale(), 1) or 1
        local cam = State.cam
        cam.dragging = true
        cam.dragMoved = false
        State.followUnit = nil
        cam.dragStartX = cx and (cx / es) or 0
        cam.dragStartY = cy and (cy / es) or 0
        cam.dragPanX = cam.panX
        cam.dragPanY = cam.panY
        StopGlide()
        if not viewport._dragOnUpdate then
            viewport._dragOnUpdate = function(vp)
                local c = State.cam
                if not c.dragging then
                    vp:SetScript("OnUpdate", nil)
                    return
                end
                local nx, ny = Safe.Cursor()
                if not (nx and ny) then
                    return
                end
                local curEs = Safe.Number(vp:GetEffectiveScale(), 1) or 1
                local dx = (nx / curEs) - c.dragStartX
                local dy = c.dragStartY - (ny / curEs)
                if (dx * dx + dy * dy) > CONST.DRAG_THRESHOLD_SQ then
                    c.dragMoved = true
                end
                c.panX, c.panY = ClampCamera(c.dragPanX + dx, c.dragPanY + dy, c.scale)
                c.targetPanX = c.panX
                c.targetPanY = c.panY
                ApplyCamera()
            end
        end
        viewport:SetScript("OnUpdate", viewport._dragOnUpdate)
    end)

    viewport:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" and button ~= "RightButton" then
            return
        end
        local cam = State.cam
        local wasDrag = cam.dragMoved
        cam.dragging = false
        viewport:SetScript("OnUpdate", nil)
        if not wasDrag then
            local navigate = button == "RightButton" or (button == "LeftButton" and IsControlKeyDown and IsControlKeyDown())
            if navigate and GPS then
                local mx, my = ViewportCursorLocal()
                if mx and my then
                    local cx = (mx - cam.panX) / math_max(0.01, cam.scale)
                    local cy = (my - cam.panY) / math_max(0.01, cam.scale)
                    local mapID, wx, wy = Tiles.CanvasToWaypoint(cx, cy)
                    if mapID then
                        GPS.SetWaypoint(mapID, wx, wy, "Map pin")
                    end
                end
                return
            end
            if button ~= "LeftButton" then
                return
            end
            local now = GetTime()
            if (now - cam.lastClickAt) < 0.30 then
                cam.lastClickAt = 0
                local mx, my = ViewportCursorLocal()
                ZoomAtCursor(1.8, mx, my)
            else
                cam.lastClickAt = now
            end
        end
    end)

    -- Resize Grip
    local grip = CreateFrame("Button", nil, foot)
    grip:SetSize(14, 14)
    grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(vignette:GetFrameLevel() + 5)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function()
        State.resizing = true
        State._resizeAcc = 0
        f:StartSizing("BOTTOMRIGHT")
    end)
    local function EndResizeDrag()
        if not State.resizing then
            return
        end
        f:StopMovingOrSizing()
        State.resizing = false
        State._resizeAcc = 0
        SaveWindowBounds()
        -- Full rebuild once the drag ends — avoids per-pixel tile thrash.
        UI.ResetView(true, false)
        ApplyCamera(false)
    end
    grip:SetScript("OnMouseUp", EndResizeDrag)
    f:HookScript("OnMouseUp", EndResizeDrag)

    f:SetScript("OnSizeChanged", function()
        if not f:IsShown() or State._ignoreSizeFit then
            return
        end
        if State.resizing then
            -- Throttled light refit while the grip is dragged.
            local now = GetTime()
            if (now - (State._resizeLast or 0)) < CONST.RESIZE_LIGHT_DT then
                return
            end
            State._resizeLast = now
            LightRefitView()
            return
        end
        -- Settled size change (scripted SetSize after open/reset).
        UI.ResetView(true, false)
    end)

    f:SetScript("OnHide", function()
        if UI.searchBox and UI.searchBox.ClearFocus then
            UI.searchBox:ClearFocus()
        end
        if UI.mapWatch then
            UI.mapWatch:Hide()
        end
        UI.RestoreFlightMapLayer()
        StopGlide()
        State.cam.dragging = false
        viewport:SetScript("OnUpdate", nil)
        State.hoveredSlot = nil
        HideAllLines()
        if Transit then
            Transit.Clear()
        end
        if ns.FlightExtras then
            ns.FlightExtras.Clear()
        end
        if Quests then
            Quests.Clear()
        end
        if SeaDecor then
            SeaDecor.Clear()
        end
        if Overlays then
            Overlays.Clear()
        end
        if Guide then
            Guide.HideMenu()
        end
        Tiles.Clear()
        if State.takingOff then
            State.previewMode = false
            return
        end
        if State.taxiOpen and not State.closingFromEvent then
            State.taxiOpen = false
            if type(CloseTaxiMap) == "function" then
                pcall(CloseTaxiMap)
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(0.3, function()
                    if not State.taxiOpen and not State.takingOff and not (UI.frame and UI.frame:IsShown()) then
                        RestoreNativeTaxiFrame()
                    end
                end)
            end
        else
            RestoreNativeTaxiFrame()
        end
        State.previewMode = false
    end)

    UI.ApplyTheme()
    return f
end

---------------------------------------------------------------------------
-- Open / Preview / Taxi Events / Slash & XiusCore Integration
---------------------------------------------------------------------------

function ns.OpenFlightMap(continentID, isPreview)
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
    continentID = Data.CONTINENTS[continentID] and continentID or ResolveContinentFromPlayer()
    State.continentID = continentID
    State.previewMode = isPreview and true or false
    State.hoveredSlot = nil
    State.searchQuery = ""

    local f = UI.CreateWindow()
    if UI.searchBox then
        UI.searchBox:SetText("")
    end

    -- Default to focused continent; only show full Azeroth when explicitly chosen.
    local viewMode = (db.viewMode == "world") and "world" or "continent"
    db.viewMode = viewMode
    State.viewMode = viewMode
    Tiles.SetMap(continentID, viewMode)
    if isPreview then
        LoadPreviewNodes(continentID)
    else
        ScanLiveTaxiNodes()
    end
    if Quests then
        Quests.Scan()
    end
    if Overlays and Overlays.CloseDetail then
        Overlays.CloseDetail()
    end
    if Guide then
        Guide.OnMapShown()
    end

    local contInfo = Data.CONTINENTS[continentID]
    local modeTag = isPreview and "  |cff8fe0ff(Preview)|r" or ""
    local titleName = "Azeroth"
    if viewMode == "continent" and contInfo and contInfo.name then
        titleName = contInfo.name
    elseif viewMode == "world" then
        titleName = "Azeroth"
    elseif contInfo and contInfo.name then
        titleName = contInfo.name
    end
    UI.titleText:SetText(titleName .. modeTag)
    if UI.searchBox then
        UI.searchBox:SetText("")
        State.searchQuery = ""
        if UI.searchBox._hint then
            UI.searchBox._hint:Show()
        end
    end

    UI.ApplyTheme()
    UI.ApplyPreferredWindowSize()
    f:Show()
    if UI.searchBox and UI.searchBox.ClearFocus then
        UI.searchBox:ClearFocus()
    end
    UI.WatchWorldMapLayer()
    UI.RebuildPins()
    UI.ResetView(true, false)
    if Guide then
        Guide.OnMapShown()
    end

    -- Re-fit after layout settles (first Show can report a stale viewport size).
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if UI.frame and UI.frame:IsShown() then
                UI.ApplyPreferredWindowSize()
                UI.ResetView(true, false)
            end
        end)
    end

    if db.combatOpacity and db.combatOpacity < 1 and InCombatLockdown and InCombatLockdown() then
        f:SetAlpha(db.combatOpacity)
    else
        f:SetAlpha(1)
    end
    if db.centerOnCurrent then
        for _, node in ipairs(State.nodes) do
            if node.kind == "CURRENT" then
                UI.CenterOnNode(node, 2.2, true)
                break
            end
        end
    elseif db.openOnPlayer then
        State.followUnit = "player"
        UI.FollowPlayer()
    end
    if db.followPlayer then
        State.followUnit = State.followUnit or "player"
    end
    UI.UpdateFooter(nil)
end

function UI.RestoreFlightMapLayer()
    local f = UI.frame
    if not f then
        return
    end
    f:SetFrameStrata("HIGH")
    f:SetFrameLevel(40)
end

function UI.SyncWorldMapLayer()
    local f = UI.frame
    if not (f and f:IsShown()) then
        return
    end
    local worldMap = _G.WorldMapFrame
    local worldShown = false
    if worldMap and type(worldMap.IsShown) == "function" then
        local ok, shown = pcall(worldMap.IsShown, worldMap)
        worldShown = ok and shown and true or false
    end
    -- The default world map is MEDIUM. This window is HIGH, so an open flight
    -- map would cover the map M just opened. Drop under it while it is shown.
    if worldShown then
        f:SetFrameStrata("LOW")
        f:SetFrameLevel(1)
    else
        UI.RestoreFlightMapLayer()
    end
end

function UI.HookWorldMapLayer()
    local worldMap = _G.WorldMapFrame
    if worldMap and not UI._worldMapHooked then
        UI._worldMapHooked = true
        worldMap:HookScript("OnShow", function()
            UI.SyncWorldMapLayer()
            if worldMap.Raise and not (InCombatLockdown and InCombatLockdown()) then
                pcall(worldMap.Raise, worldMap)
            end
        end)
        worldMap:HookScript("OnHide", function()
            UI.SyncWorldMapLayer()
        end)
    end
    if _G.ToggleWorldMap and not UI._toggleWorldMapHooked and type(hooksecurefunc) == "function" then
        UI._toggleWorldMapHooked = true
        hooksecurefunc("ToggleWorldMap", function()
            UI.SyncWorldMapLayer()
        end)
    end
end

function UI.WatchWorldMapLayer()
    if not UI.mapWatch then
        local watch = CreateFrame("Frame")
        watch:Hide()
        watch._acc = 0
        watch:SetScript("OnUpdate", function(self, elapsed)
            self._acc = self._acc + (elapsed or 0)
            if self._acc < 0.1 then
                return
            end
            self._acc = 0
            UI.SyncWorldMapLayer()
        end)
        UI.mapWatch = watch
    end
    UI.SyncWorldMapLayer()
    UI.mapWatch:Show()
end

local function FlightMapShown()
    return UI.frame and UI.frame:IsShown()
end

local function HandleGuideEvent(event, unit, spellID)
    if event == "MERCHANT_SHOW" and Services then
        Services.OnMerchant()
        if Guide and FlightMapShown() then Guide.Refresh() end
    elseif event == "TRAINER_SHOW" and Services then
        Services.OnTrainer()
        if Guide and FlightMapShown() then Guide.Refresh() end
    elseif event == "QUEST_LOG_UPDATE" then
        if FlightMapShown() then
            if Quests then Quests.Scan() end
            if Guide then Guide.Refresh() end
        end
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" and Safe.String(unit) == "player" and Services then
        local name
        if C_Spell and C_Spell.GetSpellName then
            name = C_Spell.GetSpellName(spellID)
        elseif C_Spell and C_Spell.GetSpellInfo then
            local info = C_Spell.GetSpellInfo(spellID)
            name = type(info) == "table" and info.name or nil
        end
        Services.OnGather(name)
    elseif event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then
        local f = UI.frame
        local db = ns.flightDB
        if f and f:IsShown() and db then
            if event == "PLAYER_REGEN_DISABLED" and (db.combatOpacity or 1) < 1 then
                f:SetAlpha(db.combatOpacity)
            else
                f:SetAlpha(1)
            end
        end
    end
end

local guideEvents = CreateFrame("Frame")
guideEvents:RegisterEvent("MERCHANT_SHOW")
guideEvents:RegisterEvent("TRAINER_SHOW")
guideEvents:RegisterEvent("QUEST_LOG_UPDATE")
if guideEvents.RegisterUnitEvent then
    pcall(guideEvents.RegisterUnitEvent, guideEvents, "UNIT_SPELLCAST_SUCCEEDED", "player")
else
    guideEvents:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
end
guideEvents:RegisterEvent("PLAYER_REGEN_DISABLED")
guideEvents:RegisterEvent("PLAYER_REGEN_ENABLED")
guideEvents:SetScript("OnEvent", function(_, event, unit, _, spellID)
    -- Opening the world map with M refreshes the quest log. Keep that path
    -- free of flight-map work, and never let a scan error escape this handler.
    pcall(HandleGuideEvent, event, unit, spellID)
end)

local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("TAXIMAP_OPENED")
eventFrame:RegisterEvent("TAXIMAP_CLOSED")
do
    local core = _G.XiusCore or _G.XiusUI
    if not (type(core) == "table" and type(core.UseService) == "function" and core:UseService("CombatGate")) then
        eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
    end
end
eventFrame:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        if Tiles and Tiles.Preload then
            Tiles.Preload()
        end
        if GPS and GPS.Restore then
            GPS.Restore()
        end
        UI.HookWorldMapLayer()
        eventFrame:UnregisterEvent("PLAYER_LOGIN")
        return
    end
    if event == "ADDON_LOADED" then
        UI.HookWorldMapLayer()
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if State.pendingRestoreTaxi and not State.taxiOpen and not State.takingOff then
            RestoreNativeTaxiFrame()
        end
        return
    end
    if event == "TAXIMAP_OPENED" then
        local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
        if db.enabled == false then
            return
        end
        local cont = DetectTaxiContinent()
        if not Data.CONTINENTS[cont] then
            return
        end
        -- Always open on the player's continent at a Flight Master (not full Azeroth).
        db.viewMode = "continent"
        State.viewMode = "continent"
        State.takingOff = false
        State.taxiOpen = true
        if FlightTimes and FlightTimes.CaptureCurrentNode then
            FlightTimes.CaptureCurrentNode()
        end
        SuppressNativeTaxiFrame()
        ns.OpenFlightMap(cont, false)
        return
    end
    if event == "TAXIMAP_CLOSED" then
        State.taxiOpen = false
        State.takingOff = false
        State.closingFromEvent = true
        if UI.frame and UI.frame:IsShown() then
            UI.frame:Hide()
        end
        RestoreNativeTaxiFrame()
        State.closingFromEvent = false
    end
end)

local function HandleFlightSlash(msg)
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
    msg = string_lower(Safe.String(msg, "") or "")
    msg = msg:match("^%s*(.-)%s*$") or msg
    if msg == "toggle" then
        db.enabled = (db.enabled == false)
        ns.Print(db.enabled and "Enabled." or "Disabled (using Blizzard Flight Map).")
        return
    end
    if msg:find("^theme") then
        local arg = msg:match("^theme%s+(%S+)")
        if arg == "warm" or arg == "black" then
            db.theme = arg
        else
            db.theme = (Theme.ResolveLook() == "black") and "warm" or "black"
        end
        UI.ApplyTheme()
        ns.Print("Theme set to " .. tostring(db.theme) .. ".")
        return
    end
    if msg == "world" or msg == "azeroth" then
        db.viewMode = "world"
        State.viewMode = "world"
        ns.OpenFlightMap(State.continentID, State.previewMode or not State.taxiOpen)
        return
    end
    if msg == "continent" then
        db.viewMode = "continent"
        State.viewMode = "continent"
        ns.OpenFlightMap(State.continentID, State.previewMode or not State.taxiOpen)
        return
    end
    if msg == "transit" then
        db.showTransit = (db.showTransit == false)
        UI.ApplyTheme()
        ns.Print("Transit " .. (db.showTransit and "shown." or "hidden."))
        return
    end
    if msg == "quests" then
        db.showQuests = (db.showQuests == false)
        if Quests and db.showQuests then
            Quests.Scan()
        end
        UI.ApplyTheme()
        ns.Print("Quest markers " .. (db.showQuests and "shown." or "hidden."))
        return
    end
    if msg == "options" or msg == "settings" then
        if ns.MapSettings then
            ns.MapSettings.Toggle()
        end
        return
    end
    if msg == "panel" then
        if Guide then
            Guide.TogglePanel()
        end
        return
    end
    if msg == "gps" or msg == "gps clear" then
        if GPS then
            GPS.Clear()
            ns.Print("GPS cleared.")
        end
        return
    end
    if msg == "dungeons" then
        db.showDungeons = (db.showDungeons == false)
        UI.ApplyTheme()
        ns.Print("Dungeon entrances " .. (db.showDungeons and "shown." or "hidden."))
        return
    end
    if msg == "unknown" then
        db.showUnknownNodes = (db.showUnknownNodes == false)
        UI.ApplyTheme()
        ns.Print("Unknown flight points " .. (db.showUnknownNodes and "shown." or "hidden."))
        return
    end
    if msg == "reset" then
        db.pos = nil
        if UI.frame then
            UI.frame:ClearAllPoints()
            UI.frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
            UI.ApplyPreferredWindowSize()
            if UI.frame:IsShown() then
                UI.ResetView(true, false)
            end
        else
            local w, h = UI.GetPreferredWindowSize(db.viewMode == "world" and "world" or "continent", State.continentID)
            db.width, db.height = w, h
        end
        ns.Print("Window size and position reset to continent aspect.")
        return
    end
    if msg == "debug" then
        ns.Print(string_format("continent=%s taxiMapID=%s cTaxi=%d nodes=%d takingOff=%s",
            tostring(State.continentID), tostring(State.lastTaxiMapID), State.cTaxiCount or 0,
            #State.nodes, tostring(State.takingOff)))
        for i = 1, math_min(5, #State.nodes) do
            local n = State.nodes[i]
            ns.Print(string_format("  #%d %s [%s] xy=(%.3f,%.3f) canvas=(%.1f,%.1f)",
                n.slot, n.name, tostring(n.src), n.x or 0, n.y or 0, n.cx or 0, n.cy or 0))
        end
        return
    end
    if msg:find("^ek") or msg:find("preview%s+ek") then
        ns.OpenFlightMap(1415, true)
        return
    end
    if msg:find("^ka") or msg:find("preview%s+ka") then
        ns.OpenFlightMap(1414, true)
        return
    end
    if UI.frame and UI.frame:IsShown() and State.previewMode then
        UI.frame:Hide()
        return
    end
    ns.OpenFlightMap(ResolveContinentFromPlayer(), true)
end

ns.Flight.HandleSlash = HandleFlightSlash
ns.Flight.ApplySettings = function()
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
    State.viewMode = (db.viewMode == "world") and "world" or "continent"
    if Quests and db.showQuests then
        Quests.Scan()
    end
    if Tiles and Tiles.ApplySeaStyle then
        Tiles.ApplySeaStyle()
    end
    if Guide and Guide.OnMapShown then
        Guide.OnMapShown()
    end
    if GPS and GPS.Update then
        GPS.Update()
    end
    if UI.frame and UI.frame:IsShown() then
        UI.ApplyTheme()
    end
end

_G.SLASH_XIUSMAPSFLIGHT1 = "/xfm"
_G.SLASH_XIUSMAPSFLIGHT2 = "/xflight"
_G.SlashCmdList["XIUSMAPSFLIGHT"] = HandleFlightSlash
