--[[
    Xius Maps — Flight — Flight Duration Estimates, Live Recording & In-Flight HUD
    Learns real hop times into SavedVariables and shows countdown while on taxi.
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
local math_sqrt = math.sqrt
local string_format = string.format
local GetTime = GetTime
local time = time
local CreateFrame = CreateFrame
local UIParent = UIParent
local GameTooltip = GameTooltip

local Safe = ns.Safe
local Data = ns.Data
local Theme = ns.Theme
local FT = {}
ns.FlightTimes = FT

local FLY_SPEED = 30
local CANVAS_YARDS = 28
local PENDING_TIMEOUT = 6.0
local BAR_W, BAR_H = 300, 46

local state = {
    phase = "IDLE",
    flight = nil,
    fade = 0,
    fadeTarget = 0,
    lastPreparedAt = 0,
    currentName = nil,
    hud = nil,
}

local function ShortName(name)
    name = Safe.String(name, "") or ""
    if name == "" then
        return ""
    end
    local s = name:match("^[^,]+") or name
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function FT.FormatDuration(sec)
    sec = math_max(0, math_floor((Safe.Number(sec, 0) or 0) + 0.5))
    local m = math_floor(sec / 60)
    local s = sec % 60
    if m > 0 then
        return string_format("%dm %02ds", m, s)
    end
    return string_format("%ds", s)
end

local function TimeKey(a, b)
    a = Safe.String(a)
    b = Safe.String(b)
    if not (a and b and a ~= "" and b ~= "") then
        return nil
    end
    return a .. "|" .. b
end

function FT.GetSaved(fromName, toName)
    local key = TimeKey(fromName, toName)
    if not key then
        return nil
    end
    local db = ns.flightDB
    local times = db and db.flightTimes
    if type(times) ~= "table" then
        return nil
    end
    local sec = Safe.Number(times[key])
    if sec and sec > 0 then
        return sec
    end
    return nil
end

function FT.SaveMeasured(fromName, toName, secs)
    secs = math_floor((Safe.Number(secs, 0) or 0) + 0.5)
    if secs < 4 then
        return
    end
    local key = TimeKey(fromName, toName)
    if not key then
        return
    end
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
    if type(db.flightTimes) ~= "table" then
        db.flightTimes = {}
    end
    db.flightTimes[key] = secs
end

local function PersistActive(f)
    local db = ns.flightDB
    if not db then
        return
    end
    if not f then
        db.activeFlight = nil
        return
    end
    db.activeFlight = {
        fromName = f.fromName,
        toName = f.toName,
        duration = f.duration,
        measured = f.measured and true or false,
        hops = f.hops,
        hopChain = type(f.hopChain) == "table" and f.hopChain or nil,
        stops = f.stops,
        startEpoch = f.startEpoch,
        earlyLanding = f.earlyLanding and true or false,
    }
end

local function EstimateLegSeconds(n1, n2)
    if not n1 or not n2 or not n1.cx or not n1.cy or not n2.cx or not n2.cy then
        return nil
    end
    local dx = n1.cx - n2.cx
    local dy = n1.cy - n2.cy
    local yards = math_sqrt(dx * dx + dy * dy) * CANVAS_YARDS
    if yards < 1 then
        return nil
    end
    return yards / FLY_SPEED
end

-- Sum measured or estimated hop times along TaxiGetNodeSlot path.
function FT.GetRouteSummary(node, bySlot)
    if not node or node.kind ~= "REACHABLE" or type(GetNumRoutes) ~= "function" then
        return nil, false, nil
    end
    local slot = Safe.Number(node.slot)
    if not slot then
        return nil, false, nil
    end
    local okH, hops = pcall(GetNumRoutes, slot)
    hops = okH and Safe.Number(hops, 0) or 0
    if hops <= 0 or hops >= 50 then
        return nil, false, nil
    end

    bySlot = bySlot or (ns.State and ns.State.bySlot) or {}
    local total = 0
    local hasAny = false
    local allMeasured = true
    local stops = {}

    for h = 1, hops do
        local s1, s2
        if type(TaxiGetNodeSlot) == "function" then
            local ok1, a = pcall(TaxiGetNodeSlot, slot, h, true)
            local ok2, b = pcall(TaxiGetNodeSlot, slot, h, false)
            s1 = ok1 and Safe.Number(a) or nil
            s2 = ok2 and Safe.Number(b) or nil
        end
        local n1 = s1 and bySlot[s1] or nil
        local n2 = s2 and bySlot[s2] or nil
        if h > 1 and n1 then
            stops[#stops + 1] = {
                name = ShortName(n1.name),
                eta = hasAny and total or nil,
            }
        end
        if n1 and n2 then
            local measured = FT.GetSaved(n1.name, n2.name)
            if measured then
                total = total + measured
                hasAny = true
            else
                allMeasured = false
                local est = EstimateLegSeconds(n1, n2)
                if est then
                    total = total + est
                    hasAny = true
                end
            end
        end
    end

    -- Prefer a saved full-route measurement when available.
    local origin
    for _, n in pairs(bySlot) do
        if n.kind == "CURRENT" then
            origin = n
            break
        end
    end
    if origin and node then
        local direct = FT.GetSaved(origin.name, node.name)
        if direct and direct > 0 then
            return direct, true, stops
        end
    end

    if not hasAny or total <= 0 then
        return nil, false, stops
    end
    return total, allMeasured, stops
end

---------------------------------------------------------------------------
-- In-flight HUD (texture-only chrome — no BackdropTemplate)
---------------------------------------------------------------------------

local function PaintHudBox(frame, r, g, b, a)
    if not frame._fill then
        frame._fill = frame:CreateTexture(nil, "BACKGROUND")
        frame._fill:SetAllPoints()
        frame._edges = {}
        local specs = {
            { "TOPLEFT", "TOPRIGHT", true },
            { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false },
            { "TOPRIGHT", "BOTTOMRIGHT", false },
        }
        for i, sp in ipairs(specs) do
            local line = frame:CreateTexture(nil, "BORDER")
            line:SetPoint(sp[1], frame, sp[1], 0, 0)
            line:SetPoint(sp[2], frame, sp[2], 0, 0)
            if sp[3] then
                line:SetHeight(1)
            else
                line:SetWidth(1)
            end
            frame._edges[i] = line
        end
    end
    frame._fill:SetColorTexture(r, g, b, a or 1)
    for i = 1, 4 do
        frame._edges[i]:SetColorTexture(0.72, 0.58, 0.28, 0.95)
    end
end

local function ApplyHudPos()
    local hud = state.hud
    if not hud then
        return
    end
    hud:ClearAllPoints()
    local pos = ns.flightDB and ns.flightDB.flightTimerPos
    if type(pos) == "table" and pos[1] and pos[3] and pos[4] then
        hud:SetPoint(pos[1], UIParent, pos[2] or pos[1], pos[3], pos[4])
    else
        hud:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 180)
    end
end

local function EnsureHud()
    if state.hud then
        return state.hud
    end
    local hud = CreateFrame("Frame", "XiusMapsFlightTimer", UIParent)
    hud:SetSize(BAR_W, BAR_H)
    hud:SetFrameStrata("HIGH")
    hud:SetFrameLevel(80)
    hud:SetClampedToScreen(true)
    hud:SetMovable(true)
    hud:EnableMouse(true)
    hud:RegisterForDrag("LeftButton")
    PaintHudBox(hud, 0.06, 0.06, 0.08, 0.92)

    local icon = hud:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", hud, "LEFT", 8, 0)
    icon:SetTexture("Interface\\Icons\\Ability_Mount_Wyvern_01")
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    hud.icon = icon

    local timeFS = hud:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    timeFS:SetPoint("TOPRIGHT", hud, "TOPRIGHT", -10, -6)
    timeFS:SetJustifyH("RIGHT")
    timeFS:SetTextColor(1.0, 0.88, 0.36, 1)
    hud.timeFS = timeFS

    local destFS = hud:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    destFS:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, 2)
    destFS:SetPoint("RIGHT", timeFS, "LEFT", -8, 0)
    destFS:SetJustifyH("LEFT")
    destFS:SetWordWrap(false)
    destFS:SetTextColor(0.96, 0.94, 0.88, 1)
    hud.destFS = destFS

    local barBg = CreateFrame("Frame", nil, hud)
    barBg:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, -1)
    barBg:SetPoint("BOTTOMRIGHT", hud, "BOTTOMRIGHT", -10, 8)
    barBg:SetHeight(14)
    local barFillBg = barBg:CreateTexture(nil, "BACKGROUND")
    barFillBg:SetAllPoints()
    barFillBg:SetColorTexture(0.02, 0.02, 0.03, 0.95)

    local bar = CreateFrame("StatusBar", nil, barBg)
    bar:SetPoint("TOPLEFT", barBg, "TOPLEFT", 1, -1)
    bar:SetPoint("BOTTOMRIGHT", barBg, "BOTTOMRIGHT", -1, 1)
    bar:SetStatusBarTexture(Data.WHITE)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    bar:SetStatusBarColor(0.22, 0.78, 0.30, 1)
    hud.bar = bar

    local subFS = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subFS:SetPoint("CENTER", bar, "CENTER", 0, 0)
    subFS:SetTextColor(0.95, 0.95, 0.95, 0.95)
    hud.subFS = subFS

    hud:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    hud:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
        local ok, p, _, rp, x, y = pcall(self.GetPoint, self, 1)
        p = ok and Safe.String(p) or nil
        rp = ok and Safe.String(rp) or nil
        x = ok and Safe.Number(x) or nil
        y = ok and Safe.Number(y) or nil
        if p and x and y then
            db.flightTimerPos = { p, rp or p, math_floor(x + 0.5), math_floor(y + 0.5) }
        end
    end)
    hud:SetScript("OnEnter", function(self)
        local f = state.flight
        if not f then
            return
        end
        local pal = Theme.GetPalette()
        GameTooltip:SetOwner(self, "ANCHOR_TOP", 0, 6)
        GameTooltip:SetText(f.toName or "In Flight", pal.gold[1], pal.gold[2], pal.gold[3])
        if f.fromName then
            GameTooltip:AddLine(ShortName(f.fromName) .. "  ->  " .. ShortName(f.toName), pal.ink[1], pal.ink[2], pal.ink[3])
        end
        if f.duration and f.duration > 0 then
            local elapsed = math_max(0, GetTime() - (f.startTime or GetTime()))
            local rem = math_max(0, f.duration - elapsed)
            local kind = f.measured and "Measured" or "Estimated"
            GameTooltip:AddDoubleLine(kind, FT.FormatDuration(rem) .. " / " .. FT.FormatDuration(f.duration),
                pal.dim[1], pal.dim[2], pal.dim[3], 1, 1, 1)
        end
        GameTooltip:AddLine("Drag to move  |  Right-click resets position", pal.blue[1], pal.blue[2], pal.blue[3])
        GameTooltip:Show()
    end)
    hud:SetScript("OnLeave", function()
        GameTooltip:Hide()
    end)
    hud:SetScript("OnMouseUp", function(_, button)
        if button == "RightButton" then
            local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
            db.flightTimerPos = nil
            ApplyHudPos()
        end
    end)

    ApplyHudPos()
    hud:SetAlpha(0)
    hud:Hide()
    state.hud = hud
    return hud
