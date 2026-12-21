--[[
    Xius Maps — Flight — Quests, Shops, and Trainers
    Right-side list styled like the default quest log: dark panel, search, and tabs.
]]

local _, ns = ...

local ipairs = ipairs
local pcall = pcall
local type = type
local math_min = math.min
local math_max = math.max
local string_format = string.format
local string_find = string.find
local string_lower = string.lower
local CreateFrame = CreateFrame

local Safe = ns.Safe
local Guide = {}
ns.Guide = Guide

local PANEL_W = 278

local state = {
    panel = nil,
    scroll = nil,
    child = nil,
    rows = {},
    used = 0,
    showMenu = nil,
    showBtn = nil,
    collapse = nil,
    reopen = nil,
    search = nil,
    query = "",
}

local TABS = {
    { id = "quests", label = "Quests" },
    { id = "shops", label = "Shops" },
    { id = "trainers", label = "Trainers" },
}

local SHOW_ITEMS = {
    { key = "showQuests", label = "Quests" },
    { key = "showBosses", label = "Bosses" },
    { key = "showGathering", label = "Gathering" },
    { key = "showNPCs", label = "NPCs" },
    { key = "showInteriors", label = "Interiors" },
    { key = "showGroup", label = "Group members" },
    { key = "showOtherFaction", label = "Other faction places" },
}

local GOLD = { 1.0, 0.82, 0.0 }
local INK = { 1.0, 1.0, 1.0 }
local DIM = { 0.75, 0.75, 0.75 }
local MUTE = { 0.55, 0.55, 0.55 }
local OK = { 0.25, 0.85, 0.30 }

local function DB()
    return ns.flightDB or (ns.InitDB() and ns.flightDB)
end

local function Closed()
    local db = DB()
    if type(db.guideClosed) ~= "table" then
        db.guideClosed = {}
    end
    return db.guideClosed
end

local function Matches(text)
    local query = state.query
    if not query or query == "" then
        return true
    end
    text = Safe.String(text, "") or ""
    return string_find(string_lower(text), query, 1, true) ~= nil
end

local function Skin(frame, inset)
    if frame.SetBackdrop then
        if _G.XiusCore and _G.XiusCore.GuardBackdrop then
            _G.XiusCore:GuardBackdrop(frame)
        end
        frame:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(0.04, 0.04, 0.05, 0.96)
        frame:SetBackdropBorderColor(0.72, 0.58, 0.28, 0.95)
        return
    end
    if not frame._fill then
        frame._fill = frame:CreateTexture(nil, "BACKGROUND")
        frame._fill:SetAllPoints()
        frame._fill:SetColorTexture(0.04, 0.04, 0.05, 0.96)
    end
    if not frame._edge then
        frame._edge = frame:CreateTexture(nil, "BORDER")
        frame._edge:SetPoint("TOPLEFT", -(inset or 1), inset or 1)
        frame._edge:SetPoint("BOTTOMRIGHT", inset or 1, -(inset or 1))
        frame._edge:SetColorTexture(0.72, 0.58, 0.28, 0.9)
    end
end

local function MakeFrame(kind, name, parent)
    local template = BackdropTemplateMixin and "BackdropTemplate" or nil
    local ok, frame = pcall(CreateFrame, kind, name, parent, template)
    if ok and frame then
        return frame
    end
    return CreateFrame(kind, name, parent)
end

