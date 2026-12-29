local _, ns = ...

local zoneNames = {}
local uiMapToArea
local areaToUi
local subToParent

local function compileMap(source)
    if type(source) == "table" then return source end
    if type(source) ~= "string" or type(loadstring) ~= "function" then return nil end
    local chunk = loadstring(source)
    if not chunk then return nil end
    local ok, result = pcall(chunk)
    if ok and type(result) == "table" then return result end
    return nil
end

local function mergeMap(base, extra)
    if type(extra) ~= "table" then return base end
    for key, value in pairs(extra) do
        if value ~= 0 then base[key] = value end
    end
    return base
end

function ns.DBReady()
    return ns.dbOpen == true
end

local dungeonAreas
local dungeonNames
local dungeonRoot
local dungeonTable

-- Battlegrounds, the tram, and city portals are in Questie's dungeon table. They are not entrances.
local SKIP_ENTRANCE = {
    [2257] = true, [2597] = true, [2917] = true, [2918] = true, [3277] = true,
    [3358] = true, [5733] = true, [5861] = true, [6298] = true, [6618] = true,
}

local function loadDungeonAreas(private)
    dungeonAreas = {}
    dungeonNames = {}
    dungeonRoot = {}
    dungeonTable = private and private.dungeons
    local dungeons = dungeonTable
    if type(dungeons) ~= "table" then return end
    for areaId, entry in pairs(dungeons) do
        if type(areaId) == "number" and areaId > 0 then
            dungeonAreas[areaId] = true
            dungeonRoot[areaId] = areaId
            local name = type(entry) == "table" and entry[1] or nil
            if type(name) == "string" and name ~= "" then dungeonNames[areaId] = name end
        end
        if type(entry) == "table" and type(entry[2]) == "table" then
            local name = type(entry[1]) == "string" and entry[1] ~= "" and entry[1] or nil
            for _, alt in ipairs(entry[2]) do
                if type(alt) == "number" and alt > 0 then
                    dungeonAreas[alt] = true
                    dungeonRoot[alt] = areaId
                    if name then dungeonNames[alt] = name end
                end
            end
        end
    end
end

