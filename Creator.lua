local Menu = AceLibrary("Dewdrop-2.0")

local creatorFrame = Meeting.GUI.CreateFrame({
    parent = Meeting.MainFrame,
    width = 782,
    height = 390,
    anchor = {
        point = "TOPLEFT",
        relative = Meeting.MainFrame,
        relativePoint = "TOPLEFT",
        x = 10,
        y = -28
    },
    hide = true
})
Meeting.CreatorFrame = creatorFrame

local creatorInfoFrame = Meeting.GUI.CreateFrame({
    parent = creatorFrame,
    width = 250,
    height = 372,
    anchor = {
        point = "TOPLEFT",
        relative = creatorFrame,
        relativePoint = "TOPLEFT",
    }
})

local line = creatorFrame:CreateTexture()
line:SetWidth(0.5)
line:SetHeight(390)
line:SetTexture(1, 1, 1, 0.5)
line:SetPoint("TOPLEFT", creatorInfoFrame, "TOPRIGHT", -10, 0)

local activityTypeTextFrame = Meeting.GUI.CreateText({
    parent = creatorInfoFrame,
    text = "Activity:",
    fontSize = 16,
    anchor = {
        point = "TOPLEFT",
        relative = creatorInfoFrame,
        relativePoint = "TOPLEFT",
        x = 0,
        y = -8
    }
})

local options = {
    type = 'group',
    args = {},
}

for i, value in ipairs(Meeting.Categories) do
    if not value.hide then
        local children = {}

        for j, child in ipairs(value.children) do
            local k = child.key
            local name = child.name
            children[k] = {
                order = j,
                type = "toggle",
                name = name,
                desc = name,
                get = function() return Meeting.createInfo.code == k end,
                set = function()
                    Meeting.createInfo.code = k
                    MeetingCreatorSelectButton:SetText(name)
                    Menu:Close()
                    Meeting.CreatorFrame.UpdateActivity()
                end,
            }
        end

        options.args[value.key] = {
            order = i,
            type = 'group',
            name = value.name,
            desc = value.name,
            args = children,
        }
    end
end

local selectButton = Meeting.GUI.CreateButton({
    parent = creatorInfoFrame,
    name = "MeetingCreatorSelectButton",
    text = "Select Activity",
    width = 140,
    height = 24,
    type = Meeting.GUI.BUTTON_TYPE.PRIMARY,
    anchor = {
        point = "TOPLEFT",
        relative = activityTypeTextFrame,
        relativePoint = "TOPRIGHT",
        x = 6,
        y = 2
    },
    click = function()
        Menu:Open(this)
    end
})

Menu:Register(selectButton,
    'children', function()
        Menu:FeedAceOptionsTable(options)
    end,
    'cursorX', true,
    'cursorY', true,
    'dontHook', true
)

local commentTextFrame = Meeting.GUI.CreateText({
    parent = creatorInfoFrame,
    text = "Description:",
    fontSize = 16,
    anchor = {
        point = "TOPLEFT",
        relative = activityTypeTextFrame,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = -12
    }
})

local commentButton = CreateFrame("Button", nil, creatorInfoFrame)
commentButton:SetWidth(220)
commentButton:SetHeight(140)
commentButton:SetPoint("TOPLEFT", commentTextFrame, "BOTTOMLEFT", 0, -8)
commentButton:SetScript("OnClick", function()
    MeetingCreateEditBox:SetFocus()
end)
Meeting.GUI.SetBackground(commentButton, Meeting.GUI.Theme.Black, Meeting.GUI.Theme.White)

local commentFrame = CreateFrame("EditBox", "MeetingCreateEditBox", commentButton)
commentFrame:SetWidth(220)
commentFrame:SetHeight(140)
commentFrame:SetPoint("TOPLEFT", commentButton, "TOPLEFT", 0, 0)
commentFrame:SetMultiLine(true)
commentFrame:SetJustifyV("TOP")
commentFrame:SetJustifyH("LEFT")
commentFrame:SetMaxBytes(200)
commentFrame:SetAutoFocus(false)
commentFrame:SetFontObject("ChatFontNormal")
commentFrame._focus = false
commentFrame.HasFocus = function(self)
    return self._focus == true
