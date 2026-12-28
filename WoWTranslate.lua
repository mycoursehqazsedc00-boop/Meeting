Meeting.WT = {}

local strbyte = string.byte
local strlen  = string.len
local strsub  = string.sub
local strgsub = string.gsub
local strfind = string.find
local tinsert = table.insert
local tgetn   = table.getn

local STRINGS = {
    ["-- 成员 --"] = "-- Members --",
    ["<双击>悄悄话"] = "<Double-click> Whisper",
    ["申请加入"] = "Apply to join ",
    ["个"] = "",
}

local MAX_LOCAL_CACHE = 400
local commentCache = {}
local commentCacheCount = 0
local negativeCache = {}
local negativeCacheCount = 0
local cacheTargetLang = nil

local function EnsureCacheLang()
    local lang = (WoWTranslateDB and WoWTranslateDB.incomingToLang) or "en"
    if cacheTargetLang ~= lang then
        commentCache = {}
        commentCacheCount = 0
        negativeCache = {}
        negativeCacheCount = 0
        cacheTargetLang = lang
    end
    return lang
end

local function SetCommentCache(raw, translated)
    EnsureCacheLang()
    negativeCache[raw] = nil
    if commentCache[raw] == nil then
        if commentCacheCount >= MAX_LOCAL_CACHE then
            commentCache = {}
            commentCacheCount = 0
        end
        commentCacheCount = commentCacheCount + 1
    end
    commentCache[raw] = translated
end

local function SetNegativeCache(raw)
    if negativeCache[raw] == nil then
        if negativeCacheCount >= MAX_LOCAL_CACHE then
            negativeCache = {}
            negativeCacheCount = 0
        end
        negativeCacheCount = negativeCacheCount + 1
    end
    negativeCache[raw] = true
end

-- O(1) ring-buffer queue (eliminates O(Q) table.remove(q, 1) shifts)
local translateQueue = {}
local qHead = 1
local qTail = 0
local translateInFlight = 0
local translatePendingByText = {}
local MAX_TRANSLATE_INFLIGHT = 4
local translating = false
local translateBatchId = 0
local activeBatch = nil
local finishBatchScheduled = false
local retryScheduled = false

local OUTGOING_LANG_NAMES = {
    zh = "Chinese",
    en = "English",
    ko = "Korean",
    ja = "Japanese",
    ru = "Russian",
    de = "German",
    fr = "French",
    es = "Spanish",
    pt = "Portuguese",
}

local function PreprocessOutgoing(text)
    if not text then
        return text
    end
    text = string.gsub(text, "(%d+)g([^%a])", "%1G%2")
    text = string.gsub(text, "(%d+)g$", "%1G")
    if string.find(text, "%d+[gG]") then
        text = string.gsub(text, "(%d+)s([^%a])", "%1Y%2")
        text = string.gsub(text, "(%d+)s$", "%1Y")
    end
    return text
end

local function ApplyOutgoingGlossary(text)
    local outFromLang = WoWTranslateDB and WoWTranslateDB.outgoingFromLang or "en"
    if outFromLang == "en" then
        text = PreprocessOutgoing(text)
        if WoWTranslate_CheckOutGlossaryExact then
            local glossaryResult = WoWTranslate_CheckOutGlossaryExact(text)
            if not glossaryResult and WoWTranslate_CheckOutGlossaryPartial then
                glossaryResult = WoWTranslate_CheckOutGlossaryPartial(text)
            end
            if glossaryResult then
                return glossaryResult
            end
        end
    else
        if WoWTranslate_CheckGlossaryExact then
            local glossaryResult = WoWTranslate_CheckGlossaryExact(text)
            if not glossaryResult and WoWTranslate_CheckGlossaryPartial then
                glossaryResult = WoWTranslate_CheckGlossaryPartial(text)
            end
            if glossaryResult then
                return glossaryResult
            end
        end
    end
    return text
end

local function SanitizeMeetingComment(text)
    text = string.gsub(text or "", "\n", "")
    text = string.gsub(text, ":", "：")
    return text
end