local function ScrollList(delta)
    local scroll = state.scroll
    if not scroll then
        return
    end
    local maxScroll = scroll:GetVerticalScrollRange() or 0
    local nextScroll = (scroll:GetVerticalScroll() or 0) - ((delta or 0) * 36)
    if nextScroll < 0 then
        nextScroll = 0
    elseif nextScroll > maxScroll then
        nextScroll = maxScroll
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
    row:SetPoint("LEFT", state.child, "LEFT", 4, 0)
    row:SetPoint("RIGHT", state.child, "RIGHT", -4, 0)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.12)
    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(14, 14)
    icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    icon:Hide()
    row.icon = icon
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("LEFT", row, "LEFT", 4, 0)
    text:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    text:SetJustifyH("LEFT")
    if text.SetWordWrap then
        text:SetWordWrap(false)
    end
    row.text = text
    row:SetScript("OnClick", function(self, button)
        if self.toggleKey then
            Guide.ToggleGroup(self.toggleKey)
            return
        end
        if button == "RightButton" and self.gps and ns.GPS then
            ns.GPS.SetWaypoint(self.gps.mapID, self.gps.x, self.gps.y, self.gps.title)
            return
        end
        if self.questID and ns.Quests and ns.Quests.FocusQuest then
            ns.Quests.FocusQuest(self.questID)
        end
    end)
    state.rows[index] = row
    return row
end

local function AddRow(y, text, color, gps, questID, toggleKey, height, icon)
    state.used = state.used + 1
    local row = Row(state.used)
    row:SetHeight(height or 18)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", state.child, "TOPLEFT", 6, -y)
    row:SetPoint("RIGHT", state.child, "RIGHT", -8, 0)
    local c = color or INK
    row.text:SetText(text)
    row.text:SetTextColor(c[1], c[2], c[3])
    if icon then
        row.icon:SetTexture(icon)
        row.icon:Show()
        row.text:SetPoint("LEFT", row, "LEFT", 20, 0)
    else
        row.icon:Hide()
        row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
    end
    row.gps = gps
    row.questID = questID
    row.toggleKey = toggleKey
    row:Show()
    return (height or 18) + 1
end

local function HideRows()
    for i = 1, #state.rows do
        state.rows[i]:Hide()
        state.rows[i].gps = nil
        state.rows[i].questID = nil
        state.rows[i].toggleKey = nil
    end
    state.used = 0
end

local function QuestPOI(questID)
    if not ns.Quests or not ns.Quests.GetItems then
        return nil
    end
    for _, item in ipairs(ns.Quests.GetItems()) do
        if item.questID == questID and item.mapID and item.x and item.y then
            return item
        end
    end
    return nil
end

local function QuestMatches(q)
    if Matches(q.title) or Matches(q.zone) then
        return true
    end
    for _, obj in ipairs(q.objectives or {}) do
        if Matches(obj) then
            return true
        end
    end
    return false
end

local function BuildQuests()
    local y = 4
    local log = ns.Quests and ns.Quests.GetLog and ns.Quests.GetLog() or {}
    local zoneOnly = DB().questsThisZoneOnly
    local here = ""
    if zoneOnly and C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
        local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
        mapID = ok and Safe.Number(mapID) or nil
        if mapID then
            local okI, info = pcall(C_Map.GetMapInfo, mapID)
            if okI and type(info) == "table" then
                here = Safe.String(info.name, "") or ""
            end
        end
    end
    local closed = Closed()
    local searching = state.query ~= ""
    local lastZone = nil
    local zoneOpen = true
    local shown = 0
    local total = 0
    for _, q in ipairs(log) do
        if (not zoneOnly) or (here ~= "" and q.zone == here) then
            total = total + 1
            if QuestMatches(q) then
                local zone = q.zone ~= "" and q.zone or "Quests"
                if zone ~= lastZone then
                    lastZone = zone
                    local key = "quest:" .. zone
                    zoneOpen = searching or not closed[key]
                    local icon = zoneOpen and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
                    y = y + AddRow(y, zone, GOLD, nil, nil, key, 18, icon)
                end
                if zoneOpen then
                    local poi = QuestPOI(q.questID)
                    local gps = poi and { mapID = poi.mapID, x = poi.x, y = poi.y, title = q.title } or nil
                    local title = q.level and string_format("[%d] %s", q.level, q.title) or q.title
                    local icon = q.complete and "Interface\\GossipFrame\\ActiveQuestIcon" or "Interface\\GossipFrame\\AvailableQuestIcon"
                    y = y + AddRow(y, title, q.complete and OK or GOLD, gps, q.questID, nil, 18, icon)
                    for _, obj in ipairs(q.objectives or {}) do
                        y = y + AddRow(y, obj, q.complete and OK or DIM, gps, q.questID, nil, 16)
                    end
                    shown = shown + 1
                end
            end
        end
    end
    if state.count then
        state.count:SetText(string_format("Quests: %d", total))
    end
    if shown == 0 then
        local empty = searching and "No quests match that search." or "No quests in your log."
        y = y + AddRow(y, empty, MUTE, nil, nil, nil, 18)
    end
    return y + 8
