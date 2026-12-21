--[[
    Xius Maps — Flight — Dungeon/Raid Entrances & Unknown Flight Points
    Projects clickable dungeon/raid portals and undiscovered Forever flight nodes
    onto the Flight Map viewport.
]]

local _, ns = ...

local type = type
local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local math_floor = math.floor
local format = string.format

local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local UnitFactionGroup = UnitFactionGroup

local Safe = ns.Safe
local Tiles = ns.TileEngine
local Extras = {}
ns.FlightExtras = Extras

local PORTAL_FALLBACK = ns.Data.OCEAN_ROOT .. "maelstrom1.blp"
local DUNGEON_SIZE = 18
local UNKNOWN_SIZE = 15

local layer
local dungeonPool = {}
local unknownPool = {}

local function NormName(name)
    if type(name) ~= "string" then
        return nil
    end
    local s = name:lower():gsub("^%s+", ""):gsub("%s+$", "")
    local comma = s:find(",", 1, true)
    if comma and comma > 1 then
        s = s:sub(1, comma - 1):gsub("%s+$", "")
    end
    return s
end

local SIDES = { Neutral = 0, Horde = 1, Alliance = 2 }

local function NodeServesPlayer(node, playerFaction)
    local f = Safe.Number(node.faction)
    if f ~= nil then
        return f == SIDES.Neutral or (f == SIDES.Alliance and playerFaction == "Alliance") or (f == SIDES.Horde and playerFaction == "Horde")
    end
    local atlas = Safe.String(node.atlasName, "") or ""
    if atlas:find("Alliance", 1, true) then
        return playerFaction == "Alliance"
    elseif atlas:find("Horde", 1, true) then
        return playerFaction == "Horde"
    end
    return true
end

local function TaxiXY(node)
    local pos = node and node.position
    if not pos or Safe.IsSecret(pos) then
        return nil, nil
    end
    local u, v = Safe.Number(pos.x), Safe.Number(pos.y)
    if (not u or not v) and pos.GetXY then
        local ok, x, y = pcall(pos.GetXY, pos)
        if ok then
            u = Safe.Number(x)
            v = Safe.Number(y)
        end
    end
    return u, v
end