-- Returns true only when text is already in English AND the active target language is "en".
-- Strips WoW hyperlink/color escape metadata first so Chinese messages with item links
-- (e.g. "|cffa335ee|Hitem:19019:...|h[Thunderfury]|h|r 来老板") are never misclassified as English.
local function IsLikelyEnglish(text)
    if EnsureCacheLang() ~= "en" then
        return false
    end
    if not text or text == "" then
        return true
    end
    local clean = text
    if strfind(clean, "|", 1, true) then
        clean = strgsub(clean, "|c%x%x%x%x%x%x%x%x", "")
        clean = strgsub(clean, "|r", "")
        clean = strgsub(clean, "|H[^|]*|h", "")
        clean = strgsub(clean, "|h", "")
    end
    local total = strlen(clean)
    if total == 0 then
        return true
    end
    local ascii = 0
    for i = 1, total do
        if strbyte(clean, i) < 128 then
            ascii = ascii + 1
        end
    end
    return (ascii / total) > 0.8
end

function Meeting.WT.IsInstalled()
    return WoWTranslateDB ~= nil
        and (WoWTranslate_CheckGlossary or WoWTranslate_API)
end

function Meeting.WT.IsEnabled()
    if not Meeting.WT.IsInstalled() then
        return false
    end
    return MEETING_DB and MEETING_DB.translateEnabled == 1
end

function Meeting.WT.CanTranslateOutgoing()
    return Meeting.WT.IsInstalled()
        and WoWTranslate_API
        and WoWTranslate_API.IsAvailable()
end

function Meeting.WT.GetOutgoingTargetLang()
    if WoWTranslateDB and WoWTranslateDB.outgoingToLang then
        return WoWTranslateDB.outgoingToLang
    end
    return "zh"
end

function Meeting.WT.GetOutgoingTargetLangName()
    local code = Meeting.WT.GetOutgoingTargetLang()
    return OUTGOING_LANG_NAMES[code] or code
end

function Meeting.WT.UpdateHeaderButtons()
    local toggleBtn = Meeting.MainFrame and Meeting.MainFrame.translateButton
    local refreshBtn = Meeting.MainFrame and Meeting.MainFrame.translateRefreshButton
    if not toggleBtn and not refreshBtn then
        return
    end
    if not Meeting.WT.IsInstalled() then
        if toggleBtn then toggleBtn:Hide() end
        if refreshBtn then refreshBtn:Hide() end
        return
    end
    if toggleBtn then
        toggleBtn:Show()
        toggleBtn:Enable()
        toggleBtn:SetText("Translate")
        if Meeting.WT.IsEnabled() then
            Meeting.GUI.SetBackground(toggleBtn, Meeting.GUI.Theme.Green)
            Meeting.GUI.ApplyButtonType(toggleBtn, Meeting.GUI.BUTTON_TYPE.SUCCESS)
        else
            Meeting.GUI.SetBackground(toggleBtn, Meeting.GUI.Theme.Orange)
            Meeting.GUI.ApplyButtonType(toggleBtn, Meeting.GUI.BUTTON_TYPE.PRIMARY)
        end
    end
    if refreshBtn then
        refreshBtn:Show()
        if translating then
            refreshBtn:Disable()
            refreshBtn:SetText("...")
        else
            refreshBtn:Enable()
            refreshBtn:SetText("Refresh")
            Meeting.GUI.SetBackground(refreshBtn, Meeting.GUI.Theme.Orange)
            Meeting.GUI.ApplyButtonType(refreshBtn, Meeting.GUI.BUTTON_TYPE.PRIMARY)
        end
    end
    if Meeting.Layout and Meeting.Layout.ApplyHeader and Meeting.MainFrame then
        Meeting.Layout.ApplyHeader(Meeting.MainFrame:GetWidth())
    end
end

function Meeting.WT.UpdateHeaderButton()
    Meeting.WT.UpdateHeaderButtons()
end

function Meeting.WT.ApplyVisible()
    if Meeting.BrowserFrame and Meeting.BrowserFrame:IsShown() and Meeting.BrowserFrame.UpdateList then
        Meeting.BrowserFrame:UpdateList()
    end
    if Meeting.CreatorFrame and Meeting.CreatorFrame:IsShown() and Meeting.CreatorFrame.UpdateList then
        Meeting.CreatorFrame:UpdateList()
    end