end

local function ServiceMatches(rec)
    if Matches(rec.name) or Matches(rec.zone) or Matches(rec.title) then
        return true
    end
    for _, item in ipairs(rec.items or {}) do
        if Matches(item.name) then
            return true
        end
    end
    for _, spell in ipairs(rec.spells or {}) do
        if Matches(spell.name) then
            return true
        end
    end
    return false
end

local function BuildShops()
    local y = 4
    if state.count then
        state.count:SetText("Shops")
    end
    local list = ns.Services and ns.Services.List("shop") or {}
    local filtered = {}
    for _, rec in ipairs(list) do
        if ServiceMatches(rec) then
            filtered[#filtered + 1] = rec
        end
    end
    if #filtered == 0 then
        y = y + AddRow(y, state.query ~= "" and "No shops match that search." or "No shops are listed.", MUTE, nil, nil, nil, 18)
        return y + 8
    end
    local closed = Closed()
    local searching = state.query ~= ""
    local groups, order = {}, {}
    for _, rec in ipairs(filtered) do
        local zone = (rec.zone and rec.zone ~= "") and rec.zone or "Other"
        if not groups[zone] then
            groups[zone] = {}
            order[#order + 1] = zone
        end
        groups[zone][#groups[zone] + 1] = rec
    end
    local current = ns.Services and ns.Services.CurrentZoneName and ns.Services.CurrentZoneName() or ""
    for _, zone in ipairs(order) do
        local key = "shop:" .. zone
        if closed[key] == nil then
            closed[key] = zone ~= current
        end
        local open = searching or not closed[key]
        local icon = open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
        y = y + AddRow(y, zone .. "  (" .. #groups[zone] .. ")", GOLD, nil, nil, key, 18, icon)
        if open then
            for _, rec in ipairs(groups[zone]) do
                local gps = { mapID = rec.mapID, x = rec.x, y = rec.y, title = rec.name }
                y = y + AddRow(y, rec.name, INK, gps, nil, nil, 18)
                if rec.title and rec.title ~= "" then
                    y = y + AddRow(y, "   " .. rec.title, DIM, gps, nil, nil, 16)
                end
                local items = rec.items or {}
                local limit = math_min(8, #items)
                for i = 1, limit do
                    y = y + AddRow(y, "   " .. items[i].name, DIM, gps, nil, nil, 16)
                end
                if #items > limit then
                    y = y + AddRow(y, "   +" .. (#items - limit) .. " more", MUTE, gps, nil, nil, 16)
                end
            end
        end
    end
    return y + 8
end

local function TrainerDetail(key)
    return type(key) == "string" and string_find(key, "^trainer:.+:") ~= nil
end

function Guide.ToggleGroup(key)
    local closed = Closed()
    if TrainerDetail(key) then
        -- Individual trainers start collapsed.
        closed[key] = closed[key] == false
    else
        closed[key] = not closed[key]
    end
    Guide.Refresh()
end

local function BuildTrainers()
    local y = 4
    if state.count then
        state.count:SetText("Trainers")
    end
    local list = ns.Services and ns.Services.List("trainer") or {}
    local filtered = {}
    for _, rec in ipairs(list) do
        if ServiceMatches(rec) then
            filtered[#filtered + 1] = rec
        end
    end
    if #filtered == 0 then
        y = y + AddRow(y, state.query ~= "" and "No trainers match that search." or "No trainers are listed.", MUTE, nil, nil, nil, 18)
        return y + 8
    end
    local closed = Closed()
    local searching = state.query ~= ""
    local groups, order = {}, {}
    for _, rec in ipairs(filtered) do
        local zone = (rec.zone and rec.zone ~= "") and rec.zone or "Other"
        if not groups[zone] then
            groups[zone] = {}
            order[#order + 1] = zone
        end
        groups[zone][#groups[zone] + 1] = rec
    end
    local current = ns.Services and ns.Services.CurrentZoneName and ns.Services.CurrentZoneName() or ""
    for _, zone in ipairs(order) do
        local key = "trainer:" .. zone
        if closed[key] == nil then
            closed[key] = zone ~= current
        end
        local open = searching or not closed[key]
        local icon = open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
        y = y + AddRow(y, zone .. "  (" .. #groups[zone] .. ")", GOLD, nil, nil, key, 18, icon)
        if open then
            for _, rec in ipairs(groups[zone]) do
                local trainerKey = key .. ":" .. (rec.name or "")
                -- Trainers start collapsed, same as before.
                local trainerOpen = searching or closed[trainerKey] == false
                local gps = { mapID = rec.mapID, x = rec.x, y = rec.y, title = rec.name }
                local ticon = trainerOpen and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up"
                y = y + AddRow(y, rec.name, INK, nil, nil, trainerKey, 18, ticon)
                if trainerOpen and rec.title and rec.title ~= "" then
                    y = y + AddRow(y, "   " .. rec.title, DIM, gps, nil, nil, 16)
                end
                if trainerOpen then
                    local spells = rec.spells or {}
                    local limit = math_min(12, #spells)
                    for i = 1, limit do
                        local sp = spells[i]
                        local line = sp.name
                        if sp.rank and sp.rank ~= "" then
                            line = line .. " (" .. sp.rank .. ")"
                        end
                        y = y + AddRow(y, "   " .. line, DIM, gps, nil, nil, 16)
                    end
                    y = y + AddRow(y, "   Set GPS", GOLD, gps, nil, nil, 16)
                end
            end
        end
    end
    return y + 8
end

local function PaintTabs()
    local tab = DB().guideTab or "quests"
    for _, btn in ipairs(state.tabButtons or {}) do
        local on = btn._id == tab
        if btn._on then
            btn._on:SetShown(on)
        end
        btn.text:SetTextColor(on and GOLD[1] or DIM[1], on and GOLD[2] or DIM[2], on and GOLD[3] or DIM[3])
    end
end

function Guide.Refresh()
    if not state.panel or not state.panel:IsShown() then
        return
    end
    HideRows()
    local tab = DB().guideTab or "quests"
    if state.title then
        if tab == "shops" then
            state.title:SetText("Shops")
        elseif tab == "trainers" then
            state.title:SetText("Trainers")
        else
            state.title:SetText("Quest Log")
        end
    end
    local height = 20
    if tab == "shops" then
        height = BuildShops()
    elseif tab == "trainers" then
        height = BuildTrainers()
    else
        height = BuildQuests()
    end
    state.child:SetHeight(math_max(40, height))
    PaintTabs()
end

local function SetTab(id)
    DB().guideTab = id
    Guide.Refresh()
end

local function ApplyPanelShown()
    -- Flight map shows quest icons on the map. The quest list belongs on the world map.
    if DB() then
        DB().showGuidePanel = false
    end
    if state.panel then
        state.panel:Hide()
    end
    if state.reopen then
        state.reopen:Hide()
    end
    if state.collapse then
        state.collapse:Hide()
    end
    if state.showBtn then
        state.showBtn:Hide()
    end
    if state.showMenu then
        state.showMenu:Hide()
    end
end

function Guide.TogglePanel()
    ApplyPanelShown()
end

local function ToggleShowItem(item)
    local db = DB()
    if item.key == "showQuests" then
        db.showQuests = db.showQuests == false
        if ns.Quests and db.showQuests and ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then
            ns.Quests.Scan()
        end
    elseif item.key == "showBosses" then
        db.showBosses = not (db.showBosses ~= false)
        db.showDungeons = db.showBosses
    elseif item.key == "showOtherFaction" then
        db.showOtherFaction = not db.showOtherFaction
    else
        if item.key == "showNPCs" then
            db.showNPCs = not (db.showNPCs == true)
        else
            db[item.key] = not (db[item.key] ~= false)
        end
    end
    if ns.UI and ns.UI.ApplyTheme then
        ns.UI.ApplyTheme()
    end
    if ns.Overlays then
        ns.Overlays.Refresh()
    end
    Guide.RefreshShowMenu()
end

function Guide.RefreshShowMenu()
    if not state.showMenu then
        return
    end
    local db = DB()
    for _, btn in ipairs(state.showButtons or {}) do
        local item = btn._item
        local on
        if item.key == "showQuests" then
            on = db.showQuests ~= false
        elseif item.key == "showBosses" then
            on = db.showBosses ~= false and db.showDungeons ~= false
        elseif item.key == "showOtherFaction" then
            on = db.showOtherFaction == true
        else
            if item.key == "showNPCs" then
                on = db.showNPCs == true
            else
                on = db[item.key] ~= false
            end
        end
        btn.check:SetShown(on)
    end
end

local function BuildShowMenu(parent)
    local menu = MakeFrame("Frame", nil, parent)
    menu:SetSize(196, 184)
    menu:SetFrameStrata("DIALOG")
    menu:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -8)
    menu:EnableMouse(true)
    Skin(menu)
    menu:Hide()
    state.showButtons = {}
    local title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("Show on the map")
    for i, item in ipairs(SHOW_ITEMS) do
        local btn = CreateFrame("Button", nil, menu)
        btn:SetSize(176, 18)
        btn:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 18)
        local check = btn:CreateTexture(nil, "ARTWORK")
        check:SetSize(14, 14)
        check:SetPoint("LEFT", 0, 0)
        check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        btn.check = check
        local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", 18, 0)
        text:SetText(item.label)
        btn.text = text
        btn._item = item
        btn:SetScript("OnClick", function()
            ToggleShowItem(item)
        end)
        state.showButtons[i] = btn
    end
    local settings = CreateFrame("Button", nil, menu)
    settings:SetSize(176, 18)
    settings:SetPoint("BOTTOMLEFT", 10, 8)
    local st = settings:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    st:SetPoint("LEFT", 0, 0)
    st:SetText("Settings...")
    settings:SetScript("OnClick", function()
        menu:Hide()
        if ns.MapSettings then
            ns.MapSettings.Toggle()
        end
    end)
    state.showMenu = menu
end

local function MakeTab(panel, tab, index)
    local btn = CreateFrame("Button", nil, panel)
    btn:SetSize(84, 22)
    btn:SetPoint("TOPLEFT", panel, "TOPLEFT", 8 + (index - 1) * 86, -28)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.08, 0.07, 0.05, 0.9)
    local on = btn:CreateTexture(nil, "ARTWORK")
    on:SetPoint("BOTTOMLEFT", 2, 1)
    on:SetPoint("BOTTOMRIGHT", -2, 1)
    on:SetHeight(2)
    on:SetColorTexture(1, 0.82, 0, 1)
    on:Hide()
    btn._on = on
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER", 0, 1)
    text:SetText(tab.label)
    btn.text = text
    btn._id = tab.id
    btn:SetScript("OnClick", function()
        SetTab(tab.id)
    end)
    return btn
end

function Guide.Init(frame, viewport)
    if state.panel or not frame then
        return
    end
    local panel = MakeFrame("Frame", "XiusMapsGuide", frame)
    panel:SetWidth(PANEL_W)
    panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 3, 0)
    panel:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 3, 0)
    panel:SetFrameStrata(frame:GetFrameStrata())
    panel:EnableMouse(true)
    Skin(panel)
    state.panel = panel

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -8)
    title:SetText("Quest Log")
    state.title = title

    local count = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    count:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -10, -9)
    count:SetText("Quests")
    state.count = count

    local search = CreateFrame("EditBox", "XiusMapsGuideSearch", panel, "InputBoxTemplate")
    search:SetHeight(20)
    search:SetPoint("TOPLEFT", panel, "TOPLEFT", 14, -56)
    search:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -14, -56)
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)
    local hint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("LEFT", search, "LEFT", 4, 0)
    hint:SetText("Search")
    search:SetScript("OnTextChanged", function(self)
        local text = self:GetText() or ""
        hint:SetShown(text == "")
        state.query = string_lower(text)
        Guide.Refresh()
    end)
    search:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    search:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    state.search = search

    state.tabButtons = {}
    for i, tab in ipairs(TABS) do
        state.tabButtons[i] = MakeTab(panel, tab, i)
    end

    local scroll = CreateFrame("ScrollFrame", "XiusMapsGuideScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -82)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -26, 8)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(PANEL_W - 36, 40)
    scroll:SetScrollChild(child)
    EnableWheel(scroll)
    EnableWheel(child)
    EnableWheel(panel)
    state.scroll = scroll
    state.child = child

    local collapse = CreateFrame("Button", nil, panel)
    collapse:SetSize(18, 40)
    collapse:SetPoint("RIGHT", panel, "LEFT", 2, 0)
    local chev = collapse:CreateTexture(nil, "ARTWORK")
    chev:SetAllPoints()
    chev:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
    collapse:SetScript("OnClick", function()
        Guide.TogglePanel()
    end)
    collapse:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Hide list")
        GameTooltip:Show()
    end)
    collapse:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.collapse = collapse

    local reopen = CreateFrame("Button", nil, frame)
    reopen:SetSize(18, 40)
    reopen:SetPoint("RIGHT", frame, "RIGHT", -2, 0)
    reopen:SetFrameLevel(viewport:GetFrameLevel() + 40)
    local rtex = reopen:CreateTexture(nil, "ARTWORK")
    rtex:SetAllPoints()
    rtex:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
    reopen:SetScript("OnClick", function()
        Guide.TogglePanel()
    end)
    reopen:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Show quests, shops, and trainers")
        GameTooltip:Show()
    end)
    reopen:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.reopen = reopen

    BuildShowMenu(viewport)
    local showBtn = CreateFrame("Button", nil, viewport)
    showBtn:SetSize(22, 22)
    showBtn:SetPoint("TOPLEFT", viewport, "TOPLEFT", 6, -6)
    showBtn:SetFrameLevel(viewport:GetFrameLevel() + 42)
    local icon = showBtn:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture("Interface\\Buttons\\UI-PlusButton-Up")
    showBtn:SetScript("OnClick", function()
        if state.showMenu:IsShown() then
            state.showMenu:Hide()
        else
            Guide.RefreshShowMenu()
            state.showMenu:Show()
        end
    end)
    showBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Show on the map")
        GameTooltip:Show()
    end)
    showBtn:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    state.showBtn = showBtn

    ApplyPanelShown()
end

function Guide.OnMapShown()
    if state.search then
        state.search:ClearFocus()
    end
    ApplyPanelShown()
    Guide.RefreshShowMenu()
end

function Guide.HideMenu()
    if state.showMenu then
        state.showMenu:Hide()
    end
end
