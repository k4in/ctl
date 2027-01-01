local _, ns = ...

-- The route search. It works on the finished step list, with every dungeon run
-- in place, so nothing has to be moved around once the travel time is settled.
-- A unit is what one leg of travel leads to: a mapped step, or a dungeon run
-- with everything done inside it.

local UNREACHABLE = 1000000
local YARDS_PER_SECOND = 7

-- The guide keeps its order unless the new one saves more than this.
local KEEP_SECONDS = 60
local KEEP_SHARE = 0.01

-- Whoever is at a place does everything there that lies within this walk.
local PLACE_SECONDS = 30
-- A flight master belongs to the whole town, and a capital is one town.
local TOWN_SECONDS = 90
-- What one thing left behind counts for, next to travel time. A flight master counts
-- several times. Only a clearly shorter route is worth going away without it.
local LEFT_SECONDS = 300
local LEFT_FLIGHT = 4
-- A quest the log has no room for weighs more than all of that.
local FULL_SECONDS = 3000

local function openStep(stop)
    return type(stop) == "table" and not stop.skipped and not stop.parked and not stop.aside
end

local function worldSpot(spot)
    if type(spot) ~= "table" or type(spot.x) ~= "number" or type(spot.y) ~= "number" then return nil end
    if type(C_Map) ~= "table" or type(C_Map.GetWorldPosFromMapPos) ~= "function" then return nil end
    if type(CreateVector2D) ~= "function" then return nil end
    local map = ns.UiMap(spot.areaId)
    local x, y = ns.MapFraction(spot.x), ns.MapFraction(spot.y)
    if type(map) ~= "number" or not x or not y then return nil end
    local ok, continent, world = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x, y))
    if not ok or type(continent) ~= "number" or type(world) ~= "table" or type(world.GetXY) ~= "function" then
        return nil
    end
    local wx, wy = world:GetXY()
    if type(wx) ~= "number" or type(wy) ~= "number" then return nil end
    return continent, wx, wy
end

-- Walking inside one farm, close enough to compare two camps of the same step.
local function insideSeconds(probe)
    local sum = type(probe.waitSeconds) == "number" and probe.waitSeconds or 0
    local hidden = probe.hidden
    if type(hidden) ~= "table" then return sum end
    local continent, x, y
    for _, point in ipairs(hidden) do
        local nextContinent, nextX, nextY = worldSpot(point)
        if continent and nextContinent == continent then
            sum = sum + math.sqrt((nextX - x) ^ 2 + (nextY - y) ^ 2) / YARDS_PER_SECOND
        end
        continent, x, y = nextContinent, nextX, nextY
    end
    return sum
end

-- Every way to do one step: where it starts, where it ends, and the walk between.
-- The spawn round is worked out on a stand-in, so the guide keeps its own points
-- until the search is over.
local function stepChoices(stop, pinned, player)
    local choices, known = {}, {}
    local function add(entry, exit, probe)
        local key = string.format("%d:%.2f:%.2f:%d:%.2f:%.2f", entry.areaId, entry.x, entry.y,
            exit.areaId, exit.x, exit.y)
        if known[key] then return end
        known[key] = true
        choices[#choices + 1] = {
            entry = entry,
            exit = exit,
            probe = probe,
            seconds = probe and insideSeconds(probe) or 0,
        }
    end
    local places = not pinned and type(stop.places) == "table" and stop.places[1] and stop.places or { stop }
    for _, place in ipairs(places) do
        if type(place.areaId) == "number" and type(place.x) == "number" and type(place.y) == "number" then
            local spot = { areaId = place.areaId, x = place.x, y = place.y }
            local probe = setmetatable({}, { __index = stop })
            if stop.kind == "objective" then ns.HiddenTour(probe, pinned and player or spot) end
            if rawget(probe, "hidden") then
                add({ areaId = probe.areaId, x = probe.x, y = probe.y },
                    { areaId = probe.exitAreaId, x = probe.exitX, y = probe.exitY }, probe)
            else
                add(spot, spot)
            end
        end
    end
    if not choices[1] then
        local spot = { areaId = stop.areaId, x = stop.x, y = stop.y }
        add(spot, spot)
    end
    return choices
end

