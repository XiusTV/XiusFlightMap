--[[
    Xius Flight Map — Straight-line guidance
    A simple rotating arrow and a small default-style distance popup.
    Not a road network, and not a recorder.
]]

local _, ns = ...

local pcall = pcall
local math_floor = math.floor
local math_sqrt = math.sqrt
local math_atan2 = math.atan2 or math.atan
local string_format = string.format
local CreateFrame = CreateFrame
local UIParent = UIParent

local Safe = ns.Safe
local Theme = ns.Theme
local GPS = {}
ns.GPS = GPS

local ARROW_TEX = "Interface\\AddOns\\XiusFlightMap\\Textures\\Icons\\guide_arrow.tga"

local state = {
    waypoint = nil,
    arrow = nil,
    popup = nil,
    ticker = nil,
}

local function DB()
    return ns.db or ns.InitDB()
end

local function WorldOf(mapID, x, y)
    if not (mapID and x and y and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then
        return nil
    end
    local ok, continent, pos = pcall(C_Map.GetWorldPosFromMapPos, mapID, CreateVector2D(x, y))
    continent = ok and Safe.Number(continent) or nil
    if not (continent and pos and not Safe.IsSecret(pos) and pos.GetXY) then
        return nil
    end
    local okXY, wx, wy = pcall(pos.GetXY, pos)
    wx = okXY and Safe.Number(wx) or nil
    wy = okXY and Safe.Number(wy) or nil
    if not (wx and wy) then
        return nil
    end
    return continent, wx, wy
end

local function PlayerWorld()
    if type(UnitPosition) == "function" then
        local ok, py, px, _, inst = pcall(UnitPosition, "player")
        py = ok and Safe.Number(py) or nil
        px = ok and Safe.Number(px) or nil
        inst = ok and Safe.Number(inst) or nil
        if px and py then
            return inst, px, py
        end
    end
    if C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition then
        local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = okM and Safe.Number(mapID) or nil
        if mapID then
            local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
            if okP and pos and pos.GetXY then
                local okXY, x, y = pcall(pos.GetXY, pos)
                x = okXY and Safe.Number(x) or nil
                y = okXY and Safe.Number(y) or nil
                if x and y then
                    return WorldOf(mapID, x, y)
                end
            end
        end
    end
    return nil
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

local function EnsureArrow()
    if state.arrow then
        return state.arrow
    end
    local f = CreateFrame("Button", "XiusFlightMapArrow", UIParent)
    f:SetSize(56, 72)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:RegisterForClicks("RightButtonUp")
    RestorePoint(f, "gpsArrowPos", 0, 140)
    local tex = f:CreateTexture(nil, "ARTWORK")
    tex:SetSize(48, 48)
    tex:SetPoint("TOP", f, "TOP", 0, 0)
    tex:SetTexture(ARROW_TEX)
    f.tex = tex
    local dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    dist:SetPoint("TOP", tex, "BOTTOM", 0, -1)
    dist:SetTextColor(1, 0.92, 0.55)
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
    end)
    f:SetScript("OnClick", function(_, button)
        if button == "RightButton" then
            GPS.Clear()
        end
    end)
    f:Hide()
    state.arrow = f
    return f
end

local function SkinPopup(f)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetTexture("Interface\\Tooltips\\UI-Tooltip-Background")
    if bg.SetVertexColor then
        bg:SetVertexColor(0.05, 0.05, 0.06, 0.92)
    end
    f.bg = bg
    local edge = f:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT", -2, 2)
    edge:SetPoint("BOTTOMRIGHT", 2, -2)
    edge:SetTexture("Interface\\Tooltips\\UI-Tooltip-Border")
    if edge.SetVertexColor then
        edge:SetVertexColor(0.6, 0.6, 0.62, 0.9)
    end
end

