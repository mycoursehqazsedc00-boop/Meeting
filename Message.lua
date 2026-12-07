local Message = {}

local strlower = string.lower
local strupper = string.upper
local strfind  = string.find
local strsub   = string.sub
local strbyte  = string.byte
local strlen   = string.len
local tinsert  = table.insert
local tgetn    = table.getn

Meeting.Message = Message
Meeting.blockWords = MEETING_DB.blockWords -- 新增读取配置文件中的屏蔽关键词 by 武藤纯子酱 2025.12.30
local EVENTS = {
    CREATE = "C",
    REQUEST = "R",
    DECLINE = "D",
    MEMBERS = "M",
    CLOSE = "L",
    VERSION = "V",
}

-- Cached pre-lowercased blockWords list (avoids re-lowercasing every word on every chat message)
local cachedBlockLower = {}
local cachedBlockCount = -1
local cachedBlockFirst = nil
local cachedBlockLast  = nil

local function GetLowerBlockWords()
    local bw = Meeting.blockWords
    if not bw then return nil, 0 end
    local n = tgetn(bw)
    if n == 0 then return nil, 0 end
    if n ~= cachedBlockCount or bw[1] ~= cachedBlockFirst or bw[n] ~= cachedBlockLast then
        cachedBlockLower = {}
        local outN = 0
        for i = 1, n do
            local w = bw[i]
            if w and w ~= "" then
                outN = outN + 1
                cachedBlockLower[outN] = strlower(w)
            end
        end
        cachedBlockCount = n
        cachedBlockFirst = bw[1]
        cachedBlockLast  = bw[n]
        cachedBlockLower.n = outN
    end
    return cachedBlockLower, cachedBlockLower.n or 0
end

local function CheckBlockWords(playerName, message, skipDBB, preLowerMessage)
    -- Never block self
    if playerName == Meeting.player then
        return false
    end
    
    -- Skip empty messages
    if not message or message == "" or message == "_" then
        return false
    end
    
    -- Check Meeting block words (pre-lowercased)
    local bwLower, bwCount = GetLowerBlockWords()
    if bwCount > 0 then
        local lowerMessage = preLowerMessage or strlower(message)
        for i = 1, bwCount do
            if strfind(lowerMessage, bwLower[i], 1, true) then
                return true
            end
        end
    end

    -- Shared Blacklist synergy with DifficultBulletinBoard (if loaded)
    if not skipDBB and type(DBB2) == "table" and DBB2.api and type(DBB2.api.IsMessageBlacklisted) == "function" then
        if DBB2.api.IsMessageBlacklisted(message, playerName, true) then
            return true
        end
    end
    
    return false
end

Meeting.CheckBlockWords = CheckBlockWords

function Message.OnRecv(playerName, data)
    local _, event, arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8 = string.meetingsplit(data, ":")
    if event == EVENTS.CREATE then
        -- 检查活动说明中的屏蔽词
        if CheckBlockWords(playerName, arg2) then
            return
        end
        -- 检查队长名字中的屏蔽词
        if CheckBlockWords(playerName, playerName) then
            return
        end
        if Meeting.OnCreate then
            Meeting:OnCreate(playerName, arg1, arg2, arg3, arg4, arg5, arg6, arg7, arg8)
        end
    elseif event == EVENTS.REQUEST then
        if Meeting.OnRequest then
            Meeting:OnRequest(playerName, arg1, arg2, arg3, arg4, arg5, arg6)
        end
    elseif event == EVENTS.DECLINE then
        if Meeting.OnDecline then
            Meeting:OnDecline(playerName, arg1)
        end
    elseif event == EVENTS.MEMBERS then
        if Meeting.OnMembers then
            Meeting:OnMembers(playerName, arg1, arg2)
        end
    elseif event == EVENTS.CLOSE then
        if Meeting.OnClose then
            Meeting:OnClose(playerName)
        end
    elseif event == EVENTS.VERSION then
        if Meeting.OnVersion then
            Meeting:OnVersion(arg1)
        end
    end
end

