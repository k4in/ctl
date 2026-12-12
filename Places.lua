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

local catalog = {
    ready = false,
    flight = {},
    class = {},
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

local function grouped(list)
    local zones, order = {}, {}
    for _, entry in ipairs(list or {}) do
        local zone = entry.zone or "No zone"
        local bucket = zones[zone]
        if not bucket then
            bucket = {}
            zones[zone] = bucket
            order[#order + 1] = zone
        end
        bucket[#bucket + 1] = entry
    end
    table.sort(order)
    local groups = {}
    for _, zone in ipairs(order) do
        groups[#groups + 1] = { zone = zone, npcs = zones[zone] }
    end
    return groups
end

local function knownSkill(skill, known)
    if type(known) ~= "table" then return false end
    return known[skill] == true
end

function ns.UtilityMenu(query)
    local menu = {
        ready = catalog.ready,
        auction = catalog.ready and next(catalog.auction) ~= nil,
        flight = {},
        class = {},
        professions = {},
    }
    local function keep(entry)
        if type(query) ~= "string" or query == "" then return true end
        if type(ns.CatalogMatch) ~= "function" then return true end
        return ns.CatalogMatch(query, { entry.name, entry.zone }, { entry.npcId }, entry.zone)
    end
    local function filter(list)
        local matched = {}
        for _, entry in ipairs(list or {}) do
            if keep(entry) then matched[#matched + 1] = entry end
        end
        return grouped(matched)
    end
    menu.flight = filter(catalog.flight)
    menu.class = filter(catalog.class)
    local known = type(ns.KnownProfessions) == "function" and ns.KnownProfessions() or nil
    local skills = {}
    for skill in pairs(catalog.prof) do skills[#skills + 1] = skill end
    table.sort(skills)
    for _, skill in ipairs(skills) do
        if knownSkill(skill, known) then
            local zones = filter(catalog.prof[skill])
            if #zones > 0 then
                menu.professions[#menu.professions + 1] = {
                    skill = skill,
                    name = PROF_NAME[skill] or ("Profession " .. skill),
                    zones = zones,
                }
            end
        end
    end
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
    if type(utility) == "table" then
        for key, on in pairs(utility) do
            if on == true and type(key) == "string" and key ~= "auction" then
                local kind, idText = key:match("^(%a+):(%d+)$")
                local npcId = tonumber(idText)
                local entry
                if kind == "flight" then entry = findEntry(catalog.flight, npcId)
                elseif kind == "class" then entry = findEntry(catalog.class, npcId)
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
                    elseif entry.skill then category = (PROF_NAME[entry.skill] or "Profession") .. " trainer"
                    end
                    stops[#stops + 1] = visitStop(key, category, entry.name, entry.areaId, entry.x, entry.y, npcId)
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
    return stops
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

function ns.CompleteVisitsHere()
    if type(ns.PlayerLocation) ~= "function" then return end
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
            if type(ns.ZoneGroup) ~= "function" or ns.ZoneGroup(areaId) == nil then
                local name = type(ns.ZoneName) == "function" and ns.ZoneName(areaId) or nil
                if type(name) == "string" and name ~= "" and name:sub(1, 5) ~= "Area " then
                    if CAPITAL_SET[areaId] then
                        add("Capitals", areaId, name)
                    else
                        local continent = type(ns.ContinentOfArea) == "function" and ns.ContinentOfArea(areaId) or nil
                        local label = "Other"
                        if type(continent) == "number" and C_Map and C_Map.GetMapInfo then
                            local ok, info = pcall(C_Map.GetMapInfo, continent)
                            local mapName = ok and type(info) == "table" and plain(info.name) or nil
                            if type(mapName) == "string" and mapName ~= "" then label = mapName end
                        end
                        add(label, areaId, name)
                    end
                end
            end
        end
    end
    for _, list in pairs(buckets) do
        table.sort(list, function(a, b) return a.name < b.name end)
    end
    table.sort(order, function(a, b)
        if a == "Capitals" then return true end
        if b == "Capitals" then return false end
        if a == "Other" then return false end
        if b == "Other" then return true end
        return a < b
    end)
    zoneGroups = {}
    for _, name in ipairs(order) do
        zoneGroups[#zoneGroups + 1] = { name = name, zones = buckets[name] }
    end
    return zoneGroups
end

if type(CreateFrame) == "function" then
    local watch = CreateFrame("Frame")
    watch:RegisterEvent("GOSSIP_SHOW")
    watch:RegisterEvent("TAXIMAP_OPENED")
    watch:RegisterEvent("TRAINER_SHOW")
    watch:RegisterEvent("AUCTION_HOUSE_SHOW")
    watch:SetScript("OnEvent", function(_, event)
        if not ns.ready then return end
        if event == "AUCTION_HOUSE_SHOW" then
            ns.CompleteVisitAuction()
            return
        end
        local npcId = ns.VisitNpcId("npc")
        if npcId then ns.CompleteVisitNpc(npcId) end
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
