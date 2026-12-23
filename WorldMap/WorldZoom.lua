--[[
    Xius Maps — Seamless Zone <-> Continent <-> World Zoom & Host Handover
    Clamped strictly to Azeroth World (1.0x) — no space or multiple worlds.
]]

local _, ns = ...

local type = type
local ipairs = ipairs
local pcall = pcall
local math_max = math.max
local math_min = math.min
local math_abs = math.abs
local math_log = math.log
local math_exp = math.exp

local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local IsMouseButtonDown = IsMouseButtonDown
local hooksecurefunc = hooksecurefunc
local securecallfunction = securecallfunction

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local STEP = 1.25
local GLIDE = 0.075
local SNAP = 1e-4
local MAX_ZOOM = 48.0
local STILL = 0.08
local CONTINENT_OUT, CONTINENT_IN = 0.85, 0.95
local ZONE_OUT, ZONE_IN = 0.88, 0.94
local SAME = 1e-3

local map, container, grip
local taken, savedWheelMode, shownHost
local goal, floorScale, maxZoomMult, lastScale
local scaleSnap, scrollXSnap, scrollYSnap, stillFor = nil, nil, nil, 0
local pending = false
local opened
local draggedFrom
local resizeState = { ours = false, drag = nil, waiting = false, savedDefaultW = nil, savedDefaultH = nil }

local driver = CreateFrame("Frame")
driver:Hide()

local watcher = CreateFrame("Frame")
watcher:Hide()

local dragWatch = CreateFrame("Frame")
dragWatch:Hide()

local function IsEnabled()
    local db = ns.GetDB()
    return db.world and db.world.enabled ~= false
end

-- Forever battleground maps are orphan maps. Darkspear Islands is 2524.
local BATTLEGROUND_MAPS = {
    [1459] = true,
    [1460] = true,
    [1461] = true,
    [2524] = true,
}

local function ReadableFlag(fn)
    if type(fn) ~= "function" then
        return false
    end
    local ok, value = pcall(fn)
    return ok and Safe.Flag(value) or false
end

local function PvPInstanceType()
    if C_PvP and ReadableFlag(C_PvP.IsBattleground) then
        return "pvp"
    end
    if C_PvP and ReadableFlag(C_PvP.IsArena) then
        return "arena"
    end
    local instanceType, instanceID
    if type(GetInstanceInfo) == "function" then
        local ok, _, kind, _, _, _, _, _, id = pcall(GetInstanceInfo)
        if ok then
            instanceType = Safe.String(kind)
            instanceID = Safe.Number(id)
        end
    end
    if instanceType ~= "pvp" and instanceType ~= "arena" and type(IsInInstance) == "function" then
        local ok, _, kind = pcall(IsInInstance)
        if ok then
            instanceType = Safe.String(kind) or instanceType
        end
    end
    if instanceType == "pvp" or instanceType == "arena" then
        return instanceType
    end
    -- Darkspear Islands, Arathi Basin, Warsong Gulch, Alterac Valley, Battle for Gilneas.
    if instanceID == 2997 or instanceID == 529 or instanceID == 489 or instanceID == 30 or instanceID == 3005 then
        return "pvp"
    end
    return nil
end

