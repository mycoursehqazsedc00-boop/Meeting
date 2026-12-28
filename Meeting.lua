local AFK_MESSAGE = string.format(MARKED_AFK_MESSAGE, DEFAULT_AFK_MESSAGE)

local DECLINE_GROUP_PATTERN
if ERR_DECLINE_GROUP_S then
    local escaped = string.gsub(ERR_DECLINE_GROUP_S, "([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    DECLINE_GROUP_PATTERN = "^" .. string.gsub(escaped, "%%%%s", "(.+)") .. "$"
end

local function IsGroupLeader()
    if GetNumRaidMembers() > 0 then
        return IsRaidLeader() == 1
    elseif GetNumPartyMembers() > 0 then
        return IsPartyLeader() == 1
    end
    return true
end
Meeting.IsGroupLeader = IsGroupLeader

local function GetMembers()
    local members = {}
    for i = 1, GetNumRaidMembers() do
        local n = UnitName("raid" .. i)
        if n and n ~= Meeting.player then
            table.insert(members, n)
        end
    end
    if table.getn(members) == 0 and GetNumRaidMembers() == 0 then
        for i = 1, GetNumPartyMembers() do
            local n = UnitName("party" .. i)
            if n and n ~= Meeting.player then
                table.insert(members, n)
            end
        end
    end
    return members
end

local function OnMemberChange()
    Meeting.members = GetMembers()

    local joined = nil
    for _, activity in ipairs(Meeting.activities) do
        for _, member in ipairs(Meeting.members) do
            if member == activity.unitname then
                joined = activity
                break
            end
        end
    end

    local needUpdateBrowser = false
    local needUpdateCreator = false
    local activity = joined or Meeting:FindActivity(Meeting.player)
    if activity then
        needUpdateBrowser = true
        for i = table.getn(activity.applicantList), 1, -1 do
            local applicant = activity.applicantList[i]
            local isMember = false
            for _, member in ipairs(Meeting.members) do
                if member == applicant.name then
                    isMember = true
                    break
                end
            end
            if isMember then
                table.remove(activity.applicantList, i)
            else
                applicant.status = Meeting.APPLICANT_STATUS.None
            end
        end

        if activity.unitname == Meeting.player then
            local members = table.getn(Meeting.members) + 1
            activity.members = members
            Meeting.Message.SyncMembers(members)
            if members >= Meeting.GetActivityMaxMembers(activity.code) then
                Meeting.Message.CloseActivity()
            end
        end
        needUpdateCreator = true
    end

    local isLeader = Meeting.IsGroupLeader()
    if not isLeader then
        local activity = Meeting:FindActivity(Meeting.player)
        if activity and not activity:IsChat() then
            Meeting.Message.CloseActivity()
            needUpdateBrowser = true
            needUpdateCreator = true
        end
    end

    if joined and joined.unitname ~= Meeting.player then
        joined.applicantStatus = Meeting.APPLICANT_STATUS.Joined
        Meeting.BrowserFrame:UpdateActivity(joined)
        needUpdateBrowser = true
    end

    if Meeting.joinedActivity and Meeting.joinedActivity ~= joined then
        local activity = Meeting:FindActivity(Meeting.joinedActivity.unitname)
        if activity then
            activity.applicantStatus = Meeting.APPLICANT_STATUS.None
            needUpdateBrowser = true
        end
        if not joined then
            needUpdateCreator = true
        end
    end

    Meeting.joinedActivity = joined

    if needUpdateBrowser then
        Meeting.BrowserFrame:UpdateList()
    end
    Meeting.CreatorFrame.UpdateActivity()
    if needUpdateCreator then
        Meeting.CreatorFrame:UpdateList()
    end
    Meeting.FloatFrame.Update()
end

local f = CreateFrame("Frame", "Meeting", UIParent)
f:RegisterEvent("CHAT_MSG_HARDCORE")
f:RegisterEvent("CHAT_MSG_CHANNEL")
f:RegisterEvent("CHAT_MSG_SYSTEM")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_LEAVING_WORLD")
f:RegisterEvent("PARTY_MEMBERS_CHANGED")
f:RegisterEvent("PARTY_LEADER_CHANGED")
f:RegisterEvent("RAID_ROSTER_UPDATE")
f:RegisterEvent("SPELLS_CHANGED")
f:RegisterEvent("UPDATE_INSTANCE_INFO")
f:SetScript("OnEvent", function()
    if event == "CHAT_MSG_CHANNEL" then
        local _, _, source = string.find(arg4, "(%d+)%.")
        local name = nil
        if source then
            _, name = GetChannelName(tonumber(source))
        end
        if name then
            if name == Meeting.channel and string.startswith(arg1, "Meeting:") then
                Meeting.Message.OnRecv(arg2, arg1)
            else
                local lowname = string.lower(name)
                if lowname == "world" or lowname == "china" or lowname == "lfg" then
                    if lowname == "lfg" then lowname = "world" end
                    Meeting.Message.OnRecvFormChat(lowname, arg2, arg1)
                end
            end
        end
    elseif event == "CHAT_MSG_HARDCORE" then
        Meeting.Message.OnRecvFormChat("hardcore", arg2, arg1)
    elseif event == "PARTY_LEADER_CHANGED" then
        if table.getn(Meeting.members) > 0 and not Meeting.IsGroupLeader() then
            if Meeting:FindActivity(Meeting.player) then
                Meeting.Message.CloseActivity()
            end
        end
        Meeting.CreatorFrame.UpdateActivity()
    elseif event == "PARTY_MEMBERS_CHANGED" or event == "RAID_ROSTER_UPDATE" then
        OnMemberChange()
    elseif event == "PLAYER_ENTERING_WORLD" then
        Meeting.Settings.EnsureDefaults()
        if Meeting.WT and Meeting.WT.UpdateHeaderButtons then
            Meeting.WT.UpdateHeaderButtons()
        end
        Meeting.Minimap.Init()
        Meeting.members = GetMembers()

		if not MEETING_DB.blockWords then -- 新增进入游戏初始化默认屏蔽词 by 武藤纯子酱 2025.12.30
			MEETING_DB.blockWords = {
				'Boost',
				'Taobao',
				'Gold',
				'Powerlevel'
			}
		end
		Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30

        if MEETING_DB.hideFloat == 1 then
            Meeting.FloatFrame:Hide()
        else
            Meeting.FloatFrame:Show()
        end
        Meeting.FloatFrame.Update()

        C_Timer.After(2, function()
            Meeting.CheckLFTChannel()
            Meeting.CheckPlayerHCMode()
            if type(RequestRaidInfo) == "function" then
                RequestRaidInfo()
            end
            if not Meeting.versionSent then
                Meeting.versionSent = true
                Meeting.Message.SendVersion()
            end
            if MEETING_DB.activity then
                local now = time()
                if now - MEETING_DB.activity.lastTime < 120 then
                    MEETING_DB.activity.lastTime = now
                    Meeting.createInfo.code = MEETING_DB.activity.code
                    Meeting.createInfo.comment = MEETING_DB.activity.comment == "_" and "" or MEETING_DB.activity.comment
                    Meeting.CreatorFrame.UpdateActivity()
                    Meeting.Message.CreateActivity(Meeting.createInfo.code, Meeting.createInfo.comment)
                end
            end
        end)
    elseif event == "PLAYER_LEAVING_WORLD" then
        if Meeting:FindActivity(Meeting.player) then
            Meeting.Message.CloseActivity(true)
        end
    elseif event == "CHAT_MSG_SYSTEM" then
        local playerName
        if DECLINE_GROUP_PATTERN then
            local _, _, matched = string.find(arg1, DECLINE_GROUP_PATTERN)
            playerName = matched
        end
        if not playerName then
            local _, _, matched = string.find(arg1, "^(.+)拒绝了你邀请其加入队伍的请求。")
            playerName = matched
        end
        if playerName then
            Meeting.DeclinedInvite(playerName)
        end

        if arg1 == AFK_MESSAGE then
            Meeting.isAFK = true
        elseif arg1 == CLEARED_AFK then
            Meeting.isAFK = false
        end
    elseif event == "SPELLS_CHANGED" then
        Meeting.CheckPlayerHCMode()
    elseif event == "UPDATE_INSTANCE_INFO" then
        Meeting.RefreshSavedRaids()
    end
end)

Meeting.isHover = false
local hoverElapsed = 0
f:SetScript("OnUpdate", function()
    hoverElapsed = hoverElapsed + arg1
    if hoverElapsed < 0.1 then
        return
    end
    hoverElapsed = 0
    if not Meeting.MainFrame:IsShown() or not Meeting.BrowserFrame:IsShown() then
        return
    end
    local x, y = GetCursorPosition()
    local scale = UIParent:GetEffectiveScale()
    local t = Meeting.MainFrame:GetTop() * scale
    local b = Meeting.MainFrame:GetBottom() * scale
    local l = Meeting.MainFrame:GetLeft() * scale
    local r = Meeting.MainFrame:GetRight() * scale
    local cur = x >= l and x <= r and y >= b and y <= t
    if cur ~= Meeting.isHover then
        Meeting.isHover = cur
        if not cur then
            Meeting.BrowserFrame:UpdateList()
        end
    end
end)

local savedRaids = {}

local RAID_LOCKOUT_ALIASES = {
    ["temple of ahn'qiraj"] = { "ahn'qiraj", "temple of ahn'qiraj" },
    ["ruins of ahn'qiraj"] = { "ruins of ahn'qiraj" },
    ["tower of karazhan"] = { "karazhan", "tower of karazhan", "upper karazhan halls" },
    ["lower karazhan halls"] = { "lower karazhan halls" },
    ["onyxia's lair"] = { "onyxia's lair" },
    ["molten core"] = { "molten core" },
    ["blackwing lair"] = { "blackwing lair" },
    ["zul'gurub"] = { "zul'gurub" },
    ["naxxramas"] = { "naxxramas" },
    ["emerald sanctum"] = { "emerald sanctum" },
    ["timbermaw hold"] = { "timbermaw hold" },
}

function Meeting.RefreshSavedRaids()
    savedRaids = {}
    if type(GetNumSavedInstances) ~= "function" or type(GetSavedInstanceInfo) ~= "function" then
        return
    end
    local num = GetNumSavedInstances() or 0
    for i = 1, num do
        local name, id, reset = GetSavedInstanceInfo(i)
        if name and name ~= "" then
            savedRaids[string.lower(name)] = { name = name, id = id, reset = reset }
        end
    end
    if Meeting.BrowserFrame and Meeting.BrowserFrame:IsShown() then
        Meeting.BrowserFrame:UpdateList(true)
    end
end

function Meeting.GetRaidLockoutInfo(code)
    if not code or code == "" then
        return nil
    end
    local info = Meeting.GetActivityInfo(code)
    if not info or not info.name then
        return nil
    end
    local lowerName = string.lower(info.name)
    if savedRaids[lowerName] then
        return savedRaids[lowerName]
    end
    local aliases = RAID_LOCKOUT_ALIASES[lowerName]
    if aliases then
        for i = 1, table.getn(aliases) do
            local hit = savedRaids[aliases[i]]
            if hit then
                return hit
            end
        end
    end
    return nil
end

function Meeting.CheckPlayerHCMode()
    local isHC = false
    local i = 1
    while true do
        local spellName, _ = GetSpellName(i, BOOKTYPE_SPELL)
        if not spellName then
            break
        end
        if spellName == "Hardcore" then
            isHC = true
            break
        else
            i = i + 1
        end
    end
    Meeting.playerIsHC = isHC
end

function Meeting:OwnerActivity()
    for i, item in ipairs(Meeting.activities) do
        if item.unitname == Meeting.player then
            return item
        end
    end
    return nil
end

function Meeting.IsInActiveGroup()
    return Meeting.joinedActivity ~= nil or Meeting:OwnerActivity() ~= nil
end

function Meeting.UpdateIcons()
    local active = Meeting.IsInActiveGroup()
    local isLeader = Meeting:OwnerActivity() ~= nil
    local r, g, b
    if active then
        r = Meeting.GUI.Theme.Green.r
        g = Meeting.GUI.Theme.Green.g
        b = Meeting.GUI.Theme.Green.b
    else
        r, g, b = 0.5, 0.9, 1
    end
    if Meeting.FloatFrame and Meeting.FloatFrame.icon then
        Meeting.FloatFrame.icon:SetVertexColor(r, g, b)
    end
    if Meeting.MinimapButton and Meeting.MinimapButton.icon then
        Meeting.MinimapButton.icon:SetVertexColor(r, g, b)
    end
    if Meeting.FloatFrame and Meeting.FloatFrame.crown then
        if isLeader then
            Meeting.FloatFrame.crown:Show()
        else
            Meeting.FloatFrame.crown:Hide()
        end
    end
end

local mainFrame = Meeting.GUI.CreateFrame({
    name = "MeetingMainFrame",
    width = 818,
    height = 424,
    movable = true,
    anchor = {
        point = "CENTER",
        x = 0,
        y = 0
    },
})
mainFrame:SetFrameStrata("DIALOG")
Meeting.GUI.SetBackground(mainFrame, Meeting.GUI.Theme.Brown)
mainFrame:Hide()
tinsert(UISpecialFrames, "MeetingMainFrame");
Meeting.MainFrame = mainFrame

local headerFrame = Meeting.GUI.CreateFrame({
    parent = mainFrame,
    width = 818,
    height = 28,
    anchor = {
        point = "TOP",
        relative = mainFrame,
        relativePoint = "TOP",
    }
})
mainFrame.headerFrame = headerFrame
local line = mainFrame:CreateTexture()
mainFrame.headerLine = line
line:SetWidth(818)
line:SetHeight(0.5)
line:SetTexture(1, 1, 1, 0.5)
line:SetPoint("TOPLEFT", headerFrame, "BOTTOMLEFT", 0, 0)

local title = "Meeting " .. Meeting.VERSION.MAJOR .. "." .. Meeting.VERSION.MINOR .. "." .. Meeting.VERSION.PATCH
local titleFrame = Meeting.GUI.CreateText({
    parent = headerFrame,
    text = title,
    fontSize = 16,
    anchor = {
        point = "TOP",
        relative = headerFrame,
        relativePoint = "TOP",
        x = 0,
        y = -7
    }
})

local feedbackTextFrame = Meeting.GUI.CreateText({
    parent = headerFrame,
    text = "Feedback and issues on Discord",
    fontSize = 10,
    anchor = {
        point = "TOPLEFT",
        relative = headerFrame,
        relativePoint = "TOPLEFT",
        x = 8,
        y = -9
    }
})
mainFrame.feedbackText = feedbackTextFrame
mainFrame.titleFrame = titleFrame

local closeHeaderButton = Meeting.GUI.CreateButton({
    parent = headerFrame,
    width = 22,
    height = 22,
    text = "X",
    type = Meeting.GUI.BUTTON_TYPE.DANGER,
    anchor = {
        point = "TOPRIGHT",
        relative = headerFrame,
        relativePoint = "TOPRIGHT",
        x = -6,
        y = -6
    },
    click = function()
        Meeting:Toggle()
    end
})
mainFrame.closeButton = closeHeaderButton

local refreshHeaderButton = Meeting.GUI.CreateButton({
    parent = headerFrame,
    width = 58,
    height = 22,
    text = "Refresh",
    type = Meeting.GUI.BUTTON_TYPE.PRIMARY,
    anchor = {
        point = "RIGHT",
        relative = closeHeaderButton,
        relativePoint = "LEFT",
        x = -6,
        y = 0
    },
    click = function()
        if Meeting.WT and Meeting.WT.RefreshVisible then
            Meeting.WT.RefreshVisible()
        end
    end
})
refreshHeaderButton:SetScript("OnEnter", function()
    if not Meeting.WT or not Meeting.WT.IsInstalled() then
        return
    end
    GameTooltip:SetOwner(this, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText("Refresh translations", 1, 1, 1)
    GameTooltip:AddLine("Fetches translations for visible activity names, leaders, and notes.", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
refreshHeaderButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

local translateHeaderButton = Meeting.GUI.CreateButton({
    parent = headerFrame,
    width = 58,
    height = 22,
    text = "Translate",
    type = Meeting.GUI.BUTTON_TYPE.PRIMARY,
    anchor = {
        point = "RIGHT",
        relative = refreshHeaderButton,
        relativePoint = "LEFT",
        x = -6,
        y = 0
    },
    click = function()
        if Meeting.WT and Meeting.WT.ToggleEnabled then
            Meeting.WT.ToggleEnabled()
        end
    end
})
translateHeaderButton:SetScript("OnEnter", function()
    if not Meeting.WT or not Meeting.WT.IsInstalled() then
        return
    end
    GameTooltip:SetOwner(this, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText("Toggle translation display", 1, 1, 1)
    if Meeting.WT.IsEnabled() then
        GameTooltip:AddLine("Currently ON — showing translated text where available.", 0.25, 1, 0.25)
        GameTooltip:AddLine("Click to show original text.", 0.8, 0.8, 0.8)
    else
        GameTooltip:AddLine("Currently OFF — showing original text.", 0.8, 0.8, 0.8)
        GameTooltip:AddLine("Click to show cached translations. Use Refresh to fetch new ones.", 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end)
translateHeaderButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)
mainFrame.translateButton = translateHeaderButton
mainFrame.translateRefreshButton = refreshHeaderButton
if Meeting.WT and Meeting.WT.UpdateHeaderButtons then
    Meeting.WT.UpdateHeaderButtons()
end

Meeting.GUI.CreateTabs({
    name = "MeetingMainTabs",
    parent = mainFrame,
    width = 80,
    height = 28,
    edge = "bottom",
    anchor = {
        point = "BOTTOMLEFT",
        relative = mainFrame,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = 0
    },
    list = {
        {
            title = "Browse",
            select = function()
                Meeting.CreatorFrame:Hide()
                Meeting.BrowserFrame:Show()
                Meeting.BrowserFrame:UpdateList()
            end
        },
        {
            title = "Manage",
            select = function()
                Meeting.BrowserFrame:Hide()
                Meeting.CreatorFrame:Show()
                Meeting.CreatorFrame:UpdateList()
                Meeting.CreatorFrame:UpdateActivity()
            end
        },
    }
})

function Meeting:Toggle()
    if mainFrame:IsShown() then
        mainFrame:Hide()
    else
        mainFrame:Show()
        if mainFrame.RefreshResizeGrip then
            mainFrame:RefreshResizeGrip()
        end
        if Meeting.BrowserFrame:IsShown() then
            Meeting.BrowserFrame:UpdateList(true)
        elseif Meeting.CreatorFrame:IsShown() then
            Meeting.CreatorFrame:UpdateList()
        end
    end
end

-- O(1) hash indices & shared metatable for activities
Meeting.activitiesByCreator = Meeting.activitiesByCreator or {}
Meeting.activitiesByComment = Meeting.activitiesByComment or {}
Meeting.activitiesByTemplate = Meeting.activitiesByTemplate or {}

local function ExtractTemplateKey(comment)
    if not comment or comment == "" or comment == "_" then return nil end
    if type(WoWTranslate_GetCacheKeyForTarget) ~= "function" then return nil end
    if not string.find(comment, "|H", 1, true) then return nil end
    local cacheKey = WoWTranslate_GetCacheKeyForTarget(comment)
    if not cacheKey or cacheKey == "" then return nil end
    local sepPos = string.find(cacheKey, "\2", 1, true)
    if sepPos and sepPos > 1 and sepPos <= 6 then
        return string.sub(cacheKey, sepPos + 1)
    end
    return cacheKey
end

local function AddToBucket(map, key, item)
    if not key or key == "" or not item then return end
    local bucket = map[key]
    if not bucket then
        map[key] = { item }
    else
        for i = 1, table.getn(bucket) do
            if bucket[i] == item then return end
        end
        table.insert(bucket, item)
    end
end

local function RemoveFromBucket(map, key, item)
    if not key or key == "" or not item then return end
    local bucket = map[key]
    if not bucket then return end
    for i = table.getn(bucket), 1, -1 do
        if bucket[i] == item then
            table.remove(bucket, i)
            break
        end
    end
    if table.getn(bucket) == 0 then
        map[key] = nil
    end
end

local function RegisterActivityComment(comment, item)
    if not comment or comment == "" or not item then return end
    AddToBucket(Meeting.activitiesByComment, comment, item)
    local tmpl = ExtractTemplateKey(comment)
    if tmpl then
        AddToBucket(Meeting.activitiesByTemplate, tmpl, item)
    end
end

local function UnregisterActivityComment(comment, item)
    if not comment or comment == "" or not item then return end
    RemoveFromBucket(Meeting.activitiesByComment, comment, item)
    local tmpl = ExtractTemplateKey(comment)
    if tmpl then
        RemoveFromBucket(Meeting.activitiesByTemplate, tmpl, item)
    end
end

local ActivityMethods = {}
function ActivityMethods:IsChat()
    return self.category == "CHAT"
end
function ActivityMethods:GetClassMap()
    return Meeting.DecodeGroupClass(self.classnum)
end
local ACTIVITY_MT = { __index = ActivityMethods }

local function CompareActivities(a, b)
    local aChat = a:IsChat()
    local bChat = b:IsChat()
    if aChat and not bChat then
        return false
    elseif not aChat and bChat then
        return true
    else
        return a.updated > b.updated
    end
end

-- Coalesced UI refresh scheduler (0.15s debounce) to prevent sort/redraw storms on chat bursts
local _uiDirtySort = false
local _uiRefreshPending = false
local _uiRefreshElapsed = 0
local _uiRefreshFrame = CreateFrame("Frame")
_uiRefreshFrame:Hide()
_uiRefreshFrame:SetScript("OnUpdate", function()
    _uiRefreshElapsed = _uiRefreshElapsed + (arg1 or 0)
    if _uiRefreshElapsed < 0.15 then return end
    _uiRefreshElapsed = 0
    _uiRefreshPending = false
    _uiRefreshFrame:Hide()
    if _uiDirtySort then
        _uiDirtySort = false
        if table.getn(Meeting.activities) > 1 then
            table.sort(Meeting.activities, CompareActivities)
        end
    end
    if Meeting.FloatFrame and Meeting.FloatFrame.Update then
        Meeting.FloatFrame.Update()
    end
    if Meeting.CreatorFrame and Meeting.CreatorFrame.UpdateActivity then
        Meeting.CreatorFrame.UpdateActivity()
    end
    if Meeting.BrowserFrame and Meeting.BrowserFrame:IsShown() and Meeting.BrowserFrame.UpdateList then
        Meeting.BrowserFrame:UpdateList()
    end
end)

function Meeting.ScheduleUIUpdate(needSort)
    if needSort then _uiDirtySort = true end
    if not _uiRefreshPending then
        _uiRefreshPending = true
        _uiRefreshElapsed = 0
        _uiRefreshFrame:Show()
    end
end

function Meeting:FindActivity(creator)
    if not creator then return nil end
    local item = Meeting.activitiesByCreator[creator]
    if item then
        return item
    end
    for i, a in ipairs(Meeting.activities) do
        if a.unitname == creator then
            Meeting.activitiesByCreator[creator] = a
            return a
        end
    end
    return nil
end

function Meeting:DeleteActivity(id)
    if not id then return nil end
    local cached = Meeting.activitiesByCreator[id]
    Meeting.activitiesByCreator[id] = nil
    if cached and cached.comment then
        UnregisterActivityComment(cached.comment, cached)
    end
    for i, item in ipairs(Meeting.activities) do
        if item.unitname == id then
            table.remove(Meeting.activities, i)
            return item
        end
    end
    return cached
end

function Meeting:OnCreate(id, code, comment, level, class, members, hc, classnum, faction, skipBlockCheck)
    if not skipBlockCheck then
        if Meeting.CheckBlockWords(id, id) or Meeting.CheckBlockWords(id, comment) then
            return
        end
    end

    if not id or id == "" or not code or code == "" then
        return
    end
    local item = Meeting:FindActivity(id)
    local resolvedCode = Meeting.GetActivityInfo(code).key
    local resolvedClass = Meeting.NumberToClass(tonumber(class) or 0)
    local classColor = Meeting.GetClassRGBColor(resolvedClass, id)
    local numLevel = tonumber(level) or 0
    local numMembers = tonumber(members) or 0
    local lowerComment = comment and string.lower(comment) or ""
    if item then
        if item.comment then
            UnregisterActivityComment(item.comment, item)
        end
        item.category = Meeting.GetActivityCategory(resolvedCode).key
        item.code = resolvedCode
        item.comment = comment
        item._commentLower = lowerComment
        item.level = numLevel
        item.class = resolvedClass
        item.members = numMembers
        item.isHC = hc == "1"
        item.updated = time()
        item.classColor = classColor
        if classnum then
            item.classnum = classnum
        end
        if faction then
            item.faction = faction
        end
        RegisterActivityComment(comment, item)
        -- Move existing item to front only when needed, deferring full sort to coalesced timer
        for i = 1, table.getn(Meeting.activities) do
            if Meeting.activities[i] == item then
                if i > 1 then
                    table.remove(Meeting.activities, i)
                    table.insert(Meeting.activities, 1, item)
                end
                break
            end
        end
    else
        item = setmetatable({
            unitname = id,
            _unitLower = string.lower(id),
            category = Meeting.GetActivityCategory(resolvedCode).key,
            code = resolvedCode,
            comment = comment,
            _commentLower = lowerComment,
            level = numLevel,
            class = resolvedClass,
            members = numMembers,
            isHC = hc == "1",
            updated = time(),
            applicantList = {},
            classnum = classnum,
            faction = faction,
            classColor = classColor,
        }, ACTIVITY_MT)
        Meeting.activitiesByCreator[id] = item
        RegisterActivityComment(comment, item)
        table.insert(Meeting.activities, 1, item)
    end

    for _, member in ipairs(Meeting.members) do
        if member == item.unitname then
            Meeting.joinedActivity = item
            break
        end
    end

    Meeting.ScheduleUIUpdate(item:IsChat())
end

function Meeting:OnRequest(name, id, level, class, score, comment, role)
    local activity = Meeting:FindActivity(id)
    if activity and (activity.unitname == Meeting.player or (Meeting.joinedActivity and Meeting.joinedActivity.unitname == id)) then
        local i = -1
        for index, value in ipairs(activity.applicantList) do
            if value.name == name then
                i = index
                break
            end
        end
        if i ~= -1 then
            local applicant = activity.applicantList[i]
            applicant.level = tonumber(level) or 0
            applicant.score = tonumber(score) or 0
            applicant.comment = comment or "_"
            applicant.status = Meeting.APPLICANT_STATUS.None
            applicant.role = role and tonumber(role) or 0
        else
            local applicant = {
                name = name,
                level = tonumber(level) or 0,
                class = Meeting.NumberToClass(tonumber(class) or 0),
                score = tonumber(score) or 0,
                comment = comment or "_",
                status = Meeting.APPLICANT_STATUS.None,
                role = role and tonumber(role) or 0
            }
            table.insert(activity.applicantList, applicant)
        end
        PlaySoundFile("Interface\\AddOns\\Meeting\\assets\\request.ogg")
        if Meeting.NotifyTaskbar then
            Meeting.NotifyTaskbar()
        end

        Meeting.CreatorFrame:UpdateList()
        Meeting.FloatFrame.Update()
    end
end

function Meeting:OnDecline(id, name)
    if name == Meeting.player then
        local activity = Meeting:FindActivity(id)
        if activity then
            activity.applicantStatus = Meeting.APPLICANT_STATUS.Declined
            Meeting.BrowserFrame:UpdateActivity(activity)
            Meeting.BrowserFrame:UpdateList()
        end
    end
    if id ~= Meeting.player and Meeting.joinedActivity and Meeting.joinedActivity.unitname == id then
        local i = -1
        for index, value in ipairs(Meeting.joinedActivity.applicantList) do
            if value.name == name then
                i = index
                break
            end
        end
        if i ~= -1 then
            table.remove(Meeting.joinedActivity.applicantList, i)
            Meeting.CreatorFrame:UpdateList()
        end
    end
    Meeting.FloatFrame.Update()
end

function Meeting:OnMembers(id, members, classnum)
    local activity = Meeting:FindActivity(id)
    if activity then
        activity.members = tonumber(members)
        activity.classnum = classnum
        for i = 1, table.getn(Meeting.activities) do
            if Meeting.activities[i] == activity then
                if i > 1 then
                    table.remove(Meeting.activities, i)
                    table.insert(Meeting.activities, 1, activity)
                end
                break
            end
        end
        Meeting.ScheduleUIUpdate(false)
    end
end

function Meeting:OnClose(id)
    local activity = Meeting:DeleteActivity(id)
    if activity and activity.unitname == Meeting.player then
        Meeting.CreatorFrame.UpdateActivity()
    end

    if Meeting.joinedActivity and Meeting.joinedActivity.unitname == id then
        Meeting.joinedActivity = nil
    end
    Meeting.BrowserFrame:UpdateList()
    Meeting.CreatorFrame:UpdateList()
    Meeting.FloatFrame.Update()
end

function Meeting.DeclinedInvite(playerName)
    local activity = Meeting:FindActivity(Meeting.player)
    if activity then
        for i, applicant in ipairs(activity.applicantList) do
            if applicant.name == playerName then
                applicant.status = Meeting.APPLICANT_STATUS.Declined
                Meeting.CreatorFrame:UpdateList()
                Meeting.FloatFrame.Update()
                break
            end
        end
    end
end

local needUpdate = false
function Meeting:OnVersion(version)
    if needUpdate then
        return
    end
    local major, minor, patch = string.meetingsplit(version, ".")
    if not major or not minor or not patch then
        return
    end
    major, minor, patch = tonumber(major), tonumber(minor), tonumber(patch)
    if major ~= nil and minor ~= nil and patch ~= nil then
        if major > Meeting.VERSION.MAJOR or (major == Meeting.VERSION.MAJOR and minor > Meeting.VERSION.MINOR) or
            (major == Meeting.VERSION.MAJOR and minor == Meeting.VERSION.MINOR and patch > Meeting.VERSION.PATCH) then
            needUpdate = true
        end
    end
    if needUpdate then
        titleFrame:SetText(title .. "  (New version available)")
    end
end

function Meeting.CheckLFTChannel()
    local i = -1
    for index, value in ipairs({ GetChannelList() }) do
        if value == Meeting.channel then
            i = index
            break
        end
    end
    if i == -1 then
        JoinChannelByName(Meeting.channel)
    end
    Meeting.RemoveLFTChannelFromWindows()
end

function Meeting.RemoveLFTChannelFromWindows()
    for windowIndex = 1, 9 do
        local DefaultChannels = { GetChatWindowChannels(windowIndex) }
        for _, v in DefaultChannels do
            if v == Meeting.channel then
                if getglobal("ChatFrame" .. windowIndex) then
                    ChatFrame_RemoveChannel(getglobal("ChatFrame" .. windowIndex), Meeting.channel)
                end
            end
        end
    end
end

C_Timer.NewTicker(5, function()
    local now = time()
    local update = false
    for index = table.getn(Meeting.activities), 1, -1 do
        local activity = Meeting.activities[index]
        local rm = false
        if activity:IsChat() then
            rm = activity.updated + 60 < now
        elseif activity.unitname ~= Meeting.player then
            rm = activity.updated + 120 < now
        end

        if rm then
            update = true
            if Meeting.activitiesByCreator[activity.unitname] == activity then
                Meeting.activitiesByCreator[activity.unitname] = nil
            end
            UnregisterActivityComment(activity.comment, activity)
            table.remove(Meeting.activities, index)
            if Meeting.joinedActivity and Meeting.joinedActivity.unitname == activity.unitname then
                Meeting.joinedActivity = nil
                Meeting.CreatorFrame.UpdateActivity()
                Meeting.CreatorFrame:UpdateList()
            end
        end
    end

    if update then
        Meeting.BrowserFrame:UpdateList()
        Meeting.FloatFrame.Update()
    end
end)

-- 新增：重新过滤活动列表，移除包含屏蔽词的活动 by 武藤纯子酱 2025.12.30
function Meeting:ReFilterActivities()
    local needUpdate = false
    
    -- 从后往前遍历，避免删除时索引错乱
    for i = table.getn(Meeting.activities), 1, -1 do
        local activity = Meeting.activities[i]
        -- 跳过自己的活动
        if activity.unitname ~= Meeting.player then
            -- 检查队长名字和活动说明是否包含屏蔽词
            if Meeting.CheckBlockWords(activity.unitname, activity.unitname) or 
               Meeting.CheckBlockWords(activity.unitname, activity.comment) then
                -- Remove from list and O(1) indices
                if Meeting.activitiesByCreator[activity.unitname] == activity then
                    Meeting.activitiesByCreator[activity.unitname] = nil
                end
                UnregisterActivityComment(activity.comment, activity)
                table.remove(Meeting.activities, i)
                needUpdate = true
                
                -- 如果是已加入的活动，也需要清理
                if Meeting.joinedActivity and Meeting.joinedActivity.unitname == activity.unitname then
                    Meeting.joinedActivity = nil
                end
            end
        end
    end
    
    if needUpdate then
        Meeting.BrowserFrame:UpdateList()
        Meeting.CreatorFrame:UpdateList()
        Meeting.FloatFrame.Update()
    end
end

local hasUnitXP = nil
local lastTaskbarNotify = 0
function Meeting.HasUnitXP()
    if hasUnitXP == nil then
        hasUnitXP = pcall(UnitXP, "nop", "nop") and true or false
    end
    return hasUnitXP
end

function Meeting.IsAFK()
    if type(IsChatAFK) == "function" then
        return IsChatAFK() and true or false
    end
    return Meeting.isAFK and true or false
end

function Meeting.NotifyTaskbar()
    if MEETING_DB and MEETING_DB.notifyTaskbar == 0 then return end
    local now = GetTime()
    if now - lastTaskbarNotify < 5 then return end
    if Meeting.HasUnitXP() then
        lastTaskbarNotify = now
        pcall(UnitXP, "notify", "taskbarIcon")
        -- UnitXP SP3 v94: plays Windows system chime only when WoW is in the background
        pcall(UnitXP, "notify", "systemSound", "SystemAsterisk")
    elseif type(FlashClientIcon) == "function" then
        lastTaskbarNotify = now
        pcall(FlashClientIcon, true)
    end
end

SLASH_MEETING1 = "/meeting"
SlashCmdList["MEETING"] = function(msg, editbox)
    local function mprint(text)
        if DEFAULT_CHAT_FRAME then
            DEFAULT_CHAT_FRAME:AddMessage(text)
        end
    end
    local _, _, cmd, args = string.find(msg or "", "^%s*(%w+)%s*(.*)")
    if not cmd or cmd == "" then
        mprint("Meeting:")
        mprint("  /meeting visible |cffcccccc- Show/Hide float window")
        mprint("  /meeting toggle |cffcccccc- Show/Hide main UI")
        mprint("  /meeting status |cffcccccc- Show channel, DLL mod, and synergy status")
        mprint("  /meeting reset |cffcccccc- Reset")
        mprint("  /meeting block |cffcccccc- Block words management")
        mprint("    /meeting block add <keyword> |cffcccccc- Add block word")
        mprint("    /meeting block del <keyword> |cffcccccc- Delete block word")
        mprint("    /meeting block clear |cffcccccc- Clear block words")
        mprint("    /meeting block list |cffcccccc- List block words")
        return
    end

    cmd = string.lower(cmd)
    if cmd == "status" then
        local chId = GetChannelName(Meeting.channel)
        local hasCAPI = (CLASSIC_API_VERSION ~= nil) and ("v" .. tostring(CLASSIC_API_VERSION)) or "No"
        local hasXP = "No"
        if Meeting.HasUnitXP() then
            local okTag, tag = pcall(UnitXP, "version", "tag")
            hasXP = (okTag and tag) and tostring(tag) or "Yes"
        end
        local hasWT = (type(WoWTranslate_API) == "table" and WoWTranslate_API.IsAvailable and WoWTranslate_API.IsAvailable()) and "Connected" or (type(WoWTranslate_CacheGet) == "function" and "Cache-only" or "No")
        local hasDBB = (type(DBB2) == "table" and DBB2.api) and "Linked" or "No"
        mprint("|cFF00FF00[Meeting Status]|r Channel " .. tostring(Meeting.channel) .. ": " .. (chId ~= 0 and ("Joined (#" .. chId .. ")") or "Not joined"))
        mprint("  Activities: " .. table.getn(Meeting.activities) .. " | ClassicAPI: " .. hasCAPI .. " | UnitXP SP3: " .. hasXP)
        mprint("  WoWTranslate Hub: " .. hasWT .. " | DBB Synergy: " .. hasDBB)
        return
    end
    if cmd == "visible" then
        MEETING_DB.hideFloat = MEETING_DB.hideFloat == 1 and 0 or 1
        if MEETING_DB.hideFloat == 1 then
            Meeting.FloatFrame:Hide()
        else
            Meeting.FloatFrame:Show()
        end
    elseif cmd == "toggle" then
        Meeting:Toggle()
    elseif cmd == "reset" then
        MEETING_DB = {}

		MEETING_DB.blockWords = { -- 新增重置默认屏蔽词 by 武藤纯子酱 2025.12.30
			'Boost',
			'Taobao',
			'Gold',
			'Powerlevel'
		}
        Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
        Meeting.Settings.EnsureDefaults()
		Meeting:ReFilterActivities()

        Meeting.FloatFrame:ClearAllPoints()
        Meeting.FloatFrame:SetPoint("TOP", 0, -20)
        Meeting.FloatFrame:Show()
        MEETING_DB.hideFloat = 0

        Meeting.MainFrame:ClearAllPoints()
        Meeting.MainFrame:SetPoint("CENTER", 0, 0)
        if Meeting.Layout and Meeting.Layout.ResetSize then
            Meeting.Layout.ResetSize()
        end

        Meeting.Settings.Apply()
        Meeting.Minimap.Init()
        if Meeting.SettingsFrame then
            Meeting.SettingsFrame.fontSizeLabel:SetText(tostring(Meeting.Settings.GetFontSize()))
            Meeting.SettingsFrame.borderCheck:SetChecked(Meeting.Settings.UsesBlizzardBorders())
        end
    elseif cmd == "block" then -- 新屏蔽关键词相关命令 by 武藤纯子酱 2025.12.30
        -- 屏蔽词管理功能
        local _, _, subcmd, keyword = string.find(args, "%s?(%w+)%s?(.*)")
        subcmd = string.lower(subcmd or "")
        
        if not MEETING_DB.blockWords then
            MEETING_DB.blockWords = {}
        end
        
        if subcmd == "add" and keyword and keyword ~= "" then
            -- 添加屏蔽词
            keyword = string.trim(keyword)
            local exists = false
            for _, word in ipairs(MEETING_DB.blockWords) do
                if word == keyword then
                    exists = true
                    break
                end
            end
            
            if not exists then
                table.insert(MEETING_DB.blockWords, keyword)
                DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Added block word: " .. keyword)
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: Block word exists: " .. keyword)
            end
            Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
			Meeting:ReFilterActivities()
        elseif subcmd == "del" and keyword and keyword ~= "" then
            -- 删除屏蔽词
            keyword = string.trim(keyword)
            local found = false
            for i, word in ipairs(MEETING_DB.blockWords) do
                if word == keyword then
                    table.remove(MEETING_DB.blockWords, i)
                    found = true
                    break
                end
            end
            
            if found then
                DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Deleted block word: " .. keyword)
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: Block word not found: " .. keyword)
            end
            Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
			Meeting:ReFilterActivities()
        elseif subcmd == "clear" then
            -- 清空屏蔽词
            MEETING_DB.blockWords = {}
            DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Cleared all block words")
            Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
			Meeting:ReFilterActivities()
        elseif subcmd == "list" then
            -- 列出屏蔽词
            if table.getn(MEETING_DB.blockWords) == 0 then
                DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: No block words")
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Current block words (" .. table.getn(MEETING_DB.blockWords) .. "):")
                for i, word in ipairs(MEETING_DB.blockWords) do
                    DEFAULT_CHAT_FRAME:AddMessage("  " .. i .. ". " .. word)
                end
            end
        elseif subcmd == "reset" then
			MEETING_DB.blockWords = { -- 新增重置默认屏蔽词 by 武藤纯子酱 2025.12.30
				'Boost',
				'Taobao',
				'Gold',
				'Powerlevel'
			}
            DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Reset all block words")
            Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
			Meeting:ReFilterActivities()		         
        else
            -- 显示帮助
            DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Block words commands:")
            DEFAULT_CHAT_FRAME:AddMessage("  /meeting block add <keyword> - Add block word")
            DEFAULT_CHAT_FRAME:AddMessage("  /meeting block del <keyword> - Delete block word")
            DEFAULT_CHAT_FRAME:AddMessage("  /meeting block clear - Clear block words")
            DEFAULT_CHAT_FRAME:AddMessage("  /meeting block list - List block words")
            DEFAULT_CHAT_FRAME:AddMessage("  /meeting block reset - Reset block words")
        end
    end
end