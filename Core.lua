local addonName, ns = ...

ns.addonName = addonName
ns.TITLE = "Clear the Log"

-- One or two letters match almost everything, so the lists stay unfiltered.
function ns.SearchText(text)
    if type(text) ~= "string" then return "" end
    text = text:match("^%s*(.-)%s*$") or ""
    if #text < 3 then return "" end
    return text
end
ns.ROUTE_STEPS = 5

-- Mainline hands addons opaque secret values. Comparing or storing them as
-- table keys throws. Anything secret becomes nil and the caller skips it.
function ns.Plain(value)
    if issecretvalue and issecretvalue(value) then return nil end
    return value
end

local function countNumber(value)
    value = ns.Plain(value)
    if type(value) == "number" then return value end
    if type(value) ~= "string" then return nil end
    return tonumber(value)
end

-- Forever writes the live count in front of the objective ("3/10 Boars").
-- Classic writes it at the end ("Boars: 3/10"). The last fraction is the
-- progress; an earlier one belongs to the instruction ("Use the 2/2 mixture: 1/5").
function ns.CountInText(text)
    text = ns.Plain(text)
    if type(text) ~= "string" or text == "" then return nil, nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    local got, need
    for fulfilled, required in text:gmatch("(%d+)%s*/%s*(%d+)") do
        got, need = tonumber(fulfilled), tonumber(required)
    end
    if not got or not need then return nil, nil end
    return got, need
end

-- The number field stays at 0 until the objective finishes. Keep whichever
-- source is further along, and never let a stale "0/10" replace a higher count.
function ns.MergeProgress(got, need, ...)
    if type(got) ~= "number" then got = nil end
    if type(need) ~= "number" then need = nil end
    for index = 1, select("#", ...) do
        local parsedGot, parsedNeed = ns.CountInText(select(index, ...))
        if parsedGot and (got == nil or parsedGot > got) then
            got = parsedGot
            if parsedNeed and parsedNeed > 0 then need = parsedNeed end
        elseif (need == nil or need < 1) and parsedNeed and parsedNeed > 0 then
            need = parsedNeed
        end
    end
    return got, need
end