end
commentFrame:SetScript("OnEditFocusGained", function()
    this._focus = true
end)
commentFrame:SetScript("OnEditFocusLost", function()
    this._focus = false
    local text = commentFrame:GetText()
    text = string.gsub(text, "\n", "")
    text = string.gsub(text, ":", "：")
    commentFrame:SetText(text)
    if not Meeting.joinedActivity then
        Meeting.createInfo.comment = text
    end
end)
commentFrame:SetScript("OnEscapePressed", function()
    commentFrame:ClearFocus()
end)

local translateButton
translateButton = Meeting.GUI.CreateButton({
    parent = creatorInfoFrame,
    width = 80,
    height = 22,
    text = "Translate",
    type = Meeting.GUI.BUTTON_TYPE.PRIMARY,
    click = function()
        local text = string.trim(commentFrame:GetText() or "")
        if text == "" then
            DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: Enter a description to translate.")
            return
        end
        if not Meeting.WT or not Meeting.WT.CanTranslateOutgoing() then
            DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: WoWTranslate is not available.")
            return
        end

        this:Disable()
        this:SetText("Translating...")
        Meeting.WT.TranslateOutgoing(text, function(result, err)
            if translateButton then
                translateButton:Enable()
                Meeting.CreatorFrame.UpdateTranslateButton()
            end
            if result then
                commentFrame:SetText(result)
                if not Meeting.joinedActivity then
                    Meeting.createInfo.comment = result
                end
                DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Description translated to "
                    .. Meeting.WT.GetOutgoingTargetLangName() .. ".")
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: "
                    .. (err or "Translation failed") .. ".")
            end
        end)
    end
})
translateButton:ClearAllPoints()
translateButton:SetPoint("LEFT", commentTextFrame, "RIGHT", 8, 0)
Meeting.CreatorFrame.translateButton = translateButton
translateButton:Hide()
translateButton:SetScript("OnEnter", function()
    if not Meeting.WT or not Meeting.WT.CanTranslateOutgoing() then
        return
    end
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetText("Translate description", 1, 1, 1)
    GameTooltip:AddLine("Target language (WoWTranslate outgoing):", 0.8, 0.8, 0.8)
    GameTooltip:AddLine(Meeting.WT.GetOutgoingTargetLangName(), 1, 0.82, 0)
    GameTooltip:Show()
end)
translateButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

function Meeting.CreatorFrame.UpdateTranslateButton()
    local btn = translateButton or Meeting.CreatorFrame.translateButton
    if not btn then
        return
    end
    if not Meeting.WT or not Meeting.WT.IsInstalled() then
        btn:Hide()
        return
    end
    btn:Show()
    if btn:IsEnabled() then
        btn:SetText("Translate")
    end
end

local createButton = Meeting.GUI.CreateButton({
    parent = creatorInfoFrame,
    width = 220,
    height = 24,
    text = "Create Activity",
    type = Meeting.GUI.BUTTON_TYPE.SUCCESS,
    anchor = {
        point = "TOPLEFT",
        relative = commentButton,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = -10
    },
    click = function()
        commentFrame:ClearFocus()
        Meeting.Message.CreateActivity(Meeting.createInfo.code, Meeting.createInfo.comment)
    end
})
createButton:Disable()

local closeButton = Meeting.GUI.CreateButton({
    parent = creatorInfoFrame,
    width = 220,
    height = 24,
    text = "Disband Activity",
    type = Meeting.GUI.BUTTON_TYPE.DANGER,
    anchor = {
        point = "TOPLEFT",
        relative = createButton,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = -10
    },
    click = function()
        Meeting.Message.CloseActivity()
    end
})
closeButton:Disable()

local ANNOUNCE_COOLDOWN = 60
local lastAnnounceTime = 0
local announceTicker = nil
local announceButton

local function FindAnnounceChannel()
    local candidates = { "world", "LookingForGroup", "lfg" }
    for i = 1, table.getn(candidates) do
        local chId, chName = GetChannelName(candidates[i])
        if chId and chId > 0 then
            return chId, chName or candidates[i]
        end
    end
    return nil, nil
end

