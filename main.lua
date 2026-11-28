--!nocheck
-- ============================================================================
-- Grimwilds — Principal Production Full AFK Auto-Play Script (MacLib Edition)
-- Live-Verified via Roblox MCP & Decompiled Client Source:
--   Lobby / Hub : Place 131265944306448
--   Main Dungeon: Place 80862109700822
-- ============================================================================

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TeleportService = game:GetService("TeleportService")
local VirtualUser = game:GetService("VirtualUser")

local LocalPlayer = Players.LocalPlayer
while not LocalPlayer do
    task.wait(0.1)
    LocalPlayer = Players.LocalPlayer
end

local LOBBY_PLACE_ID = 131265944306448
local DUNGEON_PLACE_ID = 80862109700822

-- ============================================================================
-- SINGLETON CLEANUP, THREAD IDENTITY BRIDGE & CONFIGURATION
-- ============================================================================
local env = (type(getgenv) == "function" and getgenv()) or _G

if type(env.GrimwildsAutoCleanup) == "function" then
    pcall(env.GrimwildsAutoCleanup)
end

local DEFAULT_CONFIG = {
    -- Tab 1: Main
    Enabled = true,
    GameSpeed = 2,                  -- 1 or 2
    TryContinueSavedRun = true,
    AutoStartLobby = true,
    AutoPlayAgain = true,
    AutoRecoverTeleport = true,

    -- Tab 2: Combat
    AutoAttack = true,
    TargetPriority = "Weakest",     -- "Weakest" or "Strongest"
    PrioritizeLethal = true,
    CombatHealThreshold = 0.45,     -- 0.10 .. 0.90
    AutoSummonBoss = true,
    UseOvercharge = true,
    UseGearSkills = true,
    UseSpecialSkills = true,        -- Picks/SummonPicker, KnifeVolley, BlessVolley
    AutoUsePotions = true,
    AutoGuard = true,
    QueueOutOfTurn = false,
    AutoStruggleQTE = true,

    -- Tab 3: Custom Skill Priority
    UseSkillPriority = false,
    HealBeforePriority = true,
    SkillPriority = {},             -- Ordered array of action IDs (#1 runs first)

    -- Tab 4: Adventure (Camp, Craft, Awaken, Trader, Bounty, Drafts, Voting, Gather)
    AutoCraftGear = true,
    AutoCraftConsumables = true,
    AutoEquipGear = true,
    AutoAwakenGear = true,
    AutoEatMeals = true,
    AutoSpendStats = true,
    AutoCampReady = true,
    CampHealThreshold = 0.70,       -- 0.20 .. 0.95
    AutoBountyAccept = true,
    AutoBountyClaim = true,
    AutoTrader = true,
    AutoBoonPick = true,
    AutoRerollBadBoons = true,
    AutoTakeRelic = true,
    BargainChoice = "Refuse",       -- "Refuse" or "Sell"
    AutoVotePaths = true,
    AutoVoteEvents = true,
    AutoGather = true,
    CampPathThreshold = 0.60,       -- 0.20 .. 0.90
    AvoidBossThreshold = 0.65,      -- 0.20 .. 0.95
    FleeGatherAtStage = 3,          -- 1 .. 3

    -- Tab 5: Settings
    LoopInterval = 0.25,            -- 0.10 .. 1.00s
    MovementMode = "Pathfind + Sprint", -- "Pathfind + Sprint" | "Direct Walk + Sprint" | "Velocity Glide"
    AutoSprint = true,              -- Uses game's legal 24-speed Sprint while moving
    GatherWalkTimeout = 8,          -- 3 .. 20s
}

env.GrimwildsAutoConfig = env.GrimwildsAutoConfig or {}
local Config = env.GrimwildsAutoConfig
for k, v in pairs(DEFAULT_CONFIG) do
    if Config[k] == nil then
        if type(v) == "table" then
            Config[k] = table.clone(v)
        else
            Config[k] = v
        end
    end
end
if type(Config.SkillPriority) ~= "table" then
    Config.SkillPriority = {}
end

local Running = true
local Connections = {}
local LoadedWindow = nil
local ActiveTweenCleanup = nil
local LastTeleportFailedAt = 0

-- Executor threads run at Identity 8 (RobloxScript), which blocks native game ModuleScript
-- require() inside UIHandler/InventoryHandler, while MacLib UI needs Identity 8.
-- Bridging identities ensures 0 capability errors and 0 RobloxScript require errors.
local HAS_GET_IDENTITY = (type(getthreadidentity) == "function")
local HAS_SET_IDENTITY = (type(setthreadidentity) == "function")
local EXECUTOR_IDENTITY = (HAS_GET_IDENTITY and getthreadidentity()) or 8
local GAME_SCRIPT_IDENTITY = 2

local function callWithIdentity(targetId, fn, ...)
    if HAS_GET_IDENTITY and HAS_SET_IDENTITY then
        local prev = getthreadidentity()
        if prev ~= targetId then
            pcall(setthreadidentity, targetId)
        end
        local ok, r1, r2, r3 = pcall(fn, ...)
        if prev ~= targetId then
            pcall(setthreadidentity, prev)
        end
        return ok, r1, r2, r3
    end
    return pcall(fn, ...)
end

env.GrimwildsAutoCleanup = function()
    Running = false
    if type(ActiveTweenCleanup) == "function" then
        pcall(ActiveTweenCleanup)
        ActiveTweenCleanup = nil
    end
    for i = #Connections, 1, -1 do
        local c = Connections[i]
        if c and c.Disconnect then
            pcall(c.Disconnect, c)
        end
        Connections[i] = nil
    end
    if LoadedWindow and type(LoadedWindow.Unload) == "function" then
        callWithIdentity(EXECUTOR_IDENTITY, function()
            LoadedWindow:Unload()
        end)
    end
end

-- ============================================================================
-- ANTI-AFK & TELEPORT FAILURE MONITOR
-- ============================================================================
table.insert(Connections, LocalPlayer.Idled:Connect(function()
    callWithIdentity(EXECUTOR_IDENTITY, function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.zero)
    end)
end))

table.insert(Connections, TeleportService.TeleportInitFailed:Connect(function(_player, teleportResult, errorMessage)
    if Config.AutoRecoverTeleport then
        LastTeleportFailedAt = os.clock()
        env.GrimwildsAutoLastTeleportError = tostring(teleportResult) .. ": " .. tostring(errorMessage)
    end
end))

-- ============================================================================
-- CLASS PROFILES & STAT WEIGHTS
-- ============================================================================
local CLASS_PROFILES = {
    Warrior      = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Berserker    = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Brawler      = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Devourer     = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Rogue        = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Mistwalker   = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Ranger       = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Wizard       = { Primary = "Intelligence", Secondary = "Constitution", Archetype = "Magic" },
    Stormslinger = { Primary = "Intelligence", Secondary = "Constitution", Archetype = "Magic" },
    Soulwarden   = { Primary = "Intelligence", Secondary = "Constitution", Archetype = "Magic" },
    Priest       = { Primary = "Faith",        Secondary = "Constitution", Archetype = "Holy" },
    Paladin      = { Primary = "Strength",     Secondary = "Faith",        Archetype = "Holy" },
}

local BASE_STAT_WEIGHTS = {
    BaseDamage      = 4.5,
    Damage          = 2.2,
    PhysDamage      = 1.8,
    MagicDamage     = 1.8,
    HolyDamage      = 1.8,
    CritChance      = 2.0,
    CritDamage      = 1.2,
    Lifesteal       = 4.0,
    MaxHealth       = 2.0,
    Health          = 1.5,
    BlockChance     = 1.4,
    BlockAmount     = 1.0,
    DodgeChance     = 1.8,
    MaxMana         = 1.0,
    ManaRegen       = 1.6,
    Healing         = 1.6,
    InitiativeBonus = 1.1,
    Strength        = 2.5,
    Constitution    = 2.4,
    Dexterity       = 2.5,
    Intelligence    = 2.5,
    Faith           = 2.5,
}

-- ============================================================================
-- DYNAMIC SKILL REGISTRY BRIDGE (SHARED BETWEEN UI & DUNGEON ENGINE)
-- ============================================================================
local SkillBridge = {
    ActionNameResolver = function(actId)
        return tostring(actId)
    end,
    ScanOwnedSkills = nil, -- Bound by runDungeon() once modules load
    SelectedDropdownOption = nil,
    MoveCursor = nil,
    RefreshOwnedDropdown = nil,
    RefreshQueueLabel = nil,
}

local function formatSkillOption(actId)
    local disp = SkillBridge.ActionNameResolver(actId)
    if disp and disp ~= "" and disp ~= actId then
        return string.format("%s (%s)", disp, actId)
    end
    return string.format("%s (%s)", actId, actId)
end

local function parseActionIdFromOption(optStr)
    if type(optStr) ~= "string" or optStr == "" then
        return nil
    end
    local inside = optStr:match("%(([%w_]+)%)$")
    if inside and inside ~= "" then
        return inside
    end
    if not optStr:find("Scan in Dungeon", 1, true) and not optStr:find("No skills", 1, true) then
        return optStr
    end
    return nil
end

local function normalizeDropdownValue(val, fallback)
    if type(val) == "table" then
        local k, v = next(val)
        if type(k) == "number" and v ~= nil then
            return tostring(v)
        elseif type(k) == "string" then
            return k
        end
        return fallback
    elseif val ~= nil then
        return tostring(val)
    end
    return fallback
end

