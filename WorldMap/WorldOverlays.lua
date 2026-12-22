--[[
    Xius Maps — Seamless Transparent WMO Interior Overlays
    Fades in transparent native WMO minimap geometry directly over the world terrain
    for underground cities (Ironforge, Undercity), Blizzard caves, and 250+ world
    mines, crypts, hives, and tunnels. Surface cities stay on high-res terrain art.
]]

local _, ns = ...

local type = type
local pairs = pairs
local pcall = pcall
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local math_floor = math.floor

local CreateFrame = CreateFrame
local WorldMapFrame = WorldMapFrame

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local MAP_W = 1002
local MAP_H = 668
local TILE = 256
local CAVE_MASK_ROOT = "Interface\\AddOns\\XiusMaps\\Textures\\Caves\\Masks\\"
local FADE_START = 0.42
local FADE_SPAN = 0.22
local CITY_FADE_START = 0.48
local CITY_FADE_SPAN = 0.22
local AUTO_FILL = 0.55

local caveLayer
local dimTex
local caveFrames = {}
local cityWMOFrames = {}
local caveWMOFrames = {}
local worldWMOFrames = {}
local worldByCont = nil
local perYardCache = {}
local baseGroups = nil
local hookedOnShow = false
local inAutoZoom = false

local function GetBaseName(name)
    if type(name) ~= "string" then
        return ""
    end
    local s = name:gsub("%s*%b()%s*$", "")
    return s:lower()
end

