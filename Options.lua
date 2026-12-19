--[[
    Xius Flight Map — Settings window
    Default UI fonts and the map's own chrome. No font picker.
]]

local _, ns = ...

local ipairs = ipairs
local CreateFrame = CreateFrame
local UIParent = UIParent

local Theme = ns.Theme
local Options = {}
ns.Options = Options

local state = { frame = nil }

local function DB()
    return ns.db or ns.InitDB()
end

local function RefreshMap()
    if ns.TilesRefresh then
        ns.TilesRefresh()
    end
    if ns.TileEngine and ns.TileEngine.ApplySeaStyle and ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.TileEngine.ApplySeaStyle()
        if ns.UI.ResetView then
            ns.UI.ResetView(true, false)
        end
    end
    if ns.SeaDecor then
        ns.SeaDecor.Refresh()
    end
    if ns.Overlays then
        ns.Overlays.Refresh()
    end
    if ns.GPS then
        ns.GPS.Update()
    end
    if ns.Guide then
        ns.Guide.Refresh()
    end
end

local function AddCheck(parent, y, label, getter, setter)
    local btn = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    btn:SetSize(22, 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 16, -y)
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("LEFT", btn, "RIGHT", 2, 0)
    text:SetText(label)
    btn:SetChecked(getter() and true or false)
    btn:SetScript("OnClick", function(self)
        setter(self:GetChecked() and true or false)
        RefreshMap()
    end)
    btn._refresh = function()
        btn:SetChecked(getter() and true or false)
    end
    return btn, y + 22
end

local function AddChoice(parent, y, label, choices, getter, setter)
    local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", 18, -y)
    text:SetText(label)
    y = y + 16
    local buttons = {}
    local x = 18
    for _, choice in ipairs(choices) do
        local btn = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        btn:SetSize(choice.w or 72, 20)
        btn:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
        btn:SetText(choice.text)
        btn:SetScript("OnClick", function()
            setter(choice.value)
            for _, other in ipairs(buttons) do
                other:SetEnabled(other._value ~= choice.value)
            end
            RefreshMap()
        end)
        btn._value = choice.value
        buttons[#buttons + 1] = btn
        x = x + (choice.w or 72) + 4
    end
    local holder = { buttons = buttons, getter = getter }
    holder._refresh = function()
        local cur = getter()
        for _, btn in ipairs(buttons) do
            btn:SetEnabled(btn._value ~= cur)
        end
    end
    return holder, y + 26
end

function Options.Toggle()
    local f = state.frame
    if f and f:IsShown() then
        f:Hide()
        return
    end
    if not f then
        f = CreateFrame("Frame", "XiusFlightMapOptions", UIParent)
        f:SetSize(420, 520)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        f.bg = bg
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -12)
        title:SetText("Xius Flight Map")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)
        state.frame = f
        state.checks = {}

        local y = 36
        local function section(text)
            local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            fs:SetPoint("TOPLEFT", 16, -y)
            fs:SetText(text)
            y = y + 18
        end
        local function check(label, getter, setter)
            local btn
            btn, y = AddCheck(f, y, label, getter, setter)
            state.checks[#state.checks + 1] = btn
        end

        section("Map")
        local sea
        sea, y = AddChoice(f, y, "Sea", {
            { value = "parchment", text = "Parchment", w = 90 },
            { value = "painted", text = "Painted", w = 80 },
        }, function()
            return DB().seaStyle or "parchment"
        end, function(v)
            DB().seaStyle = v
        end)
        state.checks[#state.checks + 1] = sea
        check("Sea decorations", function() return DB().showSeaDecor ~= false end, function(v) DB().showSeaDecor = v end)
        check("Player arrow", function() return DB().showPlayerArrow ~= false end, function(v) DB().showPlayerArrow = v end)
        local arrow
        arrow, y = AddChoice(f, y, "Player arrow size", {
            { value = 1, text = "100%", w = 52 },
            { value = 1.5, text = "150%", w = 52 },
            { value = 2, text = "200%", w = 52 },
            { value = 2.5, text = "250%", w = 52 },
            { value = 3, text = "300%", w = 52 },
        }, function()
            return DB().playerArrowScale or 1
        end, function(v)
            DB().playerArrowScale = v
        end)
        state.checks[#state.checks + 1] = arrow
        check("Coordinates", function() return DB().showCoords ~= false end, function(v) DB().showCoords = v end)
        check("Follow player", function() return DB().followPlayer == true end, function(v) DB().followPlayer = v end)
        check("Quest list: this zone only", function() return DB().questsThisZoneOnly == true end, function(v) DB().questsThisZoneOnly = v end)

        section("GPS")
        check("Enable GPS", function() return DB().gpsEnabled ~= false end, function(v) DB().gpsEnabled = v end)
        check("Waypoint arrow", function() return DB().gpsArrow ~= false end, function(v) DB().gpsArrow = v end)
        local gpsSize
        gpsSize, y = AddChoice(f, y, "GPS arrow size", {
            { value = 0.8, text = "Small", w = 60 },
            { value = 1, text = "Normal", w = 64 },
            { value = 1.4, text = "Large", w = 60 },
        }, function()
            return DB().gpsArrowScale or 1
        end, function(v)
            DB().gpsArrowScale = v
        end)
        state.checks[#state.checks + 1] = gpsSize
        check("Distance popup", function() return DB().gpsPopup ~= false end, function(v) DB().gpsPopup = v end)
        check("Clear GPS on arrival", function() return DB().gpsAutoClear ~= false end, function(v) DB().gpsAutoClear = v end)
        check("Route line on the map", function() return DB().gpsRouteLine ~= false end, function(v) DB().gpsRouteLine = v end)
        check("Lock GPS arrow", function() return DB().gpsLockArrow == true end, function(v) DB().gpsLockArrow = v end)

        local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        reset:SetSize(140, 22)
        reset:SetPoint("BOTTOMLEFT", 16, 14)
        reset:SetText("Reset GPS arrow")
        reset:SetScript("OnClick", function()
            if ns.GPS then
                ns.GPS.ResetArrow()
            end
        end)
        local combat = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        combat:SetSize(160, 22)
        combat:SetPoint("LEFT", reset, "RIGHT", 8, 0)
        combat:SetText("Combat opacity 70%")
        combat:SetScript("OnClick", function()
            local db = DB()
            if (db.combatOpacity or 1) > 0.85 then
                db.combatOpacity = 0.7
                combat:SetText("Combat opacity 100%")
            else
                db.combatOpacity = 1
                combat:SetText("Combat opacity 70%")
            end
        end)
        state.combatBtn = combat
    end

    local pal = Theme.GetPalette()
    f.bg:SetColorTexture(pal.backing[1], pal.backing[2], pal.backing[3], 0.96)
    for _, item in ipairs(state.checks) do
        if item._refresh then
            item._refresh()
        end
    end
    if state.combatBtn then
        state.combatBtn:SetText(((DB().combatOpacity or 1) > 0.85) and "Combat opacity 70%" or "Combat opacity 100%")
    end
    f:Show()
end