end

local function UpdateHudVisuals(now)
    local hud = state.hud
    local f = state.flight
    if not hud or not f then
        return
    end
    local destTitle = ShortName(f.toName)
    hud.destFS:SetText(destTitle ~= "" and destTitle or "In Flight")
    local elapsed = math_max(0, now - (f.startTime or now))
    local dur = f.duration
    if dur and dur > 0 then
        local rem = dur - elapsed
        local pct = math_min(1, math_max(0, elapsed / dur))
        hud.bar:SetValue(pct)
        if rem > 0.4 then
            local prefix = f.measured and "" or "~"
            hud.timeFS:SetText(prefix .. FT.FormatDuration(rem))
            hud.timeFS:SetTextColor(1.0, 0.88, 0.36, 1)
            hud.bar:SetStatusBarColor(0.22, 0.78, 0.30, 1)
            hud.subFS:SetText("")
        else
            hud.timeFS:SetText("Arriving")
            hud.timeFS:SetTextColor(0.45, 0.98, 0.55, 1)
            hud.bar:SetStatusBarColor(0.35, 0.90, 0.40, 1)
            hud.subFS:SetText("")
        end
        if f.stops and #f.stops > 0 and rem > 0.4 then
            for _, stop in ipairs(f.stops) do
                if stop.eta and stop.eta > elapsed + 1 then
                    hud.subFS:SetText("Next: " .. (stop.name or "") .. "  " .. FT.FormatDuration(stop.eta - elapsed))
                    break
                end
            end
        end
    else
        hud.bar:SetValue(1)
        hud.bar:SetStatusBarColor(0.22, 0.78, 0.30, 0.45)
        hud.timeFS:SetText(FT.FormatDuration(elapsed))
        hud.timeFS:SetTextColor(0.75, 0.88, 1.0, 1)
        hud.subFS:SetText("Timing…")
    end