-- O(textLen) Integer UTF-8 Prefix Bucket Index for ~180+ Meeting activity keywords
-- Replaces ~180 linear string.find calls per non-matching World/China/LFG/HC message.
local function GetLeadUTF8Key(s, pos)
    local b1 = strbyte(s, pos)
    if not b1 then return nil, 1 end
    if b1 < 128 then
        return b1, 1
    elseif b1 >= 224 and b1 <= 239 then
        local b2 = strbyte(s, pos + 1) or 0
        local b3 = strbyte(s, pos + 2) or 0
        return (b1 * 65536) + (b2 * 256) + b3, 3
    elseif b1 >= 194 and b1 <= 223 then
        local b2 = strbyte(s, pos + 1) or 0
        return (b1 * 256) + b2, 2
    elseif b1 >= 240 then
        local b2 = strbyte(s, pos + 1) or 0
        local b3 = strbyte(s, pos + 2) or 0
        local b4 = strbyte(s, pos + 3) or 0
        return ((b1 * 256 + b2) * 256 + b3) * 256 + b4, 4
    end
    return b1, 1
end

local matchBuckets = {}
do
    local distinct = {}
    for _, category in ipairs(Meeting.Categories) do
        for _, value in ipairs(category.children) do
            if value.match then
                for _, match in ipairs(value.match) do
                    local lk = strlower(match)
                    if lk ~= "" and not distinct[lk] then
                        distinct[lk] = true
                        local klen = strlen(lk)
                        local bKey, clen = GetLeadUTF8Key(lk, 1)
                        local bucket = matchBuckets[bKey]
                        if not bucket then
                            bucket = { minLen = klen, n = 0 }
                            matchBuckets[bKey] = bucket
                        elseif klen < bucket.minLen then
                            bucket.minLen = klen
                        end
                        local n = bucket.n + 1
                        bucket.n = n
                        bucket[n] = {
                            key      = lk,
                            keyLen   = klen,
                            leadLen  = clen,
                            nextByte = (klen > clen) and strbyte(lk, clen + 1) or nil,
                            lastByte = strbyte(lk, klen),
                        }
                    end
                end
            end
        end
    end
end

local function MatchesAnyActivityKeyword(lowerMessage)
    local msgLen = strlen(lowerMessage)
    local pos = 1
    while pos <= msgLen do
        local bKey, clen = GetLeadUTF8Key(lowerMessage, pos)
        local bucket = matchBuckets[bKey]
        local remLen = msgLen - pos + 1
        if bucket and remLen >= bucket.minLen then
            local nextB = (remLen > clen) and strbyte(lowerMessage, pos + clen) or nil
            for i = 1, bucket.n do
                local e = bucket[i]
                local endPos = pos + e.keyLen - 1
                if endPos <= msgLen and (not e.nextByte or nextB == e.nextByte) and strbyte(lowerMessage, endPos) == e.lastByte then
                    if e.keyLen == e.leadLen or strsub(lowerMessage, pos, endPos) == e.key then
                        return true
                    end
                end
            end
        end
        pos = pos + clen
    end
    return false
end

function Message.OnRecvFormChat(channel, playerName, message)
    -- ClassicAPI: capture sender class from exact chat GUID (cross-faction)
    if playerName and playerName ~= "" and Meeting._chatClassByName and not Meeting._chatClassByName[playerName]
       and type(GetCurrentChatGUID) == "function" and type(GetPlayerInfoByGUID) == "function" then
        local chatGuid = GetCurrentChatGUID()
        if chatGuid then
            local _, engClass = GetPlayerInfoByGUID(chatGuid)
            if engClass and engClass ~= "" then
                Meeting._chatClassByName[playerName] = engClass
            end
        end
    end

    -- Quest link detection: |Hquest:id:level|h[name]|h (single find)
    local questStart = strfind(message, "|Hquest:", 1, true)
    if questStart then
        local bracketStart = strfind(message, "[", questStart, true)
        if bracketStart then
            local bracketEnd = strfind(message, "]", bracketStart, true)
            if bracketEnd then
                local pipeHStart = strfind(message, "|h", bracketEnd, true)
                if pipeHStart then
                    local linkPart = strsub(message, questStart, pipeHStart + 1)
                    local _, _, questID, questLevel, questName = strfind(
                        linkPart,
                        "|Hquest:(%d+):(%d+)|h%[([^%]]*)%]|h"
                    )
                    if questID and questLevel and questName then
                        if C_QuestLog and type(C_QuestLog.GetTitleForQuestID) == "function"
                           and strsub(GetLocale(), 1, 2) == "en" then
                            local qidNum = tonumber(questID)
                            if qidNum then
                                local localizedTitle = C_QuestLog.GetTitleForQuestID(qidNum)
                                if localizedTitle and localizedTitle ~= "" then
                                    questName = localizedTitle
                                elseif type(C_QuestLog.RequestLoadQuestByID) == "function" then
                                    C_QuestLog.RequestLoadQuestByID(qidNum)
                                end
                            end
                        end
                        if Meeting.OnCreate then
                            Meeting:OnCreate(playerName, "QuestLink",
                                questName,
                                questLevel,
                                "0",
                                "0",
                                "0",
                                nil
                            )
                        end
                        return
                    end
                end
            end
        end
    end

    local activity = Meeting.FindActivity and Meeting:FindActivity(playerName)
    if activity and activity.IsChat and not activity:IsChat() then
        return
    end
    local lowerMessage = strlower(message)
    if strfind(lowerMessage, "求组", 1, true) or strfind(lowerMessage, "lfg", 1, true) then
        return
    end
    if CheckBlockWords(playerName, message, false, lowerMessage) then
        return
    end
    
    -- Get cached pre-lowercased filter keywords (zero alloc on cache hit)
    local matchs, nomatchs = SetMathcKeyWords()
    local shouldMatchAll = Meeting.searchInfo.category == "" or 
                          (Meeting.searchInfo.category ~= "" and Meeting.searchInfo.code == "" and not next(Meeting.searchInfo.codes))
    
    local nomatchCount = tgetn(nomatchs)
    for i = 1, nomatchCount do
        if strfind(lowerMessage, nomatchs[i], 1, true) then
            return
        end
    end
    
    if shouldMatchAll then
        if MatchesAnyActivityKeyword(lowerMessage) then
            if Meeting.OnCreate then
                Meeting:OnCreate(playerName, strupper(channel), message, "0", "0", "0",
                    channel == "hardcore" and "1" or "0", nil, nil, true)
            end
            return
        end
    else
        local matchCount = tgetn(matchs)
        for i = 1, matchCount do
            if strfind(lowerMessage, matchs[i], 1, true) then
                if Meeting.OnCreate then
                    Meeting:OnCreate(playerName, strupper(channel), message, "0", "0", "0",
                        channel == "hardcore" and "1" or "0", nil, nil, true)
                end
                return
            end
        end
    end
