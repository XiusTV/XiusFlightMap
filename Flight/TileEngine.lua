--[[
    Xius Maps — Flight — Multi-LOD Unified World & Continent Land Engine
    Renders the blue Azeroth world map (WG) underneath coastline-masked
    multi-LOD continent land tiles for Eastern Kingdoms & Kalimdor, plus Outland.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local math_ceil = math.ceil
local table_remove = table.remove
local table_sort = table.sort
local GetTime = GetTime

local Safe = ns.Safe
local Data = ns.Data
local TileEngine = {}
ns.TileEngine = TileEngine

local WORLD_MAP_ID = 947
local WORLD_BASE_W = 1500
local WORLD_BASE_H = 1000
local CACHE_LIMIT = 360
local MASK_ROOT = "Interface\\AddOns\\XiusMaps\\Textures\\Masks\\"
local WG_BASE_TEX = Data.OCEAN_ROOT .. "sea.tga"
local SEA_U = 1536 / 2048
local PARCHMENT_TEX = Data.SEA_ROOT .. "parchment.tga"
local PARCHMENT_TILE = 256
local LAND_DETAIL_MAX_TILES = 64
local LAND_LOD2_SCALE = 2.2
local LAND_LOD1_SCALE = 4.5
local LAND_LOD_SUBLEVEL = { [3] = 0, [2] = 1, [1] = 2 }

local MASK_FILES = {
    [0] = MASK_ROOT .. "ek_land.tga",
    [1] = MASK_ROOT .. "ka_land.tga",
}

local CONTINENT_LAYER_BY_MAP = {
    [0] = "EK",
    [1] = "KA",
}

local state = {
    viewport = nil,
    canvas = nil,
    bgTex = nil,
    wgBaseTex = nil,
    layers = {},
    nativeLayer = nil,
    nativePool = {},
    continentID = 1415,
    displayMapID = WORLD_MAP_ID,
    viewMode = "continent",
    usePainted = true,
    useUnifiedWorld = false,
    landRoot = nil,
    landContainers = {},
    landMasks = {},
    landTileCache = {},
    landTilePool = {},
    landActive = 0,
    landBounds = {},
    preloadDone = false,
    parchmentLayer = nil,
    parchmentTiles = {},
    seaStyle = "painted",
    rect = nil,
    contLayer = nil,
    baseW = WORLD_BASE_W,
    baseH = WORLD_BASE_H,
    kx = WORLD_BASE_W / Data.WORLD.size[1],
    ky = WORLD_BASE_H / Data.WORLD.size[2],
    placements = {},
    pool = {},
    cache = {},
    nCached = 0,
    frameToken = 0,
}

local function UpdateLandBounds()
    local kx = WORLD_BASE_W / Data.WORLD.size[1]
    local ky = WORLD_BASE_H / Data.WORLD.size[2]
    for m, short in pairs(CONTINENT_LAYER_BY_MAP) do
        local def = Data.LAYERS[short]
        local t = Data.WORLD.maps[m]
        local lc = Data.LAND_CANVASES and Data.LAND_CANVASES[m]
        local lod = lc and lc.lods and lc.lods[3]
        if def and t and lc and lod and lod.scale and lod.scale > 0 then
            -- The coastline mask belongs on the land canvas, the same rectangle
            -- the world map uses. The older continent layer rectangle is offset
            -- from that canvas and clips island edges such as Darnassus.
            local ox = (t.au + (-lc.ymax) * t.ku) * kx
            local oy = (t.av + (-lc.xmax) * t.kv) * ky
            local cw = t.ku * (lod.width / lod.scale) * kx
            local ch = t.kv * (lod.height / lod.scale) * ky
            state.landBounds[m] = { ox = ox, oy = oy, cw = cw, ch = ch, x0 = ox, y0 = oy, x1 = ox + cw, y1 = oy + ch }
        end
    end
end

function TileEngine.Init(viewport)
    if state.canvas then
        return state.canvas
    end
    state.viewport = viewport
    UpdateLandBounds()

    local canvas = CreateFrame("Frame", nil, viewport)
    canvas:SetSize(state.baseW, state.baseH)
    canvas:SetPoint("TOPLEFT", viewport, "TOPLEFT", 0, 0)
    state.canvas = canvas

    local bgTex = canvas:CreateTexture(nil, "BACKGROUND", nil, -2)
    bgTex:SetAllPoints(canvas)
    bgTex:SetColorTexture(0.05, 0.09, 0.13, 1)
    state.bgTex = bgTex

    local bg = CreateFrame("Frame", nil, canvas)
    bg:SetAllPoints(canvas)
    bg:SetFrameLevel(canvas:GetFrameLevel() + 1)

    local wgBaseTex = bg:CreateTexture(nil, "ARTWORK", nil, -4)
    wgBaseTex:SetAllPoints(bg)
    wgBaseTex:SetTexture(WG_BASE_TEX, "CLAMP", "CLAMP", "LINEAR")
    wgBaseTex:SetTexCoord(0, SEA_U, 0, 1)
    wgBaseTex:Show()
    state.wgBaseTex = wgBaseTex

    local parchmentLayer = CreateFrame("Frame", nil, canvas)
    parchmentLayer:SetAllPoints(canvas)
    parchmentLayer:SetFrameLevel(canvas:GetFrameLevel() + 1)
    parchmentLayer:Hide()
    state.parchmentLayer = parchmentLayer

    -- Unified Maelstrom (4 static layers) & Zephras Isle matching the World Map
    local maelSpecs = {
        { file = "maelstrom.blp",  alpha = 0.85, mult = 1.0,  rot = 0.0 },
        { file = "maelstrom1.blp", alpha = 0.72, mult = 1.0,  rot = 1.25 },
        { file = "maelstrom2.blp", alpha = 0.58, mult = 1.05, rot = 0.70 },
        { file = "maelstrom6.blp", alpha = 0.75, mult = 0.95, rot = 0.0 },
    }
    local maelU, maelV, maelR, aspect = 0.499, 0.5105, 0.118, WORLD_BASE_W / WORLD_BASE_H
    for i = 1, #maelSpecs do
        local spec = maelSpecs[i]
        local mt = bg:CreateTexture(nil, "ARTWORK", nil, -4 + i)
        mt:SetTexture(Data.OCEAN_ROOT .. spec.file, "CLAMP", "CLAMP", "TRILINEAR")
        mt:SetAlpha(spec.alpha)
        if spec.rot ~= 0 and mt.SetRotation then
            mt:SetRotation(spec.rot)
        end
        local ry = maelR * spec.mult
        local rx = ry / aspect
        mt:SetPoint("TOPLEFT", bg, "TOPLEFT", (maelU - rx) * WORLD_BASE_W, -(maelV - ry) * WORLD_BASE_H)
        mt:SetPoint("BOTTOMRIGHT", bg, "TOPLEFT", (maelU + rx) * WORLD_BASE_W, -(maelV + ry) * WORLD_BASE_H)
        -- The painted sea already includes the Maelstrom.
        mt:Hide()
    end

    local isleRoot = Data.TEX_ROOT .. "Isle\\"
    local isleSh = bg:CreateTexture(nil, "ARTWORK", nil, 1)
    isleSh:SetTexture(isleRoot .. "shadow.blp", "CLAMP", "CLAMP", "TRILINEAR")
    isleSh:SetTexCoord(0, 0.80859375, 0, 0.5078125)
    isleSh:SetAlpha(0.55)
    isleSh:SetPoint("TOPLEFT", bg, "TOPLEFT", 0.3422166 * WORLD_BASE_W, -0.5855390 * WORLD_BASE_H)
    isleSh:SetPoint("BOTTOMRIGHT", bg, "TOPLEFT", (0.3422166 + 0.0463087) * WORLD_BASE_W, -(0.5855390 + 0.0872483) * WORLD_BASE_H)
    isleSh:Show()

    local isleTex = bg:CreateTexture(nil, "ARTWORK", nil, 2)
    isleTex:SetTexture(isleRoot .. "3\\0_0.blp", "CLAMP", "CLAMP", "TRILINEAR")
    isleTex:SetTexCoord(0, 318 / 512, 0, 425 / 512)
    local iw, ih = 318 * 0.0001118568, 425 * 0.0001677852
    isleTex:SetPoint("TOPLEFT", bg, "TOPLEFT", 0.3475858 * WORLD_BASE_W, -0.5935927 * WORLD_BASE_H)
    isleTex:SetPoint("BOTTOMRIGHT", bg, "TOPLEFT", (0.3475858 + iw) * WORLD_BASE_W, -(0.5935927 + ih) * WORLD_BASE_H)
    isleTex:Show()

    local cont = CreateFrame("Frame", nil, canvas)
    cont:SetAllPoints(canvas)
    cont:SetFrameLevel(canvas:GetFrameLevel() + 2)

    local landRoot = CreateFrame("Frame", nil, canvas)
    landRoot:SetAllPoints(canvas)
    landRoot:SetFrameLevel(canvas:GetFrameLevel() + 2)
    landRoot:Hide()
    state.landRoot = landRoot

    for m, b in pairs(state.landBounds) do
        local cf = CreateFrame("Frame", nil, landRoot)
        cf:ClearAllPoints()
        cf:SetPoint("TOPLEFT", landRoot, "TOPLEFT", b.ox, -b.oy)
        cf:SetSize(b.cw, b.ch)
        local maskTex = cf:CreateMaskTexture()
        maskTex:SetAllPoints(cf)
        maskTex:SetTexture(MASK_FILES[m], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        state.landContainers[m] = cf
        state.landMasks[m] = maskTex
    end

    local nativeLayer = CreateFrame("Frame", nil, canvas)
    nativeLayer:SetAllPoints(canvas)
    nativeLayer:SetFrameLevel(canvas:GetFrameLevel() + 3)
    nativeLayer:Hide()

    state.layers = { world = bg, continent = cont, land = landRoot }
    state.nativeLayer = nativeLayer
    TileEngine.ApplySeaStyle()
    return canvas
end

function TileEngine.GetCanvas()
    return state.canvas
end

function TileEngine.GetDimensions()
    return state.baseW, state.baseH
end

function TileEngine.GetDisplayMapID()
    return state.displayMapID
end

function TileEngine.GetViewMode()
    return state.viewMode
end

function TileEngine.Preload()
    if state.preloadDone or not UIParent then
        return
    end
    state.preloadDone = true
    local pf = CreateFrame("Frame", nil, UIParent)
    pf:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", -64, -64)
    pf:SetSize(8, 8)
    pf:SetAlpha(0.01)
    local warmPaths = { WG_BASE_TEX, MASK_FILES[0], MASK_FILES[1] }
    for i = 1, #warmPaths do
        local t = pf:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints(pf)
        t:SetTexture(warmPaths[i], "CLAMP", "CLAMP", "LINEAR")
    end
    pf:Show()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, function()
            pf:Hide()
        end)
    else
        pf:Hide()
    end
end

function TileEngine.GetTileCount()
    local n = 0
    if state.usePainted then
        for _, tex in pairs(state.cache) do
            if tex:IsShown() then
                n = n + 1
            end
        end
        if state.useUnifiedWorld then
            n = n + 1 + (state.landActive or 0)
        end
    else
        for _, tex in ipairs(state.nativePool) do
            if tex:IsShown() then
                n = n + 1
            end
        end
    end
    return n
end

local function ParkLandTiles()
    for cacheKey, tex in pairs(state.landTileCache) do
        tex:Hide()
        state.landTileCache[cacheKey] = nil
        state.landTilePool[#state.landTilePool + 1] = tex
    end
    state.landActive = 0
end

local function ParkAllTiles()
    for _, tex in pairs(state.cache) do
        tex:Hide()
    end
    ParkLandTiles()
    if state.landRoot then
        state.landRoot:Hide()
    end
    for _, tex in ipairs(state.nativePool) do
        tex:Hide()
        tex:SetTexture(nil)
    end
end

local function AcquirePaintedTexture(layerFrame)
    local tex = table_remove(state.pool)
    if not tex then
        tex = layerFrame:CreateTexture(nil, "ARTWORK")
    elseif tex:GetParent() ~= layerFrame then
        tex:SetParent(layerFrame)
    end
    return tex
end

local function SetupNativeOutland(mapID)
    state.usePainted = false
    state.useUnifiedWorld = false
    if state.layers.world then state.layers.world:Hide() end
    if state.layers.continent then state.layers.continent:Hide() end
    if state.landRoot then state.landRoot:Hide() end
    if state.nativeLayer then state.nativeLayer:Show() end
    ParkAllTiles()

    local lw, lh, tw, th = 1002, 668, 256, 256
    if C_Map and C_Map.GetMapArtLayers then
        local ok, layers = pcall(C_Map.GetMapArtLayers, mapID)
        local L = ok and not Safe.IsSecret(layers) and type(layers) == "table" and layers[1] or nil
        if type(L) == "table" and not Safe.IsSecret(L) then
            lw = Safe.Number(L.layerWidth, lw) or lw
            lh = Safe.Number(L.layerHeight, lh) or lh
            tw = Safe.Number(L.tileWidth, tw) or tw
            th = Safe.Number(L.tileHeight, th) or th
        end
    end
    state.baseW, state.baseH = lw, lh
    if state.canvas then
        state.canvas:SetSize(lw, lh)
    end

    if C_Map and C_Map.GetMapArtLayerTextures and state.nativeLayer then
        local okT, list = pcall(C_Map.GetMapArtLayerTextures, mapID, 1)
        if okT and not Safe.IsSecret(list) and type(list) == "table" then
            local cols, rows, idx = math_ceil(lw / tw), math_ceil(lh / th), 0
            for row = 0, rows - 1 do
                for col = 0, cols - 1 do
                    local texID = list[row * cols + col + 1]
                    if texID and not Safe.IsSecret(texID) then
                        idx = idx + 1
                        local tex = state.nativePool[idx]
                        if not tex then
                            tex = state.nativeLayer:CreateTexture(nil, "ARTWORK", nil, 0)
                            state.nativePool[idx] = tex
                        end
                        local x, y = col * tw, row * th
                        tex:ClearAllPoints()
                        tex:SetPoint("TOPLEFT", state.nativeLayer, "TOPLEFT", x, -y)
                        tex:SetSize(math_min(tw, lw - x), math_min(th, lh - y))
                        tex:SetTexCoord(0, 1, 0, 1)
                        tex:SetTexture(texID)
                        tex:Show()
                    end
                end
            end
        end
    end
end

local function EnsureLandTile(mapIndex, landCanvas, lvl, lod, col, row, idx, def, skx, sky, cf, maskTex)
    local cacheKey = mapIndex * 65536 + lvl * 16384 + idx
    local tex = state.landTileCache[cacheKey]
    if not tex then
        tex = table_remove(state.landTilePool)
        if not tex then
            tex = cf:CreateTexture(nil, "ARTWORK", nil, LAND_LOD_SUBLEVEL[lvl] or 0)
        elseif tex:GetParent() ~= cf then
            tex:SetParent(cf)
        end
        tex:SetDrawLayer("ARTWORK", LAND_LOD_SUBLEVEL[lvl] or 0)
        if tex._landMask ~= maskTex then
            if tex._landMask and tex.RemoveMaskTexture then
                pcall(tex.RemoveMaskTexture, tex, tex._landMask)
            end
            if maskTex and tex.AddMaskTexture then
                tex:AddMaskTexture(maskTex)
            end
            tex._landMask = maskTex
        end
        local left = col * lod.stride
        local top = row * lod.stride
        local w = (col < lod.cols - 1) and lod.stride or (lod.width - left)
        local h = (row < lod.rows - 1) and lod.stride or (lod.height - top)
        local tu0 = -landCanvas.ymax + left / lod.scale
        local tv0 = -landCanvas.xmax + top / lod.scale
        local tu1 = -landCanvas.ymax + (left + w) / lod.scale
        local tv1 = -landCanvas.xmax + (top + h) / lod.scale
        local px = (left / lod.scale) * skx
        local py = (top / lod.scale) * sky
        local pw = (tu1 - tu0) * skx
        local ph = (tv1 - tv0) * sky
        local tileSize = landCanvas.tile or 512
        local path = Data.LAND_TILE_ROOT .. landCanvas.dir .. "\\" .. lvl .. "\\" .. row .. "_" .. col .. ".blp"
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", cf, "TOPLEFT", px, -py)
        tex:SetSize(pw, ph)
        tex:SetTexCoord(0, w / tileSize, 0, h / tileSize)
        if tex.SetSnapToPixelGrid then
            tex:SetSnapToPixelGrid(false)
        end
        if tex.SetTexelSnappingBias then
            tex:SetTexelSnappingBias(0)
        end
        tex:SetVertexColor(1, 1, 1, 1)
        tex:SetTexture(path, "CLAMP", "CLAMP", "LINEAR")
        tex:Show()
        state.landTileCache[cacheKey] = tex
    end
    tex._landToken = state.frameToken
end

local function DrawLandLOD(mapIndex, landCanvas, lvl, def, t, kx, ky, ix0, iy0, ix1, iy1, cf, maskTex, enforceCap)
    local lod = landCanvas.lods and landCanvas.lods[lvl]
    if not lod then
        return 0
    end
    local uMin = (ix0 / kx - t.au) / t.ku
    local uMax = (ix1 / kx - t.au) / t.ku
    local vMin = (iy0 / ky - t.av) / t.kv
    local vMax = (iy1 / ky - t.av) / t.kv
    local c0 = math_max(0, math_floor((uMin + landCanvas.ymax) * lod.scale / lod.stride))
    local c1 = math_min(lod.cols - 1, math_floor((uMax + landCanvas.ymax) * lod.scale / lod.stride))
    local r0 = math_max(0, math_floor((vMin + landCanvas.xmax) * lod.scale / lod.stride))
    local r1 = math_min(lod.rows - 1, math_floor((vMax + landCanvas.xmax) * lod.scale / lod.stride))
    if c1 < c0 or r1 < r0 then
        return 0
    end
    local tiles = lod.tiles
    if enforceCap then
        local needed = 0
        for row = r0, r1 do
            local rowOff = row * lod.cols
            for col = c0, c1 do
                if tiles[rowOff + col] then
                    needed = needed + 1
                    if needed > LAND_DETAIL_MAX_TILES then
                        return 0
                    end
                end
            end
        end
    end
    local skx = t.ku * kx
    local sky = t.kv * ky
    local drawn = 0
    for row = r0, r1 do
        local rowOff = row * lod.cols
        for col = c0, c1 do
            local idx = rowOff + col
            if tiles[idx] then
                EnsureLandTile(mapIndex, landCanvas, lvl, lod, col, row, idx, def, skx, sky, cf, maskTex)
                drawn = drawn + 1
            end
        end
    end
    return drawn
end

local function UpdateLandTiles(vx0, vy0, vx1, vy1, scale)
    local landCanvases = Data.LAND_CANVASES
    if not landCanvases then
        return
    end
    local kx = WORLD_BASE_W / Data.WORLD.size[1]
    local ky = WORLD_BASE_H / Data.WORLD.size[2]
    local active = 0
    for m = 0, 1 do
        local b = state.landBounds[m]
        local cf = state.landContainers[m]
        local short = CONTINENT_LAYER_BY_MAP[m]
        local def = short and Data.LAYERS[short]
        local t = Data.WORLD.maps[m]
        local lc = landCanvases[m]
        local maskTex = state.landMasks[m]
        if b and cf and def and t and lc and vx1 >= b.x0 and vx0 <= b.x1 and vy1 >= b.y0 and vy0 <= b.y1 then
            local ix0 = math_max(b.x0, vx0)
            local ix1 = math_min(b.x1, vx1)
            local iy0 = math_max(b.y0, vy0)
            local iy1 = math_min(b.y1, vy1)
            active = active + DrawLandLOD(m, lc, 3, def, t, kx, ky, ix0, iy0, ix1, iy1, cf, maskTex, false)
            if scale >= LAND_LOD2_SCALE then
                active = active + DrawLandLOD(m, lc, 2, def, t, kx, ky, ix0, iy0, ix1, iy1, cf, maskTex, true)
            end
            if scale >= LAND_LOD1_SCALE then
                active = active + DrawLandLOD(m, lc, 1, def, t, kx, ky, ix0, iy0, ix1, iy1, cf, maskTex, true)
            end
        end
    end
    for cacheKey, tex in pairs(state.landTileCache) do
        if tex._landToken ~= state.frameToken then
            tex:Hide()
            state.landTileCache[cacheKey] = nil
            state.landTilePool[#state.landTilePool + 1] = tex
        end
    end
    state.landActive = active
end

local function LayerForContinent(uiMapID)
    local cont = Data.CONTINENTS[uiMapID]
    if not cont or not cont.layer then
        return nil
    end
    local def = Data.LAYERS[cont.layer]
    if not (def and def.kind == "continent") then
        return nil
    end
    return cont.layer, def
end

function TileEngine.SetMap(uiMapID, viewMode)
    local rect = Data.GetContinentRect(uiMapID)
    if not rect then
        return false
    end
    local contBase = Data.CONTINENTS[uiMapID]
    local mode = (viewMode == "world") and "world" or "continent"
    if contBase and contBase.notOnAzeroth then
        mode = "continent"
    end
    state.continentID = uiMapID
    state.viewMode = mode
    state.rect = rect
    state.contLayer = nil

    ParkAllTiles()

    if contBase and contBase.notOnAzeroth then
        state.displayMapID = uiMapID
        SetupNativeOutland(uiMapID)
        TileEngine.ApplySeaStyle()
        return true
    end

    -- Azeroth (Eastern Kingdoms / Kalimdor / World): unified 1500x1000 blue WG
    -- world map with coastline-masked multi-LOD continent land tiles on top.
    state.usePainted = true
    state.useUnifiedWorld = true
    state.displayMapID = (mode == "world") and WORLD_MAP_ID or uiMapID
    state.baseW = WORLD_BASE_W
    state.baseH = WORLD_BASE_H
    state.kx = WORLD_BASE_W / Data.WORLD.size[1]
    state.ky = WORLD_BASE_H / Data.WORLD.size[2]
    if state.nativeLayer then
        state.nativeLayer:Hide()
    end
    if state.canvas then
        state.canvas:SetSize(state.baseW, state.baseH)
    end
    if state.bgTex then
        state.bgTex:SetColorTexture(0.05, 0.09, 0.13, 1)
    end
    if state.layers.world then
        state.layers.world:Show()
    end
    if state.layers.continent then
        state.layers.continent:Hide()
    end
    if state.landRoot then
        state.landRoot:Show()
    end
    for m = 0, 1 do
        if state.landContainers[m] then
            state.landContainers[m]:Show()
        end
    end

    local placements = {}
    state.placements = placements
    TileEngine.ApplySeaStyle()
    return true
end

-- True when a canvas point belongs to the active view (all of Azeroth in unified mode).
function TileEngine.IsOnActiveContinent(cx, cy)
    if state.useUnifiedWorld or state.viewMode == "world" or state.contLayer or not (cx and cy) then
        return true
    end
    local x0, y0, x1, y1 = TileEngine.GetContinentCanvasBounds(state.continentID)
    local pad = 24
    return cx >= (x0 - pad) and cx <= (x1 + pad) and cy >= (y0 - pad) and cy <= (y1 + pad)
end

function TileEngine.SetContinent(uiMapID)
    return TileEngine.SetMap(uiMapID, state.viewMode)
end

function TileEngine.WorldToCanvas(mapIndex, u, v)
    if not (u and v) then
        return nil, nil
    end
    -- Continent-level canvas: project stitch yards into the active layer only.
    local L = state.contLayer
    if state.viewMode == "continent" and L then
        if mapIndex and mapIndex ~= L.map then
            return nil, nil
        end
        local uw = (L.u1 - L.u0)
        local vh = (L.v1 - L.v0)
        if uw == 0 or vh == 0 then
            return nil, nil
        end
        local nx = (u - L.u0) / uw
        local ny = (v - L.v0) / vh
        return nx * state.baseW, ny * state.baseH, nx, ny
    end
    local t = Data.WORLD.maps[mapIndex]
    if not t then
        return nil, nil
    end
    local wx = (t.au + u * t.ku) / Data.WORLD.size[1]
    local wy = (t.av + v * t.kv) / Data.WORLD.size[2]
    return wx * state.baseW, wy * state.baseH, wx, wy
end

-- Classic continent yards (wx, wy) → painted canvas. Matches the painted
-- transform used by GetWorldPosFromMapPos (axes: u = -wy, v = -wx).
function TileEngine.YardsToCanvas(mapIndex, wx, wy)
    wx = Safe.Number(wx)
    wy = Safe.Number(wy)
    if not (wx and wy) then
        return nil, nil
    end
    return TileEngine.WorldToCanvas(mapIndex or 0, -wy, -wx)
end

function TileEngine.ProjectTaxiNodeToCanvas(u, v, continentMapID, canvasMapID)
    if not (u and v) then
        return nil, nil, nil, nil
    end
    local srcID = continentMapID or state.continentID
    local contBase = Data.CONTINENTS[srcID]
    if not state.usePainted or (contBase and contBase.notOnAzeroth) then
        return u * state.baseW, v * state.baseH, u, v
    end

    local rect = Data.GetContinentRect(srcID) or state.rect
    if not rect then
        return nil, nil, nil, nil
    end

    if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, c, p = pcall(C_Map.GetWorldPosFromMapPos, srcID, CreateVector2D(u, v))
        c = ok and Safe.Number(c) or nil
        if c and p and not Safe.IsSecret(p) and Data.WORLD.maps[c] then
            local wx, wy = Safe.XY(p)
            if wx and wy then
                return TileEngine.WorldToCanvas(c, -wy, -wx)
            end
        end
    end

    local wu = rect.u0 + u * (rect.u1 - rect.u0)
    local wv = rect.v0 + v * (rect.v1 - rect.v0)
    return TileEngine.WorldToCanvas(rect.map, wu, wv)
end

function TileEngine.MapPosToCanvas(sourceMapID, mx, my)
    return TileEngine.ProjectTaxiNodeToCanvas(mx, my, sourceMapID, state.displayMapID)
end

function TileEngine.LegacyTaxiToCanvas(tx, ty)
    if not (tx and ty) then
        return nil, nil, nil, nil
    end
    return TileEngine.ProjectTaxiNodeToCanvas(tx, ty, state.continentID, state.displayMapID)
end

local function ProjectViaMapRect(srcMapID, zx, zy, dstMapID)
    if not (C_Map and C_Map.GetMapRectOnMap) then
        return nil, nil
    end
    local ok, minX, maxX, minY, maxY = pcall(C_Map.GetMapRectOnMap, srcMapID, dstMapID)
    minX = ok and Safe.Number(minX) or nil
    maxX = ok and Safe.Number(maxX) or nil
    minY = ok and Safe.Number(minY) or nil
    maxY = ok and Safe.Number(maxY) or nil
    if minX and maxX and minY and maxY and maxX > minX and maxY > minY then
        return minX + zx * (maxX - minX), minY + zy * (maxY - minY)
    end
    return nil, nil
end

function TileEngine.ZonePosToCanvas(zoneMapID, zx, zy)
    zoneMapID = Safe.Number(zoneMapID)
    zx = Safe.Number(zx)
    zy = Safe.Number(zy)
    if not (zoneMapID and zx and zy) then
        return nil, nil
    end

    if state.usePainted then
        if zoneMapID == 1414 or zoneMapID == 1415 then
            return TileEngine.ProjectTaxiNodeToCanvas(zx, zy, zoneMapID, state.displayMapID)
        end
        if C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
            local ok, c, p = pcall(C_Map.GetWorldPosFromMapPos, zoneMapID, CreateVector2D(zx, zy))
            c = ok and Safe.Number(c) or nil
            if c and p and not Safe.IsSecret(p) and Data.WORLD.maps[c] then
                local wx, wy = Safe.XY(p)
                if wx and wy then
                    return TileEngine.WorldToCanvas(c, -wy, -wx)
                end
            end
        end
        for _, contID in ipairs({ 1414, 1415 }) do
            local cx, cy = ProjectViaMapRect(zoneMapID, zx, zy, contID)
            if cx and cy and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
                return TileEngine.ProjectTaxiNodeToCanvas(cx, cy, contID, state.displayMapID)
            end
        end
        local ax, ay = ProjectViaMapRect(zoneMapID, zx, zy, WORLD_MAP_ID)
        if ax and ay then
            return ax * state.baseW, ay * state.baseH, ax, ay
        end
        return nil, nil
    end

    if zoneMapID == state.displayMapID then
        return zx * state.baseW, zy * state.baseH, zx, zy
    end
    local ox, oy = ProjectViaMapRect(zoneMapID, zx, zy, state.displayMapID)
    if ox and oy and ox >= 0 and ox <= 1 and oy >= 0 and oy <= 1 then
        return ox * state.baseW, oy * state.baseH, ox, oy
    end
    if C_Map and C_Map.GetWorldPosFromMapPos and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        local okW, c, wPos = pcall(C_Map.GetWorldPosFromMapPos, zoneMapID, CreateVector2D(zx, zy))
        c = okW and Safe.Number(c) or nil
        if c and wPos and not Safe.IsSecret(wPos) then
            local okM, _, mPos = pcall(C_Map.GetMapPosFromWorldPos, c, wPos, state.displayMapID)
            if okM and mPos and not Safe.IsSecret(mPos) then
                local rx, ry = Safe.XY(mPos)
                if rx and ry then
                    return rx * state.baseW, ry * state.baseH, rx, ry
                end
            end
        end
    end
    return nil, nil
end

function TileEngine.GetContinentCanvasBounds(uiMapID)
    local id = uiMapID or state.continentID
    if not state.usePainted then
        return 0, 0, state.baseW, state.baseH
    end
    -- Continent-level canvas already IS the continent art.
    if state.viewMode == "continent" and state.contLayer then
        return 0, 0, state.baseW, state.baseH
    end
    -- Prefer painted footprint (live GetMapRectOnMap can span almost all of Azeroth).
    local painted = Data.GetPaintedAzerothRect and Data.GetPaintedAzerothRect(id)
    local ar = painted or Data.GetAzerothRect(id)
    if ar then
        return ar.minX * state.baseW, ar.minY * state.baseH, ar.maxX * state.baseW, ar.maxY * state.baseH
    end
    local rect = Data.GetContinentRect(id)
    if not (rect and rect.focusU0 and rect.focusU1) then
        return 0, 0, state.baseW, state.baseH
    end
    local x0, y0 = TileEngine.WorldToCanvas(rect.map, rect.focusU0, rect.focusV0)
    local x1, y1 = TileEngine.WorldToCanvas(rect.map, rect.focusU1, rect.focusV1)
    if not (x0 and y0 and x1 and y1) then
        return 0, 0, state.baseW, state.baseH
    end
    return math_max(0, math_min(x0, x1)), math_max(0, math_min(y0, y1)),
        math_min(state.baseW, math_max(x0, x1)), math_min(state.baseH, math_max(y0, y1))
end

function TileEngine.GetCanvasAspect()
    return state.baseW / math_max(1, state.baseH)
end

local function PickLOD(def, p, scale)
    local levels = def.levels
    local finest = def.first or 2
    local coarsest = #levels - 1
    local w0 = levels[1][1]
    local pxPerL0 = p.sx * scale
    local best = coarsest
    -- Prefer shipped fine LODs earlier. At 1.0x mid (~475×790) the old 0.55
    -- gate stuck on LOD4 (~460px wide) and looked soft; ~0.24 reaches LOD2
    -- (~1839px) which downscales cleanly into the viewport.
    for lvl = finest, coarsest do
        if (pxPerL0 * (w0 / levels[lvl + 1][1])) >= 0.24 then
            best = lvl
            break
        end
    end
    return best, coarsest
end

local function EnsureTile(p, lvl, i, j, subLevel, now)
    local key = p.short .. ":" .. lvl .. ":" .. i .. ":" .. j
    local tex = state.cache[key]
    local layerFrame = state.layers[p.bucket]
    if not layerFrame then
        return nil
    end
    if not tex then
        tex = AcquirePaintedTexture(layerFrame)
        local path = Data.TILE_ROOT .. p.short .. "\\" .. lvl .. "\\" .. i .. "_" .. j .. ".blp"
        -- LINEAR is sharper than TRILINEAR for painted map tiles (less mip blur).
        tex:SetTexture(path, "CLAMP", "CLAMP", "LINEAR")
        local s = p.def.levels[lvl + 1]
        local ts = Data.TILE_SIZE
        local w = math_min(ts, s[1] - i * ts)
        local h = math_min(ts, s[2] - j * ts)
        tex:SetTexCoord(0, w / ts, 0, h / ts)

        local fx = p.def.levels[1][1] / s[1]
        local fy = p.def.levels[1][2] / s[2]
        tex._fxW = w * fx
        tex._fxH = h * fy
        tex._fxX = i * ts * fx
        tex._fxY = j * ts * fy
        state.cache[key] = tex
        state.nCached = state.nCached + 1
    elseif tex:GetParent() ~= layerFrame then
        tex:SetParent(layerFrame)
    end

    tex:SetDrawLayer("ARTWORK", subLevel)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", layerFrame, "TOPLEFT", p.ox + tex._fxX * p.sx, -(p.oy + tex._fxY * p.sy))
    tex:SetSize(tex._fxW * p.sx, tex._fxH * p.sy)
    tex:SetAlpha(1)
    tex:Show()
    tex._lastUsed = now
    tex._activeFrame = state.frameToken
    return tex
end

local function DrawPlacementTiles(p, lvl, subLevel, vx0, vy0, vx1, vy1, now)
    local def = p.def
    local s = def.levels[lvl + 1]
    if not s then
        return
    end
    local ts = Data.TILE_SIZE
    local fx = def.levels[1][1] / s[1]
    local fy = def.levels[1][2] / s[2]
    local stepX = ts * fx * p.sx
    local stepY = ts * fy * p.sy
    local cols = math_ceil(s[1] / ts)
    local rows = math_ceil(s[2] / ts)
    if stepX <= 0 or stepY <= 0 or cols <= 0 or rows <= 0 then
        return
    end

    local i0 = math_max(0, math_floor((vx0 - p.ox) / stepX))
    local i1 = math_min(cols - 1, math_floor((vx1 - p.ox) / stepX))
    local j0 = math_max(0, math_floor((vy0 - p.oy) / stepY))
    local j1 = math_min(rows - 1, math_floor((vy1 - p.oy) / stepY))
    if i1 < i0 or j1 < j0 then
        return
    end

    for j = j0, j1 do
        for i = i0, i1 do
            EnsureTile(p, lvl, i, j, subLevel, now)
        end
    end
end

local function EvictOldTiles()
    if state.nCached <= CACHE_LIMIT then
        return
    end
    local victims = {}
    for key, tex in pairs(state.cache) do
        if tex._activeFrame ~= state.frameToken then
            victims[#victims + 1] = { key = key, tex = tex, used = tex._lastUsed or 0 }
        end
    end
    table_sort(victims, function(a, b)
        return a.used < b.used
    end)
    local toDrop = state.nCached - CACHE_LIMIT
    for k = 1, math_min(toDrop, #victims) do
        local v = victims[k]
        v.tex:Hide()
        state.cache[v.key] = nil
        state.pool[#state.pool + 1] = v.tex
        state.nCached = state.nCached - 1
    end
end

function TileEngine.UpdateVisibleTiles(viewW, viewH, panX, panY, scale)
    if not state.usePainted or not state.canvas or not state.rect or not scale or scale <= 0 then
        return
    end
    local now = GetTime()
    state.frameToken = state.frameToken + 1

    local vx0 = -panX / scale
    local vy0 = -panY / scale
    local vx1 = vx0 + viewW / scale
    local vy1 = vy0 + viewH / scale

    if state.useUnifiedWorld then
        UpdateLandTiles(vx0, vy0, vx1, vy1, scale)
    end

    for _, p in ipairs(state.placements) do
        local best, coarsest = PickLOD(p.def, p, scale)
        if coarsest ~= best then
            DrawPlacementTiles(p, coarsest, -2, vx0, vy0, vx1, vy1, now)
        end
        DrawPlacementTiles(p, best, 0, vx0, vy0, vx1, vy1, now)
    end

    for _, tex in pairs(state.cache) do
        if tex._activeFrame ~= state.frameToken and tex:IsShown() then
            tex:Hide()
        end
    end
    EvictOldTiles()
end

local function EnsureParchmentTiles()
    local layer = state.parchmentLayer
    if not layer then
        return
    end
    local cols = math_ceil(state.baseW / PARCHMENT_TILE)
    local rows = math_ceil(state.baseH / PARCHMENT_TILE)
    local n = 0
    for row = 0, rows - 1 do
        for col = 0, cols - 1 do
            n = n + 1
            local tex = state.parchmentTiles[n]
            if not tex then
                tex = layer:CreateTexture(nil, "ARTWORK", nil, -3)
                state.parchmentTiles[n] = tex
            end
            local x = col * PARCHMENT_TILE
            local y = row * PARCHMENT_TILE
            local w = math_min(PARCHMENT_TILE, state.baseW - x)
            local h = math_min(PARCHMENT_TILE, state.baseH - y)
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", layer, "TOPLEFT", x, -y)
            tex:SetSize(w, h)
            tex:SetTexture(PARCHMENT_TEX, "REPEAT", "REPEAT", "LINEAR")
            tex:SetTexCoord(0, w / PARCHMENT_TILE, 0, h / PARCHMENT_TILE)
            tex:Show()
        end
    end
    for i = n + 1, #state.parchmentTiles do
        state.parchmentTiles[i]:Hide()
    end
end

function TileEngine.ApplySeaStyle()
    local db = ns.flightDB
    local style = (db and db.seaStyle == "parchment") and "parchment" or "painted"
    state.seaStyle = style
    if not state.usePainted then
        if state.parchmentLayer then
            state.parchmentLayer:Hide()
        end
        if state.wgBaseTex then
            state.wgBaseTex:Hide()
        end
        return
    end
    if style == "parchment" then
        if state.layers.world then
            state.layers.world:Hide()
        end
        if state.wgBaseTex then
            state.wgBaseTex:Hide()
        end
        if state.bgTex then
            state.bgTex:SetColorTexture(0.72, 0.62, 0.42, 1)
        end
        EnsureParchmentTiles()
        if state.parchmentLayer then
            state.parchmentLayer:Show()
        end
    else
        if state.parchmentLayer then
            state.parchmentLayer:Hide()
        end
        if state.layers.world then
            state.layers.world:Show()
        end
        if state.wgBaseTex then
            state.wgBaseTex:Show()
        end
        if state.bgTex then
            state.bgTex:SetColorTexture(0.05, 0.09, 0.13, 1)
        end
    end
end

function TileEngine.GetSeaStyle()
    return state.seaStyle
end

-- Canvas pixel -> map id + normalized position, for GPS pins and Ctrl-click.
function TileEngine.CanvasToWaypoint(cx, cy)
    cx = Safe.Number(cx)
    cy = Safe.Number(cy)
    if not (cx and cy and state.baseW > 0 and state.baseH > 0) then
        return nil
    end
    local nx = cx / state.baseW
    local ny = cy / state.baseH
    if nx < 0 or nx > 1 or ny < 0 or ny > 1 then
        return nil
    end
    if not state.usePainted then
        return state.displayMapID, nx, ny
    end

    -- Painted Azeroth uses stitch yards, not Blizzard's world-map UVs.
    local sizeX = Data.WORLD.size[1]
    local sizeY = Data.WORLD.size[2]
    local bestMap, bestX, bestY, bestScore
    if C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D then
        for mapIndex = 0, 1 do
            local t = Data.WORLD.maps[mapIndex]
            if t and t.ku and t.kv and t.ku ~= 0 and t.kv ~= 0 then
                local u = ((nx * sizeX) - t.au) / t.ku
                local v = ((ny * sizeY) - t.av) / t.kv
                local yardWx, yardWy = -v, -u
                local contMap = (mapIndex == 0) and 1415 or 1414
                local ok, _, pos = pcall(C_Map.GetMapPosFromWorldPos, mapIndex, CreateVector2D(yardWx, yardWy), contMap)
                if ok and pos and not Safe.IsSecret(pos) then
                    local mx, my = Safe.XY(pos)
                    if mx and my and mx >= -0.02 and mx <= 1.02 and my >= -0.02 and my <= 1.02 then
                        local score = math.abs(mx - 0.5) + math.abs(my - 0.5)
                        if not bestScore or score < bestScore then
                            bestMap, bestX, bestY, bestScore = contMap, mx, my, score
                        end
                    end
                end
            end
        end
    end
    if bestMap and bestX and bestY then
        if bestX < 0 then bestX = 0 elseif bestX > 1 then bestX = 1 end
        if bestY < 0 then bestY = 0 elseif bestY > 1 then bestY = 1 end
        return bestMap, bestX, bestY
    end
    return WORLD_MAP_ID, nx, ny
end

function TileEngine.UnitCanvasPos(unit)
    unit = unit or "player"
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
        return nil
    end
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, unit)
    mapID = okM and Safe.Number(mapID) or nil
    if not mapID then
        return nil
    end
    local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, unit)
    if not okP or not pos or Safe.IsSecret(pos) then
        return nil
    end
    local mx, my = Safe.XY(pos)
    if not (mx and my) or (mx == 0 and my == 0) then
        return nil
    end
    local okZ, cx, cy = pcall(TileEngine.ZonePosToCanvas, mapID, mx, my)
    if not okZ or not cx then
        return nil
    end
    local facing
    if unit == "player" and type(GetPlayerFacing) == "function" then
        local okF, f = pcall(GetPlayerFacing)
        facing = okF and Safe.Number(f) or nil
    end
    return cx, cy, facing, mapID, mx, my
end

-- Show a city or interior map with the client's own art.
function TileEngine.ShowNativeMap(mapID)
    mapID = Safe.Number(mapID)
    if not mapID then
        return false
    end
    state.continentID = state.continentID or mapID
    state.viewMode = "continent"
    state.displayMapID = mapID
    state.rect = Data.GetContinentRect(state.continentID) or state.rect
    ParkAllTiles()
    SetupNativeOutland(mapID)
    TileEngine.ApplySeaStyle()
    return true
end

function TileEngine.Clear()
    ParkAllTiles()
end
