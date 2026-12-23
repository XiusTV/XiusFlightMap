--[[
    Xius Maps — World map quest pane
    Blizzard quest-log side panel with a collapse arrow, search, and
    Quests / Shops / Trainers tabs.
]]

local _, ns = ...

local ipairs = ipairs
local pcall = pcall
local type = type
local math_max = math.max
local math_min = math.min
local string_format = string.format
local string_find = string.find
local string_lower = string.lower
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local hooksecurefunc = hooksecurefunc
local securecallfunction = securecallfunction

local Safe = ns.Safe
local WM = ns.WorldMap
local Geometry = WM.Geometry

local PANEL_W = 292
-- QuestBG is 512x512. The parchment art occupies the top-left 300x336.
-- The rest of the file is empty, so a full-texture crop leaves a short, narrow page.
local PARCHMENT_LEFT = 0
local PARCHMENT_RIGHT = 300 / 512
local PARCHMENT_TOP = 0
local PARCHMENT_BOTTOM = 336 / 512
local state = {
    panel = nil,
    toggle = nil,
    scroll = nil,
    child = nil,
    rows = {},
    used = 0,
    query = "",
    tab = "quests",
}

local ApplyOpen
local LayoutTabs
local LayoutPane
local BuildBosses

local GOLD = { 1, 0.82, 0 }
local INK = { 1, 1, 1 }
local DIM = { 0.78, 0.78, 0.78 }
local MUTE = { 0.55, 0.55, 0.55 }
local OK = { 0.35, 0.85, 0.4 }

local function DB()
    local db = ns.GetDB()
    db.world = db.world or {}
    if type(db.world.paneClosed) ~= "table" then
        db.world.paneClosed = {}
    end
    return db.world
end

local function Map()
    return _G.WorldMapFrame
end

local function LogFrame()
    local map = Map()
    if map and map.QuestLog then
        return map.QuestLog
    end
    return _G.QuestMapFrame
end

local function PaneOpen()
    return DB().paneOpen ~= false
end

local function ServicesOn()
    return DB().showServices ~= false
end

local function DetailsFrame()
    local log = LogFrame()
    return log and log.DetailsFrame or nil
end

local function BlizzardDetailsShown()
    local details = DetailsFrame()
    return details and details.IsShown and details:IsShown() and true or false
end

local StopReading
local OpenQuestText
local WatchDetails
local HideBlizzardQuestDetails
local KeepPaintedQuestMap
local HookQuestClicks

local function Matches(text)
    if state.query == "" then
        return true
    end
    text = Safe.String(text, "") or ""
    return string_find(string_lower(text), state.query, 1, true) ~= nil
end

local function Skin(frame)
    if not frame.SetBackdrop then
        return
    end
    if _G.XiusCore and _G.XiusCore.GuardBackdrop then
        _G.XiusCore:GuardBackdrop(frame)
    end
    frame:SetBackdrop({
        bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true,
        tileSize = 16,
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    frame:SetBackdropColor(0.02, 0.02, 0.02, 0.92)
    frame:SetBackdropBorderColor(0.55, 0.45, 0.25, 0.9)
end

local function MakeFrame(parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local ok, frame = pcall(CreateFrame, "Frame", nil, parent, template)
    if ok and frame then
        return frame
    end
    return CreateFrame("Frame", nil, parent)
end

local function HideRows()
    for i = 1, #state.rows do
        state.rows[i]:Hide()
    end
    state.used = 0
end

local function IsQuestTracked(questID)
    if not questID then
        return false
    end
    if C_QuestLog and C_QuestLog.GetQuestWatchType then
        local ok, watchType = pcall(C_QuestLog.GetQuestWatchType, questID)
        if ok and watchType ~= nil and not Safe.IsSecret(watchType) then
            return true
        end
    end
    local index
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, logIndex = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        index = ok and Safe.Number(logIndex) or nil
    elseif GetQuestLogIndexByID then
        local ok, logIndex = pcall(GetQuestLogIndexByID, questID)
        index = ok and Safe.Number(logIndex) or nil
    end
    if index and IsQuestWatched then
        local ok, watched = pcall(IsQuestWatched, index)
        return ok and Safe.Flag(watched)
    end
    return false
end

local function SetQuestTracked(questID, tracked)
    if not questID then
        return
    end
    if tracked then
        if C_QuestLog and C_QuestLog.AddQuestWatch then
            local manual = Enum and Enum.QuestWatchType and Enum.QuestWatchType.Manual or 1
            local ok = pcall(C_QuestLog.AddQuestWatch, questID, manual)
            if not ok then
                pcall(C_QuestLog.AddQuestWatch, questID)
            end
            return
        end
        local index
        if GetQuestLogIndexByID then
            local ok, logIndex = pcall(GetQuestLogIndexByID, questID)
            index = ok and Safe.Number(logIndex) or nil
        end
        if index and AddQuestWatch then
            pcall(AddQuestWatch, index)
        end
        return
    end
    if C_QuestLog and C_QuestLog.RemoveQuestWatch then
        pcall(C_QuestLog.RemoveQuestWatch, questID)
        return
    end
    local index
    if GetQuestLogIndexByID then
        local ok, logIndex = pcall(GetQuestLogIndexByID, questID)
        index = ok and Safe.Number(logIndex) or nil
    end
    if index and RemoveQuestWatch then
        pcall(RemoveQuestWatch, index)
    end
end

local function ScrollList(delta)
    local scroll = state.scroll
    if not scroll then
        return
    end
    if scroll.UpdateScrollChildRect then
        scroll:UpdateScrollChildRect()
    end
    local sb = scroll.ScrollBar or _G["XiusMapsWorldPaneScrollScrollBar"]
    local maxScroll = Safe.Number(scroll:GetVerticalScrollRange(), 0) or 0
    if maxScroll <= 0 and state.child then
        local ch = Safe.Number(state.child:GetHeight(), 0) or 0
        local sh = Safe.Number(scroll:GetHeight(), 0) or 0
        maxScroll = math_max(0, ch - sh)
    end
    if sb and sb.SetMinMaxValues then
        sb:SetMinMaxValues(0, maxScroll)
    end
    local cur = (sb and sb.GetValue and Safe.Number(sb:GetValue())) or Safe.Number(scroll:GetVerticalScroll(), 0) or 0
    local nextScroll = cur - ((Safe.Number(delta, 0) or 0) * 42)
    if nextScroll < 0 then
        nextScroll = 0
    elseif nextScroll > maxScroll then
        nextScroll = maxScroll
    end
    if sb and sb.SetValue then
        sb:SetValue(nextScroll)
    end
    scroll:SetVerticalScroll(nextScroll)
end

local function EnableWheel(frame)
    if not (frame and frame.EnableMouseWheel) then
        return
    end
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        ScrollList(delta)
    end)
end

local function Row(index)
    local row = state.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, state.child)
    row:SetHeight(18)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    EnableWheel(row)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    local track = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    track:SetSize(18, 18)
    track:SetPoint("LEFT", 0, 0)
    track:SetHitRectInsets(0, 0, 0, 0)
    track:SetScript("OnClick", function(self)
        local questID = self.questID
        if not questID then
            return
        end
        SetQuestTracked(questID, self:GetChecked() and true or false)
        self:SetChecked(IsQuestTracked(questID))
        WM.RefreshQuestPane()
    end)
    track:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self:GetChecked() and "Stop tracking" or "Track quest")
        GameTooltip:Show()
    end)
    track:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    track:Hide()
    EnableWheel(track)
    row.track = track
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", 2, 0)
    row.icon = icon
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", 20, 0)
    text:SetPoint("RIGHT", -2, 0)
    text:SetJustifyH("LEFT")
    if text.SetWordWrap then
        text:SetWordWrap(false)
    end
    row.text = text
    row:SetScript("OnEnter", function(self)
        if not (self.service and GameTooltip) then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.service.name or "Service", 1, 0.82, 0)
        if self.service.title and self.service.title ~= "" then
            GameTooltip:AddLine(self.service.title, 1, 1, 1)
        end
        GameTooltip:AddLine("Left-click to show on the map.", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Right-click to navigate.", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    row:SetScript("OnClick", function(self, button)
        if self.toggleKey then
            local closed = DB().paneClosed
            closed[self.toggleKey] = not closed[self.toggleKey]
            WM.RefreshQuestPane()
            return
        end
        if self.service and WM.FocusService then
            WM.FocusService(self.service, button == "RightButton")
            return
        end
        if button == "RightButton" and self.mapID and self.x and self.y and ns.GPS then
            ns.GPS.SetWaypoint(self.mapID, self.x, self.y, self.title)
        end
        if self.bossIndex and ns.Dungeon and ns.Dungeon.SelectBoss then
            ns.Dungeon.SelectBoss(self.bossIndex)
            return
        end
        if self.questID and button == "LeftButton"
            and ((IsModifiedClick and IsModifiedClick("CHATLINK")) or (IsShiftKeyDown and IsShiftKeyDown())) then
            local link
            if type(_G.GetQuestLink) == "function" then
                local okL, raw = pcall(_G.GetQuestLink, self.questID)
                link = okL and Safe.String(raw) or nil
            end
            if not link and self.title and self.title ~= "" then
                link = "|cffffff00|Hquest:" .. tostring(self.questID) .. ":-1|h[" .. self.title .. "]|h|r"
            end
            local insertFn = (_G.ChatFrameUtil and _G.ChatFrameUtil.InsertLink) or _G.ChatEdit_InsertLink
            if link and type(insertFn) == "function" then
                local okI, inserted = pcall(insertFn, link)
                if okI and inserted then
                    return
                end
            end
            if self.track and self.track:IsShown() and self.track.Click then
                self.track:Click()
                return
            end
        end
        if self.questID and WM.ShowQuestOnPaintedMap then
            WM.ShowQuestOnPaintedMap(self.questID, button ~= "RightButton")
        end
    end)
    state.rows[index] = row
    return row
end

