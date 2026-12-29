local _, ns = ...

local SCAN_BUDGET = 400

local function absId(value)
    if type(value) ~= "number" or value == 0 then return nil end
    if value < 0 then return -value end
    return value
end

function ns.FirstOpenQuest(ids, done)
    if type(ids) ~= "table" then return nil end
    for _, id in ipairs(ids) do
        if type(id) == "number" and not (type(done) == "function" and done(id))
            and not (type(ns.QuestHidden) == "function" and ns.QuestHidden(id)) then
            return id
        end
    end
    return nil
end

-- Digits match a quest id exactly. Other text matches a name or the zone.
function ns.CatalogMatch(query, names, ids, zoneName)
    if type(query) ~= "string" then return true end
    query = type(ns.SearchText) == "function" and ns.SearchText(query) or (query:match("^%s*(.-)%s*$") or "")
    if query == "" then return true end
    local folded = query:lower()
    if type(zoneName) == "string" and zoneName:lower():find(folded, 1, true) then return true end
    if type(names) == "table" then
        for _, name in ipairs(names) do
            if type(name) == "string" and name:lower():find(folded, 1, true) then return true end
        end
    end
    if query:match("^%d+$") and type(ids) == "table" then
        local id = tonumber(query)
        for _, questId in ipairs(ids) do
            if questId == id then return true end
        end
    end
    return false
end

-- A dungeon matches only while the player is in that dungeon, not its parent zone.
function ns.ZoneMatches(questArea, playerArea, dungeon, groupOf)
    if type(questArea) ~= "number" or questArea == 0 then return false end
    if type(playerArea) ~= "number" or playerArea == 0 then return false end
    if questArea == playerArea then return true end
    local playerGroup = type(groupOf) == "function" and groupOf(playerArea) or nil
    if playerGroup == questArea then return true end
    if dungeon then return false end
    local questGroup = type(groupOf) == "function" and groupOf(questArea) or nil
    if questGroup == playerArea then return true end
    return false
end

local sortNames
local sortBuckets

-- Holiday and event sorts share one header. Class and profession sorts share another.
local SPECIAL_KEYS = {
    SPECIALTEMP = true, SPECIAL = true, SEASONAL = true,
    WINTER_VEIL = true, HARVEST_FESTIVAL = true, CHILDRENS_WEEK = true,
    LOVE_IS_IN_THE_AIR = true, PILGRIMS_BOUNTY = true, NOBLEGARDEN = true,
    BREWFEST = true, MIDSUMMER = true, LUNAR_FESTIVAL = true,
    DARKMOON_FAIRE = true, DAY_OF_THE_DEAD = true, HALLOWS_END = true,
}
local CLASS_KEYS = {
    MONK = true, DEATHKNIGHT = true, DRUID = true, PRIEST = true,
    HUNTER = true, ROGUE = true, MAGE = true, PALADIN = true,
    SHAMAN = true, WARRIOR = true, WARLOCK = true,
    RIDING = true, ARCHAEOLOGY = true, JEWELCRAFTING = true, INSCRIPTION = true,
    FIRST_AID = true, COOKING = true, TAILORING = true, ENGINEERING = true,
    LEATHERWORKING = true, ALCHEMY = true, BLACKSMITHING = true,
    FISHING = true, HERBALISM = true,
}
-- Used when the enum is not loaded yet. A loaded enum wins by key name.
local FALLBACK_SPECIAL = {
    [-1000] = true, [-404] = true, [-402] = true, [-378] = true, [-376] = true,
    [-375] = true, [-374] = true, [-370] = true, [-369] = true, [-366] = true,
    [-364] = true, [-284] = true, [-41] = true, [-22] = true, [-21] = true,
}
local FALLBACK_CLASS = {
    [-398] = true, [-395] = true, [-377] = true, [-373] = true, [-372] = true,
    [-371] = true, [-324] = true, [-304] = true, [-264] = true, [-263] = true,
    [-262] = true, [-261] = true, [-201] = true, [-182] = true, [-181] = true,
    [-162] = true, [-161] = true, [-141] = true, [-121] = true, [-101] = true,
    [-82] = true, [-81] = true, [-61] = true, [-24] = true,
}

local function prettyKey(key)
    local words = key:gsub("_", " "):lower()
    return (words:gsub("(%a)([%w']*)", function(head, tail) return head:upper() .. tail end))
end

-- Ids for the labels below. The loaded enum replaces both the name and the bucket.
local FALLBACK_LABELS = {
    SPECIALTEMP = -1000, REPUTATION = -367, LEGENDARY = -344, SPECIAL = -284,
    TREASURE_MAP = -221, EPIC = -1, SEASONAL = -22,
    WINTER_VEIL = -404, HARVEST_FESTIVAL = -402, CHILDRENS_WEEK = -378,
    LOVE_IS_IN_THE_AIR = -376, PILGRIMS_BOUNTY = -375, NOBLEGARDEN = -374,
    BREWFEST = -370, MIDSUMMER = -369, LUNAR_FESTIVAL = -366,
    DARKMOON_FAIRE = -364, DAY_OF_THE_DEAD = -41, HALLOWS_END = -21,
    MONK = -395, DEATHKNIGHT = -372, DRUID = -263, PRIEST = -262,
    HUNTER = -261, ROGUE = -162, MAGE = -161, PALADIN = -141,
    SHAMAN = -82, WARRIOR = -81, WARLOCK = -61,
    RIDING = -398, ARCHAEOLOGY = -377, JEWELCRAFTING = -373, INSCRIPTION = -371,
    FIRST_AID = -324, COOKING = -304, TAILORING = -264, ENGINEERING = -201,
    LEATHERWORKING = -182, ALCHEMY = -181, BLACKSMITHING = -121,
    FISHING = -101, HERBALISM = -24,
}

local function readSortEnum()
    sortNames, sortBuckets = {}, {}
    for id in pairs(FALLBACK_SPECIAL) do sortBuckets[id] = "Special" end
    for id in pairs(FALLBACK_CLASS) do sortBuckets[id] = "Classes" end
    for key, id in pairs(FALLBACK_LABELS) do
        if type(id) == "number" then sortNames[id] = prettyKey(key) end
    end
    local keys = type(LibQuestieDB) == "table" and LibQuestieDB.Enum and LibQuestieDB.Enum.sortKeys
    if type(keys) ~= "table" then return end
    for key, value in pairs(keys) do
        if type(key) == "string" and type(value) == "number" then
            sortNames[value] = prettyKey(key)
            if SPECIAL_KEYS[key] then
                sortBuckets[value] = "Special"
            elseif CLASS_KEYS[key] then
                sortBuckets[value] = "Classes"
            end
        end
    end
end

function ns.SortCategoryName(sortId)
    if type(sortId) ~= "number" or sortId >= 0 then return nil end
    if not sortNames then readSortEnum() end
    return sortNames[sortId]
end

function ns.SortBucket(sortId)
    if type(sortId) ~= "number" or sortId >= 0 then return nil end
    if not sortBuckets then readSortEnum() end
    return sortBuckets[sortId]
end