end

local driver = CreateFrame("Frame")

local function FinishFlight(save)
    local f = state.flight
    if save and f and not f.earlyLanding and f.startTime then
        local actual = GetTime() - f.startTime
        if actual >= 4 then
            FT.SaveMeasured(f.fromName, f.toName, actual)
        end
    end
    PersistActive(nil)
    state.phase = "IDLE"
    state.flight = nil
    state.fadeTarget = 0
end

local function OnDriver(_, elapsed)
    elapsed = math_min(Safe.Number(elapsed, 0.016) or 0.016, 0.1)
    local now = GetTime()
    local f = state.flight
    local db = ns.flightDB

    if state.phase == "PENDING" and f then
        if (now - (state.lastTaxiPoll or 0)) >= 0.10 then
            state.lastTaxiPoll = now
            local onTaxi = false
            if type(UnitOnTaxi) == "function" then
                local ok, v = pcall(UnitOnTaxi, "player")
                onTaxi = ok and not Safe.IsSecret(v) and v and true or false
            end
            if onTaxi then
                state.phase = "FLYING"
                f.startTime = now
                f.startEpoch = time()
                PersistActive(f)
                if not db or db.showFlightTimer ~= false then
                    EnsureHud()
                    state.hud:Show()
                    state.fadeTarget = 1
                end
            elseif now - (f.requestedAt or now) > PENDING_TIMEOUT then
                state.phase = "IDLE"
                state.flight = nil
                state.fadeTarget = 0
            end
        end
    elseif state.phase == "FLYING" and f then
        local onTaxi = true
        if (now - (state.lastHudTick or 0)) >= 0.10 then
            state.lastHudTick = now
            if type(UnitOnTaxi) == "function" then
                local ok, v = pcall(UnitOnTaxi, "player")
                if ok and not Safe.IsSecret(v) then
                    onTaxi = v and true or false
                end
            end
            if not onTaxi then
                FinishFlight(true)
            elseif not db or db.showFlightTimer ~= false then
                EnsureHud()
                if not state.hud:IsShown() then
                    state.hud:Show()
                end
                state.fadeTarget = 1
                UpdateHudVisuals(now)
            else
                state.fadeTarget = 0
            end
        end
    end

    local hud = state.hud
    if hud then
        if state.fade ~= state.fadeTarget then
            local step = elapsed * 5
            if state.fade < state.fadeTarget then
                state.fade = math_min(state.fadeTarget, state.fade + step)
            else
                state.fade = math_max(state.fadeTarget, state.fade - step)
            end
            hud:SetAlpha(state.fade)
            if state.fade <= 0 and state.fadeTarget == 0 then
                hud:Hide()
                if state.phase == "IDLE" then
                    driver:SetScript("OnUpdate", nil)
                end
            end
        elseif state.phase == "IDLE" and state.fade <= 0 then
            hud:Hide()
            driver:SetScript("OnUpdate", nil)
        end
    elseif state.phase == "IDLE" then
        driver:SetScript("OnUpdate", nil)
    end