function WM.IsBattlegroundMap(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return false
    end
    if BATTLEGROUND_MAPS[mapID] then
        return true
    end
    if not (C_Map and C_Map.GetMapInfo) then
        return false
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if not ok or type(info) ~= "table" or Safe.IsSecret(info) then
        return false
    end
    local mapType = Safe.Number(info.mapType)
    local orphan = (Enum and Enum.UIMapType and Enum.UIMapType.Orphan) or 6
    return mapType == orphan and PvPInstanceType() ~= nil
end

-- Battleground and arena maps stay on the instance map while that map is open.
-- Darkspear Islands is an orphan map with a Kalimdor parent, so the painted-zone
-- check alone does not identify it.
function WM.PlayerBattlegroundMap()
    local mapID
    if MapUtil and type(MapUtil.GetDisplayableMapForPlayer) == "function" then
        local okMap, id = pcall(MapUtil.GetDisplayableMapForPlayer)
        mapID = okMap and Safe.Number(id) or nil
    end
    if not mapID and C_Map and C_Map.GetBestMapForUnit then
        local okMap, id = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = okMap and Safe.Number(id) or nil
    end
    if PvPInstanceType() or WM.IsBattlegroundMap(mapID) then
        return mapID
    end
    return nil
end

local function IsActiveHost(host)
    if WM.IsBattlegroundMap(host) then
        return false
    end
    local battleground = WM.PlayerBattlegroundMap()
    if battleground and host == battleground then
        return false
    end
    return IsEnabled() and host ~= nil and Geometry.IsSupportedHost(host) and Geometry.GetWorldRect(host) ~= nil
end

local function Clamp(v, lo, hi)
    return math_max(lo, math_min(hi, v))
end

local function Range(lo, hi, size)
    if hi - lo < size then
        return (lo + hi) / 2, (lo + hi) / 2
    end
    return lo + size / 2, hi - size / 2
end

local function WidestContinentWidth()
    local w = 0
    for _, contID in ipairs({ 1415, 1414 }) do
        local l, r = Geometry.GetWorldRect(contID)
        if l and r then
            w = math_max(w, r - l)
        end
    end
    return w > 0 and w or 0.45
end

local function ComputeExtents(self, host, scale)
    local left, right, top, bottom = Geometry.Reach()
    local l, r, t, b = Geometry.GetWorldRect(host)
    if not (left and l and r > l and b > t and scale and scale > 0) then
        return nil
    end
    local vw = Safe.Width(self, 1002)
    local vh = Safe.Height(self, 668)
    local shareX = self:NormalizeHorizontalSize(vw / scale)
    local shareY = self:NormalizeVerticalSize(vh / scale)
    local width = shareX * (r - l)
    local height = shareY * (b - t)
    local widest = WidestContinentWidth()
    local denom = 1 - widest
    local grown = (denom > 0.01) and Clamp((1 - math_min(width, height)) / denom, 0, 1) or 1
    local x0, x1 = Range(left * grown, 1 + (right - 1) * grown, width)
    local y0, y1 = Range(top * grown, 1 + (bottom - 1) * grown, height)
    return (x0 - l) / (r - l), (x1 - l) / (r - l), (y0 - t) / (b - t), (y1 - t) / (b - t)
end

-- Widen pan limits only after Blizzard has finished opening the map.
-- Writing them during ResetZoom taints the read that happens before the emote.
local function WidenPaintedExtents(overrideScale)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if not map or not container or not container.CalculateScrollExtents then
        return
    end
    local host = Safe.Number(map:GetMapID())
    if not IsActiveHost(host) then
        return
    end
    local scale = overrideScale or Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local x0, x1, y0, y1 = ComputeExtents(container, host, scale)
    if x0 then
        container.scrollXExtentsMin = x0
        container.scrollXExtentsMax = x1
        container.scrollYExtentsMin = y0
        container.scrollYExtentsMax = y1
    end
end

-- Restore Blizzard's clean untainted scroll extents whenever the map closes,
-- so opening WorldMapFrame later in combat never inherits taint on ScrollContainer.
local function CleanScrollExtents()
    if not (container and container.CalculateScrollExtents) then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if securecallfunction then
        pcall(securecallfunction, container.CalculateScrollExtents, container)
    end
end

-- InstantPanAndZoom rebuilds the pan limits to the current map and clamps the
-- view back inside it. Put the painted pan back after that clamp.
local function PanPainted(scale, nx, ny)
    if not (container and scale and nx and ny) then
        return
    end
    local inCombat = InCombatLockdown and InCombatLockdown()
    if not inCombat then
        WidenPaintedExtents(scale)
    end
    if container.InstantPanAndZoom then
        if securecallfunction then
            pcall(securecallfunction, container.InstantPanAndZoom, container, scale, nx, ny, true)
        else
            pcall(container.InstantPanAndZoom, container, scale, nx, ny, true)
        end
    end
    if inCombat then
        return
    end
    WidenPaintedExtents(scale)
    local minX = Safe.Number(container.scrollXExtentsMin, nx) or nx
    local maxX = Safe.Number(container.scrollXExtentsMax, nx) or nx
    local minY = Safe.Number(container.scrollYExtentsMin, ny) or ny
    local maxY = Safe.Number(container.scrollYExtentsMax, ny) or ny
    if maxX < minX then
        minX, maxX = maxX, minX
    end
    if maxY < minY then
        minY, maxY = maxY, minY
    end
    nx = Clamp(nx, minX, maxX)
    ny = Clamp(ny, minY, maxY)
    if container.SetNormalizedHorizontalScroll then
        if securecallfunction then
            pcall(securecallfunction, container.SetNormalizedHorizontalScroll, container, nx)
        else
            pcall(container.SetNormalizedHorizontalScroll, container, nx)
        end
    end
    if container.SetNormalizedVerticalScroll then
        if securecallfunction then
            pcall(securecallfunction, container.SetNormalizedVerticalScroll, container, ny)
        else
            pcall(container.SetNormalizedVerticalScroll, container, ny)
        end
    end
    container.currentScrollX = nx
    container.targetScrollX = nx
    container.currentScrollY = ny
    container.targetScrollY = ny
end

function WM.PanPainted(scale, nx, ny)
    PanPainted(scale, nx, ny)
end

local function Limits()
    local host = Safe.Number(map and map:GetMapID())
    local canvas = map and map:GetCanvas()
    local cw = Safe.Width(canvas, 1002)
    local ch = Safe.Height(canvas, 668)
    local vw = Safe.Width(container, cw)
    local vh = Safe.Height(container, ch)
    local l, r, t, b = Geometry.GetWorldRect(host)
    local least = Safe.Number(container and container.GetScaleForMinZoom and container:GetScaleForMinZoom(), 1) or 1
    if l and r and t and b and cw > 0 and ch > 0 then
        least = math_min(vw * (r - l) / cw, vh * (b - t) / ch)
    end
    if least <= 0 then
        least = 1
    end
    return least, least * MAX_ZOOM
end

local function StopZoom(settled)
    goal, lastScale = nil, nil
    driver:Hide()
    if settled and WM.Refresh then
        WM.Refresh()
    end
end

local function CheckWheelMode()
    if not map or not container or not container.SetMouseWheelZoomMode then
        return
    end
    local host = Safe.Number(map:GetMapID())
    local wantTake = IsActiveHost(host)
    if wantTake and not taken then
        savedWheelMode = container.mouseWheelZoomMode
        taken = true
        pcall(container.SetMouseWheelZoomMode, container, _G.MAP_CANVAS_MOUSE_WHEEL_ZOOM_BEHAVIOR_NONE or 0)
    elseif not wantTake and taken then
        if savedWheelMode ~= nil then
            pcall(container.SetMouseWheelZoomMode, container, savedWheelMode)
        end
        taken = false
        StopZoom()
    end
end

local function CursorSpot()
    local child = map and map:GetCanvas()
    if not child then
        return nil, nil
    end
    local okL, left = pcall(child.GetLeft, child)
    local okT, top = pcall(child.GetTop, child)
    left = okL and Safe.Number(left) or nil
    top = okT and Safe.Number(top) or nil
    if not (left and top) then
        return nil, nil
    end
    local scale = Safe.Number(container:GetCanvasScale(), 1) or 1
    if not container.GetCursorPosition then
        return nil, nil
    end
    local cx, cy = container:GetCursorPosition()
    cx, cy = Safe.Number(cx), Safe.Number(cy)
    if not (cx and cy and scale > 0) then
        return nil, nil
    end
    return container:NormalizeHorizontalSize(cx / scale - left), container:NormalizeVerticalSize(top - cy / scale)
end

local function ApplyZoom(newScale)
    local x, y = CursorSpot()
    if not (x and y) then
        return
    end
    local curScale = Safe.Number(container:GetCanvasScale(), 1) or 1
    local panX = Safe.Number(container:GetNormalizedHorizontalScroll(), 0.5) or 0.5
    local panY = Safe.Number(container:GetNormalizedVerticalScroll(), 0.5) or 0.5
    local keep = curScale / newScale
    local nx = x - (x - panX) * keep
    local ny = y - (y - panY) * keep
    PanPainted(newScale, nx, ny)
end

local function ZoomStep(_, delta)
    if not (taken and IsActiveHost(Safe.Number(map and map:GetMapID()))) then
        return
    end
    local least, deepest = Limits()
    floorScale, maxZoomMult = least, deepest / least
    local cur = (Safe.Number(container:GetCanvasScale(), least) or least) / least
    local was = goal or cur
    local want = was * (STEP ^ delta)
    goal = Clamp(want, 1.0, maxZoomMult)
    if math_abs(math_log(math_max(1e-4, goal / math_max(1e-4, was)))) > SNAP then
        driver:Show()
    end
end

local function OnZoomUpdate(_, elapsed)
    if not (taken and goal and floorScale) then
        return StopZoom()
    end
    local scale = Safe.Number(container:GetCanvasScale(), floorScale) or floorScale
    if lastScale and math_abs(scale - lastScale) > 1e-5 then
        return StopZoom()
    end
    local cur = scale / floorScale
    local ratio = goal / math_max(1e-4, cur)
    local nxt = goal
    if math_abs(math_log(math_max(1e-4, ratio))) >= SNAP then
        local step = math_log(ratio) * (1 - math_exp(-elapsed / GLIDE))
        nxt = cur * math_exp(step)
    end
    ApplyZoom(floorScale * nxt)
    lastScale = Safe.Number(container:GetCanvasScale(), floorScale * nxt)
    if nxt == goal then
        StopZoom(true)
    end
end

local function AtOpening()
    local curHost = Safe.Number(map and map:GetMapID())
    if not (opened and opened.map == curHost) then
        return false
    end
    local l, t, r, b = Geometry.View(map)
    local wx = SAME * (r - l)
    local wy = SAME * (b - t)
    return math_abs(l - opened.left) <= wx and math_abs(r - opened.right) <= wx
        and math_abs(t - opened.top) <= wy and math_abs(b - opened.bottom) <= wy
end

-- Blackrock Mountain sits across Searing Gorge and Burning Steppes.
-- A zone map clips the other side, including the Blackrock Depths approach.
local BLACKROCK = { minX = -8200, minY = -1800, maxX = -6700, maxY = -350 }

local function BlackrockRect(host)
    local l, r, t, b
    local corners = {
        { BLACKROCK.minX, BLACKROCK.minY },
        { BLACKROCK.minX, BLACKROCK.maxY },
        { BLACKROCK.maxX, BLACKROCK.minY },
        { BLACKROCK.maxX, BLACKROCK.maxY },
    }
    for i = 1, #corners do
        local u, v = Geometry.WorldCoordsToHost(0, corners[i][1], corners[i][2], host)
        if not (u and v) then
            return nil
        end
        l = (not l or u < l) and u or l
        r = (not r or u > r) and u or r
        t = (not t or v < t) and v or t
        b = (not b or v > b) and v or b
    end
    return l, r, t, b
end

local function ViewShowsBlackrock(host)
    local l, r, t, b = BlackrockRect(host)
    local vl, vt, vr, vb = Geometry.View(map)
    if not (l and vl) then
        return false
    end
    return r >= vl and l <= vr and b >= vt and t <= vb
end

local function ZoneClipsBlackrock(zone)
    local l, r, t, b = BlackrockRect(zone)
    if not l then
        return false
    end
    return l < 0.01 or t < 0.01 or r > 0.99 or b > 0.99
end

local function WantedHost()
    local host = Safe.Number(map and map:GetMapID())
    if not IsActiveHost(host) or AtOpening() then
        return nil
    end
    if Geometry.IsZoneHost(host) and ViewShowsBlackrock(host) and ZoneClipsBlackrock(host) then
        return 1415
    end
    local l, t, r, b = Geometry.ViewOnWorld(map)
    if not l then
        return nil
    end
    local mx, my = (l + r) / 2, (t + b) / 2
    local sideID = Geometry.Side(mx)
    if not sideID then
        return nil
    end
    local refHost = draggedFrom or host
    local fit = Geometry.Fit(sideID, l, t, r, b)
    if not fit then
        return nil
    end
    if fit < CONTINENT_OUT then
        return Geometry.WorldMapID()
    end
    if fit < CONTINENT_IN and refHost == Geometry.WorldMapID() then
        return refHost
    end
    local cu, cv = Geometry.Convert(Geometry.WorldMapID(), sideID, mx, my)
    local zone, city = Geometry.ZoneAt(sideID, cu, cv)
    if not zone and Geometry.IsZoneHost(refHost) then
        local rl, rr, rt, rb = Geometry.GetWorldRect(refHost)
        if rl and mx >= rl and mx <= rr and my >= rt and my <= rb then
            zone = refHost
        end
    end
    if city and IsActiveHost(city) then
        local cFit = Geometry.Fit(city, l, t, r, b)
        if cFit and (cFit >= ZONE_IN or (cFit >= ZONE_OUT and refHost == city)) then
            return city
        end
    end
    if zone and IsActiveHost(zone) then
        local zFit = Geometry.Fit(zone, l, t, r, b)
        if zFit and (zFit >= ZONE_IN or (zFit >= ZONE_OUT and Geometry.IsZoneHost(refHost))) then
            if ViewShowsBlackrock(host) and ZoneClipsBlackrock(zone) then
                return 1415
            end
            return zone
        end
    end
    return sideID
end

local function StepHost(toID)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if not map or not container then
        return
    end
    local fromID = Safe.Number(map:GetMapID())
    if not fromID or not toID or fromID == toID then
        return
    end
    local left, top, right, bottom = Geometry.View(map)
    local l, t = Geometry.Convert(fromID, toID, left, top)
    local r, b = Geometry.Convert(fromID, toID, right, bottom)
    if not (l and r and r > l and b > t) then
        return
    end
    if WM.SetHeld then
        WM.SetHeld(true)
    end
    securecallfunction(map.SetMapID, map, toID)
    if Safe.Number(map:GetMapID()) == toID then
        local canvas = map:GetCanvas()
        local cw = Safe.Width(canvas, 1002)
        local vw = Safe.Width(container, cw)
        local targetScale = vw / ((r - l) * cw)
        PanPainted(targetScale, (l + r) / 2, (t + b) / 2)
        scaleSnap = Safe.Number(container:GetCanvasScale(), targetScale) or targetScale
        scrollXSnap = Safe.Number(container:GetHorizontalScroll(), 0) or 0
        scrollYSnap = Safe.Number(container:GetVerticalScroll(), 0) or 0
        stillFor = 0
        pending = false
    end
    if WM.SetHeld then
        WM.SetHeld(false)
    end
    shownHost = Safe.Number(map:GetMapID())
    if WM.RefreshMapIcons then
        WM.RefreshMapIcons()
    end
end

local handoverAcc = 0

local function OnHandoverUpdate(_, elapsed)
    if not map or not container or not map:IsVisible() then
        return
    end
    WidenPaintedExtents()
    handoverAcc = handoverAcc + (elapsed or 0)
    if handoverAcc < 0.08 then
        return
    end
    local dt = handoverAcc
    handoverAcc = 0
    local newScale = Safe.Number(container:GetCanvasScale(), 1) or 1
    local sx = Safe.Number(container:GetHorizontalScroll(), 0) or 0
    local sy = Safe.Number(container:GetVerticalScroll(), 0) or 0
    if newScale ~= scaleSnap or sx ~= scrollXSnap or sy ~= scrollYSnap then
        scaleSnap, scrollXSnap, scrollYSnap, stillFor, pending = newScale, sx, sy, 0, true
        return
    end
    if (IsMouseButtonDown and IsMouseButtonDown()) or driver:IsShown() then
        stillFor = 0
        return
    end
    stillFor = stillFor + dt
    if not pending or stillFor < STILL or (InCombatLockdown and InCombatLockdown()) then
        return
    end
    pending = false
    local toID = WantedHost()
    draggedFrom = nil
    if toID and toID ~= Safe.Number(map:GetMapID()) then
        StepHost(toID)
    end
end

local function ParentHostFor(host)
    if Geometry.IsZoneHost(host) then
        local contIdx = Geometry.ContinentIndexForHost(host)
        local contMap = contIdx and Geometry.ContinentMapIDFor(contIdx)
        local l, t, r, b = Geometry.ViewOnWorld(map)
        if contMap and l then
            local fit = Geometry.Fit(contMap, l, t, r, b)
            if fit and fit > 1 then
                return contMap
            end
        end
    end
    return Geometry.WorldMapID()
end

dragWatch:SetScript("OnUpdate", function(self)
    if not map or not container then
        return self:Hide()
    end
    local leftBtn = container.mouseButtonInfo and container.mouseButtonInfo.LeftButton
    if not (leftBtn and leftBtn.down) or (InCombatLockdown and InCombatLockdown()) then
        return self:Hide()
    end
    if (container.CanPan and container:CanPan()) or driver:IsShown() then
        return
    end
    if container.WouldCursorPositionBeClick and container.GetCursorPosition then
        if container:WouldCursorPositionBeClick("LeftButton", container:GetCursorPosition()) then
            return
        end
    end
    local host = Safe.Number(map:GetMapID())
    local toID = ParentHostFor(host)
    if not toID or toID == host then
        return self:Hide()
    end
    draggedFrom = draggedFrom or host
    StepHost(toID)
    if toID == Geometry.WorldMapID() or Safe.Number(map:GetMapID()) ~= toID then
        self:Hide()
    end
end)

local function Attach()
    if map or not WorldMapFrame or not WorldMapFrame.GetCanvasContainer then
        return
    end
    map = WorldMapFrame
    if not map then
        return
    end
    container = map:GetCanvasContainer()
    if not container or not container.CalculateScrollExtentsAtScale or not container.InstantPanAndZoom then
        map, container = nil, nil
        return
    end
    -- Shadow the file-scope frame so Attach and its callbacks keep a non-nil map.
    local map = map
    if not map then
        return
    end

    -- Do not hook CalculateScrollExtents. World map OnShow calls ResetZoom,
    -- ResetZoom reads the pan limits, and then the protected read emote runs.
    -- The painted map widens those limits only after the map has opened.
    if not WM._extentWatch then
        WM._extentWatch = CreateFrame("Frame")
        WM._extentWatch:RegisterEvent("PLAYER_ENTERING_WORLD")
        WM._extentWatch:RegisterEvent("ZONE_CHANGED_NEW_AREA")
        WM._extentWatch:SetScript("OnEvent", function()
            if WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap() and WM.RestoreMapCoordCVars then
                WM.RestoreMapCoordCVars()
            end
        end)
    end

    driver:SetScript("OnUpdate", OnZoomUpdate)
    watcher:SetParent(map)
    watcher:SetScript("OnUpdate", OnHandoverUpdate)
    watcher:Show()

    local userPanned = false
    container:HookScript("OnMouseWheel", function(...)
        userPanned = true
        ZoomStep(...)
    end)
    container:HookScript("OnMouseDown", function()
        userPanned = true
    end)
    local pinDownX, pinDownY, rightMapID
    local function CursorMapPoint()
        local x, y
        if container.GetNormalizedCursorPosition then
            x, y = container:GetNormalizedCursorPosition()
            x, y = Safe.Number(x), Safe.Number(y)
        end
        if not (x and y) then
            local canvas = map.GetCanvas and map:GetCanvas()
            local cx, cy = Safe.Cursor()
            if canvas and cx and cy and canvas.GetLeft and canvas.GetTop and canvas.GetWidth and canvas.GetHeight then
                local scale = Safe.Number(canvas:GetEffectiveScale(), 1) or 1
                local left = Safe.Number(canvas:GetLeft())
                local top = Safe.Number(canvas:GetTop())
                local width = Safe.Number(canvas:GetWidth())
                local height = Safe.Number(canvas:GetHeight())
                if left and top and width and height and width > 0 and height > 0 and scale > 0 then
                    x = ((cx / scale) - left) / width
                    y = (top - (cy / scale)) / height
                end
            end
        end
        local mapID = Safe.Number(map:GetMapID())
        if mapID and x and y and (x < 0 or x > 1 or y < 0 or y > 1) then
            local cont = Geometry.ContinentIndexForHost(mapID)
            local contMap = cont and Geometry.ContinentMapIDFor(cont)
            if contMap and contMap ~= mapID then
                local cx, cy = Geometry.Convert(mapID, contMap, x, y)
                if cx and cy and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
                    mapID, x, y = contMap, cx, cy
                end
            end
            if x < 0 or x > 1 or y < 0 or y > 1 then
                local wx, wy = Geometry.Convert(mapID, Geometry.WorldMapID(), x, y)
                if wx and wy and wx >= 0 and wx <= 1 and wy >= 0 and wy <= 1 then
                    mapID, x, y = Geometry.WorldMapID(), wx, wy
                end
            end
        end
        if mapID and x and y and x >= 0 and x <= 1 and y >= 0 and y <= 1 then
            return mapID, x, y
        end
        return nil
    end
    local function StartNavigate()
        if not (ns.GPS and ns.GPS.SetWaypoint) then
            return
        end
        local upX, upY = Safe.Cursor()
        if pinDownX and upX then
            local dx, dy = upX - pinDownX, upY - pinDownY
            if (dx * dx + dy * dy) > 36 then
                return
            end
        end
        local mapID, x, y = CursorMapPoint()
        if mapID then
            ns.GPS.SetWaypoint(mapID, x, y, "Map pin")
        end
    end
    container:HookScript("OnMouseDown", function(_, button)
        if button == "LeftButton" or button == "RightButton" then
            pinDownX, pinDownY = Safe.Cursor()
        end
        if button == "RightButton" then
            rightMapID = Safe.Number(map:GetMapID())
        end
        if button == "LeftButton" then
            StopZoom()
            local host = Safe.Number(map:GetMapID())
            if host and host ~= Geometry.WorldMapID() and IsActiveHost(host) then
                dragWatch:Show()
            end
        end
    end)
    container:HookScript("OnMouseUp", function(_, button)
        local ctrlLeft = button == "LeftButton" and IsControlKeyDown and IsControlKeyDown()
        if button ~= "RightButton" and not ctrlLeft then
            return
        end
        StartNavigate()
        if button == "RightButton" and rightMapID and map.SetMapID and Safe.Number(map:GetMapID()) ~= rightMapID and not (InCombatLockdown and InCombatLockdown()) then
            securecallfunction(map.SetMapID, map, rightMapID)
        end
        rightMapID = nil
    end)
    container:HookScript("OnMouseUp", function()
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end)

    hooksecurefunc(container, "ResetZoom", function()
        if WM.held then
            return
        end
        draggedFrom = nil
        local l, t, r, b = Geometry.View(map)
        opened = { map = Safe.Number(map:GetMapID()), left = l, top = t, right = r, bottom = b }
        -- ResetZoom runs inside map open, before the read emote. Changing the
        -- wheel mode here writes the scroll container on that same open.
        if C_Timer and C_Timer.After then
            C_Timer.After(0, CheckWheelMode)
        else
            CheckWheelMode()
        end
    end)

    hooksecurefunc(map, "OnMapChanged", function()
        local host = Safe.Number(map:GetMapID())
        CheckWheelMode()
        if host ~= shownHost then
            StopZoom()
            shownHost = host
        end
    end)

    map:HookScript("OnHide", function()
        StopZoom()
        dragWatch:Hide()
    end)

    -- Bottom-right WorldMapFrame resize grip (persisted in XiusMapsDB.world.window)
    local function LogWidth()
        local log = map.QuestLog
        if log and log:IsShown() and not (map.IsMaximized and map:IsMaximized()) then
            return Safe.Number(map.questLogWidth, 0) or 0
        end
        return 0
    end

    local function FitWindow(w, h, logW)
        local eff = Safe.Number(map:GetEffectiveScale(), 1) or 1
        local uiEff = Safe.Number(UIParent and UIParent:GetEffectiveScale(), 1) or 1
        local ratio = uiEff / math_max(0.01, eff)
        local sR = Safe.Number(UIParent and UIParent:GetRight(), 1600) or 1600
        local sT = Safe.Number(UIParent and UIParent:GetTop(), 900) or 900
        local sB = Safe.Number(UIParent and UIParent:GetBottom(), 0) or 0
        local mL = Safe.Number(map:GetLeft(), 16) or 16
        local mT = Safe.Number(map:GetTop(), sT * ratio) or (sT * ratio)
        local maxW = (sR * ratio - mL) - logW
        local maxH = math_min(mT - sB * ratio, (sT - sB - 140) * ratio)
        w = Clamp(w, 500, math_max(500, maxW))
        h = Clamp(h, 380, math_max(380, maxH))
        return math.floor(w + 0.5), math.floor(h + 0.5)
    end

    local function ApplyKeptSize(logW)
        local db = ns.GetDB()
        local sz = db.world and db.world.window
        if type(sz) ~= "table" or (map.IsMaximized and map:IsMaximized()) then
            return false
        end
        local w, h = FitWindow(Safe.Number(sz[1], 700) or 700, Safe.Number(sz[2], 460) or 460, logW)
        if math_abs((Safe.Width(map, w) - logW) - w) < 0.5 and math_abs(Safe.Height(map, h) - h) < 0.5 then
            return false
        end
        if InCombatLockdown and InCombatLockdown() then
            resizeState.waiting = true
            return false
        end
        resizeState.ours = true
        securecallfunction(map.SetSize, map, w + logW, h)
        resizeState.ours = false
        return true
    end

    local function LayoutAfterResize(prevScale, prevX, prevY)
        if WM.SetHeld then
            WM.SetHeld(true)
        end
        if map.OnFrameSizeChanged then
            securecallfunction(map.OnFrameSizeChanged, map)
        end
        if map:IsShown() then
            local least = Limits()
            PanPainted(math_max(least, prevScale or least), prevX or 0.5, prevY or 0.5)
        end
        if WM.SetHeld then
            WM.SetHeld(false)
        end
        if WM.RefreshMapIcons then
            WM.RefreshMapIcons()
        end
    end

    if not resizeState.savedDefaultW then
        resizeState.savedDefaultW = Safe.Number(map.minimizedWidth, Safe.Width(map, 702)) or 702
        resizeState.savedDefaultH = Safe.Height(map, 534)
    end

    local gripParent = map.BorderFrame or map
    grip = CreateFrame("Button", "XiusMapsWorldResizeGrip", gripParent)
    grip:SetSize(18, 18)
    grip:SetPoint("BOTTOMRIGHT", gripParent, "BOTTOMRIGHT", -2, 2)
    grip:SetFrameLevel(gripParent:GetFrameLevel() + 30)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")

    local function OnResizeTick()
        local d = resizeState.drag
        if not d or not (IsMouseButtonDown and IsMouseButtonDown("LeftButton")) or (InCombatLockdown and InCombatLockdown()) or (map.IsMaximized and map:IsMaximized()) then
            grip:SetScript("OnUpdate", nil)
            if d and d.moved and not (InCombatLockdown and InCombatLockdown()) then
                LayoutAfterResize(d.scale, d.px, d.py)
            end
            resizeState.drag = nil
            return
        end
        local cx, cy = Safe.Cursor()
        if not (cx and cy) then
            return
        end
        local eff = Safe.Number(map:GetEffectiveScale(), 1) or 1
        local w, h = FitWindow(d.w + (cx - d.cx) / eff, d.h - (cy - d.cy) / eff, d.logW)
        ns.GetDB().world.window = { w, h }
        d.moved = ApplyKeptSize(d.logW) or d.moved
        if map.OnFrameSizeChanged then
            securecallfunction(map.OnFrameSizeChanged, map)
        end
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
    end

    grip:SetScript("OnMouseDown", function(_, button)
        if button ~= "LeftButton" or (InCombatLockdown and InCombatLockdown()) or (map.IsMaximized and map:IsMaximized()) then
            return
        end
        local cx, cy = Safe.Cursor()
        local lw = LogWidth()
        resizeState.drag = {
            cx = cx or 0,
            cy = cy or 0,
            w = Safe.Width(map, 702) - lw,
            h = Safe.Height(map, 534),
            logW = lw,
            scale = Safe.Number(container:GetCanvasScale(), 1) or 1,
            px = Safe.Number(container:GetNormalizedHorizontalScroll(), 0.5) or 0.5,
            py = Safe.Number(container:GetNormalizedVerticalScroll(), 0.5) or 0.5,
            moved = false,
        }
        grip:SetScript("OnUpdate", OnResizeTick)
    end)
    grip:SetScript("OnMouseUp", function()
        local d = resizeState.drag
        grip:SetScript("OnUpdate", nil)
        if d and d.moved and not (InCombatLockdown and InCombatLockdown()) then
            LayoutAfterResize(d.scale, d.px, d.py)
        end
        resizeState.drag = nil
    end)
    grip:SetScript("OnDoubleClick", function()
        if WM.ResetWindowSize then
            WM.ResetWindowSize()
        end
    end)
    grip:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText("Resize World Map", 1, 0.82, 0)
            GameTooltip:AddLine("Drag to resize  •  Double-click to reset", 0.85, 0.85, 0.85)
            GameTooltip:Show()
        end
    end)
    grip:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)

    local function UpdateGripVisibility()
        if grip then
            grip:SetShown(not (map.IsMaximized and map:IsMaximized()))
        end
    end
    hooksecurefunc(map, "SetSize", function(_, width)
        if not resizeState.ours then
            local lw = math_max(0, (Safe.Number(width, 0) or 0) - (Safe.Number(map.minimizedWidth, 702) or 702))
            ApplyKeptSize(lw)
        end
        UpdateGripVisibility()
    end)
    hooksecurefunc(map, "SetWidth", function(_, width)
        if not resizeState.ours then
            local lw = math_max(0, (Safe.Number(width, 0) or 0) - (Safe.Number(map.minimizedWidth, 702) or 702))
            ApplyKeptSize(lw)
        end
        UpdateGripVisibility()
    end)
    local function PlayerMapID()
        if not (C_Map and C_Map.GetBestMapForUnit) then
            return nil
        end
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        return ok and Safe.Number(mapID) or nil
    end

    local function InKnownCave(mapID)
        return mapID and type(ns.CaveData) == "table" and ns.CaveData[mapID] ~= nil
    end

    local function DisplayMapForPlayer()
        if MapUtil and type(MapUtil.GetDisplayableMapForPlayer) == "function" then
            local ok, mapID = pcall(MapUtil.GetDisplayableMapForPlayer)
            mapID = ok and Safe.Number(mapID) or nil
            if mapID then
                return mapID
            end
        end
        return PlayerMapID()
    end

    local function OutdoorFocusMap(mapID)
        local guard = 0
        while mapID and guard < 8 do
            guard = guard + 1
            if InKnownCave(mapID) then
                local ok, info = pcall(C_Map.GetMapInfo, mapID)
                mapID = ok and type(info) == "table" and not Safe.IsSecret(info) and Safe.Number(info.parentMapID) or nil
            elseif Geometry.IsZoneHost(mapID) and Geometry.GetWorldRect(mapID) then
                return mapID
            else
                return nil
            end
        end
        return nil
    end

    local function RememberOpeningView()
        local l, t, r, b = Geometry.View(map)
        opened = { map = Safe.Number(map:GetMapID()), left = l, top = t, right = r, bottom = b }
        pending = false
        stillFor = 0
        draggedFrom = nil
    end

    -- Whole current map in the window. Limits() is the scroll-out floor and
    -- shows the surrounding world, so opening uses the zone canvas itself.
    local function FitCurrentMapScale()
        local canvas = map and map:GetCanvas()
        local cw = Safe.Width(canvas, 1002)
        local ch = Safe.Height(canvas, 668)
        local vw = Safe.Width(container, cw)
        local vh = Safe.Height(container, ch)
        local fit = math_min(vw / math_max(1, cw), vh / math_max(1, ch))
        local minZoom = fit
        if container and container.GetScaleForMinZoom then
            minZoom = Safe.Number(container:GetScaleForMinZoom(), fit) or fit
        end
        if fit < minZoom then
            return minZoom
        end
        return fit
    end

    -- Opening the map returns to the player's zone and fits the whole zone in view.
    local function OpenOnPlayerZone()
        if not map or not map:IsShown() or not map.SetMapID or not container then
            return
        end
        local inCombat = InCombatLockdown and InCombatLockdown()
        local battleground = WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap()
        if battleground then
            if not inCombat and Safe.Number(map:GetMapID()) ~= battleground then
                securecallfunction(map.SetMapID, map, battleground)
            end
            if Safe.Number(map:GetMapID()) == battleground then
                local scale = FitCurrentMapScale()
                if container.InstantPanAndZoom then
                    securecallfunction(container.InstantPanAndZoom, container, scale, 0.5, 0.5, true)
                elseif map.ResetZoom then
                    securecallfunction(map.ResetZoom, map)
                elseif container.ResetZoom then
                    securecallfunction(container.ResetZoom, container)
                end
                RememberOpeningView()
                CheckWheelMode()
            end
            if WM.Refresh then
                WM.Refresh()
            end
            return
        end
        if WM.questFocus then
            return
        end
        local target = OutdoorFocusMap(DisplayMapForPlayer())
        if not target then
            return
        end
        if WM.SetHeld then
            WM.SetHeld(true)
        end
        if not inCombat and Safe.Number(map:GetMapID()) ~= target then
            securecallfunction(map.SetMapID, map, target)
        end
        if Safe.Number(map:GetMapID()) == target then
            local scale = FitCurrentMapScale()
            if container.InstantPanAndZoom then
                PanPainted(scale, 0.5, 0.5)
            elseif map.ResetZoom then
                securecallfunction(map.ResetZoom, map)
            elseif container.ResetZoom then
                securecallfunction(container.ResetZoom, container)
            end
            RememberOpeningView()
            CheckWheelMode()
        end
        if WM.SetHeld then
            WM.SetHeld(false)
        end
        if WM.Refresh then
            WM.Refresh()
        end
    end

    WM.FocusPlayerZone = function()
        WM.questFocus = nil
        OpenOnPlayerZone()
    end

    local function ModerateWindowSize()
        return 900, 620
    end

    local function ApplyWorldWindow()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        local db = ns.GetDB()
        db.world = db.world or {}
        if not db.world._mapSizeV2 then
            local sz = db.world.window
            local w = type(sz) == "table" and Safe.Number(sz[1]) or nil
            local h = type(sz) == "table" and Safe.Number(sz[2]) or nil
            -- The last default filled most of the screen. Keep a size the player chose.
            if not w or not h or w > 1040 or h > 740 then
                db.world.window = { ModerateWindowSize() }
            end
            db.world._mapSizeV2 = true
            db.world._largeMapV1 = nil
        end
        ApplyKeptSize(LogWidth())
    end

    local function SaveWorldPos()
        local db = ns.GetDB()
        db.world = db.world or {}
        local point, _, rel, x, y = map:GetPoint(1)
        if point and x and y then
            db.world.pos = { point, rel or point, x, y }
        end
    end

    local function RestoreWorldPos()
        local db = ns.GetDB()
        local pos = db.world and db.world.pos
        if type(pos) ~= "table" or not pos[1] or not pos[3] or not pos[4] then
            return
        end
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        map:ClearAllPoints()
        map:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3], pos[4])
    end

    local mapMovableHooked = false
    local function EnableWorldMove()
        if mapMovableHooked or (InCombatLockdown and InCombatLockdown()) then
            return
        end
        mapMovableHooked = true
        map:SetMovable(true)
        map:SetClampedToScreen(true)
        local parent = map.BorderFrame or map
        local drag = CreateFrame("Frame", nil, parent)
        drag:SetPoint("TOPLEFT", parent, "TOPLEFT", 70, -2)
        drag:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -90, -2)
        drag:SetHeight(30)
        drag:EnableMouse(true)
        drag:RegisterForDrag("LeftButton")
        drag:SetFrameLevel(parent:GetFrameLevel() + 20)
        drag:SetScript("OnDragStart", function()
            if InCombatLockdown and InCombatLockdown() then
                return
            end
            map:SetMovable(true)
            map:StartMoving()
        end)
        drag:SetScript("OnDragStop", function()
            map:StopMovingOrSizing()
            SaveWorldPos()
            if WM.QueueMapSettle then
                WM.QueueMapSettle()
            end
            if WM.RefreshMapIcons then
                WM.RefreshMapIcons()
            end
        end)
    end

    map:HookScript("OnHide", function()
        CleanScrollExtents()
    end)

    map:HookScript("OnShow", function()
        UpdateGripVisibility()
        if InCombatLockdown and InCombatLockdown() then
            return
        end
        userPanned = false
        EnableWorldMove()
        ApplyWorldWindow()
        RestoreWorldPos()
        pending = false
        stillFor = 0
        OpenOnPlayerZone()
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                RestoreWorldPos()
                if not userPanned and not AtOpening() then
                    OpenOnPlayerZone()
                end
                WidenPaintedExtents()
                CheckWheelMode()
            end)
            C_Timer.After(0.1, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                if not userPanned and not AtOpening() then
                    OpenOnPlayerZone()
                end
            end)
            C_Timer.After(0.25, function()
                if InCombatLockdown and InCombatLockdown() then
                    return
                end
                if not userPanned and not (IsMouseButtonDown and IsMouseButtonDown()) and WM.QueueMapSettle then
                    WM.QueueMapSettle()
                end
            end)
        end
    end)

    WM.ResetWindowSize = function()
        local db = ns.GetDB()
        db.world = db.world or {}
        db.world.window = { ModerateWindowSize() }
        db.world._mapSizeV2 = true
        db.world.pos = nil
        if not map or (InCombatLockdown and InCombatLockdown()) or (map.IsMaximized and map:IsMaximized()) then
            return
        end
        ApplyKeptSize(LogWidth())
        map:ClearAllPoints()
        map:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        LayoutAfterResize(nil, 0.5, 0.5)
    end

    UpdateGripVisibility()
    CheckWheelMode()