local function areaLabel(areaId)
    local name = type(ns.ZoneName) == "function" and ns.ZoneName(areaId) or nil
    if type(name) ~= "string" or name == "" or name == "No zone" then return "Area " .. areaId end
    return name
end

local function noteLevel(bucket, level)
    level = level or 0
    if level > 0 then
        if bucket.minLevel == 0 or level < bucket.minLevel then
            bucket.minLevel = level
        end
        if not bucket.maxLevel or level > bucket.maxLevel then
            bucket.maxLevel = level
        end
    end
end

local function byQuest(a, b)
    local left, right = a.level or 0, b.level or 0
    if left ~= right then return left < right end
    local leftName, rightName = a.name or "", b.name or ""
    if leftName == rightName then return (a.rootId or 0) < (b.rootId or 0) end
    return leftName < rightName
end

local function byGroupLevel(a, b)
    local left = a.range and a.range.low or a.minLevel or 0
    local right = b.range and b.range.low or b.minLevel or 0
    if left == 0 then left = 100000 end
    if right == 0 then right = 100000 end
    if left ~= right then return left < right end
    if a.name == b.name then return false end
    return a.name < b.name
end

-- The library book quests, one per book, and the quests that count them. QuestieDB
-- has no mark for them. They are listed on their own tab instead of the Quests tab.
local LIBRARY_QUESTS = {}
for _, span in ipairs({
    { 78124, 78124 }, { 78127, 78127 }, { 78142, 78143 }, { 78145, 78150 },
    { 79091, 79097 }, { 79535, 79536 }, { 79947, 79953 }, { 81947, 81947 },
    { 81949, 81949 }, { 81951, 81956 }, { 82208, 82208 }, { 84394, 84402 },
}) do
    for id = span[1], span[2] do LIBRARY_QUESTS[id] = true end
end

function ns.IsLibraryQuest(questId)
    return LIBRARY_QUESTS[questId] == true
end

-- Zones first, by the lowest quest level. A subzone is a group inside its parent.
-- Events sit under Special, classes and professions under Classes, everything else under Other.
function ns.CatalogPlacement(zoneOrSort, dungeon)
    if type(zoneOrSort) ~= "number" or zoneOrSort == 0 then
        return { rank = 4, name = "Other", group = "No zone", zoneId = 0 }
    end
    if zoneOrSort < 0 then
        local bucket = ns.SortBucket(zoneOrSort)
        local label = ns.SortCategoryName(zoneOrSort) or ("Category " .. zoneOrSort)
        if bucket == "Special" or bucket == "Classes" then
            local rank = bucket == "Special" and 2 or 3
            local group = label ~= bucket and label or nil
            return { rank = rank, name = bucket, group = group, zoneId = zoneOrSort }
        end
        return { rank = 4, name = "Other", group = label, zoneId = zoneOrSort }
    end
    if dungeon then
        local label = type(ns.DungeonName) == "function" and ns.DungeonName(zoneOrSort) or nil
        if type(label) ~= "string" or label == "" then
            label = areaLabel(zoneOrSort)
            if label == "No zone" or label == ("Area " .. zoneOrSort) then label = "Dungeons" end
        end
        return { rank = 4, name = "Dungeons", group = label, zoneId = zoneOrSort }
    end
    local groupId = zoneOrSort
    if type(ns.ZoneGroup) == "function" then
        local parent = ns.ZoneGroup(zoneOrSort)
        if type(parent) == "number" and parent > 0 then groupId = parent end
    end
    local name = areaLabel(groupId)
    local own = areaLabel(zoneOrSort)
    local group = own ~= name and own or nil
    return { rank = 1, name = name, group = group, zoneId = groupId }
end

-- Where a quest is listed on My Plan and the Log tab: by the quest itself, not by the
-- start of its chain. `title` is the log's own header, for quests QuestieDB does not know.
function ns.QuestPlacement(questId, title)
    if ns.IsLibraryQuest(questId) then
        return { rank = 5, name = "Library Books", zoneId = 0 }, 0, false
    end
    local zone = type(ns.QuestNumber) == "function" and ns.QuestNumber(questId, "zoneOrSort") or 0
    if type(zone) ~= "number" then zone = 0 end
    if zone == 0 and type(title) == "string" and title ~= "" and title ~= "No zone" then
        return { rank = 1, name = title, zoneId = 0 }, 0, false
    end
    local dungeon = (zone > 0 and type(ns.IsDungeonArea) == "function" and ns.IsDungeonArea(zone))
        or (type(ns.IsDungeonQuest) == "function" and ns.IsDungeonQuest(questId))
    return ns.CatalogPlacement(zone, dungeon and true or false), zone, dungeon and true or false
end

function ns.CatalogPlayerPlace()
    if type(ns.PlayerLocation) ~= "function" then return nil end
    local location = ns.PlayerLocation()
    local areaId = type(location) == "table" and location.areaId or nil
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    local dungeon = type(ns.IsDungeonArea) == "function" and ns.IsDungeonArea(areaId)
    return ns.CatalogPlacement(areaId, dungeon and true or false)
end

-- QuestieDB has no levels for zones. They are the narrowest ones that three quarters
-- of a zone's quests have, so a few quests far above or below do not count.
local ZONE_SHARE = 0.75
local zoneLevels, zoneRanges = {}, {}

local function placeKey(name, group)
    if type(group) == "string" and group ~= "" and group ~= name then return name .. "\n" .. group end
    return name
end

