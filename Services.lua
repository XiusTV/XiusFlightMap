--[[
    Xius Flight Map — Learned shops, trainers, and gathering spots
    Records places the player actually visits. No bundled NPC database.
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local type = type
local tostring = tostring
local string_lower = string.lower
local table_sort = table.sort

local Safe = ns.Safe
local Services = {}
ns.Services = Services

local GATHER_SPELLS = {
    ["Herb Gathering"] = "herb",
    ["Mining"] = "mine",
    ["Find Minerals"] = "mine",
    ["Find Herbs"] = "herb",
}

local function DB()
    local db = ns.db or ns.InitDB()
    if type(db.services) ~= "table" then
        db.services = {}
    end
    if type(db.gathering) ~= "table" then
        db.gathering = {}
    end
    return db
end

local function PlayerSpot()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
        return nil
    end
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = okM and Safe.Number(mapID) or nil
    if not mapID then
        return nil
    end
    local okP, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not okP or not pos or Safe.IsSecret(pos) or not pos.GetXY then
        return nil
    end
    local okXY, x, y = pcall(pos.GetXY, pos)
    x = okXY and Safe.Number(x) or nil
    y = okXY and Safe.Number(y) or nil
    if not (x and y) then
        return nil
    end
    local zone = ""
    if C_Map.GetMapInfo then
        local okI, info = pcall(C_Map.GetMapInfo, mapID)
        if okI and type(info) == "table" and not Safe.IsSecret(info) then
            zone = Safe.String(info.name, "") or ""
        end
    end
    return mapID, x, y, zone
end

local function TargetName()
    if type(UnitName) ~= "function" then
        return nil
    end
    local ok, name = pcall(UnitName, "npc")
    name = ok and Safe.String(name) or nil
    if name and name ~= "" then
        return name
    end
    ok, name = pcall(UnitName, "target")
    return ok and Safe.String(name) or nil
end

local function Key(kind, name, mapID)
    return kind .. ":" .. string_lower(name or "") .. ":" .. tostring(mapID or 0)
end

local function Remember(kind, extra)
    local name = TargetName()
    local mapID, x, y, zone = PlayerSpot()
    if not (name and mapID and x and y) then
        return nil
    end
    local db = DB()
    local key = Key(kind, name, mapID)
    local rec = db.services[key] or {}
    rec.kind = kind
    rec.name = name
    rec.mapID = mapID
    rec.x = x
    rec.y = y
    rec.zone = zone
    rec.seen = rec.seen or 0
    rec.seen = rec.seen + 1
    if extra then
        for k, v in pairs(extra) do
            rec[k] = v
        end
    end
    db.services[key] = rec
    return rec
end

local function ReadMerchant()
    local items = {}
    if type(GetMerchantNumItems) ~= "function" or type(GetMerchantItemInfo) ~= "function" then
        return items
    end
    local okN, count = pcall(GetMerchantNumItems)
    count = okN and Safe.Number(count, 0) or 0
    for i = 1, count do
        local ok, name, _, price, qty = pcall(GetMerchantItemInfo, i)
        name = ok and Safe.String(name) or nil
        if name then
            items[#items + 1] = {
                name = name,
                price = Safe.Number(price, 0) or 0,
                qty = Safe.Number(qty, 1) or 1,
            }
        end
    end
    return items
end

local function ReadTrainer()
    local spells = {}
    if type(GetNumTrainerServices) == "function" and type(GetTrainerServiceInfo) == "function" then
        local okN, count = pcall(GetNumTrainerServices)
        count = okN and Safe.Number(count, 0) or 0
        for i = 1, count do
            local ok, name, rank, category = pcall(GetTrainerServiceInfo, i)
            name = ok and Safe.String(name) or nil
            category = ok and Safe.String(category, "") or ""
            if name and category ~= "header" then
                spells[#spells + 1] = {
                    name = name,
                    rank = Safe.String(rank, "") or "",
                    category = category,
                }
            end
        end
        return spells
    end
    if C_TrainerInfo and C_TrainerInfo.GetNumTrainerServices then
        -- Newer clients may expose trainer rows through the classic getters above.
    end
    return spells
end

function Services.OnMerchant()
    Remember("shop", { items = ReadMerchant() })
end

function Services.OnTrainer()
    Remember("trainer", { spells = ReadTrainer() })
end

function Services.OnGather(spellName)
    spellName = Safe.String(spellName)
    local kind = spellName and GATHER_SPELLS[spellName]
    if not kind then
        return
    end
    local mapID, x, y, zone = PlayerSpot()
    if not (mapID and x and y) then
        return
    end
    local db = DB()
    local list = db.gathering
    -- Skip a duplicate node recorded within a short walk of the last one.
    local last = list[#list]
    if last and last.mapID == mapID and last.kind == kind then
        local dx = (last.x - x) * 100
        local dy = (last.y - y) * 100
        if (dx * dx + dy * dy) < 1.2 then
            return
        end
    end
    list[#list + 1] = { kind = kind, mapID = mapID, x = x, y = y, zone = zone }
    if #list > 80 then
        table.remove(list, 1)
    end
end

function Services.List(kind)
    local db = DB()
    local out = {}
    for _, rec in pairs(db.services) do
        if type(rec) == "table" and (not kind or rec.kind == kind) then
            out[#out + 1] = rec
        end
    end
    table_sort(out, function(a, b)
        local za, zb = a.zone or "", b.zone or ""
        if za == zb then
            return (a.name or "") < (b.name or "")
        end
        return za < zb
    end)
    return out
end

function Services.Gathering()
    return DB().gathering
end
