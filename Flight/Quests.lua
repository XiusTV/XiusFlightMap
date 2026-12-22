--[[
    Xius Maps — Flight — Quest Marker Layer
    Draws the same quest map icons the world map is showing, projected onto
    the flight map. This file does not build its own quest markers.
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_floor = math.floor
local table_sort = table.sort
local table_remove = table.remove
local string_format = string.format

local Safe = ns.Safe
local Data = ns.Data
local Theme = ns.Theme
local Tiles = ns.TileEngine
local Quests = {}
ns.Quests = Quests

local state = {
    viewport = nil,
    pinLayer = nil,
    items = {},
    pool = {},
    activePins = {},
    sourceTag = "none",
    scannedMap = nil,
    nextScan = 0,
    dirty = true,
}

local function GetZoneName(uiMapID)
    if not uiMapID then
        return ""
    end
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            return Safe.String(info.name, "") or ""
        end
    end
    return ""
end

local function ReadObjectives(questID)
    local out = {}
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, questID)
        if ok and type(list) == "table" and not Safe.IsSecret(list) then
            for _, obj in ipairs(list) do
                if type(obj) == "table" and not Safe.IsSecret(obj) then
                    local text = Safe.String(obj.text)
                    if text and text ~= "" then
                        out[#out + 1] = text
                    end
                end
            end
        end
    end
    return out
end

function Quests.GetLog()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return out
    end
    local okN, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    count = okN and Safe.Number(count, 0) or 0
    local zone = ""
    for idx = 1, count do
        local okI, info = pcall(C_QuestLog.GetInfo, idx)
        if okI and type(info) == "table" and not Safe.IsSecret(info) then
            if Safe.Flag(info.isHeader) then
                zone = Safe.String(info.title, "") or ""
            else
                local qid = Safe.Number(info.questID)
                if qid then
                    local complete = false
                    if C_QuestLog.IsComplete then
                        local okC, cVal = pcall(C_QuestLog.IsComplete, qid)
                        complete = okC and Safe.Flag(cVal)
                    end
                    out[#out + 1] = {
                        questID = qid,
                        title = Safe.String(info.title, "Quest") or "Quest",
                        level = Safe.Number(info.level),
                        zone = zone,
                        complete = complete,
                        objectives = ReadObjectives(qid),
                    }
                end
            end
        end
    end
    return out
end

function Quests.FocusQuest(questID)
    questID = Safe.Number(questID)
    if not questID then
        return
    end
    for _, item in ipairs(state.items) do
        if item.questID == questID and item.mapID and item.x and item.y then
            if ns.WorldMap and ns.WorldMap.FocusMapPoint then
                ns.WorldMap.FocusMapPoint(item.mapID, item.x, item.y)
            end
            return
        end
    end
end

local function QuestWaypoint(questID)
    questID = Safe.Number(questID)
    if not questID then
        return nil
    end
    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, mapID, x, y = pcall(C_QuestLog.GetNextWaypoint, questID)
        mapID = ok and Safe.Number(mapID) or nil
        x = ok and Safe.Number(x) or nil
        y = ok and Safe.Number(y) or nil
        if mapID and x and y then
            if x > 1 or y > 1 then
                x, y = x / 100, y / 100
            end
            return mapID, x, y
        end
    end
    if type(QuestPOIGetIconInfo) == "function" then
        local ok, x, y = pcall(QuestPOIGetIconInfo, questID)
        x = ok and Safe.Number(x) or nil
        y = ok and Safe.Number(y) or nil
        if x and y then
            if x > 1 or y > 1 then
                x, y = x / 100, y / 100
            end
            local mapID = nil
            if C_QuestLog and C_QuestLog.GetQuestUiMapID then
                local okMap, questMap = pcall(C_QuestLog.GetQuestUiMapID, questID)
                mapID = okMap and Safe.Number(questMap) or nil
            end
            if mapID then
                return mapID, x, y
            end
        end
    end
    return nil
end

local function FrameOf(value)
    if type(value) == "table" then
        return value
    end
    if type(value) == "string" then
        local frame = _G[value]
        if type(frame) == "table" then
            return frame
        end
    end
    return nil
end

local function TextureOf(tex)
    if not tex or not tex.GetTexture then
        return nil
    end
    local ok, path = pcall(tex.GetTexture, tex)
    if not ok or path == nil or Safe.IsSecret(path) then
        return nil
    end
    if type(path) == "string" or type(path) == "number" then
        return path
    end
    return nil
end

local function VertexOf(tex)
    if not tex or not tex.GetVertexColor then
        return 1, 1, 1, 1
    end
    local ok, r, g, b, a = pcall(tex.GetVertexColor, tex)
    if not ok then
        return 1, 1, 1, 1
    end
    return Safe.Number(r, 1) or 1, Safe.Number(g, 1) or 1, Safe.Number(b, 1) or 1, Safe.Number(a, 1) or 1
end

local function TexCoordOf(tex)
    if not tex or not tex.GetTexCoord then
        return nil
    end
    local ok, ulx, uly, llx, lly, urx, ury, lrx, lry = pcall(tex.GetTexCoord, tex)
    if not ok then
        return nil
    end
    ulx, uly = Safe.Number(ulx), Safe.Number(uly)
    llx, lly = Safe.Number(llx), Safe.Number(lly)
    urx, ury = Safe.Number(urx), Safe.Number(ury)
    lrx, lry = Safe.Number(lrx), Safe.Number(lry)
    if not (ulx and uly and llx and lly and urx and ury and lrx and lry) then
        return nil
    end
    return { ulx, uly, llx, lly, urx, ury, lrx, lry }
end

local function ShownTexture(tex)
    if not tex then
        return false
    end
    if tex.IsShown then
        local ok, shown = pcall(tex.IsShown, tex)
        if ok and not shown then
            return false
        end
    end
    return TextureOf(tex) ~= nil
end

local function FrameHidden(frame)
    if frame.miniMapIcon then
        return true
    end
    if frame.hidden then
        return true
    end
    if (not frame.isManualIcon) and type(frame.ShouldBeHidden) == "function" then
        local ok, hidden = pcall(frame.ShouldBeHidden, frame)
        if ok and hidden then
            return true
        end
    end
    return false
end

local function TitleOf(frame, data)
    local title = Safe.String(data.Name)
    if (not title or title == "") and type(data.QuestData) == "table" then
        title = Safe.String(data.QuestData.name)
    end
    if not title or title == "" then
        title = frame.isManualIcon and "Map note" or "Quest"
    end
    return title
end

local function SummaryOf(data)
    local kind = Safe.String(data.Type, "") or ""
    if kind == "complete" then
        return "Ready to turn in"
    end
    if kind == "available" then
        return "Available quest"
    end
    if type(data.ObjectiveData) == "table" then
        local text = Safe.String(data.ObjectiveData.Description) or Safe.String(data.ObjectiveData.Text)
        if text and text ~= "" then
            return text
        end
    end
    if kind == "monster" or kind == "object" or kind == "item" or kind == "event" then
        return "Quest objective"
    end
    if kind == "manual" or data.id then
        return "Map note"
    end
    return kind
end

local function LevelOf(data)
    if type(data.QuestData) == "table" then
        return Safe.Number(data.QuestData.level) or Safe.Number(data.QuestData.questLevel)
    end
    return Safe.Number(data.level)
end

local function AddFrame(frame, seen, out)
    if type(frame) ~= "table" or type(frame.data) ~= "table" or FrameHidden(frame) then
        return
    end
    local mapID = Safe.Number(frame.UiMapID)
    local qx = Safe.Number(frame.x)
    local qy = Safe.Number(frame.y)
    if not (mapID and qx and qy) then
        return
    end
    -- Map positions are stored as 0-100.
    local x = qx / 100
    local y = qy / 100
    if x < -0.05 or x > 1.05 or y < -0.05 or y > 1.05 then
        return
    end
    local tex = TextureOf(frame.texture)
    if not tex then
        return
    end
    local frameName = frame
    if type(frame.GetName) == "function" then
        local okName, name = pcall(frame.GetName, frame)
        if okName and type(name) == "string" then
            frameName = name
        end
    end
    local key = tostring(frameName) .. ":" .. mapID
    if seen[key] then
        return
    end
    local ok, cx, cy = pcall(Tiles.ZonePosToCanvas, mapID, x, y)
    if not ok or not (cx and cy) then
        return
    end
    if Tiles.IsOnActiveContinent and not Tiles.IsOnActiveContinent(cx, cy) then
        return
    end
    seen[key] = true
    local data = frame.data
    local kind = Safe.String(data.Type, frame.isManualIcon and "manual" or "") or ""
    local overlay, overlayCoord
    local overlayR, overlayG, overlayB, overlayA = 1, 1, 1, 1
    if ShownTexture(frame.overlayTexture) then
        overlay = TextureOf(frame.overlayTexture)
        overlayCoord = TexCoordOf(frame.overlayTexture)
        overlayR, overlayG, overlayB, overlayA = VertexOf(frame.overlayTexture)
    end
    local r, g, b, a = VertexOf(frame.texture)
    local questID = Safe.Number(data.Id) or Safe.Number(data.id)
    out[#out + 1] = {
        questID = questID,
        title = TitleOf(frame, data),
        level = LevelOf(data),
        summary = SummaryOf(data),
        zone = GetZoneName(mapID),
        kind = kind,
        prio = (kind == "complete") and 3 or ((kind == "available") and 1 or 2),
        icon = tex,
        texCoord = TexCoordOf(frame.texture),
        r = r, g = g, b = b, a = a,
        overlay = overlay,
        overlayCoord = overlayCoord,
        overlayR = overlayR, overlayG = overlayG, overlayB = overlayB, overlayA = overlayA,
        mapID = mapID,
        x = x,
        y = y,
        cx = cx,
        cy = cy,
    }
end

local function CollectMarkers()
    local out = {}
    local log = Quests.GetLog()
    for i = 1, #log do
        local rec = log[i]
        local mapID, x, y = QuestWaypoint(rec.questID)
        if mapID and x and y then
            local ok, cx, cy = pcall(Tiles.ZonePosToCanvas, mapID, x, y)
            if ok and cx and cy and (not Tiles.IsOnActiveContinent or Tiles.IsOnActiveContinent(cx, cy)) then
                local complete = rec.complete and true or false
                out[#out + 1] = {
                    questID = rec.questID,
                    title = rec.title or "Quest",
                    level = rec.level,
                    summary = complete and "Ready to turn in" or ((rec.objectives and rec.objectives[1]) or "Quest objective"),
                    zone = rec.zone ~= "" and rec.zone or GetZoneName(mapID),
                    kind = complete and "complete" or "objective",
                    prio = complete and 3 or 2,
                    icon = complete and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon",
                    r = 1, g = 1, b = 1, a = 1,
                    mapID = mapID,
                    x = x,
                    y = y,
                    cx = cx,
                    cy = cy,
                }
            end
        end
    end
    table_sort(out, function(a, b)
        if a.prio ~= b.prio then
            return a.prio < b.prio
        end
        return (a.title or "") < (b.title or "")
    end)
    state.sourceTag = #out > 0 and "xius" or "none"
    return out
end

function Quests.Scan()
    state.items = CollectMarkers()
    state.scannedMap = Tiles.GetDisplayMapID and Tiles.GetDisplayMapID() or nil
    state.dirty = false
    local now = (GetTime and GetTime()) or 0
    state.nextScan = now + 0.6
    return state.items
end

function Quests.GetItems()
    return state.items
end

function Quests.GetSourceTag()
    return state.sourceTag
end

local function ApplyTexCoord(tex, coord)
    if coord then
        tex:SetTexCoord(coord[1], coord[2], coord[3], coord[4], coord[5], coord[6], coord[7], coord[8])
    else
        tex:SetTexCoord(0, 1, 0, 1)
    end
end

local function OnQuestPinEnter(self)
    local item = self.item
    if not item then
        return
    end
    local pal = Theme.GetPalette()
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT", 6, 0)

    local head = item.level and string_format("[%d] %s", item.level, item.title) or item.title
    GameTooltip:SetText(head, pal.gold[1], pal.gold[2], pal.gold[3])
    if item.summary and item.summary ~= "" then
        local col = (item.prio == 3) and pal.ok or pal.ink
        GameTooltip:AddLine(item.summary, col[1], col[2], col[3], true)
    end
    if item.zone and item.zone ~= "" then
        GameTooltip:AddLine(item.zone, pal.dim[1], pal.dim[2], pal.dim[3])
    end
    GameTooltip:AddLine("Right-click to navigate.", pal.dim[1], pal.dim[2], pal.dim[3])
    GameTooltip:Show()
end

local function OnQuestPinLeave(self)
    if GameTooltip:IsOwned(self) then
        GameTooltip:Hide()
    end
end

local function AcquireQuestPin(parent)
    local btn = table_remove(state.pool)
    if btn then
        if btn:GetParent() ~= parent then
            btn:SetParent(parent)
        end
        return btn
    end
    btn = CreateFrame("Button", nil, parent)
    local qSz = Data.ScaleOverlayIcon(16)
    btn:SetSize(qSz, qSz)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetSize(qSz, qSz)
    btn.icon = icon

    local overlay = btn:CreateTexture(nil, "OVERLAY")
    overlay:SetPoint("CENTER", btn, "CENTER", 0, 0)
    overlay:SetSize(qSz, qSz)
    overlay:Hide()
    btn.overlay = overlay

    btn:SetScript("OnEnter", OnQuestPinEnter)
    btn:SetScript("OnLeave", OnQuestPinLeave)
    btn:SetScript("OnClick", function(self, button)
        if button ~= "RightButton" then
            return
        end
        local item = self.item
        if item and item.mapID and item.x and item.y and ns.GPS then
            ns.GPS.SetWaypoint(item.mapID, item.x, item.y, item.title)
        end
    end)
    return btn
end

function Quests.Init(viewport)
    if state.pinLayer then
        return
    end
    state.viewport = viewport
    local pinLayer = CreateFrame("Frame", nil, viewport)
    pinLayer:SetAllPoints(viewport)
    -- Below flight pins so taxi clicks stay reliable, above the map art.
    pinLayer:SetFrameLevel(viewport:GetFrameLevel() + 16)
    pinLayer:EnableMouse(false)
    state.pinLayer = pinLayer
end

function Quests.Clear()
    for i = #state.activePins, 1, -1 do
        local btn = state.activePins[i]
        btn:Hide()
        if btn.overlay then
            btn.overlay:Hide()
        end
        btn.item = nil
        state.pool[#state.pool + 1] = btn
        state.activePins[i] = nil
    end
end

local function MarkersEnabled()
    local db = ns.flightDB
    return not db or db.showQuests ~= false
end

function Quests.Refresh(cam, vw, vh)
    if not (state.pinLayer and cam) then
        return
    end
    Quests.Clear()
    if not MarkersEnabled() then
        return
    end

    local now = (GetTime and GetTime()) or 0
    local mapID = Tiles.GetDisplayMapID and Tiles.GetDisplayMapID() or nil
    if state.dirty or state.scannedMap ~= mapID or now >= (state.nextScan or 0) then
        Quests.Scan()
    end

    local base = Data.ScaleOverlayIcon(16)
    local completeSize = Data.ScaleOverlayIcon(18)
    vw = vw or 0
    vh = vh or 0
    for _, item in ipairs(state.items) do
        local vx = math_floor(cam.panX + item.cx * cam.scale + 0.5)
        local vy = math_floor(cam.panY + item.cy * cam.scale + 0.5)
        if vx >= -24 and vx <= (vw + 24) and vy >= -24 and vy <= (vh + 24) then
            local size = (item.prio == 3) and completeSize or base
            local btn = AcquireQuestPin(state.pinLayer)
            btn:SetSize(size, size)
            btn.icon:SetSize(size, size)
            btn.overlay:SetSize(size, size)
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", state.pinLayer, "TOPLEFT", vx, -vy)
            btn:SetFrameLevel(state.pinLayer:GetFrameLevel() + ((item.prio == 3) and 3 or 1))
            btn.icon:SetTexture(item.icon)
            ApplyTexCoord(btn.icon, item.texCoord)
            btn.icon:SetVertexColor(item.r or 1, item.g or 1, item.b or 1, item.a or 1)
            btn.icon:Show()
            if item.overlay then
                btn.overlay:SetTexture(item.overlay)
                ApplyTexCoord(btn.overlay, item.overlayCoord)
                btn.overlay:SetVertexColor(item.overlayR or 1, item.overlayG or 1, item.overlayB or 1, item.overlayA or 1)
                btn.overlay:Show()
            else
                btn.overlay:Hide()
            end
            btn.item = item
            btn:Show()
            state.activePins[#state.activePins + 1] = btn
        end
    end
end
