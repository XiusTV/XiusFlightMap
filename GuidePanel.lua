--[[
    Xius Flight Map — Quests, Shops, and Trainers panel
    Right-side list with a collapse control. Quest rows use icons and text,
    not colored squares. Trainer groups start collapsed.
]]

local _, ns = ...

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local type = type
local math_min = math.min
local math_max = math.max
local string_format = string.format
local string_lower = string.lower
local CreateFrame = CreateFrame

local Safe = ns.Safe
local Theme = ns.Theme
local Guide = {}
ns.Guide = Guide

local PANEL_W = 252

local state = {
    panel = nil,
    tab = nil,
    scroll = nil,
    child = nil,
    rows = {},
    used = 0,
    showMenu = nil,
    showBtn = nil,
    collapse = nil,
    reopen = nil,
}

local TABS = {
    { id = "quests", label = "Quests" },
    { id = "shops", label = "Shops" },
    { id = "trainers", label = "Trainers" },
}

local SHOW_ITEMS = {
    { key = "showQuests", label = "Quests" },
    { key = "showBosses", label = "Bosses" },
    { key = "questsAccept", label = "Quests to accept", locked = true },
    { key = "showGathering", label = "Gathering" },
    { key = "showNPCs", label = "NPCs" },
    { key = "showInteriors", label = "Interiors" },
    { key = "showGroup", label = "Group members" },
    { key = "showOtherFaction", label = "Other faction places" },
}

local function DB()
    return ns.db or ns.InitDB()
end

local function Paint(frame)
    local pal = Theme.GetPalette()
    if not frame._fill then
        frame._fill = frame:CreateTexture(nil, "BACKGROUND")
        frame._fill:SetAllPoints()
    end
    frame._fill:SetColorTexture(pal.card[1], pal.card[2], pal.card[3], 0.96)
end

local function Row(index)
    local row = state.rows[index]
    if row then
        return row
    end
    row = CreateFrame("Button", nil, state.child)
    row:SetHeight(16)
    row:SetPoint("LEFT", state.child, "LEFT", 4, 0)
    row:SetPoint("RIGHT", state.child, "RIGHT", -4, 0)
    local text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", row, "LEFT", 2, 0)
    text:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    text:SetJustifyH("LEFT")
    if text.SetWordWrap then
        text:SetWordWrap(false)
    end
    row.text = text
    row:SetScript("OnClick", function(self)
        if self.toggleKey and ns.Guide.ToggleTrainer then
            ns.Guide.ToggleTrainer(self.toggleKey)
            return
        end
        if self.gps and ns.GPS then
            ns.GPS.SetWaypoint(self.gps.mapID, self.gps.x, self.gps.y, self.gps.title)
        end
        if self.questID and ns.Quests and ns.Quests.FocusQuest then
            ns.Quests.FocusQuest(self.questID)
        end
    end)
    row:SetScript("OnEnter", function(self)
        local pal = Theme.GetPalette()
        self.text:SetTextColor(pal.gold[1], pal.gold[2], pal.gold[3])
    end)
    row:SetScript("OnLeave", function(self)
        local c = self._color
        if c then
            self.text:SetTextColor(c[1], c[2], c[3])
        end
    end)
    state.rows[index] = row
    return row
end

local function AddRow(y, text, color, gps, questID, toggleKey, height)
    state.used = state.used + 1
    local row = Row(state.used)
    row:SetHeight(height or 16)
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", state.child, "TOPLEFT", 4, -y)
    row:SetPoint("RIGHT", state.child, "RIGHT", -6, 0)
    row.text:SetText(text)
    local pal = Theme.GetPalette()
    local c = color or pal.ink
    row._color = c
    row.text:SetTextColor(c[1], c[2], c[3])
    row.gps = gps
    row.questID = questID
    row.toggleKey = toggleKey
    row:Show()
    return (height or 16) + 1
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

local function BuildQuests()
    local pal = Theme.GetPalette()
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
    local lastZone = nil
    local shown = 0
    for _, q in ipairs(log) do
        if (not zoneOnly) or (here ~= "" and q.zone == here) then
            if q.zone ~= lastZone then
                lastZone = q.zone
                y = y + AddRow(y, q.zone ~= "" and q.zone or "Quests", pal.gold, nil, nil, nil, 16)
            end
            local poi = QuestPOI(q.questID)
            local gps = poi and { mapID = poi.mapID, x = poi.x, y = poi.y, title = q.title } or nil
            local mark = q.complete and "|TInterface\\GossipFrame\\ActiveQuestIcon:12:12|t " or "|TInterface\\GossipFrame\\AvailableQuestIcon:12:12|t "
            local title = q.level and string_format("%s[%d] %s", mark, q.level, q.title) or (mark .. q.title)
            y = y + AddRow(y, title, q.complete and pal.ok or pal.ink, gps, q.questID, nil, 16)
            for _, obj in ipairs(q.objectives or {}) do
                y = y + AddRow(y, "  " .. obj, pal.dim, gps, q.questID, nil, 14)
            end
            shown = shown + 1
        end
    end
    if shown == 0 then
        y = y + AddRow(y, "No quests in your log.", pal.mute, nil, nil, nil, 16)
    end
    return y + 8