end

function Meeting.WT.RestoreVisible()
    Meeting.WT.ApplyVisible()
end

function Meeting.WT.SetEnabled(enabled)
    if not MEETING_DB then
        MEETING_DB = {}
    end
    MEETING_DB.translateEnabled = enabled and 1 or 0
    Meeting.WT.ApplyVisible()
    Meeting.WT.UpdateHeaderButtons()
end

function Meeting.WT.ToggleEnabled()
    if not Meeting.WT.IsInstalled() then
        DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: WoWTranslate is not available.")
        return
    end
    Meeting.WT.SetEnabled(not Meeting.WT.IsEnabled())
end

function Meeting.WT.L(text)
    if not text or text == "" then
        return text or ""
    end
    if STRINGS[text] then
        return STRINGS[text]
    end
    if Meeting.WT.IsEnabled() and WoWTranslate_CheckGlossary then
        local glossary = WoWTranslate_CheckGlossary(text)
        if glossary then
            return glossary
        end
    end
    return text
end

function Meeting.WT.FormatClassCount(clsname, count)
    return clsname .. " x" .. count
end

function Meeting.WT.LookupCached(text)
    if not text or text == "" or text == "_" then
        return text or ""
    end
    EnsureCacheLang()
    local hit = commentCache[text]
    if hit then
        return hit
    end
    if negativeCache[text] then
        return text
    end
    if STRINGS[text] then
        SetCommentCache(text, STRINGS[text])
        return STRINGS[text]
    end
    -- Hub v3 single-pass fast-path (checks target cache + exact/full glossary once, zero duplicate work)
    if type(WoWTranslate_LookupSync) == "function" then
        local resolved, ok = WoWTranslate_LookupSync(text)
        if ok and resolved and resolved ~= "" then
            SetCommentCache(text, resolved)
            return resolved
        end
        SetNegativeCache(text)
        return text
    end
    -- Legacy fallback for older WoWTranslate versions
    local quick = Meeting.WT.L(text)
    if quick ~= text then
        SetCommentCache(text, quick)
        return quick
    end
    if WoWTranslate_CacheGet then
        local key = (type(WoWTranslate_GetCacheKeyForTarget) == "function")
            and WoWTranslate_GetCacheKeyForTarget(text) or text
        local cached, found = WoWTranslate_CacheGet(key)
        if found then
            SetCommentCache(text, cached)
            return cached
        end
        cached, found = WoWTranslate_CacheGet("meeting:" .. text)
        if found then
            SetCommentCache(text, cached)
            return cached
        end
    end
    SetNegativeCache(text)
    return text
end

function Meeting.WT.DisplayText(text)
    text = text or ""
    if text == "" or text == "_" then
        return ""
    end
    if not Meeting.WT.IsEnabled() or IsLikelyEnglish(text) then
        return text
    end
    return Meeting.WT.LookupCached(text)
end

function Meeting.WT.TranslateSync(text)
    if not Meeting.WT.IsEnabled() then
        return text or ""
    end
    if not text or text == "" or text == "_" or IsLikelyEnglish(text) then
        return text or ""
    end
    return Meeting.WT.LookupCached(text)
end

local function FlushTranslateWaiters(text, result)
    local waiters = translatePendingByText[text]
    translatePendingByText[text] = nil
    if not waiters then
        return
    end
    for i = 1, table.getn(waiters) do
        waiters[i](result)
    end
end

local function QueueLength()
    return (qTail >= qHead) and (qTail - qHead + 1) or 0
end

local function EnqueueText(text)
    qTail = qTail + 1
    translateQueue[qTail] = text
end

local function DequeueText()
    if qHead > qTail then return nil end
    local text = translateQueue[qHead]
    translateQueue[qHead] = nil
    qHead = qHead + 1
    if qHead > qTail then
        qHead = 1
        qTail = 0
    end
    return text
end