-- Splits the step list into units, and works out which unit waits for which.
-- `released` holds parked visits that are looked at as if they were open. The steps
-- themselves stay untouched, because the guide shows them while the search runs.
local function readRoute(steps, player, pinKey, plain, released)
    local open, rest = {}, {}
    local closed = false
    local count = 0
    for _, stop in ipairs(steps) do
        if (openStep(stop) or (released and released[stop])) and not closed then
            count = count + 1
            open[count] = stop
            if stop.guideEnd then closed = true end
        else
            rest[#rest + 1] = stop
        end
    end

    local route = { units = {}, loose = {}, rest = rest, player = player }
    local units, unitOf = route.units, {}
    local here = type(ns.PlayerDungeon) == "function" and ns.PlayerDungeon() or nil
    local run
    for _, stop in ipairs(open) do
        local dungeonId = stop.dungeonRun or stop.dungeonInside
        if dungeonId then
            if not run or run.dungeonId ~= dungeonId or stop.dungeonRun then
                local door = stop.dungeonRun and stop or ns.DungeonDoor(dungeonId, player)
                run = nil
                if ns.HasTourPoint(door) then
                    run = { stops = {}, dungeonId = dungeonId, lead = door }
                    units[#units + 1] = run
                end
            end
            if run then
                run.stops[#run.stops + 1] = stop
                unitOf[stop] = #units
            else
                route.loose[#route.loose + 1] = stop
            end
        else
            run = nil
            if ns.HasTourPoint(stop) then
                units[#units + 1] = { stops = { stop }, lead = stop }
                unitOf[stop] = #units
            else
                route.loose[#route.loose + 1] = stop
            end
        end
    end
    route.here = here
    -- Inside a dungeon the map cannot place the character. The way out is the door.
    if here then
        local door = ns.DungeonDoor(here, player)
        if ns.HasTourPoint(door) then route.player = door end
    end

    for index, unit in ipairs(units) do
        for _, stop in ipairs(unit.stops) do
            if type(pinKey) == "string" and ns.StepKey(stop) == pinKey then route.first = index end
            if stop.guideEnd then route.last = index end
        end
    end
    -- Whoever stands inside a dungeon finishes it before going anywhere else.
    if not route.first and here then
        for index, unit in ipairs(units) do
            if unit.dungeonId == here then route.first = index break end
        end
    end
    if route.first == route.last then route.first = nil end
    for index, unit in ipairs(units) do
        ns.TourPause()
        if unit.dungeonId or plain then
            local spot = { areaId = unit.lead.areaId, x = unit.lead.x, y = unit.lead.y }
            -- A copy, because the search numbers its points and the step outlives it.
            local leave = ns.LeavePoint(unit.lead) or spot
            local exit = { areaId = leave.areaId, x = leave.x, y = leave.y }
            unit.choices = { { entry = spot, exit = exit, seconds = 0 } }
        else
            unit.choices = stepChoices(unit.lead, route.first == index, route.player)
        end
    end

    -- A step without a map point passes its own waits on to whatever needs it.
    local waits = ns.StepWaits(open)
    route.waits = waits
    local blockers = {}
    for index, unit in ipairs(units) do
        local list, seen, known = {}, {}, {}
        local function follow(stop)
            for _, earlier in ipairs(waits(stop)) do
                if not seen[earlier] then
                    seen[earlier] = true
                    local other = unitOf[earlier]
                    if not other then
                        follow(earlier)
                    elseif other ~= index and not known[other] then
                        known[other] = true
                        list[#list + 1] = other
                    end
                end
            end
        end
        for _, stop in ipairs(unit.stops) do follow(stop) end
        blockers[index] = list
    end
    -- One run covers every quest of its dungeon, so those are picked up first.
    local inside = {}
    for _, stop in ipairs(open) do
        local dungeonId = ns.StepDungeon(stop)
        if dungeonId and type(stop.questId) == "number" then inside[stop.questId] = dungeonId end
    end
    for index, unit in ipairs(units) do
        if unit.dungeonId then
            local known = {}
            for _, other in ipairs(blockers[index]) do known[other] = true end
            for earlier = 1, index - 1 do
                local lead = units[earlier].lead
                if lead.kind == "accept" and inside[lead.questId] == unit.dungeonId and not known[earlier] then
                    blockers[index][#blockers[index] + 1] = earlier
                end
            end
        end
    end
    local hard = {}
    for index, list in ipairs(blockers) do
        hard[index] = {}
        for at, other in ipairs(list) do hard[index][at] = other end
    end
    local leads = {}
    for index, unit in ipairs(units) do leads[index] = unit.lead end
    ns.HoldSharedCamps(leads, blockers)
    -- The step the player starts from comes as early as its own quest allows.
    -- Everything it does not need waits for it, and no shared camp holds it back.
    if route.first then
        local needed = { [route.first] = true }
        local queue = { route.first }
        while queue[1] do
            local index = table.remove(queue)
            for _, other in ipairs(hard[index]) do
                if not needed[other] then
                    needed[other] = true
                    queue[#queue + 1] = other
                end
            end
        end
        for index = 1, #units do
            if needed[index] then
                blockers[index] = hard[index]
            else
                blockers[index][#blockers[index] + 1] = route.first
                hard[index][#hard[index] + 1] = route.first
            end
        end
    end

    -- The first list that respects every wait. A shared camp gives way when it
    -- would close a circle, the quest order never does.
    local function arrange(lists)
        local order, placed = {}, {}
        local function ready(index)
            for _, other in ipairs(lists[index]) do
                if not placed[other] then return false end
            end
            return true
        end
        local function take(index)
            placed[index] = true
            order[#order + 1] = index
        end
        local moved = true
        while moved do
            moved = false
            for index = 1, #units do
                if not placed[index] and index ~= route.last and ready(index) then
                    take(index)
                    moved = true
                    break
                end
            end
        end
        if route.last and ready(route.last) then take(route.last) end
        return #order == #units and order or nil
    end
    route.order = arrange(blockers)
    if not route.order then
        blockers = hard
        route.order = arrange(blockers)
    end
    if not route.order then return nil end
    route.blockers = blockers
    route.waitsFor = {}
    for index, list in ipairs(blockers) do
        route.waitsFor[index] = {}
        for _, other in ipairs(list) do route.waitsFor[index][other] = true end
    end

    -- How each unit changes the quest log.
    local inLog = type(ns.planLogIds) == "table" and ns.planLogIds or {}
    local accepts = {}
    for _, stop in ipairs(open) do
        if stop.kind == "accept" and not inLog[stop.questId] then accepts[stop.questId] = true end
    end
    local room = (ns.QUEST_LOG_LIMIT or 40) - (ns.planLogCount or 0)
    local wanted = 0
    route.gain, route.peak = {}, {}
    for index, unit in ipairs(units) do
        local gain, peak = 0, 0
        for _, stop in ipairs(unit.stops) do
            if stop.kind == "accept" and accepts[stop.questId] then
                gain = gain + 1
                wanted = wanted + 1
                if gain > peak then peak = gain end
            elseif stop.kind == "turnin" and (accepts[stop.questId] or inLog[stop.questId]) then
                gain = gain - 1
            end
        end
        route.gain[index], route.peak[index] = gain, peak
    end
    for _, stop in ipairs(route.loose) do
        if stop.kind == "accept" and accepts[stop.questId] then
            room = room - 1
            wanted = wanted + 1
        end
    end
    route.room = room
    -- Most plans never come near the limit, and then the search need not look.
    route.tight = wanted > 0 and room < wanted
    return route
end

-- How far the order overfills the quest log, summed over the route.
local function overfull(route, order)
    local held, over = 0, 0
    for _, index in ipairs(order) do
        local top = held + route.peak[index] - route.room
        if route.peak[index] > 0 and top > 0 then over = over + top end
        held = held + route.gain[index]
    end
    return over
end

-- Travel between two chosen points. Each pair is asked once. `flights` adds the flight
-- points picked up on the way, `mask` says which of them the route has by then.
local function legReader(route, cost, flights)
    local units, player = route.units, route.player
    local spots, known = 0, {}
    local function number(spot)
        if not spot.slot then
            local key = string.format("%d:%.3f:%.3f", spot.areaId, spot.x, spot.y)
            if not known[key] then
                spots = spots + 1
                known[key] = spots
            end
            spot.slot = known[key]
        end
        return spot.slot
    end
    for index, unit in ipairs(units) do
        for _, choice in ipairs(unit.choices) do
            choice.from, choice.to = number(choice.exit), number(choice.entry)
        end
        unit.bit = 0
        if flights and ns.FlightVisit(unit.lead) then
            unit.bit = flights.bit(tonumber(unit.lead.visitKey:match("(%d+)$")))
            if unit.bit > 0 then
                route.learns = route.learns or {}
                route.learns[#route.learns + 1] = index
            end
        end
    end
    route.startMask = flights and flights.start or 0
    local tables, stored = {}, 0
    -- `left` and `right` are choices. No `left` is the character.
    local function leg(left, right, mask)
        local from = left and left.from or 0
        if from == right.to then return 0 end
        local rows = tables[mask]
        if not rows then
            rows = {}
            tables[mask] = rows
        end
        local row = rows[from]
        if not row then
            row = {}
            rows[from] = row
        end
        local value = row[right.to]
        if not value then
            ns.TourPause()
            if mask == 0 then
                value = cost(left and left.exit or player, right.entry)
                if type(value) ~= "number" or value > UNREACHABLE then value = UNREACHABLE end
            else
                value = flights.leg(left and left.exit or nil, right.entry, mask, leg(left, right, 0))
                -- Many new flight points make many sets. The times come back quickly.
                stored = stored + 1
                if stored > 100000 then
                    tables, stored = { [0] = tables[0] }, 0
                end
            end
            row[right.to] = value
        end
        return value
    end
    return leg
end

-- The flight points the route has on the way to each place in the order.
local function masksOf(route, order)
    local masks, mask = {}, route.startMask
    for at, index in ipairs(order) do
        masks[at] = mask
        mask = mask + route.units[index].bit
    end
    masks[#order + 1] = mask
    return masks
end

local function sumRoute(route, leg, order, pick)
    local total, left, mask = 0, nil, route.startMask
    for _, index in ipairs(order) do
        local unit = route.units[index]
        local right = unit.choices[pick[index]]
        total = total + leg(left, right, mask) + right.seconds
        mask = mask + unit.bit
        left = right
    end
    return total
end

local function townStop(stop)
    if stop.kind == "accept" or stop.kind == "turnin" then return true end
    return stop.kind == "visit" and not stop.customId and not stop.dungeonRun
        and type(stop.visitKey) == "string" and stop.visitKey:sub(1, 4) ~= "run:"
        and stop.visitKey:sub(1, 8) ~= "dungeon:"
end

-- Works out what lies together. Every choice of a step gets the units close to it, and
-- every new flight master gets the units of its town.
local function readPlaces(route, leg)
    local units = route.units
    local worlds = {}
    local function world(spot)
        local found = worlds[spot]
        if not found then
            local continent, x, y = worldSpot(spot)
            found = { continent, x, y }
            worlds[spot] = found
        end
        return found
    end
    -- The straight line sorts out most pairs. Nobody rides faster than 14 yards a second.
    local function within(left, right, seconds)
        local a, b = world(left and left.exit or route.player), world(right.entry)
        if not a[1] or a[1] ~= b[1] then return false end
        if (a[2] - b[2]) ^ 2 + (a[3] - b[3]) ^ 2 > (seconds * 14) ^ 2 then return false end
        return leg(left, right, 0) <= seconds
    end
    local towns = {}
    for index, unit in ipairs(units) do
        towns[index] = not unit.dungeonId and townStop(unit.lead)
    end
    local function closeTo(left, own)
        local near
        for other, unit in ipairs(units) do
            if other ~= own and towns[other] and other ~= route.last then
                for _, choice in ipairs(unit.choices) do
                    if within(left, choice, PLACE_SECONDS) then
                        near = near or { has = {} }
                        near[#near + 1] = other
                        near.has[other] = true
                        break
                    end
                end
            end
        end
        return near
    end
    for index, unit in ipairs(units) do
        ns.TourPause()
        if towns[index] then
            for _, choice in ipairs(unit.choices) do choice.near = closeTo(choice, index) end
        end
    end
    -- On a flight the character is at no place at all.
    local flying = type(UnitOnTaxi) == "function" and UnitOnTaxi("player")
    if not flying and not route.here then route.near = closeTo(nil, 0) end

    route.towns = {}
    for _, index in ipairs(route.learns or {}) do
        if index ~= route.last then
            local master = units[index].choices[1]
            local capital = ns.CapitalArea(master.entry.areaId)
            local town = { unit = index, has = { [index] = true } }
            local function belongs(areaId)
                return capital ~= nil and ns.CapitalArea(areaId) == capital
            end
            for other, unit in ipairs(units) do
                if other ~= index and towns[other] and #unit.choices == 1 then
                    local choice = unit.choices[1]
                    if belongs(choice.exit.areaId) or within(choice, master, TOWN_SECONDS) then
                        town[#town + 1] = other
                        town.has[other] = true
                    end
                end
            end
            if not flying and not route.here then
                town.here = belongs(route.player.areaId) or within(nil, master, PLACE_SECONDS)
            end
            route.towns[#route.towns + 1] = town
        end
    end
end

-- Counts what the order leaves behind although it could be done at that moment.
-- `place` is where each unit stands in the order. This runs for every step of the
-- search, so stops with nothing around them are passed over.
local function leftBehind(route, order, place, pick)
    local units, blockers, tight = route.units, route.blockers, route.tight
    local count, size = 0, #order
    local held, heldAt = 0, 0
    local function ready(index, at)
        local list = blockers[index]
        for other = 1, #list do
            if place[list[other]] > at then return false end
        end
        if not tight or route.peak[index] <= 0 then return true end
        if heldAt > at then held, heldAt = 0, 0 end
        while heldAt < at do
            heldAt = heldAt + 1
            held = held + route.gain[order[heldAt]]
        end
        return held + route.peak[index] <= route.room
    end
    local function nearAt(at)
        if at == 0 then return route.near end
        local index = order[at]
        return units[index].choices[pick[index]].near
    end

    -- One visit: the stops from `first` to `at`, all within reach of each other.
    local function leave(first, at)
        for spot = first, at do
            local near = nearAt(spot)
            for number = 1, near and #near or 0 do
                local other = near[number]
                if place[other] > at and ready(other, at) then
                    -- Two stops of one visit can be close to the same thing.
                    local counted = false
                    for earlier = first, spot - 1 do
                        local list = nearAt(earlier)
                        if list and list.has[other] then counted = true break end
                    end
                    if not counted then count = count + 1 end
                end
            end
        end
    end
    local first = 0
    for at = 0, size - 1 do
        if first < at or nearAt(at) then
            local nextUnit, stays = order[at + 1], false
            -- A way through the place may lead back past its first steps.
            for spot = at, first, -1 do
                local near = nearAt(spot)
                if near and near.has[nextUnit] then stays = true break end
            end
            if not stays then
                leave(first, at)
                first = at + 1
            end
        else
            first = at + 1
        end
    end

    for _, town in ipairs(route.towns) do
        local own = place[town.unit]
        local at = town.here and 0 or nil
        if not at then
            for number = 1, #town do
                local spot = place[town[number]]
                if spot < own and (not at or spot < at) then at = spot end
            end
        end
        if at then
            while order[at + 1] and town.has[order[at + 1]] do at = at + 1 end
            if own > at then
                local free = true
                for _, other in ipairs(blockers[town.unit]) do
                    if place[other] > at then free = false break end
                end
                if free then count = count + LEFT_FLIGHT end
            end
        end
    end
    return count
end

local function placesOf(order)
    local place = {}
    for at, index in ipairs(order) do place[index] = at end
    return place
end

-- Travel time, what is left behind, and a full quest log in one number.
local function rate(route, leg, order, pick)
    return sumRoute(route, leg, order, pick)
        + LEFT_SECONDS * leftBehind(route, order, placesOf(order), pick)
        + (route.tight and FULL_SECONDS * overfull(route, order) or 0)
end

-- The same order, but everything close by is pulled forward to the first visit.
local function gather(route, order, pick)
    local left, result, placed = {}, {}, {}
    for at, index in ipairs(order) do left[at] = index end
    local held = 0
    local function ready(index)
        for _, other in ipairs(route.blockers[index]) do
            if not placed[other] then return false end
        end
        return not route.tight or route.peak[index] <= 0 or held + route.peak[index] <= route.room
    end
    local function take(at)
        local index = table.remove(left, at)
        placed[index] = true
        held = held + route.gain[index]
        result[#result + 1] = index
        return index
    end
    local function pull(near)
        local group = { near }
        local found = true
        while found do
            found = false
            for at, index in ipairs(left) do
                local close = false
                for _, list in ipairs(group) do
                    if list.has[index] then close = true break end
                end
                if close and index ~= route.last and ready(index) then
                    take(at)
                    group[#group + 1] = route.units[index].choices[pick[index]].near
                    found = true
                    break
                end
            end
        end
    end
    local function masters(index)
        for _, town in ipairs(route.towns) do
            if not placed[town.unit] and (index and town.has[index] or not index and town.here)
                and ready(town.unit) then
                for at, other in ipairs(left) do
                    if other == town.unit then take(at) break end
                end
            end
        end
    end
    masters(nil)
    if route.near then pull(route.near) end
    while left[1] do
        local index = take(1)
        masters(index)
        local near = route.units[index].choices[pick[index]].near
        if near then pull(near) end
    end
    return result
end

-- For a fixed order, the choice of camps with the smallest total.
local function chooseCamps(route, leg, order)
    local costs, from = {}, {}
    local before, beforeChoices
    local masks = masksOf(route, order)
    for at, index in ipairs(order) do
        local choices = route.units[index].choices
        local now, back = {}, {}
        for number, right in ipairs(choices) do
            if not before then
                now[number] = leg(nil, right, masks[at]) + right.seconds
            else
                local best, source
                for other, left in ipairs(beforeChoices) do
                    local value = before[other] + leg(left, right, masks[at])
                    if not best or value < best then best, source = value, other end
                end
                now[number], back[number] = best + right.seconds, source
            end
        end
        costs[at], from[at] = now, back
        before, beforeChoices = now, choices
    end
    local pick, best, number = {}, nil, 1
    for other, value in ipairs(before or {}) do
        if not best or value < best then best, number = value, other end
    end
    for at = #order, 1, -1 do
        pick[order[at]] = number
        number = from[at][number]
    end
    return pick, best or 0
end

-- Slots a unit into an order at the cheapest place its waits allow.
local function insertUnit(route, leg, order, pick, index)
    local lowest, highest = 1, #order + 1
    if route.last and order[#order] == route.last then highest = #order end
    for at, other in ipairs(order) do
        if route.waitsFor[index][other] and at + 1 > lowest then lowest = at + 1 end
        if route.waitsFor[other][index] and at < highest then highest = at end
    end
    if lowest > highest then return false end
    local units = route.units
    local masks = masksOf(route, order)
    local bestAt, bestPick, bestCost
    for at = lowest, highest do
        local left = order[at - 1] and units[order[at - 1]].choices[pick[order[at - 1]]] or nil
        local right = order[at] and units[order[at]].choices[pick[order[at]]] or nil
        local mask = masks[at]
        local gone = right and leg(left, right, mask) or 0
        for number, choice in ipairs(units[index].choices) do
            local value = leg(left, choice, mask) + choice.seconds
                + (right and leg(choice, right, mask) or 0) - gone
            if not bestCost or value < bestCost then bestAt, bestPick, bestCost = at, number, value end
        end
    end
    table.insert(order, bestAt, index)
    pick[index] = bestPick
    return true
end

-- The order the guide had before, with new steps slotted in where they cost least.
-- Nothing comes back when most of the guide is new.
local function formerOrder(route, leg)
    local memory = ns.routeMemory
    if type(memory) ~= "table" or #route.units == 0 then return nil end
    local known, fresh, rank, pick = {}, {}, {}, {}
    for _, index in ipairs(route.order) do
        local unit = route.units[index]
        for _, stop in ipairs(unit.stops) do
            local entry = memory[ns.StepKey(stop)]
            if entry and (not rank[index] or entry.rank < rank[index]) then rank[index] = entry.rank end
        end
        pick[index] = 1
        if index == route.last then
            rank[index] = math.huge
        end
        if rank[index] then known[#known + 1] = index else fresh[#fresh + 1] = index end
    end
    if #known * 2 < #route.units then return nil end
    table.sort(known, function(a, b)
        if rank[a] ~= rank[b] then return rank[a] < rank[b] end
        return a < b
    end)
    -- A remembered order can be older than a new wait. Such a unit moves back.
    local order, placed, isFresh = {}, {}, {}
    for _, index in ipairs(fresh) do isFresh[index] = true end
    local moved = true
    while moved do
        moved = false
        for _, index in ipairs(known) do
            if not placed[index] then
                local ready = true
                for _, other in ipairs(route.blockers[index]) do
                    if not placed[other] and not isFresh[other] then ready = false break end
                end
                if ready then
                    placed[index] = true
                    order[#order + 1] = index
                    moved = true
                    break
                end
            end
        end
    end
    if #order ~= #known then return nil end
    for _, index in ipairs(fresh) do
        if not insertUnit(route, leg, order, pick, index) then return nil end
    end
    if route.tight and overfull(route, order) > overfull(route, route.order) then return nil end
    return order
end

-- Simulated annealing. It moves short runs of units, turns them around, and swaps
-- camps. Early on it accepts a longer route now and then, which is how it leaves
-- an order that no single move can improve. The same input gives the same route.
-- Leaving something behind is cheap at first and gets its full weight towards the end.
local function anneal(route, leg, order, pick, rounds, heat, seed)
    local units, waitsFor = route.units, route.waitsFor
    local size = #order
    local low, high = 1, route.last and size - 1 or size
    local span = high - low + 1
    local current, camps = {}, {}
    for at = 1, size do current[at] = order[at] end
    for index = 1, #units do camps[index] = pick[index] end
    if span < 1 then return current, camps end
    local movable = {}
    for index, unit in ipairs(units) do
        if #unit.choices > 1 then movable[#movable + 1] = index end
    end
    local function random()
        seed = (seed * 16807) % 2147483647
        return seed / 2147483647
    end
    local total = sumRoute(route, leg, current, camps)
    local place, masks = placesOf(current), masksOf(route, current)
    local learns = route.learns
    -- The choice each unit has right now.
    local chosen = {}
    for index, unit in ipairs(units) do chosen[index] = unit.choices[camps[index]] end
    local left = leftBehind(route, current, place, camps)
    local weight = LEFT_SECONDS * 0.2
    local rise = (LEFT_SECONDS - weight) / rounds
    local over = route.tight and overfull(route, current) or 0
    local best, bestOrder, bestCamps = nil, {}, {}
    local function remember()
        best = total + LEFT_SECONDS * left + FULL_SECONDS * over
        for at = 1, size do bestOrder[at] = current[at] end
        for index = 1, #units do bestCamps[index] = camps[index] end
    end
    remember()
    local cooling = (0.5 / heat) ^ (1 / rounds)
    local trial, saved = {}, {}
    local log, floor = math.log, math.floor
    -- How much longer the route may get in this round.
    local function allowed()
        return -heat * log(random())
    end

    local function swapCamp()
        local index = movable[floor(random() * #movable) + 1]
        local at
        for spot = 1, size do
            if current[spot] == index then at = spot break end
        end
        local choices = units[index].choices
        local old = camps[index]
        local new = floor(random() * (#choices - 1)) + 1
        if new >= old then new = new + 1 end
        local before, after = chosen[current[at - 1]], chosen[current[at + 1]]
        local mask = masks[at]
        local change = leg(before, choices[new], mask) + choices[new].seconds
            - leg(before, choices[old], mask) - choices[old].seconds
        if after then
            mask = masks[at + 1]
            change = change + leg(choices[new], after, mask) - leg(choices[old], after, mask)
        end
        local limit = allowed()
        if change - weight * left > limit then return end
        camps[index] = new
        local behind = leftBehind(route, current, place, camps)
        if change + weight * (behind - left) > limit then
            camps[index] = old
            return
        end
        chosen[index] = choices[new]
        total, left = total + change, behind
    end

    -- Writes the changed stretch to `trial`. `turned` runs the block backwards.
    local function arrange(from, to, length, turned)
        local stop = from + length - 1
        for offset = 0, length - 1 do
            trial[to + offset] = turned and current[stop - offset] or current[from + offset]
        end
        if to < from then
            for at = to, from - 1 do trial[at + length] = current[at] end
        elseif to > from then
            for at = stop + 1, to + length - 1 do trial[at - length] = current[at] end
        end
    end
    -- Moving a flight master can change every leg of the stretch.
    local function changeOf(first, last)
        local change, mask = 0, masks[first]
        local old = chosen[current[first - 1]]
        local new = old
        for at = first, last do
            local oldNext, newNext = chosen[current[at]], chosen[trial[at]]
            change = change + leg(new, newNext, mask) - leg(old, oldNext, masks[at])
            mask = mask + units[trial[at]].bit
            old, new = oldNext, newNext
        end
        local after = chosen[current[last + 1]]
        if after then change = change + leg(new, after, mask) - leg(old, after, mask) end
        return change
    end

    local function moveBlock()
        local length = floor(random() * (random() < 0.3 and 12 or 3)) + 1
        if length > span then return end
        local from = low + floor(random() * (span - length + 1))
        local to = low + floor(random() * (span - length + 1))
        local turned = length > 1 and random() < 0.25
        if from == to and not turned then return end
        local stop = from + length - 1
        local first, last = from < to and from or to, (from > to and from or to) + length - 1
        local learning = false
        if learns then
            for at = from, stop do
                if units[current[at]].bit > 0 then learning = true break end
            end
        end
        local change
        if learning then
            arrange(from, to, length, turned)
            change = changeOf(first, last)
        else
            -- The flight points on the way differ only for the block itself.
            local oldHead, oldTail = chosen[current[from]], chosen[current[stop]]
            local head, tail = oldHead, oldTail
            if turned then head, tail = tail, head end
            local before, after = chosen[current[from - 1]], chosen[current[stop + 1]]
            local oldMask, newMask = masks[from], masks[from]
            if from == to then
                change = leg(before, head, oldMask) - leg(before, oldHead, oldMask)
                if after then change = change + leg(tail, after, oldMask) - leg(oldTail, after, oldMask) end
            else
                local left, right
                if to < from then
                    left, right = chosen[current[to - 1]], chosen[current[to]]
                    newMask = masks[to]
                else
                    left, right = chosen[current[to + length - 1]], chosen[current[to + length]]
                    newMask = masks[to + length]
                end
                change = leg(left, head, newMask) - leg(before, oldHead, oldMask)
                if after then change = change + leg(before, after, oldMask) - leg(oldTail, after, oldMask) end
                if right then change = change + leg(tail, right, newMask) - leg(left, right, newMask) end
            end
            if turned or oldMask ~= newMask then
                for at = from, stop - 1 do
                    local one, two = chosen[current[at]], chosen[current[at + 1]]
                    change = change - leg(one, two, oldMask)
                        + (turned and leg(two, one, newMask) or not turned and leg(one, two, newMask))
                end
            end
        end
        local limit = allowed()
        if change - weight * left > limit then return end

        -- Only the units that trade places can break a wait.
        if to < from then
            for at = to, from - 1 do
                local passed = current[at]
                for inner = from, stop do
                    if waitsFor[current[inner]][passed] then return end
                end
            end
        elseif to > from then
            for at = stop + 1, to + length - 1 do
                local wants = waitsFor[current[at]]
                for inner = from, stop do
                    if wants[current[inner]] then return end
                end
            end
        end
        if turned then
            for at = from, stop - 1 do
                for later = at + 1, stop do
                    if waitsFor[current[later]][current[at]] then return end
                end
            end
        end

        if not learning then arrange(from, to, length, turned) end
        local filled = over
        if route.tight then
            for at = 1, first - 1 do trial[at] = current[at] end
            for at = last + 1, size do trial[at] = current[at] end
            filled = overfull(route, trial)
            if filled > over then return end
        end
        for at = first, last do
            saved[at] = current[at]
            current[at] = trial[at]
            place[trial[at]] = at
        end
        local behind = leftBehind(route, current, place, camps)
        if change + weight * (behind - left) > limit then
            for at = first, last do
                current[at] = saved[at]
                place[saved[at]] = at
            end
            return
        end
        if learns then
            for at = first, last do masks[at + 1] = masks[at] + units[current[at]].bit end
        end
        over = filled
        total, left = total + change, behind
    end

    for round = 1, rounds do
        if round % 100 == 0 then
            ns.TourPause()
            if route.report then route.report(100) end
        end
        if #movable > 0 and random() < 0.15 then swapCamp() else moveBlock() end
        if total + LEFT_SECONDS * left + FULL_SECONDS * over < best - 0.001 then remember() end
        heat = heat * cooling
        weight = weight + rise
    end
    return bestOrder, bestCamps
end

-- Writes the order back as a step list. Steps without a map point come right
-- before the first step that waits for them.
local function writeRoute(route, order)
    local result, placed = {}, {}
    local isLoose = {}
    for _, stop in ipairs(route.loose) do isLoose[stop] = true end
    local function emit(stop)
        if placed[stop] then return end
        placed[stop] = true
        for _, earlier in ipairs(route.waits(stop)) do
            if isLoose[earlier] then emit(earlier) end
        end
        result[#result + 1] = stop
    end
    -- An instance without a door on the map, such as a battleground: what can be
    -- done in there comes first while the character is inside.
    if route.here then
        for _, stop in ipairs(route.loose) do
            if stop.dungeonInside == route.here then
                local free = true
                for _, earlier in ipairs(route.waits(stop)) do
                    if not placed[earlier] then free = false break end
                end
                if free then emit(stop) end
            end
        end
    end
    for _, index in ipairs(order) do
        local unit = route.units[index]
        for _, stop in ipairs(unit.stops) do
            for _, earlier in ipairs(route.waits(stop)) do
                if isLoose[earlier] then emit(earlier) end
            end
        end
        for _, stop in ipairs(unit.stops) do emit(stop) end
    end
    for _, stop in ipairs(route.loose) do emit(stop) end
    for _, stop in ipairs(route.rest) do result[#result + 1] = stop end
    return result
end

local PROBE_FIELDS = {
    "areaId", "x", "y", "sourceName", "hidden", "waitSeconds", "exitAreaId", "exitX", "exitY", "internalSeconds",
}

local function applyChoice(stop, choice)
    if choice.probe then
        for _, field in ipairs(PROBE_FIELDS) do stop[field] = choice.probe[field] end
        return
    end
    stop.areaId, stop.x, stop.y = choice.entry.areaId, choice.entry.x, choice.entry.y
    if stop.visitKey == "auction" and ns.ZoneName then
        local zone = ns.ZoneName(stop.areaId)
        if type(zone) == "string" and zone ~= "" and zone ~= "No zone" then
            stop.text = zone
            stop.stepKey = nil
        end
    end
end

-- A quick look decides whether a visit is worth a full search without it.
local LATER_SLACK = 300
-- A visit only waits for a later step this close to it.
local NEAR_SECONDS = 240

-- The whole trip, today's route and the later steps behind it.
local function tripReader(cost, flights)
    return function(points)
        local total, left, mask = 0, nil, flights.start
        for _, point in ipairs(points) do
            ns.TourPause()
            local seconds = math.min(cost(left, point.entry), UNREACHABLE)
            total = total + flights.leg(left, point.entry, mask, seconds) + point.seconds
            if point.bit > 0 and not flights.has(mask, point.bit) then mask = mask + point.bit end
            left = point.exit
        end
        return total
    end
end

-- Steps behind the open route that will come up later, in their order. What waits
-- for a skipped step may never come up, so it does not count.
local function laterPoints(steps)
    local waits = ns.StepWaits(steps)
    local dead = {}
    local function stuck(stop)
        if dead[stop] == nil then
            dead[stop] = false
            if stop.skipped or stop.aside then
                dead[stop] = true
            else
                for _, earlier in ipairs(waits(stop)) do
                    if stuck(earlier) then dead[stop] = true break end
                end
            end
        end
        return dead[stop]
    end
    local points = {}
    for _, stop in ipairs(steps) do
        if stop.parked and stop.kind ~= "visit" and not stop.dungeonInside
            and ns.HasTourPoint(stop) and not stuck(stop) then
            local spot = { areaId = stop.areaId, x = stop.x, y = stop.y }
            points[#points + 1] = { entry = spot, exit = ns.LeavePoint(stop) or spot, seconds = 0, stop = stop, bit = 0 }
        end
    end
    return points
end

local function routePoints(found, without)
    local points = {}
    for _, index in ipairs(found.order) do
        local unit = found.route.units[index]
        if unit.lead ~= without then
            local choice = unit.choices[found.pick[index]]
            points[#points + 1] = {
                entry = choice.entry,
                exit = choice.exit,
                seconds = choice.seconds,
                bit = unit.bit,
            }
        end
    end
    return points
end

local function join(points, later)
    local all = {}
    for _, point in ipairs(points) do all[#all + 1] = point end
    for _, point in ipairs(later) do all[#all + 1] = point end
    return all
end

-- The best place for a visit among the later steps. Returns the later list with the
-- visit in it and the seconds of the whole trip, or nil when no later step leads there.
local function placeLater(points, later, visit, bit, cost, trip)
    local places = type(visit.places) == "table" and visit.places[1] and visit.places or { visit }
    local tries = {}
    for _, place in ipairs(places) do
        local spot = { areaId = place.areaId, x = place.x, y = place.y }
        local left = points[#points] and points[#points].exit or nil
        for at = 1, #later + 1 do
            ns.TourPause()
            local right = later[at]
            local before = cost(left, spot)
            local after = right and cost(spot, right.entry) or math.huge
            if (at > 1 and before <= NEAR_SECONDS) or after <= NEAR_SECONDS then
                local detour = right and before + after - cost(left, right.entry) or before
                tries[#tries + 1] = { at = at, spot = spot, detour = detour }
            end
            left = right and right.exit or left
        end
    end
    table.sort(tries, function(a, b)
        if a.detour ~= b.detour then return a.detour < b.detour end
        return a.at < b.at
    end)
    local best, bestTotal
    for index = 1, math.min(6, #tries) do
        local try = tries[index]
        local list = {}
        for _, point in ipairs(later) do list[#list + 1] = point end
        table.insert(list, try.at, {
            entry = try.spot, exit = try.spot, seconds = 0, stop = visit, bit = bit,
        })
        local total = trip(join(points, list))
        if not bestTotal or total < bestTotal - 0.001 then best, bestTotal = list, total end
    end
    return best, bestTotal
end

-- The best order for the open steps of this list, or nil when there is nothing to order.
local function solve(steps, player, cost, pinKey, released, flights, report)
    local route = readRoute(steps, player, pinKey, false, released)
    if not route or #route.units == 0 then return nil end
    local leg = legReader(route, cost, flights)
    readPlaces(route, leg)
    local size = #route.units
    local rounds = math.max(10000, size * 5000)
    local passes = 6
    local done, all = 0, rounds * (passes + 0.5)
    route.report = function(count)
        done = done + count
        report(math.min(1, done / all))
    end

    local former = formerOrder(route, leg)
    -- The best camps for an order, without leaving more behind for them.
    local function settle(list, camps)
        local found = chooseCamps(route, leg, list)
        local value = rate(route, leg, list, found)
        if camps then
            local other = rate(route, leg, list, camps)
            if other < value then return camps, other end
        end
        return found, value
    end
    local formerPick, formerTotal
    if former then formerPick, formerTotal = settle(former) end

    local order = former or route.order
    local pick, total = settle(order)
    local function try(list, camps)
        if route.tight and overfull(route, list) > overfull(route, order) then return false end
        local settled, settledTotal = settle(list, camps)
        if settledTotal >= total - 0.001 then return false end
        order, pick, total = list, settled, settledTotal
        return true
    end
    if size > 1 then
        try(gather(route, order, pick))
        local start, startPick = order, pick
        local heat = 0
        local left, masks = nil, masksOf(route, start)
        for at, index in ipairs(start) do
            local right = route.units[index].choices[startPick[index]]
            heat = heat + math.min(leg(left, right, masks[at]), 1800)
            left = right
        end
        heat = math.max(10, heat / size * 0.6)
        local idle = 0
        for pass = 1, passes do
            if idle >= 3 then break end
            idle = idle + 1
            if try(anneal(route, leg, start, startPick, rounds, heat, 7919 * pass)) then idle = 0 end
        end
        -- A cool pass around the winner picks up what the hot ones left behind.
        try(gather(route, order, pick))
        try(anneal(route, leg, order, pick, math.floor(rounds / 2), math.max(5, heat * 0.1), 104729))
    end
    if former and formerTotal <= total + math.max(KEEP_SECONDS, total * KEEP_SHARE) then
        order, pick = former, formerPick
    end
    return { route = route, order = order, pick = pick, leg = leg }
end

-- A utility stop can wait for quests that lead to the same place later on. Both ways
-- are worked out over the whole trip, and the shorter one stands.
-- At a place the route leads to anyway, it is done there and does not wait.
local function deferVisits(best, steps, player, cost, pinKey, former, flights, report)
    local later = laterPoints(steps)
    if #later == 0 then return best, later end
    local visits, work = {}, 0
    local onWay, bits = {}, {}
    local function pass(near)
        for _, other in ipairs(near or {}) do onWay[other] = true end
    end
    pass(best.route.near)
    for index, unit in ipairs(best.route.units) do
        if unit.lead.kind ~= "visit" then pass(unit.choices[best.pick[index]].near) end
    end
    for _, town in ipairs(best.route.towns) do
        if town.here then onWay[town.unit] = true end
        for _, other in ipairs(town) do
            if best.route.units[other].lead.kind ~= "visit" then onWay[town.unit] = true end
        end
    end
    for index, unit in ipairs(best.route.units) do
        local stop = unit.lead
        bits[stop] = unit.bit
        if ns.CanWait(stop) and ns.StepKey(stop) ~= pinKey and not onWay[index] then
            visits[#visits + 1] = stop
        elseif stop.kind ~= "visit" then
            work = work + 1
        end
    end
    -- With nothing else to do now, the visit is the next thing to do.
    if work == 0 or #visits == 0 then return best, later end
    local trip = tripReader(cost, flights)
    local waiting = {}
    for turn, visit in ipairs(visits) do
        report(turn / (#visits + 1), 0)
        local now = trip(join(routePoints(best), later))
        local _, quick = placeLater(routePoints(best, visit), later, visit, bits[visit], cost, trip)
        if quick and quick < now + LATER_SLACK then
            local list = {}
            for _, stop in ipairs(steps) do
                if stop ~= visit and not waiting[stop] then list[#list + 1] = stop end
            end
            local other = solve(list, player, cost, pinKey, former, flights, function(share)
                report(turn / (#visits + 1), share / (#visits + 1))
            end)
            if other then
                local placed, total = placeLater(routePoints(other), later, visit, bits[visit], cost, trip)
                -- The estimates are not exact, so a detour right now has to be clearly shorter.
                -- A visit that already stands in the route stays there on the same terms.
                local stands = not former[visit] and type(ns.routeMemory) == "table"
                    and ns.routeMemory[ns.StepKey(visit)]
                local margin = stands and KEEP_SECONDS or -KEEP_SECONDS
                if total < now - margin - 0.001 then
                    best, later = other, placed
                    waiting[visit] = true
                end
            end
        end
    end
    return best, later
end

-- The best route found for this list. Runs inside the tour's coroutine, and only
-- touches the steps once everything is settled.
function ns.FindRoute(steps, player, cost, pinKey)
    -- Visits that wait for later quests are looked at again every time.
    local former = {}
    for _, stop in ipairs(steps) do
        if ns.CanWait(stop) and stop.later and stop.parked then former[stop] = stop.later end
    end
    local flights = ns.FlightReader(cost, worldSpot, player)
    local best = solve(steps, player, cost, pinKey, former, flights, function(share)
        ns.tourProgress = math.min(0.99, share * 0.6)
    end)
    if not best then return steps end
    local later
    best, later = deferVisits(best, steps, player, cost, pinKey, former, flights, function(base, share)
        ns.tourProgress = math.min(0.99, 0.6 + 0.4 * (base + share))
    end)
    local route, order, pick, leg = best.route, best.order, best.pick, best.leg

    -- The walk inside each farm is measured now, while the guide still stands.
    for index, unit in ipairs(route.units) do
        local choice = unit.choices[pick[index]]
        if choice.probe then ns.MeasureHidden(choice.probe, cost) end
    end
    local legs, left, masks = {}, nil, masksOf(route, order)
    for at, index in ipairs(order) do
        local right = route.units[index].choices[pick[index]]
        legs[index] = leg(left, right, masks[at])
        left = right
    end
    for _, stop in ipairs(steps) do stop.later = nil end
    for stop in pairs(former) do stop.parked = nil end
    for index, point in ipairs(later) do
        local stop = point.stop
        if stop.kind == "visit" then
            applyChoice(stop, { entry = point.entry })
            stop.travelSeconds = nil
            stop.parked = true
            -- The quest step next to it says where the visit belongs.
            for after = index + 1, #later do
                if later[after].stop.kind ~= "visit" then
                    stop.later = { key = ns.StepKey(later[after].stop) }
                    break
                end
            end
            for before = index - 1, 1, -1 do
                if stop.later then break end
                if later[before].stop.kind ~= "visit" then
                    stop.later = { key = ns.StepKey(later[before].stop), after = true }
                end
            end
            route.rest[#route.rest + 1] = stop
        end
    end
    for index, unit in ipairs(route.units) do
        if not unit.dungeonId then applyChoice(unit.lead, unit.choices[pick[index]]) end
        for _, stop in ipairs(unit.stops) do stop.travelSeconds = nil end
        if legs[index] < UNREACHABLE then unit.stops[1].travelSeconds = legs[index] end
    end
    return ns.PlaceDungeonRuns(ns.PlaceLaterVisits(writeRoute(route, order)))
end

-- Remembers the finished order, so the next rebuild can start from it.
function ns.RememberRoute(steps)
    local memory = {}
    for rank, stop in ipairs(steps or {}) do
        if openStep(stop) then
            local key = ns.StepKey(stop)
            if not memory[key] then
                memory[key] = { rank = rank, spot = { areaId = stop.areaId, x = stop.x, y = stop.y } }
            end
        end
    end
    ns.routeMemory = memory
    local later = {}
    for _, stop in ipairs(steps or {}) do
        if stop.later and stop.parked then later[stop.visitKey] = stop.later end
    end
    ns.laterVisits = later
end

-- A rebuild shows the former order right away. Otherwise the list would jump to a
-- rough order and back again while the route is being worked out.
function ns.RestoreRoute(steps, player, pinKey)
    if type(ns.routeMemory) ~= "table" then return steps end
    local route = readRoute(steps, player, pinKey, true)
    if not route or #route.units < 2 then return steps end
    local leg = legReader(route, function(from, to) return ns.CheapTravel(player, from, to) end)
    local order = formerOrder(route, leg)
    if not order then return steps end
    for _, unit in ipairs(route.units) do
        local stop = unit.lead
        local entry = stop.kind == "objective" and ns.routeMemory[ns.StepKey(stop)]
        if entry and type(entry.spot.x) == "number" then
            ns.HiddenTour(stop, entry.spot)
        end
    end
    return ns.PlaceDungeonRuns(writeRoute(route, order))
end