end

function WM.RefreshZoom()
    if not map then
        Attach()
    else
        CheckWheelMode()
    end
end

local settleToken = 0
local settledScale, settledX, settledY
function WM.QueueMapSettle()
    settleToken = settleToken + 1
    local token = settleToken
    if not (C_Timer and C_Timer.After) then
        return
    end
    C_Timer.After(0.15, function()
        if token ~= settleToken then
            return
        end
        if not map or not map:IsShown() or not container then
            WM.viewMoving = false
            return
        end
        if (IsMouseButtonDown and IsMouseButtonDown()) or driver:IsShown() or WM.held then
            WM.QueueMapSettle()
            return
        end
        if WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap() then
            WM.viewMoving = false
            return
        end
        local scale = Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
        local nx = Safe.Number(container.GetNormalizedHorizontalScroll and container:GetNormalizedHorizontalScroll(), 0.5) or 0.5
        local ny = Safe.Number(container.GetNormalizedVerticalScroll and container:GetNormalizedVerticalScroll(), 0.5) or 0.5
        WM.viewMoving = false
        -- Do not pan again here. Reapplying the pan rebuilds the limits and
        -- snaps the map back to where the drag started.
        if settledScale and math_abs(scale - settledScale) < 0.0005
            and math_abs(nx - settledX) < 0.0005 and math_abs(ny - settledY) < 0.0005 then
            if WM.RefreshPaintedSea then
                WM.RefreshPaintedSea()
            end
            return
        end
        settledScale, settledX, settledY = scale, nx, ny
        WidenPaintedExtents()
        if WM.RefreshPaintedSea then
            WM.RefreshPaintedSea()
        end
        if WM.Refresh then
            WM.Refresh()
        end
    end)
