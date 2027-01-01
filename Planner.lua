local _, ns = ...

function ns.StepKey(stop)
    if type(stop) == "table" and type(stop.stepKey) == "string" then return stop.stepKey end
    local key
    if type(stop) == "table" and stop.kind == "visit" and type(stop.visitKey) == "string" then
        key = "visit\031" .. stop.visitKey
    elseif type(stop) == "table" and stop.kind == "level" and type(stop.requiredLevel) == "number" then
        key = "level\031" .. tostring(stop.requiredLevel)
    else
    local text = type(stop.text) == "string" and stop.text or ""
    text = text:lower()
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*%(%s*%d+%s*/%s*%d+%s*%)%s*$", "")
    text = text:gsub("%s+%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("^%s*%d+%s*/%s*%d+%s+", "")
    text = text:gsub("%s+", " ")
    text = text:match("^%s*(.-)%s*$") or ""
    key = tostring(stop.questId or 0) .. "\031" .. tostring(stop.kind or "") .. "\031" .. text
    end
    if type(stop) == "table" then stop.stepKey = key end
    return key
end

-- Calls `fn` with every step that has to be done first because its quest unlocks
-- this accept. A quest without a turn-in on the list is ready once its objectives are.
local function eachUnlock(stop, accept, turnin, objectives, fn)
    for _, need in ipairs(stop.needs or {}) do
        local step = turnin[need.id]
        if need.active then step = accept[need.id] end
        if step then
            fn(step)
        elseif not need.active then
            for _, obj in ipairs(objectives[need.id] or {}) do fn(obj) end
        end
    end
end

-- Quests the character cannot accept yet stay behind the end visit.
-- The level-cap slider is separate: those objectives can already be accepted.
local function cannotAcceptYet(stops)
    local locked = {}
    local inLog = ns.planLogIds
    if type(inLog) ~= "table" then inLog = {} end
    for _, stop in ipairs(stops) do
        if type(stop) == "table" then
            if stop.kind == "level" then
                for _, id in ipairs(ns.LevelGateQuests(stop)) do
                    locked[id] = true
                end
            elseif type(stop.questId) == "number" and inLog[stop.questId] == nil
                and ns.QuestLevelLocked and ns.QuestLevelLocked(stop.questId) then
                locked[stop.questId] = true
            end
        end
    end
    local changed = true
    while changed do
        changed = false
        for _, stop in ipairs(stops) do
            if type(stop) == "table" and type(stop.questId) == "number" and not locked[stop.questId] then
                local previous = stop.afterTurnin or stop.afterAccept
                local waits = type(previous) == "number" and locked[previous]
                for _, need in ipairs(stop.needs or {}) do waits = waits or locked[need.id] end
                if waits then
                    locked[stop.questId] = true
                    changed = true
                end
            end
        end
    end
    return locked
end

local function staysBehindEnd(stop, locked)
    if type(stop) ~= "table" then return false end
    if stop.kind == "level" then return true end
    return type(stop.questId) == "number" and locked[stop.questId] == true
end

-- The chosen visit stays last among quests the character can already take.
-- Reach-level steps and quests that still need a higher level stay behind it.
function ns.PlaceGuideEnd(stops, key)
    if type(stops) ~= "table" or type(key) ~= "string" or key == "" then return end
    local found
    for index, stop in ipairs(stops) do
        if type(stop) == "table" and stop.visitKey == key and not stop.skipped then
            stop.guideEnd = true
            found = index
            break
        end
    end
    if not found then return end
    local ending = table.remove(stops, found)
    ending.parked = nil
    ending.aside = nil
    local locked = cannotAcceptYet(stops)
    local before, after = {}, {}
    for _, stop in ipairs(stops) do
        if staysBehindEnd(stop, locked) then
            after[#after + 1] = stop
        else
            before[#before + 1] = stop
        end
    end
    for index = #stops, 1, -1 do stops[index] = nil end
    local count = 0
    for _, stop in ipairs(before) do
        count = count + 1
        stops[count] = stop
    end
    count = count + 1
    stops[count] = ending
    for _, stop in ipairs(after) do
        count = count + 1
        stops[count] = stop
    end
end

function ns.PromoteStep(steps, key)
    if type(steps) ~= "table" or type(key) ~= "string" then return end
    for index, stop in ipairs(steps) do
        if ns.StepKey(stop) == key then
            stop.skipped = nil
            if stop.parked or stop.aside then return end
            if index ~= 1 then
                table.remove(steps, index)
                table.insert(steps, 1, stop)
            end
            return
        end
    end
end

-- A skipped or on-the-side step holds everything that cannot be done before it.
-- Another objective of the same quest does not. One held objective is enough
-- to hold that quest's turn-in, and the turn-in holds every later chain quest.
function ns.SplitHeld(stops)
    local free, parked, aside = {}, {}, {}
    if type(stops) ~= "table" then return free, parked, aside end
    local db = ns.CharDB and ns.CharDB() or nil
    local skippedDb = type(db) == "table" and db.skipped or nil
    local asideDb = type(db) == "table" and db.aside or nil
    local objectives, turnin, accept, level = {}, {}, {}, {}
    for _, stop in ipairs(stops) do
        if type(stop) == "table" then
            local key = ns.StepKey(stop)
            local isSkipped = type(skippedDb) == "table" and skippedDb[key] and true or false
            local isAside = stop.kind == "objective" and type(asideDb) == "table" and asideDb[key] and true or false
            stop.skipped = isSkipped or nil
            stop.aside = isAside or nil
            stop.parked = nil
            local questId = stop.questId
            if stop.kind == "objective" then
                local list = objectives[questId]
                if not list then
                    list = {}
                    objectives[questId] = list
                end
                list[#list + 1] = stop
            elseif stop.kind == "accept" then
                accept[questId] = stop
            elseif stop.kind == "turnin" then
                turnin[questId] = stop
            elseif stop.kind == "level" then
                ns.RememberLevelGate(level, stop)
            end
        end
    end
    -- Over-cap objectives wait behind the route. Accepting the quest stays open.
    -- If every remaining objective is over the cap, they stay in the route.
    local readyObjective = false
    for _, stop in ipairs(stops) do
        if type(stop) == "table" and stop.kind == "objective" and not stop.skipped and not stop.aside
            and not (ns.ObjectiveOverCap and ns.ObjectiveOverCap(stop)) then
            readyObjective = true
            break
        end
    end
    local held = {}
    if readyObjective then
        for _, stop in ipairs(stops) do
            if type(stop) == "table" and stop.kind == "objective" and not stop.skipped and not stop.aside
                and ns.ObjectiveOverCap and ns.ObjectiveOverCap(stop) then
                held[stop] = true
            end
        end
    end
    for _, stop in ipairs(stops) do
        if type(stop) == "table" and (stop.skipped or stop.aside) then held[stop] = true end
    end
    local function requires(stop)
        local list = {}
        if stop.kind == "turnin" then
            for _, obj in ipairs(objectives[stop.questId] or {}) do list[#list + 1] = obj end
        end
        if stop.kind == "accept" then
            local gate = level[stop.questId]
            if gate then list[#list + 1] = gate end
        end
        if stop.afterAccept then
            local earlier = accept[stop.afterAccept]
            if earlier then list[#list + 1] = earlier end
        end
        if stop.afterTurnin then
            local prev = turnin[stop.afterTurnin]
            if prev then
                list[#list + 1] = prev
            else
                for _, obj in ipairs(objectives[stop.afterTurnin] or {}) do list[#list + 1] = obj end
            end
        end
        eachUnlock(stop, accept, turnin, objectives, function(earlier) list[#list + 1] = earlier end)
        return list
    end
    local changed = true
    while changed do
        changed = false
        for _, stop in ipairs(stops) do
            if type(stop) == "table" and not held[stop] then
                for _, earlier in ipairs(requires(stop)) do
                    if held[earlier] then
                        held[stop] = true
                        changed = true
                        break
                    end
                end
            end
        end
    end
    for _, stop in ipairs(stops) do
        if type(stop) ~= "table" then
        elseif stop.aside then
            aside[#aside + 1] = stop
        elseif held[stop] then
            stop.parked = true
            parked[#parked + 1] = stop
        else
            free[#free + 1] = stop
        end
    end
    return free, parked, aside
end

-- A utility stop the route may put off until later quests lead there. Stops the
-- player pinned, and custom steps, stay where they are.
function ns.CanWait(stop)
    if type(stop) ~= "table" or stop.kind ~= "visit" or type(stop.visitKey) ~= "string" then return false end
    if stop.customId or stop.guideEnd or stop.skipped or stop.aside or stop.dungeonRun then return false end
    if stop.visitKey:sub(1, 4) == "run:" then return false end
    return not (type(ns.GuideStart) == "function" and ns.GuideStart() == ns.StepKey(stop))
end

function ns.FlightVisit(stop)
    return type(stop) == "table" and type(stop.visitKey) == "string" and stop.visitKey:sub(1, 7) == "flight:"
end

-- Puts every waiting visit next to its later quest step. Once that step is open or
-- gone, or nothing else is left to do now, the visit is part of the route again.
function ns.PlaceLaterVisits(steps)
    local waiting, result, work = {}, {}, false
    for _, stop in ipairs(steps) do
        if stop.later and ns.CanWait(stop) then
            waiting[#waiting + 1] = stop
        else
            result[#result + 1] = stop
            if stop.kind ~= "visit" and stop.kind ~= "level" and not stop.parked and not stop.aside
                and not stop.skipped then
                work = true
            end
        end
    end
    if #waiting == 0 then return steps end
    local back = {}
    for _, visit in ipairs(waiting) do
        local at
        for index, stop in ipairs(result) do
            if work and stop.parked and ns.StepKey(stop) == visit.later.key then
                at = visit.later.after and index + 1 or index
                break
            end
        end
        if at then
            visit.parked = true
            table.insert(result, at, visit)
        else
            visit.parked = nil
            visit.later = nil
            back[#back + 1] = visit
        end
    end
    if #back == 0 then return result end
    -- Behind the last open step, in front of everything that waits.
    local last = 0
    for index, stop in ipairs(result) do
        if not stop.parked and not stop.aside and not stop.skipped and not stop.guideEnd then last = index end
    end
    for index, visit in ipairs(back) do table.insert(result, last + index, visit) end
    return result
end

-- Keep the active order. Parked steps move behind it, still in quest order.
-- On-the-side objectives stay on the plan so their progress can update, but
-- they are not part of the route.
function ns.LevelGateQuests(stop)
    local ids = {}
    if type(stop) ~= "table" then return ids end
    if type(stop.questIds) == "table" then
        for _, id in ipairs(stop.questIds) do
            if type(id) == "number" and id > 0 then ids[#ids + 1] = id end
        end
    end
    if #ids == 0 and type(stop.questId) == "number" and stop.questId > 0 then
        ids[1] = stop.questId
    end
    return ids
end

function ns.RememberLevelGate(level, stop)
    if type(level) ~= "table" or type(stop) ~= "table" then return end
    for _, id in ipairs(ns.LevelGateQuests(stop)) do
        level[id] = stop
    end
end

-- One Reach level step covers every quest that needs that level.
function ns.MergeLevelGates(stops)
    if type(stops) ~= "table" then return stops end
    local byLevel = {}
    for _, stop in ipairs(stops) do
        if type(stop) == "table" and stop.kind == "level" and type(stop.requiredLevel) == "number" then
            local gate = byLevel[stop.requiredLevel]
            if not gate then
                gate = stop
                if type(gate.questIds) ~= "table" then gate.questIds = {} end
                if type(gate.questNames) ~= "table" then gate.questNames = {} end
                byLevel[stop.requiredLevel] = gate
            end
            local function remember(id, name)
                if type(id) ~= "number" or id <= 0 then return end
                for _, existing in ipairs(gate.questIds) do
                    if existing == id then return end
                end
                gate.questIds[#gate.questIds + 1] = id
                if type(name) == "string" and name ~= "" then
                    gate.questNames[#gate.questNames + 1] = name
                end
            end
            remember(stop.questId, stop.questName)
            if type(stop.questIds) == "table" then
                for index, id in ipairs(stop.questIds) do
                    remember(id, stop.questNames and stop.questNames[index])
                end
            end
        end
    end
    local result, seenLevel = {}, {}
    for _, stop in ipairs(stops) do
        if type(stop) == "table" and stop.kind == "level" and type(stop.requiredLevel) == "number" then
            if not seenLevel[stop.requiredLevel] then
                seenLevel[stop.requiredLevel] = true
                local gate = byLevel[stop.requiredLevel]
                if #gate.questIds > 1 then
                    gate.questId = nil
                    gate.questName = nil
                    gate.afterTurnin = nil
                    gate.afterAccept = nil
                    gate.followup = nil
                    gate.planned = nil
                end
                gate.stepKey = nil
                result[#result + 1] = gate
            end
        else
            result[#result + 1] = stop
        end
    end
    return result
end

function ns.ApplySkips(ordered)
    if type(ordered) ~= "table" then return ordered end
    local free, parked, aside = ns.SplitHeld(ordered)
    local result = {}
    for _, stop in ipairs(free) do
        stop.parked = nil
        stop.aside = nil
        result[#result + 1] = stop
    end
    if #parked > 0 and ns.OrderStops then
        local tail = ns.OrderStops(parked, nil, {}, nil, nil, true)
        if type(tail) == "table" then
            for _, stop in ipairs(tail) do
                stop.parked = true
                stop.aside = nil
                result[#result + 1] = stop
            end
        end
    end
    for _, stop in ipairs(aside) do
        stop.aside = true
        stop.parked = nil
        result[#result + 1] = stop
    end
    result = ns.ParkLevelGates(result)
    result = ns.FitQuestLog(result)
    if type(ns.GuideEnd) == "function" then
        ns.PlaceGuideEnd(result, ns.GuideEnd())
    end
    result = ns.PlaceLaterVisits(result)
    if ns.PlaceDungeonRuns then
        result = ns.PlaceDungeonRuns(result)
    end
    return result
end

local function runVisit(stop)
    return type(stop) == "table" and type(stop.visitKey) == "string" and stop.visitKey:sub(1, 4) == "run:"
end

function ns.HasUnmarkedSkip(steps)
    local skipped = ns.CharDB and ns.CharDB().skipped or nil
    if type(skipped) ~= "table" then return false end
    for _, stop in ipairs(steps or {}) do
        if runVisit(stop) and not stop.skipped and skipped[ns.StepKey(stop)] then return true end
    end
    return false
end

local function readyStep(stop)
    return type(stop) == "table" and not stop.skipped and not stop.parked and not stop.aside
end

-- A step belongs inside a dungeon when its point is in that dungeon, or when a
-- dungeon quest step has no usable outdoor point.
function ns.StepDungeon(stop)
    if type(stop) ~= "table" or stop.kind == "visit" or stop.kind == "level" then return nil end
    if type(ns.DungeonKey) == "function" then
        local areaKey = ns.DungeonKey(stop.areaId)
        if areaKey then return areaKey end
    end
    if type(stop.questId) ~= "number" or type(ns.QuestNumber) ~= "function" then return nil end
    local zoneKey = type(ns.DungeonKey) == "function" and ns.DungeonKey(ns.QuestNumber(stop.questId, "zoneOrSort")) or nil
    if not zoneKey then return nil end
    if ns.HasMapPoint and ns.HasMapPoint(stop) then return nil end
    return zoneKey
end

function ns.PlanHasDungeonRun(plan)
    for _, stop in ipairs(plan and plan.steps or {}) do
        if runVisit(stop) or (readyStep(stop) and ns.StepDungeon(stop)) then return true end
    end
    return false
end

function ns.PlayerDungeon()
    if type(ns.PlayerLocation) ~= "function" or type(ns.DungeonKey) ~= "function" then return nil end
    local location = ns.PlayerLocation()
    if type(location) ~= "table" then return nil end
    return ns.DungeonKey(location.areaId)
end

local function dungeonRunStop(dungeonId, player)
    local name = type(ns.DungeonName) == "function" and ns.DungeonName(dungeonId) or nil
    if type(name) ~= "string" or name == "" then name = "dungeon" end
    local door = type(ns.DungeonDoor) == "function" and ns.DungeonDoor(dungeonId, player) or nil
    return {
        kind = "visit",
        visitKey = "run:" .. tostring(dungeonId),
        questName = "Dungeon",
        text = "Go to " .. name,
        areaId = door and door.areaId or 0,
        x = door and door.x,
        y = door and door.y,
        dungeon = true,
        dungeonRun = dungeonId,
        icon = "event",
    }
end

-- Which steps have to be done before a given one. A quest that is not in the
-- list does not hold anything up.
function ns.StepWaits(pool)
    local objectives, turnin, accept, level = {}, {}, {}, {}
    for _, stop in ipairs(pool) do
        local questId = stop.questId
        if stop.kind == "objective" then
            local list = objectives[questId]
            if not list then
                list = {}
                objectives[questId] = list
            end
            list[#list + 1] = stop
        elseif stop.kind == "accept" then
            accept[questId] = stop
        elseif stop.kind == "turnin" then
            turnin[questId] = stop
        elseif stop.kind == "level" then
            ns.RememberLevelGate(level, stop)
        end
    end

    return function(stop)
        local list = {}
        if stop.kind == "turnin" then
            for _, obj in ipairs(objectives[stop.questId] or {}) do list[#list + 1] = obj end
        end
        if stop.kind == "accept" then
            local gate = level[stop.questId]
            if gate then list[#list + 1] = gate end
        end
        if stop.afterAccept then
            local earlier = accept[stop.afterAccept]
            if earlier then list[#list + 1] = earlier end
        end
        if stop.afterTurnin then
            local prev = turnin[stop.afterTurnin]
            if prev then
                list[#list + 1] = prev
            else
                for _, obj in ipairs(objectives[stop.afterTurnin] or {}) do list[#list + 1] = obj end
            end
        end
        eachUnlock(stop, accept, turnin, objectives, function(earlier) list[#list + 1] = earlier end)
        if stop.kind == "objective" or stop.kind == "turnin" then
            local earlier = accept[stop.questId]
            if earlier then list[#list + 1] = earlier end
        end
        return list
    end
end

-- Finds the step the guide can start at for a quest or a stop. The second value says
-- why there is none. The third says whether the guide starts there already.
function ns.StartReader(steps)
    steps = steps or {}
    local waits = ns.StepWaits(steps)
    local pin = type(ns.GuideStart) == "function" and ns.GuideStart() or nil
    local byQuest, byVisit, pinned = {}, {}, nil
    for _, stop in ipairs(steps) do
        if type(pin) == "string" and ns.StepKey(stop) == pin then pinned = stop end
        if stop.kind == "visit" then
            if type(stop.visitKey) == "string" then byVisit[stop.visitKey] = byVisit[stop.visitKey] or stop end
        elseif stop.kind ~= "level" and type(stop.questId) == "number" then
            local list = byQuest[stop.questId] or {}
            byQuest[stop.questId] = list
            list[#list + 1] = stop
        end
    end

    local function pick(questId)
        local list = byQuest[questId]
        if not list then return nil end
        local skipped, reason
        for _, stop in ipairs(list) do
            local earlier = waits(stop)[1]
            if stop.aside then
                reason = reason or "This quest is on the side."
            elseif earlier and earlier.questId ~= questId then
                reason = reason or (earlier.kind == "level" and "Reach level " .. (earlier.requiredLevel or "?") .. " first."
                    or "Do this first: " .. (earlier.questName or "an earlier quest"))
            elseif not earlier and stop.skipped then
                skipped = skipped or stop
            elseif not earlier and not stop.parked then
                return stop
            elseif not earlier and ns.ObjectiveOverCap and ns.ObjectiveOverCap(stop) then
                reason = reason or "This quest is above the level cap in the options, so it waits for now."
            end
        end
        return skipped, reason
    end

    -- `ids` is the chain. Its turn-in of the quest before can still be the next step.
    local function quest(questId, ids)
        local stop, reason = pick(questId)
        if not stop then
            for _, id in ipairs(ids or {}) do
                if id == questId then break end
                local why
                stop, why = pick(id)
                reason = reason or why
                if stop then break end
            end
        end
        local active = pinned ~= nil and (pinned == stop or pinned.questId == questId)
        return stop, not stop and (reason or "This quest has no step in the guide that can be done right now.") or nil, active
    end
    local function visit(key)
        local stop = byVisit[key]
        return stop, not stop and "This stop is not in the guide right now." or nil, stop ~= nil and stop == pinned
    end
    return quest, visit
end

-- Outdoor accepts of a dungeon quest come before the one run. Inside order is
-- only the list under that entrance. A later run starts only when an outdoor
-- turn-in unlocks a new inside step.
function ns.PlaceDungeonRuns(steps)
    if type(steps) ~= "table" then return steps end
    local pool, skippedRun, earlierRuns = {}, {}, {}
    for _, stop in ipairs(steps) do
        if type(stop) == "table" then
            if runVisit(stop) then
                if stop.skipped then
                    skippedRun[stop.dungeonRun] = true
                    pool[#pool + 1] = stop
                else
                    -- The same run keeps its step, and with it the measured travel time.
                    local runs = earlierRuns[stop.dungeonRun] or {}
                    earlierRuns[stop.dungeonRun] = runs
                    runs[#runs + 1] = stop
                end
            else
                stop.dungeonInside = nil
                pool[#pool + 1] = stop
            end
        end
    end

    local predecessors = ns.StepWaits(pool)

    local function unlocked(stop, placed, block)
        for _, earlier in ipairs(predecessors(stop)) do
            if not placed[earlier] and not block[earlier] then return false end
        end
        return true
    end

    local questDungeon = {}
    for _, stop in ipairs(pool) do
        local dungeonId = readyStep(stop) and ns.StepDungeon(stop) or nil
        if dungeonId and type(stop.questId) == "number" then
            questDungeon[stop.questId] = dungeonId
        end
    end

    local endAt = #pool + 1
    for index, stop in ipairs(pool) do
        if stop.guideEnd then endAt = index break end
    end

    local function dependsOnDungeon(stop, dungeonId, seen)
        if type(stop) ~= "table" then return false end
        seen = seen or {}
        if seen[stop] then return false end
        seen[stop] = true
        if ns.StepDungeon(stop) == dungeonId then return true end
        for _, earlier in ipairs(predecessors(stop)) do
            if dependsOnDungeon(earlier, dungeonId, seen) then return true end
        end
        return false
    end

    local function waitingAccept(dungeonId, placed)
        for index, stop in ipairs(pool) do
            if index < endAt and not placed[stop] and readyStep(stop) and stop.kind == "accept"
                and questDungeon[stop.questId] == dungeonId and ns.StepDungeon(stop) ~= dungeonId
                and not dependsOnDungeon(stop, dungeonId) then
                return true
            end
        end
        return false
    end

    local player = type(ns.PlayerLocation) == "function" and ns.PlayerLocation() or nil
    local insideNow = ns.PlayerDungeon()
    local taken, placed = {}, {}
    local heldInside, heldTurnin = {}, {}
    local result = {}
    local function emit(stop)
        if not stop or taken[stop] then return end
        taken[stop] = true
        placed[stop] = true
        result[#result + 1] = stop
    end

    local function flush(dungeonId)
        if waitingAccept(dungeonId, placed) then return false end
        local block, blockSet = {}, {}
        local added = true
        while added do
            added = false
            for _, cand in ipairs(pool) do
                if not taken[cand] and not blockSet[cand] and readyStep(cand)
                    and ns.StepDungeon(cand) == dungeonId and unlocked(cand, placed, blockSet) then
                    block[#block + 1] = cand
                    blockSet[cand] = true
                    added = true
                end
            end
        end
        if #block == 0 then return false end
        if insideNow ~= dungeonId and not skippedRun[dungeonId] then
            local runs = earlierRuns[dungeonId]
            local run = runs and table.remove(runs, 1) or dungeonRunStop(dungeonId, player)
            run.parked = nil
            emit(run)
        end
        for _, cand in ipairs(block) do
            cand.dungeonInside = dungeonId
            if not (ns.HasMapPoint and ns.HasMapPoint(cand)) then
                cand.areaId = dungeonId
            end
            emit(cand)
        end
        heldInside[dungeonId] = nil
        local turnins = heldTurnin[dungeonId]
        heldTurnin[dungeonId] = nil
        if type(turnins) == "table" then
            for _, stop in ipairs(turnins) do
                if unlocked(stop, placed, {}) then emit(stop) end
            end
        end
        return true
    end

    local function flushReady()
        local flushed = true
        while flushed do
            flushed = false
            for dungeonId, held in pairs(heldInside) do
                if held and flush(dungeonId) then flushed = true end
            end
        end
    end

    for _, stop in ipairs(pool) do
        if not taken[stop] then
            local dungeonId = readyStep(stop) and ns.StepDungeon(stop) or nil
            if dungeonId then
                heldInside[dungeonId] = true
                flushReady()
            elseif readyStep(stop) and stop.kind == "turnin" and questDungeon[stop.questId]
                and heldInside[questDungeon[stop.questId]] then
                local dungeonId = questDungeon[stop.questId]
                local list = heldTurnin[dungeonId]
                if not list then
                    list = {}
                    heldTurnin[dungeonId] = list
                end
                list[#list + 1] = stop
            else
                emit(stop)
                flushReady()
            end
        end
    end
    for dungeonId in pairs(heldInside) do flush(dungeonId) end
    for _, list in pairs(heldTurnin) do
        for _, stop in ipairs(list) do emit(stop) end
    end
    for _, stop in ipairs(pool) do emit(stop) end
    return result
end

-- Level-gated quests stay behind the yellow route while other work remains.
-- When nothing else is left, the Reach level step becomes current.
function ns.ParkLevelGates(steps)
    if type(steps) ~= "table" then return steps end
    local gated = {}
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and stop.kind == "level" then
            for _, questId in ipairs(ns.LevelGateQuests(stop)) do
                gated[questId] = math.max(gated[questId] or 0, stop.requiredLevel or 0)
            end
        end
    end
    if not next(gated) then return steps end
    -- A quest that a gated one unlocks waits behind the same level.
    local changed = true
    while changed do
        changed = false
        for _, stop in ipairs(steps) do
            for _, need in ipairs(type(stop) == "table" and stop.needs or {}) do
                if gated[need.id] and (gated[stop.questId] or -1) < gated[need.id] then
                    gated[stop.questId] = gated[need.id]
                    changed = true
                end
            end
        end
    end
    local hasOpenWork = false
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and not stop.parked and not stop.aside and not stop.skipped
            and stop.kind ~= "level" and not gated[stop.questId] then
            hasOpenWork = true
            break
        end
    end
    if not hasOpenWork then return steps end
    local head, gates, tail = {}, {}, {}
    for _, stop in ipairs(steps) do
        if type(stop) ~= "table" then
        elseif stop.aside or stop.skipped or (stop.parked and stop.kind ~= "level" and not gated[stop.questId]) then
            tail[#tail + 1] = stop
        elseif stop.kind == "level" or gated[stop.questId] then
            stop.parked = true
            stop.aside = nil
            gates[#gates + 1] = stop
        else
            head[#head + 1] = stop
        end
    end
    -- The lower level comes up first, together with the quests it opens.
    local place = {}
    for index, stop in ipairs(gates) do place[stop] = index end
    local function levelOf(stop)
        return stop.kind == "level" and stop.requiredLevel or gated[stop.questId] or 0
    end
    table.sort(gates, function(a, b)
        local left, right = levelOf(a), levelOf(b)
        if left ~= right then return left < right end
        return place[a] < place[b]
    end)
    for _, stop in ipairs(gates) do head[#head + 1] = stop end
    for _, stop in ipairs(tail) do head[#head + 1] = stop end
    return head
end

-- An accept enters the Blizzard log. A turn-in leaves it. Travel order stays,
-- except an accept moves back until a turn-in has made room. A quest that can
-- never fit is left out of the route. Skipped and side steps stay behind the
-- yellow route; an accept that needs one of them waits there too.
function ns.FitQuestLog(steps, occupied, inLog)
    if type(steps) ~= "table" then return steps end
    if occupied == nil then occupied = ns.planLogCount or 0 end
    if inLog == nil then inLog = ns.planLogIds end
    if type(inLog) ~= "table" then inLog = {} end
    local limit = ns.QUEST_LOG_LIMIT or 40
    local objectives, turnin, accept, level = {}, {}, {}, {}
    for _, stop in ipairs(steps) do
        if type(stop) == "table" then
            local id = stop.questId
            if stop.kind == "objective" then
                local list = objectives[id]
                if not list then
                    list = {}
                    objectives[id] = list
                end
                list[#list + 1] = stop
            elseif stop.kind == "accept" then
                accept[id] = stop
            elseif stop.kind == "turnin" then
                turnin[id] = stop
            elseif stop.kind == "level" then
                ns.RememberLevelGate(level, stop)
            end
        end
    end
    local taken, accepted, released = {}, {}, {}
    local result = {}
    local function ready(stop)
        if stop.kind == "turnin" then
            for _, obj in ipairs(objectives[stop.questId] or {}) do
                if not taken[obj] then return false end
            end
        end
        if stop.afterAccept then
            local prior = accept[stop.afterAccept]
            if prior and prior ~= stop and not taken[prior] then return false end
        end
        if stop.afterTurnin then
            local prior = turnin[stop.afterTurnin]
            if prior and prior ~= stop and not taken[prior] then return false end
            if not prior then
                for _, obj in ipairs(objectives[stop.afterTurnin] or {}) do
                    if not taken[obj] then return false end
                end
            end
        end
        if stop.kind == "accept" then
            local gate = level[stop.questId]
            if gate and gate ~= stop and not taken[gate] then return false end
        end
        local open = false
        eachUnlock(stop, accept, turnin, objectives, function(earlier)
            if not taken[earlier] then open = true end
        end)
        if open then return false end
        if stop.kind == "accept" and not inLog[stop.questId] and not accepted[stop.questId] then
            if occupied >= limit then return false end
        end
        return true
    end
    local function active(stop)
        return not stop.parked and not stop.aside
    end
    local guard = 0
    local pending = #steps
    local behind = false
    while pending > 0 and guard <= #steps * #steps do
        guard = guard + 1
        local picked
        for _, stop in ipairs(steps) do
            if type(stop) == "table" and not taken[stop] and active(stop) and ready(stop) then
                picked = stop
                break
            end
        end
        if not picked then
            for _, stop in ipairs(steps) do
                if type(stop) == "table" and not taken[stop] and not active(stop) and ready(stop) then
                    picked = stop
                    break
                end
            end
        end
        if not picked then break end
        taken[picked] = true
        pending = pending - 1
        result[#result + 1] = picked
        local id = picked.questId
        if picked.kind == "accept" and not inLog[id] and not accepted[id] then
            accepted[id] = true
            occupied = occupied + 1
        elseif picked.kind == "turnin" and not released[id] and (inLog[id] or accepted[id]) then
            released[id] = true
            occupied = occupied - 1
            if occupied < 0 then occupied = 0 end
        end
        if picked.parked or picked.aside then
            behind = true
        elseif behind then
            picked.parked = true
        end
    end
    local held = {}
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and not taken[stop] and type(stop.questId) == "number" then
            held[stop.questId] = true
        end
    end
    local count = 0
    for _ in pairs(held) do count = count + 1 end
    ns.questLogHeld = count
    return result
end

function ns.NoteQuestLog(plan)
    if type(plan) ~= "table" then return end
    local text = plan.warning
    if type(text) == "string" then
        text = text:gsub("%s*Quest log: %d+ quests? stays? out of the route until you turn some in%.", "")
        if text == "" then text = nil end
    else
        text = nil
    end
    local held = ns.questLogHeld or 0
    local note
    if held > 0 then
        local noun = held == 1 and "quest stays" or "quests stay"
        note = string.format("Quest log: %d %s out of the route until you turn some in.", held, noun)
    end
    if note and text then
        plan.warning = text .. " " .. note
    else
        plan.warning = note or text
    end
end

function ns.OpenIndex(steps)
    if type(steps) ~= "table" then return nil end
    for index, stop in ipairs(steps) do
        if type(stop) == "table" and not stop.skipped and not stop.parked and not stop.aside then
            return index
        end
    end
    return nil
end

-- The guide lists every remaining step. Routing still sends only the next few.
function ns.VisibleStepIndexes(steps)
    local list = steps or {}
    local rows = {}
    for index = 1, #list do
        rows[#rows + 1] = index
    end
    return rows
end

local function fallbackStops(row)
    local name = row.title or ("Quest " .. row.id)
    local dungeon = ns.IsDungeonQuest and ns.IsDungeonQuest(row.id) or false
    local stops = {}
    if not row.complete then
        for _, line in ipairs(row.objectives or {}) do
            if not line.finished and type(line.text) == "string" and line.text ~= "" then
                stops[#stops + 1] = {
                    questId = row.id,
                    questName = name,
                    kind = "objective",
                    text = line.text,
                    areaId = 0,
                    dungeon = dungeon or nil,
                    progressText = line.text,
                    numFulfilled = line.numFulfilled,
                    numRequired = line.numRequired,
                    objectiveDone = false,
                    icon = "event",
                }
            end
        end
    end
    local note = row.secret and "Objective data is unreadable right now" or "no Questie data"
    stops[#stops + 1] = {
        questId = row.id,
        questName = name,
        kind = "turnin",
        text = row.complete and "Ready to turn in" or "Turn in",
        areaId = 0,
        note = note,
        dungeon = dungeon or nil,
        icon = "complete",
    }
    return stops
end

local function countObjectives(stops, into)
    for _, stop in ipairs(stops) do
        if stop.kind == "objective" then
            into[stop.questId] = (into[stop.questId] or 0) + 1
        end
    end
end

-- The turn-in zone is visited before the follow-up's zone when that zone still has work.
local function primaryArea(stops)
    local counts = {}
    for _, stop in ipairs(stops) do
        if stop.kind == "objective" and stop.areaId and stop.areaId ~= 0 then
            counts[stop.areaId] = (counts[stop.areaId] or 0) + 1
        end
    end
    local best, bestCount
    for areaId, count in pairs(counts) do
        if not best or count > bestCount then best, bestCount = areaId, count end
    end
    if best then return best end
    for _, stop in ipairs(stops) do
        if stop.areaId and stop.areaId ~= 0 then return stop.areaId end
    end
    return nil
end

local function attachFollowup(turnin, followStops, nextName, nextId)
    if not turnin then return end
    local areaId = primaryArea(followStops)
    turnin.nextArea = areaId
    turnin.nextName = nextName
    if type(nextId) == "number" and nextId > 0 then
        turnin.acceptId = nextId
        turnin.acceptName = nextName
    end
    if not nextName then return end
    if areaId then
        turnin.note = "Next: " .. nextName .. " in " .. ns.ZoneName(areaId)
    else
        turnin.note = "Next: " .. nextName
    end
end

local EXACT_LIMIT = 8
local IMPROVE_LIMIT = 40
-- Blizzard refuses another quest once the log already holds this many.
ns.QUEST_LOG_LIMIT = 40
local FAR_ZONE = 1000000
local FAR_WORLD = 100000000
local UNREACHABLE = 1000000

local function hasPoint(stop)
    if type(stop) ~= "table" then return false end
    -- Inside a dungeon the entrance is the travel step. Interior points stay off the tour.
    if ns.StepDungeon and ns.StepDungeon(stop) then return false end
    return type(stop.areaId) == "number" and stop.areaId > 0
        and type(stop.x) == "number" and type(stop.y) == "number"
end

ns.HasTourPoint = hasPoint

-- A used spawn can count again after this many seconds.
ns.SPAWN_RESET = 90

local function clock()
    if type(GetTime) == "function" then return GetTime() end
    return 0
end

function ns.SpawnKey(point)
    if type(point) ~= "table" or type(point.areaId) ~= "number" then return nil end
    if type(point.x) ~= "number" or type(point.y) ~= "number" then return nil end
    return string.format("%d:%.1f:%.1f", point.areaId, point.x, point.y)
end

local function coolMap(stop)
    if type(stop) ~= "table" then return nil end
    local key = ns.StepKey(stop)
    ns.spawnCool = ns.spawnCool or {}
    local map = ns.spawnCool[key]
    if type(map) ~= "table" then
        map = {}
        ns.spawnCool[key] = map
    end
    stop.spawnCool = map
    return map
end

function ns.RestoreSpawnCool(stop)
    if type(stop) ~= "table" or stop.kind ~= "objective" then return end
    coolMap(stop)
end

function ns.ClearSpawnCool(stop)
    if type(stop) ~= "table" then return end
    local key = ns.StepKey(stop)
    if type(ns.spawnCool) == "table" then ns.spawnCool[key] = nil end
    stop.spawnCool = nil
end

local function spawnFree(stop, point, now)
    local map = type(stop) == "table" and stop.spawnCool or nil
    -- Most objectives have no cooling spawn. Building the key is the slow part.
    if type(map) ~= "table" or next(map) == nil then return true end
    local key = ns.SpawnKey(point)
    if not key then return true end
    local untilTime = map[key]
    return type(untilTime) ~= "number" or untilTime <= now
end

local function spawnDistance(from, point)
    if type(point) ~= "table" then return 1e15 end
    if type(from) ~= "table" or type(from.x) ~= "number" or type(from.y) ~= "number" then return 0 end
    if type(from.areaId) == "number" and type(point.areaId) == "number" and from.areaId ~= point.areaId then
        return 1e12
    end
    local dx, dy = point.x - from.x, point.y - from.y
    return dx * dx + dy * dy
end

local function copyPoint(point)
    return {
        areaId = point.areaId,
        x = point.x,
        y = point.y,
        name = point.name,
    }
end

-- The route uses spawn points the player can fight. Over-cap leftovers stay
-- available when every remaining objective is already too hard.
-- A spawn list never changes once it is built. The answer holds for one level and cap.
local routeSpawns = setmetatable({}, { __mode = "k" })

function ns.RouteSpawns(stop)
    if type(stop) ~= "table" or type(stop.spawns) ~= "table" then return nil end
    if ns.TalkObjective and ns.TalkObjective(stop) then return stop.spawns end
    local level = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or false
    local levelCap = ns.LevelCap and ns.LevelCap() or 1
    local slot = routeSpawns[stop.spawns]
    if slot and slot.level == level and slot.cap == levelCap and stop.spawns[1] ~= nil then
        return slot.whole and stop.spawns or slot.kept
    end
    local kept = ns.FightableSpawns(stop)
    -- The key is weak, so the list itself must not be held by its own slot.
    local whole = kept == stop.spawns
    routeSpawns[stop.spawns] = { level = level, cap = levelCap, whole = whole, kept = not whole and kept or nil }
    return kept
end

function ns.FightableSpawns(stop)
    if ns.ObjectiveOverCap and ns.ObjectiveOverCap(stop) then return stop.spawns end
    local player = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    local cap = ns.LevelCap and ns.LevelCap() or 1
    local kept = {}
    for _, point in ipairs(stop.spawns) do
        if not ns.SpawnWithinCap or ns.SpawnWithinCap(point, player, cap) then
            kept[#kept + 1] = point
        end
    end
    if kept[1] == nil then return stop.spawns end
    return kept
end

-- The next pin is the nearest spawn that is free. If every spawn is cooling,
-- the one whose timer ends first stays the target.
function ns.NextSpawn(stop, player, now)
    local spawns = ns.RouteSpawns(stop)
    if type(spawns) ~= "table" or spawns[1] == nil then return nil end
    now = now or clock()
    coolMap(stop)
    local best, bestScore, cooling, coolingAt
    for _, point in ipairs(spawns) do
        if spawnFree(stop, point, now) then
            local score = spawnDistance(player, point)
            if not bestScore or score < bestScore then
                best, bestScore = point, score
            end
        else
            local untilTime = stop.spawnCool[ns.SpawnKey(point)]
            if type(untilTime) == "number" and (not coolingAt or untilTime < coolingAt) then
                cooling, coolingAt = point, untilTime
            end
        end
    end
    return best or cooling
end

local function remainingNeed(stop)
    local need = stop and stop.numRequired
    if type(need) ~= "number" or need < 1 then return 1 end
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    local left = need - got
    if left < 1 then return 1 end
    return left
end

-- Hidden steps stay off the guide. They are the spawn visits this objective
-- still needs, used for the pin, the exit, and the walking time.
function ns.HiddenTour(stop, from, now)
    if type(stop) ~= "table" or stop.kind ~= "objective" then return false end
    local spawns = ns.RouteSpawns(stop)
    if type(spawns) ~= "table" or spawns[1] == nil then return false end
    now = now or clock()
    coolMap(stop)
    local need = remainingNeed(stop)
    local hidden, wait = {}, 0
    local cursor = from
    local used = {}
    local guard = 0
    local cooling = next(stop.spawnCool) ~= nil
    local count = #spawns
    while #hidden < need and guard < (need * 3) + #spawns + 4 do
        guard = guard + 1
        local best, bestScore
        -- spawnDistance, written out: this runs for every spawn of every visit.
        local cx = type(cursor) == "table" and cursor.x or nil
        local cy = type(cursor) == "table" and cursor.y or nil
        local placed = type(cx) == "number" and type(cy) == "number"
        local area = placed and type(cursor.areaId) == "number" and cursor.areaId or nil
        for index = 1, count do
            local point = spawns[index]
            if not used[index] and (not cooling or spawnFree(stop, point, now)) then
                local score = 0
                if placed then
                    if area and point.areaId ~= area then
                        score = 1e12
                    else
                        local dx, dy = point.x - cx, point.y - cy
                        score = dx * dx + dy * dy
                    end
                end
                if not bestScore or score < bestScore then
                    best, bestScore = index, score
                end
            end
        end
        if not best then
            local soonest, soonestAt
            for index, point in ipairs(cooling and spawns or {}) do
                local key = ns.SpawnKey(point)
                local untilTime = key and stop.spawnCool[key]
                if type(untilTime) == "number" and untilTime > now then
                    if not soonestAt or untilTime < soonestAt then
                        soonest, soonestAt = index, untilTime
                    end
                end
            end
            if soonest then
                wait = wait + math.max(0, soonestAt - now)
                now = soonestAt
            else
                now = now + ns.SPAWN_RESET
                wait = wait + ns.SPAWN_RESET
            end
            used = {}
        else
            used[best] = true
            local point = copyPoint(spawns[best])
            hidden[#hidden + 1] = point
            cursor = point
        end
    end
    if hidden[1] == nil then return false end
    if not stop.home and type(stop.x) == "number" then
        stop.home = { areaId = stop.areaId, x = stop.x, y = stop.y }
    end
    local first, last = hidden[1], hidden[#hidden]
    local moved = stop.areaId ~= first.areaId or stop.x ~= first.x or stop.y ~= first.y
    stop.areaId, stop.x, stop.y = first.areaId, first.x, first.y
    if type(first.name) == "string" and first.name ~= "" then stop.sourceName = first.name end
    stop.hidden = hidden
    stop.waitSeconds = wait
    stop.exitAreaId, stop.exitX, stop.exitY = last.areaId, last.x, last.y
    stop.internalSeconds = wait
    return moved
end

function ns.LeavePoint(stop)
    if type(stop) ~= "table" then return stop end
    if type(stop.exitX) == "number" and type(stop.exitY) == "number" then
        return {
            areaId = stop.exitAreaId or stop.areaId,
            x = stop.exitX,
            y = stop.exitY,
            continent = stop.continent,
        }
    end
    return stop
end

function ns.PlaceHiddenTours(steps, player)
    if type(steps) ~= "table" then return false end
    local previous = player
    local moved = false
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and not stop.skipped and not stop.parked and not stop.aside then
            if stop.kind == "objective" and not (ns.StepDungeon and ns.StepDungeon(stop)) and ns.HiddenTour(stop, previous) then
                moved = true
            end
            if hasPoint(stop) then previous = ns.LeavePoint(stop) end
        end
    end
    return moved
end

function ns.MeasureHidden(stop, cost)
    if type(stop) ~= "table" or type(cost) ~= "function" then return end
    local sum = type(stop.waitSeconds) == "number" and stop.waitSeconds or 0
    local hidden = stop.hidden
    if type(hidden) == "table" then
        for index = 2, #hidden do
            local leg = cost(hidden[index - 1], hidden[index])
            if type(leg) == "number" and leg >= 0 and leg < UNREACHABLE then
                sum = sum + leg
            end
        end
    end
    stop.internalSeconds = sum
end

function ns.CoolSpawn(stop, point, now)
    if type(stop) ~= "table" then return end
    point = point or stop
    local key = ns.SpawnKey(point)
    if not key then return end
    local map = coolMap(stop)
    map[key] = (now or clock()) + ns.SPAWN_RESET
end

-- After a counter tick, cool the spawn the guide just used and move the pin.
function ns.AdvanceObjectives(plan, player)
    local steps = plan and plan.steps
    if type(steps) ~= "table" then return false end
    local now = clock()
    local moved = false
    for _, stop in ipairs(steps) do
        if type(stop) == "table" and stop.kind == "objective" and type(stop.spawns) == "table" then
            coolMap(stop)
            local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
            local seen = stop.seenFulfilled
            local pin = { areaId = stop.areaId, x = stop.x, y = stop.y }
            if type(seen) == "number" and got > seen then
                ns.CoolSpawn(stop, pin, now)
                ns.HiddenTour(stop, player or pin, now)
                moved = true
            end
            local nxt = ns.NextSpawn(stop, player or pin, now)
            if nxt and (not spawnFree(stop, pin, now) or (type(seen) == "number" and got > seen)) then
                if stop.areaId ~= nxt.areaId or stop.x ~= nxt.x or stop.y ~= nxt.y then
                    stop.areaId, stop.x, stop.y = nxt.areaId, nxt.x, nxt.y
                    if type(nxt.name) == "string" and nxt.name ~= "" then stop.sourceName = nxt.name end
                    moved = true
                end
            end
            stop.seenFulfilled = got
        end
    end
    return moved
end

function ns.SpawnWaitLeft(plan, now)
    local steps = plan and plan.steps
    if type(steps) ~= "table" then return nil end
    now = now or clock()
    local current = type(ns.windowStart) == "number" and steps[ns.windowStart] or steps[1]
    if type(current) ~= "table" or current.kind ~= "objective" or type(current.spawns) ~= "table" then
        return nil
    end
    coolMap(current)
    if spawnFree(current, current, now) then return nil end
    local soonest
    local spawns = ns.RouteSpawns(current) or current.spawns
    for _, point in ipairs(spawns) do
        local key = ns.SpawnKey(point)
        local untilTime = key and current.spawnCool[key]
        if type(untilTime) == "number" and untilTime > now then
            if not soonest or untilTime < soonest then soonest = untilTime end
        end
    end
    if not soonest then return nil end
    return math.max(0.1, soonest - now)
end

-- Flat work on top of travel. Kills, pickups, and talking scale with the
-- remaining count. A mob drop uses the average Questie drop rate, so the
-- expected kills are the remaining items divided by that rate, at the kill
-- time. 8 items at 50% is 16 kills. No rate keeps the flat loot time.
-- Accept and turn-in are short fixed actions.
local WORK_SECONDS = {
    slay = 45,
    loot = 60,
    object = 30,
    chest = 30,
    node_herb = 30,
    node_ore = 30,
    node_fish = 30,
    talk = 10,
    interact = 10,
}

local function remainingUnits(stop)
    local need = stop.numRequired
    if type(need) ~= "number" or need < 1 then return 1 end
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    local left = need - got
    if left < 0 then return 0 end
    return left
end

function ns.WorkSeconds(stop)
    if type(stop) ~= "table" or stop.skipped then return 0 end
    if stop.kind == "accept" or stop.kind == "turnin" or stop.kind == "visit" then return 15 end
    if stop.kind ~= "objective" then return 0 end
    local units = remainingUnits(stop)
    if stop.icon == "loot" and type(ns.AverageDropRate) == "function" then
        local rate = ns.AverageDropRate(stop.itemId)
        if type(rate) == "number" and rate > 0 then
            return WORK_SECONDS.slay * units * (100 / rate)
        end
    end
    local each = WORK_SECONDS[stop.icon]
    if not each then return 0 end
    return each * units
end

function ns.FormatDuration(seconds)
    if type(seconds) ~= "number" or seconds ~= seconds or seconds <= 0 then return "0m" end
    local minutes = math.ceil(seconds / 60)
    local days = math.floor(minutes / 1440)
    minutes = minutes - days * 1440
    local hours = math.floor(minutes / 60)
    minutes = minutes - hours * 60
    if days > 0 then return string.format("%dd %dh %dm", days, hours, minutes) end
    if hours > 0 then return string.format("%dh %dm", hours, minutes) end
    return string.format("%dm", minutes)
end

function ns.TotalSeconds(steps)
    local total = 0
    if type(steps) ~= "table" then return 0 end
    for _, stop in ipairs(steps) do
        if not stop.skipped then
            total = total + ns.WorkSeconds(stop)
            local hidden = stop.internalSeconds
            if type(hidden) == "number" and hidden > 0 then
                total = total + hidden
            end
            local leg = stop.travelSeconds
            if type(leg) == "number" and leg >= 0 and leg < UNREACHABLE then
                total = total + leg
            end
        end
    end
    return total
end

local function countWord(count, one, many)
    if count == 1 then return "1 " .. one end
    return tostring(count) .. " " .. many
end

function ns.GuideFooter(plan)
    local steps = plan and plan.steps or {}
    local inLog, included = 0, 0
    for _, quest in ipairs(plan and plan.quests or {}) do
        if not quest.pending then
            inLog = inLog + 1
            if quest.included then included = included + 1 end
        end
    end
    local logWord = inLog == 1 and "quest" or "quests"
    local verb = included == 1 and "is" or "are"
    local summary = string.format(
        "%s. %d of %d %s in your log %s in the guide.",
        countWord(#steps, "total step", "total steps"),
        included, inLog, logWord, verb
    )
    local timeText = "Total estimated time to complete: …"
    if not ns.tourPending and ns.travelReady then
        timeText = "Total estimated time to complete: " .. ns.FormatDuration(ns.TotalSeconds(steps))
    end
    return summary, timeText
end

-- Same zone uses the straight line. Another zone is only a stand-in until
-- Shortest Path reports a travel time. Coordinates do not cross zone borders.
function ns.CheapTravel(player, fromStop, toStop)
    if not hasPoint(toStop) then return FAR_WORLD end
    local from = fromStop or player
    if type(from) == "table" and type(from.x) == "number" and type(from.y) == "number"
        and type(from.areaId) == "number" and from.areaId == toStop.areaId then
        local dx, dy = toStop.x - from.x, toStop.y - from.y
        return dx * dx + dy * dy
    end
    if type(from) == "table" and type(from.areaId) == "number" and type(ns.ContinentOfArea) == "function" then
        local left = from.continent or ns.ContinentOfArea(from.areaId)
        local right = toStop.continent or ns.ContinentOfArea(toStop.areaId)
        if left and right and left == right then return FAR_ZONE end
    end
    return FAR_WORLD
end

-- Yields once this frame's share is used up. Outside the tour it does nothing.
local TOUR_SLICE = 6

function ns.TourPause()
    if not coroutine.running() then return end
    local started = ns.tourSliceStart
    if type(started) == "number" and debugprofilestop() - started < TOUR_SLICE then return end
    coroutine.yield("pause")
end

-- Open tour. `first` stays at the start when the player pinned a step.
-- options.last stays at the end when a guide end is set, and the search aims at it.
-- Without options.last the search is the same open tour as before.
-- cost(fromIndex, toIndex) uses 0 for the player. ready(index, seen) is precedence.
-- This is the rough order shown until Route.lua has worked out the real one.
function ns.TourOrder(count, cost, ready, first, options)
    if count < 1 then return {} end
    local fixedEnd
    if type(options) == "table" and type(options.last) == "number" then
        local candidate = options.last
        if candidate >= 1 and candidate <= count and candidate % 1 == 0 and count > 1 then
            fixedEnd = candidate
        end
    end
    if first == fixedEnd then first = nil end
    local endLock = fixedEnd and 1 or 0
    -- The search asks for the same legs thousands of times. One call keeps each leg.
    -- `nil` is an answer too, so it is stored as false.
    local askCost, asked = cost, {}
    cost = function(from, to)
        local row = asked[from]
        if not row then
            row = {}
            asked[from] = row
        end
        local value = row[to]
        if value == nil then
            value = askCost(from, to)
            row[to] = value == nil and false or value
            return value
        end
        if value == false then return nil end
        return value
    end
    local function nearest()
        local order, seen = {}, {}
        local from, start = 0, 1
        local limit = count - endLock
        if fixedEnd then seen[fixedEnd] = true end
        if first then
            order[1], seen[first], from, start = first, true, first, 2
        end
        for step = start, limit do
            local best, bestCost
            local function consider(to)
                if seen[to] or not ready(to, seen) then return end
                local value = cost(from, to)
                if value ~= nil and (not best or value < bestCost or (value == bestCost and to < best)) then
                    best, bestCost = to, value
                end
            end
            for to = 1, count do consider(to) end
            if not best then
                for to = 1, count do
                    if not seen[to] then best = to break end
                end
            end
            if not best then break end
            order[step], seen[best], from = best, true, best
        end
        if fixedEnd then order[#order + 1] = fixedEnd end
        return order
    end

    local function legCost(from, to)
        local leg = cost(from, to)
        if leg == nil then return FAR_WORLD end
        return leg
    end

    local function total(order)
        local sum, from = 0, 0
        for _, to in ipairs(order) do
            sum = sum + legCost(from, to)
            from = to
        end
        return sum
    end

    local function legal(order)
        local seen = {}
        for _, index in ipairs(order) do
            if not ready(index, seen) then return false end
            seen[index] = true
        end
        return true
    end

    local function exact(fallback)
        local bits = {}
        for index = 1, count do bits[index] = 2 ^ (index - 1) end
        local memo, scratch = {}, {}
        local function allowed(index, remaining)
            for at = 1, count do scratch[at] = nil end
            for at = 1, count do
                if math.floor(remaining / bits[at]) % 2 == 0 then scratch[at] = true end
            end
            return ready(index, scratch)
        end
        local function solve(from, remaining)
            if remaining == 0 then
                if not fixedEnd then return 0 end
                local leg = cost(from, fixedEnd)
                if leg == nil then return math.huge end
                return leg
            end
            local states = memo[remaining]
            if not states then
                states = {}
                memo[remaining] = states
            end
            if states[from] then return states[from].seconds end
            local best, nextStop = math.huge, nil
            for to = 1, count do
                if to ~= fixedEnd and math.floor(remaining / bits[to]) % 2 >= 1 and allowed(to, remaining) then
                    local leg = cost(from, to)
                    if leg ~= nil then
                        local seconds = leg + solve(to, remaining - bits[to])
                        if seconds < best then best, nextStop = seconds, to end
                    end
                end
            end
            states[from] = { seconds = best, nextStop = nextStop }
            return best
        end
        local remaining = 2 ^ count - 1
        if fixedEnd then remaining = remaining - bits[fixedEnd] end
        local best = solve(0, remaining)
        if best == math.huge or (fallback and total(fallback) <= best) then
            return fallback
        end
        local order, from = {}, 0
        for index = 1, count - endLock do
            local row = memo[remaining] and memo[remaining][from]
            local to = row and row.nextStop
            if not to then return fallback end
            order[index], remaining, from = to, remaining - bits[to], to
        end
        if fixedEnd then order[#order + 1] = fixedEnd end
        return order
    end

    local function improve(order, locked)
        local left, right, saving
        for i = locked + 1, #order - 1 - endLock do
            local before, head = order[i - 1] or 0, order[i]
            local oldEnter = legCost(before, head)
            local forward, backward, broken = 0, 0, false
            for j = i + 1, #order - endLock do
                if broken then break end
                local previous, last, after = order[j - 1], order[j], order[j + 1]
                local reverse = cost(last, previous)
                if reverse == nil then
                    broken = true
                    break
                end
                forward = forward + legCost(previous, last)
                backward = backward + reverse
                local enter = cost(before, last)
                if enter ~= nil then
                    local leave = after and legCost(head, after) or 0
                    local oldLeave = after and legCost(last, after) or 0
                    local saved = (oldEnter + forward + oldLeave) - (enter + backward + leave)
                    if saved > (saving or 0) then
                        local candidate = {}
                        for at = 1, #order do candidate[at] = order[at] end
                        for at = i, j do candidate[at] = order[j - (at - i)] end
                        if legal(candidate) and total(candidate) < total(order) then
                            left, right, saving = i, j, saved
                        end
                    end
                end
            end
        end
        if not left then return nil end
        local improved = {}
        for at = 1, #order do improved[at] = order[at] end
        for at = left, right do improved[at] = order[right - (at - left)] end
        return improved
    end

    local order = nearest()
    if not first and count <= EXACT_LIMIT then
        order = exact(order) or order
    end
    if order and #order <= IMPROVE_LIMIT then
        local locked = first and 1 or 0
        local guard = 0
        while order and guard < 12 do
            guard = guard + 1
            local improved = improve(order, locked)
            if not improved then break end
            order = improved
        end
    end
    return order or {}
end

-- Same farm: shared mobs, or camp points close enough to be one stop.
-- A gap of 3 keeps a nearby but separate camp, such as the tool buckets
-- beside Boulderlode Mine, from joining the mine.
local SHARE_GAP2 = 9

local campIdCache = setmetatable({}, { __mode = "k" })

local function campIds(stop)
    local ids = {}
    if type(stop) ~= "table" or type(stop.spawns) ~= "table" then return ids end
    local cached = campIdCache[stop.spawns]
    if cached then return cached end
    campIdCache[stop.spawns] = ids
    for _, point in ipairs(stop.spawns) do
        if type(point) == "table" and type(point.npcId) == "number" and point.npcId > 0 then
            ids[point.npcId] = true
        end
    end
    return ids
end

local function campPoints(stop)
    if type(stop) ~= "table" then return nil end
    if type(stop.places) == "table" and stop.places[1] ~= nil then return stop.places end
    -- The pin wanders over the spawns. The quest's own point does not, so the
    -- same quests share a camp on every rebuild.
    if hasPoint(stop) then return { stop.home or stop } end
    return nil
end

local function sharesCamp(left, right)
    if type(left) ~= "table" or type(right) ~= "table" then return false end
    if left.kind ~= "objective" or right.kind ~= "objective" then return false end
    local ids = campIds(left)
    for npcId in pairs(campIds(right)) do
        if ids[npcId] then return true end
    end
    local leftPlaces, rightPlaces = campPoints(left), campPoints(right)
    if not leftPlaces or not rightPlaces then return false end
    for _, a in ipairs(leftPlaces) do
        if type(a) == "table" and type(a.areaId) == "number" and type(a.x) == "number" and type(a.y) == "number" then
            for _, b in ipairs(rightPlaces) do
                if type(b) == "table" and a.areaId == b.areaId and type(b.x) == "number" and type(b.y) == "number" then
                    local dx, dy = a.x - b.x, a.y - b.y
                    if dx * dx + dy * dy <= SHARE_GAP2 then return true end
                end
            end
        end
    end
    return false
end

-- A camp that a later quest still needs is one visit. The earlier objective
-- waits for the same unlock, so the route does not farm the spot twice.
local function holdSharedCamps(geo, blockers)
    local count = #geo
    if count < 2 then return end
    local parent = {}
    for index = 1, count do parent[index] = index end
    local function find(index)
        while parent[index] ~= index do
            parent[index] = parent[parent[index]]
            index = parent[index]
        end
        return index
    end
    for left = 1, count do
        if geo[left].kind == "objective" then
            for right = left + 1, count do
                if sharesCamp(geo[left], geo[right]) then
                    local a, b = find(left), find(right)
                    if a ~= b then parent[b] = a end
                end
            end
        end
    end
    local groups = {}
    for index = 1, count do
        if geo[index].kind == "objective" then
            local root = find(index)
            local group = groups[root]
            if not group then
                group = {}
                groups[root] = group
            end
            group[#group + 1] = index
        end
    end
    -- Keep the unlock graph from before the hold. A later quest in the same
    -- chain already waits for this objective's turn-in, and that wait must
    -- stay one-way.
    local original = {}
    for index = 1, count do
        original[index] = {}
        for _, other in ipairs(blockers[index]) do
            original[index][#original[index] + 1] = other
        end
    end
    local function waitsFor(node, target, seen)
        if node == target then return true end
        if seen[node] then return false end
        seen[node] = true
        for _, pred in ipairs(original[node] or {}) do
            if waitsFor(pred, target, seen) then return true end
        end
        return false
    end
    for _, group in pairs(groups) do
        if #group >= 2 then
            local extra, seen = {}, {}
            for _, index in ipairs(group) do
                for _, other in ipairs(original[index]) do
                    if not seen[other] then
                        seen[other] = true
                        extra[#extra + 1] = other
                    end
                end
            end
            for _, index in ipairs(group) do
                local have = {}
                for _, other in ipairs(blockers[index]) do have[other] = true end
                for _, other in ipairs(extra) do
                    if other ~= index and not have[other] and not waitsFor(other, index, {}) then
                        blockers[index][#blockers[index] + 1] = other
                        have[other] = true
                    end
                end
            end
        end
    end
end

ns.HoldSharedCamps = holdSharedCamps

-- A wide farm can finish away from a fixed objective that sits on one of its
-- spawns. Pull that farm onto the fixed point so both happen in one visit.
-- Camp means stay out of this: the southern raptor camp sits several points
-- off Stolen Silver, while a Scytheclaw stands on the silver itself.
local COVER_GAP2 = 9
local COVER_FAR2 = 36

local function farmSpawns(stop)
    if type(stop) ~= "table" then return nil end
    if ns.RouteSpawns then
        local kept = ns.RouteSpawns(stop)
        if type(kept) == "table" and kept[1] ~= nil then return kept end
    end
    if type(stop.spawns) == "table" and stop.spawns[1] ~= nil then return stop.spawns end
    return nil
end

local function spawnGap2(point, stop)
    if type(point) ~= "table" or type(stop) ~= "table" then return nil end
    if point.areaId ~= stop.areaId or type(point.x) ~= "number" or type(point.y) ~= "number" then return nil end
    if type(stop.x) ~= "number" or type(stop.y) ~= "number" then return nil end
    local dx, dy = point.x - stop.x, point.y - stop.y
    return dx * dx + dy * dy
end

local function coversPoint(farm, other)
    local spawns = farmSpawns(farm)
    if not spawns or not hasPoint(other) then return false end
    local near, far = false, false
    for _, point in ipairs(spawns) do
        local gap = spawnGap2(point, other)
        if gap then
            if gap <= COVER_GAP2 then near = true end
            if gap > COVER_FAR2 then far = true end
        end
        if near and far then return true end
    end
    return false
end

local function fixedObjective(stop)
    local spawns = farmSpawns(stop)
    return not spawns or #spawns <= 1
end

local function bundleCoveredFarms(pool, pinKey)
    if type(pool) ~= "table" then return end
    local objectives = {}
    for _, stop in ipairs(pool) do
        if type(stop) == "table" and stop.kind == "objective" and hasPoint(stop)
            and not stop.skipped and not stop.parked and not stop.aside
            and not (ns.StepDungeon and ns.StepDungeon(stop)) then
            objectives[#objectives + 1] = stop
        end
    end
    for _, farm in ipairs(objectives) do
        local pinned = type(pinKey) == "string" and ns.StepKey and ns.StepKey(farm) == pinKey
        local spawns = farmSpawns(farm)
        if not pinned and spawns and #spawns >= 2 then
            local partners = {}
            for _, other in ipairs(objectives) do
                if other ~= farm and fixedObjective(other) and coversPoint(farm, other) then
                    partners[#partners + 1] = other
                end
            end
            local clustered = #partners >= 1
            for left = 1, #partners do
                for right = left + 1, #partners do
                    local gap = spawnGap2(partners[left], partners[right])
                    if not gap or gap > COVER_GAP2 then clustered = false end
                end
            end
            if clustered then
                local anchor = partners[1]
                for index = 2, #partners do
                    local left = farmSpawns(anchor)
                    local right = farmSpawns(partners[index])
                    local leftCount = left and #left or 0
                    local rightCount = right and #right or 0
                    if rightCount < leftCount then anchor = partners[index] end
                end
                farm.areaId = anchor.areaId
                farm.x = anchor.x
                farm.y = anchor.y
                -- One remaining place keeps the search from moving the farm off the partner.
                farm.places = { { areaId = anchor.areaId, x = anchor.x, y = anchor.y } }
            end
        end
    end
end

-- Shortest travel order that still turns a quest in after its objectives and
-- accepts a follow-up before that follow-up's own steps. Steps without a point
-- stay attached to their quest and do not pull the tour.
function ns.OrderStops(stops, _, player, cost, pinKey, raw, lockEnd)
    player = player or {}
    cost = cost or function(fromStop, toStop)
        return ns.CheapTravel(player, fromStop and ns.LeavePoint(fromStop) or fromStop, toStop)
    end
    if not raw then
        stops = ns.MergeLevelGates(stops)
        local free, parked, aside = ns.SplitHeld(stops)
        local ordered = ns.OrderStops(free, nil, player, cost, pinKey, true, true)
        if type(ordered) ~= "table" then ordered = {} end
        if type(ns.GuideEnd) == "function" then
            ns.PlaceGuideEnd(ordered, ns.GuideEnd())
        end
        if #parked > 0 then
            local tailOrder = ns.OrderStops(parked, nil, player, cost, nil, true)
            if type(tailOrder) == "table" then
                for _, stop in ipairs(tailOrder) do
                    stop.parked = true
                    stop.aside = nil
                    ordered[#ordered + 1] = stop
                end
            end
        end
        for _, stop in ipairs(aside) do
            stop.aside = true
            stop.parked = nil
            ordered[#ordered + 1] = stop
        end
        return ordered
    end
    local pool, tail = {}, {}
    for _, stop in ipairs(stops or {}) do
        if type(stop) == "table" then pool[#pool + 1] = stop end
    end
    bundleCoveredFarms(pool, pinKey)

    local objectives, turnin, accept, level = {}, {}, {}, {}
    for _, stop in ipairs(pool) do
        local questId = stop.questId
        if stop.kind == "objective" then
            local list = objectives[questId]
            if not list then
                list = {}
                objectives[questId] = list
            end
            list[#list + 1] = stop
        elseif stop.kind == "accept" then
            accept[questId] = stop
        elseif stop.kind == "turnin" then
            turnin[questId] = stop
        elseif stop.kind == "level" then
            ns.RememberLevelGate(level, stop)
        end
    end

    local geo, geoOf = {}, {}
    for _, stop in ipairs(pool) do
        if hasPoint(stop) then
            geo[#geo + 1] = stop
            geoOf[stop] = #geo
        end
    end

    local blockers = {}
    for index = 1, #geo do blockers[index] = {} end
    local function block(index, stop)
        local other = stop and geoOf[stop]
        if other and other ~= index then blockers[index][#blockers[index] + 1] = other end
    end
    for index, stop in ipairs(geo) do
        if stop.kind == "turnin" then
            for _, obj in ipairs(objectives[stop.questId] or {}) do block(index, obj) end
        end
        if stop.afterAccept then block(index, accept[stop.afterAccept]) end
        if stop.afterTurnin then
            local prev = turnin[stop.afterTurnin]
            if prev and geoOf[prev] then
                block(index, prev)
            else
                for _, obj in ipairs(objectives[stop.afterTurnin] or {}) do block(index, obj) end
            end
        end
        eachUnlock(stop, accept, turnin, objectives, function(earlier) block(index, earlier) end)
    end
    holdSharedCamps(geo, blockers)

    local function ready(index, seen)
        for _, other in ipairs(blockers[index]) do
            if not seen[other] then return false end
        end
        return true
    end

    local first
    if type(pinKey) == "string" then
        for index, stop in ipairs(geo) do
            if ns.StepKey(stop) == pinKey then first = index break end
        end
    end
    local fixedEnd
    if lockEnd and type(ns.GuideEnd) == "function" then
        local key = ns.GuideEnd()
        if type(key) == "string" and key ~= "" then
            for index, stop in ipairs(geo) do
                if stop.visitKey == key then
                    fixedEnd = index
                    break
                end
            end
        end
    end
    if first == fixedEnd then first = nil end

    local function indexCost(from, to)
        local origin = from > 0 and geo[from] or nil
        return cost(origin and ns.LeavePoint(origin) or origin, geo[to])
    end

    local search = fixedEnd and { last = fixedEnd } or nil
    local indexes = ns.TourOrder(#geo, indexCost, ready, first, search)
    local geoOrder = {}
    for _, index in ipairs(indexes) do geoOrder[#geoOrder + 1] = geo[index] end

    local placed, emitting, result = {}, {}, {}
    local function emit(stop)
        if not stop or placed[stop] or emitting[stop] then return end
        emitting[stop] = true
        if stop.afterTurnin then emit(turnin[stop.afterTurnin]) end
        if stop.afterAccept then emit(accept[stop.afterAccept]) end
        eachUnlock(stop, accept, turnin, objectives, emit)
        if stop.kind == "accept" then emit(level[stop.questId]) end
        if stop.kind == "turnin" then
            for _, obj in ipairs(objectives[stop.questId] or {}) do emit(obj) end
        end
        emitting[stop] = nil
        if placed[stop] then return end
        placed[stop] = true
        result[#result + 1] = stop
    end
    for _, stop in ipairs(geoOrder) do emit(stop) end
    for _, stop in ipairs(pool) do emit(stop) end
    if type(pinKey) == "string" then
        for index, stop in ipairs(result) do
            if ns.StepKey(stop) == pinKey and index ~= 1 then
                table.remove(result, index)
                table.insert(result, 1, stop)
                break
            end
        end
    end
    for _, stop in ipairs(tail) do result[#result + 1] = stop end
    return result
end

function ns.QuestView(rows)
    if ns.dbOpen == nil and ns.OpenDatabase then ns.OpenDatabase() end
    local dbReady = ns.DBReady and ns.DBReady()
    local view = {}
    for _, row in ipairs(rows or {}) do
        local name = row.title
        if type(name) ~= "string" or name == "" then
            name = (dbReady and ns.QuestName(row.id)) or ("Quest " .. row.id)
        end
        local chain = dbReady and ns.ChainInfo(row.id) or nil
        local level = row.level
        if dbReady then
            local questLevel = ns.QuestNumber(row.id, "questLevel")
            if questLevel and questLevel > 0 then level = questLevel end
        end
        local zone = row.zone
        if (type(zone) ~= "string" or zone == "") and dbReady then
            local area = ns.QuestNumber(row.id, "zoneOrSort")
            if type(area) == "number" and area > 0 then zone = ns.ZoneName(area) end
        end
        view[#view + 1] = {
            id = row.id,
            name = name,
            level = level,
            zone = (type(zone) == "string" and zone ~= "") and zone or "No zone",
            included = ns.IsIncluded(row.id),
            chainEnabled = chain and ns.ChainEnabled(row.id) or false,
            chain = chain,
            complete = row.complete,
            known = dbReady and ns.QuestExists(row.id) or false,
            dungeon = ns.IsDungeonQuest and ns.IsDungeonQuest(row.id) or false,
            objectives = row.objectives,
        }
    end
    table.sort(view, function(a, b)
        if a.included ~= b.included then return a.included end
        local left, right = a.level or 0, b.level or 0
        if left ~= right then return left < right end
        return (a.name or "") < (b.name or "")
    end)
    return view
end

local function pendingEntry(questId)
    local dbReady = ns.DBReady and ns.DBReady()
    local name = (dbReady and ns.QuestName(questId)) or ("Quest " .. questId)
    local level
    if dbReady then
        local questLevel = ns.QuestNumber(questId, "questLevel")
        if questLevel and questLevel > 0 then level = questLevel end
    end
    local zone = "No zone"
    if dbReady then
        local area = ns.QuestNumber(questId, "zoneOrSort")
        if type(area) == "number" and area > 0 and ns.ZoneName then
            local label = ns.ZoneName(area)
            if type(label) == "string" and label ~= "" then zone = label end
        end
    end
    local chain = dbReady and ns.ChainInfo and ns.ChainInfo(questId) or nil
    return {
        id = questId,
        name = name,
        level = level,
        zone = zone,
        included = true,
        chainEnabled = chain and ns.ChainEnabled and ns.ChainEnabled(questId) or false,
        chain = chain,
        complete = false,
        known = dbReady and ns.QuestExists(questId) or false,
        dungeon = ns.IsDungeonQuest and ns.IsDungeonQuest(questId) or false,
        objectives = {},
        pending = true,
    }
end

-- After a turn-in, the chain is gone from the Blizzard log until the follow-up
-- is accepted. Keep that follow-up in the quest list while the guide still has it.
function ns.WithPendingQuests(view, rows, steps)
    if type(view) ~= "table" then view = {} end
    local seen, live = {}, {}
    for _, quest in ipairs(view) do
        if type(quest.id) == "number" then seen[quest.id] = true end
    end
    for _, row in ipairs(rows or {}) do
        if type(row.id) == "number" then live[row.id] = true end
    end
    local candidates = {}
    local function consider(id)
        if type(id) ~= "number" or id <= 0 or seen[id] or live[id] then return end
        if ns.IsIncluded and not ns.IsIncluded(id) then return end
        candidates[id] = true
    end
    for _, stop in ipairs(steps or {}) do
        if stop.followup then consider(stop.questId) end
        if type(stop.acceptId) == "number" and (stop.awaitAccept or stop.followup) then
            consider(stop.acceptId)
        end
    end
    local function chainIds(id)
        local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(id) or nil
        if chain and type(chain.ids) == "table" then return chain.ids end
        return { id }
    end
    local function listed(ids)
        for _, member in ipairs(ids) do
            if live[member] then return true end
        end
        return false
    end
    local covered, chosen = {}, {}
    for id in pairs(candidates) do
        if not covered[id] then
            local members = chainIds(id)
            local best, bestAt
            for index, member in ipairs(members) do
                covered[member] = true
                if candidates[member] and not listed(members) and (not bestAt or index < bestAt) then
                    best, bestAt = member, index
                end
            end
            if best then chosen[#chosen + 1] = best end
        end
    end
    table.sort(chosen)
    for _, id in ipairs(chosen) do
        view[#view + 1] = pendingEntry(id)
    end
    return view
end

-- Leaves out quests that cannot be accepted because another quest is neither done
-- nor on this plan, along with everything that follows them. The accepts that stay
-- remember in `needs` which quests of the plan have to come first.
function ns.HoldLockedQuests(stops, inLog)
    local quests, order = {}, {}
    for _, stop in ipairs(stops) do
        local id = stop.questId
        if type(id) == "number" and stop.kind ~= "level" then
            local quest = quests[id]
            if not quest then
                quest = {}
                quests[id] = quest
                if not inLog[id] then order[#order + 1] = id end
            end
            if stop.kind == "turnin" then quest.turnin = true end
            if stop.kind == "accept" then
                quest.accept = stop
                quest.after = stop.afterTurnin or stop.afterAccept
            end
        end
    end
    local needsOf, dropped, held = {}, {}, {}
    for _, id in ipairs(order) do
        local open = {}
        for _, need in ipairs(ns.QuestNeeds(id)) do
            if not ns.NeedDone(need) then open[#open + 1] = need end
        end
        needsOf[id] = open
    end
    local function onPlan(id, active)
        if dropped[id] then return false end
        if inLog[id] and active then return true end
        if inLog[id] and not quests[id] then
            return ns.IsIncluded(id) and not (ns.IsAcceptOnly and ns.IsAcceptOnly(id))
        end
        local quest = quests[id]
        return quest ~= nil and (active or quest.turnin or inLog[id] == true)
    end
    local changed = true
    while changed do
        changed = false
        for _, id in ipairs(order) do
            if not dropped[id] then
                local lost = quests[id].after and dropped[quests[id].after]
                for _, need in ipairs(needsOf[id]) do
                    if not ns.NeedMatch(need, onPlan) then
                        lost = true
                        held[#held + 1] = need
                    end
                end
                if lost then
                    dropped[id] = true
                    changed = true
                end
            end
        end
    end
    ns.heldNeeds = held

    -- Which quests a quest waits for, so two of them never wait for each other.
    local waits = {}
    for id, quest in pairs(quests) do waits[id] = { quest.after } end
    local function reaches(from, target, seen)
        if from == target then return true end
        if seen[from] then return false end
        seen[from] = true
        for _, id in pairs(waits[from] or {}) do
            if reaches(id, target, seen) then return true end
        end
        return false
    end
    for _, id in ipairs(order) do
        local accept = quests[id].accept
        if accept and not dropped[id] then
            for _, need in ipairs(needsOf[id]) do
                local from = ns.NeedMatch(need, function(other, active)
                    return onPlan(other, active) and not reaches(other, id, {})
                end)
                -- The chain itself already waits for the quest before this one.
                local chained = quests[id].after and ns.NeedMatch(need, function(other) return other == quests[id].after end)
                if from and not chained and not (need.active and inLog[from]) then
                    accept.needs = accept.needs or {}
                    accept.needs[#accept.needs + 1] = { id = from, active = need.active }
                    waits[id][#waits[id] + 1] = from
                end
            end
        end
    end
    if not next(dropped) then return stops end

    local kept = {}
    for _, stop in ipairs(stops) do
        if not dropped[stop.questId] then
            if stop.kind == "turnin" and dropped[stop.acceptId] then
                -- Still the next quest of this chain, only not one to accept right away.
                stop.laterId = stop.acceptId
                stop.acceptId, stop.acceptName, stop.nextName, stop.nextArea = nil, nil, nil, nil
                stop.note = not inLog[stop.questId] and "not in the log yet" or nil
            end
            kept[#kept + 1] = stop
        end
    end
    return kept
end

-- True once a quest that was left out has one of its missing quests done.
function ns.HeldQuestReady()
    for _, need in ipairs(ns.heldNeeds or {}) do
        if ns.NeedDone(need) then return true end
    end
    return false
end

function ns.BuildPlan(rows, player)
    if ns.CheckQuestData then ns.CheckQuestData() end
    if ns.dbOpen == nil then ns.OpenDatabase() end
    player = player or {}

    local inLog = {}
    for _, row in ipairs(rows) do inLog[row.id] = true end
    ns.planLogIds = inLog
    ns.planLogCount = ns.QuestLogCount and ns.QuestLogCount(rows) or #rows

    local view = ns.QuestView(rows)
    local viewById = {}
    for _, quest in ipairs(view) do viewById[quest.id] = quest end

    local stops, objCount = {}, {}
    local addedFollow = {}
    local dbReady = ns.DBReady()

    for _, row in ipairs(rows) do
        local quest = viewById[row.id]
        local name = quest and quest.name or ("Quest " .. row.id)
        local chain = quest and quest.chain or nil

        if ns.IsIncluded(row.id) then
            local acceptOnlyHere = ns.IsAcceptOnly and ns.IsAcceptOnly(row.id) or false
            local questStops
            if acceptOnlyHere then
                questStops = {}
            elseif dbReady and ns.QuestExists(row.id) then
                local ok, result = pcall(ns.CollectStops, row.id, {
                    player = player,
                    questName = name,
                    complete = row.complete,
                    lines = row.objectives,
                })
                if ok and type(result) == "table" then questStops = result end
            end
            if not questStops then questStops = fallbackStops(row) end
            countObjectives(questStops, objCount)

            local turnin
            for _, stop in ipairs(questStops) do
                stops[#stops + 1] = stop
                if stop.kind == "turnin" then turnin = stop end
            end

            local cutoff = chain and ns.ChainCutoff and ns.ChainCutoff(row.id, chain) or nil
            if cutoff and cutoff ~= row.id then
                local previousId = row.id
                local previousTurnin = turnin
                local passed = false
                for _, id in ipairs(chain.ids or {}) do
                    if not passed then
                        if id == row.id then passed = true end
                    else
                        local nextId = ns.FollowupId({ nextId = id }, inLog)
                        if not nextId or addedFollow[nextId] then break end
                        addedFollow[nextId] = true
                        local followName = ns.QuestName(nextId) or ("Quest " .. nextId)
                        local ok, followStops = pcall(ns.CollectStops, nextId, {
                            player = player,
                            questName = followName,
                            lines = {},
                            followup = true,
                            afterTurnin = previousId,
                            acceptOnly = ns.IsAcceptOnly and ns.IsAcceptOnly(nextId) and true or nil,
                        })
                        if not ok or type(followStops) ~= "table" then break end
                        attachFollowup(previousTurnin, followStops, followName, nextId)
                        countObjectives(followStops, objCount)
                        local followTurnin
                        for _, stop in ipairs(followStops) do
                            stop.note = stop.note or "not in the log yet"
                            stops[#stops + 1] = stop
                            if stop.kind == "turnin" then followTurnin = stop end
                        end
                        previousId = nextId
                        previousTurnin = followTurnin
                        if nextId == cutoff then break end
                    end
                end
            end
        end
    end

    -- A turned-in quest leaves the log before its follow-up is accepted. Those
    -- quests stay reserved so a rebuild in that gap does not drop them.
    local handoff = ns.CharDB().handoff
    if dbReady and type(handoff) == "table" then
        local pending = {}
        for acceptId, fromId in pairs(handoff) do
            -- A chain picked from the quest list emits itself. Handoff must not add it again.
            local catalogOwned = type(ns.CatalogOwns) == "function" and ns.CatalogOwns(acceptId, inLog)
            if not catalogOwned and not addedFollow[acceptId] and ns.FollowupReserved(acceptId, fromId, inLog)
                and not (ns.QuestHidden and ns.QuestHidden(acceptId)) then
                pending[#pending + 1] = acceptId
            end
        end
        table.sort(pending, function(a, b)
            local left = ns.ChainInfo and ns.ChainInfo(a)
            local right = ns.ChainInfo and ns.ChainInfo(b)
            local leftAt = left and left.index or a
            local rightAt = right and right.index or b
            if leftAt ~= rightAt then return leftAt < rightAt end
            return a < b
        end)
        local previousId, previousTurnin
        for _, acceptId in ipairs(pending) do
            addedFollow[acceptId] = true
            local followName = ns.QuestName(acceptId) or ("Quest " .. acceptId)
            local ok, followStops = pcall(ns.CollectStops, acceptId, {
                player = player,
                questName = followName,
                lines = {},
                followup = true,
                afterTurnin = previousId,
                acceptOnly = ns.IsAcceptOnly and ns.IsAcceptOnly(acceptId) and true or nil,
            })
            if ok and type(followStops) == "table" then
                if previousTurnin then
                    attachFollowup(previousTurnin, followStops, followName, acceptId)
                end
                countObjectives(followStops, objCount)
                local followTurnin
                for _, stop in ipairs(followStops) do
                    stop.note = stop.note or "not in the log yet"
                    stops[#stops + 1] = stop
                    if stop.kind == "turnin" then followTurnin = stop end
                end
                previousId = acceptId
                previousTurnin = followTurnin
            end
        end
    end

    -- Quests picked before they are in the log. The chain starts at the first quest that is not done yet.
    if dbReady and type(ns.PickedRoots) == "function" then
        local turnins = {}
        for _, stop in ipairs(stops) do
            if stop.kind == "turnin" then turnins[stop.questId] = stop end
        end
        for _, rootId in ipairs(ns.PickedRoots()) do
            local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(rootId) or nil
            local ids = ns.PickedIds(rootId)
            local loggedId, loggedNext
            for index, id in ipairs(ids) do
                if inLog[id] and not (ns.IsQuestDone and ns.IsQuestDone(id)) then
                    loggedId, loggedNext = id, ids[index + 1]
                    break
                end
            end
            -- A quest in the log plans its own chain. Where several chains start with
            -- it, it names none of them, so this one goes on from there.
            local fromLog = false
            if loggedId and loggedNext and ns.IsIncluded(loggedId) then
                fromLog = true
                local own = ns.ChainInfo(loggedId)
                for _, id in ipairs(own and own.ids or {}) do
                    if id == loggedNext then fromLog = false end
                end
            end
            if not loggedId or fromLog then
                local startId
                if fromLog then
                    startId = loggedNext
                elseif type(ns.FirstOpenQuest) == "function" then
                    startId = ns.FirstOpenQuest(ids, ns.IsQuestDone)
                else
                    startId = rootId
                end
                if startId and ns.QuestHidden and ns.QuestHidden(startId) then startId = nil end
                local cutoff = chain and ns.ChainCutoff and ns.ChainCutoff(rootId, chain) or startId
                local startPos, cutoffPos
                for index, id in ipairs(ids) do
                    if id == startId then startPos = index end
                    if id == cutoff then cutoffPos = index end
                end
                local prefixDone = startPos and cutoffPos and cutoffPos < startPos
                if startId and not prefixDone then
                    local previousId, previousTurnin
                    if fromLog then previousId, previousTurnin = loggedId, turnins[loggedId] end
                    local started = false
                    for _, id in ipairs(ids) do
                        if not started then
                            if id == startId then started = true end
                        end
                        if started then
                            if id ~= startId then
                                local allowed = ns.FollowupId({ nextId = id }, inLog)
                                if not allowed then break end
                            end
                            -- Another chain begins with the same quest. This one goes on behind it.
                            if addedFollow[id] then
                                previousId, previousTurnin = id, turnins[id]
                                if id == cutoff then break end
                            end
                        end
                        if started and not addedFollow[id] then
                            addedFollow[id] = true
                            local followName = ns.QuestName(id) or ("Quest " .. id)
                            local spec = {
                                player = player,
                                questName = followName,
                                lines = {},
                                -- planned keeps the accept step without marking the quest as a log handoff.
                                planned = true,
                                afterTurnin = previousTurnin and previousId or nil,
                                afterAccept = (previousId and not previousTurnin) and previousId or nil,
                                acceptOnly = ns.IsAcceptOnly and ns.IsAcceptOnly(id) and true or nil,
                            }
                            local ok, followStops = pcall(ns.CollectStops, id, spec)
                            if not ok or type(followStops) ~= "table" then break end
                            if previousTurnin and not previousTurnin.acceptId then
                                attachFollowup(previousTurnin, followStops, followName, id)
                            end
                            countObjectives(followStops, objCount)
                            local followTurnin
                            for _, stop in ipairs(followStops) do
                                -- planned keeps rememberHandoffs from treating this chain as a log gap.
                                stop.planned = true
                                stop.note = stop.note or "not in the log yet"
                                stops[#stops + 1] = stop
                                if stop.kind == "turnin" then followTurnin = stop end
                            end
                            previousId = id
                            previousTurnin = followTurnin
                            turnins[id] = followTurnin
                            if id == cutoff then break end
                        end
                    end
                end
            end
        end
    end

    if dbReady then stops = ns.HoldLockedQuests(stops, inLog) end

    if type(ns.VisitStops) == "function" then
        local extra = ns.VisitStops(player)
        if type(extra) == "table" then
            local later = type(ns.laterVisits) == "table" and ns.laterVisits or {}
            for _, stop in ipairs(extra) do
                if ns.CanWait(stop) then stop.later = later[stop.visitKey] end
                stops[#stops + 1] = stop
            end
        end
    end

    local warning
    if not dbReady then warning = ns.dbMessage or "QuestieDB is not loaded." end
    for _, row in ipairs(rows) do
        if row.secret then
            local suffix = "Some objective data is unavailable right now."
            warning = warning and (warning .. " " .. suffix) or suffix
            break
        end
    end

    local ordered = ns.ApplySkips(ns.OrderStops(stops, objCount, player))
    if ns.PlaceHiddenTours then ns.PlaceHiddenTours(ordered, player) end
    local plan = {
        quests = ns.WithPendingQuests(view, rows, ordered),
        steps = ordered,
        warning = warning,
    }
    ns.NoteQuestLog(plan)
    return plan
end

local function travelPoint(spot)
    if type(spot) ~= "table" or type(ns.UiMap) ~= "function" or type(ns.MapFraction) ~= "function" then
        return nil
    end
    local map = ns.UiMap(spot.areaId)
    local x, y = ns.MapFraction(spot.x), ns.MapFraction(spot.y)
    if type(map) ~= "number" or not x or not y then return nil end
    return map, x, y
end

local function estimateApi()
    local api = type(ShortestPathForever) == "table" and ShortestPathForever.API or nil
    if type(api) ~= "table" or type(api.Estimate) ~= "function" then return nil end
    return api
end

function ns.CancelTour()
    if not ns.tourPending then return end
    ns.tourEpoch = (ns.tourEpoch or 0) + 1
    ns.tourPending = false
    ns.travelReady = true
end

function ns.ApplyTour(plan, ordered, epoch)
    if epoch ~= ns.tourEpoch or ns.lastPlan ~= plan or type(ordered) ~= "table" then return end
    local live = {}
    for _, stop in ipairs(plan.steps or {}) do live[stop] = true end
    local nextSteps, seen = {}, {}
    for _, stop in ipairs(ordered) do
        if live[stop] and not seen[stop] then
            nextSteps[#nextSteps + 1] = stop
            seen[stop] = true
        end
    end
    for _, stop in ipairs(plan.steps or {}) do
        if not seen[stop] then nextSteps[#nextSteps + 1] = stop end
    end
    plan.steps = ns.ApplySkips(nextSteps)
    ns.RememberRoute(plan.steps)
    ns.NoteQuestLog(plan)
    ns.windowStart = ns.OpenIndex(plan.steps)
    ns.tourPending = false
    ns.travelReady = true
    if ns.Render then ns.Render(plan, ns.lastErr) end
    local db = ns.CharDB and ns.CharDB() or nil
    if db and db.navigating == true and ns.PushRoute then
        -- Shortest Path refuses a new route in combat. Send it once the fight is over.
        if InCombatLockdown and InCombatLockdown() and ns.DeferRefresh then
            ns.DeferRefresh({ router = true })
            return
        end
        ns.PushRoute(plan, ns.windowStart, { plan = true })
    end
end

-- A few uncached Shortest Path estimates per frame. One cold estimate is a couple of
-- milliseconds, so the search stays inside a short frame budget. The estimates take
-- most of the time, and the pairs already asked make the next search much shorter.
function ns.ScheduleTour(plan, player, pinKey)
    ns.tourEpoch = (ns.tourEpoch or 0) + 1
    local epoch = ns.tourEpoch
    ns.tourPending = false
    ns.travelReady = false
    local api = estimateApi()
    local steps = plan and plan.steps
    if not api or type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then
        ns.travelReady = true
        return
    end
    if type(steps) ~= "table" then
        ns.travelReady = true
        return
    end
    local mappable = 0
    for _, stop in ipairs(steps) do
        if travelPoint(stop) and not (ns.StepDungeon and ns.StepDungeon(stop)) then mappable = mappable + 1 end
    end
    if mappable < 1 then
        ns.travelReady = true
        return
    end

    if ns.CheckFlights then ns.CheckFlights() end
    local cache = ns.travelCache
    if type(cache) ~= "table" then
        cache = {}
        ns.travelCache = cache
    end
    -- Cap misses stay out of the saved cache. A later tour can still ask those pairs.
    local capped = {}
    -- Past this, new pairs are treated as unreachable so a huge log still returns
    -- the best complete tour found so far instead of running on. Saved pairs survive
    -- the next tour.
    local ASK_CAP = 30000
    ns.tourProgress = 0
    local asked = 0
    local function spotKey(spot)
        if type(spot) ~= "table" then
            local area = type(player.areaId) == "number" and player.areaId or 0
            local x = type(player.x) == "number" and player.x or 0
            local y = type(player.y) == "number" and player.y or 0
            return string.format("p:%d:%.3f:%.3f", area, x, y)
        end
        local area = type(spot.areaId) == "number" and spot.areaId or 0
        local x = type(spot.x) == "number" and spot.x or 0
        local y = type(spot.y) == "number" and spot.y or 0
        return string.format("%d:%.3f:%.3f", area, x, y)
    end
    local function yieldingCost(fromStop, toStop)
        fromStop = fromStop and ns.LeavePoint(fromStop) or fromStop
        local key = spotKey(fromStop) .. ">" .. spotKey(toStop)
        local cached = cache[key]
        if cached == nil then cached = capped[key] end
        if cached == nil then
            if asked >= ASK_CAP then
                capped[key] = UNREACHABLE
                return UNREACHABLE
            end
            asked = asked + 1
            local passing
            cached, passing = coroutine.yield("need", fromStop, toStop)
            if passing then capped[key] = cached else cache[key] = cached end
        end
        return cached
    end

    local function ask(fromStop, toStop)
        local fromMap, fromX, fromY = travelPoint(fromStop or player)
        local toMap, toX, toY = travelPoint(toStop)
        if not fromMap or not toMap then return UNREACHABLE, "unreachable" end
        local ok, seconds, reason = pcall(api.Estimate, fromMap, fromX, fromY, toMap, toX, toY)
        if not ok then return UNREACHABLE, "unreachable" end
        if type(seconds) == "number" then return seconds end
        return nil, reason or "loading"
    end

    local worker = coroutine.create(function()
        local list = {}
        for index, stop in ipairs(steps) do list[index] = stop end
        return ns.FindRoute(list, player, yieldingCost, pinKey)
    end)

    -- Combat and loading pass. Any other answer without a time is final for this tour.
    local function waits(reason)
        return reason == "combat" or reason == "loading"
    end

    -- `passing` keeps a leg out of the saved cache, so the next tour asks again.
    local function step(value, passing)
        if epoch ~= ns.tourEpoch then return end
        local frameStart = type(debugprofilestop) == "function" and debugprofilestop() or nil
        ns.tourSliceStart = frameStart
        local asks = 0
        while epoch == ns.tourEpoch do
            local ok, tag, fromStop, toStop = coroutine.resume(worker, value, passing)
            if epoch ~= ns.tourEpoch then return end
            if not ok then
                ns.tourPending = false
                ns.travelReady = true
                ns.ReportError(tag)
                if ns.Render then ns.Render(plan, ns.lastErr) end
                return
            end
            if coroutine.status(worker) == "dead" then
                ns.tourPending = false
                ns.travelReady = true
                if type(tag) == "table" then
                    ns.ApplyTour(plan, tag, epoch)
                elseif ns.Render then
                    ns.Render(plan, ns.lastErr)
                end
                return
            end
            if tag ~= "need" then
                C_Timer.After(0, function() step(nil) end)
                return
            end
            local seconds, reason = ask(fromStop, toStop)
            if seconds == nil and waits(reason) then
                local function retry()
                    if epoch ~= ns.tourEpoch then return end
                    local again, why = ask(fromStop, toStop)
                    if again == nil and waits(why) then
                        C_Timer.After(0.25, retry)
                        return
                    end
                    step(again or UNREACHABLE, again == nil and why ~= "unreachable")
                end
                C_Timer.After(0.25, retry)
                return
            end
            value = seconds or UNREACHABLE
            passing = seconds == nil and reason ~= "unreachable"
            asks = asks + 1
            local spent = frameStart and (debugprofilestop() - frameStart) or (asks * 3)
            -- One cold estimate is a few milliseconds. Stop this frame before it adds up.
            if asks >= 16 or spent >= 8 then
                C_Timer.After(0, function() step(value, passing) end)
                return
            end
        end
    end

    ns.tourPending = true
    C_Timer.After(0, function() step(nil) end)
end
