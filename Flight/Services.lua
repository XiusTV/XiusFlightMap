--[[
    Xius Maps — Flight — Shops, trainers, and gathering spots
    The shop and trainer lists come from the bundled catalog. Visiting a
    merchant or trainer still updates that entry with what they offer.
]]

local _, ns = ...

local pairs = pairs
local ipairs = ipairs
local pcall = pcall
local type = type
local tostring = tostring
local string_lower = string.lower
local table_sort = table.sort
local table_remove = table.remove

local Safe = ns.Safe
local Services = {}
ns.Services = Services

local GATHER_SPELLS = {
    ["Herb Gathering"] = "herb",
    ["Mining"] = "mine",
    ["Find Minerals"] = "mine",
    ["Find Herbs"] = "herb",
}

local CONTINENT_MAP = {
    [0] = 1415,
    [1] = 1414,
    [530] = 1945,
    [571] = 113,
}

local catalogCache
local listCache = {}

local function DB()
    local db = ns.flightDB or (ns.InitDB() and ns.flightDB)
    if type(db.services) ~= "table" then
        db.services = {}
    end
    if type(db.gathering) ~= "table" then
        db.gathering = {}
    end
    return db
end

local function MapName(mapID)
    mapID = Safe.Number(mapID)
    if not (mapID and C_Map and C_Map.GetMapInfo) then
        return ""
    end
    local ok, info = pcall(C_Map.GetMapInfo, mapID)
    if ok and type(info) == "table" and not Safe.IsSecret(info) then
        return Safe.String(info.name, "") or ""
    end
    return ""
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
    if not okP or not pos or Safe.IsSecret(pos) then
        return nil
    end
    local x, y = Safe.XY(pos)
    if not (x and y) then
        return nil
    end
    return mapID, x, y, MapName(mapID)
end

function Services.CurrentZoneName()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo) then
        return ""
    end
    local okM, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = okM and Safe.Number(mapID) or nil
    for _ = 1, 6 do
        if not mapID then
            break
        end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if not (ok and type(info) == "table") then
            break
        end
        local name = Safe.String(info.name, "") or ""
        local mapType = Safe.Number(info.mapType)
        if name ~= "" and (mapType == 3 or mapType == 4 or not info.parentMapID or info.parentMapID == 0) then
            return name
        end
        mapID = Safe.Number(info.parentMapID)
    end
    return ""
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
    listCache = {}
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
        table_remove(list, 1)
    end
end

local function Inside(x, y)
    return x and y and x >= -0.01 and x <= 1.01 and y >= -0.01 and y <= 1.01
end

local function Clamp(v)
    if v < 0 then
        return 0
    end
    if v > 1 then
        return 1
    end
    return v
end

local function TryMap(instance, mapID, wx, wy)
    if instance == nil or not (mapID and C_Map and C_Map.GetMapPosFromWorldPos and CreateVector2D) then
        return nil
    end
    local orders = { { wx, wy }, { wy, wx } }
    for i = 1, 2 do
        local ok, pos = pcall(function()
            local _, mapPos = C_Map.GetMapPosFromWorldPos(instance, CreateVector2D(orders[i][1], orders[i][2]), mapID)
            return mapPos
        end)
        if ok and pos and not Safe.IsSecret(pos) then
            local x, y = Safe.XY(pos)
            if Inside(x, y) then
                return mapID, Clamp(x), Clamp(y)
            end
        end
    end
    return nil
end

local function ContinentUI(instance, mapID)
    local ui = CONTINENT_MAP[instance]
    if ui then
        return ui
    end
    mapID = Safe.Number(mapID) or Safe.Number(instance)
    for _ = 1, 6 do
        if not mapID or not (C_Map and C_Map.GetMapInfo) then
            break
        end
        local ok, info = pcall(C_Map.GetMapInfo, mapID)
        if not (ok and type(info) == "table") then
            break
        end
        local mapType = Safe.Number(info.mapType)
        if mapType == 2 then
            return mapID
        end
        local parent = Safe.Number(info.parentMapID)
        if not parent or parent == 0 then
            return mapID
        end
        mapID = parent
    end
    return CONTINENT_MAP[0]
end

local function InstanceOf(entry, prefer)
    local instance = Safe.Number(entry.continent)
    if instance ~= nil then
        return instance
    end
    if prefer and prefer > 0 and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D then
        local ok, found = pcall(C_Map.GetWorldPosFromMapPos, prefer, CreateVector2D(0.5, 0.5))
        found = ok and Safe.Number(found) or nil
        if found ~= nil then
            return found
        end
    end
    return 0
end

