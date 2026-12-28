local _, ns = ...

local ROW_QUEST = 32
local ZONE_GAP = 20
local ZONE_HEADER = 28
local ROW_STEP = 44
local BACKDROP = {
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false,
    edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local silent = false

local DUNGEON_R, DUNGEON_G, DUNGEON_B = 0.36, 0.87, 0.94
local GROUP_R, GROUP_G, GROUP_B = 1, 0.8, 0

local function hexColor(r, g, b)
    return string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

local DUNGEON_CODE = hexColor(DUNGEON_R, DUNGEON_G, DUNGEON_B)
local GROUP_CODE = hexColor(GROUP_R, GROUP_G, GROUP_B)
local CHAIN_CURRENT = hexColor(0.75, 0.48, 0.95)
local CHAIN_DONE = hexColor(0.30, 0.55, 0.32)
local CHAIN_NEXT = hexColor(0.70, 0.70, 0.70)
local CHAIN_ACCEPT = hexColor(1, 0.10, 0.10)
ns.ChainCurrentColor = CHAIN_CURRENT
ns.ChainDoneColor = CHAIN_DONE
ns.ChainNextColor = CHAIN_NEXT
ns.ChainAcceptColor = CHAIN_ACCEPT

local function levelPrefix(level, questId)
    if type(level) ~= "number" or level <= 0 or type(ns.LevelTone) ~= "function" then return "" end
    local r, g, b = ns.LevelTone(level)
    if not r then return "" end
    local color = hexColor(r, g, b)
    local badge = ""
    if type(questId) == "number" then
        if ns.IsDungeonQuest and ns.IsDungeonQuest(questId) then
            badge = DUNGEON_CODE .. "D|r" .. color
        elseif ns.IsGroupQuest and ns.IsGroupQuest(questId) then
            badge = GROUP_CODE .. "+|r" .. color
        end
    end
    return color .. "[" .. level .. badge .. "]|r "
end

ns.QuestLevelPrefix = levelPrefix

local function addQuestKind(questId)
    if ns.IsDungeonQuest and ns.IsDungeonQuest(questId) then
        GameTooltip:AddLine("Dungeon Quest", DUNGEON_R, DUNGEON_G, DUNGEON_B)
    elseif ns.IsGroupQuest and ns.IsGroupQuest(questId) then
        GameTooltip:AddLine("Group Quest", GROUP_R, GROUP_G, GROUP_B)
    end
end

local function bindTip(widget, title, body)
    widget:SetScript("OnEnter", function()
        GameTooltip:SetOwner(widget, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if body and body ~= "" then GameTooltip:AddLine(body, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function chrome(name, width, height, posKey, defaultX, defaultY, rightInset, limits)
    limits = limits or {}
    local minW, minH = limits.minW or 360, limits.minH or 240
    local maxW, maxH = limits.maxW or 1200, limits.maxH or 1000
    local sizeKey = limits.sizeKey or (posKey .. "Size")

    local frame = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
    frame:SetSize(width, height)
    frame:SetPoint("CENTER", defaultX or 0, defaultY or 0)
    frame:SetFrameStrata("DIALOG")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    frame:EnableMouse(true)
    frame:SetBackdrop(BACKDROP)
    frame:SetBackdropColor(0, 0, 0, 0)
    frame:SetBackdropBorderColor(1, 1, 1, 1)
    local plate = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    plate:SetPoint("TOPLEFT", 4, -4)
    plate:SetPoint("BOTTOMRIGHT", -4, 4)
    plate:SetColorTexture(0.06, 0.07, 0.09, 0.95)
    frame.plate = plate
    frame:Hide()
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    else
        if frame.SetMinResize then frame:SetMinResize(minW, minH) end
        if frame.SetMaxResize then frame:SetMaxResize(maxW, maxH) end
    end
    -- UISpecialFrames consumes the first Esc, so the game menu never opens.
    -- The guide stays up. Options and the quest list still close on Esc.
    if limits.escape ~= false then
        tinsert(UISpecialFrames, name)
    end

    local titleBar = CreateFrame("Frame", nil, frame)
    titleBar:SetPoint("TOPLEFT", 12, -8)
    titleBar:SetPoint("TOPRIGHT", -(rightInset or 40), -8)
    titleBar:SetHeight(32)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() frame:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        if not ns.ready then return end
        local point, _, relative, x, y = frame:GetPoint(1)
        ns.CharDB()[posKey] = { point, relative, x, y }
    end)
    frame.titleBar = titleBar

    local title = titleBar:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("LEFT", 12, 0)
    frame.title = title

    local subtitle = titleBar:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    subtitle:SetPoint("LEFT", title, "RIGHT", 10, -1)
    subtitle:SetJustifyH("LEFT")
    frame.subtitle = subtitle

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)

    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -4, 4)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then frame:StartSizing("BOTTOMRIGHT") end
    end)
    grip:SetScript("OnMouseUp", function(_, button)
        if button ~= "LeftButton" then return end
        frame:StopMovingOrSizing()
        if not ns.ready then return end
        ns.CharDB()[sizeKey] = { frame:GetWidth(), frame:GetHeight() }
    end)

    local placed = false
    frame:SetScript("OnShow", function(self)
        if not placed and ns.ready then
            local db = ns.CharDB()
            local pos = db[posKey]
            if type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string" then
                self:ClearAllPoints()
                self:SetPoint(pos[1], UIParent, pos[2], pos[3] or 0, pos[4] or 0)
            end
            local size = db[sizeKey]
            if type(size) == "table" and type(size[1]) == "number" and type(size[2]) == "number" then
                self:SetSize(
                    math.max(minW, math.min(maxW, size[1])),
                    math.max(minH, math.min(maxH, size[2]))
                )
            end
            placed = true
        end
        if self.onPresent then self.onPresent() end
    end)
    return frame
end

local function section(parent, text, y)
    local label = parent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetPoint("TOPLEFT", 24, y)
    label:SetText(text)
    return label
end

local function styleCheck(box)
    box:SetNormalTexture("Interface\\Buttons\\UI-CheckBox-Up")
    box:SetPushedTexture("Interface\\Buttons\\UI-CheckBox-Down")
    box:SetHighlightTexture("Interface\\Buttons\\UI-CheckBox-Highlight")
    box:SetCheckedTexture("Interface\\Buttons\\UI-CheckBox-Check")
end

ns.StyleCheck = styleCheck

local fit

local function scroller(parent, name, x, yTop, right, yBottom)
    local scroll = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", x, yTop)
    scroll:SetPoint("BOTTOMRIGHT", right, yBottom)
    local child = CreateFrame("Frame", nil, scroll)
    child:SetSize(1, 1)
    scroll:SetScrollChild(child)
    scroll.child = child
    scroll:SetScript("OnSizeChanged", function(self)
        if self.contentHeight then fit(self, self.contentHeight) end
    end)
    return scroll
end

function fit(scroll, height)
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

local function clip(line)
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    if line.SetMaxLines then line:SetMaxLines(1) end
end

local options = chrome("ClearTheLogOptions", 480, 460, "posOptions", -260, 40, nil, {
    minW = 440, minH = 420, sizeKey = "sizeOptions",
})
options.title:SetText(ns.TITLE)
local addonVersion = ""
do
    local read = C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata
    local value = type(read) == "function" and read("ClearTheLog", "Version") or nil
    if type(value) == "string" then addonVersion = value end
end
options.subtitle:SetText(addonVersion ~= "" and ("Version " .. addonVersion) or "")
ns.options = options

section(options, "Navigation", -46)

local routerHint = options:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
routerHint:SetPoint("TOPLEFT", 28, -70)
routerHint:SetPoint("RIGHT", options, "RIGHT", -28, 0)
routerHint:SetJustifyH("LEFT")
routerHint:SetWordWrap(true)
routerHint:SetText("Shortest Path Forever leads the next 5 steps. The button in the guide turns it on and off.")

local routerStatus = options:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
routerStatus:SetPoint("TOPLEFT", 28, -108)
routerStatus:SetPoint("RIGHT", options, "RIGHT", -28, 0)
routerStatus:SetJustifyH("LEFT")

local optionBoxes = {}

local function addToggle(text, y, field, tipTitle, tipBody)
    local box = CreateFrame("CheckButton", nil, options)
    box:SetSize(24, 24)
    box:SetPoint("TOPLEFT", 24, y)
    styleCheck(box)
    local label = options:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", box, "RIGHT", 4, 0)
    label:SetText(text)
    local hit = CreateFrame("Button", nil, options)
    hit:SetPoint("TOPLEFT", box, "TOPRIGHT", 0, 0)
    hit:SetSize(400, 24)
    local function commit(on)
        if silent or not ns.ready then return end
        ns.CharDB()[field] = on and true or false
    end
    box:SetScript("OnClick", function(self)
        commit(self:GetChecked())
    end)
    hit:SetScript("OnClick", function()
        if silent then return end
        box:SetChecked(not box:GetChecked())
        commit(box:GetChecked())
    end)
    bindTip(box, tipTitle, tipBody)
    bindTip(hit, tipTitle, tipBody)
    optionBoxes[field] = box
    return box
end

section(options, "New quests", -136)

addToggle("Add new quests to the guide", -160, "autoTrack", "Add automatically", "A quest you accept is added to the guide. A follow-up that is already a step stays where it is.")

section(options, "Quest dialogs", -200)

addToggle("Turn in completed quests", -224, "autoTurnIn", "Turn in automatically", "Turns in every completed quest when you talk to someone. A reward choice waits for you. An item quest in the guide is confirmed too.")
addToggle("Accept planned quests", -250, "autoAcceptQuest", "Accept automatically", "Accepts a quest only when it is already a step in the guide.")

section(options, "Objectives", -286)

options.capUi = {}
options.capUi.label = options:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
options.capUi.label:SetPoint("TOPLEFT", 28, -310)
options.capUi.label:SetText("Level cap")
options.capUi.value = options:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
options.capUi.value:SetPoint("LEFT", options.capUi.label, "RIGHT", 8, 0)
options.capUi.slider = CreateFrame("Slider", "ClearTheLogLevelCap", options, "OptionsSliderTemplate")
options.capUi.slider:SetPoint("TOPLEFT", 28, -338)
options.capUi.slider:SetWidth(280)
options.capUi.slider:SetMinMaxValues(-2, 5)
options.capUi.slider:SetValueStep(1)
if options.capUi.slider.SetObeyStepOnDrag then options.capUi.slider:SetObeyStepOnDrag(true) end
if _G.ClearTheLogLevelCapLow then _G.ClearTheLogLevelCapLow:SetText("-2") end
if _G.ClearTheLogLevelCapHigh then _G.ClearTheLogLevelCapHigh:SetText("+5") end
if _G.ClearTheLogLevelCapText then _G.ClearTheLogLevelCapText:SetText("") end
bindTip(options.capUi.slider, "Level cap", "Objectives harder than this stay behind the route. You can still accept the quest. Refresh the guide to apply a new value.")
options.capUi.hint = options:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
options.capUi.hint:SetPoint("TOPLEFT", 28, -372)
options.capUi.hint:SetPoint("RIGHT", options, "RIGHT", -28, 0)
options.capUi.hint:SetJustifyH("LEFT")
options.capUi.hint:SetWordWrap(true)
function options.capUi.paint()
    local db = ns.ready and ns.CharDB() or {}
    local current = type(db.levelCap) == "number" and db.levelCap or 1
    options.capUi.value:SetText(current > 0 and ("+" .. current) or tostring(current))
    if type(ns.guideLevelCap) == "number" and ns.guideLevelCap ~= current then
        options.capUi.hint:SetText("Refresh the guide to apply this cap.")
        options.capUi.hint:SetTextColor(1, 0.82, 0.45)
    else
        options.capUi.hint:SetText("Objectives above this gap wait. Accepting stays available.")
        options.capUi.hint:SetTextColor(0.65, 0.65, 0.65)
    end
end
options.capUi.slider:SetScript("OnValueChanged", function(_, value)
    if silent or not ns.ready then return end
    value = math.floor((tonumber(value) or 1) + 0.5)
    if value < -2 then value = -2 end
    if value > 5 then value = 5 end
    ns.CharDB().levelCap = value
    options.capUi.paint()
end)

local guideButton = CreateFrame("Button", nil, options, "UIPanelButtonTemplate")
guideButton:SetSize(170, 24)
guideButton:SetPoint("BOTTOMLEFT", 24, 18)
guideButton:SetText("Show guide")
bindTip(guideButton, "Guide", "Opens or closes the route window. Same command: /ctl.")

local function paintGuideButton()
    local shown = ns.guide and ns.guide:IsShown()
    guideButton:SetText(shown and "Hide guide" or "Show guide")
end

guideButton:SetScript("OnClick", function()
    if ns.ToggleGuide then ns.ToggleGuide() end
    paintGuideButton()
end)

function ns.PaintOptions()
    if not options then return end
    silent = true
    local db = ns.ready and ns.CharDB() or {}
    for field, box in pairs(optionBoxes) do
        box:SetChecked(db[field] and true or false)
    end
    if options.capUi and options.capUi.slider then
        options.capUi.slider:SetValue(type(db.levelCap) == "number" and db.levelCap or 1)
        options.capUi.paint()
    end
    local missing
    if ns.SpfReady and not ns.SpfReady() then
        missing = "Shortest Path Forever is not loaded."
    end
    routerStatus:SetText(missing or "")
    if missing then
        routerStatus:SetTextColor(1, 0.35, 0.35)
    end
    paintGuideButton()
    if ns.PaintNavigation then ns.PaintNavigation() end
    silent = false
end

options.onPresent = function()
    ns.PaintOptions()
end

local guide = chrome("ClearTheLogGuide", 440, 580, "pos", 180, 0, 270, {
    minW = 380, minH = 320, sizeKey = "sizeGuide", escape = false,
})
guide.title:SetText("Guide")
guide.subtitle:SetText("/ctl")
ns.guide = guide

local function redIconButton(parent, texture, fallback)
    local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    button:SetSize(22, 22)
    button:SetText("")
    local icon = button:CreateTexture(nil, "OVERLAY")
    icon:SetPoint("TOPLEFT", 3, -3)
    icon:SetPoint("BOTTOMRIGHT", -3, 3)
    local drawn = icon:SetTexture(texture)
    if drawn == false and fallback then
        icon:SetTexture(fallback)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    end
    button.icon = icon
    return button
end

local questsButton = CreateFrame("Button", nil, guide, "UIPanelButtonTemplate")
questsButton:SetSize(110, 22)
questsButton:SetPoint("TOPRIGHT", -36, -12)
questsButton:SetText("Plan Route")

local optionsButton = redIconButton(guide, "Interface\\Buttons\\UI-OptionsButton", "Interface\\Icons\\INV_Misc_Gear_01")
optionsButton:SetPoint("RIGHT", questsButton, "LEFT", -6, 0)
optionsButton:SetScript("OnClick", function()
    if ns.ToggleOptions then ns.ToggleOptions() end
end)
bindTip(optionsButton, "Options", "Opens the options. Same command: /ctl options.")