local function AddRow(y, text, color, icon, toggleKey, questID, mapID, x, yPos, title, bossIndex)
    state.used = state.used + 1
    local row = Row(state.used)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", state.child, "TOPLEFT", 4, -y)
    row:SetPoint("RIGHT", state.child, "RIGHT", -6, 0)
    row.text:SetText(text)
    row.text:SetTextColor(color[1], color[2], color[3])
    local trackable = questID and state.tab == "quests"
    if row.track then
        row.track.questID = trackable and questID or nil
        row.track:SetShown(trackable and true or false)
        if trackable then
            row.track:SetChecked(IsQuestTracked(questID))
        end
    end
    local iconLeft = trackable and 18 or 2
    local textLeft = trackable and 36 or 20
    if icon then
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", iconLeft, 0)
        row.icon:SetTexture(icon)
        row.icon:Show()
        row.text:SetPoint("LEFT", textLeft, 0)
    else
        row.icon:Hide()
        row.text:SetPoint("LEFT", trackable and 20 or 8, 0)
    end
    row.toggleKey = toggleKey
    row.questID = questID
    row.mapID = mapID
    row.x = x
    row.y = yPos
    row.title = title
    row.bossIndex = bossIndex
    row.service = nil
    row:Show()
    return 18
end

local function AddServiceRow(y, text, color, rec, indent)
    local icon = rec and ns.Services and ns.Services.TypeIcon and ns.Services.TypeIcon(rec) or nil
    local label = indent and ("  " .. text) or text
    AddRow(y, label, color, icon, nil, nil, rec and rec.mapID, rec and rec.x, rec and rec.y, rec and rec.name)
    local row = state.rows[state.used]
    if row then
        row.service = rec
    end
    return 18
end

local function GroupMode(kind)
    local db = DB()
    local mode = (kind == "trainer") and db.trainerGroup or db.shopGroup
    if mode == "type" or mode == "typezone" or mode == "zonetype" or mode == "zone" then
        return mode
    end
    return "typezone"
end

local function ServiceType(rec)
    if ns.Services and ns.Services.TypeLabel then
        return ns.Services.TypeLabel(rec)
    end
    return (rec.title and rec.title ~= "") and rec.title or "Other"
end

local function ServiceZone(rec)
    if rec.zone and rec.zone ~= "" then
        return rec.zone
    end
    return "Other"
end

