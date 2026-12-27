local _, ns = ...

local parent = ns.quests
if not parent then return end

local ROW_QUEST = 32
local ROW_CHAIN = 24
local ZONE_GAP = 20
local ZONE_HEADER = 28
local SUB_HEADER = 22
local SUB_INDENT = 18

local silent = false
local query = ""
local openZones = {}
local openSubs = {}
local openChains = {}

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
search:SetScript("OnTextChanged", function(self)
    local nextQuery = ns.SearchText(self:GetText())
    if nextQuery == query then return end
    query = nextQuery
    ns.catalogQuery = query
    if ns.RenderCatalog then ns.RenderCatalog() end
end)
local searchHint = search:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
searchHint:SetPoint("LEFT", 6, 0)
searchHint:SetText("At least 3 characters")
search:SetScript("OnEditFocusGained", function() searchHint:Hide() end)
search:SetScript("OnEditFocusLost", function()
    searchHint:SetShown(search:GetText() == "")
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

local scroll = CreateFrame("ScrollFrame", "ClearTheLogCatalogScroll", parent, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 16, -128)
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

local function missingLines(questId, ids)
    local lines = {}
    if type(ns.OutsideMissing) ~= "function" then return lines end
    local live = ns.liveQuestIds
    local missing = ns.OutsideMissing(questId, ids, live)
    for index, id in ipairs(missing) do
        if index > 4 then break end
        local name = type(ns.QuestName) == "function" and ns.QuestName(id) or nil
        lines[#lines + 1] = {
            text = "Needs " .. (name or ("quest " .. id)) .. " first.",
            r = 1, g = 0.35, b = 0.35,
        }
    end
    return lines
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

local headers, rows, chainRows = {}, {}, {}

local function zoneHeader()
    local row = CreateFrame("Button", nil, child)
    row:SetHeight(ZONE_HEADER)
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("LEFT", 2, 0)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.name:SetPoint("LEFT", row.expand, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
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
    row.shade:SetColorTexture(1, 0.82, 0, 0.06)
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
            for _, line in ipairs(missingLines(row.memberId, row.ids)) do lines[#lines + 1] = line end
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
    row:SetScript("OnEnter", function() row.check:GetScript("OnEnter")(row.check) end)
    row:SetScript("OnLeave", hideTip)
    return row
end

local function questRow()
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(ROW_QUEST)
    row:EnableMouse(true)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 1, 1, 0.04)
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
    row.chainLabel:SetWidth(48)
    row.chainLabel:SetJustifyH("RIGHT")
    row.toggleAll = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.toggleAll:SetSize(100, 20)
    row.toggleAll:SetText("Toggle all")
    local toggleLabel = row.toggleAll:GetFontString()
    if toggleLabel then toggleLabel:SetFontObject("GameFontHighlightSmall") end
    row.acceptOnly = CreateFrame("CheckButton", nil, row)
    row.acceptOnly:SetSize(18, 18)
    styleCheck(row.acceptOnly)
    if row.acceptOnly.SetMotionScriptsWhileDisabled then row.acceptOnly:SetMotionScriptsWhileDisabled(true) end
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    clip(row.name)
    row.check:SetScript("OnClick", function(self)
        if silent or not row.rootId then return end
        if row.locked or row.finished or (row.blocked and not row.included) then
            self:SetChecked(row.included and true or false)
            return
        end
        if ns.SetPicked then ns.SetPicked(row.rootId, self:GetChecked() and true or false) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.check:SetScript("OnEnter", function(self)
        local lines = {}
        if row.locked then
            lines[#lines + 1] = { text = "This quest is already in your log. Change it on the Log tab.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.finished then
            lines[#lines + 1] = { text = "Already complete.", r = 0.7, g = 0.7, b = 0.7 }
        elseif row.blocked and not row.included then
            for _, line in ipairs(missingLines(row.openId, row.ids)) do lines[#lines + 1] = line end
        else
            lines[#lines + 1] = { text = "Check to add this quest to the guide. The chain can be shortened below.", r = 0.8, g = 0.8, b = 0.8 }
        end
        showQuestHover(self, row.openId, row.tipName, lines, row.chainText)
    end)
    row.check:SetScript("OnLeave", hideTip)
    row:SetScript("OnEnter", function() row.check:GetScript("OnEnter")(row.check) end)
    row:SetScript("OnLeave", hideTip)
    row.expand:SetScript("OnClick", function()
        if silent or not row.rootId or not row.hasChain then return end
        if query:match("%S") then return end
        openChains[row.rootId] = not openChains[row.rootId]
        if ns.RenderCatalog then ns.RenderCatalog() end
    end)
    row.expand:SetScript("OnEnter", function(self)
        showTip(self, openChains[row.rootId] and "Hide chain" or "Show chain", {
            { text = "Opens every quest in this chain.", r = 1, g = 1, b = 1 },
        })
    end)
    row.expand:SetScript("OnLeave", hideTip)
    row.toggleAll:SetScript("OnClick", function()
        if silent or not row.rootId or row.locked or row.finished then return end
        if ns.CatalogToggleAll then ns.CatalogToggleAll(row.rootId) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.toggleAll:SetScript("OnEnter", function(self)
        local lines = {}
        local hasLater = row.hasChain and (row.openIndex or 1) < (row.total or 1)
        if row.locked then
            lines[1] = { text = "This quest is already in your log. Change it on the Log tab.", r = 0.8, g = 0.8, b = 0.8 }
        elseif not hasLater then
            lines[1] = { text = "This quest has no later quests.", r = 1, g = 1, b = 1 }
        else
            local anchor = anchorOf(row)
            local allOn = ns.AllFollowupsIncluded and ns.AllFollowupsIncluded(anchor)
            lines[1] = {
                text = allOn and "Turns off every later quest in this chain." or "Turns on every later quest in this chain.",
                r = 1, g = 1, b = 1,
            }
            lines[2] = { text = "The first quest in the chain stays as it is.", r = 0.8, g = 0.8, b = 0.8 }
        end
        showTip(self, "Toggle all", lines)
    end)
    row.toggleAll:SetScript("OnLeave", hideTip)
    row.acceptOnly:SetScript("OnClick", function(self)
        if silent or row.acceptOnlyLock or not row.rootId or row.locked or row.finished then return end
        if row.blocked and not row.included then
            self:SetChecked(false)
            return
        end
        if ns.CatalogSetAcceptOnly then
            ns.CatalogSetAcceptOnly(row.rootId, self:GetChecked() and true or false)
        end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.acceptOnly:SetScript("OnEnter", function(self)
        showTip(self, "Accept only", {
            { text = "The last quest included is accepted, and its objectives are left out.", r = 1, g = 1, b = 1 },
            { text = "Quests before that one are still completed. Including a later quest moves this there.", r = 0.8, g = 0.8, b = 0.8 },
            { text = "If that quest is not in your log yet, the guide still walks you to its giver.", r = 0.8, g = 0.8, b = 0.8 },
        })
    end)
    row.acceptOnly:SetScript("OnLeave", hideTip)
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

local function paint()
    local groups = ns.CatalogRows and ns.CatalogRows() or nil
    local indexing = not ns.catalogReady
    local y, usedHeaders, usedRows, usedChain = 0, 0, 0, 0
    local shown = 0
    if indexing or type(groups) ~= "table" or #groups == 0 then
        local text
        if ns.catalogFailed then
            text = "QuestieDB is not loaded."
        elseif indexing then
            local progress = type(ns.catalogProgress) == "number" and math.floor(ns.catalogProgress * 100) or 0
            text = "Reading quests… " .. progress .. "%"
        elseif query:match("%S") then
            text = "No quests match."
        elseif ns.catalogThisZone then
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

    local function takeHeader()
        usedHeaders = usedHeaders + 1
        local header = headers[usedHeaders]
        if not header then
            header = zoneHeader()
            headers[usedHeaders] = header
        end
        return header
    end

    local function drawQuest(quest, indent, zoneLabel)
        shown = shown + 1
        usedRows = usedRows + 1
        local row = rows[usedRows]
        if not row then
            row = questRow()
            rows[usedRows] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", child, "TOPLEFT", indent, -y)
        row:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
        row:Show()
        local hasChain = (quest.total or 1) > 1
        local chainOpen = hasChain and (searching or openChains[quest.rootId] == true)
        local included = headerIncluded(quest)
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
        row.chainText = hasChain and string.format("Chain %d/%d", quest.openIndex or 1, quest.total or 1) or nil
        if quest.branched and row.chainText then row.chainText = row.chainText .. " · Branch" end
        row.shade:SetShown(usedRows % 2 == 0)
        row.mark:SetShown(included and not row.finished)
        row:SetAlpha((row.locked or row.finished or row.blocked) and 0.55 or 1)

        row.expand:SetShown(hasChain)
        paintExpand(row.expand, chainOpen)
        row.chainLabel:ClearAllPoints()
        row.toggleAll:ClearAllPoints()
        row.acceptOnly:ClearAllPoints()
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
        row.toggleAll:Show()
        row.acceptOnly:Show()
        if hasChain then
            row.chainLabel:SetText(string.format("%d/%d", quest.openIndex or 1, quest.total or 1))
            row.chainLabel:Show()
            row.chainLabel:SetTextColor(included and 1 or 0.45, included and 0.82 or 0.45, included and 0 or 0.45)
            row.toggleAll:SetPoint("RIGHT", row.chainLabel, "LEFT", -4, 0)
            row.chainLabel:SetPoint("RIGHT", row.expand, "LEFT", -2, 0)
        else
            row.chainLabel:Hide()
            row.toggleAll:SetPoint("RIGHT", row, "RIGHT", -6, 0)
        end
        row.acceptOnly:SetPoint("RIGHT", row.toggleAll, "LEFT", -2, 0)
        row.name:SetPoint("RIGHT", row.acceptOnly, "LEFT", -4, 0)
        local prefix = type(ns.QuestLevelPrefix) == "function" and ns.QuestLevelPrefix(quest.level, quest.openId) or ""
        local doneMark = quest.finished and "  |cff40ff40- done -|r" or ""
        row.name:SetText(prefix .. "|cffffffff" .. (quest.name or "Quest") .. "|r" .. doneMark)
        row.check:SetChecked(included and true or false)
        if row.locked or row.finished or (blocked and not included) then
            row.check:Disable()
            row.toggleAll:Disable()
            row.acceptOnly:Disable()
        else
            row.check:Enable()
            row.toggleAll:Enable()
            row.acceptOnly:Enable()
        end
        local armed = ns.AcceptOnlyArmed and ns.AcceptOnlyArmed(anchorOf(quest)) or false
        row.acceptOnlyLock = true
        row.acceptOnly:SetChecked(armed and true or false)
        row.acceptOnlyLock = false
        y = y + ROW_QUEST

        if chainOpen then
            for memberIndex, memberId in ipairs(quest.ids or {}) do
                if not (ns.QuestHidden and ns.QuestHidden(memberId)) then
                    local record = ns.catalogById and ns.catalogById[memberId]
                    local name = record and record.name or (ns.QuestName and ns.QuestName(memberId)) or ("Quest " .. memberId)
                    local level = record and record.level or nil
                    local role = memberIndex < (quest.openIndex or 1) and "past"
                        or (memberIndex == (quest.openIndex or 1) and "current" or "followup")
                    local finished = role == "past" or (ns.IsQuestDone and ns.IsQuestDone(memberId))
                    local on = memberIncluded(quest, memberId, memberIndex)
                    local memberIsBlocked = memberBlocked(quest, memberId, memberIndex)
                    usedChain = usedChain + 1
                    local member = chainRows[usedChain]
                    if not member then
                        member = chainMember()
                        chainRows[usedChain] = member
                    end
                    member:ClearAllPoints()
                    member:SetPoint("TOPLEFT", child, "TOPLEFT", indent, -y)
                    member:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
                    member:Show()
                    member.rootId = quest.rootId
                    member.memberId = memberId
                    member.ids = quest.ids
                    member.role = role
                    member.done = finished and true or false
                    member.locked = quest.logged and true or false
                    member.blocked = memberIsBlocked and not finished
                    member.included = on and true or false
                    member.checked = (finished or on) and true or false
                    member.mark:SetShown(on and not finished)
                    member.tipName = name
                    member.zoneText = memberZone(memberId, zoneLabel)
                    member.zone:SetText(member.zoneText or "")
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
                    member:SetAlpha((member.locked or member.blocked) and 0.55 or 1)
                    y = y + ROW_CHAIN
                end
            end
        end
    end

    for index, group in ipairs(groups or {}) do
        if index > 1 then y = y + ZONE_GAP end
        local header = takeHeader()
        local opened = searching or openZones[group.name] == true
        header:ClearAllPoints()
        header:SetHeight(ZONE_HEADER)
        header:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        header:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
        header.key = group.name
        header.nested = false
        header.name:SetText(group.name)
        header.name:SetTextColor(1, 0.82, 0)
        paintExpand(header.expand, opened)
        header:Show()
        y = y + ZONE_HEADER
        local nested = group.groupOrder or {}
        if opened then
            for _, sub in ipairs(nested) do
                local subHeader = takeHeader()
                local subKey = group.name .. "\n" .. sub.name
                local subOpen = searching or openSubs[subKey] == true
                subHeader:ClearAllPoints()
                subHeader:SetHeight(SUB_HEADER)
                subHeader:SetPoint("TOPLEFT", child, "TOPLEFT", SUB_INDENT, -y)
                subHeader:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
                subHeader.key = subKey
                subHeader.nested = true
                subHeader.name:SetText(sub.name)
                subHeader.name:SetTextColor(0.85, 0.85, 0.85)
                paintExpand(subHeader.expand, subOpen)
                subHeader:Show()
                y = y + SUB_HEADER
                if subOpen then
                    for _, quest in ipairs(sub.rows) do
                        drawQuest(quest, SUB_INDENT, sub.name)
                    end
                else
                    shown = shown + #sub.rows
                end
            end
            for _, quest in ipairs(group.rows or {}) do
                drawQuest(quest, 0, group.name)
            end
        else
            local count = #(group.rows or {})
            for _, sub in ipairs(nested) do count = count + #sub.rows end
            shown = shown + count
        end
    end

    for index = usedHeaders + 1, #headers do headers[index]:Hide() end
    for index = usedRows + 1, #rows do rows[index]:Hide() end
    for index = usedChain + 1, #chainRows do chainRows[index]:Hide() end
    fit(scroll, math.max(y, 1))

    if indexing and not ns.catalogFailed then
        local progress = type(ns.catalogProgress) == "number" and math.floor(ns.catalogProgress * 100) or 0
        status:SetText("Reading quests… " .. progress .. "%")
    elseif ns.catalogReady then
        status:SetText(string.format("%d quests", shown))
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
    searchHint:SetShown(search:GetText() == "" and not search:HasFocus())
    paint()
    silent = false
end

function ns.SetCatalogShown(shown)
    ns.catalogPageShown = shown and true or false
    search:SetShown(shown)
    searchHint:SetShown(shown and search:GetText() == "")
    zoneCheck:SetShown(shown)
    zoneLabel:SetShown(shown)
    hideCheck:SetShown(shown)
    hideLabel:SetShown(shown)
    scroll:SetShown(shown)
    status:SetShown(shown)
    if not shown then empty:Hide() end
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

zoneCheck:SetScript("OnEnter", function(self)
    showTip(self, "This zone", {
        { text = "Only quests that start in your current zone. Search still applies.", r = 1, g = 1, b = 1 },
    })
end)
zoneCheck:SetScript("OnLeave", hideTip)
hideCheck:SetScript("OnEnter", function(self)
    showTip(self, "Hide completed", {
        { text = "Hides quests and chains that are already complete. Finished steps inside an open chain stay visible.", r = 1, g = 1, b = 1 },
    })
end)
hideCheck:SetScript("OnLeave", hideTip)

ns.SetCatalogShown(false)
