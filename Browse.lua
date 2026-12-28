local _, ns = ...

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

local silent = false
local query = ""
local openZones = {}
local openSubs = {}
-- Chains start open. Only the ones the player closed are kept here.
local closedChains = {}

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

local function styleCheck(box)
    if ns.StyleCheck then
        ns.StyleCheck(box)
        return
    end
    box:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    box:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
    box:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
    box:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
end

local function paintExpand(button, open)
    local base = open and "Interface\\Buttons\\UI-MinusButton-" or "Interface\\Buttons\\UI-PlusButton-"
    button:SetNormalTexture(base .. "UP")
    button:SetPushedTexture(base .. "DOWN")
    button:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight")
end

local function hideTip()
    if ns.ReleaseQuestTip then
        ns.ReleaseQuestTip()
    else
        GameTooltip:Hide()
    end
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
    local raw = search:GetText() or ""
    local trimmed = raw:match("^%s*(.-)%s*$") or ""
    searchHint:SetText("At least 3 characters")
    if trimmed == "" then
        searchHint:SetShown(not search:HasFocus())
    elseif #trimmed < 3 then
        searchHint:Show()
    else
        searchHint:Hide()
    end
end

search:SetScript("OnEditFocusGained", paintSearchHint)
search:SetScript("OnEditFocusLost", paintSearchHint)
search:SetScript("OnTextChanged", function(self)
    paintSearchHint()
    local nextQuery = ns.SearchText(self:GetText())
    if nextQuery == query then return end
    query = nextQuery
    ns.catalogQuery = query
    if ns.RenderCatalog then ns.RenderCatalog() end
end)

local zoneCheck = CreateFrame("CheckButton", nil, parent)
zoneCheck:SetSize(22, 22)
zoneCheck:SetPoint("TOPLEFT", 24, -98)
styleCheck(zoneCheck)
local zoneLabel = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
zoneLabel:SetPoint("LEFT", zoneCheck, "RIGHT", 2, 0)
zoneLabel:SetText("This zone")

local hideCheck = CreateFrame("CheckButton", nil, parent)
hideCheck:SetSize(22, 22)
hideCheck:SetPoint("LEFT", zoneLabel, "RIGHT", 16, 0)
styleCheck(hideCheck)
local hideLabel = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
hideLabel:SetPoint("LEFT", hideCheck, "RIGHT", 2, 0)
hideLabel:SetText("Hide completed")

local guideCheck = CreateFrame("CheckButton", nil, parent)
guideCheck:SetSize(22, 22)
guideCheck:SetPoint("LEFT", hideLabel, "RIGHT", 16, 0)
styleCheck(guideCheck)
local guideLabel = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
guideLabel:SetPoint("LEFT", guideCheck, "RIGHT", 2, 0)
guideLabel:SetText("In guide")

local hint = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", 24, -122)
hint:SetPoint("RIGHT", parent, "RIGHT", -24, 0)
hint:SetJustifyH("LEFT")
hint:SetWordWrap(true)
hint:SetText("Check a quest to add it to the guide. Choose follow-ups in its chain.")

local scroll = CreateFrame("ScrollFrame", "ClearTheLogCatalogScroll", parent, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -146)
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
status:SetPoint("RIGHT", parent, "RIGHT", -24, 0)
status:SetJustifyH("LEFT")

local empty = child:CreateFontString(nil, "ARTWORK", "GameFontDisable")
empty:SetPoint("TOPLEFT", child, "TOPLEFT", 4, 0)
empty:SetJustifyH("LEFT")
empty:Hide()

local function showTip(owner, title, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "Quest", 1, 0.82, 0)
    for _, line in ipairs(lines or {}) do
        GameTooltip:AddLine(line.text, line.r or 1, line.g or 1, line.b or 1, true)
    end
    GameTooltip:Show()
end

local buildingTip = false

local function showQuestHover(owner, questId, title, extra, chainText)
    if type(questId) ~= "number" or buildingTip then return end
    if type(ns.QuestBlurb) == "function" then ns.QuestBlurb(questId) end
    if ns.KeepQuestTip then
        ns.KeepQuestTip(questId, function()
            showQuestHover(owner, questId, title, extra, chainText)
        end)
    end
    buildingTip = true
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title or "Quest", 1, 0.82, 0)
    if type(chainText) == "string" and chainText ~= "" then
        GameTooltip:AddLine(chainText, 1, 0.82, 0)
    end
    if ns.AddQuestDetails then
        ns.AddQuestDetails(questId)
    elseif type(ns.QuestBlurb) == "function" then
        local blurb = ns.QuestBlurb(questId)
        if type(blurb) == "string" and blurb ~= "" then
            GameTooltip:AddLine(blurb, 1, 1, 1, true)
        end
    end
    for _, line in ipairs(extra or {}) do
        GameTooltip:AddLine(line.text, line.r or 1, line.g or 1, line.b or 1, true)
    end
    GameTooltip:Show()
    buildingTip = false
end

