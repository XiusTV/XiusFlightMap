--[[
    Xius Flight Map — Settings window
    Default UI fonts and the map's own chrome. No font picker.
    Scrolls, so the shorter list of map and GPS choices stays readable.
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
    if ns.UI and ns.UI.ApplyTheme and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.UI.ApplyTheme()
    elseif ns.TilesRefresh then
        ns.TilesRefresh()
    end
    if ns.TileEngine and ns.TileEngine.ApplySeaStyle and ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then
        ns.TileEngine.ApplySeaStyle()
    end
    if ns.SeaDecor then
        ns.SeaDecor.Refresh()
    end
    if ns.Quests and DB().showQuests ~= false and ns.Quests.Scan then
        ns.Quests.Scan()
    end
    if ns.Overlays then
        ns.Overlays.Refresh()
    end
    if ns.GPS then
        ns.GPS.Update()
    end
    if ns.Guide then
        if ns.Guide.OnMapShown then
            ns.Guide.OnMapShown()
        else
            ns.Guide.Refresh()
        end
    end
end

local function AddCheck(parent, y, label, getter, setter)
    local btn = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    btn:SetSize(22, 22)
    btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 8, -y)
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
    text:SetPoint("TOPLEFT", parent, "TOPLEFT", 10, -y)
    text:SetText(label)
    y = y + 16
    local buttons = {}
    local x = 10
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
        f:SetSize(430, 500)
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        f:SetMovable(true)
        f:SetResizable(true)
        f:EnableMouse(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)
        f:SetClampedToScreen(true)
        if f.SetResizeBounds then
            f:SetResizeBounds(360, 320, 520, 680)
        elseif f.SetMinResize then
            f:SetMinResize(360, 320)
            f:SetMaxResize(520, 680)
        end
        local bg = f:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        f.bg = bg
        local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        title:SetPoint("TOP", 0, -12)
        title:SetText("Xius Flight Map")
        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)

        local scroll = CreateFrame("ScrollFrame", "XiusFlightMapOptionsScroll", f, "UIPanelScrollFrameTemplate")
        scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -32)
        scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 44)
        local child = CreateFrame("Frame", nil, scroll)
        child:SetSize(380, 40)
        scroll:SetScrollChild(child)
        f.child = child

        local grip = CreateFrame("Button", nil, f)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -4, 4)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetScript("OnMouseDown", function()
            f:StartSizing("BOTTOMRIGHT")
        end)
        grip:SetScript("OnMouseUp", function()
            f:StopMovingOrSizing()
        end)

        state.frame = f
        state.checks = {}

        local y = 4
        local function section(text)
            local fs = child:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            fs:SetPoint("TOPLEFT", 8, -y)
            fs:SetText(text)
            y = y + 18
        end
        local function check(label, getter, setter)
            local btn
            btn, y = AddCheck(child, y, label, getter, setter)
            state.checks[#state.checks + 1] = btn
        end
        local function choice(label, choices, getter, setter)
            local holder
            holder, y = AddChoice(child, y, label, choices, getter, setter)
            state.checks[#state.checks + 1] = holder
        end

        section("Map")
        choice("Sea", {
            { value = "parchment", text = "Parchment", w = 90 },
            { value = "painted", text = "Painted", w = 80 },
        }, function()
            return DB().seaStyle or "parchment"
        end, function(v)
            DB().seaStyle = v
        end)
        check("Sea decorations", function() return DB().showSeaDecor ~= false end, function(v) DB().showSeaDecor = v end)
        check("Flight point names", function() return DB().showLabels ~= false end, function(v) DB().showLabels = v end)
        check("Flight routes", function() return DB().showRoutes ~= false end, function(v) DB().showRoutes = v end)
        check("Boats, zeppelins, and tram", function() return DB().showTransit ~= false end, function(v) DB().showTransit = v end)
        check("Quest markers", function() return DB().showQuests ~= false end, function(v)
            DB().showQuests = v
        end)
        check("In-flight timer", function() return DB().showFlightTimer ~= false end, function(v) DB().showFlightTimer = v end)
        check("Player arrow", function() return DB().showPlayerArrow ~= false end, function(v) DB().showPlayerArrow = v end)
        choice("Player arrow size", {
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
        check("Coordinates", function() return DB().showCoords ~= false end, function(v) DB().showCoords = v end)
        check("Follow player", function() return DB().followPlayer == true end, function(v)
            DB().followPlayer = v
            if ns.State then
                ns.State.followUnit = v and "player" or nil
            end
        end)
        check("Click the arrow or a group member to follow", function() return DB().followOnClick ~= false end, function(v) DB().followOnClick = v end)
        check("Open centered on you", function() return DB().openOnPlayer == true end, function(v) DB().openOnPlayer = v end)
        check("Place names", function() return DB().showPlaceNames ~= false end, function(v) DB().showPlaceNames = v end)
        check("Zoom readout", function() return DB().showZoom ~= false end, function(v) DB().showZoom = v end)
        choice("Wheel zoom step", {
            { value = 1.15, text = "Small", w = 60 },
            { value = 1.25, text = "Normal", w = 64 },
            { value = 1.4, text = "Large", w = 60 },
        }, function()
            return DB().zoomStep or 1.25
        end, function(v)
            DB().zoomStep = v
        end)
        check("Zoom to current flight master on open", function() return DB().centerOnCurrent == true end, function(v) DB().centerOnCurrent = v end)
        choice("Opacity in combat", {
            { value = 1, text = "100%", w = 52 },
            { value = 0.7, text = "70%", w = 52 },
            { value = 0.4, text = "40%", w = 52 },
        }, function()
            return DB().combatOpacity or 1
        end, function(v)
            DB().combatOpacity = v
        end)

        section("List")
        check("Show the side list", function() return DB().showGuidePanel ~= false end, function(v) DB().showGuidePanel = v end)
        check("Quest list: this zone only", function() return DB().questsThisZoneOnly == true end, function(v) DB().questsThisZoneOnly = v end)

        section("GPS")
        check("Enable GPS", function() return DB().gpsEnabled ~= false end, function(v) DB().gpsEnabled = v end)
        check("Waypoint arrow", function() return DB().gpsArrow ~= false end, function(v) DB().gpsArrow = v end)
        choice("GPS arrow size", {
            { value = 0.8, text = "Small", w = 60 },
            { value = 1, text = "Normal", w = 64 },
            { value = 1.4, text = "Large", w = 60 },
        }, function()
            return DB().gpsArrowScale or 1
        end, function(v)
            DB().gpsArrowScale = v
        end)
        check("Distance popup", function() return DB().gpsPopup ~= false end, function(v) DB().gpsPopup = v end)
        choice("Distance popup size", {
            { value = 0.85, text = "Small", w = 60 },
            { value = 1, text = "Normal", w = 64 },
            { value = 1.25, text = "Large", w = 60 },
        }, function()
            return DB().gpsPopupScale or 1
        end, function(v)
            DB().gpsPopupScale = v
        end)
        check("Clear GPS on arrival", function() return DB().gpsAutoClear ~= false end, function(v) DB().gpsAutoClear = v end)
        choice("Arrive within", {
            { value = 8, text = "8 yd", w = 52 },
            { value = 12, text = "12 yd", w = 52 },
            { value = 20, text = "20 yd", w = 52 },
            { value = 30, text = "30 yd", w = 52 },
        }, function()
            return DB().gpsArriveYards or 12
        end, function(v)
            DB().gpsArriveYards = v
        end)
        check("Route line on the map", function() return DB().gpsRouteLine ~= false end, function(v) DB().gpsRouteLine = v end)
        check("Lock GPS arrow", function() return DB().gpsLockArrow == true end, function(v) DB().gpsLockArrow = v end)
        check("Lock distance popup", function() return DB().gpsLockPopup == true end, function(v) DB().gpsLockPopup = v end)

        child:SetHeight(y + 8)

        local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        reset:SetSize(140, 22)
        reset:SetPoint("BOTTOMLEFT", 12, 12)
        reset:SetText("Reset GPS arrow")
        reset:SetScript("OnClick", function()
            if ns.GPS then
                ns.GPS.ResetArrow()
            end
        end)
        local done = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        done:SetSize(80, 22)
        done:SetPoint("BOTTOMRIGHT", -24, 12)
        done:SetText("Close")
        done:SetScript("OnClick", function()
            f:Hide()
        end)
    end

    local pal = Theme.GetPalette()
    f.bg:SetColorTexture(pal.backing[1], pal.backing[2], pal.backing[3], 0.96)
    for _, item in ipairs(state.checks) do
        if item._refresh then
            item._refresh()
        end
    end
    f:Show()
end