end

function Message.Send(event, msg)
    local channel = GetChannelName(Meeting.channel)
    if channel ~= 0 then
        SendChatMessage("Meeting:" .. event .. ":" .. msg, "CHANNEL", nil, channel)
    elseif DEFAULT_CHAT_FRAME then
        DEFAULT_CHAT_FRAME:AddMessage("Please join " .. Meeting.channel .. " channel")
    end
end

function Message.CreateActivity(code, comment)
    if not code or code == "" then
        return
    end
    local faction = UnitFactionGroup("player") or "Neutral" -- english token (e.g. "Alliance"/"Horde"), locale-independent
    local data = string.format("%s:%s:%d:%d:%d:%d:%s:%s", code,
        string.isempty(comment) and "_" or comment, UnitLevel("player"),
        Meeting.ClassToNumber(Meeting.playerClass),
        table.getn(Meeting.members) + 1, Meeting.playerIsHC and 1 or 0, Meeting.EncodeGroupClass(), faction)
    MEETING_DB.activity = {
        code = code,
        comment = comment,
        lastTime = time()
    }
    Message.InvokeSyncActivityTimer()
    Message.Send(EVENTS.CREATE, data)
end

function Message.Request(id, comment, role)
    local data = string.format("%s:%d:%d:%d:%s:%d", id, UnitLevel("player"),
        Meeting.ClassToNumber(Meeting.playerClass), Meeting.GetPlayerScore(), string.isempty(comment) and "_" or comment,
        role)
    Message.Send(EVENTS.REQUEST, data)
end

function Message.Decline(name)
    Message.Send(EVENTS.DECLINE, string.format("%s", name))
end

function Message.SyncMembers(members)
    Message.Send(EVENTS.MEMBERS, string.format("%d:%s", members, Meeting.EncodeGroupClass()))
end

function Message.CloseActivity(leave)
    Message.Send(EVENTS.CLOSE, "")
    if not leave then
        MEETING_DB.activity = nil
    end
end

function Message.SendVersion()
    Message.Send(EVENTS.VERSION, Meeting.VERSION.MAJOR .. "." .. Meeting.VERSION.MINOR .. "." .. Meeting.VERSION.PATCH)
end

local syncTimer = nil

function Message.InvokeSyncActivityTimer()
    if syncTimer then
        syncTimer:Cancel()
    end

    syncTimer = C_Timer.NewTicker(60, function()
        if (Meeting.IsAFK and Meeting.IsAFK()) or Meeting.isAFK then
            return
        end
        local activity = Meeting:FindActivity(Meeting.player)
        if activity then
            Message.CreateActivity(activity.code, activity.comment)
        end
    end, -1)
end