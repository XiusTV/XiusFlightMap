--[[
    Xius Flight Map — Optional Quest Marker Layer
    Projects quest turn-ins (?), objectives, and available (!) quests onto
    the flight map as individual markers (no numbered area-cluster badges).
]]

local addonName, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local tostring = tostring
local math_min = math.min
local math_max = math.max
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

local ICON_COMPLETE = "Interface\\GossipFrame\\ActiveQuestIcon"
local ICON_OBJECTIVE = "Interface\\WorldMap\\WorldMapPartyIcon"

local zoneNameCache = {}

local state = {
    viewport = nil,
    pinLayer = nil,
    items = {},
    pool = {},
    activePins = {},
    sourceTag = "none",
}

local function GetZoneName(uiMapID)
    if not uiMapID then
        return ""
    end
    if zoneNameCache[uiMapID] ~= nil then
        return zoneNameCache[uiMapID]
    end
    local name = ""
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, uiMapID)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            name = Safe.String(info.name, "") or ""
        end
    end
    zoneNameCache[uiMapID] = name
    return name
end

local function BuildLogMapState()
    local core = _G.XiusCore or _G.XiusUI
    if type(core) == "table" and type(core.UseService) == "function" then
        local qc = core:UseService("QuestCache")
        if qc and type(qc.Get) == "function" then
            local snap = qc:Get()
            if type(snap) == "table" and type(snap.byID) == "table" then
                return snap.byID
            end
        end
    end
    local infoByID = {}
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local okN, count = pcall(C_QuestLog.GetNumQuestLogEntries)
        count = okN and Safe.Number(count, 0) or 0
        for idx = 1, count do
            local okI, info = pcall(C_QuestLog.GetInfo, idx)
            if okI and type(info) == "table" and not Safe.IsSecret(info) and not Safe.Flag(info.isHeader) then
                local qid = Safe.Number(info.questID)
                if qid then
                    local isComp = false
                    if C_QuestLog.IsComplete then
                        local okC, cVal = pcall(C_QuestLog.IsComplete, qid)
                        if okC and Safe.Flag(cVal) then
                            isComp = true
                        end
                    end
                    infoByID[qid] = {
                        title = Safe.String(info.title, "Quest #" .. qid) or ("Quest #" .. qid),
                        level = Safe.Number(info.level),
                        isComplete = isComp,
                    }
                end
            end
        end
    end
    return infoByID
end

local function ScanFromNativeLog()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetQuestsOnMap and C_Map and C_Map.GetMapChildrenInfo) then
        state.sourceTag = "none"
        return out
    end
    local logInfo = BuildLogMapState()
    local roots = (Tiles.GetDisplayMapID() == 947) and { 1414, 1415 } or { ns.State.continentID or 1414 }
    for _, rootID in ipairs(roots) do
        local okC, children = pcall(C_Map.GetMapChildrenInfo, rootID)
        if okC and not Safe.IsSecret(children) and type(children) == "table" then
            for _, child in ipairs(children) do
                if type(child) == "table" and not Safe.IsSecret(child) then
                    local zoneID = Safe.Number(child.mapID)
                    if zoneID then
                        local okQ, pois = pcall(C_QuestLog.GetQuestsOnMap, zoneID)
                        if okQ and not Safe.IsSecret(pois) and type(pois) == "table" then
                            local zoneName = Safe.String(child.name, "") or GetZoneName(zoneID)
                            for _, poi in ipairs(pois) do
                                if type(poi) == "table" and not Safe.IsSecret(poi) then
                                    local qid = Safe.Number(poi.questID, 0) or 0
                                    local px = Safe.Number(poi.x)
                                    local py = Safe.Number(poi.y)
                                    if px and py then
                                        local okZ, cx, cy = pcall(Tiles.ZonePosToCanvas, zoneID, px, py)
                                        if not okZ then
                                            cx, cy = nil, nil
                                        end
                                        if cx and cy then
                                            local rec = logInfo[qid]
                                            local isComp = rec and rec.isComplete or false
                                            out[#out + 1] = {
                                                questID = qid,
                                                title = rec and rec.title or ("Quest #" .. qid),
                                                level = rec and rec.level or nil,
                                                summary = isComp and "Ready to turn in" or "Quest Objective",
                                                zone = zoneName,
                                                kind = isComp and "complete" or "incomplete",
                                                prio = isComp and 3 or 2,
                                                icon = isComp and ICON_COMPLETE or ICON_OBJECTIVE,
                                                mapID = zoneID,
                                                x = px,
                                                y = py,
                                                cx = cx,
                                                cy = cy,
                                            }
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

    state.sourceTag = "native"
    return out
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
        if item.questID == questID and item.mapID and item.x and item.y and ns.GPS then
            ns.GPS.SetWaypoint(item.mapID, item.x, item.y, item.title)
            return
        end
    end
