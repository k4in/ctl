local _, ns = ...

local function absId(value)
    if type(value) ~= "number" or value == 0 then return nil end
    if value < 0 then return -value end
    return value
end

local function isBreadcrumb(previous, current)
    return ns.QuestNumber(previous, "breadcrumbForQuestId") == current
end

local function idList(questId, field)
    local ids = {}
    for _, raw in ipairs(ns.QuestList(questId, field)) do
        local id = absId(raw)
        if id and ns.QuestExists(id) then ids[#ids + 1] = id end
    end
    return ids
end

-- One parent, so a linear label stays possible. Several prerequisites mark a branch.
local function previousOf(questId)
    local parent = absId(ns.QuestNumber(questId, "parentQuest"))
    if parent and parent ~= questId and ns.QuestExists(parent) and not isBreadcrumb(parent, questId) then
        return parent, false
    end

    local singles = {}
    for _, id in ipairs(idList(questId, "preQuestSingle")) do
        if not isBreadcrumb(id, questId) then singles[#singles + 1] = id end
    end
    if #singles == 0 then return nil, false end
    if #singles == 1 then return singles[1], false end

    table.sort(singles)
    for _, id in ipairs(singles) do
        if ns.IsQuestDone(id) then return id, true end
    end
    return singles[1], true
end

local function nextOf(questId)
    local nextId = absId(ns.QuestNumber(questId, "nextQuestInChain"))
    local children = idList(questId, "childQuests")
    if nextId and ns.QuestExists(nextId) then
        return nextId, #children > 1
    end
    if #children == 1 then return children[1], false end
    if #children > 1 then return nil, true end
    return nil, false
end

-- Walk the classic links, then show the copy this character can accept.
local function presentId(classicId, parentId, queryId, sourceId)
    if classicId == sourceId and queryId ~= sourceId then return queryId end
    if type(ns.LiveChainId) == "function" then
        local live = ns.LiveChainId(classicId, parentId)
        if type(live) == "number" and live > 0 then return live end
    end
    return classicId
end

local chainEpoch = 0
local chainCache = {}

function ns.BumpChainCache()
    chainEpoch = chainEpoch + 1
end

local function chainInfoUncached(questId)
    if not ns.QuestExists(questId) then return nil end
    local source = questId
    if type(ns.ChainSourceId) == "function" then
        local linked = ns.ChainSourceId(questId)
        if type(linked) == "number" and linked > 0 then source = linked end
    end

    local seen = { [source] = true }
    local back, branched = {}, false
    local cursor = source
    for _ = 1, 40 do
        local previous, branch = previousOf(cursor)
        if branch then branched = true end
        if not previous or seen[previous] then break end
        seen[previous] = true
        table.insert(back, 1, previous)
        cursor = previous
    end

    local forward = {}
    cursor = source
    for _ = 1, 40 do
        local nextId, branch = nextOf(cursor)
        if branch then branched = true end
        if not nextId or seen[nextId] then break end
        seen[nextId] = true
        forward[#forward + 1] = nextId
        cursor = nextId
    end

    local classic = {}
    for _, id in ipairs(back) do classic[#classic + 1] = id end
    classic[#classic + 1] = source
    for _, id in ipairs(forward) do classic[#classic + 1] = id end
    if #classic < 2 then return nil end

    local ids, parent = {}, nil
    for _, id in ipairs(classic) do
        ids[#ids + 1] = presentId(id, parent, questId, source)
        parent = id
    end
    local index = #back + 1
    return {
        index = index,
        total = #ids,
        branched = branched,
        nextId = ids[index + 1],
        ids = ids,
    }
end

function ns.ChainInfo(questId)
    if type(questId) ~= "number" or type(ns.DBReady) ~= "function" or not ns.DBReady() then
        return chainInfoUncached(questId)
    end
    local slot = chainCache[questId]
    if slot and slot.epoch == chainEpoch then return slot.chain end
    local chain = chainInfoUncached(questId)
    chainCache[questId] = { epoch = chainEpoch, chain = chain }
    return chain
end

local function positionOf(ids, questId)
    for index, id in ipairs(ids) do
        if id == questId then return index end
    end
end

-- The included follow-ups are always a prefix of the chain, from the log quest
-- through chainThrough. Nil means every follow-up when the chain is on.
function ns.ChainCutoff(questId, chain)
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return questId end
    local ids = chain.ids
    local index = chain.index or positionOf(ids, questId) or 1
    if index < 1 or index > #ids then index = 1 end
    local db = ns.CharDB()
    local through = db.chainThrough and db.chainThrough[questId]
    if type(through) == "number" then
        local at = positionOf(ids, through)
        if at and at >= index then return ids[at] end
    end
    local chainOff = db.chainOff and db.chainOff[questId] == true
    if db.chain[questId] == false or (chainOff and db.chain[questId] ~= true) then
        return ids[index]
    end
    return ids[#ids]
end

function ns.ChainView(questId)
    local chain = ns.ChainInfo(questId)
    if not chain then return nil end
    local cutoff = ns.ChainCutoff(questId, chain)
    local cutoffPos = positionOf(chain.ids, cutoff) or chain.index
    local members = {}
    for index, id in ipairs(chain.ids) do
        if not (type(ns.QuestHidden) == "function" and ns.QuestHidden(id) and index ~= chain.index) then
            local level = ns.QuestNumber(id, "questLevel")
            members[#members + 1] = {
                id = id,
                index = index,
                total = chain.total,
                name = ns.QuestName(id) or ("Quest " .. id),
                level = (type(level) == "number" and level > 0) and level or nil,
                dungeon = ns.IsDungeonQuest(id) and true or false,
                role = index < chain.index and "past" or (index == chain.index and "current" or "followup"),
                included = index >= chain.index and index <= cutoffPos,
            }
        end
    end
    return {
        index = chain.index,
        total = chain.total,
        branched = chain.branched,
        cutoff = cutoff,
        label = ns.ChainLabel(chain),
        members = members,
    }
end

-- Included follow-ups stay on the chain. The others are out of the guide entirely.
function ns.MarkChainFollowups(questId, chain, throughId)
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return end
    local db = ns.CharDB()
    local index = chain.index or positionOf(chain.ids, questId) or 1
    local throughPos = positionOf(chain.ids, throughId) or index
    if throughPos < index then throughPos = index end
    for at, id in ipairs(chain.ids) do
        if at > index then
            local on = at <= throughPos
            db.tracked[id] = on and true or false
            db.decided[id] = true
            if not on and type(db.handoff) == "table" then db.handoff[id] = nil end
        end
    end
end

-- Click a later follow-up to include the chain through it.
-- Click an included follow-up to drop that quest and every quest after it.
function ns.AdjustChain(questId, clickedId)
    local chain = ns.ChainInfo(questId)
    if not chain or type(clickedId) ~= "number" then return false end
    local clickPos = positionOf(chain.ids, clickedId)
    if not clickPos or clickPos <= chain.index then return false end
    local cutoffPos = positionOf(chain.ids, ns.ChainCutoff(questId, chain)) or chain.index
    local newPos = clickPos > cutoffPos and clickPos or (clickPos - 1)
    if newPos < chain.index then newPos = chain.index end
    local through = chain.ids[newPos]
    local db = ns.CharDB()
    if type(db.chainThrough) ~= "table" then db.chainThrough = {} end
    db.chainThrough[questId] = through
    db.chain[questId] = through ~= questId
    db.chainOff[questId] = nil
    db.decided[questId] = true
    ns.MarkChainFollowups(questId, chain, through)
    if ns.RetargetAcceptOnly then ns.RetargetAcceptOnly(questId) end
    return true
end

function ns.AllFollowupsIncluded(questId)
    local chain = ns.ChainInfo(questId)
    if not chain or type(chain.ids) ~= "table" then return false end
    local index = chain.index or positionOf(chain.ids, questId) or 1
    local last = chain.ids[#chain.ids]
    if not last or index >= #chain.ids then return false end
    return ns.ChainCutoff(questId, chain) == last
end

-- Turns every later quest on, or off when they are already all on.
-- The log quest itself stays on its own checkbox.
function ns.ToggleChainFollowups(questId)
    local chain = ns.ChainInfo(questId)
    if type(questId) ~= "number" or not chain or type(chain.ids) ~= "table" then return false end
    local index = chain.index or positionOf(chain.ids, questId) or 1
    if index >= #chain.ids then return false end
    if type(ns.SetChainFollowups) ~= "function" then return false end
    ns.SetChainFollowups(questId, not ns.AllFollowupsIncluded(questId))
    return true
end

-- The box stores the option on the quest that is only accepted, so it still
-- applies after that quest enters the log and the previous one is gone.
local function explicitChain(db, questId)
    if type(db.chainThrough) == "table" and type(db.chainThrough[questId]) == "number" then return true end
    if type(db.chain) == "table" and (db.chain[questId] == true or db.chain[questId] == false) then return true end
    if type(db.chainOff) == "table" and db.chainOff[questId] == true then return true end
    return false
end

function ns.IsAcceptOnly(questId)
    local box = ns.CharDB().acceptOnly
    return type(box) == "table" and box[questId] == true
end

function ns.AcceptOnlyArmed(anchorId)
    local box = ns.CharDB().acceptOnly
    if type(box) ~= "table" or type(anchorId) ~= "number" then return false end
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(anchorId) or nil
    local ids = chain and type(chain.ids) == "table" and chain.ids or { anchorId }
    for _, id in ipairs(ids) do
        if box[id] == true then return true end
    end
    return false
end

-- A quest still in the log uses its cutoff. A header that is only waiting to
-- be accepted uses the reserved handoff prefix, which is the plan's reach.
function ns.AcceptOnlyTarget(anchorId)
    if type(anchorId) ~= "number" then return nil end
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(anchorId) or nil
    if type(chain) ~= "table" or type(chain.ids) ~= "table" then return anchorId end
    local db = ns.CharDB()
    local waiting = type(db.handoff) == "table" and db.handoff[anchorId] ~= nil
    if not waiting or explicitChain(db, anchorId) then
        return ns.ChainCutoff(anchorId, chain)
    end
    local index = chain.index or 1
    local best = anchorId
    for at, id in ipairs(chain.ids) do
        if at > index then
            if db.handoff[id] == nil then break end
            best = id
        end
    end
    return best
end

function ns.SetAcceptOnly(anchorId, enabled)
    if type(anchorId) ~= "number" then return end
    local db = ns.CharDB()
    if type(db.acceptOnly) ~= "table" then db.acceptOnly = {} end
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(anchorId) or nil
    local ids = chain and type(chain.ids) == "table" and chain.ids or { anchorId }
    for _, id in ipairs(ids) do db.acceptOnly[id] = nil end
    if not enabled then return end
    local target = ns.AcceptOnlyTarget(anchorId)
    if type(target) == "number" then db.acceptOnly[target] = true end
end

function ns.RetargetAcceptOnly(anchorId)
    if not ns.AcceptOnlyArmed(anchorId) then return end
    ns.SetAcceptOnly(anchorId, true)
end

-- Keep the mark while the quest is in the log, still reserved, or still part
-- of a chain that has a quest in the log. prune runs before the next plan.
function ns.AcceptOnlyKept(questId, live)
    if type(questId) ~= "number" then return false end
    if type(live) == "table" and live[questId] then return true end
    local db = ns.CharDB()
    if type(db.handoff) == "table" and db.handoff[questId] ~= nil then return true end
    if type(ns.PickedCovers) == "function" and ns.PickedCovers(questId) then return true end
    if type(live) ~= "table" then return false end
    for anchor in pairs(live) do
        local chain = ns.ChainInfo(anchor)
        if type(chain) == "table" and type(chain.ids) == "table" then
            for _, id in ipairs(chain.ids) do
                if id == questId then return true end
            end
        end
    end
    return false
end

function ns.ChainLabel(chain)
    if not chain then return nil end
    local label = string.format("Chain %d/%d", chain.index, chain.total)
    if chain.branched then label = label .. " · Branch" end
    return label
end

function ns.FollowupBriefs(questId)
    local briefs = {}
    if type(questId) ~= "number" or not ns.QuestExists(questId) then return briefs end
    local chain = ns.ChainInfo(questId)
    if type(chain) == "table" and type(chain.ids) == "table" and type(chain.index) == "number" then
        for index = chain.index + 1, #chain.ids do
            if #briefs >= 6 then break end
            local id = chain.ids[index]
            local zone = "No zone"
            if ns.ObjectiveZoneLabel then
                local label = ns.ObjectiveZoneLabel(id)
                if type(label) == "string" and label ~= "" then zone = label end
            end
            briefs[#briefs + 1] = {
                id = id,
                name = ns.QuestName(id) or ("Quest " .. id),
                zone = zone,
            }
        end
        if #briefs > 0 or not chain.branched then return briefs end
    end
    local seen = { [questId] = true }

    local function push(id)
        if #briefs >= 6 then return false end
        if type(id) ~= "number" or seen[id] or not ns.QuestExists(id) then return false end
        seen[id] = true
        local zone = "No zone"
        if ns.ObjectiveZoneLabel then
            local label = ns.ObjectiveZoneLabel(id)
            if type(label) == "string" and label ~= "" then zone = label end
        end
        briefs[#briefs + 1] = {
            id = id,
            name = ns.QuestName(id) or ("Quest " .. id),
            zone = zone,
        }
        return true
    end

    local cursor = questId
    for _ = 1, 6 do
        if #briefs >= 6 then break end
        local nextId, branched = nextOf(cursor)
        if nextId then
            if not push(nextId) then break end
            cursor = nextId
        elseif branched then
            for _, child in ipairs(idList(cursor, "childQuests")) do
                push(child)
            end
            break
        else
            break
        end
    end
    return briefs
end

function ns.FollowupId(chain, inLog)
    local nextId = chain and chain.nextId
    if not nextId or (inLog and inLog[nextId]) then return nil end
    if ns.IsQuestDone(nextId) or not ns.PlayerCanTake(nextId) then return nil end
    if type(ns.QuestHidden) == "function" and ns.QuestHidden(nextId) then return nil end

    for _, other in ipairs(ns.QuestList(nextId, "exclusiveTo")) do
        local id = absId(other)
        if id and ((inLog and inLog[id]) or ns.IsQuestDone(id)) then return nil end
    end
    return nextId
end
