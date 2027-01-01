local _, ns = ...

local FLIGHT_FLAG, AUCTION_FLAG, TRAINER_FLAG
local CLASS_FILE
local FACTION_SIDE

local CAPITALS = {
    A = { 1519, 1537, 1657 },
    H = { 1637, 1497, 1638 },
}
local CAPITAL_SET = {
    [1519] = "A", [1537] = "A", [1657] = "A",
    [1637] = "H", [1497] = "H", [1638] = "H",
}

local CLASS_TITLES = {
    WARRIOR = { ["warrior trainer"] = true },
    PALADIN = { ["paladin trainer"] = true },
    HUNTER = { ["hunter trainer"] = true, ["pet trainer"] = true },
    ROGUE = { ["rogue trainer"] = true },
    PRIEST = { ["priest trainer"] = true },
    SHAMAN = { ["shaman trainer"] = true },
    MAGE = { ["mage trainer"] = true },
    WARLOCK = { ["warlock trainer"] = true, ["demon trainer"] = true },
    DRUID = { ["druid trainer"] = true },
}

local PROF_RULES = {
    { skill = 171, name = "Alchemy", keys = { "alchem" } },
    { skill = 164, name = "Blacksmithing", keys = { "blacksmith", "weaponsmith", "armorsmith" } },
    { skill = 202, name = "Engineering", keys = { "engineer" } },
    { skill = 333, name = "Enchanting", keys = { "enchant" } },
    { skill = 165, name = "Leatherworking", keys = { "leather" } },
    { skill = 197, name = "Tailoring", keys = { "tailor" } },
    { skill = 182, name = "Herbalism", keys = { "herbal" } },
    { skill = 186, name = "Mining", keys = { "mining", "miner" } },
    { skill = 393, name = "Skinning", keys = { "skinning", "skinner" } },
    { skill = 185, name = "Cooking", keys = { "cooking", "cook" } },
    { skill = 356, name = "Fishing", keys = { "fishing", "fisherman" } },
    { skill = 129, name = "First Aid", keys = { "first aid", "physician" } },
    { skill = 755, name = "Jewelcrafting", keys = { "jewel" } },
    { skill = 773, name = "Inscription", keys = { "inscription", "scribe" } },
}
local PROF_NAME = {}
for _, rule in ipairs(PROF_RULES) do PROF_NAME[rule.skill] = rule.name end

-- Weapon skills and the classes that can learn them on WoW Forever. Rogues with
-- one-handed axes and druids with polearms are new there.
-- Source: AllTheThings, its WoW Forever data. The trainers match Shortest Path Forever.
local WEAPON_SKILLS = {
    { key = "axe1", name = "1H Axes", classes = "WARRIOR PALADIN HUNTER ROGUE SHAMAN" },
    { key = "axe2", name = "2H Axes", classes = "WARRIOR PALADIN HUNTER SHAMAN" },
    { key = "mace1", name = "1H Maces", classes = "WARRIOR PALADIN ROGUE PRIEST SHAMAN DRUID" },
    { key = "mace2", name = "2H Maces", classes = "WARRIOR PALADIN SHAMAN DRUID" },
    { key = "sword1", name = "1H Swords", classes = "WARRIOR PALADIN HUNTER ROGUE MAGE WARLOCK" },
    { key = "sword2", name = "2H Swords", classes = "WARRIOR PALADIN HUNTER" },
    { key = "polearm", name = "Polearms", classes = "WARRIOR PALADIN HUNTER DRUID" },
    { key = "staff", name = "Staves", classes = "WARRIOR HUNTER PRIEST SHAMAN MAGE WARLOCK DRUID" },
    { key = "dagger", name = "Daggers", classes = "WARRIOR HUNTER ROGUE PRIEST SHAMAN MAGE WARLOCK DRUID" },
    { key = "fist", name = "Fist Weapons", classes = "WARRIOR HUNTER ROGUE SHAMAN DRUID" },
    { key = "bow", name = "Bows", classes = "WARRIOR HUNTER ROGUE" },
    { key = "crossbow", name = "Crossbows", classes = "WARRIOR HUNTER ROGUE" },
    { key = "gun", name = "Guns", classes = "WARRIOR HUNTER ROGUE" },
    { key = "thrown", name = "Thrown", classes = "WARRIOR HUNTER ROGUE" },
}
local WEAPON_MASTERS = {
    [2704] = "axe1 axe2 bow staff thrown", -- Hanashi, Orgrimmar
    [11865] = "axe1 axe2 mace1 mace2 fist gun", -- Buliwyf Stonehand, Ironforge
    [11866] = "bow dagger fist staff thrown", -- Ilyenia Moonfire, Darnassus
    [11867] = "sword1 sword2 crossbow dagger polearm staff", -- Woo Ping, Stormwind
    [11868] = "axe1 axe2 bow dagger fist thrown", -- Sayoc, Orgrimmar
    [11869] = "mace1 mace2 gun staff", -- Ansekhwa, Thunder Bluff
    [11870] = "sword1 sword2 crossbow dagger polearm", -- Archibald, Undercity
    [13084] = "crossbow dagger thrown", -- Bixi Wobblebonk, Ironforge
}