local function objectiveWords(text)
    text = ns.Plain(text)
    if type(text) ~= "string" then return "" end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    text = text:lower()
    text = text:gsub("%s*:%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*：%s*%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("%s*%(%s*%d+%s*/%s*%d+%s*%)%s*$", "")
    text = text:gsub("%s+%d+%s*/%s*%d+%s*$", "")
    text = text:gsub("^%s*%d+%s*/%s*%d+%s+", "")
    text = text:gsub("%s+", " ")
    return (text:match("^%s*(.-)%s*$")) or ""
end

local function sameObjective(a, b)
    local left, right = objectiveWords(a), objectiveWords(b)
    if left == "" or right == "" then return false end
    if left == right then return true end
    if #left >= 6 and #right >= 6 and (left:find(right, 1, true) or right:find(left, 1, true)) then
        return true
    end
    return false
end

-- Leaderboard text is a second copy of the same row. Ignore it when it belongs
-- to a different objective, so a wrong log index cannot raise this count.
local function leaderLine(objIndex, logIndex, objectiveText)
    if type(GetQuestLogLeaderBoard) ~= "function" then return nil end
    local ok, text = pcall(GetQuestLogLeaderBoard, objIndex, logIndex)
    if not ok then return nil end
    text = ns.Plain(text)
    if type(text) ~= "string" or text == "" then return nil end
    if objectiveWords(objectiveText) ~= "" and not sameObjective(objectiveText, text) then
        return nil
    end
    return text
end

function ns.Band(a, b)
    if type(a) ~= "number" or type(b) ~= "number" then return 0 end
    local result, bitValue, guard = 0, 1, 0
    while (a > 0 or b > 0) and guard < 54 do
        if a % 2 >= 1 and b % 2 >= 1 then result = result + bitValue end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        bitValue = bitValue * 2
        guard = guard + 1
    end
    return result
end

-- Runs fn and hands a Lua error to the client's error handler. `reset` clears the
-- caller's own flags first, so one failed paint cannot leave a window dead.
function ns.Guarded(fn, reset)
    return function(...)
        local args, count = { ... }, select("#", ...)
        xpcall(function() fn(unpack(args, 1, count)) end, function(message)
            if reset then reset() end
            ns.ReportError(message)
        end)
    end
end

function ns.ReportError(message)
    local handler = type(geterrorhandler) == "function" and geterrorhandler() or nil
    if type(handler) == "function" then handler(message) end
end

function ns.Say(message)
    print("|cffd4b44aClear the Log:|r " .. tostring(message))
end

function ns.PlayerLevel()
    if type(UnitLevel) ~= "function" then return nil end
    local ok, value = pcall(UnitLevel, "player")
    if not ok then return nil end
    value = ns.Plain(value)
    if type(value) == "number" and value > 0 then return value end
    return nil
end

-- How many levels below the player a quest stays green. The client knows the
-- real range; 5 is the low-level classic value when no API answers.
local greenLevel, greenRange
function ns.GreenRange()
    local player = ns.PlayerLevel()
    if type(player) == "number" and player > 0 and greenLevel == player and type(greenRange) == "number" then
        return greenRange
    end
    local function call(fn, arg)
        if type(fn) ~= "function" then return nil end
        local ok, value = pcall(fn, arg)
        if not ok then return nil end
        value = ns.Plain(value)
        if type(value) == "number" and value >= 0 then return value end
    end
    local questLog = C_QuestLog
    local value = call(questLog and questLog.GetTrivialRange)
        or call(UnitQuestTrivialLevelRange, "player")
        or call(GetQuestGreenRange)
        or 5
    if type(player) == "number" and player > 0 then
        greenLevel = player
        greenRange = value
    end
    return value
end

-- Standard quest colors from the gap to the player: red, orange, yellow, green, gray.
function ns.LevelTone(level)
    if type(level) ~= "number" or level <= 0 then return nil end
    local player = ns.PlayerLevel()
    if type(player) ~= "number" or player <= 0 then return 1, 0.82, 0 end
    local diff = level - player
    if diff >= 5 then return 1, 0.10, 0.10 end
    if diff >= 3 then return 1, 0.50, 0.25 end
    if diff >= -2 then return 1, 0.82, 0 end
    if -diff <= ns.GreenRange() then return 0.25, 0.75, 0.25 end
    return 0.50, 0.50, 0.50
end

local charTable

function ns.CharDB()
    if not ns.ready then
        return {
            tracked = {}, chain = {}, decided = {},
            ignored = {}, selected = {}, chainOff = {}, chainThrough = {}, skipped = {}, aside = {}, acceptOnly = {}, picked = {},
            autoTrack = false,
            levelCap = 1,
            navigating = false, guideShown = false,
            utility = {}, custom = {}, customSeq = 1, guideEnd = nil, guideStart = nil,
        }
    end
    local db = ClearTheLogCharDB
    if type(db) == "table" and db == charTable then return db end
    if type(db) ~= "table" then
        db = {}
        ClearTheLogCharDB = db
    end
    if type(db.tracked) ~= "table" then db.tracked = {} end
    if type(db.chain) ~= "table" then db.chain = {} end
    if type(db.decided) ~= "table" then db.decided = {} end
    if type(db.ignored) ~= "table" then db.ignored = {} end
    if type(db.selected) ~= "table" then db.selected = {} end
    if type(db.chainOff) ~= "table" then db.chainOff = {} end
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    if type(db.skipped) ~= "table" then db.skipped = {} end
    if type(db.aside) ~= "table" then db.aside = {} end
    if type(db.acceptOnly) ~= "table" then db.acceptOnly = {} end
    if type(db.picked) ~= "table" then db.picked = {} end
    if type(db.utility) ~= "table" then db.utility = {} end
    if type(db.custom) ~= "table" then db.custom = {} end
    if type(db.customSeq) ~= "number" or db.customSeq < 1 then db.customSeq = 1 end
    if type(db.guideEnd) ~= "string" or db.guideEnd == "" then db.guideEnd = nil end
    if type(db.guideStart) ~= "string" or db.guideStart == "" then db.guideStart = nil end
    if type(db.handoff) ~= "table" then db.handoff = {} end
    if db.hideCompleted == nil then db.hideCompleted = true end
    if db.legacyMode == nil and not db.migrated and (db.mode == "ignore" or db.mode == "select") then
        db.legacyMode = db.mode
    end
    db.migrated = true
    -- Navigation used to remember a TomTom or Shortest Path choice. Shortest Path is the only provider now.
    if db.navigating == nil then db.navigating = db.router == "tomtom" or db.router == "spf" end
    if db.navigating ~= true then db.navigating = false end
    db.router = nil
    if db.guideShown ~= true then db.guideShown = false end
    db.refreshAccept, db.refreshTurnin, db.refreshObjective = nil, nil, nil
    if db.autoTrack == nil then db.autoTrack = false end
    if type(db.levelCap) ~= "number" then db.levelCap = 1 end
    -- 0.3.61 changes the defaults. Apply them once to characters that still
    -- carry the previous defaults, then leave later choices alone.
    if db.optionDefaults ~= 2 then
        if db.autoTrack == true then db.autoTrack = false end
        if db.levelCap == 3 then db.levelCap = 1 end
        db.optionDefaults = 2
    end
    db.levelCap = math.floor(db.levelCap + 0.5)
    if db.levelCap < -2 then db.levelCap = -2 end
    if db.levelCap > 5 then db.levelCap = 5 end
    if db.autoTurnIn ~= true then db.autoTurnIn = false end
    if db.autoAcceptQuest ~= true then db.autoAcceptQuest = false end
    db.autoChain = nil
    charTable = db
    return db
end

function ns.IsIncluded(questId)
    local value = ns.CharDB().tracked[questId]
    if value == nil then return true end
    return value == true
end

function ns.ChainEnabled(questId)
    if type(ns.ChainCutoff) == "function" and type(ns.ChainInfo) == "function" then
        local chain = ns.ChainInfo(questId)
        if chain then return ns.ChainCutoff(questId, chain) ~= questId end
    end
    local db = ns.CharDB()
    if db.chain[questId] == nil then return db.chainOff[questId] ~= true end
    return db.chain[questId] == true
end

-- enabled keeps every follow-up. Otherwise the chain stops on the log quest.
function ns.SetChainFollowups(questId, enabled)
    if type(questId) ~= "number" then return end
    local db = ns.CharDB()
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    db.decided[questId] = true
    db.chainOff[questId] = nil
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(questId) or nil
    local through = questId
    if enabled then
        db.chain[questId] = true
        db.chainThrough[questId] = nil
        if chain and type(chain.ids) == "table" then through = chain.ids[#chain.ids] end
    else
        db.chain[questId] = false
        if chain and type(chain.ids) == "table" and chain.ids[chain.index] then
            through = chain.ids[chain.index]
        end
        db.chainThrough[questId] = through
    end
    if type(ns.MarkChainFollowups) == "function" then
        ns.MarkChainFollowups(questId, chain, through)
    end
    if type(ns.RetargetAcceptOnly) == "function" then
        ns.RetargetAcceptOnly(questId)
    end
end

function ns.SetIncluded(questId, included)
    local db = ns.CharDB()
    local on = included and true or false
    db.tracked[questId] = on
    db.decided[questId] = true
end

-- Drops a chain that is only waiting to be accepted, from the guide and the list.
function ns.DropQuestLine(questId)
    if not ns.ready or type(questId) ~= "number" or questId <= 0 then return end
    local db = ns.CharDB()
    local ids = {}
    local function add(id)
        if type(id) == "number" and id > 0 then ids[id] = true end
    end
    add(questId)
    if type(ns.ChainInfo) == "function" then
        local chain = ns.ChainInfo(questId)
        if chain and type(chain.ids) == "table" then
            for _, id in ipairs(chain.ids) do add(id) end
        end
    end
    if type(db.handoff) == "table" then
        for acceptId, fromId in pairs(db.handoff) do
            if ids[acceptId] or ids[fromId] then
                add(acceptId)
                db.handoff[acceptId] = nil
            end
        end
    end
    for id in pairs(ids) do
        db.tracked[id] = false
        db.decided[id] = true
        if type(db.chain) == "table" then db.chain[id] = nil end
        if type(db.chainThrough) == "table" then db.chainThrough[id] = nil end
        if type(db.chainOff) == "table" then db.chainOff[id] = nil end
    end
    local function dropKeys(bucket)
        if type(bucket) ~= "table" then return end
        for key in pairs(bucket) do
            local id = tonumber(tostring(key):match("^(%d+)"))
            if ids[id] then bucket[key] = nil end
        end
    end
    dropKeys(db.skipped)
    dropKeys(db.aside)
    if type(db.guideStart) == "string" then
        local id = tonumber(db.guideStart:match("^(%d+)\031"))
        if id and ids[id] then db.guideStart = nil end
    end
    if type(db.acceptOnly) == "table" then
        for id in pairs(ids) do db.acceptOnly[id] = nil end
    end
    if type(db.picked) == "table" then
        for id in pairs(ids) do db.picked[id] = nil end
    end
    ns.routeFrom = nil
    ns.routeOrigin = nil
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
end

-- Quests, utility stops, and custom steps leave the guide.
function ns.ResetGuide()
    if not ns.ready then return end
    local db = ns.CharDB()
    local ids = {}
    local function add(id)
        if type(id) == "number" and id > 0 then ids[id] = true end
    end
    local function addChain(id)
        add(id)
        if type(ns.ChainInfo) ~= "function" then return end
        local ok, chain = pcall(ns.ChainInfo, id)
        if ok and type(chain) == "table" and type(chain.ids) == "table" then
            for _, member in ipairs(chain.ids) do add(member) end
        end
    end
    local function addKeys(bucket)
        if type(bucket) ~= "table" then return end
        for id in pairs(bucket) do add(id) end
    end
    if type(ns.ReadLog) == "function" then
        local rows = ns.ReadLog()
        if type(rows) == "table" then
            for _, row in ipairs(rows) do
                if type(row) == "table" then addChain(row.id) end
            end
        end
    end
    local plan = ns.lastPlan
    if type(plan) == "table" then
        for _, quest in ipairs(plan.quests or {}) do
            if type(quest) == "table" then
                addChain(quest.id)
                local chain = quest.chain
                if type(chain) == "table" and type(chain.ids) == "table" then
                    for _, id in ipairs(chain.ids) do add(id) end
                end
            end
        end
        for _, stop in ipairs(plan.steps or {}) do
            if type(stop) == "table" then
                add(stop.questId)
                add(stop.acceptId)
            end
        end
    end
    addKeys(db.tracked)
    addKeys(db.chain)
    addKeys(db.chainOff)
    addKeys(db.chainThrough)
    addKeys(db.acceptOnly)
    addKeys(db.picked)
    addKeys(ns.fresh)
    addKeys(ns.pendingAccepts)
    if type(db.handoff) == "table" then
        for acceptId, fromId in pairs(db.handoff) do
            add(acceptId)
            add(fromId)
        end
    end
    for id in pairs(ids) do
        db.tracked[id] = false
        db.decided[id] = true
        db.chain[id] = false
        db.chainThrough[id] = nil
        db.chainOff[id] = true
    end
    db.handoff = {}
    if type(db.skipped) == "table" then
        for key in pairs(db.skipped) do db.skipped[key] = nil end
    end
    if type(db.aside) == "table" then
        for key in pairs(db.aside) do db.aside[key] = nil end
    end
    db.acceptOnly = {}
    db.picked = {}
    db.utility = {}
    db.custom = {}
    db.guideEnd = nil
    db.guideStart = nil
    -- The accept that put a quest in the route is still pending until the next
    -- refresh. Leaving it pending makes that refresh check the quest again.
    ns.fresh = nil
    ns.pendingAccepts = nil
    ns.routeFrom = nil
    ns.routeOrigin = nil
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
end

local function clearVisitSkip(key)
    local skipped = ns.CharDB().skipped
    if type(skipped) == "table" and type(key) == "string" then
        skipped["visit\031" .. key] = nil
    end
end

function ns.UtilitySelected(key)
    local utility = ns.CharDB().utility
    return type(utility) == "table" and utility[key] == true
end

function ns.SetUtility(key, enabled, reason)
    if type(key) ~= "string" or key == "" then return end
    local db = ns.CharDB()
    local utility = db.utility
    if enabled then
        utility[key] = true
    else
        utility[key] = nil
        clearVisitSkip(key)
        if db.guideEnd == key then db.guideEnd = nil end
        if db.guideStart == "visit\031" .. key then db.guideStart = nil end
    end
    if ns.RequestRefresh then ns.RequestRefresh(reason or "manual") end
end

local function visitInGuide(key)
    if type(key) ~= "string" or key == "" then return false end
    local db = ns.CharDB()
    local customId = tonumber(key:match("^custom:(%d+)$"))
    if customId then
        return type(db.custom) == "table" and type(db.custom[customId]) == "table"
    end
    return type(db.utility) == "table" and db.utility[key] == true
end

function ns.GuideEnd()
    if not ns.ready then return nil end
    local db = ns.CharDB()
    local key = db.guideEnd
    if type(key) ~= "string" or not visitInGuide(key) then
        db.guideEnd = nil
        return nil
    end
    return key
end

function ns.SetGuideEnd(key)
    if not ns.ready then return end
    local db = ns.CharDB()
    if key == nil or key == false or key == "" then
        db.guideEnd = nil
    elseif type(key) == "string" and visitInGuide(key) then
        db.guideEnd = key
    else
        return
    end
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
end

function ns.ToggleGuideEnd(key)
    if ns.GuideEnd() == key then
        ns.SetGuideEnd(nil)
    else
        -- One stop cannot be both ends of the guide.
        if type(key) == "string" and ns.GuideStart() == "visit\031" .. key then ns.ClearGuideStart() end
        ns.SetGuideEnd(key)
    end
end

-- A level step comes and goes with the quests that need it. The player cannot move it.
local function levelKey(key)
    return key:sub(1, 6) == "level\031"
end

function ns.GuideStart()
    if not ns.ready then return nil end
    local db = ns.CharDB()
    local key = db.guideStart
    if type(key) ~= "string" or key == "" or levelKey(key) then
        db.guideStart = nil
        return nil
    end
    return key
end

function ns.SetGuideStart(key)
    if not ns.ready then return end
    local db = ns.CharDB()
    if key == nil or key == false or key == "" then
        db.guideStart = nil
    elseif type(key) == "string" and not levelKey(key) then
        db.guideStart = key
    else
        return
    end
    if ns.RequestRefresh then ns.RequestRefresh("plan") end
end

function ns.ClearGuideStart()
    if not ns.ready then return end
    ns.CharDB().guideStart = nil
end

local function customText(text)
    if type(text) ~= "string" then return nil end
    text = text:match("^%s*(.-)%s*$") or ""
    if text == "" then return nil end
    if #text > 80 then text = text:sub(1, 80) end
    return text
end

local function customPoint(areaId, x, y)
    if type(areaId) ~= "number" or areaId <= 0 then return nil end
    if type(x) ~= "number" or type(y) ~= "number" then return nil end
    if x < 0 or x > 100 or y < 0 or y > 100 then return nil end
    return true
end

function ns.AddCustom(areaId, x, y, text)
    if not customPoint(areaId, x, y) then return nil end
    text = customText(text)
    if not text then return nil end
    local db = ns.CharDB()
    local id = db.customSeq
    db.customSeq = id + 1
    db.custom[id] = { areaId = areaId, x = x, y = y, text = text }
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
    return id
end

function ns.UpdateCustom(id, areaId, x, y, text)
    if type(id) ~= "number" then return false end
    if not customPoint(areaId, x, y) then return false end
    text = customText(text)
    if not text then return false end
    local custom = ns.CharDB().custom
    if type(custom[id]) ~= "table" then return false end
    custom[id] = { areaId = areaId, x = x, y = y, text = text }
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
    return true
end

function ns.RemoveCustom(id, reason)
    if type(id) ~= "number" then return false end
    local custom = ns.CharDB().custom
    if type(custom[id]) ~= "table" then return false end
    custom[id] = nil
    clearVisitSkip("custom:" .. id)
    local db = ns.CharDB()
    if db.guideEnd == "custom:" .. id then db.guideEnd = nil end
    if db.guideStart == "visit\031custom:" .. id then db.guideStart = nil end
    if ns.RequestRefresh then ns.RequestRefresh(reason or "manual") end
    return true
end

function ns.SetChainEnabled(questId, enabled)
    local db = ns.CharDB()
    db.chain[questId] = enabled and true or false
    db.decided[questId] = true
end

-- Quests already in the log keep their choice. Only an accept this session uses the auto options.
function ns.DecideQuest(questId)
    local db = ns.CharDB()
    local fresh = ns.fresh and ns.fresh[questId]
    if fresh then
        if not db.decided[questId] then
            db.tracked[questId] = db.autoTrack and true or false
            db.chain[questId] = false
            db.decided[questId] = true
        end
        ns.fresh[questId] = nil
        return
    end
    if db.decided[questId] then return end
    if db.legacyMode == "select" then
        db.tracked[questId] = db.selected[questId] == true
    elseif db.legacyMode == "ignore" then
        db.tracked[questId] = db.ignored[questId] ~= true
    else
        db.tracked[questId] = true
    end
    db.chain[questId] = not db.chainOff[questId]
    db.decided[questId] = true
end

function ns.IsQuestDone(questId)
    if type(questId) ~= "number" or not C_QuestLog or not C_QuestLog.IsQuestFlaggedCompleted then
        return false
    end
    local ok, result = pcall(C_QuestLog.IsQuestFlaggedCompleted, questId)
    if not ok then return false end
    return ns.Plain(result) == true
end

local function readLog()
    local rows = {}
    if not C_QuestLog or not C_QuestLog.GetNumQuestLogEntries or not C_QuestLog.GetInfo then
        return rows, "Quest log API is missing."
    end

    local ok, count = pcall(C_QuestLog.GetNumQuestLogEntries)
    count = ok and ns.Plain(count) or nil
    if type(count) ~= "number" then
        return nil, "The quest log cannot be read right now."
    end

    local zoneTitle
    for index = 1, count do
        local infoOk, info = pcall(C_QuestLog.GetInfo, index)
        if infoOk and type(info) == "table" then
            local questId = ns.Plain(info.questID)
            local isHeader = ns.Plain(info.isHeader)
            local isHidden = ns.Plain(info.isHidden)
            if isHeader then
                local headerTitle = ns.Plain(info.title)
                if type(headerTitle) == "string" and headerTitle ~= "" then
                    zoneTitle = headerTitle
                end
            elseif not isHidden and type(questId) == "number" and questId > 0 then
                local title = ns.Plain(info.title)
                local level = ns.Plain(info.level)
                local complete = false
                if C_QuestLog.IsComplete then
                    local completeOk, value = pcall(C_QuestLog.IsComplete, questId)
                    if completeOk then complete = ns.Plain(value) == true end
                end

                local objectives = {}
                local secret = false
                if C_QuestLog.GetQuestObjectives then
                    local objOk, listed = pcall(C_QuestLog.GetQuestObjectives, questId)
                    if objOk and type(listed) == "table" then
                        for objIndex, objective in ipairs(listed) do
                            if type(objective) == "table" then
                                local text = ns.Plain(objective.text)
                                local finished = ns.Plain(objective.finished)
                                if finished == nil then finished = ns.Plain(objective.completed) end
                                local got = countNumber(objective.numFulfilled)
                                local need = countNumber(objective.numRequired)
                                if text == nil and finished == nil and got == nil and need == nil then
                                    secret = true
                                else
                                    got, need = ns.MergeProgress(got, need, text, leaderLine(objIndex, index, text))
                                    objectives[#objectives + 1] = {
                                        text = text,
                                        finished = finished and true or false,
                                        numFulfilled = got,
                                        numRequired = need,
                                    }
                                end
                            end
                        end
                    end
                end

                rows[#rows + 1] = {
                    id = questId,
                    title = title,
                    level = type(level) == "number" and level or nil,
                    complete = complete,
                    objectives = objectives,
                    secret = secret,
                    zone = zoneTitle,
                }
            end
        end
    end

    return rows
end

function ns.ReadLog()
    return readLog()
end

-- Headers are not quests. The second return is the count the log limit uses.
function ns.QuestLogCount(rows)
    local counted = type(rows) == "table" and #rows or 0
    if type(C_QuestLog) == "table" and type(C_QuestLog.GetNumQuestLogEntries) == "function" then
        local ok, _, quests = pcall(C_QuestLog.GetNumQuestLogEntries)
        if ok and type(ns.Plain) == "function" then quests = ns.Plain(quests) end
        if type(quests) == "number" and quests > counted then counted = quests end
    end
    return counted
end

local function pruneSaved(rows)
    if type(rows) ~= "table" then return end
    local live = {}
    for _, row in ipairs(rows) do live[row.id] = true end
    local db = ns.CharDB()
    local function excluded(questId)
        return db.tracked[questId] == false and db.decided[questId] == true
    end
    local function covers(questId)
        return type(ns.PickedCovers) == "function" and ns.PickedCovers(questId)
    end
    for _, bucket in ipairs({
        db.tracked, db.chain, db.decided, db.ignored, db.selected, db.chainOff, db.chainThrough,
    }) do
        for questId in pairs(bucket) do
            -- An explicit exclusion has to survive leaving the log, or the next
            -- accept looks like a brand-new quest and auto-add puts it back.
            -- A quest picked from the catalog is not in the log yet, and neither is its chain.
            if not live[questId] and not excluded(questId) and not covers(questId) then bucket[questId] = nil end
        end
    end
    if type(db.acceptOnly) == "table" and type(ns.AcceptOnlyKept) == "function" then
        for questId in pairs(db.acceptOnly) do
            if not ns.AcceptOnlyKept(questId, live) then db.acceptOnly[questId] = nil end
        end
    end
end

-- Objective text often arrives a moment after the quest. An empty read must not
-- look like progress, or login would push a route.
local snapshot = {}

local function takeSnapshot(rows)
    local progress = false
    local seen = {}
    for _, row in ipairs(rows) do
        seen[row.id] = true
        if not row.secret then
            local finished = 0
            for _, objective in ipairs(row.objectives) do
                if objective.finished then finished = finished + 1 end
            end
            local prev = snapshot[row.id]
            local empty = #row.objectives == 0 and not row.complete
            if not (empty and prev) then
                local known = #row.objectives > 0 or row.complete or (prev and prev.known)
                if prev and prev.known and (finished > prev.finished or (row.complete and not prev.complete)) then
                    progress = true
                end
                snapshot[row.id] = {
                    finished = finished,
                    complete = row.complete and true or false,
                    known = known and true or false,
                }
            end
        end
    end
    for questId in pairs(snapshot) do
        if not seen[questId] then snapshot[questId] = nil end
    end
    return progress
end

local pending = {}
local IMMEDIATE = {
    manual = true, router = true, step = true, open = true, draw = true,
    plan = true, skip = true, aside = true, visit = true, level = true,
}

local function combatLocked()
    return InCombatLockdown and InCombatLockdown()
end

function ns.DeferRefresh(reasons)
    local deferred = ns.deferred
    if type(deferred) ~= "table" then deferred = {} end
    for key, value in pairs(reasons) do deferred[key] = value end
    ns.deferred = deferred
end

local refreshTicker
local refreshGeneration = 0

local function firePendingRefresh(generation)
    if generation ~= refreshGeneration or not ns.refreshPending then return end
    ns.refreshPending = false
    if refreshTicker and refreshTicker.Hide then refreshTicker:Hide() end
    local reasons = pending
    pending = {}
    ns.Refresh(reasons)
end

-- C_Timer can be dropped across a loading screen. The ticker is the backup so a
-- lost timer cannot leave every later log change unapplied.
local function armRefreshTicker(generation)
    if type(CreateFrame) ~= "function" then return end
    if not refreshTicker then
        refreshTicker = CreateFrame("Frame")
        if not refreshTicker or not refreshTicker.SetScript then return end
        if refreshTicker.Hide then refreshTicker:Hide() end
        refreshTicker:SetScript("OnUpdate", function(self, elapsed)
            if self.generation ~= refreshGeneration then
                if self.Hide then self:Hide() end
                return
            end
            self.wait = (self.wait or 0) + (type(elapsed) == "number" and elapsed or 0)
            if self.wait < 0.25 then return end
            self.wait = 0
            firePendingRefresh(self.generation)
        end)
    end
    refreshTicker.generation = generation
    refreshTicker.wait = 0
    if refreshTicker.Show then refreshTicker:Show() end
end

function ns.RequestRefresh(reason)
    if reason and IMMEDIATE[reason] then
        ns.Refresh({ [reason] = true })
        return
    end
    if reason then pending[reason] = true end
    if ns.refreshPending then return end
    ns.refreshPending = true
    refreshGeneration = refreshGeneration + 1
    local generation = refreshGeneration
    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, function() firePendingRefresh(generation) end)
    end
    armRefreshTicker(generation)
    if not refreshTicker and not (C_Timer and C_Timer.After) then
        firePendingRefresh(generation)
    end
end

function ns.RouteFrom(index)
    ns.routeFrom = index
    ns.RequestRefresh("step")
end

function ns.SkipStep(index)
    if not ns.ready then return end
    local plan = ns.lastPlan
    local steps = plan and plan.steps
    local stop = steps and steps[index]
    if not stop or stop.skipped or not ns.StepKey then return end
    -- The quests behind a level step need that level. There is nothing to skip to.
    if stop.kind == "level" then return end
    local key = ns.StepKey(stop)
    ns.CharDB().skipped[key] = true
    if ns.CharDB().guideStart == key then ns.CharDB().guideStart = nil end
    ns.routeFrom = nil
    ns.routeOrigin = nil
    ns.RequestRefresh("skip")
end

function ns.SetAside(index)
    if not ns.ready then return end
    local plan = ns.lastPlan
    local stop = plan and plan.steps and plan.steps[index]
    if not stop or stop.kind ~= "objective" or stop.aside or not ns.StepKey then return end
    local db = ns.CharDB()
    local key = ns.StepKey(stop)
    db.aside[key] = true
    if type(db.skipped) == "table" then db.skipped[key] = nil end
    if db.guideStart == key then db.guideStart = nil end
    ns.routeFrom = nil
    ns.routeOrigin = nil
    ns.RequestRefresh("aside")
end

function ns.ClearAside(stop)
    if not ns.ready or type(stop) ~= "table" or not ns.StepKey then return end
    local aside = ns.CharDB().aside
    if type(aside) ~= "table" then return end
    aside[ns.StepKey(stop)] = nil
    ns.routeFrom = nil
    ns.routeOrigin = nil
    ns.RequestRefresh("aside")
end

function ns.UndoSkip(index)
    if not ns.ready then return end
    local plan = ns.lastPlan
    local stop = plan and plan.steps and plan.steps[index]
    if not stop or not ns.StepKey then return end
    ns.CharDB().skipped[ns.StepKey(stop)] = nil
    ns.routeFrom = nil
    ns.routeOrigin = nil
    ns.RequestRefresh("plan")
end

function ns.RefreshPlan()
    if not ns.ready then return end
    ns.routeFrom = nil
    ns.routeOrigin = nil
    ns.RequestRefresh("plan")
end

function ns.ToggleNavigation()
    if not ns.ready then return false end
    local db = ns.CharDB()
    db.navigating = not db.navigating
    ns.routeFrom = nil
    ns.RequestRefresh("router")
    return true
end

function ns.RestoreGuide()
    if not ns.ready or ns.CharDB().guideShown ~= true then return end
    ns.guideIntent = true
    if type(ns.ShowGuide) == "function" then ns.ShowGuide() end
end

function ns.NoteGuideShown()
    ns.guideIntent = true
    if ns.ready then ns.CharDB().guideShown = true end
end

-- Loading screens and logout hide the frame without the player closing it.
function ns.NoteGuideHidden()
    if ns.loggingOut or ns.worldHidden or not ns.worldReady then return end
    ns.guideIntent = false
    if ns.ready then ns.CharDB().guideShown = false end
end

function ns.SaveGuideState()
    ns.loggingOut = true
    if not ns.ready then return end
    local shown = ns.guideIntent == true
    if ns.guide and type(ns.guide.IsShown) == "function" and ns.guide:IsShown() then
        shown = true
    end
    ns.CharDB().guideShown = shown and true or false
end

function ns.RecalculateFromStep(index)
    if not ns.ready or not ns.StepKey then return end
    local stop = ns.lastPlan and ns.lastPlan.steps and ns.lastPlan.steps[index]
    if not stop or stop.kind == "level" then return end
    local key = ns.StepKey(stop)
    ns.CharDB().skipped[key] = nil
    ns.CharDB().guideStart = key
    ns.routeOrigin = {
        key = key,
        areaId = stop.areaId,
        x = stop.x,
        y = stop.y,
    }
    ns.routeFrom = nil
    ns.RequestRefresh("plan")
end

-- Starts the guide at this step, or lets it start anywhere again when it already does.
function ns.ToggleGuideStart(stop, active)
    if not ns.ready or not ns.StepKey then return end
    if active then
        ns.SetGuideStart(nil)
        return
    end
    if type(stop) ~= "table" then return end
    local key = ns.StepKey(stop)
    for index, step in ipairs(ns.lastPlan and ns.lastPlan.steps or {}) do
        if ns.StepKey(step) == key then
            if step.visitKey and ns.GuideEnd() == step.visitKey then ns.CharDB().guideEnd = nil end
            ns.RecalculateFromStep(index)
            return
        end
    end
end

function ns.OpenQuestLog(questId)
    if type(questId) ~= "number" or questId <= 0 then return end
    if InCombatLockdown and InCombatLockdown() then
        ns.Say("The quest log cannot be opened in combat.")
        return
    end
    if C_QuestLog and type(C_QuestLog.SetSelectedQuest) == "function" then
        pcall(C_QuestLog.SetSelectedQuest, questId)
    end
    if QuestUtil and type(QuestUtil.OpenQuestDetails) == "function" then
        local ok = pcall(QuestUtil.OpenQuestDetails, questId)
        if ok then return end
    end
    local frame = QuestLogFrame or QuestLogExFrame
    if frame and ShowUIPanel then
        pcall(ShowUIPanel, frame)
    end
end

local function pruneSkips(rows, plan)
    local db = ns.CharDB()
    local live = {}
    for _, row in ipairs(rows or {}) do
        if type(row.id) == "number" then live[row.id] = true end
    end
    for _, stop in ipairs(plan and plan.steps or {}) do
        if type(stop.questId) == "number" then live[stop.questId] = true end
    end
    local function prune(bucket)
        if type(bucket) ~= "table" then return end
        for key in pairs(bucket) do
            local questId = tonumber(tostring(key):match("^(%d+)"))
            local visit = type(key) == "string" and key:sub(1, 6) == "visit\031"
            if not visit and (not questId or not live[questId]) then bucket[key] = nil end
        end
    end
    prune(db.skipped)
    prune(db.aside)
end

local function questInPlan(plan, questId)
    local steps = plan and plan.steps
    if type(steps) ~= "table" or type(questId) ~= "number" then return false end
    for index = 1, #steps do
        if steps[index].questId == questId then return true end
    end
    return false
end

local function eachAccepted(accepts, fn)
    if type(accepts) ~= "table" then return end
    for questId, on in pairs(accepts) do
        if on and type(questId) == "number" and questId > 0 then fn(questId) end
    end
end

-- A follow-up that was already routed keeps that chain when it enters the log.
local function keepPlannedChain(questId, plan)
    local db = ns.CharDB()
    db.tracked[questId] = true
    db.decided[questId] = true
    if type(ns.ChainInfo) ~= "function" then return end
    local chain = ns.ChainInfo(questId)
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return end
    local indexOf = {}
    for index, id in ipairs(chain.ids) do indexOf[id] = index end
    local home = chain.index or indexOf[questId] or 1
    local furthest = home
    local throughId = chain.ids[home]
    for _, stop in ipairs(plan and plan.steps or {}) do
        local at = indexOf[stop.questId]
        if at and at > furthest then
            furthest = at
            throughId = stop.questId
        end
    end
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    db.chainOff[questId] = nil
    if furthest >= #chain.ids then
        db.chain[questId] = true
        db.chainThrough[questId] = nil
    elseif furthest > home then
        db.chain[questId] = true
        db.chainThrough[questId] = throughId
    else
        db.chain[questId] = false
        db.chainThrough[questId] = questId
    end
end

local function rowsById(rows)
    local byId = {}
    for _, row in ipairs(rows) do
        if type(row.id) == "number" then byId[row.id] = row end
    end
    return byId
end

-- Whether the log quest `anchor` still wants `acceptId`, by its checkbox and its cutoff.
function ns.AnchorKeeps(anchor, acceptId, chain)
    if not ns.IsIncluded(anchor) then return false end
    local anchorChain = ns.ChainInfo(anchor) or chain
    local cutoff = ns.ChainCutoff(anchor, anchorChain)
    if type(cutoff) ~= "number" or cutoff == anchor then return false end
    local passed = false
    for _, id in ipairs(anchorChain.ids or {}) do
        if not passed then
            if id == anchor then passed = true end
        else
            if id == acceptId then return true end
            if id == cutoff then return false end
        end
    end
    return false
end

-- A follow-up stays reserved only while it is still ahead and still wanted.
function ns.FollowupReserved(acceptId, fromId, live)
    if type(acceptId) ~= "number" or acceptId <= 0 then return false end
    if type(live) == "table" and live[acceptId] ~= nil then return false end
    if ns.IsQuestDone and ns.IsQuestDone(acceptId) then return false end
    if type(ns.QuestHidden) == "function" and ns.QuestHidden(acceptId) then return false end
    local db = ns.CharDB()
    if db.tracked[acceptId] == false then return false end
    -- A quest still in the log owns the chain. Its cutoff decides every later quest,
    -- even when the handoff points at a follow-up that is not in the log yet.
    if type(live) == "table" and type(ns.ChainInfo) == "function" and type(ns.ChainCutoff) == "function" then
        local chain = ns.ChainInfo(acceptId)
        if type(chain) == "table" and type(chain.ids) == "table" then
            local anchor
            for _, id in ipairs(chain.ids) do
                if id == acceptId then break end
                if live[id] ~= nil then anchor = id end
            end
            if anchor then return ns.AnchorKeeps(anchor, acceptId, chain) end
        end
        -- Some chains only link forward, so the follow-up cannot name its log quest.
        -- Ask the log quests instead, unless the quest before it is already turned in.
        if type(fromId) ~= "number" or not (ns.IsQuestDone and ns.IsQuestDone(fromId)) then
            local owned = false
            for anchor in pairs(live) do
                local info = ns.ChainInfo(anchor)
                local passed = false
                for _, id in ipairs(type(info) == "table" and info.ids or {}) do
                    if passed and id == acceptId then
                        if ns.AnchorKeeps(anchor, acceptId, info) then return true end
                        owned = true
                        break
                    end
                    if id == anchor then passed = true end
                end
            end
            if owned then return false end
        end
    end
    if type(fromId) == "number" and type(live) == "table" and live[fromId] ~= nil and not ns.IsIncluded(fromId) then
        return false
    end
    return true
end

local spawnCoolToken = 0

local function watchSpawnCool(plan)
    spawnCoolToken = spawnCoolToken + 1
    local token = spawnCoolToken
    local wait = ns.SpawnWaitLeft and ns.SpawnWaitLeft(plan)
    if type(wait) ~= "number" or wait <= 0 then return end
    if type(C_Timer) ~= "table" or type(C_Timer.After) ~= "function" then return end
    C_Timer.After(wait, function()
        if token ~= spawnCoolToken then return end
        ns.Refresh({ progress = true })
    end)
end

-- Finished steps leave the plan even when they are not the current step.
function ns.DropFinishedSteps(plan, rows)
    if type(ns.SyncStop) ~= "function" then return false end
    local steps = plan and plan.steps
    if type(steps) ~= "table" then return false end
    local byId = rowsById(rows)
    local kept = {}
    local changed = false
    local asideDone = false
    local db = ns.CharDB()
    local skipped = db.skipped
    local aside = db.aside
    for _, stop in ipairs(steps) do
        local row = stop.kind ~= "level" and byId[stop.questId] or nil
        if ns.SyncStop(stop, row, byId) then
            changed = true
            if ns.ClearSpawnCool then ns.ClearSpawnCool(stop) end
            if ns.StepKey then
                local key = ns.StepKey(stop)
                if type(skipped) == "table" then skipped[key] = nil end
                if type(aside) == "table" and aside[key] then
                    aside[key] = nil
                    asideDone = true
                end
                if db.guideStart == key then db.guideStart = nil end
            end
        else
            kept[#kept + 1] = stop
        end
    end
    if not changed then return false end
    for index = #steps, 1, -1 do steps[index] = nil end
    for index, stop in ipairs(kept) do steps[index] = stop end
    ns.windowStart = ns.OpenIndex and ns.OpenIndex(steps) or nil
    if asideDone then return "aside" end
    return true
end

local function handoffParent(questId)
    local handoff = ns.CharDB().handoff
    if type(handoff) ~= "table" or type(questId) ~= "number" then return false end
    for _, fromId in pairs(handoff) do
        if fromId == questId then return true end
    end
    return false
end

-- Drop the quest that was reserved from this one, and anything reserved from that.
local function dropHandoffFrom(questId)
    local handoff = ns.CharDB().handoff
    if type(handoff) ~= "table" then return end
    local queue = { questId }
    local index = 1
    while queue[index] do
        local id = queue[index]
        index = index + 1
        local children = {}
        for acceptId, fromId in pairs(handoff) do
            if fromId == id then children[#children + 1] = acceptId end
        end
        for _, acceptId in ipairs(children) do
            handoff[acceptId] = nil
            queue[#queue + 1] = acceptId
        end
    end
end

-- A removed quest that still owes a planned follow-up is a turn-in, not an abandon.
local function classifyRemovals(reasons)
    local removed = ns.removedIds
    ns.removedIds = nil
    if type(removed) ~= "table" then return end
    local steps = ns.lastPlan and ns.lastPlan.steps
    local currentIndex = ns.windowStart
    local current = type(currentIndex) == "number" and steps and steps[currentIndex] or nil
    local abandon = false
    local handoffTurnin = false
    for questId in pairs(removed) do
        local prev = snapshot[questId]
        local ready = prev and prev.complete
        local onTurnin = current and current.kind == "turnin" and current.questId == questId and current.acceptId
        if handoffParent(questId) and (reasons.turnin or ready or onTurnin) then
            handoffTurnin = true
        else
            abandon = true
            dropHandoffFrom(questId)
            if type(ns.ReleasePicked) == "function" then ns.ReleasePicked(questId) end
        end
    end
    if reasons.removed and not reasons.turnin then
        if abandon then reasons.abandon = true end
        if handoffTurnin and not abandon then reasons.turnin = true end
    end
end

local function rememberHandoffs(plan, rows)
    local db = ns.CharDB()
    local live = {}
    for _, row in ipairs(rows or {}) do
        if type(row.id) == "number" then live[row.id] = true end
    end
    local found = {}
    for _, stop in ipairs(plan and plan.steps or {}) do
        -- laterId is a follow-up that another quest still locks. It stays reserved too.
        local nextId = stop.acceptId or stop.laterId
        if stop.kind == "turnin" and not stop.planned and type(nextId) == "number"
            and ns.FollowupReserved(nextId, stop.questId, live) then
            found[nextId] = stop.questId
        elseif stop.followup and not stop.planned and stop.kind == "accept"
            and type(stop.questId) == "number" and not found[stop.questId] then
            local fromId = stop.afterTurnin
            if type(fromId) ~= "number" or fromId <= 0 then fromId = stop.questId end
            if ns.FollowupReserved(stop.questId, fromId, live) then
                found[stop.questId] = fromId
            end
        end
    end
    local previous = db.handoff
    local handoff = {}
    for acceptId, fromId in pairs(found) do
        handoff[acceptId] = fromId
    end
    if type(previous) == "table" then
        for acceptId, fromId in pairs(previous) do
            if not handoff[acceptId] and ns.FollowupReserved(acceptId, fromId, live) then
                handoff[acceptId] = fromId
            end
        end
    end
    db.handoff = handoff
end

-- Login, refresh, shift-click, skip, undo skip, membership edits, and an
-- abandoned quest build a new order. So does accepting a quest that is not
-- already a step, when auto-add is on and that quest is included.
-- Finishing a step never does, unless it unlocks a quest that had to be left out.
-- A quest the player already left out stays out.
local function needsRebuild(reasons, accepts, rows)
    if not ns.lastPlan then return true end
    if reasons.login or reasons.plan or reasons.manual or reasons.abandon or reasons.skip or reasons.aside or reasons.visit then
        return true
    end
    if ns.HeldQuestReady and ns.HeldQuestReady() then return true end
    if reasons.zone and ns.PlanHasDungeonRun and ns.PlanHasDungeonRun(ns.lastPlan) then
        return true
    end
    if reasons.level and ns.LevelUnlockNeedsRebuild then
        local newLevel = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
        -- An accept can share this refresh. It still has to be checked below.
        if ns.LevelUnlockNeedsRebuild(ns.lastPlan, ns.previousPlayerLevel, newLevel) then return true end
    end
    if reasons.accept and ns.CharDB().autoTrack == true then
        local live = rowsById(rows)
        local rebuild = false
        eachAccepted(accepts, function(questId)
            if live[questId] and ns.IsIncluded(questId) and not questInPlan(ns.lastPlan, questId) then
                rebuild = true
            end
        end)
        if rebuild then return true end
    end
    return false
end

local function logStamp(rows)
    local parts = {}
    for index, row in ipairs(rows) do
        local piece = table.concat({
            tostring(row.id),
            row.title or "",
            tostring(row.level or ""),
            row.complete and "1" or "0",
            row.secret and "1" or "0",
            row.zone or "",
        }, "\031")
        local objectives = row.objectives
        if type(objectives) == "table" then
            for _, objective in ipairs(objectives) do
                piece = piece .. "\031" .. table.concat({
                    objective.text or "",
                    objective.finished and "1" or "0",
                    tostring(objective.numFulfilled or ""),
                    tostring(objective.numRequired or ""),
                }, "\029")
            end
        end
        parts[index] = piece
    end
    return table.concat(parts, "\030")
end

function ns.Refresh(reasons)
    if not ns.ready then return end
    reasons = reasons or {}
    if combatLocked() then
        ns.DeferRefresh(reasons)
        return
    end

    local routeFrom = ns.routeFrom
    ns.routeFrom = nil
    local origin = ns.routeOrigin
    ns.routeOrigin = nil

    local rows, err = readLog()
    if not rows then
        if reasons.step then ns.routeFrom = routeFrom end
        if origin then ns.routeOrigin = origin end
        ns.lastPlan, ns.lastErr = nil, err
        ns.logStamp = nil
        if ns.Render then ns.Render(nil, err) end
        return
    end

    -- The accept event can land before the quest is in the log. The log refresh
    -- that first sees it still counts, so auto-add is not lost on the way.
    local accepts = nil
    if type(ns.fresh) == "table" then
        for _, row in ipairs(rows) do
            if ns.fresh[row.id] then
                reasons.accept = true
                if type(accepts) ~= "table" then accepts = {} end
                accepts[row.id] = true
            end
        end
    end
    if reasons.accept and type(ns.pendingAccepts) == "table" then
        if type(accepts) ~= "table" then accepts = {} end
        for questId, on in pairs(ns.pendingAccepts) do
            if on and type(questId) == "number" then accepts[questId] = true end
        end
        ns.pendingAccepts = nil
    end

    pruneSaved(rows)
    local liveIds = {}
    for _, row in ipairs(rows) do liveIds[row.id] = true end
    ns.liveQuestIds = liveIds
    -- A log update can land before PLAYER_LEVEL_UP. The new level still has to rebuild the guide.
    local playerLevel = type(ns.PlayerLevel) == "function" and ns.PlayerLevel() or nil
    if type(playerLevel) == "number" and type(ns.guidePlayerLevel) == "number" and playerLevel > ns.guidePlayerLevel then
        reasons.level = true
        ns.previousPlayerLevel = ns.guidePlayerLevel
    elseif reasons.level then
        ns.previousPlayerLevel = ns.guidePlayerLevel
    end
    -- DecideQuest turns auto-add off for a brand-new accept in this same refresh.
    -- That quest is not out yet. A quest that was already out, including after
    -- Reset, must stay out when login reports the accept again.
    local keptOut = {}
    local function keepOut(questId)
        if type(questId) ~= "number" then return end
        local saved = ns.CharDB()
        if saved.tracked[questId] == false and saved.decided[questId] == true then
            keptOut[questId] = true
        end
    end
    for _, row in ipairs(rows) do keepOut(row.id) end
    if type(accepts) == "table" then
        for questId in pairs(accepts) do keepOut(questId) end
    end
    for _, row in ipairs(rows) do ns.DecideQuest(row.id) end
    classifyRemovals(reasons)
    if takeSnapshot(rows) then reasons.objective = true end
    if reasons.removed and not reasons.turnin and not reasons.abandon then reasons.abandon = true end
    local stamp = logStamp(rows)
    local sameLog = stamp == ns.logStamp
    ns.logStamp = stamp
    eachAccepted(accepts, function(questId)
        if keptOut[questId] then return end
        if questInPlan(ns.lastPlan, questId) then keepPlannedChain(questId, ns.lastPlan) end
    end)

    local rebuild = needsRebuild(reasons, accepts, rows)
    local restartTour = false
    if not rebuild and ns.lastPlan and ns.DropFinishedSteps then
        local dropped = ns.DropFinishedSteps(ns.lastPlan, rows)
        if dropped == "aside" then
            rebuild = true
            reasons.plan = true
            if ns.CancelTour then ns.CancelTour() end
        elseif dropped then
            reasons.advance = true
            restartTour = ns.tourPending
            if ns.CancelTour then ns.CancelTour() end
        end
        if ns.AdvanceObjectives and ns.AdvanceObjectives(ns.lastPlan, ns.PlayerLocation and ns.PlayerLocation()) then
            reasons.progress = true
        end
        -- The list lost a step while its route was still being worked out.
        if restartTour and not rebuild and ns.ScheduleTour then
            ns.ScheduleTour(ns.lastPlan, ns.PlayerLocation(), ns.GuideStart and ns.GuideStart() or nil)
        end
    end
    if rebuild then
        reasons.rebuild = true
        local player = ns.PlayerLocation()
        if reasons.plan and type(origin) == "table" and type(origin.areaId) == "number" and origin.areaId > 0 then
            player = {
                areaId = origin.areaId,
                x = origin.x,
                y = origin.y,
                zoneName = ns.ZoneName(origin.areaId),
                continent = ns.ContinentOfArea(origin.areaId),
            }
        end
        local plan = ns.BuildPlan(rows, player)
        local pin = type(ns.GuideStart) == "function" and ns.GuideStart() or nil
        if type(pin) == "string" and ns.PromoteStep then
            ns.PromoteStep(plan.steps, pin)
            -- A pin pulls one step forward. Fit again so that pull cannot fill the log.
            if ns.FitQuestLog then
                plan.steps = ns.FitQuestLog(plan.steps)
                if ns.NoteQuestLog then ns.NoteQuestLog(plan) end
            end
        end
        if ns.PlaceDungeonRuns then
            plan.steps = ns.PlaceDungeonRuns(plan.steps)
            -- The run steps are new, so a saved skip has to be put back on them.
            if ns.HasUnmarkedSkip and ns.HasUnmarkedSkip(plan.steps) then
                plan.steps = ns.ApplySkips(plan.steps)
            end
        end
        pruneSkips(rows, plan)
        if ns.DropFinishedSteps then ns.DropFinishedSteps(plan, rows) end
        if ns.RestoreRoute then plan.steps = ns.RestoreRoute(plan.steps, player, pin) end
        if type(pin) == "string" then
            local found = false
            for _, stop in ipairs(plan.steps or {}) do
                if ns.StepKey and ns.StepKey(stop) == pin then found = true break end
            end
            if not found and ns.ClearGuideStart then
                ns.ClearGuideStart()
                pin = nil
            end
        end
        ns.windowStart = ns.OpenIndex and ns.OpenIndex(plan.steps) or nil
        if ns.AdvanceObjectives then ns.AdvanceObjectives(plan, player) end
        if ns.ScheduleTour then
            ns.ScheduleTour(plan, player, pin)
        end
        if ns.QuestView and ns.WithPendingQuests then
            plan.quests = ns.WithPendingQuests(ns.QuestView(rows), rows, plan.steps)
        end
        rememberHandoffs(plan, rows)
        if type(playerLevel) == "number" then ns.guidePlayerLevel = playerLevel end
        if ns.LevelCap then ns.guideLevelCap = ns.LevelCap() end
        ns.lastPlan, ns.lastErr = plan, err
        local fromIndex = ns.windowStart
        local first = type(fromIndex) == "number" and plan.steps and plan.steps[fromIndex] or nil
        local giver = first and ns.AcceptTarget and ns.AcceptTarget(first)
        ns.acceptRouted = (type(giver) == "table" and ns.HasMapPoint and ns.HasMapPoint(giver)) and true or nil
        if ns.ShouldPushRoute and ns.ShouldPushRoute(reasons) and ns.PushRoute then
            ns.PushRoute(plan, fromIndex, reasons)
        end
        if ns.PaintOptions then ns.PaintOptions() end
        if ns.Render then ns.Render(plan, err) end
        watchSpawnCool(plan)
        return
    end

    local plan = ns.lastPlan
    ns.lastErr = err
    -- An unchanged log does not change the guide. Opening a window already painted it.
    if sameLog and not reasons.accept and not reasons.turnin and not reasons.advance
        and not reasons.step and not reasons.router and not reasons.abandon and not reasons.progress then
        if not (ns.ShouldPushRoute and ns.ShouldPushRoute(reasons)) then
            return
        end
    end
    if reasons.step and type(routeFrom) == "number" and routeFrom >= 1 then
        ns.windowStart = routeFrom
    end
    local refreshView = not sameLog or reasons.accept or reasons.turnin or reasons.advance
    if refreshView and ns.QuestView then
        plan.quests = ns.QuestView(rows)
        if ns.WithPendingQuests then
            plan.quests = ns.WithPendingQuests(plan.quests, rows, plan.steps)
        end
    end
    if refreshView then rememberHandoffs(plan, rows) end
    local current = type(ns.windowStart) == "number" and plan and plan.steps and plan.steps[ns.windowStart] or nil
    local giver = current and ns.AcceptTarget and ns.AcceptTarget(current)
    local redirect = type(giver) == "table" and ns.HasMapPoint and ns.HasMapPoint(giver)
    if redirect or ns.acceptRouted then reasons.handoff = true end
    ns.acceptRouted = redirect and true or nil
    local fromIndex = ns.windowStart
    if ns.ShouldPushRoute and ns.ShouldPushRoute(reasons) and ns.PushRoute then
        ns.PushRoute(plan, fromIndex, reasons)
    end
    if ns.PaintOptions then ns.PaintOptions() end
    if ns.Render then ns.Render(plan, err) end
    if type(playerLevel) == "number" then ns.guidePlayerLevel = playerLevel end
    watchSpawnCool(plan)
end

local function eventQuestId(first, second)
    first, second = ns.Plain(first), ns.Plain(second)
    if type(second) == "number" and second > 0 then return second end
    if type(first) == "number" and first > 0 then return first end
    return nil
end

local function noteAccepted(questId)
    if type(questId) ~= "number" or questId <= 0 then return end
    ns.fresh = ns.fresh or {}
    ns.fresh[questId] = true
    ns.pendingAccepts = ns.pendingAccepts or {}
    ns.pendingAccepts[questId] = true
end

local eventFrame = CreateFrame("Frame")
eventFrame:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == addonName then
        ns.ready = true
        ns.CharDB()
        if ns.PlaceMinimap then ns.PlaceMinimap() end
    elseif event == "PLAYER_LOGIN" then
        ns.OpenDatabase()
        ns.RestoreGuide()
        if ns.StartPlaces then ns.StartPlaces() end
        if ns.StartQuestCopies then
            ns.StartQuestCopies(function()
                if ns.StartCatalog then ns.StartCatalog() end
            end)
        elseif ns.StartCatalog then
            ns.StartCatalog()
        end
        ns.RequestRefresh("login")
    elseif event == "PLAYER_LEAVING_WORLD" then
        ns.worldHidden = true
        ns.worldReady = false
    elseif event == "PLAYER_ENTERING_WORLD" then
        ns.worldHidden = false
        ns.RestoreGuide()
        local function settle()
            ns.worldHidden = false
            ns.worldReady = true
            ns.RestoreGuide()
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0, settle)
        else
            settle()
        end
    elseif event == "PLAYER_LOGOUT" then
        ns.SaveGuideState()
    elseif event == "PLAYER_REGEN_ENABLED" then
        local deferred = ns.deferred
        ns.deferred = nil
        if type(deferred) == "table" then ns.Refresh(deferred) end
    elseif event == "QUEST_ACCEPTED" then
        noteAccepted(eventQuestId(arg1, arg2))
        if ns.RelinkCatalog then ns.RelinkCatalog() end
        ns.RequestRefresh("accept")
    elseif event == "QUEST_TURNED_IN" then
        if ns.RelinkCatalog then ns.RelinkCatalog() end
        ns.RequestRefresh("turnin")
    elseif event == "QUEST_REMOVED" then
        local removedId = eventQuestId(arg1, arg2)
        if type(removedId) == "number" then
            ns.removedIds = ns.removedIds or {}
            ns.removedIds[removedId] = true
        end
        if type(ns.InvalidateQuestCache) == "function" then ns.InvalidateQuestCache() end
        ns.RequestRefresh("removed")
    elseif event == "QUEST_LOG_UPDATE" then
        ns.RequestRefresh("log")
    elseif event == "ZONE_CHANGED_NEW_AREA" then
        ns.RequestRefresh("zone")
    elseif event == "PLAYER_LEVEL_UP" then
        ns.RequestRefresh("level")
    elseif event == "QUEST_DATA_LOAD_RESULT" then
        local questId = ns.Plain and ns.Plain(arg1) or arg1
        local success = ns.Plain and ns.Plain(arg2) or arg2
        if type(questId) == "number" and ns.QuestBlurbLoaded then ns.QuestBlurbLoaded(questId, success) end
        if success and type(ns.tipRebuild) == "function" and ns.tipQuestId == questId then
            ns.tipRebuild(questId)
        end
    end
end)
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_LOGIN")
eventFrame:RegisterEvent("PLAYER_LOGOUT")
eventFrame:RegisterEvent("PLAYER_LEAVING_WORLD")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("PLAYER_REGEN_ENABLED")
eventFrame:RegisterEvent("QUEST_LOG_UPDATE")
eventFrame:RegisterEvent("QUEST_ACCEPTED")
eventFrame:RegisterEvent("QUEST_REMOVED")
eventFrame:RegisterEvent("QUEST_TURNED_IN")
eventFrame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
eventFrame:RegisterEvent("PLAYER_LEVEL_UP")
pcall(eventFrame.RegisterEvent, eventFrame, "QUEST_DATA_LOAD_RESULT")

SLASH_CLEARTHELOG1 = "/ctl"
SLASH_CLEARTHELOG2 = "/clearthelog"
SlashCmdList.CLEARTHELOG = function(message)
    if not ns.ready then
        ns.Say("Not loaded yet.")
        return
    end
    local argument = (message or ""):match("^%s*(.-)%s*$")
    argument = argument and argument:lower() or ""
    if argument == "" or argument == "route" or argument == "guide" then
        if ns.ToggleGuide then ns.ToggleGuide() end
        return
    end
    if argument == "reset" then
        local db = ns.CharDB()
        db.tracked, db.chain, db.decided = {}, {}, {}
        db.ignored, db.selected, db.chainOff, db.chainThrough = {}, {}, {}, {}
        db.acceptOnly = {}
        db.picked = {}
        db.legacyMode = nil
        db.mode = nil
        ns.Say("Quest selection reset. Quests in your log are in the guide again.")
        ns.RequestRefresh("manual")
        return
    end
    if argument == "options" or argument == "optionen" then
        if ns.ToggleOptions then ns.ToggleOptions() end
        return
    end
    ns.Say("Commands: /ctl, /ctl options, /ctl reset")
end
