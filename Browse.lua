local _, ns = ...

-- One list for My Plan, Log, Quests, and Library Books. The tabs differ in which quests
-- they show and in a few filters. Every line looks and works the same on all of them.
local parent = ns.quests
if not parent then return end

local ROW_QUEST = 32
local ROW_CHAIN = 24
local ROW_ACTION = 26
local ZONE_GAP = 16
local ZONE_HEADER = 28
local SUB_HEADER = 22
local SUB_INDENT = 18
local CHAIN_INDENT = 10
local STATE_WIDTH = 170

local GOLD = { 1, 0.82, 0 }
local GREEN = { 0.25, 0.85, 0.28 }
local ORANGE = { 1, 0.55, 0.2 }
local RED = { 1, 0.35, 0.35 }
local GRAY = { 0.6, 0.6, 0.6 }
local WHITE_CODE = "|cffffffff"
local GRAY_CODE = "|cff999999"

local silent = false

-- `open` says whether a zone starts open. On the other tabs only the player's zone does.
-- `zones` has the ones the player opened or closed by hand.
local views = {
    ["My Plan"] = { open = true, zones = {}, text = "", query = "", scroll = 0 },
    Log = { open = true, zones = {}, text = "", query = "", scroll = 0 },
    Quests = { catalog = true, zones = {}, text = "", query = "", scroll = 0 },
    ["Library Books (wip)"] = { catalog = true, books = true, zones = {}, text = "", query = "", scroll = 0 },
}
local viewName, view
-- Chains start open. Only the ones the player closed are kept here, for every tab.
local closedChains = {}
-- Rows unchecked on My Plan. They stay until the player leaves the tab.
local kept = {}
local keptState = {}

local function clip(line)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    if line.SetMaxLines then line:SetMaxLines(1) end
end

local function fit(scroll, height)
    scroll.contentHeight = height
    local width = scroll:GetWidth()
    if width < 80 then width = 420 end
    scroll.child:SetWidth(width)
    local view = scroll:GetHeight() or 0
    if view < 0 then view = 0 end
    scroll.child:SetHeight(math.max(height, view, 1))
    local maxScroll = math.max(0, scroll.child:GetHeight() - view)
    if scroll:GetVerticalScroll() > maxScroll then scroll:SetVerticalScroll(maxScroll) end
end

local function newCheck(owner, size)
    local box = CreateFrame("CheckButton", nil, owner)
    box:SetSize(size, size)
    ns.StyleCheck(box)
    if box.SetMotionScriptsWhileDisabled then box:SetMotionScriptsWhileDisabled(true) end
    return box
end

local function paintExpand(button, open)
    local base = open and "Interface\\Buttons\\UI-MinusButton-" or "Interface\\Buttons\\UI-PlusButton-"
    button:SetNormalTexture(base .. "UP")
    button:SetPushedTexture(base .. "DOWN")
    button:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight")
end

local function hideTip()
    ns.ReleaseQuestTip()
end

local function showTip(owner, title, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 0.82, 0)
    for index, text in ipairs(lines) do
        local tone = index == 1 and 1 or 0.8
        GameTooltip:AddLine(text, tone, tone, tone, true)
    end
    GameTooltip:Show()
end

local search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
search:SetHeight(20)
search:SetPoint("TOPLEFT", 28, -70)
search:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -28, -70)
search:SetAutoFocus(false)
search:SetFontObject("GameFontHighlightSmall")
search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)

local searchHint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
searchHint:SetPoint("LEFT", 6, 0)
searchHint:SetText("At least 3 characters")

