--[[
    Xius Flight Map — Azeroth Boat, Zeppelin & Deeprun Tram Transit Layer
    Projects crisp docks, zeppelin towers, and tram stations onto Azeroth
    with open-sea Catmull-Rom dashed transit splines and tooltips.
]]

local addonName, ns = ...

local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_min = math.min
local math_max = math.max
local math_floor = math.floor
local math_sqrt = math.sqrt
local table_remove = table.remove

local Data = ns.Data
local Theme = ns.Theme
local Tiles = ns.TileEngine
local Transit = {}
ns.Transit = Transit

local TRAM_MASK = "Interface\\CHARACTERFRAME\\TempPortraitAlphaMask"
local TRAM_ICON = "Interface\\Icons\\Spell_Nature_AstralRecall"

local HUBS = {
    menethil = { id = "menethil", name = "Menethil Harbor (Wetlands)", short = "Menethil", kind = "ship", faction = "Alliance", m = 0, u = 580.4, v = 3807.3 },
    auberdine = { id = "auberdine", name = "Auberdine (Darkshore)", short = "Auberdine", kind = "ship", faction = "Alliance", m = 1, u = -791.4, v = -6500.3 },
    ruttheran = { id = "ruttheran", name = "Rut'theran Village (Teldrassil)", short = "Rut'theran", kind = "ship", faction = "Alliance", m = 1, u = -1023.7, v = -8532.0 },
    theramore = { id = "theramore", name = "Theramore Isle (Dustwallow Marsh)", short = "Theramore", kind = "ship", faction = "Alliance", m = 1, u = 4740.6, v = 4016.4 },
    bootybay = { id = "bootybay", name = "Booty Bay (Stranglethorn Vale)", short = "Booty Bay", kind = "ship", faction = "Neutral", m = 0, u = -582.9, v = 14277.7 },
    ratchet = { id = "ratchet", name = "Ratchet (The Barrens)", short = "Ratchet", kind = "ship", faction = "Neutral", m = 1, u = 3841.6, v = 1005.6 },
    orgrimmar = { id = "orgrimmar", name = "Orgrimmar (Durotar)", short = "Orgrimmar", kind = "zeppelin", faction = "Horde", m = 1, u = 4644.6, v = -1339.5 },
    undercity = { id = "undercity", name = "Undercity / Brill (Tirisfal Glades)", short = "Undercity / Brill", kind = "zeppelin", faction = "Horde", m = 0, u = -264.1, v = -2062.5 },
    gromgol = { id = "gromgol", name = "Grom'gol Base Camp (Stranglethorn Vale)", short = "Grom'gol", kind = "zeppelin", faction = "Horde", m = 0, u = -221.7, v = 12435.4 },
    stormwind_tram = { id = "stormwind_tram", name = "Stormwind City", short = "Stormwind Tram", kind = "tram", faction = "Alliance", m = 0, u = -760.0, v = 8650.0 },
    ironforge_tram = { id = "ironforge_tram", name = "Ironforge", short = "Ironforge Tram", kind = "tram", faction = "Alliance", m = 0, u = 1180.0, v = 4920.0 },
}

-- Normalized Azeroth [0..1, 0..1] open-ocean and sky corridor waypoints
-- keep ships off continents/islands and zeppelins around the Maelstrom.
local ROUTES = {
    { a = "menethil", b = "auberdine", kind = "ship", faction = "Alliance", wp = { { 0.64, 0.44 }, { 0.52, 0.25 }, { 0.36, 0.13 }, { 0.22, 0.18 } } },
    { a = "menethil", b = "theramore", kind = "ship", faction = "Alliance", wp = { { 0.64, 0.46 }, { 0.58, 0.55 }, { 0.48, 0.63 }, { 0.38, 0.63 } } },
    { a = "ruttheran", b = "auberdine", kind = "ship", faction = "Alliance", wp = { { 0.165, 0.244 } } },
    { a = "bootybay", b = "ratchet", kind = "ship", faction = "Neutral", wp = { { 0.59, 0.78 }, { 0.47, 0.70 }, { 0.37, 0.55 } } },
    { a = "orgrimmar", b = "undercity", kind = "zeppelin", faction = "Horde", wp = { { 0.35, 0.41 }, { 0.45, 0.29 }, { 0.61, 0.25 } } },
    { a = "orgrimmar", b = "gromgol", kind = "zeppelin", faction = "Horde", wp = { { 0.35, 0.48 }, { 0.47, 0.66 }, { 0.62, 0.74 } } },
    { a = "undercity", b = "gromgol", kind = "zeppelin", faction = "Horde", wp = { { 0.62, 0.36 }, { 0.58, 0.54 }, { 0.61, 0.70 } } },
    { a = "stormwind_tram", b = "ironforge_tram", kind = "tram", faction = "Alliance", wp = { { 0.68, 0.55 } } },
}

