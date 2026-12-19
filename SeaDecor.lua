--[[
    Xius Flight Map — Original parchment sea decorations
    Islands, islets, rocks, wave marks, ships, and a whirl drawn for this map.
    Placed in open water so continent land stays clear.
]]

local _, ns = ...

local ipairs = ipairs
local math_max = math.max

local Tiles = ns.TileEngine
local SeaDecor = {}
ns.SeaDecor = SeaDecor

local SEA = "Interface\\AddOns\\XiusFlightMap\\Textures\\Sea\\"

-- Normalized canvas positions. Azeroth uses the unified 1500x1000 canvas.
-- Outland and city maps use the client's own full parchment art, so these
-- decorations stay off there.
local AZEROTH = {
    { tex = "whirl", x = 0.505, y = 0.500, w = 78, h = 78 },
    { tex = "compass", x = 0.455, y = 0.860, w = 42, h = 42 },
    { tex = "island_a", x = 0.492, y = 0.318, w = 54, h = 40 },
    { tex = "island_b", x = 0.518, y = 0.690, w = 46, h = 34 },
    { tex = "island_c", x = 0.478, y = 0.455, w = 36, h = 44 },
    { tex = "islet", x = 0.468, y = 0.575, w = 28, h = 20 },
    { tex = "islet", x = 0.536, y = 0.392, w = 24, h = 18 },
    { tex = "rocks", x = 0.548, y = 0.248, w = 22, h = 16 },
    { tex = "rocks", x = 0.442, y = 0.735, w = 20, h = 15 },
    { tex = "island_b", x = 0.055, y = 0.620, w = 40, h = 30 },
    { tex = "islet", x = 0.972, y = 0.410, w = 26, h = 20 },
    { tex = "island_a", x = 0.250, y = 0.955, w = 48, h = 36 },
    { tex = "island_c", x = 0.760, y = 0.948, w = 34, h = 42 },
    { tex = "islet", x = 0.180, y = 0.045, w = 26, h = 18 },
    { tex = "rocks", x = 0.820, y = 0.040, w = 22, h = 16 },
    { tex = "ship", x = 0.430, y = 0.355, w = 36, h = 24 },
    { tex = "ship", x = 0.575, y = 0.640, w = 34, h = 22 },
    { tex = "serpent", x = 0.085, y = 0.280, w = 52, h = 26 },
    { tex = "waves", x = 0.500, y = 0.220, w = 48, h = 24 },
    { tex = "waves", x = 0.490, y = 0.780, w = 48, h = 24 },
    { tex = "waves", x = 0.400, y = 0.500, w = 42, h = 20 },
    { tex = "waves", x = 0.610, y = 0.470, w = 42, h = 20 },
    { tex = "waves", x = 0.120, y = 0.480, w = 40, h = 20 },
    { tex = "waves", x = 0.900, y = 0.560, w = 40, h = 20 },
}

local state = {
    layer = nil,
    pins = {},
}

local function DecorOn()
    local db = ns.db
    return not db or db.showSeaDecor ~= false
end

function SeaDecor.Init(viewport)
    if state.layer or not viewport then
        return
    end
    local canvas = Tiles.GetCanvas()
    local layer = CreateFrame("Frame", nil, canvas or viewport)
    layer:SetAllPoints(canvas or viewport)
    layer:SetFrameLevel((canvas or viewport):GetFrameLevel() + 3)
    layer:EnableMouse(false)
    state.layer = layer
end

function SeaDecor.Clear()
    for i = 1, #state.pins do
        state.pins[i]:Hide()
    end
end

local function Pin(index)
    local tex = state.pins[index]
    if tex then
        return tex
    end
    tex = state.layer:CreateTexture(nil, "ARTWORK", nil, 2)
    state.pins[index] = tex
    return tex
end

function SeaDecor.Refresh()
    if not state.layer then
        return
    end
    SeaDecor.Clear()
    if not DecorOn() then
        state.layer:Hide()
        return
    end
    local canvas = Tiles.GetCanvas()
    if not canvas then
        return
    end
    if state.layer:GetParent() ~= canvas then
        state.layer:SetParent(canvas)
        state.layer:ClearAllPoints()
        state.layer:SetAllPoints(canvas)
    end
    local bw, bh = Tiles.GetDimensions()
    local display = Tiles.GetDisplayMapID()
    local list = AZEROTH
    local painted = display == 947 or display == 1414 or display == 1415
    if not painted then
        -- Native Outland, city, and zone art already covers the whole map.
        state.layer:Hide()
        return
    end
    -- Painted ocean already carries ships and a whirl. Parchment gets the full set.
    -- Extra islands still draw on the painted sea.
    local parchment = Tiles.GetSeaStyle and Tiles.GetSeaStyle() == "parchment"
    state.layer:Show()
    local shown = 0
    for _, item in ipairs(list) do
        local skip = false
        if painted and not parchment then
            if item.tex == "whirl" or item.tex == "compass" or item.tex == "ship" or item.tex == "serpent" or item.tex == "waves" then
                skip = true
            end
        end
        if item.w <= 0 then
            skip = true
        end
        if not skip then
            shown = shown + 1
            local tex = Pin(shown)
            local w = item.w
            local h = item.h
            tex:SetTexture(SEA .. item.tex .. ".tga", "CLAMP", "CLAMP", "LINEAR")
            tex:SetSize(math_max(8, w), math_max(8, h))
            tex:ClearAllPoints()
            tex:SetPoint("CENTER", state.layer, "TOPLEFT", item.x * bw, -item.y * bh)
            tex:SetVertexColor(1, 1, 1, parchment and 1 or 0.92)
            tex:Show()
        end
    end
end