local function paintSearchHint()
    local trimmed = (search:GetText() or ""):match("^%s*(.-)%s*$") or ""
    if trimmed == "" then
        searchHint:SetShown(not search:HasFocus())
    else
        searchHint:SetShown(#trimmed < 3)
    end
end

search:SetScript("OnEditFocusGained", paintSearchHint)
search:SetScript("OnEditFocusLost", paintSearchHint)
search:SetScript("OnTextChanged", function(self)
    paintSearchHint()
    if not view then return end
    view.text = self:GetText() or ""
    local query = ns.SearchText(view.text)
    if query == view.query then return end
    view.query = query
    ns.RenderCatalog()
end)

local function filter(text, title, lines, onClick)
    local box = newCheck(parent, 22)
    box.label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    box.label:SetPoint("LEFT", box, "RIGHT", 2, 0)
    box.label:SetText(text)
    box:SetScript("OnClick", function(self)
        if silent then return end
        onClick(self:GetChecked() and true or false)
        ns.RenderCatalog()
    end)
    box:SetScript("OnEnter", function(self) showTip(self, title, lines()) end)
    box:SetScript("OnLeave", hideTip)
    return box
end

local zoneCheck = filter("This zone", "This zone", function()
    local place = ns.CatalogPlayerPlace()
    return { "Only quests that are listed under your current zone. Search still applies.", place and place.name or nil }
end, function(on) view.thisZone = on end)

local hideCheck = filter("Hide finished", "Hide finished", function()
    return { "Hides quests and chains that are already finished. Finished quests inside an open chain stay visible." }
end, function(on) ns.CharDB().hideCompleted = on end)

local guideCheck = filter("In guide", "In guide", function()
    return { "Only quests that are currently in the guide." }
end, function(on) view.inGuide = on end)

local scroll = CreateFrame("ScrollFrame", "ClearTheLogCatalogScroll", parent, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -126)
scroll:SetPoint("BOTTOMRIGHT", -34, 36)
local child = CreateFrame("Frame", nil, scroll)
child:SetSize(1, 1)
scroll:SetScrollChild(child)
scroll.child = child
scroll:SetScript("OnSizeChanged", function(self)
    if self.contentHeight then fit(self, self.contentHeight) end
end)

local status = parent:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
status:SetPoint("BOTTOMLEFT", 24, 16)
status:SetJustifyH("LEFT")
status:SetWordWrap(false)

-- The level the guide leads to, on every tab with a quest list.
local ending = CreateFrame("Frame", nil, parent)
ending:SetPoint("BOTTOMRIGHT", -24, 12)
ending:SetSize(1, 20)
ending:EnableMouse(true)
ending.text = ending:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
ending.text:SetPoint("RIGHT", 0, 0)
status:SetPoint("RIGHT", ending, "LEFT", -12, 0)

local function levelText(level, max)
    return max and tostring(level) or string.format("%.1f", level)
end

local function xpText(amount)
    local text = tostring(math.floor(amount + 0.5))
    local count
    repeat text, count = text:gsub("^(%d+)(%d%d%d)", "%1,%2") until count == 0
    return text
end

local function paintEnding()
    local result = view and ns.GuideEndLevel() or nil
    ending.result = result
    ending:SetShown(result ~= nil)
    ending.text:SetText(result and "Guide ends at level |cffffd100" .. levelText(result.level, result.max) .. "|r" or "")
    ending:SetWidth(result and math.ceil(ending.text:GetStringWidth()) + 2 or 1)
end

local function showEndingTip()
    local result = ending.result
    if not result then return end
    local text = {
        "You are at level " .. levelText(result.from) .. " now.",
        "Quests: " .. xpText(result.quests) .. " XP",
        "Kills for objectives: about " .. xpText(result.kills) .. " XP",
    }
    if result.unknown > 0 then
        text[#text + 1] = result.unknown == 1 and "1 quest has no known XP and is not counted."
            or result.unknown .. " quests have no known XP and are not counted."
    end
    if (ns.questLogHeld or 0) > 0 then
        text[#text + 1] = "Quests that do not fit in your quest log yet are not counted."
    end
    if result.gate then
        text[#text + 1] = string.format("A quest on the way needs level %d. The guide only brings you to %s by then.",
            result.gate, levelText(result.gateAt))
    end
    text[#text + 1] = "Other kills and rested XP are not counted, so you will usually end up a bit higher."
    showTip(ending, "Guide ends at level " .. levelText(result.level, result.max), text)
end
ending:SetScript("OnEnter", showEndingTip)
ending:SetScript("OnLeave", hideTip)

local empty = child:CreateFontString(nil, "ARTWORK", "GameFontDisable")
empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, 0)
empty:SetJustifyH("LEFT")
empty:Hide()

-- Reset asks first. The question covers the list, so nothing below it can be clicked.
local reset = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
reset:SetSize(80, 22)
reset:SetPoint("TOPRIGHT", -28, -98)
reset:SetText("Reset")

local ask = CreateFrame("Frame", nil, parent)
ask:SetPoint("TOPLEFT", 10, -62)
ask:SetPoint("BOTTOMRIGHT", -10, 10)
ask:SetFrameLevel((parent:GetFrameLevel() or 0) + 50)
ask:EnableMouse(true)
ask:Hide()
ask.back = ask:CreateTexture(nil, "BACKGROUND")
ask.back:SetAllPoints()
ask.back:SetColorTexture(0.04, 0.05, 0.07, 0.96)
ask.text = ask:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
ask.text:SetPoint("CENTER", 0, 24)
ask.text:SetText("Take every quest, utility stop, and custom step out of the guide?")
ask.yes = CreateFrame("Button", nil, ask, "UIPanelButtonTemplate")
ask.yes:SetSize(100, 22)
ask.yes:SetPoint("TOPRIGHT", ask, "CENTER", -6, 0)
ask.yes:SetText("Reset")
ask.no = CreateFrame("Button", nil, ask, "UIPanelButtonTemplate")
ask.no:SetSize(100, 22)
ask.no:SetPoint("TOPLEFT", ask, "CENTER", 6, 0)
ask.no:SetText("Cancel")
ask.no:SetScript("OnClick", function() ask:Hide() end)

local function forgetKept()
    kept, keptState = {}, {}
end

ask.yes:SetScript("OnClick", function()
    ask:Hide()
    forgetKept()
    ns.ResetGuide()
end)
reset:SetScript("OnClick", function()
    search:ClearFocus()
    ask:Show()
end)
reset:SetScript("OnEnter", function(self)
    showTip(self, "Reset", { "Clears every quest, utility stop, and custom step from the guide. Asks first." })
end)
reset:SetScript("OnLeave", hideTip)

local buildingTip = false

local function showQuestTip(owner, questId, title, chainText, lines, known)
    if type(questId) ~= "number" or buildingTip then return end
    ns.QuestBlurb(questId)
    ns.KeepQuestTip(questId, function()
        showQuestTip(owner, questId, title, chainText, lines, known)
    end)
    buildingTip = true
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "Quest", 1, 0.82, 0)
    if chainText then GameTooltip:AddLine(chainText, 1, 0.82, 0) end
    ns.AddQuestDetails(questId)
    if known == false then GameTooltip:AddLine("Not in QuestieDB.", 0.8, 0.8, 0.8) end
    for _, line in ipairs(lines) do
        local tone = line.tone or { 0.8, 0.8, 0.8 }
        GameTooltip:AddLine(line.text, tone[1], tone[2], tone[3], true)
    end
    GameTooltip:Show()
    buildingTip = false
end
showQuestTip = ns.Guarded(showQuestTip, function() buildingTip = false end)

local function isDone(questId)
    return ns.IsQuestDone(questId) and true or false
end

local function isLive(questId)
    return type(ns.liveQuestIds) == "table" and ns.liveQuestIds[questId] and true or false
end

local function isComplete(questId)
    for _, quest in ipairs(ns.lastPlan and ns.lastPlan.quests or {}) do
        if quest.id == questId then return quest.complete and not quest.pending end
    end
    return false
end

-- The tab that lists a quest, or nil when none does.
local function listOf(questId)
    if isLive(questId) then return "Log" end
    if not (ns.catalogById and ns.catalogById[questId]) then return nil end
    return ns.IsLibraryQuest(questId) and "Library Books (wip)" or "Quests"
end

local function needsState(questId, ids)
    local missing, planned = {}, {}
    for _, need in ipairs(ns.OutsideNeeds(questId, ids)) do
        if need.state == "missing" then missing[#missing + 1] = need
        elseif need.state == "planned" then planned[#planned + 1] = need end
    end
    local function label(list)
        if #list > 1 then return #list .. " quests" end
        return ns.QuestName(list[1].ids[1]) or ("Quest " .. list[1].ids[1])
    end
    return #missing > 0 and label(missing) or nil, #planned > 0 and label(planned) or nil, missing[1]
end

-- One wording for the state of a quest on every tab. Only the first that applies is
-- shown. `target` is the quest a click on it leads to, and `list` the tab it is on.
local function questState(questId, ids, options)
    if options.finished then return { text = "Finished", tone = GRAY } end
    if isLive(questId) then
        local target = viewName ~= "Log" and questId or nil
        if isComplete(questId) then return { text = "Complete", tone = GREEN, target = target, list = "Log" } end
        if viewName == "Log" then return nil end
        return { text = "In log", tone = GRAY, target = target, list = "Log" }
    end
    local missing, planned, need = needsState(questId, ids)
    if missing then
        local target, list
        for _, id in ipairs(need.ids) do
            if not target then
                list = listOf(id)
                if list then target = id end
            end
        end
        return { text = "Needs: " .. missing, tone = RED, target = target, list = list }
    end
    if options.blocked then return { text = "Not available", tone = RED } end
    local skill, profession = ns.QuestSkillShort(questId)
    if skill then return { text = "Needs skill " .. skill .. " in " .. profession, tone = ORANGE } end
    if ns.QuestLevelLocked(questId) then
        return { text = "Needs level " .. (ns.QuestRequiredLevel(questId) or "?"), tone = ORANGE }
    end
    if options.pending then
        return { text = "Accept next", tone = GOLD, target = viewName ~= "Log" and questId or nil, list = "Log" }
    end
    if planned then return { text = "After: " .. planned, tone = GOLD } end
    return nil
end

local function position(ids, questId)
    for index, id in ipairs(ids) do
        if id == questId then return index end
    end
    return nil
end

local function rowIncluded(quest)
    return not kept[quest.key] and ns.CatalogRowIncluded(quest) and true or false
end

-- A later quest that cannot be reached stops the chain in front of it.
local function reachIndex(quest)
    local chain = ns.ChainInfo(quest.anchor)
    local cutoff = chain and ns.ChainCutoff(quest.anchor, chain) or quest.anchor
    local at = position(quest.ids, cutoff) or quest.openIndex
    local blockAt = position(quest.ids, quest.blockedAt)
    if blockAt and blockAt <= at then at = blockAt - 1 end
    return math.max(at, quest.openIndex)
end

-- Quests in the log are changed on the Log tab and on My Plan, together with their chain.
local function isLocked(quest)
    return view.catalog and quest.logged and true or false
end

local function changed()
    ns.RequestRefresh("manual")
end

local function setIncluded(quest, on)
    if on and kept[quest.key] then
        ns.RestoreRowState(keptState[quest.key])
        kept[quest.key], keptState[quest.key] = nil, nil
        changed()
        return
    end
    if not on and viewName == "My Plan" then
        kept[quest.key] = quest
        keptState[quest.key] = ns.SaveRowState(quest)
    end
    if quest.kind == "pick" then
        ns.SetPicked(quest.rootId, on)
        changed()
    elseif quest.pending and not on then
        -- Nothing in the log stands for this chain, so it leaves the list as well.
        ns.DropQuestLine(quest.anchor)
    else
        ns.SetIncluded(quest.anchor, on)
        changed()
    end
end

local function setThrough(quest, memberId)
    if quest.kind == "pick" and not ns.IsPicked(quest.rootId) then
        ns.IncludeThrough(quest.rootId, memberId)
    else
        if quest.kind == "log" then ns.IncludeLogQuest(quest.anchor) end
        ns.AdjustChain(quest.anchor, memberId)
    end
    changed()
end

local function toggleLater(quest)
    if quest.kind == "pick" then
        ns.CatalogToggleAll(quest.rootId)
    else
        ns.IncludeLogQuest(quest.anchor)
        ns.ToggleChainFollowups(quest.anchor)
    end
    changed()
end

local function setAcceptOnly(quest, on)
    if quest.kind == "pick" then
        ns.CatalogSetAcceptOnly(quest.rootId, on)
    else
        if on and not ns.IsIncluded(quest.anchor) then ns.SetIncluded(quest.anchor, true) end
        ns.SetAcceptOnly(quest.anchor, on)
    end
    changed()
end

local function addNeeded(quest)
    for _, id in ipairs(ns.NeededQuests(quest)) do ns.IncludeQuest(id) end
    if not ns.CatalogRowIncluded(quest) then
        if quest.kind == "pick" then ns.SetPicked(quest.rootId, true) else ns.SetIncluded(quest.anchor, true) end
    end
    changed()
end

-- A search opens every chain, which is thousands of lines. Only the lines in view
-- get a widget. A widget stays with its line until that line scrolls out.
local VIEW_MARGIN = 200
local lines = {}
local pools = {}
local flashKey

local function release(line)
    local widget = line.widget
    if not widget then return end
    line.widget = nil
    widget:Hide()
    local free = pools[line.make]
    if not free then
        free = {}
        pools[line.make] = free
    end
    free[#free + 1] = widget
end

local function putLine(line, widget)
    line.widget = widget
    widget:ClearAllPoints()
    widget:SetPoint("TOPLEFT", child, "TOPLEFT", line.indent, -line.y)
    widget:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -line.y)
    widget:Show()
    line.fill(widget)
    if not widget.flash then
        widget.flash = widget:CreateTexture(nil, "BORDER")
        widget.flash:SetAllPoints()
        widget.flash:SetColorTexture(1, 0.82, 0, 0.35)
    end
    widget.flash:SetShown(line.key == flashKey)
end

local function showLines()
    local top = scroll:GetVerticalScroll() or 0
    local bottom = top + math.max(scroll:GetHeight() or 0, 1) + VIEW_MARGIN
    top = top - VIEW_MARGIN
    for _, line in ipairs(lines) do
        if line.widget and (line.y > bottom or line.y + line.height < top) then release(line) end
    end
    for _, line in ipairs(lines) do
        if line.y > bottom then break end
        if not line.widget and line.y + line.height >= top then
            local free = pools[line.make]
            local widget = free and table.remove(free) or line.make()
            putLine(line, widget)
        end
    end
end

scroll:HookScript("OnVerticalScroll", showLines)
scroll:HookScript("OnSizeChanged", showLines)

local function zoneHeader()
    local row = CreateFrame("Button", nil, child)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetAllPoints()
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("LEFT", 4, 0)
    row.meta = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.meta:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.meta:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.name:SetPoint("LEFT", row.expand, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.meta, "LEFT", -8, 0)
    clip(row.name)
    row:SetScript("OnClick", function()
        if silent or not row.key or view.query ~= "" then return end
        view.zones[row.key] = not row.opened
        ns.RenderCatalog()
    end)
    row.expand:SetScript("OnClick", function() row:Click() end)
    return row
end

-- What a quest and a quest of its chain have in common.
local function questLine(shade)
    local row = CreateFrame("Button", nil, child)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(shade[1], shade[2], shade[3], shade[4])
    row.hover = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.08)
    row.hover:Hide()
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetPoint("TOPLEFT", 0, 0)
    row.mark:SetPoint("BOTTOMLEFT", 0, 0)
    row.mark:SetWidth(3)
    row.mark:SetColorTexture(1, 0.82, 0, 0.95)
    row.state = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.state:SetWordWrap(false)
    row.state:SetJustifyH("RIGHT")
    row.under = row:CreateTexture(nil, "ARTWORK")
    row.under:SetHeight(1)
    row.under:SetPoint("TOPLEFT", row.state, "BOTTOMLEFT", 0, 0)
    row.under:SetPoint("TOPRIGHT", row.state, "BOTTOMRIGHT", 0, 0)
    row.link = CreateFrame("Button", nil, row)
    row.link:SetPoint("TOPLEFT", row.state, "TOPLEFT", -2, 4)
    row.link:SetPoint("BOTTOMRIGHT", row.state, "BOTTOMRIGHT", 2, -4)
    row.link:SetScript("OnClick", function()
        if silent or not row.target then return end
        hideTip()
        ns.ShowInList(row.targetList, row.target)
    end)

    local function enter(owner)
        row.hover:Show()
        if row.tip then row.tip(owner) end
    end
    local function leave()
        row.hover:Hide()
        hideTip()
    end
    function row.watch(widget)
        widget:SetScript("OnEnter", function() enter(widget) end)
        widget:SetScript("OnLeave", leave)
    end
    row.watch(row)
    row.watch(row.link)
    return row
end

-- Puts the state left of `beside` and returns what the name can reach up to.
local function putState(row, state, beside, side, gap, fallback)
    row.state:ClearAllPoints()
    local text = state and state.text or fallback
    row.target = state and state.target or nil
    row.targetList = state and state.list or nil
    row.link:SetShown(row.target ~= nil)
    row.under:SetShown(row.target ~= nil)
    if not text then
        row.state:Hide()
        return beside, side, gap
    end
    local tone = state and state.tone or GRAY
    row.state:SetText("")
    row.state:SetWidth(0)
    row.state:SetText(text)
    row.state:SetWidth(math.min(STATE_WIDTH, math.ceil(row.state:GetStringWidth()) + 2))
    row.state:SetTextColor(tone[1], tone[2], tone[3])
    row.under:SetColorTexture(tone[1], tone[2], tone[3], 0.6)
    row.state:SetPoint("RIGHT", beside, side, gap, 0)
    row.state:Show()
    return row.state, "LEFT", -8
end

local function putName(row, beside, side, gap)
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.name:SetPoint("RIGHT", beside, side, gap, 0)
end

local function titleText(level, questId, name, dim)
    -- The level keeps its color on a gray quest too.
    return ns.QuestLevelPrefix(level, questId) .. (dim and GRAY_CODE or WHITE_CODE) .. (name or "Quest") .. "|r"
end

local ACCEPT_ONLY = {
    "The last quest included is accepted, and its objectives are left out.",
    "Quests before that one are still completed. Including a later quest moves this there.",
    "If that quest is already in your log, the guide leaves it out until you clear this.",
}

local function newAcceptOnly(row)
    local box = newCheck(row, 18)
    box.label = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    box.label:SetText("Accept only")
    box:SetScript("OnClick", function(self)
        if silent or not row.quest then return end
        setAcceptOnly(row.quest, self:GetChecked() and true or false)
    end)
    box:SetScript("OnEnter", function(self) showTip(self, "Accept only", ACCEPT_ONLY) end)
    box:SetScript("OnLeave", hideTip)
    return box
end

local function fillAcceptOnly(box, quest, shown)
    box:SetShown(shown)
    box.label:SetShown(shown)
    if not shown then return end
    local usable = rowIncluded(quest) or not (kept[quest.key] or quest.blockedAt == quest.openId)
    if usable then box:Enable() else box:Disable() end
    box:SetChecked(ns.AcceptOnlyArmed(quest.anchor) and true or false)
end

local function lockedText(quest)
    return { text = "This quest is in your log. Click \"" .. (quest.pending and "Accept next" or "In log")
        .. "\" to change it there.", tone = { 0.7, 0.7, 0.7 } }
end

local function questRow()
    local row = questLine({ 1, 1, 1, 0.04 })
    row:SetHeight(ROW_QUEST)
    row.check = newCheck(row, 24)
    row.check:SetPoint("LEFT", 6, 0)
    row.watch(row.check)
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.start = ns.NewStartButton(row)
    row.chainLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.chainLabel:SetPoint("RIGHT", row.expand, "LEFT", -4, 0)
    row.acceptOnly = newAcceptOnly(row)
    row.acceptOnly:SetPoint("RIGHT", row.acceptOnly.label, "LEFT", -2, 0)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    clip(row.name)
    function row.tip(owner)
        local quest = row.quest
        local extra = {}
        if row.locked then
            extra[1] = lockedText(quest)
        elseif quest.blockedAt == quest.openId and not row.included and not kept[quest.key] then
            extra[1] = { text = "Add the missing quests to the guide first.", tone = RED }
        elseif quest.pending then
            extra[1] = { text = "Accept this quest to continue the chain.", tone = GOLD }
            if viewName == "Log" then
                extra[2] = { text = "Uncheck to remove this chain from the guide and the quest list." }
            end
        end
        showQuestTip(owner, quest.openId, quest.name, row.chainText, extra, quest.known)
    end
    local function click()
        if silent or not row.quest then return end
        if row.usable then
            setIncluded(row.quest, not row.included)
        else
            row.check:SetChecked(row.included)
        end
    end
    row.check:SetScript("OnClick", click)
    row:SetScript("OnClick", click)
    row.expand:SetScript("OnClick", function()
        if silent or not row.quest or view.query ~= "" then return end
        closedChains[row.quest.rootId] = not closedChains[row.quest.rootId] or nil
        ns.RenderCatalog()
    end)
    row.expand:SetScript("OnEnter", function(self)
        showTip(self, closedChains[row.quest.rootId] and "Show chain" or "Hide chain", {
            "Shows or hides every quest in this chain, on every tab.",
        })
    end)
    row.expand:SetScript("OnLeave", hideTip)
    return row
end

local function chainMember()
    local row = questLine({ 1, 0.82, 0, 0.08 })
    row:SetHeight(ROW_CHAIN)
    row.rail = row:CreateTexture(nil, "ARTWORK")
    row.rail:SetPoint("TOPLEFT", 22, 0)
    row.rail:SetPoint("BOTTOMLEFT", 22, 0)
    row.rail:SetWidth(2)
    row.rail:SetColorTexture(1, 0.82, 0, 0.55)
    row.check = newCheck(row, 22)
    row.check:SetPoint("LEFT", 30, 0)
    row.watch(row.check)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    clip(row.name)
    function row.tip(owner)
        local extra = {}
        if row.locked then
            extra[1] = lockedText(row.quest)
        elseif row.blocked then
            extra[1] = { text = "Locked until the missing quests are done or in the guide.", tone = RED }
        elseif row.usable then
            extra[1] = { text = row.included and "Uncheck to drop this quest and every quest after it."
                or "Check to include every quest through this one." }
        end
        showQuestTip(owner, row.memberId, row.memberName, nil, extra)
    end
    local function click()
        if silent or not row.quest then return end
        if row.usable then
            setThrough(row.quest, row.memberId)
        else
            row.check:SetChecked(row.included)
        end
    end
    row.check:SetScript("OnClick", click)
    row:SetScript("OnClick", click)
    return row
end

local function actionLine()
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(ROW_ACTION)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.82, 0, 0.08)
    local function button(text, width)
        local made = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        made:SetSize(width, 20)
        made:SetText(text)
        local label = made:GetFontString()
        if label then label:SetFontObject("GameFontHighlightSmall") end
        made:SetScript("OnLeave", hideTip)
        return made
    end
    row.later = button("All later quests", 118)
    row.later:SetScript("OnClick", function()
        if not silent and row.quest then toggleLater(row.quest) end
    end)
    row.later:SetScript("OnEnter", function(self)
        local allOn = rowIncluded(row.quest) and ns.AllFollowupsIncluded(row.quest.anchor)
        showTip(self, "All later quests", {
            allOn and "Turns off every later quest in this chain." or "Turns on every later quest in this chain.",
        })
    end)
    row.acceptOnly = newAcceptOnly(row)
    row.acceptOnly.label:SetPoint("LEFT", row.acceptOnly, "RIGHT", 2, 0)
    row.needed = button("", 150)
    row.needed:SetScript("OnClick", function()
        if not silent and row.quest then addNeeded(row.quest) end
    end)
    row.needed:SetScript("OnEnter", function(self)
        local names = { "Adds these to the guide, and this quest with them:" }
        for index, id in ipairs(ns.NeededQuests(row.quest)) do
            if index > 12 then
                names[#names + 1] = "and more"
                break
            end
            names[#names + 1] = "- " .. (ns.QuestName(id) or ("Quest " .. id))
        end
        showTip(self, self:GetText(), names)
    end)
    return row
end

local function visitLine()
    return ns.PlanVisitRow(child)
end

local function startLine()
    return ns.PlanStartRow(child)
end

local function memberZone(questId, zoneLabel)
    local place = ns.QuestPlacement(questId)
    local name = place.group or place.name
    if not name or name == zoneLabel or place.name == zoneLabel or name == "No zone" then return nil end
    return name
end

local function groupStats(group)
    local shown, picked = 0, 0
    local function count(rows)
        for _, quest in ipairs(rows or {}) do
            shown = shown + 1
            if rowIncluded(quest) then picked = picked + 1 end
        end
    end
    count(group.rows)
    for _, sub in ipairs(group.groupOrder or {}) do count(sub.rows) end
    return shown, picked
end

local function rangeText(range)
    if not range then return "" end
    local r, g, b = ns.ZoneRangeTone(range)
    local levels = range.low == range.high and range.low or (range.low .. "-" .. range.high)
    return string.format("|cff%02x%02x%02x[%s]|r ", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5), levels)
end

local function subKeyOf(group, sub)
    return group.name .. "\n" .. sub.name
end

-- The quests of the current tab by zone, and on My Plan the stops that are no quests.
local function readGroups()
    if view.catalog then
        return ns.CatalogRows({
            books = view.books,
            query = view.query,
            thisZone = view.thisZone,
            inGuide = view.inGuide,
            hideDone = ns.CharDB().hideCompleted ~= false,
        }), {}
    end
    if not ns.lastPlan then return nil, {} end
    if viewName == "Log" then return ns.ListGroups(ns.LogRows(), view), {} end
    local visits = {}
    for _, group in ipairs(ns.PlanVisits(ns.lastPlan)) do
        local stops = {}
        for _, stop in ipairs(group.stops) do
            if ns.CatalogMatch(view.query, { stop.label }, nil, group.name)
                and (not view.thisZone or ns.StopInZone(stop.areaId)) then
                stops[#stops + 1] = stop
            end
        end
        if #stops > 0 then visits[#visits + 1] = { name = group.name, stops = stops } end
    end
    return ns.ListGroups(ns.PlanRows(kept), view), visits
end

local function emptyText()
    if view.catalog then
        if ns.catalogFailed then return "QuestieDB is not loaded." end
        if not ns.catalogReady then
            return "Reading quests… " .. math.floor((ns.catalogProgress or 0) * 100) .. "%"
        end
        if view.query ~= "" then return "No quests match." end
        if view.inGuide then return "No quests in the guide." end
        if view.thisZone then return "No quests in this zone." end
        return "No quests match."
    end
    if not ns.lastPlan then return ns.lastErr or "" end
    if view.query ~= "" then return "No quests match." end
    if view.thisZone then return "No quests in this zone." end
    return viewName == "Log" and "No quests in the log." or "Nothing in the guide."
end

local function paint()
    local groups, visits = readGroups()
    groups = groups or {}
    local y, painted = 0, 0
    local nextLines = {}
    local shown, picked = 0, 0
    local place = ns.CatalogPlayerPlace()
    local searching = view.query ~= ""
    if #groups == 0 and #visits == 0 then
        empty:SetText(emptyText())
        empty:Show()
        y = 24
    else
        empty:Hide()
    end

    -- `key` names the line, so a repaint gives it the widget it already had.
    local function addLine(make, key, indent, height, fill)
        nextLines[#nextLines + 1] = {
            make = make, key = key, indent = indent, y = y, height = height, fill = fill,
        }
        y = y + height
    end

    local function isOpen(key, current)
        if searching then return true end
        local chosen = view.zones[key]
        if chosen ~= nil then return chosen end
        return view.open or current or false
    end

    local function addHeader(key, name, range, meta, opened, nested, tint)
        addLine(zoneHeader, "zone:" .. key, nested and SUB_INDENT or 0, nested and SUB_HEADER or ZONE_HEADER, function(header)
            header:SetHeight(nested and SUB_HEADER or ZONE_HEADER)
            header.key = key
            header.opened = opened
            header.name:SetText(rangeText(range) .. name)
            if nested then header.name:SetTextColor(0.85, 0.85, 0.85) else header.name:SetTextColor(1, 0.82, 0) end
            header.meta:SetText(meta)
            header.bar:SetColorTexture(tint[1], tint[2], tint[3], tint[4])
            paintExpand(header.expand, opened)
        end)
    end

    -- Only My Plan is about the order of the guide.
    local onPlan = viewName == "My Plan"
    local questStart, visitStart
    if onPlan and ns.lastPlan then questStart, visitStart = ns.StartReader(ns.lastPlan.steps) end

    local function drawQuest(quest, indent, zoneLabel)
        painted = painted + 1
        local shaded = painted % 2 == 0
        local hasChain = quest.total > 1
        local chainOpen = hasChain and (searching or not closedChains[quest.rootId])
        local included = rowIncluded(quest)
        local locked = isLocked(quest)
        local ghost = kept[quest.key] ~= nil
        local blocked = quest.blockedAt == quest.openId
        local fixed = locked or quest.finished
        local usable = not fixed and (included or ghost or not blocked)
        addLine(questRow, quest.key, indent, ROW_QUEST, function(row)
            row.quest = quest
            row.included = included
            row.locked = locked
            row.usable = usable
            row.chainText = hasChain and string.format("Chain %d/%d%s", quest.openIndex, quest.total, quest.branched and " · Branch" or "") or nil
            row.shade:SetShown(shaded)
            row.hover:Hide()
            row.mark:SetShown(included)
            row.start:SetShown(onPlan)
            row.expand:ClearAllPoints()
            row.acceptOnly.label:ClearAllPoints()
            local starting = false
            if onPlan then
                local stop, reason, active = questStart(quest.openId, quest.ids)
                if ghost then stop, reason, active = nil, "This quest is no longer in the guide.", false end
                starting = active
                ns.FillStartButton(row.start, stop, reason, active)
                row.expand:SetPoint("RIGHT", row.start, "LEFT", -4, 0)
                row.acceptOnly.label:SetPoint("RIGHT", row.start, "LEFT", -8, 0)
            else
                row.expand:SetPoint("RIGHT", -6, 0)
                row.acceptOnly.label:SetPoint("RIGHT", row, "RIGHT", -8, 0)
            end
            paintExpand(row.expand, chainOpen)
            row.chainLabel:SetShown(hasChain)
            fillAcceptOnly(row.acceptOnly, quest, not hasChain and not fixed)
            local beside, side, gap = row, "RIGHT", -8
            if onPlan then beside, side, gap = row.start, "LEFT", -8 end
            if hasChain then
                row.chainLabel:SetText(string.format("%d/%d%s", quest.openIndex, quest.total, quest.branched and " · Branch" or ""))
                local tone = included and GOLD or GRAY
                row.chainLabel:SetTextColor(tone[1], tone[2], tone[3])
                beside, side, gap = row.chainLabel, "LEFT", -8
            elseif not fixed then
                beside, side, gap = row.acceptOnly, "LEFT", -6
            end
            local state = questState(quest.openId, quest.ids, {
                finished = quest.finished, blocked = blocked, pending = quest.kind == "log" and quest.logged,
            })
            putName(row, putState(row, state, beside, side, gap))
            row.name:SetText(titleText(quest.level, quest.openId, quest.name, fixed or ghost)
                .. (starting and "  |cffffd100start|r" or ""))
            row.check:SetChecked(included)
            if usable then row.check:Enable() else row.check:Disable() end
        end)

        local needed = 0
        if not fixed and not ghost and quest.blockedAt then needed = #ns.NeededQuests(quest) end
        if chainOpen then
            local chainIndent = indent + CHAIN_INDENT
            local reach = included and reachIndex(quest) or 0
            local blockAt = position(quest.ids, quest.blockedAt)
            for index, memberId in ipairs(quest.ids) do
                if not ns.QuestHidden(memberId) or index == quest.openIndex then
                    addLine(chainMember, "member:" .. quest.key .. ":" .. memberId, chainIndent, ROW_CHAIN, function(row)
                        local front = index == quest.openIndex and not quest.finished
                        local finished = not front and (index < quest.openIndex or quest.finished or isDone(memberId))
                        local on = not finished and included and index <= reach
                        local memberBlocked = not finished and blockAt ~= nil and index >= blockAt
                        row.quest = quest
                        row.memberId = memberId
                        row.memberName = ns.QuestName(memberId) or ("Quest " .. memberId)
                        row.locked = locked
                        row.included = on
                        row.blocked = memberBlocked and not on
                        row.usable = not fixed and not ghost and not finished and not front and not row.blocked
                        row.hover:Hide()
                        row.mark:SetShown(on)
                        local state = questState(memberId, quest.ids, {
                            finished = finished,
                            blocked = memberBlocked and index == blockAt,
                            pending = front and quest.kind == "log" and quest.logged,
                        })
                        putName(row, putState(row, state, row, "RIGHT", -8, memberZone(memberId, zoneLabel)))
                        row.name:SetText(index .. ".  " .. titleText(ns.QuestNumber(memberId, "questLevel"), memberId,
                            row.memberName, not front or fixed or ghost))
                        -- The number in front has no color of its own.
                        local tone = front and not (fixed or ghost) and 1 or 0.6
                        row.name:SetTextColor(tone, tone, tone)
                        row.check:SetShown(not finished)
                        row.check:SetChecked(on)
                        if row.usable then row.check:Enable() else row.check:Disable() end
                    end)
                end
            end
        end
        if (chainOpen and not fixed and not ghost) or needed > 0 then
            addLine(actionLine, "action:" .. quest.key, indent + CHAIN_INDENT, ROW_ACTION, function(row)
                row.quest = quest
                local left, side, gap = row, "LEFT", 52
                local function place(widget, shownNow, right)
                    widget:SetShown(shownNow)
                    if not shownNow then return end
                    widget:ClearAllPoints()
                    widget:SetPoint("LEFT", left, side, gap, 0)
                    left, side, gap = right or widget, "RIGHT", 12
                end
                place(row.later, hasChain and quest.openIndex < quest.total and (included or not blocked))
                fillAcceptOnly(row.acceptOnly, quest, hasChain)
                place(row.acceptOnly, hasChain, row.acceptOnly.label)
                row.needed:SetText("Add " .. needed .. " needed quest" .. (needed == 1 and "" or "s"))
                place(row.needed, needed > 0)
            end)
        end
    end

    for index, group in ipairs(groups) do
        if index > 1 then y = y + ZONE_GAP end
        local current = place and place.name == group.name or false
        local opened = group.flat or isOpen(group.name, current)
        local total, selected = groupStats(group)
        shown = shown + total
        picked = picked + selected
        if not group.flat then
            local tint = current and { 1, 0.82, 0, 0.16 } or group.rank > 1 and { 0.55, 0.7, 0.85, 0.10 } or { 1, 1, 1, 0.06 }
            addHeader(group.name, group.name, group.range, selected .. " / " .. total, opened, false, tint)
        end
        if opened then
            for _, sub in ipairs(group.groupOrder) do
                local subCurrent = current and place.group == sub.name
                local subKey = subKeyOf(group, sub)
                local subOpen = isOpen(subKey, subCurrent)
                local subTotal, subSelected = groupStats(sub)
                addHeader(subKey, sub.name, sub.range, subSelected .. " / " .. subTotal, subOpen, true,
                    subCurrent and { 1, 0.82, 0, 0.10 } or { 1, 1, 1, 0.03 })
                if subOpen then
                    for _, quest in ipairs(sub.rows) do drawQuest(quest, SUB_INDENT, sub.name) end
                end
            end
            for _, quest in ipairs(group.rows) do drawQuest(quest, 0, group.name) end
        end
    end
    for index, group in ipairs(visits) do
        if index > 1 or #groups > 0 then y = y + ZONE_GAP end
        local opened = isOpen(group.name, false)
        addHeader(group.name, group.name, nil, tostring(#group.stops), opened, false, { 0.55, 0.7, 0.85, 0.10 })
        if opened then
            for _, stop in ipairs(group.stops) do
                addLine(stop.start and startLine or visitLine, "visit:" .. stop.visitKey, 0, ROW_ACTION, function(row)
                    if stop.start then
                        row.name:SetText(stop.label)
                        return
                    end
                    ns.FillStartButton(row.start, visitStart(stop.visitKey))
                    ns.FillPlanVisit(row, stop)
                end)
            end
        end
    end

    -- This can move the scroll position, so it runs while the old lines still stand.
    fit(scroll, math.max(y, 1))
    local held = {}
    for _, line in ipairs(lines) do
        if line.widget and not held[line.key] then
            held[line.key] = line
        else
            release(line)
        end
    end
    lines = nextLines
    for _, line in ipairs(lines) do
        local old = held[line.key]
        if old and old.make == line.make then
            held[line.key] = nil
            putLine(line, old.widget)
        end
    end
    for _, old in pairs(held) do release(old) end
    showLines()

    if (view.catalog and not ns.catalogReady) or (not view.catalog and not ns.lastPlan) then
        status:SetText(view.catalog and not ns.catalogFailed and emptyText() or "")
    else
        local text = string.format("%d quest%s  ·  %d in guide", shown, shown == 1 and "" or "s", picked)
        if view.thisZone and place then text = place.name .. "  ·  " .. text end
        status:SetText(text)
    end
end

-- `reading` marks a repaint for the progress of the quest scan, which only the tabs
-- that wait for it show.
function ns.RenderCatalog(reading)
    if not view or not scroll:IsShown() or not parent:IsShown() then return end
    if reading == true and not view.catalog then return end
    silent = true
    hideCheck:SetChecked(ns.CharDB().hideCompleted ~= false)
    zoneCheck:SetChecked(view.thisZone and true or false)
    guideCheck:SetChecked(view.inGuide and true or false)
    paintEnding()
    paint()
    silent = false
end
ns.RenderCatalog = ns.Guarded(ns.RenderCatalog, function() silent = false end)

local function setScroll(offset)
    scroll:SetVerticalScroll(math.max(0, math.min(offset, scroll.child:GetHeight() - (scroll:GetHeight() or 0))))
    showLines()
end

-- Shows the list of a tab, or hides it for a tab that has none. Each tab keeps its own
-- search, filters, and scroll position.
function ns.ShowList(name)
    local nextView = views[name]
    ns.catalogPageShown = nextView ~= nil
    if view and nextView ~= view then
        view.scroll = scroll:GetVerticalScroll() or 0
        forgetKept()
        ask:Hide()
    end
    local entering = nextView ~= nil and nextView ~= view
    viewName, view = name, nextView
    local shown = nextView ~= nil
    search:SetShown(shown)
    scroll:SetShown(shown)
    status:SetShown(shown)
    if not shown then ending:Hide() end
    reset:SetShown(name == "My Plan")
    local left = 24
    for _, item in ipairs({
        { zoneCheck, shown and not nextView.books, 100 },
        { hideCheck, shown and nextView.catalog, 118 },
        { guideCheck, shown and nextView.catalog, 100 },
    }) do
        local box, on = item[1], item[2] and true or false
        box:SetShown(on)
        box.label:SetShown(on)
        if on then
            box:ClearAllPoints()
            box:SetPoint("TOPLEFT", left, -98)
            left = left + item[3]
        end
    end
    if not shown then
        search:ClearFocus()
        return
    end
    if not entering then return end
    search:SetText(nextView.text)
    paintSearchHint()
    -- The lines have to stand before the position can be restored.
    ns.RenderCatalog()
    setScroll(nextView.scroll)
end

-- Finds a quest or a stop in the groups of the current tab.
local function findLine(questId, visitKey)
    local groups, visits = readGroups()
    local function inRows(rows, group, sub)
        for _, quest in ipairs(rows or {}) do
            if quest.openId == questId then return { quest = quest, group = group, sub = sub } end
        end
        for _, quest in ipairs(rows or {}) do
            if position(quest.ids, questId) then return { quest = quest, group = group, sub = sub } end
        end
        return nil
    end
    if questId then
        for _, group in ipairs(groups or {}) do
            local found = inRows(group.rows, group)
            for _, sub in ipairs(group.groupOrder) do found = found or inRows(sub.rows, group, sub) end
            if found then return found end
        end
        return nil
    end
    for _, group in ipairs(visits) do
        for _, stop in ipairs(group.stops) do
            if stop.visitKey == visitKey then return { group = group, stop = stop } end
        end
    end
    return nil
end

local flashToken = 0

-- Opens a tab at a quest or a stop. A search or filter that hides it is cleared.
function ns.ShowInList(name, questId, visitKey)
    ns.ShowPlanPage(name)
    if not view then return end
    ask:Hide()
    local found = findLine(questId, visitKey)
    if not found then
        view.query, view.text = "", ""
        view.thisZone, view.inGuide = nil, nil
        search:SetText("")
        paintSearchHint()
        found = findLine(questId, visitKey)
    end
    if not found then
        ns.RenderCatalog()
        status:SetText("That quest is not listed here.")
        return
    end
    view.zones[found.group.name] = true
    if found.sub then view.zones[subKeyOf(found.group, found.sub)] = true end
    local key
    if found.stop then
        key = "visit:" .. visitKey
    elseif questId == found.quest.openId then
        key = found.quest.key
    else
        closedChains[found.quest.rootId] = nil
        key = "member:" .. found.quest.key .. ":" .. questId
    end
    flashKey = key
    ns.RenderCatalog()
    for _, line in ipairs(lines) do
        if line.key == key then setScroll(line.y - 60) end
    end
    flashToken = flashToken + 1
    local token = flashToken
    C_Timer.After(1.6, function()
        if token ~= flashToken then return end
        flashKey = nil
        for _, line in ipairs(lines) do
            if line.widget and line.widget.flash then line.widget.flash:Hide() end
        end
    end)
end

parent:HookScript("OnHide", function()
    forgetKept()
    ask:Hide()
end)

-- The player's zone is listed first and opens on its own, and a skill can unlock quests.
local watcher = CreateFrame("Frame")
watcher:RegisterEvent("ZONE_CHANGED_NEW_AREA")
pcall(watcher.RegisterEvent, watcher, "SKILL_LINES_CHANGED")
watcher:SetScript("OnEvent", function() ns.RenderCatalog() end)

-- A kill or a discovery moves the level without changing the list.
local progress = CreateFrame("Frame")
progress:RegisterEvent("PLAYER_XP_UPDATE")
progress:SetScript("OnEvent", ns.Guarded(function()
    if view and parent:IsShown() then paintEnding() end
end))

ns.ShowList("My Plan")