end

function WM.FocusMapPoint(mapID, x, y)
    mapID = Safe.Number(mapID)
    x = Safe.Number(x)
    y = Safe.Number(y)
    if not (mapID and x and y) then
        return
    end
    if not map then
        Attach()
    end
    if not map or not map.SetMapID then
        return
    end
    if not map:IsShown() then
        if ToggleWorldMap then
            pcall(ToggleWorldMap)
        elseif ShowUIPanel then
            pcall(ShowUIPanel, map)
        end
    end
    if WM.SetHeld then
        WM.SetHeld(true)
    end
    if Safe.Number(map:GetMapID()) ~= mapID then
        if not (InCombatLockdown and InCombatLockdown()) then
            securecallfunction(map.SetMapID, map, mapID)
        end
    end
    local function ZoomIn()
        if not map or not map:IsShown() then
            return
        end
        local host = Safe.Number(map:GetMapID())
        local u, v = x, y
        if host and host ~= mapID and Geometry.Convert then
            local cu, cv = Geometry.Convert(mapID, host, x, y)
            if cu and cv then
                u, v = cu, cv
            end
        end
        local canvasContainer = map.GetCanvasContainer and map:GetCanvasContainer() or container
        if not (canvasContainer and canvasContainer.InstantPanAndZoom) then
            return
        end
        local minZ = Safe.Number(canvasContainer.GetScaleForMinZoom and canvasContainer:GetScaleForMinZoom(), 1) or 1
        local maxZ = Safe.Number(canvasContainer.GetScaleForMaxZoom and canvasContainer:GetScaleForMaxZoom(), 8) or 8
        local target = math_min(maxZ, math_max(minZ * 3.4, minZ + 1.6))
        PanPainted(target, u, v)
        if WM.SetHeld then
            WM.SetHeld(false)
        end
        if WM.Refresh then
            WM.Refresh()
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, ZoomIn)
        C_Timer.After(0.08, ZoomIn)
    else
        ZoomIn()
    end
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" then
        Attach()
        if map then
            self:UnregisterAllEvents()
        end
    end
end)