local function PlaceOnMap(entry)
    local wx, wy = Safe.Number(entry.x), Safe.Number(entry.y)
    if not (wx and wy) then
        return nil
    end
    local catalog = ns.ServiceCatalog
    local maps = catalog and catalog.maps or {}
    local prefer = Safe.Number(entry.mapID)
    local instance = InstanceOf(entry, prefer)
    local continentUI = ContinentUI(instance, prefer)
    if prefer and prefer > 0 then
        local mapID, x, y = TryMap(instance, prefer, wx, wy)
        if mapID then
            return mapID, x, y
        end
    end
    local zone = entry.zone or ""
    if zone ~= "" then
        for i = 1, #maps do
            if MapName(maps[i]) == zone then
                local mapID, x, y = TryMap(instance, maps[i], wx, wy)
                if mapID then
                    return mapID, x, y
                end
            end
        end
    end
    if continentUI and C_Map and C_Map.GetMapInfoAtPosition then
        local _, cu, cv = TryMap(instance, continentUI, wx, wy)
        if cu and cv then
            local ok, info = pcall(C_Map.GetMapInfoAtPosition, continentUI, cu, cv)
            local hit = ok and type(info) == "table" and Safe.Number(info.mapID) or nil
            if hit then
                local mapID, x, y = TryMap(instance, hit, wx, wy)
                if mapID then
                    return mapID, x, y
                end
            end
        end
    end
    local bestID, bestX, bestY, bestRank
    for i = 1, #maps do
        local mapID, x, y = TryMap(instance, maps[i], wx, wy)
        if mapID then
            local rank = 1
            local ok, info = pcall(C_Map.GetMapInfo, mapID)
            local mapType = ok and type(info) == "table" and Safe.Number(info.mapType) or nil
            if mapType == 3 or mapType == 4 then
                rank = 3
            elseif mapType == 5 or mapType == 6 then
                rank = 2
            end
            if not bestRank or rank > bestRank then
                bestID, bestX, bestY, bestRank = mapID, x, y, rank
            end
        end
    end
    if bestID then
        return bestID, bestX, bestY
    end
    if continentUI then
        local mapID, x, y = TryMap(instance, continentUI, wx, wy)
        if mapID then
            return mapID, x, y
        end
    end
    return nil
end

local function ItemLines(names)
    local items = {}
    if type(names) ~= "table" then
        return items
    end
    for i = 1, #names do
        items[i] = { name = names[i] }
    end
    return items
end