-- Discovery comes from the game, not from whether the node is on the current taxi list.
-- Returns undiscovered nodes and whether the taxi API answered.
local function CollectUndiscovered()
    local out = {}
    if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then
        return out, false
    end
    local maps
    if ns.State and ns.State.viewMode == "world" then
        maps = { 1415, 1414 }
    else
        maps = { (ns.State and ns.State.continentID) or 1415 }
    end
    local playerFaction = Safe.String(UnitFactionGroup and UnitFactionGroup("player"), "Alliance")
    local answered = false
    local seen = {}
    local FP = ns.FlightPaths
    for i = 1, #maps do
        local mapID = maps[i]
        local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, mapID)
        if ok and type(nodes) == "table" and not Safe.IsSecret(nodes) then
            answered = true
            for _, node in ipairs(nodes) do
                if type(node) == "table" and not Safe.IsSecret(node) and Safe.Flag(node.isUndiscovered) and NodeServesPlayer(node, playerFaction) then
                    local name = Safe.String(node.name, "Flight Point")
                    local key = NormName(name)
                    local mx, my = TaxiXY(node)
                    if key and mx and my and not seen[key] and (not (FP and FP.IsValidNode) or FP.IsValidNode(name, mapID, playerFaction)) then
                        seen[key] = true
                        out[#out + 1] = { name = name, mapID = mapID, mx = mx, my = my }
                    end
                end
            end
        end
    end
    return out, answered
end

local function AcquireBtn(pool, kind)
    for i = 1, #pool do
        if not pool[i]:IsShown() then
            return pool[i]
        end
    end
    local btn = CreateFrame("Button", nil, layer)
    btn:EnableMouse(true)
    btn:RegisterForClicks("LeftButtonUp")
    local tex = btn:CreateTexture(nil, "ARTWORK", nil, 1)
    tex:SetAllPoints(btn)
    btn.tex = tex
    btn._kind = kind
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self._kind == "dungeon" then
            GameTooltip:SetText(self._title or "Instance", self._raid and 0.35 or 1, self._raid and 1 or 0.82, self._raid and 0.45 or 0)
            if self._range then
                GameTooltip:AddLine(self._range, 0.85, 0.85, 0.85)
            end
            GameTooltip:AddLine("Click to open Dungeon Map", 0.55, 0.85, 1)
        else
            GameTooltip:SetText(self._title or "Flight Point", 0.85, 0.85, 0.90)
            GameTooltip:AddLine("Undiscovered Flight Point", 0.65, 0.72, 0.82)
        end
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function(self)
        if GameTooltip:IsOwned(self) then
            GameTooltip:Hide()
        end
    end)
    if kind == "dungeon" then
        btn:SetScript("OnClick", function(self)
            if self._instanceID and ns.Dungeon and ns.Dungeon.Open then
                if ns.Flight and ns.Flight.ClosePreview then
                    pcall(ns.Flight.ClosePreview)
                elseif ns.UI and ns.UI.frame and ns.State and ns.State.previewMode then
                    ns.UI.frame:Hide()
                end
                ns.Dungeon.Open(self._instanceID, self._floor)
            end
        end)
    end
    pool[#pool + 1] = btn
    return btn
end

function Extras.Init(viewport)
    if layer or not viewport then
        return
    end
    layer = CreateFrame("Frame", nil, viewport)
    layer:SetAllPoints(viewport)
    layer:SetFrameLevel(viewport:GetFrameLevel() + 25)
    layer:EnableMouse(false)
end

function Extras.Clear()
    for i = 1, #dungeonPool do
        dungeonPool[i]:Hide()
    end
    for i = 1, #unknownPool do
        unknownPool[i]:Hide()
    end
end

function Extras.Refresh(cam, vw, vh)
    if not (layer and cam and Tiles and Tiles.YardsToCanvas) then
        return
    end
    Extras.Clear()

    local db = ns.flightDB
    local contBase = ns.State and ns.State.continentID and ns.Data.CONTINENTS[ns.State.continentID]
    if contBase and contBase.notOnAzeroth then
        return
    end

    -- Dungeon & Raid Entrances
    if (not db or (db.showDungeons ~= false and db.showBosses ~= false)) and type(ns.DungeonEntrances) == "table" then
        local wings = ns.DungeonWingPortals
        local wingIDs = {}
        if type(wings) == "table" then
            for i = 1, #wings do
                wingIDs[wings[i].id] = true
            end
        end
        local function PlaceDungeon(instanceID, e, title, floor)
            local cx, cy = Tiles.YardsToCanvas(e.c, e.x, e.y)
            if not (cx and cy and Tiles.IsOnActiveContinent(cx, cy)) then
                return
            end
            local vx = math_floor(cam.panX + cx * cam.scale + 0.5)
            local vy = math_floor(cam.panY + cy * cam.scale + 0.5)
            if vx < -24 or vx > (vw + 24) or vy < -24 or vy > (vh + 24) then
                return
            end
            local btn = AcquireBtn(dungeonPool, "dungeon")
            btn:SetSize(DUNGEON_SIZE, DUNGEON_SIZE)
            btn:ClearAllPoints()
            btn:SetPoint("CENTER", layer, "TOPLEFT", vx, -vy)
            btn._instanceID = instanceID
            btn._floor = floor
            btn._title = title
            btn._raid = e.raid and true or false
            if e.lo and e.hi then
                btn._range = (e.lo == e.hi)
                    and format("%s (Level %d)", e.raid and "Raid" or "Dungeon", e.lo)
                    or format("%s (Level %d-%d)", e.raid and "Raid" or "Dungeon", e.lo, e.hi)
            else
                btn._range = e.raid and "Raid" or "Dungeon"
            end
            local atlasName = e.raid and "Raid" or "Dungeon"
            if btn.tex.SetAtlas and pcall(btn.tex.SetAtlas, btn.tex, atlasName, false) and btn.tex:GetTexture() then
                btn.tex:SetTexCoord(0, 1, 0, 1)
                btn.tex:SetVertexColor(1, 1, 1, 1)
            else
                btn.tex:SetTexture(PORTAL_FALLBACK)
                btn.tex:SetTexCoord(0, 1, 0, 1)
                if e.raid then
                    btn.tex:SetVertexColor(0.22, 0.96, 0.40, 1)
                else
                    btn.tex:SetVertexColor(0.25, 0.78, 1.0, 1)
                end
            end
            btn:Show()
        end
        for instanceID, e in pairs(ns.DungeonEntrances) do
            if not wingIDs[instanceID] then
                local meta = ns.DungeonData and ns.DungeonData[instanceID]
                PlaceDungeon(instanceID, e, (meta and meta.name) or ("Instance " .. instanceID), nil)
            end
        end
        if type(wings) == "table" then
            for i = 1, #wings do
                local portal = wings[i]
                PlaceDungeon(portal.id, portal, portal.name, portal.floor)
            end
        end
    end

    -- Undiscovered flight points only when the taxi map says this character has not found them.
    -- A node missing from the open flight-master list is still discovered if the game says so.
    if (not db or db.showUnknownNodes ~= false) and Tiles.MapPosToCanvas then
        local unknown, answered = CollectUndiscovered()
        if answered then
            local activeNames = {}
            local activeList = ns.State and ns.State.nodes
            if type(activeList) == "table" then
                for _, nd in ipairs(activeList) do
                    local k = NormName(nd.name)
                    if k then
                        activeNames[k] = true
                    end
                end
            end
            for i = 1, #unknown do
                local node = unknown[i]
                local k = NormName(node.name)
                if k and not activeNames[k] then
                    local cx, cy = Tiles.MapPosToCanvas(node.mapID, node.mx, node.my)
                    if cx and cy and Tiles.IsOnActiveContinent(cx, cy) then
                        local vx = math_floor(cam.panX + cx * cam.scale + 0.5)
                        local vy = math_floor(cam.panY + cy * cam.scale + 0.5)
                        if vx >= -20 and vx <= (vw + 20) and vy >= -20 and vy <= (vh + 20) then
                            local btn = AcquireBtn(unknownPool, "unknown")
                            btn:SetSize(UNKNOWN_SIZE, UNKNOWN_SIZE)
                            btn:ClearAllPoints()
                            btn:SetPoint("CENTER", layer, "TOPLEFT", vx, -vy)
                            btn._title = node.name
                            if btn.tex.SetAtlas and pcall(btn.tex.SetAtlas, btn.tex, "Taxi_Frame_Gray", false) and btn.tex:GetTexture() then
                                btn.tex:SetTexCoord(0, 1, 0, 1)
                                btn.tex:SetVertexColor(0.85, 0.90, 1.0, 0.85)
                            else
                                btn.tex:SetTexture("Interface\\Minimap\\Tracking\\FlightMaster")
                                btn.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
                                btn.tex:SetVertexColor(0.65, 0.72, 0.85, 0.85)
                            end
                            btn:Show()
                        end
                    end
                end
            end
        end
    end
end
