Meeting.Mods = Meeting.Mods or {}

local HAS_CAPI = false
local HAS_NP = false
local HAS_XP3 = false
local detected = false
local cachedEquippedIlvl = 0

local function DetectMods()
    HAS_CAPI = (CLASSIC_API_VERSION ~= nil)
    HAS_NP = (type(GetNampowerVersion) == "function")
    HAS_XP3 = pcall(UnitXP, "nop", "nop")
    detected = true
end

local function RefreshClassicApiIlvl()
    if HAS_CAPI and type(GetAverageItemLevel) == "function" then
        local _, equipped = GetAverageItemLevel()
        if equipped and equipped > 0 then
            cachedEquippedIlvl = math.floor(equipped + 0.5)
        end
    end
end

local detectFrame = CreateFrame("Frame")
detectFrame:RegisterEvent("PLAYER_LOGIN")
detectFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
detectFrame:RegisterEvent("PLAYER_AVG_ITEM_LEVEL_UPDATE")
detectFrame:SetScript("OnEvent", function()
    if event == "PLAYER_LOGIN" then
        DetectMods()
        RefreshClassicApiIlvl()
    elseif event == "PLAYER_ENTERING_WORLD" or event == "PLAYER_AVG_ITEM_LEVEL_UPDATE" then
        if not detected then
            DetectMods()
        end
        RefreshClassicApiIlvl()
    end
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
        RefreshClassicApiIlvl()
        if cachedEquippedIlvl > 0 then
            return cachedEquippedIlvl
        end
    end

    if HAS_NP and type(GetEquippedItems) == "function" and type(GetItemLevel) == "function" then
        local items = GetEquippedItems("player")
        if items then
            local total = 0
            local count = 0
            for slot = 1, 18 do
                if slot ~= 4 then
                    local info = items[slot]
                    if info and info.itemId then
                        local ilvl = GetItemLevel(info.itemId)
                        if ilvl and ilvl > 0 then
                            total = total + ilvl
                            count = count + 1
                        end
                    end
                end
            end
            if count > 0 then
                return math.floor((total / count) + 0.5)
            end
        end
    end

    return 0
end

local ENCHANTABLE_SLOTS = {
    [1] = true,  -- Head
    [3] = true,  -- Shoulder
    [5] = true,  -- Chest
    [7] = true,  -- Legs
    [8] = true,  -- Feet
    [9] = true,  -- Wrist
    [10] = true, -- Hands
    [15] = true, -- Back
    [16] = true, -- MainHand
}

function Meeting.Mods.PeekPlayerGear(playerName)
    EnsureDetected()
    if not HAS_NP or type(GetEquippedItems) ~= "function" or type(GetItemLevel) ~= "function" then
        return nil
    end
    if not playerName or playerName == "" then
        return nil
    end

    local unitRef = nil
    if HAS_CAPI and C_PlayerCache and type(C_PlayerCache.GetPlayerInfoByName) == "function" then
        local _, _, _, _, _, _, _, guid = C_PlayerCache.GetPlayerInfoByName(playerName)
        if guid and guid ~= "" then
            unitRef = guid
        end
    end
    if not unitRef then
        if UnitExists("target") and UnitName("target") == playerName then
            unitRef = "target"
        elseif UnitExists("mouseover") and UnitName("mouseover") == playerName then
            unitRef = "mouseover"
        end
    end
    if not unitRef then
        return nil
    end

    local items = GetEquippedItems(unitRef)
    if not items then
        return nil
    end

    local totalIlvl = 0
    local ilvlCount = 0
    local enchCount = 0
    local enchTotal = 0
    for slot = 1, 18 do
        if slot ~= 4 then
            local info = items[slot]
            if info and info.itemId then
                local ilvl = GetItemLevel(info.itemId)
                if ilvl and ilvl > 0 then
                    totalIlvl = totalIlvl + ilvl
                    ilvlCount = ilvlCount + 1
                end
                if ENCHANTABLE_SLOTS[slot] then
                    enchTotal = enchTotal + 1
                    if info.permanentEnchantId and info.permanentEnchantId > 0 then
                        enchCount = enchCount + 1
                    end
                end
            end
        end
    end
    if ilvlCount == 0 then
        return nil
    end
    return math.floor((totalIlvl / ilvlCount) + 0.5), enchCount, enchTotal
end