local function UpdateAnnounceButtonState()
    if not announceButton then return end
    local rem = ANNOUNCE_COOLDOWN - (GetTime() - lastAnnounceTime)
    if rem > 0 and lastAnnounceTime > 0 then
        announceButton:SetText("Announce (" .. math.ceil(rem) .. "s)")
        announceButton:Disable()
        return
    end
    if announceTicker then
        announceTicker:Cancel()
        announceTicker = nil
    end
    announceButton:SetText("Announce")
    if not string.isempty(Meeting.createInfo.code) and Meeting.IsGroupLeader() then
        announceButton:Enable()
    else
        announceButton:Disable()
    end
end

announceButton = Meeting.GUI.CreateButton({
    parent = creatorInfoFrame,
    width = 220,
    height = 24,
    text = "Announce",
    type = Meeting.GUI.BUTTON_TYPE.PRIMARY,
    anchor = {
        point = "TOPLEFT",
        relative = closeButton,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = -10
    },
    click = function()
        local now = GetTime()
        if lastAnnounceTime > 0 and (now - lastAnnounceTime) < ANNOUNCE_COOLDOWN then
            return
        end
        local code = Meeting.createInfo.code
        if string.isempty(code) then
            return
        end
        local chId, chName = FindAnnounceChannel()
        if not chId then
            DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: Join World or LookingForGroup channel to announce.")
            return
        end
        commentFrame:ClearFocus()
        local actName = Meeting.GetActivityInfo(code).name
        local owner = Meeting:OwnerActivity()
        local members = owner and owner.members or (table.getn(Meeting.members) + 1)
        local maxM = Meeting.GetActivityMaxMembers(code)
        local comment = string.trim(commentFrame:GetText() or Meeting.createInfo.comment or "")
        local msg = "[" .. actName .. "] (" .. members .. "/" .. maxM .. ")"
        if comment ~= "" and comment ~= "_" then
            msg = msg .. " - " .. comment
        end
        SendChatMessage(msg, "CHANNEL", nil, chId)
        lastAnnounceTime = now
        DEFAULT_CHAT_FRAME:AddMessage("|cFF00FF00Meeting|r: Announced to " .. chName .. ".")
        UpdateAnnounceButtonState()
        if not announceTicker then
            announceTicker = C_Timer.NewTicker(1, UpdateAnnounceButtonState, ANNOUNCE_COOLDOWN)
        end
    end
})
announceButton:Disable()
announceButton:SetScript("OnEnter", function()
    GameTooltip:SetOwner(this, "ANCHOR_RIGHT")
    GameTooltip:SetText("Broadcast to World / LFG", 1, 1, 1)
    GameTooltip:AddLine("Sends [Activity] (X/Y) - Note to World or LookingForGroup (60s cooldown).", 0.8, 0.8, 0.8, 1)
    GameTooltip:Show()
end)
announceButton:SetScript("OnLeave", function()
    GameTooltip:Hide()
end)

local applicantListHeaderFrame = Meeting.GUI.CreateFrame({
    parent = creatorFrame,
    width = 504,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = creatorInfoFrame,
        relativePoint = "TOPRIGHT",
        x = 0,
        y = 0
    }
})

local nameText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Name",
    fontSize = 14,
    width = 100,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = applicantListHeaderFrame,
        relativePoint = "TOPLEFT",
    }
})

local levelText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Level",
    fontSize = 14,
    width = 50,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = nameText,
        relativePoint = "TOPRIGHT",
    }
})

local roleText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Role",
    fontSize = 14,
    width = 45,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = levelText,
        relativePoint = "TOPRIGHT",
    }
})

local scoreText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Item Level",
    fontSize = 14,
    width = 80,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = roleText,
        relativePoint = "TOPRIGHT",

    }
})

local commentText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Note",
    fontSize = 14,
    width = 145,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = scoreText,
        relativePoint = "TOPRIGHT",
    }
})

local actionText = Meeting.GUI.CreateText({
    parent = applicantListHeaderFrame,
    text = "Action",
    fontSize = 14,
    width = 100,
    height = 24,
    anchor = {
        point = "TOPLEFT",
        relative = commentText,
        relativePoint = "TOPRIGHT",
    }
})

