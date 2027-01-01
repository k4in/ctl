local _, ns = ...

-- Flight paths. Shortest Path only flies between points the character already has, so
-- the guide works out on its own what a flight master on the way will open up.

-- Flight master NPC -> flight point, and the points each one has a direct flight to.
-- Source: Shortest Path Forever (client tables TaxiNodes and TaxiPath, build 1.60.1).
-- The two Mount Hyjal masters are left out, their points could not be told apart.
local NODE = {
    [352] = 2, -- Dungar Longdrink, Stormwind
    [523] = 4, -- Thor, Sentinel Hill
    [931] = 5, -- Ariena Stormfeather, Lakeshire
    [1573] = 6, -- Gryth Thurden, Ironforge
    [1571] = 7, -- Shellei Brondir, Menethil Harbor
    [1572] = 8, -- Thorgrum Borrelson, Thelsamar
    [2226] = 10, -- Karos Razok, The Sepulcher
    [4551] = 11, -- Michael Garrett, Undercity
    [2409] = 12, -- Felicia Maline, Darkshire
    [2389] = 13, -- Zarise, Tarren Mill
    [2432] = 14, -- Darla Harris, Southshore
    [2835] = 16, -- Cedrik Prose, Refuge Pointe
    [2851] = 17, -- Urda, Hammerfall
    [2858] = 18, -- Gringer, Booty Bay
    [2859] = 19, -- Gyll, Booty Bay
    [1387] = 20, -- Thysta, Grom'gol
    [2861] = 21, -- Gorrik, Kargath
    [2995] = 22, -- Tal, Thunder Bluff
    [3310] = 23, -- Doras, Orgrimmar
    [3615] = 25, -- Devrak, Crossroads
    [3841] = 26, -- Caylais Moonfeather, Auberdine
    [3838] = 27, -- Vesprystus, Rut'theran Village
    [4267] = 28, -- Daelyshia, Astranaar
    [4312] = 29, -- Tharm, Sun Rock Retreat
    [4317] = 30, -- Nyse, Freewind Post
    [4319] = 31, -- Thyssiana, Thalanaar
    [4321] = 32, -- Baldruc, Theramore
    [4407] = 33, -- Teloren, Stonetalon Peak
    [6706] = 37, -- Baritanas Skyriver, Nijel's Point
    [6726] = 38, -- Thalon, Shadowprey Village
    [7823] = 39, -- Bera Stonehammer, Gadgetzan
    [7824] = 40, -- Bulkrek Ragefist, Gadgetzan
    [8019] = 41, -- Fyldren Moonfeather, Feathermoon
    [8020] = 42, -- Shyn, Camp Mojache
    [8018] = 43, -- Guthrum Thunderfist, Aerie Peak
    [8610] = 44, -- Kroum, Valormok
    [8609] = 45, -- Alexandra Constantine, Nethergarde Keep
    [11900] = 48, -- Brakkar, Bloodvenom Post
    [10897] = 49, -- Sindrayl, Moonglade
    [11138] = 52, -- Maethrya, Everlook
    [11139] = 53, -- Yugrek, Everlook
    [11899] = 55, -- Shardi, Brackenwall Village
    [6026] = 56, -- Breyk, Stonard
    [11901] = 58, -- Andruk, Zoram'gar Outpost
    [12616] = 61, -- Vhulgra, Splintertree Post
    [12577] = 64, -- Jarrodenus, Talrendis Point
    [12578] = 65, -- Mishellena, Talonbranch Glade
    [12596] = 66, -- Bibilfaz Featherwhistle, Chillwind Camp
    [12617] = 67, -- Khaelyn Steelwing, Light's Hope Chapel
    [12636] = 68, -- Georgia, Light's Hope Chapel
    [12740] = 69, -- Faustron, Moonglade
    [13177] = 70, -- Vahgruk, Flame Crest
    [2299] = 71, -- Borgus Stoutarm, Morgan's Vigil
    [15178] = 72, -- Runk Windtamer, Cenarion Hold
    [15177] = 73, -- Cloud Skydancer, Cenarion Hold
    [2941] = 74, -- Lanie Reed, Thorium Point
    [3305] = 75, -- Grisha, Thorium Point
    [4314] = 76, -- Gorkas, Revantusk Village
    [10378] = 77, -- Omusa Thunderhorn, Camp Taurajo
    [10583] = 79, -- Gryfe, Marshal's Refuge
    [16227] = 80, -- Bragok, Ratchet
    [255993] = 3203, -- Grakna, Rog'mar
    [257087] = 3276, -- Gretchen Mayberry, Farholde Keep
}
local LINKS = {
    [2] = { 4, 5, 6, 12, 19, 45, 71 },
    [4] = { 2, 5, 12, 19 },
    [5] = { 2, 4, 12, 71, 3276 },
    [6] = { 2, 7, 8, 14, 16, 43, 66, 67, 74 },
    [7] = { 6, 8, 14, 16 },
    [8] = { 6, 7, 16, 3276 },
    [10] = { 11, 13 },
    [11] = { 10, 13, 17, 21, 68, 76 },
    [12] = { 2, 4, 5, 19, 45 },
    [13] = { 10, 11, 17, 76 },
    [14] = { 6, 7, 16, 43, 66 },
    [16] = { 6, 7, 8, 14, 43 },
    [17] = { 11, 13, 21, 76, 3203 },
    [18] = { 20, 21, 56 },
    [19] = { 2, 4, 12 },
    [20] = { 18, 21, 56 },
    [21] = { 11, 17, 18, 20, 56, 70, 75, 3203 },
    [22] = { 23, 25, 29, 30, 38, 40, 42, 44, 55, 77 },
    [23] = { 22, 25, 40, 44, 48, 53, 55, 61 },
    [25] = { 22, 23, 29, 30, 40, 42, 44, 48, 55, 58, 61, 77, 80 },
    [26] = { 27, 28, 32, 33, 37, 41, 49, 64, 65 },
    [27] = { 26 },
    [28] = { 26, 33, 64 },
    [29] = { 22, 25, 38 },
    [30] = { 22, 25, 40, 42, 77 },
    [31] = { 32, 39, 41 },
    [32] = { 26, 31, 37, 39, 64, 80 },
    [33] = { 26, 28, 37 },
    [37] = { 26, 32, 33, 41 },
    [38] = { 22, 29, 42 },
    [39] = { 31, 32, 73, 79 },
    [40] = { 22, 23, 25, 30, 42, 55, 72, 79 },
    [41] = { 26, 31, 37, 73 },
    [42] = { 22, 25, 30, 38, 40, 72 },
    [43] = { 6, 14, 16, 66, 67 },
    [44] = { 22, 23, 25, 48, 53, 61 },
    [45] = { 2, 12, 71 },
    [48] = { 23, 25, 44, 53, 69 },
    [49] = { 26, 52, 65 },
    [52] = { 49, 64, 65 },
    [53] = { 23, 44, 48, 69 },
    [55] = { 22, 23, 25, 40 },
    [56] = { 18, 20, 21, 70, 3203 },
    [58] = { 25, 61 },
    [61] = { 23, 25, 44, 58 },
    [64] = { 26, 28, 32, 52, 65, 80 },
    [65] = { 26, 49, 52, 64 },
    [66] = { 6, 14, 43, 67 },
    [67] = { 6, 43, 66 },
    [68] = { 11, 76 },
    [69] = { 48, 53 },
    [70] = { 21, 56, 75, 3203 },
    [71] = { 2, 5, 45, 74, 3276 },
    [72] = { 40, 42, 79 },
    [73] = { 39, 41, 79 },
    [74] = { 6, 71 },
    [75] = { 21, 70 },
    [76] = { 11, 13, 17, 68 },
    [77] = { 22, 25, 30 },
    [79] = { 39, 40, 72, 73 },
    [80] = { 25, 32, 64 },
    [3203] = { 17, 21, 56, 70 },
    [3276] = { 5, 8, 71 },
}