-- ============================================================================
-- 1. MACLIB UI CONSTRUCTION (5 TABS + DYNAMIC SKILL PRIORITY)
-- ============================================================================
local function createUI()
    local statusLabel = nil
    local vitalsLabel = nil
    local priorityQueueLabel = nil
    local ownedSkillDropdown = nil
    local lastStatusStr = ""
    local lastVitalsStr = ""

    local function safeCreateLabel(section, text)
        local obj = nil
        callWithIdentity(EXECUTOR_IDENTITY, function()
            local ok, res = pcall(function()
                return section:Label({ Text = text })
            end)
            if ok and res then
                obj = res
            else
                pcall(function()
                    obj = section:Label(text)
                end)
            end
        end)
        return obj
    end

    local function safeUpdateLabel(lblObj, text)
        if not lblObj then return end
        callWithIdentity(EXECUTOR_IDENTITY, function()
            if type(lblObj.UpdateName) == "function" then
                lblObj:UpdateName(text)
            elseif type(lblObj.SetText) == "function" then
                lblObj:SetText(text)
            end
        end)
    end

    local function refreshQueueDisplay()
        local q = Config.SkillPriority
        if type(q) ~= "table" or #q == 0 then
            safeUpdateLabel(priorityQueueLabel, "Queue empty (Smart Auto)")
            return
        end
        local lines = {}
        for i, actId in ipairs(q) do
            local disp = SkillBridge.ActionNameResolver(actId)
            local marker = (SkillBridge.MoveCursor == i) and " *" or ""
            if disp and disp ~= actId then
                table.insert(lines, string.format("%d. %s (%s)%s", i, disp, actId, marker))
            else
                table.insert(lines, string.format("%d. %s%s", i, tostring(actId), marker))
            end
        end
        safeUpdateLabel(priorityQueueLabel, table.concat(lines, "\n"))
    end

    local function refreshOwnedDropdownOptions(ownedIds)
        if not ownedSkillDropdown then return end
        local opts = {}
        if type(ownedIds) == "table" then
            for _, actId in ipairs(ownedIds) do
                table.insert(opts, formatSkillOption(actId))
            end
        end
        if #opts == 0 then
            opts = { "No skills detected yet (enter Dungeon)" }
            SkillBridge.SelectedDropdownOption = nil
        else
            local currentValid = false
            for _, o in ipairs(opts) do
                if o == SkillBridge.SelectedDropdownOption then
                    currentValid = true
                    break
                end
            end
            if not currentValid then
                SkillBridge.SelectedDropdownOption = opts[1]
            end
        end
        env.GrimwildsAutoOwnedSkillOptions = opts

        callWithIdentity(EXECUTOR_IDENTITY, function()
            if type(ownedSkillDropdown.ClearOptions) == "function" then
                ownedSkillDropdown:ClearOptions()
            end
            if type(ownedSkillDropdown.InsertOptions) == "function" then
                ownedSkillDropdown:InsertOptions(opts)
            end
        end)
    end

    SkillBridge.RefreshQueueLabel = refreshQueueDisplay
    SkillBridge.RefreshOwnedDropdown = refreshOwnedDropdownOptions

    local okUI, uiErr = callWithIdentity(EXECUTOR_IDENTITY, function()
        local MacLib = loadstring(game:HttpGet("https://github.com/biggaboy212/Maclib/releases/latest/download/maclib.txt"))()

        pcall(function()
            MacLib:SetFolder("GrimwildsAuto")
        end)

        local Window = MacLib:Window({
            Title = "Grimwilds Auto",
            Subtitle = "Full AFK Auto-Play",
            Size = UDim2.fromOffset(780, 580),
            DragStyle = 1,
            ShowUserInfo = true,
            Keybind = Enum.KeyCode.RightControl,
            AcrylicBlur = true,
        })
        LoadedWindow = Window

        local TabGroup = Window:TabGroup()

        local MainTab = TabGroup:Tab({
            Name = "Main",
            Image = "rbxassetid://18821914323",
        })
        local CombatTab = TabGroup:Tab({
            Name = "Combat",
            Image = "rbxassetid://18821914323",
        })
        local PriorityTab = TabGroup:Tab({
            Name = "Skill Priority",
            Image = "rbxassetid://18821914323",
        })
        local AdventureTab = TabGroup:Tab({
            Name = "Adventure",
            Image = "rbxassetid://18821914323",
        })
        local SettingsTab = TabGroup:Tab({
            Name = "Settings",
            Image = "rbxassetid://18821914323",
        })

        -- ====================================================================
        -- TAB 1: MAIN
        -- ====================================================================
        local MainLeft = MainTab:Section({ Side = "Left" })
        local MainRight = MainTab:Section({ Side = "Right" })

        MainLeft:Toggle({
            Name = "Enable Auto-Play (Master)",
            Default = Config.Enabled,
            Callback = function(state)
                Config.Enabled = state
            end,
        }, "Enabled")

        statusLabel = safeCreateLabel(MainLeft, "Status: Initializing...")
        vitalsLabel = safeCreateLabel(MainLeft, "State: - | Class: - | HP: - | MP: -")

        MainRight:Dropdown({
            Name = "Game Speed",
            Multi = false,
            Required = true,
            Options = { "1", "2" },
            Default = (Config.GameSpeed == 1) and 1 or 2,
            Callback = function(val)
                local num = tonumber(normalizeDropdownValue(val, "2"))
                Config.GameSpeed = (num == 1) and 1 or 2
            end,
        }, "GameSpeed")

        MainRight:Toggle({
            Name = "Try Continue Saved Run",
            Default = Config.TryContinueSavedRun,
            Callback = function(state)
                Config.TryContinueSavedRun = state
            end,
        }, "TryContinueSavedRun")

        MainRight:Toggle({
            Name = "Auto Start Lobby",
            Default = Config.AutoStartLobby,
            Callback = function(state)
                Config.AutoStartLobby = state
            end,
        }, "AutoStartLobby")

        MainRight:Toggle({
            Name = "Auto Play Again",
            Default = Config.AutoPlayAgain,
            Callback = function(state)
                Config.AutoPlayAgain = state
            end,
        }, "AutoPlayAgain")

        MainRight:Toggle({
            Name = "Auto Recover Teleport",
            Default = Config.AutoRecoverTeleport,
            Callback = function(state)
                Config.AutoRecoverTeleport = state
            end,
        }, "AutoRecoverTeleport")

        -- ====================================================================
        -- TAB 2: COMBAT
        -- ====================================================================
        local CombatLeft = CombatTab:Section({ Side = "Left" })
        local CombatRight = CombatTab:Section({ Side = "Right" })

        CombatLeft:Toggle({
            Name = "Auto Attack",
            Default = Config.AutoAttack,
            Callback = function(state)
                Config.AutoAttack = state
            end,
        }, "AutoAttack")

        CombatLeft:Dropdown({
            Name = "Target Priority",
            Multi = false,
            Required = true,
            Options = { "Weakest", "Strongest" },
            Default = (Config.TargetPriority == "Strongest") and 2 or 1,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, "Weakest")
                Config.TargetPriority = (picked == "Strongest") and "Strongest" or "Weakest"
            end,
        }, "TargetPriority")

        CombatLeft:Toggle({
            Name = "Prioritize Lethal (1-Hit Kill)",
            Default = Config.PrioritizeLethal,
            Callback = function(state)
                Config.PrioritizeLethal = state
            end,
        }, "PrioritizeLethal")

        CombatLeft:Slider({
            Name = "Combat Heal Threshold (%)",
            Default = math.clamp(math.round(Config.CombatHealThreshold * 100), 10, 90),
            Minimum = 10,
            Maximum = 90,
            Precision = 0,
            Callback = function(val)
                Config.CombatHealThreshold = math.clamp((tonumber(val) or 45) / 100, 0.10, 0.90)
            end,
        }, "CombatHealThreshold")

        CombatLeft:Toggle({
            Name = "Auto Summon Boss / Doors",
            Default = Config.AutoSummonBoss,
            Callback = function(state)
                Config.AutoSummonBoss = state
            end,
        }, "AutoSummonBoss")

        CombatRight:Toggle({
            Name = "Use Wizard Overcharge",
            Default = Config.UseOvercharge,
            Callback = function(state)
                Config.UseOvercharge = state
            end,
        }, "UseOvercharge")

        CombatRight:Toggle({
            Name = "Use Gear Skills",
            Default = Config.UseGearSkills,
            Callback = function(state)
                Config.UseGearSkills = state
            end,
        }, "UseGearSkills")

        CombatRight:Toggle({
            Name = "Use Special Skills (Picks/Volleys)",
            Default = Config.UseSpecialSkills,
            Callback = function(state)
                Config.UseSpecialSkills = state
            end,
        }, "UseSpecialSkills")

        CombatRight:Toggle({
            Name = "Auto Use Potions",
            Default = Config.AutoUsePotions,
            Callback = function(state)
                Config.AutoUsePotions = state
            end,
        }, "AutoUsePotions")

        CombatRight:Toggle({
            Name = "Auto Guard / Focus Fallback",
            Default = Config.AutoGuard,
            Callback = function(state)
                Config.AutoGuard = state
            end,
        }, "AutoGuard")

        CombatRight:Toggle({
            Name = "Queue Out Of Turn",
            Default = Config.QueueOutOfTurn,
            Callback = function(state)
                Config.QueueOutOfTurn = state
            end,
        }, "QueueOutOfTurn")

        CombatRight:Toggle({
            Name = "Auto Struggle QTE",
            Default = Config.AutoStruggleQTE,
            Callback = function(state)
                Config.AutoStruggleQTE = state
            end,
        }, "AutoStruggleQTE")

        -- ====================================================================
        -- TAB 3: SKILL PRIORITY (DYNAMIC OWNED SKILL LIST)
        -- ====================================================================
        local PrioLeft = PriorityTab:Section({ Side = "Left" })
        local PrioRight = PriorityTab:Section({ Side = "Right" })

        PrioLeft:Toggle({
            Name = "Use Custom Skill Priority",
            Default = Config.UseSkillPriority,
            Callback = function(state)
                Config.UseSkillPriority = state
            end,
        }, "UseSkillPriority")

        PrioLeft:Toggle({
            Name = "Heal Before Priority",
            Default = Config.HealBeforePriority,
            Callback = function(state)
                Config.HealBeforePriority = state
            end,
        }, "HealBeforePriority")

        ownedSkillDropdown = PrioLeft:Dropdown({
            Name = "Owned Skills",
            Multi = false,
            Required = false,
            Options = { "Scan in Dungeon..." },
            Default = 1,
            Callback = function(val)
                SkillBridge.SelectedDropdownOption = normalizeDropdownValue(val, nil)
            end,
        })

        PrioLeft:Button({
            Name = "Add Selected to Priority",
            Callback = function()
                local actId = parseActionIdFromOption(SkillBridge.SelectedDropdownOption)
                if not actId then return end
                for idx, existing in ipairs(Config.SkillPriority) do
                    if existing == actId then
                        SkillBridge.MoveCursor = idx
                        refreshQueueDisplay()
                        return
                    end
                end
                table.insert(Config.SkillPriority, actId)
                SkillBridge.MoveCursor = #Config.SkillPriority
                refreshQueueDisplay()
            end,
        })

        PrioLeft:Button({
            Name = "Refresh Owned Skills",
            Callback = function()
                if type(SkillBridge.ScanOwnedSkills) == "function" then
                    local list = SkillBridge.ScanOwnedSkills()
                    refreshOwnedDropdownOptions(list)
                end
                refreshQueueDisplay()
            end,
        })

        priorityQueueLabel = safeCreateLabel(PrioRight, "Queue empty (Smart Auto)")
        refreshQueueDisplay()

        PrioRight:Button({
            Name = "Move Last Up",
            Callback = function()
                local n = #Config.SkillPriority
                if n < 2 then return end
                local idx = SkillBridge.MoveCursor
                if not idx or idx < 1 or idx > n then
                    idx = n
                end
                if idx > 1 then
                    Config.SkillPriority[idx], Config.SkillPriority[idx - 1] =
                        Config.SkillPriority[idx - 1], Config.SkillPriority[idx]
                    SkillBridge.MoveCursor = idx - 1
                else
                    local top = table.remove(Config.SkillPriority, 1)
                    table.insert(Config.SkillPriority, top)
                    SkillBridge.MoveCursor = #Config.SkillPriority
                end
                refreshQueueDisplay()
            end,
        })

        PrioRight:Button({
            Name = "Remove Last",
            Callback = function()
                if #Config.SkillPriority > 0 then
                    table.remove(Config.SkillPriority)
                    SkillBridge.MoveCursor = (#Config.SkillPriority > 0) and #Config.SkillPriority or nil
                    refreshQueueDisplay()
                end
            end,
        })

        PrioRight:Button({
            Name = "Clear Queue",
            Callback = function()
                table.clear(Config.SkillPriority)
                SkillBridge.MoveCursor = nil
                refreshQueueDisplay()
            end,
        })

        -- ====================================================================
        -- TAB 4: ADVENTURE
        -- ====================================================================
        local AdvLeft = AdventureTab:Section({ Side = "Left" })
        local AdvRight = AdventureTab:Section({ Side = "Right" })

        AdvLeft:Toggle({
            Name = "Auto Craft Gear",
            Default = Config.AutoCraftGear,
            Callback = function(state)
                Config.AutoCraftGear = state
            end,
        }, "AutoCraftGear")

        AdvLeft:Toggle({
            Name = "Auto Craft Consumables",
            Default = Config.AutoCraftConsumables,
            Callback = function(state)
                Config.AutoCraftConsumables = state
            end,
        }, "AutoCraftConsumables")

        AdvLeft:Toggle({
            Name = "Auto Equip Gear",
            Default = Config.AutoEquipGear,
            Callback = function(state)
                Config.AutoEquipGear = state
            end,
        }, "AutoEquipGear")

        AdvLeft:Toggle({
            Name = "Auto Awaken Gear (Tier III+)",
            Default = Config.AutoAwakenGear,
            Callback = function(state)
                Config.AutoAwakenGear = state
            end,
        }, "AutoAwakenGear")

        AdvLeft:Toggle({
            Name = "Auto Eat Meals",
            Default = Config.AutoEatMeals,
            Callback = function(state)
                Config.AutoEatMeals = state
            end,
        }, "AutoEatMeals")

        AdvLeft:Toggle({
            Name = "Auto Spend Stats",
            Default = Config.AutoSpendStats,
            Callback = function(state)
                Config.AutoSpendStats = state
            end,
        }, "AutoSpendStats")

        AdvLeft:Toggle({
            Name = "Auto Camp Ready",
            Default = Config.AutoCampReady,
            Callback = function(state)
                Config.AutoCampReady = state
            end,
        }, "AutoCampReady")

        AdvLeft:Slider({
            Name = "Camp Heal Threshold (%)",
            Default = math.clamp(math.round(Config.CampHealThreshold * 100), 20, 95),
            Minimum = 20,
            Maximum = 95,
            Precision = 0,
            Callback = function(val)
                Config.CampHealThreshold = math.clamp((tonumber(val) or 70) / 100, 0.20, 0.95)
            end,
        }, "CampHealThreshold")

        AdvRight:Toggle({
            Name = "Auto Bounty Accept",
            Default = Config.AutoBountyAccept,
            Callback = function(state)
                Config.AutoBountyAccept = state
            end,
        }, "AutoBountyAccept")

        AdvRight:Toggle({
            Name = "Auto Bounty Claim",
            Default = Config.AutoBountyClaim,
            Callback = function(state)
                Config.AutoBountyClaim = state
            end,
        }, "AutoBountyClaim")

        AdvRight:Toggle({
            Name = "Auto Trader (Sell Junk & Buy Pots)",
            Default = Config.AutoTrader,
            Callback = function(state)
                Config.AutoTrader = state
            end,
        }, "AutoTrader")

        AdvRight:Toggle({
            Name = "Auto Boon Pick",
            Default = Config.AutoBoonPick,
            Callback = function(state)
                Config.AutoBoonPick = state
            end,
        }, "AutoBoonPick")

        AdvRight:Toggle({
            Name = "Auto Reroll Bad Boons",
            Default = Config.AutoRerollBadBoons,
            Callback = function(state)
                Config.AutoRerollBadBoons = state
            end,
        }, "AutoRerollBadBoons")

        AdvRight:Toggle({
            Name = "Auto Take Relic",
            Default = Config.AutoTakeRelic,
            Callback = function(state)
                Config.AutoTakeRelic = state
            end,
        }, "AutoTakeRelic")

        AdvRight:Dropdown({
            Name = "Bargain Choice",
            Multi = false,
            Required = true,
            Options = { "Refuse", "Sell" },
            Default = (Config.BargainChoice == "Sell") and 2 or 1,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, "Refuse")
                Config.BargainChoice = (picked == "Sell") and "Sell" or "Refuse"
            end,
        }, "BargainChoice")

        AdvRight:Toggle({
            Name = "Auto Vote Paths",
            Default = Config.AutoVotePaths,
            Callback = function(state)
                Config.AutoVotePaths = state
            end,
        }, "AutoVotePaths")

        AdvRight:Toggle({
            Name = "Auto Vote Events (2D & 3D)",
            Default = Config.AutoVoteEvents,
            Callback = function(state)
                Config.AutoVoteEvents = state
            end,
        }, "AutoVoteEvents")

        AdvRight:Toggle({
            Name = "Auto Gather & Mine",
            Default = Config.AutoGather,
            Callback = function(state)
                Config.AutoGather = state
            end,
        }, "AutoGather")

        AdvRight:Slider({
            Name = "Camp Path Threshold (%)",
            Default = math.clamp(math.round(Config.CampPathThreshold * 100), 20, 90),
            Minimum = 20,
            Maximum = 90,
            Precision = 0,
            Callback = function(val)
                Config.CampPathThreshold = math.clamp((tonumber(val) or 60) / 100, 0.20, 0.90)
            end,
        }, "CampPathThreshold")

        AdvRight:Slider({
            Name = "Avoid Boss Threshold (%)",
            Default = math.clamp(math.round(Config.AvoidBossThreshold * 100), 20, 95),
            Minimum = 20,
            Maximum = 95,
            Precision = 0,
            Callback = function(val)
                Config.AvoidBossThreshold = math.clamp((tonumber(val) or 65) / 100, 0.20, 0.95)
            end,
        }, "AvoidBossThreshold")

        AdvRight:Slider({
            Name = "Flee Gather At Stage",
            Default = math.clamp(math.round(Config.FleeGatherAtStage), 1, 3),
            Minimum = 1,
            Maximum = 3,
            Precision = 0,
            Callback = function(val)
                Config.FleeGatherAtStage = math.clamp(math.round(tonumber(val) or 3), 1, 3)
            end,
        }, "FleeGatherAtStage")

        -- ====================================================================
        -- TAB 5: SETTINGS
        -- ====================================================================
        local SetLeft = SettingsTab:Section({ Side = "Left" })

        SetLeft:Slider({
            Name = "Loop Interval (s)",
            Default = math.clamp(Config.LoopInterval, 0.1, 1.0),
            Minimum = 0.1,
            Maximum = 1.0,
            Precision = 2,
            Callback = function(val)
                Config.LoopInterval = math.clamp(tonumber(val) or 0.25, 0.10, 1.00)
            end,
        }, "LoopInterval")

        SetLeft:Dropdown({
            Name = "Movement Mode (Anti-Rubberband)",
            Multi = false,
            Required = true,
            Options = { "Pathfind + Sprint", "Direct Walk + Sprint", "Velocity Glide" },
            Default = (Config.MovementMode == "Direct Walk + Sprint" and 2)
                or (Config.MovementMode == "Velocity Glide" and 3)
                or 1,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, "Pathfind + Sprint")
                if picked == "Direct Walk + Sprint" or picked == "Velocity Glide" then
                    Config.MovementMode = picked
                else
                    Config.MovementMode = "Pathfind + Sprint"
                end
            end,
        }, "MovementMode")

        SetLeft:Toggle({
            Name = "Auto Sprint (Legal 24 Speed)",
            Default = Config.AutoSprint,
            Callback = function(state)
                Config.AutoSprint = state
            end,
        }, "AutoSprint")

        SetLeft:Slider({
            Name = "Move / Path Timeout (s)",
            Default = math.clamp(math.round(Config.GatherWalkTimeout), 3, 20),
            Minimum = 3,
            Maximum = 20,
            Precision = 0,
            Callback = function(val)
                Config.GatherWalkTimeout = math.clamp(math.round(tonumber(val) or 8), 3, 20)
            end,
        }, "GatherWalkTimeout")

        pcall(function()
            MacLib:SetFolder("GrimwildsAuto")
            SettingsTab:InsertConfigSection("Right")
        end)

        pcall(function()
            if MainTab.Select then
                MainTab:Select()
            end
        end)

        pcall(function()
            Window:Notify({
                Title = "Grimwilds Auto Ready",
                Description = "Full AFK Auto-Play active. Press RightControl to toggle UI.",
                Lifetime = 4,
            })
        end)
    end)

    if not okUI then
        warn("[GrimwildsAuto] MacLib failed to initialize:", uiErr)
    end

    local function setStatus(msg)
        env.GrimwildsAutoLastStatus = tostring(msg)
        local txt = "Status: " .. tostring(msg)
        if txt == lastStatusStr then return end
        lastStatusStr = txt
        safeUpdateLabel(statusLabel, txt)
    end

    local function setVitals(stateStr, cls, hp, maxHp, mana, maxMana)
        local txt = string.format(
            "State: %s | %s | HP: %d/%d | MP: %d/%d",
            tostring(stateStr or "-"),
            tostring(cls or "-"),
            math.round(hp or 0),
            math.round(maxHp or 0),
            math.round(mana or 0),
            math.round(maxMana or 0)
        )
        env.GrimwildsAutoLastVitals = txt
        if txt == lastVitalsStr then return end
        lastVitalsStr = txt
        safeUpdateLabel(vitalsLabel, txt)
    end

    return setStatus, setVitals
end

local setStatus, setVitals = createUI()

-- ============================================================================
-- 2. LOBBY / HUB ENGINE (Place 131265944306448)
-- ============================================================================
local function runLobby()
    local Remotes = ReplicatedStorage:WaitForChild("Remotes")
    local RequestPlayer = Remotes:WaitForChild("RequestPlayer")
    local lastAttemptAt = 0

    while Running do
        callWithIdentity(GAME_SCRIPT_IDENTITY, function()
            setVitals("Lobby", LocalPlayer:GetAttribute("Class") or "-", 0, 0, 0, 0)

            if not Config.Enabled then
                setStatus("Paused (Lobby)")
                return
            end

            if not Config.AutoStartLobby then
                setStatus("Lobby: Standing by (AutoStart OFF)")
                return
            end

            local now = os.clock()
            local retryGap = (Config.AutoRecoverTeleport and LastTeleportFailedAt > lastAttemptAt) and 1.0 or 4.5
            if now - lastAttemptAt < retryGap then
                return
            end
            lastAttemptAt = now

            if Config.TryContinueSavedRun then
                setStatus("Lobby: Checking saved expedition...")
                local okCont, contRes = pcall(function()
                    return RequestPlayer:InvokeServer("ContinueExpedition", 1)
                end)
                if okCont and contRes then
                    setStatus("Lobby: Resuming saved run...")
                    return
                end
            end

            setStatus("Lobby: Starting Solo Run (Speed " .. tostring(Config.GameSpeed) .. ")...")
            local okSolo, soloRes = pcall(function()
                return RequestPlayer:InvokeServer("PlaySolo", Config.GameSpeed)
            end)
            if okSolo and soloRes then
                setStatus("Lobby: Teleporting to dungeon...")
            else
                setStatus("Lobby: Waiting (" .. tostring(soloRes) .. ")")
            end
        end)
        task.wait(math.max(Config.LoopInterval, 1.2))
    end