local applicantListFrame = Meeting.GUI.CreateListFrame({
    name = "MeetingApplicantListFrame",
    parent = creatorFrame,
    width = 504,
    height = 336,
    maxDisplay = 20,
    anchor = {
        point = "TOPLEFT",
        relative = applicantListHeaderFrame,
        relativePoint = "BOTTOMLEFT",
        x = 0,
        y = 0
    },
    step = 22,
    display = 14,
    cell = function(f)
        f.OnHover = function(self, isHover)
            if isHover then
                GameTooltip:SetOwner(this, "ANCHOR_RIGHT", 40)
                GameTooltip:SetText(this.applicant.name, this.classColor.r, this.classColor.g, this.classColor.b, 1)
                if (this.applicant.score or 0) > 0 then
                    GameTooltip:AddLine("Item Level: " .. this.applicant.score)
                end
                if Meeting.Mods and Meeting.Mods.PeekPlayerGear then
                    local liveIlvl, enchCount, enchTotal = Meeting.Mods.PeekPlayerGear(this.applicant.name)
                    if liveIlvl and liveIlvl > 0 then
                        GameTooltip:AddLine("Live Gear: ~" .. liveIlvl .. " ilvl (" .. enchCount .. "/" .. enchTotal .. " enchanted)", 0.4, 0.9, 1)
                    end
                end

                local appLevel = this.applicant.level or 0
                local color = GetDifficultyColor(appLevel)
                GameTooltip:AddLine(
                    format('%s |cff%02x%02x%02x%s|r', LEVEL, color.r * 255, color.g * 255, color.b * 255,
                        appLevel), 1, 1, 1)

                if this.applicant.comment ~= "_" then
                    if Meeting.WT and Meeting.WT.AddTooltipLine then
                        Meeting.WT.AddTooltipLine(this.applicant.comment, 0.75, 0.75, 0.75, 1)
                    else
                        GameTooltip:AddLine(this.applicant.comment, 0.75, 0.75, 0.75, 1)
                    end
                end
                GameTooltip:AddLine(" ")
                GameTooltip:AddLine("<Double Click> Whisper", 1, 1, 1, 1)
                GameTooltip:SetWidth(220)
                GameTooltip:Show()
            else
                GameTooltip:Hide()
            end
        end
        f:SetScript("OnDoubleClick", function()
            if this.applicant.name == Meeting.player then
                return
            end
            ChatFrame_OpenChat("/w " .. this.applicant.name .. " ", SELECTED_DOCK_FRAME or DEFAULT_CHAT_FRAME)
        end)

        f.nameFrame = Meeting.GUI.CreateText({
            parent = f,
            text = "",
            fontSize = 14,
            width = 100,
            height = 24,
            anchor = {
                point = "TOPLEFT",
                relative = f,
                relativePoint = "TOPLEFT",
                x = 0,
                y = -6
            }
        })

        f.levelFrame = Meeting.GUI.CreateText({
            parent = f,
            text = "",
            width = 50,
            height = 24,
            fontSize = 14,
            anchor = {
                point = "TOPLEFT",
                relative = f.nameFrame,
                relativePoint = "TOPRIGHT",
                x = 0,
                y = 0
            }
        })

        f.roleFrame = Meeting.GUI.CreateFrame({
            parent = f,
            width = 45,
            height = 24,
            anchor = {
                point = "TOPLEFT",
                relative = f.levelFrame,
                relativePoint = "TOPRIGHT",
                x = 0,
                y = 0
            }
        })

        local tank = f:CreateTexture()
        tank:SetTexture("Interface\\AddOns\\Meeting\\assets\\tank.blp")
        tank:SetWidth(11)
        tank:SetHeight(11)
        f.roleFrame.tank = tank

        local healer = f:CreateTexture()
        healer:SetTexture("Interface\\AddOns\\Meeting\\assets\\healer.blp")
        healer:SetWidth(11)
        healer:SetHeight(11)
        f.roleFrame.healer = healer

        local damage = f:CreateTexture()
        damage:SetTexture("Interface\\AddOns\\Meeting\\assets\\damage.blp")
        damage:SetWidth(11)
        damage:SetHeight(11)
        f.roleFrame.damage = damage

        f.scoreFrame = Meeting.GUI.CreateText({
            parent = f,
            text = "",
            fontSize = 14,
            width = 80,
            height = 24,
            anchor = {
                point = "TOPLEFT",
                relative = f.roleFrame,
                relativePoint = "TOPRIGHT",
                x = 0,
                y = 0
            }
        })

        f.commentFrame = Meeting.GUI.CreateText({
            parent = f,
            text = "",
            fontSize = 14,
            width = 145,
            height = 24,
            anchor = {
                point = "TOPLEFT",
                relative = f.scoreFrame,
                relativePoint = "TOPRIGHT",
                x = 0,
                y = 0
            }
        })

        f.acceptButton = Meeting.GUI.CreateButton({
            parent = f,
            text = "Accept",
            type = Meeting.GUI.BUTTON_TYPE.SUCCESS,
            width = 60,
            height = 18,
            anchor = {
                point = "TOPLEFT",
                relative = f.commentFrame,
                relativePoint = "TOPRIGHT",
                x = 0,
                y = 3
            },
            click = function()
                f.applicant.status = Meeting.APPLICANT_STATUS.Invited
                InviteByName(f.applicant.name)
                this:SetText("Accepted")
                this:Disable()
            end
        })

        f.declineButton = Meeting.GUI.CreateButton({
            parent = f,
            text = "x",
            type = Meeting.GUI.BUTTON_TYPE.DANGER,
            width = 18,
            height = 18,
            anchor = {
                point = "TOPLEFT",
                relative = f.acceptButton,
                relativePoint = "TOPRIGHT",
                x = 4,
                y = 0
            },
            click = function()
                f.applicant.status = Meeting.APPLICANT_STATUS.Declined
                Meeting.Message.Decline(f.applicant.name)
                local activity = Meeting:FindActivity(Meeting.player)
                if activity then
                    local i = -1
                    for index, value in ipairs(activity.applicantList) do
                        if value.name == f.applicant.name then
                            i = index
                            break
                        end
                    end
                    if i ~= -1 then
                        table.remove(activity.applicantList, i)
                        Meeting.CreatorFrame:UpdateList()
                    end
                end
            end
        })
    end
})