end

function FT.PrepareFlight(info)
    if type(info) ~= "table" then
        return
    end
    local now = GetTime()
    state.lastPreparedAt = now
    local dur = Safe.Number(info.duration)
    local measured = info.measured and true or false
    local saved = FT.GetSaved(info.fromName, info.toName)
    if saved and saved > 0 then
        dur = saved
        measured = true
    end
    state.flight = {
        fromName = info.fromName or state.currentName,
        toName = info.toName,
        duration = dur,
        measured = measured,
        hops = info.hops,
        hopChain = type(info.hopChain) == "table" and info.hopChain or nil,
        stops = info.stops,
        requestedAt = now,
        earlyLanding = false,
    }
    state.phase = "PENDING"
    driver:SetScript("OnUpdate", OnDriver)
end

function FT.IsFlying()
    return state.phase == "FLYING" and state.flight ~= nil
end

function FT.GetPhase()
    return state.phase
end

-- Progress for map overlay: fraction along full multi-hop curve, plus hop names.
function FT.GetMapProgress()
    local f = state.flight
    if not f or (state.phase ~= "FLYING" and state.phase ~= "PENDING") then
        return nil
    end
    local frac
    if state.phase == "FLYING" and f.startTime and Safe.Number(f.duration) and f.duration > 0 then
        local elapsed = GetTime() - f.startTime
        frac = math_min(1, math_max(0, elapsed / f.duration))
    elseif state.phase == "PENDING" then
        frac = 0
    end
    return {
        fromName = f.fromName,
        toName = f.toName,
        hopChain = f.hopChain,
        stops = f.stops,
        frac = frac,
        phase = state.phase,
    }
end

function FT.CaptureCurrentNode()
    if not (type(NumTaxiNodes) == "function" and type(TaxiNodeGetType) == "function" and type(TaxiNodeName) == "function") then
        return
    end
    local okN, num = pcall(NumTaxiNodes)
    num = okN and Safe.Number(num, 0) or 0
    for i = 1, num do
        local okT, typ = pcall(TaxiNodeGetType, i)
        typ = okT and Safe.String(typ) or nil
        if typ == "CURRENT" then
            local okNm, nm = pcall(TaxiNodeName, i)
            state.currentName = okNm and Safe.String(nm) or nil
            return
        end
    end