end

-- ============================================================================
-- 3. MAIN DUNGEON ENGINE (Place 80862109700822)
-- ============================================================================
local function runDungeon()
    local ClientHandler, InventoryHandler, InteractableHandler, RunSystem
    local UI
    local ActionData, ItemsData, UpgradeData, GatherData
    local CampData, AwakenData, VendorsData, BountyData
    local GameFolder, Remotes, PlayerRequest, RequestPlayer, InteractRequest

    -- Initialize all game modules under native game script identity (2)
    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
        local PlayerScripts = LocalPlayer:WaitForChild("PlayerScripts")
        local Handlers = PlayerScripts:WaitForChild("Handlers")

        ClientHandler = require(Handlers:WaitForChild("ClientHandler"))
        InventoryHandler = require(Handlers:WaitForChild("InventoryHandler"))
        local okIH, ihMod = pcall(function()
            return require(Handlers:WaitForChild("InteractableHandler", 5))
        end)
        InteractableHandler = okIH and ihMod or nil

        local okRun, runMod = pcall(function()
            local sys = PlayerScripts:FindFirstChild("Systems")
            local chSys = sys and sys:FindFirstChild("CharacterHandler")
            local runScript = chSys and chSys:FindFirstChild("Run")
            return runScript and require(runScript) or nil
        end)
        RunSystem = (okRun and type(runMod) == "table") and runMod or nil
    end)

    while Running and (not ClientHandler or not ClientHandler.Loaded or not ClientHandler.UIHandler) do
        setStatus("Waiting for ClientHandler & UIHandler...")
        task.wait(0.25)
    end
    if not Running then return end

    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
        UI = ClientHandler.UIHandler
        local DataFolder = ReplicatedStorage:WaitForChild("Data")

        ActionData = require(DataFolder:WaitForChild("ActionData"))
        ItemsData = require(DataFolder:WaitForChild("ItemsData"))
        UpgradeData = require(DataFolder:WaitForChild("UpgradeData"))
        GatherData = require(DataFolder:WaitForChild("GatherData"))

        local function safeRequireData(name)
            local ok, mod = pcall(function()
                local child = DataFolder:FindFirstChild(name) or DataFolder:WaitForChild(name, 2)
                return child and require(child) or nil
            end)
            return ok and mod or nil
        end

        CampData = safeRequireData("CampData")
        AwakenData = safeRequireData("AwakenData")
        VendorsData = safeRequireData("VendorsData")
        BountyData = safeRequireData("BountyData")
        safeRequireData("ClassData")
        safeRequireData("PassiveData")

        GameFolder = ReplicatedStorage:WaitForChild("GameFolder")
        Remotes = ReplicatedStorage:WaitForChild("Remotes")
        PlayerRequest = Remotes:WaitForChild("PlayerRequest")
        RequestPlayer = Remotes:WaitForChild("RequestPlayer")
        InteractRequest = Remotes:WaitForChild("InteractRequest")
    end)

    -- Keep optional data references live if needed by extensions
    local _optionalModules = { CampData, AwakenData, VendorsData, BountyData }
    _optionalModules = _optionalModules

    -- Precompute PickedBy reverse map: parentAct -> { subAct1, subAct2, ... }
    local pickedByChildren = {}
    for actId, info in pairs(ActionData) do
        if type(info) == "table" and type(info.PickedBy) == "string" then
            local parent = info.PickedBy
            pickedByChildren[parent] = pickedByChildren[parent] or {}
            table.insert(pickedByChildren[parent], actId)
        end
    end
    for _, list in pairs(pickedByChildren) do
        table.sort(list)
    end

    SkillBridge.ActionNameResolver = function(actId)
        local info = actId and ActionData[actId]
        return (info and info.Name) or tostring(actId or "")
    end

    -- Runtime state & anti-stuck watchdogs
    local firedStruggleIds = {}
    local rerolledDraftIds = {}
    local campSession = {
        BountyChecked = false,
        Learned = false,
        CraftedGear = false,
        CraftedCons = false,
        Equipped = false,
        Awakened = false,
        Traded = false,
        Drank = false,
        AteMeal = false,
    }
    local lastState = nil
    local statFlip = false
    local lastReplayAt = 0
    local runEndFirstSeenAt = nil
    local lastVoteAt = 0
    local turnStartTime = nil
    local lastOwnedSignature = ""
    local triggerAttempts = setmetatable({}, { __mode = "k" })

    local function resetCampSession()
        campSession.BountyChecked = false
        campSession.Learned = false
        campSession.CraftedGear = false
        campSession.CraftedCons = false
        campSession.Equipped = false
        campSession.Awakened = false
        campSession.Traded = false
        campSession.Drank = false
        campSession.AteMeal = false
    end

    local function getClassProfile(unit)
        local c = unit or LocalPlayer.Character
        local cls = (c and c:GetAttribute("Class")) or LocalPlayer:GetAttribute("Class") or "Warrior"
        return cls, CLASS_PROFILES[cls] or CLASS_PROFILES.Warrior
    end

    local function getUnitVitals(unit)
        local c = unit or LocalPlayer.Character
        if not c then
            return 1, 100, 100, 0, 50
        end
        local hp = c:GetAttribute("Health") or 100
        local maxHp = math.max(c:GetAttribute("MaxHealth") or 100, 1)
        local mana = c:GetAttribute("Mana") or 0
        local maxMana = math.max(c:GetAttribute("MaxMana") or 50, 1)
        return hp / maxHp, hp, maxHp, mana, maxMana
    end

    local function getPlayerGold()
        local attrGold = LocalPlayer:GetAttribute("Gold")
        if type(attrGold) == "number" then
            return attrGold
        end
        if type(InventoryHandler.Gold) == "number" then
            return InventoryHandler.Gold
        end
        if type(InventoryHandler.Items) == "table" then
            local total = 0
            local found = false
            for _, it in pairs(InventoryHandler.Items) do
                if type(it) == "table" and (it.ClassName == "Gold" or it.Name == "Gold") then
                    total = total + (tonumber(it.Quantity) or 0)
                    found = true
                end
            end
            if found then
                return total
            end
        end
        return nil
    end

    -- ========================================================================
    -- ANTI-RUBBERBAND NATIVE MOVEMENT ENGINE (NO TWEEN / NO ANCHOR / NO NOCLIP)
    -- Uses PathfindingService + Humanoid:MoveTo + Legal In-Game Sprint (24 studs/s)
    -- ========================================================================
    local function isMovementStateValid(allowedStates)
        local st = ClientHandler.State
        if allowedStates and allowedStates[st] then
            return true
        end
        if st == "Gather" then
            return true
        end
        local okRP, inRP = pcall(UI.InRunPhase, UI)
        return okRP and inRP == true
    end

    local function flatDistance(a, b)
        local dx = a.X - b.X
        local dz = a.Z - b.Z
        return math.sqrt(dx * dx + dz * dz)
    end

    local function shouldObstacleJump(char, hrp, moveDir)
        if moveDir.Magnitude < 0.05 then
            return false
        end
        local params = RaycastParams.new()
        params.FilterType = Enum.RaycastFilterType.Exclude
        params.FilterDescendantsInstances = { char }
        -- Low shin/knee ray check (jumps rocks/roots/steps without jumping at tall walls)
        local lowOrigin = hrp.Position - Vector3.new(0, 1.4, 0)
        local headOrigin = hrp.Position + Vector3.new(0, 1.8, 0)
        local lowHit = workspace:Raycast(lowOrigin, moveDir.Unit * 3.2, params)
        if lowHit and lowHit.Instance and lowHit.Instance.CanCollide then
            local highHit = workspace:Raycast(headOrigin, moveDir.Unit * 3.2, params)
            if not (highHit and highHit.Instance and highHit.Instance.CanCollide) then
                return true
            end
        end
        return false
    end

    local function computeReachableWaypoints(startPos, goalPos)
        local agentParams = {
            AgentRadius = 1.8,
            AgentHeight = 5.0,
            AgentCanJump = true,
            WaypointSpacing = 4.0,
        }

        local candidateGoals = {
            goalPos,
            goalPos + Vector3.new(3.2, 0, 0),
            goalPos + Vector3.new(-3.2, 0, 0),
            goalPos + Vector3.new(0, 0, 3.2),
            goalPos + Vector3.new(0, 0, -3.2),
        }

        for _, testGoal in ipairs(candidateGoals) do
            local okPath, waypoints = pcall(function()
                local path = PathfindingService:CreatePath(agentParams)
                path:ComputeAsync(startPos, testGoal)
                if path.Status == Enum.PathStatus.Success then
                    return path:GetWaypoints()
                end
                return nil
            end)
            if okPath and type(waypoints) == "table" and #waypoints >= 2 then
                return waypoints
            end
        end
        return nil
    end

    local function tweenToPosition(targetPos, maxTimeout, watchModel, allowedStates)
        local char = LocalPlayer.Character
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not (char and hum and hrp and typeof(targetPos) == "Vector3") then
            return false
        end

        local arrivalRadius = 4.0
        local initDist = (hrp.Position - targetPos).Magnitude
        if flatDistance(hrp.Position, targetPos) <= arrivalRadius and math.abs(hrp.Position.Y - targetPos.Y) <= 7 then
            return true
        end

        -- Engage game's legal Sprint speed (RunSystem.Speed == 24) while moving
        local savedWalk = nil
        if Config.AutoSprint and RunSystem and type(RunSystem.Speed) == "number" and type(RunSystem.Walk) == "number" then
            savedWalk = RunSystem.Walk
            RunSystem.Walk = RunSystem.Speed
        end

        local estWalkTime = (initDist / (Config.AutoSprint and 18 or 12)) + 3.5
        local budget = math.max(tonumber(maxTimeout) or Config.GatherWalkTimeout or 8, estWalkTime)
        local deadline = os.clock() + math.min(budget, 25)

        local cleanedUp = false
        local function stopMovement()
            if cleanedUp then return end
            cleanedUp = true
            if savedWalk ~= nil and RunSystem then
                RunSystem.Walk = savedWalk
            end
            pcall(function()
                if hum and hum.Parent and hrp and hrp.Parent then
                    hum:MoveTo(hrp.Position)
                end
                if Config.MovementMode == "Velocity Glide" and hrp and hrp.Parent then
                    hrp.AssemblyLinearVelocity = Vector3.new(0, hrp.AssemblyLinearVelocity.Y, 0)
                end
            end)
            if ActiveTweenCleanup == stopMovement then
                ActiveTweenCleanup = nil
            end
        end

        ActiveTweenCleanup = stopMovement

        local function shouldAbort()
            if not Running or not Config.Enabled then return true end
            if not (char.Parent and hum.Parent and hrp.Parent and hum.Health > 0) then return true end
            if watchModel ~= nil and not watchModel.Parent then return true end
            if UI.Gather and UI.Gather.StrikeVein then return true end
            if not isMovementStateValid(allowedStates) then return true end
            if os.clock() >= deadline then return true end
            return false
        end

        local function hasArrived()
            if UI.Gather and UI.Gather.StrikeVein then
                return true
            end
            return flatDistance(hrp.Position, targetPos) <= arrivalRadius
                and math.abs(hrp.Position.Y - targetPos.Y) <= 8
        end

        local reached = false
        local mode = Config.MovementMode or "Pathfind + Sprint"

        local okLoop = pcall(function()
            -- Mode C: Unanchored Legal-Speed Velocity Glide (no Anchored, no CFrame teleport)
            if mode == "Velocity Glide" then
                local glideSpeed = Config.AutoSprint and 22 or 16
                while not shouldAbort() do
                    if hasArrived() then
                        reached = true
                        break
                    end
                    local flat = Vector3.new(targetPos.X - hrp.Position.X, 0, targetPos.Z - hrp.Position.Z)
                    if flat.Magnitude > 0.2 then
                        local dir = flat.Unit
                        if shouldObstacleJump(char, hrp, dir) then
                            hum.Jump = true
                        end
                        hum:Move(dir, false)
                        hrp.AssemblyLinearVelocity = Vector3.new(
                            dir.X * glideSpeed,
                            hrp.AssemblyLinearVelocity.Y,
                            dir.Z * glideSpeed
                        )
                    end
                    task.wait(0.05)
                end
                return
            end

            -- Mode A: PathfindingService + Humanoid:MoveTo (with automatic Direct fallback)
            local waypoints = nil
            if mode == "Pathfind + Sprint" then
                waypoints = computeReachableWaypoints(hrp.Position, targetPos)
            end

            if waypoints and #waypoints >= 2 then
                local wpIdx = 2
                while wpIdx <= #waypoints and not shouldAbort() do
                    if hasArrived() then
                        reached = true
                        break
                    end

                    local wp = waypoints[wpIdx]
                    if wp.Action == Enum.PathWaypointAction.Jump then
                        hum.Jump = true
                    end

                    hum:MoveTo(wp.Position)
                    local wpStart = os.clock()
                    local lastCheckPos = hrp.Position
                    local lastProgressAt = os.clock()

                    while not shouldAbort() do
                        if hasArrived() then
                            reached = true
                            return
                        end
                        if flatDistance(hrp.Position, wp.Position) <= 3.2 then
                            break
                        end

                        -- Re-issue MoveTo periodically (Roblox MoveTo times out after 8s if not refreshed)
                        if os.clock() - wpStart >= 1.2 then
                            wpStart = os.clock()
                            hum:MoveTo(wp.Position)
                        end

                        -- Stuck detection -> Jump & recompute path if blocked
                        if (hrp.Position - lastCheckPos).Magnitude >= 1.0 then
                            lastCheckPos = hrp.Position
                            lastProgressAt = os.clock()
                        elseif os.clock() - lastProgressAt >= 0.65 then
                            hum.Jump = true
                            local newWps = computeReachableWaypoints(hrp.Position, targetPos)
                            if newWps and #newWps >= 2 then
                                waypoints = newWps
                                wpIdx = 1 -- will increment to 2 below
                            end
                            break
                        end

                        local flatStep = Vector3.new(wp.Position.X - hrp.Position.X, 0, wp.Position.Z - hrp.Position.Z)
                        if shouldObstacleJump(char, hrp, flatStep) then
                            hum.Jump = true
                        end

                        task.wait(0.06)
                    end

                    wpIdx = wpIdx + 1
                end
            end

            -- Mode B / Final Approach: Direct Humanoid:MoveTo with obstacle jump & sidestep unstick
            local lastMoveIssue = 0
            local lastPos = hrp.Position
            local lastMovedAt = os.clock()
            local sideFlip = 1

            while not reached and not shouldAbort() do
                if hasArrived() then
                    reached = true
                    break
                end

                local now = os.clock()
                if now - lastMoveIssue >= 0.35 then
                    lastMoveIssue = now
                    hum:MoveTo(targetPos)
                end

                local flatDir = Vector3.new(targetPos.X - hrp.Position.X, 0, targetPos.Z - hrp.Position.Z)
                if shouldObstacleJump(char, hrp, flatDir) then
                    hum.Jump = true
                end

                if (hrp.Position - lastPos).Magnitude >= 0.9 then
                    lastPos = hrp.Position
                    lastMovedAt = now
                elseif now - lastMovedAt >= 0.70 and flatDir.Magnitude > 0.2 then
                    -- Unstick sidestep + jump around corner/tree
                    lastMovedAt = now
                    sideFlip = -sideFlip
                    local perp = Vector3.new(-flatDir.Unit.Z * sideFlip, 0, flatDir.Unit.X * sideFlip)
                    hum.Jump = true
                    hum:MoveTo(hrp.Position + (flatDir.Unit * 4) + (perp * 4.5))
                    task.wait(0.28)
                end

                task.wait(0.06)
            end
        end)

        stopMovement()
        return okLoop and (reached or hasArrived())
    end

    -- ========================================================================
    -- RELIABLE OWNED SKILL DISCOVERY (STRICTLY pairs() — NEVER ipairs())
    -- ========================================================================
    local function discoverOwnedActions(expandPicks)
        local ordered = {}
        local seen = {}

        local function addAction(actId)
            if type(actId) ~= "string" or actId == "" or seen[actId] then
                return
            end
            local info = ActionData[actId]
            if not info then
                return
            end
            seen[actId] = true
            table.insert(ordered, actId)

            if expandPicks then
                if type(info.Picks) == "table" then
                    for _, subAct in pairs(info.Picks) do
                        if type(subAct) == "string" and ActionData[subAct] and not seen[subAct] then
                            seen[subAct] = true
                            table.insert(ordered, subAct)
                        end
                    end
                end
                local mapped = pickedByChildren[actId]
                if mapped then
                    for _, subAct in ipairs(mapped) do
                        if not seen[subAct] then
                            seen[subAct] = true
                            table.insert(ordered, subAct)
                        end
                    end
                end
            end
        end

        -- Primary: UI:DeckActions() iterated strictly via pairs()
        local okDeck, rawActions = pcall(UI.DeckActions, UI)
        if okDeck and type(rawActions) == "table" then
            for k, v in pairs(rawActions) do
                if type(v) == "string" and ActionData[v] then
                    addAction(v)
                elseif type(k) == "string" and v and ActionData[k] then
                    addAction(k)
                end
            end
        end

        -- Fallback: UI.DeckSlots (handles direct slots + Tab slots with Picks)
        if #ordered == 0 and type(UI.DeckSlots) == "table" then
            for _, slotEntry in pairs(UI.DeckSlots) do
                if type(slotEntry) == "table" then
                    if slotEntry.Tab == true and type(slotEntry.Picks) == "table" then
                        for _, pickAct in pairs(slotEntry.Picks) do
                            addAction(pickAct)
                        end
                    elseif type(slotEntry.Name) == "string" then
                        addAction(slotEntry.Name)
                    end
                end
            end
        end

        -- Secondary Fallback: ClientHandler.Actions when outside combat
        if #ordered == 0 and type(ClientHandler.Actions) == "table" then
            for k, v in pairs(ClientHandler.Actions) do
                if type(v) == "string" and ActionData[v] then
                    addAction(v)
                elseif type(k) == "string" and v and ActionData[k] then
                    addAction(k)
                end
            end
        end

        return ordered
    end

    SkillBridge.ScanOwnedSkills = function()
        local list = {}
        callWithIdentity(GAME_SCRIPT_IDENTITY, function()
            list = discoverOwnedActions(true)
        end)
        local filtered = {}
        for _, actId in ipairs(list) do
            local info = ActionData[actId]
            if info and not info.Picks then
                table.insert(filtered, actId)
            end
        end
        return (#filtered > 0) and filtered or list
    end

    local function syncOwnedSkillDropdownIfChanged()
        local _, isSub = UI:DeckCharacter()
        if isSub then return end
        local list = SkillBridge.ScanOwnedSkills()
        if #list == 0 then return end
        local sig = table.concat(list, ",")
        if sig ~= lastOwnedSignature then
            lastOwnedSignature = sig
            if type(SkillBridge.RefreshOwnedDropdown) == "function" then
                SkillBridge.RefreshOwnedDropdown(list)
            end
            if type(SkillBridge.RefreshQueueLabel) == "function" then
                SkillBridge.RefreshQueueLabel()
            end
        end
    end

    -- ========================================================================
    -- GEAR UPGRADE EVALUATION & EQUIPPING
    -- ========================================================================
    local function computeWeightedDeltas(deltas, profile)
        if type(deltas) ~= "table" then return 0 end
        local sum = 0
        for statName, deltaVal in pairs(deltas) do
            if type(deltaVal) == "number" then
                local w = BASE_STAT_WEIGHTS[statName] or 1.0
                if statName == profile.Primary then
                    w = w * 1.65
                elseif statName == profile.Secondary then
                    w = w * 1.35
                elseif profile.Archetype == "Physical" and statName == "PhysDamage" then
                    w = w * 1.5
                elseif profile.Archetype == "Magic" and statName == "MagicDamage" then
                    w = w * 1.5
                elseif profile.Archetype == "Holy" and (statName == "HolyDamage" or statName == "Healing") then
                    w = w * 1.5
                end
                sum = sum + (deltaVal * w)
            end
        end
        return sum
    end

    local function runAutoEquipPass(profile)
        if not Config.AutoEquipGear then return false end
        local okLock, locked = pcall(InventoryHandler.IsGearLocked, InventoryHandler)
        if not okLock or locked then return false end

        local okTwoHand, twoHanded = pcall(InventoryHandler.MainHandTwoHanded, InventoryHandler)
        local isTwoHanded = (okTwoHand and twoHanded == true)

        local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
        if not okBag or type(bag) ~= "table" then return false end

        local equippedAny = false
        for _, item in pairs(bag) do
            local itemData = type(item) == "table" and item.ItemId and ItemsData[item.ItemId]
            if itemData and itemData.IsEquipment and not item.Equipped then
                if not (itemData.Category == "OffHand" and isTwoHanded) then
                    local okCmp, cmp = pcall(InventoryHandler.GetComparison, InventoryHandler, itemData, item)
                    if okCmp and type(cmp) == "table" then
                        local gain = (cmp.Current == nil) and 100 or computeWeightedDeltas(cmp.Deltas, profile)
                        if cmp.Current == nil or gain > 0.05 then
                            setStatus("Equip: " .. tostring(itemData.ItemName or itemData.Name or item.ItemId))
                            local okEq, eqRes = pcall(InventoryHandler.TryEquip, InventoryHandler, item)
                            if okEq and eqRes then
                                equippedAny = true
                                task.wait(0.22)
                                local ok2, th2 = pcall(InventoryHandler.MainHandTwoHanded, InventoryHandler)
                                isTwoHanded = (ok2 and th2 == true)
                            end
                        end
                    end
                end
            end
        end
        return equippedAny
    end

    -- ========================================================================
    -- 3. HIGH-PRIORITY INTERRUPTS (RUN BEFORE STATE MACHINE EVERY TICK)
    -- ========================================================================
    local function handleInterrupts()
        -- 1. WardenStruggle QTE (Exact-Timing Remote — Guaranteed "Great")
        local char = LocalPlayer.Character
        if Config.AutoStruggleQTE
            and char
            and char:GetAttribute("Carried") == true
            and char:GetAttribute("StruggleProgress") ~= nil
            and char:GetAttribute("StruggleSealed") ~= true
        then
            local struggleId = char:GetAttribute("StruggleId")
            local struggleStart = char:GetAttribute("StruggleStart") or 0
            local fromVal = char:GetAttribute("StruggleFrom") or 0.5
            local toVal = char:GetAttribute("StruggleTo") or 0.58
            local serverNow = workspace:GetServerTimeNow()

            if struggleId and not firedStruggleIds[struggleId] and serverNow >= struggleStart then
                firedStruggleIds[struggleId] = true
                local exactCenter = (fromVal + toVal) / 2
                setStatus("Struggle QTE: Perfect Hit!")
                pcall(function()
                    PlayerRequest:FireServer("WardenStruggle", struggleId, exactCenter)
                end)
            end
            return true, 0.03
        end

        -- 2. RunEnd Screen (with AutoRecoverTeleport Watchdog)
        local runEnd = UI.RunEnd
        if runEnd and runEnd.Root and runEnd.Root.Visible then
            local now = os.clock()
            runEndFirstSeenAt = runEndFirstSeenAt or now

            -- If teleport failed or stalled > 10s, clear lock flags & force retry
            local teleportFailedRecently = Config.AutoRecoverTeleport and (LastTeleportFailedAt > lastReplayAt)
            local stalledTooLong = Config.AutoRecoverTeleport and ((now - lastReplayAt) >= 10.0) and ((now - runEndFirstSeenAt) >= 10.0)

            if teleportFailedRecently or stalledTooLong then
                runEnd.LobbyRequested = nil
                runEnd.ReplayLaunching = nil
                pcall(UI.Teleporting, UI, false)
            end

            if (now - lastReplayAt >= 2.2) or teleportFailedRecently then
                lastReplayAt = now
                if Config.AutoPlayAgain then
                    setStatus("RunEnd: Requesting Replay...")
                    pcall(runEnd.RequestReplay, runEnd)
                    if stalledTooLong or teleportFailedRecently then
                        pcall(function()
                            PlayerRequest:FireServer("PlayAgain")
                        end)
                    end
                else
                    setStatus("RunEnd: Requesting Lobby...")
                    pcall(runEnd.RequestLobby, runEnd)
                    if stalledTooLong or teleportFailedRecently then
                        pcall(function()
                            PlayerRequest:FireServer("ReturnToLobby")
                        end)
                    end
                end
            end
            return true, 0.6
        else
            runEndFirstSeenAt = nil
        end

        -- 3. Completed Bounty Claim
        if Config.AutoBountyClaim and UI.Bounty then
            local okCan, canClaim = pcall(UI.Bounty.CanClaimFromTracker, UI.Bounty)
            if okCan and canClaim then
                setStatus("Bounty: Claiming completed bounty...")
                pcall(UI.Bounty.ClaimFromTracker, UI.Bounty)
                return true, 0.35
            end
        end

        -- 4. Boon Draft (with ROI Scoring & Smart Reroll)
        local boons = UI.Boons
        if Config.AutoBoonPick and boons then
            local okOpen, canOpen = pcall(boons.CanOpen, boons)
            if okOpen and canOpen and not boons.IsOpen then
                setStatus("Boon: Opening draft...")
                pcall(boons.Open, boons)
                return true, 0.45
            end

            if boons.IsOpen and boons.KeepMode then
                pcall(boons.SendReroll, boons, nil)
                return true, 0.45
            end

            local okChoose, choosable = pcall(boons.Choosable, boons)
            if okChoose and choosable and boons.Shown and type(boons.Shown.Cards) == "table" then
                local cls, profile = getClassProfile()
                local hpRatio = getUnitVitals()
                local ownedActs = discoverOwnedActions(true)

                local rarityWeights = {
                    Legendary = 115,
                    Relic     = 95,
                    Rare      = 65,
                    Common    = 35,
                    Bargain   = 15,
                }

                local bestSlotIndex = 1
                local bestScore = -1e9

                for slotIdx, entry in pairs(boons.Shown.Cards) do
                    if type(slotIdx) == "number" and type(entry) == "table" then
                        local boon = entry.Boon or {}
                        local kind = entry.Kind or boon.Rarity or "Common"
                        local score = rarityWeights[kind] or 35

                        if type(entry.Relates) == "table" and next(entry.Relates) ~= nil then
                            score = score + 35
                        end
                        if (entry.Rank or 1) > 1 then
                            score = score + 25
                        end
                        if boon.Pool == cls then
                            score = score + 30
                        end

                        local desc = tostring(boon.Description or "")
                        local stats = boon.Stats or {}

                        if stats.Lifesteal or desc:find("Lifesteal") then
                            score = score + 35
                        end
                        if boon.HealthPercent or stats.MaxHealth or desc:lower():find("heal") then
                            score = score + ((hpRatio < 0.65) and 25 or 12)
                        end
                        if profile.Archetype == "Physical" and (stats.PhysDamage or stats.CritChance or desc:lower():find("physical")) then
                            score = score + 18
                        elseif profile.Archetype == "Magic" and (stats.MagicDamage or boon.ManaPercent or desc:lower():find("magic")) then
                            score = score + 18
                        elseif profile.Archetype == "Holy" and (stats.HolyDamage or stats.Healing or desc:lower():find("holy")) then
                            score = score + 18
                        end

                        for _, actId in ipairs(ownedActs) do
                            local actInfo = ActionData[actId]
                            local actName = (actInfo and actInfo.Name) or actId
                            if actName ~= "" and desc:find(actName, 1, true) then
                                score = score + 25
                                break
                            end
                        end

                        if kind == "Bargain" and hpRatio < 0.55 then
                            score = score - 30
                        end

                        if score > bestScore then
                            bestScore = score
                            bestSlotIndex = slotIdx
                        end
                    end
                end

                local draftId = tostring(boons.Shown.Id or "draft")
                local rerollsLeft = tonumber(boons.Shown.Rerolls) or 0
                if Config.AutoRerollBadBoons and rerollsLeft > 0 and bestScore < 55 and not rerolledDraftIds[draftId] then
                    rerolledDraftIds[draftId] = true
                    setStatus(string.format("Boon: Rerolling weak draft (best %.0f)...", bestScore))
                    pcall(boons.Reroll, boons)
                    task.wait(0.15)
                    if boons.KeepMode then
                        pcall(boons.SendReroll, boons, nil)
                    end
                    return true, 0.55
                end

                setStatus(string.format("Boon: Picking #%d (Score %.0f)", bestSlotIndex, bestScore))
                pcall(boons.Choose, boons, bestSlotIndex)
                return true, 0.65
            end
        end

        -- 5. Relic Pick (2-Step Choose -> Commit; single relic is at slot 2)
        local relicPick = UI.RelicPick
        if relicPick then
            local okRelic, relicChoosable = pcall(relicPick.Choosable, relicPick)
            if okRelic and relicChoosable then
                local validSlot = nil
                if type(relicPick.SlotIds) == "table" then
                    for _, checkIdx in ipairs({ 2, 1, 3 }) do
                        if relicPick.SlotIds[checkIdx] ~= nil then
                            validSlot = checkIdx
                            break
                        end
                    end
                    if not validSlot then
                        for idx, idVal in pairs(relicPick.SlotIds) do
                            if idVal ~= nil then
                                validSlot = idx
                                break
                            end
                        end
                    end
                end

                if validSlot then
                    pcall(relicPick.Choose, relicPick, validSlot)
                    task.wait(0.15)
                end
                local takeIt = (Config.AutoTakeRelic == true) and (validSlot ~= nil)
                setStatus(takeIt and ("Relic: Taking slot #" .. tostring(validSlot)) or "Relic: Declining...")
                pcall(relicPick.Commit, relicPick, takeIt)
                return true, 0.65
            end
        end

        -- 6. Wicker Bargain (String Choice: "Refuse" or "Sell")
        local bargain = UI.Bargain
        if bargain then
            local okBarg, bargChoosable = pcall(bargain.Choosable, bargain)
            if okBarg and bargChoosable then
                local choice = (Config.BargainChoice == "Sell") and "Sell" or "Refuse"
                setStatus("Bargain: " .. choice)
                pcall(bargain.Choose, bargain, choice)
                return true, 0.65
            end
        end

        return false, nil
    end

    -- ========================================================================
    -- 4. ADVANCED TURN-BASED COMBAT ENGINE (State == "Game")
    -- ========================================================================
    local function getSortedEnemies()
        local list = {}
        local folder = workspace:FindFirstChild("Enemies")
        if not folder then return list end

        for _, enemy in ipairs(folder:GetChildren()) do
            local hp = enemy:GetAttribute("Health") or 0
            local order = enemy:GetAttribute("Order")
            if hp > 0
                and order ~= nil
                and not enemy:GetAttribute("Dead")
                and not enemy:GetAttribute("Burrowed")
                and not enemy:GetAttribute("OffBoard")
            then
                local okWard, ward = pcall(UI.GetWard, UI, enemy)
                local effHp = hp + ((okWard and type(ward) == "number") and ward or 0)
                table.insert(list, {
                    Model = enemy,
                    Order = order,
                    Health = hp,
                    EffHp = effHp,
                })
            end
        end

        table.sort(list, function(a, b)
            if Config.TargetPriority == "Strongest" then
                if a.EffHp ~= b.EffHp then
                    return a.EffHp > b.EffHp
                end
            else
                if a.EffHp ~= b.EffHp then
                    return a.EffHp < b.EffHp
                end
            end
            return a.Order < b.Order
        end)

        return list
    end

    local function orderTargetsForDamage(enemies, effectiveDmg)
        if not Config.PrioritizeLethal or (effectiveDmg or 0) <= 0 or #enemies <= 1 then
            return enemies
        end

        local lethal = {}
        local nonLethal = {}
        for _, e in ipairs(enemies) do
            if e.EffHp <= effectiveDmg then
                table.insert(lethal, e)
            else
                table.insert(nonLethal, e)
            end
        end

        if #lethal == 0 then
            return enemies
        end

        table.sort(lethal, function(a, b)
            if a.EffHp ~= b.EffHp then
                return a.EffHp > b.EffHp
            end
            return a.Order < b.Order
        end)

        local combined = {}
        for _, e in ipairs(lethal) do table.insert(combined, e) end
        for _, e in ipairs(nonLethal) do table.insert(combined, e) end
        return combined
    end

    local function forceSafeFallback(char)
        local isDrowning = char and char:GetAttribute("Drowning") == true
        local isChained = char and char:GetAttribute("Chained") ~= nil
        local okRest, guardRest = pcall(UI.GuardRest, UI)
        local canGuard = (not isDrowning) and (not isChained) and ((okRest and guardRest or 0) < 2)

        local cmd = canGuard and "Guard" or "Focus"
        setStatus("Combat: Fallback -> " .. cmd)
        local okSub, res = pcall(UI.SubmitSelection, UI, {
            User = "Player",
            SelectionType = cmd,
        })
        return okSub and res or nil
    end

    local function findCombatPotion()
        local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
        if not okBag or type(bag) ~= "table" then return nil end
        for _, item in pairs(bag) do
            local data = type(item) == "table" and item.ItemId and ItemsData[item.ItemId]
            local act = data and data.CombatAction_
            if act == "HealingDraught" or act == "WitchrootDraught" then
                return item, data.ItemName or data.Name or item.ItemId
            end
        end
        return nil
    end

    -- Wizard Overcharge Safe-Retry:
    -- Live OverchargeOffer can return true even when spare mana < OverchargeNeed(spellCost),
    -- and UI:SubmitSelection mutates payload.Overcharge in-place. Always clone payloads,
    -- verify Overcharge mana margin, and immediately retry clean payload on falsy response.
    local function submitWithOvercharge(actId, info, curMana, basePayload)
        UI.OverchargeArmed = nil

        local tryOvercharge = false
        if Config.UseOvercharge and actId ~= "ManaSiphon" and info and not info.Picks and (info.Damage or 0) > 0 then
            local okOffer, offer = pcall(UI.OverchargeOffer, UI, actId, info)
            if okOffer and offer then
                local okWaived, waived = pcall(UI.OverchargeWaived, UI)
                if okWaived and waived == true then
                    tryOvercharge = true
                else
                    local okSC, spCost = pcall(UI.SpellCost, UI, actId, info)
                    spCost = (okSC and type(spCost) == "number") and spCost or (info.ManaCost or 0)
                    local okNeed, need = pcall(UI.OverchargeNeed, UI, spCost)
                    need = (okNeed and type(need) == "number")
                        and need
                        or ((spCost <= 0) and 20 or math.max(1, math.ceil(spCost * 0.2 * 10) / 10))
                    if (curMana - spCost) >= need and curMana >= 1 then
                        tryOvercharge = true
                    end
                end
            end
        end

        if tryOvercharge then
            local ocPayload = table.clone(basePayload)
            UI.OverchargeArmed = true
            local okOc, resOc = pcall(UI.SubmitSelection, UI, ocPayload)
            UI.OverchargeArmed = nil
            if okOc and resOc then
                return resOc
            end
        end

        UI.OverchargeArmed = nil
        local cleanPayload = table.clone(basePayload)
        local okSub, res = pcall(UI.SubmitSelection, UI, cleanPayload)
        return okSub and res or nil
    end

    local function executeSkillDescriptor(desc, mana, enemies, livingAllies, fallenAllies)
        local actId = desc.Name
        local info = desc.Info

        -- Special Case A: KnifeVolley (info.Knives == true)
        if info.Knives then
            if not (Config.UseSpecialSkills and UI.KnifeVolley and #enemies > 0) then
                return nil
            end
            local kv = UI.KnifeVolley
            pcall(kv.Clear, kv)
            pcall(UI.SelectDeckSkill, UI, actId)
            task.wait(0.05)

            local okAct, isActive = pcall(kv.Active, kv)
            if not (okAct and isActive) then
                pcall(UI.CancelSkillSelection, UI)
                return nil
            end

            local okChg, charges = pcall(kv.Charges, kv)
            charges = (okChg and type(charges) == "number") and charges or 0
            local perCost = (info.Values and info.Values.KnifeMana) or 0
            local maxAffordable = (perCost > 0) and math.floor((mana + 1e-6) / perCost) or charges
            local throws = math.min(charges, maxAffordable)

            if throws <= 0 then
                pcall(UI.CancelSkillSelection, UI)
                pcall(kv.Clear, kv)
                return nil
            end

            local orderedEnemies = orderTargetsForDamage(enemies, desc.EffectiveDmg)
            local volleyDeadline = os.clock() + 3.5

            for startIdx = 1, #orderedEnemies do
                if os.clock() >= volleyDeadline then break end
                pcall(kv.Clear, kv)
                if not UI.Selected or UI.Selected.Selection ~= actId then
                    pcall(UI.SelectDeckSkill, UI, actId)
                end

                for t = 1, throws do
                    local okStill, stillActive = pcall(kv.Active, kv)
                    if not (okStill and stillActive) then
                        break
                    end
                    local targetEnemy = orderedEnemies[((startIdx + t - 2) % #orderedEnemies) + 1]
                    pcall(kv.Add, kv, targetEnemy.Order)
                end

                local okRem, remActive = pcall(kv.Active, kv)
                if okRem and remActive then
                    local okUsed, usedCount = pcall(kv.Used, kv)
                    if okUsed and (usedCount or 0) > 0 then
                        pcall(kv.Submit, kv)
                    end
                end

                task.wait(0.08)
                if not UI:IsMyTurn() or UI.Queued ~= nil then
                    pcall(kv.Clear, kv)
                    return true
                end
            end

            pcall(UI.CancelSkillSelection, UI)
            pcall(kv.Clear, kv)
            return nil
        end

        -- Special Case B: BlessVolley (info.Blessings == true)
        if info.Blessings then
            if not (Config.UseSpecialSkills and UI.BlessVolley and #livingAllies > 0) then
                return nil
            end
            local bv = UI.BlessVolley
            pcall(bv.Clear, bv)
            pcall(UI.SelectDeckSkill, UI, actId)
            task.wait(0.05)

            local okAct, isActive = pcall(bv.Active, bv)
            if not (okAct and isActive) then
                pcall(UI.CancelSkillSelection, UI)
                return nil
            end

            local okChg, charges = pcall(bv.Charges, bv)
            charges = (okChg and type(charges) == "number") and charges or 0
            local perCost = (info.Values and info.Values.BlessMana) or 0
            local maxAffordable = (perCost > 0) and math.floor((mana + 1e-6) / perCost) or charges
            local count = math.min(charges, maxAffordable)

            if count <= 0 then
                pcall(UI.CancelSkillSelection, UI)
                pcall(bv.Clear, bv)
                return nil
            end

            local sortedAllies = table.clone(livingAllies)
            table.sort(sortedAllies, function(a, b)
                local ra = (a:GetAttribute("Health") or 1) / math.max(a:GetAttribute("MaxHealth") or 1, 1)
                local rb = (b:GetAttribute("Health") or 1) / math.max(b:GetAttribute("MaxHealth") or 1, 1)
                return ra < rb
            end)

            local cap = (info.Values and info.Values.Cap) or 3
            for _ = 1, count do
                local okStill, stillActive = pcall(bv.Active, bv)
                if not (okStill and stillActive) then
                    break
                end
                local addedOne = false
                for _, ally in ipairs(sortedAllies) do
                    local order = ally:GetAttribute("Order")
                    local curBless = (ally:GetAttribute("Blessings") or 0) + ((bv.Assigned and bv.Assigned[order]) or 0)
                    if order ~= nil and curBless < cap then
                        pcall(bv.Add, bv, order)
                        addedOne = true
                        break
                    end
                end
                if not addedOne then break end
            end

            local okRem, remActive = pcall(bv.Active, bv)
            if okRem and remActive then
                local okUsed, usedCount = pcall(bv.Used, bv)
                if okUsed and (usedCount or 0) > 0 then
                    pcall(bv.Submit, bv)
                end
            end

            task.wait(0.08)
            local okAfter, stillAfter = pcall(bv.Active, bv)
            if okAfter and stillAfter then
                pcall(UI.CancelSkillSelection, UI)
                pcall(bv.Clear, bv)
            end

            if not UI:IsMyTurn() or UI.Queued ~= nil then
                return true
            end
            return nil
        end

        -- Standard / Picks Sub-Action: Revive
        if info.FallenTarget then
            for _, fallen in ipairs(fallenAllies) do
                local order = fallen:GetAttribute("Order")
                if order ~= nil then
                    local res = submitWithOvercharge(actId, info, mana, {
                        User = "Player",
                        SelectionType = "Action",
                        Selection = actId,
                        Target = order,
                    })
                    if res then return res end
                end
            end
            return nil
        end

        -- Self-Cast or All-Targets AoE
        if info.SelfCast or info.AllTargets then
            return submitWithOvercharge(actId, info, mana, {
                User = "Player",
                SelectionType = "Action",
                Selection = actId,
            })
        end

        -- Ally-Targeted Skill (supports AllyTargets == 2 -> Target2)
        if info.AllyTarget then
            if #livingAllies == 0 then return nil end
            local sortedAllies = table.clone(livingAllies)
            table.sort(sortedAllies, function(a, b)
                local ra = (a:GetAttribute("Health") or 1) / math.max(a:GetAttribute("MaxHealth") or 1, 1)
                local rb = (b:GetAttribute("Health") or 1) / math.max(b:GetAttribute("MaxHealth") or 1, 1)
                return ra < rb
            end)
            local target1 = sortedAllies[1]:GetAttribute("Order")
            local target2 = nil
            if info.AllyTargets == 2 and #sortedAllies > 1 then
                target2 = sortedAllies[2]:GetAttribute("Order")
                if target2 == target1 then
                    target2 = nil
                end
            end
            if target1 ~= nil then
                return submitWithOvercharge(actId, info, mana, {
                    User = "Player",
                    SelectionType = "Action",
                    Selection = actId,
                    Target = target1,
                    Target2 = target2,
                })
            end
            return nil
        end

        -- Single-Target / Sweep Enemy Attack (iterates candidates to bypass Intercepts/Covers/GazeLocked)
        local candidateTargets = orderTargetsForDamage(enemies, desc.EffectiveDmg)
        for _, enemy in ipairs(candidateTargets) do
            if not (UI:IsMyTurn() or (Config.QueueOutOfTurn and UI:CanQueue())) then
                return "TurnEnded"
            end
            local res = submitWithOvercharge(actId, info, mana, {
                User = "Player",
                SelectionType = "Action",
                Selection = actId,
                Target = enemy.Order,
            })
            if res then
                return res
            end
        end

        return nil
    end

    local function handleCombat()
        local isMyTurn = UI:IsMyTurn()
        local canQueueNow = false
        if not isMyTurn and Config.QueueOutOfTurn and UI.Queued == nil then
            local okQ, cq = pcall(UI.CanQueue, UI)
            canQueueNow = (okQ and cq == true)
        end

        if not isMyTurn and not canQueueNow then
            turnStartTime = nil
            local turnOwner = GameFolder:GetAttribute("TurnPlayer") or "Enemy"
            setStatus("Combat: Waiting (" .. tostring(turnOwner) .. ")")
            return Config.LoopInterval
        end

        local char, isSubUnit = UI:DeckCharacter()
        char = char or LocalPlayer.Character
        if not char then return Config.LoopInterval end

        syncOwnedSkillDropdownIfChanged()

        -- Anti-Stuck Turn Watchdog (> 12s on same turn)
        if isMyTurn then
            if not turnStartTime then
                turnStartTime = os.clock()
            elseif os.clock() - turnStartTime > 12.0 then
                setStatus("Watchdog: Unsticking stalled turn...")
                pcall(UI.CancelSkillSelection, UI)
                if UI.KnifeVolley then pcall(UI.KnifeVolley.Clear, UI.KnifeVolley) end
                if UI.BlessVolley then pcall(UI.BlessVolley.Clear, UI.BlessVolley) end
                UI.OverchargeArmed = nil
                turnStartTime = os.clock()
                forceSafeFallback(char)
                return 0.35
            end
        else
            turnStartTime = nil
        end

        if not Config.AutoAttack then
            setStatus("Combat: Manual Turn")
            return Config.LoopInterval
        end

        local hpRatio, hp, _, mana, maxMana = getUnitVitals(char)
        if not isMyTurn and canQueueNow and UI.PlanningMana then
            local okPlan, planMana = pcall(UI.PlanningMana, UI, char)
            if okPlan and type(planMana) == "number" then
                mana = planMana
            end
        end
        local manaRatio = mana / math.max(maxMana, 1)

        local enemies = getSortedEnemies()
        if #enemies == 0 then
            return 0.20
        end
        local totalEnemyHp = 0
        for _, e in ipairs(enemies) do
            totalEnemyHp = totalEnemyHp + e.EffHp
        end

        -- 1. Ready Gear Skills (player unit only)
        if isMyTurn and not isSubUnit and Config.UseGearSkills then
            local okGear, gearList = pcall(UI.GearSkills, UI)
            if okGear and type(gearList) == "table" then
                for _, entry in pairs(gearList) do
                    if type(entry) == "table" and entry.Action and entry.Item then
                        local okReady, ready = pcall(UI.GearReady, UI, entry.Action)
                        if okReady and ready then
                            setStatus("Combat: Gear -> " .. tostring(entry.Name or entry.Action))
                            pcall(UI.UseGearSkill, UI, entry.Item)
                            task.wait(0.18)
                            if not UI:IsMyTurn() then
                                turnStartTime = nil
                                return Config.LoopInterval
                            end
                        end
                    end
                end
            end
        end

        -- Discover & evaluate all usable skills (ALWAYS pairs() on DeckActions + DeckSlots fallback)
        local candidateIds = discoverOwnedActions(Config.UseSpecialSkills)
        local cooldowns = UI:GetCooldowns() or {}
        local upgrades = UpgradeData.Parse(char:GetAttribute("Upgrades"))

        local okLiv, livingAllies = pcall(UI.LivingAllies, UI)
        livingAllies = (okLiv and type(livingAllies) == "table") and livingAllies or {}
        local okFal, fallenAllies = pcall(UI.FallenAllies, UI)
        fallenAllies = (okFal and type(fallenAllies) == "table") and fallenAllies or {}

        local usableById = {}
        local reviveBucket = {}
        local healBucket = {}
        local attackBucket = {}
        local buffBucket = {}

        for _, actId in ipairs(candidateIds) do
            local info = ActionData[actId]
            local cd = cooldowns[actId] or 0

            local skipSkill = (info == nil)
                or (info.Picks ~= nil)
                or (cd > 0)
                or (info.PairOnly and #livingAllies < 2)
                or (info.HealthCost and hp <= info.HealthCost)

            if not skipSkill and (info.PickedBy or info.Knives or info.Blessings) and not Config.UseSpecialSkills then
                skipSkill = true
            end

            if not skipSkill then
                local isAffordable = false
                local specialReady = true

                if info.PickedBy then
                    if UI.SummonPicker and UI.SummonPicker.PickState then
                        local okPS, psReady = pcall(UI.SummonPicker.PickState, UI.SummonPicker, actId)
                        if okPS then
                            specialReady = (psReady == true)
                        end
                    end
                end

                local okCost, costTbl = pcall(UI.DeckCost, UI, actId, info, upgrades, mana)
                if okCost and type(costTbl) == "table" then
                    isAffordable = (costTbl.Affordable == true)
                else
                    isAffordable = (mana >= (info.ManaCost or 0))
                end

                if isAffordable and specialReady then
                    local okDmg, effDmg = pcall(UI.EffectiveDamage, UI, info)
                    local baseEffDmg = (okDmg and type(effDmg) == "number") and effDmg or (info.Damage or 0)
                    local multiHits = (info.Values and (tonumber(info.Values.Hits) or tonumber(info.Values.Volleys) or tonumber(info.Values.Strikes)))
                        or tonumber(info.Hits)
                        or 1
                    local totalEstDmg = baseEffDmg * math.max(multiHits, 1)
                    local healAmt = info.Heal or info.HealBase or 0

                    if info.Knives and UI.KnifeVolley then
                        local okCh, ch = pcall(UI.KnifeVolley.Charges, UI.KnifeVolley)
                        local charges = (okCh and type(ch) == "number") and charges or 0
                        local perCost = (info.Values and info.Values.KnifeMana) or 0
                        local throws = math.min(charges, perCost > 0 and math.floor((mana + 1e-6) / perCost) or charges)
                        if throws <= 0 then
                            totalEstDmg = 0
                            specialReady = false
                        else
                            totalEstDmg = baseEffDmg * throws
                        end
                    elseif info.Blessings and UI.BlessVolley then
                        local okCh, ch = pcall(UI.BlessVolley.Charges, UI.BlessVolley)
                        local charges = (okCh and type(ch) == "number") and charges or 0
                        local perCost = (info.Values and info.Values.BlessMana) or 0
                        local count = math.min(charges, perCost > 0 and math.floor((mana + 1e-6) / perCost) or charges)
                        if count <= 0 then
                            specialReady = false
                        else
                            healAmt = math.max(healAmt, 12 * count)
                        end
                    end

                    if specialReady then
                        local desc = {
                            Name = actId,
                            Info = info,
                            EffectiveDmg = baseEffDmg,
                            TotalDmg = totalEstDmg,
                            Heal = healAmt,
                            Score = 0,
                        }
                        usableById[actId] = desc

                        if info.FallenTarget then
                            if #fallenAllies > 0 then
                                desc.Score = 200 + healAmt
                                table.insert(reviveBucket, desc)
                            end
                        elseif (healAmt > 0 or info.Blessings) and (info.SelfCast or info.AllyTarget or info.AllTargets or info.Blessings) then
                            desc.Score = 150 + healAmt
                            table.insert(healBucket, desc)
                        elseif totalEstDmg > 0 and not info.AllyTarget then
                            local aoeMultiplier = 1.0
                            if #enemies >= 2 then
                                if info.AllTargets then
                                    aoeMultiplier = math.min(#enemies, 3) * 0.90
                                elseif info.Shape == "Sweep" then
                                    aoeMultiplier = 1.45
                                end
                            end
                            local lethalBonus = 0
                            for _, e in ipairs(enemies) do
                                if totalEstDmg >= e.EffHp then
                                    lethalBonus = 28
                                    break
                                end
                            end
                            desc.Score = (totalEstDmg * aoeMultiplier * 10)
                                + ((info.Cooldown or 0) * 6)
                                + ((info.ManaCost or 0) * 0.25)
                                + lethalBonus
                            table.insert(attackBucket, desc)
                        elseif actId == "ManaSiphon" and manaRatio < 0.45 and totalEnemyHp > 18 then
                            -- Wizard Arcane Overflow: restore mana when starved so high-impact spells stay online
                            desc.Score = (mana < 18) and 135 or 95
                            table.insert(attackBucket, desc)
                        else
                            if not info.AllyTarget or #livingAllies > 0 then
                                desc.Score = 30 + (info.AbsorbBase or 0) * 2 + (info.Cooldown or 0) * 4 + (info.ManaCost or 0) * 0.2
                                table.insert(buffBucket, desc)
                            end
                        end
                    end
                end
            end
        end

        local function sortByScoreDesc(a, b) return a.Score > b.Score end
        table.sort(reviveBucket, sortByScoreDesc)
        table.sort(healBucket, sortByScoreDesc)
        table.sort(attackBucket, sortByScoreDesc)
        table.sort(buffBucket, sortByScoreDesc)

        local function tryEmergencyHeal()
            if hpRatio >= Config.CombatHealThreshold then
                return nil
            end
            for _, sk in ipairs(healBucket) do
                setStatus("Combat: Heal -> " .. sk.Name)
                local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                if res then return res end
            end
            if isMyTurn and not isSubUnit and Config.AutoUsePotions then
                local potItem, potName = findCombatPotion()
                if potItem then
                    setStatus("Combat: Potion -> " .. tostring(potName))
                    local okPot, potRes = pcall(InventoryHandler.UseCombatItem, InventoryHandler, potItem)
                    if okPot and potRes then
                        return potRes
                    end
                end
            end
            return nil
        end

        local function handleCastOutcome(res)
            if res == "Free" then
                turnStartTime = os.clock()
                return 0.06
            end
            turnStartTime = nil
            return Config.LoopInterval
        end

        -- 2. Revive Fallen Allies
        if #fallenAllies > 0 and #reviveBucket > 0 then
            for _, sk in ipairs(reviveBucket) do
                setStatus("Combat: Revive -> " .. sk.Name)
                local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                if res then return handleCastOutcome(res) end
            end
        end

        -- 3. Emergency Heal (before Custom Priority when HealBeforePriority is ON)
        if Config.HealBeforePriority then
            local healRes = tryEmergencyHeal()
            if healRes then return handleCastOutcome(healRes) end
        end

        -- 4. Custom Skill Priority Queue (#1 downward)
        if Config.UseSkillPriority and not isSubUnit and #Config.SkillPriority > 0 then
            for i = 1, #Config.SkillPriority do
                local prioActId = Config.SkillPriority[i]
                local desc = prioActId and usableById[prioActId]
                if desc then
                    local validContext = true
                    if desc.Info.FallenTarget and #fallenAllies == 0 then
                        validContext = false
                    elseif (desc.Heal > 0 and not (desc.TotalDmg > 0)) and hpRatio > 0.92 then
                        validContext = false
                    end

                    if validContext then
                        setStatus(string.format("Priority #%d: %s", i, desc.Name))
                        local res = executeSkillDescriptor(desc, mana, enemies, livingAllies, fallenAllies)
                        if res then return handleCastOutcome(res) end
                    end
                end
            end
        end

        -- Emergency Heal (after Custom Priority if HealBeforePriority is OFF)
        if not Config.HealBeforePriority then
            local healRes = tryEmergencyHeal()
            if healRes then return handleCastOutcome(healRes) end
        end

        -- 5. Smart Auto-Scoring Fallback (Offensive -> Support/Buff)
        for _, sk in ipairs(attackBucket) do
            setStatus("Combat: " .. sk.Name .. " [" .. Config.TargetPriority .. "]")
            local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
            if res then return handleCastOutcome(res) end
        end

        for _, sk in ipairs(buffBucket) do
            setStatus("Combat: Buff -> " .. sk.Name)
            local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
            if res then return handleCastOutcome(res) end
        end

        -- 6. Safe Guard / Focus Fallback (LAST RESORT ONLY)
        if Config.AutoGuard and UI:IsMyTurn() then
            forceSafeFallback(char)
            turnStartTime = nil
        end

        return Config.LoopInterval
    end

    -- ========================================================================
    -- 5. NON-COMBAT STATE HANDLERS (SMART EVENTS, VOTING, FULL CAMP ECONOMY)
    -- ========================================================================
    local EVENT_DANGER_PATTERNS = {
        "damage",
        "lose health",
        "lose %d+ health",
        "health cost",
        "pay health",
        "bleed",
        "curse",
        "dread",
        "sacrifice",
        "wound",
        "-%d+ hp",
    }

    local function collectEventChoices()
        local choices = {}
        local seenIdx = {}

        local function addChoice(idx, textParts)
            if type(idx) ~= "number" or idx < 1 then return end
            local combined = table.concat(textParts, " "):lower()
            if not seenIdx[idx] then
                seenIdx[idx] = { Index = idx, Text = combined }
                table.insert(choices, seenIdx[idx])
            elseif combined ~= "" then
                seenIdx[idx].Text = seenIdx[idx].Text .. " " .. combined
            end
        end

        -- Source A: 3D EventScene.Options ({ [i] = { Text = ..., Sub = ..., Reward = ... } })
        if UI.VoteMode == "Scene" and UI.EventScene and type(UI.EventScene.Options) == "table" then
            for i, opt in pairs(UI.EventScene.Options) do
                if type(i) == "number" and type(opt) == "table" then
                    addChoice(i, {
                        tostring(opt.Text or ""),
                        tostring(opt.Sub or ""),
                        tostring(opt.Description or ""),
                        tostring(opt.Reward or ""),
                    })
                end
            end
        end

        -- Source B: 2D UI.EventOptions (GuiObjects for card event options)
        if type(UI.EventOptions) == "table" then
            for i, guiOpt in pairs(UI.EventOptions) do
                if type(i) == "number" and typeof(guiOpt) == "Instance" then
                    local parts = {}
                    for _, desc in ipairs(guiOpt:GetDescendants()) do
                        if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" then
                            table.insert(parts, desc.Text)
                        end
                    end
                    addChoice(i, parts)
                end
            end
        end

        -- Source C: UI.VoteLabels fallback
        if type(UI.VoteLabels) == "table" then
            for i, lblTxt in pairs(UI.VoteLabels) do
                if type(i) == "number" and type(lblTxt) == "string" then
                    addChoice(i, { lblTxt })
                end
            end
        end

        table.sort(choices, function(a, b)
            return a.Index < b.Index
        end)
        return choices
    end

    local EVENT_BOSS_PATTERNS = {
        "draw your weapons",
        "summon",
        "wake",
        "awaken",
        "challenge",
        "ring it",
        "ring the bell",
        "break the shrine",
        "break it",
        "pry out",
        "guardian",
        "champion",
        "monarch",
        "colossus",
        "bellwarden",
        "shrinekeeper",
        "knight",
        "bearsark",
        "stand your ground",
        "fight",
    }

    local function isDangerousEventText(lowerText)
        if type(lowerText) ~= "string" or lowerText == "" then
            return false
        end
        for _, pat in ipairs(EVENT_DANGER_PATTERNS) do
            if lowerText:find(pat) then
                return true
            end
        end
        return false
    end

    local function isBossSummonEventText(lowerText)
        if type(lowerText) ~= "string" or lowerText == "" then
            return false
        end
        for _, pat in ipairs(EVENT_BOSS_PATTERNS) do
            if lowerText:find(pat, 1, true) then
                return true
            end
        end
        return false
    end

    local function handleEvent()
        local choices = collectEventChoices()
        local hasBossDialogue = false
        for _, ch in ipairs(choices) do
            if ch.Text:find("draw your weapons", 1, true) or isBossSummonEventText(ch.Text) then
                hasBossDialogue = true
                break
            end
        end

        if not Config.AutoVoteEvents and not (Config.AutoSummonBoss and hasBossDialogue) then
            setStatus("Event: Manual")
            return Config.LoopInterval
        end

        if UI.VoteMode == "Scene" and UI.EventScene and UI.EventScene.Locked then
            setStatus("Event: Waiting for scene...")
            return Config.LoopInterval
        end

        local okVote, myVote = pcall(UI.GetPlayerVote, UI, LocalPlayer.Name)
        if okVote and myVote ~= nil then
            setStatus("Event: Voted #" .. tostring(myVote))
            return Config.LoopInterval
        end

        if os.clock() - lastVoteAt >= 0.80 then
            lastVoteAt = os.clock()
            local hpRatio = getUnitVitals()
            local chosenIdx = 1

            if #choices > 0 then
                chosenIdx = choices[1].Index
                local pickedBossOpt = false

                -- Prefer Boss summon / challenge / intro options when healthy and AutoSummonBoss is ON
                if Config.AutoSummonBoss and hpRatio >= 0.45 then
                    for _, ch in ipairs(choices) do
                        if isBossSummonEventText(ch.Text) then
                            chosenIdx = ch.Index
                            pickedBossOpt = true
                            break
                        end
                    end
                end

                if not pickedBossOpt and hpRatio < 0.45 then
                    for _, ch in ipairs(choices) do
                        if not isDangerousEventText(ch.Text) and not isBossSummonEventText(ch.Text) then
                            chosenIdx = ch.Index
                            break
                        end
                    end
                end
            end

            setStatus("Event: Selecting Option #" .. tostring(chosenIdx))
            pcall(function()
                PlayerRequest:FireServer("SetVote", chosenIdx)
            end)
        end
        return 0.45
    end

    local function is2DEventActive()
        if UI.VoteMode == "Event" or UI.VoteMode == "Scene" then
            return true
        end
        local okVis, vis = pcall(function()
            return UI.MainUI.UI.Voting.Stage.Event.Visible == true
        end)
        return okVis and vis
    end

    local function handleVoting()
        -- CRITICAL: 2D Card Events run under State == "Voting" with VoteMode == "Event"
        if is2DEventActive() then
            return handleEvent()
        end

        if not Config.AutoVotePaths then
            setStatus("Voting: Manual")
            return Config.LoopInterval
        end

        local okVote, existingVote = pcall(UI.GetPlayerVote, UI, LocalPlayer.Name)
        if okVote and existingVote ~= nil then
            setStatus("Voting: Locked #" .. tostring(existingVote))
            return Config.LoopInterval
        end

        if os.clock() - lastVoteAt < 0.8 then
            return Config.LoopInterval
        end

        local mode = UI.VoteMode
        if mode == "Oaths" or mode == "Omens" then
            lastVoteAt = os.clock()
            setStatus("Voting: " .. tostring(mode) .. " #1")
            pcall(function()
                PlayerRequest:FireServer("SetVote", 1)
            end)
            return 0.6
        end

        if mode == "Paths" and type(UI.PathCards) == "table" then
            local hpRatio = getUnitVitals()
            local bestIndex = nil
            local bestScore = -1e9

            for i, card in pairs(UI.PathCards) do
                if type(i) == "number"
                    and i ~= UI.LobbyVoteIndex
                    and i ~= UI.RestVoteIndex
                then
                    local styleLbl = UI.PathStyles and UI.PathStyles[i] and UI.PathStyles[i].Label
                    local cardLbl = card and card:FindFirstChild("TypeLabel", true)
                    local roomType = tostring(styleLbl or (cardLbl and cardLbl.Text) or ""):upper()
                    local isVeiled = card and card:GetAttribute("Veiled") == true

                    local score = 65
                    if isVeiled and roomType == "" then
                        score = 45
                    elseif roomType:find("CAMP") then
                        score = (hpRatio < Config.CampPathThreshold) and 130 or 55
                    elseif roomType:find("DESCENT") then
                        score = 80
                    elseif roomType:find("BOSS") or roomType:find("GUARDIAN") then
                        score = (hpRatio < Config.AvoidBossThreshold) and 10 or 90
                    elseif roomType:find("EVENT") or roomType:find("SHRINE") then
                        score = 72
                    elseif roomType:find("GATHER") or roomType:find("CAVE") or roomType:find("DELVE") then
                        score = 68
                    elseif roomType:find("FIGHT") or roomType:find("ELITE") then
                        score = 65
                    elseif isVeiled then
                        score = 45
                    end

                    if score > bestScore then
                        bestScore = score
                        bestIndex = i
                    end
                end
            end

            if bestIndex then
                lastVoteAt = os.clock()
                setStatus("Voting: Path #" .. tostring(bestIndex))
                pcall(function()
                    PlayerRequest:FireServer("SetVote", bestIndex)
                end)
                return 0.6
            end
        end

        setStatus("Voting: Waiting for options...")
        return Config.LoopInterval
    end

    local function handleCampOrRegroup(state)
        local char = LocalPlayer.Character
        local hpRatio = getUnitVitals(char)
        local _, profile = getClassProfile(char)

        -- 1. Dismiss Camp Tutorial Coach
        if UI.Camp and UI.Camp.TipsActive then
            pcall(UI.Camp.EndTips, UI.Camp, true)
        end

        -- 2. Auto-Accept Bounty at Camp (when no BountyId active & BountyBoard exists)
        if state == "Camp" and Config.AutoBountyAccept and not campSession.BountyChecked then
            campSession.BountyChecked = true
            if GameFolder:GetAttribute("BountyId") == nil and UI.Bounty then
                local interactables = workspace:FindFirstChild("Interactables")
                local board = interactables and interactables:FindFirstChild("BountyBoard")
                local part = board and board:FindFirstChild("InteractionPart")
                local boardMode = board and board:GetAttribute("BountyMode")

                if board and part and boardMode == "Offer" then
                    pcall(InventoryHandler.Close, InventoryHandler)
                    setStatus("Camp: Tweening to BountyBoard...")
                    tweenToPosition(
                        part.Position + Vector3.new(0, 2.5, 0),
                        Config.GatherWalkTimeout,
                        board,
                        { Camp = true }
                    )

                    if Running and Config.Enabled and ClientHandler.State == "Camp" and board.Parent then
                        pcall(UI.Bounty.OpenBoard, UI.Bounty, board)
                        task.wait(0.28)
                        for slotIdx = 1, 3 do
                            local okCan, canPick = pcall(UI.Bounty.CanChoose, UI.Bounty, slotIdx)
                            if okCan and canPick then
                                setStatus("Camp: Accepting Bounty #" .. tostring(slotIdx))
                                pcall(UI.Bounty.Choose, UI.Bounty, slotIdx)
                                task.wait(0.35)
                                break
                            end
                        end
                        pcall(UI.Bounty.CloseBoard, UI.Bounty)
                    end
                end
            end
        end

        local okCraftOpen, craftOpen = pcall(InventoryHandler.IsPageOpen, InventoryHandler, "Craft")
        local canAccessCraft = (okCraftOpen and craftOpen == true)

        -- 3. Auto-Learn Recipe Patterns in Bag
        if canAccessCraft and not campSession.Learned then
            campSession.Learned = true
            local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
            if okBag and type(bag) == "table" then
                for _, item in pairs(bag) do
                    if type(item) == "table" and item.ItemId and type(item.Learn) == "function" then
                        local okRec, recipeId = pcall(InventoryHandler.GetRecipeForPattern, InventoryHandler, item.ItemId)
                        if okRec and recipeId then
                            local okLocked, isLocked = pcall(InventoryHandler.IsRecipeLocked, InventoryHandler, recipeId)
                            if okLocked and isLocked then
                                setStatus("Camp: Learning recipe pattern...")
                                pcall(item.Learn, item)
                                task.wait(0.25)
                            end
                        end
                    end
                end
            end
        end

        -- Pre-equip bag upgrades before crafting so comparisons reflect best current gear
        if Config.AutoEquipGear and not campSession.Equipped then
            runAutoEquipPass(profile)
        end

        -- 4. Smart Auto-Craft Gear Upgrades (Craft -> Immediate Equip loop, max 6)
        if Config.AutoCraftGear and canAccessCraft and not campSession.CraftedGear then
            campSession.CraftedGear = true
            for _ = 1, 6 do
                if not Running or ClientHandler.State ~= state then break end
                local okStates, recipeStates = pcall(InventoryHandler.GetRecipeStates, InventoryHandler)
                local list = (okStates and type(recipeStates) == "table") and recipeStates.List or nil
                if type(list) ~= "table" then break end

                local ok2H, is2H = pcall(InventoryHandler.MainHandTwoHanded, InventoryHandler)
                local twoHandEquipped = (ok2H and is2H == true)

                local bestState = nil
                local bestGain = 0.05

                for _, st in pairs(list) do
                    if type(st) == "table" and st.Ready and st.Recipe and st.Result and st.Result.IsEquipment then
                        if not (st.Result.Category == "OffHand" and twoHandEquipped) then
                            local okCmp, cmp = pcall(InventoryHandler.GetComparison, InventoryHandler, st.Result, nil)
                            if okCmp and type(cmp) == "table" then
                                local gain = (cmp.Current == nil) and 100 or computeWeightedDeltas(cmp.Deltas, profile)
                                if cmp.Current == nil or gain > bestGain then
                                    bestGain = gain
                                    bestState = st
                                end
                            end
                        end
                    end
                end

                if not bestState then
                    break
                end

                setStatus("Craft Gear: " .. tostring(bestState.Result.ItemName or bestState.Result.Name or "Upgrade"))
                local okCraft, crafted = pcall(bestState.Recipe.Craft, bestState.Recipe)
                task.wait(0.40)
                if not (okCraft and crafted) then
                    break
                end
                runAutoEquipPass(profile)
            end
        end

        -- 5. Auto-Craft Consumables (HealingDraught & Meals, capped)
        if Config.AutoCraftConsumables and canAccessCraft and not campSession.CraftedCons then
            campSession.CraftedCons = true
            for _ = 1, 4 do
                if not Running or ClientHandler.State ~= state then break end
                local okStates, recipeStates = pcall(InventoryHandler.GetRecipeStates, InventoryHandler)
                local list = (okStates and type(recipeStates) == "table") and recipeStates.List or nil
                if type(list) ~= "table" then break end

                local craftedOne = false
                for _, st in pairs(list) do
                    if type(st) == "table" and st.Ready and st.Recipe and st.Result and not st.Result.IsEquipment then
                        local resData = st.Result
                        local resultId = st.Recipe.CraftItemId or resData.ItemId
                        local okCnt, ownedCnt = pcall(InventoryHandler.CountOwned, InventoryHandler, resultId)
                        ownedCnt = (okCnt and type(ownedCnt) == "number") and ownedCnt or 0

                        local wantPotion = (resData.CombatAction_ == "HealingDraught") and (ownedCnt < 3)
                        local wantMeal = (resData.Meal_ ~= nil)
                            and (LocalPlayer:GetAttribute("Meal") == nil)
                            and (ownedCnt == 0)

                        if wantPotion or wantMeal then
                            setStatus("Craft Item: " .. tostring(resData.ItemName or resData.Name or "Consumable"))
                            local okC, didCraft = pcall(st.Recipe.Craft, st.Recipe)
                            task.wait(0.35)
                            if okC and didCraft then
                                craftedOne = true
                            end
                            break
                        end
                    end
                end

                if not craftedOne then
                    break
                end
            end
        end

        -- 6. Auto-Equip Gear Upgrades
        if Config.AutoEquipGear and not campSession.Equipped then
            campSession.Equipped = true
            runAutoEquipPass(profile)
        end

        -- 7. Auto-Awaken Gear (Heartwood Core on Tier III+ gear, once per camp)
        if state == "Camp" and Config.AutoAwakenGear and not campSession.Awakened then
            campSession.Awakened = true
            local okCores, coreCount = pcall(InventoryHandler.CoreCount, InventoryHandler)
            if okCores and type(coreCount) == "number" and coreCount > 0 then
                local candidates = {}
                local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
                if okBag and type(bag) == "table" then
                    for _, it in pairs(bag) do
                        table.insert(candidates, it)
                    end
                end
                if type(InventoryHandler.Items) == "table" then
                    for _, it in pairs(InventoryHandler.Items) do
                        table.insert(candidates, it)
                    end
                end

                -- Prefer equipped gear first so we awaken what we're actively wearing
                table.sort(candidates, function(a, b)
                    local ea = (type(a) == "table" and a.Equipped) and 1 or 0
                    local eb = (type(b) == "table" and b.Equipped) and 1 or 0
                    return ea > eb
                end)

                local seenInst = {}
                for _, item in ipairs(candidates) do
                    if type(item) == "table" and item.Instance and not seenInst[item.Instance] and not item.Awakened then
                        seenInst[item.Instance] = true
                        local okCanAwk, canAwk = pcall(InventoryHandler.CanAwaken, InventoryHandler, item)
                        if okCanAwk and canAwk then
                            setStatus("Camp: Awakening Tier III+ Gear...")
                            pcall(InventoryHandler.PlaceOnRoot, InventoryHandler, item)
                            task.wait(0.15)
                            local okAwk, awkRes = pcall(function()
                                return RequestPlayer:InvokeServer("Awaken", { Item = item.Instance })
                            end)
                            task.wait(0.35)
                            if okAwk and awkRes then
                                runAutoEquipPass(profile)
                                break
                            end
                        end
                    end
                end
                pcall(InventoryHandler.CloseAwaken, InventoryHandler)
            end
        end

        -- 8. Auto-Trader (Sell Junk & Buy Healing Draughts when merchant active)
        if Config.AutoTrader and not campSession.Traded then
            campSession.Traded = true
            local okMerch, merchant = pcall(InventoryHandler.GetActiveMerchant, InventoryHandler)
            if okMerch and merchant ~= nil then
                setStatus("Trader: Selling junk...")
                pcall(InventoryHandler.SellJunk, InventoryHandler)
                task.wait(0.25)

                local vendor = InventoryHandler.Vendors and InventoryHandler.Vendors[merchant]
                if vendor and type(vendor.Items) == "table" then
                    for _ = 1, 3 do
                        local boughtOne = false
                        for _, vItem in pairs(vendor.Items) do
                            local itemData = type(vItem) == "table" and vItem.ItemId and ItemsData[vItem.ItemId]
                            if itemData
                                and itemData.CombatAction_ == "HealingDraught"
                                and (tonumber(vItem.Quantity) or 0) > 0
                                and type(vItem.Buy) == "function"
                            then
                                local okOwned, ownedCnt = pcall(InventoryHandler.CountOwned, InventoryHandler, vItem.ItemId)
                                ownedCnt = (okOwned and type(ownedCnt) == "number") and ownedCnt or 0
                                local curGold = getPlayerGold()
                                local price = tonumber(vItem.BuyPrice) or 0
                                local canAfford = (curGold == nil) or (curGold >= price)

                                if ownedCnt < 3 and canAfford then
                                    setStatus("Trader: Buying Healing Draught...")
                                    local okBuy, didBuy = pcall(vItem.Buy, vItem)
                                    task.wait(0.30)
                                    if okBuy and didBuy then
                                        boughtOne = true
                                    end
                                    break
                                end
                            end
                        end
                        if not boughtOne then
                            break
                        end
                    end
                end
            end
        end

        -- 9. Camp Drink & Auto Eat Meal
        hpRatio = getUnitVitals(LocalPlayer.Character)
        if Config.AutoUsePotions and not campSession.Drank and hpRatio < Config.CampHealThreshold then
            campSession.Drank = true
            local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
            if okBag and type(bag) == "table" then
                for _, item in pairs(bag) do
                    local itemData = type(item) == "table" and item.ItemId and ItemsData[item.ItemId]
                    if itemData then
                        local okDrk, canDrink = pcall(InventoryHandler.CampDrinkable, InventoryHandler, itemData)
                        if okDrk and canDrink then
                            setStatus(state .. ": Drinking camp potion...")
                            pcall(InventoryHandler.CampDrink, InventoryHandler, item)
                            task.wait(0.35)
                            break
                        end
                    end
                end
            end
        end

        if Config.AutoEatMeals and not campSession.AteMeal and LocalPlayer:GetAttribute("Meal") == nil then
            campSession.AteMeal = true
            local okBag, bag = pcall(InventoryHandler.BagItems, InventoryHandler)
            if okBag and type(bag) == "table" then
                for _, item in pairs(bag) do
                    local itemData = type(item) == "table" and item.ItemId and ItemsData[item.ItemId]
                    if itemData and itemData.Meal_ ~= nil then
                        setStatus(state .. ": Eating " .. tostring(itemData.ItemName or itemData.Name or "Meal"))
                        pcall(InventoryHandler.EatMeal, InventoryHandler, item)
                        task.wait(0.35)
                        break
                    end
                end
            end
        end

        -- 10. Spend Stat Points while available
        if Config.AutoSpendStats then
            local guardIter = 0
            while Running and guardIter < 30 do
                local okSpend, canSpend = pcall(InventoryHandler.CanSpendPoints, InventoryHandler)
                if not (okSpend and canSpend) then break end
                guardIter = guardIter + 1
                statFlip = not statFlip
                local statName = statFlip and profile.Primary or profile.Secondary
                setStatus(state .. ": +1 " .. statName)
                local okInv, spent = pcall(function()
                    return RequestPlayer:InvokeServer("SpendStatPoint", statName)
                end)
                if not (okInv and spent) then break end
                task.wait(0.15)
            end
        end

        -- 11. Ready Up
        if Config.AutoCampReady then
            local alreadyVoted = false
            if state == "Camp" and UI.Camp and type(UI.Camp.Votes) == "table" then
                alreadyVoted = table.find(UI.Camp.Votes[1] or {}, LocalPlayer.Name) ~= nil
            else
                local okV, v = pcall(UI.GetPlayerVote, UI, LocalPlayer.Name)
                alreadyVoted = (okV and v ~= nil)
            end

            if not alreadyVoted and os.clock() - lastVoteAt >= 1.2 then
                lastVoteAt = os.clock()
                setStatus(state .. ": Readying Up...")
                pcall(function()
                    PlayerRequest:FireServer("SetVote", 1)
                end)
            else
                setStatus(state .. ": Ready (Waiting)")
            end
        else
            setStatus(state .. ": Manual Ready")
        end

        return Config.LoopInterval
    end

    -- ========================================================================
    -- 6. TWEEN GATHER, BOSS DOOR/SUMMON TRIGGER & RUN/LEVER PHASE HANDLER
    -- ========================================================================
    local GATHER_NODE_NAMES = {
        Forage = true,
        Vein = true,
        GatherNode = true,
        Secret = true,
        RingSkeleton = true,
        Sleeper = true,
        Key = true,
    }
    local BLOCKED_NODE_ATTRS = {
        "Disabled", "Hidden", "Dormant", "Depleted", "Taken", "Woken", "Looted", "Activated", "Pulled", "Used"
    }
    local BOSS_TRIGGER_KEYWORDS = {
        "door", "gate", "bell", "altar", "shrine", "lever", "summon", "boss",
        "cairn", "seal", "horn", "rite", "crown", "waystation", "switch",
        "winch", "gong", "pedestal", "reliquary", "pit", "nave", "spire", "throne",
        "knock", "roadhouse", "well", "ember", "brazier", "cauldron", "open", "enter",
    }

    local function matchesBossTriggerKeyword(str)
        if type(str) ~= "string" or str == "" then
            return false
        end
        local low = str:lower()
        for _, kw in ipairs(BOSS_TRIGGER_KEYWORDS) do
            if low:find(kw, 1, true) then
                return true
            end
        end
        return false
    end

    local function hasBlockedNodeAttr(inst)
        if not inst then return true end
        for _, attr in ipairs(BLOCKED_NODE_ATTRS) do
            if inst:GetAttribute(attr) then
                return true
            end
        end
        return false
    end

    local function isInteractableUsable(model)
        if not (model and model.Parent) then
            return false
        end
        local part = model:FindFirstChild("InteractionPart")
        if not part then
            return false
        end
        if hasBlockedNodeAttr(model) then
            return false
        end
        if InteractableHandler and InteractableHandler.Interactables then
            local obj = InteractableHandler.Interactables[model]
            if obj and obj.Busy then
                return false
            end
        end
        return true
    end

    local function canAttemptTrigger(inst)
        local rec = triggerAttempts[inst]
        if not rec then
            return true
        end
        if rec.count >= 5 then
            return false
        end
        return (os.clock() - rec.lastAt) >= 3.0
    end

    local function markTriggerAttempt(inst)
        local rec = triggerAttempts[inst]
        if not rec then
            triggerAttempts[inst] = { count = 1, lastAt = os.clock() }
        else
            rec.count = rec.count + 1
            rec.lastAt = os.clock()
        end
    end

    local function triggerProximityPromptSafe(prompt)
        if not (prompt and prompt.Parent and prompt.Enabled) then
            return false
        end
        -- 1. Try executor fireproximityprompt at EXECUTOR_IDENTITY
        callWithIdentity(EXECUTOR_IDENTITY, function()
            if type(fireproximityprompt) == "function" then
                fireproximityprompt(prompt)
            end
        end)
        task.wait(0.12)
        -- 2. Fallback / supplement: native InputHoldBegin -> HoldDuration -> InputHoldEnd
        if prompt.Parent and prompt.Enabled then
            local holdSec = math.clamp((tonumber(prompt.HoldDuration) or 0.5) + 0.15, 0.15, 2.5)
            pcall(prompt.InputHoldBegin, prompt)
            task.wait(holdSec)
            pcall(prompt.InputHoldEnd, prompt)
        end
        return true
    end

    local function tweenToAndInteract(model, timeoutSec, allowedStates)
        local part = model and model:FindFirstChild("InteractionPart")
        if not (model and model.Parent and part) then
            return false
        end

        local targetPos = part.Position + Vector3.new(0, 2.5, 0)
        tweenToPosition(targetPos, timeoutSec or Config.GatherWalkTimeout, model, allowedStates)

        if UI.Gather and UI.Gather.StrikeVein then
            return true
        end
        if not (Running and Config.Enabled and model.Parent and isMovementStateValid(allowedStates)) then
            return false
        end

        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local maxRange = (model:GetAttribute("InteractionRange") or 10) + 4
        if hrp and (hrp.Position - part.Position).Magnitude <= maxRange then
            local okInv, invRes = pcall(function()
                return InteractRequest:InvokeServer("Interact", model)
            end)
            if okInv and invRes and InteractableHandler and InteractableHandler.Interactables then
                local obj = InteractableHandler.Interactables[model]
                if obj and type(obj.Interact) == "function" then
                    pcall(obj.Interact, obj)
                end
            end
            local prompt = model:FindFirstChildWhichIsA("ProximityPrompt", true)
            if prompt and prompt.Enabled then
                triggerProximityPromptSafe(prompt)
            end
            return okInv and invRes or false
        end
        return false
    end

    -- Scans Interactables, Interactions, Map, and workspace for Boss Doors/Bells/Altars/Levers/Prompts
    local function findBossOrObjectiveTarget(hrp, inRunPhase)
        local candidates = {}
        local seen = {}
        local isBossArena = (GameFolder:GetAttribute("BossFight") == true)

        -- Direct ProximityPrompt handler (handles BasePart-hosted prompts like Workspace.Map.Waystation.KnockPrompt)
        local function considerPrompt(prompt, requireBossKeyword)
            if not (prompt and prompt.Parent and prompt.Enabled and not seen[prompt]) then
                return
            end
            if LocalPlayer.Character and prompt:IsDescendantOf(LocalPlayer.Character) then
                return
            end
            if not canAttemptTrigger(prompt) then
                return
            end

            local part = nil
            if prompt.Parent:IsA("BasePart") then
                part = prompt.Parent
            elseif prompt.Parent:IsA("Attachment") and prompt.Parent.Parent and prompt.Parent.Parent:IsA("BasePart") then
                part = prompt.Parent.Parent
            else
                part = prompt:FindFirstAncestorWhichIsA("BasePart")
            end
            if not part or hasBlockedNodeAttr(part) then
                return
            end

            local ownerInteractable = prompt:FindFirstAncestor("BountyBoard") or prompt:FindFirstAncestor("CampStation")
            if ownerInteractable then
                return
            end

            local promptLabel = (prompt.ObjectText ~= "" and (prompt.ActionText .. " " .. prompt.ObjectText))
                or (prompt.ActionText ~= "" and prompt.ActionText)
                or part.Name

            if requireBossKeyword and not isBossArena then
                local combinedTxt = tostring(prompt.ActionText) .. " " .. tostring(prompt.ObjectText) .. " " .. tostring(part.Name) .. " " .. tostring(prompt.Name)
                if not matchesBossTriggerKeyword(combinedTxt) then
                    return
                end
            end

            seen[prompt] = true
            table.insert(candidates, {
                Key = prompt,
                Watch = part,
                Model = part:IsA("Model") and part or nil,
                Part = part,
                Prompt = prompt,
                Label = promptLabel,
                Dist = (hrp.Position - part.Position).Magnitude,
            })
        end

        local function considerModel(m, requireBossKeyword)
            if not (m and m.Parent and not seen[m] and m ~= LocalPlayer.Character) then
                return
            end
            if m.Name == "BountyBoard" or m.Name == "CampStation" then
                return
            end
            if m.Name == "CaveMouth" and m:GetAttribute("Exit") ~= "Gate" then
                return
            end
            if hasBlockedNodeAttr(m) or not canAttemptTrigger(m) then
                return
            end

            local part = m:FindFirstChild("InteractionPart")
            local prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
            if prompt and not prompt.Enabled then
                prompt = nil
            end
            if not part then
                if prompt then
                    considerPrompt(prompt, requireBossKeyword)
                end
                return
            end

            if requireBossKeyword and not isBossArena then
                local interactTxt = tostring(m:GetAttribute("InteractText") or "")
                local promptTxt = prompt and (tostring(prompt.ActionText) .. " " .. tostring(prompt.ObjectText)) or ""
                local isGateExit = (m:GetAttribute("Exit") == "Gate")
                if not (isGateExit
                    or matchesBossTriggerKeyword(m.Name)
                    or matchesBossTriggerKeyword(interactTxt)
                    or matchesBossTriggerKeyword(promptTxt))
                then
                    return
                end
            end

            seen[m] = true
            if prompt then
                seen[prompt] = true
            end
            table.insert(candidates, {
                Key = m,
                Watch = m,
                Model = m,
                Part = part,
                Prompt = prompt,
                Label = m.Name,
                Dist = (hrp.Position - part.Position).Magnitude,
            })
        end

        local intFolder = workspace:FindFirstChild("Interactables")
        if intFolder then
            for _, m in ipairs(intFolder:GetChildren()) do
                considerModel(m, not inRunPhase)
            end
        end

        local interactionsFolder = workspace:FindFirstChild("Interactions")
        if interactionsFolder then
            for _, m in ipairs(interactionsFolder:GetChildren()) do
                considerModel(m, not inRunPhase)
            end
        end

        local mapFolder = workspace:FindFirstChild("Map")
        if mapFolder then
            for _, inst in ipairs(mapFolder:GetDescendants()) do
                if inst:IsA("ProximityPrompt") and inst.Enabled then
                    considerPrompt(inst, not inRunPhase)
                elseif inst.Name == "InteractionPart" and inst.Parent then
                    considerModel(inst.Parent, not inRunPhase)
                end
            end
        end

        for _, m in ipairs(workspace:GetChildren()) do
            if m:IsA("Model") and m ~= LocalPlayer.Character and m.Name ~= "Map" then
                considerModel(m, not inRunPhase)
            elseif m:IsA("BasePart") then
                local p = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                if p and p.Enabled then
                    considerPrompt(p, not inRunPhase)
                end
            end
        end

        table.sort(candidates, function(a, b)
            return a.Dist < b.Dist
        end)
        return candidates[1]
    end

    local function tryTriggerBossOrObjective(inRunPhase)
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        if not hrp then return false end

        local entry = findBossOrObjectiveTarget(hrp, inRunPhase)
        if not entry then
            return false
        end

        markTriggerAttempt(entry.Key)
        local prefix = inRunPhase and "RunPhase: Tweening to " or "Boss Trigger: "
        setStatus(prefix .. tostring(entry.Label))

        -- Stand slightly in front of door/trigger part within activation distance
        local partPos = entry.Part.Position
        local flatVec = Vector3.new(partPos.X - hrp.Position.X, 0, partPos.Z - hrp.Position.Z)
        local standPos
        if flatVec.Magnitude > 3.5 then
            local stopOffset = flatVec.Unit * 3.0
            local standY = math.clamp(hrp.Position.Y, partPos.Y - 3.5, partPos.Y + 2.5)
            standPos = Vector3.new(partPos.X - stopOffset.X, standY, partPos.Z - stopOffset.Z)
        else
            standPos = Vector3.new(partPos.X, math.clamp(hrp.Position.Y, partPos.Y - 3.0, partPos.Y + 2.5), partPos.Z)
        end

        local allowed = { Game = true, Gather = true }
        tweenToPosition(
            standPos,
            math.max(Config.GatherWalkTimeout, 7),
            entry.Watch,
            allowed
        )

        if not (Running and Config.Enabled and entry.Part.Parent) then
            return false
        end

        hrp = LocalPlayer.Character and LocalPlayer.Character:FindFirstChild("HumanoidRootPart")
        local maxActDist = (entry.Prompt and (entry.Prompt.MaxActivationDistance + 4)) or 16
        if hrp and (hrp.Position - entry.Part.Position).Magnitude <= maxActDist then
            if entry.Model and entry.Model:FindFirstChild("InteractionPart") then
                local okInv, invRes = pcall(function()
                    return InteractRequest:InvokeServer("Interact", entry.Model)
                end)
                if okInv and invRes and InteractableHandler and InteractableHandler.Interactables then
                    local obj = InteractableHandler.Interactables[entry.Model]
                    if obj and type(obj.Interact) == "function" then
                        pcall(obj.Interact, obj)
                    end
                end
            end
            local prompt = entry.Prompt or (entry.Watch and entry.Watch:FindFirstChildWhichIsA("ProximityPrompt", true))
            if prompt and prompt.Enabled then
                setStatus("Boss Trigger: Activating " .. tostring(entry.Label))
                triggerProximityPromptSafe(prompt)
            end
            return true
        end
        return false
    end

    local function handleGather(inRunPhaseOnly)
        -- 1. Flawless Mining Minigame Priority (0.02s precision tick)
        local gatherUI = UI.Gather
        if gatherUI and gatherUI.StrikeVein then
            local now = os.clock()
            local lockUntil = gatherUI.LockUntil or 0
            local cycle = gatherUI.Cycle or 0
            local strike = GatherData.Strike
            if now >= lockUntil and math.abs((now - cycle) - strike.Approach) <= strike.Window then
                setStatus("Gather: Perfect Vein Strike!")
                pcall(gatherUI.OnStrikeInput, gatherUI)
            else
                setStatus("Gather: Timing Vein...")
            end
            return 0.02
        end

        local folder = workspace:FindFirstChild("Interactables")
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")

        -- Free-Roam Combat Run/Lever Phase (UI:InRunPhase())
        if inRunPhaseOnly then
            if Config.AutoSummonBoss or Config.AutoGather then
                if tryTriggerBossOrObjective(true) then
                    return 0.15
                end
            end
            setStatus("Combat: Run Phase active")
            return 0.20
        end

        if not Config.AutoGather and not Config.AutoSummonBoss then
            setStatus("Gather: Manual")
            return Config.LoopInterval
        end

        local gatherStage = GameFolder:GetAttribute("GatherStage") or 1

        -- 2. Loot Nodes (including Boss Gate Stealth Keys) while GatherStage < Config.FleeGatherAtStage
        if Config.AutoGather and folder and hrp and gatherStage < Config.FleeGatherAtStage and GameFolder:GetAttribute("GatherActive") ~= false then
            local nearestNode = nil
            local nearestDist = math.huge

            for _, model in ipairs(folder:GetChildren()) do
                if GATHER_NODE_NAMES[model.Name] and isInteractableUsable(model) then
                    local dist = (hrp.Position - model.InteractionPart.Position).Magnitude
                    if dist < nearestDist then
                        nearestDist = dist
                        nearestNode = model
                    end
                end
            end

            if nearestNode then
                setStatus("Gather: Tweening to " .. nearestNode.Name)
                tweenToAndInteract(nearestNode, Config.GatherWalkTimeout, { Gather = true })
                return 0.15
            end
        end

        -- 3. Advance via Boss Gate (CaveMouth Exit=="Gate") when AutoSummonBoss is ON, or Flee via Exit CaveMouth
        if folder then
            local gateMouth = nil
            local exitMouth = nil
            for _, m in ipairs(folder:GetChildren()) do
                if m.Name == "CaveMouth" and isInteractableUsable(m) then
                    if m:GetAttribute("Exit") == "Gate" then
                        gateMouth = gateMouth or m
                    else
                        exitMouth = exitMouth or m
                    end
                end
            end

            local hpRatio = getUnitVitals(char)
            local targetMouth = nil
            if Config.AutoSummonBoss and gateMouth and hpRatio >= 0.35 then
                targetMouth = gateMouth
            else
                targetMouth = exitMouth or gateMouth
            end

            if targetMouth then
                local isGate = (targetMouth:GetAttribute("Exit") == "Gate")
                local expectedLeaving = isGate and "Gate" or true
                local curLeaving = LocalPlayer:GetAttribute("GatherLeaving")
                local part = targetMouth:FindFirstChild("InteractionPart")

                -- CRITICAL: Do NOT re-interact if already holding GatherLeaving == expectedLeaving,
                -- because CaveMouth toggles back to "Stay" / "Step Back" on second interaction!
                if curLeaving == expectedLeaving then
                    if hrp and part and (hrp.Position - part.Position).Magnitude > 10 then
                        tweenToPosition(
                            part.Position + Vector3.new(0, 2.5, 0),
                            Config.GatherWalkTimeout,
                            targetMouth,
                            { Gather = true }
                        )
                    end
                    setStatus(isGate and "Gather: Holding Boss Gate..." or "Gather: Holding Exit...")
                    return 0.45
                end

                setStatus(isGate and "Gather: Entering Boss Gate..." or "Gather: Tweening to CaveMouth...")
                if tweenToAndInteract(targetMouth, Config.GatherWalkTimeout, { Gather = true }) then
                    return 0.65
                end
            end
        end

        -- 4. Boss Walk-Up / Cutscene Door / Altar Prompts in State == "Gather"
        -- (e.g. Waystation Vane the Red KnockPrompt, WellCutscene, EmberCutscene)
        if Config.AutoSummonBoss then
            if tryTriggerBossOrObjective(false) then
                return 0.55
            end
        end

        if Config.AutoCampReady and os.clock() - lastVoteAt >= 1.2 then
            lastVoteAt = os.clock()
            setStatus("Gather: Voting Exit...")
            pcall(function()
                PlayerRequest:FireServer("SetVote", 1)
            end)
        end

        return Config.LoopInterval
    end

    -- ========================================================================
    -- MAIN DUNGEON TICK LOOP (RUNS AT GAME_SCRIPT_IDENTITY = 2)
    -- ========================================================================
    callWithIdentity(GAME_SCRIPT_IDENTITY, syncOwnedSkillDropdownIfChanged)

    while Running do
        local waitTime = Config.LoopInterval

        local okTick, tickErr = callWithIdentity(GAME_SCRIPT_IDENTITY, function()
            local activeChar = LocalPlayer.Character
            local cls = getClassProfile(activeChar)
            local _, hp, maxHp, mana, maxMana = getUnitVitals(activeChar)
            local state = ClientHandler.State
            setVitals(state or "Loading", cls, hp, maxHp, mana, maxMana)

            syncOwnedSkillDropdownIfChanged()

            if not Config.Enabled then
                turnStartTime = nil
                setStatus("Paused")
                waitTime = 0.5
                return
            end

            -- High-Priority Interrupts run BEFORE State Machine every tick
            local interrupted, intWait = handleInterrupts()
            if interrupted then
                waitTime = intWait or 0.1
                return
            end

            if state ~= lastState then
                table.clear(triggerAttempts)
                if state == "Camp" or state == "Regroup" then
                    resetCampSession()
                end
                if state ~= "Game" then
                    turnStartTime = nil
                end
                lastState = state
            end

            if state == "Game" then
                local okRP, inRP = pcall(UI.InRunPhase, UI)
                if okRP and inRP then
                    turnStartTime = nil
                    waitTime = handleGather(true)
                elseif Config.AutoSummonBoss and #getSortedEnemies() == 0 and tryTriggerBossOrObjective(false) then
                    turnStartTime = nil
                    waitTime = 0.35
                else
                    waitTime = handleCombat()
                end
            elseif state == "Voting" then
                waitTime = handleVoting()
            elseif state == "Event" then
                waitTime = handleEvent()
            elseif state == "Camp" or state == "Regroup" then
                waitTime = handleCampOrRegroup(state)
            elseif state == "Gather" then
                waitTime = handleGather(false)
            else
                setStatus("State: " .. tostring(state or "Loading"))
                waitTime = Config.LoopInterval
            end
        end)

        if not okTick then
            setStatus("Recovering: " .. tostring(tickErr):sub(1, 34))
            waitTime = 0.5
        end

        task.wait(waitTime or Config.LoopInterval)
    end
end

-- ============================================================================
-- ENTRYPOINT DISPATCH (NON-BLOCKING BACKGROUND THREAD)
-- ============================================================================
task.spawn(function()
    if game.PlaceId == LOBBY_PLACE_ID then
        runLobby()
    elseif game.PlaceId == DUNGEON_PLACE_ID or ReplicatedStorage:FindFirstChild("GameFolder") then
        runDungeon()
    else
        setStatus("Detecting Place...")
        local gf = ReplicatedStorage:WaitForChild("GameFolder", 5)
        if gf then
            runDungeon()
        else
            runLobby()
        end
    end
end)
