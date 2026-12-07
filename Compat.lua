--[[
    API: C_Timer (Pooled single-frame scheduler — zero C++ Frame leaks)
]]
if not C_Timer then
    local activeTimers = {}
    local timerCount = 0
    local schedulerFrame = CreateFrame("Frame")
    schedulerFrame:Hide()

    schedulerFrame:SetScript("OnUpdate", function()
        local dt = arg1 or 0
        -- Snapshot current timer count so timers scheduled inside callbacks run on the NEXT frame
        -- (prevents same-frame infinite recursion on C_Timer.After(0, self)).
        local limit = timerCount
        local i = 1
        while i <= limit do
            local t = activeTimers[i]
            if not t or t.cancelled then
                activeTimers[i] = activeTimers[limit]
                activeTimers[limit] = activeTimers[timerCount]
                activeTimers[timerCount] = nil
                limit = limit - 1
                timerCount = timerCount - 1
            else
                t.elapsed = t.elapsed + dt
                if t.elapsed >= t.duration then
                    t.elapsed = 0
                    local cb = t.callback
                    local keep = false
                    if t.remaining == -1 then
                        keep = true
                    elseif t.remaining > 1 then
                        t.remaining = t.remaining - 1
                        keep = true
                    else
                        t.cancelled = true
                    end
                    if not keep then
                        activeTimers[i] = activeTimers[limit]
                        activeTimers[limit] = activeTimers[timerCount]
                        activeTimers[timerCount] = nil
                        limit = limit - 1
                        timerCount = timerCount - 1
                    else
                        i = i + 1
                    end
                    if type(cb) == "function" then
                        pcall(cb)
                    end
                else
                    i = i + 1
                end
            end
        end
        if timerCount <= 0 then
            timerCount = 0
            schedulerFrame:Hide()
        end
    end)

    local function CreateTimerHandle(duration, callback, remaining)
        if type(duration) ~= "number" or duration < 0 then
            duration = 0
        end
        local entry = {
            duration  = duration,
            elapsed   = 0,
            callback  = callback,
            remaining = remaining or 1,
            cancelled = false,
        }
        timerCount = timerCount + 1
        activeTimers[timerCount] = entry
        schedulerFrame:Show()

        local handle = {}
        function handle:IsCancelled()
            return entry.cancelled
        end
        function handle:Cancel()
            entry.cancelled = true
            entry.callback = nil
        end
        return handle
    end

    C_Timer = {
        After = function(duration, callback)
            CreateTimerHandle(duration, callback, 1)
        end,
        NewTimer = function(duration, callback)
            return CreateTimerHandle(duration, callback, 1)
        end,
        NewTicker = function(duration, callback, iterations)
            local rem = -1
            if type(iterations) == "number" and iterations > 0 then
                rem = iterations
            end
            return CreateTimerHandle(duration, callback, rem)
        end,
    }
end