local function EnsurePopup()
    if state.popup then
        return state.popup
    end
    local f = CreateFrame("Frame", "XiusFlightMapGPSPopup", UIParent)
    f:SetSize(148, 32)
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    RestorePoint(f, "gpsPopupPos", 0, 92)
    SkinPopup(f)
    local dist = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    dist:SetPoint("TOP", f, "TOP", 0, -3)
    dist:SetTextColor(1, 0.82, 0.2)
    f.dist = dist
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    title:SetPoint("BOTTOM", f, "BOTTOM", 0, 3)
    title:SetWidth(140)
    if title.SetWordWrap then
        title:SetWordWrap(false)
    end
    f.title = title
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
    f:Hide()
    state.popup = f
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

function GPS.GetWaypoint()
    return state.waypoint
end

function GPS.Clear()
    state.waypoint = nil
    local db = DB()
    db.gpsWaypoint = nil
    HideGuidance()
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() and ns.Overlays then
        ns.Overlays.Refresh()
    end
end

function GPS.SetWaypoint(mapID, x, y, title)
    mapID = Safe.Number(mapID)
    x = Safe.Number(x)
    y = Safe.Number(y)
    if not (mapID and x and y) then
        return false
    end
    local continent, wx, wy = WorldOf(mapID, x, y)
    state.waypoint = {
        mapID = mapID,
        x = x,
        y = y,
        title = title or "Destination",
        continent = continent,
        wx = wx,
        wy = wy,
    }
    DB().gpsWaypoint = {
        mapID = mapID,
        x = x,
        y = y,
        title = state.waypoint.title,
    }
    GPS.Start()
    GPS.Update()
    if ns.Overlays then
        ns.Overlays.Refresh()
    end
    return true
end

function GPS.Update()
    local db = DB()
    local wp = state.waypoint
    if not wp or db.gpsEnabled == false then
        HideGuidance()
        return
    end
    local inst, px, py = PlayerWorld()
    local yards, rot
    if wp.wx and px and (not wp.continent or not inst or wp.continent == inst) then
        local dx = wp.wx - px
        local dy = wp.wy - py
        yards = math_sqrt(dx * dx + dy * dy)
        local facing = 0
        if type(GetPlayerFacing) == "function" then
            local okF, f = pcall(GetPlayerFacing)
            facing = okF and Safe.Number(f, 0) or 0
        end
        -- World X grows north, Y grows west on UnitPosition. Facing 0 is north.
        local angle = math_atan2(-dx, dy)
        rot = angle - facing
    end
    if yards and db.gpsAutoClear ~= false then
        local arrive = Safe.Number(db.gpsArriveYards, 12) or 12
        if yards <= arrive then
            ns.Print("Arrived: " .. (wp.title or "destination"))
            GPS.Clear()
            return
        end
    end
    local scale = Safe.Number(db.gpsArrowScale, 1) or 1
    if db.gpsArrow ~= false then
        local arrow = EnsureArrow()
        arrow:SetScale(scale)
        arrow:Show()
        if rot and arrow.tex.SetRotation then
            arrow.tex:SetRotation(rot)
        end
        if yards then
            arrow.dist:SetText(string_format("%d yd", math_floor(yards + 0.5)))
            arrow.tex:SetVertexColor(1, 1, 1, 1)
        else
            arrow.dist:SetText("…")
            arrow.tex:SetVertexColor(0.7, 0.7, 0.7, 1)
        end
    elseif state.arrow then
        state.arrow:Hide()
    end
    if db.gpsPopup ~= false then
        local popup = EnsurePopup()
        local popupScale = Safe.Number(db.gpsPopupScale, 1) or 1
        popup:SetScale(popupScale)
        popup:Show()
        if yards then
            popup.dist:SetText(string_format("%d yd", math_floor(yards + 0.5)))
        else
            popup.dist:SetText("—")
        end
        popup.title:SetText(wp.title or "Destination")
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
    if type(saved) == "table" and saved.mapID and saved.x and saved.y then
        GPS.SetWaypoint(saved.mapID, saved.x, saved.y, saved.title)
    end
end

function GPS.ResetArrow()
    local db = DB()
    db.gpsArrowPos = nil
    db.gpsPopupPos = nil
    if state.arrow then
        RestorePoint(state.arrow, "gpsArrowPos", 0, 140)
    end
    if state.popup then
        RestorePoint(state.popup, "gpsPopupPos", 0, 92)
    end
end