local refreshButton = redIconButton(guide, "Interface\\Buttons\\UI-RefreshButton")
refreshButton:SetPoint("RIGHT", optionsButton, "LEFT", -6, 0)
if refreshButton.SetMotionScriptsWhileDisabled then refreshButton:SetMotionScriptsWhileDisabled(true) end
refreshButton:SetScript("OnClick", function()
    if ns.tourPending then return end
    if ns.RefreshPlan then ns.RefreshPlan() end
end)
refreshButton:SetScript("OnEnter", function()
    GameTooltip:SetOwner(refreshButton, "ANCHOR_RIGHT")
    if ns.tourPending then
        GameTooltip:SetText("Calculating the route", 1, 0.82, 0)
        GameTooltip:AddLine("Refresh is available when the route is ready.", 1, 1, 1, true)
    else
        GameTooltip:SetText("Recalculate plan", 1, 0.82, 0)
        GameTooltip:AddLine("Rebuilds the steps from your current location. Waypoints update while navigation is on.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end)
refreshButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

local navButton = redIconButton(guide, "Interface\\Minimap\\Tracking\\Target", "Interface\\Icons\\Ability_Hunter_SniperShot")
navButton:SetPoint("RIGHT", refreshButton, "LEFT", -6, 0)
if navButton.SetMotionScriptsWhileDisabled then navButton:SetMotionScriptsWhileDisabled(true) end
navButton:SetScript("OnClick", function()
    if not ns.ToggleNavigation or not ns.ToggleNavigation() then return end
    if ns.PaintNavigation then ns.PaintNavigation() end
end)
navButton:SetScript("OnEnter", function()
    local db = ns.ready and ns.CharDB() or {}
    GameTooltip:SetOwner(navButton, "ANCHOR_RIGHT")
    if db.navigating then
        GameTooltip:SetText("Navigation on", 1, 0.82, 0)
        GameTooltip:AddLine("Turns Shortest Path Forever off.", 1, 1, 1, true)
    else
        GameTooltip:SetText("Navigation off", 1, 0.82, 0)
        GameTooltip:AddLine("Turns Shortest Path Forever on and sends the next 5 steps.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end)
navButton:SetScript("OnLeave", function() GameTooltip:Hide() end)

function ns.PaintNavigation()
    local db = ns.ready and ns.CharDB() or {}
    local icon = navButton.icon
    navButton:Enable()
    if icon.SetDesaturated then icon:SetDesaturated(false) end
    if db.navigating then
        icon:SetVertexColor(1, 0.84, 0.25)
    else
        icon:SetVertexColor(0.75, 0.75, 0.75)
    end
end

guide.subtitle:SetPoint("RIGHT", navButton, "LEFT", -8, 0)

local stepScroll = scroller(guide, "ClearTheLogStepScroll", 16, -48, -34, 108)
local stepRows = {}
local currentCard
local asideHost
local asideHeight = 0
local listAnchorTop
local footerInset = 108

local calcBar = CreateFrame("Frame", nil, guide)
calcBar:SetHeight(22)
calcBar:SetPoint("TOPLEFT", 16, -46)
calcBar:SetPoint("TOPRIGHT", -34, -46)
calcBar:Hide()
local calcBack = calcBar:CreateTexture(nil, "BACKGROUND")
calcBack:SetAllPoints()
calcBack:SetColorTexture(0.1, 0.11, 0.14, 0.95)
local calcSpin = calcBar:CreateTexture(nil, "ARTWORK")
calcSpin:SetSize(16, 16)
calcSpin:SetPoint("LEFT", 4, 0)
calcSpin:SetTexture("Interface\\Common\\StreamCircle")
if not calcSpin:GetTexture() then
    calcSpin:SetTexture("Interface\\Buttons\\UI-RefreshButton")
end
calcSpin:SetVertexColor(1, 0.82, 0)
local calcLabel = calcBar:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
calcLabel:SetPoint("LEFT", calcSpin, "RIGHT", 6, 0)
calcLabel:SetPoint("RIGHT", calcBar, "RIGHT", -6, 0)
calcLabel:SetJustifyH("LEFT")
calcLabel:SetText("Calculating the route…")
local calcAngle = 0
calcBar:SetScript("OnUpdate", function(_, elapsed)
    if calcSpin.SetRotation then
        calcAngle = (calcAngle + (elapsed or 0) * 4) % (math.pi * 2)
        calcSpin:SetRotation(calcAngle)
    end
    local done = type(ns.tourProgress) == "number" and ns.tourProgress or 0
    local text = string.format("Calculating the route… %d%%", math.floor(done * 100))
    if calcLabel:GetText() ~= text then calcLabel:SetText(text) end
end)

local function placeStepList(busy)
    local cardH = 0
    if currentCard and currentCard:IsShown() then cardH = currentCard:GetHeight() or 0 end
    local cardY = busy and -74 or -48
    if currentCard then
        currentCard:ClearAllPoints()
        currentCard:SetPoint("TOPLEFT", guide, "TOPLEFT", 16, cardY)
        currentCard:SetPoint("TOPRIGHT", guide, "TOPRIGHT", -34, cardY)
    end
    local asideY = cardY
    if cardH > 0 then asideY = asideY - cardH - 6 end
    if asideHost then
        asideHost:ClearAllPoints()
        asideHost:SetPoint("TOPLEFT", guide, "TOPLEFT", 16, asideY)
        asideHost:SetPoint("TOPRIGHT", guide, "TOPRIGHT", -34, asideY)
    end
    local top = asideY
    if asideHeight > 0 then top = top - asideHeight - 6 end
    if top == listAnchorTop and footerInset == stepScroll.listFooter then return end
    listAnchorTop = top
    stepScroll.listFooter = footerInset
    stepScroll:ClearAllPoints()
    stepScroll:SetPoint("TOPLEFT", 16, top)
    stepScroll:SetPoint("BOTTOMRIGHT", -34, footerInset)
end

local function paintCalculating()
    local busy = ns.tourPending and true or false
    if busy then calcBar:Show() else calcBar:Hide() end
    placeStepList(busy)
    local icon = refreshButton.icon
    if busy then
        refreshButton:Disable()
        if icon and icon.SetDesaturated then icon:SetDesaturated(true) end
        if icon then icon:SetVertexColor(0.55, 0.55, 0.55) end
    else
        refreshButton:Enable()
        if icon and icon.SetDesaturated then icon:SetDesaturated(false) end
        if icon then icon:SetVertexColor(1, 1, 1) end
    end
end

local summary = guide:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
summary:SetPoint("BOTTOMLEFT", 24, 46)
summary:SetPoint("RIGHT", guide, "RIGHT", -28, 0)
summary:SetJustifyH("LEFT")
summary:SetJustifyV("BOTTOM")
summary:SetWordWrap(true)
if summary.SetMaxLines then summary:SetMaxLines(3) end

local timeLine = guide:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
timeLine:SetPoint("BOTTOMLEFT", 24, 28)
timeLine:SetPoint("RIGHT", guide, "RIGHT", -28, 0)
timeLine:SetJustifyH("LEFT")
timeLine:SetTextColor(1, 0.82, 0.45)
clip(timeLine)

local warning = guide:CreateFontString(nil, "ARTWORK", "GameFontRedSmall")
warning:SetPoint("BOTTOMLEFT", 24, 12)
warning:SetPoint("RIGHT", guide, "RIGHT", -28, 0)
warning:SetJustifyH("LEFT")
clip(warning)

local function layoutFooter()
    local y = 10
    local function place(widget, fallback)
        local text = widget:GetText()
        if type(text) ~= "string" or text == "" then
            widget:Hide()
            return
        end
        widget:Show()
        widget:ClearAllPoints()
        widget:SetPoint("BOTTOMLEFT", 24, y)
        widget:SetPoint("RIGHT", guide, "RIGHT", -28, 0)
        local height = fallback
        if #text > 90 then height = fallback * 2 end
        if #text > 180 then height = fallback * 3 end
        if widget.GetStringHeight then
            local measured = widget:GetStringHeight()
            if type(measured) == "number" and measured > height then height = measured end
        end
        y = y + height + 4
    end
    place(warning, 12)
    place(timeLine, 12)
    place(summary, 14)
    footerInset = math.max(14, y + 4)
    listAnchorTop = nil
    placeStepList(ns.tourPending and true or false)
end

local function cleanTip(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    text = text:match("^%s*(.-)%s*$")
    if not text or text == "" then return nil end
    return text
end

local function addQuestBody(questId, objectives)
    local blurb = ns.QuestBlurb and ns.QuestBlurb(questId)
    if type(blurb) == "string" and blurb ~= "" then
        GameTooltip:AddLine(blurb, 1, 1, 1, true)
    end
    local lines = objectives
    local structured = type(lines) == "table" and #lines > 0 and type(lines[1]) == "table"
    if not structured and ns.QuestObjectiveLines then
        lines = ns.QuestObjectiveLines(questId)
        structured = false
    end
    if type(lines) ~= "table" or #lines == 0 then return end
    GameTooltip:AddLine("Objectives", 1, 0.82, 0)
    for _, line in ipairs(lines) do
        local text = structured and line.text or line
        text = cleanTip(text)
        if text then
            if structured and line.finished then
                GameTooltip:AddLine(text, 0.55, 0.55, 0.55, true)
            else
                GameTooltip:AddLine(text, 1, 1, 1, true)
            end
        end
    end
end

local function addContacts(questId)
    if not ns.QuestContacts or not ns.ContactText then return end
    local giver, turnin = ns.QuestContacts(questId)
    local giverText = ns.ContactText(giver)
    local turninText = ns.ContactText(turnin)
    if giverText then
        GameTooltip:AddLine("Quest giver: " .. giverText, 0.75, 0.9, 1, true)
    end
    if turninText then
        GameTooltip:AddLine("Turn in: " .. turninText, 0.7, 1, 0.75, true)
    end
end

local function questObjectives(questId, stored)
    if type(stored) == "table" and #stored > 0 then return stored end
    local quests = ns.lastPlan and ns.lastPlan.quests
    if type(quests) == "table" then
        for _, quest in ipairs(quests) do
            if quest.id == questId and type(quest.objectives) == "table" and #quest.objectives > 0 then
                return quest.objectives
            end
        end
    end
    return nil
end

local function addFollowups(questId)
    GameTooltip:AddLine("Follow-ups", 1, 0.82, 0)
    local briefs = ns.FollowupBriefs and ns.FollowupBriefs(questId) or {}
    if #briefs == 0 then
        GameTooltip:AddLine("No follow-ups.", 0.7, 0.7, 0.7)
        return
    end
    for _, brief in ipairs(briefs) do
        local name = brief.name or "Quest"
        local zone = brief.zone or "No zone"
        GameTooltip:AddLine(name .. " — " .. zone, 0.85, 0.85, 0.85, true)
    end
end

local function captionButton(button, text, width)
    button:SetSize(width, 18)
    if button.GetNormalTexture and button:GetNormalTexture() then button:GetNormalTexture():Hide() end
    if button.GetPushedTexture and button:GetPushedTexture() then button:GetPushedTexture():Hide() end
    if button.GetDisabledTexture and button:GetDisabledTexture() then button:GetDisabledTexture():Hide() end
    local caption = button.caption or button.label
    if not caption then
        caption = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        caption:SetPoint("CENTER", 0, 0)
        button.caption = caption
    end
    caption:SetText(text)
    caption:Show()
    if text == "Remove" then
        caption:SetTextColor(1, 0.35, 0.35)
    elseif text == "Side" or text == "Back" then
        caption:SetTextColor(0.55, 0.78, 1)
    else
        caption:SetTextColor(1, 0.86, 0.45)
    end
end

local function paintSkipIcon(button, undo)
    local base = undo and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage"
        or "Interface\\Buttons\\UI-SpellbookIcon-NextPage"
    button:SetNormalTexture(base .. "-Up")
    button:SetPushedTexture(base .. "-Down")
    button:SetDisabledTexture(base .. "-Disabled")
end

local function paintAsideIcon(button)
    local base = "Interface\\ChatFrame\\UI-ChatIcon-Maximize"
    button:SetNormalTexture(base .. "-Up")
    button:SetPushedTexture(base .. "-Down")
end

local function hideDetails(row)
    if row.header then row.header:Hide() end
    if row.details then
        for _, line in ipairs(row.details) do line:Hide() end
    end
end

local function stepRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_STEP)
    row:EnableMouse(true)

    row.current = row:CreateTexture(nil, "BACKGROUND")
    row.current:SetAllPoints()
    row.current:SetColorTexture(0.95, 0.78, 0.25, 0.34)
    row.current:Hide()

    row.edge = row:CreateTexture(nil, "ARTWORK")
    row.edge:SetPoint("TOPLEFT", 0, 0)
    row.edge:SetPoint("BOTTOMLEFT", 0, 0)
    row.edge:SetWidth(4)
    row.edge:SetColorTexture(1, 0.82, 0, 1)
    row.edge:Hide()

    row.hover = row:CreateTexture(nil, "BORDER")
    row.hover:SetAllPoints()
    row.hover:SetColorTexture(1, 1, 1, 0.05)
    row.hover:Hide()

    row.badge = CreateFrame("Frame", nil, row)
    row.badge:SetSize(18, 18)
    row.badge:SetPoint("TOPLEFT", 8, -4)
    row.mark = row.badge:CreateTexture(nil, "ARTWORK")
    row.mark:SetAllPoints()
    row.badge:Hide()

    row.action = CreateFrame("Button", nil, row)
    row.action:SetSize(22, 22)
    row.action:SetPoint("RIGHT", -8, 0)
    row.action:RegisterForClicks("LeftButtonUp")
    row.action:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    paintSkipIcon(row.action, false)
    row.action:Hide()
    row.action:SetScript("OnClick", function()
        if silent or not row.index or not row.stop then return end
        if row.stop.skipped then
            if ns.UndoSkip then ns.UndoSkip(row.index) end
        elseif ns.SkipStep then
            ns.SkipStep(row.index)
        end
    end)
    row.action:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if row.stop and row.stop.skipped then
            GameTooltip:SetText("Undo", 1, 0.82, 0)
            GameTooltip:AddLine("Clears the skip and recalculates the plan from your current location.", 1, 1, 1, true)
        else
            GameTooltip:SetText("Skip", 1, 0.82, 0)
            GameTooltip:AddLine("Rebuilds the guide from your current location. This step stays at the end, and so do the turn-in and later quests.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    row.action:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row.drop = CreateFrame("Button", nil, row)
    row.drop:SetSize(22, 22)
    row.drop:SetPoint("RIGHT", row.action, "LEFT", -4, 0)
    row.drop:RegisterForClicks("LeftButtonUp")
    row.drop:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    row.drop.label = row.drop:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.drop.label:SetPoint("CENTER", 1, 0)
    row.drop.label:SetText("x")
    row.drop.label:SetTextColor(1, 0.25, 0.25)
    row.drop:Hide()
    row.drop:SetScript("OnClick", function()
        if silent or not row.stop or type(ns.DropQuestLine) ~= "function" then return end
        local stop = row.stop
        local questId
        if stop.awaitAccept and type(stop.acceptId) == "number" and stop.acceptId > 0 then
            questId = stop.acceptId
        elseif type(stop.questId) == "number" and stop.questId > 0 then
            questId = stop.questId
        end
        if type(questId) == "number" then ns.DropQuestLine(questId) end
    end)
    row.drop:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove", 1, 0.82, 0)
        GameTooltip:AddLine("Removes this quest chain from the guide and the quest list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.drop:SetScript("OnLeave", function() GameTooltip:Hide() end)

    row.header = row:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    row.header:SetPoint("TOPLEFT", 12, -8)
    row.header:SetText("CURRENT STEP")
    row.header:Hide()

    row.line = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    row.line:SetPoint("TOPLEFT", 10, -4)
    row.line:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    clip(row.line)

    row.sub = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", 22, -22)
    row.sub:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    clip(row.sub)

    row.details = {}
    for index = 1, 6 do
        local line = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        line:SetJustifyH("LEFT")
        line:SetWordWrap(false)
        if line.SetMaxLines then line:SetMaxLines(1) end
        line:Hide()
        row.details[index] = line
    end

    row:SetScript("OnEnter", function()
        row.hover:Show()
        if not row.stop then return end
        local stop = row.stop
        local tipId = stop.questId
        local title = stop.questName or "Step"
        if stop.kind == "level" then
            title = stop.text or "Reach level"
            tipId = nil
        elseif stop.awaitAccept and type(stop.acceptId) == "number" and stop.acceptId > 0 then
            tipId = stop.acceptId
            if type(stop.acceptName) == "string" and stop.acceptName ~= "" then title = stop.acceptName end
        end
        GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 0.82, 0)
        if stop.kind == "level" and type(stop.questNames) == "table" then
            for _, questName in ipairs(stop.questNames) do
                GameTooltip:AddLine(questName, 1, 1, 1, true)
            end
        elseif not stop.awaitAccept and stop.text and stop.text ~= title then
            GameTooltip:AddLine(cleanTip(stop.text), 1, 1, 1, true)
        end
        if not stop.awaitAccept and stop.note and stop.note ~= "" then
            GameTooltip:AddLine(stop.note, 0.8, 0.8, 0.8, true)
        end
        if stop.dungeon then GameTooltip:AddLine("Dungeon Quest", DUNGEON_R, DUNGEON_G, DUNGEON_B) end
        if tipId then
            addQuestBody(tipId, questObjectives(tipId))
            addContacts(tipId)
            addFollowups(tipId)
        end
        GameTooltip:AddLine(" ")
        if stop.kind ~= "visit" and stop.kind ~= "level" then
            GameTooltip:AddLine("Left click opens the quest in the quest log.", 0.7, 0.7, 0.7, true)
        elseif stop.kind == "level" and type(stop.questId) == "number" then
            GameTooltip:AddLine("Left click opens the quest in the quest log.", 0.7, 0.7, 0.7, true)
        end
        if stop.kind == "level" then
            GameTooltip:AddLine("Leaves on its own at this level, or once no quest in the guide needs it.", 0.7, 0.7, 0.7, true)
        else
            GameTooltip:AddLine("Shift+Left click keeps this step as the start until it is done or removed.", 0.7, 0.7, 0.7, true)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function()
        row.hover:Hide()
        GameTooltip:Hide()
    end)
    row:SetScript("OnMouseUp", function(_, button)
        if silent or not row.index or not row.stop then return end
        if button ~= "LeftButton" then return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            if ns.RecalculateFromStep then ns.RecalculateFromStep(row.index) end
            return
        end
        if row.stop.kind ~= "visit" and row.stop.kind ~= "level" and ns.OpenQuestLog then
            ns.OpenQuestLog(row.stop.questId)
        elseif row.stop.kind == "level" and type(row.stop.questId) == "number" and ns.OpenQuestLog then
            ns.OpenQuestLog(row.stop.questId)
        end
    end)
    row.count = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.count:SetJustifyH("RIGHT")
    row.count:SetTextColor(1, 0.9, 0.55)
    row.count:Hide()
    return row
end

local function ensureStepRow(index)
    local row = stepRows[index]
    if not row then
        row = stepRow(stepScroll.child)
        stepRows[index] = row
    end
    return row
end

local function locationText(areaId, x, y)
    local zone, subzone
    if ns.ZonePair then
        zone, subzone = ns.ZonePair(areaId)
    elseif ns.ZoneName and type(areaId) == "number" and areaId > 0 then
        zone = ns.ZoneName(areaId)
        if zone == "No zone" then zone = nil end
    end
    local place = zone
    if type(subzone) == "string" and subzone ~= "" then
        place = place and (place .. ", " .. subzone) or subzone
    end
    local coord
    if type(x) == "number" and type(y) == "number" then
        coord = string.format("%.0f, %.0f", x, y)
    end
    if place and coord then return place .. " (" .. coord .. ")" end
    return place or coord
end

local function anchorLine(row, top, inset, large, left)
    row.line:ClearAllPoints()
    row.line:SetPoint("TOPLEFT", left or 12, top)
    row.line:SetPoint("RIGHT", row, "RIGHT", -inset, 0)
    local font = GameFontHighlight
    if large and GameFontNormalLarge then font = GameFontNormalLarge end
    if font then row.line:SetFontObject(font) end
    row.line:SetWordWrap(large and true or false)
    if row.line.SetMaxLines then row.line:SetMaxLines(large and 2 or 1) end
end

local function questTitle(stop)
    if type(stop.questName) == "string" and stop.questName ~= "" then return stop.questName end
    return stop.text or ""
end

local function waitingToAccept(stop)
    return stop.kind == "accept"
end

-- Turn-in and accept steps name the quest. Objectives keep their own text.
local function stepCaption(stop, current)
    local tag, label
    if stop.kind == "accept" then
        local name = stop.acceptName
        if type(name) ~= "string" or name == "" then name = questTitle(stop) end
        tag, label = stop.acceptOnly and "Accept only" or "Accept", name
    elseif stop.kind == "turnin" then
        tag = "Turn in"
        if stop.followup then tag = tag .. " · Follow-up" end
        label = questTitle(stop)
    elseif stop.kind == "visit" then
        tag = stop.questName or "Visit"
        if stop.guideEnd then tag = tag .. " · End" end
        label = stop.text
        if type(label) ~= "string" or label == "" or label == tag then label = tag end
    elseif stop.kind == "level" then
        local need = stop.requiredLevel
        tag = "Reach level"
        label = type(need) == "number" and tostring(need) or (stop.text or "")
    else
        tag = "Objective"
        if stop.followup then tag = tag .. " · Follow-up" end
        label = stop.text or ""
    end
    if type(ns.GuideStart) == "function" and type(ns.StepKey) == "function" and ns.GuideStart() == ns.StepKey(stop) then
        tag = tag .. " · Start"
    end
    return tag, label
end

local function progressCount(stop)
    if type(stop) ~= "table" or stop.kind ~= "objective" then return nil end
    local got = type(stop.numFulfilled) == "number" and stop.numFulfilled or 0
    local need = stop.numRequired
    if ns.CountInText then
        local parsedGot, parsedNeed = ns.CountInText(stop.progressText)
        if type(parsedGot) == "number" and parsedGot > got then
            got = parsedGot
            if type(parsedNeed) == "number" and parsedNeed > 0 then need = parsedNeed end
        elseif (type(need) ~= "number" or need < 1) and type(parsedNeed) == "number" and parsedNeed > 0 then
            need = parsedNeed
        end
    end
    if type(need) ~= "number" or need < 1 then return nil end
    return string.format("%d/%d", got, need)
end

local function stepZone(stop)
    if type(stop) ~= "table" then return nil end
    local zone
    if ns.ZonePair then zone = ns.ZonePair(stop.areaId) end
    if type(zone) ~= "string" or zone == "" or zone == "No zone" then
        if ns.ZoneName then zone = ns.ZoneName(stop.areaId) end
    end
    if type(zone) ~= "string" or zone == "" or zone == "No zone" then return nil end
    return zone
end

local function stepLevel(stop)
    if type(stop) ~= "table" then return nil end
    if type(stop.level) == "number" and stop.level > 0 then return stop.level end
    if type(stop.questId) == "number" and ns.QuestNumber then
        local level = ns.QuestNumber(stop.questId, "questLevel")
        if type(level) == "number" and level > 0 then return level end
    end
    return nil
end

local function currentDetails(stop)
    local lines = {}
    local function add(text, r, g, b)
        if type(text) == "string" and text ~= "" then
            lines[#lines + 1] = { text = text, r = r, g = g, b = b }
        end
    end
    local accepting = waitingToAccept(stop)
    local shown = stop
    if accepting and ns.RouteStop then shown = ns.RouteStop(stop) or stop end
    local place = locationText(shown.areaId, shown.x, shown.y)
    local _, caption = stepCaption(stop, true)
    local name = (not accepting and type(stop.questName) == "string" and stop.questName ~= "") and stop.questName or nil
    if stop.kind == "level" and type(stop.questNames) == "table" and #stop.questNames > 1 then
        name = table.concat(stop.questNames, ", ")
    end
    if name and type(caption) == "string" and caption:find(name, 1, true) then name = nil end
    if name and place then
        add(name .. "   ·   " .. place, 0.9, 0.9, 0.9)
    else
        add(place, 0.9, 0.9, 0.9)
        add(name, 0.9, 0.9, 0.9)
    end
    if stop.kind ~= "level" and ns.QuestContacts and ns.ContactText then
        local contactId = stop.questId
        if accepting and type(stop.acceptId) == "number" and stop.acceptId > 0 then
            contactId = stop.acceptId
        end
        local giver, turnin = ns.QuestContacts(contactId)
        local giverText = ns.ContactText(giver)
        local turninText = ns.ContactText(turnin)
        if giverText then add("Quest giver: " .. giverText, 0.75, 0.9, 1) end
        if turninText and not accepting then add("Turn in: " .. turninText, 0.7, 1, 0.75) end
    end
    if type(stop.acceptName) == "string" and stop.acceptName ~= "" and not accepting then
        add("Accept: " .. stop.acceptName, 0.75, 0.9, 1)
    end
    local meta = {}
    if not accepting and stop.note and stop.note ~= "" then meta[#meta + 1] = stop.note end
    if stop.dungeon then meta[#meta + 1] = DUNGEON_CODE .. "Dungeon Quest|r" end
    if stop.skipped then meta[#meta + 1] = "skipped" end
    if stop.kind ~= "level" and not stop.dungeonInside and ns.DBReady and ns.DBReady() and not ns.HasMapPoint(shown) then
        meta[#meta + 1] = "no map"
    end
    add(table.concat(meta, "   ·   "), 0.7, 0.7, 0.7)
    return lines
end

local function showCurrent(row, lines, inset, left)
    row.header:Show()
    row.sub:Hide()
    local top = -78
    local shown = 0
    left = left or 24
    for index, line in ipairs(lines) do
        if index > #row.details then break end
        local widget = row.details[index]
        widget:ClearAllPoints()
        widget:SetPoint("TOPLEFT", left, top)
        widget:SetPoint("RIGHT", row, "RIGHT", -inset, 0)
        widget:SetText(line.text)
        widget:SetTextColor(line.r, line.g, line.b)
        widget:Show()
        top = top - 16
        shown = shown + 1
    end
    for index = shown + 1, #row.details do row.details[index]:Hide() end
    return math.max(124, 86 + shown * 16)
end

local function paintMark(row, stop, here)
    local badge = row.badge
    local mark = row.mark
    if not stop or not badge or not mark then
        if badge then badge:Hide() end
        return false
    end
    local path = ns.StepIcon and ns.StepIcon(stop)
    if type(path) ~= "string" or path == "" then
        badge:Hide()
        return false
    end
    badge:Show()
    if mark:SetTexture(path) == false then
        badge:Hide()
        return false
    end
    mark:SetTexCoord(0, 1, 0, 1)
    badge:ClearAllPoints()
    if here then
        badge:SetSize(22, 22)
        badge:SetPoint("TOPLEFT", row, "TOPLEFT", 10, -30)
    else
        badge:SetSize(18, 18)
        badge:SetPoint("TOPLEFT", row, "TOPLEFT", 8, -4)
    end
    if badge.SetFrameLevel and row.GetFrameLevel then
        badge:SetFrameLevel(row:GetFrameLevel() + 5)
    end
    if stop.skipped then
        if mark.SetDesaturated then mark:SetDesaturated(true) end
        mark:SetVertexColor(0.55, 0.55, 0.55)
    else
        if mark.SetDesaturated then mark:SetDesaturated(false) end
        mark:SetVertexColor(1, 1, 1)
    end
    mark:Show()
    return true
end

currentCard = CreateFrame("Frame", nil, guide)
currentCard:SetHeight(124)
currentCard:SetFrameLevel((guide:GetFrameLevel() or 0) + 5)
currentCard:EnableMouse(true)
currentCard:Hide()
local cardBack = currentCard:CreateTexture(nil, "BACKGROUND")
cardBack:SetAllPoints()
cardBack:SetColorTexture(0.95, 0.78, 0.25, 0.16)
local cardEdge = currentCard:CreateTexture(nil, "ARTWORK")
cardEdge:SetPoint("TOPLEFT", 0, 0)
cardEdge:SetPoint("BOTTOMLEFT", 0, 0)
cardEdge:SetWidth(4)
cardEdge:SetColorTexture(1, 0.82, 0, 1)
currentCard.badge = CreateFrame("Frame", nil, currentCard)
currentCard.badge:SetSize(22, 22)
currentCard.badge:SetPoint("TOPLEFT", 10, -30)
currentCard.mark = currentCard.badge:CreateTexture(nil, "ARTWORK")
currentCard.mark:SetAllPoints()
currentCard.badge:Hide()
currentCard.header = currentCard:CreateFontString(nil, "ARTWORK", "GameFontNormal")
currentCard.header:SetPoint("TOPLEFT", 40, -8)
currentCard.header:SetText("CURRENT STEP")
currentCard.line = currentCard:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
currentCard.line:SetPoint("TOPLEFT", 40, -28)
currentCard.line:SetPoint("RIGHT", currentCard, "RIGHT", -36, 0)
clip(currentCard.line)
currentCard.sub = currentCard:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
currentCard.sub:Hide()
currentCard.details = {}
for index = 1, 6 do
    local line = currentCard:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    line:SetJustifyH("LEFT")
    line:SetWordWrap(false)
    if line.SetMaxLines then line:SetMaxLines(1) end
    line:Hide()
    currentCard.details[index] = line
end
currentCard.action = CreateFrame("Button", nil, currentCard)
currentCard.action:SetSize(22, 22)
currentCard.action:SetPoint("TOPRIGHT", -8, -8)
currentCard.action:RegisterForClicks("LeftButtonUp")
currentCard.action:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
paintSkipIcon(currentCard.action, false)
currentCard.action:SetScript("OnClick", function()
    if silent or not currentCard.index or not currentCard.stop then return end
    if currentCard.stop.skipped then
        if ns.UndoSkip then ns.UndoSkip(currentCard.index) end
    elseif ns.SkipStep then
        ns.SkipStep(currentCard.index)
    end
end)
currentCard.action:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if currentCard.stop and currentCard.stop.skipped then
        GameTooltip:SetText("Undo", 1, 0.82, 0)
        GameTooltip:AddLine("Clears the skip and recalculates the plan from your current location.", 1, 1, 1, true)
    else
        GameTooltip:SetText("Skip", 1, 0.82, 0)
        GameTooltip:AddLine("Rebuilds the guide from your current location. This step stays at the end, and so do the turn-in and later quests.", 1, 1, 1, true)
    end
    GameTooltip:Show()
end)
currentCard.action:SetScript("OnLeave", function() GameTooltip:Hide() end)
currentCard.aside = CreateFrame("Button", nil, currentCard)
currentCard.aside:SetSize(22, 22)
currentCard.aside:SetPoint("RIGHT", currentCard.action, "LEFT", -4, 0)
currentCard.aside:RegisterForClicks("LeftButtonUp")
currentCard.aside:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
paintAsideIcon(currentCard.aside)
currentCard.aside:SetScript("OnClick", function()
    if silent or not currentCard.index or not currentCard.stop then return end
    if ns.SetAside then ns.SetAside(currentCard.index) end
end)
currentCard.aside:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("On the side", 0.45, 0.72, 1)
    GameTooltip:AddLine("Do this alongside the current step. The turn-in and later quests wait until it is done.", 1, 1, 1, true)
    GameTooltip:Show()
end)
currentCard.aside:SetScript("OnLeave", function() GameTooltip:Hide() end)
currentCard.aside:Hide()
currentCard.drop = CreateFrame("Button", nil, currentCard)
currentCard.drop:SetSize(22, 22)
currentCard.drop:SetPoint("RIGHT", currentCard.action, "LEFT", -4, 0)
currentCard.drop:RegisterForClicks("LeftButtonUp")
currentCard.drop:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
currentCard.drop.label = currentCard.drop:CreateFontString(nil, "OVERLAY", "GameFontNormal")
currentCard.drop.label:SetPoint("CENTER", 1, 0)
currentCard.drop.label:SetText("x")
currentCard.drop.label:SetTextColor(1, 0.25, 0.25)
currentCard.drop:Hide()
currentCard.drop:SetScript("OnClick", function()
    if silent or not currentCard.stop or type(ns.DropQuestLine) ~= "function" then return end
    local stop = currentCard.stop
    local questId = stop.questId
    if stop.kind == "level" then return end
    if stop.awaitAccept and type(stop.acceptId) == "number" and stop.acceptId > 0 then
        questId = stop.acceptId
    end
    if type(questId) == "number" and questId > 0 then ns.DropQuestLine(questId) end
end)
currentCard.drop:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Remove", 1, 0.82, 0)
    GameTooltip:AddLine("Removes this quest chain from the guide and the quest list.", 1, 1, 1, true)
    GameTooltip:Show()
end)
currentCard.drop:SetScript("OnLeave", function() GameTooltip:Hide() end)
currentCard:SetScript("OnEnter", function()
    local stop = currentCard.stop
    if not stop then return end
    GameTooltip:SetOwner(currentCard, "ANCHOR_RIGHT")
    GameTooltip:SetText(stop.kind == "level" and (stop.text or "Reach level") or (stop.questName or "Step"), 1, 0.82, 0)
    if stop.kind == "level" and type(stop.questNames) == "table" then
        for _, questName in ipairs(stop.questNames) do
            GameTooltip:AddLine(questName, 1, 1, 1, true)
        end
    end
    if stop.kind ~= "visit" and (stop.kind ~= "level" or type(stop.questId) == "number") then
        GameTooltip:AddLine("Left click opens the quest in the quest log.", 0.7, 0.7, 0.7, true)
    end
    if stop.kind == "level" then
        GameTooltip:AddLine("Leaves on its own at this level, or once no quest in the guide needs it.", 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine("Shift+Left click keeps this step as the start until it is done or removed.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end)
currentCard:SetScript("OnLeave", function() GameTooltip:Hide() end)
currentCard:SetScript("OnMouseUp", function(_, button)
    if silent or not currentCard.stop or button ~= "LeftButton" then return end
    if IsShiftKeyDown and IsShiftKeyDown() then
        if ns.RecalculateFromStep then ns.RecalculateFromStep(currentCard.index) end
        return
    end
    if currentCard.stop.kind ~= "visit" and currentCard.stop.kind ~= "level" and ns.OpenQuestLog then
        ns.OpenQuestLog(currentCard.stop.questId)
    elseif currentCard.stop.kind == "level" and type(currentCard.stop.questId) == "number" and ns.OpenQuestLog then
        ns.OpenQuestLog(currentCard.stop.questId)
    end
end)

local function paintCurrentCard(stop, index)
    if not stop then
        currentCard.stop = nil
        currentCard.index = nil
        currentCard:Hide()
        return
    end
    currentCard.stop = stop
    currentCard.index = index
    currentCard:Show()
    local showDrop = stop.kind ~= "level" and waitingToAccept(stop)
    local showAside = stop.kind == "objective" and not stop.skipped
    local marked = paintMark(currentCard, stop, true)
    local textLeft = marked and 40 or 12
    currentCard.header:ClearAllPoints()
    currentCard.header:SetPoint("TOPLEFT", textLeft, -8)
    local tag, label = stepCaption(stop, true)
    local dungeon = stop.dungeon and (DUNGEON_CODE .. "D|r  ") or ""
    local level = stepLevel(stop)
    local prefix = ""
    if type(level) == "number" and ns.QuestLevelPrefix then
        prefix = ns.QuestLevelPrefix(level, stop.questId)
    end
    local count = progressCount(stop)
    local suffix = count and ("   |cffffe68c" .. count .. "|r") or ""
    currentCard.line:SetText(prefix .. dungeon .. tag .. ": " .. label .. suffix)
    currentCard.line:SetTextColor(1, 0.86, 0.35)
    captionButton(currentCard.action, stop.skipped and "Undo" or "Skip", stop.skipped and 44 or 40)
    currentCard.action:ClearAllPoints()
    currentCard.action:SetPoint("TOPRIGHT", -8, -8)
    -- A level step has no buttons. It belongs to the quests that need the level.
    local canSkip = stop.kind ~= "level"
    currentCard.action:SetShown(canSkip)
    local anchor = currentCard.action
    if showAside then
        captionButton(currentCard.aside, "Side", 40)
        currentCard.aside:ClearAllPoints()
        currentCard.aside:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
        currentCard.aside:Show()
        anchor = currentCard.aside
    else
        currentCard.aside:Hide()
    end
    if showDrop then
        captionButton(currentCard.drop, "Remove", 62)
        currentCard.drop:ClearAllPoints()
        currentCard.drop:SetPoint("RIGHT", anchor, "LEFT", -4, 0)
        currentCard.drop:Show()
    else
        currentCard.drop:Hide()
    end
    local inset = 12
    if currentCard.action:IsShown() then inset = inset + currentCard.action:GetWidth() + 4 end
    if showAside then inset = inset + currentCard.aside:GetWidth() + 4 end
    if showDrop then inset = inset + currentCard.drop:GetWidth() + 4 end
    anchorLine(currentCard, -28, inset, true, textLeft)
    local height = showCurrent(currentCard, currentDetails(stop), inset, textLeft)
    currentCard:SetHeight(height)
end

asideHost = CreateFrame("Frame", nil, guide)
asideHost:SetHeight(1)
asideHost:Hide()
local asideCards = {}

local function ensureAsideCard(index)
    local card = asideCards[index]
    if card then return card end
    card = CreateFrame("Frame", nil, asideHost)
    card:SetHeight(40)
    card:EnableMouse(true)
    local back = card:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(0.22, 0.48, 0.85, 0.2)
    local edge = card:CreateTexture(nil, "ARTWORK")
    edge:SetPoint("TOPLEFT", 0, 0)
    edge:SetPoint("BOTTOMLEFT", 0, 0)
    edge:SetWidth(4)
    edge:SetColorTexture(0.35, 0.62, 1, 1)
    card.line = card:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    card.line:SetPoint("TOPLEFT", 12, -4)
    card.line:SetPoint("RIGHT", card, "RIGHT", -52, 0)
    card.line:SetJustifyH("LEFT")
    clip(card.line)
    card.sub = card:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    card.sub:SetPoint("BOTTOMLEFT", 12, 4)
    card.sub:SetPoint("RIGHT", card, "RIGHT", -52, 0)
    card.sub:SetJustifyH("LEFT")
    clip(card.sub)
    card.back = CreateFrame("Button", nil, card)
    card.back:SetSize(44, 18)
    card.back:SetPoint("RIGHT", -6, 0)
    card.back:RegisterForClicks("LeftButtonUp")
    card.back:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    captionButton(card.back, "Back", 44)
    card.back:SetScript("OnClick", function()
        if silent or not card.stop then return end
        if ns.ClearAside then ns.ClearAside(card.stop) end
    end)
    card.back:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Back in the plan", 0.45, 0.72, 1)
        GameTooltip:AddLine("Puts this step back into the route and recalculates the plan.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    card.back:SetScript("OnLeave", function() GameTooltip:Hide() end)
    card:SetScript("OnMouseUp", function(_, button)
        if silent or button ~= "LeftButton" or not card.stop then return end
        if ns.OpenQuestLog then ns.OpenQuestLog(card.stop.questId) end
    end)
    asideCards[index] = card
    return card
end

local function paintAsideCards(steps)
    local found = {}
    for index, stop in ipairs(steps or {}) do
        if stop.aside then found[#found + 1] = { index = index, stop = stop } end
    end
    if #found == 0 then
        asideHeight = 0
        asideHost:Hide()
        for _, card in ipairs(asideCards) do card:Hide() end
        return
    end
    local y = 0
    for index, item in ipairs(found) do
        local card = ensureAsideCard(index)
        local stop = item.stop
        card.stop = stop
        local _, label = stepCaption(stop, false)
        card.line:SetText(label)
        card.line:SetTextColor(0.75, 0.88, 1)
        local bits = { "On the side" }
        if stop.questName and stop.questName ~= "" then bits[#bits + 1] = stop.questName end
        local count = progressCount(stop)
        if count then bits[#bits + 1] = count end
        card.sub:SetText(table.concat(bits, "   ·   "))
        card:ClearAllPoints()
        card:SetPoint("TOPLEFT", asideHost, "TOPLEFT", 0, -y)
        card:SetPoint("TOPRIGHT", asideHost, "TOPRIGHT", 0, -y)
        card:Show()
        y = y + 44
    end
    for index = #found + 1, #asideCards do asideCards[index]:Hide() end
    asideHeight = y - 4
    asideHost:SetHeight(math.max(asideHeight, 1))
    asideHost:Show()
end

local zoneLabels = {}

local function ensureZoneLabel(index)
    local label = zoneLabels[index]
    if label then return label end
    label = stepScroll.child:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    label:SetJustifyH("LEFT")
    label:SetTextColor(1, 0.82, 0)
    zoneLabels[index] = label
    return label
end

local function fillSteps(steps)
    local list = steps or {}
    local indexes = ns.VisibleStepIndexes and ns.VisibleStepIndexes(list) or {}
    local current = ns.windowStart
    if type(current) ~= "number" or current < 1 or not list[current] or list[current].aside then
        current = nil
    end
    -- The pinned card already shows the current step. On-the-side steps are cards.
    local shown = {}
    local empty = #list == 0 or #indexes == 0
    if not empty then
        for _, index in ipairs(indexes) do
            local stop = list[index]
            if index ~= current and not (stop and stop.aside) then shown[#shown + 1] = index end
        end
    end
    paintAsideCards(list)
    local count = empty and 1 or #shown
    local y = 0
    local zonesUsed = 0
    local lastZone = current and stepZone(list[current]) or nil
    for rowIndex = 1, count do
        local row = ensureStepRow(rowIndex)
        local index = shown[rowIndex]
        local stop = index and list[index]
        local here = stop and index == current
        local showSkip = stop and stop.skipped or false
        local fraction = stop and progressCount(stop) or nil
        local inset = (showSkip and 52 or 10) + (fraction and 42 or 0)
        row.index = stop and index or nil
        row.stop = stop
        row.hover:Hide()
        row.current:SetShown(here and true or false)
        row.edge:SetShown(here and true or false)
        row.action:ClearAllPoints()
        row.action:SetPoint("RIGHT", -8, 0)
        if showSkip then
            captionButton(row.action, "Undo", 44)
            row.action:Show()
        else
            row.action:Hide()
        end
        if fraction and row.count then
            row.count:ClearAllPoints()
            if showSkip then
                row.count:SetPoint("RIGHT", row.action, "LEFT", -4, 0)
            else
                row.count:SetPoint("RIGHT", -10, 0)
            end
            row.count:SetText(fraction)
            row.count:Show()
        elseif row.count then
            row.count:Hide()
        end
        row.drop:Hide()
        if stop then
            local zone = stepZone(stop)
            if zone and zone ~= lastZone then
                zonesUsed = zonesUsed + 1
                local header = ensureZoneLabel(zonesUsed)
                header:ClearAllPoints()
                header:SetPoint("TOPLEFT", stepScroll.child, "TOPLEFT", 4, -y)
                header:SetPoint("RIGHT", stepScroll.child, "RIGHT", -8, 0)
                header:SetText(zone)
                header:Show()
                y = y + 18
                lastZone = zone
            end
        end

        local marked = paintMark(row, stop, false)
        local textLeft = marked and 32 or 12
        hideDetails(row)
        row.sub:Show()
        anchorLine(row, not stop and -12 or -4, inset, false, textLeft)
        if not stop then
            row.sub:SetText("")
            row.line:SetText("No steps. The log is empty, or no quest is in the guide.")
            row.line:SetTextColor(0.7, 0.7, 0.7)
        else
            local tag, label = stepCaption(stop, false)
            local mark = stop.dungeon and (DUNGEON_CODE .. "D|r  ") or ""
            row.line:SetText(string.format("%d.  %s%s: %s", index, mark, tag, label))
            if here then
                row.line:SetTextColor(1, 0.86, 0.35)
            elseif stop.skipped then
                row.line:SetTextColor(0.55, 0.55, 0.55)
            elseif stop.followup then
                row.line:SetTextColor(0.95, 0.8, 0.45)
            elseif stop.kind == "turnin" then
                row.line:SetTextColor(0.55, 1, 0.65)
            else
                row.line:SetTextColor(1, 1, 1)
            end
            local bits = {}
            local place = locationText(stop.areaId, stop.x, stop.y)
            if place then bits[#bits + 1] = place end
            if stop.questName and stop.questName ~= "" and stop.kind == "objective" then
                bits[#bits + 1] = stop.questName
            end
            if stop.note and stop.note ~= "" then bits[#bits + 1] = stop.note end
            if stop.skipped then bits[#bits + 1] = "skipped" end
            if stop.parked and not stop.skipped then bits[#bits + 1] = "later" end
            if stop.kind ~= "level" and not stop.dungeonInside and ns.DBReady and ns.DBReady() and not ns.HasMapPoint(stop) then
                bits[#bits + 1] = "no map"
            end
            row.sub:ClearAllPoints()
            row.sub:SetPoint("TOPLEFT", marked and textLeft or 24, -22)
            row.sub:SetPoint("RIGHT", row, "RIGHT", -inset, 0)
            row.sub:SetText(table.concat(bits, "   ·   "))
            if stop.skipped then
                row.sub:SetTextColor(0.45, 0.45, 0.45)
            elseif here then
                row.sub:SetTextColor(0.9, 0.8, 0.45)
            else
                row.sub:SetTextColor(0.65, 0.65, 0.65)
            end
        end

        row:ClearAllPoints()
        row:SetHeight(ROW_STEP)
        row:SetPoint("TOPLEFT", stepScroll.child, "TOPLEFT", 0, -y)
        row:SetPoint("TOPRIGHT", stepScroll.child, "TOPRIGHT", 0, -y)
        row:Show()
        y = y + ROW_STEP
    end
    for index = zonesUsed + 1, #zoneLabels do zoneLabels[index]:Hide() end
    for index = count + 1, #stepRows do stepRows[index]:Hide() end
    fit(stepScroll, math.max(y, 1))
    paintCurrentCard(current and list[current] or nil, current)
    placeStepList(ns.tourPending and true or false)
    return #indexes
end

function ns.RenderGuide(plan, err)
    if ns.PaintNavigation then ns.PaintNavigation() end
    paintCalculating()
    silent = true
    if not plan then
        fillSteps(nil)
        summary:SetText("")
        timeLine:SetText("")
        warning:SetText(err or "")
        silent = false
        layoutFooter()
        return
    end
    fillSteps(plan.steps)
    local footer, estimate = "", ""
    if ns.GuideFooter then
        footer, estimate = ns.GuideFooter(plan)
    end
    summary:SetText(footer or "")
    timeLine:SetText(estimate or "")
    warning:SetText(plan.warning or err or "")
    silent = false
    layoutFooter()
end

local guideHideToken = 0

local function rememberGuideOpen()
    guideHideToken = guideHideToken + 1
    if ns.NoteGuideShown then
        ns.NoteGuideShown()
    else
        ns.guideIntent = true
        if ns.ready then ns.CharDB().guideShown = true end
    end
end

local function scheduleGuideClosed()
    -- A loading screen hides the frame too. Only a hide while the world is up counts.
    guideHideToken = guideHideToken + 1
    local token = guideHideToken
    local ignore = ns.loggingOut or ns.worldHidden or not ns.worldReady
    local function apply()
        if token ~= guideHideToken or ignore or ns.loggingOut or ns.worldHidden or not ns.worldReady then
            return
        end
        if guide:IsShown() then return end
        if ns.NoteGuideHidden then ns.NoteGuideHidden() end
    end
    if C_Timer and C_Timer.After then
        C_Timer.After(0, apply)
    else
        apply()
    end
end

guide.onPresent = function()
    rememberGuideOpen()
    if ns.lastPlan then ns.RenderGuide(ns.lastPlan, ns.lastErr) end
    ns.RequestRefresh("open")
    paintGuideButton()
    if ns.PaintNavigation then ns.PaintNavigation() end
end
guide:SetScript("OnHide", function()
    paintGuideButton()
    scheduleGuideClosed()
end)

function ns.ShowGuide()
    if not guide:IsShown() then guide:Show() end
end

function ns.ToggleGuide()
    if guide:IsShown() then guide:Hide() else guide:Show() end
end

local quests = chrome("ClearTheLogQuests", 560, 560, "posQuests", 0, -10, nil, {
    minW = 520, minH = 360, sizeKey = "sizeQuests",
})
quests.title:SetText("Plan Route")
quests.subtitle:SetText("")
ns.quests = quests

local planPage = "Log"
local logQuery = ""
local utilityQuery = ""
local planTabButtons = {}
local routeOpen = {}
local customAreaId
local customEditId

local addAll = CreateFrame("Button", nil, quests, "UIPanelButtonTemplate")
addAll:SetSize(120, 22)
addAll:SetPoint("TOPLEFT", 24, -70)
addAll:SetText("Add all")
bindTip(addAll, "Add all", "Puts every quest in the log into the guide. Follow-ups stay as you set them on each chain.")
addAll:SetScript("OnClick", function()
    if ns.SetAllQuests then ns.SetAllQuests(true) end
end)

local function planBody(name)
    local page = CreateFrame("Frame", name, quests)
    page:SetPoint("TOPLEFT", 16, -70)
    page:SetPoint("BOTTOMRIGHT", -16, 16)
    page:Hide()
    return page
end

local routePage = planBody("ClearTheLogRoutePage")
local utilityPage = planBody("ClearTheLogUtilityPage")
local customPage = planBody("ClearTheLogCustomPage")

local resetRoute = CreateFrame("Button", nil, routePage, "UIPanelButtonTemplate")
resetRoute:SetSize(100, 22)
resetRoute:SetPoint("TOPLEFT", 8, -2)
resetRoute:SetText("Reset")
bindTip(resetRoute, "Reset", "Clears every quest, utility stop, and custom step from the guide.")
resetRoute:SetScript("OnClick", function()
    if ns.ResetGuide then ns.ResetGuide() end
end)
local routeHint = routePage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
routeHint:SetPoint("TOPLEFT", 8, -28)
routeHint:SetPoint("RIGHT", routePage, "RIGHT", -8, 0)
routeHint:SetJustifyH("LEFT")
routeHint:SetText("Grouped by source. Not the travel order.")
local routeScroll = scroller(routePage, "ClearTheLogRouteScroll", 0, -46, -18, 0)

local utilitySearch = CreateFrame("EditBox", nil, utilityPage, "InputBoxTemplate")
utilitySearch:SetHeight(20)
utilitySearch:SetPoint("TOPLEFT", 12, -4)
utilitySearch:SetPoint("TOPRIGHT", utilityPage, "TOPRIGHT", -12, -4)
utilitySearch:SetAutoFocus(false)
utilitySearch:SetFontObject("GameFontHighlightSmall")
utilitySearch:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
utilitySearch:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
local utilitySearchHint = utilitySearch:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
utilitySearchHint:SetPoint("LEFT", 6, 0)
utilitySearchHint:SetText("At least 3 characters")
utilitySearch:SetScript("OnEditFocusGained", function() utilitySearchHint:Hide() end)
utilitySearch:SetScript("OnEditFocusLost", function()
    utilitySearchHint:SetShown(utilitySearch:GetText() == "")
end)
utilitySearch:SetScript("OnTextChanged", function(self)
    local nextQuery = ns.SearchText(self:GetText())
    if nextQuery == utilityQuery then return end
    utilityQuery = nextQuery
    if ns.RenderUtility then ns.RenderUtility() end
end)
local utilityHint = utilityPage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
utilityHint:SetPoint("TOPLEFT", 8, -28)
utilityHint:SetPoint("RIGHT", utilityPage, "RIGHT", -8, 0)
utilityHint:SetJustifyH("LEFT")
utilityHint:SetText("The stop leaves the guide when you talk to them or reach the pin.")
local auctionRow = CreateFrame("Frame", nil, utilityPage)
auctionRow:SetHeight(22)
auctionRow:SetPoint("TOPLEFT", 8, -48)
auctionRow:SetPoint("RIGHT", utilityPage, "RIGHT", -8, 0)
local auctionButton = CreateFrame("Button", nil, auctionRow, "UIPanelButtonTemplate")
auctionButton:SetSize(140, 22)
auctionButton:SetPoint("LEFT", 0, 0)
auctionButton:SetText("Auction House")
auctionRow.ending = CreateFrame("Button", nil, auctionRow, "UIPanelButtonTemplate")
auctionRow.ending:SetSize(48, 22)
auctionRow.ending:SetPoint("RIGHT", 0, 0)
auctionRow.ending:SetText("End")
if auctionRow.ending.SetMotionScriptsWhileDisabled then auctionRow.ending:SetMotionScriptsWhileDisabled(true) end
bindTip(auctionRow.ending, "End of the guide", "Makes this the last stop in the guide. Only one stop can be the end.")
auctionRow.ending:SetScript("OnClick", function()
    if not (ns.UtilitySelected and ns.UtilitySelected("auction")) then return end
    if ns.ToggleGuideEnd then ns.ToggleGuideEnd("auction") end
end)
local auctionStatus = auctionRow:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
auctionStatus:SetPoint("LEFT", auctionButton, "RIGHT", 10, 0)
auctionStatus:SetPoint("RIGHT", auctionRow.ending, "LEFT", -8, 0)
auctionStatus:SetJustifyH("LEFT")
clip(auctionStatus)
auctionRow:EnableMouse(true)
if auctionButton.SetMotionScriptsWhileDisabled then auctionButton:SetMotionScriptsWhileDisabled(true) end
local auctionTip = "Uses the capital house with the smallest detour. The city is chosen again whenever the route is rebuilt. The stop leaves the guide when you open that house or reach the pin, and you can add it again afterwards."
bindTip(auctionRow, "Auction House", auctionTip)
bindTip(auctionButton, "Auction House", auctionTip)
auctionButton:SetScript("OnClick", function()
    if ns.UtilitySelected and ns.UtilitySelected("auction") then return end
    if ns.SetUtility then ns.SetUtility("auction", true) end
end)
local utilityScroll = scroller(utilityPage, "ClearTheLogUtilityScroll", 0, -76, -18, 0)

local customZoneSelect = CreateFrame("Button", nil, customPage, "UIPanelButtonTemplate")
customZoneSelect.plain = true
pcall(function()
    local made = CreateFrame("DropdownButton", nil, customPage, "WowStyle1DropdownTemplate")
    if made and type(made.SetupMenu) == "function" then
        local plain = customZoneSelect
        customZoneSelect = made
        plain:Hide()
    end
end)
customZoneSelect:SetHeight(26)
customZoneSelect:SetPoint("TOPLEFT", 8, -2)
customZoneSelect:SetWidth(280)
local customX = CreateFrame("EditBox", nil, customPage, "InputBoxTemplate")
customX:SetSize(52, 20)
customX:SetPoint("TOPLEFT", 32, -36)
customX:SetAutoFocus(false)
customX:SetNumeric(false)
customX:SetMaxLetters(8)
customX:SetFontObject("GameFontHighlightSmall")
customX:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
local customY = CreateFrame("EditBox", nil, customPage, "InputBoxTemplate")
customY:SetSize(52, 20)
customY:SetPoint("LEFT", customX, "RIGHT", 28, 0)
customY:SetAutoFocus(false)
customY:SetMaxLetters(8)
customY:SetFontObject("GameFontHighlightSmall")
customY:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
local xCaption = customPage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
xCaption:SetPoint("RIGHT", customX, "LEFT", -4, 0)
xCaption:SetText("X")
local yCaption = customPage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
yCaption:SetPoint("RIGHT", customY, "LEFT", -4, 0)
yCaption:SetText("Y")
local customAdd = CreateFrame("Button", nil, customPage, "UIPanelButtonTemplate")
customAdd:SetSize(64, 22)
customAdd:SetPoint("TOPRIGHT", -8, -36)
customAdd:SetText("Add")
local customDesc = CreateFrame("EditBox", nil, customPage, "InputBoxTemplate")
customDesc:SetHeight(20)
customDesc:SetPoint("LEFT", customY, "RIGHT", 12, 0)
customDesc:SetPoint("RIGHT", customAdd, "LEFT", -8, 0)
customDesc:SetAutoFocus(false)
customDesc:SetMaxLetters(80)
customDesc:SetFontObject("GameFontHighlightSmall")
customDesc:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
local customDescHint = customDesc:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
customDescHint:SetPoint("LEFT", 6, 0)
customDescHint:SetText("Description")
local function paintDescHint()
    customDescHint:SetShown(customDesc:GetText() == "" and not customDesc:HasFocus())
end
customDesc:SetScript("OnEditFocusGained", function() customDescHint:Hide() end)
customDesc:SetScript("OnEditFocusLost", paintDescHint)
customDesc:SetScript("OnTextChanged", paintDescHint)
local customCancel = CreateFrame("Button", nil, customPage, "UIPanelButtonTemplate")
customCancel:SetSize(64, 20)
customCancel:SetPoint("TOPRIGHT", -8, 0)
customCancel:SetText("Cancel")
customCancel:Hide()
local customStatus = customPage:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
customStatus:SetPoint("TOPLEFT", 8, -60)
customStatus:SetPoint("RIGHT", customPage, "RIGHT", -8, 0)
customStatus:SetJustifyH("LEFT")
customStatus:SetText("")
local customScroll = scroller(customPage, "ClearTheLogCustomScroll", 0, -80, -18, 0)

local logSearch = CreateFrame("EditBox", nil, quests, "InputBoxTemplate")
logSearch:SetHeight(20)
logSearch:SetPoint("TOPLEFT", 28, -98)
logSearch:SetPoint("TOPRIGHT", quests, "TOPRIGHT", -28, -98)
logSearch:SetAutoFocus(false)
logSearch:SetFontObject("GameFontHighlightSmall")
logSearch:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
logSearch:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
local logSearchHint = logSearch:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
logSearchHint:SetPoint("LEFT", 6, 0)
logSearchHint:SetText("At least 3 characters")
logSearch:SetScript("OnEditFocusGained", function() logSearchHint:Hide() end)
logSearch:SetScript("OnEditFocusLost", function()
    logSearchHint:SetShown(logSearch:GetText() == "")
end)
logSearch:SetScript("OnTextChanged", function(self)
    local nextQuery = ns.SearchText(self:GetText())
    if nextQuery == logQuery then return end
    logQuery = nextQuery
    if ns.RenderQuests then ns.RenderQuests(ns.lastPlan, ns.lastErr) end
end)

local questHint = quests:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
questHint:SetPoint("TOPLEFT", 24, -124)
questHint:SetPoint("RIGHT", quests, "RIGHT", -24, 0)
questHint:SetJustifyH("LEFT")
questHint:SetWordWrap(true)
questHint:SetText("Check a quest to put it in the guide. Toggle all turns every later quest in its chain on or off.")

local questScroll = scroller(quests, "ClearTheLogQuestScroll", 16, -168, -34, 36)
local questStatus = quests:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
questStatus:SetPoint("BOTTOMLEFT", 24, 16)
questStatus:SetPoint("RIGHT", quests, "RIGHT", -24, 0)
questStatus:SetJustifyH("LEFT")

local layoutTabs

local function showPlanPage(name, reread)
    planPage = name
    local log = name == "Log"
    local books = name == "Library Books (wip)"
    local catalog = name == "Quests" or books
    local route = name == "Current Route"
    local utility = name == "Utility"
    local custom = name == "Custom"
    addAll:SetShown(log)
    logSearch:SetShown(log)
    if not log then logSearch:ClearFocus() end
    logSearchHint:SetShown(log and logSearch:GetText() == "" and not logSearch:HasFocus())
    questHint:SetShown(log)
    questScroll:SetShown(log)
    questStatus:SetShown(log)
    routePage:SetShown(route)
    utilityPage:SetShown(utility)
    if not utility then utilitySearch:ClearFocus() end
    utilitySearchHint:SetShown(utility and utilitySearch:GetText() == "" and not utilitySearch:HasFocus())
    customPage:SetShown(custom)
    if not custom then
        if customX.ClearFocus then customX:ClearFocus() end
        if customY.ClearFocus then customY:ClearFocus() end
        if customDesc.ClearFocus then customDesc:ClearFocus() end
    end
    if ns.SetCatalogShown then ns.SetCatalogShown(catalog, books) end
    if catalog and ns.StartCatalog then ns.StartCatalog() end
    if name == "Log" then
        if ns.RenderQuests and (ns.lastPlan or ns.lastErr) then
            ns.RenderQuests(ns.lastPlan, ns.lastErr)
        end
        if reread and ns.RequestRefresh then ns.RequestRefresh("log") end
    end
    if catalog and ns.RenderCatalog then ns.RenderCatalog() end
    if route and ns.RenderRoute then ns.RenderRoute(ns.lastPlan, ns.lastErr) end
    if utility and ns.RenderUtility then ns.RenderUtility() end
    if custom and ns.RenderCustom then ns.RenderCustom() end
    if layoutTabs then layoutTabs() end
    for _, button in ipairs(planTabButtons) do
        local font = button.GetFontString and button:GetFontString() or nil
        if font then
            if button.page == name then
                font:SetTextColor(1, 0.82, 0)
            else
                font:SetTextColor(0.7, 0.7, 0.7)
            end
        end
    end
end

local function parseCoord(text)
    if type(text) ~= "string" then return nil end
    text = text:gsub(",", ".")
    local number = tonumber((text:match("^%s*(.-)%s*$")) or "")
    if type(number) ~= "number" or number < 0 or number > 100 then return nil end
    return number
end

local function formatCoord(number)
    if type(number) ~= "number" then return "" end
    local text = string.format("%.2f", number)
    text = text:gsub("0+$", ""):gsub("%.$", "")
    return text
end

local function selectedZoneText()
    local name = "Pick a zone."
    if type(customAreaId) == "number" and type(ns.ZoneName) == "function" then
        local zone = ns.ZoneName(customAreaId)
        if type(zone) == "string" and zone ~= "" and zone ~= "No zone" then name = zone end
    end
    if customEditId then return "Editing: " .. name end
    return name
end

local function paintCustomForm()
    local text = selectedZoneText()
    if customZoneSelect.OverrideText then
        customZoneSelect:OverrideText(text)
    elseif customZoneSelect.SetText then
        customZoneSelect:SetText(text)
    end
    customAdd:SetText(customEditId and "Save" or "Add")
    customCancel:SetShown(customEditId ~= nil)
end

function customZoneSelect.ApplyPlayerZone(self)
    if self.zoneTouched or customEditId then return end
    if type(ns.PlayerLocation) ~= "function" or type(ns.ListedZone) ~= "function" then return end
    if type(ns.CustomZoneGroups) ~= "function" then return end
    local location = ns.PlayerLocation()
    local areaId = type(location) == "table" and location.areaId or nil
    if type(areaId) ~= "number" then return end
    local listed = ns.ListedZone(areaId, ns.CustomZoneGroups())
    if type(listed) ~= "number" or listed == customAreaId then return end
    customAreaId = listed
end

customPage:RegisterEvent("ZONE_CHANGED")
customPage:RegisterEvent("ZONE_CHANGED_INDOORS")
customPage:RegisterEvent("ZONE_CHANGED_NEW_AREA")
customPage:SetScript("OnEvent", function()
    if customPage:IsShown() and ns.RenderCustom then ns.RenderCustom() end
end)

local function clearCustomEdit()
    customEditId = nil
    customX:SetText("")
    customY:SetText("")
    customDesc:SetText("")
    customStatus:SetText("")
    paintCustomForm()
end

local function editCustom(id)
    local db = ns.ready and ns.CharDB() or nil
    local entry = db and type(db.custom) == "table" and db.custom[id] or nil
    if type(entry) ~= "table" then return end
    customEditId = id
    customZoneSelect.zoneTouched = true
    customAreaId = entry.areaId
    customX:SetText(formatCoord(entry.x))
    customY:SetText(formatCoord(entry.y))
    customDesc:SetText(type(entry.text) == "string" and entry.text or "")
    customStatus:SetText("")
    paintCustomForm()
    showPlanPage("Custom")
end

local function commitCustom()
    local x = parseCoord(customX:GetText())
    local y = parseCoord(customY:GetText())
    local text = customDesc:GetText() or ""
    text = text:match("^%s*(.-)%s*$") or ""
    if type(customAreaId) ~= "number" then
        customStatus:SetText("Pick a zone first.")
        return
    end
    if not x or not y then
        customStatus:SetText("Enter X and Y from 0 to 100.")
        return
    end
    if text == "" then
        customStatus:SetText("Enter a short description.")
        return
    end
    local saved
    if customEditId then
        saved = ns.UpdateCustom and ns.UpdateCustom(customEditId, customAreaId, x, y, text)
    else
        saved = ns.AddCustom and ns.AddCustom(customAreaId, x, y, text)
    end
    if not saved then
        customStatus:SetText("That step could not be saved.")
        return
    end
    customZoneSelect.zoneTouched = true
    customEditId = nil
    customX:SetText("")
    customY:SetText("")
    customDesc:SetText("")
    customStatus:SetText("")
    paintCustomForm()
end

customAdd:SetScript("OnClick", commitCustom)
customDesc:SetScript("OnEnterPressed", commitCustom)
customCancel:SetScript("OnClick", function()
    clearCustomEdit()
    if ns.RenderCustom then ns.RenderCustom() end
end)

local TAB_SHORT = {
    ["Current Route"] = { "Route", 64 },
    Log = { "Log", 44 },
    Quests = { "Quests", 70 },
    ["Library Books (wip)"] = { "Books", 60 },
    Utility = { "Util", 52 },
    Custom = { "Custom", 70 },
}

layoutTabs = function()
    local width = quests:GetWidth() or 560
    local x = 24
    -- Only as many names are shortened as the window needs, from the left.
    local need = 2 * x - 6
    for _, button in ipairs(planTabButtons) do need = need + button.fullWidth + 6 end
    for _, button in ipairs(planTabButtons) do
        local active = button.page == planPage
        local short = TAB_SHORT[button.page]
        local compact = need > width and not active and short and short[2] < button.fullWidth
        local label = compact and short[1] or button.page
        local buttonWidth = compact and short[2] or button.fullWidth
        need = need - button.fullWidth + buttonWidth
        button:SetText(label)
        button:SetWidth(buttonWidth)
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", x, -40)
        x = x + buttonWidth + 6
    end
end

for _, tab in ipairs({
    { "Current Route", 124 },
    { "Log", 52 },
    { "Quests", 70 },
    { "Library Books (wip)", 146 },
    { "Utility", 70 },
    { "Custom", 70 },
}) do
    local name, width = tab[1], tab[2]
    local button = CreateFrame("Button", nil, quests, "UIPanelButtonTemplate")
    button:SetSize(width, 22)
    button:SetText(name)
    button.page = name
    button.fullWidth = width
    button:SetScript("OnClick", function() showPlanPage(name, true) end)
    planTabButtons[#planTabButtons + 1] = button
end
quests:SetScript("OnSizeChanged", function() layoutTabs() end)
showPlanPage("Log")
local questRows = {}
local questHeaders = {}
local questEmpty = questScroll.child:CreateFontString(nil, "ARTWORK", "GameFontDisable")
questEmpty:SetPoint("TOPLEFT", questScroll.child, "TOPLEFT", 4, 0)
questEmpty:SetJustifyH("LEFT")
questEmpty:Hide()

local ROW_CHAIN = 24
local chainRows = {}
-- Nil means expanded. False means the player collapsed this chain.
local openChains = {}

local function chainExpanded(questId)
    return openChains[questId] ~= false
end

local function addArea(questId)
    if not ns.ObjectiveZoneLabel then return end
    local zone = ns.ObjectiveZoneLabel(questId)
    if type(zone) ~= "string" or zone == "" or zone == "No zone" then return end
    GameTooltip:AddLine("Area: " .. zone, 0.8, 0.85, 1, true)
end

local buildingQuestTip = false

local function showQuestTip(row, owner)
    if not row or not row.questId or buildingQuestTip then return end
    if ns.QuestBlurb then ns.QuestBlurb(row.questId) end
    ns.KeepQuestTip(row.questId, function()
        showQuestTip(row, owner)
    end)
    buildingQuestTip = true
    GameTooltip:SetOwner(owner or row, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.tipName or "Quest", 1, 0.82, 0)
    if row.chainText then GameTooltip:AddLine(row.chainText, 1, 0.82, 0) end
    ns.AddQuestDetails(row.questId, row.objectives)
    if row.known == false then GameTooltip:AddLine("Not in QuestieDB.", 0.8, 0.8, 0.8) end
    if row.pending then
        GameTooltip:AddLine("Accept this quest to continue the chain.", 1, 0.35, 0.35, true)
        GameTooltip:AddLine("Uncheck to remove this chain from the guide and the quest list.", 0.7, 0.7, 0.7, true)
    end
    if row.chainText then
        GameTooltip:AddLine("Expand the chain to choose follow-ups.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
    buildingQuestTip = false
end

local function showChainTip(row, owner)
    if not row or not row.memberId or buildingQuestTip then return end
    if ns.QuestBlurb then ns.QuestBlurb(row.memberId) end
    ns.KeepQuestTip(row.memberId, function()
        showChainTip(row, owner)
    end)
    buildingQuestTip = true
    GameTooltip:SetOwner(owner or row, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.tipName or "Quest", 1, 0.82, 0)
    if type(row.level) == "number" and row.level > 0 and type(ns.LevelTone) == "function" then
        local r, g, b = ns.LevelTone(row.level)
        if r then GameTooltip:AddLine("Level " .. row.level, r, g, b) end
    end
    ns.AddQuestDetails(row.memberId, questObjectives(row.memberId))
    if row.role == "followup" then
        if row.included then
            GameTooltip:AddLine("Uncheck to drop this quest and every quest after it.", 0.8, 0.8, 0.8, true)
        else
            GameTooltip:AddLine("Check to include every quest through this one.", 0.8, 0.8, 0.8, true)
        end
    elseif row.role == "current" then
        if row.pendingAccept then
            GameTooltip:AddLine("Accept this quest to continue the chain.", 1, 0.35, 0.35, true)
        else
            GameTooltip:AddLine("This is the quest in your log.", 0.8, 0.8, 0.8, true)
        end
    else
        GameTooltip:AddLine("Earlier in the chain.", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
    buildingQuestTip = false
end

-- Quests outside this chain that unlock it, and how far each one is.
function ns.AddQuestNeeds(questId)
    if type(ns.OutsideNeeds) ~= "function" then return end
    if ns.IsQuestDone(questId) or (type(ns.liveQuestIds) == "table" and ns.liveQuestIds[questId]) then return end
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(questId) or nil
    local needs = ns.OutsideNeeds(questId, chain and chain.ids or { questId })
    if #needs == 0 then return end
    GameTooltip:AddLine("Unlocked by:", 1, 0.82, 0)
    for _, need in ipairs(needs) do
        local names = {}
        for index, id in ipairs(need.ids) do
            if index > 3 then
                names[#names + 1] = (#need.ids - 3) .. " more"
                break
            end
            names[#names + 1] = ns.QuestName(id) or ("Quest " .. id)
        end
        local text = table.concat(names, " or ")
        if need.active then text = text .. " (accepted)" end
        if need.state == "done" then
            GameTooltip:AddLine("- " .. text .. ": done", 0.25, 0.75, 0.25, true)
        elseif need.state == "planned" then
            GameTooltip:AddLine("- " .. text .. ": comes first in your guide", 1, 0.82, 0, true)
        else
            GameTooltip:AddLine("- " .. text .. ": not done and not in your guide", 1, 0.35, 0.35, true)
        end
    end
end

function ns.AddQuestDetails(questId, objectives)
    if type(questId) ~= "number" then return end
    addQuestBody(questId, objectives)
    addContacts(questId)
    addArea(questId)
    addQuestKind(questId)
    if type(ns.QuestLevelLocked) == "function" and ns.QuestLevelLocked(questId) then
        local required = ns.QuestRequiredLevel and ns.QuestRequiredLevel(questId)
        if type(required) == "number" then
            GameTooltip:AddLine("Needs level " .. required .. " to accept.", 1, 0.5, 0.25, true)
        end
    end
    ns.AddQuestNeeds(questId)
end

function ns.KeepQuestTip(questId, rebuild)
    ns.tipQuestId = questId
    ns.tipRebuild = rebuild
end

function ns.ReleaseQuestTip()
    ns.tipQuestId = nil
    ns.tipRebuild = nil
    GameTooltip:Hide()
end

local function hideQuestTip()
    ns.ReleaseQuestTip()
end

local function paintExpand(button, open)
    local base = open and "Interface\\Buttons\\UI-MinusButton-" or "Interface\\Buttons\\UI-PlusButton-"
    button:SetNormalTexture(base .. "UP")
    button:SetPushedTexture(base .. "DOWN")
    button:SetHighlightTexture("Interface\\Buttons\\UI-PlusButton-Hilight")
end

local function chainMemberText(member, finished, accepting)
    local tone = CHAIN_NEXT
    if accepting and member.role == "current" then
        tone = CHAIN_ACCEPT
    elseif member.role == "current" then
        tone = CHAIN_CURRENT
    elseif finished then
        tone = CHAIN_DONE
    end
    return member.index .. ".  " .. levelPrefix(member.level, member.id) .. tone .. (member.name or "Quest") .. "|r"
end

local function tintCheck(check, r, g, b)
    for _, name in ipairs({ "GetNormalTexture", "GetPushedTexture", "GetCheckedTexture" }) do
        local getter = check[name]
        local texture = type(getter) == "function" and getter(check) or nil
        if texture and texture.SetVertexColor then texture:SetVertexColor(r, g, b) end
    end
end

local function chainMemberRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_CHAIN)

    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.82, 0, 0.06)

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
    row.check:SetScript("OnClick", function(self)
        if silent or row.done or row.role ~= "followup" or not row.logQuestId or not row.memberId then
            if row.role == "current" then
                self:SetChecked(row.parentIncluded and true or false)
            else
                self:SetChecked(row.done and true or false)
            end
            return
        end
        if ns.AdjustChain then ns.AdjustChain(row.logQuestId, row.memberId) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.check:SetScript("OnEnter", function(self)
        showChainTip(row, self)
    end)
    row.check:SetScript("OnLeave", hideQuestTip)

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    row.name:SetJustifyH("LEFT")
    clip(row.name)

    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
    row.hit:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 0)
    row.hit:SetScript("OnClick", function()
        if silent or row.role ~= "followup" then return end
        row.check:Click()
    end)
    row.hit:SetScript("OnEnter", function()
        row.check:GetScript("OnEnter")(row.check)
    end)
    row.hit:SetScript("OnLeave", hideQuestTip)
    return row
end

local function questRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_QUEST)
    row:EnableMouse(true)
    row:SetScript("OnEnter", function() showQuestTip(row, row) end)
    row:SetScript("OnLeave", hideQuestTip)

    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 1, 1, 0.04)

    row.check = CreateFrame("CheckButton", nil, row)
    row.check:SetSize(24, 24)
    row.check:SetPoint("LEFT", 2, 0)
    styleCheck(row.check)
    row.check:SetScript("OnClick", function(self)
        if silent or not row.questId then return end
        local on = self:GetChecked() and true or false
        if row.pending and not on and type(ns.DropQuestLine) == "function" then
            ns.DropQuestLine(row.questId)
            return
        end
        ns.SetIncluded(row.questId, on)
        ns.RequestRefresh("manual")
    end)
    row.check:SetScript("OnEnter", function(self)
        showQuestTip(row, self)
    end)
    row.check:SetScript("OnLeave", hideQuestTip)

    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("RIGHT", -6, 0)
    row.expand:SetScript("OnClick", function()
        if silent or not row.questId then return end
        if logQuery:match("%S") then return end
        if chainExpanded(row.questId) then
            openChains[row.questId] = false
        else
            openChains[row.questId] = nil
        end
        if ns.RenderQuests then ns.RenderQuests(ns.lastPlan, ns.lastErr) end
    end)
    row.expand:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(chainExpanded(row.questId) and "Hide chain" or "Show chain", 1, 0.82, 0)
        GameTooltip:AddLine("Opens every quest in this chain. Check the follow-ups you want in the route.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.expand:SetScript("OnLeave", hideQuestTip)
    paintExpand(row.expand, false)
    row.expand:Hide()

    row.chainLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.chainLabel:SetPoint("RIGHT", row.expand, "LEFT", -2, 0)
    row.chainLabel:SetWidth(48)
    row.chainLabel:SetJustifyH("RIGHT")
    row.chainLabel:Hide()

    row.toggleAll = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.toggleAll:SetSize(100, 20)
    row.toggleAll:SetPoint("RIGHT", row.chainLabel, "LEFT", -4, 0)
    row.toggleAll:SetText("Toggle all")
    local toggleLabel = row.toggleAll:GetFontString()
    if toggleLabel then toggleLabel:SetFontObject("GameFontHighlightSmall") end
    row.toggleAll:SetScript("OnClick", function()
        if silent or not row.questId then return end
        if ns.ToggleChainFollowups then ns.ToggleChainFollowups(row.questId) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.toggleAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Toggle all", 1, 0.82, 0)
        local chain = ns.ChainInfo and row.questId and ns.ChainInfo(row.questId)
        local hasLater = chain and type(chain.index) == "number" and type(chain.total) == "number" and chain.index < chain.total
        if not hasLater then
            GameTooltip:AddLine("This quest has no later quests.", 1, 1, 1, true)
        else
            local allOn = ns.AllFollowupsIncluded and ns.AllFollowupsIncluded(row.questId)
            if allOn then
                GameTooltip:AddLine("Turns off every later quest in this chain.", 1, 1, 1, true)
            else
                GameTooltip:AddLine("Turns on every later quest in this chain.", 1, 1, 1, true)
            end
            GameTooltip:AddLine("The quest in your log stays as it is.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    row.toggleAll:SetScript("OnLeave", hideQuestTip)
    row.toggleAll:Hide()

    row.acceptOnly = CreateFrame("CheckButton", nil, row)
    row.acceptOnly:SetSize(18, 18)
    row.acceptOnly:SetPoint("RIGHT", row.toggleAll, "LEFT", -2, 0)
    styleCheck(row.acceptOnly)
    row.acceptOnly:SetScript("OnClick", function(self)
        if silent or row.acceptOnlyLock or not row.questId then return end
        if ns.SetAcceptOnly then ns.SetAcceptOnly(row.questId, self:GetChecked() and true or false) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.acceptOnly:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Accept only", 1, 0.82, 0)
        GameTooltip:AddLine("The last quest included is accepted, and its objectives are left out.", 1, 1, 1, true)
        GameTooltip:AddLine("Quests before that one are still completed. Including a later quest moves this there.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("If that quest is already in your log, the guide leaves it out until you clear this.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    row.acceptOnly:SetScript("OnLeave", hideQuestTip)
    row.acceptOnly:Hide()

    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    clip(row.name)

    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
    row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)
    row.hit:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.hit:SetScript("OnClick", function()
        if silent or not row.questId then return end
        if row.pending and ns.IsIncluded(row.questId) and type(ns.DropQuestLine) == "function" then
            ns.DropQuestLine(row.questId)
            return
        end
        ns.SetIncluded(row.questId, not ns.IsIncluded(row.questId))
        ns.RequestRefresh("manual")
    end)
    row.hit:SetScript("OnEnter", function()
        showQuestTip(row, row.hit)
    end)
    row.hit:SetScript("OnLeave", hideQuestTip)
    return row
end

local function grouped(quests)
    local order, buckets = {}, {}
    for _, quest in ipairs(quests or {}) do
        local zone = quest.zone or "No zone"
        if zone == "" then zone = "No zone" end
        if not buckets[zone] then
            buckets[zone] = {}
            order[#order + 1] = zone
        end
        local list = buckets[zone]
        list[#list + 1] = quest
    end
    table.sort(order, function(a, b)
        if a == b then return false end
        if a == "No zone" then return false end
        if b == "No zone" then return true end
        return a < b
    end)
    local groups = {}
    for _, zone in ipairs(order) do
        local list = buckets[zone]
        table.sort(list, function(a, b)
            local left, right = a.level or 0, b.level or 0
            if left ~= right then return left < right end
            return (a.name or "") < (b.name or "")
        end)
        groups[#groups + 1] = { zone = zone, quests = list }
    end
    return groups
end

local function logQuestMatches(quest)
    local names = { quest.name }
    local ids = { quest.id }
    local chain = quest.chain
    if type(chain) == "table" and type(chain.ids) == "table" then
        for _, id in ipairs(chain.ids) do
            ids[#ids + 1] = id
            if type(ns.QuestName) == "function" then
                local name = ns.QuestName(id)
                if type(name) == "string" and name ~= "" then names[#names + 1] = name end
            end
        end
    end
    if type(ns.CatalogMatch) ~= "function" then return true end
    return ns.CatalogMatch(logQuery, names, ids, quest.zone)
end

local function fillQuests(plan)
    local list = plan and plan.quests or {}
    local searching = logQuery:match("%S") ~= nil
    local shownList = list
    if searching then
        shownList = {}
        for _, quest in ipairs(list) do
            if logQuestMatches(quest) then shownList[#shownList + 1] = quest end
        end
    end
    local groups = grouped(shownList)
    local y, usedRows, usedHeaders, usedChain = 0, 0, 0, 0
    local child = questScroll.child

    if #list == 0 then
        questEmpty:SetText(plan and "No quests in the log." or (ns.lastErr or ""))
        questEmpty:Show()
        y = 24
    elseif #shownList == 0 then
        questEmpty:SetText("No quests match.")
        questEmpty:Show()
        y = 24
    else
        questEmpty:Hide()
    end

    for index, group in ipairs(groups) do
        if index > 1 then y = y + ZONE_GAP end
        usedHeaders = usedHeaders + 1
        local header = questHeaders[usedHeaders]
        if not header then
            header = child:CreateFontString(nil, "ARTWORK", "GameFontNormal")
            header:SetJustifyH("LEFT")
            questHeaders[usedHeaders] = header
        end
        header:ClearAllPoints()
        header:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -y)
        header:SetPoint("RIGHT", child, "RIGHT", -8, 0)
        header:SetText(group.zone)
        header:Show()
        y = y + ZONE_HEADER

        for _, quest in ipairs(group.quests) do
            usedRows = usedRows + 1
            local row = questRows[usedRows]
            if not row then
                row = questRow(child)
                questRows[usedRows] = row
            end
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
            row:Show()
            row.questId = quest.id
            row.pending = quest.pending and true or false
            row.known = quest.known
            row.dungeon = quest.dungeon
            row.tipName = quest.name
            row.objectives = quest.objectives
            row.shade:SetShown(usedRows % 2 == 0)

            local chain = quest.chain
            local opened = chain and (searching or chainExpanded(quest.id)) or false
            row.chainText = chain and string.format("Chain %d/%d", chain.index, chain.total) or nil
            if chain then
                row.expand:Show()
                paintExpand(row.expand, opened)
                row.chainLabel:SetText(string.format("%d/%d", chain.index, chain.total))
                row.chainLabel:Show()
                if quest.included then
                    row.chainLabel:SetTextColor(1, 0.82, 0)
                else
                    row.chainLabel:SetTextColor(0.45, 0.45, 0.45)
                end
            else
                row.expand:Hide()
                row.chainLabel:SetText("")
                row.chainLabel:Hide()
                openChains[quest.id] = nil
            end

            local armed = ns.AcceptOnlyArmed and ns.AcceptOnlyArmed(quest.id) or false
            row.name:ClearAllPoints()
            row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
            row.hit:ClearAllPoints()
            row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
            row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)
            row.toggleAll:ClearAllPoints()
            row.acceptOnly:ClearAllPoints()
            row.toggleAll:Show()
            row.acceptOnly:Show()
            row.acceptOnlyLock = true
            row.acceptOnly:SetChecked(armed and true or false)
            row.acceptOnlyLock = false
            if chain then
                row.toggleAll:SetPoint("RIGHT", row.chainLabel, "LEFT", -4, 0)
            else
                row.toggleAll:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            end
            row.acceptOnly:SetPoint("RIGHT", row.toggleAll, "LEFT", -2, 0)
            row.name:SetPoint("RIGHT", row.acceptOnly, "LEFT", -4, 0)
            row.hit:SetPoint("RIGHT", row.acceptOnly, "LEFT", -2, 0)
            local ready = (quest.complete and not quest.pending) and "  |cff40ff40- done -|r" or ""
            local titleColor = quest.pending and CHAIN_ACCEPT or "|cffffffff"
            row.name:SetTextColor(1, 1, 1)
            row.name:SetAlpha(1)
            row.name:SetText(levelPrefix(quest.level, quest.id) .. titleColor .. (quest.name or "Quest") .. "|r" .. ready)
            row.check:SetChecked(quest.included and true or false)
            y = y + ROW_QUEST

            if opened then
                local view = ns.ChainView and ns.ChainView(quest.id)
                for _, member in ipairs(view and view.members or {}) do
                    usedChain = usedChain + 1
                    local childRow = chainRows[usedChain]
                    if not childRow then
                        childRow = chainMemberRow(child)
                        chainRows[usedChain] = childRow
                    end
                    childRow:ClearAllPoints()
                    childRow:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
                    childRow:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
                    childRow:Show()
                    childRow.logQuestId = quest.id
                    childRow.memberId = member.id
                    childRow.role = member.role
                    childRow.pendingAccept = quest.pending and member.role == "current" or false
                    childRow.parentIncluded = quest.included and true or false
                    childRow.included = member.included and true or false
                    childRow.level = member.level
                    childRow.dungeon = member.dungeon
                    childRow.tipName = member.name
                    local finished = member.role == "past"
                    if not finished and member.role ~= "current" and ns.IsQuestDone and ns.IsQuestDone(member.id) then
                        finished = true
                    end
                    childRow.done = finished
                    childRow.name:SetTextColor(1, 1, 1)
                    childRow.name:SetText(chainMemberText(member, finished, childRow.pendingAccept))
                    if member.role == "current" then
                        childRow.check:Enable()
                        childRow.check:SetChecked(quest.included and true or false)
                        childRow.check:Disable()
                        childRow.check:SetAlpha(1)
                        tintCheck(childRow.check, 1, 1, 1)
                    elseif finished then
                        childRow.check:Disable()
                        childRow.check:SetAlpha(1)
                        tintCheck(childRow.check, 0.55, 0.55, 0.55)
                        childRow.check:SetChecked(true)
                    else
                        childRow.check:Enable()
                        childRow.check:SetAlpha(1)
                        tintCheck(childRow.check, 1, 1, 1)
                        childRow.check:SetChecked(member.included and true or false)
                    end
                    y = y + ROW_CHAIN
                end
            end
        end
    end

    for index = usedHeaders + 1, #questHeaders do questHeaders[index]:Hide() end
    for index = usedRows + 1, #questRows do questRows[index]:Hide() end
    for index = usedChain + 1, #chainRows do chainRows[index]:Hide() end
    fit(questScroll, math.max(y, 1))

    local included = 0
    for _, quest in ipairs(list) do
        if quest.included then included = included + 1 end
    end
    if plan then
        questStatus:SetText(string.format("%d of %d quests in the guide", included, #list))
    else
        questStatus:SetText("")
    end
end

function ns.RenderQuests(plan, err)
    silent = true
    fillQuests(plan)
    if err and err ~= "" and (not plan) then
        questStatus:SetText(err)
    end
    silent = false
end

local routeRows = {}
local routeMembers = {}
local routeHeaders = {}
local routeVisits = {}
local routeEmpty = routeScroll.child:CreateFontString(nil, "ARTWORK", "GameFontDisable")
routeEmpty:SetPoint("TOPLEFT", routeScroll.child, "TOPLEFT", 4, 0)
routeEmpty:SetJustifyH("LEFT")
routeEmpty:Hide()

local utilitySelects = {}
local utilityEmpty = utilityScroll.child:CreateFontString(nil, "ARTWORK", "GameFontDisable")
utilityEmpty:SetPoint("TOPLEFT", utilityScroll.child, "TOPLEFT", 4, 0)
utilityEmpty:SetJustifyH("LEFT")
utilityEmpty:Hide()

local customSteps = {}
local customLines = {}

local function hideRest(pool, used)
    for index = used + 1, #pool do pool[index]:Hide() end
end

local function smallText(button)
    local font = button.GetFontString and button:GetFontString() or nil
    if font then font:SetFontObject("GameFontHighlightSmall") end
end

do
    local child = routeScroll.child
    local row = CreateFrame("Frame", nil, child)
    row:SetHeight(26)
    row:Hide()
    local name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    name:SetPoint("LEFT", 12, 0)
    name:SetJustifyH("LEFT")
    local remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    remove:SetSize(64, 18)
    remove:SetPoint("RIGHT", -4, 0)
    remove:SetText("Remove")
    smallText(remove)
    name:SetPoint("RIGHT", remove, "LEFT", -6, 0)
    remove:SetScript("OnClick", function()
        if silent or not ns.SetGuideStart then return end
        ns.SetGuideStart(nil)
    end)
    remove:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove start", 1, 0.82, 0)
        GameTooltip:AddLine("The guide no longer starts at this step.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    remove:SetScript("OnLeave", function() GameTooltip:Hide() end)
    routePage.startRow = row
    routePage.startName = name
end

local function takeLine(pool, used, parent, y, indent, text, fontObject)
    used = used + 1
    local line = pool[used]
    if not line then
        line = parent:CreateFontString(nil, "ARTWORK", fontObject or "GameFontNormal")
        line:SetJustifyH("LEFT")
        pool[used] = line
    end
    if fontObject and line.SetFontObject then line:SetFontObject(fontObject) end
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", parent, "TOPLEFT", indent, -y)
    line:SetPoint("RIGHT", parent, "RIGHT", -8, 0)
    line:SetText(text)
    line:Show()
    return used
end

local function chainIdsOf(root)
    local chain = type(ns.ChainInfo) == "function" and ns.ChainInfo(root) or nil
    if chain and type(chain.ids) == "table" and #chain.ids > 0 then return chain.ids end
    return { root }
end

local function memberRootMap()
    local map = {}
    if type(ns.PickedRoots) ~= "function" then return map end
    for _, root in ipairs(ns.PickedRoots()) do
        map[root] = root
        for _, id in ipairs(chainIdsOf(root)) do map[id] = root end
    end
    return map
end

local function areaZoneName(areaId)
    if type(ns.ZoneName) ~= "function" then return nil end
    local name = ns.ZoneName(areaId)
    if type(name) == "string" and name ~= "" and name ~= "No zone" then return name end
    return nil
end

local function questZoneName(questId)
    if type(ns.QuestNumber) == "function" then
        local area = ns.QuestNumber(questId, "zoneOrSort")
        local name = areaZoneName(area)
        if name then return name end
    end
    return "No zone"
end

local function firstOpenId(ids)
    for index, id in ipairs(ids) do
        if not (type(ns.IsQuestDone) == "function" and ns.IsQuestDone(id)) then
            return id, index
        end
    end
    return ids[#ids], #ids
end

local function dropRouteQuest(row)
    if row.mode == "pick" then
        if ns.SetPicked then ns.SetPicked(row.anchor or row.questId, false) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
        return
    end
    if row.pending and type(ns.DropQuestLine) == "function" and ns.IsIncluded(row.questId) then
        ns.DropQuestLine(row.questId)
        return
    end
    if ns.SetIncluded then ns.SetIncluded(row.questId, false) end
    if ns.RequestRefresh then ns.RequestRefresh("manual") end
end

local function routeQuestRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_QUEST)
    row:EnableMouse(true)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 1, 1, 0.04)
    row.check = CreateFrame("CheckButton", nil, row)
    row.check:SetSize(24, 24)
    row.check:SetPoint("LEFT", 2, 0)
    styleCheck(row.check)
    row.check:SetScript("OnClick", function(self)
        if silent or not row.questId then return end
        if self:GetChecked() then return end
        dropRouteQuest(row)
    end)
    row.expand = CreateFrame("Button", nil, row)
    row.expand:SetSize(18, 18)
    row.expand:SetPoint("RIGHT", -6, 0)
    row.expand:SetScript("OnClick", function()
        if silent or not row.openKey then return end
        if routeOpen[row.openKey] == false then
            routeOpen[row.openKey] = nil
        else
            routeOpen[row.openKey] = false
        end
        if ns.RenderRoute then ns.RenderRoute(ns.lastPlan, ns.lastErr) end
    end)
    paintExpand(row.expand, false)
    row.chainLabel = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.chainLabel:SetPoint("RIGHT", row.expand, "LEFT", -2, 0)
    row.chainLabel:SetWidth(48)
    row.chainLabel:SetJustifyH("RIGHT")
    row.acceptOnly = CreateFrame("CheckButton", nil, row)
    row.acceptOnly:SetSize(18, 18)
    styleCheck(row.acceptOnly)
    row.acceptOnly:SetScript("OnClick", function(self)
        if silent or row.acceptOnlyLock then return end
        local anchor = row.anchor or row.questId
        if type(anchor) ~= "number" then return end
        local on = self:GetChecked() and true or false
        if row.mode == "pick" and type(ns.CatalogSetAcceptOnly) == "function" then
            ns.CatalogSetAcceptOnly(anchor, on)
        elseif type(ns.SetAcceptOnly) == "function" then
            ns.SetAcceptOnly(anchor, on)
        end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.acceptOnly:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Accept only", 1, 0.82, 0)
        GameTooltip:AddLine("The last quest included is accepted, and its objectives are left out.", 1, 1, 1, true)
        GameTooltip:AddLine("Quests before that one are still completed. Including a later quest moves this there.", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("If that quest is already in your log, the guide leaves it out until you clear this.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    row.acceptOnly:SetScript("OnLeave", hideQuestTip)
    row.acceptOnly:Hide()
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    clip(row.name)
    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
    row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)
    row.hit:SetScript("OnClick", function()
        if silent or not row.questId then return end
        dropRouteQuest(row)
    end)
    local function enter(owner)
        if row.mode == "log" then
            showQuestTip(row, owner)
            return
        end
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(row.tipName or "Quest", 1, 0.82, 0)
        if row.chainText then GameTooltip:AddLine(row.chainText, 1, 0.82, 0) end
        GameTooltip:AddLine("Uncheck to take this chain out of the guide.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end
    row:SetScript("OnEnter", function() enter(row) end)
    row:SetScript("OnLeave", hideQuestTip)
    row.check:SetScript("OnEnter", function(self) enter(self) end)
    row.check:SetScript("OnLeave", hideQuestTip)
    row.hit:SetScript("OnEnter", function() enter(row.hit) end)
    row.hit:SetScript("OnLeave", hideQuestTip)
    return row
end

local function routeMemberRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_CHAIN)
    row.shade = row:CreateTexture(nil, "BACKGROUND")
    row.shade:SetAllPoints()
    row.shade:SetColorTexture(1, 0.82, 0, 0.06)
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
    row.check:SetScript("OnClick", function(self)
        if silent or row.done or row.role ~= "followup" or not row.anchor or not row.memberId then
            if row.role == "current" then
                self:SetChecked(row.parentIncluded and true or false)
            else
                self:SetChecked(row.done and true or false)
            end
            return
        end
        if ns.AdjustChain then ns.AdjustChain(row.anchor, row.memberId) end
        if ns.RequestRefresh then ns.RequestRefresh("manual") end
    end)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -8, 0)
    clip(row.name)
    row.check:SetScript("OnEnter", function(self) showChainTip(row, self) end)
    row.check:SetScript("OnLeave", hideQuestTip)
    row.hit = CreateFrame("Button", nil, row)
    row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
    row.hit:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 0)
    row.hit:SetScript("OnClick", function()
        if silent or row.role ~= "followup" then return end
        row.check:Click()
    end)
    row.hit:SetScript("OnEnter", function() showChainTip(row, row.hit) end)
    row.hit:SetScript("OnLeave", hideQuestTip)
    return row
end

local function actionRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(26)
    row.name = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    clip(row.name)
    row.edit = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.edit:SetSize(48, 18)
    row.edit:SetText("Edit")
    smallText(row.edit)
    row.remove = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.remove:SetSize(64, 18)
    row.remove:SetText("Remove")
    smallText(row.remove)
    row.remove:SetScript("OnClick", function()
        if silent then return end
        if type(row.customId) == "number" and ns.RemoveCustom then
            ns.RemoveCustom(row.customId)
            return
        end
        if type(row.visitKey) == "string" and ns.SetUtility then
            ns.SetUtility(row.visitKey, false)
        end
    end)
    row.edit:SetScript("OnClick", function()
        if silent or type(row.customId) ~= "number" then return end
        editCustom(row.customId)
    end)
    row.remove:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove", 1, 0.82, 0)
        GameTooltip:AddLine("Takes this stop out of the guide.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.remove:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.ending = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.ending:SetSize(48, 18)
    row.ending:SetText("End")
    smallText(row.ending)
    row.ending:SetScript("OnClick", function()
        if silent or type(row.visitKey) ~= "string" or not ns.ToggleGuideEnd then return end
        ns.ToggleGuideEnd(row.visitKey)
    end)
    row.ending:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("End of the guide", 1, 0.82, 0)
        GameTooltip:AddLine("Makes this the last stop in the guide. Only one stop can be the end.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.ending:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.edit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Edit", 1, 0.82, 0)
        GameTooltip:AddLine("Change the zone, coordinates, or description.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.edit:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

local function placeAction(pool, used, parent, y, stop, showEdit)
    used = used + 1
    local row = pool[used]
    if not row then
        row = actionRow(parent)
        pool[used] = row
    end
    row:ClearAllPoints()
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
    row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
    row.customId = stop.customId
    row.visitKey = stop.visitKey
    if type(row.visitKey) ~= "string" and type(stop.customId) == "number" then
        row.visitKey = "custom:" .. stop.customId
    end
    row.remove:ClearAllPoints()
    row.remove:SetPoint("RIGHT", -4, 0)
    row.edit:ClearAllPoints()
    row.ending:ClearAllPoints()
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", 12, 0)
    row.ending:Show()
    if showEdit then
        row.edit:Show()
        row.edit:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
        row.ending:SetPoint("RIGHT", row.edit, "LEFT", -4, 0)
    else
        row.edit:Hide()
        row.ending:SetPoint("RIGHT", row.remove, "LEFT", -4, 0)
    end
    row.name:SetPoint("RIGHT", row.ending, "LEFT", -6, 0)
    local ending = type(ns.GuideEnd) == "function" and ns.GuideEnd() == row.visitKey
    local endFont = row.ending.GetFontString and row.ending:GetFontString() or nil
    if endFont then endFont:SetTextColor(1, ending and 0.82 or 1, ending and 0 or 1) end
    local label = stop.label or stop.text or "Visit"
    if ending then label = label .. "  |cffffd100end|r" end
    row.name:SetText(label)
    row:Show()
    return used, y + 26
end

local function placeMembers(parent, y, used, anchor, parentIncluded, pendingAccept)
    local view = type(ns.ChainView) == "function" and ns.ChainView(anchor) or nil
    for _, member in ipairs(view and view.members or {}) do
        used = used + 1
        local childRow = routeMembers[used]
        if not childRow then
            childRow = routeMemberRow(parent)
            routeMembers[used] = childRow
        end
        childRow:ClearAllPoints()
        childRow:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
        childRow:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
        childRow:Show()
        childRow.anchor = anchor
        childRow.logQuestId = anchor
        childRow.memberId = member.id
        childRow.role = member.role
        childRow.pendingAccept = pendingAccept and member.role == "current" or false
        childRow.parentIncluded = parentIncluded and true or false
        childRow.included = member.included and true or false
        childRow.level = member.level
        childRow.tipName = member.name
        local finished = member.role == "past"
        if not finished and member.role ~= "current" and ns.IsQuestDone and ns.IsQuestDone(member.id) then
            finished = true
        end
        childRow.done = finished
        childRow.name:SetText(chainMemberText(member, finished, childRow.pendingAccept))
        if member.role == "current" then
            childRow.check:Enable()
            childRow.check:SetChecked(parentIncluded and true or false)
            childRow.check:Disable()
            childRow.check:SetAlpha(1)
            tintCheck(childRow.check, 1, 1, 1)
        elseif finished then
            childRow.check:Disable()
            childRow.check:SetAlpha(1)
            tintCheck(childRow.check, 0.55, 0.55, 0.55)
            childRow.check:SetChecked(true)
        else
            childRow.check:Enable()
            childRow.check:SetAlpha(1)
            tintCheck(childRow.check, 1, 1, 1)
            childRow.check:SetChecked(member.included and true or false)
        end
        y = y + ROW_CHAIN
    end
    return y, used
end

local function paintQuestBlock(parent, y, headers, rows, members, list, mode)
    local groups = grouped(list)
    for index, group in ipairs(groups) do
        if index > 1 then y = y + ZONE_GAP end
        headers = takeLine(routeHeaders, headers, parent, y, 8, group.zone, "GameFontHighlight")
        y = y + 20
        for _, quest in ipairs(group.quests) do
            rows = rows + 1
            local row = routeRows[rows]
            if not row then
                row = routeQuestRow(parent)
                routeRows[rows] = row
            end
            local anchor = mode == "pick" and quest.anchor or quest.id
            local openKey = mode == "pick" and quest.openKey or ("log:" .. tostring(quest.id))
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -y)
            row:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, -y)
            row:Show()
            row.mode = mode
            row.questId = quest.id
            row.anchor = anchor
            row.openKey = openKey
            row.pending = quest.pending and true or false
            row.known = quest.known
            row.tipName = quest.name
            row.objectives = quest.objectives
            row.shade:SetShown(rows % 2 == 0)
            local chain = quest.chain
            local opened = chain and routeOpen[openKey] ~= false
            row.chainText = chain and string.format("Chain %d/%d", chain.index, chain.total) or nil
            if chain then
                row.expand:Show()
                paintExpand(row.expand, opened)
                row.chainLabel:SetText(string.format("%d/%d", chain.index, chain.total))
                row.chainLabel:Show()
                row.chainLabel:SetTextColor(1, 0.82, 0)
            else
                row.expand:Hide()
                row.chainLabel:Hide()
            end
            local armed = type(ns.AcceptOnlyArmed) == "function" and ns.AcceptOnlyArmed(anchor) or false
            row.acceptOnly:ClearAllPoints()
            row.acceptOnly:Show()
            row.acceptOnlyLock = true
            row.acceptOnly:SetChecked(armed and true or false)
            row.acceptOnlyLock = false
            if chain then
                row.acceptOnly:SetPoint("RIGHT", row.chainLabel, "LEFT", -2, 0)
            else
                row.acceptOnly:SetPoint("RIGHT", row, "RIGHT", -6, 0)
            end
            row.name:ClearAllPoints()
            row.name:SetPoint("LEFT", row.check, "RIGHT", 2, 0)
            row.name:SetPoint("RIGHT", row.acceptOnly, "LEFT", -4, 0)
            row.hit:ClearAllPoints()
            row.hit:SetPoint("TOPLEFT", row.check, "TOPRIGHT", 0, 0)
            row.hit:SetPoint("BOTTOMLEFT", row.check, "BOTTOMRIGHT", 0, 0)
            row.hit:SetPoint("RIGHT", row.acceptOnly, "LEFT", -2, 0)
            local ready = (quest.complete and not quest.pending and mode ~= "pick") and "  |cff40ff40- done -|r" or ""
            local titleColor = (mode ~= "pick" and quest.pending) and CHAIN_ACCEPT or "|cffffffff"
            row.name:SetText(levelPrefix(quest.level, quest.id) .. titleColor .. (quest.name or "Quest") .. "|r" .. ready)
            row.check:SetChecked(true)
            y = y + ROW_QUEST
            if opened then
                y, members = placeMembers(parent, y, members, anchor, true, row.pending)
            end
        end
    end
    return y, headers, rows, members
end

local function visitBuckets(stops)
    local buckets, order = {}, {}
    for _, stop in ipairs(stops) do
        local name = stop.questName or "Visit"
        local list = buckets[name]
        if not list then
            list = {}
            buckets[name] = list
            order[#order + 1] = name
        end
        list[#list + 1] = stop
    end
    local function rank(name)
        if name == "Flight master" then return 1 end
        if name == "Class trainer" then return 2 end
        if name == "Dungeon" then return 8 end
        if name == "Auction House" then return 9 end
        return 3
    end
    table.sort(order, function(a, b)
        local left, right = rank(a), rank(b)
        if left ~= right then return left < right end
        return a < b
    end)
    for _, name in ipairs(order) do
        table.sort(buckets[name], function(a, b)
            return (a.text or "") < (b.text or "")
        end)
    end
    return order, buckets
end

local function collectVisits(plan)
    local utility, custom = {}, {}
    local seen = {}
    for _, stop in ipairs(plan and plan.steps or {}) do
        if type(stop) == "table" and stop.kind == "visit" then
            if type(stop.customId) == "number" then
                custom[#custom + 1] = stop
                seen[stop.customId] = true
            else
                utility[#utility + 1] = stop
            end
        end
    end
    if ns.ready then
        local saved = ns.CharDB().custom
        if type(saved) == "table" then
            local ids = {}
            for id, entry in pairs(saved) do
                if type(id) == "number" and not seen[id] and type(entry) == "table" then
                    ids[#ids + 1] = id
                end
            end
            table.sort(ids)
            for _, id in ipairs(ids) do
                local entry = saved[id]
                custom[#custom + 1] = {
                    customId = id,
                    visitKey = "custom:" .. id,
                    questName = "Custom",
                    text = entry.text,
                    areaId = entry.areaId,
                    x = entry.x,
                    y = entry.y,
                }
            end
        end
    end
    table.sort(custom, function(a, b) return (a.customId or 0) < (b.customId or 0) end)
    return utility, custom
end

local function customLabel(stop)
    local zone = areaZoneName(stop.areaId) or "Zone"
    local text = type(stop.text) == "string" and stop.text ~= "" and stop.text or "Custom"
    return string.format("%s  %s (%s, %s)", text, zone, formatCoord(stop.x), formatCoord(stop.y))
end

function ns.RenderRoute(plan)
    silent = true
    local child = routeScroll.child
    local y, headers, rows, members, visits = 0, 0, 0, 0, 0
    local any = false
    local function section(title)
        if any then y = y + 12 end
        any = true
        headers = takeLine(routeHeaders, headers, child, y, 4, title, "GameFontNormal")
        y = y + 22
    end

    local map = memberRootMap()
    local logQuests = {}
    for _, quest in ipairs(plan and plan.quests or {}) do
        if quest.included and not (quest.pending and map[quest.id]) then
            logQuests[#logQuests + 1] = quest
        end
    end
    if #logQuests > 0 then
        section("Log")
        y, headers, rows, members = paintQuestBlock(child, y, headers, rows, members, logQuests, "log")
    end

    local picks = {}
    if type(ns.PickedRoots) == "function" then
        local live = ns.liveQuestIds
        for _, root in ipairs(ns.PickedRoots()) do
            local ids = chainIdsOf(root)
            local inLog = false
            if type(live) == "table" then
                for _, id in ipairs(ids) do
                    if live[id] then inLog = true break end
                end
            end
            if not inLog then
                local openId, openIndex = firstOpenId(ids)
                local name = type(ns.QuestName) == "function" and ns.QuestName(openId) or nil
                local level
                if type(ns.QuestNumber) == "function" then
                    local questLevel = ns.QuestNumber(openId, "questLevel")
                    if type(questLevel) == "number" and questLevel > 0 then level = questLevel end
                end
                picks[#picks + 1] = {
                    id = openId,
                    anchor = root,
                    openKey = "pick:" .. root,
                    name = (type(name) == "string" and name ~= "" and name) or ("Quest " .. openId),
                    level = level or 0,
                    zone = questZoneName(root),
                    chain = #ids > 1 and { index = openIndex, total = #ids } or nil,
                }
            end
        end
    end
    if #picks > 0 then
        section("Quests")
        y, headers, rows, members = paintQuestBlock(child, y, headers, rows, members, picks, "pick")
    end

    local utilityStops, customStops = collectVisits(plan)
    if #utilityStops > 0 then
        section("Utility")
        local order, buckets = visitBuckets(utilityStops)
        for _, name in ipairs(order) do
            headers = takeLine(routeHeaders, headers, child, y, 8, name, "GameFontHighlight")
            y = y + 20
            for _, stop in ipairs(buckets[name]) do
                visits, y = placeAction(routeVisits, visits, child, y, {
                    visitKey = stop.visitKey,
                    text = stop.text or name,
                }, false)
            end
        end
    end
    if #customStops > 0 then
        section("Custom")
        for _, stop in ipairs(customStops) do
            visits, y = placeAction(routeVisits, visits, child, y, {
                customId = stop.customId,
                visitKey = stop.visitKey,
                label = customLabel(stop),
            }, true)
        end
    end

    local startKey = type(ns.GuideStart) == "function" and ns.GuideStart() or nil
    local startStop
    if type(startKey) == "string" then
        for _, stop in ipairs(plan and plan.steps or {}) do
            if ns.StepKey and ns.StepKey(stop) == startKey then
                startStop = stop
                break
            end
        end
    end
    if startStop and routePage.startRow then
        section("Start")
        routePage.startRow:ClearAllPoints()
        routePage.startRow:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -y)
        routePage.startRow:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -y)
        local tag, label = stepCaption(startStop, false)
        routePage.startName:SetText(tag .. ": " .. label)
        routePage.startRow:Show()
        y = y + 26
    elseif routePage.startRow then
        routePage.startRow:Hide()
    end

    if not any then
        routeEmpty:SetText(plan and "Nothing in the guide." or (ns.lastErr or ""))
        routeEmpty:Show()
        y = 24
    else
        routeEmpty:Hide()
    end
    hideRest(routeHeaders, headers)
    hideRest(routeRows, rows)
    hideRest(routeMembers, members)
    hideRest(routeVisits, visits)
    fit(routeScroll, math.max(y, 1))
    silent = false
end

local selectUi = {}

function selectUi.scroll(description)
    if description and type(description.SetScrollMode) == "function" then
        description:SetScrollMode(420)
    end
end

function selectUi.npcLabel(npc, selected)
    local text = string.format("%s (%s)", npc.name or "NPC", npc.zone or "No zone")
    if selected then return "|cff8c8c8c" .. text .. "|r" end
    return text
end

function selectUi.addNpc(parent, npc, keyPrefix, tip)
    if type(npc) ~= "table" or type(npc.npcId) ~= "number" then return end
    if type(parent) ~= "table" and type(parent) ~= "userdata" then return end
    if type(parent.CreateCheckbox) ~= "function" then return end
    local key = keyPrefix .. npc.npcId
    local function selected()
        return ns.UtilitySelected and ns.UtilitySelected(key) or false
    end
    local entry = parent:CreateCheckbox(selectUi.npcLabel(npc, selected()), selected, function()
        if selected() or not ns.SetUtility then return end
        ns.SetUtility(key, true)
    end)
    if type(entry) ~= "table" and type(entry) ~= "userdata" then return end
    if type(entry.SetEnabled) == "function" then
        entry:SetEnabled(function() return not selected() end)
    end
    if type(tip) == "string" and tip ~= "" and type(entry.SetTooltip) == "function" then
        entry:SetTooltip(function(tooltip)
            if type(tooltip) ~= "table" and type(tooltip) ~= "userdata" then return end
            if tooltip.SetText then tooltip:SetText(npc.name or "Visit", 1, 0.82, 0) end
            if tooltip.AddLine then tooltip:AddLine(tip, 1, 1, 1, true) end
        end)
    end
end

function selectUi.fillUtility(root, groups, keyPrefix, tip)
    selectUi.scroll(root)
    if type(root.CreateButton) ~= "function" then return end
    for _, group in ipairs(groups or {}) do
        local sub = root:CreateButton(group.name or "Zone")
        selectUi.scroll(sub)
        for _, npc in ipairs(group.npcs or {}) do
            selectUi.addNpc(sub, npc, keyPrefix or "", tip)
        end
    end
end

function selectUi.zoneGroups()
    if type(ns.CustomZoneGroups) ~= "function" then return {} end
    return ns.CustomZoneGroups() or {}
end

function selectUi.fillZones(root)
    selectUi.scroll(root)
    if type(root) ~= "table" and type(root) ~= "userdata" then return end
    if type(root.CreateButton) ~= "function" then return end
    for _, group in ipairs(selectUi.zoneGroups()) do
        local sub = root:CreateButton(group.name or "Zone")
        selectUi.scroll(sub)
        for _, zone in ipairs(group.zones or {}) do
            if type(zone.areaId) == "number" then
                local name = zone.name or "Zone"
                if type(sub.CreateRadio) == "function" then
                    sub:CreateRadio(name, function()
                        return zone.areaId == customAreaId
                    end, function()
                        customZoneSelect.zoneTouched = true
                        customAreaId = zone.areaId
                        customStatus:SetText("")
                        paintCustomForm()
                    end)
                elseif type(sub.CreateButton) == "function" then
                    sub:CreateButton(name, function()
                        customZoneSelect.zoneTouched = true
                        customAreaId = zone.areaId
                        customStatus:SetText("")
                        paintCustomForm()
                    end)
                end
            end
        end
    end
end

function selectUi.openClassic(anchor)
    if not (UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo and UIDropDownMenu_AddButton and ToggleDropDownMenu) then
        return false
    end
    if not selectUi.classic then
        selectUi.classic = CreateFrame("Frame", "ClearTheLogSelectMenu", UIParent, "UIDropDownMenuTemplate")
    end
    UIDropDownMenu_Initialize(selectUi.classic, function(_, level, menuList)
        if level == 1 then
            for _, group in ipairs(anchor.groups or {}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = group.name
                info.hasArrow = true
                info.notCheckable = true
                info.menuList = group
                UIDropDownMenu_AddButton(info, level)
            end
            return
        end
        if level ~= 2 or type(menuList) ~= "table" then return end
        if anchor.menuKind == "zone" then
            for _, zone in ipairs(menuList.zones or {}) do
                local info = UIDropDownMenu_CreateInfo()
                info.text = zone.name or "Zone"
                info.checked = zone.areaId == customAreaId
                info.func = function()
                    customZoneSelect.zoneTouched = true
                    customAreaId = zone.areaId
                    customStatus:SetText("")
                    paintCustomForm()
                end
                UIDropDownMenu_AddButton(info, level)
            end
            return
        end
        for _, npc in ipairs(menuList.npcs or {}) do
            if type(npc.npcId) == "number" then
                local key = (anchor.keyPrefix or "") .. npc.npcId
                local on = ns.UtilitySelected and ns.UtilitySelected(key) or false
                local info = UIDropDownMenu_CreateInfo()
                info.text = string.format("%s (%s)", npc.name or "NPC", npc.zone or "No zone")
                info.checked = on and true or false
                info.disabled = on and true or false
                info.colorCode = on and "|cff8c8c8c" or nil
                info.func = function()
                    if on or not ns.SetUtility then return end
                    ns.SetUtility(key, true)
                end
                UIDropDownMenu_AddButton(info, level)
            end
        end
    end, "MENU")
    ToggleDropDownMenu(1, nil, selectUi.classic, anchor, 0, 0)
    return true
end

function selectUi.show(anchor, fill)
    if not (MenuUtil and Menu and Menu.PopulateDescription and Menu.GetManager
        and MenuUtil.CreateRootMenuDescription and MenuVariants and MenuVariants.GetDefaultContextMenuMixin
        and type(CreateAnchor) == "function") then
        return false
    end
    local root = MenuUtil.CreateRootMenuDescription(MenuVariants.GetDefaultContextMenuMixin())
    Menu.PopulateDescription(fill, anchor, root)
    Menu.GetManager():OpenMenu(anchor, root, CreateAnchor("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2))
    return true
end

function selectUi.wire(button)
    if button.wired then return end
    button.wired = true
    if type(button.SetupMenu) == "function" then
        button:SetupMenu(function(_, root)
            if button.fill then button.fill(root) end
        end)
        return
    end
    button:SetScript("OnClick", function(self)
        if silent then return end
        if self.fill then self.fill(nil) end
        local opened = selectUi.show(self, function(root)
            if self.fill then self.fill(root) end
        end)
        if not opened then selectUi.openClassic(self) end
    end)
end

function selectUi.new(parent)
    local button
    pcall(function()
        local made = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
        if made and type(made.SetupMenu) == "function" then button = made end
    end)
    if not button then
        button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        button.plain = true
    end
    button:SetHeight(26)
    selectUi.wire(button)
    return button
end

function selectUi.label(button, text)
    if type(button.OverrideText) == "function" then
        button:OverrideText(text)
    elseif button.plain and button.SetText then
        button:SetText(text)
        smallText(button)
    end
end

selectUi.wire(customZoneSelect)
customZoneSelect.menuKind = "zone"
customZoneSelect.fill = function(root)
    local ok, groups = pcall(selectUi.zoneGroups)
    customZoneSelect.groups = ok and groups or {}
    if root and ok then selectUi.fillZones(root) end
end
selectUi.label(customZoneSelect, selectedZoneText())

function ns.RenderUtility()
    if not utilityPage:IsShown() then return end
    silent = true
    local menu = type(ns.UtilityMenu) == "function" and ns.UtilityMenu(utilityQuery) or nil
    local searching = utilityQuery ~= ""
    local inGuide = ns.UtilitySelected and ns.UtilitySelected("auction") or false
    local showAuction = inGuide or (menu and menu.auction) or false
    if searching and type(ns.CatalogMatch) == "function" then
        showAuction = (showAuction and ns.CatalogMatch(utilityQuery, { "Auction House" }, nil, nil)) and true or false
    end
    auctionRow:SetShown(showAuction)
    auctionButton:SetEnabled((showAuction and menu and menu.auction and not inGuide) and true or false)
    if inGuide then
        auctionStatus:SetText("Step in guide")
        auctionStatus:SetTextColor(0.25, 0.85, 0.28)
    else
        auctionStatus:SetText("Step not in guide")
        auctionStatus:SetTextColor(0.92, 0.28, 0.24)
    end
    auctionRow.ending:SetEnabled(inGuide and true or false)
    local endingFont = auctionRow.ending.GetFontString and auctionRow.ending:GetFontString() or nil
    if endingFont then
        endingFont:SetFontObject("GameFontHighlightSmall")
        local auctionEnd = type(ns.GuideEnd) == "function" and ns.GuideEnd() == "auction"
        endingFont:SetTextColor(1, auctionEnd and 0.82 or 1, auctionEnd and 0 or 1)
    end
    utilityScroll:ClearAllPoints()
    utilityScroll:SetPoint("TOPLEFT", 0, showAuction and -76 or -46)
    utilityScroll:SetPoint("BOTTOMRIGHT", -18, 0)

    local child = utilityScroll.child
    local y, used = 0, 0
    utilityEmpty:Hide()
    local reading = not menu or not menu.ready
    if reading then
        utilityEmpty:SetText("Reading townsfolk…")
        utilityEmpty:Show()
        y = 24
    end
    for _, entry in ipairs(menu and menu.menus or {}) do
        local title = entry.title or "Visits"
        local groups = entry.groups
        local prefix = entry.keyPrefix or ""
        local tip = entry.tip
        used = used + 1
        local button = utilitySelects[used]
        if not button then
            button = selectUi.new(child)
            utilitySelects[used] = button
        end
        button.menuKind = "utility"
        button.keyPrefix = prefix
        button.groups = groups
        button.fill = function(root)
            if root then selectUi.fillUtility(root, groups, prefix, tip) end
        end
        button:ClearAllPoints()
        button:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -y)
        button:SetPoint("RIGHT", child, "RIGHT", -8, 0)
        button:SetHeight(26)
        selectUi.label(button, title)
        button:Show()
        y = y + 32
    end
    if used == 0 and not showAuction and not reading then
        utilityEmpty:SetText(searching and "No stops match." or "No matching townsfolk for this character.")
        utilityEmpty:Show()
        y = 24
    end
    hideRest(utilitySelects, used)
    fit(utilityScroll, math.max(y, 1))
    silent = false
end

function ns.RenderCustom()
    if not customPage:IsShown() then return end
    silent = true
    if customEditId and ns.ready then
        local saved = ns.CharDB().custom
        if type(saved) ~= "table" or type(saved[customEditId]) ~= "table" then
            customEditId = nil
        end
    end
    customZoneSelect:ApplyPlayerZone()
    paintCustomForm()
    local child = customScroll.child
    local y, lines, steps = 0, 0, 0
    lines = takeLine(customLines, lines, child, y, 4, "Steps", "GameFontNormal")
    y = y + 22
    local savedSteps = {}
    if ns.ready then
        local saved = ns.CharDB().custom
        if type(saved) == "table" then
            for id, entry in pairs(saved) do
                if type(id) == "number" and type(entry) == "table" then
                    savedSteps[#savedSteps + 1] = { id = id, entry = entry }
                end
            end
        end
    end
    table.sort(savedSteps, function(a, b) return a.id < b.id end)
    if #savedSteps == 0 then
        lines = takeLine(customLines, lines, child, y, 8, "No custom steps.", "GameFontDisable")
        y = y + 20
    end
    for _, step in ipairs(savedSteps) do
        local entry = step.entry
        steps, y = placeAction(customSteps, steps, child, y, {
            customId = step.id,
            label = customLabel({
                text = entry.text,
                areaId = entry.areaId,
                x = entry.x,
                y = entry.y,
            }),
        }, true)
    end
    hideRest(customLines, lines)
    hideRest(customSteps, steps)
    fit(customScroll, math.max(y, 1))
    silent = false
end
quests.onPresent = function()
    openChains = {}
    routeOpen = {}
    if planPage == "Log" then
        if ns.lastPlan or ns.lastErr then ns.RenderQuests(ns.lastPlan, ns.lastErr) end
    elseif planPage == "Current Route" and ns.RenderRoute then
        ns.RenderRoute(ns.lastPlan, ns.lastErr)
    elseif (planPage == "Quests" or planPage == "Library Books (wip)") and ns.RenderCatalog then
        ns.RenderCatalog()
    elseif planPage == "Utility" and ns.RenderUtility then
        ns.RenderUtility()
    elseif planPage == "Custom" and ns.RenderCustom then
        ns.RenderCustom()
    end
    ns.RequestRefresh("draw")
end

questsButton:SetScript("OnClick", function()
    if quests:IsShown() then quests:Hide() else quests:Show() end
end)
bindTip(questsButton, "Plan Route", "Opens the plan. Current Route is what the guide is walking. Log is the quest log. Quests adds quests that are not in your log yet. Library Books lists the book quests. Utility and Custom add visits.")

function ns.ToggleQuests()
    if quests:IsShown() then quests:Hide() else quests:Show() end
end

-- The file is at Lua's limit of 200 locals, so these stay inside a function.
function ns.GuardWindows()
    local function reset()
        silent = false
        buildingQuestTip = false
    end
    for _, name in ipairs({ "PaintOptions", "RenderGuide", "RenderQuests", "RenderRoute", "RenderUtility", "RenderCustom" }) do
        ns[name] = ns.Guarded(ns[name], reset)
    end
    showQuestTip = ns.Guarded(showQuestTip, reset)
    showChainTip = ns.Guarded(showChainTip, reset)
end
ns.GuardWindows()

function ns.Render(plan, err)
    if guide:IsShown() then ns.RenderGuide(plan, err) end
    if not quests:IsShown() then return end
    if planPage == "Log" then
        ns.RenderQuests(plan, err)
    elseif planPage == "Current Route" then
        ns.RenderRoute(plan, err)
    elseif planPage == "Quests" or planPage == "Library Books (wip)" then
        if ns.RenderCatalog then ns.RenderCatalog() end
    elseif planPage == "Utility" then
        ns.RenderUtility()
    elseif planPage == "Custom" then
        ns.RenderCustom()
    end
end

function ns.ToggleOptions()
    if options:IsShown() then options:Hide() else options:Show() end
end

local minimapButton
local minimapMoved = false

function ns.PlaceMinimap()
    if not minimapButton or not Minimap then return end
    local angle = 225
    if ns.ready then
        local saved = ns.CharDB().minimapAngle
        if type(saved) == "number" then angle = saved end
    end
    local radius = (Minimap:GetWidth() / 2) + 8
    local rad = math.rad(angle)
    minimapButton:ClearAllPoints()
    minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

if Minimap then
    minimapButton = CreateFrame("Button", "ClearTheLogMinimapButton", Minimap)
    minimapButton:SetSize(31, 31)
    minimapButton:SetFrameStrata("MEDIUM")
    minimapButton:SetFrameLevel(8)
    minimapButton:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    minimapButton:RegisterForClicks("LeftButtonUp")
    minimapButton:RegisterForDrag("LeftButton")

    local overlay = minimapButton:CreateTexture(nil, "OVERLAY")
    overlay:SetSize(53, 53)
    overlay:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    overlay:SetPoint("TOPLEFT")

    local background = minimapButton:CreateTexture(nil, "BACKGROUND")
    background:SetSize(20, 20)
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    background:SetPoint("CENTER")

    local icon = minimapButton:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture("Interface\\Icons\\INV_Misc_Map_01")
    icon:SetTexCoord(0.05, 0.95, 0.05, 0.95)
    icon:SetPoint("CENTER")

    minimapButton:SetScript("OnDragStart", function(self)
        minimapMoved = true
        self:SetScript("OnUpdate", function()
            if not ns.ready or not Minimap then return end
            local mx, my = Minimap:GetCenter()
            local px, py = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            px, py = px / scale, py / scale
            ns.CharDB().minimapAngle = math.deg(math.atan2(py - my, px - mx))
            ns.PlaceMinimap()
        end)
    end)
    minimapButton:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)
    minimapButton:SetScript("OnClick", function(_, button)
        if minimapMoved then
            minimapMoved = false
            return
        end
        if button ~= "LeftButton" then return end
        if IsShiftKeyDown and IsShiftKeyDown() then
            if ns.ToggleOptions then ns.ToggleOptions() end
        elseif ns.ToggleGuide then
            ns.ToggleGuide()
        end
    end)
    minimapButton:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        GameTooltip:SetText("Clear the Log", 1, 0.82, 0)
        GameTooltip:AddLine("Left click: open the guide.", 1, 1, 1, true)
        GameTooltip:AddLine("Shift+Left click: open options.", 1, 1, 1, true)
        GameTooltip:AddLine("Drag to move.", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    minimapButton:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.PlaceMinimap()
end