end

local function OnTakeTaxiNode(slot)
    local now = GetTime()
    if (now - state.lastPreparedAt) < 0.25 and state.phase == "PENDING" then
        return
    end
    slot = Safe.Number(slot)
    local toName
    if slot and type(TaxiNodeName) == "function" then
        local ok, nm = pcall(TaxiNodeName, slot)
        toName = ok and Safe.String(nm) or nil
    end
    local hops
    if slot and type(GetNumRoutes) == "function" then
        local ok, h = pcall(GetNumRoutes, slot)
        hops = ok and Safe.Number(h) or nil
    end
    local node = slot and ns.State and ns.State.bySlot and ns.State.bySlot[slot] or nil
    local dur, measured, stops
    local hopChain
    if node then
        dur, measured, stops = FT.GetRouteSummary(node, ns.State.bySlot)
        hopChain = {}
        for _, hop in ipairs(node.hops or {}) do
            local a = ns.State.bySlot[hop[1]]
            local b = ns.State.bySlot[hop[2]]
            if a and b then
                hopChain[#hopChain + 1] = { a.name, b.name }
            end
        end
        if #hopChain == 0 then
            hopChain = nil
        end
    end
    if not dur then
        local saved = FT.GetSaved(state.currentName, toName)
        if saved then
            dur = saved
            measured = true
        end
    end
    FT.PrepareFlight({
        fromName = state.currentName,
        toName = toName,
        duration = dur,
        measured = measured,
        hops = hops,
        hopChain = hopChain,
        stops = stops,
    })
end

local function RestoreAfterReload()
    local onTaxi = false
    if type(UnitOnTaxi) == "function" then
        local ok, v = pcall(UnitOnTaxi, "player")
        onTaxi = ok and not Safe.IsSecret(v) and v and true or false
    end
    if not onTaxi then
        PersistActive(nil)
        return
    end
    local saved = ns.flightDB and ns.flightDB.activeFlight
    if type(saved) ~= "table" then
        return
    end
    local startEpoch = Safe.Number(saved.startEpoch)
    if not startEpoch then
        return
    end
    local elapsed = math_max(0, time() - startEpoch)
    if elapsed > 1800 then
        PersistActive(nil)
        return
    end
    state.flight = {
        fromName = Safe.String(saved.fromName),
        toName = Safe.String(saved.toName),
        duration = Safe.Number(saved.duration),
        measured = saved.measured and true or false,
        hops = Safe.Number(saved.hops),
        hopChain = type(saved.hopChain) == "table" and saved.hopChain or nil,
        stops = type(saved.stops) == "table" and saved.stops or nil,
        startTime = GetTime() - elapsed,
        startEpoch = saved.startEpoch,
        earlyLanding = saved.earlyLanding and true or false,
    }
    state.phase = "FLYING"
    if not ns.flightDB or ns.flightDB.showFlightTimer ~= false then
        EnsureHud()
        state.hud:Show()
        state.fadeTarget = 1
    end
    driver:SetScript("OnUpdate", OnDriver)
end

function FT.Init()
    local ev = CreateFrame("Frame")
    ev:RegisterEvent("PLAYER_CONTROL_LOST")
    ev:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_CONTROL_LOST" then
            if state.phase == "IDLE" and C_Timer and C_Timer.After then
                C_Timer.After(0.2, function()
                    if state.phase ~= "IDLE" then
                        return
                    end
                    local onTaxi = false
                    if type(UnitOnTaxi) == "function" then
                        local ok, v = pcall(UnitOnTaxi, "player")
                        onTaxi = ok and not Safe.IsSecret(v) and v and true or false
                    end
                    if onTaxi then
                        FT.PrepareFlight({
                            fromName = state.currentName,
                            toName = "Destination",
                        })
                    end
                end)
            end
        end
    end)
    if type(TakeTaxiNode) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc("TakeTaxiNode", OnTakeTaxiNode)
    end
    if type(TaxiRequestEarlyLanding) == "function" and type(hooksecurefunc) == "function" then
        hooksecurefunc("TaxiRequestEarlyLanding", function()
            if state.flight and (state.phase == "FLYING" or state.phase == "PENDING") then
                state.flight.earlyLanding = true
                PersistActive(state.flight)
            end
        end)
    end
    RestoreAfterReload()
end