local function noteZoneLevel(record)
    if record.level <= 0 or ns.IsLibraryQuest(record.id) then return end
    local place = ns.QuestPlacement(record.id)
    local keys = {}
    if place.rank == 1 then keys[1] = place.name end
    if place.group and (place.rank == 1 or place.name == "Dungeons") then
        keys[#keys + 1] = placeKey(place.name, place.group)
    end
    for _, key in ipairs(keys) do
        zoneLevels[key] = zoneLevels[key] or {}
        table.insert(zoneLevels[key], record.level)
    end
end

local function readZoneRanges()
    zoneRanges = {}
    for key, levels in pairs(zoneLevels) do
        table.sort(levels)
        local count = math.ceil(#levels * ZONE_SHARE)
        local low, high = levels[1], levels[count]
        for first = 2, #levels - count + 1 do
            local last = first + count - 1
            if levels[last] - levels[first] < high - low then low, high = levels[first], levels[last] end
        end
        zoneRanges[key] = { low = low, high = high }
    end
    zoneLevels = {}
end

function ns.ZoneRange(name, group)
    return zoneRanges[placeKey(name, group)]
end

-- Yellow within the levels of a zone, orange and red below them, green and gray above.
function ns.ZoneRangeTone(range)
    local player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    if type(player) ~= "number" or player <= 0 then return 1, 0.82, 0 end
    if player < range.low then return ns.LevelTone(range.low) end
    if player <= range.high then return 1, 0.82, 0 end
    if player - range.high <= ns.GreenRange() then return 0.25, 0.75, 0.25 end
    return 0.50, 0.50, 0.50
end

function ns.CatalogGroups(rows)
    local buckets, order = {}, {}
    for _, row in ipairs(rows or {}) do
        local key = row.groupName or "Other"
        local bucket = buckets[key]
        if not bucket then
            bucket = {
                name = key,
                rank = row.rank or 4,
                zoneId = row.placeId,
                minLevel = 0,
                maxLevel = 0,
                rows = {},
                groups = {},
                groupOrder = {},
            }
            buckets[key] = bucket
            order[#order + 1] = bucket
        end
        if (row.rank or 4) < bucket.rank then bucket.rank = row.rank end
        noteLevel(bucket, row.level)
        local subName = row.subgroup
        if type(subName) ~= "string" or subName == "" or subName == key then
            bucket.rows[#bucket.rows + 1] = row
        else
            local sub = bucket.groups[subName]
            if not sub then
                sub = { name = subName, minLevel = 0, maxLevel = 0, rows = {} }
                if row.rank == 1 or key == "Dungeons" then sub.range = ns.ZoneRange(key, subName) end
                bucket.groups[subName] = sub
                bucket.groupOrder[#bucket.groupOrder + 1] = sub
            end
            noteLevel(sub, row.level)
            sub.rows[#sub.rows + 1] = row
        end
    end
    for _, bucket in ipairs(order) do
        if bucket.rank == 1 then
            local range = ns.ZoneRange(bucket.name)
            bucket.sortLevel = range and range.low or bucket.minLevel
            -- The quests of a capital lead through all levels, so its levels say nothing.
            if not (type(ns.CapitalArea) == "function" and ns.CapitalArea(bucket.zoneId)) then bucket.range = range end
        end
    end
    table.sort(order, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.rank == 1 and a.sortLevel ~= b.sortLevel then return a.sortLevel < b.sortLevel end
        if a.name == b.name then return false end
        return a.name < b.name
    end)
    for _, bucket in ipairs(order) do
        table.sort(bucket.rows, byQuest)
        table.sort(bucket.groupOrder, byGroupLevel)
        for _, sub in ipairs(bucket.groupOrder) do
            table.sort(sub.rows, byQuest)
        end
    end
    local place = ns.CatalogPlayerPlace and ns.CatalogPlayerPlace() or nil
    if type(place) == "table" and type(place.name) == "string" then
        local current
        for index, bucket in ipairs(order) do
            if bucket.name == place.name then
                current = index
                break
            end
        end
        if current and current > 1 then
            local bucket = table.remove(order, current)
            table.insert(order, 1, bucket)
        end
        if current and type(place.group) == "string" and place.group ~= "" then
            local bucket = order[1]
            if bucket and bucket.name == place.name then
                local subIndex
                for index, sub in ipairs(bucket.groupOrder) do
                    if sub.name == place.group then
                        subIndex = index
                        break
                    end
                end
                if subIndex and subIndex > 1 then
                    local sub = table.remove(bucket.groupOrder, subIndex)
                    table.insert(bucket.groupOrder, 1, sub)
                end
            end
        end
    end
    return order
end

-- What has to happen before a quest can be accepted. Every entry has to be met,
-- and any one quest of an entry meets it. `active` is met by accepting that quest.
-- A chain already runs in order by itself, so its parent quest is not listed.
function ns.QuestNeeds(questId)
    local needs = {}
    if type(ns.QuestList) ~= "function" then return needs end
    for _, value in ipairs(ns.QuestList(questId, "preQuestGroup")) do
        local id = absId(value)
        -- A negative id has to be that very quest. Otherwise an exclusive one counts too.
        if id and id ~= questId then needs[#needs + 1] = { ids = { id }, strict = value < 0, of = questId } end
    end
    local single = {}
    for _, value in ipairs(ns.QuestList(questId, "preQuestSingle")) do
        local id = absId(value)
        if id and id ~= questId then single[#single + 1] = id end
    end
    if #single > 0 then needs[#needs + 1] = { ids = single, strict = true, of = questId } end
    local active = absId(ns.QuestNumber(questId, "availableStartingWith"))
    if active and active ~= questId then needs[#needs + 1] = { ids = { active }, strict = true, active = true, of = questId } end
    return needs
end

-- The needing quest itself (`of`) can share a name and item with what it needs.
local function copiesOf(questId)
    if type(ns.QuestCopies) == "function" then return ns.QuestCopies(questId) end
    return { questId }
end

function ns.NeedDone(need)
    if type(ns.IsQuestDone) ~= "function" then return false end
    for _, id in ipairs(need.ids) do
        for _, copy in ipairs(copiesOf(id)) do
            if copy ~= need.of and ns.IsQuestDone(copy) then return true end
        end
        if not need.strict then
            for _, other in ipairs(ns.QuestList(id, "exclusiveTo")) do
                if ns.IsQuestDone(absId(other)) then return true end
            end
        end
    end
    return false
end

-- The quest of this entry that `has` knows, under any of its ids.
function ns.NeedMatch(need, has)
    for _, id in ipairs(need.ids) do
        for _, copy in ipairs(copiesOf(id)) do
            if copy ~= need.of and has(copy, need.active) then return copy end
        end
    end
    return nil
end

function ns.QuestSkillLine(questId)
    if type(ns.QuestCall) ~= "function" then return nil end
    local skill = ns.QuestCall(questId, "requiredSkill")
    if type(skill) == "number" and skill > 0 then return skill end
    if type(skill) == "table" then
        local id = skill[1]
        if type(id) == "number" and id > 0 then return id end
    end
    return nil
end

-- Nil means the profession API could not be read. Callers then hide profession quests.
-- The second table has the skill level of each profession.
function ns.KnownProfessions()
    if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then return nil end
    local known, levels = {}, {}
    local slots = { GetProfessions() }
    for _, index in ipairs(slots) do
        if type(ns.Plain) == "function" then index = ns.Plain(index) end
        if type(index) == "number" then
            local result = { pcall(GetProfessionInfo, index) }
            if result[1] then
                local level, skill = result[4], result[8]
                if type(ns.Plain) == "function" then level, skill = ns.Plain(level), ns.Plain(skill) end
                if type(skill) == "number" and skill > 0 then
                    known[skill] = true
                    if type(level) == "number" then levels[skill] = level end
                end
            end
        end
    end
    return known, levels
end

-- The skill level a quest asks for and the profession, while the player is below it.
function ns.QuestSkillShort(questId)
    if type(ns.QuestCall) ~= "function" then return nil end
    local need = ns.QuestCall(questId, "requiredSkill")
    if type(need) ~= "table" or type(need[1]) ~= "number" or type(need[2]) ~= "number" then return nil end
    local _, levels = ns.KnownProfessions()
    local own = levels and levels[need[1]]
    if not own or own >= need[2] then return nil end
    return need[2], type(ns.ProfessionName) == "function" and ns.ProfessionName(need[1]) or "this profession"
end

function ns.FactionAllows(faction)
    if type(faction) ~= "string" or faction == "" or faction == "AH" then return true end
    local side
    if type(UnitFactionGroup) == "function" then
        local ok, group = pcall(UnitFactionGroup, "player")
        if ok and type(ns.Plain) == "function" then group = ns.Plain(group) end
        if group == "Alliance" then side = "A"
        elseif group == "Horde" then side = "H" end
    end
    if not side then return true end
    return faction:find(side, 1, true) ~= nil
end

local function giverFaction(questId)
    if type(ns.QuestCall) ~= "function" then return nil end
    local started = ns.QuestCall(questId, "startedBy")
    if type(started) ~= "table" or type(started[1]) ~= "table" then return nil end
    if type(NpcDB) ~= "table" or type(NpcDB.friendlyToFaction) ~= "function" then return nil end
    for _, npcId in ipairs(started[1]) do
        if type(npcId) == "number" and npcId > 0 then
            local ok, value = pcall(NpcDB.friendlyToFaction, npcId)
            if ok and type(value) == "string" and value ~= "" then return value end
        end
    end
    return nil
end

local function repeatableQuest(questId)
    if type(ns.QuestCall) ~= "function" or type(ns.Band) ~= "function" then return false end
    local flags = ns.QuestCall(questId, "specialFlags")
    return type(flags) == "number" and ns.Band(flags, 1) ~= 0
end

function ns.IsPicked(rootId)
    local picked = ns.CharDB().picked
    return type(picked) == "table" and picked[rootId] == true
end

-- `anchor` is the quest that carries the settings of a row: the one in the log, or
-- the first quest of a picked chain.
function ns.CatalogRowIncluded(row)
    if type(row) ~= "table" or row.finished then return false end
    if row.kind == "log" then return ns.IsIncluded(row.anchor) and true or false end
    return ns.IsPicked(row.rootId)
end

-- The quests of a picked chain. Quests in front of the picked one are versions this
-- character cannot take, so the chain starts at the picked one.
local function chainIdsOf(rootId)
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(rootId) or nil
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return nil, { rootId } end
    if chain.ids[1] == rootId then return chain, chain.ids end
    local ids = {}
    for _, id in ipairs(chain.ids) do
        if id == rootId or #ids > 0 then ids[#ids + 1] = id end
    end
    if #ids == 0 then return chain, chain.ids end
    return chain, ids
end

function ns.PickedIds(rootId)
    local _, ids = chainIdsOf(rootId)
    return ids
end

function ns.PickedCovers(questId)
    if type(questId) ~= "number" then return false end
    local picked = ns.CharDB().picked
    if type(picked) ~= "table" then return false end
    if picked[questId] then return true end
    for anchor in pairs(picked) do
        local _, ids = chainIdsOf(anchor)
        for _, id in ipairs(ids) do
            if id == questId then return true end
        end
    end
    return false
end

-- True when this quest sits inside the included prefix of some picked chain.
function ns.PickedIncludes(questId)
    if type(questId) ~= "number" then return false end
    local picked = ns.CharDB().picked
    if type(picked) ~= "table" then return false end
    for anchor in pairs(picked) do
        local chain, ids = chainIdsOf(anchor)
        local cutoff = chain and type(ns.ChainCutoff) == "function" and ns.ChainCutoff(anchor, chain) or anchor
        for _, id in ipairs(ids) do
            if id == questId then return true end
            if id == cutoff then break end
        end
    end
    return false
end

local function chainIdSet(ids)
    local set = {}
    for _, id in ipairs(ids or {}) do set[id] = true end
    return set
end

-- Whether the guide will see to this quest: in the log and included, or picked.
local function guideCovers(questId, active)
    if not active and type(ns.IsAcceptOnly) == "function" and ns.IsAcceptOnly(questId) then return false end
    local live = ns.liveQuestIds
    if type(live) == "table" and live[questId]
        and (active or type(ns.IsIncluded) ~= "function" or ns.IsIncluded(questId)) then
        return true
    end
    return ns.PickedIncludes(questId)
end

-- Each requirement from outside this quest's own chain, with its state:
-- done, planned (the guide gets to it first), or missing.
function ns.OutsideNeeds(questId, ids)
    local set = chainIdSet(ids)
    local function inChain(id) return set[id] end
    local list = {}
    for _, need in ipairs(ns.QuestNeeds(questId)) do
        if not ns.NeedMatch(need, inChain) then
            local state = "missing"
            if ns.NeedDone(need) then state = "done"
            elseif ns.NeedMatch(need, guideCovers) then state = "planned" end
            list[#list + 1] = { ids = need.ids, active = need.active, state = state }
        end
    end
    return list
end

function ns.OutsideMissing(questId, ids)
    local missing, seen = {}, {}
    for _, need in ipairs(ns.OutsideNeeds(questId, ids)) do
        if need.state == "missing" then
            for _, id in ipairs(need.ids) do
                if not seen[id] then
                    seen[id] = true
                    missing[#missing + 1] = id
                end
            end
        end
    end
    return missing
end

local function clearChainState(db, ids)
    for _, id in ipairs(ids) do
        db.tracked[id] = false
        db.decided[id] = true
        if type(db.chain) == "table" then db.chain[id] = nil end
        if type(db.chainThrough) == "table" then db.chainThrough[id] = nil end
        if type(db.chainOff) == "table" then db.chainOff[id] = nil end
        if type(db.acceptOnly) == "table" then db.acceptOnly[id] = nil end
        if type(db.handoff) == "table" then db.handoff[id] = nil end
    end
end

function ns.SetPicked(rootId, enabled)
    if type(rootId) ~= "number" then return end
    local db = ns.CharDB()
    if type(db.picked) ~= "table" then db.picked = {} end
    local chain, ids = chainIdsOf(rootId)
    if not enabled then
        db.picked[rootId] = nil
        clearChainState(db, ids)
        return
    end
    db.picked[rootId] = true
    db.tracked[rootId] = true
    db.decided[rootId] = true
    db.chain[rootId] = true
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    db.chainThrough[rootId] = nil
    if type(db.chainOff) == "table" then db.chainOff[rootId] = nil end
    if chain and type(ns.MarkChainFollowups) == "function" then
        ns.MarkChainFollowups(rootId, chain, ids[#ids])
    end
    if type(ns.RetargetAcceptOnly) == "function" then ns.RetargetAcceptOnly(rootId) end
end

-- The chain is not picked yet, so the clicked quest becomes the cutoff instead of toggling off.
function ns.IncludeThrough(rootId, memberId)
    if type(rootId) ~= "number" then return false end
    local db = ns.CharDB()
    if type(db.picked) ~= "table" then db.picked = {} end
    local chain, ids = chainIdsOf(rootId)
    local through = rootId
    if type(memberId) == "number" then
        for _, id in ipairs(ids) do
            if id == memberId then through = memberId break end
        end
    end
    db.picked[rootId] = true
    db.tracked[rootId] = true
    db.decided[rootId] = true
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    db.chainOff[rootId] = nil
    if not chain then
        db.chain[rootId] = false
        db.chainThrough[rootId] = rootId
        return true
    end
    db.chainThrough[rootId] = through
    db.chain[rootId] = through ~= rootId
    if type(ns.MarkChainFollowups) == "function" then
        ns.MarkChainFollowups(rootId, chain, through)
    end
    if type(ns.RetargetAcceptOnly) == "function" then ns.RetargetAcceptOnly(rootId) end
    return true
end

function ns.CatalogToggleAll(rootId)
    local chain, ids = chainIdsOf(rootId)
    if not chain or #ids < 2 then return false end
    if not ns.IsPicked(rootId) then
        ns.SetPicked(rootId, true)
        return true
    end
    local openId = ns.FirstOpenQuest(ids, function(id)
        return type(ns.IsQuestDone) == "function" and ns.IsQuestDone(id)
    end)
    if not openId or openId == ids[#ids] then return false end
    local db = ns.CharDB()
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    local cutoff = type(ns.ChainCutoff) == "function" and ns.ChainCutoff(rootId, chain) or ids[#ids]
    local through = ids[#ids]
    if cutoff == through then through = openId end
    db.chainThrough[rootId] = through
    db.chain[rootId] = through ~= rootId
    db.chainOff[rootId] = nil
    db.decided[rootId] = true
    if type(ns.MarkChainFollowups) == "function" then
        ns.MarkChainFollowups(rootId, chain, through)
    end
    if type(ns.RetargetAcceptOnly) == "function" then ns.RetargetAcceptOnly(rootId) end
    return true
end

function ns.CatalogSetAcceptOnly(rootId, enabled)
    if type(rootId) ~= "number" then return end
    if enabled and not ns.IsPicked(rootId) then ns.SetPicked(rootId, true) end
    if type(ns.SetAcceptOnly) == "function" then ns.SetAcceptOnly(rootId, enabled and true or false) end
end

function ns.ReleasePicked(questId)
    if type(questId) ~= "number" then return end
    local db = ns.CharDB()
    if type(db.picked) ~= "table" then return end
    local drop = {}
    for anchor in pairs(db.picked) do
        local _, ids = chainIdsOf(anchor)
        for _, id in ipairs(ids) do
            if id == questId then drop[#drop + 1] = anchor break end
        end
    end
    for _, anchor in ipairs(drop) do
        local _, ids = chainIdsOf(anchor)
        db.picked[anchor] = nil
        if type(db.handoff) == "table" then
            for _, id in ipairs(ids) do db.handoff[id] = nil end
        end
    end
end

-- A picked chain still emits itself. The handoff gap must not emit it a second time.
function ns.CatalogOwns(questId, inLog)
    if type(questId) ~= "number" or not ns.PickedCovers(questId) then return false end
    local picked = ns.CharDB().picked
    if type(picked) ~= "table" then return false end
    for anchor in pairs(picked) do
        local _, ids = chainIdsOf(anchor)
        local contains = false
        local logged = false
        for _, id in ipairs(ids) do
            if id == questId then contains = true end
            if type(inLog) == "table" and inLog[id] and not (type(ns.IsQuestDone) == "function" and ns.IsQuestDone(id)) then
                logged = true
            end
        end
        if contains then
            if logged then return false end
            local handoff = ns.CharDB().handoff
            if type(handoff) == "table" then
                for _, id in ipairs(ids) do
                    if handoff[id] ~= nil then return false end
                end
            end
            return true
        end
    end
    return false
end

local function idListField(questId, field)
    local ids = {}
    if type(ns.QuestList) ~= "function" then return ids end
    for _, raw in ipairs(ns.QuestList(questId, field) or {}) do
        local id = absId(raw)
        if id then ids[#ids + 1] = id end
    end
    return ids
end

local function readRecord(questId)
    if type(questId) ~= "number" or questId <= 0 then return nil end
    if type(ns.QuestExists) == "function" and not ns.QuestExists(questId) then return nil end
    if type(ns.QuestHidden) == "function" and ns.QuestHidden(questId) then return nil end
    if type(ns.PlayerCanTake) == "function" and not ns.PlayerCanTake(questId) then return nil end
    if repeatableQuest(questId) then return nil end
    local faction = giverFaction(questId)
    if not ns.FactionAllows(faction) then return nil end
    local name = type(ns.QuestName) == "function" and ns.QuestName(questId) or nil
    if type(name) ~= "string" or name == "" then name = "Quest " .. questId end
    local level = type(ns.QuestNumber) == "function" and ns.QuestNumber(questId, "questLevel") or nil
    if type(level) ~= "number" or level <= 0 then level = 0 end
    local requiredLevel = type(ns.QuestRequiredLevel) == "function" and ns.QuestRequiredLevel(questId) or nil
    if type(requiredLevel) ~= "number" or requiredLevel <= 0 then requiredLevel = 0 end
    local zone = type(ns.QuestNumber) == "function" and ns.QuestNumber(questId, "zoneOrSort") or nil
    return {
        id = questId,
        name = name,
        level = level,
        requiredLevel = requiredLevel,
        zone = type(zone) == "number" and zone or 0,
        skill = ns.QuestSkillLine(questId),
        breadcrumb = type(ns.QuestNumber) == "function" and ns.QuestNumber(questId, "breadcrumbForQuestId") or nil,
        exclusive = idListField(questId, "exclusiveTo"),
    }
end

local records, byId = {}, {}
local chainCache, chainEpoch = {}, 0
local linkedEpoch = -1
local linksDirty = false
local scanning = false

function ns.RelinkCatalog()
    chainEpoch = chainEpoch + 1
    chainCache = {}
    linksDirty = true
    if type(ns.InvalidateQuestCache) == "function" then ns.InvalidateQuestCache() end
end

local function cachedChain(questId)
    local slot = chainCache[questId]
    if slot and slot.epoch == chainEpoch then return slot.chain end
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(questId) or nil
    chainCache[questId] = { epoch = chainEpoch, chain = chain }
    return chain
end

-- A chain can begin with quests this character cannot take, such as the version for
-- another race. It is listed from the first quest that can be taken, or from `keepId`.
local function ownIds(ids, keepId)
    local first
    for index, id in ipairs(ids) do
        if id == keepId or byId[id] then first = index break end
    end
    if not first or first == 1 then return ids end
    local own = {}
    for index = first, #ids do own[#own + 1] = ids[index] end
    return own
end

-- `rootId` is the quest whose line a quest is listed on, and `chainIds` of that quest
-- are the quests of the line. They are what picking it puts into the guide. Where a
-- chain splits, a line follows only one way. Each other way gets a line of its own.
local function linkRecord(record)
    local chain = cachedChain(record.id)
    local ids = type(chain) == "table" and type(chain.ids) == "table" and ownIds(chain.ids) or { record.id }
    local root = record.id
    for _, id in ipairs(ids) do
        if byId[id] then
            local line = ns.PickedIds(id)
            local listed = false
            for _, other in ipairs(line) do
                if other == record.id then listed = true break end
            end
            if listed then root = id break end
        end
    end
    local head = byId[root]
    record.rootId = root
    head.rootId = root
    head.chainIds = ns.PickedIds(root)
    local whole = cachedChain(root)
    head.cut = type(whole) == "table" and type(whole.ids) == "table" and #head.chainIds < #whole.ids
end

local function ensureLinks()
    if linkedEpoch == chainEpoch then return end
    for _, record in ipairs(records) do linkRecord(record) end
    for _, record in ipairs(records) do byId[record.rootId].rootId = record.rootId end
    linkedEpoch = chainEpoch
    linksDirty = false
end

local function copyIds(source)
    local list = {}
    if type(source) ~= "table" then return list end
    if type(source[1]) == "number" or #source > 0 then
        for index = 1, #source do
            local id = source[index]
            if type(id) == "number" and id > 0 then list[#list + 1] = id end
        end
        if #list > 0 then return list end
    end
    for id in pairs(source) do
        if type(id) == "number" and id > 0 then list[#list + 1] = id end
    end
    return list
end

function ns.StartCatalog()
    if ns.catalogReady or scanning then return end
    if ns.dbOpen == nil and type(ns.OpenDatabase) == "function" then ns.OpenDatabase() end
    if type(ns.DBReady) ~= "function" or not ns.DBReady() then
        ns.catalogFailed = ns.dbOpen == false
        if not ns.catalogFailed and type(C_Timer) == "table" and type(C_Timer.After) == "function" then
            C_Timer.After(1, ns.StartCatalog)
        end
        return
    end
    if type(QuestDB) ~= "table" or type(QuestDB.GetAllIds) ~= "function" then
        ns.catalogFailed = true
        return
    end
    -- Class copies are filtered only after the item index exists.
    if ns.QuestCopiesReady and not ns.QuestCopiesReady() then
        if ns.StartQuestCopies then
            ns.StartQuestCopies(ns.StartCatalog)
            return
        end
    end
    local ok, source = pcall(QuestDB.GetAllIds)
    if not ok or type(source) ~= "table" then
        ns.catalogFailed = true
        return
    end
    local ids = copyIds(source)
    records, byId = {}, {}
    zoneLevels = {}
    ns.catalogRecords = records
    ns.catalogById = byId
    ns.catalogReady = false
    ns.catalogFailed = false
    scanning = true
    local cursor, phase = 1, "read"
    local driver = CreateFrame("Frame")
    driver:SetScript("OnUpdate", function(self)
        local budget = SCAN_BUDGET
        while budget > 0 do
            if phase == "read" then
                if cursor > #ids then
                    phase, cursor = "link", 1
                else
                    local record = readRecord(ids[cursor])
                    if record then
                        records[#records + 1] = record
                        byId[record.id] = record
                    end
                    cursor = cursor + 1
                    budget = budget - 1
                end
            else
                if cursor > #records then
                    self:SetScript("OnUpdate", nil)
                    scanning = false
                    readZoneRanges()
                    ns.catalogReady = true
                    ns.catalogProgress = 1
                    for _, record in ipairs(records) do byId[record.rootId].rootId = record.rootId end
                    if linksDirty then
                        linkedEpoch = chainEpoch - 1
                        linksDirty = false
                    else
                        linkedEpoch = chainEpoch
                    end
                    if ns.catalogPageShown and type(ns.RenderCatalog) == "function" then ns.RenderCatalog() end
                    return
                end
                linkRecord(records[cursor])
                noteZoneLevel(records[cursor])
                cursor = cursor + 1
                budget = budget - 1
            end
        end
        local total = #ids + #records
        local done = phase == "read" and (cursor - 1) or (#ids + cursor - 1)
        ns.catalogProgress = total > 0 and (done / total) or 0
        if ns.catalogPageShown and type(ns.RenderCatalog) == "function" then ns.RenderCatalog(true) end
    end)
end

local function doneQuest(questId)
    return type(ns.IsQuestDone) == "function" and ns.IsQuestDone(questId) or false
end

local function skillAllows(skill, known)
    if type(skill) ~= "number" or skill <= 0 then return true end
    if type(known) ~= "table" then return false end
    return known[skill] == true
end

local function lockedOut(record, live)
    if type(record) ~= "table" then return false end
    if type(record.breadcrumb) == "number" and (doneQuest(record.breadcrumb) or (live and live[record.breadcrumb])) then
        return true
    end
    for _, id in ipairs(record.exclusive or {}) do
        if doneQuest(id) or (live and live[id]) then return true end
    end
    return false
end

local function memberRecord(questId)
    local record = byId[questId]
    if record then return record end
    local function number(value)
        return type(value) == "number" and value > 0 and value or 0
    end
    local zone = ns.QuestNumber(questId, "zoneOrSort")
    return {
        id = questId,
        name = ns.QuestName(questId) or ("Quest " .. questId),
        level = number(ns.QuestNumber(questId, "questLevel")),
        requiredLevel = number(ns.QuestRequiredLevel(questId)),
        zone = type(zone) == "number" and zone or 0,
        skill = ns.QuestSkillLine(questId),
        exclusive = {},
    }
end

local function zoneOf(record)
    local zone = record and record.zone or 0
    local dungeon = false
    if type(zone) == "number" and zone > 0 and type(ns.IsDungeonArea) == "function" and ns.IsDungeonArea(zone) then
        dungeon = true
    end
    if not dungeon and type(ns.IsDungeonQuest) == "function" and record and ns.IsDungeonQuest(record.id) then
        dungeon = true
    end
    return zone, dungeon
end

local function hiddenQuest(questId)
    return type(ns.QuestHidden) == "function" and ns.QuestHidden(questId) and true or false
end

-- One line of a list, for a quest and its chain. `front` is the quest that stands for
-- the chain: the one in the log, else the one to accept next, else the first open one.
local function buildRow(ids, live, known, front)
    if not front then
        for _, id in ipairs(ids) do
            if live[id] and not doneQuest(id) then front = id break end
        end
    end
    if not front then
        local handoff = ns.CharDB().handoff
        if type(handoff) == "table" then
            for _, id in ipairs(ids) do
                if handoff[id] ~= nil and not doneQuest(id) then front = id break end
            end
        end
    end
    local frontIndex = 0
    for index, id in ipairs(ids) do
        if id == front then frontIndex = index break end
    end
    local openId, openIndex, blockedAt = nil, 1, nil
    local names, stopped = {}, false
    for index, id in ipairs(ids) do
        local member = memberRecord(id)
        local hidden = hiddenQuest(id)
        if not hidden then names[#names + 1] = member.name end
        if index == frontIndex then openId, openIndex = id, index end
        if stopped or index < frontIndex then
            -- Behind a stop nothing can be reached, and what is in front counts as done.
        elseif index == frontIndex and live[id] then
            -- Already accepted, so nothing it needed matters any more.
        elseif not doneQuest(id) then
            if hidden or lockedOut(member, live) or not skillAllows(member.skill, known) then
                blockedAt = id
                stopped = true
            else
                if not openId then openId, openIndex = id, index end
                if #ns.OutsideMissing(id, ids) > 0 then
                    blockedAt = id
                    stopped = true
                end
            end
        end
    end
    local finished = false
    if not openId then
        -- Nothing is left, or the rest is out of reach for good.
        if blockedAt then return nil end
        finished = true
        openId, openIndex = ids[#ids], #ids
    end
    local open = memberRecord(openId)
    local chain = #ids > 1 and cachedChain(openId) or nil
    return {
        rootId = ids[1],
        openId = openId,
        openIndex = openIndex,
        name = open.name,
        level = open.level or 0,
        ids = ids,
        names = names,
        blockedAt = blockedAt,
        finished = finished,
        branched = type(chain) == "table" and chain.branched or false,
        total = #ids,
    }
end

local function putPlace(row, place, zone, dungeon)
    row.groupName = place.name
    row.subgroup = place.group
    row.rank = place.rank
    row.placeId = place.zoneId
    row.zoneId = zone
    row.dungeon = dungeon
    return row
end

local function rowMatches(row, query, playerArea)
    if type(playerArea) == "number" and not ns.ZoneMatches(row.zoneId, playerArea, row.dungeon, ns.ZoneGroup) then
        return false
    end
    return ns.CatalogMatch(query, row.names, row.ids, row.groupName)
        or (type(row.subgroup) == "string" and ns.CatalogMatch(query, nil, nil, row.subgroup))
end

-- The first quest needs one that no version of this character can ever do.
local function neverOpens(ids)
    for _, need in ipairs(ns.OutsideNeeds(ids[1], ids)) do
        if need.state == "missing" then
            local possible = false
            for _, id in ipairs(need.ids) do
                for _, copy in ipairs(copiesOf(id)) do
                    if byId[copy] then possible = true end
                end
            end
            if not possible then return true end
        end
    end
    return false
end

function ns.CatalogChainRow(record, live, known, query, playerArea, hideDone)
    if type(record) ~= "table" then return nil end
    local ids = record.chainIds or { record.id }
    local row = buildRow(ids, live, known)
    if not row or (row.finished and hideDone) then return nil end
    local handoff = ns.CharDB().handoff
    row.logged = not row.finished and (live[row.openId] or (type(handoff) == "table" and handoff[row.openId] ~= nil)) and true or false
    if not row.logged then
        if not skillAllows(memberRecord(row.openId).skill, known) then return nil end
        if record.cut and row.openIndex == 1 and neverOpens(ids) then return nil end
    end
    row.kind = row.logged and "log" or "pick"
    row.anchor = row.logged and row.openId or row.rootId
    row.rootId = record.id
    row.key = "quest:" .. record.id
    local zone, dungeon = zoneOf(record)
    putPlace(row, ns.CatalogPlacement(zone, dungeon), zone, dungeon)
    if not rowMatches(row, query, playerArea) then return nil end
    return row
end

local function liveIds()
    return type(ns.liveQuestIds) == "table" and ns.liveQuestIds or {}
end

-- The map area of the player, or false when there is none to compare with.
local function playerAreaId()
    local location = type(ns.PlayerLocation) == "function" and ns.PlayerLocation() or nil
    local area = type(location) == "table" and location.areaId or nil
    return type(area) == "number" and area or false
end

-- `view` has the search text and the filters: books, query, thisZone, inGuide, hideDone.
function ns.CatalogRows(view)
    if not ns.catalogReady then return nil end
    ensureLinks()
    local books = view.books and true or false
    local playerArea = nil
    -- Every book belongs to the library's city, so the zone filter says nothing there.
    if view.thisZone and not books then
        playerArea = playerAreaId()
        -- No map position means this zone matches nothing, rather than every quest.
        if not playerArea then return {} end
    end
    local known = ns.KnownProfessions()
    local live = liveIds()
    local rows, seen = {}, {}
    local function add(row)
        if row and (not view.inGuide or ns.CatalogRowIncluded(row)) then rows[#rows + 1] = row end
    end
    for _, record in ipairs(records) do
        if (record.rootId == record.id or record.rootId == nil) and ns.IsLibraryQuest(record.id) == books then
            for _, id in ipairs(record.chainIds or { record.id }) do seen[id] = true end
            add(ns.CatalogChainRow(record, live, known, view.query, playerArea, view.hideDone))
        end
    end
    -- Quests in the log that no listed chain covers, such as repeatable ones.
    for _, row in ipairs(ns.LogRows()) do
        if not row.pending and not seen[row.openId] and ns.IsLibraryQuest(row.openId) == books then
            row.key = "quest:" .. row.anchor
            if rowMatches(row, view.query, playerArea) then add(row) end
        end
    end
    if books then
        if #rows == 0 then return {} end
        table.sort(rows, byQuest)
        return { { name = "Library Books", flat = true, rows = rows, groupOrder = {} } }
    end
    return ns.CatalogGroups(rows)
end

local function chainOrSelf(questId)
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(questId) or nil
    if type(chain) == "table" and type(chain.ids) == "table" and #chain.ids > 0 then return chain.ids end
    return { questId }
end

-- The quests on the line of a quest, the same on every tab, and the quest it is under.
local function lineOf(questId)
    if ns.catalogReady then
        ensureLinks()
        local record = byId[questId]
        if record then return byId[record.rootId].chainIds, record.rootId end
        local ids = ownIds(chainOrSelf(questId), questId)
        return ids, ids[1]
    end
    local ids = chainOrSelf(questId)
    return ids, ids[1]
end

-- The quests in the log, and the ones that have to be accepted next in their chain.
function ns.LogRows()
    local rows = {}
    local live = liveIds()
    local known = ns.KnownProfessions()
    for _, quest in ipairs(ns.lastPlan and ns.lastPlan.quests or {}) do
        -- A picked chain that has not begun is not in the log.
        if not (quest.pending and ns.PickedCovers(quest.id)) then
            local ids, rootId = lineOf(quest.id)
            local row = buildRow(ids, live, known, quest.id)
            if row then
                row.rootId = rootId
                row.kind = "log"
                row.logged = true
                row.pending = quest.pending and true or false
                row.anchor = quest.id
                row.openId = quest.id
                row.name = quest.name or row.name
                row.level = quest.level or row.level
                row.known = quest.known
                row.key = "log:" .. quest.id
                putPlace(row, ns.QuestPlacement(quest.id, quest.zone))
                rows[#rows + 1] = row
            end
        end
    end
    return rows
end

local function pickRow(rootId, live, known)
    local _, ids = chainIdsOf(rootId)
    local front
    for index, id in ipairs(ids) do
        if live[id] and not doneQuest(id) then
            -- A quest in the log has its own line. Where several chains start with it,
            -- that line shows only one of them, and this one goes on from there.
            front = ids[index + 1]
            if not front then return nil end
            for _, other in ipairs(chainOrSelf(id)) do
                if other == front then return nil end
            end
            break
        end
    end
    local row = buildRow(ids, live, known, front)
    if not row or row.finished then return nil end
    row.kind = "pick"
    row.anchor = rootId
    row.rootId = rootId
    row.key = "pick:" .. rootId
    return putPlace(row, ns.QuestPlacement(row.openId))
end

-- Everything the guide has, plus the rows `kept` that were just unchecked.
function ns.PlanRows(kept)
    local rows, seen = {}, {}
    local live = liveIds()
    local known = ns.KnownProfessions()
    for _, row in ipairs(ns.LogRows()) do
        if ns.CatalogRowIncluded(row) or kept[row.key] then
            rows[#rows + 1] = row
            seen[row.key] = true
        end
    end
    for _, rootId in ipairs(ns.PickedRoots()) do
        local row = pickRow(rootId, live, known)
        if row then
            rows[#rows + 1] = row
            seen[row.key] = true
        end
    end
    for key, row in pairs(kept) do
        if not seen[key] and not live[row.openId] and not doneQuest(row.openId) then rows[#rows + 1] = row end
    end
    return rows
end

function ns.ListGroups(rows, view)
    local playerArea = nil
    if view.thisZone then
        playerArea = playerAreaId()
        if not playerArea then return {} end
    end
    local shown = {}
    for _, row in ipairs(rows) do
        if rowMatches(row, view.query, playerArea) then shown[#shown + 1] = row end
    end
    return ns.CatalogGroups(shown)
end

-- Whether a stop outside the quests is in the player's zone.
function ns.StopInZone(areaId)
    local area = playerAreaId()
    return area and ns.ZoneMatches(areaId, area, false, ns.ZoneGroup) or false
end

local PICK_STATE = { "tracked", "decided", "chain", "chainThrough", "chainOff", "acceptOnly", "handoff", "picked" }

-- What the guide knows about a row, so that unchecking it can be taken back.
function ns.SaveRowState(row)
    local db = ns.CharDB()
    local ids = {}
    for _, id in ipairs(chainOrSelf(row.anchor)) do ids[id] = true end
    ids[row.anchor] = true
    for acceptId, fromId in pairs(type(db.handoff) == "table" and db.handoff or {}) do
        if ids[acceptId] or ids[fromId] then ids[acceptId] = true end
    end
    local saved = { ids = ids }
    for _, name in ipairs(PICK_STATE) do
        saved[name] = {}
        if type(db[name]) == "table" then
            for id in pairs(ids) do saved[name][id] = db[name][id] end
        end
    end
    return saved
end

function ns.RestoreRowState(saved)
    local db = ns.CharDB()
    for _, name in ipairs(PICK_STATE) do
        if type(db[name]) == "table" then
            for id in pairs(saved.ids) do db[name][id] = saved[name][id] end
        end
    end
end

-- Puts a quest of a chain into the guide, along with the quests before it.
local function includeUpTo(anchor, questId)
    local chain = ns.ChainInfo(anchor)
    if not chain or questId == anchor then return end
    local wantAt, cutAt
    local cutoff = ns.ChainCutoff(anchor, chain)
    for index, id in ipairs(chain.ids) do
        if id == questId then wantAt = index end
        if id == cutoff then cutAt = index end
    end
    if wantAt and cutAt and wantAt > cutAt then ns.AdjustChain(anchor, questId) end
end

-- Puts a quest of the log into the guide without the quests that follow it.
function ns.IncludeLogQuest(anchor)
    if ns.IsIncluded(anchor) then return end
    ns.SetIncluded(anchor, true)
    if ns.ChainInfo(anchor) then ns.SetChainFollowups(anchor, false) end
end

function ns.IncludeQuest(questId)
    ensureLinks()
    local record = byId[questId]
    local root = record and record.rootId or questId
    local ids = byId[root] and byId[root].chainIds or { questId }
    local live, handoff = liveIds(), ns.CharDB().handoff
    local anchor
    if live[questId] then anchor = questId end
    for _, id in ipairs(ids) do
        if not anchor and not doneQuest(id) and (live[id] or (type(handoff) == "table" and handoff[id] ~= nil)) then anchor = id end
    end
    if anchor then
        ns.IncludeLogQuest(anchor)
        includeUpTo(anchor, questId)
    elseif ns.IsPicked(root) then
        anchor = root
        includeUpTo(root, questId)
    else
        anchor = root
        ns.IncludeThrough(root, questId)
    end
    if ns.IsAcceptOnly(questId) then ns.SetAcceptOnly(anchor, false) end
end

-- The quests that have to be added before the chain of a row can go on, in order.
-- Where any one of several quests is enough, it takes the one that adds the fewest.
function ns.NeededQuests(row)
    if not ns.catalogReady or row.finished or not row.blockedAt then return {} end
    ensureLinks()
    local live = liveIds()
    local known = ns.KnownProfessions()
    local path = {}
    local gather

    local function copy(added)
        local other = { set = {} }
        for index, id in ipairs(added) do
            other[index] = id
            other.set[id] = true
        end
        return other
    end

    local function add(questId, added)
        if path[questId] then return false end
        if added.set[questId] then return true end
        if live[questId] then
            added[#added + 1] = questId
            added.set[questId] = true
            return true
        end
        local record = byId[questId]
        local root = record and byId[record.rootId]
        local ids = root and root.chainIds or { questId }
        local first, last
        for index, id in ipairs(ids) do
            if live[id] and not doneQuest(id) then first = index end
        end
        for index, id in ipairs(ids) do
            if not first and not doneQuest(id) then first = index end
            if id == questId then last = index end
        end
        if not record or not first or not last or first > last then return false end
        for index = first, last do
            local member = byId[ids[index]]
            if not live[ids[index]] and (not member or doneQuest(member.id) or hiddenQuest(member.id)
                or not skillAllows(member.skill, known) or lockedOut(member, live)) then
                return false
            end
        end
        path[questId] = true
        local ok = gather(ids, first, last, added)
        path[questId] = nil
        if not ok then return false end
        for index = first, last do
            local id = ids[index]
            if not added.set[id] and not (guideCovers(id) and id ~= questId) then
                added[#added + 1] = id
                added.set[id] = true
            end
        end
        return true
    end

    function gather(ids, first, last, added)
        for index = first, last do
            local id = ids[index]
            if not doneQuest(id) and not live[id] then
                for _, need in ipairs(ns.OutsideNeeds(id, ids)) do
                    local met = need.state ~= "missing" or ns.NeedMatch(need, function(other) return added.set[other] end)
                    if not met then
                        local best
                        for _, needId in ipairs(need.ids) do
                            for _, other in ipairs(copiesOf(needId)) do
                                local trial = copy(added)
                                if other ~= id and add(other, trial) and (not best or #trial < #best) then best = trial end
                            end
                        end
                        if not best then return false end
                        for at = #added + 1, #best do added[at] = best[at] end
                        added.set = best.set
                    end
                end
            end
        end
        return true
    end

    local last = #row.ids
    if ns.CatalogRowIncluded(row) then
        local chain = ns.ChainInfo(row.anchor)
        local cutoff = chain and ns.ChainCutoff(row.anchor, chain) or row.anchor
        for index, id in ipairs(row.ids) do
            if id == cutoff then last = index end
        end
    end
    local added = { set = {} }
    for index = row.openIndex, last do
        path[row.ids[index]] = true
    end
    for index = row.openIndex, last do
        local trial = copy(added)
        if not gather(row.ids, index, index, trial) then break end
        added = trial
    end
    return added
end

function ns.PickedRoots()
    local picked = ns.CharDB().picked
    local roots = {}
    if type(picked) ~= "table" then return roots end
    for anchor in pairs(picked) do
        if type(anchor) == "number" and picked[anchor] then roots[#roots + 1] = anchor end
    end
    table.sort(roots)
    return roots
end