function ns.ReadDungeonEntrances(source)
    local found = {}
    if type(source) ~= "table" then return {} end
    for areaId, entry in pairs(source) do
        if type(areaId) == "number" and areaId > 0 and not SKIP_ENTRANCE[areaId] and type(entry) == "table" then
            local name = entry[1]
            local places = {}
            if type(entry[4]) == "table" then
                for _, spot in ipairs(entry[4]) do
                    if type(spot) == "table" then
                        local zone, x, y = spot[1], spot[2], spot[3]
                        if type(zone) == "number" and zone > 0
                            and type(x) == "number" and type(y) == "number"
                            and x >= 0 and x <= 100 and y >= 0 and y <= 100 then
                            places[#places + 1] = { areaId = zone, x = x, y = y }
                        end
                    end
                end
            end
            if type(name) == "string" and name ~= "" and #places > 0 then
                table.sort(places, function(a, b)
                    if a.areaId ~= b.areaId then return a.areaId < b.areaId end
                    if a.x ~= b.x then return a.x < b.x end
                    return a.y < b.y
                end)
                local signature = name
                for _, place in ipairs(places) do
                    signature = string.format("%s|%d|%.2f|%.2f", signature, place.areaId, place.x, place.y)
                end
                local current = found[signature]
                if not current or areaId < current.dungeonId then
                    found[signature] = {
                        dungeonId = areaId,
                        name = name,
                        parentArea = type(entry[3]) == "number" and entry[3] or places[1].areaId,
                        places = places,
                    }
                end
            end
        end
    end
    local list = {}
    for _, entry in pairs(found) do list[#list + 1] = entry end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.dungeonId < b.dungeonId
    end)
    return list
end

local entranceList, entranceSource

function ns.DungeonEntrances()
    if ns.dbOpen == nil then ns.OpenDatabase() end
    if not entranceList or entranceSource ~= dungeonTable then
        entranceList, entranceSource = ns.ReadDungeonEntrances(dungeonTable), dungeonTable
    end
    return entranceList
end

function ns.OpenDatabase()
    if ns.dbOpen ~= nil then return ns.dbOpen end
    if type(LibQuestieDB) ~= "table" or type(QuestDB) ~= "table" or type(QuestDB.Exists) ~= "function" then
        ns.dbMessage = "QuestieDB is not loaded."
        ns.dbOpen = false
        return false
    end
    if type(LibQuestieDB.RequireContract) == "function" then
        local ok, message = LibQuestieDB.RequireContract(1)
        if not ok then
            ns.dbMessage = message or "QuestieDB contract does not match."
            ns.dbOpen = false
            return false
        end
    end

    local support = LibQuestieDB.Support and LibQuestieDB.Support.Get and LibQuestieDB.Support.Get("ZoneDB")
    local private = support and support.private
    if private then
        uiMapToArea = compileMap(private.uiMapIdToAreaId) or {}
        mergeMap(uiMapToArea, compileMap(private.uiMapIdToAreaIdOverride))
        areaToUi = compileMap(private.areaIdToUiMapId) or {}
        mergeMap(areaToUi, compileMap(private.areaIdToUiMapIdOverride))
        subToParent = compileMap(private.subZoneToParentZone) or {}
        mergeMap(subToParent, compileMap(private.subZoneToParentZoneOverride))
    else
        uiMapToArea, areaToUi, subToParent = {}, {}, {}
    end
    loadDungeonAreas(private)

    ns.dbOpen = true
    return true
end

-- 81 dungeon, 85 heroic. 62/88/89 are raids and stay unmarked.
local tagCache = {}
local fightCache = {}

function ns.QuestTagId(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    if tagCache[questId] ~= nil then
        local cached = tagCache[questId]
        if cached == false then return nil end
        return cached
    end
    local function remember(tag)
        tagCache[questId] = tag or false
        return tag
    end
    local answered = false
    if C_QuestLog and C_QuestLog.GetQuestTagInfo then
        local ok, info = pcall(C_QuestLog.GetQuestTagInfo, questId)
        if ok then
            answered = true
            if type(info) == "table" then
                local tag = ns.Plain(info.tagID)
                if type(tag) == "number" and tag > 0 then return remember(tag) end
            end
        end
    end
    if GetQuestTagInfo then
        local ok, first, second = pcall(GetQuestTagInfo, questId)
        if not ok then return nil end
        answered = true
        first, second = ns.Plain(first), ns.Plain(second)
        if type(first) == "number" and first > 0 then return remember(first) end
        if type(second) == "number" and second > 0 then return remember(second) end
    end
    if not answered then return nil end
    return remember(nil)
end

function ns.IsDungeonQuest(questId)
    if type(questId) ~= "number" or questId <= 0 then return false end
    local tag = ns.QuestTagId(questId)
    if tag == 62 or tag == 88 or tag == 89 then return false end
    if tag == 81 or tag == 85 then return true end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    if type(dungeonAreas) ~= "table" then return false end
    local zone = ns.QuestNumber(questId, "zoneOrSort")
    return zone ~= nil and dungeonAreas[zone] == true
end

function ns.IsDungeonArea(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return false end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    return type(dungeonAreas) == "table" and dungeonAreas[areaId] == true
end

function ns.DungeonName(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    local name = type(dungeonNames) == "table" and dungeonNames[areaId] or nil
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

function ns.DungeonKey(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    if type(dungeonRoot) ~= "table" then return nil end
    local key = dungeonRoot[areaId]
    if type(key) == "number" and key > 0 then return key end
    return nil
end

function ns.DungeonDoor(dungeonId, player)
    local key = ns.DungeonKey(dungeonId) or dungeonId
    if type(key) ~= "number" or key <= 0 or type(ns.DungeonEntrances) ~= "function" then return nil end
    local best, bestScore
    for _, entry in ipairs(ns.DungeonEntrances()) do
        if type(entry) == "table" and ns.DungeonKey(entry.dungeonId) == key then
            for _, place in ipairs(entry.places or {}) do
                if type(place) == "table" and type(place.areaId) == "number" then
                    local score = 0
                    if type(player) == "table" and player.areaId == place.areaId
                        and type(player.x) == "number" and type(player.y) == "number"
                        and type(place.x) == "number" and type(place.y) == "number" then
                        local dx, dy = place.x - player.x, place.y - player.y
                        score = dx * dx + dy * dy
                    elseif type(player) == "table" and type(player.areaId) == "number" then
                        score = 100000
                    end
                    if not best or score < bestScore then
                        best, bestScore = place, score
                    end
                end
            end
        end
    end
    return best
end

-- 0 means the quest does not ask for a group.
local groupSizeCache = {}

function ns.SuggestedGroup(questId)
    if type(questId) ~= "number" or questId <= 0 then return 0 end
    local cached = groupSizeCache[questId]
    if type(cached) == "number" then return cached end
    local function read(fn)
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, questId)
        if not ok then return nil end
        value = ns.Plain(value)
        if type(value) == "number" and value > 0 then return value end
    end
    local questLog = C_QuestLog
    local size = read(questLog and questLog.GetSuggestedGroupSize)
        or read(GetSuggestedGroupSize)
        or 0
    groupSizeCache[questId] = size
    return size
end

-- Tag 1 is the elite/group marker. A suggested group counts too.
-- Dungeon quests keep the dungeon mark instead.
function ns.IsGroupQuest(questId)
    if type(questId) ~= "number" or questId <= 0 then return false end
    if ns.IsDungeonQuest(questId) then return false end
    local tag = ns.QuestTagId(questId)
    if tag == 1 then return true end
    -- Another tag, such as a raid, keeps its own mark. Only an untagged quest
    -- with a suggested group is a plain group quest.
    if tag ~= nil then return false end
    return ns.SuggestedGroup(questId) > 0
end

local callCache = {}
local CALL_MISSING = {}
-- What QuestieDB says about spawns. It only changes with a correction or a language.
local pointCache = {}
local zoneLabels = {}
local dropRates = {}
local dataStamp

-- Every correction replaces the overlay table, so the tables themselves are the stamp.
local function readStamp()
    local l10n = type(LibQuestieDB) == "table" and LibQuestieDB.l10n or nil
    local stamp = { type(l10n) == "table" and l10n.currentLocale or false }
    for index, db in ipairs({ QuestDB or false, NpcDB or false, ItemDB or false, ObjectDB or false }) do
        local overlay = type(db) == "table" and db.overlay or nil
        if type(overlay) ~= "table" then return nil end
        stamp[index + 1] = overlay
    end
    return stamp
end

-- Drops everything read from QuestieDB once its data changed. Without a stamp
-- it cannot tell, so it always drops.
function ns.CheckQuestData()
    local stamp = readStamp()
    local same = stamp ~= nil and dataStamp ~= nil
    if same then
        for index = 1, 5 do
            if stamp[index] ~= dataStamp[index] then same = false break end
        end
    end
    if same then return end
    dataStamp = stamp
    callCache = {}
    pointCache = {}
    zoneLabels = {}
    dropRates = {}
end

function ns.InvalidateQuestCache()
    ns.CheckQuestData()
    zoneLabels = {}
    dropRates = {}
    tagCache = {}
    groupSizeCache = {}
    fightCache = {}
    if type(ns.BumpChainCache) == "function" then ns.BumpChainCache() end
end

function ns.QuestCall(questId, field)
    if not ns.DBReady() or type(questId) ~= "number" then return nil end
    local slot = callCache[questId]
    if slot and slot[field] ~= nil then
        local cached = slot[field]
        if cached == CALL_MISSING then return nil end
        return cached
    end
    local fn = QuestDB[field]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, questId)
    if not ok then return nil end
    if not slot then
        slot = {}
        callCache[questId] = slot
    end
    if value == nil then
        slot[field] = CALL_MISSING
        return nil
    end
    slot[field] = value
    return value
end

function ns.QuestNumber(questId, field)
    local value = ns.QuestCall(questId, field)
    if type(value) ~= "number" or value == 0 then return nil end
    return value
end

function ns.QuestList(questId, field)
    local value = ns.QuestCall(questId, field)
    if type(value) ~= "table" then return {} end
    return value
end

function ns.QuestExists(questId)
    if not ns.DBReady() or type(questId) ~= "number" then return false end
    local ok, value = pcall(QuestDB.Exists, questId)
    return ok and value == true
end

function ns.QuestName(questId)
    local name = ns.QuestCall(questId, "name")
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

function ns.ZoneName(areaId)
    if type(areaId) ~= "number" or areaId == 0 then return "No zone" end
    local cached = zoneNames[areaId]
    if cached then return cached end
    local name
    if C_Map and C_Map.GetAreaInfo then
        local ok, result = pcall(C_Map.GetAreaInfo, areaId)
        if ok then name = ns.Plain(result) end
    end
    if type(name) ~= "string" or name == "" then name = "Area " .. areaId end
    zoneNames[areaId] = name
    return name
end

local CONTINENT = Enum and Enum.UIMapType and Enum.UIMapType.Continent or 2

local function continentOfMap(mapId)
    local guard = 0
    while type(mapId) == "number" and mapId > 0 and guard < 10 do
        local ok, info = pcall(C_Map.GetMapInfo, mapId)
        if not ok or type(info) ~= "table" then return nil end
        local mapType = ns.Plain(info.mapType)
        if mapType == CONTINENT then return mapId end
        local parent = ns.Plain(info.parentMapID)
        if type(parent) ~= "number" or parent == 0 or parent == mapId then return nil end
        mapId = parent
        guard = guard + 1
    end
    return nil
end

function ns.UiMap(areaId)
    if ns.dbOpen == nil then ns.OpenDatabase() end
    if type(areaToUi) ~= "table" or type(areaId) ~= "number" or areaId <= 0 then return nil end
    local mapId = areaToUi[areaId]
    if type(mapId) == "number" and mapId > 0 then return mapId end
    return nil
end

-- Plan coordinates are questie-style 0-100. Shortest Path wants 0-1.
function ns.MapFraction(value)
    if type(value) ~= "number" then return nil end
    local fraction = value / 100
    if fraction < 0 or fraction > 1 then return nil end
    return fraction
end

function ns.HasMapPoint(stop)
    if type(stop) ~= "table" then return false end
    return ns.UiMap(stop.areaId) ~= nil
        and ns.MapFraction(stop.x) ~= nil
        and ns.MapFraction(stop.y) ~= nil
end

function ns.AreaList()
    if ns.dbOpen == nil then ns.OpenDatabase() end
    local list = {}
    if type(areaToUi) ~= "table" then return list end
    for areaId, mapId in pairs(areaToUi) do
        if type(areaId) == "number" and areaId > 0 and type(mapId) == "number" and mapId > 0 then
            list[#list + 1] = areaId
        end
    end
    table.sort(list)
    return list
end

local continents = {}

function ns.ContinentOfArea(areaId)
    if not areaToUi or type(areaId) ~= "number" then return nil end
    local mapId = areaToUi[areaId]
    if type(mapId) ~= "number" or mapId == 0 then return nil end
    local known = continents[mapId]
    if known then return known end
    known = continentOfMap(mapId)
    continents[mapId] = known
    return known
end

local function areaFromMap(mapId)
    if not uiMapToArea or type(mapId) ~= "number" then return nil end
    local areaId = uiMapToArea[mapId]
    if type(areaId) == "number" and areaId > 0 then return areaId end
    return nil
end

function ns.PlayerLocation()
    local location = {}
    if GetZoneText then
        local name = ns.Plain(GetZoneText())
        if type(name) == "string" and name ~= "" then location.zoneName = name end
    end
    if not C_Map or not C_Map.GetBestMapForUnit then return location end

    local ok, mapId = pcall(C_Map.GetBestMapForUnit, "player")
    mapId = ok and ns.Plain(mapId) or nil
    if type(mapId) ~= "number" then return location end

    local posOk, pos = pcall(C_Map.GetPlayerMapPosition, mapId, "player")
    if posOk and pos and pos.GetXY then
        local x, y = pos:GetXY()
        x, y = ns.Plain(x), ns.Plain(y)
        if type(x) == "number" and type(y) == "number" then
            location.x, location.y = x * 100, y * 100
        end
    end

    local areaId = areaFromMap(mapId)
    local walked = false
    local guard = 0
    local cursor = mapId
    while not areaId and guard < 8 do
        local infoOk, info = pcall(C_Map.GetMapInfo, cursor)
        if not infoOk or type(info) ~= "table" then break end
        local parent = ns.Plain(info.parentMapID)
        if type(parent) ~= "number" or parent == 0 then break end
        cursor = parent
        areaId = areaFromMap(cursor)
        walked = true
        guard = guard + 1
    end

    location.areaId = areaId
    if walked then
        location.x, location.y = nil, nil
    end
    if areaId then location.continent = ns.ContinentOfArea(areaId) end
    return location
end

-- Forever copied some class quests onto new ids and left the class and the
-- chain link on the old id. Filled once, then quest checks use it.
local copyMeta, copyGroups
local copiesReady = false

-- The parent zone of a subzone, walked at most six steps. Nil when this area is already the zone.
function ns.ZoneGroup(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    if type(subToParent) ~= "table" then return nil end
    local cursor, top = areaId, nil
    for _ = 1, 6 do
        local parent = subToParent[cursor]
        if type(parent) ~= "number" or parent <= 0 or parent == cursor then break end
        top = parent
        cursor = parent
    end
    return top
end

function ns.PlayerCanTake(questId)
    if not ns.QuestExists(questId) then return false end

    local classMask
    local indexed = copiesReady and copyMeta and copyMeta[questId]
    if indexed then
        -- A copied quest has no class of its own. The matching items carry one.
        if type(indexed.class) == "number" and indexed.class ~= 0 then
            classMask = indexed.class
        else
            classMask = indexed.inherited
        end
    else
        classMask = ns.QuestCall(questId, "requiredClasses")
    end
    if type(classMask) == "number" and classMask ~= 0 and LibQuestieDB.Enum and LibQuestieDB.Enum.classKeys then
        local _, classFile = UnitClass("player")
        local classBit = classFile and LibQuestieDB.Enum.classKeys[classFile]
        if classBit and ns.Band(classMask, classBit) == 0 then return false end
    end

    local raceMask = ns.QuestCall(questId, "requiredRaces")
    if type(raceMask) == "number" and raceMask ~= 0 and LibQuestieDB.Enum and LibQuestieDB.Enum.raceMaskById then
        local _, _, raceId = UnitRace("player")
        raceId = ns.Plain(raceId)
        local raceBit = type(raceId) == "number" and LibQuestieDB.Enum.raceMaskById[raceId]
        if raceBit and ns.Band(raceMask, raceBit) == 0 then return false end
    end

    return true
end

-- Questie treats a missing requiredLevel as the quest level. Zero is missing.
function ns.QuestRequiredLevel(questId)
    if type(questId) ~= "number" then return nil end
    local required = ns.QuestNumber(questId, "requiredLevel")
    if type(required) == "number" and required > 0 then return required end
    local questLevel = ns.QuestNumber(questId, "questLevel")
    if type(questLevel) == "number" and questLevel > 0 then return questLevel end
    return nil
end

function ns.QuestLevelLocked(questId)
    local required = ns.QuestRequiredLevel(questId)
    if type(required) ~= "number" then return false end
    local player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    if type(player) ~= "number" or player <= 0 then return false end
    return player < required
end

function ns.LevelGateUnlocked(plan)
    local player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    if type(player) ~= "number" or player <= 0 then return false end
    for _, stop in ipairs(plan and plan.steps or {}) do
        if type(stop) == "table" and stop.kind == "level"
            and type(stop.requiredLevel) == "number" and player >= stop.requiredLevel then
            return true
        end
    end
    return false
end

-- A log refresh can drop the Reach level step before the level-up rebuild runs.
-- The accept steps of those quests are still in the old order.
function ns.LevelUnlockNeedsRebuild(plan, oldLevel, newLevel)
    if ns.LevelGateUnlocked(plan) then return true end
    if type(oldLevel) ~= "number" or type(newLevel) ~= "number" or newLevel <= oldLevel then
        return false
    end
    for _, stop in ipairs(plan and plan.steps or {}) do
        if type(stop) == "table" and stop.kind == "level" then return true end
        if type(stop) == "table" and stop.kind == "accept" and type(stop.questId) == "number" then
            local required = ns.QuestRequiredLevel and ns.QuestRequiredLevel(stop.questId)
            if type(required) == "number" and oldLevel < required and newLevel >= required then
                return true
            end
        end
        if type(stop) == "table" and stop.kind == "objective" and type(stop.questId) == "number" then
            if ns.ObjectiveOverCap and ns.ObjectiveOverCap(stop, oldLevel) and not ns.ObjectiveOverCap(stop, newLevel) then
                return true
            end
        end
    end
    return false
end

-- Highest combat level this quest asks for. Quest level covers talk and
-- explore steps. Kill and collect steps also use the objective mobs.
function ns.QuestFightLevel(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    local cached = fightCache[questId]
    if cached ~= nil then
        if cached == false then return nil end
        return cached
    end
    local best = ns.QuestNumber(questId, "questLevel") or 0
    local function raiseNpc(id)
        if type(id) ~= "number" or id <= 0 or type(NpcDB) ~= "table" then return end
        local level
        if type(NpcDB.maxLevel) == "function" then
            local ok, value = pcall(NpcDB.maxLevel, id)
            if ok and type(value) == "number" and value > 0 then level = value end
        end
        if not level and type(NpcDB.minLevel) == "function" then
            local ok, value = pcall(NpcDB.minLevel, id)
            if ok and type(value) == "number" and value > 0 then level = value end
        end
        if level and level > best then best = level end
    end
    local function raiseIds(ids)
        if type(ids) == "number" then
            raiseNpc(ids)
            return
        end
        if type(ids) ~= "table" then return end
        for _, id in ipairs(ids) do raiseNpc(id) end
    end
    local function raiseItem(itemId)
        if type(itemId) ~= "number" or itemId <= 0 then return end
        if type(ItemDB) ~= "table" or type(ItemDB.npcDrops) ~= "function" then return end
        local ok, drops = pcall(ItemDB.npcDrops, itemId)
        if ok then raiseIds(drops) end
    end
    local objectives = ns.QuestCall(questId, "objectives")
    if type(objectives) == "table" then
        for _, listIndex in ipairs({ 1, 5 }) do
            local list = objectives[listIndex]
            if type(list) == "table" then
                for _, entry in ipairs(list) do
                    if type(entry) == "table" then
                        raiseIds(entry[1])
                    end
                end
            end
        end
        if type(objectives[3]) == "table" then
            for _, entry in ipairs(objectives[3]) do
                if type(entry) == "table" then raiseItem(entry[1]) end
            end
        end
        if type(objectives[6]) == "table" then
            for _, entry in ipairs(objectives[6]) do
                if type(entry) == "table" then raiseItem(entry[3]) end
            end
        end
    end
    -- A finished collect item can have no drop of its own. The source items still name the mobs.
    local sources = ns.QuestCall(questId, "requiredSourceItems")
    if type(sources) == "table" then
        for _, itemId in ipairs(sources) do raiseItem(itemId) end
    end
    if best <= 0 then
        fightCache[questId] = false
        return nil
    end
    fightCache[questId] = best
    return best
end

-- How many levels above the player an objective may sit and still stay in
-- the front of the route. Accepting the quest uses the required level instead.
function ns.LevelCap()
    local db = type(ns.CharDB) == "function" and ns.CharDB() or nil
    local cap = type(db) == "table" and db.levelCap or 1
    if type(cap) ~= "number" then cap = 1 end
    cap = math.floor(cap + 0.5)
    if cap < -2 then return -2 end
    if cap > 5 then return 5 end
    return cap
end

local function remainingNeed(stop)
    local need = stop and stop.numRequired
    if type(need) ~= "number" or need < 1 then return 1 end
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    local left = need - got
    if left < 1 then return 1 end
    return left
end

-- Talk steps have no fight. A high-level NPC that only needs a conversation
-- stays in the route.
function ns.TalkObjective(stop)
    return type(stop) == "table" and stop.kind == "objective" and stop.icon == "talk"
end

function ns.SpawnWithinCap(point, player, cap)
    if type(point) ~= "table" then return false end
    if type(point.level) ~= "number" or point.level <= 0 then return true end
    if type(player) ~= "number" or player <= 0 then return true end
    if type(cap) ~= "number" then cap = ns.LevelCap() end
    return point.level - player <= cap
end

-- The Cozy Sleeping Bag chain only walks from note to note, so its quest levels
-- (22 to 32) say nothing about a fight. It stays in the route at every level.
-- The required level of 14 still counts, because the game does not offer it earlier.
-- This list is enough as an exception for one chain. If more chains need this,
-- think about a general rule instead of adding ids here.
local ANY_LEVEL_QUESTS = {
    [79007] = true, -- ... and that note you found (Horde)
    [79008] = true, -- ... and that note you found (Alliance)
    [79192] = true, -- Stepping Stones
    [79980] = true, -- Scramble
    [79974] = true, -- Wet Job
    [79975] = true, -- Eagle's Fist
    [79976] = true, -- This Must Be The Place
}

-- Combat sources decide the cap. One easy outlier is not enough when most
-- spawns are too high. Talk steps never count as a fight.
function ns.ObjectiveOverCap(stop, player)
    if type(stop) ~= "table" or stop.kind ~= "objective" or type(stop.questId) ~= "number" then
        return false
    end
    if ANY_LEVEL_QUESTS[stop.questId] then return false end
    if ns.TalkObjective(stop) then return false end
    if player == nil then
        player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    end
    if type(player) ~= "number" or player <= 0 then return false end
    local cap = ns.LevelCap()
    local combat, usable, open = 0, 0, 0
    if type(stop.spawns) == "table" then
        for _, point in ipairs(stop.spawns) do
            if type(point) == "table" then
                if type(point.level) == "number" and point.level > 0 then
                    combat = combat + 1
                    if ns.SpawnWithinCap(point, player, cap) then usable = usable + 1 end
                else
                    open = open + 1
                end
            end
        end
    end
    if open > 0 then return false end
    if combat == 0 then
        local fight = ns.QuestNumber(stop.questId, "questLevel")
        if type(fight) ~= "number" or fight <= 0 then return false end
        return fight - player > cap
    end
    if usable == 0 then return true end
    local need = remainingNeed(stop)
    if usable < need and usable < combat then return true end
    if need <= 1 and usable == 1 and combat > 1 then return true end
    return false
end

local COPY_BUDGET = 80
local copyCallbacks, copyDriver

local function singleClass(mask)
    return type(mask) == "number" and mask > 0 and ns.Band(mask, mask - 1) == 0
end

local function npcList(questId, field)
    local value = ns.QuestCall(questId, field)
    local raw = type(value) == "table" and value[1] or nil
    local list = {}
    if type(raw) ~= "table" then return list end
    for _, npcId in ipairs(raw) do
        if type(npcId) == "number" and npcId > 0 then list[#list + 1] = npcId end
    end
    return list
end

local function hasChainLink(questId)
    if ns.QuestNumber(questId, "nextQuestInChain") then return true end
    if ns.QuestNumber(questId, "parentQuest") then return true end
    local pre = ns.QuestList(questId, "preQuestSingle")
    return type(pre) == "table" and type(pre[1]) == "number" and pre[1] ~= 0
end

local function itemSignature(questId)
    local objectives = ns.QuestCall(questId, "objectives")
    local items = type(objectives) == "table" and objectives[3] or nil
    if type(items) ~= "table" then return nil end
    local ids = {}
    for _, entry in ipairs(items) do
        local itemId = type(entry) == "table" and entry[1] or nil
        if type(itemId) == "number" and itemId > 0 then ids[#ids + 1] = itemId end
    end
    if #ids == 0 then return nil end
    table.sort(ids)
    local parts = {}
    for index, itemId in ipairs(ids) do parts[index] = tostring(itemId) end
    return table.concat(parts, ",")
end

local function sharesNpc(left, right)
    if type(left) ~= "table" or type(right) ~= "table" then return false end
    for _, a in ipairs(left) do
        for _, b in ipairs(right) do
            if a == b then return true end
        end
    end
    return false
end

local function allQuestIds()
    if type(QuestDB) ~= "table" or type(QuestDB.GetAllIds) ~= "function" then return nil end
    local ok, source = pcall(QuestDB.GetAllIds)
    if not ok or type(source) ~= "table" then return nil end
    local list = {}
    if #source > 0 then
        for index = 1, #source do
            local id = source[index]
            if type(id) == "number" and id > 0 then list[#list + 1] = id end
        end
    end
    if #list == 0 then
        for id in pairs(source) do
            if type(id) == "number" and id > 0 then list[#list + 1] = id end
        end
        table.sort(list)
    end
    return list
end

local copyNames, copyWork, copyCursor, copyPhase

local function readCopyMeta(questId)
    local name = ns.QuestName(questId)
    if type(name) ~= "string" or name == "" then name = nil end
    local classMask = ns.QuestCall(questId, "requiredClasses")
    if type(classMask) ~= "number" or classMask == 0 then classMask = nil end
    copyMeta[questId] = {
        name = name,
        class = classMask,
        link = hasChainLink(questId),
        starters = npcList(questId, "startedBy"),
        finishers = npcList(questId, "finishedBy"),
    }
    if not name then return end
    local bucket = copyNames[name]
    if not bucket then
        bucket = {}
        copyNames[name] = bucket
    end
    bucket[#bucket + 1] = questId
end

local function readCopyItems(questId)
    local row = copyMeta[questId]
    if not row or not row.name then return end
    local items = itemSignature(questId)
    if not items then return end
    local sig = row.name .. "\0" .. items
    row.sig = sig
    local group = copyGroups[sig]
    if not group then
        group = {}
        copyGroups[sig] = group
    end
    group[#group + 1] = questId
end

local function inheritCopyClasses()
    for _, group in pairs(copyGroups) do
        local mask, agree = nil, true
        for _, id in ipairs(group) do
            local classMask = copyMeta[id].class
            if singleClass(classMask) then
                if not mask then
                    mask = classMask
                elseif mask ~= classMask then
                    agree = false
                    break
                end
            end
        end
        -- One class on the whole item set. A mask of several classes is left alone.
        if agree and singleClass(mask) then
            for _, id in ipairs(group) do
                local row = copyMeta[id]
                if row.class == nil then row.inherited = mask end
            end
        end
    end
end

local function logHasQuest(questId)
    local live = ns.liveQuestIds
    if type(live) == "table" then return live[questId] == true end
    local plan = ns.planLogIds
    if type(plan) == "table" then return plan[questId] == true end
    return false
end

-- The classic id the chain walker should follow. A live copy has no link.
function ns.ChainSourceId(questId)
    if not copiesReady or type(questId) ~= "number" then return questId end
    local row = copyMeta[questId]
    if not row or row.link or not row.sig then return questId end
    local group = copyGroups[row.sig]
    if not group then return questId end
    local found
    for _, id in ipairs(group) do
        local other = copyMeta[id]
        if id ~= questId and other and other.link and ns.PlayerCanTake(id) then
            if found then return questId end
            found = id
        end
    end
    return found or questId
end

-- The id the player can actually accept. The chain link stays on the classic id.
function ns.LiveChainId(classicId, parentId)
    if not copiesReady or type(classicId) ~= "number" then return classicId end
    local row = copyMeta[classicId]
    if not row or not row.link or not row.sig then return classicId end
    local group = copyGroups[row.sig]
    if not group then return classicId end
    if logHasQuest(classicId) then return classicId end

    local parent = type(parentId) == "number" and copyMeta[parentId] or nil
    local logged, loggedCount = nil, 0
    local giverPick, giverCount = nil, 0
    for _, id in ipairs(group) do
        if id ~= classicId then
            -- The log id is the quest the character accepted, even if the
            -- class filter would not have offered that copy.
            if logHasQuest(id) then
                loggedCount = loggedCount + 1
                logged = id
            elseif ns.PlayerCanTake(id) then
                local other = copyMeta[id]
                local fromParent = parent and sharesNpc(other.starters, parent.finishers)
                local sameGiver = sharesNpc(other.starters, row.starters)
                if fromParent and not sameGiver then
                    giverCount = giverCount + 1
                    giverPick = id
                end
            end
        end
    end
    if loggedCount == 1 then return logged end
    if loggedCount > 1 or not singleClass(row.class) then return classicId end
    if giverCount == 1 then return giverPick end
    return classicId
end

-- Every id the same quest is known under. Two linked quests are separate steps
-- of a chain, even when they share a name and an item.
function ns.QuestCopies(questId)
    local ids = { questId }
    local row = copiesReady and copyMeta[questId] or nil
    local group = row and row.sig and copyGroups[row.sig] or nil
    for _, id in ipairs(group or {}) do
        local other = copyMeta[id]
        if id ~= questId and other and not (row.link and other.link) then ids[#ids + 1] = id end
    end
    return ids
end

function ns.QuestCopiesReady()
    return copiesReady
end

local function fireCopyCallbacks()
    if type(ns.InvalidateQuestCache) == "function" then ns.InvalidateQuestCache() end
    local pending = copyCallbacks or {}
    copyCallbacks = {}
    local hadPlan = ns.lastPlan ~= nil
    for _, fn in ipairs(pending) do
        pcall(fn)
    end
    if hadPlan and type(ns.RequestRefresh) == "function" then
        ns.RequestRefresh("plan")
    end
end

local function finishCopyIndex()
    inheritCopyClasses()
    copiesReady = true
    copyDriver = nil
    copyWork = nil
    fireCopyCallbacks()
end

-- Reads every quest once. Same-name quests then compare required items.
function ns.RebuildQuestCopies()
    if copyDriver then
        copyDriver:SetScript("OnUpdate", nil)
        copyDriver = nil
    end
    copyMeta, copyGroups, copyNames = {}, {}, {}
    local ids = allQuestIds()
    if not ids then
        copiesReady = true
        return false
    end
    for _, id in ipairs(ids) do readCopyMeta(id) end
    for _, bucket in pairs(copyNames) do
        if #bucket > 1 then
            for _, id in ipairs(bucket) do readCopyItems(id) end
        end
    end
    inheritCopyClasses()
    copiesReady = true
    copyWork = nil
    if type(ns.InvalidateQuestCache) == "function" then ns.InvalidateQuestCache() end
    return true
end

function ns.StartQuestCopies(onDone)
    if copiesReady then
        if type(onDone) == "function" then onDone() end
        return
    end
    if type(onDone) == "function" then
        copyCallbacks = copyCallbacks or {}
        copyCallbacks[#copyCallbacks + 1] = onDone
    end
    if copyDriver then return end
    if type(CreateFrame) ~= "function" then
        ns.RebuildQuestCopies()
        fireCopyCallbacks()
        return
    end
    copyMeta, copyGroups, copyNames = {}, {}, {}
    copyWork = allQuestIds()
    if not copyWork then
        copiesReady = true
        fireCopyCallbacks()
        return
    end
    copyCursor, copyPhase = 1, "meta"
    copyDriver = CreateFrame("Frame")
    copyDriver:SetScript("OnUpdate", function(self)
        local budget = COPY_BUDGET
        while budget > 0 do
            if copyPhase == "meta" then
                if copyCursor > #copyWork then
                    local work = {}
                    for _, bucket in pairs(copyNames) do
                        if #bucket > 1 then
                            for _, id in ipairs(bucket) do work[#work + 1] = id end
                        end
                    end
                    copyWork, copyCursor, copyPhase = work, 1, "items"
                else
                    readCopyMeta(copyWork[copyCursor])
                    copyCursor = copyCursor + 1
                    budget = budget - 1
                end
            elseif copyCursor > #copyWork then
                self:SetScript("OnUpdate", nil)
                finishCopyIndex()
                return
            else
                readCopyItems(copyWork[copyCursor])
                copyCursor = copyCursor + 1
                budget = budget - 1
            end
        end
    end)
end

local function entityName(db, id)
    if type(id) ~= "number" or not db or type(db.name) ~= "function" then return nil end
    local ok, name = pcall(db.name, id)
    if ok and type(name) == "string" and name ~= "" then return name end
    return nil
end

local function entitySpawns(db, id)
    if type(id) ~= "number" or not db or type(db.spawns) ~= "function" then return nil end
    local ok, spawns = pcall(db.spawns, id)
    if ok and type(spawns) == "table" then return spawns end
    return nil
end

local function considerPoint(best, areaId, x, y, player, preferArea)
    if type(x) ~= "number" or type(y) ~= "number" or x < 0 or y < 0 then return best end
    local score = 300000
    if player and areaId == player.areaId then
        if player.x and player.y then
            local dx, dy = x - player.x, y - player.y
            score = dx * dx + dy * dy
        else
            score = 0
        end
    elseif preferArea and areaId == preferArea then
        score = 100000
    end
    if not best or score < best.score then
        return { areaId = areaId, x = x, y = y, score = score }
    end
    return best
end

local function bestPoint(spawns, player, preferArea)
    if type(spawns) ~= "table" then return nil end
    local best
    for areaId, list in pairs(spawns) do
        if type(areaId) == "number" and type(list) == "table" then
            for _, coord in ipairs(list) do
                if type(coord) == "table" then
                    best = considerPoint(best, areaId, coord[1], coord[2], player, preferArea)
                end
            end
        end
    end
    return best
end

-- A moving quest giver has no static spawn. Questie then pins the first waypoint.
local function bestWaypoint(db, ids, player, preferArea)
    if type(ids) ~= "table" or type(db) ~= "table" or type(db.waypoints) ~= "function" then return nil end
    local best
    for _, id in ipairs(ids) do
        if type(id) == "number" and id > 0 then
            local ok, routes = pcall(db.waypoints, id)
            if ok and type(routes) == "table" then
                for areaId, paths in pairs(routes) do
                    if type(areaId) == "number" and type(paths) == "table" then
                        local path = paths[1]
                        local row = path
                        if type(path) == "table" and type(path[1]) == "table" then row = path[1] end
                        if type(row) == "table" then
                            local point = considerPoint(nil, areaId, row[1], row[2], player, preferArea)
                            if point and (not best or point.score < best.score) then
                                point.name = entityName(db, id)
                                best = point
                            end
                        end
                    end
                end
            end
        end
    end
    return best
end

-- Points this close on the zone map belong to one camp. A gap of 6 splits the
-- two Ice Thistle herds in Winterspring; 8 joins them into one band.
local CAMP_GAP = 6
local CAMP_MEAN = 6

local function sourceLevel(db, id)
    if type(id) ~= "number" or id <= 0 or type(db) ~= "table" then return nil end
    local level
    if type(db.maxLevel) == "function" then
        local ok, value = pcall(db.maxLevel, id)
        if ok and type(value) == "number" and value > 0 then level = value end
    end
    if not level and type(db.minLevel) == "function" then
        local ok, value = pcall(db.minLevel, id)
        if ok and type(value) == "number" and value > 0 then level = value end
    end
    return level
end

-- The returned list is shared. Callers read it and never change it.
local readSpawnPoints

local function spawnPoints(db, ids, idLimit, pointLimit, combat)
    if type(ids) ~= "table" or type(db) ~= "table" then return readSpawnPoints(db, ids, idLimit, pointLimit, combat) end
    local parts = { tostring(idLimit), tostring(pointLimit), combat and "c" or "-" }
    for _, id in ipairs(ids) do parts[#parts + 1] = tostring(id) end
    local key = table.concat(parts, ",")
    local byDb = pointCache[db]
    if not byDb then
        byDb = {}
        pointCache[db] = byDb
    end
    local points = byDb[key]
    if not points then
        points = readSpawnPoints(db, ids, idLimit, pointLimit, combat)
        byDb[key] = points
    end
    return points
end

function readSpawnPoints(db, ids, idLimit, pointLimit, combat)
    local points = {}
    if type(ids) ~= "table" then return points end
    local seen = 0
    for _, id in ipairs(ids) do
        if type(id) == "number" and id > 0 then
            seen = seen + 1
            if idLimit and seen > idLimit then break end
            local spawns = entitySpawns(db, id)
            if type(spawns) == "table" then
                local name = entityName(db, id)
                local level = combat and sourceLevel(db, id) or nil
                local zones = {}
                for areaId in pairs(spawns) do
                    if type(areaId) == "number" then zones[#zones + 1] = areaId end
                end
                table.sort(zones)
                for _, areaId in ipairs(zones) do
                    local list = spawns[areaId]
                    if type(list) == "table" then
                        for _, coord in ipairs(list) do
                            if type(coord) == "table" and type(coord[1]) == "number" and type(coord[2]) == "number"
                                and ns.MapFraction(coord[1]) and ns.MapFraction(coord[2]) then
                                points[#points + 1] = {
                                    areaId = areaId,
                                    x = coord[1],
                                    y = coord[2],
                                    name = name,
                                    npcId = combat and id or nil,
                                    level = level,
                                }
                                if pointLimit and #points >= pointLimit then return points end
                            end
                        end
                    end
                end
            end
        end
    end
    return points
end

local function chosenPoint(points, player, preferArea)
    local best, winner
    for _, point in ipairs(points) do
        local scored = considerPoint(best, point.areaId, point.x, point.y, player, preferArea)
        if scored ~= best then
            best, winner = scored, point
        end
    end
    if not best or not winner then return nil end
    best.name = winner.name
    best.score = nil
    return best
end

local function meanPoint(points)
    local sx, sy, names, bestName, bestCount = 0, 0, {}, nil, nil
    for _, point in ipairs(points) do
        sx = sx + point.x
        sy = sy + point.y
        if type(point.name) == "string" and point.name ~= "" then
            names[point.name] = (names[point.name] or 0) + 1
            if not bestCount or names[point.name] > bestCount then
                bestName, bestCount = point.name, names[point.name]
            end
        end
    end
    return {
        areaId = points[1].areaId,
        x = sx / #points,
        y = sy / #points,
        name = bestName,
    }
end

-- The camps only depend on the points, not on the player. Weak keys drop them
-- together with the list they came from.
local campCache = setmetatable({}, { __mode = "k" })

local function campGroups(points)
    local known = campCache[points]
    if known then return known end
    local camps = {}
    local byZone, zoneOrder = {}, {}
    for index, point in ipairs(points) do
        if type(point) == "table" and type(point.areaId) == "number" then
            local bucket = byZone[point.areaId]
            if not bucket then
                bucket = {}
                byZone[point.areaId] = bucket
                zoneOrder[#zoneOrder + 1] = point.areaId
            end
            bucket[#bucket + 1] = { point = point, index = index }
        end
    end
    local gap2 = CAMP_GAP * CAMP_GAP
    for _, zone in ipairs(zoneOrder) do
        local bucket = byZone[zone]
        local parent = {}
        for index = 1, #bucket do parent[index] = index end
        local function find(index)
            while parent[index] ~= index do
                parent[index] = parent[parent[index]]
                index = parent[index]
            end
            return index
        end
        -- Two points within the gap are at most one cell apart.
        local cells = {}
        for index = 1, #bucket do
            local point = bucket[index].point
            local cx, cy = math.floor(point.x / CAMP_GAP), math.floor(point.y / CAMP_GAP)
            for column = cx - 1, cx + 1 do
                for line = cy - 1, cy + 1 do
                    for _, other in ipairs(cells[column * 1000 + line] or {}) do
                        local near = bucket[other].point
                        local dx, dy = near.x - point.x, near.y - point.y
                        if dx * dx + dy * dy <= gap2 then
                            local ra, rb = find(other), find(index)
                            if ra ~= rb then parent[rb] = ra end
                        end
                    end
                end
            end
            local cell = cx * 1000 + cy
            cells[cell] = cells[cell] or {}
            table.insert(cells[cell], index)
        end
        local groups, order = {}, {}
        for index = 1, #bucket do
            local root = find(index)
            local group = groups[root]
            if not group then
                group = {}
                groups[root] = group
                order[#order + 1] = group
            end
            group[#group + 1] = bucket[index]
        end
        table.sort(order, function(a, b) return a[1].index < b[1].index end)
        for _, group in ipairs(order) do
            local members = {}
            for _, entry in ipairs(group) do members[#members + 1] = entry.point end
            camps[#camps + 1] = members
        end
    end
    campCache[points] = camps
    return camps
end

-- One place per camp. Camps are split by zone, then by a gap on that zone's
-- map. Six or more points use their mean. A smaller camp keeps the old rule:
-- nearest point in the player's zone, otherwise the first listed point, with
-- the quest zone ahead of any other zone.
function ns.CampPlaces(points, player, preferArea)
    if type(points) ~= "table" or points[1] == nil then return nil end
    local places = {}
    for _, members in ipairs(campGroups(points)) do
        local place = #members >= CAMP_MEAN and meanPoint(members) or chosenPoint(members, player, preferArea)
        if place then places[#places + 1] = place end
    end
    if places[1] == nil then return nil end
    return places
end

local function withPlaces(places, player, preferArea)
    if type(places) ~= "table" or places[1] == nil then return nil end
    local active = chosenPoint(places, player, preferArea)
    if not active then return nil end
    if #places > 1 then active.places = places end
    return active
end

local function campedPoint(db, ids, player, preferArea)
    local points = spawnPoints(db, ids, 64, 500, type(db) == "table" and type(db.maxLevel) == "function")
    if points[1] == nil then return nil end
    local place = withPlaces(ns.CampPlaces(points, player, preferArea), player, preferArea)
    if place then place.spawns = points end
    return place
end

local function bestOfIds(db, ids, player, preferArea, limit)
    local best
    if type(ids) ~= "table" then return nil end
    local seen = 0
    for _, id in ipairs(ids) do
        if type(id) == "number" and id > 0 then
            seen = seen + 1
            if limit and seen > limit then break end
            local point = bestPoint(entitySpawns(db, id), player, preferArea)
            if point and (not best or point.score < best.score) then
                point.name = entityName(db, id)
                best = point
            end
        end
    end
    return best
end

local function idList(field, itemId)
    if type(ItemDB) ~= "table" or type(ItemDB[field]) ~= "function" then return nil end
    local ok, drops = pcall(ItemDB[field], itemId)
    if not ok or type(drops) ~= "table" or drops[1] == nil then return nil end
    return drops
end

-- Questie's resolved percent for one mob, the same number its tooltip shows.
-- Nil when Questie is not loaded or has no rate for that pair.
function ns.QuestieDropRate(itemId, npcId)
    if type(itemId) ~= "number" or itemId <= 0 then return nil end
    if type(npcId) ~= "number" or npcId <= 0 then return nil end
    local loader = QuestieLoader
    if type(loader) ~= "table" or type(loader.ImportModule) ~= "function" then return nil end
    local ok, db = pcall(loader.ImportModule, loader, "QuestieDB")
    if not ok or type(db) ~= "table" or type(db.GetItemDroprate) ~= "function" then return nil end
    local found, data = pcall(db.GetItemDroprate, itemId, npcId)
    if not found or type(data) ~= "table" then return nil end
    local rate = data[1]
    if type(rate) ~= "number" or rate <= 0 then return nil end
    return rate
end

-- Mean percent across every mob Questie lists for the item. Mobs with no
-- rate are left out. Nil when none of them have one.
function ns.AverageDropRate(itemId)
    local known = type(itemId) == "number" and dropRates[itemId] or nil
    if known then return known end
    local drops = idList("npcDrops", itemId)
    if not drops then return nil end
    local sum, count = 0, 0
    for _, npcId in ipairs(drops) do
        if type(npcId) == "number" and npcId > 0 then
            local rate = ns.QuestieDropRate(itemId, npcId)
            if type(rate) == "number" and rate > 0 then
                sum = sum + rate
                count = count + 1
            end
        end
    end
    if count == 0 then return nil end
    dropRates[itemId] = sum / count
    return dropRates[itemId]
end

-- One seller always stays. Two sellers keep the side that can buy from them.
local function vendorsForPlayer(ids)
    if type(ids) ~= "table" or ids[1] == nil or #ids > 2 then return nil end
    if #ids == 1 then return ids end
    local side
    if type(UnitFactionGroup) == "function" then
        local ok, faction = pcall(UnitFactionGroup, "player")
        if ok and type(ns.Plain) == "function" then faction = ns.Plain(faction) end
        if faction == "Alliance" then side = "A"
        elseif faction == "Horde" then side = "H" end
    end
    if not side or type(NpcDB) ~= "table" or type(NpcDB.friendlyToFaction) ~= "function" then
        return ids
    end
    local kept = {}
    for _, id in ipairs(ids) do
        local ok, value = pcall(NpcDB.friendlyToFaction, id)
        if ok and (value == "AH" or value == side) then
            kept[#kept + 1] = id
        end
    end
    if kept[1] == nil then return ids end
    return kept
end

-- The collect step stays the item. Every camp of drop mobs and every camp of
-- pickup objects is a candidate. Chests are listed first, so a tie still
-- prefers the object over a mob. A purchase with no drop uses at most two
-- vendors, so a reagent sold all over the world does not grow the route search.
local function itemPoint(itemId, player, preferArea)
    if type(itemId) ~= "number" or itemId == 0 then return nil end
    local places = {}
    local spawns = {}
    local function add(db, ids, combat)
        if not ids then return end
        local points = spawnPoints(db, ids, 64, 500, combat)
        for _, point in ipairs(points) do spawns[#spawns + 1] = point end
        local camps = ns.CampPlaces(points, player, preferArea)
        if camps then
            for _, place in ipairs(camps) do places[#places + 1] = place end
        end
    end
    local objects = idList("objectDrops", itemId)
    local npcs = idList("npcDrops", itemId)
    add(ObjectDB, objects, false)
    add(NpcDB, npcs, true)
    if not objects and not npcs then
        add(NpcDB, vendorsForPlayer(idList("vendors", itemId)), false)
    end
    local active = withPlaces(places, player, preferArea)
    if active and spawns[1] then active.spawns = spawns end
    return active
end

-- The quest item is sometimes assembled from other drops. Those drops are the farm spot.
local function sourceItemPoint(questId, player, preferArea)
    local ids = ns.QuestList(questId, "requiredSourceItems")
    if ids[1] == nil then return nil end
    local places, spawns = {}, {}
    local function add(db, dropIds, combat)
        if not dropIds then return end
        local points = spawnPoints(db, dropIds, 64, 500, combat)
        for _, point in ipairs(points) do spawns[#spawns + 1] = point end
        local camps = ns.CampPlaces(points, player, preferArea)
        if camps then
            for _, place in ipairs(camps) do places[#places + 1] = place end
        end
    end
    for _, itemId in ipairs(ids) do
        if type(itemId) == "number" and itemId > 0 then
            add(ObjectDB, idList("objectDrops", itemId), false)
            add(NpcDB, idList("npcDrops", itemId), true)
        end
    end
    local active = withPlaces(places, player, preferArea)
    if active and spawns[1] then active.spawns = spawns end
    return active
end

local function norm(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    text = text:lower()
    text = text:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*%(%s*%d+%s*/%s*%d+%s*%)%s*$", "")
    text = text:gsub("%s+%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("^%s*%d+%s*/%s*%d+%s+", "")
    text = text:gsub("%s+", " ")
    return (text:match("^%s*(.-)%s*$")) or ""
end

local function objectiveScore(lineText, key, sourceName)
    local lineKey = norm(lineText)
    if lineKey == "" then return 0 end
    if key ~= "" and lineKey == key then return 100 end
    if key ~= "" and #key >= 6 and #lineKey >= 6
        and (lineKey:find(key, 1, true) or key:find(lineKey, 1, true)) then
        return 80
    end
    local name = norm(sourceName)
    if #name >= 4 and lineKey:find(name, 1, true) then return 60 end
    return 0
end

local function bestObjective(stop, row)
    local key = norm(stop.text)
    local best, bestScore, tied
    for _, line in ipairs(row.objectives or {}) do
        local score = objectiveScore(line.text, key, stop.sourceName)
        if score > 0 and (not bestScore or score > bestScore) then
            best, bestScore, tied = line, score, false
        elseif bestScore and score == bestScore then
            tied = true
        end
    end
    if tied or not best then return nil end
    return best
end

-- A later quest already in the log means this one was accepted and turned in.
local function laterQuestInLog(questId, inLog)
    if type(questId) ~= "number" or type(inLog) ~= "table" or type(ns.ChainInfo) ~= "function" then
        return false
    end
    local chain = ns.ChainInfo(questId)
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return false end
    local passed = false
    for _, id in ipairs(chain.ids) do
        if id == questId then
            passed = true
        elseif passed and inLog[id] ~= nil then
            return true
        end
    end
    return false
end

-- True when this step is already done, wherever it sits in the plan.
function ns.SyncStop(stop, row, inLog)
    if type(stop) ~= "table" then return false end
    -- A visit has no quest. Reaching the pin or talking to the NPC removes it.
    if stop.kind == "visit" then return false end
    local present = type(row) == "table"
    -- Once the quest is in the log it is no longer a catalog plan or a reserved follow-up.
    if present and (stop.followup or stop.planned) then
        stop.followup = nil
        stop.planned = nil
        if stop.note == "not in the log yet" then stop.note = nil end
    end
    local questId = stop.questId
    if not present and type(questId) == "number" and ns.IsQuestDone(questId) then return true end
    if stop.kind == "level" then
        local need = stop.requiredLevel
        local player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
        if type(need) == "number" and type(player) == "number" and player >= need then return true end
        local ids = type(ns.LevelGateQuests) == "function" and ns.LevelGateQuests(stop) or nil
        if type(ids) ~= "table" or #ids == 0 then
            if present then return true end
            if laterQuestInLog(questId, inLog) then return true end
            return false
        end
        for _, id in ipairs(ids) do
            local logged = type(inLog) == "table" and inLog[id] ~= nil
            if not logged and not ns.IsQuestDone(id) and not laterQuestInLog(id, inLog) then
                return false
            end
        end
        return true
    end
    if stop.kind == "accept" then
        if present then return true end
        return laterQuestInLog(questId, inLog)
    end
    if stop.kind == "turnin" then
        stop.awaitAccept = nil
        if present or stop.followup or stop.planned then return false end
        return true
    end
    if not present then
        -- A quest picked before it is in the log keeps its objectives. followup does the same for a handoff.
        if stop.followup or stop.planned then return false end
        return true
    end
    if row.complete then return true end
    local line = bestObjective(stop, row)
    if line then
        local got, need = line.numFulfilled, line.numRequired
        if ns.MergeProgress then got, need = ns.MergeProgress(got, need, line.text) end
        stop.progressText = line.text
        stop.numFulfilled = got
        stop.numRequired = need
        stop.objectiveDone = line.finished and true or false
        return line.finished and true or false
    end
    if type(row.objectives) ~= "table" or #row.objectives == 0 then return false end
    for _, entry in ipairs(row.objectives) do
        if not entry.finished then return false end
    end
    return true
end

-- Questie icon type numbers. Zero means the objective has no override.
local ICON_NAME = {
    [1] = "slay",
    [2] = "loot",
    [3] = "event",
    [4] = "object",
    [5] = "talk",
    [6] = "available",
    [7] = "available_gray",
    [8] = "complete",
    [9] = "glow",
    [10] = "repeatable",
    [11] = "repeatable_complete",
    [12] = "incomplete",
    [13] = "eventquest",
    [14] = "eventquest_complete",
    [15] = "pvpquest",
    [16] = "pvpquest_complete",
    [17] = "interact",
    [18] = "sod_rune",
    [19] = "mount_up",
    [20] = "node_fish",
    [21] = "node_herb",
    [22] = "node_ore",
    [23] = "chest",
    [24] = "petbattle",
}

local ICON_PATH = {
    slay = "Interface\\Addons\\Questie\\Icons\\slay.blp",
    loot = "Interface\\Addons\\Questie\\Icons\\loot.blp",
    event = "Interface\\Addons\\Questie\\Icons\\event.blp",
    object = "Interface\\Addons\\Questie\\Icons\\object.blp",
    talk = "Interface\\Addons\\Questie\\Icons\\chatbubblegossipicon.blp",
    available = "Interface\\Addons\\Questie\\Icons\\available.blp",
    available_gray = "Interface\\Addons\\Questie\\Icons\\available_gray.blp",
    complete = "Interface\\Addons\\Questie\\Icons\\complete.blp",
    incomplete = "Interface\\Addons\\Questie\\Icons\\incomplete.blp",
    interact = "Interface\\Addons\\Questie\\Icons\\interact.blp",
    mount_up = "Interface\\Addons\\Questie\\Icons\\mount_up.blp",
    glow = "Interface\\Addons\\Questie\\Icons\\glow.blp",
    repeatable = "Interface\\Addons\\Questie\\Icons\\repeatable.blp",
    repeatable_complete = "Interface\\Addons\\Questie\\Icons\\repeatable_complete.blp",
    eventquest = "Interface\\Addons\\Questie\\Icons\\eventquest.blp",
    eventquest_complete = "Interface\\Addons\\Questie\\Icons\\eventquest_complete.blp",
    pvpquest = "Interface\\Addons\\Questie\\Icons\\pvpquest.blp",
    pvpquest_complete = "Interface\\Addons\\Questie\\Icons\\pvpquest_complete.blp",
    sod_rune = "Interface\\Addons\\Questie\\Icons\\sod_rune.tga",
    node_fish = "Interface\\Addons\\Questie\\Icons\\node_fish.blp",
    node_herb = "Interface\\Addons\\Questie\\Icons\\node_herb.blp",
    node_ore = "Interface\\Addons\\Questie\\Icons\\node_ore.blp",
    chest = "Interface\\Addons\\Questie\\Icons\\chest.blp",
    petbattle = "Interface\\Addons\\Questie\\Icons\\petbattle.png",
}

local ICON_TYPE = {}
for id, name in pairs(ICON_NAME) do ICON_TYPE[name] = id end

local function namedIcon(value)
    if type(value) ~= "number" or value <= 0 then return nil end
    return ICON_NAME[value]
end

local function listHasEntry(list)
    return type(list) == "table" and list[1] ~= nil
end

-- A collect objective that only comes from objects uses the object icon.
local function itemSourceIcon(itemId)
    if type(itemId) ~= "number" or itemId <= 0 or type(ItemDB) ~= "table" then return nil end
    local npc, object = false, false
    if type(ItemDB.npcDrops) == "function" then
        local ok, drops = pcall(ItemDB.npcDrops, itemId)
        npc = ok and listHasEntry(drops)
    end
    if type(ItemDB.objectDrops) == "function" then
        local ok, drops = pcall(ItemDB.objectDrops, itemId)
        object = ok and listHasEntry(drops)
    end
    if object and not npc then return "object" end
    return nil
end

local function itemIcon(iconField, itemId)
    return namedIcon(iconField) or itemSourceIcon(itemId) or "loot"
end

local function playerSide()
    if type(UnitFactionGroup) ~= "function" then return nil end
    local ok, faction = pcall(UnitFactionGroup, "player")
    if not ok then return nil end
    faction = ns.Plain(faction)
    if faction == "Alliance" then return "A" end
    if faction == "Horde" then return "H" end
    return nil
end

-- A creature objective with no icon is a talk step when that NPC is friendly.
local function friendlyNpc(id, side)
    if type(id) ~= "number" or id <= 0 then return nil end
    if type(NpcDB) ~= "table" or type(NpcDB.friendlyToFaction) ~= "function" then return nil end
    local ok, value = pcall(NpcDB.friendlyToFaction, id)
    if not ok or type(value) ~= "string" or value == "" then return false end
    if value == "AH" then return true end
    if side and value == side then return true end
    return false
end

local function creatureIcon(entry, iconIndex, ids)
    local named = namedIcon(entry[iconIndex])
    if named then return named end
    if type(ids) ~= "table" then return "slay" end
    local side = playerSide()
    local friendly = false
    for _, id in ipairs(ids) do
        local known = friendlyNpc(id, side)
        if known == false then return "slay" end
        if known == true then friendly = true end
    end
    if friendly then return "talk" end
    return "slay"
end

local function questStepIcon(questId, done)
    local flags = ns.QuestCall(questId, "specialFlags")
    if type(flags) == "number" and ns.Band(flags, 1) ~= 0 then
        return done and "repeatable_complete" or "repeatable"
    end
    return done and "complete" or "available"
end

function ns.StepIcon(stop)
    if type(stop) ~= "table" then return nil end
    local name = stop.icon
    if type(name) ~= "string" or not ICON_PATH[name] then
        if stop.kind == "accept" then name = "available"
        elseif stop.kind == "turnin" then name = "complete"
        elseif stop.kind == "objective" then name = "event"
        elseif stop.kind == "visit" then name = "talk"
        else return nil
        end
    end
    local typeId = ICON_TYPE[name]
    if type(Questie) == "table" and type(Questie.usedIcons) == "table" and typeId then
        local path = Questie.usedIcons[typeId]
        if type(path) == "string" and path ~= "" then return path end
    end
    if type(Questie) == "table" and type(Questie.icons) == "table" then
        local path = Questie.icons[name]
        if type(path) == "string" and path ~= "" then return path end
    end
    return ICON_PATH[name]
end

local function preferZone(questId)
    local zone = ns.QuestNumber(questId, "zoneOrSort")
    if zone and zone > 0 then return zone end
    return nil
end

local function addStop(stops, stop)
    stop.areaId = stop.areaId or 0
    if stop.questId and ns.IsDungeonQuest(stop.questId) then stop.dungeon = true end
    stops[#stops + 1] = stop
end

local function objectiveText(entry, index, fallback)
    local text = entry and entry[index]
    if type(text) == "string" and text ~= "" then return text end
    return fallback
end

-- Accept-only keeps the giver step and drops the objectives and the turn-in.
-- keepAccept is false for a quest already in the log: that quest has no accept step, so it leaves the route.
function ns.KeepAcceptStep(stops, acceptOnly, keepAccept)
    if not acceptOnly then return stops end
    if not keepAccept or type(stops) ~= "table" then return {} end
    local kept = {}
    for _, stop in ipairs(stops) do
        if type(stop) == "table" and stop.kind == "level" then
            kept[#kept + 1] = stop
        elseif type(stop) == "table" and stop.kind == "accept" then
            stop.acceptOnly = true
            kept[#kept + 1] = stop
        end
    end
    return kept
end

function ns.CollectStops(questId, spec)
    local stops = {}
    local player = spec.player
    local questName = spec.questName or ns.QuestName(questId) or ("Quest " .. questId)
    local prefer = preferZone(questId)
    local lines = spec.lines or {}
    local seen = {}

    -- Log text is localized and often carries a counter. Questie text is not.
    -- A unique text or NPC-name match wins. When the two lists are the same
    -- length, the remaining lines pair in order, which is how a finished
    -- "talk to this person" objective drops out even if the wording differs.
    local function scoreLine(line, key, sourceName)
        local lineKey = norm(line.text)
        if lineKey == "" then return 0 end
        if key ~= "" and lineKey == key then return 100 end
        if key ~= "" and #key >= 6 and #lineKey >= 6
            and (lineKey:find(key, 1, true) or key:find(lineKey, 1, true)) then
            return 80
        end
        local name = norm(sourceName)
        if #name >= 4 and lineKey:find(name, 1, true) then return 60 end
        return 0
    end

    local function matchLine(text, sourceName)
        local key = norm(text)
        local best, bestScore, ties
        for _, line in ipairs(lines) do
            if not line.used then
                local score = scoreLine(line, key, sourceName)
                if score > 0 and (not bestScore or score > bestScore) then
                    best, bestScore, ties = line, score, false
                elseif bestScore and score == bestScore then
                    ties = true
                end
            end
        end
        if ties or not best then return nil end
        return best
    end

    local queue = {}

    local function applyProgress(stop, line)
        if not line then return end
        local got, need = line.numFulfilled, line.numRequired
        if ns.MergeProgress then got, need = ns.MergeProgress(got, need, line.text) end
        stop.progressText = line.text
        stop.numFulfilled = got
        stop.numRequired = need
        stop.objectiveDone = line.finished and true or false
    end

    local function pushObjective(text, point, sourceName, icon, itemId)
        if spec.complete then return end
        local key = norm(text)
        if key ~= "" and seen[key] then return end
        if key ~= "" then seen[key] = true end
        local line = matchLine(text, sourceName)
        if line then
            line.used = true
            if line.finished then return end
        end
        local stop = {
            questId = questId,
            questName = questName,
            kind = "objective",
            text = text,
            areaId = point and point.areaId or 0,
            x = point and point.x,
            y = point and point.y,
            followup = spec.followup,
            afterTurnin = spec.afterTurnin,
            sourceName = sourceName,
            icon = icon or "event",
            itemId = type(itemId) == "number" and itemId > 0 and itemId or nil,
            spawns = point and point.spawns,
            unmatched = line == nil,
        }
        applyProgress(stop, line)
        stop.seenFulfilled = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
        if ns.RestoreSpawnCool then ns.RestoreSpawnCool(stop) end
        if ns.HiddenTour then ns.HiddenTour(stop, player) end
        queue[#queue + 1] = stop
    end

    if ns.QuestExists(questId) and not spec.complete then
        local objectives = ns.QuestCall(questId, "objectives") or {}
        local function creatures(list, textIndex, idIndex, iconIndex)
            if type(list) ~= "table" then return end
            for _, entry in ipairs(list) do
                if type(entry) == "table" then
                    local ids = entry[idIndex]
                    if type(ids) ~= "table" then ids = { ids } end
                    local icon = creatureIcon(entry, iconIndex, ids)
                    -- A talk step is one NPC. Other objectives keep every spawn for the hidden tour.
                    local point = icon == "talk" and bestOfIds(NpcDB, ids, player, prefer, 8)
                        or campedPoint(NpcDB, ids, player, prefer)
                    local text = objectiveText(entry, textIndex, point and point.name or "Enemy")
                    pushObjective(text, point, point and point.name, icon)
                end
            end
        end

        creatures(objectives[1], 2, 1, 3)
        if type(objectives[2]) == "table" then
            for _, entry in ipairs(objectives[2]) do
                if type(entry) == "table" then
                    local point = campedPoint(ObjectDB, { entry[1] }, player, prefer)
                    local text = objectiveText(entry, 2, point and point.name or "Object")
                    pushObjective(text, point, point and point.name, namedIcon(entry[3]) or "object")
                end
            end
        end
        if type(objectives[3]) == "table" then
            for _, entry in ipairs(objectives[3]) do
                if type(entry) == "table" then
                    local name = entityName(ItemDB, entry[1])
                    local point = itemPoint(entry[1], player, prefer)
                    if not point then point = sourceItemPoint(questId, player, prefer) end
                    local text = objectiveText(entry, 2, name or "Item")
                    pushObjective(text, point, name, itemIcon(entry[3], entry[1]), entry[1])
                end
            end
        end
        creatures(objectives[5], 3, 1, 4)
        if type(objectives[6]) == "table" then
            for _, entry in ipairs(objectives[6]) do
                if type(entry) == "table" then
                    local point = itemPoint(entry[3], player, prefer)
                    local icon = "interact"
                    if type(entry[3]) == "number" and entry[3] > 0 then icon = itemIcon(nil, entry[3]) end
                    pushObjective(objectiveText(entry, 2, "Spell target"), point, nil, icon)
                end
            end
        end

        local trigger = ns.QuestCall(questId, "triggerEnd")
        if type(trigger) == "table" then
            local text = type(trigger[1]) == "string" and trigger[1] ~= "" and trigger[1] or "Enter the area"
            pushObjective(text, bestPoint(trigger[2], player, prefer), nil, "event")
        end

        local extra = ns.QuestCall(questId, "extraObjectives")
        if type(extra) == "table" then
            local count = 0
            for _, entry in ipairs(extra) do
                count = count + 1
                if count > 6 then break end
                if type(entry) == "table" then
                    local text = type(entry[3]) == "string" and entry[3] ~= "" and entry[3] or nil
                    local point = bestPoint(entry[1], player, prefer)
                    if text or point then
                        pushObjective(text or "Extra objective", point, nil, namedIcon(entry[2]) or "event")
                    end
                end
            end
        end
    end

    local unused = {}
    for _, line in ipairs(lines) do
        if not line.used then unused[#unused + 1] = line end
    end
    local pending = {}
    for index, stop in ipairs(queue) do
        if stop.unmatched then pending[#pending + 1] = index end
    end
    if #pending > 0 and #pending == #unused then
        local drop = {}
        for index, queueIndex in ipairs(pending) do
            local line = unused[index]
            line.used = true
            if line.finished then
                drop[queueIndex] = true
            else
                applyProgress(queue[queueIndex], line)
            end
        end
        if next(drop) then
            local kept = {}
            for index, stop in ipairs(queue) do
                if not drop[index] then kept[#kept + 1] = stop end
            end
            queue = kept
        end
    end
    for _, stop in ipairs(queue) do
        stop.unmatched = nil
        addStop(stops, stop)
    end

    if not spec.followup and not spec.complete then
        for _, line in ipairs(lines) do
            if not line.used and not line.finished and type(line.text) == "string" and line.text ~= "" then
                line.used = true
                local stop = {
                    questId = questId,
                    questName = questName,
                    kind = "objective",
                    text = line.text,
                    areaId = 0,
                    followup = spec.followup,
                    afterTurnin = spec.afterTurnin,
                    icon = "event",
                }
                applyProgress(stop, line)
                addStop(stops, stop)
            end
        end
    end

    -- The step names the quest. The NPC stays on the map point, not in the title.
    local turninText = questName
    if type(turninText) ~= "string" or turninText == "" then turninText = "Turn in" end
    local point
    if ns.QuestExists(questId) then
        local finishedBy = ns.QuestCall(questId, "finishedBy") or {}
        point = bestOfIds(NpcDB, finishedBy[1], player, prefer, 8)
        local objectPoint = bestOfIds(ObjectDB, finishedBy[2], player, prefer, 6)
        if objectPoint and (not point or objectPoint.score < point.score) then point = objectPoint end
    end

    addStop(stops, {
        questId = questId,
        questName = questName,
        kind = "turnin",
        text = turninText,
        areaId = point and point.areaId or 0,
        x = point and point.x,
        y = point and point.y,
        followup = spec.followup,
        afterTurnin = spec.afterTurnin,
        afterAccept = (spec.followup or spec.planned) and questId or nil,
        icon = questStepIcon(questId, true),
    })

    -- Accepting a follow-up, or a quest picked before it is in the log, is its own step at that giver.
    -- planned does not set followup, so the quest list does not treat it as a log handoff.
    if spec.followup or spec.planned then
        local giver = select(1, ns.QuestContacts(questId, player))
        if type(giver) ~= "table" or type(giver.x) ~= "number" or type(giver.y) ~= "number" then
            local started = ns.QuestCall(questId, "startedBy") or {}
            local function asIds(value)
                if type(value) == "number" and value > 0 then return { value } end
                if type(value) ~= "table" then return nil end
                return value
            end
            local walked = bestWaypoint(NpcDB, asIds(started[1]), player, prefer)
            if not walked then walked = bestWaypoint(ObjectDB, asIds(started[2]), player, prefer) end
            if walked then
                if type(giver) == "table" and type(giver.name) == "string" and not walked.name then
                    walked.name = giver.name
                end
                giver = walked
            end
        end
        local accept = {
            questId = questId,
            questName = questName,
            kind = "accept",
            text = questName,
            areaId = giver and giver.areaId or 0,
            x = giver and giver.x,
            y = giver and giver.y,
            sourceName = giver and giver.name,
            followup = spec.followup and true or nil,
            planned = spec.planned and true or nil,
            afterTurnin = spec.afterTurnin,
            afterAccept = spec.afterAccept,
            acceptId = questId,
            acceptName = questName,
            icon = questStepIcon(questId, false),
        }
        table.insert(stops, 1, accept)
        for index = 2, #stops do
            stops[index].afterAccept = questId
        end
        if ns.QuestLevelLocked(questId) then
            local required = ns.QuestRequiredLevel(questId)
            local gate = {
                questId = questId,
                questName = questName,
                kind = "level",
                text = "Reach level " .. tostring(required),
                areaId = 0,
                requiredLevel = required,
                followup = spec.followup and true or nil,
                planned = spec.planned and true or nil,
                afterTurnin = spec.afterTurnin,
                afterAccept = spec.afterAccept,
                icon = "event",
            }
            table.insert(stops, 1, gate)
            accept.afterLevel = questId
        end
    end

    return ns.KeepAcceptStep(stops, spec.acceptOnly, spec.followup or spec.planned)
end

local function cleanText(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    text = text:gsub("%s+", " ")
    text = text:match("^%s*(.-)%s*$")
    if not text or text == "" then return nil end
    return text
end

local blurbCache = {}
local blurbAsked = {}

local function readQuestBlurb(questId)
    local index
    if C_QuestLog and type(C_QuestLog.GetLogIndexForQuestID) == "function" then
        local ok, value = pcall(C_QuestLog.GetLogIndexForQuestID, questId)
        if ok then index = ns.Plain(value) end
    end
    if type(index) == "number" and index > 0 and type(GetQuestLogQuestText) == "function" then
        local ok, description = pcall(GetQuestLogQuestText, index)
        if ok then
            local text = cleanText(ns.Plain(description))
            if text then return text end
        end
    end
    if C_QuestLog and type(C_QuestLog.GetQuestDescription) == "function" then
        local ok, description = pcall(C_QuestLog.GetQuestDescription, questId)
        if ok then
            local text = cleanText(ns.Plain(description))
            if text then return text end
        end
    end
    return nil
end

function ns.RequestQuestBlurb(questId)
    if type(questId) ~= "number" or questId <= 0 or blurbAsked[questId] then return end
    if not C_QuestLog or type(C_QuestLog.RequestLoadQuestByID) ~= "function" then return end
    blurbAsked[questId] = true
    pcall(C_QuestLog.RequestLoadQuestByID, questId)
end

function ns.QuestBlurbLoaded(questId, success)
    if type(questId) ~= "number" then return end
    blurbCache[questId] = nil
    if not success then blurbAsked[questId] = nil end
end

function ns.QuestBlurb(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    local cached = blurbCache[questId]
    if cached then return cached end
    local text = readQuestBlurb(questId)
    if text then
        blurbCache[questId] = text
        return text
    end
    ns.RequestQuestBlurb(questId)
    return nil
end

function ns.QuestObjectiveLines(questId)
    local value = ns.QuestCall(questId, "objectivesText")
    local lines = {}
    if type(value) == "string" then
        if value ~= "" then lines[1] = value end
        return lines
    end
    if type(value) ~= "table" then return lines end
    for _, line in ipairs(value) do
        if type(line) == "string" and line ~= "" then lines[#lines + 1] = line end
    end
    return lines
end

-- The label asks for every spawn of the quest, and a tooltip shows several labels.
function ns.ObjectiveZoneLabel(questId)
    if type(questId) ~= "number" then return ns.ReadObjectiveZones(questId) end
    ns.CheckQuestData()
    local level = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or false
    local cap = type(ns.LevelCap) == "function" and ns.LevelCap() or false
    if zoneLabels.level ~= level or zoneLabels.cap ~= cap then
        zoneLabels = { level = level, cap = cap }
    end
    local label = zoneLabels[questId]
    if not label then
        label = ns.ReadObjectiveZones(questId)
        zoneLabels[questId] = label
    end
    return label
end

function ns.ReadObjectiveZones(questId)
    local function fallback()
        local zone = ns.QuestNumber(questId, "zoneOrSort")
        if zone and zone > 0 then
            local name = ns.ZoneName(zone)
            if type(name) == "string" and name ~= "" then return name end
        end
        return "No zone"
    end
    if not ns.QuestExists(questId) then return fallback() end
    local ok, stops = pcall(ns.CollectStops, questId, {
        followup = true,
        lines = {},
        questName = ns.QuestName(questId),
    })
    if not ok or type(stops) ~= "table" then return fallback() end
    local names, seen = {}, {}
    for _, stop in ipairs(stops) do
        if stop.kind == "objective" and type(stop.areaId) == "number" and stop.areaId > 0 then
            local name = ns.ZoneName(stop.areaId)
            if type(name) == "string" and name ~= "" and not seen[name] then
                seen[name] = true
                names[#names + 1] = name
                if #names >= 3 then break end
            end
        end
    end
    if #names == 0 then return fallback() end
    return table.concat(names, ", ")
end

local function displayWords(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    text = text:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*：%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*%(%s*%d+%s*/%s*%d+%s*%)%s*$", "")
    text = text:gsub("%s+%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("^%s*%d+%s*/%s*%d+%s+", "")
    text = text:gsub("%s+", " ")
    return (text:match("^%s*(.-)%s*$")) or ""
end

-- A fulfilled counter of 1/1 can be set while the objective is still open.
function ns.ProgressLabel(stop)
    if type(stop) ~= "table" or stop.kind ~= "objective" then return nil end
    local words = displayWords(stop.progressText)
    if words == "" then return nil end
    local need = stop.numRequired
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    if ns.CountInText then
        local parsedGot, parsedNeed = ns.CountInText(stop.progressText)
        if type(parsedGot) == "number" and parsedGot > got then
            got = parsedGot
            if type(parsedNeed) == "number" and parsedNeed > 0 then need = parsedNeed end
        elseif (type(need) ~= "number" or need < 1) and type(parsedNeed) == "number" and parsedNeed > 0 then
            need = parsedNeed
        end
    end
    local label
    if type(need) == "number" and need > 1 then
        label = string.format("%d/%d %s", got, need, words)
    elseif stop.objectiveDone then
        label = words
    elseif type(need) == "number" and need <= 1 then
        label = "0/1 " .. words
    else
        return nil
    end
    if label == stop.text or label == displayWords(stop.text) then return nil end
    return label
end

function ns.ZonePair(areaId)
    if type(areaId) ~= "number" or areaId <= 0 then return nil, nil end
    local name = ns.ZoneName(areaId)
    local parentId = subToParent and subToParent[areaId]
    if type(parentId) == "number" and parentId > 0 and parentId ~= areaId then
        local parent = ns.ZoneName(parentId)
        if type(parent) == "string" and parent ~= "" and parent ~= name then
            return parent, name
        end
    end
    if name == "No zone" then return nil, nil end
    return name, nil
end

function ns.ContactText(spot)
    if type(spot) ~= "table" then return nil end
    local zone, subzone = ns.ZonePair(spot.areaId)
    local coord
    if type(spot.x) == "number" and type(spot.y) == "number" then
        coord = string.format("%.0f, %.0f", spot.x, spot.y)
    end
    local where = zone
    if type(subzone) == "string" and subzone ~= "" then
        where = where and (where .. ", " .. subzone) or subzone
    end
    local who = type(spot.name) == "string" and spot.name ~= "" and spot.name or nil
    local text
    if who and where then
        text = who .. " — " .. where
    else
        text = who or where
    end
    if coord then
        text = text and (text .. " (" .. coord .. ")") or coord
    end
    if not text or text == "" then return nil end
    return text
end

local function idArray(value)
    if type(value) == "number" and value > 0 then return { value } end
    if type(value) ~= "table" then return nil end
    return value
end

local function bestContact(npcIds, objectIds, itemIds, player, prefer)
    local point = bestOfIds(NpcDB, idArray(npcIds), player, prefer, 8)
    local objectPoint = bestOfIds(ObjectDB, idArray(objectIds), player, prefer, 6)
    if objectPoint and (not point or objectPoint.score < point.score) then
        point = objectPoint
    end
    if point then return point end
    local items = idArray(itemIds)
    local name = items and entityName(ItemDB, items[1])
    if name then return { name = name, areaId = 0 } end
    return nil
end

function ns.QuestContacts(questId, player)
    if not ns.QuestExists(questId) then return nil, nil end
    local prefer = preferZone(questId)
    local started = ns.QuestCall(questId, "startedBy") or {}
    local finished = ns.QuestCall(questId, "finishedBy") or {}
    return bestContact(started[1], started[2], started[3], player, prefer),
        bestContact(finished[1], finished[2], finished[3], player, prefer)
end

-- Used only when an accept step was stored without a map point.
function ns.AcceptTarget(stop)
    if type(stop) ~= "table" or stop.kind ~= "accept" then return nil end
    if ns.HasMapPoint(stop) then return nil end
    local questId = stop.questId
    if type(questId) ~= "number" or questId <= 0 then return nil end
    local player
    if type(ns.PlayerLocation) == "function" then
        local ok, value = pcall(ns.PlayerLocation)
        if ok then player = value end
    end
    local giver = ns.QuestContacts(questId, player)
    if type(giver) ~= "table" then return nil end
    giver.questId = questId
    return giver
end

-- While that quest is still unaccepted, the current step points at its giver.
function ns.RouteStop(stop)
    if type(stop) ~= "table" then return stop end
    local giver = ns.AcceptTarget(stop)
    if type(giver) ~= "table" or not ns.HasMapPoint(giver) then return stop end
    local name = stop.acceptName
    if type(name) ~= "string" or name == "" then name = stop.questName end
    if type(name) ~= "string" or name == "" then name = stop.text end
    return {
        areaId = giver.areaId,
        x = giver.x,
        y = giver.y,
        questId = giver.questId or stop.questId,
        questName = name,
        text = name,
        kind = stop.kind,
        dungeon = stop.dungeon,
        awaitAccept = stop.awaitAccept,
        followup = stop.followup,
        acceptId = stop.acceptId,
        acceptName = stop.acceptName,
        sourceName = giver.name,
        icon = stop.icon,
    }
end