end

function Quests.Scan()
    local items = ScanFromNativeLog()
    table_sort(items, function(a, b)
        return a.prio < b.prio
    end)
    state.items = items
    return items
end

function Quests.GetItems()
    return state.items
end

function Quests.GetSourceTag()
    return state.sourceTag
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
    local qSz = Data.ScaleOverlayIcon(12)
    btn:SetSize(qSz, qSz)
    btn:EnableMouse(true)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetSize(qSz, qSz)
    btn.icon = icon

    btn:SetScript("OnEnter", OnQuestPinEnter)
    btn:SetScript("OnLeave", OnQuestPinLeave)
    return btn
end

function Quests.Init(viewport)
    if state.pinLayer then
        return
    end
    state.viewport = viewport
    local pinLayer = CreateFrame("Frame", nil, viewport)
    pinLayer:SetAllPoints(viewport)
    -- Below flight pins (+25) and transit hubs (+23) so taxi clicks stay reliable.
    pinLayer:SetFrameLevel(viewport:GetFrameLevel() + 16)
    pinLayer:EnableMouse(false)
    state.pinLayer = pinLayer
end

function Quests.Clear()
    for i = #state.activePins, 1, -1 do
        local btn = state.activePins[i]
        btn:Hide()
        btn.item = nil
        state.pool[#state.pool + 1] = btn
        state.activePins[i] = nil
    end
end

function Quests.Refresh(cam, vw, vh)
    if not (state.pinLayer and cam) then
        return
    end
    Quests.Clear()

    local db = ns.db
    if db and db.showQuests == false then
        return
    end

    local zoomMult = cam.scale / math_max(0.01, cam.minZoom)
    -- Compact quest markers; never larger than flight points.
    -- Keep quest bangs smaller than flight boots so names stay readable.
    local S = Data.OVERLAY_ICON_SCALE or 1.2
    local iconSz = math_max(Data.ScaleOverlayIcon(8), math_min(Data.ScaleOverlayIcon(11), math_floor(8.0 * S + zoomMult * 0.55 * S)))

    for _, item in ipairs(state.items) do
        if Tiles.IsOnActiveContinent(item.cx, item.cy) then
            local vx = cam.panX + item.cx * cam.scale
            local vy = cam.panY + item.cy * cam.scale
            if vx >= -20 and vx <= (vw + 20) and vy >= -20 and vy <= (vh + 20) then
                local btn = AcquireQuestPin(state.pinLayer)
                btn.item = item
                btn:Show()
                btn:SetScale(1)
                btn:SetSize(iconSz, iconSz)
                btn.icon:SetSize(iconSz, iconSz)
                btn.icon:SetTexture(item.icon or ICON_OBJECTIVE)
                btn:ClearAllPoints()
                btn:SetPoint("CENTER", state.pinLayer, "TOPLEFT", vx, -vy)
                btn:SetFrameLevel(state.pinLayer:GetFrameLevel() + item.prio)
                state.activePins[#state.activePins + 1] = btn
            end
        end
    end
end