local function RequeueFront(text)
    if qHead > 1 then
        qHead = qHead - 1
        translateQueue[qHead] = text
    else
        tinsert(translateQueue, 1, text)
        qTail = qTail + 1
    end
end

local function PumpTranslateQueue()
    while translateInFlight < MAX_TRANSLATE_INFLIGHT and qHead <= qTail do
        local text = DequeueText()
        if not text or not translatePendingByText[text] then
            -- Skip stale queue entry
        elseif not WoWTranslate_API or not WoWTranslate_API.IsAvailable() then
            FlushTranslateWaiters(text, text)
        else
            translateInFlight = translateInFlight + 1
            local callbackFired = false
            local onDone = function(translation, err)
                callbackFired = true
                translateInFlight = translateInFlight - 1
                if translateInFlight < 0 then translateInFlight = 0 end
                local result = text
                if translation and translation ~= "" then
                    SetCommentCache(text, translation)
                    if type(WoWTranslate_ResolveOrQueue) ~= "function" and type(WoWTranslate_TranslateExternal) ~= "function" and WoWTranslate_CacheSave then
                        WoWTranslate_CacheSave(text, translation)
                    end
                    result = translation
                end
                FlushTranslateWaiters(text, result)
                if err ~= "cancelled" then
                    PumpTranslateQueue()
                end
            end

            -- Hub v3.3 single-pass resolve-or-queue (with dedup callback fan-out & scope cancellation)
            if type(WoWTranslate_ResolveOrQueue) == "function" then
                local syncText, status = WoWTranslate_ResolveOrQueue(text, onDone, "LOW", "Meeting")
                if syncText then
                    translateInFlight = translateInFlight - 1
                    if translateInFlight < 0 then translateInFlight = 0 end
                    SetCommentCache(text, syncText)
                    FlushTranslateWaiters(text, syncText)
                elseif status == "dll_unavailable" or status == "empty" or status == "same_lang" or status == "no_text" then
                    if not callbackFired then
                        translateInFlight = translateInFlight - 1
                        if translateInFlight < 0 then translateInFlight = 0 end
                        FlushTranslateWaiters(text, text)
                    end
                elseif status ~= "queued" and status ~= "dedup_attached" then
                    if not callbackFired then
                        translateInFlight = translateInFlight - 1
                        if translateInFlight < 0 then translateInFlight = 0 end
                        RequeueFront(text)
                        if not retryScheduled then
                            retryScheduled = true
                            local delay = 0.25
                            if status == "rate_limited" and WoWTranslate_API and WoWTranslate_API.GetRateLimitInfo then
                                local isLim, secs = WoWTranslate_API.GetRateLimitInfo()
                                if isLim and secs and secs > 0 then
                                    delay = secs + 0.5
                                else
                                    delay = 2.0
                                end
                            end
                            C_Timer.After(delay, function()
                                retryScheduled = false
                                PumpTranslateQueue()
                            end)
                        end
                    end
                    return
                end
            else
                local ok
                if type(WoWTranslate_TranslateExternal) == "function" then
                    ok = WoWTranslate_TranslateExternal(text, onDone, "LOW")
                else
                    ok = WoWTranslate_API.Translate(text, onDone, "zh", "LOW")
                end
                if not ok then
                    if not callbackFired then
                        translateInFlight = translateInFlight - 1
                        if translateInFlight < 0 then translateInFlight = 0 end
                        RequeueFront(text)
                        if not retryScheduled then
                            retryScheduled = true
                            C_Timer.After(0.25, function()
                                retryScheduled = false
                                PumpTranslateQueue()
                            end)
                        end
                    end
                    return
                end
            end
        end
    end
end

function Meeting.WT.TranslateIncoming(text, callback)
    if not callback then
        return
    end
    if not text or text == "" or text == "_" then
        callback(text or "")
        return
    end
    if IsLikelyEnglish(text) then
        callback(text)
        return
    end
    local sync = Meeting.WT.LookupCached(text)
    if sync ~= text then
        callback(sync)
        return
    end
    if not WoWTranslate_API or not WoWTranslate_API.IsAvailable() then
        callback(text)
        return
    end

    if not translatePendingByText[text] then
        translatePendingByText[text] = {}
        EnqueueText(text)
    end
    tinsert(translatePendingByText[text], callback)
    PumpTranslateQueue()