local COLORS = {
    ship = { 0.36, 0.86, 1.00 },
    zeppelin = { 1.00, 0.64, 0.22 },
    tram = { 0.62, 0.80, 1.00 },
}

local FACTION_COLORS = {
    Alliance = { 0.38, 0.72, 1.00 },
    Horde = { 1.00, 0.36, 0.32 },
    Neutral = { 1.00, 0.86, 0.36 },
}

local state = {
    viewport = nil,
    routeLayer = nil,
    pinLayer = nil,
    pins = {},
    linePool = {},
    activeLines = {},
    posScratch = {},
    ctrlScratch = {},
    sampleScratch = {},
    hoveredHub = nil,
    lastCam = nil,
    lastVW = 860,
    lastVH = 560,
}

local function AcquireLine(parent)
    local line = table_remove(state.linePool)
    if not line then
        if not parent.CreateLine then
            return nil
        end
        line = parent:CreateLine(nil, "ARTWORK")
    end
    return line
end

local function HideLines()
    for i = #state.activeLines, 1, -1 do
        local line = state.activeLines[i]
        line:Hide()
        state.linePool[#state.linePool + 1] = line
        state.activeLines[i] = nil
    end
end

local function RoutePrefix(kind)
    if kind == "zeppelin" then
        return "Zeppelin to "
    elseif kind == "tram" then
        return "Deeprun Tram to "
    end
    return "Boat to "
end

local function SetPt(buf, idx, x, y)
    local pt = buf[idx]
    if not pt then
        pt = {}
        buf[idx] = pt
    end
    pt.x, pt.y = x, y
end

local function BuildSplineSamples(ctrl, nCtrl, samplesPerSeg)
    local out = state.sampleScratch
    local nOut = 0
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
            nOut = nOut + 1
            SetPt(out, nOut, x, y)
        end
    end
    nOut = nOut + 1
    SetPt(out, nOut, ctrl[nCtrl].x, ctrl[nCtrl].y)
    return out, nOut
end

local function DrawDashedSpline(parent, ctrl, nCtrl, r, g, b, alpha, coreW, vw, vh)
    local samples, nSamp = BuildSplineSamples(ctrl, nCtrl, 10)
    if nSamp < 2 then
        return
    end
    local dashLen = 7.0
    local gapLen = 6.0
    local cycle = dashLen + gapLen
    local outlineW = coreW + 1.4
    local outlineA = math_min(1, alpha * 0.85)

    local acc = 0
    for i = 1, nSamp - 1 do
        local ax, ay = samples[i].x, samples[i].y
        local bx, by = samples[i + 1].x, samples[i + 1].y
        local dx, dy = bx - ax, by - ay
        local segLen = math_sqrt(dx * dx + dy * dy)
        if segLen >= 0.5 then
            local pos = 0
            while pos < segLen do
                local phase = acc % cycle
                local take = segLen - pos
                if phase < dashLen then
                    local rem = dashLen - phase
                    if take > rem then
                        take = rem
                    end
                    local t0 = pos / segLen
                    local t1 = (pos + take) / segLen
                    local x0, y0 = ax + dx * t0, ay + dy * t0
                    local x1, y1 = ax + dx * t1, ay + dy * t1
                    if math_max(x0, x1) >= -16 and math_min(x0, x1) <= (vw + 16)
                        and math_max(y0, y1) >= -16 and math_min(y0, y1) <= (vh + 16) then
                        local bg = AcquireLine(parent)
                        if bg then
                            bg:SetDrawLayer("ARTWORK", 0)
                            bg:SetThickness(outlineW)
                            bg:SetColorTexture(0.03, 0.04, 0.06, outlineA)
                            bg:SetStartPoint("TOPLEFT", parent, x0, -y0)
                            bg:SetEndPoint("TOPLEFT", parent, x1, -y1)
                            bg:Show()
                            state.activeLines[#state.activeLines + 1] = bg
                        end
                        local fg = AcquireLine(parent)
                        if fg then
                            fg:SetDrawLayer("ARTWORK", 1)
                            fg:SetThickness(coreW)
                            fg:SetColorTexture(r, g, b, alpha)
                            fg:SetStartPoint("TOPLEFT", parent, x0, -y0)
                            fg:SetEndPoint("TOPLEFT", parent, x1, -y1)
                            fg:Show()
                            state.activeLines[#state.activeLines + 1] = fg
                        end
                    end
                else
                    local rem = cycle - phase
                    if take > rem then
                        take = rem
                    end
                end
                pos = pos + take
                acc = acc + take
            end
        end
    end
end

local function OnHubEnter(self)
    local hub = self.hub
    if not hub then
        return
    end
    state.hoveredHub = hub.id
    if state.lastCam then
        Transit.Refresh(state.lastCam, state.lastVW, state.lastVH)
    end

    local pal = Theme.GetPalette()
    local fc = FACTION_COLORS[hub.faction] or pal.ink
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 6, 0)
    GameTooltip:SetText(hub.name, pal.gold[1], pal.gold[2], pal.gold[3])
    GameTooltip:AddLine(hub.faction .. " Transit", fc[1], fc[2], fc[3])

    for _, rt in ipairs(ROUTES) do
        local destID = (rt.a == hub.id) and rt.b or ((rt.b == hub.id) and rt.a or nil)
        local dest = destID and HUBS[destID]
        if dest then
            local dc = COLORS[rt.kind] or pal.ink
            GameTooltip:AddLine(RoutePrefix(rt.kind) .. dest.name, dc[1], dc[2], dc[3])
        end
    end
    GameTooltip:Show()
end

local function OnHubLeave(self)
    if state.hoveredHub == (self.hub and self.hub.id) then
        state.hoveredHub = nil
        if state.lastCam then
            Transit.Refresh(state.lastCam, state.lastVW, state.lastVH)
        end
    end
    if GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function SnapTexture(tex)
    if tex.SetSnapToPixelGrid then
        pcall(tex.SetSnapToPixelGrid, tex, true)
    end
    if tex.SetTexelSnappingBias then
        pcall(tex.SetTexelSnappingBias, tex, 0)
    end
end

local function BuildHubButton(parent, hub)
    local btn = CreateFrame("Button", nil, parent)
    local hubSz = 24
    btn:SetSize(hubSz, hubSz)
    btn:EnableMouse(true)
    btn.hub = hub

    local lit = btn:CreateTexture(nil, "BACKGROUND", nil, 0)
    lit:SetPoint("CENTER", btn, "CENTER", 0, 0)
    lit:SetSize(hubSz + 10, hubSz + 10)
    btn.lit = lit

    local icon = btn:CreateTexture(nil, "ARTWORK", nil, 0)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetSize(hubSz, hubSz)
    SnapTexture(icon)
    if hub.kind == "zeppelin" then
        icon:SetTexture(Data.ICON_ROOT .. "zeppelin.blp", "CLAMP", "CLAMP", "TRILINEAR")
        lit:SetTexture(Data.ICON_ROOT .. "zeppelin_lit.blp", "CLAMP", "CLAMP", "TRILINEAR")
    elseif hub.kind == "tram" then
        icon:SetTexture(TRAM_ICON)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        if btn.CreateMaskTexture and icon.AddMaskTexture then
            local mask = btn:CreateMaskTexture()
            mask:SetAllPoints(icon)
            mask:SetTexture(TRAM_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            icon:AddMaskTexture(mask)
        end
        lit:SetTexture(Data.ICON_ROOT .. "ship_lit.blp", "CLAMP", "CLAMP", "TRILINEAR")
    else
        icon:SetTexture(Data.ICON_ROOT .. "ship.blp", "CLAMP", "CLAMP", "TRILINEAR")
        lit:SetTexture(Data.ICON_ROOT .. "ship_lit.blp", "CLAMP", "CLAMP", "TRILINEAR")
    end
    btn.icon = icon

    btn:SetScript("OnEnter", OnHubEnter)
    btn:SetScript("OnLeave", OnHubLeave)
    btn:Hide()
    return btn
end

function Transit.Init(viewport)
    if state.pinLayer then
        return
    end
    state.viewport = viewport

    local routeLayer = CreateFrame("Frame", nil, viewport)
    routeLayer:SetAllPoints(viewport)
    routeLayer:SetFrameLevel(viewport:GetFrameLevel() + 18)
    routeLayer:EnableMouse(false)
    state.routeLayer = routeLayer

    local pinLayer = CreateFrame("Frame", nil, viewport)
    pinLayer:SetAllPoints(viewport)
    pinLayer:SetFrameLevel(viewport:GetFrameLevel() + 23)
    pinLayer:EnableMouse(false)
    state.pinLayer = pinLayer

    for id, hub in pairs(HUBS) do
        state.pins[id] = BuildHubButton(pinLayer, hub)
    end
end

function Transit.GetRoutes()
    return ROUTES
end

function Transit.GetHubs()
    return HUBS
end

function Transit.Clear()
    state.hoveredHub = nil
    HideLines()
    for _, btn in pairs(state.pins) do
        btn:Hide()
    end
end

function Transit.Refresh(cam, vw, vh)
    if not (state.pinLayer and state.routeLayer and cam) then
        return
    end
    state.lastCam = cam
    state.lastVW = vw
    state.lastVH = vh

    local db = ns.db
    local contBase = ns.State.continentID and Data.CONTINENTS[ns.State.continentID]
    if (db and db.showTransit == false) or (contBase and contBase.notOnAzeroth) then
        Transit.Clear()
        return
    end

    HideLines()

    local zoomMult = cam.scale / math_max(0.01, cam.minZoom)
    local iconSz = math_floor(math_min(30, math_max(24, 22 + zoomMult * 2.4)) + 0.5)
    local bw, bh = Tiles.GetDimensions()

    local pos = state.posScratch
    for _, pt in pairs(pos) do
        pt.active = false
    end
    for id, hub in pairs(HUBS) do
        local btn = state.pins[id]
        local cx, cy = Tiles.WorldToCanvas(hub.m, hub.u, hub.v)
        if cx and cy and not Tiles.IsOnActiveContinent(cx, cy) then
            cx, cy = nil, nil
        end
        if cx and cy and btn then
            local vx = math_floor(cam.panX + cx * cam.scale + 0.5)
            local vy = math_floor(cam.panY + cy * cam.scale + 0.5)
            local pt = pos[id]
            if not pt then
                pt = {}
                pos[id] = pt
            end
            pt.x, pt.y, pt.active = vx, vy, true

            if vx < -32 or vx > (vw + 32) or vy < -32 or vy > (vh + 32) then
                btn:Hide()
            else
                local isHover = (state.hoveredHub == id)
                local sz = isHover and (iconSz + 4) or iconSz
                btn:Show()
                btn:SetScale(1)
                btn:SetSize(sz, sz)
                btn.icon:SetSize(sz, sz)
                btn.lit:SetSize(sz + 10, sz + 10)
                btn.lit:SetAlpha(isHover and 0.95 or 0.35)
                btn.lit:Show()
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", state.pinLayer, "TOPLEFT", vx, -vy)
                btn:SetFrameLevel(state.pinLayer:GetFrameLevel() + (isHover and 12 or 4))
                if hub.kind == "tram" then
                    btn.icon:SetVertexColor(0.88, 0.94, 1.0, 1)
                else
                    btn.icon:SetVertexColor(1, 1, 1, 1)
                end
            end
        elseif btn then
            btn:Hide()
        end
    end

    local ctrl = state.ctrlScratch
    for _, rt in ipairs(ROUTES) do
        local pa, pb = pos[rt.a], pos[rt.b]
        if pa and pb and pa.active and pb.active then
            local lit = (state.hoveredHub == rt.a or state.hoveredHub == rt.b)
            local col = COLORS[rt.kind] or { 0.7, 0.9, 1.0 }
            local alpha = lit and 1.0 or (state.hoveredHub and 0.15 or 0.72)
            local coreW = lit and 2.4 or 1.6

            local nCtrl = 1
            SetPt(ctrl, nCtrl, pa.x, pa.y)
            if rt.wp and bw > 0 and bh > 0 then
                for i = 1, #rt.wp do
                    local wp = rt.wp[i]
                    nCtrl = nCtrl + 1
                    SetPt(ctrl, nCtrl, cam.panX + (wp[1] * bw) * cam.scale, cam.panY + (wp[2] * bh) * cam.scale)
                end
            end
            nCtrl = nCtrl + 1
            SetPt(ctrl, nCtrl, pb.x, pb.y)
            DrawDashedSpline(state.routeLayer, ctrl, nCtrl, col[1], col[2], col[3], alpha, coreW, vw, vh)
        end
    end
end
