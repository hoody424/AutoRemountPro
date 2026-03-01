AutoRemountPro = {}
local ARP = AutoRemountPro

-------------------------------------------------
-- DATABASE / PROFILES
-------------------------------------------------

function ARP:InitDB()
    AutoRemountProDB = AutoRemountProDB or {}
    self.db = AutoRemountProDB

    self.db.enabled = self.db.enabled ~= false
    self.db.delay = self.db.delay or 0.8
    self.db.useFavorites = self.db.useFavorites ~= false
    self.db.zoneProfiles = self.db.zoneProfiles or {}
    self.db.blacklist = self.db.blacklist or {}
    self.db.stats = self.db.stats or { nodes = 0, sessionStart = time() }
end

function ARP:GetCurrentProfile()
    local mapID = C_Map.GetBestMapForUnit("player")
    if not mapID then return self.db end

    if not self.db.zoneProfiles[mapID] then
        self.db.zoneProfiles[mapID] = {}
    end

    return self.db.zoneProfiles[mapID]
end

-------------------------------------------------
-- GATHER TRACKING
-------------------------------------------------

local gatherFrame = CreateFrame("Frame")
gatherFrame:RegisterEvent("UNIT_SPELLCAST_START")

gatherFrame:SetScript("OnEvent", function(_, _, unit)
    if unit ~= "player" then return end

    local spellName = UnitCastingInfo("player")
    if not spellName then return end

    local professionNames = {
        Mining = true,
        Herbalism = true,
        Skinning = true
    }

    for profName in pairs(professionNames) do
        if spellName:find(profName) then
            if IsMounted() then Dismount() end
            ARP.GatherJustHappened = true
            ARP.db.stats.nodes = ARP.db.stats.nodes + 1
            break
        end
    end
end)

-------------------------------------------------
-- SMART MOUNT CORE
-------------------------------------------------

function ARP:IsBlacklisted()
    local mapID = C_Map.GetBestMapForUnit("player")
    return mapID and self.db.blacklist[mapID]
end

function ARP:CanMount()
    if not self.db.enabled then return false end
    if InCombatLockdown() then return false end
    if IsMounted() then return false end
    if IsIndoors() then return false end
    if IsModifierKeyDown() then return false end
    if self:IsBlacklisted() then return false end

    local inInstance, instanceType = IsInInstance()
    if inInstance and instanceType ~= "none" then
        return false
    end

    return true
end

function ARP:GetRandomFavoriteMount()
    local mountIDs = C_MountJournal.GetMountIDs()
    local favorites = {}

    for _, id in ipairs(mountIDs) do
        local _, _, _, _, _, _, _, _, isFavorite, _, isCollected = C_MountJournal.GetMountInfoByID(id)
        if isCollected and isFavorite then
            table.insert(favorites, id)
        end
    end

    if #favorites > 0 then
        return favorites[random(#favorites)]
    end
end

function ARP:SummonSmartMount()
    if not self:CanMount() then return end

    local profile = self:GetCurrentProfile()

    if IsSwimming() then
        if profile.waterMount then
            C_MountJournal.SummonByID(profile.waterMount)
            return
        end
    end

    if IsFlyableArea() then
        local dynamic = C_PlayerInfo and C_PlayerInfo.IsPlayerUsingDynamicFlight and C_PlayerInfo.IsPlayerUsingDynamicFlight()
        if dynamic then
            self:Debug("Dynamic Flight Mode")
        end

        if profile.flyMount then
            C_MountJournal.SummonByID(profile.flyMount)
            return
        end
    end

    if profile.groundMount then
        C_MountJournal.SummonByID(profile.groundMount)
        return
    end

    if self.db.useFavorites then
        local fav = self:GetRandomFavoriteMount()
        if fav then
            C_MountJournal.SummonByID(fav)
        end
    end
end

-------------------------------------------------
-- LOOT HANDLER (THROTTLED)
-------------------------------------------------

local coreFrame = CreateFrame("Frame")
coreFrame:RegisterEvent("ADDON_LOADED")
coreFrame:RegisterEvent("LOOT_CLOSED")

local lastAttempt = 0

coreFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == "AutoRemountPro" then
        ARP:InitDB()
        ARP:CreateSettings()
        print("|cff00ff00AutoRemountPro 4.0 Hardcore geladen.|r")
    end

    if event == "LOOT_CLOSED" then
        if not ARP.GatherJustHappened then return end
        ARP.GatherJustHappened = false

        if GetTime() - lastAttempt < 2 then return end
        lastAttempt = GetTime()

        C_Timer.After(ARP.db.delay, function()
            ARP:SummonSmartMount()
        end)
    end
end)

-------------------------------------------------
-- STATISTICS
-------------------------------------------------

function ARP:GetNodesPerHour()
    local elapsed = time() - self.db.stats.sessionStart
    if elapsed == 0 then return 0 end
    return floor((self.db.stats.nodes / elapsed) * 3600)
end

-------------------------------------------------
-- SETTINGS (MODERN RETAIL API)
-------------------------------------------------

function ARP:CreateSettings()
    local category = Settings.RegisterVerticalLayoutCategory("AutoRemountPro")

    local enableSetting = Settings.RegisterAddOnSetting(
        category,
        "enabled",
        "Enabled",
        self.db.enabled,
        type(self.db.enabled),
        function(value) self.db.enabled = value end
    )

    local favoriteSetting = Settings.RegisterAddOnSetting(
        category,
        "useFavorites",
        "Use Random Favorite Mount if none selected",
        self.db.useFavorites,
        type(self.db.useFavorites),
        function(value) self.db.useFavorites = value end
    )

    Settings.RegisterAddOnCategory(category)
end

-------------------------------------------------
-- SLASH COMMANDS
-------------------------------------------------

SLASH_AUTOREMOUNTPRO1 = "/arp"

SlashCmdList["AUTOREMOUNTPRO"] = function(msg)
    msg = msg:lower()

    if msg == "stats" then
        print("Nodes this session: " .. ARP.db.stats.nodes)
        print("Nodes per hour: " .. ARP:GetNodesPerHour())

    elseif msg == "blacklist" then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            ARP.db.blacklist[mapID] = true
            print("Zone geblacklisted.")
        end

    elseif msg == "unblacklist" then
        local mapID = C_Map.GetBestMapForUnit("player")
        if mapID then
            ARP.db.blacklist[mapID] = nil
            print("Zone entfernt.")
        end

    else
        print("---- AutoRemountPro 4.0 ----")
        print("/arp stats")
        print("/arp blacklist")
        print("/arp unblacklist")
    end
end