end

function Meeting.WT.CancelPending()
    while qHead <= qTail do
        local queuedText = DequeueText()
        if queuedText then
            FlushTranslateWaiters(queuedText, queuedText)
        end
    end
    if WoWTranslate_API and WoWTranslate_API.CancelScope then
        WoWTranslate_API.CancelScope("Meeting")
    end
end

local function UTF8SafeTruncate(str, maxBytes)
    if not str or strlen(str) <= maxBytes then
        return str
    end
    local nextB = strbyte(str, maxBytes + 1)
    if not nextB or nextB < 128 or nextB >= 192 then
        return strsub(str, 1, maxBytes)
    end
    local i = maxBytes
    while i > 0 do
        local b = strbyte(str, i)
        if b < 128 or b >= 192 then
            return strsub(str, 1, i - 1)
        end
        i = i - 1
    end
    return ""
end

function Meeting.WT.TranslateOutgoing(text, callback)
    if not callback then
        return
    end
    text = string.trim(text or "")
    if text == "" then
        callback(nil, "Description is empty")
        return
    end
    if not Meeting.WT.CanTranslateOutgoing() then
        callback(nil, "WoWTranslate is not available")
        return
    end

    local textToTranslate = ApplyOutgoingGlossary(text)
    WoWTranslate_API.TranslateOutgoing(textToTranslate, function(translation, err)
        if translation and translation ~= "" then
            translation = SanitizeMeetingComment(translation)
            translation = UTF8SafeTruncate(translation, 200)
            callback(translation, nil)
        else
            callback(nil, err or "Translation failed")
        end
    end)
end

local function TranslateFontString(fontString, text, stillValid, batch)
    if not fontString or not text or text == "" or text == "_" or IsLikelyEnglish(text) then
        return
    end

    batch.pending = batch.pending + 1
    Meeting.WT.TranslateIncoming(text, function(result)
        batch.pending = batch.pending - 1
        if batch.id ~= translateBatchId then
            Meeting.WT.ScheduleFinishTranslateBatch()
            return
        end
        if stillValid and not stillValid() then
            Meeting.WT.ScheduleFinishTranslateBatch()
            return
        end
        if Meeting.WT.IsEnabled() then
            fontString:SetText(result)
        end
        Meeting.WT.ScheduleFinishTranslateBatch()
    end)
end

function Meeting.WT.ScheduleFinishTranslateBatch()
    if finishBatchScheduled then return end
    finishBatchScheduled = true
    C_Timer.After(0, function()
        finishBatchScheduled = false
        Meeting.WT.TryFinishTranslateBatch()
    end)
end

function Meeting.WT.TryFinishTranslateBatch()
    if not translating or not activeBatch then
        return
    end
    if activeBatch.pending > 0 then
        return
    end
    if translateInFlight > 0 or QueueLength() > 0 then
        return
    end

    translating = false
    activeBatch = nil
    Meeting.WT.UpdateHeaderButtons()
    if Meeting.WT.IsEnabled() then
        Meeting.WT.ApplyVisible()
    end
end

function Meeting.WT.RefreshVisible()
    if translating then
        return
    end
    Meeting.WT.TranslateVisible()
end