-- Seconds in the air per yard between two points. The median of the flights above.
local SECONDS_PER_YARD = 0.046
local YARDS_PER_SECOND = 7
-- Shorter legs than this are walked anyway.
local SHORT_LEG = 90

local function spfKnown()
    local saved = type(ShortestPathForeverCharDB) == "table" and ShortestPathForeverCharDB.taxi or nil
    return type(saved) == "table" and saved or {}
end

-- A new point is learned by talking, but Shortest Path only hears of it when the
-- flight map opens. Until then the guide keeps its own note.
local function ownKnown()
    local db = ns.ready and ns.CharDB() or nil
    return db and type(db.flights) == "table" and db.flights or {}
end

function ns.FlightKnown(npcId)
    local node = NODE[npcId]
    return node ~= nil and (spfKnown()[node] == true or ownKnown()[node] == true)
end

function ns.LearnFlight(npcId)
    local node = NODE[npcId]
    if not node or not ns.ready then return end
    local db = ns.CharDB()
    if type(db.flights) ~= "table" then db.flights = {} end
    db.flights[node] = true
end

-- Travel times hold for the flight points the character had when they were asked.
local knownMark
function ns.CheckFlights()
    local list = {}
    for node, on in pairs(spfKnown()) do
        if on == true then list[#list + 1] = node end
    end
    table.sort(list)
    local mark = table.concat(list, ",")
    if mark == knownMark then return false end
    local changed = knownMark ~= nil
    knownMark = mark
    if changed then ns.travelCache = nil end
    return changed
end

-- Reads travel time with flight points the route picks up on its way. A set of such
-- points is a number, one bit for each, so it is cheap to carry along an order.
-- `cost` asks Shortest Path, which already knows the points the character has.
function ns.FlightReader(cost, worldSpot, player)
    local places, known = {}, {}
    for _, master in ipairs(ns.FlightMasters()) do
        local node = NODE[master.npcId]
        if node and not places[node] then
            local continent, x, y = worldSpot(master)
            if continent then
                places[node] = {
                    node = node, continent = continent, x = x, y = y,
                    spot = { areaId = master.areaId, x = master.x, y = master.y },
                }
            end
        end
    end
    for node, on in pairs(spfKnown()) do
        if on == true then known[node] = true end
    end
    local reader = { start = 0 }
    local bits, count = {}, 0

    -- The bit of a flight master the character does not have yet, or 0.
    function reader.bit(npcId)
        local node = NODE[npcId]
        if not node or not places[node] or known[node] then return 0 end
        if not bits[node] then
            bits[node] = 2 ^ count
            count = count + 1
        end
        return bits[node]
    end
    function reader.has(mask, bit)
        return bit == 0 or math.floor(mask / bit) % 2 == 1
    end

    local networks = {}
    local function network(mask)
        local found = networks[mask]
        if found then return found end
        found = { usable = {}, air = {} }
        for node, place in pairs(places) do
            if known[node] or (bits[node] and reader.has(mask, bits[node])) then found.usable[node] = place end
        end
        networks[mask] = found
        return found
    end

    -- Flight time from one point to every other, only over points that can be used.
    local function airFrom(net, start)
        local times = net.air[start]
        if times then return times end
        times = { [start] = 0 }
        net.air[start] = times
        local done = {}
        while true do
            local node, least
            for other, value in pairs(times) do
                if not done[other] and (not least or value < least or (value == least and other < node)) then
                    node, least = other, value
                end
            end
            if not node then return times end
            done[node] = true
            local from = net.usable[node]
            for _, other in ipairs(LINKS[node] or {}) do
                local to = net.usable[other]
                if to and to.continent == from.continent then
                    local value = least + math.sqrt((to.x - from.x) ^ 2 + (to.y - from.y) ^ 2) * SECONDS_PER_YARD
                    if not times[other] or value < times[other] then times[other] = value end
                end
            end
        end
    end

    -- Every flight point on the continent of a spot, the closest first, with the
    -- travel time there and back once it was needed.
    local around = {}
    local function near(spot)
        local list = around[spot]
        if list then return list end
        list = {}
        around[spot] = list
        local continent, x, y = worldSpot(spot)
        if not continent then return list end
        for _, place in pairs(places) do
            if place.continent == continent then
                list[#list + 1] = { place = place, gap = math.sqrt((place.x - x) ^ 2 + (place.y - y) ^ 2) }
            end
        end
        table.sort(list, function(a, b)
            if a.gap ~= b.gap then return a.gap < b.gap end
            return a.place.node < b.place.node
        end)
        return list
    end
    -- The two closest ones that can be used.
    local function closest(net, spot)
        local first
        for _, entry in ipairs(near(spot)) do
            if net.usable[entry.place.node] then
                if first then return first, entry end
                first = entry
            end
        end
        return first, nil
    end

    -- `walked` is the time without the new points. No `from` is the character.
    function reader.leg(from, to, mask, walked)
        if mask == 0 or walked <= SHORT_LEG then return walked end
        local net, plain = network(mask), network(0)
        local best = walked
        local function fly(left, right)
            if not left or not right or left.place == right.place then return end
            local a, b = left.place.node, right.place.node
            local air = airFrom(net, a)[b]
            if not air or (left.gap + right.gap) / (2 * YARDS_PER_SECOND) + air >= best then return end
            -- Shortest Path has flown this one already when no new point is part of it.
            if plain.usable[a] and plain.usable[b] then
                local old = airFrom(plain, a)[b]
                if old and air >= old - 1 then return end
            end
            left.there = left.there or cost(from, left.place.spot)
            if left.there + air >= best then return end
            right.back = right.back or cost(right.place.spot, to)
            best = math.min(best, left.there + air + right.back)
        end
        local leftOne, leftTwo = closest(net, from or player)
        local rightOne, rightTwo = closest(net, to)
        fly(leftOne, rightOne)
        fly(leftOne, rightTwo)
        fly(leftTwo, rightOne)
        fly(leftTwo, rightTwo)
        return best
    end

    for node in pairs(ownKnown()) do
        if places[node] and not known[node] then
            bits[node] = 2 ^ count
            count = count + 1
            reader.start = reader.start + bits[node]
        end
    end
    return reader
end