local function hasWord(list, word)
    return type(list) == "string" and type(word) == "string"
        and (" " .. list .. " "):find(" " .. word .. " ", 1, true) ~= nil
end

-- What this weapon master can teach the class, as one line, or nil when it is nothing.
function ns.WeaponSkillText(npcId, classFile)
    local taught = WEAPON_MASTERS[npcId]
    if not taught then return nil end
    local names = {}
    for _, skill in ipairs(WEAPON_SKILLS) do
        if hasWord(taught, skill.key) and hasWord(skill.classes, classFile) then names[#names + 1] = skill.name end
    end
    return names[1] and table.concat(names, ", ") or nil
end

local catalog = {
    ready = false,
    flight = {},
    class = {},
    weapon = {},
    prof = {},
    auction = {},
    auctionNpcs = {},
}
local zoneGroups

local function plain(value)
    if type(ns.Plain) == "function" then return ns.Plain(value) end
    return value
end

local function hasFlag(value, flag)
    return type(value) == "number" and type(flag) == "number" and flag ~= 0
        and type(ns.Band) == "function" and ns.Band(value, flag) == flag
end

local function trimLower(text)
    if type(text) ~= "string" then return "" end
    return (text:lower():match("^%s*(.-)%s*$")) or ""
end

function ns.ProfessionName(skillId)
    return PROF_NAME[skillId]
end

function ns.CapitalArea(areaId)
    if type(areaId) ~= "number" then return nil end
    if CAPITAL_SET[areaId] then return areaId end
    local group = type(ns.ZoneGroup) == "function" and ns.ZoneGroup(areaId) or nil
    if type(group) == "number" and CAPITAL_SET[group] then return group end
    return nil
end

function ns.CapitalSide(areaId)
    local capital = ns.CapitalArea(areaId)
    return capital and CAPITAL_SET[capital] or nil
end

-- The zone a pin is filed under. A capital district stays the city. Any other subzone uses its parent zone.
function ns.ParentArea(areaId)
    if type(areaId) ~= "number" then return nil end
    local capital = ns.CapitalArea(areaId)
    if type(capital) == "number" then return capital end
    local group = type(ns.ZoneGroup) == "function" and ns.ZoneGroup(areaId) or nil
    if type(group) == "number" then return group end
    return areaId
end

-- The custom-zone entry for where the player is. Subzones use the parent zone. Nil when that zone is not in the picker.
function ns.ListedZone(areaId, groups)
    local parent = ns.ParentArea(areaId)
    if type(parent) ~= "number" or type(groups) ~= "table" then return nil end
    for _, group in ipairs(groups) do
        if type(group) == "table" then
            for _, zone in ipairs(group.zones or {}) do
                if type(zone) == "table" and zone.areaId == parent then return parent end
            end
        end
    end
    return nil
end

-- Classic continent maps are 1415 and 1414. Some clients use 13 and 12 for the same continents.
local EASTERN_CONTINENT = { [1415] = true, [13] = true }
local KALIMDOR_CONTINENT = { [1414] = true, [12] = true }

local function regionRank(key)
    if key == "eastern" then return 1 end
    if key == "kalimdor" then return 2 end
    if key == "cities" then return 3 end
    if key == "other" then return 5 end
    return 4
end

function ns.RegionOf(areaId)
    if ns.CapitalArea(areaId) then return "cities", "Major cities" end
    local continent = type(ns.ContinentOfArea) == "function" and ns.ContinentOfArea(areaId) or nil
    if type(continent) ~= "number" then return "other", "Other" end
    if EASTERN_CONTINENT[continent] then return "eastern", "Eastern Kingdoms" end
    if KALIMDOR_CONTINENT[continent] then return "kalimdor", "Kalimdor" end
    local name
    if C_Map and C_Map.GetMapInfo then
        local ok, info = pcall(C_Map.GetMapInfo, continent)
        name = ok and type(info) == "table" and plain(info.name) or nil
    end
    if type(name) == "string" and name ~= "" then
        -- string.lower leaves non-ASCII letters alone, so the German name still starts with Ö.
        local folded = name:lower()
        if folded:find("eastern kingdoms", 1, true) or folded:find("stliche k", 1, true) then
            return "eastern", "Eastern Kingdoms"
        end
        if folded:find("kalimdor", 1, true) then return "kalimdor", "Kalimdor" end
        return "map" .. continent, name
    end
    return "other", "Other"
end

function ns.GroupByRegion(entries)
    local buckets = {}
    for _, entry in ipairs(entries or {}) do
        if type(entry) == "table" then
            local key, label = ns.RegionOf(entry.areaId)
            local group = buckets[key]
            if not group then
                group = { key = key, name = label, rank = regionRank(key), npcs = {} }
                buckets[key] = group
            end
            group.npcs[#group.npcs + 1] = entry
        end
    end
    local groups = {}
    for _, group in pairs(buckets) do
        table.sort(group.npcs, function(a, b)
            if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
            if a.subzone ~= b.subzone then return (a.subzone or "") < (b.subzone or "") end
            return (a.name or "") < (b.name or "")
        end)
        groups[#groups + 1] = group
    end
    table.sort(groups, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        return (a.name or "") < (b.name or "")
    end)
    return groups
end

-- Flight masters, class trainers, profession trainers, and capital auctioneers.
-- subName is the raw English title. capital is that NPC's capital area, or nil.
function ns.ClassifyNpc(flags, subName, faction, classFile, capital)
    if hasFlag(flags, FLIGHT_FLAG) and type(faction) == "string" and faction ~= ""
        and (type(ns.FactionAllows) ~= "function" or ns.FactionAllows(faction)) then
        return "flight"
    end
    if hasFlag(flags, AUCTION_FLAG) and type(capital) == "number" and CAPITAL_SET[capital] == FACTION_SIDE then
        return "auction"
    end
    if not hasFlag(flags, TRAINER_FLAG) then return nil end
    if type(faction) ~= "string" or faction == "" then return nil end
    if type(ns.FactionAllows) == "function" and not ns.FactionAllows(faction) then return nil end
    local title = trimLower(subName)
    if title == "" or title:find("riding", 1, true) or title:find("weapon master", 1, true) then return nil end
    local classTitles = CLASS_TITLES[classFile]
    if classTitles and classTitles[title] then return "class" end
    local ranked = title:find("trainer", 1, true) or title:find("journeyman", 1, true)
        or title:find("expert", 1, true) or title:find("artisan", 1, true)
        or title:find("master", 1, true)
    for _, rule in ipairs(PROF_RULES) do
        for _, key in ipairs(rule.keys) do
            if title:find(key, 1, true) and (ranked or title == key) then return rule.skill end
        end
    end
    return nil
end

local function npcPoint(id)
    if type(NpcDB) ~= "table" or type(NpcDB.spawns) ~= "function" then return nil end
    local ok, spawns = pcall(NpcDB.spawns, id)
    if not ok or type(spawns) ~= "table" then return nil end
    local zoneId
    if type(NpcDB.zoneID) == "function" then
        local zoneOk, value = pcall(NpcDB.zoneID, id)
        if zoneOk and type(value) == "number" then zoneId = value end
    end
    local function take(areaId)
        local list = spawns[areaId]
        local spot = type(list) == "table" and list[1] or nil
        if type(spot) == "table" and type(spot[1]) == "number" and type(spot[2]) == "number" then
            return areaId, spot[1], spot[2]
        end
        return nil
    end
    if zoneId then
        local area, x, y = take(zoneId)
        if area then return area, x, y end
    end
    local best
    for areaId in pairs(spawns) do
        if type(areaId) == "number" and (not best or areaId < best) then
            local _, x = take(areaId)
            if x then best = areaId end
        end
    end
    if not best then return nil end
    return take(best)
end

local function npcName(id)
    if type(NpcDB) ~= "table" or type(NpcDB.name) ~= "function" then return nil end
    local ok, name = pcall(NpcDB.name, id)
    name = ok and plain(name) or nil
    if type(name) ~= "string" or name == "" or name:sub(1, 5) == "[DND]" then return nil end
    return name
end

local function remember(list, id, areaId, x, y)
    local name = npcName(id)
    if not name then return nil end
    local zone = type(ns.ZoneName) == "function" and ns.ZoneName(areaId) or nil
    local entry = {
        npcId = id,
        name = name,
        areaId = areaId,
        x = x,
        y = y,
        zone = (type(zone) == "string" and zone ~= "" and zone) or "No zone",
    }
    list[#list + 1] = entry
    return entry
end

local function considerNpc(id)
    if type(id) ~= "number" or id <= 0 or type(NpcDB) ~= "table" then return end
    if type(NpcDB.npcFlags) ~= "function" then return end
    local ok, flags = pcall(NpcDB.npcFlags, id)
    if not ok or type(flags) ~= "number" or flags == 0 then return end
    local faction
    if type(NpcDB.friendlyToFaction) == "function" then
        local factionOk, value = pcall(NpcDB.friendlyToFaction, id)
        if factionOk then faction = plain(value) end
    end
    local areaId, x, y = npcPoint(id)
    if not areaId then return end
    if WEAPON_MASTERS[id] then
        local skills = ns.WeaponSkillText(id, CLASS_FILE)
        if skills and type(ns.FactionAllows) == "function" and ns.FactionAllows(faction) then
            local entry = remember(catalog.weapon, id, areaId, x, y)
            if entry then entry.teaches = skills end
        end
        return
    end
    local capital = ns.CapitalArea(areaId)
    local subName
    if type(NpcDB.GetRaw) == "function" then
        local rawOk, value = pcall(NpcDB.GetRaw, id, "subName")
        if rawOk then subName = plain(value) end
    end
    local kind = ns.ClassifyNpc(flags, subName, faction, CLASS_FILE, capital)
    if kind == "flight" then
        remember(catalog.flight, id, areaId, x, y)
    elseif kind == "class" then
        remember(catalog.class, id, areaId, x, y)
    elseif type(kind) == "number" then
        local list = catalog.prof[kind]
        if not list then
            list = {}
            catalog.prof[kind] = list
        end
        local entry = remember(list, id, areaId, x, y)
        if entry then entry.skill = kind end
    elseif kind == "auction" then
        catalog.auctionNpcs[id] = true
        local house = catalog.auction[capital]
        if not house then
            local zone = type(ns.ZoneName) == "function" and ns.ZoneName(capital) or nil
            house = {
                areaId = areaId,
                x = x,
                y = y,
                zone = (type(zone) == "string" and zone ~= "" and zone) or "No zone",
                npcIds = {},
            }
            catalog.auction[capital] = house
        end
        house.npcIds[#house.npcIds + 1] = id
    end
end

local function byName(a, b)
    if a.zone ~= b.zone then return (a.zone or "") < (b.zone or "") end
    return (a.name or "") < (b.name or "") end

local function finishCatalog()
    table.sort(catalog.flight, byName)
    table.sort(catalog.class, byName)
    table.sort(catalog.weapon, byName)
    for _, list in pairs(catalog.prof) do table.sort(list, byName) end
    catalog.ready = true
    if ns.lastPlan and ns.RequestRefresh then ns.RequestRefresh("plan") end
    if ns.RenderUtility then ns.RenderUtility() end
end

function ns.PlacesReady()
    return catalog.ready == true
end

function ns.StartPlaces()
    if catalog.ready or catalog.started then return end
    if type(NpcDB) ~= "table" or type(NpcDB.GetAllIds) ~= "function" then return end
    if type(CreateFrame) ~= "function" then return end
    local enum = LibQuestieDB and LibQuestieDB.Enum and LibQuestieDB.Enum.npcFlags or nil
    if type(enum) ~= "table" then return end
    FLIGHT_FLAG = enum.FLIGHT_MASTER
    AUCTION_FLAG = enum.AUCTIONEER
    TRAINER_FLAG = enum.TRAINER
    if type(UnitClass) == "function" then
        local classOk, _, classFile = pcall(UnitClass, "player")
        if classOk then CLASS_FILE = plain(classFile) end
    end
    FACTION_SIDE = "A"
    if type(UnitFactionGroup) == "function" then
        local factionOk, group = pcall(UnitFactionGroup, "player")
        group = factionOk and plain(group) or nil
        if group == "Horde" then FACTION_SIDE = "H" end
    end
    local ok, ids = pcall(NpcDB.GetAllIds)
    if not ok or type(ids) ~= "table" or #ids == 0 then return end
    catalog.started = true
    local cursor = 1
    local frame = CreateFrame("Frame")
    frame:SetScript("OnUpdate", function(self)
        local budget = 400
        while budget > 0 and cursor <= #ids do
            considerNpc(ids[cursor])
            cursor = cursor + 1
            budget = budget - 1
        end
        if cursor > #ids then
            self:SetScript("OnUpdate", nil)
            finishCatalog()
        end
    end)
end

local function knownSkill(skill, known)
    if type(known) ~= "table" then return false end
    return known[skill] == true
end

local function areaLabel(areaId, fallback)
    local parent = ns.ParentArea(areaId)
    local name
    if type(ns.ZoneName) == "function" and type(parent) == "number" then
        name = ns.ZoneName(parent)
    end
    if type(name) == "string" and name ~= "" and name ~= "No zone" and name:sub(1, 5) ~= "Area " then
        return name
    end
    if type(fallback) == "string" and fallback ~= "" and fallback ~= "No zone" then return fallback end
    return "No zone"
end

-- The name of the area inside the zone, or nil when it adds nothing to the zone.
function ns.SubAreaName(subArea, zone)
    if type(subArea) ~= "number" or type(ns.ZoneName) ~= "function" then return nil end
    local name = ns.ZoneName(subArea)
    if type(name) ~= "string" then return nil end
    name = name:match("^%s*(.-)%s*$")
    if name == "" or name == zone or name == "No zone" or name:sub(1, 5) == "Area " then return nil end
    return name
end

local function npcSubArea(entry)
    local known = type(ns.NpcSubArea) == "function" and ns.NpcSubArea(entry.npcId) or nil
    if known then return known end
    if ns.ParentArea(entry.areaId) ~= entry.areaId then return entry.areaId end
    return nil
end

-- Zone and subzone. Without a known subzone the coordinates tell two places apart.
local function placeText(zone, subzone, x, y)
    if subzone then return zone .. ", " .. subzone end
    if type(x) == "number" and type(y) == "number" and x > 0 and y > 0 then
        return string.format("%s %.0f, %.0f", zone, x, y)
    end
    return zone
end

-- Where a utility stop is now. The route can still switch to another entrance.
function ns.VisitPlace(stop)
    if stop.visitKey == "auction" or type(stop.areaId) ~= "number" then return nil end
    local zone = areaLabel(stop.areaId, nil)
    return placeText(zone, ns.SubAreaName(stop.subArea, zone), stop.x, stop.y)
end

function ns.UtilityMenu(query)
    local menu = {
        ready = catalog.ready,
        auction = catalog.ready and next(catalog.auction) ~= nil,
        menus = {},
    }
    local function present(list)
        local shown = {}
        for _, entry in ipairs(list or {}) do
            local zone = areaLabel(entry.areaId, entry.zone)
            local subzone = ns.SubAreaName(npcSubArea(entry), zone)
            local matched = true
            if type(query) == "string" and query ~= "" and type(ns.CatalogMatch) == "function" then
                matched = ns.CatalogMatch(query, { entry.name, zone, subzone or "", entry.teaches }, { entry.npcId }, zone)
            end
            if matched then
                shown[#shown + 1] = {
                    npcId = entry.npcId,
                    name = entry.name,
                    areaId = entry.areaId,
                    zone = zone,
                    subzone = subzone,
                    place = placeText(zone, subzone, entry.x, entry.y),
                    teaches = entry.teaches,
                    known = list == catalog.flight and ns.FlightKnown(entry.npcId) or nil,
                }
            end
        end
        return ns.GroupByRegion(shown)
    end
    local function addMenu(title, keyPrefix, groups, tip)
        if type(groups) == "table" and #groups > 0 then
            menu.menus[#menu.menus + 1] = {
                title = title,
                keyPrefix = keyPrefix,
                groups = groups,
                tip = tip,
            }
        end
    end
    local visitTip = "The stop leaves the guide when you talk to them or reach the pin. You can add it again afterwards."
    addMenu("Flight masters", "flight:", present(catalog.flight),
        "The stop leaves the guide when you talk to them. Flight paths you already have cannot be added.")
    addMenu("Class trainers", "class:", present(catalog.class), visitTip)
    addMenu("Weapon masters", "weapon:", present(catalog.weapon), visitTip)
    local known = type(ns.KnownProfessions) == "function" and ns.KnownProfessions() or nil
    local skills = {}
    for skill in pairs(catalog.prof) do skills[#skills + 1] = skill end
    table.sort(skills, function(a, b)
        return (PROF_NAME[a] or "") < (PROF_NAME[b] or "")
    end)
    for _, skill in ipairs(skills) do
        if knownSkill(skill, known) then
            local name = PROF_NAME[skill] or ("Profession " .. skill)
            addMenu(name .. " trainers", "prof:", present(catalog.prof[skill]), visitTip)
        end
    end
    local function dungeonRows()
        local rows = {}
        if type(ns.DungeonEntrances) ~= "function" then return rows end
        for _, entry in ipairs(ns.DungeonEntrances()) do
            local parent = entry.parentArea
            if type(ns.ParentArea) == "function" then parent = ns.ParentArea(parent) or parent end
            local zone = areaLabel(parent, nil)
            local subArea = type(ns.DungeonSubArea) == "function" and ns.DungeonSubArea(entry.dungeonId) or nil
            local subzone = ns.SubAreaName(subArea, zone)
            local matched = true
            if type(query) == "string" and query ~= "" and type(ns.CatalogMatch) == "function" then
                matched = ns.CatalogMatch(query, { entry.name, zone, subzone }, { entry.dungeonId }, zone)
            end
            local place = type(entry.places) == "table" and entry.places[1] or nil
            if matched and type(place) == "table" then
                rows[#rows + 1] = {
                    npcId = entry.dungeonId,
                    name = entry.name,
                    areaId = parent,
                    zone = zone,
                    subzone = subzone,
                    place = placeText(zone, subzone),
                    x = place.x,
                    y = place.y,
                }
            end
        end
        local counts = {}
        for _, row in ipairs(rows) do
            local key = (row.name or "") .. "\031" .. (row.zone or "")
            counts[key] = (counts[key] or 0) + 1
        end
        for _, row in ipairs(rows) do
            local key = (row.name or "") .. "\031" .. (row.zone or "")
            if (counts[key] or 0) > 1 and type(row.x) == "number" and type(row.y) == "number" then
                local function trim(number)
                    local text = string.format("%.2f", number)
                    return (text:gsub("0+$", ""):gsub("%.$", ""))
                end
                row.name = string.format("%s (%s, %s)", row.name, trim(row.x), trim(row.y))
            end
        end
        return rows
    end
    addMenu("Dungeon entrances", "dungeon:", ns.GroupByRegion(dungeonRows()),
        "The stop leaves the guide when you reach the entrance. You can add it again afterwards.")
    return menu
end

local function visitStop(key, category, text, areaId, x, y, npcId)
    return {
        kind = "visit",
        visitKey = key,
        npcId = npcId,
        questName = category,
        text = text,
        areaId = areaId,
        x = x,
        y = y,
    }
end

local function findEntry(list, npcId)
    for _, entry in ipairs(list or {}) do
        if entry.npcId == npcId then return entry end
    end
    return nil
end

function ns.VisitStops(player)
    local stops = {}
    local db = type(ns.CharDB) == "function" and ns.CharDB() or nil
    local utility = db and db.utility or nil
    local dungeonById
    local function dungeonEntry(id)
        if not dungeonById then
            dungeonById = {}
            if type(ns.DungeonEntrances) == "function" then
                for _, door in ipairs(ns.DungeonEntrances()) do
                    if type(door) == "table" then dungeonById[door.dungeonId] = door end
                end
            end
        end
        return dungeonById[id]
    end
    if type(utility) == "table" then
        for key, on in pairs(utility) do
            if on == true and type(key) == "string" and key ~= "auction" then
                local kind, idText = key:match("^(%a+):(%d+)$")
                local npcId = tonumber(idText)
                if kind == "flight" and ns.FlightKnown(npcId) then
                    utility[key] = nil
                elseif kind == "dungeon" then
                    local door = dungeonEntry(npcId)
                    local places = door and door.places
                    local place = type(places) == "table" and places[1] or nil
                    if type(place) == "table" then
                        local stop = visitStop(key, "Dungeon", door.name, place.areaId, place.x, place.y, nil)
                        if #places >= 2 then stop.places = places end
                        stop.subArea = type(ns.DungeonSubArea) == "function" and ns.DungeonSubArea(npcId) or nil
                        stops[#stops + 1] = stop
                    end
                else
                    local entry
                    if kind == "flight" then entry = findEntry(catalog.flight, npcId)
                    elseif kind == "class" then entry = findEntry(catalog.class, npcId)
                    elseif kind == "weapon" then entry = findEntry(catalog.weapon, npcId)
                    elseif kind == "prof" then
                        for _, list in pairs(catalog.prof) do
                            entry = findEntry(list, npcId)
                            if entry then break end
                        end
                    end
                    if entry then
                        local category = "Visit"
                        if kind == "flight" then category = "Flight master"
                        elseif kind == "class" then category = "Class trainer"
                        elseif kind == "weapon" then category = "Weapon master"
                        elseif entry.skill then category = (PROF_NAME[entry.skill] or "Profession") .. " trainer"
                        end
                        local stop = visitStop(key, category, entry.name, entry.areaId, entry.x, entry.y, npcId)
                        stop.subArea = npcSubArea(entry)
                        stop.note = entry.teaches
                        stops[#stops + 1] = stop
                    end
                end
            end
        end
    end
    if type(utility) == "table" and utility.auction == true then
        local places = {}
        local npcIds = {}
        for _, capitalId in ipairs(CAPITALS[FACTION_SIDE] or {}) do
            local house = catalog.auction[capitalId]
            if house then
                places[#places + 1] = { areaId = house.areaId, x = house.x, y = house.y }
                for _, npcId in ipairs(house.npcIds) do npcIds[npcId] = true end
            end
        end
        if #places > 0 then
            local chosen = places[1]
            local continent = player and player.continent
            if continent and type(ns.ContinentOfArea) == "function" then
                for _, place in ipairs(places) do
                    if ns.ContinentOfArea(place.areaId) == continent then
                        chosen = place
                        break
                    end
                end
            end
            local zone = type(ns.ZoneName) == "function" and ns.ZoneName(chosen.areaId) or nil
            local stop = visitStop("auction", "Auction House", (type(zone) == "string" and zone) or "Auction House", chosen.areaId, chosen.x, chosen.y, nil)
            if #places >= 2 then stop.places = places end
            stop.auctionNpcs = npcIds
            stops[#stops + 1] = stop
        end
    end
    local custom = db and db.custom or nil
    if type(custom) == "table" then
        local ids = {}
        for id in pairs(custom) do
            if type(id) == "number" then ids[#ids + 1] = id end
        end
        table.sort(ids)
        for _, id in ipairs(ids) do
            local entry = custom[id]
            if type(entry) == "table" and type(entry.areaId) == "number"
                and type(entry.x) == "number" and type(entry.y) == "number" then
                local text = type(entry.text) == "string" and entry.text or "Custom"
                local stop = visitStop("custom:" .. id, "Custom", text, entry.areaId, entry.x, entry.y, nil)
                stop.customId = id
                stops[#stops + 1] = stop
            end
        end
    end
    local endKey = type(ns.GuideEnd) == "function" and ns.GuideEnd() or nil
    if type(endKey) == "string" then
        for _, stop in ipairs(stops) do
            if stop.visitKey == endKey then stop.guideEnd = true end
        end
    end
    return stops
end

function ns.FlightMasters()
    return catalog.flight
end

function ns.IsCapitalAuctioneer(npcId)
    return type(npcId) == "number" and catalog.auctionNpcs[npcId] == true
end

local function playerSide()
    return FACTION_SIDE or "A"
end

function ns.PlayerInCapital()
    if type(ns.PlayerLocation) ~= "function" then return false end
    local location = ns.PlayerLocation()
    local areaId = type(location) == "table" and location.areaId or nil
    local side = ns.CapitalSide(areaId)
    return side ~= nil and side == playerSide()
end

local function clearVisitSkip(key)
    local db = type(ns.CharDB) == "function" and ns.CharDB() or nil
    if type(db) ~= "table" or type(db.skipped) ~= "table" or type(key) ~= "string" then return end
    db.skipped["visit\031" .. key] = nil
end

local function utilitySelected(key)
    local db = type(ns.CharDB) == "function" and ns.CharDB() or nil
    return type(db) == "table" and type(db.utility) == "table" and db.utility[key] == true
end

function ns.CompleteVisitNpc(npcId)
    if type(npcId) ~= "number" or npcId <= 0 or type(ns.SetUtility) ~= "function" then return end
    local function drop(key)
        if not utilitySelected(key) then return false end
        clearVisitSkip(key)
        ns.SetUtility(key, false, "visit")
        return true
    end
    if drop("flight:" .. npcId) then return end
    if drop("class:" .. npcId) then return end
    if drop("weapon:" .. npcId) then return end
    if drop("prof:" .. npcId) then return end
    if ns.IsCapitalAuctioneer(npcId) then drop("auction") end
end

function ns.CompleteVisitAuction()
    if ns.PlayerInCapital() and utilitySelected("auction") and type(ns.SetUtility) == "function" then
        clearVisitSkip("auction")
        ns.SetUtility("auction", false, "visit")
    end
end

local ARRIVE = 0.5

local function planHasVisit()
    local steps = ns.lastPlan and ns.lastPlan.steps
    if type(steps) ~= "table" then return false end
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and stop.kind == "visit" then return true end
    end
    return false
end

function ns.CompleteVisitsHere()
    if type(ns.PlayerLocation) ~= "function" or not planHasVisit() then return end
    local location = ns.PlayerLocation()
    if type(location) ~= "table" or type(location.areaId) ~= "number" then return end
    if type(location.x) ~= "number" or type(location.y) ~= "number" then return end
    local steps = ns.lastPlan and ns.lastPlan.steps
    if type(steps) ~= "table" then return end
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and stop.kind == "visit" and stop.areaId == location.areaId
            and type(stop.x) == "number" and type(stop.y) == "number" then
            local dx, dy = stop.x - location.x, stop.y - location.y
            if dx * dx + dy * dy <= ARRIVE * ARRIVE then
                local removed = false
                if type(stop.customId) == "number" and type(ns.RemoveCustom) == "function" then
                    local saved = type(ns.CharDB) == "function" and ns.CharDB().custom or nil
                    if type(saved) == "table" and type(saved[stop.customId]) == "table" then
                        clearVisitSkip("custom:" .. stop.customId)
                        removed = ns.RemoveCustom(stop.customId, "visit") and true or false
                    end
                elseif ns.FlightVisit(stop) then
                    -- Only talking teaches a flight path. Walking past does not.
                    removed = false
                elseif type(stop.visitKey) == "string" and utilitySelected(stop.visitKey) and type(ns.SetUtility) == "function" then
                    clearVisitSkip(stop.visitKey)
                    ns.SetUtility(stop.visitKey, false, "visit")
                    removed = true
                end
                if removed then return end
            end
        end
    end
end

local function npcIdFromGuid(guid)
    if type(guid) ~= "string" then return nil end
    return tonumber(guid:match("-(%d+)-%x+$"))
end

function ns.VisitNpcId(unit)
    if type(UnitGUID) ~= "function" then return nil end
    local ok, guid = pcall(UnitGUID, unit or "npc")
    if not ok then return nil end
    return npcIdFromGuid(plain(guid))
end

-- The flight master the character is talking to, or the closest one in the zone.
function ns.FlightMasterHere()
    for _, unit in ipairs({ "npc", "target" }) do
        local npcId = ns.VisitNpcId(unit)
        if npcId and findEntry(catalog.flight, npcId) then return npcId end
    end
    local location = type(ns.PlayerLocation) == "function" and ns.PlayerLocation() or nil
    if type(location) ~= "table" or type(location.x) ~= "number" or type(location.y) ~= "number" then return nil end
    local best, bestGap
    for _, entry in ipairs(catalog.flight) do
        if entry.areaId == location.areaId then
            local gap = (entry.x - location.x) ^ 2 + (entry.y - location.y) ^ 2
            if gap <= 4 and (not bestGap or gap < bestGap) then best, bestGap = entry.npcId, gap end
        end
    end
    return best
end

function ns.CustomZoneGroups()
    if zoneGroups then return zoneGroups end
    if type(ns.AreaList) ~= "function" then return {} end
    local areas = ns.AreaList()
    if #areas == 0 then return {} end
    local buckets, order = {}, {}
    local function add(group, areaId, name)
        local list = buckets[group]
        if not list then
            list = {}
            buckets[group] = list
            order[#order + 1] = group
        end
        list[#list + 1] = { areaId = areaId, name = name }
    end
    for _, areaId in ipairs(areas) do
        if type(ns.IsDungeonArea) ~= "function" or not ns.IsDungeonArea(areaId) then
            local subzone = type(ns.ZoneGroup) == "function" and ns.ZoneGroup(areaId) ~= nil
            local capitalZone = ns.CapitalArea(areaId) == areaId
            if capitalZone or not subzone then
                local name = type(ns.ZoneName) == "function" and ns.ZoneName(areaId) or nil
                if type(name) == "string" and name ~= "" and name:sub(1, 5) ~= "Area " then
                    local key, label = ns.RegionOf(areaId)
                    add(key, areaId, name)
                    buckets[key].label = label
                end
            end
        end
    end
    for _, list in pairs(buckets) do
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    table.sort(order, function(a, b)
        local left, right = regionRank(a), regionRank(b)
        if left ~= right then return left < right end
        local aName = buckets[a] and buckets[a].label or a
        local bName = buckets[b] and buckets[b].label or b
        return aName < bName
    end)
    zoneGroups = {}
    for _, key in ipairs(order) do
        local list = buckets[key]
        zoneGroups[#zoneGroups + 1] = { name = list.label or key, zones = list }
    end
    return zoneGroups
end

if type(CreateFrame) == "function" then
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("GOSSIP_SHOW")
    watch:RegisterEvent("TAXIMAP_OPENED")
    watch:RegisterEvent("TRAINER_SHOW")
    watch:RegisterEvent("AUCTION_HOUSE_SHOW")
    watch:RegisterEvent("UI_INFO_MESSAGE")
    watch:SetScript("OnEvent", function(_, event, first, second)
        if not ns.ready then return end
        if event == "UI_INFO_MESSAGE" then
            -- The first talk only brings this message, without any window.
            local text = plain(type(second) == "string" and second or first)
            if type(ERR_NEWTAXIPATH) == "string" and text == ERR_NEWTAXIPATH then
                local npcId = ns.FlightMasterHere()
                if npcId then
                    ns.LearnFlight(npcId)
                    ns.CompleteVisitNpc(npcId)
                    if ns.RequestRefresh then ns.RequestRefresh("visit") end
                end
            end
            return
        end
        if event == "AUCTION_HOUSE_SHOW" then
            ns.CompleteVisitAuction()
            return
        end
        local npcId = ns.VisitNpcId("npc")
        if npcId then
            if event == "TAXIMAP_OPENED" then ns.LearnFlight(npcId) end
            ns.CompleteVisitNpc(npcId)
        end
        -- Shortest Path reads the flight map in the same moment.
        if event == "TAXIMAP_OPENED" and C_Timer and C_Timer.After then
            C_Timer.After(0.5, function()
                if ns.CheckFlights() and ns.RequestRefresh then ns.RequestRefresh("visit") end
            end)
        end
    end)
    local elapsed = 0
    watch:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + (type(delta) == "number" and delta or 0)
        if elapsed < 0.4 then return end
        elapsed = 0
        if not ns.ready or not ns.lastPlan then return end
        ns.CompleteVisitsHere()
    end)
end