local APPLICANT_ROW_FIXED_WIDTH = 100 + 50 + 45 + 80 + 100

applicantListFrame.onLayout = function(listW)
    local commentW = listW - APPLICANT_ROW_FIXED_WIDTH
    if commentW < 80 then
        commentW = 80
    end
    for _, cell in ipairs(applicantListFrame.pool) do
        if cell.commentFrame then
            cell.commentFrame:SetWidth(commentW)
        end
    end
end

Meeting.Layout = Meeting.Layout or {}
Meeting.Layout.creatorInfoFrame = creatorInfoFrame
Meeting.Layout.creatorDividerLine = line
Meeting.Layout.applicantListHeader = applicantListHeaderFrame
Meeting.Layout.applicantListFrame = applicantListFrame

function Meeting.CreatorFrame:UpdateList()
    if not Meeting.CreatorFrame:IsShown() then
        return
    end

    local activity = Meeting.joinedActivity or Meeting:FindActivity(Meeting.player)
    local notLeader = not Meeting.IsGroupLeader()
    applicantListFrame:Reload(activity and table.getn(activity.applicantList) or 0, function(frame, index)
        local applicant = activity.applicantList[index]
        local name = applicant.name

        frame.nameFrame:SetText(name)
        local rgb = Meeting.GetClassRGBColor(applicant.class, name)
        frame.nameFrame:SetTextColor(rgb.r, rgb.g, rgb.b)
        frame.levelFrame:SetText(applicant.level)
        frame.scoreFrame:SetText(applicant.score == 0 and "-" or applicant.score)
        local applicantComment = applicant.comment ~= "_" and applicant.comment or ""
        if Meeting.WT and Meeting.WT.DisplayText then
            frame.commentFrame:SetText(Meeting.WT.DisplayText(applicantComment))
        else
            frame.commentFrame:SetText(applicantComment)
        end

        frame.roleFrame.tank:Hide()
        frame.roleFrame.healer:Hide()
        frame.roleFrame.damage:Hide()

        if applicant.role ~= 0 then
            local prev = nil
            if bit.band(applicant.role, Meeting.Role.Tank) == Meeting.Role.Tank then
                prev = frame.roleFrame.tank
                frame.roleFrame.tank:SetPoint("TOPLEFT", frame.roleFrame, "TOPLEFT", 0, 0)
                frame.roleFrame.tank:Show()
            end
            if bit.band(applicant.role, Meeting.Role.Healer) == Meeting.Role.Healer then
                if prev then
                    frame.roleFrame.healer:SetPoint("TOPLEFT", prev, "TOPRIGHT", 1, 0)
                else
                    frame.roleFrame.healer:SetPoint("TOPLEFT", frame.roleFrame, "TOPLEFT", 0, 0)
                end
                prev = frame.roleFrame.healer
                frame.roleFrame.healer:Show()
            end
            if bit.band(applicant.role, Meeting.Role.Damage) == Meeting.Role.Damage then
                if prev then
                    frame.roleFrame.damage:SetPoint("TOPLEFT", prev, "TOPRIGHT", 1, 0)
                else
                    frame.roleFrame.damage:SetPoint("TOPLEFT", frame.roleFrame, "TOPLEFT", 0, 0)
                end
                frame.roleFrame.damage:Show()
            end
        end

        if notLeader then
            frame.acceptButton:Hide()
            frame.declineButton:Hide()
        else
            frame.acceptButton:Show()
            frame.declineButton:Show()
        end

        if applicant.status == Meeting.APPLICANT_STATUS.Invited then
            frame.acceptButton:SetText("Accepted")
            frame.acceptButton:Disable()
        elseif applicant.status == Meeting.APPLICANT_STATUS.None then
            frame.acceptButton:SetText("Accept")
            frame.acceptButton:Enable()
        elseif applicant.status == Meeting.APPLICANT_STATUS.Declined then
            frame.acceptButton:SetText("Declined")
            frame.acceptButton:Enable()
        end
        frame.applicant = applicant
        frame.classColor = rgb
    end)