function Meeting.WT.TranslateVisible()
    if not Meeting.WT.IsInstalled() then
        DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: WoWTranslate is not available.")
        return
    end
    if not WoWTranslate_API or not WoWTranslate_API.IsAvailable() then
        DEFAULT_CHAT_FRAME:AddMessage("|cFFFF0000Meeting|r: WoWTranslate API is unavailable.")
        return
    end

    translateBatchId = translateBatchId + 1
    local batchId = translateBatchId
    activeBatch = { id = batchId, pending = 0 }
    translating = true
    Meeting.WT.UpdateHeaderButtons()

    local batch = activeBatch

    local listFrame = Meeting.Layout and Meeting.Layout.activityListFrame
    if listFrame and listFrame.pool and Meeting.BrowserFrame and Meeting.BrowserFrame:IsShown() then
        for _, cell in ipairs(listFrame.pool) do
            if cell:IsShown() and cell.activity then
                local activity = cell.activity
                local comment = activity.comment ~= "_" and activity.comment or ""
                if comment ~= "" and not IsLikelyEnglish(comment) then
                    TranslateFontString(cell.commentFrame, comment, function()
                        return cell.activity == activity
                    end, batch)
                end
            end
        end
    end

    local applicantList = Meeting.Layout and Meeting.Layout.applicantListFrame
    if applicantList and applicantList.pool and Meeting.CreatorFrame and Meeting.CreatorFrame:IsShown() then
        for _, cell in ipairs(applicantList.pool) do
            if cell:IsShown() and cell.applicant then
                local applicant = cell.applicant
                local comment = applicant.comment ~= "_" and applicant.comment or ""
                TranslateFontString(cell.commentFrame, comment, function()
                    return cell.applicant == applicant
                end, batch)
            end
        end
    end

    Meeting.WT.ScheduleFinishTranslateBatch()

    C_Timer.After(35, function()
        if translating and activeBatch and activeBatch.id == batchId then
            translating = false
            activeBatch = nil
            Meeting.WT.UpdateHeaderButtons()
            if Meeting.WT.IsEnabled() then
                Meeting.WT.ApplyVisible()
            end
        end
    end)
end

function Meeting.WT.SetFontStringText(fontString, text)
    if fontString then
        fontString:SetText(text or "")
    end
end

function Meeting.WT.AddTooltipLine(text, r, g, b, a)
    if not text or text == "" or text == "_" then
        return
    end
    GameTooltip:AddLine(Meeting.WT.TranslateSync(text), r or 1, g or 1, b or 1, a or 1)
end

-- Subscribe to WoWTranslate Hub ON_TRANSLATED push events (O(1) activity lookup + debounced UI)
local wtHubFrame = CreateFrame("Frame")
wtHubFrame:RegisterEvent("PLAYER_LOGIN")
wtHubFrame:SetScript("OnEvent", function()
    if type(WoWTranslate_RegisterCallback) ~= "function" then return end
    WoWTranslate_RegisterCallback("ON_TRANSLATED", function(rawText, translated, targetLang, reconstructed, templateKey)
        if not rawText or rawText == "" or not translated or translated == "" then return end
        local activeTarget = (WoWTranslateDB and WoWTranslateDB.incomingToLang) or "en"
        if targetLang and targetLang ~= activeTarget then return end

        -- Fast-skip unrelated chat (Guild/Say/Whisper) so commentCache is never polluted
        local hasWaiter = (translatePendingByText[rawText] ~= nil)
        local hasActivity = (Meeting.activitiesByComment and Meeting.activitiesByComment[rawText] ~= nil)
        local tmplBucket = (templateKey and templateKey ~= "" and Meeting.activitiesByTemplate)
            and Meeting.activitiesByTemplate[templateKey] or nil
        if not hasWaiter and not hasActivity and not tmplBucket then return end

        local finalText = (reconstructed and reconstructed ~= "") and reconstructed
            or ((type(WoWTranslate_ReconstructMessage) == "function") and WoWTranslate_ReconstructMessage(rawText, translated) or translated)
        SetCommentCache(rawText, finalText)
        if hasWaiter then
            FlushTranslateWaiters(rawText, finalText)
        end
        if tmplBucket then
            for i = 1, table.getn(tmplBucket) do
                local act = tmplBucket[i]
                if act and act.comment and act.comment ~= rawText and act.comment ~= "_" then
                    local sibText = (type(WoWTranslate_ReconstructMessage) == "function")
                        and WoWTranslate_ReconstructMessage(act.comment, translated) or translated
                    SetCommentCache(act.comment, sibText)
                end
            end
        end
        if (hasActivity or tmplBucket) and Meeting.WT.IsEnabled() and Meeting.BrowserFrame and Meeting.BrowserFrame:IsShown() then
            if Meeting.ScheduleUIUpdate then
                Meeting.ScheduleUIUpdate(false)
            else
                Meeting.BrowserFrame:UpdateList()
            end
        end
    end)
end)
