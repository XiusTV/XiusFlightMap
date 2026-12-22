--[[
    Xius Maps — World Map Search Overlay
    Quick search for zones, cities, dungeons/raids, flight masters, boats/zeppelins,
    active quests, and cached town services. Zero BackdropTemplate usage.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_max = math.max
local math_min = math.min
local math_sin = math.sin
local table_sort = table.sort

local CreateFrame = CreateFrame
local WorldMapFrame = WorldMapFrame
local GetTime = GetTime

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local MAX_RESULTS = 16
local PANEL_W = 330
local ROW_H = 22
local PING_DURATION = 6.0

local ZONE_IDS = {
    1429, 1426, 1420, 1436, 1432, 1421, 1433, 1431, 1437, 1424, 1416, 1417, 1434,
    1418, 1435, 1425, 1427, 1419, 1428, 1422, 1423, 1430, 1453, 1455, 1458,
    1411, 1412, 1438, 1439, 1413, 1442, 1440, 1441, 1443, 1445, 1444, 1446, 1447,
    1448, 1449, 1452, 1451, 1450, 1454, 1456, 1457,
}

local searchBtn
local panel
local editBox
local rows = {}
local results = {}
local pingFrame
local pingUntil = 0
local pingTarget = nil

local pingDriver = CreateFrame("Frame")
pingDriver:Hide()

local function AddBorder(f, r, g, b, a)
    local top = f:CreateTexture(nil, "BORDER")
    top:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    top:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    top:SetHeight(1)
    top:SetColorTexture(r, g, b, a)
    local bot = f:CreateTexture(nil, "BORDER")
    bot:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    bot:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    bot:SetHeight(1)
    bot:SetColorTexture(r, g, b, a)
    local left = f:CreateTexture(nil, "BORDER")
    left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    left:SetWidth(1)
    left:SetColorTexture(r, g, b, a)
    local right = f:CreateTexture(nil, "BORDER")
    right:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    right:SetWidth(1)
    right:SetColorTexture(r, g, b, a)
end

local function HidePing()
    pingTarget = nil
    pingUntil = 0
    if pingFrame then
        pingFrame:Hide()
    end
    pingDriver:Hide()
end

local function ShowPing(targetMapID, worldU, worldV)
    if not (WorldMapFrame and WorldMapFrame.GetCanvas) then
        return
    end
    local canvas = WorldMapFrame:GetCanvas()
    if not canvas then
        return
    end
    if not pingFrame then
        pingFrame = CreateFrame("Frame", nil, canvas)
        pingFrame:SetSize(28, 28)
        local tex = pingFrame:CreateTexture(nil, "OVERLAY", nil, 7)
        tex:SetAllPoints(pingFrame)
        tex:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
        tex:SetBlendMode("ADD")
        tex:SetVertexColor(1.0, 0.85, 0.20, 1.0)
        pingFrame.tex = tex
    elseif pingFrame:GetParent() ~= canvas then
        pingFrame:SetParent(canvas)
    end
    pingFrame:SetFrameLevel(canvas:GetFrameLevel() + 40)
    pingTarget = { mapID = targetMapID, worldU = worldU, worldV = worldV }
    pingUntil = GetTime() + PING_DURATION
    pingFrame:Show()
    pingDriver:Show()
end

pingDriver:SetScript("OnUpdate", function()
    if not pingTarget or not pingFrame or not WorldMapFrame or not WorldMapFrame:IsShown() then
        HidePing()
        return
    end
    if not pingTarget.worldU or not pingTarget.worldV then
        HidePing()
        return
    end
    local now = GetTime()
    if now >= pingUntil then
        HidePing()
        return
    end
    if not WorldMapFrame then
        HidePing()
        return
    end
    local host = Safe.Number(WorldMapFrame:GetMapID())
    local canvas = WorldMapFrame:GetCanvas()
    if not (host and canvas) then
        HidePing()
        return
    end
    local u, v = Geometry.Convert(Geometry.WorldMapID(), host, pingTarget.worldU, pingTarget.worldV)
    if not (u and v) then
        pingFrame:Hide()
        return
    end
    local cw = Safe.Width(canvas, 1002)
    local ch = Safe.Height(canvas, 668)
    local container = WorldMapFrame.GetCanvasContainer and WorldMapFrame:GetCanvasContainer()
    local scale = Safe.Number(container and container.GetCanvasScale and container:GetCanvasScale(), 1) or 1
    local invScale = math_max(0.04, math_min(3.0, 1 / math_max(0.1, scale)))
    local pulse = 1.0 + 0.35 * math_sin(now * 9.0)
    local sz = 28 * invScale * pulse
    pingFrame:SetSize(sz, sz)
    pingFrame:ClearAllPoints()
    pingFrame:SetPoint("CENTER", canvas, "TOPLEFT", u * cw, -v * ch)
    pingFrame:SetAlpha(math_max(0.2, math_min(1.0, (pingUntil - now) / 1.5)))
    pingFrame:Show()
end)

local function CollectMatches(query)
    local out = {}
    local q = query:lower()
    if #q < 2 then
        return out
    end
    local function push(kind, label, sub, rank, data)
        if #out < 60 then
            out[#out + 1] = { kind = kind, label = label, sub = sub, rank = rank, data = data }
        end
    end

    -- Zones & Cities
    if C_Map and C_Map.GetMapInfo then
        for _, zID in ipairs(ZONE_IDS) do
            local ok, info = pcall(C_Map.GetMapInfo, zID)
            local name = ok and type(info) == "table" and not Safe.IsSecret(info) and Safe.String(info.name)
            if name then
                local pos = name:lower():find(q, 1, true)
                if pos then
                    push("zone", name, "Zone", pos == 1 and 1 or 3, { mapID = zID })
                end
            end
        end
    end
    if ("zephras isle"):find(q, 1, true) then
        push("world", "Zephras Isle", "Island", 1, { mapID = Geometry.WorldMapID(), u = 0.365, v = 0.628 })
    end

    -- Dungeons & Raids
    if type(ns.DungeonData) == "table" then
        for id, meta in pairs(ns.DungeonData) do
            local name = meta and Safe.String(meta.name)
            if name then
                local pos = name:lower():find(q, 1, true)
                if pos then
                    local ent = ns.DungeonEntrances and ns.DungeonEntrances[id]
                    local tag = (ent and ent.raid) and "Raid" or "Dungeon"
                    push("dungeon", name, tag, pos == 1 and 1 or 2, { id = id })
                end
            end
        end
    end

    -- Flight Masters
    if ns.FlightPaths and type(ns.FlightPaths.nodes) == "table" then
        local seen = {}
        for _, node in pairs(ns.FlightPaths.nodes) do
            local name = Safe.String(node[1])
            if name and not seen[name] then
                local pos = name:lower():find(q, 1, true)
                if pos then
                    seen[name] = true
                    local contMap = (node[2] == 0) and 1415 or 1414
                    local wu, wv = Geometry.WorldCoordsToHost(node[2], node[3], node[4], Geometry.WorldMapID())
                    push("flight", name, "Flight Master", pos == 1 and 2 or 4, { mapID = contMap, u = wu, v = wv })
                end
            end
        end
    end

    -- Boats & Zeppelins
    if ns.Transit and ns.Transit.GetHubs then
        for _, hub in pairs(ns.Transit.GetHubs()) do
            if hub.kind == "ship" or hub.kind == "zeppelin" then
                local name = Safe.String(hub.name)
                if name then
                    local pos = name:lower():find(q, 1, true)
                    if pos then
                        local wu, wv
                        if hub.worldU and hub.worldV then
                            wu, wv = hub.worldU, hub.worldV
                        else
                            wu, wv = Geometry.WorldCoordsToHost(hub.m, -hub.v, -hub.u, Geometry.WorldMapID())
                        end
                        local sub = (hub.kind == "zeppelin") and "Zeppelin / Airship" or "Boat Dock"
                        push("transit", name, sub, pos == 1 and 2 or 4, { mapID = Geometry.WorldMapID(), u = wu, v = wv })
                    end
                end
            end
        end
    end

    -- Active Quests
    if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
        local okN, num = pcall(C_QuestLog.GetNumQuestLogEntries)
        num = okN and Safe.Number(num, 0) or 0
        for i = 1, num do
            local okI, info = pcall(C_QuestLog.GetInfo, i)
            if okI and type(info) == "table" and not Safe.IsSecret(info) and not info.isHeader then
                local title = Safe.String(info.title)
                if title then
                    local pos = title:lower():find(q, 1, true)
                    if pos then
                        local qID = Safe.Number(info.questID)
                        local zID = nil
                        if qID and C_QuestLog.GetNextWaypoint then
                            local okW, wm = pcall(C_QuestLog.GetNextWaypoint, qID)
                            zID = okW and Safe.Number(wm) or nil
                        end
                        push("quest", title, "Active Quest", pos == 1 and 2 or 4, { mapID = zID })
                    end
                end
            end
        end
    end

    -- Cached Town Services (Innkeepers, Bankers, Repair)
    local towns = WM.GetTownServices and WM.GetTownServices()
    if type(towns) == "table" then
        local function consider(s, fallbackMap)
            if type(s) ~= "table" then
                return
            end
            local label = s.name or s.label
            if not label then
                return
            end
            local pos = label:lower():find(q, 1, true) or (s.label and s.label:lower():find(q, 1, true))
            if not pos then
                return
            end
            local mapID = s.mapID or fallbackMap
            local wu, wv = Geometry.Convert(mapID, Geometry.WorldMapID(), s.x, s.y)
            push("town", label, s.label or "Service", 5, { mapID = mapID, u = wu, v = wv })
        end
        if towns[1] and towns[1].mapID then
            for i = 1, #towns do
                consider(towns[i])
                if #out >= 60 then
                    break
                end
            end
        else
            for zID, list in pairs(towns) do
                if type(list) == "table" then
                    for i = 1, #list do
                        consider(list[i], zID)
                        if #out >= 60 then
                            break
                        end
                    end
                end
                if #out >= 60 then
                    break
                end
            end
        end
    end

    table_sort(out, function(a, b)
        if a.rank ~= b.rank then
            return a.rank < b.rank
        end
        return a.label < b.label
    end)
    return out
end

local function OnResultClick(item)
    if panel then
        panel:Hide()
    end
    if not item then
        return
    end
    if item.kind == "dungeon" then
        if ns.Dungeon and ns.Dungeon.Open then
            ns.Dungeon.Open(item.data.id)
        end
        return
    end
    local target = item.data.mapID or Geometry.WorldMapID()
    if WorldMapFrame and WorldMapFrame.SetMapID and target and securecallfunction and not (InCombatLockdown and InCombatLockdown()) then
        securecallfunction(WorldMapFrame.SetMapID, WorldMapFrame, target)
    end
    if item.data.u and item.data.v then
        ShowPing(target, item.data.u, item.data.v)
    elseif target ~= Geometry.WorldMapID() then
        local l, r, t, b = Geometry.GetWorldRect(target)
        if l and r and t and b then
            ShowPing(target, (l + r) * 0.5, (t + b) * 0.5)
        end
    end
end

local function RefreshResults()
    for i = 1, #rows do
        rows[i]:Hide()
    end
    if not editBox then
        return
    end
    local raw = Safe.String(editBox:GetText(), "") or ""
    results = CollectMatches(raw)
    local shown = math_min(MAX_RESULTS, #results)
    for i = 1, shown do
        local item = results[i]
        local row = rows[i]
        if not row then
            row = CreateFrame("Button", nil, panel)
            row:SetHeight(ROW_H)
            row:RegisterForClicks("LeftButtonUp")
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            hl:SetColorTexture(1.0, 0.82, 0.25, 0.22)
            local lbl = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetPoint("LEFT", row, "LEFT", 8, 0)
            lbl:SetPoint("RIGHT", row, "RIGHT", -96, 0)
            lbl:SetJustifyH("LEFT")
            row.lbl = lbl
            local sub = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            sub:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            sub:SetJustifyH("RIGHT")
            sub:SetTextColor(0.85, 0.72, 0.42, 0.9)
            row.sub = sub
            row:SetScript("OnClick", function(self)
                OnResultClick(self._item)
            end)
            rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", panel, "TOPLEFT", 2, -32 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -2, -32 - (i - 1) * ROW_H)
        row._item = item
        row.lbl:SetText(item.label)
        row.sub:SetText(item.sub)
        row:Show()
    end
    local h = (shown > 0) and (36 + shown * ROW_H) or 34
    panel:SetHeight(h)
end

local function EnsurePanel()
    if panel or not WorldMapFrame then
        return panel
    end
    local f = CreateFrame("Frame", "XiusMapsWorldSearchPanel", WorldMapFrame)
    f:SetSize(PANEL_W, 34)
    f:SetPoint("TOP", WorldMapFrame, "TOP", 0, -52)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetScript("OnMouseDown", function(self, btn)
        if btn == "RightButton" then
            self:Hide()
        end
    end)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(f)
    bg:SetColorTexture(0.06, 0.05, 0.04, 0.95)
    AddBorder(f, 0.72, 0.56, 0.28, 0.90)

    local eb = CreateFrame("EditBox", "XiusMapsWorldSearchBox", f, "InputBoxTemplate")
    eb:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -6)
    eb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -6)
    eb:SetHeight(20)
    eb:SetAutoFocus(false)
    eb:SetScript("OnTextChanged", RefreshResults)
    eb:SetScript("OnEscapePressed", function()
        f:Hide()
    end)
    eb:SetScript("OnEnterPressed", function()
        if results[1] then
            OnResultClick(results[1])
        end
    end)
    editBox = eb

    WorldMapFrame:HookScript("OnHide", function()
        if panel then
            panel:Hide()
        end
        HidePing()
    end)
    f:Hide()
    panel = f
    return f
end

function WM.ToggleSearch()
    if WorldMapFrame and not WorldMapFrame:IsShown() then
        if _G.ToggleWorldMap then
            pcall(_G.ToggleWorldMap)
        else
            WorldMapFrame:Show()
        end
    end
    local f = EnsurePanel()
    if not f then
        return
    end
    if f:IsShown() then
        f:Hide()
        return
    end
    f:Show()
    editBox:SetText("")
    editBox:SetFocus()
    RefreshResults()
end

function WM.EnsureSearchButton()
    if searchBtn or not WorldMapFrame then
        return
    end
    local parent = WorldMapFrame.BorderFrame or WorldMapFrame
    local anchor = _G.XiusMapsWorldHeaderBtn
    local btn = CreateFrame("Button", "XiusMapsWorldSearchBtn", parent, "UIPanelButtonTemplate")
    btn:SetSize(58, 20)
    btn:SetText("Search")
    if anchor then
        btn:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
    else
        btn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -170, -3)
    end
    btn:SetFrameLevel(parent:GetFrameLevel() + 15)
    btn:SetScript("OnClick", function()
        WM.ToggleSearch()
    end)
    searchBtn = btn
end