end

local function BuildShops()
    local pal = Theme.GetPalette()
    local y = 4
    local list = ns.Services and ns.Services.List("shop") or {}
    if #list == 0 then
        y = y + AddRow(y, "Visit a merchant to record the shop.", pal.mute, nil, nil, nil, 28)
        return y
    end
    for _, rec in ipairs(list) do
        local gps = { mapID = rec.mapID, x = rec.x, y = rec.y, title = rec.name }
        y = y + AddRow(y, rec.name .. "  |cff8d8069" .. (rec.zone or "") .. "|r", pal.ink, gps, nil, nil, 16)
        local items = rec.items or {}
        local limit = math_min(8, #items)
        for i = 1, limit do
            local it = items[i]
            y = y + AddRow(y, "  " .. it.name, pal.dim, gps, nil, nil, 14)
        end
        if #items > limit then
            y = y + AddRow(y, "  +" .. (#items - limit) .. " more", pal.mute, gps, nil, nil, 14)
        end
    end
    return y + 8
end

function Guide.ToggleTrainer(key)
    local db = DB()
    if type(db.trainerOpen) ~= "table" then
        db.trainerOpen = {}
    end
    db.trainerOpen[key] = not db.trainerOpen[key]
    Guide.Refresh()
end

local function BuildTrainers()
    local pal = Theme.GetPalette()
    local y = 4
    local list = ns.Services and ns.Services.List("trainer") or {}
    if #list == 0 then
        y = y + AddRow(y, "Visit a trainer to record them.", pal.mute, nil, nil, nil, 28)
        y = y + AddRow(y, "Groups stay collapsed until you open one.", pal.mute, nil, nil, nil, 16)
        return y
    end
    local db = DB()
    local groups, order = {}, {}
    for _, rec in ipairs(list) do
        local zone = rec.zone ~= "" and rec.zone or "Other"
        if not groups[zone] then
            groups[zone] = {}
            order[#order + 1] = zone
        end
        groups[zone][#groups[zone] + 1] = rec
    end
    for _, zone in ipairs(order) do
        local open = db.trainerOpen and db.trainerOpen[zone]
        local mark = open and "- " or "+ "
        y = y + AddRow(y, mark .. zone .. "  (" .. #groups[zone] .. ")", pal.gold, nil, nil, zone, 16)
        if open then
            for _, rec in ipairs(groups[zone]) do
                local gps = { mapID = rec.mapID, x = rec.x, y = rec.y, title = rec.name }
                y = y + AddRow(y, "  " .. rec.name, pal.ink, gps, nil, nil, 16)
                local spells = rec.spells or {}
                local limit = math_min(6, #spells)
                for i = 1, limit do
                    local sp = spells[i]
                    local line = sp.name
                    if sp.rank and sp.rank ~= "" then
                        line = line .. " (" .. sp.rank .. ")"
                    end
                    y = y + AddRow(y, "    " .. line, pal.dim, gps, nil, nil, 14)
                end
            end
        end
    end
    return y + 8
end

function Guide.Refresh()
    if not state.panel or not state.panel:IsShown() then
        return
    end
    HideRows()
    local tab = DB().guideTab or "quests"
    local height = 20
    if tab == "shops" then
        height = BuildShops()
    elseif tab == "trainers" then
        height = BuildTrainers()
    else
        height = BuildQuests()
    end
    state.child:SetHeight(math_max(40, height))
    for _, btn in ipairs(state.tabButtons or {}) do
        local pal = Theme.GetPalette()
        local on = btn._id == tab
        btn.text:SetTextColor((on and pal.gold or pal.ink)[1], (on and pal.gold or pal.ink)[2], (on and pal.gold or pal.ink)[3])
    end
end

local function SetTab(id)
    DB().guideTab = id
    Guide.Refresh()
end

local function ApplyPanelShown()
    local shown = DB().showGuidePanel ~= false
    if state.panel then
        state.panel:SetShown(shown)
    end
    if state.reopen then
        state.reopen:SetShown(not shown)
    end
    if state.collapse then
        state.collapse:SetShown(shown)
    end
    if shown then
        Guide.Refresh()
    end
end

function Guide.TogglePanel()
    DB().showGuidePanel = DB().showGuidePanel == false
    ApplyPanelShown()
end

local function ToggleShowItem(item)
    if item.locked then
        ns.Print("Quests to accept is not included. This map lists quests already in your log.")
        return
    end
    local db = DB()
    if item.key == "showQuests" then
        db.showQuests = db.showQuests == false
        if ns.Quests and db.showQuests then
            ns.Quests.Scan()
        end
    else
        db[item.key] = not db[item.key]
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
        if item.locked then
            on = false
        elseif item.key == "showQuests" then
            on = db.showQuests ~= false
        elseif item.key == "showOtherFaction" then
            on = db.showOtherFaction == true
        else
            on = db[item.key] ~= false
        end
        btn.check:SetShown(on)
        local pal = Theme.GetPalette()
        btn.text:SetTextColor((item.locked and pal.mute or pal.ink)[1], (item.locked and pal.mute or pal.ink)[2], (item.locked and pal.mute or pal.ink)[3])
    end
end

local function BuildShowMenu(parent)
    local menu = CreateFrame("Frame", nil, parent)
    menu:SetSize(188, 196)
    menu:SetFrameStrata("DIALOG")
    menu:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -8)
    menu:EnableMouse(true)
    Paint(menu)
    menu:Hide()
    state.showButtons = {}
    local title = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    title:SetPoint("TOPLEFT", 8, -6)
    title:SetText("Show on the map")
    for i, item in ipairs(SHOW_ITEMS) do
        local btn = CreateFrame("Button", nil, menu)
        btn:SetSize(172, 16)
        btn:SetPoint("TOPLEFT", 8, -22 - (i - 1) * 17)
        local check = btn:CreateTexture(nil, "ARTWORK")
        check:SetSize(12, 12)
        check:SetPoint("LEFT", 0, 0)
        check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        btn.check = check
        local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", 16, 0)
        text:SetText(item.locked and (item.label .. " (not included)") or item.label)
        btn.text = text
        btn._item = item
        btn:SetScript("OnClick", function()
            ToggleShowItem(item)
        end)
        state.showButtons[i] = btn
    end
    local settings = CreateFrame("Button", nil, menu)
    settings:SetSize(172, 16)
    settings:SetPoint("BOTTOMLEFT", 8, 6)
    local st = settings:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    st:SetPoint("LEFT", 0, 0)
    st:SetText("Settings...")
    settings:SetScript("OnClick", function()
        menu:Hide()
        if ns.Options then
            ns.Options.Toggle()
        end
    end)
    state.showMenu = menu
end

function Guide.Init(frame, viewport)
    if state.panel or not frame then
        return
    end
    local panel = CreateFrame("Frame", "XiusFlightMapGuide", frame)
    panel:SetWidth(PANEL_W)
    panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 2, 0)
    panel:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 2, 0)
    panel:SetFrameStrata(frame:GetFrameStrata())
    panel:EnableMouse(true)
    Paint(panel)
    state.panel = panel

    state.tabButtons = {}
    local prev
    for i, tab in ipairs(TABS) do
        local btn = CreateFrame("Button", nil, panel)
        btn:SetSize(78, 18)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 2, 0)
        else
            btn:SetPoint("TOPLEFT", panel, "TOPLEFT", 6, -6)
        end
        local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("CENTER")
        text:SetText(tab.label)
        btn.text = text
        btn._id = tab.id
        btn:SetScript("OnClick", function()
            SetTab(tab.id)
        end)
        state.tabButtons[i] = btn
        prev = btn
    end

    local scroll = CreateFrame("ScrollFrame", "XiusFlightMapGuideScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 4, -28)
    scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -24, 6)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(PANEL_W - 32, 40)
    scroll:SetScrollChild(child)
    state.scroll = scroll
    state.child = child

    local collapse = CreateFrame("Button", nil, panel)
    collapse:SetSize(16, 28)
    collapse:SetPoint("RIGHT", panel, "LEFT", 0, 0)
    local chev = collapse:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    chev:SetPoint("CENTER")
    chev:SetText(">")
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
    reopen:SetSize(18, 36)
    reopen:SetPoint("RIGHT", frame, "RIGHT", -2, 0)
    reopen:SetFrameLevel(viewport:GetFrameLevel() + 40)
    local rtext = reopen:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    rtext:SetPoint("CENTER")
    rtext:SetText("<")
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
    ApplyPanelShown()
    Guide.RefreshShowMenu()
end

function Guide.HideMenu()
    if state.showMenu then
        state.showMenu:Hide()
    end
end
