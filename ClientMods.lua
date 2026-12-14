Meeting.Mods = Meeting.Mods or {}

local HAS_CAPI = false
local HAS_NP = false
local HAS_XP3 = false
local detected = false

local function DetectMods()
    HAS_CAPI = (CLASSIC_API_VERSION ~= nil)
    HAS_NP = (type(GetNampowerVersion) == "function")
    HAS_XP3 = pcall(UnitXP, "nop", "nop")
    detected = true
end

local detectFrame = CreateFrame("Frame")
detectFrame:RegisterEvent("PLAYER_LOGIN")
detectFrame:SetScript("OnEvent", function()
    DetectMods()
end)

local function EnsureDetected()
    if not detected then
        DetectMods()
    end
end

function Meeting.Mods.HasClassicAPI()
    EnsureDetected()
    return HAS_CAPI
end

function Meeting.Mods.HasNampower()
    EnsureDetected()
    return HAS_NP
end

function Meeting.Mods.HasUnitXP()
    EnsureDetected()
    return HAS_XP3
end

function Meeting.Mods.GetPlayerItemLevel()
    EnsureDetected()
    if HAS_CAPI and type(GetAverageItemLevel) == "function" then
        local _, equipped = GetAverageItemLevel()
        if equipped and equipped > 0 then
            return math.floor(equipped + 0.5)
        end
    end

    if HAS_NP and type(GetEquippedItems) == "function" and type(GetItemLevel) == "function" then
        local items = GetEquippedItems("player")
        if items then
            local total = 0
            local hasAny = false
            for slot = 1, 18 do
                if slot ~= 4 then
                    local info = items[slot]
                    if info and info.itemId then
                        local ilvl = GetItemLevel(info.itemId)
                        if ilvl and ilvl > 0 then
                            total = total + ilvl
                            hasAny = true
                        end
                    end
                end
            end
            if hasAny then
                local slots = items[17] and 17 or 16
                return math.floor((total / slots) + 0.5)
            end
        end
    end

    return 0
end