local function QuestLog()
    local out = {}
    if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo) then
        return out
    end
    local okN, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    count = okN and Safe.Number(count, 0) or 0
    local zone = ""
    for i = 1, count do
        local ok, info = pcall(C_QuestLog.GetInfo, i)
        if ok and type(info) == "table" and not Safe.IsSecret(info) then
            if Safe.Flag(info.isHeader) then
                zone = Safe.String(info.title, "") or ""
            else
                local qid = Safe.Number(info.questID)
                if qid then
                    local complete = false
                    if C_QuestLog.IsComplete then
                        local okC, done = pcall(C_QuestLog.IsComplete, qid)
                        complete = okC and Safe.Flag(done)
                    end
                    local objectives = {}
                    if C_QuestLog.GetQuestObjectives then
                        local okO, list = pcall(C_QuestLog.GetQuestObjectives, qid)
                        if okO and type(list) == "table" and not Safe.IsSecret(list) then
                            for _, obj in ipairs(list) do
                                if type(obj) == "table" then
                                    local text = Safe.String(obj.text)
                                    if text and text ~= "" then
                                        objectives[#objectives + 1] = text
                                    end
                                end
                            end
                        end
                    end
                    out[#out + 1] = {
                        questID = qid,
                        title = Safe.String(info.title, "Quest") or "Quest",
                        level = Safe.Number(info.level),
                        zone = zone,
                        complete = complete,
                        objectives = objectives,
                    }
                end
            end
        end
    end
    return out
end

local function BuildQuests()
    local y = 2
    local closed = DB().paneClosed
    local last = nil
    local open = true
    local shown = 0
    for _, q in ipairs(QuestLog()) do
        local hit = Matches(q.title) or Matches(q.zone)
        if not hit then
            for _, obj in ipairs(q.objectives) do
                if Matches(obj) then
                    hit = true
                    break
                end
            end
        end
        if hit then
            local zone = q.zone ~= "" and q.zone or "Quests"
            if zone ~= last then
                last = zone
                local key = "quest:" .. zone
                open = state.query ~= "" or not closed[key]
                local icon = open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
                y = y + AddRow(y, zone, GOLD, icon, key)
            end
            if open then
                local title = q.level and string_format("[%d] %s", q.level, q.title) or q.title
                local icon = q.complete and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon"
                y = y + AddRow(y, title, q.complete and OK or GOLD, icon, nil, q.questID, nil, nil, nil, q.title)
                for _, obj in ipairs(q.objectives) do
                    y = y + AddRow(y, obj, q.complete and OK or DIM)
                end
                shown = shown + 1
            end
        end
    end
    if shown == 0 then
        y = y + AddRow(y, state.query ~= "" and "No quests match that search." or "No quests in your log.", MUTE)
    end
    return y + 6
end

local function ServiceHit(rec)
    if Matches(rec.name) or Matches(rec.zone) or Matches(rec.title) or Matches(ServiceType(rec)) then
        return true
    end
    for _, item in ipairs(rec.items or rec.spells or {}) do
        if Matches(item.name) then
            return true
        end
    end
    return false
end

local function AddServiceDetails(y, rec, indent)
    if not rec then
        return y
    end
    local label = rec.name or "Unknown"
    if rec.title and rec.title ~= "" then
        label = label .. "  -  " .. rec.title
    end
    y = y + AddServiceRow(y, label, INK, rec, indent)
    return y
end

local function BuildServices(kind)
    local y = 2
    local list = ns.Services and ns.Services.List(kind) or {}
    local closed = DB().paneClosed
    local mode = GroupMode(kind)
    local matched = {}
    for _, rec in ipairs(list) do
        if ServiceHit(rec) then
            matched[#matched + 1] = rec
        end
    end
    if #matched == 0 then
        local empty = state.query ~= "" and "No matches." or (kind == "shop" and "No shops are listed." or "No trainers are listed.")
        y = y + AddRow(y, empty, MUTE)
        return y + 6
    end

    local function header(key, text, indent)
        if closed[key] == nil then
            closed[key] = true
        end
        local open = state.query ~= "" or not closed[key]
        local icon = open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
        y = y + AddRow(y, indent and ("  " .. text) or text, GOLD, icon, key)
        return open
    end

    local function sortedKeys(map)
        local keys = {}
        for key in pairs(map) do
            keys[#keys + 1] = key
        end
        table.sort(keys)
        return keys
    end

    if mode == "zone" or mode == "type" then
        local groups = {}
        for _, rec in ipairs(matched) do
            local label = (mode == "type") and ServiceType(rec) or ServiceZone(rec)
            groups[label] = groups[label] or {}
            groups[label][#groups[label] + 1] = rec
        end
        for _, label in ipairs(sortedKeys(groups)) do
            local key = kind .. ":" .. mode .. ":" .. label
            if header(key, label .. "  (" .. #groups[label] .. ")") then
                for _, rec in ipairs(groups[label]) do
                    y = AddServiceDetails(y, rec, true)
                end
            end
        end
    else
        local outerIsType = mode == "typezone"
        local groups = {}
        for _, rec in ipairs(matched) do
            local outer = outerIsType and ServiceType(rec) or ServiceZone(rec)
            local inner = outerIsType and ServiceZone(rec) or ServiceType(rec)
            groups[outer] = groups[outer] or {}
            groups[outer][inner] = groups[outer][inner] or {}
            local bucket = groups[outer][inner]
            bucket[#bucket + 1] = rec
        end
        for _, outer in ipairs(sortedKeys(groups)) do
            local outerKey = kind .. ":" .. mode .. ":" .. outer
            local count = 0
            for _, bucket in pairs(groups[outer]) do
                count = count + #bucket
            end
            if header(outerKey, outer .. "  (" .. count .. ")") then
                for _, inner in ipairs(sortedKeys(groups[outer])) do
                    local innerKey = outerKey .. ":" .. inner
                    if header(innerKey, inner .. "  (" .. #groups[outer][inner] .. ")", true) then
                        for _, rec in ipairs(groups[outer][inner]) do
                            y = AddServiceDetails(y, rec, true)
                        end
                    end
                end
            end
        end
    end
    return y + 6
end

function WM.FocusService(rec, navigate)
    if not ServicesOn() then
        return
    end
    local mapID = type(rec) == "table" and Safe.Number(rec.mapID) or nil
    local x = type(rec) == "table" and Safe.Number(rec.x) or nil
    local y = type(rec) == "table" and Safe.Number(rec.y) or nil
    if not (mapID and mapID > 0 and x and y) then
        ns.Print("That location is not on the map.")
        return
    end
    WM.serviceMark = {
        mapID = rec.mapID,
        x = rec.x,
        y = rec.y,
        name = rec.name or "Service",
        title = rec.title or "",
        kind = rec.kind,
        typeName = ns.Services and ns.Services.TypeLabel and ns.Services.TypeLabel(rec) or (rec.title or ""),
        icon = ns.Services and ns.Services.TypeIcon and ns.Services.TypeIcon(rec) or "Interface\\Icons\\INV_Misc_Bag_10",
    }
    if navigate and ns.GPS and ns.GPS.SetWaypoint then
        ns.GPS.SetWaypoint(rec.mapID, rec.x, rec.y, rec.name)
    end
    if WM.FocusMapPoint then
        WM.FocusMapPoint(rec.mapID, rec.x, rec.y)
    elseif Map() and Map().SetMapID and securecallfunction and not (InCombatLockdown and InCombatLockdown()) then
        securecallfunction(Map().SetMapID, Map(), rec.mapID)
    end
end

local function UpdateQuestCount()
    if not state.questCount then
        return
    end
    local numQuests
    if C_QuestLog and type(C_QuestLog.GetNumQuestLogEntries) == "function" then
        local ok, _, q = pcall(C_QuestLog.GetNumQuestLogEntries)
        numQuests = ok and Safe.Number(q) or nil
    elseif type(GetNumQuestLogEntries) == "function" then
        local ok, _, q = pcall(GetNumQuestLogEntries)
        numQuests = ok and Safe.Number(q) or nil
    end
    local maxQuests
    if C_QuestLog and type(C_QuestLog.GetMaxNumQuestsCanAccept) == "function" then
        local ok, m = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
        maxQuests = ok and Safe.Number(m) or nil
    end
    if not maxQuests or maxQuests <= 0 then
        maxQuests = Safe.Number(_G.MAX_QUESTLOG_QUESTS, 20) or 20
    end
    if numQuests then
        state.questCount:SetText(numQuests .. "/" .. maxQuests)
        if numQuests >= maxQuests then
            state.questCount:SetTextColor(1.0, 0.30, 0.25)
        elseif numQuests >= maxQuests - 3 then
            state.questCount:SetTextColor(1.0, 0.78, 0.25)
        else
            state.questCount:SetTextColor(0.82, 0.80, 0.72)
        end
        state.questCount:Show()
    else
        state.questCount:Hide()
    end
end

function WM.RefreshQuestPane()
    if not state.panel then
        return
    end
    LayoutTabs()
    UpdateQuestCount()
    if not state.panel:IsShown() then
        return
    end
    HideRows()
    local height = 20
    if state.tab == "shops" then
        height = BuildServices("shop")
    elseif state.tab == "trainers" then
        height = BuildServices("trainer")
    elseif state.tab == "bosses" then
        height = BuildBosses()
    else
        height = BuildQuests()
    end
    state.child:SetHeight(math_max(40, height))
    if state.scroll then
        if state.scroll.UpdateScrollChildRect then
            state.scroll:UpdateScrollChildRect()
        end
        local sb = state.scroll.ScrollBar or _G["XiusMapsWorldPaneScrollScrollBar"]
        local maxScroll = Safe.Number(state.scroll:GetVerticalScrollRange(), 0) or 0
        if maxScroll <= 0 then
            local sh = Safe.Number(state.scroll:GetHeight(), 0) or 0
            maxScroll = math_max(0, math_max(40, height) - sh)
        end
        if sb and sb.SetMinMaxValues then
            sb:SetMinMaxValues(0, maxScroll)
            local cur = Safe.Number(sb.GetValue and sb:GetValue(), 0) or 0
            if cur > maxScroll then
                sb:SetValue(maxScroll)
            end
        end
    end
    for _, btn in ipairs(state.tabs or {}) do
        local on = btn._id == state.tab
        btn.text:SetTextColor(on and GOLD[1] or DIM[1], on and GOLD[2] or DIM[2], on and GOLD[3] or DIM[3])
        if btn.line then
            btn.line:SetShown(on)
        end
    end
end

function WM.SyncQuestPane()
    if not state.panel then
        return
    end
    ApplyOpen()
end

local function DefaultLogWanted()
    if type(GetCVarBool) == "function" then
        local ok, wanted = pcall(GetCVarBool, "questLogOpen")
        if ok then
            return wanted and true or false
        end
    end
    if type(GetCVar) == "function" then
        local ok, value = pcall(GetCVar, "questLogOpen")
        if ok then
            return value == "1" or value == 1
        end
    end
    return true
end

local function SetQuestLogCVar(on)
    if type(SetCVar) ~= "function" then
        return false
    end
    if state.savedQuestLogOpen == nil and type(GetCVar) == "function" then
        local ok, value = pcall(GetCVar, "questLogOpen")
        if ok then
            state.savedQuestLogOpen = value
        end
    end
    local ok = pcall(SetCVar, "questLogOpen", on and "1" or "0")
    return ok and true or false
end

local function SetTreeMouse(frame, enabled)
    if not frame then
        return
    end
    if frame.EnableMouse then
        pcall(frame.EnableMouse, frame, enabled and true or false)
    end
    if not frame.GetChildren then
        return
    end
    local count = select("#", frame:GetChildren())
    for i = 1, count do
        SetTreeMouse(select(i, frame:GetChildren()), enabled)
    end
end

local function RestoreDefaultLogLook()
    local log = LogFrame()
    if not (log and state.replacingLog) then
        return
    end
    log:SetAlpha(1)
    SetTreeMouse(log, true)
    state.replacingLog = false
end

-- M closes the map only when the default quest log's shown state matches questLogOpen.
-- Our pane replaces that log visually, so the frame stays shown and invisible while the pane is open.
local function SyncDefaultLog()
    local log = LogFrame()
    local map = Map()
    if not log then
        return
    end
    local mapShown = map and map:IsShown()
    local wanted = DefaultLogWanted()
    if not mapShown then
        state.readingQuest = nil
        if state.parchment then
            state.parchment:Hide()
        end
        RestoreDefaultLogLook()
    elseif wanted and state.readingQuest then
        -- Keep Blizzard's quest-detail panel hidden. Showing it swaps the
        -- painted satellite canvas for the parchment quest map.
        state.replacingLog = true
        if log.Show and not log:IsShown() and securecallfunction then
            securecallfunction(log.Show, log)
        end
        log:SetAlpha(0)
        SetTreeMouse(log, false)
        local details = DetailsFrame()
        if details and details.Hide and details:IsShown() then
            pcall(details.Hide, details)
        end
        if state.panel and not state.parchmentShown then
            state.panel:Hide()
        end
    elseif wanted then
        state.replacingLog = true
        if log.Show and not log:IsShown() and securecallfunction then
            securecallfunction(log.Show, log)
        end
        log:SetAlpha(0)
        SetTreeMouse(log, false)
    else
        RestoreDefaultLogLook()
        if log.SetShown and securecallfunction then
            securecallfunction(log.SetShown, log, false)
        end
    end
    if map and map.UpdateSpacerFrameAnchoring then
        pcall(map.UpdateSpacerFrameAnchoring, map)
    end
end

function ApplyOpen()
    local open = PaneOpen()
    if state.panel then
        state.panel:SetShown(open and not state.readingQuest)
    end
    if state.toggle then
        -- Open: arrow points right, to close the panel.
        -- Closed: arrow points left, to open the panel.
        local page = open and "NextPage" or "PrevPage"
        state.toggle:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. page .. "-Up")
        state.toggle:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. page .. "-Down")
    end
    local map = Map()
    if map and map:IsShown() then
        SetQuestLogCVar(open)
    end
    SyncDefaultLog()
    LayoutPane()
    if C_Timer and C_Timer.After then
        C_Timer.After(0, LayoutPane)
    end
    if open then
        WM.RefreshQuestPane()
    end
end

function WM.ToggleQuestPane()
    if state.readingQuest and StopReading then
        StopReading()
    end
    DB().paneOpen = not PaneOpen()
    ApplyOpen()
end

local function QuestTitle(questID)
    if C_QuestLog and C_QuestLog.GetTitleForQuestID then
        local ok, title = pcall(C_QuestLog.GetTitleForQuestID, questID)
        title = ok and Safe.String(title) or nil
        if title and title ~= "" then
            return title
        end
    end
    local index
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, logIndex = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        index = ok and Safe.Number(logIndex) or nil
    end
    if index and C_QuestLog and C_QuestLog.GetInfo then
        local ok, info = pcall(C_QuestLog.GetInfo, index)
        if ok and type(info) == "table" then
            return Safe.String(info.title, "Quest") or "Quest"
        end
    end
    return "Quest"
end

local function QuestBody(questID)
    if C_QuestLog and C_QuestLog.SetSelectedQuest then
        pcall(C_QuestLog.SetSelectedQuest, questID)
    end
    local index
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, logIndex = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        index = ok and Safe.Number(logIndex) or nil
    end
    if index and SelectQuestLogEntry then
        pcall(SelectQuestLogEntry, index)
    end
    local description, objectives = "", ""
    if GetQuestLogQuestText then
        local ok, desc, obj = pcall(GetQuestLogQuestText)
        if ok then
            description = Safe.String(desc, "") or ""
            objectives = Safe.String(obj, "") or ""
        end
    end
    return description, objectives
end

local function ObjectiveLine(obj)
    if type(obj) ~= "table" or Safe.IsSecret(obj) then
        local plain = Safe.String(obj)
        if plain and plain ~= "" then
            return plain
        end
        return nil
    end
    local text = Safe.String(obj.text)
    if not text or text == "" then
        return nil
    end
    local have = Safe.Number(obj.numFulfilled)
    local need = Safe.Number(obj.numRequired)
    if have and need and need > 0 then
        local prefix = string_format("%d/%d", have, need)
        if not string_find(text, prefix, 1, true) then
            text = prefix .. " " .. text
        end
    elseif Safe.Flag(obj.finished) and not string_find(text, "(Complete)", 1, true) then
        text = text .. " (Complete)"
    end
    return text
end

local function QuestProgress(questID)
    local lines = {}
    if C_QuestLog and C_QuestLog.GetQuestObjectives then
        local ok, list = pcall(C_QuestLog.GetQuestObjectives, questID)
        if ok and type(list) == "table" and not Safe.IsSecret(list) then
            for i = 1, #list do
                local text = ObjectiveLine(list[i])
                if text then
                    lines[#lines + 1] = text
                end
            end
        end
    end
    if #lines == 0 and GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
        local ok, count = pcall(GetNumQuestLeaderBoards)
        count = ok and Safe.Number(count, 0) or 0
        for i = 1, count do
            local okL, text, _, finished = pcall(GetQuestLogLeaderBoard, i)
            text = okL and Safe.String(text) or nil
            if text and text ~= "" then
                if Safe.Flag(finished) and not string_find(text, "(Complete)", 1, true) then
                    text = text .. " (Complete)"
                end
                lines[#lines + 1] = text
            end
        end
    end
    return lines
end

local function LayoutParchment()
    local frame = state.parchment
    local map = Map()
    local canvas
    if map and map.ScrollContainer then
        canvas = map.ScrollContainer
    elseif map and map.GetCanvasContainer then
        canvas = map:GetCanvasContainer()
    end
    if not (frame and map) then
        return
    end
    frame:ClearAllPoints()
    if canvas then
        frame:SetPoint("TOPLEFT", canvas, "TOPRIGHT", 0, 0)
        frame:SetPoint("BOTTOMLEFT", canvas, "BOTTOMRIGHT", 0, 0)
        frame:SetPoint("RIGHT", map, "RIGHT", -4, 0)
    else
        frame:SetWidth(PANEL_W)
        frame:SetPoint("TOPRIGHT", map, "TOPRIGHT", -4, -58)
        frame:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", -4, 4)
    end
    local width = frame:GetWidth() or 0
    local height = frame:GetHeight() or 0
    if (width < 40 or height < 40) and canvas and map and canvas.GetRight and map.GetRight then
        local canvasRight = canvas:GetRight()
        local mapRight = map:GetRight()
        local canvasTop = canvas:GetTop()
        local canvasBottom = canvas:GetBottom()
        if canvasRight and mapRight and mapRight > canvasRight + 40 then
            width = mapRight - canvasRight - 4
        end
        if canvasTop and canvasBottom and canvasTop > canvasBottom + 40 then
            height = canvasTop - canvasBottom
        end
    end
    if width < 40 then
        width = PANEL_W
    end
    if height < 40 then
        height = 400
    end
    if frame.fill then
        frame.fill:ClearAllPoints()
        frame.fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        frame.fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    end
    if frame.bg then
        -- QuestBG keeps its file size unless both opposite corners stay anchored.
        -- SetSize after those anchors drops the stretch and leaves a short page.
        frame.bg:ClearAllPoints()
        frame.bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
        frame.bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
        frame.bg:SetTexCoord(PARCHMENT_LEFT, PARCHMENT_RIGHT, PARCHMENT_TOP, PARCHMENT_BOTTOM)
    end
    local textWidth = math_max(80, width - 44)
    if frame.title then
        frame.title:SetWidth(textWidth)
        local titleHeight = frame.title:GetStringHeight() or 18
        frame.title:SetHeight(math_max(18, titleHeight))
    end
    if frame.child then
        frame.child:SetWidth(textWidth)
    end
    if frame.body then
        frame.body:SetWidth(math_max(60, textWidth - 8))
    end
    if frame.scroll and frame.body and frame.child then
        local bodyHeight = (frame.body:GetStringHeight() or 20) + 12
        local rewardHeight = 0
        if frame.rewardBox and frame.rewardBox:IsShown() then
            frame.rewardBox:ClearAllPoints()
            frame.rewardBox:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT", 0, -10)
            frame.rewardBox:SetWidth(math_max(60, textWidth - 8))
            rewardHeight = (frame.rewardBox._contentHeight or 0) + 16
        end
        frame.child:SetHeight(math_max(40, bodyHeight + rewardHeight))
    end
end

local function QuestLogIndexForID(questID)
    if not questID then return nil end
    if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then
        local ok, idx = pcall(C_QuestLog.GetLogIndexForQuestID, questID)
        idx = ok and Safe.Number(idx) or nil
        if idx and idx > 0 then return idx end
    end
    if GetQuestLogIndexByID then
        local ok, idx = pcall(GetQuestLogIndexByID, questID)
        idx = ok and Safe.Number(idx) or nil
        if idx and idx > 0 then return idx end
    end
    return nil
end

local function EnsureParchment()
    if state.parchment then
        return state.parchment
    end
    local map = Map()
    if not map then
        return nil
    end
    local frame = CreateFrame("Frame", "XiusMapsQuestParchment", map)
    frame:SetFrameStrata("HIGH")
    frame:SetFrameLevel((map:GetFrameLevel() or 1) + 40)
    frame:EnableMouse(true)
    local fill = frame:CreateTexture(nil, "BACKGROUND", nil, -1)
    fill:SetColorTexture(0.16, 0.11, 0.06, 1)
    fill:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    fill:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    frame.fill = fill
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\QuestFrame\\QuestBG")
    bg:SetTexCoord(PARCHMENT_LEFT, PARCHMENT_RIGHT, PARCHMENT_TOP, PARCHMENT_BOTTOM)
    bg:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    bg:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
    frame.bg = bg
    frame:SetScript("OnSizeChanged", function()
        if state.parchmentShown then
            LayoutParchment()
        end
    end)

    local back = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    back:SetSize(64, 20)
    back:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -12)
    back:SetText("Back")
    back:SetScript("OnClick", function()
        if StopReading then
            StopReading()
        end
    end)
    frame.back = back

    local title
    if _G.QuestTitleFont then
        title = frame:CreateFontString(nil, "OVERLAY", "QuestTitleFont")
    else
        title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    end
    title:SetPoint("TOPLEFT", back, "BOTTOMLEFT", 2, -8)
    title:SetJustifyH("LEFT")
    title:SetJustifyV("TOP")
    if title.SetWordWrap then
        title:SetWordWrap(true)
    end
    title:SetTextColor(0.18, 0.10, 0.02)
    frame.title = title

    local scroll = CreateFrame("ScrollFrame", nil, frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -8)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -22, 42)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local nextScroll = (self:GetVerticalScroll() or 0) - delta * 28
        local maxScroll = self:GetVerticalScrollRange() or 0
        if nextScroll < 0 then
            nextScroll = 0
        elseif nextScroll > maxScroll then
            nextScroll = maxScroll
        end
        self:SetVerticalScroll(nextScroll)
    end)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(PANEL_W - 36, 40)
    scroll:SetScrollChild(child)
    frame.scroll = scroll
    frame.child = child

    local body
    if _G.QuestFont then
        body = child:CreateFontString(nil, "OVERLAY", "QuestFont")
    else
        body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    end
    body:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -2)
    body:SetPoint("RIGHT", child, "RIGHT", -4, 0)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    if body.SetWordWrap then
        body:SetWordWrap(true)
    end
    if body.SetNonSpaceWrap then
        body:SetNonSpaceWrap(true)
    end
    body:SetTextColor(0.12, 0.08, 0.02)
    frame.body = body

    local rewardBox = CreateFrame("Frame", nil, child)
    rewardBox:SetPoint("TOPLEFT", body, "BOTTOMLEFT", 0, -10)
    rewardBox:SetWidth(PANEL_W - 44)
    rewardBox:SetHeight(1)
    rewardBox:Hide()
    rewardBox.pool = {}
    rewardBox.labels = {}
    frame.rewardBox = rewardBox

    -- Standard Blizzard quest action buttons along the bottom of the parchment.
    local abandonBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    abandonBtn:SetSize(74, 22)
    abandonBtn:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 14, 12)
    abandonBtn:SetText("Abandon")
    abandonBtn:SetScript("OnClick", function()
        local qid = frame._questID
        if not qid then return end
        local idx = QuestLogIndexForID and QuestLogIndexForID(qid)
        if idx and SelectQuestLogEntry then
            pcall(SelectQuestLogEntry, idx)
        elseif C_QuestLog and C_QuestLog.SetSelectedQuest then
            pcall(C_QuestLog.SetSelectedQuest, qid)
        end
        if C_QuestLog and C_QuestLog.SetAbandonQuest then
            pcall(C_QuestLog.SetAbandonQuest)
        elseif SetAbandonQuest then
            pcall(SetAbandonQuest)
        end
        local qName = (GetAbandonQuestName and Safe.String(GetAbandonQuestName())) or QuestTitle(qid) or "this quest"
        if StaticPopup_Show then
            if C_QuestLog and C_QuestLog.GetAbandonQuestItems then
                local okI, items = pcall(C_QuestLog.GetAbandonQuestItems)
                if okI and type(items) == "table" and #items > 0 then
                    StaticPopup_Show("ABANDON_QUEST_WITH_ITEMS", qName)
                    return
                end
            end
            StaticPopup_Show("ABANDON_QUEST", qName)
        end
    end)
    frame.abandonBtn = abandonBtn

    local shareBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    shareBtn:SetSize(64, 22)
    shareBtn:SetPoint("LEFT", abandonBtn, "RIGHT", 4, 0)
    shareBtn:SetText("Share")
    shareBtn:SetScript("OnClick", function()
        local qid = frame._questID
        if not qid then return end
        local idx = QuestLogIndexForID and QuestLogIndexForID(qid)
        if idx and SelectQuestLogEntry then
            pcall(SelectQuestLogEntry, idx)
        elseif C_QuestLog and C_QuestLog.SetSelectedQuest then
            pcall(C_QuestLog.SetSelectedQuest, qid)
        end
        if QuestLogPushQuest then
            pcall(QuestLogPushQuest)
        elseif C_QuestLog and C_QuestLog.PushQuest then
            pcall(C_QuestLog.PushQuest)
        end
    end)
    frame.shareBtn = shareBtn

    local trackBtn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    trackBtn:SetSize(68, 22)
    trackBtn:SetPoint("LEFT", shareBtn, "RIGHT", 4, 0)
    trackBtn:SetText("Track")
    trackBtn:SetScript("OnClick", function()
        local qid = frame._questID
        if not qid then return end
        local watched = false
        if C_QuestLog and C_QuestLog.GetQuestWatchType then
            local okW, wt = pcall(C_QuestLog.GetQuestWatchType, qid)
            watched = okW and wt ~= nil
        elseif IsQuestWatched and QuestLogIndexForID then
            local idx = QuestLogIndexForID(qid)
            if idx then
                local okW, w = pcall(IsQuestWatched, idx)
                watched = okW and Safe.Flag(w)
            end
        end
        if watched then
            if C_QuestLog and C_QuestLog.RemoveQuestWatch then
                pcall(C_QuestLog.RemoveQuestWatch, qid)
            elseif RemoveQuestWatch and QuestLogIndexForID then
                local idx = QuestLogIndexForID(qid)
                if idx then pcall(RemoveQuestWatch, idx) end
            end
            trackBtn:SetText("Track")
        else
            if C_QuestLog and C_QuestLog.AddQuestWatch then
                pcall(C_QuestLog.AddQuestWatch, qid)
            elseif AddQuestWatch and QuestLogIndexForID then
                local idx = QuestLogIndexForID(qid)
                if idx then pcall(AddQuestWatch, idx) end
            end
            trackBtn:SetText("Untrack")
        end
    end)
    frame.trackBtn = trackBtn

    frame:Hide()
    state.parchment = frame
    return frame
end

local function FormatQuestMoney(copper)
    copper = Safe.Number(copper, 0) or 0
    if copper <= 0 then
        return nil
    end
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then
        parts[#parts + 1] = g .. "|TInterface\\MoneyFrame\\UI-GoldIcon:12:12:2:-1|t"
    end
    if s > 0 or g > 0 then
        parts[#parts + 1] = s .. "|TInterface\\MoneyFrame\\UI-SilverIcon:12:12:2:-1|t"
    end
    if c > 0 or #parts == 0 then
        parts[#parts + 1] = c .. "|TInterface\\MoneyFrame\\UI-CopperIcon:12:12:2:-1|t"
    end
    return table.concat(parts, "  ")
end

local function FormatQuestXP(xp)
    xp = Safe.Number(xp, 0) or 0
    if xp <= 0 then
        return nil
    end
    if type(BreakUpLargeNumbers) == "function" then
        local ok, str = pcall(BreakUpLargeNumbers, xp)
        str = ok and Safe.String(str) or nil
        if str and str ~= "" then
            return str .. " XP"
        end
    end
    return tostring(xp) .. " XP"
end

local function AcquireRewardLabel(box, idx, isHeader)
    local fs = box.labels[idx]
    if not fs then
        local fontName = isHeader and (_G.QuestTitleFont and "QuestTitleFont" or "GameFontNormal")
            or (_G.QuestFont and "QuestFont" or "GameFontHighlight")
        fs = box:CreateFontString(nil, "OVERLAY", fontName)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        if fs.SetWordWrap then
            fs:SetWordWrap(true)
        end
        box.labels[idx] = fs
    else
        local fontObj = isHeader and (_G.QuestTitleFont or _G.GameFontNormal) or (_G.QuestFont or _G.GameFontHighlight)
        if fontObj and fs.SetFontObject then
            fs:SetFontObject(fontObj)
        end
    end
    if isHeader then
        fs:SetTextColor(0.18, 0.10, 0.02)
    else
        fs:SetTextColor(0.12, 0.08, 0.02)
    end
    return fs
end

local function AcquireRewardButton(box, idx)
    local btn = box.pool[idx]
    if btn then
        return btn
    end
    btn = CreateFrame("Button", nil, box)
    btn:SetHeight(40)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")

    local iconFrame = CreateFrame("Frame", nil, btn)
    iconFrame:SetSize(36, 36)
    iconFrame:SetPoint("LEFT", btn, "LEFT", 0, 0)
    local iconBg = iconFrame:CreateTexture(nil, "BACKGROUND")
    iconBg:SetAllPoints(iconFrame)
    iconBg:SetColorTexture(0, 0, 0, 1)

    local icon = iconFrame:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 1, -1)
    icon:SetPoint("BOTTOMRIGHT", iconFrame, "BOTTOMRIGHT", -1, 1)
    icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    btn.icon = icon

    -- Clean 1px quality border around the outside of the icon (no green wash over the art).
    local border = iconFrame:CreateTexture(nil, "OVERLAY")
    border:SetAllPoints(iconFrame)
    border:SetTexture("Interface\\Common\\WhiteIconFrame")
    btn.border = border

    local nameFrame = btn:CreateTexture(nil, "BACKGROUND")
    nameFrame:SetTexture("Interface\\QuestFrame\\UI-QuestItemNameFrame")
    nameFrame:SetTexCoord(0.14, 0.88, 0.16, 0.84)
    nameFrame:SetPoint("LEFT", iconFrame, "RIGHT", -1, 0)
    nameFrame:SetPoint("RIGHT", btn, "RIGHT", 0, 0)
    nameFrame:SetHeight(36)
    btn.nameFrame = nameFrame

    local hl = btn:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", iconFrame, "TOPLEFT", 0, 0)
    hl:SetPoint("BOTTOMRIGHT", nameFrame, "BOTTOMRIGHT", -2, 1)
    hl:SetColorTexture(1, 0.92, 0.65, 0.14)

    local count = iconFrame:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    count:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
    count:SetJustifyH("RIGHT")
    btn.count = count

    local name = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    name:SetPoint("LEFT", iconFrame, "RIGHT", 8, 0)
    name:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
    name:SetJustifyH("LEFT")
    name:SetShadowOffset(1, -1)
    name:SetShadowColor(0, 0, 0, 1)
    if name.SetWordWrap then
        name:SetWordWrap(true)
    end
    btn.name = name
    btn:SetScript("OnEnter", function(self)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local shown = false
        if self._kind == "spell" and self._spellID and GameTooltip.SetSpellByID then
            shown = pcall(GameTooltip.SetSpellByID, GameTooltip, self._spellID)
        elseif self._kind and self._index and GameTooltip.SetQuestLogItem then
            shown = pcall(GameTooltip.SetQuestLogItem, GameTooltip, self._kind, self._index)
        end
        if not shown and self._link and GameTooltip.SetHyperlink then
            shown = pcall(GameTooltip.SetHyperlink, GameTooltip, self._link)
        end
        if not shown and self._itemID and GameTooltip.SetItemByID then
            shown = pcall(GameTooltip.SetItemByID, GameTooltip, self._itemID)
        end
        if not shown and self._name then
            GameTooltip:SetText(self._name, 1, 0.82, 0)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip and GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    btn:SetScript("OnClick", function(self)
        if self._link and IsModifiedClick and IsModifiedClick("CHATLINK") then
            if HandleModifiedItemClick then
                pcall(HandleModifiedItemClick, self._link)
            elseif ChatEdit_InsertLink then
                pcall(ChatEdit_InsertLink, self._link)
            end
        end
    end)
    box.pool[idx] = btn
    return btn
end

local function PopulateParchmentRewards(frame, questID)
    local box = frame and frame.rewardBox
    if not box then
        return
    end
    for i = 1, #box.labels do
        box.labels[i]:Hide()
    end
    for i = 1, #box.pool do
        box.pool[i]:Hide()
    end
    local xp = 0
    if type(GetQuestLogRewardXP) == "function" then
        local ok, v = pcall(GetQuestLogRewardXP, questID)
        xp = (ok and Safe.Number(v, 0)) or 0
        if xp <= 0 then
            local ok2, v2 = pcall(GetQuestLogRewardXP)
            xp = (ok2 and Safe.Number(v2, 0)) or 0
        end
    end
    local money = 0
    if type(GetQuestLogRewardMoney) == "function" then
        local ok, v = pcall(GetQuestLogRewardMoney, questID)
        money = (ok and Safe.Number(v, 0)) or 0
        if money <= 0 then
            local ok2, v2 = pcall(GetQuestLogRewardMoney)
            money = (ok2 and Safe.Number(v2, 0)) or 0
        end
    end
    local choices = {}
    if type(GetNumQuestLogChoices) == "function" and type(GetQuestLogChoiceInfo) == "function" then
        local okN, n = pcall(GetNumQuestLogChoices, questID, true)
        n = (okN and Safe.Number(n, 0)) or 0
        if n <= 0 then
            local okN2, n2 = pcall(GetNumQuestLogChoices)
            n = (okN2 and Safe.Number(n2, 0)) or 0
        end
        for i = 1, n do
            local okI, name, tex, count, quality, _, itemID = pcall(GetQuestLogChoiceInfo, i)
            if okI then
                local link
                if type(GetQuestLogItemLink) == "function" then
                    local okL, l = pcall(GetQuestLogItemLink, "choice", i)
                    link = okL and Safe.String(l) or nil
                end
                choices[#choices + 1] = {
                    kind = "choice",
                    index = i,
                    name = Safe.String(name, "Reward Item"),
                    texture = Safe.String(tex) or Safe.Number(tex),
                    count = Safe.Number(count, 1) or 1,
                    quality = Safe.Number(quality, 1) or 1,
                    itemID = Safe.Number(itemID),
                    link = link,
                }
            end
        end
    end
    local rewards = {}
    if type(GetNumQuestLogRewards) == "function" and type(GetQuestLogRewardInfo) == "function" then
        local okN, n = pcall(GetNumQuestLogRewards, questID)
        n = (okN and Safe.Number(n, 0)) or 0
        if n <= 0 then
            local okN2, n2 = pcall(GetNumQuestLogRewards)
            n = (okN2 and Safe.Number(n2, 0)) or 0
        end
        for i = 1, n do
            local okI, name, tex, count, quality, _, itemID = pcall(GetQuestLogRewardInfo, i)
            if okI then
                local link
                if type(GetQuestLogItemLink) == "function" then
                    local okL, l = pcall(GetQuestLogItemLink, "reward", i)
                    link = okL and Safe.String(l) or nil
                end
                rewards[#rewards + 1] = {
                    kind = "reward",
                    index = i,
                    name = Safe.String(name, "Reward Item"),
                    texture = Safe.String(tex) or Safe.Number(tex),
                    count = Safe.Number(count, 1) or 1,
                    quality = Safe.Number(quality, 1) or 1,
                    itemID = Safe.Number(itemID),
                    link = link,
                }
            end
        end
    end
    local spellReward
    if type(GetQuestLogRewardSpell) == "function" then
        local okS, tex, name, _, _, _, _, _, _, spellID = pcall(GetQuestLogRewardSpell)
        name = okS and Safe.String(name) or nil
        if name and name ~= "" then
            spellReward = {
                kind = "spell",
                name = name,
                texture = Safe.String(tex) or Safe.Number(tex),
                spellID = Safe.Number(spellID),
                count = 1,
                quality = 1,
            }
        end
    end

    local xpStr = FormatQuestXP(xp)
    local moneyStr = FormatQuestMoney(money)
    if not xpStr and not moneyStr and #choices == 0 and #rewards == 0 and not spellReward then
        box._contentHeight = 0
        box:Hide()
        return
    end

    local labelIdx = 0
    local btnIdx = 0
    local y = 0
    local w = math_max(120, (frame.body and frame.body:GetWidth()) or (PANEL_W - 44))
    box:SetWidth(w)

    local function AddText(str, isHeader, gapBefore)
        if gapBefore and gapBefore > 0 then
            y = y + gapBefore
        end
        labelIdx = labelIdx + 1
        local fs = AcquireRewardLabel(box, labelIdx, isHeader)
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
        fs:SetWidth(w)
        fs:SetText(str)
        fs:Show()
        local h = math_max(isHeader and 18 or 14, fs:GetStringHeight() or 16)
        y = y + h + 4
    end

    local function AddItemList(list)
        for i = 1, #list do
            local item = list[i]
            btnIdx = btnIdx + 1
            local btn = AcquireRewardButton(box, btnIdx)
            btn:ClearAllPoints()
            btn:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -y)
            btn:SetWidth(w)
            btn._kind = item.kind
            btn._index = item.index
            btn._link = item.link
            btn._itemID = item.itemID
            btn._spellID = item.spellID
            btn._name = item.name
            btn.icon:SetTexture(item.texture or "Interface\\Icons\\INV_Misc_QuestionMark")
            if item.count and item.count > 1 then
                btn.count:SetText(tostring(item.count))
                btn.count:Show()
            else
                btn.count:Hide()
            end
            if item.quality and item.quality >= 2 and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[item.quality] then
                local qc = _G.ITEM_QUALITY_COLORS[item.quality]
                btn.border:SetVertexColor(qc.r, qc.g, qc.b, 0.95)
            else
                btn.border:SetVertexColor(0.55, 0.45, 0.28, 0.85)
            end
            btn.name:SetText(item.name or "Reward")
            btn.name:SetTextColor(1, 1, 1)
            btn:Show()
            y = y + 44
        end
    end

    AddText("Rewards", true, 0)
    if xpStr then
        AddText("Experience: " .. xpStr, false, 2)
    end
    if moneyStr then
        AddText("Money: " .. moneyStr, false, 0)
    end
    if #choices > 0 then
        AddText("Choose one of these rewards:", false, 4)
        AddItemList(choices)
    end
    if #rewards > 0 or spellReward then
        AddText("You will receive:", false, 4)
        if #rewards > 0 then
            AddItemList(rewards)
        end
        if spellReward then
            AddItemList({ spellReward })
        end
    end

    box._contentHeight = y
    box:SetHeight(math_max(1, y))
    box:Show()
end

local function ShowParchment(questID)
    local frame = EnsureParchment()
    if not frame then
        return false
    end
    state.fillingParchment = true
    local description, objectives = QuestBody(questID)
    local progress = QuestProgress(questID)
    local text = description
    if objectives ~= "" then
        if text ~= "" then
            text = text .. "\n\n"
        end
        text = text .. objectives
    end
    if #progress > 0 then
        if text ~= "" then
            text = text .. "\n\n"
        end
        text = text .. "Objectives\n" .. table.concat(progress, "\n")
    end
    if text == "" then
        text = "Quest text is not available yet."
    end
    frame._questID = questID
    frame.title:SetText(QuestTitle(questID))
    frame.body:SetText(text)
    PopulateParchmentRewards(frame, questID)
    if frame.shareBtn then
        local pushable = false
        if GetQuestLogPushable then
            local okP, p = pcall(GetQuestLogPushable)
            pushable = okP and Safe.Flag(p)
        elseif C_QuestLog and C_QuestLog.IsPushableQuest then
            local okP, p = pcall(C_QuestLog.IsPushableQuest, questID)
            pushable = okP and Safe.Flag(p)
        end
        local inGroup = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and (Safe.Number(GetNumGroupMembers(), 0) or 0) > 1)
        if pushable and inGroup then
            frame.shareBtn:Enable()
        else
            frame.shareBtn:Disable()
        end
    end
    if frame.trackBtn then
        local watched = false
        if C_QuestLog and C_QuestLog.GetQuestWatchType then
            local okW, wt = pcall(C_QuestLog.GetQuestWatchType, questID)
            watched = okW and wt ~= nil
        elseif IsQuestWatched and QuestLogIndexForID then
            local idx = QuestLogIndexForID(questID)
            if idx then
                local okW, w = pcall(IsQuestWatched, idx)
                watched = okW and Safe.Flag(w)
            end
        end
        frame.trackBtn:SetText(watched and "Untrack" or "Track")
    end
    local height = (frame.body:GetStringHeight() or 20) + 12 + ((frame.rewardBox and frame.rewardBox:IsShown() and (frame.rewardBox._contentHeight or 0) + 16) or 0)
    frame.child:SetHeight(math_max(40, height))
    frame.scroll:SetVerticalScroll(0)
    state.parchmentShown = true
    LayoutParchment()
    frame:Show()
    if state.panel then
        state.panel:Hide()
    end
    SyncDefaultLog()
    state.fillingParchment = nil
    return true
end

function StopReading()
    if not state.readingQuest and not state.parchmentShown then
        return
    end
    state.readingQuest = nil
    state.parchmentShown = nil
    WM.questFocus = nil
    if state.parchment then
        state.parchment:Hide()
    end
    HideBlizzardQuestDetails()
    ApplyOpen()
end

HideBlizzardQuestDetails = function()
    local details = DetailsFrame()
    if details and details.Hide and details.IsShown and details:IsShown() then
        state.hidingDetails = true
        pcall(details.Hide, details)
        state.hidingDetails = nil
    end
    local log = LogFrame()
    if log and state.replacingLog then
        log:SetAlpha(0)
        SetTreeMouse(log, false)
    end
end

local function QuestWaypoint(questID)
    questID = Safe.Number(questID)
    if not questID then
        return nil
    end
    if C_QuestLog and C_QuestLog.GetNextWaypoint then
        local ok, a, b, c = pcall(C_QuestLog.GetNextWaypoint, questID)
        if ok then
            if type(a) == "table" and not Safe.IsSecret(a) then
                local mapID = Safe.Number(a.uiMapID or a.mapID)
                if mapID and mapID > 0 then
                    return mapID, Safe.Number(a.x), Safe.Number(a.y)
                end
            end
            local mapID = Safe.Number(a)
            if mapID and mapID > 0 then
                return mapID, Safe.Number(b), Safe.Number(c)
            end
        end
    end
    if type(GetQuestUiMapID) == "function" then
        local ok, mapID = pcall(GetQuestUiMapID, questID)
        mapID = ok and Safe.Number(mapID) or nil
        if mapID and mapID > 0 then
            return mapID, nil, nil
        end
    end
    if C_QuestLog and C_QuestLog.GetQuestUiMapID then
        local ok, mapID = pcall(C_QuestLog.GetQuestUiMapID, questID)
        mapID = ok and Safe.Number(mapID) or nil
        if mapID and mapID > 0 then
            return mapID, nil, nil
        end
    end
    return nil
end

local function PaintedHost(mapID)
    mapID = Safe.Number(mapID)
    if mapID and Geometry and Geometry.IsSupportedHost and Geometry.IsSupportedHost(mapID) and Geometry.GetWorldRect(mapID) then
        return mapID
    end
    local current = mapID
    local guard = 0
    while current and guard < 10 do
        guard = guard + 1
        if Geometry and Geometry.IsSupportedHost and Geometry.IsSupportedHost(current) and Geometry.GetWorldRect(current) then
            return current
        end
        if not (C_Map and C_Map.GetMapInfo) then
            break
        end
        local ok, info = pcall(C_Map.GetMapInfo, current)
        current = ok and type(info) == "table" and not Safe.IsSecret(info) and Safe.Number(info.parentMapID) or nil
    end
    if mapID and Geometry and Geometry.GetBox and Geometry.ContinentMapIDFor then
        local box = Geometry.GetBox(mapID)
        if box and box.continent ~= nil then
            local cont = Geometry.ContinentMapIDFor(box.continent)
            if cont then
                return cont
            end
        end
    end
    if Geometry and Geometry.WorldMapID then
        return Geometry.WorldMapID()
    end
    return 947
end

local function PaintedPoint(mapID, x, y)
    local host = PaintedHost(mapID)
    if not host then
        return nil
    end
    x = Safe.Number(x)
    y = Safe.Number(y)
    mapID = Safe.Number(mapID)
    if not (x and y) then
        return host, 0.5, 0.5
    end
    if host == mapID then
        return host, x, y
    end
    if mapID and Geometry and Geometry.Convert then
        local u, v = Geometry.Convert(mapID, host, x, y)
        if u and v then
            return host, u, v
        end
    end
    if mapID and Geometry and Geometry.MapToWorld and Geometry.GetBox and Geometry.WorldCoordsToHost then
        local wx, wy = Geometry.MapToWorld(mapID, x, y)
        local box = Geometry.GetBox(mapID)
        if wx and wy and box then
            local u, v = Geometry.WorldCoordsToHost(box.continent, wx, wy, host)
            if u and v then
                return host, u, v
            end
        end
    end
    return host, 0.5, 0.5
end

KeepPaintedQuestMap = function(questID, forceFocus)
    if WM._keepingPainted then
        return
    end
    if WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap() then
        return
    end
    questID = Safe.Number(questID) or WM.questFocus
    if not questID then
        return
    end
    WM._keepingPainted = true
    pcall(function()
        HideBlizzardQuestDetails()
        local mapID, x, y = QuestWaypoint(questID)
        local host, u, v = PaintedPoint(mapID, x, y)
        local map = Map()
        local curMapID = map and map.GetMapID and Safe.Number(map:GetMapID()) or nil
        local changedMap = false
        if host and map and map.SetMapID and curMapID ~= host and securecallfunction and not (InCombatLockdown and InCombatLockdown()) then
            securecallfunction(map.SetMapID, map, host)
            changedMap = true
        end
        local needFocus = forceFocus or changedMap or state.lastFocusedQuest ~= questID or state.lastFocusedHost ~= host
        if needFocus and host and u and v and WM.FocusMapPoint then
            WM.FocusMapPoint(host, u, v)
            state.lastFocusedQuest = questID
            state.lastFocusedHost = host
        end
    end)
    WM._keepingPainted = nil
end

function WM.KeepPaintedQuestMap()
    KeepPaintedQuestMap(WM.questFocus, false)
end

function OpenQuestText(questID)
    questID = Safe.Number(questID)
    if not questID then
        return
    end
    state.readingQuest = questID
    state.parchmentShown = nil
    if state.parchment then
        state.parchment:Hide()
    end
    if state.panel then
        state.panel:Hide()
    end
    HideBlizzardQuestDetails()
    ShowParchment(questID)
    SyncDefaultLog()
    WatchDetails()
end

function WM.ShowQuestOnPaintedMap(questID, openText)
    questID = Safe.Number(questID)
    if not questID then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        return
    end
    state.questFocusSeq = (state.questFocusSeq or 0) + 1
    local seq = state.questFocusSeq
    WM.questFocus = questID
    if C_QuestLog and C_QuestLog.SetSelectedQuest then
        pcall(C_QuestLog.SetSelectedQuest, questID)
    end
    KeepPaintedQuestMap(questID, true)
    if openText ~= false then
        OpenQuestText(questID)
    end
    local function Settle()
        if state.questFocusSeq ~= seq or WM.questFocus ~= questID then
            return
        end
        HideBlizzardQuestDetails()
        KeepPaintedQuestMap(questID, false)
        if state.readingQuest == questID and not state.parchmentShown then
            ShowParchment(questID)
            SyncDefaultLog()
            LayoutPane()
        end
        if WM.questFocus == questID then
            WM.questFocus = nil
        end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, Settle)
    else
        Settle()
    end
end

function WatchDetails()
    local details = DetailsFrame()
    if not details or not details.HookScript or state.detailsReadHooked then
        return
    end
    state.detailsReadHooked = true
    details:HookScript("OnShow", function(self)
        if WM.questFocus or state.readingQuest then
            state.hidingDetails = true
            pcall(self.Hide, self)
            state.hidingDetails = nil
            if WM.questFocus then
                KeepPaintedQuestMap(WM.questFocus, false)
            end
        end
    end)
    details:HookScript("OnHide", function()
        if state.hidingDetails then
            return
        end
        if state.readingQuest and not state.parchmentShown then
            StopReading()
        end
    end)
    local back = details.BackButton or details.ReturnButton
    if back and back.HookScript and not back._xiusReadHook then
        back._xiusReadHook = true
        back:HookScript("OnClick", function()
            if state.readingQuest and StopReading then
                StopReading()
            end
        end)
    end
end

local function SelectedQuestID()
    if C_QuestLog and C_QuestLog.GetSelectedQuest then
        local ok, questID = pcall(C_QuestLog.GetSelectedQuest)
        questID = ok and Safe.Number(questID) or nil
        if questID and questID > 0 then
            return questID
        end
    end
    return nil
end

local function AfterExternalQuestOpen(questID)
    questID = Safe.Number(questID) or SelectedQuestID()
    if not questID then
        return
    end
    WM.questFocus = questID
    state.pendingExternalQuest = questID
    if state.pendingExternalTimer then
        return
    end
    if C_Timer and C_Timer.After then
        state.pendingExternalTimer = true
        C_Timer.After(0, function()
            state.pendingExternalTimer = nil
            local qid = state.pendingExternalQuest
            state.pendingExternalQuest = nil
            if qid then
                WM.ShowQuestOnPaintedMap(qid, true)
            end
        end)
    else
        local qid = state.pendingExternalQuest
        state.pendingExternalQuest = nil
        if qid then
            WM.ShowQuestOnPaintedMap(qid, true)
        end
    end
end

HookQuestClicks = function()
    if type(hooksecurefunc) ~= "function" then
        return
    end
    if not WM._xiusOpenToQuestDetailsHook and type(QuestMapFrame_OpenToQuestDetails) == "function" then
        WM._xiusOpenToQuestDetailsHook = true
        hooksecurefunc("QuestMapFrame_OpenToQuestDetails", function(questID)
            AfterExternalQuestOpen(questID)
        end)
    end
    if not WM._xiusShowQuestDetailsHook and type(QuestMapFrame_ShowQuestDetails) == "function" then
        WM._xiusShowQuestDetailsHook = true
        hooksecurefunc("QuestMapFrame_ShowQuestDetails", function(questID)
            AfterExternalQuestOpen(questID)
        end)
    end
    if not WM._xiusOpenQuestDetailsHook and QuestUtil and type(QuestUtil.OpenQuestDetails) == "function" then
        WM._xiusOpenQuestDetailsHook = true
        hooksecurefunc(QuestUtil, "OpenQuestDetails", function(questID)
            AfterExternalQuestOpen(questID)
        end)
    end
    if not WM._xiusOpenWorldMapHook and C_Map and type(C_Map.OpenWorldMap) == "function" then
        WM._xiusOpenWorldMapHook = true
        hooksecurefunc(C_Map, "OpenWorldMap", function(uiMapId)
            uiMapId = Safe.Number(uiMapId)
            local supported = uiMapId and Geometry and Geometry.IsSupportedHost(uiMapId) and Geometry.GetWorldRect(uiMapId)
            local battleground = WM.PlayerBattlegroundMap and WM.PlayerBattlegroundMap()
            if battleground then
                local function ShowBattleground()
                    local map = Map()
                    if map and map.SetMapID and Safe.Number(map.GetMapID and map:GetMapID()) ~= battleground and not (InCombatLockdown and InCombatLockdown()) then
                        if securecallfunction then
                            securecallfunction(map.SetMapID, map, battleground)
                        end
                    end
                    if WM.FocusPlayerZone then
                        WM.FocusPlayerZone()
                    elseif WM.Refresh then
                        WM.Refresh()
                    end
                end
                if C_Timer and C_Timer.After then
                    C_Timer.After(0, ShowBattleground)
                else
                    ShowBattleground()
                end
            elseif WM.questFocus then
                AfterExternalQuestOpen(WM.questFocus)
            elseif uiMapId and not supported then
                local questID = SelectedQuestID()
                if questID then
                    AfterExternalQuestOpen(questID)
                elseif C_Timer and C_Timer.After then
                    C_Timer.After(0, function()
                        local host = PaintedHost(uiMapId)
                        local map = Map()
                        if host and map and map.SetMapID and securecallfunction and not (InCombatLockdown and InCombatLockdown()) then
                            securecallfunction(map.SetMapID, map, host)
                        end
                        if WM.Refresh then
                            WM.Refresh()
                        end
                    end)
                end
            elseif WM.Refresh and C_Timer and C_Timer.After then
                C_Timer.After(0, WM.Refresh)
            end
        end)
    end
    for i = 1, 80 do
        local line = _G["linePool" .. i]
        if line and line.HookScript and not line._xiusQuestMap then
            line._xiusQuestMap = true
            line:HookScript("OnClick", function(self, button)
                if button ~= "LeftButton" then
                    return
                end
                if (IsShiftKeyDown and IsShiftKeyDown()) or (IsControlKeyDown and IsControlKeyDown()) or (IsAltKeyDown and IsAltKeyDown()) then
                    return
                end
                local quest = self.Quest
                local questID = quest and Safe.Number(quest.Id)
                if questID then
                    AfterExternalQuestOpen(questID)
                end
            end)
        end
    end
    local tracker = _G.QuestObjectiveTracker
    if tracker and not state.trackerHooked and tracker.OnBlockHeaderClick then
        state.trackerHooked = true
        hooksecurefunc(tracker, "OnBlockHeaderClick", function(_, block, mouseButton)
            if mouseButton and mouseButton ~= "LeftButton" then
                return
            end
            if (IsModifiedClick and (IsModifiedClick("CHATLINK") or IsModifiedClick("QUESTWATCHTOGGLE")))
                or (IsShiftKeyDown and IsShiftKeyDown())
                or (IsControlKeyDown and IsControlKeyDown())
                or (IsAltKeyDown and IsAltKeyDown()) then
                return
            end
            local questID = block and Safe.Number(block.id or block.questID)
            if questID then
                AfterExternalQuestOpen(questID)
            end
        end)
    end
end

local function DungeonOpen()
    return ns.Dungeon and ns.Dungeon.IsOpen and ns.Dungeon.IsOpen()
end

local function MakeTab(panel, id, label)
    local btn = CreateFrame("Button", nil, panel)
    btn:SetHeight(22)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.08, 0.07, 0.05, 0.95)
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER", 0, 1)
    text:SetText(label)
    btn.text = text
    btn._id = id
    btn:SetScript("OnClick", function()
        state.tab = id
        DB().paneTab = id
        WM.RefreshQuestPane()
    end)
    local line = btn:CreateTexture(nil, "ARTWORK")
    line:SetPoint("BOTTOMLEFT", 2, 1)
    line:SetPoint("BOTTOMRIGHT", -2, 1)
    line:SetHeight(2)
    line:SetColorTexture(1, 0.82, 0, 1)
    line:Hide()
    btn.line = line
    return btn
end

local function MapCanvas()
    local map = Map()
    if not map then
        return nil
    end
    if map.ScrollContainer then
        return map.ScrollContainer
    end
    if map.GetCanvasContainer then
        return map:GetCanvasContainer()
    end
    return nil
end

local function HideOneStock(frame)
    if not frame or frame == state.toggle or frame == state.gear or frame == state.playerZone or frame == state.panel then
        return
    end
    if frame.SetAlpha then
        pcall(frame.SetAlpha, frame, 0)
    end
    if not frame._xiusStockHide and frame.HookScript then
        frame._xiusStockHide = true
        frame:HookScript("OnShow", function(self)
            local map = Map()
            if map and map:IsShown() and self.SetAlpha then
                self:SetAlpha(0)
            end
        end)
    end
end

local function HideStockSideToggle()
    local map = Map()
    if not map then
        return
    end
    HideOneStock(map.SidePanelToggle)
    local hosts = { map, map.BorderFrame, map.QuestLog }
    for h = 1, #hosts do
        local host = hosts[h]
        if host and host.GetChildren then
            local count = select("#", host:GetChildren())
            for i = 1, count do
                local child = select(i, host:GetChildren())
                if child and child.OpenButton and child.CloseButton then
                    HideOneStock(child)
                end
            end
        end
    end
end

function LayoutPane()
    local map = Map()
    local panel = state.panel
    local canvas = MapCanvas()
    if not (map and panel) then
        return
    end
    HideStockSideToggle()
    panel:ClearAllPoints()
    if canvas then
        -- Match the map canvas on the top and bottom edges.
        panel:SetPoint("TOPLEFT", canvas, "TOPRIGHT", 0, 0)
        panel:SetPoint("BOTTOMLEFT", canvas, "BOTTOMRIGHT", 0, 0)
        panel:SetPoint("RIGHT", map, "RIGHT", -4, 0)
    else
        panel:SetWidth(PANEL_W)
        panel:SetPoint("TOPRIGHT", map, "TOPRIGHT", -4, -58)
        panel:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", -4, 4)
    end
    local width = panel:GetWidth()
    if width and width > 40 and state.child then
        state.child:SetWidth(width - 32)
    end
    local host = canvas or map
    if state.toggle then
        state.toggle:SetParent(map)
        state.toggle:ClearAllPoints()
        state.toggle:SetFrameLevel(panel:GetFrameLevel() + 6)
        state.toggle:SetPoint("TOPRIGHT", host, "TOPRIGHT", -4, -4)
        state.toggle:Show()
    end
    if state.gear then
        state.gear:SetParent(map)
        state.gear:ClearAllPoints()
        state.gear:SetFrameLevel(panel:GetFrameLevel() + 7)
        state.gear:SetPoint("RIGHT", state.toggle, "LEFT", -3, 0)
        state.gear:Show()
    end
    if state.playerZone and state.toggle then
        state.playerZone:SetParent(map)
        state.playerZone:ClearAllPoints()
        state.playerZone:SetFrameLevel(panel:GetFrameLevel() + 7)
        state.playerZone:SetPoint("TOP", state.toggle, "BOTTOM", 0, -4)
        state.playerZone:Show()
    end
    if state.parchmentShown and state.parchment and state.parchment:IsShown() then
        LayoutParchment()
    end
    LayoutTabs()
end

function LayoutTabs()
    if not state.tabs then
        return
    end
    local dungeon = DungeonOpen()
    local servicesOn = ServicesOn()
    if state.tab == "bosses" and not dungeon then
        state.tab = "quests"
        DB().paneTab = "quests"
    end
    if (state.tab == "shops" or state.tab == "trainers") and not servicesOn then
        state.tab = "quests"
        DB().paneTab = "quests"
    end
    local visible = {}
    for _, btn in ipairs(state.tabs) do
        local show = true
        if btn._id == "bosses" then
            show = dungeon and true or false
        elseif btn._id == "shops" or btn._id == "trainers" then
            show = servicesOn
        end
        btn:SetShown(show)
        if show then
            visible[#visible + 1] = btn
        end
    end
    local panelW = (state.panel and state.panel:GetWidth()) or PANEL_W
    local width = math_max(52, math.floor((panelW - 16) / math_max(1, #visible)))
    for i, btn in ipairs(visible) do
        btn:SetSize(width - 2, 22)
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", state.panel, "TOPLEFT", 8 + (i - 1) * width, -26)
    end
end

function BuildBosses()
    local y = 2
    local list, selected, badges = {}, nil, {}
    if ns.Dungeon and ns.Dungeon.GetBossList then
        list, selected, badges = ns.Dungeon.GetBossList()
    end
    list = list or {}
    badges = badges or {}
    local shown = 0
    for i, boss in ipairs(list) do
        local name = boss.name or "Boss"
        if Matches(name) then
            local badge = badges[i]
            local prefix = ""
            if badge and badge.badge then
                prefix = badge.badge .. ". "
            elseif boss.rare then
                prefix = "Rare: "
            end
            local color = (selected == i) and GOLD or INK
            y = y + AddRow(y, prefix .. name, color, nil, nil, nil, nil, nil, nil, name, i)
            shown = shown + 1
        end
    end
    if shown == 0 then
        y = y + AddRow(y, state.query ~= "" and "No bosses match that search." or "No bosses listed for this dungeon.", MUTE)
    end
    return y + 6
end

local function Build()
    local map = Map()
    if state.panel or not map then
        return
    end
    local parent = map.BorderFrame or map
    local panel = MakeFrame(map)
    panel:SetWidth(PANEL_W)
    panel:SetPoint("TOPRIGHT", map, "TOPRIGHT", -4, -58)
    panel:SetPoint("BOTTOMRIGHT", map, "BOTTOMRIGHT", -4, 4)
    panel:SetFrameLevel(map:GetFrameLevel() + 40)
    panel:EnableMouse(true)
    EnableWheel(panel)
    Skin(panel)
    state.panel = panel

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("Quest Log")

    local questCount = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    questCount:SetPoint("LEFT", title, "RIGHT", 6, 0)
    questCount:SetTextColor(0.82, 0.80, 0.72)
    state.questCount = questCount
    UpdateQuestCount()

    local search = CreateFrame("EditBox", "XiusMapsWorldPaneSearch", panel, "InputBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", 12, -54)
    search:SetPoint("TOPRIGHT", -12, -54)
    search:SetAutoFocus(false)
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 4, 0)
    hint:SetText("Search")
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        state.query = string_lower(text)
        WM.RefreshQuestPane()
    end)
    search:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    search:SetScript("OnEnterPressed", search.ClearFocus)

    state.tabs = {
        MakeTab(panel, "quests", "Quests"),
        MakeTab(panel, "shops", "Shops"),
        MakeTab(panel, "trainers", "Trainers"),
        MakeTab(panel, "bosses", "Bosses"),
    }
    state.tab = DB().paneTab or "quests"
    LayoutTabs()

    local scroll = CreateFrame("ScrollFrame", "XiusMapsWorldPaneScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -80)
    scroll:SetPoint("BOTTOMRIGHT", -24, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(PANEL_W - 32, 40)
    scroll:SetScrollChild(child)
    EnableWheel(scroll)
    EnableWheel(child)
    if scroll.ScrollBar then
        EnableWheel(scroll.ScrollBar)
    end
    state.scroll = scroll
    state.child = child

    local toggle = CreateFrame("Button", nil, parent)
    toggle:SetSize(28, 28)
    toggle:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -36, -28)
    toggle:SetFrameLevel(parent:GetFrameLevel() + 25)
    toggle:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    toggle:SetScript("OnClick", function()
        WM.ToggleQuestPane()
    end)
    toggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText(ServicesOn() and "Quests, shops, and trainers" or "Quests")
        GameTooltip:Show()
    end)
    toggle:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.toggle = toggle

    -- Top-right of the map, immediately left of the quest collapse arrow.
    local gear = CreateFrame("Button", "XiusMapsWorldSettingsBtn", parent)
    gear:SetSize(22, 22)
    gear:SetPoint("RIGHT", toggle, "LEFT", -4, 0)
    gear:SetFrameLevel(parent:GetFrameLevel() + 26)
    local gearTex = gear:CreateTexture(nil, "ARTWORK")
    gearTex:SetAllPoints()
    gearTex:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
    gearTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gear:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    gear:SetScript("OnClick", function()
        if ns.MapSettings and ns.MapSettings.Toggle then
            ns.MapSettings.Toggle()
        end
    end)
    gear:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Map settings")
        GameTooltip:Show()
    end)
    gear:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.gear = gear

    local playerZone = CreateFrame("Button", "XiusMapsWorldPlayerZoneBtn", parent)
    playerZone:SetSize(24, 24)
    playerZone:SetPoint("TOP", toggle, "BOTTOM", 0, -4)
    playerZone:SetFrameLevel(parent:GetFrameLevel() + 26)
    local playerTex = playerZone:CreateTexture(nil, "ARTWORK")
    playerTex:SetAllPoints()
    playerTex:SetTexture("Interface\\Minimap\\MinimapArrow")
    playerZone:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    playerZone:SetScript("OnClick", function()
        if WM.FocusPlayerZone then
            WM.FocusPlayerZone()
        end
    end)
    playerZone:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Return to your zone")
        GameTooltip:Show()
    end)
    playerZone:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.playerZone = playerZone

    local grip = _G.XiusMapsWorldResizeGrip
    if grip then
        grip:SetFrameLevel(panel:GetFrameLevel() + 8)
    end

    local log = LogFrame()
    if log and not state.logPaneHooked then
        state.logPaneHooked = true
        log:HookScript("OnShow", function(self)
            local host = Map()
            if not (host and host:IsShown()) then
                return
            end
            if DefaultLogWanted() then
                self:SetAlpha(0)
                SetTreeMouse(self, false)
            elseif (PaneOpen() or state.panel) and not (InCombatLockdown and InCombatLockdown()) then
                self:Hide()
            end
        end)
    end

    map:HookScript("OnShow", function()
        ApplyOpen()
    end)
    map:HookScript("OnHide", function()
        state.readingQuest = nil
        state.parchmentShown = nil
        WM.questFocus = nil
        if state.parchment then
            state.parchment:Hide()
        end
        RestoreDefaultLogLook()
    end)
    if WatchDetails then
        WatchDetails()
    end
    if HookQuestClicks then
        HookQuestClicks()
    end
    map:HookScript("OnSizeChanged", function()
        LayoutPane()
    end)
    if map.UpdateSpacerFrameAnchoring and not state.mapSpacerHooked then
        state.mapSpacerHooked = true
        hooksecurefunc(map, "UpdateSpacerFrameAnchoring", function()
            LayoutPane()
        end)
    end
    ApplyOpen()
    if _G.XiusCore_RefreshQuestCollapser then
        pcall(_G.XiusCore_RefreshQuestCollapser)
    end
end

local logout = CreateFrame("Frame")
logout:RegisterEvent("PLAYER_LOGOUT")
logout:SetScript("OnEvent", function()
    if state.savedQuestLogOpen ~= nil and type(SetCVar) == "function" then
        pcall(SetCVar, "questLogOpen", state.savedQuestLogOpen)
    end
end)

local function RaiseOpenDropDown()
    local tipLevel = 1
    if GameTooltip and GameTooltip.GetFrameLevel then
        tipLevel = GameTooltip:GetFrameLevel() or 1
    end
    for i = 1, 3 do
        local list = _G["DropDownList" .. i]
        if list and list.IsShown and list:IsShown() then
            if list.SetFrameStrata then
                list:SetFrameStrata("TOOLTIP")
            end
            if list.SetFrameLevel then
                list:SetFrameLevel(tipLevel + 40)
            end
        end
    end
end

local dropWatch = CreateFrame("Frame", nil, _G.WorldMapFrame)
dropWatch._acc = 0
dropWatch:SetScript("OnUpdate", function(self, elapsed)
    local map = Map()
    if not (map and map:IsShown()) then
        if self:GetParent() ~= map and map then
            self:SetParent(map)
        end
        return
    end
    self._acc = self._acc + (elapsed or 0)
    if self._acc < 0.1 then
        return
    end
    self._acc = 0
    RaiseOpenDropDown()
end)

local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("QUEST_LOG_UPDATE")
loader:RegisterEvent("PLAYER_REGEN_ENABLED")
pcall(loader.RegisterEvent, loader, "QUEST_WATCH_UPDATE")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "PLAYER_REGEN_ENABLED" then
        if state.pendingQuestLogRefresh then
            state.pendingQuestLogRefresh = nil
            if state.parchmentShown and state.readingQuest and not state.fillingParchment then
                ShowParchment(state.readingQuest)
            elseif state.panel and state.panel:IsShown() then
                WM.RefreshQuestPane()
            end
            if HookQuestClicks then
                HookQuestClicks()
            end
        end
        return
    end
    if event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_UPDATE" then
        if InCombatLockdown and InCombatLockdown() then
            state.pendingQuestLogRefresh = true
            return
        end
        if state.parchmentShown and state.readingQuest and not state.fillingParchment then
            ShowParchment(state.readingQuest)
        elseif state.panel and state.panel:IsShown() then
            WM.RefreshQuestPane()
        end
        if HookQuestClicks then
            HookQuestClicks()
        end
        return
    end
    if event == "PLAYER_LOGIN" or name == "Blizzard_WorldMap" or name == "Blizzard_ObjectiveTracker" then
        if InCombatLockdown and InCombatLockdown() then
            state.pendingQuestLogRefresh = true
            return
        end
        Build()
        if HookQuestClicks then
            HookQuestClicks()
        end
        if state.panel then
            self:UnregisterEvent("PLAYER_LOGIN")
        end
    end
end)