local function BuildGroups()
    if baseGroups then
        return baseGroups
    end
    baseGroups = {}
    if type(ns.CaveData) ~= "table" then
        return baseGroups
    end
    for id, cave in pairs(ns.CaveData) do
        local key = GetBaseName(cave[1])
        local grp = baseGroups[key]
        if not grp then
            grp = { primary = id, ids = {} }
            baseGroups[key] = grp
        elseif id < grp.primary then
            grp.primary = id
        end
        grp.ids[#grp.ids + 1] = id
    end
    return baseGroups
end

local function EnsureCaveLayer(pinParent)
    if not pinParent then
        return nil
    end
    local root = (pinParent.GetParent and pinParent:GetParent()) or pinParent
    if not root then
        return nil
    end
    if not caveLayer then
        caveLayer = CreateFrame("Frame", nil, root)
        caveLayer:SetAllPoints(root)
        caveLayer:EnableMouse(false)
        dimTex = caveLayer:CreateTexture(nil, "ARTWORK", nil, -8)
        dimTex:SetPoint("TOPLEFT", caveLayer, "TOPLEFT", -20000, 20000)
        dimTex:SetPoint("BOTTOMRIGHT", caveLayer, "BOTTOMRIGHT", 20000, -20000)
        dimTex:SetColorTexture(0.03, 0.03, 0.035, 1.0)
        dimTex:Hide()
    elseif caveLayer:GetParent() ~= root then
        caveLayer:SetParent(root)
        caveLayer:SetAllPoints(root)
    end
    local targetLevel = math_max(1, (pinParent:GetFrameLevel() or 8) - 2)
    if caveLayer:GetFrameLevel() ~= targetLevel then
        caveLayer:SetFrameLevel(targetLevel)
    end
    return caveLayer
end

local function PerYard(cont, host)
    local k = cont .. ":" .. host
    local cached = perYardCache[k]
    if cached ~= nil then
        if cached then
            return cached[1], cached[2]
        end
        return nil, nil
    end
    local u0, v0 = Geometry.WorldCoordsToHost(cont, 0, 0, host)
    local u1 = Geometry.WorldCoordsToHost(cont, 0, 1000, host)
    local _, v1 = Geometry.WorldCoordsToHost(cont, 1000, 0, host)
    if not (u0 and v0 and u1 and v1) then
        perYardCache[k] = false
        return nil, nil
    end
    local ku = math_abs(u1 - u0) / 1000
    local kv = math_abs(v1 - v0) / 1000
    if ku <= 0 or kv <= 0 then
        perYardCache[k] = false
        return nil, nil
    end
    perYardCache[k] = { ku, kv }
    return ku, kv
end

local function RectOnHost(cont, minX, minY, maxX, maxY, host)
    local u0, v0 = Geometry.WorldCoordsToHost(cont, minX, minY, host)
    local u1, v1 = Geometry.WorldCoordsToHost(cont, maxX, maxY, host)
    if not (u0 and v0 and u1 and v1) then
        return nil
    end
    local l = math_min(u0, u1)
    local r = math_max(u0, u1)
    local t = math_min(v0, v1)
    local b = math_max(v0, v1)
    if r <= l or b <= t then
        return nil
    end
    return l, r, t, b
end

local function GetOrCreateWMOFrame(cache, key, entry)
    local f = cache[key]
    if f then
        return f
    end
    f = CreateFrame("Frame", nil, caveLayer)
    f:SetAllPoints(caveLayer)
    f:SetFrameLevel(caveLayer:GetFrameLevel() + 1)
    f:EnableMouse(false)

    local pics = entry[6]
    local stride = (entry[7] == 8) and 8 or 7
    local n = pics and math_floor(#pics / stride) or 0
    local texList = {}
    for i = 1, n do
        local j = (i - 1) * stride
        local fid = pics[j + 1]
        local cx = pics[j + 2]
        local cy = pics[j + 3]
        local sideX, sideY, rot, u1, v0
        if stride == 8 then
            sideX = pics[j + 4]
            sideY = pics[j + 5]
            rot = pics[j + 6]
            u1 = pics[j + 7]
            v0 = pics[j + 8]
        else
            sideX = pics[j + 4]
            sideY = sideX
            rot = pics[j + 5]
            u1 = pics[j + 6]
            v0 = pics[j + 7]
        end
        local subLvl = math_min(7, math_max(-7, math_floor((i - 1) * 14 / math_max(1, n)) - 7))
        local tex = f:CreateTexture(nil, "ARTWORK", nil, subLvl)
        tex:SetTexture(fid, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE", "TRILINEAR")
        tex:SetTexCoord(0, u1, v0, 1)
        if rot and tex.SetRotation then
            tex:SetRotation(rot)
        end
        tex:SetVertexColor(0.96, 0.94, 0.90)
        texList[#texList + 1] = { tex = tex, cx = cx, cy = cy, sideX = sideX, sideY = sideY }
    end
    f._pics = texList
    f._lastHost = nil
    f._lastCW = nil
    f._lastCH = nil
    f:Hide()
    cache[key] = f
    return f
end

local function LayoutWMOFrame(f, entry, host, cw, ch, alpha)
    local texList = f._pics
    if not texList then
        return
    end
    local cont = entry[1]
    if f._lastHost ~= host or f._lastCW ~= cw or f._lastCH ~= ch then
        local ku, kv = PerYard(cont, host)
        if not (ku and kv) then
            f:Hide()
            return
        end
        for i = 1, #texList do
            local pd = texList[i]
            local u, v = Geometry.WorldCoordsToHost(cont, pd.cx, pd.cy, host)
            if u and v then
                local hu = pd.sideX * 0.5 * ku
                local hv = pd.sideY * 0.5 * kv
                pd.tex:ClearAllPoints()
                pd.tex:SetPoint("TOPLEFT", caveLayer, "TOPLEFT", (u - hu) * cw, -(v - hv) * ch)
                pd.tex:SetSize((2 * hu) * cw, (2 * hv) * ch)
                pd.tex:Show()
            else
                pd.tex:Hide()
            end
        end
        f._lastHost = host
        f._lastCW = cw
        f._lastCH = ch
    end
    for i = 1, #texList do
        texList[i].tex:SetAlpha(alpha)
    end
    f:Show()
end

local function GetOrCreateCaveFrame(id, cave)
    local f = caveFrames[id]
    if f then
        return f
    end
    f = CreateFrame("Frame", nil, caveLayer)
    f:SetAllPoints(caveLayer)
    f:SetFrameLevel(caveLayer:GetFrameLevel() + 1)
    f:EnableMouse(false)
    local mask = f.CreateMaskTexture and f:CreateMaskTexture()
    if mask then
        mask:SetTexture(CAVE_MASK_ROOT .. id .. ".tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        f._mask = mask
    end
    local tiles = cave[7]
    local texList = {}
    for r = 0, 2 do
        local v0 = (r * TILE) / MAP_H
        local hPx = (r < 2) and TILE or (MAP_H - r * TILE)
        local v1 = (r * TILE + hPx) / MAP_H
        local tcBottom = hPx / TILE
        for c = 0, 3 do
            local idx = r * 4 + c + 1
            local u0 = (c * TILE) / MAP_W
            local wPx = (c < 3) and TILE or (MAP_W - c * TILE)
            local u1 = (c * TILE + wPx) / MAP_W
            local tcRight = wPx / TILE
            local tex = f:CreateTexture(nil, "ARTWORK", nil, 2)
            tex:SetTexture(tiles and tiles[idx] or nil, "CLAMP", "CLAMP", "TRILINEAR")
            tex:SetTexCoord(0, tcRight, 0, tcBottom)
            if mask and tex.AddMaskTexture then
                pcall(tex.AddMaskTexture, tex, mask)
            end
            texList[idx] = { tex = tex, u0 = u0, u1 = u1, v0 = v0, v1 = v1 }
        end
    end
    f._tiles = texList
    f:Hide()
    caveFrames[id] = f
    return f
end

local function HideCache(cache)
    for _, f in pairs(cache) do
        if f then
            f:Hide()
        end
    end
end

local function PlayerCaveID()
    if not (C_Map and C_Map.GetBestMapForUnit and type(ns.CaveData) == "table") then
        return nil
    end
    local ok, cur = pcall(C_Map.GetBestMapForUnit, "player")
    cur = ok and Safe.Number(cur) or nil
    if cur and ns.CaveData[cur] then
        return cur
    end
    return nil
end

function WM.UpdateOverlays(parent, map, host, cw, ch, zoom, _)
    HideCache(caveFrames)
    HideCache(cityWMOFrames)
    HideCache(caveWMOFrames)
    HideCache(worldWMOFrames)
    if dimTex then
        dimTex:Hide()
    end
    local db = ns.GetDB()
    local w = db.world
    if not (w and w.enabled ~= false and map and host) then
        return
    end
    local layer = EnsureCaveLayer(parent)
    if not layer then
        return
    end
    local container = map.GetCanvasContainer and map:GetCanvasContainer()
    if not container then
        return
    end
    local scale = Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local vw = Safe.Width(container, MAP_W)
    local vh = Safe.Height(container, MAP_H)
    local invVW = 1 / math_max(1, vw)
    local invVH = 1 / math_max(1, vh)
    local maxAlpha = 0

    local pMap
    if C_Map and C_Map.GetBestMapForUnit then
        local ok, cur = pcall(C_Map.GetBestMapForUnit, "player")
        pMap = ok and Safe.Number(cur) or nil
    end

    -- 1. Underground Capital Cities (Ironforge, Undercity) — transparent WMO minimap
    -- Surface cities (Stormwind, Orgrimmar, Thunder Bluff, Darnassus) stay cleanly on satellite art.
    if type(ns.CityInteriors) == "table" then
        for cityID, entry in pairs(ns.CityInteriors) do
            local l, r, t, b = RectOnHost(entry[1], entry[2], entry[3], entry[4], entry[5], host)
            if l and r >= -0.1 and l <= 1.1 and b >= -0.1 and t <= 1.1 then
                local viewShare = math_max(((r - l) * cw * scale) * invVW, ((b - t) * ch * scale) * invVH)
                local alpha
                if pMap == cityID and viewShare >= CITY_FADE_START then
                    alpha = 1.0
                elseif viewShare >= CITY_FADE_START then
                    alpha = math_max(0, math_min(1, (viewShare - CITY_FADE_START) / CITY_FADE_SPAN))
                end
                if alpha and alpha > 0.01 then
                    local cf = GetOrCreateWMOFrame(cityWMOFrames, cityID, entry)
                    LayoutWMOFrame(cf, entry, host, cw, ch, alpha)
                end
            end
        end
    end

    if w.showCaves == false then
        if maxAlpha > 0.01 and dimTex then
            dimTex:SetAlpha(maxAlpha * 0.48)
            dimTex:Show()
        end
        return
    end

    -- 2. Blizzard Caves — prefer transparent WMO interiors; fall back to 4x3 tiles only if missing
    local pCave = PlayerCaveID()
    local groups = BuildGroups()
    local caveWMOs = ns.CaveInteriors

    for _, grp in pairs(groups) do
        local pickID = grp.primary
        if pCave then
            for i = 1, #grp.ids do
                if grp.ids[i] == pCave then
                    pickID = pCave
                    break
                end
            end
        end
        local cave = ns.CaveData and ns.CaveData[pickID]
        local wmoEntry = caveWMOs and caveWMOs[pickID] or nil
        if wmoEntry then
            local l, r, t, b = RectOnHost(wmoEntry[1], wmoEntry[2], wmoEntry[3], wmoEntry[4], wmoEntry[5], host)
            if l and r >= -0.1 and l <= 1.1 and b >= -0.1 and t <= 1.1 then
                local viewShare = math_max(((r - l) * cw * scale) * invVW, ((b - t) * ch * scale) * invVH)
                local alpha
                if pickID == pCave and viewShare >= FADE_START then
                    alpha = 1.0
                elseif viewShare >= FADE_START then
                    alpha = math_max(0, math_min(1, (viewShare - FADE_START) / FADE_SPAN))
                end
                if alpha and alpha > 0.01 then
                    local cf = GetOrCreateWMOFrame(caveWMOFrames, pickID, wmoEntry)
                    LayoutWMOFrame(cf, wmoEntry, host, cw, ch, alpha)
                    if alpha > maxAlpha then
                        maxAlpha = alpha
                    end
                end
            end
        elseif cave then
            local l, r, t, b = RectOnHost(cave[2], cave[5], cave[6], cave[3], cave[4], host)
            if l and r >= -0.1 and l <= 1.1 and b >= -0.1 and t <= 1.1 then
                local viewShare = math_max(((r - l) * cw * scale) * invVW, ((b - t) * ch * scale) * invVH)
                local alpha
                if pickID == pCave and viewShare >= FADE_START then
                    alpha = 1.0
                elseif viewShare >= FADE_START then
                    alpha = math_max(0, math_min(1, (viewShare - FADE_START) / FADE_SPAN))
                end
                if alpha and alpha > 0.01 then
                    if alpha > maxAlpha then
                        maxAlpha = alpha
                    end
                    local cf = GetOrCreateCaveFrame(pickID, cave)
                    if not cf._mask then
                        cf:Hide()
                    else
                    local fw = (r - l) * cw
                    local fh = (b - t) * ch
                    cf:ClearAllPoints()
                    cf:SetAllPoints(layer)
                    cf._mask:ClearAllPoints()
                    cf._mask:SetPoint("TOPLEFT", layer, "TOPLEFT", l * cw, -t * ch)
                    cf._mask:SetSize(fw, fh)
                    local texList = cf._tiles
                    for i = 1, #texList do
                        local td = texList[i]
                        td.tex:ClearAllPoints()
                        td.tex:SetPoint("TOPLEFT", layer, "TOPLEFT", (l + td.u0 * (r - l)) * cw, -(t + td.v0 * (b - t)) * ch)
                        td.tex:SetSize((td.u1 - td.u0) * fw + 0.5, (td.v1 - td.v0) * fh + 0.5)
                        td.tex:SetAlpha(alpha)
                    end
                    cf:Show()
                    end
                end
            end
        end
    end

    -- 3. World Mines, Crypts, Hives & Tunnels — transparent WMO minimap interiors
    if type(ns.WorldInteriors) == "table" then
        if not worldByCont then
            worldByCont = { [0] = {}, [1] = {} }
            for idx = 1, #ns.WorldInteriors do
                local entry = ns.WorldInteriors[idx]
                local bucket = worldByCont[entry[1]]
                if bucket then
                    bucket[#bucket + 1] = { idx = idx, entry = entry }
                end
            end
        end
        local contIdx = Geometry.ContinentIndexForHost and Geometry.ContinentIndexForHost(host)
        local bucket = contIdx and worldByCont[contIdx]
        if bucket then
            for i = 1, #bucket do
                local item = bucket[i]
                local entry = item.entry
                local l, r, t, b = RectOnHost(entry[1], entry[2], entry[3], entry[4], entry[5], host)
                if l and r >= -0.08 and l <= 1.08 and b >= -0.08 and t <= 1.08 then
                    local viewShare = math_max(((r - l) * cw * scale) * invVW, ((b - t) * ch * scale) * invVH)
                    if viewShare >= FADE_START then
                        local alpha = math_max(0, math_min(1, (viewShare - FADE_START) / FADE_SPAN))
                        if alpha > 0.01 then
                            local cf = GetOrCreateWMOFrame(worldWMOFrames, item.idx, entry)
                            LayoutWMOFrame(cf, entry, host, cw, ch, alpha)
                            if alpha > maxAlpha then
                                maxAlpha = alpha
                            end
                        end
                    end
                end
            end
        else
            for idx = 1, #ns.WorldInteriors do
                local entry = ns.WorldInteriors[idx]
                local l, r, t, b = RectOnHost(entry[1], entry[2], entry[3], entry[4], entry[5], host)
                if l and r >= -0.08 and l <= 1.08 and b >= -0.08 and t <= 1.08 then
                    local viewShare = math_max(((r - l) * cw * scale) * invVW, ((b - t) * ch * scale) * invVH)
                    if viewShare >= FADE_START then
                        local alpha = math_max(0, math_min(1, (viewShare - FADE_START) / FADE_SPAN))
                        if alpha > 0.01 then
                            local cf = GetOrCreateWMOFrame(worldWMOFrames, idx, entry)
                            LayoutWMOFrame(cf, entry, host, cw, ch, alpha)
                            if alpha > maxAlpha then
                                maxAlpha = alpha
                            end
                        end
                    end
                end
            end
        end
    end

    if maxAlpha > 0.01 and dimTex then
        dimTex:SetAlpha(maxAlpha * 0.48)
        dimTex:Show()
    end
end

local function AutoZoomIfInCave()
    if inAutoZoom or not (WorldMapFrame and WorldMapFrame:IsShown()) then
        return
    end
    local db = ns.GetDB()
    if not (db.world and db.world.enabled ~= false and db.world.showCaves ~= false) then
        return
    end
    local caveID = PlayerCaveID()
    if not caveID then
        return
    end
    local cave = ns.CaveData[caveID]
    if not cave then
        return
    end
    local parentZone
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, caveID)
        parentZone = ok and type(info) == "table" and not Safe.IsSecret(info) and Safe.Number(info.parentMapID) or nil
    end
    if not (parentZone and Geometry.IsSupportedHost(parentZone)) then
        parentZone = (cave[2] == 0) and 1415 or 1414
    end
    inAutoZoom = true
    if not (InCombatLockdown and InCombatLockdown()) and Safe.Number(WorldMapFrame:GetMapID()) ~= parentZone and WorldMapFrame.SetMapID and securecallfunction then
        securecallfunction(WorldMapFrame.SetMapID, WorldMapFrame, parentZone)
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            inAutoZoom = false
            if not (WorldMapFrame and WorldMapFrame:IsShown()) then
                return
            end
            local container = WorldMapFrame.GetCanvasContainer and WorldMapFrame:GetCanvasContainer()
            local canvas = WorldMapFrame.GetCanvas and WorldMapFrame:GetCanvas()
            if not (container and canvas) then
                return
            end
            local host = Safe.Number(WorldMapFrame:GetMapID())
            local wmoEntry = ns.CaveInteriors and ns.CaveInteriors[caveID] or nil
            local l, r, t, b
            if wmoEntry then
                l, r, t, b = RectOnHost(wmoEntry[1], wmoEntry[2], wmoEntry[3], wmoEntry[4], wmoEntry[5], host)
            else
                l, r, t, b = RectOnHost(cave[2], cave[5], cave[6], cave[3], cave[4], host)
            end
            if not l then
                return
            end
            local cw = Safe.Width(canvas, MAP_W)
            local ch = Safe.Height(canvas, MAP_H)
            local vw = Safe.Width(container, MAP_W)
            local vh = Safe.Height(container, MAP_H)
            local target = math_min(vw / math_max(1, (r - l) * cw), vh / math_max(1, (b - t) * ch)) * AUTO_FILL
            local minZ = Safe.Number(container.GetScaleForMinZoom and container:GetScaleForMinZoom(), 1) or 1
            local maxZ = Safe.Number(container.GetScaleForMaxZoom and container:GetScaleForMaxZoom(), 48) or 48
            target = math_max(minZ, math_min(maxZ, target))
            local cu = (l + r) * 0.5
            local cv = (t + b) * 0.5
            if WM.PanPainted then
                WM.PanPainted(target, cu, cv)
            elseif container.InstantPanAndZoom then
                pcall(container.InstantPanAndZoom, container, target, cu, cv)
            elseif container.SetZoomTarget then
                pcall(container.SetZoomTarget, container, target)
            end
            if WM.Refresh then
                WM.Refresh()
            end
        end)
    else
        inAutoZoom = false
    end
end

local function HookWorldMap()
    if hookedOnShow or not WorldMapFrame then
        return
    end
    hookedOnShow = true
    WorldMapFrame:HookScript("OnShow", AutoZoomIfInCave)
end

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" then
        HookWorldMap()
        if hookedOnShow then
            self:UnregisterAllEvents()
        end
    end
end)
