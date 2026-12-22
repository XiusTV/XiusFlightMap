--[[
    Xius Maps — Performance-Mode World & Continent Map Canvas
    Two continents + painted ocean with the Maelstrom and sea decorations.
    NO space/zoom-out mode, NO multiple worlds, NO heavy animations.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_abs = math.abs
local math_max = math.max
local math_min = math.min
local math_floor = math.floor
local table_remove = table.remove

local CreateFrame = CreateFrame
local GetTime = GetTime
local hooksecurefunc = hooksecurefunc
local string_format = string.format

local Safe = ns.Safe
local Data = ns.Data
local WM = ns.WorldMap
local Geometry = WM.Geometry

local DEEP_SEA = { 0.016, 0.090, 0.129, 1 }
local SEA_TEX = Data.OCEAN_ROOT .. "sea.tga"
local OCEAN_FILL = Data.OCEAN_ROOT .. "ocean_fill.tga"
local SEA_U = 1536 / 2048
local LAND_MASKS = {
    [0] = Data.MASK_ROOT .. "ek_land.tga",
    [1] = Data.MASK_ROOT .. "ka_land.tga",
}
local MAEL_FILES = {
    { path = Data.OCEAN_ROOT .. "maelstrom.blp",  alpha = 0.85, mult = 1.0,  rot = 0.0 },
    { path = Data.OCEAN_ROOT .. "maelstrom1.blp", alpha = 0.72, mult = 1.0,  rot = 1.25 },
    { path = Data.OCEAN_ROOT .. "maelstrom2.blp", alpha = 0.58, mult = 1.05, rot = 0.70 },
    { path = Data.OCEAN_ROOT .. "maelstrom6.blp", alpha = 0.75, mult = 0.95, rot = 0.0 },
}
local ISLE_ROOT = Data.TEX_ROOT .. "Isle\\"
local ISLE_DEF = {
    u = 0.34758575689783744,
    v = 0.5935927013422819,
    shadow = {
        file = ISLE_ROOT .. "shadow.blp",
        u = 0.3422166293810589,
        v = 0.5855390100671141,
        w = 0.04630872483221476,
        h = 0.087248322147651,
        right = 0.80859375,
        bottom = 0.5078125,
    },
    lods = {
        [3] = { cols = 1, rows = 1, width = 318,  height = 425,  stride = 508, du = 0.00011185682326621923, dv = 0.00016778523489932885 },
        [2] = { cols = 2, rows = 2, width = 637,  height = 850,  stride = 508, du = 0.000055928411633109614, dv = 0.00008389261744966443 },
        [1] = { cols = 3, rows = 4, width = 1275, height = 1701, stride = 508, du = 0.000027964205816554807, dv = 0.00004194630872483221 },
    },
}
local DETAIL_CAP = 80
local SOFT_TILE_CACHE = 96
local LOD_SUBLEVEL = { [3] = 0, [2] = 1, [1] = 2 }

local provider
local headerBtn

local function IsEnabled()
    local db = ns.GetDB()
    return db.world and db.world.enabled ~= false
end

local fogExplore = {}
local fogLookup = {}
local fogScan = {}
local fogZoneLists = {}
local fogVersion = 0
local NO_FOG_MAPS = {
    [1453] = true, -- Stormwind
    [1454] = true, -- Orgrimmar
    [1455] = true, -- Ironforge
    [1456] = true, -- Thunder Bluff
    [1457] = true, -- Darnassus
    [1458] = true, -- Undercity
}

local function RevealFog()
    local db = ns.GetDB()
    return not (db.world and db.world.revealFog == false)
end

function WM.ClearFogCache()
    fogExplore = {}
    fogLookup = {}
    fogVersion = fogVersion + 1
end

local function Pow2(n)
    local p = 16
    while p < n do
        p = p * 2
    end
    return p
end

local function ZoneOnHost(zoneID, host)
    local l, t = Geometry.Convert(zoneID, host, 0, 0)
    local r, b = Geometry.Convert(zoneID, host, 1, 1)
    if not (l and t and r and b) or r <= l or b <= t then
        return nil
    end
    return l, t, r, b
end

local function ZoneArt(zoneID)
    if not (C_Map and C_Map.GetMapArtLayers) then
        return 1002, 668, 256, 256
    end
    local ok, layers = pcall(C_Map.GetMapArtLayers, zoneID)
    local layer = ok and type(layers) == "table" and layers[1]
    if type(layer) ~= "table" then
        return 1002, 668, 256, 256
    end
    return Safe.Number(layer.layerWidth) or 1002, Safe.Number(layer.layerHeight) or 668, Safe.Number(layer.tileWidth) or 256, Safe.Number(layer.tileHeight) or 256
end

local function ExploredPieces(zoneID)
    if fogExplore[zoneID] then
        return fogExplore[zoneID]
    end
    local pieces = {}
    local api = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
    if api then
        local ok, infos = pcall(api, zoneID)
        if ok and type(infos) == "table" and not Safe.IsSecret(infos) then
            for i = 1, #infos do
                local info = infos[i]
                if type(info) == "table" and not info.isShownByMouseOver then
                    pieces[#pieces + 1] = info
                end
            end
        end
    end
    fogExplore[zoneID] = pieces
    return pieces
end

local function PieceContains(piece, x, y)
    local left = Safe.Number(piece.offsetX)
    local top = Safe.Number(piece.offsetY)
    local width = Safe.Number(piece.textureWidth)
    local height = Safe.Number(piece.textureHeight)
    if not (left and top and width and height) then
        return false
    end
    return x >= left and x <= left + width and y >= top and y <= top + height
end

local function ScanZonePieces(zoneID, layerW, layerH)
    if fogScan[zoneID] then
        return fogScan[zoneID]
    end
    local list = {}
    local seen = {}
    local api = C_Map and C_Map.GetMapHighlightInfoAtPosition
    if api then
        local cols, rows = 42, 28
        for row = 0, rows - 1 do
            for col = 0, cols - 1 do
                local x = (col + 0.5) / cols
                local y = (row + 0.5) / rows
                local ok, fileID, _, pctX, pctY, texX, texY, scrollX, scrollY = pcall(api, zoneID, x, y)
                fileID = ok and (Safe.Number(fileID) or fileID) or nil
                if fileID and fileID ~= 0 and not seen[fileID] then
                    local function Span(value, span)
                        value = Safe.Number(value)
                        if not value then
                            return nil
                        end
                        if value > 1.5 then
                            return value
                        end
                        return value * span
                    end
                    local ox = Span(scrollX, layerW)
                    local oy = Span(scrollY, layerH)
                    local tw = Span(texX, layerW)
                    local th = Span(texY, layerH)
                    if ox and oy and tw and th and tw > 2 and th > 2 then
                        seen[fileID] = true
                        list[#list + 1] = {
                            file = fileID,
                            x = ox,
                            y = oy,
                            w = tw,
                            h = th,
                            pctX = Safe.Number(pctX) or 1,
                            pctY = Safe.Number(pctY) or 1,
                        }
                    end
                end
            end
        end
    end
    fogScan[zoneID] = list
    return list
end

local function FogZonesForHost(host)
    if fogZoneLists[host] then
        return fogZoneLists[host]
    end
    local zones = {}
    local seen = {}
    local function Add(zoneID)
        zoneID = Safe.Number(zoneID)
        if not zoneID or seen[zoneID] or NO_FOG_MAPS[zoneID] then
            return
        end
        if C_Map and C_Map.IsCityMap then
            local ok, city = pcall(C_Map.IsCityMap, zoneID)
            if ok and city then
                return
            end
        end
        seen[zoneID] = true
        zones[#zones + 1] = zoneID
    end
    -- Zone, continent, and world views all show neighboring zones once the
    -- map is zoomed or panned. Fog every zone on the visible continent so
    -- unexplored ground stays covered after the host map changes.
    local conts = {}
    if host == Geometry.WorldMapID() then
        conts[1] = Geometry.ContinentMapIDFor(0)
        conts[2] = Geometry.ContinentMapIDFor(1)
    else
        local idx = Geometry.ContinentIndexForHost(host)
        conts[1] = idx ~= nil and Geometry.ContinentMapIDFor(idx) or nil
    end
    if Geometry.IsZoneHost(host) then
        Add(host)
    end
    local zoneType = Enum and Enum.UIMapType and Enum.UIMapType.Zone or 3
    local listed = 0
    for i = 1, #conts do
        local contMap = conts[i]
        if contMap and C_Map and C_Map.GetMapChildrenInfo then
            local ok, kids = pcall(C_Map.GetMapChildrenInfo, contMap, zoneType)
            if ok and type(kids) == "table" and not Safe.IsSecret(kids) then
                for k = 1, #kids do
                    local info = kids[k]
                    if type(info) == "table" then
                        Add(info.mapID)
                        listed = listed + 1
                    end
                end
            end
        end
    end
    if listed > 0 then
        fogZoneLists[host] = zones
    end
    return zones
end

local function HideFogLayer(layer)
    if not layer then
        return
    end
    if layer.fogPool then
        for i = 1, #layer.fogPool do
            local tex = layer.fogPool[i]
            if tex._mask and tex.RemoveMaskTexture then
                pcall(tex.RemoveMaskTexture, tex, tex._mask)
            end
            tex._mask = nil
            tex:Hide()
        end
    end
    layer:Hide()
    layer._fogVersion = nil
end

local function HideFog(self)
    if self.fogHosts then
        for _, layer in pairs(self.fogHosts) do
            HideFogLayer(layer)
        end
    end
    if self.fogFrame then
        self.fogFrame:Hide()
    end
    self._fogReady = nil
end

local function EnsureFogLayer(self, host)
    self.fogHosts = self.fogHosts or {}
    local layer = self.fogHosts[host]
    if layer then
        return layer
    end
    local parent = self.frame or self.fogFrame
    if not parent then
        return nil
    end
    layer = CreateFrame("Frame", nil, parent)
    layer:SetAllPoints(parent)
    layer:SetFrameLevel(parent:GetFrameLevel() + 7)
    layer.fogPool = {}
    layer.fogMasks = {}
    layer:Hide()
    self.fogHosts[host] = layer
    return layer
end

local function UseFogLayer(self, layer)
    self.fogFrame = layer
    self.fogPool = layer.fogPool
    self.fogMasks = layer.fogMasks
    self.fogPoolUsed = 0
    self.fogMaskUsed = 0
    self.revealPool = self.revealPool or {}
    self.revealPoolUsed = 0
end

local function PlaceFogMask(mask, parent, u0, v0, u1, v1, cw, ch, pw, ph)
    -- Mask textures ignore SetTexCoord, so size the mask to the full file and
    -- let the unused padding hang past the fog rectangle.
    local fileW = Pow2(pw)
    local fileH = Pow2(ph)
    local mu1 = u0 + (u1 - u0) * (fileW / math_max(pw, 1))
    local mv1 = v0 + (v1 - v0) * (fileH / math_max(ph, 1))
    mask:ClearAllPoints()
    mask:SetPoint("TOPLEFT", parent, "TOPLEFT", u0 * cw, -v0 * ch)
    mask:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", mu1 * cw, -mv1 * ch)
    if mask.SetTexCoord then
        mask:SetTexCoord(0, 1, 0, 1)
    end
    mask._u0, mask._v0, mask._u1, mask._v1 = u0, v0, mu1, mv1
end

local function SyncFogMasks(layer)
    if not layer or not layer.fogPool then
        return
    end
    for i = 1, #layer.fogPool do
        local tex = layer.fogPool[i]
        local mask = tex and tex._mask
        if mask and tex:IsShown() and tex.RemoveMaskTexture and tex.AddMaskTexture then
            pcall(tex.RemoveMaskTexture, tex, mask)
            tex:AddMaskTexture(mask)
            tex._mask = mask
        end
    end
end

local function RepositionFogLayer(layer, cw, ch, force)
    if not layer then
        return
    end
    if not force and layer._fogCW == cw and layer._fogCH == ch then
        return
    end
    for i = 1, #(layer.fogPool or {}) do
        local tex = layer.fogPool[i]
        if tex._u0 then
            tex:ClearAllPoints()
            tex:SetPoint("TOPLEFT", layer, "TOPLEFT", tex._u0 * cw, -tex._v0 * ch)
            tex:SetPoint("BOTTOMRIGHT", layer, "TOPLEFT", tex._u1 * cw, -tex._v1 * ch)
            local mask = tex._mask
            if mask and mask._u0 then
                mask:ClearAllPoints()
                mask:SetPoint("TOPLEFT", layer, "TOPLEFT", mask._u0 * cw, -mask._v0 * ch)
                mask:SetPoint("BOTTOMRIGHT", layer, "TOPLEFT", mask._u1 * cw, -mask._v1 * ch)
            end
        end
    end
    layer._fogCW = cw
    layer._fogCH = ch
end

local function SyncFogToCanvas(self, cw, ch, scale)
    if not (self and self.host and self.fogHosts) then
        return
    end
    local layer = self.fogHosts[self.host]
    if not (layer and layer._fogBuilt) then
        return
    end
    local sizeChanged = layer._fogCW ~= cw or layer._fogCH ~= ch
    local scaleChanged = scale and (not layer._fogScale or math_abs(scale - layer._fogScale) >= 0.01)
    RepositionFogLayer(layer, cw, ch, sizeChanged)
    if sizeChanged or scaleChanged then
        SyncFogMasks(layer)
        layer._fogScale = scale or layer._fogScale
    end
    layer:SetAlpha(1)
    layer:Show()
    for host, other in pairs(self.fogHosts) do
        if other ~= layer then
            other:Hide()
        end
    end
end

local function AcquireFogTex(self, pool, layer)
    local used = (self[pool .. "Used"] or 0) + 1
    self[pool .. "Used"] = used
    local list = self[pool]
    local tex = list[used]
    if not tex then
        tex = self.fogFrame:CreateTexture(nil, layer)
        list[used] = tex
    end
    if tex._mask and tex.RemoveMaskTexture then
        pcall(tex.RemoveMaskTexture, tex, tex._mask)
    end
    tex._mask = nil
    return tex
end

local function AcquireMask(self)
    self.fogMaskUsed = (self.fogMaskUsed or 0) + 1
    self.fogMasks = self.fogMasks or {}
    local mask = self.fogMasks[self.fogMaskUsed]
    if not mask then
        mask = self.fogFrame:CreateMaskTexture()
        self.fogMasks[self.fogMaskUsed] = mask
    end
    if mask.Show then
        mask:Show()
    end
    return mask
end

local function PlaceHostRect(tex, parent, u0, v0, u1, v1, cw, ch)
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", u0 * cw, -v0 * ch)
    tex:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", u1 * cw, -v1 * ch)
end

local function DrawScanFog(self, host, cw, ch)
    local zones = FogZonesForHost(host)
    local drawn = 0
    for i = 1, #zones do
        local zoneID = zones[i]
        local zl, zt, zr, zb = ZoneOnHost(zoneID, host)
        if zl then
            local layerW, layerH = ZoneArt(zoneID)
            local explored = ExploredPieces(zoneID)
            local pieces = ScanZonePieces(zoneID, layerW, layerH)
            for p = 1, #pieces do
                local piece = pieces[p]
                local cx = piece.x + piece.w * 0.5
                local cy = piece.y + piece.h * 0.5
                local known = false
                for e = 1, #explored do
                    if PieceContains(explored[e], cx, cy) then
                        known = true
                        break
                    end
                end
                if not known then
                    local u0 = zl + (piece.x / layerW) * (zr - zl)
                    local v0 = zt + (piece.y / layerH) * (zb - zt)
                    local u1 = zl + ((piece.x + piece.w) / layerW) * (zr - zl)
                    local v1 = zt + ((piece.y + piece.h) / layerH) * (zb - zt)
                    local tex = AcquireFogTex(self, "fogPool", "ARTWORK")
                    tex:SetTexture(piece.file, "CLAMP", "CLAMP", "TRILINEAR")
                    tex:SetTexCoord(0, piece.pctX, 0, piece.pctY)
                    tex:SetVertexColor(0.03, 0.035, 0.04)
                    tex:SetAlpha(0.9)
                    PlaceHostRect(tex, self.fogFrame, u0, v0, u1, v1, cw, ch)
                    tex:Show()
                    drawn = drawn + 1
                end
            end
        end
    end
    return drawn
end

local function DrawMaskedFog(self, host, cw, ch)
    local zones = FogZonesForHost(host)
    for i = 1, #zones do
        local zoneID = zones[i]
        local zl, zt, zr, zb = ZoneOnHost(zoneID, host)
        local files = C_Map and C_Map.GetMapArtLayerTextures and C_Map.GetMapArtLayerTextures(zoneID, 1)
        if zl and type(files) == "table" then
            local layerW, layerH, tileW, tileH = ZoneArt(zoneID)
            local cols = math.max(1, math.ceil(layerW / tileW))
            local rows = math.max(1, math.ceil(layerH / tileH))
            for row = 0, rows - 1 do
                for col = 0, cols - 1 do
                    local file = files[row * cols + col + 1]
                    if file then
                        local pw = (col < cols - 1) and tileW or (layerW - col * tileW)
                        local ph = (row < rows - 1) and tileH or (layerH - row * tileH)
                        local u0 = zl + (col * tileW / layerW) * (zr - zl)
                        local v0 = zt + (row * tileH / layerH) * (zb - zt)
                        local u1 = zl + ((col * tileW + pw) / layerW) * (zr - zl)
                        local v1 = zt + ((row * tileH + ph) / layerH) * (zb - zt)
                        local tex = AcquireFogTex(self, "fogPool", "ARTWORK")
                        local mask = AcquireMask(self)
                        mask:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                        mask:SetTexCoord(0, pw / tileW, 0, ph / tileH)
                        PlaceHostRect(mask, self.fogFrame, u0, v0, u1, v1, cw, ch)
                        tex:SetColorTexture(0.015, 0.02, 0.025, 0.88)
                        PlaceHostRect(tex, self.fogFrame, u0, v0, u1, v1, cw, ch)
                        if tex.AddMaskTexture then
                            tex:AddMaskTexture(mask)
                            tex._mask = mask
                        end
                        tex:Show()
                    end
                end
            end
        end
    end
    if not self.tileCache then
        return
    end
    for _, land in pairs(self.tileCache) do
        if land:IsShown() and land._path and land._u0 then
            for i = 1, #zones do
                local zoneID = zones[i]
                local zl, zt, zr, zb = ZoneOnHost(zoneID, host)
                if zl then
                    local layerW, layerH, tileW, tileH = ZoneArt(zoneID)
                    local explored = ExploredPieces(zoneID)
                    for e = 1, #explored do
                        local piece = explored[e]
                        local ids = piece.fileDataIDs
                        local width = Safe.Number(piece.textureWidth)
                        local height = Safe.Number(piece.textureHeight)
                        local ox = Safe.Number(piece.offsetX)
                        local oy = Safe.Number(piece.offsetY)
                        if type(ids) == "table" and width and height and ox and oy then
                            local cols = math.max(1, math.ceil(width / tileW))
                            local rows = math.max(1, math.ceil(height / tileH))
                            for row = 0, rows - 1 do
                                for col = 0, cols - 1 do
                                    local file = ids[row * cols + col + 1]
                                    if file then
                                        local pw = (col < cols - 1) and tileW or (width - col * tileW)
                                        local ph = (row < rows - 1) and tileH or (height - row * tileH)
                                        local px = ox + col * tileW
                                        local py = oy + row * tileH
                                        local u0 = zl + (px / layerW) * (zr - zl)
                                        local v0 = zt + (py / layerH) * (zb - zt)
                                        local u1 = zl + ((px + pw) / layerW) * (zr - zl)
                                        local v1 = zt + ((py + ph) / layerH) * (zb - zt)
                                        if u1 > land._u0 and u0 < land._u1 and v1 > land._v0 and v0 < land._v1 then
                                            local tex = AcquireFogTex(self, "revealPool", "OVERLAY")
                                            local mask = AcquireMask(self)
                                            mask:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                                            mask:SetTexCoord(0, pw / Pow2(pw), 0, ph / Pow2(ph))
                                            PlaceHostRect(mask, self.fogFrame, u0, v0, u1, v1, cw, ch)
                                            tex:SetTexture(land._path, "CLAMP", "CLAMP", "TRILINEAR")
                                            tex:SetTexCoord(0, land._tcR or 1, 0, land._tcB or 1)
                                            tex:SetVertexColor(1, 1, 1)
                                            tex:SetAlpha(1)
                                            PlaceHostRect(tex, self.fogFrame, land._u0, land._v0, land._u1, land._v1, cw, ch)
                                            if tex.AddMaskTexture then
                                                tex:AddMaskTexture(mask)
                                                tex._mask = mask
                                            end
                                            tex:Show()
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function ExploredLookup(zoneID)
    if fogLookup[zoneID] then
        local cached = fogLookup[zoneID]
        return cached.files, cached.keys, cached.at
    end
    local files, keys, at = {}, {}, {}
    local api = C_MapExplorationInfo and C_MapExplorationInfo.GetExploredMapTextures
    local infos
    if api then
        local ok, result = pcall(api, zoneID)
        if ok and type(result) == "table" and not Safe.IsSecret(result) then
            infos = result
        end
    end
    if type(infos) ~= "table" then
        infos = ExploredPieces(zoneID)
    end
    for i = 1, #infos do
        local info = infos[i]
        if type(info) == "table" then
            local w = Safe.Number(info.textureWidth)
            local h = Safe.Number(info.textureHeight)
            local x = Safe.Number(info.offsetX)
            local y = Safe.Number(info.offsetY)
            if w and h and x and y then
                keys[w .. ":" .. h .. ":" .. x .. ":" .. y] = true
                at[#at + 1] = { x, y }
            end
            local ids = info.fileDataIDs
            if type(ids) == "table" then
                for n = 1, #ids do
                    local fid = Safe.Number(ids[n]) or ids[n]
                    if fid then
                        files[fid] = true
                    end
                end
            end
        end
    end
    fogLookup[zoneID] = { files = files, keys = keys, at = at }
    return files, keys, at
end

local function PieceExplored(piece, files, keys, at)
    if not piece or not files or not keys or not at then
        return false
    end
    local width, height, ox, oy = piece[1], piece[2], piece[3], piece[4]
    if keys[width .. ":" .. height .. ":" .. ox .. ":" .. oy] then
        return true
    end
    for i = 1, #at do
        local spot = at[i]
        if math.abs(spot[1] - ox) <= 8 and math.abs(spot[2] - oy) <= 8 then
            return true
        end
    end
    local ids = piece[5]
    if type(ids) == "table" then
        for n = 1, #ids do
            if files[ids[n]] then
                return true
            end
        end
    end
    return false
end

-- Classic art fallback IDs that contain extra sub-zone overlays omitted by Forever art (e.g. Zul'Gurub in STV).
local EXTRA_CLASSIC_ART = {
    [1434] = 1238,
}

local function FogPiecesForZone(zoneID)
    local catalog = ns.FogOverlays
    if type(catalog) ~= "table" then
        return nil
    end
    local live
    if C_Map and C_Map.GetMapArtID then
        local ok, id = pcall(C_Map.GetMapArtID, zoneID)
        if ok then
            live = Safe.Number(id)
        end
    end
    local fallback = type(ns.FogArtByMap) == "table" and ns.FogArtByMap[zoneID] or nil
    local livePieces = live and catalog[live] or nil
    local fallbackPieces = fallback and catalog[fallback] or nil
    local base = livePieces or fallbackPieces
    if livePieces and fallbackPieces and live ~= fallback then
        local _, keys = ExploredLookup(zoneID)
        local liveHits, fallbackHits = 0, 0
        for i = 1, #livePieces do
            local piece = livePieces[i]
            if keys[piece[1] .. ":" .. piece[2] .. ":" .. piece[3] .. ":" .. piece[4]] then
                liveHits = liveHits + 1
            end
        end
        for i = 1, #fallbackPieces do
            local piece = fallbackPieces[i]
            if keys[piece[1] .. ":" .. piece[2] .. ":" .. piece[3] .. ":" .. piece[4]] then
                fallbackHits = fallbackHits + 1
            end
        end
        if fallbackHits > liveHits then
            base = fallbackPieces
        end
    end
    local extraArt = EXTRA_CLASSIC_ART[zoneID]
    local extraPieces = extraArt and catalog[extraArt] or nil
    if base and extraPieces and extraPieces ~= base then
        local merged = {}
        for i = 1, #base do
            merged[i] = base[i]
        end
        for i = 1, #extraPieces do
            local ep = extraPieces[i]
            local dup = false
            for j = 1, #base do
                local bp = base[j]
                if math.abs(bp[3] - ep[3]) <= 12 and math.abs(bp[4] - ep[4]) <= 12 then
                    dup = true
                    break
                end
            end
            if not dup then
                merged[#merged + 1] = ep
            end
        end
        return merged
    end
    return base
end

-- Un-zoned exterior regions (AQ, Uldum, Zephras Isle) in continent normalized coords.
local EXTERIOR_FOG_REGIONS = {
    { cont = 1, adj = 1451, u0 = 0.22, v0 = 0.80, u1 = 0.44, v1 = 0.98 }, -- Ahn'Qiraj / Silithus south
    { cont = 1, adj = 1446, u0 = 0.42, v0 = 0.82, u1 = 0.58, v1 = 0.98 }, -- Uldum
    { cont = 1, adj = 1445, u0 = 0.65, v0 = 0.55, u1 = 0.80, v1 = 0.72 }, -- Zephras Isle
}

local function DrawLandMaskedVeil(self, mapIndex, u0, v0, u1, v1, cw, ch, alpha)
    local tex = AcquireFogTex(self, "fogPool", "ARTWORK")
    tex:SetColorTexture(0.025, 0.03, 0.04, alpha or 0.78)
    tex:SetVertexColor(1, 1, 1)
    tex:SetAlpha(1)
    PlaceHostRect(tex, self.fogFrame, u0, v0, u1, v1, cw, ch)
    tex._u0, tex._v0, tex._u1, tex._v1 = u0, v0, u1, v1
    local landMask = self.landMasks and self.landMasks[mapIndex]
    if landMask and tex.AddMaskTexture then
        pcall(tex.AddMaskTexture, tex, landMask)
        tex._mask = landMask
    end
    tex:Show()
end

local function DrawCatalogFog(self, host, cw, ch)
    local zones = FogZonesForHost(host)
    -- Check whether each continent has ANY explored sub-zone at all.
    local contHasExplored = { [0] = false, [1] = false }
    local zoneExploredCount = {}
    for i = 1, #zones do
        local zoneID = zones[i]
        local _, _, at = ExploredLookup(zoneID)
        local n = (type(at) == "table") and #at or 0
        zoneExploredCount[zoneID] = n
        if n > 0 then
            local ci = Geometry.ContinentIndexForHost(zoneID)
            if ci == 0 or ci == 1 then
                contHasExplored[ci] = true
            end
        end
    end

    -- If an entire continent is 100% unexplored, draw one clean coastline-masked veil over it.
    local fullContinentFogged = { [0] = false, [1] = false }
    for mapIndex = 0, 1 do
        if not contHasExplored[mapIndex] and self.landMasks and self.landMasks[mapIndex] then
            local places = Geometry.GetLandPlaces(mapIndex, host)
            local lc = Data.LAND_CANVASES and Data.LAND_CANVASES[mapIndex]
            local place = places and places[3]
            local lod = lc and lc.lods and lc.lods[3]
            if place and lod and place.du and place.dv then
                local u0 = place.u0
                local v0 = place.v0
                local u1 = u0 + lod.width * place.du
                local v1 = v0 + lod.height * place.dv
                DrawLandMaskedVeil(self, mapIndex, u0, v0, u1, v1, cw, ch, 0.78)
                fullContinentFogged[mapIndex] = true
            end
        end
    end

    -- Cover exterior un-zoned regions on partially-explored continents when their adjacent zone is unexplored.
    for i = 1, #EXTERIOR_FOG_REGIONS do
        local reg = EXTERIOR_FOG_REGIONS[i]
        if not fullContinentFogged[reg.cont] and (zoneExploredCount[reg.adj] or 0) == 0 then
            local contMap = Geometry.ContinentMapIDFor(reg.cont)
            if contMap then
                local u0, v0 = Geometry.Convert(contMap, host, reg.u0, reg.v0)
                local u1, v1 = Geometry.Convert(contMap, host, reg.u1, reg.v1)
                if u0 and v0 and u1 and v1 then
                    DrawLandMaskedVeil(self, reg.cont, math.min(u0, u1), math.min(v0, v1), math.max(u0, u1), math.max(v0, v1), cw, ch, 0.76)
                end
            end
        end
    end

    for i = 1, #zones do
        local zoneID = zones[i]
        local ci = Geometry.ContinentIndexForHost(zoneID)
        if not (ci and fullContinentFogged[ci]) then
            local pieces = FogPiecesForZone(zoneID)
            local zl, zt, zr, zb = ZoneOnHost(zoneID, host)
            if type(pieces) == "table" and zl then
                local layerW, layerH, tileW, tileH = ZoneArt(zoneID)
                local files, keys, at = ExploredLookup(zoneID)
                local zeroExplored = ((zoneExploredCount[zoneID] or 0) == 0)
                if zeroExplored and (ci == 0 or ci == 1) then
                    -- Completely unexplored zone: veil the full zone footprint clipped to coastline.
                    DrawLandMaskedVeil(self, ci, zl, zt, zr, zb, cw, ch, 0.76)
                else
                    for p = 1, #pieces do
                        local piece = pieces[p]
                        local width, height, ox, oy = piece[1], piece[2], piece[3], piece[4]
                        local ids = piece[5]
                        if not PieceExplored(piece, files, keys, at) and type(ids) == "table" then
                            local cols = math.max(1, math.ceil(width / tileW))
                            local rows = math.max(1, math.ceil(height / tileH))
                            for row = 0, rows - 1 do
                                for col = 0, cols - 1 do
                                    local file = ids[row * cols + col + 1]
                                    if file then
                                        local pw = (col < cols - 1) and tileW or (width - col * tileW)
                                        local ph = (row < rows - 1) and tileH or (height - row * tileH)
                                        if pw > 0 and ph > 0 then
                                            local px = ox + col * tileW
                                            local py = oy + row * tileH
                                            local u0 = zl + (px / layerW) * (zr - zl)
                                            local v0 = zt + (py / layerH) * (zb - zt)
                                            local u1 = zl + ((px + pw) / layerW) * (zr - zl)
                                            local v1 = zt + ((py + ph) / layerH) * (zb - zt)
                                            local tex = AcquireFogTex(self, "fogPool", "ARTWORK")
                                            local mask = AcquireMask(self)
                                            mask:SetTexture(file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                                            PlaceFogMask(mask, self.fogFrame, u0, v0, u1, v1, cw, ch, pw, ph)
                                            tex:SetColorTexture(0.025, 0.03, 0.04, 0.78)
                                            tex:SetVertexColor(1, 1, 1)
                                            tex:SetAlpha(1)
                                            PlaceHostRect(tex, self.fogFrame, u0, v0, u1, v1, cw, ch)
                                            tex._u0, tex._v0, tex._u1, tex._v1 = u0, v0, u1, v1
                                            if tex.AddMaskTexture then
                                                tex:AddMaskTexture(mask)
                                                tex._mask = mask
                                            end
                                            tex:Show()
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

local function BuildFogLayer(self, host, cw, ch, show)
    local layer = EnsureFogLayer(self, host)
    if not layer then
        return
    end
    if layer._fogVersion == fogVersion and layer._fogBuilt then
        RepositionFogLayer(layer, cw, ch, true)
        SyncFogMasks(layer)
        layer:SetAlpha(1)
        layer:SetShown(show and true or false)
        return layer
    end
    UseFogLayer(self, layer)
    layer:SetAlpha(1)
    DrawCatalogFog(self, host, cw, ch)
    for i = (self.fogPoolUsed or 0) + 1, #layer.fogPool do
        local tex = layer.fogPool[i]
        if tex._mask and tex.RemoveMaskTexture then
            pcall(tex.RemoveMaskTexture, tex, tex._mask)
        end
        tex._mask = nil
        tex:Hide()
    end
    for i = (self.fogMaskUsed or 0) + 1, #(layer.fogMasks or {}) do
        local mask = layer.fogMasks[i]
        if mask and mask.Hide then
            mask:Hide()
        end
    end
    layer._fogVersion = fogVersion
    layer._fogBuilt = true
    layer._fogCW = cw
    layer._fogCH = ch
    layer:SetShown(show and true or false)
    return layer
end

local function PrebuildParentFog(self, cw, ch)
    local host = self.host
    if not host then
        return
    end
    local parents = {}
    local idx = Geometry.ContinentIndexForHost(host)
    if idx ~= nil then
        local cont = Geometry.ContinentMapIDFor(idx)
        if cont and cont ~= host then
            parents[#parents + 1] = cont
        end
    end
    local world = Geometry.WorldMapID()
    if world ~= host then
        parents[#parents + 1] = world
    end
    for i = 1, #parents do
        BuildFogLayer(self, parents[i], cw, ch, false)
    end
    if self.host then
        local current = self.fogHosts and self.fogHosts[self.host]
        if current then
            UseFogLayer(self, current)
            current:Show()
        end
    end
end

local function UpdateFog(self, map, cw, ch)
    if not (self.frame and self.host and map) then
        HideFog(self)
        return
    end
    if RevealFog() then
        HideFog(self)
        return
    end
    local layer = BuildFogLayer(self, self.host, cw, ch, true)
    if self.fogHosts then
        for host, other in pairs(self.fogHosts) do
            if other ~= layer then
                other:Hide()
            end
        end
    end
    self._fogReady = true
    self._fogCW = cw
    self._fogCH = ch
    if not self._fogPrebuild then
        self._fogPrebuild = true
        if C_Timer and C_Timer.After then
            C_Timer.After(0, function()
                self._fogPrebuild = nil
                if self.host and not RevealFog() then
                    PrebuildParentFog(self, self._fogCW or cw, self._fogCH or ch)
                end
            end)
        else
            PrebuildParentFog(self, cw, ch)
        end
    end
end

local function LayRectOnWorld(parent, tex, host, left, top, right, bottom, cw, ch)
    local l, t = Geometry.Convert(Geometry.WorldMapID(), host, left, top)
    local r, b = Geometry.Convert(Geometry.WorldMapID(), host, right, bottom)
    if not (l and r and t and b) then
        return false
    end
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", parent, "TOPLEFT", l * cw, -t * ch)
    tex:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", r * cw, -b * ch)
    return true
end

local function EnsureTile(self, mapIndex, lc, lvl, lod, col, row, idx, place, cw, ch)
    local key = mapIndex * 65536 + lvl * 16384 + idx
    local tex = self.tileCache[key]
    local layerFrame = self.landLayers[lvl]
    if not tex then
        tex = table_remove(self.tilePool)
        if not tex then
            tex = layerFrame:CreateTexture(nil, "ARTWORK", nil, LOD_SUBLEVEL[lvl] or 0)
            if tex.SetSnapToPixelGrid then
                tex:SetSnapToPixelGrid(false)
            end
            if tex.SetTexelSnappingBias then
                tex:SetTexelSnappingBias(0)
            end
        elseif tex:GetParent() ~= layerFrame then
            tex:SetParent(layerFrame)
        end
        tex:SetDrawLayer("ARTWORK", LOD_SUBLEVEL[lvl] or 0)
        local path = Data.LAND_TILE_ROOT .. lc.dir .. "\\" .. lvl .. "\\" .. row .. "_" .. col .. ".blp"
        tex:SetTexture(path, "CLAMP", "CLAMP", "TRILINEAR")
        self.tileCache[key] = tex
        tex._key = key
        tex._map = mapIndex
        tex._lvl = lvl
        tex._col = col
        tex._row = row
        tex._path = path
    end

    local mask = self.landMasks and self.landMasks[mapIndex]
    if tex._landMask ~= mask then
        if tex._landMask and tex.RemoveMaskTexture then
            pcall(tex.RemoveMaskTexture, tex, tex._landMask)
        end
        if mask and tex.AddMaskTexture then
            tex:AddMaskTexture(mask)
        end
        tex._landMask = mask
    end

    if tex._placedHost ~= self.host or tex._placedCW ~= cw or tex._placedCH ~= ch or not tex:IsShown() then
        local left = col * lod.stride
        local top = row * lod.stride
        local w = (col < lod.cols - 1) and lod.stride or (lod.width - left)
        local h = (row < lod.rows - 1) and lod.stride or (lod.height - top)
        local tileSize = lc.tile or 512
        tex:SetTexCoord(0, w / tileSize, 0, h / tileSize)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", layerFrame, "TOPLEFT", (place.u0 + left * place.du) * cw, -(place.v0 + top * place.dv) * ch)
        tex:SetPoint("BOTTOMRIGHT", layerFrame, "TOPLEFT", (place.u0 + (left + w) * place.du) * cw, -(place.v0 + (top + h) * place.dv) * ch)
        tex:Show()
        tex._placedHost = self.host
        tex._placedCW = cw
        tex._placedCH = ch
        tex._u0 = place.u0 + left * place.du
        tex._v0 = place.v0 + top * place.dv
        tex._u1 = place.u0 + (left + w) * place.du
        tex._v1 = place.v0 + (top + h) * place.dv
        tex._tcR = w / tileSize
        tex._tcB = h / tileSize
    end
    tex._token = self.frameToken
end

local function DrawLOD(self, mapIndex, lc, lvl, place, vL, vT, vR, vB, cw, ch, enforceCap)
    local lod = lc.lods[lvl]
    if not lod or place.du <= 0 or place.dv <= 0 then
        return 0
    end
    local c0 = math_max(0, math_floor((vL - place.u0) / place.du / lod.stride))
    local c1 = math_min(lod.cols - 1, math_floor((vR - place.u0) / place.du / lod.stride))
    local r0 = math_max(0, math_floor((vT - place.v0) / place.dv / lod.stride))
    local r1 = math_min(lod.rows - 1, math_floor((vB - place.v0) / place.dv / lod.stride))
    if c1 < c0 or r1 < r0 then
        return 0
    end
    local tiles = lod.tiles
    if enforceCap then
        local count = 0
        for row = r0, r1 do
            local off = row * lod.cols
            for col = c0, c1 do
                if tiles[off + col] then
                    count = count + 1
                    if count > DETAIL_CAP then
                        return 0
                    end
                end
            end
        end
    end
    local drawn = 0
    for row = r0, r1 do
        local off = row * lod.cols
        for col = c0, c1 do
            local idx = off + col
            if tiles[idx] then
                EnsureTile(self, mapIndex, lc, lvl, lod, col, row, idx, place, cw, ch)
                drawn = drawn + 1
            end
        end
    end
    return drawn
end

local function CanvasPointOnFrame(canvas, frame, u, v)
    if not canvas or not frame or not canvas.GetLeft or not frame.GetLeft or not u or not v then
        return nil
    end
    local canvasEff = Safe.Number(canvas.GetEffectiveScale and canvas:GetEffectiveScale(), 1) or 1
    local frameEff = Safe.Number(frame.GetEffectiveScale and frame:GetEffectiveScale(), 1) or 1
    local left = Safe.Number(canvas:GetLeft())
    local top = Safe.Number(canvas:GetTop())
    local width = Safe.Number(canvas:GetWidth())
    local height = Safe.Number(canvas:GetHeight())
    local frameLeft = Safe.Number(frame:GetLeft())
    local frameTop = Safe.Number(frame:GetTop())
    if not (left and top and width and height and frameLeft and frameTop) then
        return nil
    end
    if width <= 0 or height <= 0 or canvasEff <= 0 or frameEff <= 0 then
        return nil
    end
    local x = ((left + u * width) * canvasEff - frameLeft * frameEff) / frameEff
    local y = (frameTop * frameEff - (top - v * height) * canvasEff) / frameEff
    return x, y
end

local function CropSeaPic(pic, parent, x0, y0, x1, y1, maxW, maxH)
    if not pic or not parent or not x0 or not y0 or not x1 or not y1 or x1 <= x0 or y1 <= y0 then
        if pic then
            pic:Hide()
        end
        return
    end
    local cx0 = math_max(0, x0)
    local cy0 = math_max(0, y0)
    local cx1 = maxW and math_min(maxW, x1) or x1
    local cy1 = maxH and math_min(maxH, y1) or y1
    if cx1 <= cx0 or cy1 <= cy0 then
        pic:Hide()
        return
    end
    local u0 = (cx0 - x0) / (x1 - x0)
    local v0 = (cy0 - y0) / (y1 - y0)
    local u1 = (cx1 - x0) / (x1 - x0)
    local v1 = (cy1 - y0) / (y1 - y0)
    pic:ClearAllPoints()
    pic:SetPoint("TOPLEFT", parent, "TOPLEFT", cx0, -cy0)
    pic:SetPoint("BOTTOMRIGHT", parent, "TOPLEFT", cx1, -cy1)
    pic:SetTexCoord(u0 * SEA_U, u1 * SEA_U, v0, v1)
    pic:Show()
end

local function SeaHost(self)
    local map = self.GetMap and self:GetMap()
    local mapID = Safe.Number(map and map.GetMapID and map:GetMapID())
    if mapID and Geometry.IsSupportedHost(mapID) and Geometry.GetWorldRect(mapID) then
        return mapID
    end
    return self.host
end

-- The canvas tile background is twice the canvas size, so zooming out lets that
-- brown tile snap in around the painted map. Hide it while the painted ocean is up.
local function SetCanvasTileBackground(map, shown)
    local canvas = map and map.GetCanvas and map:GetCanvas()
    local bg = canvas and canvas.TiledBackground
    if bg and bg.SetAlpha then
        bg:SetAlpha(shown and 1 or 0)
    end
end

local function LaySeaPicOnCanvas(self, cw, ch)
    local host = SeaHost(self)
    if self._seaPicHost == host and self._seaPicCW == cw and self._seaPicCH == ch and self.seaPic and self.seaPic:IsShown() then
        return
    end
    local l, t = Geometry.Convert(Geometry.WorldMapID(), host, 0, 0)
    local r, b = Geometry.Convert(Geometry.WorldMapID(), host, 1, 1)
    if not (l and r and t and b and r > l and b > t and cw and ch) then
        -- Keep the last painted sea up if this frame cannot place it yet.
        if not (self.seaPic and self.seaPic:IsShown() and self._seaPicHost == host) then
            self.seaPic:Hide()
        end
        return
    end
    -- Place the full Azeroth ocean directly on the scroll-child frame (unclamped
    -- to host 0..1) so ScrollContainer clips it seamlessly alongside both
    -- continents at every zoom level and host map with zero lag or edge cuts.
    local x0, y0, x1, y1 = l * cw, t * ch, r * cw, b * ch
    self.seaPic:ClearAllPoints()
    self.seaPic:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x0, -y0)
    self.seaPic:SetPoint("BOTTOMRIGHT", self.frame, "TOPLEFT", x1, -y1)
    self.seaPic:SetTexCoord(0, SEA_U, 0, 1)
    self.seaPic:Show()

    if self.sea then
        local worldW = x1 - x0
        local worldH = y1 - y0
        self.sea:ClearAllPoints()
        self.sea:SetPoint("TOPLEFT", self.frame, "TOPLEFT", x0 - worldW, -(y0 - worldH))
        self.sea:SetPoint("BOTTOMRIGHT", self.frame, "TOPLEFT", x1 + worldW, -(y1 + worldH))
        self.sea:SetTexCoord(0, 18, 0, 12)
        self.sea:Show()
    end

    self._seaPicHost = host
    self._seaPicCW = cw
    self._seaPicCH = ch
end

local function SeaRectOnViewport(self, cw, ch)
    local map = self:GetMap()
    local container = map and map.GetCanvasContainer and map:GetCanvasContainer()
    local canvas = map and map.GetCanvas and map:GetCanvas()
    local frame = self.viewSeaFrame
    local host = SeaHost(self)
    if not (host and container and canvas and frame and cw and ch) then
        return nil
    end
    local l, t = Geometry.Convert(Geometry.WorldMapID(), host, 0, 0)
    local r, b = Geometry.Convert(Geometry.WorldMapID(), host, 1, 1)
    if not (l and r and t and b and r > l and b > t) then
        return nil
    end
    local x0, y0 = CanvasPointOnFrame(canvas, frame, l, t)
    local x1, y1 = CanvasPointOnFrame(canvas, frame, r, b)
    local screenOK = x0 and y0 and x1 and y1 and x1 > x0 and y1 > y0
    -- While the view is moving, screen edges can lag the zoom. After it stops,
    -- the canvas position is the one the land is actually drawn on.
    if screenOK and not WM.viewMoving then
        return x0, y0, x1, y1
    end
    local scale = Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), nil)
    local sx = Safe.Number(container.GetHorizontalScroll and container:GetHorizontalScroll(), nil)
    local sy = Safe.Number(container.GetVerticalScroll and container:GetVerticalScroll(), nil)
    if scale and scale > 0 and sx and sy then
        return (l * cw - sx) * scale, (t * ch - sy) * scale, (r * cw - sx) * scale, (b * ch - sy) * scale
    end
    if screenOK then
        return x0, y0, x1, y1
    end
    return nil
end

local function UpdateViewportSea(self, cw, ch)
    local frame = self.viewSeaFrame
    local art = self.viewSeaArt or frame
    if not frame then
        return
    end
    local map = self:GetMap()
    local container = map and map.GetCanvasContainer and map:GetCanvasContainer()
    if not (SeaHost(self) and container and self.frame and cw and ch) then
        -- A move during loading can ask for the sea before the map id is ready.
        -- Keep the last sea up instead of leaving the pane blank.
        if self.host and self.frame and self.frame:IsShown() then
            frame:Show()
            SetCanvasTileBackground(map, false)
            return
        end
        frame:Hide()
        SetCanvasTileBackground(map, true)
        return
    end
    SetCanvasTileBackground(map, false)
    local vw = Safe.Width(container, 0)
    local vh = Safe.Height(container, 0)
    -- A resize can report a zero size for a frame. Keep the last sea up
    -- instead of blinking the painted pane off.
    if vw < 8 or vh < 8 then
        frame:Show()
        return
    end
    frame:Show()
    if self.viewSeaPic then
        self.viewSeaPic:Hide()
    end
    if self.viewSeaFill then
        local fillU = math_max(1, vw / 512)
        local fillV = math_max(1, vh / 512)
        if self._seaFillU ~= fillU or self._seaFillV ~= fillV then
            self.viewSeaFill:SetTexCoord(0, fillU, 0, fillV)
            self._seaFillU = fillU
            self._seaFillV = fillV
        end
    end
end

local oceanWarm
local function PreloadOcean()
    if not UIParent then
        return
    end
    if oceanWarm then
        oceanWarm:Show()
        return
    end
    -- Keep a tiny 2x2 warm frame on-screen at near-zero alpha so the GPU
    -- actually uploads sea.tga and ocean_fill.tga at login instead of
    -- frustum-culling an off-screen frame until the map opens.
    oceanWarm = CreateFrame("Frame", nil, UIParent)
    oceanWarm:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 0, 0)
    oceanWarm:SetSize(2, 2)
    oceanWarm:SetAlpha(0.01)
    oceanWarm:EnableMouse(false)
    if oceanWarm.SetFrameStrata then
        oceanWarm:SetFrameStrata("BACKGROUND")
    end
    local sea = oceanWarm:CreateTexture(nil, "BACKGROUND")
    sea:SetAllPoints()
    sea:SetTexture(SEA_TEX, "CLAMP", "CLAMP", "LINEAR")
    oceanWarm.sea = sea
    local fill = oceanWarm:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    fill:SetTexture(OCEAN_FILL, "REPEAT", "REPEAT", "LINEAR")
    oceanWarm.fill = fill
    oceanWarm:Show()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if oceanWarm and oceanWarm.sea then
                oceanWarm.sea:SetTexture(SEA_TEX, "CLAMP", "CLAMP", "LINEAR")
                oceanWarm:Show()
            end
        end)
    end
end

local function UpdateLandMasks(self, cw, ch)
    if not (self.frame and self.landMaskFrames) then
        return
    end
    for mapIndex = 0, 1 do
        local frame = self.landMaskFrames[mapIndex]
        local lc = Data.LAND_CANVASES and Data.LAND_CANVASES[mapIndex]
        local places = self.host and Geometry.GetLandPlaces(mapIndex, self.host)
        local place = places and places[3]
        local lod = lc and lc.lods and lc.lods[3]
        if frame and place and lod and place.du and place.dv then
            local u1 = place.u0 + lod.width * place.du
            local v1 = place.v0 + lod.height * place.dv
            frame:ClearAllPoints()
            frame:SetPoint("TOPLEFT", self.frame, "TOPLEFT", place.u0 * cw, -place.v0 * ch)
            frame:SetPoint("BOTTOMRIGHT", self.frame, "TOPLEFT", u1 * cw, -v1 * ch)
            frame:Show()
        elseif frame then
            frame:Hide()
        end
    end
end

local function UpdateTiles(self)
    if not (self.host and self.frame:IsShown()) then
        return
    end
    local map = self:GetMap()
    local canvas = map:GetCanvas()
    local cw = Safe.Width(canvas, 1002)
    local ch = Safe.Height(canvas, 668)
    local vL, vT, vR, vB = Geometry.View(map)
    local ppu = Geometry.PixelsPerUnit(canvas)
    local pad = 0.22
    vL, vT, vR, vB = vL - pad * (vR - vL), vT - pad * (vB - vT), vR + pad * (vR - vL), vB + pad * (vB - vT)

    self.frameToken = self.frameToken + 1
    for mapIndex = 0, 1 do
        local lc = Data.LAND_CANVASES and Data.LAND_CANVASES[mapIndex]
        local places = Geometry.GetLandPlaces(mapIndex, self.host)
        if lc and places then
            DrawLOD(self, mapIndex, lc, 3, places[3], vL, vT, vR, vB, cw, ch, false)
            local pxPerLod2 = (1 / (places[2].du * cw)) / math_max(0.01, ppu)
            local pxPerLod1 = (1 / (places[1].du * cw)) / math_max(0.01, ppu)
            if pxPerLod2 < 1.35 then
                DrawLOD(self, mapIndex, lc, 2, places[2], vL, vT, vR, vB, cw, ch, true)
            end
            if pxPerLod1 < 1.55 then
                DrawLOD(self, mapIndex, lc, 1, places[1], vL, vT, vR, vB, cw, ch, true)
            end
        end
    end

    -- Soft-hide off-screen tiles without immediately evicting their GPU texture
    -- bindings; only recycle the oldest detail tiles when above SOFT_TILE_CACHE.
    local cachedCount = 0
    local evictKeys
    for key, tex in pairs(self.tileCache) do
        cachedCount = cachedCount + 1
        if tex._token ~= self.frameToken then
            if tex:IsShown() then
                tex:Hide()
            end
            if tex._lvl ~= 3 then
                evictKeys = evictKeys or {}
                evictKeys[#evictKeys + 1] = key
            end
        end
    end
    if evictKeys and cachedCount > SOFT_TILE_CACHE then
        table.sort(evictKeys, function(a, b)
            local ta = self.tileCache[a]
            local tb = self.tileCache[b]
            return ((ta and ta._token) or 0) < ((tb and tb._token) or 0)
        end)
        local drop = cachedCount - SOFT_TILE_CACHE
        for i = 1, math_min(drop, #evictKeys) do
            local key = evictKeys[i]
            local tex = self.tileCache[key]
            if tex then
                tex:Hide()
                tex._placedHost = nil
                self.tileCache[key] = nil
                self.tilePool[#self.tilePool + 1] = tex
            end
        end
    end
end

local function UpdateOcean(self, cw, ch)
    if not self.host then
        return
    end
    LaySeaPicOnCanvas(self, cw, ch)

    -- The painted sea already includes the Maelstrom.
    for i = 1, #self.maelLayers do
        self.maelLayers[i]:Hide()
    end

    -- Zephras Isle (Skyborne) floating island + drop shadow (single sharpest LOD to prevent double-blending)
    local zoom = Geometry.GetZoom(self:GetMap())
    local sh = ISLE_DEF.shadow
    if LayRectOnWorld(self.frame, self.isleShadow, self.host, sh.u, sh.v, sh.u + sh.w, sh.v + sh.h, cw, ch) then
        self.isleShadow:SetAlpha(0.55)
        self.isleShadow:Show()
    else
        self.isleShadow:Hide()
    end
    local isleLod = (zoom >= 4.5 and 1) or (zoom >= 2.2 and 2) or 3
    if self._isleLod ~= isleLod or self._isleHost ~= self.host then
        for i = 1, #self.islePool do
            self.islePool[i]:Hide()
        end
        local lod = ISLE_DEF.lods[isleLod]
        local idx = 0
        for row = 0, lod.rows - 1 do
            for col = 0, lod.cols - 1 do
                idx = idx + 1
                local tex = self.islePool[idx]
                if not tex then
                    tex = self.isleFrame:CreateTexture(nil, "ARTWORK", nil, 5)
                    if tex.SetSnapToPixelGrid then
                        tex:SetSnapToPixelGrid(false)
                    end
                    if tex.SetTexelSnappingBias then
                        tex:SetTexelSnappingBias(0)
                    end
                    self.islePool[idx] = tex
                end
                local left = col * lod.stride
                local top = row * lod.stride
                local w = (col < lod.cols - 1) and lod.stride or (lod.width - left)
                local h = (row < lod.rows - 1) and lod.stride or (lod.height - top)
                local u0 = ISLE_DEF.u + left * lod.du
                local v0 = ISLE_DEF.v + top * lod.dv
                local u1 = u0 + w * lod.du
                local v1 = v0 + h * lod.dv
                tex:SetTexture(ISLE_ROOT .. isleLod .. "\\" .. row .. "_" .. col .. ".blp", "CLAMP", "CLAMP", "TRILINEAR")
                tex:SetTexCoord(0, w / 512, 0, h / 512)
                if LayRectOnWorld(self.isleFrame, tex, self.host, u0, v0, u1, v1, cw, ch) then
                    tex:Show()
                else
                    tex:Hide()
                end
            end
        end
        self._isleLod = isleLod
        self._isleHost = self.host
    end
end

local function FadeBlizzardOverlays(self, active)
    local map = self:GetMap()
    local alpha = active and 0 or 1
    if map.EnumeratePinsByTemplate then
        for pin in map:EnumeratePinsByTemplate("MapHighlightPinTemplate") do
            pin:SetAlpha(alpha)
        end
        self._fadeFunc = self._fadeFunc or function(pin)
            local hostMap = self:GetMap()
            if self.host and IsEnabled() and hostMap then
                pin:SetAlpha(0)
            end
        end
        for pin in map:EnumeratePinsByTemplate("MapExplorationPinTemplate") do
            if not self.hooked[pin] then
                self.hooked[pin] = true
                hooksecurefunc(pin, "RefreshAlpha", self._fadeFunc)
                hooksecurefunc(pin, "RefreshOverlays", self._fadeFunc)
            end
            -- RefreshAlpha runs protected pin setup. Calling it from here taints
            -- the map open and blocks the read emote.
            if pin.SetAlpha then
                pin:SetAlpha(alpha)
            end
        end
    end
end

local CanvasProvider = {}
local RaiseMarkerLayer, HideMarkerMapButtons, SyncMarkerIcons, QueueMarkerRestore
local UpdateWorldCoords

function CanvasProvider:GetMap()
    return self.owningMap or _G.WorldMapFrame
end

function CanvasProvider:OnAdded(map)
    self.owningMap = map
    local canvas = map:GetCanvas()
    local root = CreateFrame("Frame", nil, canvas)
    root:SetAllPoints(canvas)
    -- Stay under map pins so quest and flight icons draw on top of the painted map.
    root:SetFrameLevel(canvas:GetFrameLevel() + 1)
    root:Hide()
    self.frame = root

    -- The map canvas clips its children. When the view pulls past the canvas,
    -- paint the ocean on the viewport so the edges stay illustrated.
    local container = map.GetCanvasContainer and map:GetCanvasContainer()
    if container then
        local viewSea = CreateFrame("Frame", nil, container)
        viewSea:SetAllPoints(container)
        -- Sit above the map pane background and under the canvas. A level below
        -- the pane hides the sea, which leaves the old border showing whenever
        -- the canvas does not fill the resized window.
        if viewSea.SetFrameStrata and canvas.GetFrameStrata then
            viewSea:SetFrameStrata(canvas:GetFrameStrata())
        end
        local containerLevel = container:GetFrameLevel() or 0
        local canvasLevel = canvas:GetFrameLevel() or (containerLevel + 2)
        -- Leave the Blizzard canvas level alone. Changing it taints the canvas,
        -- and map open then reads that canvas before the protected read emote.
        local seaLevel = canvasLevel - 1
        if seaLevel < containerLevel then
            seaLevel = containerLevel
        end
        viewSea:SetFrameLevel(seaLevel)
        viewSea:EnableMouse(false)
        if viewSea.SetClipsChildren then
            viewSea:SetClipsChildren(true)
        end
        viewSea:Hide()
        -- Textures on the frame itself are not clipped. Keep the sea on a child
        -- so the painted ocean stays inside the map box.
        local art = CreateFrame("Frame", nil, viewSea)
        art:SetAllPoints(viewSea)
        art:SetFrameLevel(viewSea:GetFrameLevel())
        art:EnableMouse(false)
        local fill = art:CreateTexture(nil, "BACKGROUND", nil, -8)
        fill:SetAllPoints(art)
        fill:SetTexture(OCEAN_FILL, "REPEAT", "REPEAT", "LINEAR")
        fill:SetTexCoord(0, 2, 0, 2)
        local pic = art:CreateTexture(nil, "BACKGROUND", nil, -7)
        pic:SetTexture(SEA_TEX, "CLAMP", "CLAMP", "LINEAR")
        pic:SetTexCoord(0, SEA_U, 0, 1)
        pic:Hide()
        self.viewSeaFrame = viewSea
        self.viewSeaArt = art
        self.viewSeaFill = fill
        self.viewSeaPic = pic
        if container.HookScript then
            container:HookScript("OnSizeChanged", function()
                if self.host and self.frame and self.frame:IsShown() then
                    local current = map.GetCanvas and map:GetCanvas()
                    if current then
                        UpdateViewportSea(self, Safe.Width(current, 1002), Safe.Height(current, 668))
                    end
                end
            end)
        end
    end

    self.sea = root:CreateTexture(nil, "BACKGROUND", nil, -8)
    self.sea:SetTexture(OCEAN_FILL, "REPEAT", "REPEAT", "LINEAR")
    self.sea:SetTexCoord(0, 8, 0, 6)
    self.seaPic = root:CreateTexture(nil, "BACKGROUND", nil, -7)
    self.seaPic:SetTexture(SEA_TEX, "CLAMP", "CLAMP", "LINEAR")
    self.seaPic:SetTexCoord(0, SEA_U, 0, 1)
    PreloadOcean()

    self.landLayers = {}
    for _, lvl in ipairs({ 3, 2, 1 }) do
        local lf = CreateFrame("Frame", nil, root)
        lf:SetAllPoints(root)
        lf:SetFrameLevel(root:GetFrameLevel() + 1 + (LOD_SUBLEVEL[lvl] or 0))
        self.landLayers[lvl] = lf
    end

    -- Land tiles still carry the old rectangular water. Clip each continent
    -- to its coastline so the painted sea shows around the shore.
    self.landMaskFrames = {}
    self.landMasks = {}
    for mapIndex = 0, 1 do
        local mf = CreateFrame("Frame", nil, root)
        mf:SetFrameLevel(root:GetFrameLevel() + 1)
        local mask = mf:CreateMaskTexture()
        mask:SetAllPoints(mf)
        mask:SetTexture(LAND_MASKS[mapIndex], "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mf:Hide()
        self.landMaskFrames[mapIndex] = mf
        self.landMasks[mapIndex] = mask
    end

    self.maelLayers = {}
    for i = 1, #MAEL_FILES do
        local spec = MAEL_FILES[i]
        local mt = root:CreateTexture(nil, "ARTWORK", nil, 2 + i)
        mt:SetTexture(spec.path, "CLAMP", "CLAMP", "TRILINEAR")
        mt:SetAlpha(spec.alpha)
        if spec.rot ~= 0 and mt.SetRotation then
            mt:SetRotation(spec.rot)
        end
        self.maelLayers[i] = mt
    end

    local isleFrame = CreateFrame("Frame", nil, root)
    isleFrame:SetAllPoints(root)
    isleFrame:SetFrameLevel(root:GetFrameLevel() + 5)
    self.isleFrame = isleFrame
    self.isleShadow = isleFrame:CreateTexture(nil, "BORDER", nil, 1)
    self.isleShadow:SetTexture(ISLE_DEF.shadow.file, "CLAMP", "CLAMP", "TRILINEAR")
    self.isleShadow:SetTexCoord(0, ISLE_DEF.shadow.right, 0, ISLE_DEF.shadow.bottom)
    self.islePool = {}
    self._isleLod = nil
    self._isleHost = nil

    local fogFrame = CreateFrame("Frame", nil, root)
    fogFrame:SetAllPoints(root)
    fogFrame:SetFrameLevel(root:GetFrameLevel() + 7)
    fogFrame:Hide()
    self.fogFrame = fogFrame
    self.fogPool = {}

    self.pinLayer = CreateFrame("Frame", nil, root)
    self.pinLayer:SetAllPoints(root)
    self.pinLayer:SetFrameLevel(root:GetFrameLevel() + 8)

    self.tileCache = {}
    self.tilePool = {}
    self.hooked = {}
    self.frameToken = 0
end

local function ViewingBattlegroundMap(map)
    local mapID = Safe.Number(map and map.GetMapID and map:GetMapID())
    if mapID and WM.IsBattlegroundMap and WM.IsBattlegroundMap(mapID) then
        return true
    end
    local battleground = WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap()
    if not battleground then
        return false
    end
    return not mapID or mapID == battleground
end

function CanvasProvider:Draw()
    if WM.held then
        return
    end
    local map = self:GetMap()
    -- Only the battleground map itself has to stay untouched while it opens.
    -- Zooming out to the world map should still show the painted satellite view.
    if ViewingBattlegroundMap(map) then
        self.host = nil
        if self.frame then
            self.frame:Hide()
        end
        if self.viewSeaFrame then
            self.viewSeaFrame:Hide()
        end
        SetCanvasTileBackground(map, true)
        return
    end
    if not map or not map:IsVisible() then
        self.host = nil
        self.frame:Hide()
        if self.viewSeaFrame then
            self.viewSeaFrame:Hide()
        end
        SetCanvasTileBackground(map, true)
        SyncMarkerIcons(false)
        return
    end
    local mapID = Safe.Number(map:GetMapID())
    local active = IsEnabled() and mapID ~= nil and Geometry.IsSupportedHost(mapID) and Geometry.GetWorldRect(mapID) ~= nil
    -- During a resize the map rect can fail for a frame. Keep the painted map
    -- up instead of flashing the old pane underneath.
    if not active and self.host and map:IsShown() and IsEnabled() and Geometry.IsSupportedHost(self.host) then
        active = true
        mapID = self.host
    end
    self.host = active and mapID or nil
    self.frame:SetShown(active)
    if not active and self.viewSeaFrame then
        self.viewSeaFrame:Hide()
    end
    SetCanvasTileBackground(map, not active)
    FadeBlizzardOverlays(self, active)
    HideMarkerMapButtons()
    if not active then
        SyncMarkerIcons(false)
        UpdateWorldCoords(map, false)
        return
    end
    local canvas = map:GetCanvas()
    local cw = Safe.Width(canvas, 1002)
    local ch = Safe.Height(canvas, 668)
    self._lastPinScale = nil
    UpdateOcean(self, cw, ch)
    UpdateViewportSea(self, cw, ch)
    UpdateLandMasks(self, cw, ch)
    UpdateTiles(self)
    UpdateFog(self, map, cw, ch)
    if WM.UpdatePins then
        WM.UpdatePins(self.pinLayer, map, self.host, cw, ch)
    end
    SyncMarkerIcons(true)
    if WM.SyncDuplicateTownsfolk then
        WM.SyncDuplicateTownsfolk()
    end
    HideMarkerMapButtons()
    QueueMarkerRestore()
    UpdateWorldCoords(map, true)
end

HideMarkerMapButtons = function()
end

RaiseMarkerLayer = function()
end

local markerRestoreQueued = false
local markerLevelSet = nil
local markerSources = nil
local markerTouched = {}
local markerReadyHooked = false

local function MarkerAPI()
    local marker = ns.MarkerGlobal and ns.MarkerGlobal()
    local api = marker and marker.API
    if type(api) == "table" and api.isReady then
        return api
    end
    return nil
end

local function MarkerSourceMaps()
    if markerSources then
        return markerSources
    end
    if not (C_Map and C_Map.GetMapChildrenInfo) then
        return nil
    end
    local list, seen = {}, {}
    local function Add(mapID)
        mapID = Safe.Number(mapID)
        if mapID and mapID > 0 and mapID % 1 == 0 and not seen[mapID] then
            seen[mapID] = true
            list[#list + 1] = mapID
        end
    end
    Add(Geometry.WorldMapID())
    Add(1414)
    Add(1415)
    local ok, kids = pcall(C_Map.GetMapChildrenInfo, Geometry.WorldMapID(), nil, true)
    if ok and type(kids) == "table" and not Safe.IsSecret(kids) then
        for i = 1, #kids do
            local info = kids[i]
            if type(info) == "table" then
                Add(info.mapID)
            end
        end
    end
    if #list > 3 then
        markerSources = list
    end
    return list
end

local function ClearMarkerProjection(host)
    local api = MarkerAPI()
    local touched = host and markerTouched[host]
    if not touched then
        return
    end
    if api then
        if touched.view and type(api.ClearWorldMapViewport) == "function" then
            pcall(api.ClearWorldMapViewport, host)
        end
        if type(api.ClearWorldMapZoneTransform) == "function" then
            for source in pairs(touched.sources) do
                pcall(api.ClearWorldMapZoneTransform, source, host)
            end
        end
    end
    markerTouched[host] = nil
end

local function ClearAllMarkerProjection()
    local hosts = {}
    for host in pairs(markerTouched) do
        hosts[#hosts + 1] = host
    end
    for i = 1, #hosts do
        ClearMarkerProjection(hosts[i])
    end
end

-- Keep the existing icon placement. Only widen the viewport so icons stay
-- visible when the painted map shows land outside the current map's 0-1 area.
local function ApplyMarkerProjection()
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local api = MarkerAPI()
    local host = provider and provider.host
    local map = provider and provider.GetMap and provider:GetMap()
    if not api then
        return
    end
    if not host then
        return
    end
    if not map then
        return
    end
    for oldHost in pairs(markerTouched) do
        if oldHost ~= host then
            ClearMarkerProjection(oldHost)
        end
    end
    local touched = markerTouched[host]
    if not touched then
        touched = { sources = {}, view = nil }
        markerTouched[host] = touched
    end

    -- Place every zone on the current map, the same way a stitched satellite map
    -- keeps quest icons in zones the player has not opened. World map 947
    -- already uses the stored world positions.
    if host ~= Geometry.WorldMapID() and type(api.SetWorldMapZoneTransform) == "function" then
        local placed = 0
        for _ in pairs(touched.sources) do
            placed = placed + 1
        end
        if placed == 0 then
            local hl, hr, ht, hb = Geometry.GetWorldRect(host)
            local sources = MarkerSourceMaps()
            if hl and hr and hb and ht and hr > hl and hb > ht and sources and #sources > 3 then
                for i = 1, #sources do
                    local zone = sources[i]
                    if zone ~= host and zone ~= Geometry.WorldMapID() and zone ~= 1414 and zone ~= 1415 then
                        local zl, zr, zt, zb = Geometry.GetWorldRect(zone)
                        if zl and zr and zt and zb then
                            local leftEdge, rightEdge = math_min(zl, zr), math_max(zl, zr)
                            local topEdge, bottomEdge = math_min(zt, zb), math_max(zt, zb)
                            local left = (leftEdge - hl) / (hr - hl)
                            local top = (topEdge - ht) / (hb - ht)
                            local width = (rightEdge - leftEdge) / (hr - hl)
                            local height = (bottomEdge - topEdge) / (hb - ht)
                            if width > 0 and height > 0 then
                                local ok, applied = pcall(api.SetWorldMapZoneTransform, zone, host, left, top, width, height)
                                if ok and applied ~= false then
                                    touched.sources[zone] = true
                                    placed = placed + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if host == Geometry.WorldMapID() then
        if touched.view and type(api.ClearWorldMapViewport) == "function" then
            pcall(api.ClearWorldMapViewport, host)
            touched.view = nil
        end
        return
    end

    if type(api.SetWorldMapViewport) == "function" then
        local left, top, right, bottom = Geometry.View(map)
        if not (left and top and right and bottom and right > left and bottom > top) then
            left, top, right, bottom = 0, 0, 1, 1
        end
        local view = touched.view
        local covered = view
            and left >= view.minX and top >= view.minY
            and right <= view.maxX and bottom <= view.maxY
        if not covered then
            local padX = math_max(0.5, (right - left) * 0.75)
            local padY = math_max(0.5, (bottom - top) * 0.75)
            local minX = math_min(-0.5, left - padX)
            local minY = math_min(-0.5, top - padY)
            local maxX = math_max(1.5, right + padX)
            local maxY = math_max(1.5, bottom + padY)
            local ok, applied = pcall(api.SetWorldMapViewport, host, minX, minY, maxX, maxY)
            if ok and applied ~= false then
                touched.view = { minX = minX, minY = minY, maxX = maxX, maxY = maxY }
            end
        end
    end
end

local function HookMarkerReady()
    if markerReadyHooked then
        return
    end
    local marker = ns.MarkerGlobal and ns.MarkerGlobal()
    local api = marker and marker.API
    if not (api and type(api.RegisterOnReady) == "function") then
        return
    end
    markerReadyHooked = true
    pcall(api.RegisterOnReady, function()
        if provider and provider.host and provider.frame and provider.frame:IsShown() then
            SyncMarkerIcons(true)
            if WM.RefreshMapIcons then
                WM.RefreshMapIcons()
            end
        end
    end)
end

local function SoftenPassThrough(frame)
    -- Replacing SetPassThroughButtons taints the map button and blocks protected calls.
    return
end

local function SoftenMapIconPassThrough(map)
    map = map or _G.WorldMapFrame
    if not (map and map.GetCanvas) then
        return
    end
    local canvas = map:GetCanvas()
    if not (canvas and canvas.GetChildren) then
        return
    end
    local kids = { canvas:GetChildren() }
    for i = 1, #kids do
        local child = kids[i]
        SoftenPassThrough(child)
        if child and child.GetChildren then
            local grand = { child:GetChildren() }
            for j = 1, #grand do
                SoftenPassThrough(grand[j])
            end
        end
    end
end

local function LayoutMarkerPins(map)
    SoftenMapIconPassThrough(map)
end

SyncMarkerIcons = function(active)
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local api = MarkerAPI()
    if not active then
        ClearAllMarkerProjection()
        if markerLevelSet and api and api.ClearWorldMapIconBaseFrameLevel then
            pcall(api.ClearWorldMapIconBaseFrameLevel)
        end
        markerLevelSet = nil
        return
    end
    if not (provider and provider.frame and provider.frame:IsShown()) then
        return
    end
    RaiseMarkerLayer(provider.frame)
    LayoutMarkerPins(provider.frame)
    HookMarkerReady()
    if not api then
        return
    end
    ApplyMarkerProjection()
    if type(api.SetWorldMapIconBaseFrameLevel) ~= "function" then
        return
    end
    local top = 2010
    if provider.pinLayer and provider.pinLayer.GetFrameLevel then
        top = provider.pinLayer:GetFrameLevel() or top
    end
    local base = math_max(2016, top + 2)
    if base > 8900 then
        base = 8900
    end
    if markerLevelSet ~= base then
        local ok, applied = pcall(api.SetWorldMapIconBaseFrameLevel, base, base)
        if ok and applied ~= false then
            markerLevelSet = base
        end
    end
end

local function RestoreMarkerWorldIcons()
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    local map = _G.WorldMapFrame
    if not (map and map.IsShown and map:IsShown() and provider and provider.frame and provider.frame:IsShown()) then
        SyncMarkerIcons(false)
        return
    end
    SyncMarkerIcons(true)
    if WM.SyncDuplicateTownsfolk then
        WM.SyncDuplicateTownsfolk()
    end
    SoftenMapIconPassThrough(map)
    ApplyMarkerProjection()
    RaiseMarkerLayer(provider.frame)
    LayoutMarkerPins(map)
    SyncMarkerIcons(true)
end

function WM.RefreshMapIcons()
    RestoreMarkerWorldIcons()
end

QueueMarkerRestore = function()
    if markerRestoreQueued then
        return
    end
    markerRestoreQueued = true
    local function Run()
        markerRestoreQueued = false
        RestoreMarkerWorldIcons()
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, Run)
    else
        Run()
    end
end

function CanvasProvider:RefreshAllData()
    self:Draw()
end

function CanvasProvider:OnShow()
    PreloadOcean()
    if self.viewSeaFrame and IsEnabled() and not ViewingBattlegroundMap(self:GetMap()) then
        self.viewSeaFrame:Show()
    end
    self:Draw()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, function()
            if provider then
                WM.RefreshPaintedSea()
            end
        end)
    end
end

local coordLabel
local savedCoordCVars
local COORD_CVARS = { "worldMapShowPlayerCoords", "worldMapShowCursorCoords" }

local function SetCoordCVars(hide)
    if type(GetCVar) ~= "function" or type(SetCVar) ~= "function" then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    if hide then
        savedCoordCVars = savedCoordCVars or {}
        for i = 1, #COORD_CVARS do
            local name = COORD_CVARS[i]
            local ok, value = pcall(GetCVar, name)
            if savedCoordCVars[name] == nil and ok then
                savedCoordCVars[name] = value
            end
            if not ok or value ~= "0" then
                pcall(SetCVar, name, "0")
            end
        end
    elseif savedCoordCVars then
        for i = 1, #COORD_CVARS do
            local name = COORD_CVARS[i]
            if savedCoordCVars[name] ~= nil then
                pcall(SetCVar, name, savedCoordCVars[name])
            end
        end
        savedCoordCVars = nil
    end
end

function WM.RestoreMapCoordCVars()
    SetCoordCVars(false)
end

local function MapTitleName(map)
    local mapID = map and map.GetMapID and Safe.Number(map:GetMapID())
    if mapID and C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            local name = Safe.String(info.name)
            if name and name ~= "" then
                return name
            end
        end
    end
    return "Map & Quest Log"
end

local function ScrubMarkerTitle(map)
    local border = map and map.BorderFrame
    if not border then
        return
    end
    local title = (coordLabel and coordLabel:IsShown()) and "" or MapTitleName(map)
    if border.GetTitle then
        local ok, text = pcall(border.GetTitle, border)
        if ok and type(text) == "string" and text:find("Cursor:", 1, true) and border.SetTitle then
            pcall(border.SetTitle, border, title)
        end
    end
    if border.GetRegions then
        local regions = { border:GetRegions() }
        for i = 1, #regions do
            local region = regions[i]
            if region and region ~= coordLabel and region.GetText and region.SetText then
                local ok, text = pcall(region.GetText, region)
                if ok and type(text) == "string" and text:find("Cursor:", 1, true) then
                    pcall(region.SetText, region, title)
                end
            end
        end
    end
end

local coordHost
local coordLastText

local function SetStockTitleAlpha(map, alpha)
    local border = map and map.BorderFrame
    if not border then
        return
    end
    local tc = border.TitleContainer
    if tc and tc.TitleText and tc.TitleText.SetAlpha then
        pcall(tc.TitleText.SetAlpha, tc.TitleText, alpha)
    end
    if border.TitleText and border.TitleText.SetAlpha then
        pcall(border.TitleText.SetAlpha, border.TitleText, alpha)
    end
end

UpdateWorldCoords = function(map, active)
    if not active or not map then
        if coordHost then
            coordHost:Hide()
        end
        if coordLabel then
            coordLabel:Hide()
        end
        coordLastText = nil
        SetStockTitleAlpha(map or _G.WorldMapFrame, 1)
        SetCoordCVars(false)
        return
    end
    local parent = map.BorderFrame or map
    if not coordHost then
        coordHost = CreateFrame("Frame", nil, parent)
        coordHost:SetSize(440, 20)
        coordHost:SetPoint("TOP", parent, "TOP", 0, -2)
        coordHost:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 40)
        coordLabel = coordHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        coordLabel:SetPoint("CENTER", coordHost, "CENTER", 0, 0)
        coordLabel:SetJustifyH("CENTER")
        coordLabel:SetTextColor(1, 0.84, 0.25)
        coordLabel:SetShadowOffset(1, -1)
        coordLabel:SetShadowColor(0, 0, 0, 1)
    elseif coordHost:GetParent() ~= parent then
        coordHost:SetParent(parent)
        coordHost:ClearAllPoints()
        coordHost:SetPoint("TOP", parent, "TOP", 0, -2)
        coordHost:SetFrameLevel((parent.GetFrameLevel and parent:GetFrameLevel() or 1) + 40)
    end
    SetStockTitleAlpha(map, 0)
    local mapID = Safe.Number(map:GetMapID())
    local cursorText, playerText = "", ""
    local container = map.GetCanvasContainer and map:GetCanvasContainer()
    local overMap = (container and container.IsMouseOver and container:IsMouseOver())
        or (not container and map.IsMouseOver and map:IsMouseOver())
    if mapID and overMap then
        local x, y
        if container and container.GetNormalizedCursorPosition then
            local ok, cx, cy = pcall(container.GetNormalizedCursorPosition, container)
            if ok then
                x, y = Safe.Number(cx), Safe.Number(cy)
            end
        elseif map.GetNormalizedCursorPosition then
            local ok, cx, cy = pcall(map.GetNormalizedCursorPosition, map)
            if ok then
                x, y = Safe.Number(cx), Safe.Number(cy)
            end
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
        if x and y then
            if x >= 0 and x <= 1 and y >= 0 and y <= 1 then
                cursorText = string_format("Cursor: %.1f, %.1f", x * 100, y * 100)
            else
                local cont = Geometry.ContinentIndexForHost(mapID)
                local contMap = cont and Geometry.ContinentMapIDFor(cont)
                if contMap and contMap ~= mapID and C_Map and C_Map.GetMapInfoAtPosition then
                    local cx, cy = Geometry.Convert(mapID, contMap, x, y)
                    if cx and cy and cx >= 0 and cx <= 1 and cy >= 0 and cy <= 1 then
                        local okI, info = pcall(C_Map.GetMapInfoAtPosition, contMap, cx, cy)
                        local hoverID = okI and type(info) == "table" and not Safe.IsSecret(info) and Safe.Number(info.mapID)
                        if hoverID and hoverID ~= contMap then
                            local zx, zy = Geometry.Convert(contMap, hoverID, cx, cy)
                            if zx and zy and zx >= 0 and zx <= 1 and zy >= 0 and zy <= 1 then
                                local zName = Safe.String(info.name)
                                if zName and zName ~= "" then
                                    cursorText = string_format("%s: %.1f, %.1f", zName, zx * 100, zy * 100)
                                else
                                    cursorText = string_format("Cursor: %.1f, %.1f", zx * 100, zy * 100)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if C_Map and C_Map.GetPlayerMapPosition then
        local ok, pos = mapID and pcall(C_Map.GetPlayerMapPosition, mapID, "player")
        if not (ok and pos and not Safe.IsSecret(pos)) and C_Map.GetBestMapForUnit then
            local okB, bestID = pcall(C_Map.GetBestMapForUnit, "player")
            bestID = okB and Safe.Number(bestID) or nil
            if bestID and bestID ~= mapID then
                ok, pos = pcall(C_Map.GetPlayerMapPosition, bestID, "player")
            end
        end
        if ok and pos and not Safe.IsSecret(pos) then
            local px, py = Safe.XY(pos)
            if px and py then
                playerText = string_format("Player: %.1f, %.1f", px * 100, py * 100)
            end
        end
    end
    local combined
    if cursorText ~= "" and playerText ~= "" then
        combined = cursorText .. "  |  " .. playerText
    else
        combined = cursorText ~= "" and cursorText or playerText
    end
    if combined ~= coordLastText then
        coordLastText = combined
        coordLabel:SetText(combined)
    end
    if combined ~= "" then
        coordHost:Show()
        coordLabel:Show()
    else
        coordHost:Hide()
        coordLabel:Hide()
    end
end

function CanvasProvider:OnHide()
    self.host = nil
    self._lastPinScale = nil
    if self.frame then
        self.frame:Hide()
    end
    if self.viewSeaFrame then
        self.viewSeaFrame:Hide()
    end
    SetCanvasTileBackground(self:GetMap(), true)
    if ViewingBattlegroundMap(self:GetMap()) then
        return
    end
    SyncMarkerIcons(false)
    UpdateWorldCoords(nil, false)
end

function CanvasProvider:OnCanvasSizeChanged()
    if ViewingBattlegroundMap(self:GetMap()) then
        return
    end
    if self.host then
        local map = self:GetMap()
        local canvas = map and map.GetCanvas and map:GetCanvas()
        if canvas then
            UpdateViewportSea(self, Safe.Width(canvas, 1002), Safe.Height(canvas, 668))
        end
        if WM.held then
            return
        end
        self._isleHost = nil
        self:Draw()
    end
end

function CanvasProvider:OnCanvasScaleChanged()
    if ViewingBattlegroundMap(self:GetMap()) then
        return
    end
    if not WM.viewSettling then
        WM.viewMoving = true
        if WM.QueueMapSettle then
            WM.QueueMapSettle()
        end
    end
    -- Keep the ocean locked to the zoom even while the rest of the redraw is held.
    if self.frame and self.viewSeaFrame and SeaHost(self) then
        local heldMap = self:GetMap()
        local heldCanvas = heldMap and heldMap.GetCanvas and heldMap:GetCanvas()
        if heldCanvas then
            local cw, ch = Safe.Width(heldCanvas, 1002), Safe.Height(heldCanvas, 668)
            LaySeaPicOnCanvas(self, cw, ch)
            UpdateViewportSea(self, cw, ch)
        end
    end
    if WM.held then
        return
    end
    if self.frame then
        SyncMarkerIcons(self.host ~= nil)
        if self.host then
            ApplyMarkerProjection()
        end
    end
    if self.host and self.frame:IsVisible() then
        local map = self:GetMap()
        local canvas = map:GetCanvas()
        local cw, ch = Safe.Width(canvas, 1002), Safe.Height(canvas, 668)
        local cont = map.GetCanvasContainer and map:GetCanvasContainer()
        local scale = Safe.Number(cont and cont.GetCanvasScale and cont:GetCanvasScale(), 1) or 1
        UpdateOcean(self, cw, ch)
        UpdateViewportSea(self, cw, ch)
        UpdateLandMasks(self, cw, ch)
        UpdateTiles(self)
        SyncFogToCanvas(self, cw, ch, scale)
        if WM.UpdatePins then
            local now = GetTime and GetTime() or 0
            if not self._lastPinScale
                or math_abs(scale - self._lastPinScale) / math_max(0.01, self._lastPinScale) >= 0.045
                or (now - (self._lastPinTime or 0)) >= 0.05 then
                self._lastPinScale = scale
                self._lastPinTime = now
                WM.UpdatePins(self.pinLayer, map, self.host, cw, ch)
            end
        end
    end
end

function CanvasProvider:OnCanvasPanChanged()
    if ViewingBattlegroundMap(self:GetMap()) then
        return
    end
    if not WM.viewSettling then
        WM.viewMoving = true
        if WM.QueueMapSettle then
            WM.QueueMapSettle()
        end
    end
    if self.frame and self.viewSeaFrame and SeaHost(self) then
        local panMap = self:GetMap()
        local panCanvas = panMap and panMap.GetCanvas and panMap:GetCanvas()
        if panCanvas then
            UpdateViewportSea(self, Safe.Width(panCanvas, 1002), Safe.Height(panCanvas, 668))
        end
    end
    if WM.held then
        return
    end
    if self.host and self.frame:IsVisible() then
        local map = self:GetMap()
        local canvas = map and map.GetCanvas and map:GetCanvas()
        if canvas then
            UpdateViewportSea(self, Safe.Width(canvas, 1002), Safe.Height(canvas, 668))
        end
        UpdateTiles(self)
        SyncMarkerIcons(true)
        if WM.SyncDuplicateTownsfolk then
            WM.SyncDuplicateTownsfolk()
        end
        ApplyMarkerProjection()
    end
end

local function EnsureWorldMapButton()
    if headerBtn or not WorldMapFrame then
        return
    end
    local parent = WorldMapFrame.BorderFrame or WorldMapFrame
    local btn = CreateFrame("Button", "XiusMapsWorldHeaderBtn", parent, "UIPanelButtonTemplate")
    btn:SetSize(102, 20)
    btn:SetText("Dungeon Maps")
    btn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -64, -3)
    btn:SetFrameLevel(parent:GetFrameLevel() + 15)
    btn:SetScript("OnClick", function()
        if ns.Dungeon and ns.Dungeon.Toggle then
            ns.Dungeon.Toggle()
        end
    end)
    headerBtn = btn
end

function WM.RefreshPaintedSea()
    if not (provider and provider.host and provider.frame) then
        return
    end
    local map = provider.GetMap and provider:GetMap()
    local canvas = map and map.GetCanvas and map:GetCanvas()
    if canvas then
        UpdateViewportSea(provider, Safe.Width(canvas, 1002), Safe.Height(canvas, 668))
    end
end

function WM.SetHeld(held)
    WM.held = held and true or false
    if not WM.held and provider then
        provider:Draw()
        if provider.frame then
            LayoutMarkerPins(provider.frame)
        end
    end
end

function WM.Refresh()
    if WM.RefreshZoom then
        WM.RefreshZoom()
    end
    if provider then
        provider:Draw()
    end
    RestoreMarkerWorldIcons()
end

local hooksInstalled = false

local function Attach()
    if provider or not (WorldMapFrame and WorldMapFrame.GetCanvas) then
        return
    end
    PreloadOcean()
    provider = CreateFromMixins(CanvasProvider)
    provider:OnAdded(WorldMapFrame)
    if not hooksInstalled then
        hooksInstalled = true
        if type(hooksecurefunc) == "function" then
            if WorldMapFrame.OnMapChanged then
                hooksecurefunc(WorldMapFrame, "OnMapChanged", function()
                    if provider and provider.RefreshAllData then
                        provider:RefreshAllData()
                    end
                    if WM.questFocus and WM.KeepPaintedQuestMap and not WM._keepingPainted and C_Timer and C_Timer.After then
                        C_Timer.After(0, function()
                            if WM.questFocus and WM.KeepPaintedQuestMap and not WM._keepingPainted then
                                WM.KeepPaintedQuestMap()
                            end
                        end)
                    end
                end)
            end
            if WorldMapFrame.OnCanvasSizeChanged then
                hooksecurefunc(WorldMapFrame, "OnCanvasSizeChanged", function()
                    if provider and provider.OnCanvasSizeChanged then
                        provider:OnCanvasSizeChanged()
                    end
                end)
            end
            if WorldMapFrame.OnCanvasScaleChanged then
                hooksecurefunc(WorldMapFrame, "OnCanvasScaleChanged", function()
                    if provider and provider.OnCanvasScaleChanged then
                        provider:OnCanvasScaleChanged()
                    end
                end)
            end
            if WorldMapFrame.OnCanvasPanChanged then
                hooksecurefunc(WorldMapFrame, "OnCanvasPanChanged", function()
                    if provider and provider.OnCanvasPanChanged then
                        provider:OnCanvasPanChanged()
                    end
                end)
            end
        end
        WorldMapFrame:HookScript("OnShow", function()
            HideMarkerMapButtons()
            QueueMarkerRestore()
            if provider and provider.OnShow then
                provider:OnShow()
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(0, HideMarkerMapButtons)
                C_Timer.After(0.2, HideMarkerMapButtons)
                C_Timer.After(0.2, function()
                    if WM.RefreshMapIcons then
                        WM.RefreshMapIcons()
                    end
                end)
            end
        end)
        WorldMapFrame:HookScript("OnHide", function()
            if provider and provider.OnHide then
                provider:OnHide()
            end
        end)
    end
    if WorldMapFrame:IsShown() and provider.OnShow then
        provider:OnShow()
    end
    EnsureWorldMapButton()
    if WM.EnsureSearchButton then
        WM.EnsureSearchButton()
    end
    WM.provider = provider
    if not WM._coordWatch then
        WM._coordWatch = CreateFrame("Frame", nil, WorldMapFrame)
        WM._coordWatch:SetScript("OnUpdate", function(_, elapsed)
            local map = _G.WorldMapFrame
            if not (map and map:IsShown() and provider and provider.host) then
                return
            end
            local dt = elapsed or 0
            WM._cursorAcc = (WM._cursorAcc or 0) + dt
            if WM._cursorAcc >= 0.033 then
                WM._cursorAcc = 0
                if not WM.held and not WM.viewMoving then
                    UpdateWorldCoords(map, true)
                end
            end
            WM._coordAcc = (WM._coordAcc or 0) + dt
            if WM._coordAcc < 0.1 then
                return
            end
            WM._coordAcc = 0
            if not WM.held and not WM.viewMoving then
                SetCoordCVars(true)
                local canvas = map.GetCanvas and map:GetCanvas()
                local container = map.GetCanvasContainer and map:GetCanvasContainer()
                if canvas and container then
                    local left = Safe.Number(canvas.GetLeft and canvas:GetLeft())
                    local top = Safe.Number(canvas.GetTop and canvas:GetTop())
                    local scale = Safe.Number(container.GetCanvasScale and container:GetCanvasScale(), 0) or 0
                    local sx = Safe.Number(container.GetHorizontalScroll and container:GetHorizontalScroll(), 0) or 0
                    local sy = Safe.Number(container.GetVerticalScroll and container:GetVerticalScroll(), 0) or 0
                    local moved = provider._watchLeft ~= left or provider._watchTop ~= top
                        or provider._watchScale ~= scale or provider._watchSX ~= sx or provider._watchSY ~= sy
                    provider._watchLeft, provider._watchTop = left, top
                    provider._watchScale, provider._watchSX, provider._watchSY = scale, sx, sy
                    if moved then
                        provider:Draw()
                    else
                        UpdateViewportSea(provider, Safe.Width(canvas, 1002), Safe.Height(canvas, 668))
                    end
                end
            end
        end)
    end
    if not WM._fogEvents then
        WM._fogEvents = CreateFrame("Frame")
        WM._fogEvents:RegisterEvent("MAP_EXPLORATION_UPDATED")
        WM._fogEvents:SetScript("OnEvent", function()
            if WM.ClearFogCache then
                WM.ClearFogCache()
            end
            if WM.ClearExploreCache then
                WM.ClearExploreCache()
            end
            if provider and provider.Draw then
                provider:Draw()
            end
        end)
    end
end

PreloadOcean()

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("PLAYER_ENTERING_WORLD")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" or name == "Blizzard_WorldMap" then
        PreloadOcean()
        Attach()
        if provider and event ~= "PLAYER_ENTERING_WORLD" then
            self:UnregisterEvent("ADDON_LOADED")
            self:UnregisterEvent("PLAYER_LOGIN")
        end
    end
end)