local function SpellLines(entry)
    local spells = {}
    local seen = {}
    local buckets = entry.spells
    if type(buckets) ~= "table" then
        return spells
    end
    local classFile = ""
    if type(UnitClass) == "function" then
        local ok, _, file = pcall(UnitClass, "player")
        classFile = ok and (Safe.String(file, "") or "") or ""
    end
    local group = entry.group or ""
    local prefer = buckets[classFile]
    local usePrefer = type(prefer) == "table" and string_lower(group):find("class:", 1, true) == 1
    local function add(list)
        if type(list) ~= "table" then
            return
        end
        for i = 1, #list do
            local name = list[i]
            if type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                spells[#spells + 1] = { name = name, rank = "", category = "" }
            end
        end
    end
    if usePrefer then
        add(prefer)
    else
        if type(prefer) == "table" then
            add(prefer)
        end
        for _, list in pairs(buckets) do
            add(list)
        end
    end
    return spells
end

local function BuildCatalog()
    if catalogCache then
        return catalogCache
    end
    local catalog = ns.ServiceCatalog
    local out = { shop = {}, trainer = {} }
    if type(catalog) ~= "table" then
        catalogCache = out
        return out
    end
    local function add(kind, entry)
        local mapID, x, y = PlaceOnMap(entry)
        local zone = entry.zone
        if (not zone or zone == "") and entry.mapID and entry.mapID > 0 then
            zone = MapName(entry.mapID)
        end
        if not zone or zone == "" then
            zone = mapID and MapName(mapID) or ""
        end
        local rec = {
            kind = kind,
            name = entry.name,
            title = entry.title or "",
            faction = entry.faction or "",
            zone = zone or "",
            mapID = mapID,
            x = x,
            y = y,
            catalog = true,
        }
        if kind == "shop" then
            rec.items = ItemLines(entry.items)
        else
            rec.spells = SpellLines(entry)
            rec.group = entry.group or ""
        end
        out[kind][#out[kind] + 1] = rec
    end
    for _, entry in ipairs(catalog.shops or {}) do
        add("shop", entry)
    end
    for _, entry in ipairs(catalog.trainers or {}) do
        add("trainer", entry)
    end
    local placed = false
    for _, kind in ipairs({ "shop", "trainer" }) do
        for _, rec in ipairs(out[kind]) do
            if rec.mapID and rec.x and rec.y then
                placed = true
                break
            end
        end
        if placed then
            break
        end
    end
    if placed then
        catalogCache = out
    end
    return out
end

local function SamePlace(a, b)
    if string_lower(a.name or "") ~= string_lower(b.name or "") then
        return false
    end
    if a.zone and b.zone and a.zone ~= "" and b.zone ~= "" and a.zone == b.zone then
        return true
    end
    if a.mapID and b.mapID and a.x and b.x and a.mapID == b.mapID then
        local dx = (a.x - b.x) * 100
        local dy = (a.y - b.y) * 100
        return (dx * dx + dy * dy) < 16
    end
    return a.zone == b.zone
end

function Services.List(kind)
    local cacheKey = kind or "*"
    if listCache[cacheKey] then
        return listCache[cacheKey]
    end
    local catalog = BuildCatalog()
    local out = {}
    local used = {}
    local function push(rec)
        if not kind or rec.kind == kind then
            out[#out + 1] = rec
        end
    end
    if kind == "shop" or kind == "trainer" or not kind then
        local kinds = kind and { kind } or { "shop", "trainer" }
        for _, serviceKind in ipairs(kinds) do
            for _, rec in ipairs(catalog[serviceKind] or {}) do
                push(rec)
            end
        end
    end
    local db = DB()
    for _, rec in pairs(db.services) do
        if type(rec) == "table" and (not kind or rec.kind == kind) then
            local merged = false
            for i = 1, #out do
                if out[i].kind == rec.kind and SamePlace(out[i], rec) then
                    if rec.items then
                        out[i].items = rec.items
                    end
                    if rec.spells then
                        out[i].spells = rec.spells
                    end
                    if rec.zone and rec.zone ~= "" then
                        out[i].zone = rec.zone
                    end
                    if rec.mapID and rec.x and rec.y then
                        out[i].mapID = rec.mapID
                        out[i].x = rec.x
                        out[i].y = rec.y
                    end
                    merged = true
                    break
                end
            end
            if not merged and not used[rec] then
                push(rec)
            end
        end
    end
    table_sort(out, function(a, b)
        local za, zb = a.zone or "", b.zone or ""
        if za == zb then
            return (a.name or "") < (b.name or "")
        end
        return za < zb
    end)
    listCache[cacheKey] = out
    return out
end

function Services.Gathering()
    return DB().gathering
end

local CLASS_LABEL = {
    DRUID = "Druid",
    HUNTER = "Hunter",
    MAGE = "Mage",
    PALADIN = "Paladin",
    PRIEST = "Priest",
    ROGUE = "Rogue",
    SHAMAN = "Shaman",
    WARLOCK = "Warlock",
    WARRIOR = "Warrior",
}

local TYPE_ICON = {
    Alchemy = "Interface\\Icons\\Trade_Alchemy",
    Blacksmithing = "Interface\\Icons\\Trade_BlackSmithing",
    Cooking = "Interface\\Icons\\INV_Misc_Food_15",
    Enchanting = "Interface\\Icons\\Trade_Engraving",
    Engineering = "Interface\\Icons\\Trade_Engineering",
    ["First Aid"] = "Interface\\Icons\\INV_Misc_Bandage_15",
    Fishing = "Interface\\Icons\\Trade_Fishing",
    Herbalism = "Interface\\Icons\\Trade_Herbalism",
    Leatherworking = "Interface\\Icons\\Trade_LeatherWorking",
    Mining = "Interface\\Icons\\Trade_Mining",
    Skinning = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    Tailoring = "Interface\\Icons\\Trade_Tailoring",
    Druid = "Interface\\Icons\\ClassIcon_Druid",
    Hunter = "Interface\\Icons\\ClassIcon_Hunter",
    Mage = "Interface\\Icons\\ClassIcon_Mage",
    Paladin = "Interface\\Icons\\ClassIcon_Paladin",
    Priest = "Interface\\Icons\\ClassIcon_Priest",
    Rogue = "Interface\\Icons\\ClassIcon_Rogue",
    Shaman = "Interface\\Icons\\ClassIcon_Shaman",
    Warlock = "Interface\\Icons\\ClassIcon_Warlock",
    Warrior = "Interface\\Icons\\ClassIcon_Warrior",
    ["Weapon Master"] = "Interface\\Icons\\INV_Sword_04",
    ["Pet Trainer"] = "Interface\\Icons\\Ability_Hunter_BeastCall",
    Riding = "Interface\\Icons\\Ability_Mount_RidingHorse",
    Weapons = "Interface\\Icons\\INV_Sword_04",
    Armor = "Interface\\Icons\\INV_Chest_Chain_05",
    ["Food & Drink"] = "Interface\\Icons\\INV_Misc_Food_15",
    Reagents = "Interface\\Icons\\INV_Misc_Dust_02",
    ["Trade Supplies"] = "Interface\\Icons\\INV_Misc_Bag_10",
    Bags = "Interface\\Icons\\INV_Misc_Bag_08",
    Mounts = "Interface\\Icons\\Ability_Mount_RidingHorse",
    Tabards = "Interface\\Icons\\INV_Shirt_GuildTabard_01",
    ["General Goods"] = "Interface\\Icons\\INV_Misc_Bag_10",
    Quartermaster = "Interface\\Icons\\INV_Misc_Coin_01",
    Other = "Interface\\Icons\\INV_Misc_QuestionMark",
}

local function Has(text, needle)
    return text:find(needle, 1, true) ~= nil
end

function Services.TypeLabel(rec)
    if type(rec) ~= "table" then
        return "Other"
    end
    local group = Safe.String(rec.group, "") or ""
    if group:find("^prof:") then
        return group:sub(6)
    end
    if group:find("^class:") then
        local classFile = group:sub(7)
        return CLASS_LABEL[classFile] or classFile
    end
    if group:find("^trainer:") then
        local label = group:sub(9)
        if label:find("Riding", 1, true) or label:find("Pilot", 1, true) then
            return "Riding"
        end
        return label
    end
    local title = string_lower(Safe.String(rec.title, "") or "")
    if title == "" then
        return rec.kind == "trainer" and "Other" or "General Goods"
    end
    if Has(title, "trainer") or Has(title, "blacksmith") and rec.kind == "trainer" then
        if Has(title, "blacksmith") then return "Blacksmithing" end
        if Has(title, "leather") then return "Leatherworking" end
        if Has(title, "tailor") then return "Tailoring" end
        if Has(title, "alchem") then return "Alchemy" end
        if Has(title, "engineer") then return "Engineering" end
        if Has(title, "enchant") then return "Enchanting" end
        if Has(title, "herbal") then return "Herbalism" end
        if Has(title, "mining") then return "Mining" end
        if Has(title, "skinning") or Has(title, "skinner") then return "Skinning" end
        if Has(title, "cook") then return "Cooking" end
        if Has(title, "first aid") or Has(title, "physician") or Has(title, "medic") then return "First Aid" end
        if Has(title, "fish") then return "Fishing" end
        if Has(title, "weapon master") then return "Weapon Master" end
        if Has(title, "riding") or Has(title, "stable") then return "Riding" end
        if Has(title, "pet") then return "Pet Trainer" end
    end
    if Has(title, "weapon") or Has(title, "bowyer") or Has(title, "gun") or Has(title, "bow") or Has(title, "fletcher") or Has(title, "blade") or Has(title, "axe") or Has(title, "sword") or Has(title, "mace") or Has(title, "staff") or Has(title, "staves") or Has(title, "wand") or Has(title, "dagger") or Has(title, "thrown") or Has(title, "metalsmith") then
        return "Weapons"
    end
    if not Has(title, "supplies") and not Has(title, "supplier") and (Has(title, "armor") or Has(title, "armorer") or Has(title, "shield") or Has(title, "clothier") or Has(title, "cobbler") or Has(title, "robe") or Has(title, "harness") or Has(title, "leather")) then
        return "Armor"
    end
    if Has(title, "food") or Has(title, "drink") or Has(title, "innkeeper") or Has(title, "bartender") or Has(title, "barmaid") or Has(title, "cook") or Has(title, "baker") or Has(title, "cheese") or Has(title, "wine") or Has(title, "brew") or Has(title, "butcher") or Has(title, "meat") or Has(title, "fruit") or Has(title, "waitress") or Has(title, "ale") or Has(title, "tavern") then
        return "Food & Drink"
    end
    if Has(title, "reagent") or Has(title, "arcane") or Has(title, "poison") or Has(title, "potion") then
        return "Reagents"
    end
    if Has(title, "fish") or Has(title, "tackle") or Has(title, "bait") then
        return "Fishing"
    end
    if Has(title, "bag") then
        return "Bags"
    end
    if Has(title, "mount") or Has(title, "riding") or Has(title, "stable") or Has(title, "kodo") then
        return "Mounts"
    end
    if Has(title, "tabard") then
        return "Tabards"
    end
    if Has(title, "quartermaster") then
        return "Quartermaster"
    end
    if Has(title, "supplies") or Has(title, "supplier") or Has(title, "trade good") or Has(title, "trade supply") then
        return "Trade Supplies"
    end
    if Has(title, "general") or Has(title, "merchant") or Has(title, "goods") then
        return "General Goods"
    end
    return Safe.String(rec.title, "Other") or "Other"
end

function Services.TypeIcon(rec)
    local label = Services.TypeLabel(rec)
    return TYPE_ICON[label] or "Interface\\Icons\\INV_Misc_Bag_10"
end