showQuestHover = ns.Guarded(showQuestHover, function() buildingTip = false end)

-- Short text for quests that unlock this one: the missing ones in red, or the
-- ones the guide gets to first in yellow.
local function needText(questId, ids)
    if type(ns.OutsideNeeds) ~= "function" then return nil end
    local missing, planned = {}, {}
    for _, need in ipairs(ns.OutsideNeeds(questId, ids)) do
        if need.state == "missing" then missing[#missing + 1] = need
        elseif need.state == "planned" then planned[#planned + 1] = need end
    end
    local function label(word, list)
        if #list > 1 then return word .. " " .. #list .. " quests" end
        return word .. " " .. (ns.QuestName(list[1].ids[1]) or ("quest " .. list[1].ids[1]))
    end
    if #missing > 0 then return label("Needs", missing), 1, 0.35, 0.35 end
    if #planned > 0 then return label("After", planned), 1, 0.82, 0 end
    return nil
end

local function anchorOf(row)
    local anchor = row.rootId
    if not row.logged then return anchor end
    local live = ns.liveQuestIds or {}
    for _, id in ipairs(row.ids or {}) do
        if live[id] and not (ns.IsQuestDone and ns.IsQuestDone(id)) then return id end
    end
    local handoff = ns.CharDB().handoff
    if type(handoff) == "table" then
        for _, id in ipairs(row.ids or {}) do
            if handoff[id] ~= nil then return id end
        end
    end
    return anchor
end

local function cutoffOf(row)
    local anchor = anchorOf(row)
    local chain = ns.ChainInfo and ns.ChainInfo(anchor) or nil
    if not chain or type(ns.ChainCutoff) ~= "function" then return anchor end
    return ns.ChainCutoff(anchor, chain)
end

local function position(ids, questId)
    for index, id in ipairs(ids or {}) do
        if id == questId then return index end
    end
    return nil
end

-- A later quest with an outside prerequisite stops the chain that can be checked.
local function reachOf(row)
    local cutoff = cutoffOf(row)
    local ids = row.ids or {}
    local blockAt = position(ids, row.blockedAt)
    local cutoffAt = position(ids, cutoff) or #ids
    if blockAt and blockAt <= cutoffAt then
        if blockAt <= 1 then return nil end
        return ids[blockAt - 1]
    end
    return cutoff
end

local function headerIncluded(row)
    if ns.CatalogRowIncluded then return ns.CatalogRowIncluded(row) end
    if row.finished then return false end
    if row.logged then
        local anchor = anchorOf(row)
        if ns.IsIncluded and not ns.IsIncluded(anchor) then return false end
        return true
    end
    return ns.IsPicked and ns.IsPicked(row.rootId) or false
end

local function memberIncluded(row, memberId, memberIndex)
    if memberIndex < (row.openIndex or 1) then return true end
    if not headerIncluded(row) then return false end
    local reach = reachOf(row)
    local at = position(row.ids, reach)
    if not at then return memberId == row.openId end
    return memberIndex <= at
end

local function memberBlocked(row, memberId, memberIndex)
    local blockAt = position(row.ids, row.blockedAt)
    if not blockAt then return false end
    return memberIndex >= blockAt
end

local function levelRange(minLevel, maxLevel)
    if type(minLevel) ~= "number" or minLevel <= 0 then return nil end
    if type(maxLevel) ~= "number" or maxLevel <= minLevel then
        return "Lv " .. minLevel
    end
    return "Lv " .. minLevel .. "–" .. maxLevel
end

local function listStats(list)
    local visible, selected = 0, 0
    for _, quest in ipairs(list or {}) do
        visible = visible + 1
        if headerIncluded(quest) then selected = selected + 1 end
    end
    return visible, selected
end

local function groupStats(group)
    local visible, selected = listStats(group.rows)
    for _, sub in ipairs(group.groupOrder or {}) do
        local subVisible, subSelected = listStats(sub.rows)
        visible = visible + subVisible
        selected = selected + subSelected
    end
    return visible, selected
end

local function headerMeta(minLevel, maxLevel, selected, visible)
    local parts = {}
    local range = levelRange(minLevel, maxLevel)
    if range then parts[#parts + 1] = range end
    parts[#parts + 1] = string.format("%d/%d", selected or 0, visible or 0)
    return table.concat(parts, "   ")
end

local function questState(quest, blocked)
    if quest.finished then
        return "Done", 0.25, 0.75, 0.25
    end
    if quest.logged then
        return "Log", 0.75, 0.75, 0.75
    end
    if blocked then
        local text, r, g, b = needText(quest.openId, quest.ids)
        if text then return text, r, g, b end
        return "Needs prerequisite", 1, 0.35, 0.35
    end
    if type(ns.QuestLevelLocked) == "function" and ns.QuestLevelLocked(quest.openId) then
        local required = quest.requiredLevel
        if type(required) ~= "number" or required <= 0 then
            required = ns.QuestRequiredLevel and ns.QuestRequiredLevel(quest.openId) or nil
        end
        if type(required) == "number" and required > 0 then
            return "Lv " .. required, 1, 0.5, 0.25
        end
        return "Level", 1, 0.5, 0.25
    end
    return needText(quest.openId, quest.ids)
end

-- A search opens every chain, which is thousands of lines. Only the lines in view
-- get a widget. A widget stays with its line until that line scrolls out.
local VIEW_MARGIN = 200
local lines = {}
local pools = {}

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

local function zoneHeader()
    local row = CreateFrame("Button", nil, child)
    row:SetHeight(ZONE_HEADER)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetAllPoints()
    row.bar:SetColorTexture(1, 1, 1, 0.06)
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("LEFT", 4, 0)
    row.meta = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.meta:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.meta:SetJustifyH("RIGHT")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.name:SetPoint("LEFT", row.expand, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.meta, "LEFT", -8, 0)
    row.name:SetJustifyH("LEFT")
    clip(row.name)
    row:SetScript("OnClick", function()
        if silent or not row.key then return end
        if query:match("%S") then return end
        if row.nested then
            openSubs[row.key] = not openSubs[row.key]
        else
            openZones[row.key] = not openZones[row.key]
        end
        if ns.RenderCatalog then ns.RenderCatalog() end
    end)
    row.expand:SetScript("OnClick", function() row:Click() end)
    return row
end

local function chainMember()
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(ROW_CHAIN)
    row:EnableMouse(true)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.82, 0, 0.08)
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.08)
    row.hover:Hide()
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetPoint("TOPLEFT", 0, 0)
    row.mark:SetPoint("BOTTOMLEFT", 0, 0)
    row.mark:SetWidth(3)
    row.mark:SetColorTexture(1, 0.82, 0, 0.95)
    row.mark:Hide()
    row.rail = row:CreateTexture(nil, "ARTWORK")
    row.rail:SetPoint("TOPLEFT", 22, 0)
    row.rail:SetPoint("BOTTOMLEFT", 22, 0)
    row.rail:SetWidth(2)
    row.rail:SetColorTexture(1, 0.82, 0, 0.55)
    row.check = CreateFrame("CheckButton", nil, row)
    row.check:SetSize(22, 22)
    row.check:SetPoint("LEFT", 30, 0)
    styleCheck(row.check)
    if row.check.SetMotionScriptsWhileDisabled then row.check:SetMotionScriptsWhileDisabled(true) end
    row.zone = row:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    row.zone:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.zone:SetJustifyH("RIGHT")
    row.zone:SetWidth(120)
    clip(row.zone)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.name:SetPoint("RIGHT", row.zone, "LEFT", -4, 0)
    row.name:SetJustifyH("LEFT")
    clip(row.name)
    row.check:SetScript("OnClick", function(self)
        if silent or not row.rootId or not row.memberId then return end
        if row.locked or row.done or row.role ~= "followup" or (row.blocked and not row.included) then
            self:SetChecked(row.checked and true or false)
            return
        end
        if not ns.IsPicked(row.rootId) then
            if ns.IncludeThrough then ns.IncludeThrough(row.rootId, row.memberId) end
        elseif ns.AdjustChain then
            ns.AdjustChain(row.rootId, row.memberId)
        end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.check:SetScript("OnEnter", function(self)
        local lines = {}
        if row.locked then
            lines[#lines + 1] = { text = "This quest is already in your log. Change it on the Log tab.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.done then
            lines[#lines + 1] = { text = "Already complete.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.blocked then
            lines[#lines + 1] = { text = "Locked until the missing quests are done or in the guide.", r = 1, g = 0.35, b = 0.35 }
        elseif row.role == "followup" then
            if row.included then
                lines[#lines + 1] = { text = "Uncheck to drop this quest and every quest after it.", r = 0.8, g = 0.8, b = 0.8 }
            else
                lines[#lines + 1] = { text = "Check to include every quest through this one.", r = 0.8, g = 0.8, b = 0.8 }
            end
        elseif row.role == "current" then
            lines[#lines + 1] = { text = "This is the next quest in the chain.", r = 0.8, g = 0.8, b = 0.8 }
        else
            lines[#lines + 1] = { text = "Earlier in the chain.", r = 0.8, g = 0.8, b = 0.8 }
        end
        showQuestHover(self, row.memberId, row.tipName, lines)
    end)
    row.check:SetScript("OnLeave", hideTip)
    row:SetScript("OnEnter", function()
        row.hover:Show()
        row.check:GetScript("OnEnter")(row.check)
    end)
    row:SetScript("OnLeave", function()
        row.hover:Hide()
        hideTip()
    end)
    return row
end

local function bindAcceptOnly(box, owner)
    box:SetScript("OnClick", function(self)
        if silent or owner.acceptOnlyLock or not owner.rootId or owner.locked or owner.finished then return end
        if owner.blocked and not owner.included then
            self:SetChecked(false)
            return
        end
        if ns.CatalogSetAcceptOnly then
            ns.CatalogSetAcceptOnly(owner.rootId, self:GetChecked() and true or false)
        end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    box:SetScript("OnEnter", function(self)
        showTip(self, "Accept only", {
            { text = "The last quest included is accepted, and its objectives are left out.", r = 1, g = 1, b = 1 },
            { text = "Quests before that one are still completed. Including a later quest moves this there.", r = 0.8, g = 0.8, b = 0.8 },
            { text = "If that quest is not in your log yet, the guide still walks you to its giver.", r = 0.8, g = 0.8, b = 0.8 },
        })
    end)
    box:SetScript("OnLeave", hideTip)
end

local function bindToggleAll(button, owner)
    button:SetScript("OnClick", function()
        if silent or not owner.rootId or owner.locked or owner.finished then return end
        if ns.CatalogToggleAll then ns.CatalogToggleAll(owner.rootId) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    button:SetScript("OnEnter", function(self)
        local lines = {}
        local hasLater = owner.hasChain and (owner.openIndex or 1) < (owner.total or 1)
        if owner.locked then
            lines[1] = { text = "This quest is already in your log. Change it on the Log tab.", r = 0.8, g = 0.8, b = 0.8 }
        elseif not hasLater then
            lines[1] = { text = "This quest has no later quests.", r = 1, g = 1, b = 1 }
        else
            local anchor = anchorOf(owner)
            local allOn = ns.AllFollowupsIncluded and ns.AllFollowupsIncluded(anchor)
            lines[1] = {
                text = allOn and "Turns off every later quest in this chain." or "Turns on every later quest in this chain.",
                r = 1, g = 1, b = 1,
            }
            lines[2] = { text = "The first quest in the chain stays as it is.", r = 0.8, g = 0.8, b = 0.8 }
        end
        showTip(self, "All later quests", lines)
    end)
    button:SetScript("OnLeave", hideTip)
end

local function chainActions()
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(ROW_ACTION)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.82, 0, 0.08)
    row.toggleAll = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.toggleAll:SetSize(118, 20)
    row.toggleAll:SetPoint("LEFT", 52, 0)
    row.toggleAll:SetText("All later quests")
    local toggleLabel = row.toggleAll:GetFontString()
    if toggleLabel then toggleLabel:SetFontObject("GameFontHighlightSmall") end
    row.acceptOnly = CreateFrame("CheckButton", nil, row)
    row.acceptOnly:SetSize(18, 18)
    row.acceptOnly:SetPoint("LEFT", row.toggleAll, "RIGHT", 10, 0)
    styleCheck(row.acceptOnly)
    if row.acceptOnly.SetMotionScriptsWhileDisabled then row.acceptOnly:SetMotionScriptsWhileDisabled(true) end
    row.acceptLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.acceptLabel:SetPoint("LEFT", row.acceptOnly, "RIGHT", 2, 0)
    row.acceptLabel:SetText("Accept only")
    bindToggleAll(row.toggleAll, row)
    bindAcceptOnly(row.acceptOnly, row)
    return row
end

local function questRow()
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(ROW_QUEST)
    row:EnableMouse(true)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 1, 1, 0.04)
    row.hover = row:CreateTexture(nil, "BACKGROUND")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.08)
    row.hover:Hide()
    row.mark = row:CreateTexture(nil, "ARTWORK")
    row.mark:SetPoint("TOPLEFT", 0, 0)
    row.mark:SetPoint("BOTTOMLEFT", 0, 0)
    row.mark:SetWidth(3)
    row.mark:SetColorTexture(1, 0.82, 0, 0.95)
    row.mark:Hide()
    row.check = CreateFrame("CheckButton", nil, row)
    row.check:SetSize(24, 24)
    row.check:SetPoint("LEFT", 6, 0)
    styleCheck(row.check)
    if row.check.SetMotionScriptsWhileDisabled then row.check:SetMotionScriptsWhileDisabled(true) end
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("RIGHT", -6, 0)
    row.chainLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.chainLabel:SetWidth(56)
    row.chainLabel:SetJustifyH("RIGHT")
    row.state = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.state:SetJustifyH("RIGHT")
    row.state:SetWidth(120)
    clip(row.state)
    row.acceptOnly = CreateFrame("CheckButton", nil, row)
    row.acceptOnly:SetSize(18, 18)
    styleCheck(row.acceptOnly)
    if row.acceptOnly.SetMotionScriptsWhileDisabled then row.acceptOnly:SetMotionScriptsWhileDisabled(true) end
    row.acceptLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.acceptLabel:SetText("Accept only")
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    clip(row.name)
    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
    row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)
    local function questTipLines()
        local lines = {}
        if row.locked then
            lines[#lines + 1] = { text = "This quest is already in your log. Change it on the Log tab.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.finished then
            lines[#lines + 1] = { text = "Already complete.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.blocked and not row.included then
            lines[#lines + 1] = { text = "Add the missing quests to the guide first.", r = 1, g = 0.35, b = 0.35 }
        else
            lines[#lines + 1] = { text = "Check to add this quest to the guide. Choose follow-ups in its chain.", r = 0.8, g = 0.8, b = 0.8 }
        end
        return lines
    end
    local function showRowTip(owner)
        showQuestHover(owner, row.openId, row.tipName, questTipLines(), row.chainText)
    end
    row.check:SetScript("OnClick", function(self)
        if silent or not row.rootId then return end
        if row.locked or row.finished or (row.blocked and not row.included) then
            self:SetChecked(row.included and true or false)
            return
        end
        if ns.SetPicked then ns.SetPicked(row.rootId, self:GetChecked() and true or false) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.check:SetScript("OnEnter", function(self) showRowTip(self) end)
    row.check:SetScript("OnLeave", hideTip)
    row.hit:SetScript("OnClick", function()
        if silent or not row.rootId then return end
        if row.locked or row.finished or (row.blocked and not row.included) then return end
        if ns.SetPicked then ns.SetPicked(row.rootId, not row.included) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.hit:SetScript("OnEnter", function(self) showRowTip(self) end)
    row.hit:SetScript("OnLeave", hideTip)
    row:SetScript("OnEnter", function()
        row.hover:Show()
        showRowTip(row)
    end)
    row:SetScript("OnLeave", function()
        row.hover:Hide()
        hideTip()
    end)
    row.expand:SetScript("OnClick", function()
        if silent or not row.rootId or not row.hasChain then return end
        if query:match("%S") then return end
        closedChains[row.rootId] = not closedChains[row.rootId]
        if ns.RenderCatalog then ns.RenderCatalog() end
    end)
    row.expand:SetScript("OnEnter", function(self)
        showTip(self, closedChains[row.rootId] and "Show chain" or "Hide chain", {
            { text = "Shows or hides every quest in this chain.", r = 1, g = 1, b = 1 },
        })
    end)
    row.expand:SetScript("OnLeave", hideTip)
    bindAcceptOnly(row.acceptOnly, row)
    return row
end

local function memberZone(questId, groupName)
    local record = ns.catalogById and ns.catalogById[questId]
    local zone = record and record.zone or nil
    if type(zone) ~= "number" or zone == 0 then return nil end
    local name
    if zone < 0 then
        name = ns.SortCategoryName and ns.SortCategoryName(zone) or nil
    else
        name = ns.ZoneName and ns.ZoneName(zone) or nil
    end
    if type(name) ~= "string" or name == "" or name == groupName or name == "No zone" then return nil end
    return name
end

local function chainText(member, finished)
    local tone = ns.ChainNextColor or "|cffb3b3b3"
    if member.role == "current" then
        tone = ns.ChainCurrentColor or "|cffbf7af2"
    elseif finished then
        tone = ns.ChainDoneColor or "|cff4c8c52"
    end
    local prefix = type(ns.QuestLevelPrefix) == "function" and ns.QuestLevelPrefix(member.level, member.id) or ""
    return member.index .. ".  " .. prefix .. tone .. (member.name or "Quest") .. "|r"
end

scroll:HookScript("OnVerticalScroll", showLines)
scroll:HookScript("OnSizeChanged", showLines)

local function paint()
    local groups = ns.CatalogRows and ns.CatalogRows() or nil
    local indexing = not ns.catalogReady
    local y, usedRows = 0, 0
    local nextLines = {}
    local shown, picked = 0, 0
    local place = ns.CatalogPlayerPlace and ns.CatalogPlayerPlace() or nil
    if indexing or type(groups) ~= "table" or #groups == 0 then
        local text
        if ns.catalogFailed then
            text = "QuestieDB is not loaded."
        elseif indexing then
            local progress = type(ns.catalogProgress) == "number" and math.floor(ns.catalogProgress * 100) or 0
            text = "Reading quests… " .. progress .. "%"
        elseif ns.catalogInGuide then
            text = "No quests in the guide."
        elseif query:match("%S") then
            text = "No quests match."
        elseif ns.catalogThisZone and not ns.catalogBooks then
            text = "No quests in this zone."
        else
            text = "No quests match."
        end
        empty:SetText(text)
        empty:Show()
        y = 24
    else
        empty:Hide()
    end

    local searching = query:match("%S") ~= nil

    -- `key` names the line, so a repaint gives it the widget it already had.
    local function addLine(make, key, indent, height, fill)
        nextLines[#nextLines + 1] = {
            make = make, key = key, indent = indent, y = y, height = height, fill = fill,
        }
        y = y + height
    end

    local function drawQuest(quest, indent, zoneLabel)
        shown = shown + 1
        usedRows = usedRows + 1
        local shaded = usedRows % 2 == 0
        local hasChain = (quest.total or 1) > 1
        local chainOpen = hasChain and (searching or not closedChains[quest.rootId])
        local included = headerIncluded(quest)
        if included then picked = picked + 1 end
        local function fillRow(row)
            local blocked = memberBlocked(quest, quest.openId, quest.openIndex or 1)
            row.rootId = quest.rootId
            row.openId = quest.openId
            row.ids = quest.ids
            row.blocked = blocked
            row.locked = quest.logged and true or false
            row.finished = quest.finished and true or false
            row.included = included
            row.hasChain = hasChain
            row.openIndex = quest.openIndex
            row.total = quest.total
            row.tipName = quest.name
            row.logged = quest.logged and true or false
            row.chainText = hasChain and string.format("Chain %d/%d", quest.openIndex or 1, quest.total or 1) or nil
            if quest.branched and row.chainText then row.chainText = row.chainText .. " · Branch" end
            row.shade:SetShown(shaded)
            row.hover:Hide()
            row.mark:SetShown(included and not row.finished)
            row:SetAlpha(row.finished and 0.85 or 1)

            row.expand:SetShown(hasChain)
            paintExpand(row.expand, chainOpen)
            row.chainLabel:ClearAllPoints()
            row.state:ClearAllPoints()
            row.acceptOnly:ClearAllPoints()
            row.acceptLabel:ClearAllPoints()
            row.name:ClearAllPoints()
            row.hit:ClearAllPoints()
            row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
            row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
            row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)

            local stateText, sr, sg, sb = questState(quest, blocked)
            if stateText then
                row.state:SetText(stateText)
                row.state:SetTextColor(sr, sg, sb)
                row.state:Show()
            else
                row.state:SetText("")
                row.state:Hide()
            end

            if hasChain then
                local chainLabel = string.format("%d/%d", quest.openIndex or 1, quest.total or 1)
                if quest.branched then chainLabel = chainLabel .. " · Branch" end
                row.chainLabel:SetText(chainLabel)
                row.chainLabel:Show()
                row.chainLabel:SetTextColor(included and 1 or 0.45, included and 0.82 or 0.45, included and 0 or 0.45)
                row.chainLabel:SetPoint("RIGHT", row.expand, "LEFT", -2, 0)
                if stateText then
                    row.state:SetPoint("RIGHT", row.chainLabel, "LEFT", -6, 0)
                    row.name:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
                    row.hit:SetPoint("RIGHT", row.state, "LEFT", -4, 0)
                else
                    row.name:SetPoint("RIGHT", row.chainLabel, "LEFT", -6, 0)
                    row.hit:SetPoint("RIGHT", row.chainLabel, "LEFT", -4, 0)
                end
                row.acceptOnly:Hide()
                row.acceptLabel:Hide()
            else
                row.chainLabel:Hide()
                row.acceptOnly:Show()
                row.acceptLabel:Show()
                row.acceptOnly:SetPoint("RIGHT", row, "RIGHT", -8, 0)
                row.acceptLabel:SetPoint("RIGHT", row.acceptOnly, "LEFT", -2, 0)
                if stateText then
                    row.state:SetPoint("RIGHT", row.acceptLabel, "LEFT", -8, 0)
                    row.name:SetPoint("RIGHT", row.state, "LEFT", -6, 0)
                    row.hit:SetPoint("RIGHT", row.state, "LEFT", -4, 0)
                else
                    row.name:SetPoint("RIGHT", row.acceptLabel, "LEFT", -8, 0)
                    row.hit:SetPoint("RIGHT", row.acceptLabel, "LEFT", -4, 0)
                end
            end

            local prefix = type(ns.QuestLevelPrefix) == "function" and ns.QuestLevelPrefix(quest.level, quest.openId) or ""
            local titleColor = quest.finished and "|cff88aa88" or "|cffffffff"
            row.name:SetText(prefix .. titleColor .. (quest.name or "Quest") .. "|r")
            row.check:SetChecked(included and true or false)
            if row.locked or row.finished or (blocked and not included) then
                row.check:Disable()
                row.acceptOnly:Disable()
            else
                row.check:Enable()
                row.acceptOnly:Enable()
            end
            local armed = ns.AcceptOnlyArmed and ns.AcceptOnlyArmed(anchorOf(quest)) or false
            row.acceptOnlyLock = true
            row.acceptOnly:SetChecked(armed and true or false)
            row.acceptOnlyLock = false
        end
        addLine(questRow, "quest:" .. quest.rootId, indent, ROW_QUEST, fillRow)

        if chainOpen then
            local chainIndent = indent + CHAIN_INDENT
            for memberIndex, memberId in ipairs(quest.ids or {}) do
                if not (ns.QuestHidden and ns.QuestHidden(memberId)) then
                    local function fillMember(member)
                        local record = ns.catalogById and ns.catalogById[memberId]
                        local name = record and record.name or (ns.QuestName and ns.QuestName(memberId)) or ("Quest " .. memberId)
                        local level = record and record.level or nil
                        local role = memberIndex < (quest.openIndex or 1) and "past"
                            or (memberIndex == (quest.openIndex or 1) and "current" or "followup")
                        local finished = role == "past" or (ns.IsQuestDone and ns.IsQuestDone(memberId))
                        local on = memberIncluded(quest, memberId, memberIndex)
                        local memberIsBlocked = memberBlocked(quest, memberId, memberIndex)
                        member.rootId = quest.rootId
                        member.memberId = memberId
                        member.ids = quest.ids
                        member.role = role
                        member.done = finished and true or false
                        member.locked = quest.logged and true or false
                        member.blocked = memberIsBlocked and not finished
                        member.included = on and true or false
                        member.checked = (finished or on) and true or false
                        member.hover:Hide()
                        member.mark:SetShown(on and not finished)
                        member.tipName = name
                        member.zoneText = memberZone(memberId, zoneLabel)
                        local need, nr, ng, nb
                        if not finished and not (ns.liveQuestIds and ns.liveQuestIds[memberId]) then
                            need, nr, ng, nb = needText(memberId, quest.ids)
                        end
                        member.zone:SetText(need or member.zoneText or "")
                        member.zone:SetTextColor(nr or 0.5, ng or 0.5, nb or 0.5)
                        member.name:SetText(chainText({
                            index = memberIndex,
                            level = level,
                            id = memberId,
                            name = name,
                            role = role,
                        }, finished))
                        member.check:SetChecked(member.checked)
                        if member.locked or finished or role ~= "followup" or (member.blocked and not on) then
                            member.check:Disable()
                        else
                            member.check:Enable()
                        end
                        member:SetAlpha(1)
                    end
                    addLine(chainMember, "member:" .. quest.rootId .. ":" .. memberId, chainIndent, ROW_CHAIN, fillMember)
                end
            end

            local function fillAction(action)
                local blocked = memberBlocked(quest, quest.openId, quest.openIndex or 1)
                local armed = ns.AcceptOnlyArmed and ns.AcceptOnlyArmed(anchorOf(quest)) or false
                action.rootId = quest.rootId
                action.openId = quest.openId
                action.ids = quest.ids
                action.logged = quest.logged and true or false
                action.locked = quest.logged and true or false
                action.finished = quest.finished and true or false
                action.blocked = blocked
                action.included = included
                action.hasChain = true
                action.openIndex = quest.openIndex
                action.total = quest.total
                local hasLater = (quest.openIndex or 1) < (quest.total or 1)
                action.toggleAll:SetShown(hasLater)
                if action.locked or action.finished then
                    action.toggleAll:Disable()
                    action.acceptOnly:Disable()
                else
                    action.toggleAll:Enable()
                    action.acceptOnly:Enable()
                end
                action.acceptOnlyLock = true
                action.acceptOnly:SetChecked(armed and true or false)
                action.acceptOnlyLock = false
            end
            addLine(chainActions, "action:" .. quest.rootId, chainIndent, ROW_ACTION, fillAction)
        end
    end

    for index, group in ipairs(groups or {}) do
        if index > 1 then y = y + ZONE_GAP end
        local opened = group.flat or searching or openZones[group.name] == true
        local visible, selected = groupStats(group)
        local current = type(place) == "table" and place.name == group.name
        local function fillHeader(header)
            header:SetHeight(ZONE_HEADER)
            header.key = group.name
            header.nested = false
            header.name:SetText(group.name)
            header.name:SetTextColor(1, 0.82, 0)
            header.meta:SetText(headerMeta(group.minLevel, group.maxLevel, selected, visible))
            if current then
                header.bar:SetColorTexture(1, 0.82, 0, 0.16)
            elseif group.rank and group.rank > 1 then
                header.bar:SetColorTexture(0.55, 0.7, 0.85, 0.10)
            else
                header.bar:SetColorTexture(1, 1, 1, 0.06)
            end
            paintExpand(header.expand, opened)
        end
        if not group.flat then
            addLine(zoneHeader, "zone:" .. group.name, 0, ZONE_HEADER, fillHeader)
        end
        local nested = group.groupOrder or {}
        if opened then
            for _, sub in ipairs(nested) do
                local subKey = group.name .. "\n" .. sub.name
                local subOpen = searching or openSubs[subKey] == true
                local subVisible, subSelected = listStats(sub.rows)
                local subCurrent = current and type(place.group) == "string" and place.group == sub.name
                local function fillSub(subHeader)
                    subHeader:SetHeight(SUB_HEADER)
                    subHeader.key = subKey
                    subHeader.nested = true
                    subHeader.name:SetText(sub.name)
                    subHeader.name:SetTextColor(0.85, 0.85, 0.85)
                    subHeader.meta:SetText(headerMeta(sub.minLevel, sub.maxLevel, subSelected, subVisible))
                    if subCurrent then
                        subHeader.bar:SetColorTexture(1, 0.82, 0, 0.10)
                    else
                        subHeader.bar:SetColorTexture(1, 1, 1, 0.03)
                    end
                    paintExpand(subHeader.expand, subOpen)
                end
                addLine(zoneHeader, "sub:" .. subKey, SUB_INDENT, SUB_HEADER, fillSub)
                if subOpen then
                    for _, quest in ipairs(sub.rows) do
                        drawQuest(quest, SUB_INDENT, sub.name)
                    end
                else
                    shown = shown + #sub.rows
                    local _, subPicked = listStats(sub.rows)
                    picked = picked + subPicked
                end
            end
            for _, quest in ipairs(group.rows or {}) do
                drawQuest(quest, 0, group.name)
            end
        else
            shown = shown + visible
            picked = picked + selected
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

    if indexing and not ns.catalogFailed then
        local progress = type(ns.catalogProgress) == "number" and math.floor(ns.catalogProgress * 100) or 0
        status:SetText("Reading quests… " .. progress .. "%")
    elseif ns.catalogReady then
        local text = string.format("%d quests  ·  %d in the guide", shown, picked)
        if ns.catalogThisZone and not ns.catalogBooks and type(place) == "table" and type(place.name) == "string" then
            text = place.name .. "  ·  " .. text
        end
        status:SetText(text)
    else
        status:SetText("")
    end
end

function ns.RenderCatalog()
    if not scroll:IsShown() then return end
    silent = true
    local db = ns.CharDB and ns.CharDB() or nil
    hideCheck:SetChecked(not db or db.hideCompleted ~= false)
    zoneCheck:SetChecked(ns.catalogThisZone and true or false)
    guideCheck:SetChecked(ns.catalogInGuide and true or false)
    paintSearchHint()
    paint()
    silent = false
end
ns.RenderCatalog = ns.Guarded(ns.RenderCatalog, function() silent = false end)

-- The Quests tab and the Library Books tab share this page. Each keeps its own
-- search and scroll position.
local otherPage = { text = "", scroll = 0 }

local function swapPage(books)
    if (ns.catalogBooks and true or false) == books then return end
    local leaving = { text = search:GetText() or "", scroll = scroll:GetVerticalScroll() or 0 }
    local entering = otherPage
    otherPage = leaving
    ns.catalogBooks = books
    query = ns.SearchText(entering.text)
    ns.catalogQuery = query
    search:SetText(entering.text)
    hideCheck:ClearAllPoints()
    if books then
        hideCheck:SetPoint("TOPLEFT", 24, -98)
    else
        hideCheck:SetPoint("LEFT", zoneLabel, "RIGHT", 16, 0)
    end
    -- The lines have to stand before the position can be restored.
    ns.RenderCatalog()
    scroll:SetVerticalScroll(math.min(entering.scroll, math.max(0, scroll.child:GetHeight() - (scroll:GetHeight() or 0))))
end

function ns.SetCatalogShown(shown, books)
    ns.catalogPageShown = shown and true or false
    search:SetShown(shown)
    zoneCheck:SetShown(shown and not books)
    zoneLabel:SetShown(shown and not books)
    hideCheck:SetShown(shown)
    hideLabel:SetShown(shown)
    guideCheck:SetShown(shown)
    guideLabel:SetShown(shown)
    hint:SetShown(shown)
    scroll:SetShown(shown)
    status:SetShown(shown)
    if shown then
        swapPage(books and true or false)
        paintSearchHint()
    else
        searchHint:Hide()
        empty:Hide()
    end
end

zoneCheck:SetScript("OnClick", function(self)
    if silent then return end
    ns.catalogThisZone = self:GetChecked() and true or false
    if ns.RenderCatalog then ns.RenderCatalog() end
end)
hideCheck:SetScript("OnClick", function(self)
    if silent then return end
    local db = ns.CharDB and ns.CharDB()
    if db then db.hideCompleted = self:GetChecked() and true or false end
    if ns.RenderCatalog then ns.RenderCatalog() end
end)
guideCheck:SetScript("OnClick", function(self)
    if silent then return end
    ns.catalogInGuide = self:GetChecked() and true or false
    if ns.RenderCatalog then ns.RenderCatalog() end
end)

zoneCheck:SetScript("OnEnter", function(self)
    local place = ns.CatalogPlayerPlace and ns.CatalogPlayerPlace() or nil
    local zoneName = type(place) == "table" and place.name or nil
    local lines = {
        { text = "Only quests that start in your current zone. Search still applies.", r = 1, g = 1, b = 1 },
    }
    if type(zoneName) == "string" and zoneName ~= "" then
        lines[#lines + 1] = { text = zoneName, r = 0.8, g = 0.8, b = 0.8 }
    end
    showTip(self, "This zone", lines)
end)
zoneCheck:SetScript("OnLeave", hideTip)
hideCheck:SetScript("OnEnter", function(self)
    showTip(self, "Hide completed", {
        { text = "Hides quests and chains that are already complete. Finished steps inside an open chain stay visible.", r = 1, g = 1, b = 1 },
    })
end)
hideCheck:SetScript("OnLeave", hideTip)
guideCheck:SetScript("OnEnter", function(self)
    showTip(self, "In guide", {
        { text = "Only quests that are currently in the guide.", r = 1, g = 1, b = 1 },
    })
end)
guideCheck:SetScript("OnLeave", hideTip)

ns.SetCatalogShown(false)
