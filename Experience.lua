local _, ns = ...

-- Which level the guide leads to. The steps are walked once in their order, and the
-- experience of every turn-in and of the kills an objective asks for is added up.
-- Other kills, rested experience, and exploration are left out, so the result is low
-- rather than high.

-- Experience from one level to the next. The game only tells the current one. These are
-- the Classic numbers, and the ones seen on Forever characters were the same.
local LEVEL_XP = {
    400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600,
    8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300, 23200,
    25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400,
    50800, 54500, 58600, 62800, 67100, 71600, 76100, 80800, 85700, 90700,
    95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500,
    153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,
}
local MAX_LEVEL = 60
-- Some drop rates are far too low in the data. No quest item counts for more kills.
local MOST_KILLS = 5

local function read(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    value = ok and ns.Plain(value) or nil
    return type(value) == "number" and value or nil
end

local function maxLevel()
    local level = read(GetMaxPlayerLevel)
    return level and level > 0 and math.min(level, MAX_LEVEL) or MAX_LEVEL
end

-- A quest far below the player gives less, down to half on Forever.
local function questShare(questLevel, player)
    if type(questLevel) ~= "number" or questLevel <= 0 then return 1 end
    return math.max(5, math.min(10, 2 * (questLevel - player) + 20)) / 10
end

local function questTable()
    local support = type(LibQuestieDB) == "table" and LibQuestieDB.Support
    local data = type(support) == "table" and type(support.Get) == "function" and support.Get("QuestXP") or nil
    return type(data) == "table" and type(data.db) == "table" and data.db or nil
end

-- The game knows the reward of a quest in the log, and that is right for dungeon quests
-- too, where the table is often low or empty. It is the reward at the current level.
local function questReward(questId, player, now)
    local known = questTable()
    local entry = known and known[questId]
    local level = type(entry) == "table" and type(entry[1]) == "number" and entry[1] or nil
    if type(ns.liveQuestIds) == "table" and ns.liveQuestIds[questId] then
        local xp = read(GetQuestLogRewardXP, questId)
        if xp and xp > 0 then
            level = level or ns.QuestNumber(questId, "questLevel")
            -- Unless it is the full reward after all, which the table can tell.
            local full = entry and type(entry[2]) == "number" and math.abs(xp - entry[2]) <= xp * 0.02
            return xp * questShare(level, player) / (full and 1 or questShare(level, now))
        end
    end
    if not level or type(entry[2]) ~= "number" or entry[2] <= 0 then return nil end
    return entry[2] * questShare(level, player)
end

local function killReward(mob, player)
    local base = 45 + 5 * player
    if mob >= player then return base * (1 + 0.05 * math.min(4, mob - player)) end
    local gray
    if player <= 5 then gray = 0
    elseif player <= 39 then gray = player - math.floor(player / 10) - 5
    else gray = player - math.floor(player / 5) - 1 end
    if mob <= gray then return 0 end
    local range = player < 8 and 5 or player < 10 and 6 or player < 12 and 7 or player < 16 and 8
        or player < 20 and 9 or player < 30 and 11 or player < 40 and 12 or 13
    return base * math.max(0, 1 - (player - mob) / range)
end

-- Before a quest is in the log only its text tells how many it asks for.
local function countInText(stop)
    local text = ns.QuestCall(stop.questId, "objectivesText")
    if type(text) == "table" then text = table.concat(text, " ") end
    local name = type(stop.text) == "string" and stop.text:lower():gsub("s$", "") or ""
    if type(text) ~= "string" or name == "" then return nil end
    for count, rest in text:lower():gmatch("(%d+)%s+([^%d]+)") do
        if rest:find(name:sub(1, 12), 1, true) then return tonumber(count) end
    end
    return nil
end

local function killsLeft(stop)
    if stop.icon ~= "slay" and stop.icon ~= "loot" then return 0 end
    if stop.objectiveDone then return 0 end
    local need = stop.numRequired
    if type(need) ~= "number" or need < 1 then need = countInText(stop) or 1 end
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    local left = math.max(0, need - got)
    if stop.icon == "slay" then return left end
    local rate = ns.AverageDropRate(stop.itemId)
    if not rate or rate <= 0 then return left end
    return left * math.max(1, math.min(MOST_KILLS, 100 / rate))
end

-- nil when nothing that has to be killed is known.
local function mobLevel(stop)
    local sum, count = 0, 0
    for _, point in ipairs(type(stop.spawns) == "table" and stop.spawns or {}) do
        if type(point) == "table" and type(point.level) == "number" and point.level > 0 then
            sum, count = sum + point.level, count + 1
        end
    end
    return count > 0 and sum / count or nil
end

-- A skipped step keeps its quest from being turned in, and with it every quest behind it.
local function skippedQuests(steps)
    local out = {}
    for _, stop in ipairs(steps) do
        if stop.skipped and type(stop.questId) == "number" then out[stop.questId] = true end
    end
    local changed = next(out) ~= nil
    while changed do
        changed = false
        for _, stop in ipairs(steps) do
            if type(stop.questId) == "number" and not out[stop.questId] then
                local behind = out[stop.afterTurnin] or out[stop.afterAccept]
                for _, need in ipairs(stop.needs or {}) do behind = behind or out[need.id] end
                if behind then
                    out[stop.questId] = true
                    changed = true
                end
            end
        end
    end
    return out
end

-- nil when there is no plan, the level cannot be read, or the player is at the maximum.
function ns.GuideEndLevel()
    local steps = ns.lastPlan and ns.lastPlan.steps
    local now, max = ns.PlayerLevel(), maxLevel()
    local xp, size = read(UnitXP, "player"), read(UnitXPMax, "player")
    if type(steps) ~= "table" or not now or not xp or not size or size <= 0 or now >= max then return nil end
    local result = { quests = 0, kills = 0, unknown = 0 }
    local level = now
    local function show()
        -- Rounded down. 27.96 is not level 28 yet.
        return level >= max and max or level + math.floor(math.min(xp / size, 0.99) * 10) / 10
    end
    local function add(amount)
        xp = xp + amount
        while level < max and xp >= size do
            xp = xp - size
            level = level + 1
            size = LEVEL_XP[level] or size
        end
    end
    result.from = show()
    local skipped = skippedQuests(steps)
    local paid = {}
    for _, stop in ipairs(steps) do
        local questId = stop.questId
        if type(questId) ~= "number" or skipped[questId] then
            -- Utility stops, custom steps, and what the player left out.
        elseif stop.kind == "accept" then
            local need = ns.QuestRequiredLevel(questId)
            if not result.gate and type(need) == "number" and need > level then
                result.gate, result.gateAt = need, show()
            end
        elseif stop.kind == "objective" then
            local mob = mobLevel(stop)
            if mob then
                local gain = killsLeft(stop) * killReward(mob, level)
                result.kills = result.kills + gain
                add(gain)
            end
        elseif stop.kind == "turnin" and not paid[questId] then
            paid[questId] = true
            local gain = questReward(questId, level, now)
            if gain then
                result.quests = result.quests + gain
                add(gain)
            else
                result.unknown = result.unknown + 1
            end
        end
    end
    result.level = show()
    result.max = level >= max
    return result
end