end

applicantListFrame.OnScroll = Meeting.CreatorFrame.UpdateList

function Meeting.CreatorFrame.UpdateActivity()
    if not Meeting.MainFrame:IsShown() or not Meeting.CreatorFrame:IsShown() then
        return
    end

    local isLeader = Meeting.IsGroupLeader()
    if isLeader then
        if Meeting.createInfo.code then
            selectButton:SetText(Meeting.GetActivityInfo(Meeting.createInfo.code).name)
        else
            selectButton:SetText("Select Activity")
        end
        if not commentFrame:HasFocus() then
            commentFrame:SetText(Meeting.createInfo.comment or "")
        end
        selectButton:Enable()
        local has = Meeting:OwnerActivity()
        if has then
            createButton:SetText("Edit Activity")
        else
            createButton:SetText("Create Activity")
        end

        if string.isempty(Meeting.createInfo.code) then
            createButton:Disable()
        else
            createButton:Enable()
        end

        if has then
            closeButton:Enable()
        else
            closeButton:Disable()
        end

        if not Meeting.IsGroupLeader() then
            createButton:Hide()
            closeButton:Hide()
            announceButton:Hide()
            translateButton:Hide()
        else
            createButton:Show()
            closeButton:Show()
            announceButton:Show()
            UpdateAnnounceButtonState()
            Meeting.CreatorFrame.UpdateTranslateButton()
        end
    elseif Meeting.joinedActivity then
        selectButton:SetText(Meeting.GetActivityInfo(Meeting.joinedActivity.code).name)
        commentFrame:SetText(Meeting.joinedActivity.comment == "_" and "" or Meeting.joinedActivity.comment or "")
        selectButton:Disable()
        createButton:Hide()
        closeButton:Hide()
        announceButton:Hide()
        translateButton:Hide()
    else
        selectButton:SetText("Select Activity")
        commentFrame:SetText("")
        selectButton:Disable()
        createButton:Hide()
        closeButton:Hide()
        announceButton:Hide()
        translateButton:Hide()
    end
end

Meeting.CreatorFrame.UpdateTranslateButton()
Meeting.CreatorFrame.UpdateActivity()
