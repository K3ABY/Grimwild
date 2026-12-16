--!nocheck
-- ============================================================================
-- Grimwilds — Principal Production Full AFK Auto-Play Script (MacLib Edition)
-- Live-Verified via Roblox MCP & Decompiled Client Source:
--   Lobby / Hub : Place 131265944306448
--   Main Dungeon: Place 80862109700822
-- ============================================================================

local GuiService = game:GetService("GuiService")
local HttpService = game:GetService("HttpService")
local Lighting = game:GetService("Lighting")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")
local VirtualUser = game:GetService("VirtualUser")
local okVIM, VirtualInputManager = pcall(game.GetService, game, "VirtualInputManager")
if not okVIM then
    VirtualInputManager = nil
end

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

local DEFAULT_PATH_PRIORITY = { "Subclass", "Camp", "Event", "Gather", "Fight", "Boss", "Veiled" }

local function normalizePathPriorityList(rawList)
    local out = {}
    local seen = {}
    local validSet = {}
    for _, name in ipairs(DEFAULT_PATH_PRIORITY) do
        validSet[name] = true
    end
    if type(rawList) == "table" then
        for _, v in ipairs(rawList) do
            if type(v) == "string" and validSet[v] and not seen[v] then
                seen[v] = true
                table.insert(out, v)
            end
        end
    end
    for _, name in ipairs(DEFAULT_PATH_PRIORITY) do
        if not seen[name] then
            seen[name] = true
            table.insert(out, name)
        end
    end
    return out
end

local DEFAULT_CONFIG = {
    -- Tab 1: Main
    Enabled = true,
    GameSpeed = 2,                  -- 1 or 2
    FarmPreset = "Balanced",        -- "Balanced", "Boss Rush", "Gather / Gold", "Safe Survival", "Class Upgrade Rush"
    TryContinueSavedRun = true,
    AutoStartLobby = true,
    AutoPlayAgain = true,
    AutoRecoverTeleport = true,
    AutoRejoinOnKick = true,

    -- Tab 2: Combat
    AutoAttack = true,
    TargetPriority = "Weakest",     -- "Weakest" or "Strongest"
    PrioritizeLethal = true,
    CombatHealThreshold = 0.45,     -- 0.10 .. 0.90
    AutoSummonBoss = true,
    AutoMinigame = true,
    AutoBossDodge = true,           -- Boss RunPhase: DON'T MOVE freeze, Jump cues, floor hazard/poison dodge
    UseOvercharge = true,
    UseGearSkills = true,
    UseSpecialSkills = true,        -- Picks/SummonPicker, KnifeVolley, BlessVolley
    AutoUsePotions = true,
    AutoGuard = true,
    QueueOutOfTurn = false,
    AutoStruggleQTE = true,
    HumanizedDelay = false,         -- Optional 0.12s - 0.35s randomized delay before actions

    -- Tab 3: Custom Skill Priority
    UseSkillPriority = false,
    HealBeforePriority = true,
    SkillPriority = {},             -- Ordered array of action IDs (#1 runs first)

    -- Tab 4: Adventure (Camp, Craft, Awaken, Trader, Bounty, Drafts, Voting, Gather, Visuals)
    InstantRemotePrompts = true,
    ClickToMoveFallback = true,
    AutoSprint = true,
    PrioritizeSubclass = true,
    AutoClassUpgrade = true,
    PathPriority = { "Subclass", "Camp", "Event", "Gather", "Fight", "Boss", "Veiled" },
    Fullbright = false,
    DungeonEsp = false,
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
    BoonWhitelist = "",             -- Comma-separated keywords (+500 score)
    BoonBlacklist = "",             -- Comma-separated keywords (-500 score)
    AutoTakeRelic = true,
    BargainChoice = "Refuse",       -- "Refuse" or "Sell"
    AutoVotePaths = true,
    AutoVoteEvents = true,
    AvoidWalkingRooms = true,       -- Avoid Gather / walking encounters when non-walking paths exist
    AutoGather = true,
    CampPathThreshold = 0.60,       -- 0.20 .. 0.90
    AvoidBossThreshold = 0.65,      -- 0.20 .. 0.95
    FleeGatherAtStage = 3,          -- 1 .. 3

    -- Tab 5: Settings & 24/7 AFK
    UiScale = 100,                  -- 50 .. 140 (% multiplier relative to responsive device fit)
    FpsBoost = false,
    FpsCap = 60,                    -- 15 .. 60
    BlackScreenAfk = false,
    AutoReinjectUrl = "",
    WebhookEnabled = false,
    WebhookUrl = "",
    WebhookPingUserId = "",
    WebhookHourlySummary = false,
    WebhookNotifyRunEnd = true,
    WebhookNotifyRare = true,       -- Relics, Legendary Boons, Class Upgrades, Boss Fights
    WebhookNotifyErrors = true,     -- Teleport failures / prolonged stalls / disconnects
    LoopInterval = 0.25,            -- 0.10 .. 1.00s
    PromptCooldown = 0.45,          -- 0.15 .. 2.50s per-target remote/prompt cooldown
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
Config.PathPriority = normalizePathPriorityList(Config.PathPriority)

-- Persistent Session Metrics across reloads
env.GrimwildsSessionStats = env.GrimwildsSessionStats or {
    SessionStartUnix = os.time(),
    SessionStartClock = os.clock(),
    RunsCompleted = 0,
    TotalGoldEarned = 0,
    LastObservedRunGold = 0,
    LastHourlyAt = os.clock(),
}
local SessionStats = env.GrimwildsSessionStats

local Running = true
local Connections = {}
local SpawnedThreads = {}
local LoadedWindow = nil

local function spawnManaged(fn)
    local th = task.spawn(fn)
    table.insert(SpawnedThreads, th)
    return th
end
local MainWindowFrame = nil
local FloatingToggleGui = nil
local BlackScreenGui = nil
local EspContainer = nil
local ActiveMoveCleanup = nil
local ActiveSprintCleanup = nil
local RestoreFullbrightFn = nil
local RestoreFpsBoostFn = nil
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

-- Timeout-Safe Remote Invoker: Prevents lagged InvokeServer calls from permanently yielding the bot!
local function invokeWithTimeout(remote, timeoutSec, ...)
    if not remote then
        return false, "NoRemote"
    end
    local args = table.pack(...)
    local limit = tonumber(timeoutSec) or 4.5
    local done = false
    local callOk = false
    local r1, r2 = nil, nil

    task.spawn(function()
        callWithIdentity(GAME_SCRIPT_IDENTITY, function()
            callOk, r1, r2 = pcall(function()
                return remote:InvokeServer(table.unpack(args, 1, args.n))
            end)
        end)
        done = true
    end)

    local deadline = os.clock() + limit
    while not done and Running and os.clock() < deadline do
        task.wait(0.03)
    end

    if not done then
        return false, "Timeout"
    end
    return callOk, r1, r2
end

local function applyHumanizedDelay()
    if Config.HumanizedDelay then
        task.wait(0.12 + math.random() * 0.23)
    end
end

-- Safe UI Parent Helper (Executor Identity Only — NEVER called directly from Identity 2!)
local function getSafeUiParent()
    local parentInst = nil
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(gethui) == "function" then
            local okH, hui = pcall(gethui)
            if okH and hui then
                parentInst = hui
                return
            end
        end
        local okCG, cg = pcall(game.GetService, game, "CoreGui")
        if okCG and cg then
            parentInst = cg
        end
    end)
    return parentInst
end

-- ============================================================================
-- PERSISTENT JSON STORAGE (Full Config + Custom Lists — Auto-Saved & Auto-Loaded)
-- ============================================================================
local CUSTOM_LISTS_FOLDER = "GrimwildsAuto"
local CUSTOM_LISTS_PATH = "GrimwildsAuto/custom_lists.json"
local FULL_CONFIG_PATH = "GrimwildsAuto/config.json"
local lastSavedConfigJson = nil

local function ensureConfigFolders()
    if type(isfolder) == "function" and type(makefolder) == "function" then
        if not isfolder(CUSTOM_LISTS_FOLDER) then
            pcall(makefolder, CUSTOM_LISTS_FOLDER)
        end
        local settingsDir = CUSTOM_LISTS_FOLDER .. "/settings"
        if not isfolder(settingsDir) then
            pcall(makefolder, settingsDir)
        end
    end
end

local function serializeConfigForSave()
    local out = {}
    for k, defVal in pairs(DEFAULT_CONFIG) do
        local cur = Config[k]
        if cur == nil then
            cur = defVal
        end
        if k == "PathPriority" then
            out[k] = normalizePathPriorityList(cur)
        elseif k == "SkillPriority" then
            local clean = {}
            if type(cur) == "table" then
                for _, v in ipairs(cur) do
                    if type(v) == "string" and v ~= "" then
                        table.insert(clean, v)
                    end
                end
            end
            out[k] = clean
        elseif k == "UiScale" then
            out[k] = math.clamp(math.round(tonumber(cur) or 100), 50, 140)
        elseif type(defVal) == "boolean" then
            out[k] = (cur == true)
        elseif type(defVal) == "number" then
            out[k] = tonumber(cur) or defVal
        elseif type(defVal) == "string" then
            out[k] = tostring(cur or "")
        end
    end
    return out
end

local function saveFullConfigJson()
    local savedOk = false
    local errReason = nil
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(writefile) ~= "function" then
            errReason = "Executor has no writefile()"
            return
        end
        local ok, err = pcall(function()
            ensureConfigFolders()
            local encoded = HttpService:JSONEncode(serializeConfigForSave())
            writefile(FULL_CONFIG_PATH, encoded)
            lastSavedConfigJson = encoded
            savedOk = true
        end)
        if not ok then
            errReason = tostring(err)
        end
    end)
    return savedOk, errReason
end

local function loadFullConfigJson()
    local loadedOk = false
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(readfile) ~= "function" or type(isfile) ~= "function" then return end
        pcall(function()
            if not isfile(FULL_CONFIG_PATH) then return end
            local raw = readfile(FULL_CONFIG_PATH)
            if type(raw) ~= "string" or raw == "" then return end
            local decoded = HttpService:JSONDecode(raw)
            if type(decoded) ~= "table" then return end
            for k, defVal in pairs(DEFAULT_CONFIG) do
                local savedVal = decoded[k]
                if savedVal ~= nil then
                    if k == "PathPriority" and type(savedVal) == "table" then
                        Config.PathPriority = normalizePathPriorityList(savedVal)
                    elseif k == "SkillPriority" and type(savedVal) == "table" then
                        local clean = {}
                        for _, v in ipairs(savedVal) do
                            if type(v) == "string" and v ~= "" then
                                table.insert(clean, v)
                            end
                        end
                        Config.SkillPriority = clean
                    elseif k == "UiScale" and type(savedVal) == "number" then
                        Config.UiScale = math.clamp(math.round(savedVal), 50, 140)
                    elseif type(savedVal) == type(defVal) then
                        Config[k] = savedVal
                    end
                end
            end
            lastSavedConfigJson = raw
            loadedOk = true
        end)
    end)
    return loadedOk
end

local function saveCustomListsJson()
    local savedOk = false
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(writefile) ~= "function" then return end
        pcall(function()
            ensureConfigFolders()
            local data = {
                UiScale = math.clamp(math.round(tonumber(Config.UiScale) or 100), 50, 140),
                SkillPriority = type(Config.SkillPriority) == "table" and Config.SkillPriority or {},
                PathPriority = normalizePathPriorityList(Config.PathPriority),
                PrioritizeSubclass = (Config.PrioritizeSubclass ~= false),
                BoonWhitelist = tostring(Config.BoonWhitelist or ""),
                BoonBlacklist = tostring(Config.BoonBlacklist or ""),
            }
            writefile(CUSTOM_LISTS_PATH, HttpService:JSONEncode(data))
            savedOk = true
        end)
    end)
    saveFullConfigJson()
    return savedOk
end

local function loadCustomListsJson()
    local loadedOk = false
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(readfile) ~= "function" or type(isfile) ~= "function" then return end
        pcall(function()
            if not isfile(CUSTOM_LISTS_PATH) then return end
            local raw = readfile(CUSTOM_LISTS_PATH)
            if type(raw) ~= "string" or raw == "" then return end
            local decoded = HttpService:JSONDecode(raw)
            if type(decoded) ~= "table" then return end
            if type(decoded.UiScale) == "number" then
                Config.UiScale = math.clamp(math.round(decoded.UiScale), 50, 140)
            end
            if type(decoded.SkillPriority) == "table" then
                local clean = {}
                for _, v in ipairs(decoded.SkillPriority) do
                    if type(v) == "string" and v ~= "" then
                        table.insert(clean, v)
                    end
                end
                Config.SkillPriority = clean
            end
            if type(decoded.PathPriority) == "table" then
                Config.PathPriority = normalizePathPriorityList(decoded.PathPriority)
            end
            if type(decoded.PrioritizeSubclass) == "boolean" then
                Config.PrioritizeSubclass = decoded.PrioritizeSubclass
            end
            if type(decoded.BoonWhitelist) == "string" then
                Config.BoonWhitelist = decoded.BoonWhitelist
            end
            if type(decoded.BoonBlacklist) == "string" then
                Config.BoonBlacklist = decoded.BoonBlacklist
            end
            loadedOk = true
        end)
    end)
    return loadedOk
end

-- Load legacy custom lists first, then override with full config.json (most complete & recent)
loadCustomListsJson()
loadFullConfigJson()
if lastSavedConfigJson == nil then
    pcall(function()
        lastSavedConfigJson = HttpService:JSONEncode(serializeConfigForSave())
    end)
end
env.GrimwildsSaveCustomLists = saveCustomListsJson
env.GrimwildsLoadCustomLists = loadCustomListsJson
env.GrimwildsSaveConfig = saveFullConfigJson
env.GrimwildsLoadConfig = loadFullConfigJson

-- Background auto-save watcher: automatically persists ANY Config change within ~0.8s (survives teleports & rejoins!)
task.spawn(function()
    while Running do
        task.wait(0.8)
        if not Running then break end
        local okEnc, curJson = pcall(function()
            return HttpService:JSONEncode(serializeConfigForSave())
        end)
        if okEnc and type(curJson) == "string" and curJson ~= lastSavedConfigJson then
            saveFullConfigJson()
        end
    end
end)

local function parseKeywordList(csvStr)
    local out = {}
    if type(csvStr) ~= "string" or csvStr == "" then
        return out
    end
    for token in string.gmatch(csvStr, "[^,]+") do
        local clean = token:lower():gsub("^%s+", ""):gsub("%s+$", "")
        if clean ~= "" then
            table.insert(out, clean)
        end
    end
    return out
end

local function formatSessionDuration(sec)
    sec = math.max(0, math.floor(tonumber(sec) or 0))
    local h = math.floor(sec / 3600)
    local m = math.floor((sec % 3600) / 60)
    local s = sec % 60
    return string.format("%02d:%02d:%02d", h, m, s)
end

env.GrimwildsAutoCleanup = function()
    pcall(saveFullConfigJson)
    Running = false
    if type(ActiveMoveCleanup) == "function" then
        pcall(ActiveMoveCleanup)
        ActiveMoveCleanup = nil
    end
    if type(ActiveSprintCleanup) == "function" then
        pcall(ActiveSprintCleanup)
        ActiveSprintCleanup = nil
    end
    if type(RestoreFullbrightFn) == "function" then
        pcall(RestoreFullbrightFn)
        RestoreFullbrightFn = nil
    end
    if type(RestoreFpsBoostFn) == "function" then
        pcall(RestoreFpsBoostFn)
        RestoreFpsBoostFn = nil
    end
    pcall(function()
        RunService:Set3dRenderingEnabled(true)
    end)
    for i = #Connections, 1, -1 do
        local c = Connections[i]
        if c and c.Disconnect then
            pcall(c.Disconnect, c)
        end
        Connections[i] = nil
    end
    local currentThread = coroutine.running()
    for i = #SpawnedThreads, 1, -1 do
        local th = SpawnedThreads[i]
        if th and th ~= currentThread and type(task.cancel) == "function" then
            pcall(task.cancel, th)
        end
        SpawnedThreads[i] = nil
    end
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(setfpscap) == "function" then
            pcall(setfpscap, 60)
        end
        if FloatingToggleGui and FloatingToggleGui.Parent then
            pcall(FloatingToggleGui.Destroy, FloatingToggleGui)
            FloatingToggleGui = nil
        end
        if BlackScreenGui and BlackScreenGui.Parent then
            pcall(BlackScreenGui.Destroy, BlackScreenGui)
            BlackScreenGui = nil
        end
        if EspContainer and EspContainer.Parent then
            pcall(EspContainer.Destroy, EspContainer)
            EspContainer = nil
        end
        if LoadedWindow and type(LoadedWindow.Unload) == "function" then
            pcall(LoadedWindow.Unload, LoadedWindow)
            LoadedWindow = nil
        end
    end)
end

-- ============================================================================
-- NON-BLOCKING DISCORD WEBHOOK NOTIFIER (EXECUTOR HTTP, RATE-LIMITED, DEDUPED)
-- ============================================================================

local function resolveHttpRequest()
    local fn = nil
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(request) == "function" then
            fn = request
        elseif type(http_request) == "function" then
            fn = http_request
        elseif type(syn) == "table" and type(syn.request) == "function" then
            fn = syn.request
        elseif type(fluxus) == "table" and type(fluxus.request) == "function" then
            fn = fluxus.request
        elseif type(http) == "table" and type(http.request) == "function" then
            fn = http.request
        end
    end)
    return fn
end

local HttpRequestFn = resolveHttpRequest()
local HTTP_FN_NAME = (function()
    local name = "none"
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if HttpRequestFn == nil then return end
        if type(request) == "function" and HttpRequestFn == request then
            name = "request"
        elseif type(http_request) == "function" and HttpRequestFn == http_request then
            name = "http_request"
        elseif type(syn) == "table" and HttpRequestFn == syn.request then
            name = "syn.request"
        elseif type(fluxus) == "table" and HttpRequestFn == fluxus.request then
            name = "fluxus.request"
        else
            name = "http.request"
        end
    end)
    return name
end)()
env.GrimwildsWebhookHttpFn = HTTP_FN_NAME

local WEBHOOK_MIN_GAP = 2.0
local webhookLastSentAt = -1e9
local webhookDedupe = {}

-- Overridden by runDungeon() with live dungeon stats; lobby falls back to player attributes
local WebhookStatsProvider = function()
    local c = LocalPlayer.Character
    return {
        Class = (c and c:GetAttribute("Class")) or LocalPlayer:GetAttribute("ChatClass") or "-",
        Level = LocalPlayer:GetAttribute("ChatLevel"),
        State = (game.PlaceId == LOBBY_PLACE_ID) and "Lobby" or "Dungeon",
        Gold = LocalPlayer:GetAttribute("RunGoldEarned"),
        HP = c and string.format("%d/%d", math.round(c:GetAttribute("Health") or 0), math.round(c:GetAttribute("MaxHealth") or 0)) or "-",
    }
end

local function isValidWebhookUrl(url)
    if type(url) ~= "string" then return false end
    url = url:gsub("^%s+", ""):gsub("%s+$", "")
    return url:sub(1, 33) == "https://discord.com/api/webhooks/"
        or url:sub(1, 36) == "https://discordapp.com/api/webhooks/"
        or url:sub(1, 40) == "https://canary.discord.com/api/webhooks/"
        or url:sub(1, 39) == "https://ptb.discord.com/api/webhooks/"
end

-- sendWebhook(title, description, colorHex, fields, opts)
-- opts.DedupeKey : skip if same key was already sent | opts.Force : bypass enabled/rate checks (Test button)
-- opts.OnResult  : callback(success:boolean, info:string) executed on completion
local function sendWebhook(title, description, colorHex, fields, opts)
    opts = opts or {}
    local url = tostring(Config.WebhookUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")

    local function finish(ok, info)
        if type(opts.OnResult) == "function" then
            task.spawn(function()
                pcall(opts.OnResult, ok, info)
            end)
        end
        return ok
    end

    if not opts.Force and not Config.WebhookEnabled then
        return finish(false, "Webhook disabled")
    end
    if not isValidWebhookUrl(url) then
        return finish(false, "Invalid Discord webhook URL")
    end
    if not HttpRequestFn then
        HttpRequestFn = resolveHttpRequest()
        if not HttpRequestFn then
            return finish(false, "No executor HTTP request function")
        end
    end
    if opts.DedupeKey then
        if webhookDedupe[opts.DedupeKey] then
            return finish(false, "Deduped")
        end
        webhookDedupe[opts.DedupeKey] = true
    end
    local now = os.clock()
    if not opts.Force and (now - webhookLastSentAt) < WEBHOOK_MIN_GAP then
        if opts.DedupeKey then webhookDedupe[opts.DedupeKey] = nil end
        return finish(false, "Rate limited")
    end
    webhookLastSentAt = now

    local okStats, stats = pcall(WebhookStatsProvider)
    stats = (okStats and type(stats) == "table") and stats or {}

    local colorInt = tonumber(tostring(colorHex or "8E7CC3"):gsub("#", ""), 16) or 0x8E7CC3
    local embedFields = {
        { name = "Player", value = tostring(LocalPlayer.Name), inline = true },
        { name = "Class", value = tostring(stats.Class or "-") .. (stats.Level and (" (Lv " .. tostring(stats.Level) .. ")") or ""), inline = true },
        { name = "State", value = tostring(stats.State or "-"), inline = true },
        { name = "Gold (Run)", value = tostring(stats.Gold or "-"), inline = true },
        { name = "HP", value = tostring(stats.HP or "-"), inline = true },
    }
    if stats.Zone then
        table.insert(embedFields, { name = "Zone", value = tostring(stats.Zone), inline = true })
    end
    for _, f in ipairs(type(fields) == "table" and fields or {}) do
        if type(f) == "table" and f.name and f.value ~= nil then
            table.insert(embedFields, { name = tostring(f.name):sub(1, 256), value = tostring(f.value):sub(1, 1024), inline = f.inline ~= false })
        end
    end

    local pingUserId = tostring(Config.WebhookPingUserId or ""):match("%d+")
    local payload = {
        username = "Grimwilds Auto",
        content = (opts.Ping and pingUserId and pingUserId ~= "") and ("<@" .. pingUserId .. ">") or nil,
        embeds = { {
            title = tostring(title or "Grimwilds"):sub(1, 256),
            description = tostring(description or ""):sub(1, 4000),
            color = colorInt,
            fields = embedFields,
            footer = { text = "Grimwilds Auto • " .. HTTP_FN_NAME },
            timestamp = DateTime.now():ToIsoDate(),
        } },
    }

    local okEnc, body = pcall(HttpService.JSONEncode, HttpService, payload)
    if not okEnc then
        return finish(false, "JSON encode failed")
    end

    task.spawn(function()
        local okReq, res = false, nil
        callWithIdentity(EXECUTOR_IDENTITY, function()
            okReq, res = pcall(HttpRequestFn, {
                Url = url,
                Method = "POST",
                Headers = { ["Content-Type"] = "application/json" },
                Body = body,
            })
        end)
        local code = (okReq and type(res) == "table") and tonumber(res.StatusCode) or nil
        local success = okReq and (code == nil or (code >= 200 and code < 300))
        env.GrimwildsWebhookLastResult = string.format("%s (HTTP %s)", success and "OK" or "FAIL", tostring(code or (okReq and "?" or res)))
        finish(success, env.GrimwildsWebhookLastResult)
    end)
    return true
end
env.GrimwildsSendWebhook = sendWebhook

local function resetWebhookDedupe(prefix)
    for k in pairs(webhookDedupe) do
        if prefix == nil or tostring(k):sub(1, #prefix) == prefix then
            webhookDedupe[k] = nil
        end
    end
end

-- ============================================================================
-- ANTI-AFK, TELEPORT FAILURE, AUTO-REINJECT & KICK/DISCONNECT REJOIN
-- ============================================================================
table.insert(Connections, LocalPlayer.Idled:Connect(function()
    callWithIdentity(EXECUTOR_IDENTITY, function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.zero)
    end)
end))

local queuedTeleportScriptUrl = nil
local function armQueueOnTeleportIfConfigured()
    local rawUrl = tostring(Config.AutoReinjectUrl or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if rawUrl == "" or not rawUrl:match("^https?://") or rawUrl == queuedTeleportScriptUrl then
        return false
    end
    local armed = false
    callWithIdentity(EXECUTOR_IDENTITY, function()
        local qFn = (type(queue_on_teleport) == "function" and queue_on_teleport)
            or (type(syn) == "table" and type(syn.queue_on_teleport) == "function" and syn.queue_on_teleport)
            or nil
        if qFn then
            local snippet = string.format("pcall(function() loadstring(game:HttpGet(%q))() end)", rawUrl)
            local okQ = pcall(qFn, snippet)
            if okQ then
                queuedTeleportScriptUrl = rawUrl
                armed = true
            end
        end
    end)
    return armed
end
armQueueOnTeleportIfConfigured()

table.insert(Connections, LocalPlayer.OnTeleport:Connect(function()
    armQueueOnTeleportIfConfigured()
end))

local lastTeleportWebhookAt = -1e9
table.insert(Connections, TeleportService.TeleportInitFailed:Connect(function(_player, teleportResult, errorMessage)
    if Config.AutoRecoverTeleport then
        LastTeleportFailedAt = os.clock()
        env.GrimwildsAutoLastTeleportError = tostring(teleportResult) .. ": " .. tostring(errorMessage)
    end
    if Config.WebhookNotifyErrors and (os.clock() - lastTeleportWebhookAt) >= 30 then
        lastTeleportWebhookAt = os.clock()
        sendWebhook("⚠️ Teleport Failed", "Teleport attempt failed; auto-recovery will retry.", "E06666", {
            { name = "Result", value = tostring(teleportResult) },
            { name = "Message", value = tostring(errorMessage), inline = false },
        }, { Ping = true })
    end
end))

local disconnectRejoinTriggered = false
local function handleKickOrDisconnect(errMsg)
    errMsg = tostring(errMsg or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if errMsg == "" or disconnectRejoinTriggered or not Running then
        return
    end
    disconnectRejoinTriggered = true
    if Config.WebhookNotifyErrors then
        sendWebhook("🚨 Disconnected / Kicked", "Client lost connection or was kicked.", "CC0000", {
            { name = "Error Message", value = errMsg:sub(1, 900), inline = false },
            { name = "Auto Rejoin", value = tostring(Config.AutoRejoinOnKick == true) },
        }, { Ping = true, DedupeKey = "Disconnect:" .. tostring(game.JobId) })
    end
    if Config.AutoRejoinOnKick then
        task.spawn(function()
            armQueueOnTeleportIfConfigured()
            task.wait(2.5)
            while Running and Config.AutoRejoinOnKick do
                pcall(function()
                    TeleportService:Teleport(LOBBY_PLACE_ID, LocalPlayer)
                end)
                task.wait(6.0)
            end
        end)
    end
end

pcall(function()
    table.insert(Connections, GuiService.ErrorMessageChanged:Connect(handleKickOrDisconnect))
end)

-- ============================================================================
-- 24/7 AFK PERFORMANCE (FPS BOOST / FPS CAP / BLACK SCREEN) & CAVE VISUALS
-- ============================================================================
local function applyFpsCapValue(fps)
    local targetFps = math.clamp(math.round(tonumber(fps) or 60), 15, 240)
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if type(setfpscap) == "function" then
            pcall(setfpscap, targetFps)
        end
    end)
end

local savedFpsLighting = nil
local disabledFpsEffects = setmetatable({}, { __mode = "k" })

local function setFpsBoostEnabled(enabled)
    if enabled then
        if not savedFpsLighting then
            savedFpsLighting = {
                GlobalShadows = Lighting.GlobalShadows,
                PostEffects = {},
            }
            for _, eff in ipairs(Lighting:GetChildren()) do
                if eff:IsA("PostEffect") then
                    savedFpsLighting.PostEffects[eff] = eff.Enabled
                end
            end
        end
        pcall(function()
            Lighting.GlobalShadows = false
            for eff in pairs(savedFpsLighting.PostEffects) do
                if eff and eff.Parent then
                    eff.Enabled = false
                end
            end
        end)
        pcall(function()
            for _, desc in ipairs(workspace:GetDescendants()) do
                if (desc:IsA("ParticleEmitter") or desc:IsA("Trail") or desc:IsA("Sparkles") or desc:IsA("Smoke") or desc:IsA("Fire"))
                    and desc.Enabled
                    and not (EspContainer and desc:IsDescendantOf(EspContainer))
                then
                    disabledFpsEffects[desc] = true
                    desc.Enabled = false
                end
            end
        end)
        applyFpsCapValue(Config.FpsCap)
    else
        if savedFpsLighting then
            pcall(function()
                Lighting.GlobalShadows = savedFpsLighting.GlobalShadows
                for eff, wasOn in pairs(savedFpsLighting.PostEffects) do
                    if eff and eff.Parent then
                        eff.Enabled = wasOn
                    end
                end
            end)
            savedFpsLighting = nil
        end
        for inst in pairs(disabledFpsEffects) do
            if inst and inst.Parent then
                pcall(function() inst.Enabled = true end)
            end
            disabledFpsEffects[inst] = nil
        end
    end
end
RestoreFpsBoostFn = function()
    setFpsBoostEnabled(false)
end

local savedFullbrightState = nil
local function applyFullbrightOnce()
    pcall(function()
        Lighting.Brightness = 2.5
        Lighting.ClockTime = 14
        Lighting.FogStart = 0
        Lighting.FogEnd = 100000
        Lighting.Ambient = Color3.fromRGB(178, 178, 178)
        Lighting.OutdoorAmbient = Color3.fromRGB(178, 178, 178)
        local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
        if atmo then
            atmo.Density = 0
            atmo.Haze = 0
            atmo.Glare = 0
        end
    end)
end

local function setFullbrightEnabled(enabled)
    if enabled then
        if not savedFullbrightState then
            local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
            savedFullbrightState = {
                Brightness = Lighting.Brightness,
                ClockTime = Lighting.ClockTime,
                FogStart = Lighting.FogStart,
                FogEnd = Lighting.FogEnd,
                Ambient = Lighting.Ambient,
                OutdoorAmbient = Lighting.OutdoorAmbient,
                Atmosphere = atmo,
                AtmoDensity = atmo and atmo.Density or nil,
                AtmoHaze = atmo and atmo.Haze or nil,
                AtmoGlare = atmo and atmo.Glare or nil,
            }
        end
        applyFullbrightOnce()
    elseif savedFullbrightState then
        pcall(function()
            Lighting.Brightness = savedFullbrightState.Brightness
            Lighting.ClockTime = savedFullbrightState.ClockTime
            Lighting.FogStart = savedFullbrightState.FogStart
            Lighting.FogEnd = savedFullbrightState.FogEnd
            Lighting.Ambient = savedFullbrightState.Ambient
            Lighting.OutdoorAmbient = savedFullbrightState.OutdoorAmbient
            local atmo = savedFullbrightState.Atmosphere or Lighting:FindFirstChildOfClass("Atmosphere")
            if atmo and savedFullbrightState.AtmoDensity ~= nil then
                atmo.Density = savedFullbrightState.AtmoDensity
                atmo.Haze = savedFullbrightState.AtmoHaze or 0
                atmo.Glare = savedFullbrightState.AtmoGlare or 0
            end
        end)
        savedFullbrightState = nil
    end
end
RestoreFullbrightFn = function()
    setFullbrightEnabled(false)
end

local blackScreenStatsLabel = nil
local onBlackScreenSyncToggle = nil

local function setBlackScreenEnabled(enabled)
    local active = (enabled == true) and Running
    callWithIdentity(EXECUTOR_IDENTITY, function()
        if active then
            if not (BlackScreenGui and BlackScreenGui.Parent) then
                local uiParent = getSafeUiParent()
                if uiParent then
                    local sg = Instance.new("ScreenGui")
                    sg.Name = "GrimwildsBlackScreen"
                    sg.IgnoreGuiInset = true
                    sg.DisplayOrder = 999980
                    sg.ResetOnSpawn = false

                    local bg = Instance.new("Frame")
                    bg.Name = "Backdrop"
                    bg.Size = UDim2.fromScale(1, 1)
                    bg.BackgroundColor3 = Color3.fromRGB(10, 10, 14)
                    bg.BorderSizePixel = 0
                    bg.Parent = sg

                    local title = Instance.new("TextLabel")
                    title.Size = UDim2.new(1, -40, 0, 38)
                    title.Position = UDim2.new(0, 20, 0.30, 0)
                    title.BackgroundTransparency = 1
                    title.Font = Enum.Font.GothamBold
                    title.TextSize = 24
                    title.TextColor3 = Color3.fromRGB(224, 192, 118)
                    title.Text = "GRIMWILDS 24/7 AFK MODE (3D RENDERING OFF)"
                    title.Parent = bg

                    local statsLbl = Instance.new("TextLabel")
                    statsLbl.Name = "LiveStats"
                    statsLbl.Size = UDim2.new(1, -40, 0, 130)
                    statsLbl.Position = UDim2.new(0, 20, 0.37, 0)
                    statsLbl.BackgroundTransparency = 1
                    statsLbl.Font = Enum.Font.GothamMedium
                    statsLbl.TextSize = 16
                    statsLbl.LineHeight = 1.35
                    statsLbl.TextColor3 = Color3.fromRGB(215, 215, 225)
                    statsLbl.Text = "Initializing AFK telemetry..."
                    statsLbl.Parent = bg
                    blackScreenStatsLabel = statsLbl

                    local wakeBtn = Instance.new("TextButton")
                    wakeBtn.Name = "DisableBlackScreenBtn"
                    wakeBtn.Size = UDim2.fromOffset(250, 44)
                    wakeBtn.AnchorPoint = Vector2.new(0.5, 0)
                    wakeBtn.Position = UDim2.new(0.5, 0, 0.62, 0)
                    wakeBtn.BackgroundColor3 = Color3.fromRGB(36, 36, 48)
                    wakeBtn.Font = Enum.Font.GothamBold
                    wakeBtn.TextSize = 14
                    wakeBtn.TextColor3 = Color3.fromRGB(240, 220, 165)
                    wakeBtn.Text = "Tap to Resume 3D Screen"
                    wakeBtn.Parent = bg

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(0, 10)
                    corner.Parent = wakeBtn

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = Color3.fromRGB(214, 180, 108)
                    stroke.Thickness = 1.5
                    stroke.Parent = wakeBtn

                    wakeBtn.Activated:Connect(function()
                        Config.BlackScreenAfk = false
                        setBlackScreenEnabled(false)
                        if type(onBlackScreenSyncToggle) == "function" then
                            pcall(onBlackScreenSyncToggle, false)
                        end
                    end)

                    sg.Parent = uiParent
                    BlackScreenGui = sg
                end
            end
            if BlackScreenGui then
                BlackScreenGui.Enabled = true
            end
            pcall(function()
                RunService:Set3dRenderingEnabled(false)
            end)
        else
            pcall(function()
                RunService:Set3dRenderingEnabled(true)
            end)
            if BlackScreenGui then
                BlackScreenGui.Enabled = false
            end
        end
    end)
end

-- Lightweight Cave ESP Tracker (Updated on background timer when Config.DungeonEsp == true)
local activeEspRecords = {}

local function clearAllDungeonEsp()
    callWithIdentity(EXECUTOR_IDENTITY, function()
        for target, rec in pairs(activeEspRecords) do
            if rec.Highlight and rec.Highlight.Parent then pcall(rec.Highlight.Destroy, rec.Highlight) end
            if rec.Billboard and rec.Billboard.Parent then pcall(rec.Billboard.Destroy, rec.Billboard) end
            activeEspRecords[target] = nil
        end
        if EspContainer and EspContainer.Parent then
            pcall(EspContainer.ClearAllChildren, EspContainer)
        end
    end)
end

local DungeonEspProvider = nil -- Bound by runDungeon() with live InteractableHandler trap detection

-- ============================================================================
-- CLASS PROFILES & STAT WEIGHTS
-- ============================================================================
local CLASS_PROFILES = {
    Warrior      = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Berserker    = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Brawler      = { Primary = "Strength",     Secondary = "Constitution", Archetype = "Physical" },
    Devourer     = { Primary = "Strength",     Secondary = "Faith",        Archetype = "Physical" },
    Rogue        = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Mistwalker   = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Ranger       = { Primary = "Dexterity",    Secondary = "Constitution", Archetype = "Physical" },
    Wizard       = { Primary = "Intelligence", Secondary = "Constitution", Archetype = "Magic" },
    Stormslinger = { Primary = "Dexterity",    Secondary = "Intelligence", Archetype = "Magic" },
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
    local sessionLabel = nil
    local priorityQueueLabel = nil
    local ownedSkillDropdown = nil
    local blackScreenToggleObj = nil
    local uiScaleSliderObj = nil
    local applyResponsiveUiScale = nil
    local lastStatusStr = ""
    local lastVitalsStr = ""
    local lastSessionStr = ""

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

    -- Fixes MacLib's upstream SliderBar & InputBox UIScale bug:
    -- Upstream MacLib computes `(totalWidth - (padding + valW + nameW + 20)) / baseUIScale.Scale`
    -- where `padding + 20` is NOT scaled by `baseUIScale.Scale` (shrinking slider bars to <= 0px when Scale < 1
    -- or when built inside inactive hidden tabs) and omits `baseUIScale:GetPropertyChangedSignal("Scale")`.
    local function patchMacLibSource(rawSrc)
        if type(rawSrc) ~= "string" or rawSrc == "" then
            return rawSrc
        end
        local src = rawSrc:gsub("\r\n", "\n")

        local oldSliderBlock = table.concat({
            "\t\t\t\t\tlocal function updateSliderBarSize()",
            "\t\t\t\t\t\tlocal padding = sliderElementsUIListLayout.Padding.Offset",
            "\t\t\t\t\t\tlocal sliderValueWidth = sliderValue.AbsoluteSize.X",
            "\t\t\t\t\t\tlocal sliderNameWidth = sliderName.AbsoluteSize.X",
            "\t\t\t\t\t\tlocal totalWidth = sliderElements.AbsoluteSize.X",
            "",
            "\t\t\t\t\t\tlocal newBarWidth = (totalWidth - (padding + sliderValueWidth + sliderNameWidth + 20)) / baseUIScale.Scale",
            "\t\t\t\t\t\tsliderBar.Size = UDim2.new(sliderBar.Size.X.Scale, newBarWidth, sliderBar.Size.Y.Scale, sliderBar.Size.Y.Offset)",
            "\t\t\t\t\tend",
            "",
            "\t\t\t\t\tupdateSliderBarSize()",
            "",
            "\t\t\t\t\tsliderName:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(updateSliderBarSize)",
            "\t\t\t\t\tsection:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(updateSliderBarSize)",
        }, "\n")

        local newSliderBlock = table.concat({
            "\t\t\t\t\tsliderElementsUIListLayout.Padding = UDim.new(0, 12)",
            "\t\t\t\t\tsliderBar.Active = true",
            "\t\t\t\t\tsliderBar.InputBegan:Connect(function(input)",
            "\t\t\t\t\t\tif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then",
            "\t\t\t\t\t\t\tdragging = true",
            "\t\t\t\t\t\t\tSetValue(input)",
            "\t\t\t\t\t\tend",
            "\t\t\t\t\tend)",
            "\t\t\t\t\tsliderBar.InputEnded:Connect(function(input)",
            "\t\t\t\t\t\tif input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then",
            "\t\t\t\t\t\t\tdragging = false",
            "\t\t\t\t\t\t\tif SliderFunctions.Settings.onInputComplete then",
            "\t\t\t\t\t\t\t\tSliderFunctions.Settings.onInputComplete(finalValue)",
            "\t\t\t\t\t\t\tend",
            "\t\t\t\t\t\tend",
            "\t\t\t\t\tend)",
            "\t\t\t\t\tlocal function updateSliderBarSize()",
            "\t\t\t\t\t\tlocal sc = math.max(baseUIScale.Scale, 0.05)",
            "\t\t\t\t\t\tlocal padding = sliderElementsUIListLayout.Padding.Offset",
            "\t\t\t\t\t\tlocal totalUnscaled = sliderElements.AbsoluteSize.X / sc",
            "\t\t\t\t\t\tif totalUnscaled < 100 then totalUnscaled = 272 end",
            "\t\t\t\t\t\tlocal valUnscaled = (sliderValue.AbsoluteSize.X > 0) and (sliderValue.AbsoluteSize.X / sc) or 41",
            "\t\t\t\t\t\tlocal nameUnscaled = (sliderName.TextBounds.X > 0) and sliderName.TextBounds.X or (sliderName.AbsoluteSize.X / sc)",
            "\t\t\t\t\t\tlocal newBarWidth = math.clamp(totalUnscaled - valUnscaled - nameUnscaled - padding - 16, 68, 175)",
            "\t\t\t\t\t\tsliderBar.Size = UDim2.new(0, newBarWidth, 0, 3)",
            "\t\t\t\t\tend",
            "",
            "\t\t\t\t\tupdateSliderBarSize()",
            "",
            "\t\t\t\t\tsliderName:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(updateSliderBarSize)",
            "\t\t\t\t\tsliderName:GetPropertyChangedSignal(\"TextBounds\"):Connect(updateSliderBarSize)",
            "\t\t\t\t\tsection:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(updateSliderBarSize)",
            "\t\t\t\t\tbaseUIScale:GetPropertyChangedSignal(\"Scale\"):Connect(updateSliderBarSize)",
        }, "\n")

        local oldInputBlock = table.concat({
            "\t\t\t\t\tlocal function checkSize()",
            "\t\t\t\t\t\tlocal nameWidth = InputName.AbsoluteSize.X",
            "\t\t\t\t\t\tlocal totalWidth = Input.AbsoluteSize.X",
            "",
            "\t\t\t\t\t\tlocal maxWidth = (totalWidth - nameWidth - 20) / baseUIScale.Scale",
            "\t\t\t\t\t\tConstraint.MaxSize = Vector2.new(maxWidth, 9e9)",
            "\t\t\t\t\tend",
            "",
            "\t\t\t\t\tcheckSize()",
            "\t\t\t\t\tInputName:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(checkSize)",
        }, "\n")

        local newInputBlock = table.concat({
            "\t\t\t\t\tlocal function checkSize()",
            "\t\t\t\t\t\tlocal sc = math.max(baseUIScale.Scale, 0.05)",
            "\t\t\t\t\t\tlocal totalUnscaled = Input.AbsoluteSize.X / sc",
            "\t\t\t\t\t\tif totalUnscaled < 100 then totalUnscaled = 272 end",
            "\t\t\t\t\t\tlocal nameUnscaled = (InputName.TextBounds.X > 0) and InputName.TextBounds.X or (InputName.AbsoluteSize.X / sc)",
            "\t\t\t\t\t\tlocal maxWidth = math.max(95, totalUnscaled - nameUnscaled - 16)",
            "\t\t\t\t\t\tConstraint.MinSize = Vector2.new(math.min(115, maxWidth), 21)",
            "\t\t\t\t\t\tConstraint.MaxSize = Vector2.new(maxWidth, 9e9)",
            "\t\t\t\t\tend",
            "",
            "\t\t\t\t\tcheckSize()",
            "\t\t\t\t\tInputName:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(checkSize)",
            "\t\t\t\t\tInputName:GetPropertyChangedSignal(\"TextBounds\"):Connect(checkSize)",
            "\t\t\t\t\tsection:GetPropertyChangedSignal(\"AbsoluteSize\"):Connect(checkSize)",
            "\t\t\t\t\tbaseUIScale:GetPropertyChangedSignal(\"Scale\"):Connect(checkSize)",
        }, "\n")

        local sIdx = src:find(oldSliderBlock, 1, true)
        if sIdx then
            src = src:sub(1, sIdx - 1) .. newSliderBlock .. src:sub(sIdx + #oldSliderBlock)
        end
        local iIdx = src:find(oldInputBlock, 1, true)
        if iIdx then
            src = src:sub(1, iIdx - 1) .. newInputBlock .. src:sub(iIdx + #oldInputBlock)
        end
        return src
    end

    local okUI, uiErr = callWithIdentity(EXECUTOR_IDENTITY, function()
        local rawMacSrc = game:HttpGet("https://github.com/biggaboy212/Maclib/releases/latest/download/maclib.txt")
        local MacLib = loadstring(patchMacLibSource(rawMacSrc))()

        pcall(function()
            MacLib:SetFolder("GrimwildsAuto")
        end)

        local BASE_W, BASE_H = 868, 650
        local Window = MacLib:Window({
            Title = "Grimwilds Auto",
            Subtitle = "Build - AFK Hub | Grimwilds",
            Size = UDim2.fromOffset(BASE_W, BASE_H),
            DragStyle = 1,
            DisabledWindowControls = {},
            ShowUserInfo = true,
            Keybind = Enum.KeyCode.RightControl,
            AcrylicBlur = false,
        })
        LoadedWindow = Window

        -- Global Settings Menu (Top-left Globe icon, matching MacLib showcase)
        pcall(function()
            Window:GlobalSetting({
                Name = "UI Blur",
                Default = false,
                Callback = function(bool)
                    Window:SetAcrylicBlurState(bool)
                end,
            })
            Window:GlobalSetting({
                Name = "Notifications",
                Default = Window:GetNotificationsState(),
                Callback = function(bool)
                    Window:SetNotificationsState(bool)
                end,
            })
            Window:GlobalSetting({
                Name = "Show User Info",
                Default = Window:GetUserInfoState(),
                Callback = function(bool)
                    Window:SetUserInfoState(bool)
                end,
            })
        end)

        -- Responsive UIScale + User UI Size Multiplier (Never blocks Mobile/Small screens!)
        applyResponsiveUiScale = function()
            callWithIdentity(EXECUTOR_IDENTITY, function()
                local cam = workspace.CurrentCamera
                if not cam then return end
                local vp = cam.ViewportSize
                if vp.X <= 0 or vp.Y <= 0 then return end

                local isCompact = UserInputService.TouchEnabled or vp.X < 1050 or vp.Y < 680
                local autoScale
                if isCompact then
                    -- Compact footprint on Mobile/Tablets (~58% W, ~65% H max so game remains visible around UI)
                    autoScale = math.clamp(math.min((vp.X * 0.58) / BASE_W, (vp.Y * 0.65) / BASE_H), 0.34, 0.78)
                else
                    -- Clean desktop footprint (~46% W, ~58% H max)
                    autoScale = math.clamp(math.min((vp.X * 0.46) / BASE_W, (vp.Y * 0.58) / BASE_H), 0.55, 1.00)
                end

                local userMult = math.clamp((tonumber(Config.UiScale) or 100) / 100, 0.50, 1.40)
                local finalScale = math.clamp(autoScale * userMult, 0.25, 1.25)

                if type(Window.SetScale) == "function" then
                    pcall(Window.SetScale, Window, finalScale)
                elseif MainWindowFrame and MainWindowFrame.Parent then
                    local uiScale = MainWindowFrame:FindFirstChild("BaseUIScale") or MainWindowFrame:FindFirstChildOfClass("UIScale")
                    if not uiScale then
                        uiScale = Instance.new("UIScale")
                        uiScale.Name = "BaseUIScale"
                        uiScale.Parent = MainWindowFrame
                    end
                    uiScale.Scale = finalScale
                end
            end)
        end

        task.defer(function()
            callWithIdentity(EXECUTOR_IDENTITY, function()
                local mainFrame = nil
                if type(Window) == "table" then
                    for _, key in ipairs({ "Base", "Main", "Frame", "Window", "Root" }) do
                        local v = rawget(Window, key)
                        if typeof(v) == "Instance" and v:IsA("GuiObject") then
                            mainFrame = v
                            break
                        end
                    end
                end

                if not mainFrame then
                    local roots = {}
                    if type(gethui) == "function" then
                        local okH, hui = pcall(gethui)
                        if okH and hui then table.insert(roots, hui) end
                    end
                    local okCG, cg = pcall(game.GetService, game, "CoreGui")
                    if okCG and cg then table.insert(roots, cg) end

                    for _, root in ipairs(roots) do
                        for _, sg in ipairs(root:GetChildren()) do
                            if sg:IsA("ScreenGui") and sg:FindFirstChild("Base") and sg:FindFirstChild("Notifications") then
                                mainFrame = sg.Base
                                break
                            end
                        end
                        if not mainFrame then
                            for _, desc in ipairs(root:GetDescendants()) do
                                if desc:IsA("TextLabel") and desc.Text:find("Grimwilds Auto", 1, true) then
                                    local sg = desc:FindFirstAncestorOfClass("ScreenGui")
                                    mainFrame = sg and sg:FindFirstChild("Base") or nil
                                    if mainFrame then break end
                                end
                            end
                        end
                        if mainFrame then break end
                    end
                end

                MainWindowFrame = mainFrame

                local camViewportConn = nil
                local function bindCurrentCamera()
                    if camViewportConn and camViewportConn.Disconnect then
                        pcall(camViewportConn.Disconnect, camViewportConn)
                        camViewportConn = nil
                    end
                    local cam = workspace.CurrentCamera
                    if cam then
                        camViewportConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyResponsiveUiScale)
                        table.insert(Connections, camViewportConn)
                    end
                    applyResponsiveUiScale()
                end

                bindCurrentCamera()
                table.insert(Connections, workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCurrentCamera))

                -- Draggable Mobile & PC Floating Toggle Button ("GW")
                local uiParent = getSafeUiParent()
                if uiParent then
                    local floatSg = Instance.new("ScreenGui")
                    floatSg.Name = "GrimwildsMobileToggle"
                    floatSg.IgnoreGuiInset = true
                    floatSg.DisplayOrder = 999999
                    floatSg.ResetOnSpawn = false

                    local btn = Instance.new("TextButton")
                    btn.Name = "ToggleBtn"
                    btn.Size = UDim2.fromOffset(44, 44)
                    btn.Position = UDim2.new(0, 16, 0.5, -22)
                    btn.BackgroundColor3 = Color3.fromRGB(18, 18, 22)
                    btn.BackgroundTransparency = 0.08
                    btn.Font = Enum.Font.GothamBold
                    btn.TextSize = 14
                    btn.TextColor3 = Color3.fromRGB(235, 205, 130)
                    btn.Text = "GW"
                    btn.AutoButtonColor = true
                    btn.Parent = floatSg

                    local corner = Instance.new("UICorner")
                    corner.CornerRadius = UDim.new(1, 0)
                    corner.Parent = btn

                    local stroke = Instance.new("UIStroke")
                    stroke.Color = Color3.fromRGB(214, 180, 108)
                    stroke.Thickness = 1.5
                    stroke.Parent = btn

                    local dragging = false
                    local dragInput = nil
                    local dragStart = nil
                    local startPos = nil
                    local movedFar = false

                    btn.InputBegan:Connect(function(input)
                        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                            dragging = true
                            movedFar = false
                            dragStart = input.Position
                            startPos = btn.Position
                            input.Changed:Connect(function()
                                if input.UserInputState == Enum.UserInputState.End then
                                    dragging = false
                                end
                            end)
                        end
                    end)

                    btn.InputChanged:Connect(function(input)
                        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                            dragInput = input
                        end
                    end)

                    table.insert(Connections, UserInputService.InputChanged:Connect(function(input)
                        if input == dragInput and dragging and dragStart and startPos then
                            local delta = input.Position - dragStart
                            if delta.Magnitude > 6 then
                                movedFar = true
                            end
                            btn.Position = UDim2.new(
                                startPos.X.Scale,
                                startPos.X.Offset + delta.X,
                                startPos.Y.Scale,
                                startPos.Y.Offset + delta.Y
                            )
                        end
                    end))

                    btn.Activated:Connect(function()
                        if movedFar then
                            movedFar = false
                            return
                        end
                        if MainWindowFrame and MainWindowFrame.Parent then
                            MainWindowFrame.Visible = not MainWindowFrame.Visible
                        elseif type(Window.SetState) == "function" then
                            local okG, cur = pcall(Window.GetState, Window)
                            pcall(Window.SetState, Window, not (okG and cur))
                        end
                    end)

                    floatSg.Parent = uiParent
                    FloatingToggleGui = floatSg
                end
            end)
        end)

        -- Grouped Sidebar Tabs with Distinct Built-in Icons & Clean Dividers
        local CoreTabGroup = Window:TabGroup()
        local BuildTabGroup = Window:TabGroup()
        local SystemTabGroup = Window:TabGroup()

        local MainTab = CoreTabGroup:Tab({
            Name = "Main",
            Image = "rbxassetid://18821914323",
        })
        local CombatTab = CoreTabGroup:Tab({
            Name = "Combat",
            Image = "rbxassetid://73265255323268",
        })
        local PriorityTab = BuildTabGroup:Tab({
            Name = "Skill Priority",
            Image = "rbxassetid://121484455191370",
        })
        local AdventureTab = BuildTabGroup:Tab({
            Name = "Adventure",
            Image = "rbxassetid://108952102602834",
        })
        local SettingsTab = SystemTabGroup:Tab({
            Name = "Settings",
            Image = "rbxassetid://10734950309",
        })

        -- ====================================================================
        -- TAB 1: MAIN (Clean Multi-Card Layout)
        -- ====================================================================
        local MainMasterSec = MainTab:Section({ Side = "Left" })
        local MainStatsSec = MainTab:Section({ Side = "Left" })
        local MainPresetSec = MainTab:Section({ Side = "Right" })
        local MainSessionSec = MainTab:Section({ Side = "Right" })

        MainMasterSec:Toggle({
            Name = "Master Switch",
            Default = Config.Enabled,
            Callback = function(state)
                Config.Enabled = state
            end,
        }, "Enabled")

        statusLabel = safeCreateLabel(MainStatsSec, "Status: Initializing...")
        vitalsLabel = safeCreateLabel(MainStatsSec, "State: - | Class: - | HP: - | MP: -")
        sessionLabel = safeCreateLabel(MainStatsSec, "Session: 0 runs | +0g | 00:00:00")

        local FARM_PRESETS = { "Balanced", "Boss Rush", "Gather / Gold", "Safe Survival", "Class Upgrade Rush" }
        local defaultPresetIdx = table.find(FARM_PRESETS, Config.FarmPreset) or 1
        MainPresetSec:Dropdown({
            Name = "Farm Preset",
            Multi = false,
            Required = true,
            Options = FARM_PRESETS,
            Default = defaultPresetIdx,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, "Balanced")
                if table.find(FARM_PRESETS, picked) then
                    Config.FarmPreset = picked
                end
            end,
        }, "FarmPreset")

        MainPresetSec:Dropdown({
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

        MainPresetSec:Toggle({
            Name = "Continue Saved Run",
            Default = Config.TryContinueSavedRun,
            Callback = function(state)
                Config.TryContinueSavedRun = state
            end,
        }, "TryContinueSavedRun")

        MainSessionSec:Toggle({
            Name = "Auto Start Lobby",
            Default = Config.AutoStartLobby,
            Callback = function(state)
                Config.AutoStartLobby = state
            end,
        }, "AutoStartLobby")

        MainSessionSec:Toggle({
            Name = "Auto Play Again",
            Default = Config.AutoPlayAgain,
            Callback = function(state)
                Config.AutoPlayAgain = state
            end,
        }, "AutoPlayAgain")

        MainSessionSec:Toggle({
            Name = "Recover Teleport",
            Default = Config.AutoRecoverTeleport,
            Callback = function(state)
                Config.AutoRecoverTeleport = state
            end,
        }, "AutoRecoverTeleport")

        MainSessionSec:Toggle({
            Name = "Rejoin on Kick",
            Default = Config.AutoRejoinOnKick,
            Callback = function(state)
                Config.AutoRejoinOnKick = state
            end,
        }, "AutoRejoinOnKick")

        -- ====================================================================
        -- TAB 2: COMBAT (4 Bite-Sized Cards, Percent Slider, Zero Truncation)
        -- ====================================================================
        local CombatCoreSec = CombatTab:Section({ Side = "Left" })
        local CombatQteSec = CombatTab:Section({ Side = "Left" })
        local CombatTechSec = CombatTab:Section({ Side = "Right" })
        local CombatDefSec = CombatTab:Section({ Side = "Right" })

        CombatCoreSec:Toggle({
            Name = "Auto Attack",
            Default = Config.AutoAttack,
            Callback = function(state)
                Config.AutoAttack = state
            end,
        }, "AutoAttack")

        CombatCoreSec:Dropdown({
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

        CombatCoreSec:Toggle({
            Name = "Prioritize Lethal",
            Default = Config.PrioritizeLethal,
            Callback = function(state)
                Config.PrioritizeLethal = state
            end,
        }, "PrioritizeLethal")

        CombatCoreSec:Slider({
            Name = "Heal Threshold",
            Default = math.clamp(math.round(Config.CombatHealThreshold * 100), 10, 90),
            Minimum = 0,
            Maximum = 100,
            DisplayMethod = "Percent",
            Precision = 0,
            Callback = function(val)
                Config.CombatHealThreshold = math.clamp((tonumber(val) or 45) / 100, 0.10, 0.90)
            end,
        }, "CombatHealThreshold")

        CombatQteSec:Toggle({
            Name = "Auto Summon Boss",
            Default = Config.AutoSummonBoss,
            Callback = function(state)
                Config.AutoSummonBoss = state
            end,
        }, "AutoSummonBoss")

        CombatQteSec:Toggle({
            Name = "Auto Minigames",
            Default = Config.AutoMinigame,
            Callback = function(state)
                Config.AutoMinigame = state
            end,
        }, "AutoMinigame")

        CombatQteSec:Toggle({
            Name = "Auto Boss Dodge",
            Default = Config.AutoBossDodge,
            Callback = function(state)
                Config.AutoBossDodge = state
            end,
        }, "AutoBossDodge")

        CombatQteSec:Toggle({
            Name = "Auto Struggle QTE",
            Default = Config.AutoStruggleQTE,
            Callback = function(state)
                Config.AutoStruggleQTE = state
            end,
        }, "AutoStruggleQTE")

        CombatTechSec:Toggle({
            Name = "Wizard Overcharge",
            Default = Config.UseOvercharge,
            Callback = function(state)
                Config.UseOvercharge = state
            end,
        }, "UseOvercharge")

        CombatTechSec:Toggle({
            Name = "Use Gear Skills",
            Default = Config.UseGearSkills,
            Callback = function(state)
                Config.UseGearSkills = state
            end,
        }, "UseGearSkills")

        CombatTechSec:Toggle({
            Name = "Special Skills",
            Default = Config.UseSpecialSkills,
            Callback = function(state)
                Config.UseSpecialSkills = state
            end,
        }, "UseSpecialSkills")

        CombatTechSec:Toggle({
            Name = "Auto Use Potions",
            Default = Config.AutoUsePotions,
            Callback = function(state)
                Config.AutoUsePotions = state
            end,
        }, "AutoUsePotions")

        CombatDefSec:Toggle({
            Name = "Auto Guard",
            Default = Config.AutoGuard,
            Callback = function(state)
                Config.AutoGuard = state
            end,
        }, "AutoGuard")

        CombatDefSec:Toggle({
            Name = "Queue Out of Turn",
            Default = Config.QueueOutOfTurn,
            Callback = function(state)
                Config.QueueOutOfTurn = state
            end,
        }, "QueueOutOfTurn")

        CombatDefSec:Toggle({
            Name = "Humanized Delay",
            Default = Config.HumanizedDelay,
            Callback = function(state)
                Config.HumanizedDelay = state
            end,
        }, "HumanizedDelay")

        -- ====================================================================
        -- TAB 3: SKILL PRIORITY (Dynamic Owned Skill List)
        -- ====================================================================
        local PrioModeSec = PriorityTab:Section({ Side = "Left" })
        local PrioPickSec = PriorityTab:Section({ Side = "Left" })
        local PrioRight = PriorityTab:Section({ Side = "Right" })

        PrioModeSec:Toggle({
            Name = "Custom Priority",
            Default = Config.UseSkillPriority,
            Callback = function(state)
                Config.UseSkillPriority = state
            end,
        }, "UseSkillPriority")

        PrioModeSec:Toggle({
            Name = "Heal First",
            Default = Config.HealBeforePriority,
            Callback = function(state)
                Config.HealBeforePriority = state
            end,
        }, "HealBeforePriority")

        ownedSkillDropdown = PrioPickSec:Dropdown({
            Name = "Owned Skills",
            Multi = false,
            Required = false,
            Options = { "Scan in Dungeon..." },
            Default = 1,
            Callback = function(val)
                SkillBridge.SelectedDropdownOption = normalizeDropdownValue(val, nil)
            end,
        })

        PrioPickSec:Button({
            Name = "Add to Queue",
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
                saveCustomListsJson()
                refreshQueueDisplay()
            end,
        })

        PrioPickSec:Button({
            Name = "Scan Skills",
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
            Name = "Move Selected Up",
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
                saveCustomListsJson()
                refreshQueueDisplay()
            end,
        })

        PrioRight:Button({
            Name = "Remove Last",
            Callback = function()
                if #Config.SkillPriority > 0 then
                    table.remove(Config.SkillPriority)
                    SkillBridge.MoveCursor = (#Config.SkillPriority > 0) and #Config.SkillPriority or nil
                    saveCustomListsJson()
                    refreshQueueDisplay()
                end
            end,
        })

        PrioRight:Button({
            Name = "Clear Queue",
            Callback = function()
                table.clear(Config.SkillPriority)
                SkillBridge.MoveCursor = nil
                saveCustomListsJson()
                refreshQueueDisplay()
            end,
        })

        -- ====================================================================
        -- TAB 4: ADVENTURE (6 Focused Cards: Move, Visuals, Camp, Vote, Order, Draft)
        -- ====================================================================
        local AdvMoveSec = AdventureTab:Section({ Side = "Left" })
        local AdvVisSec = AdventureTab:Section({ Side = "Left" })
        local AdvCampSec = AdventureTab:Section({ Side = "Left" })
        local AdvVoteSec = AdventureTab:Section({ Side = "Right" })
        local AdvOrderSec = AdventureTab:Section({ Side = "Right" })
        local AdvDraftSec = AdventureTab:Section({ Side = "Right" })

        AdvMoveSec:Toggle({
            Name = "Remote Prompts",
            Default = Config.InstantRemotePrompts,
            Callback = function(state)
                Config.InstantRemotePrompts = state
            end,
        }, "InstantRemotePrompts")

        AdvMoveSec:Toggle({
            Name = "Click-to-Move",
            Default = Config.ClickToMoveFallback,
            Callback = function(state)
                Config.ClickToMoveFallback = state
            end,
        }, "ClickToMoveFallback")

        AdvMoveSec:Toggle({
            Name = "Auto Sprint",
            Default = Config.AutoSprint,
            Callback = function(state)
                Config.AutoSprint = state
                if not state and type(ActiveSprintCleanup) == "function" then
                    pcall(ActiveSprintCleanup)
                end
            end,
        }, "AutoSprint")

        AdvMoveSec:Toggle({
            Name = "Auto Gather",
            Default = Config.AutoGather,
            Callback = function(state)
                Config.AutoGather = state
            end,
        }, "AutoGather")

        AdvMoveSec:Slider({
            Name = "Flee Gather Stage",
            Default = math.clamp(math.round(Config.FleeGatherAtStage), 1, 3),
            Minimum = 1,
            Maximum = 3,
            DisplayMethod = "Round",
            Precision = 0,
            Callback = function(val)
                Config.FleeGatherAtStage = math.clamp(math.round(tonumber(val) or 3), 1, 3)
            end,
        }, "FleeGatherAtStage")

        AdvVisSec:Toggle({
            Name = "Fullbright",
            Default = Config.Fullbright,
            Callback = function(state)
                Config.Fullbright = state
                setFullbrightEnabled(state)
            end,
        }, "Fullbright")

        AdvVisSec:Toggle({
            Name = "Cave ESP",
            Default = Config.DungeonEsp,
            Callback = function(state)
                Config.DungeonEsp = state
                if not state then
                    clearAllDungeonEsp()
                end
            end,
        }, "DungeonEsp")

        AdvCampSec:Toggle({
            Name = "Auto Craft Gear",
            Default = Config.AutoCraftGear,
            Callback = function(state)
                Config.AutoCraftGear = state
            end,
        }, "AutoCraftGear")

        AdvCampSec:Toggle({
            Name = "Craft Consumables",
            Default = Config.AutoCraftConsumables,
            Callback = function(state)
                Config.AutoCraftConsumables = state
            end,
        }, "AutoCraftConsumables")

        AdvCampSec:Toggle({
            Name = "Auto Equip Gear",
            Default = Config.AutoEquipGear,
            Callback = function(state)
                Config.AutoEquipGear = state
            end,
        }, "AutoEquipGear")

        AdvCampSec:Toggle({
            Name = "Auto Awaken",
            Default = Config.AutoAwakenGear,
            Callback = function(state)
                Config.AutoAwakenGear = state
            end,
        }, "AutoAwakenGear")

        AdvCampSec:Toggle({
            Name = "Auto Eat Meals",
            Default = Config.AutoEatMeals,
            Callback = function(state)
                Config.AutoEatMeals = state
            end,
        }, "AutoEatMeals")

        AdvCampSec:Toggle({
            Name = "Auto Spend Stats",
            Default = Config.AutoSpendStats,
            Callback = function(state)
                Config.AutoSpendStats = state
            end,
        }, "AutoSpendStats")

        AdvCampSec:Toggle({
            Name = "Auto Camp Ready",
            Default = Config.AutoCampReady,
            Callback = function(state)
                Config.AutoCampReady = state
            end,
        }, "AutoCampReady")

        AdvCampSec:Slider({
            Name = "Camp Heal HP",
            Default = math.clamp(math.round(Config.CampHealThreshold * 100), 20, 95),
            Minimum = 0,
            Maximum = 100,
            DisplayMethod = "Percent",
            Precision = 0,
            Callback = function(val)
                Config.CampHealThreshold = math.clamp((tonumber(val) or 70) / 100, 0.20, 0.95)
            end,
        }, "CampHealThreshold")

        AdvVoteSec:Toggle({
            Name = "Auto Vote Paths",
            Default = Config.AutoVotePaths,
            Callback = function(state)
                Config.AutoVotePaths = state
            end,
        }, "AutoVotePaths")

        AdvVoteSec:Toggle({
            Name = "Auto Vote Events",
            Default = Config.AutoVoteEvents,
            Callback = function(state)
                Config.AutoVoteEvents = state
            end,
        }, "AutoVoteEvents")

        AdvVoteSec:Toggle({
            Name = "Avoid Walking Rooms",
            Default = Config.AvoidWalkingRooms,
            Callback = function(state)
                Config.AvoidWalkingRooms = state
            end,
        }, "AvoidWalkingRooms")

        AdvVoteSec:Toggle({
            Name = "Subclass Priority",
            Default = Config.PrioritizeSubclass,
            Callback = function(state)
                Config.PrioritizeSubclass = state
                Config.AutoClassUpgrade = state
                saveCustomListsJson()
            end,
        }, "PrioritizeSubclass")

        AdvVoteSec:Toggle({
            Name = "Class Trials",
            Default = Config.AutoClassUpgrade,
            Callback = function(state)
                Config.AutoClassUpgrade = state
            end,
        }, "AutoClassUpgrade")

        AdvVoteSec:Slider({
            Name = "Camp Path HP",
            Default = math.clamp(math.round(Config.CampPathThreshold * 100), 20, 90),
            Minimum = 0,
            Maximum = 100,
            DisplayMethod = "Percent",
            Precision = 0,
            Callback = function(val)
                Config.CampPathThreshold = math.clamp((tonumber(val) or 60) / 100, 0.20, 0.90)
            end,
        }, "CampPathThreshold")

        AdvVoteSec:Slider({
            Name = "Avoid Boss HP",
            Default = math.clamp(math.round(Config.AvoidBossThreshold * 100), 20, 95),
            Minimum = 0,
            Maximum = 100,
            DisplayMethod = "Percent",
            Precision = 0,
            Callback = function(val)
                Config.AvoidBossThreshold = math.clamp((tonumber(val) or 65) / 100, 0.20, 0.95)
            end,
        }, "AvoidBossThreshold")

        -- Customizable Path-Voting Priority Order Card
        local selectedPathType = DEFAULT_PATH_PRIORITY[1]
        local pathPriorityLabel = nil
        local function refreshPathPriorityDisplay()
            Config.PathPriority = normalizePathPriorityList(Config.PathPriority)
            local parts = {}
            for idx, rType in ipairs(Config.PathPriority) do
                local mark = (rType == selectedPathType) and ("[" .. rType .. "]") or rType
                table.insert(parts, string.format("%d.%s", idx, mark))
            end
            safeUpdateLabel(pathPriorityLabel, table.concat(parts, " > "))
        end

        pathPriorityLabel = safeCreateLabel(AdvOrderSec, "Loading...")
        refreshPathPriorityDisplay()

        AdvOrderSec:Dropdown({
            Name = "Reorder Path",
            Multi = false,
            Required = true,
            Options = DEFAULT_PATH_PRIORITY,
            Default = 1,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, DEFAULT_PATH_PRIORITY[1])
                if table.find(DEFAULT_PATH_PRIORITY, picked) then
                    selectedPathType = picked
                    refreshPathPriorityDisplay()
                end
            end,
        })

        AdvOrderSec:Button({
            Name = "Move Path Up",
            Callback = function()
                Config.PathPriority = normalizePathPriorityList(Config.PathPriority)
                local idx = table.find(Config.PathPriority, selectedPathType)
                if idx and idx > 1 then
                    Config.PathPriority[idx], Config.PathPriority[idx - 1] =
                        Config.PathPriority[idx - 1], Config.PathPriority[idx]
                    saveCustomListsJson()
                    refreshPathPriorityDisplay()
                end
            end,
        })

        AdvOrderSec:Button({
            Name = "Move Path Down",
            Callback = function()
                Config.PathPriority = normalizePathPriorityList(Config.PathPriority)
                local idx = table.find(Config.PathPriority, selectedPathType)
                if idx and idx < #Config.PathPriority then
                    Config.PathPriority[idx], Config.PathPriority[idx + 1] =
                        Config.PathPriority[idx + 1], Config.PathPriority[idx]
                    saveCustomListsJson()
                    refreshPathPriorityDisplay()
                end
            end,
        })

        AdvOrderSec:Button({
            Name = "Reset Path Order",
            Callback = function()
                Config.PathPriority = table.clone(DEFAULT_PATH_PRIORITY)
                saveCustomListsJson()
                refreshPathPriorityDisplay()
            end,
        })

        AdvDraftSec:Toggle({
            Name = "Accept Bounties",
            Default = Config.AutoBountyAccept,
            Callback = function(state)
                Config.AutoBountyAccept = state
            end,
        }, "AutoBountyAccept")

        AdvDraftSec:Toggle({
            Name = "Claim Bounties",
            Default = Config.AutoBountyClaim,
            Callback = function(state)
                Config.AutoBountyClaim = state
            end,
        }, "AutoBountyClaim")

        AdvDraftSec:Toggle({
            Name = "Auto Trader",
            Default = Config.AutoTrader,
            Callback = function(state)
                Config.AutoTrader = state
            end,
        }, "AutoTrader")

        AdvDraftSec:Toggle({
            Name = "Auto Boon Pick",
            Default = Config.AutoBoonPick,
            Callback = function(state)
                Config.AutoBoonPick = state
            end,
        }, "AutoBoonPick")

        AdvDraftSec:Toggle({
            Name = "Reroll Weak Boons",
            Default = Config.AutoRerollBadBoons,
            Callback = function(state)
                Config.AutoRerollBadBoons = state
            end,
        }, "AutoRerollBadBoons")

        pcall(function()
            AdvDraftSec:Input({
                Name = "Whitelist",
                Placeholder = "lifesteal, crit...",
                AcceptedCharacters = "All",
                Default = tostring(Config.BoonWhitelist or ""),
                Callback = function(text)
                    Config.BoonWhitelist = tostring(text or "")
                    saveCustomListsJson()
                end,
                onChanged = function(text)
                    Config.BoonWhitelist = tostring(text or "")
                    saveCustomListsJson()
                end,
            }, "BoonWhitelist")

            AdvDraftSec:Input({
                Name = "Blacklist",
                Placeholder = "bargain, glass...",
                AcceptedCharacters = "All",
                Default = tostring(Config.BoonBlacklist or ""),
                Callback = function(text)
                    Config.BoonBlacklist = tostring(text or "")
                    saveCustomListsJson()
                end,
                onChanged = function(text)
                    Config.BoonBlacklist = tostring(text or "")
                    saveCustomListsJson()
                end,
            }, "BoonBlacklist")
        end)

        AdvDraftSec:Toggle({
            Name = "Auto Take Relic",
            Default = Config.AutoTakeRelic,
            Callback = function(state)
                Config.AutoTakeRelic = state
            end,
        }, "AutoTakeRelic")

        AdvDraftSec:Dropdown({
            Name = "Wicker Bargain",
            Multi = false,
            Required = true,
            Options = { "Refuse", "Sell" },
            Default = (Config.BargainChoice == "Sell") and 2 or 1,
            Callback = function(val)
                local picked = normalizeDropdownValue(val, "Refuse")
                Config.BargainChoice = (picked == "Sell") and "Sell" or "Refuse"
            end,
        }, "BargainChoice")

        -- ====================================================================
        -- TAB 5: SETTINGS (UI Size Control, Timing, AFK Performance & Webhook)
        -- ====================================================================
        local SetDisplaySec = SettingsTab:Section({ Side = "Left" })
        local SetAfkSec = SettingsTab:Section({ Side = "Left" })
        local SetWebhookSec = SettingsTab:Section({ Side = "Left" })

        uiScaleSliderObj = SetDisplaySec:Slider({
            Name = "UI Size",
            Default = math.clamp(math.round(tonumber(Config.UiScale) or 100), 50, 140),
            Minimum = 50,
            Maximum = 140,
            DisplayMethod = "Round",
            Precision = 0,
            Callback = function(val)
                Config.UiScale = math.clamp(math.round(tonumber(val) or 100), 50, 140)
                if type(applyResponsiveUiScale) == "function" then
                    applyResponsiveUiScale()
                end
                saveCustomListsJson()
            end,
        }, "UiScale")

        SetDisplaySec:Button({
            Name = "Reset UI Size",
            Callback = function()
                Config.UiScale = 100
                if uiScaleSliderObj and type(uiScaleSliderObj.UpdateValue) == "function" then
                    pcall(uiScaleSliderObj.UpdateValue, uiScaleSliderObj, 100)
                end
                if type(applyResponsiveUiScale) == "function" then
                    applyResponsiveUiScale()
                end
                saveCustomListsJson()
            end,
        })

        SetDisplaySec:Slider({
            Name = "Loop Interval",
            Default = math.clamp(Config.LoopInterval, 0.1, 1.0),
            Minimum = 0.1,
            Maximum = 1.0,
            Precision = 2,
            Callback = function(val)
                Config.LoopInterval = math.clamp(tonumber(val) or 0.25, 0.10, 1.00)
            end,
        }, "LoopInterval")

        SetDisplaySec:Slider({
            Name = "Prompt Cooldown",
            Default = math.clamp(tonumber(Config.PromptCooldown) or 0.45, 0.15, 2.50),
            Minimum = 0.15,
            Maximum = 2.50,
            Precision = 2,
            Callback = function(val)
                Config.PromptCooldown = math.clamp(tonumber(val) or 0.45, 0.15, 2.50)
            end,
        }, "PromptCooldown")

        SetAfkSec:Toggle({
            Name = "FPS Boost",
            Default = Config.FpsBoost,
            Callback = function(state)
                Config.FpsBoost = state
                setFpsBoostEnabled(state)
            end,
        }, "FpsBoost")

        SetAfkSec:Slider({
            Name = "FPS Cap",
            Default = math.clamp(math.round(tonumber(Config.FpsCap) or 60), 15, 60),
            Minimum = 15,
            Maximum = 60,
            DisplayMethod = "Round",
            Precision = 0,
            Callback = function(val)
                Config.FpsCap = math.clamp(math.round(tonumber(val) or 60), 15, 60)
                applyFpsCapValue(Config.FpsCap)
            end,
        }, "FpsCap")

        blackScreenToggleObj = SetAfkSec:Toggle({
            Name = "Black Screen AFK",
            Default = Config.BlackScreenAfk,
            Callback = function(state)
                Config.BlackScreenAfk = state
                setBlackScreenEnabled(state)
            end,
        }, "BlackScreenAfk")

        onBlackScreenSyncToggle = function(newState)
            if blackScreenToggleObj and type(blackScreenToggleObj.UpdateState) == "function" then
                pcall(blackScreenToggleObj.UpdateState, blackScreenToggleObj, newState)
            end
        end

        pcall(function()
            SetAfkSec:Input({
                Name = "Reinject URL",
                Placeholder = "https://...",
                AcceptedCharacters = "All",
                Default = tostring(Config.AutoReinjectUrl or ""),
                Callback = function(text)
                    Config.AutoReinjectUrl = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    armQueueOnTeleportIfConfigured()
                end,
                onChanged = function(text)
                    Config.AutoReinjectUrl = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
                    armQueueOnTeleportIfConfigured()
                end,
            }, "AutoReinjectUrl")
        end)

        SetWebhookSec:Toggle({
            Name = "Discord Webhook",
            Default = Config.WebhookEnabled,
            Callback = function(state)
                Config.WebhookEnabled = state
            end,
        }, "WebhookEnabled")

        pcall(function()
            SetWebhookSec:Input({
                Name = "Webhook URL",
                Placeholder = "https://discord...",
                AcceptedCharacters = "All",
                Default = tostring(Config.WebhookUrl or ""),
                Callback = function(text)
                    Config.WebhookUrl = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
                end,
                onChanged = function(text)
                    Config.WebhookUrl = tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")
                end,
            }, "WebhookUrl")

            SetWebhookSec:Input({
                Name = "Ping User ID",
                Placeholder = "123456789...",
                AcceptedCharacters = "Numeric",
                Default = tostring(Config.WebhookPingUserId or ""),
                Callback = function(text)
                    Config.WebhookPingUserId = tostring(text or ""):gsub("%D", "")
                end,
                onChanged = function(text)
                    Config.WebhookPingUserId = tostring(text or ""):gsub("%D", "")
                end,
            }, "WebhookPingUserId")
        end)

        SetWebhookSec:Toggle({
            Name = "Hourly Summary",
            Default = Config.WebhookHourlySummary,
            Callback = function(state)
                Config.WebhookHourlySummary = state
                if state then
                    SessionStats.LastHourlyAt = os.clock()
                end
            end,
        }, "WebhookHourlySummary")

        SetWebhookSec:Toggle({
            Name = "Notify Run End",
            Default = Config.WebhookNotifyRunEnd,
            Callback = function(state)
                Config.WebhookNotifyRunEnd = state
            end,
        }, "WebhookNotifyRunEnd")

        SetWebhookSec:Toggle({
            Name = "Notify Rare Drops",
            Default = Config.WebhookNotifyRare,
            Callback = function(state)
                Config.WebhookNotifyRare = state
            end,
        }, "WebhookNotifyRare")

        SetWebhookSec:Toggle({
            Name = "Notify Errors",
            Default = Config.WebhookNotifyErrors,
            Callback = function(state)
                Config.WebhookNotifyErrors = state
            end,
        }, "WebhookNotifyErrors")

        SetWebhookSec:Button({
            Name = "Test Webhook",
            Callback = function()
                local function notify(ok, info)
                    callWithIdentity(EXECUTOR_IDENTITY, function()
                        pcall(function()
                            Window:Notify({
                                Title = ok and "Webhook Sent" or "Webhook Failed",
                                Description = tostring(info or ""),
                                Lifetime = 4,
                            })
                        end)
                    end)
                end
                sendWebhook("🧪 Webhook Test", "Grimwilds Auto webhook is connected.", "6AA84F", {
                    { name = "HTTP Function", value = HTTP_FN_NAME },
                }, { Force = true, OnResult = notify })
            end,
        })

        SetWebhookSec:Button({
            Name = "Save Config Now",
            Callback = function()
                local ok, err = saveFullConfigJson()
                callWithIdentity(EXECUTOR_IDENTITY, function()
                    pcall(function()
                        Window:Notify({
                            Title = ok and "Config Saved" or "Config Save Failed",
                            Description = ok and ("Saved to " .. FULL_CONFIG_PATH) or tostring(err or "writefile failed"),
                            Lifetime = 4,
                        })
                    end)
                end)
            end,
        })

        pcall(function()
            callWithIdentity(EXECUTOR_IDENTITY, ensureConfigFolders)
            MacLib:SetFolder("GrimwildsAuto")
            SettingsTab:InsertConfigSection("Right")
            if type(MacLib.LoadAutoLoadConfig) == "function" then
                MacLib:LoadAutoLoadConfig()
            end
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
        if txt ~= lastVitalsStr then
            lastVitalsStr = txt
            safeUpdateLabel(vitalsLabel, txt)
        end

        local elapsed = os.clock() - (tonumber(SessionStats.SessionStartClock) or os.clock())
        local sessTxt = string.format(
            "Session: %d runs | +%dg | %s",
            tonumber(SessionStats.RunsCompleted) or 0,
            math.round(tonumber(SessionStats.TotalGoldEarned) or 0),
            formatSessionDuration(elapsed)
        )
        env.GrimwildsAutoLastSession = sessTxt
        if sessTxt ~= lastSessionStr then
            lastSessionStr = sessTxt
            safeUpdateLabel(sessionLabel, sessTxt)
        end

        if Config.BlackScreenAfk and blackScreenStatsLabel and blackScreenStatsLabel.Parent then
            callWithIdentity(EXECUTOR_IDENTITY, function()
                local gf = ReplicatedStorage:FindFirstChild("GameFolder")
                local runGold = LocalPlayer:GetAttribute("RunGoldEarned") or LocalPlayer:GetAttribute("Gold") or 0
                local cleared = gf and gf:GetAttribute("RunCleared") or 0
                blackScreenStatsLabel.Text = string.format(
                    "%s\nStatus: %s\nRun Gold: %s | Rooms Cleared: %s\n%s",
                    txt,
                    tostring(env.GrimwildsAutoLastStatus or "-"),
                    tostring(runGold),
                    tostring(cleared),
                    sessTxt
                )
            end)
        end
    end

    -- Apply saved visual/AFK toggles on startup & maintain Fullbright / Cave ESP / Hourly Summary
    if Config.Fullbright then setFullbrightEnabled(true) end
    if Config.FpsBoost then setFpsBoostEnabled(true) end
    if Config.BlackScreenAfk then setBlackScreenEnabled(true) end

    spawnManaged(function()
        while Running do
            if Config.Fullbright then
                applyFullbrightOnce()
            end
            if Config.DungeonEsp and type(DungeonEspProvider) == "function" then
                pcall(DungeonEspProvider)
            end
            if Config.WebhookEnabled and Config.WebhookHourlySummary then
                local now = os.clock()
                if (now - (tonumber(SessionStats.LastHourlyAt) or now)) >= 3600 then
                    SessionStats.LastHourlyAt = now
                    local elapsed = now - (tonumber(SessionStats.SessionStartClock) or now)
                    sendWebhook("📊 Hourly AFK Summary", "Automated 60-minute session report.", "3D85C6", {
                        { name = "Session Uptime", value = formatSessionDuration(elapsed) },
                        { name = "Runs Completed", value = tostring(SessionStats.RunsCompleted or 0) },
                        { name = "Total Gold Earned", value = "+" .. tostring(math.round(SessionStats.TotalGoldEarned or 0)) },
                        { name = "Farm Preset", value = tostring(Config.FarmPreset or "Balanced") },
                    })
                end
            end
            task.wait(0.65)
        end
    end)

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
                local okCont, contRes = invokeWithTimeout(RequestPlayer, 5.0, "ContinueExpedition", 1)
                if okCont and contRes then
                    setStatus("Lobby: Resuming saved run...")
                    return
                end
            end

            setStatus("Lobby: Starting Solo Run (Speed " .. tostring(Config.GameSpeed) .. ")...")
            local okSolo, soloRes = invokeWithTimeout(RequestPlayer, 5.0, "PlaySolo", Config.GameSpeed)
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
    local ClientHandler, InventoryHandler, InteractableHandler, RunSystem, CrouchSystem
    local UI
    local ActionData, ItemsData, UpgradeData, GatherData, ClassData, WildsData
    local CampData, AwakenData, VendorsData, BountyData
    local EncountersFolder
    local GameFolder, Remotes, PlayerRequest, RequestPlayer, InteractRequest, WickerBargain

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

        local sys = PlayerScripts:FindFirstChild("Systems")
        local chSys = sys and sys:FindFirstChild("CharacterHandler")

        local okRun, runMod = pcall(function()
            local runScript = chSys and chSys:FindFirstChild("Run")
            return runScript and require(runScript) or nil
        end)
        RunSystem = (okRun and type(runMod) == "table") and runMod or nil

        local okCrouch, crouchMod = pcall(function()
            local crouchScript = chSys and chSys:FindFirstChild("Crouch")
            return crouchScript and require(crouchScript) or nil
        end)
        CrouchSystem = (okCrouch and type(crouchMod) == "table") and crouchMod or nil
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
        ClassData = safeRequireData("ClassData")
        WildsData = safeRequireData("WildsData")
        safeRequireData("PassiveData")
        EncountersFolder = DataFolder:FindFirstChild("Encounters")

        GameFolder = ReplicatedStorage:WaitForChild("GameFolder")
        Remotes = ReplicatedStorage:WaitForChild("Remotes")
        PlayerRequest = Remotes:WaitForChild("PlayerRequest")
        RequestPlayer = Remotes:WaitForChild("RequestPlayer")
        InteractRequest = Remotes:WaitForChild("InteractRequest")
        WickerBargain = Remotes:FindFirstChild("WickerBargain") or Remotes:WaitForChild("WickerBargain", 3)
    end)

    -- Live dungeon stats for Discord Webhook embeds
    WebhookStatsProvider = function()
        local c = LocalPlayer.Character
        local hp = c and math.round(c:GetAttribute("Health") or 0) or 0
        local maxHp = c and math.round(c:GetAttribute("MaxHealth") or 0) or 0
        local zone = GameFolder and GameFolder:GetAttribute("Zone")
        local prog = GameFolder and GameFolder:GetAttribute("ZoneProgress")
        return {
            Class = (c and c:GetAttribute("Class")) or LocalPlayer:GetAttribute("ChatClass") or "-",
            Level = (c and c:GetAttribute("Level")) or LocalPlayer:GetAttribute("ChatLevel"),
            State = tostring(ClientHandler and ClientHandler.State or "Loading"),
            Gold = LocalPlayer:GetAttribute("RunGoldEarned") or LocalPlayer:GetAttribute("Gold"),
            HP = string.format("%d/%d", hp, maxHp),
            Zone = zone and (tostring(zone) .. (prog and (" • Room " .. tostring(prog)) or "")) or nil,
        }
    end

    local function buildRunSummaryFields()
        local gf = GameFolder
        if not gf then return {} end
        return {
            { name = "Rooms Cleared", value = tostring(gf:GetAttribute("RunCleared") or "-") },
            { name = "Enemies Slain", value = tostring(gf:GetAttribute("RunSlain") or "-") },
            { name = "Turns", value = tostring(gf:GetAttribute("RunTurns") or "-") },
            { name = "Dread", value = tostring(gf:GetAttribute("Dread") or 0) },
            { name = "Bounty", value = tostring(gf:GetAttribute("BountyTitle") or "-") .. ((gf:GetAttribute("BountyComplete") == true) and " ✅" or "") },
            { name = "Run State", value = tostring(gf:GetAttribute("RunState") or "-") },
        }
    end
    local lastBossFightFlag = false
    local consecutiveTickErrors = 0
    local lastStallWebhookAt = -1e9

    -- Build Complete Riddle Knowledge Base (Dynamic from Encounters.RiddlingRaven + Normalized Fallback)
    local function normalizeRiddleKey(str)
        if type(str) ~= "string" then return "" end
        local clean = str:gsub("<[^>]+>", ""):lower()
        clean = clean:gsub("[“”\"'%.,%!%?%:%;%-%(%)%[%]%{%}]", " ")
        clean = clean:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        return clean
    end

    local RIDDLE_SOLUTIONS = {
        -- Static normalized fallback pairs (substring keyword -> exact answer)
        { Key = "have a bed but never sleep", Ans = "A river" },
        { Key = "more of me you take the more of me you leave behind", Ans = "Footsteps" },
        { Key = "light as a feather yet the strongest man alive", Ans = "His breath" },
        { Key = "go up and never come down", Ans = "Your age" },
        { Key = "must be broken before you can use it", Ans = "An egg" },
        { Key = "plenty of teeth but i have never bitten", Ans = "A comb" },
        { Key = "have one eye yet i have never seen", Ans = "A needle" },
        { Key = "fill a great hall yet i take up no room", Ans = "Light" },
        { Key = "feed me and i grow give me a drink", Ans = "Fire" },
        { Key = "forests with no trees rivers with no water", Ans = "A map" },
        { Key = "can catch me but you can never throw me", Ans = "A cold" },
        { Key = "one who makes me sells me", Ans = "A coffin" },
        { Key = "belongs to you yet other people use it", Ans = "Your name" },
        { Key = "can you keep even after you have given it", Ans = "Your word" },
        { Key = "answer every call though i have no mouth", Ans = "An echo" },
        { Key = "always on my way but i never arrive", Ans = "Tomorrow" },
        { Key = "four legs at dawn two at noon", Ans = "A man" },
        { Key = "more of me there is the less of anything you see", Ans = "Darkness" },
        { Key = "say my name and i am gone", Ans = "Silence" },
        { Key = "head and a tail but no body", Ans = "A coin" },
        { Key = "two bodies have i joined into one", Ans = "An hourglass" },
        { Key = "can be cracked i can be made", Ans = "A joke" },
        { Key = "born in fire beaten and drowned", Ans = "A sword" },
        { Key = "walks all day upon its head", Ans = "A horseshoe nail" },
        { Key = "poor have it the rich need it", Ans = "Nothing" },
        { Key = "each dawn i lie at your feet", Ans = "Your shadow" },
    }

    local RIDDLE_EXACT_MAP = {}
    for _, entry in ipairs(RIDDLE_SOLUTIONS) do
        RIDDLE_EXACT_MAP[entry.Key] = normalizeRiddleKey(entry.Ans)
    end

    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
        pcall(function()
            local encFolder = ReplicatedStorage:FindFirstChild("Data") and ReplicatedStorage.Data:FindFirstChild("Encounters")
            local rrMod = encFolder and encFolder:FindFirstChild("RiddlingRaven")
            local rrData = rrMod and require(rrMod)
            if type(rrData) == "table" and type(rrData.Riddles) == "table" then
                for _, tierGroup in ipairs(rrData.Riddles) do
                    if type(tierGroup) == "table" then
                        for _, r in ipairs(tierGroup) do
                            local qNorm = normalizeRiddleKey(r.Question)
                            local ans = type(r.Answers) == "table" and r.Answers[r.Correct] or nil
                            local aNorm = normalizeRiddleKey(ans)
                            if qNorm ~= "" and aNorm ~= "" then
                                RIDDLE_EXACT_MAP[qNorm] = aNorm
                                table.insert(RIDDLE_SOLUTIONS, { Key = qNorm, Ans = ans })
                            end
                        end
                    end
                end
            end
        end)
    end)

    local function solveRiddleAnswerFromText(questionText)
        local qNorm = normalizeRiddleKey(questionText)
        if qNorm == "" then return nil end
        if RIDDLE_EXACT_MAP[qNorm] then
            return RIDDLE_EXACT_MAP[qNorm]
        end
        for _, entry in ipairs(RIDDLE_SOLUTIONS) do
            if entry.Key ~= "" and qNorm:find(entry.Key, 1, true) then
                return normalizeRiddleKey(entry.Ans)
            end
        end
        return nil
    end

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
    local lastKnownClass = nil
    local statFlip = false
    local lastReplayAt = 0
    local runEndFirstSeenAt = nil
    local lastVoteAt = 0
    local turnStartTime = nil
    local lastPartyBuffAt = {}
    local lastSiegeFireAt = 0
    local cachedPaleHedgeTrailFolder = nil
    local cachedPaleHedgeTrailOrder = nil
    local lastOwnedSignature = ""
    local triggerAttempts = setmetatable({}, { __mode = "k" })

    -- ========================================================================
    -- DYNAMIC CLASS UPGRADE / SUBCLASS ELIGIBILITY ENGINE (ALL CLASSES)
    -- Built dynamically from ReplicatedStorage.Data.ClassData + WildsData + Encounters
    -- ========================================================================
    local SubclassUpgradeRegistry = {}

    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
        if type(ClassData) ~= "table" then
            return
        end

        local wildsBySubclass = {}
        if type(WildsData) == "table" and type(WildsData.Items) == "table" then
            for _, item in ipairs(WildsData.Items) do
                if type(item) == "table" and item.Kind == "Subclass" and not item.Later and not item.Closed and type(item.Class) == "string" then
                    wildsBySubclass[item.Class] = item
                end
            end
        end

        local encountersBySummons = {}
        local encountersById = {}
        if EncountersFolder then
            for _, mod in ipairs(EncountersFolder:GetChildren()) do
                if mod:IsA("ModuleScript") then
                    local okEnc, encData = pcall(require, mod)
                    if okEnc and type(encData) == "table" then
                        encountersById[mod.Name] = encData
                        if type(encData.Summons) == "string" then
                            encountersBySummons[encData.Summons] = encountersBySummons[encData.Summons] or {}
                            table.insert(encountersBySummons[encData.Summons], { Id = mod.Name, Data = encData })
                        end
                    end
                end
            end
        end

        for baseClass, cInfo in pairs(ClassData) do
            if type(cInfo) == "table" and cInfo.Parent == nil and type(cInfo.Subclasses) == "table" and #cInfo.Subclasses > 0 then
                local specs = {}
                for _, sub in ipairs(cInfo.Subclasses) do
                    if type(sub) == "table" and type(sub.Id) == "string" then
                        local wItem = wildsBySubclass[sub.Id]
                        local summonsId = wItem and wItem.Id or nil
                        local primaryEncId = wItem and wItem.Encounter or nil
                        local primaryEnc = primaryEncId and encountersById[primaryEncId] or nil

                        local reqLevel = 20
                        local alsoReqs = nil
                        if wItem and type(wItem.Req) == "table" and wItem.Req.Type == "classLevel" then
                            reqLevel = tonumber(wItem.Req.Count) or 20
                            if type(wItem.Req.Also) == "table" then
                                alsoReqs = wItem.Req.Also
                            end
                        end

                        local minDread = (primaryEnc and (tonumber(primaryEnc.MinDread) or tonumber(primaryEnc.SummonsMinDread))) or 15
                        local keywords = {}
                        local seenKw = {}
                        local function addKw(str)
                            if type(str) == "string" then
                                local clean = str:lower():gsub("^%s+", ""):gsub("%s+$", "")
                                if #clean >= 4 and not seenKw[clean] then
                                    seenKw[clean] = true
                                    table.insert(keywords, clean)
                                end
                            end
                        end

                        addKw(sub.Id)
                        addKw(sub.Name)
                        if summonsId then addKw(summonsId) end
                        if wItem and wItem.Name then addKw(wItem.Name) end
                        if primaryEncId then addKw(primaryEncId) end
                        if primaryEnc and primaryEnc.MapName then addKw(primaryEnc.MapName) end
                        if summonsId and encountersBySummons[summonsId] then
                            for _, linked in ipairs(encountersBySummons[summonsId]) do
                                addKw(linked.Id)
                                if linked.Data.MapName then
                                    addKw(linked.Data.MapName)
                                end
                            end
                        end
                        -- Also include threshold / chained trial rooms (e.g. HedgewoodThreshold -> "Beneath the Witch Tree")
                        if primaryEncId == "Hedgewood" then
                            addKw("beneath the witch tree")
                            addKw("ember-eater")
                        elseif primaryEncId == "RedCairn" then
                            addKw("hrolf")
                            addKw("red cairn")
                        elseif primaryEncId == "PaleHedge" then
                            addKw("pale hedge")
                            addKw("the salle")
                        elseif primaryEncId == "SunkenBarrow" then
                            addKw("sunken barrow")
                            addKw("barrow king")
                        elseif primaryEncId == "Saintsmire" then
                            addKw("saintsmire")
                            addKw("the knell")
                        elseif primaryEncId == "Stormbreak" then
                            addKw("stormbreak")
                        end

                        table.insert(specs, {
                            BaseClass = baseClass,
                            TargetId = sub.Id,
                            TargetName = sub.Name or sub.Id,
                            UnlockText = tostring(sub.Unlock or ""),
                            SummonsId = summonsId,
                            SummonsName = wItem and wItem.Name or nil,
                            EncounterId = primaryEncId,
                            MapName = primaryEnc and primaryEnc.MapName or primaryEncId,
                            RequiredClassLevel = reqLevel,
                            AlsoClassReqs = alsoReqs,
                            RequiredDread = minDread,
                            Keywords = keywords,
                        })
                    end
                end
                if #specs > 0 then
                    SubclassUpgradeRegistry[baseClass] = specs
                end
            end
        end
    end)

    local function getCurrentClassName(unit)
        local c = unit or LocalPlayer.Character
        return (c and c:GetAttribute("Class"))
            or LocalPlayer:GetAttribute("ChatClass")
            or LocalPlayer:GetAttribute("Class")
            or "Warrior"
    end

    -- Dynamic Class Upgrade Eligibility Checker supporting ALL classes via ClassData & WildsData.
    -- NOTE (UNVERIFIED LIVE SERVER ATTRIBUTES): Permanent account mastery (`ChatLevel`) when playing a different
    -- class than `ChatClass`, `Also` multi-class mastery gates, and server-side `Summons` / `Heirloom` attribute
    -- names on `Character` / `LocalPlayer` are inferred with safe fallbacks and should be verified in a live run.
    local function canUpgradeClass(unit)
        local c = unit or LocalPlayer.Character
        local curClass = getCurrentClassName(c)
        local classEntry = type(ClassData) == "table" and ClassData[curClass] or nil

        -- Already promoted to a Subclass (Parent ~= nil) or unknown class without Subclasses
        if not classEntry or type(classEntry.Parent) == "string" then
            return false, {
                CurrentClass = curClass,
                AlreadyUpgraded = (classEntry ~= nil and type(classEntry.Parent) == "string"),
                ParentClass = classEntry and classEntry.Parent or nil,
                Reason = "AlreadyUpgraded",
            }
        end

        local specs = SubclassUpgradeRegistry[curClass]
        if not specs or #specs == 0 then
            return false, {
                CurrentClass = curClass,
                AlreadyUpgraded = false,
                Reason = "NoSubclassAvailable",
            }
        end

        local spec = specs[1]
        local okAttr, chatClass, chatLevel, inRunLevel, curDread, charSummons, playerSummons = pcall(function()
            local cc = LocalPlayer:GetAttribute("ChatClass")
            local cl = tonumber(LocalPlayer:GetAttribute("ChatLevel"))
            local rl = tonumber(c and c:GetAttribute("Level")) or 1
            local dr = tonumber(GameFolder and GameFolder:GetAttribute("Dread")) or 0
            local cs = c and (c:GetAttribute("Summons") or c:GetAttribute("Heirloom")) or nil
            local ps = LocalPlayer:GetAttribute("Summons") or LocalPlayer:GetAttribute("Heirloom")
            return cc, cl, rl, dr, cs, ps
        end)
        if not okAttr then
            chatClass, chatLevel, inRunLevel, curDread, charSummons, playerSummons = nil, nil, 1, 0, nil, nil
        end

        local hasSummonsFlag = (spec.SummonsId ~= nil)
            and (charSummons == spec.SummonsId or playerSummons == spec.SummonsId)

        -- Mastery level check (falls back safely when ChatLevel is absent or reflects a different class)
        local masteryLevel = (chatLevel ~= nil and (chatClass == nil or chatClass == curClass)) and chatLevel or inRunLevel
        local levelMet = (chatLevel == nil and hasSummonsFlag) or (masteryLevel >= spec.RequiredClassLevel)
        local dreadMet = (curDread >= spec.RequiredDread) or hasSummonsFlag

        -- Cross-class `Req.Also` check (Verified via live LocalPlayer:GetAttributes(): server only replicates current
        -- `ChatClass`/`ChatLevel` + `BestiaryDread`/`BestiaryKills` on LocalPlayer, NOT other classes' levels; so
        -- enforce only if replicated and never block when nil, letting server validate cross-class mastery).
        local alsoMet = true
        local alsoUnverified = false
        if type(spec.AlsoClassReqs) == "table" then
            for reqCls, reqCnt in pairs(spec.AlsoClassReqs) do
                if type(reqCls) == "string" and type(reqCnt) == "number" then
                    local repLvl = tonumber(LocalPlayer:GetAttribute("ClassLevel_" .. reqCls))
                        or tonumber(LocalPlayer:GetAttribute(reqCls .. "Level"))
                    if repLvl ~= nil then
                        if repLvl < reqCnt then
                            alsoMet = false
                        end
                    else
                        alsoUnverified = true
                    end
                end
            end
        end

        local eligible = levelMet and dreadMet and alsoMet
        return eligible, {
            CurrentClass = curClass,
            TargetSubclass = spec.TargetId,
            TargetName = spec.TargetName,
            UnlockText = spec.UnlockText,
            SummonsId = spec.SummonsId,
            EncounterId = spec.EncounterId,
            MapName = spec.MapName,
            MasteryLevel = masteryLevel,
            InRunLevel = inRunLevel,
            RequiredClassLevel = spec.RequiredClassLevel,
            Dread = curDread,
            RequiredDread = spec.RequiredDread,
            HasSummonsFlag = hasSummonsFlag,
            LevelMet = levelMet,
            DreadMet = dreadMet,
            AlsoMet = alsoMet,
            AlsoUnverified = alsoUnverified,
            Reason = eligible and "Eligible"
                or ((not levelMet and "MasteryLevelBelowRequirement")
                or (not alsoMet and "SecondaryClassLevelBelowRequirement")
                or "DreadBelowRequirement"),
        }
    end
    env.GrimwildsCanUpgradeClass = canUpgradeClass

    local function matchesClassUpgradeText(rawText)
        if type(rawText) ~= "string" or rawText == "" then
            return false, nil
        end
        local low = rawText:lower()
        local curClass = getCurrentClassName()
        local specs = SubclassUpgradeRegistry[curClass]
        if specs then
            for _, spec in ipairs(specs) do
                for _, kw in ipairs(spec.Keywords) do
                    if low:find(kw, 1, true) then
                        return true, spec.TargetId
                    end
                end
            end
        end
        if low:find("subclass", 1, true) or low:find("unlock the ", 1, true) or low:find("class trial", 1, true) then
            return true, nil
        end
        return false, nil
    end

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
        table.clear(rerolledDraftIds)
        table.clear(lastPartyBuffAt)
        -- Prune stale webhook dedupe entries across long AFK sessions while preserving active RunEnd dedupe
        for k in pairs(webhookDedupe) do
            if type(k) == "string" and not k:find("^RunEnd:") then
                webhookDedupe[k] = nil
            end
        end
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
    -- NATIVE CLICK-TO-MOVE, SPRINT & PATHFINDING ENGINE (NO TWEEN / NO NOCLIP)
    -- ========================================================================
    local PlayerControls = nil
    local ClickToMoveController = nil
    local runOnShiftFn = nil
    local vimShiftHeld = false
    local lastUncrouchSentAt = 0

    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
        pcall(function()
            local pm = LocalPlayer:WaitForChild("PlayerScripts"):FindFirstChild("PlayerModule")
            if pm then
                local pmInst = require(pm)
                if pmInst and type(pmInst.GetControls) == "function" then
                    PlayerControls = pmInst:GetControls()
                    if PlayerControls and type(PlayerControls.GetClickToMoveController) == "function" then
                        ClickToMoveController = PlayerControls:GetClickToMoveController()
                    end
                end
            end
            if not ClickToMoveController then
                local ctrlMod = pm and pm:FindFirstChild("ControlModule")
                local ctmMod = ctrlMod and ctrlMod:FindFirstChild("ClickToMoveController")
                if ctmMod then
                    ClickToMoveController = require(ctmMod)
                end
            end
            if ClickToMoveController then
                if type(ClickToMoveController.SetShowPath) == "function" then
                    ClickToMoveController:SetShowPath(false)
                end
                if type(ClickToMoveController.SetFailureAnimationEnabled) == "function" then
                    ClickToMoveController:SetFailureAnimationEnabled(false)
                end
            end
        end)
    end)

    -- Bind directly to RunSystem's native "RunShift" handler so sprinting works even when unfocused/AFK!
    callWithIdentity(EXECUTOR_IDENTITY, function()
        pcall(function()
            if RunSystem and type(RunSystem.Start) == "function" and type(debug) == "table" and type(debug.getupvalues) == "function" then
                for _, upv in pairs(debug.getupvalues(RunSystem.Start)) do
                    if type(upv) == "function" and debug.info(upv, "n") == "onShift" then
                        runOnShiftFn = upv
                        break
                    end
                end
            end
        end)
    end)

    -- Returns true ONLY when stealth crouch must strictly override sprinting (e.g. unmasked TitheHold Silence)
    local function isStrictStealthCrouchNeeded()
        if ClientHandler.State ~= "Gather" or not GameFolder then
            return false
        end
        local gatherKind = GameFolder:GetAttribute("GatherKind")
        if gatherKind == "TitheHold"
            and GameFolder:GetAttribute("TitheChant") == "Silence"
            and not GameFolder:GetAttribute("TitheFight")
        then
            local c = LocalPlayer.Character
            if not (c and c:GetAttribute("TitheMaskOn") == true) then
                return true
            end
        end
        return false
    end

    -- Triggers Grimwilds' native RunSystem sprint (WalkSpeed 16 -> 24 via RunSystem Heartbeat; NEVER spoofs WalkSpeed!)
    local function setSprinting(enabled)
        local wantSprint = (enabled == true) and (Config.AutoSprint == true) and Running and Config.Enabled and not isStrictStealthCrouchNeeded()

        if wantSprint then
            -- Crouching (CrouchSystem.Active == true) blocks RunSystem sprinting; turn crouch off cleanly first
            local wasCrouching = (CrouchSystem and CrouchSystem.Active == true)
            if wasCrouching then
                pcall(function()
                    CrouchSystem.Active = false
                end)
            end
            if (wasCrouching or (os.clock() - lastUncrouchSentAt) > 6.0) and PlayerRequest then
                lastUncrouchSentAt = os.clock()
                pcall(function()
                    PlayerRequest:FireServer("SetCrouch", false)
                end)
            end

            if type(runOnShiftFn) == "function" then
                -- Primary native RunShift hook: NEVER touches OS/UI LeftShift state!
                pcall(runOnShiftFn, "RunShift", Enum.UserInputState.Begin)
            elseif not vimShiftHeld then
                -- Fallback ONLY when native runOnShiftFn is unavailable
                vimShiftHeld = true
                callWithIdentity(EXECUTOR_IDENTITY, function()
                    if VirtualInputManager then
                        pcall(VirtualInputManager.SendKeyEvent, VirtualInputManager, true, Enum.KeyCode.LeftShift, false, game)
                    end
                end)
            end
            return true
        else
            if type(runOnShiftFn) == "function" then
                pcall(runOnShiftFn, "RunShift", Enum.UserInputState.End)
            end

            if vimShiftHeld then
                vimShiftHeld = false
                callWithIdentity(EXECUTOR_IDENTITY, function()
                    if VirtualInputManager then
                        pcall(VirtualInputManager.SendKeyEvent, VirtualInputManager, false, Enum.KeyCode.LeftShift, false, game)
                    end
                end)
            end
            return false
        end
    end

    ActiveSprintCleanup = function()
        setSprinting(false)
    end

    local BLOCKED_NODE_ATTRS = {
        "Disabled", "Hidden", "Dormant", "Depleted", "Taken", "Woken", "Looted", "Activated", "Pulled", "Used", "FeatDone", "FeatBusy", "Done", "Sealed", "Broken"
    }

    local function getPromptCooldown()
        return math.clamp(tonumber(Config.PromptCooldown) or 0.45, 0.15, 5.0)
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

    -- Respects Grimwilds PromptSkin.ModuleScript Reason & GateText/Allowed server gates
    local function isPromptBlockedBySkin(prompt)
        if not (prompt and prompt.Parent) then
            return true
        end
        local reason = prompt:GetAttribute("Reason")
        if type(reason) == "string" and reason ~= "" then
            return true
        end
        local gateText = prompt:GetAttribute("GateText")
        if type(gateText) == "string" and gateText ~= "" then
            local allowed = tostring(prompt:GetAttribute("Allowed") or "")
            if table.find(string.split(allowed, ","), tostring(LocalPlayer.UserId)) == nil then
                return true
            end
        end
        return false
    end

    local function getPromptFullText(prompt, fallbackPart)
        if not prompt then
            return ""
        end
        local interactTxt = tostring(prompt:GetAttribute("InteractText") or "")
        local actTxt = tostring(prompt.ActionText or "")
        local objTxt = tostring(prompt.ObjectText or "")
        local pName = tostring(prompt.Name or "")
        local partName = (fallbackPart and fallbackPart.Name) or (prompt.Parent and prompt.Parent.Name) or ""
        local ancModel = prompt:FindFirstAncestorOfClass("Model")
        local modelName = (ancModel and ancModel ~= workspace and ancModel.Name ~= "Map") and ancModel.Name or ""
        return (interactTxt .. " " .. actTxt .. " " .. objTxt .. " " .. pName .. " " .. partName .. " " .. modelName)
    end

    local function canAttemptTrigger(inst, maxTries)
        local rec = triggerAttempts[inst]
        if not rec then
            return true
        end
        if maxTries ~= nil and rec.count >= maxTries then
            return false
        end
        return (os.clock() - rec.lastAt) >= getPromptCooldown()
    end

    -- Boss Doors / Gates / CaveMouth / BountyBoard / Levers NEVER permanently lock out; cooldown-based retries only!
    local function canAttemptBossTrigger(inst)
        local rec = triggerAttempts[inst]
        if not rec then
            return true
        end
        return (os.clock() - rec.lastAt) >= math.max(getPromptCooldown(), 1.25)
    end

    -- ONLY increment attempt count AFTER reaching interaction range and firing!
    local function markTriggerAttempt(inst, cooldownOnly)
        if not inst then return end
        local rec = triggerAttempts[inst]
        if not rec then
            triggerAttempts[inst] = { count = cooldownOnly and 0 or 1, lastAt = os.clock() }
        else
            if not cooldownOnly then
                rec.count = rec.count + 1
            end
            rec.lastAt = os.clock()
        end
    end

    -- Out-of-range / interrupted walks record lastAt cooldown ONLY without incrementing count!
    local function markOutOfRangeCooldown(inst)
        if not inst then return end
        local rec = triggerAttempts[inst]
        if not rec then
            triggerAttempts[inst] = { count = 0, lastAt = os.clock() }
        else
            rec.lastAt = os.clock()
        end
    end

    local function isAnyGatherMinigameOpen()
        if UI.Gather and UI.Gather.StrikeVein then
            return true
        end
        if InteractableHandler and type(InteractableHandler.Interactables) == "table" then
            for _, obj in pairs(InteractableHandler.Interactables) do
                if type(obj) == "table" and obj.Name == "Feat" then
                    if obj.Game and not obj.Game.Over then
                        return true
                    end
                end
            end
        end
        return false
    end

    local function isForesightStateActive()
        local foresight = UI and UI.Foresight
        local fState = (type(foresight) == "table") and foresight.State or nil
        if type(fState) ~= "table" or fState.Id == nil then
            return false
        end
        local serverNow = workspace:GetServerTimeNow()
        if fState.Stage == "Dial" and not fState.Pressed then
            local fStart = tonumber(fState.Start)
            local fPeriod = tonumber(fState.Period) or 1.5
            if fStart and serverNow <= (fStart + math.max(fPeriod, 0.2) * 2.5 + 1.5) then
                return true
            end
        elseif fState.Stage == "Eye" and not fState.Sent then
            local snapAt = tonumber(fState.SnapAt)
            if not snapAt or serverNow <= (snapAt + 2.5) then
                return true
            end
        end
        return false
    end

    -- ========================================================================
    -- BOSS RUN-PHASE HAZARD ENGINE (DON'T MOVE FREEZE, JUMP CUES & FLOOR DODGE)
    -- Reads verified Grimwilds banners (`EventBanner`, `WaveBanner`, `TurnHerald`,
    -- `EncounterNote` under PlayerGui) + guarded unverified attributes/hazard zones.
    -- Strictly no character tweening, no noclip, no anchoring, and no CoreGui reads!
    -- ========================================================================
    local lastBossJumpAt = 0
    local BOSS_FREEZE_PATTERNS = {
        "don't move", "dont move", "do not move", "stand still", "hold still",
        "stay still", "freeze", "don't blink", "dont blink", "stop moving",
    }
    local BOSS_HAZARD_PART_KEYWORDS = {
        "tell", "vaelfx", "strikering", "poison", "acid", "venom", "hazard", "danger", "aoe", "telegraph",
        "sweep", "tail", "slam", "puddle", "pool", "mire", "toxic",
        "warning", "strikezone", "killzone", "gaze", "hazardring", "poisonring",
    }

    local function classifyBossCueText(rawText)
        if type(rawText) ~= "string" or rawText == "" then
            return nil
        end
        local clean = rawText:gsub("<[^>]+>", " "):gsub("[^%w%s']", " "):lower():gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
        if clean == "" or #clean > 140 then
            return nil
        end
        for _, pat in ipairs(BOSS_FREEZE_PATTERNS) do
            if clean:find(pat, 1, true) then
                return "FREEZE"
            end
        end
        if clean == "jump" or clean == "jump space" or clean:find("%f[%a]jump%f[%A]") or clean:find("jump over", 1, true) then
            return "JUMP"
        end
        if clean:find("pull the stone", 1, true) or clean:find("pull the chain", 1, true) then
            return "PULL_STONE"
        end
        return nil
    end

    local function detectBossRunPhaseCue()
        if not Config.AutoBossDodge then
            return nil, nil
        end
        local okRP, inRP = pcall(UI.InRunPhase, UI)
        local hasLiveBossArena = (workspace:FindFirstChild("CrownFX") ~= nil)
            or (workspace:FindFirstChild("LightFX") ~= nil)
            or (workspace:FindFirstChild("VaelFX") ~= nil)
            or (workspace:FindFirstChild("RootCrownArena") ~= nil)
        local bossActive = (okRP and inRP == true)
            or hasLiveBossArena
            or (GameFolder and GameFolder:GetAttribute("BossFight") == true)
        if not bossActive then
            return nil, nil
        end

        -- 1. Guarded GameFolder / Character attributes (UNVERIFIED live attribute names — safe nil fallbacks)
        local c = LocalPlayer.Character
        local freezeAttrNames = { "DontMove", "FreezePhase", "StandStill", "GazeFreeze", "PetrifyFreeze", "StoneGaze", "BossFreeze" }
        local jumpAttrNames = { "JumpCue", "TailSweepJump", "BossJump", "SweepJump" }
        for _, attr in ipairs(freezeAttrNames) do
            local gv = GameFolder and GameFolder:GetAttribute(attr)
            local cv = c and c:GetAttribute(attr)
            if gv == true or cv == true then
                return "FREEZE", "Attr:" .. attr
            end
        end
        for _, attr in ipairs(jumpAttrNames) do
            local gv = GameFolder and GameFolder:GetAttribute(attr)
            local cv = c and c:GetAttribute(attr)
            if gv == true or cv == true then
                return "JUMP", "Attr:" .. attr
            end
        end

        -- 2. Verified Grimwilds Banner & Boss HUD Containers (`EventBanner`, `WaveBanner`, `TurnHerald`, `EncounterNote`, `CrownFX` GazeCue/Prompt, `LightFX` LastLightHud)
        local jumpFoundSrc = nil
        local function isGuiDescendantVisible(desc, stopAt)
            local cur = desc
            while cur and cur ~= stopAt do
                if cur:IsA("GuiObject") and not cur.Visible then
                    return false
                end
                cur = cur.Parent
            end
            return true
        end
        local function scanGuiContainer(container, tag)
            if not (container and container.Parent) then
                return nil
            end
            if container:IsA("GuiObject") and not container.Visible then
                return nil
            end
            if container:IsA("ScreenGui") and not container.Enabled then
                return nil
            end
            for _, desc in ipairs(container:GetDescendants()) do
                if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" and desc.TextTransparency < 0.92 and isGuiDescendantVisible(desc, container) then
                    local mode = classifyBossCueText(desc.Text)
                    if mode == "FREEZE" then
                        return "FREEZE"
                    elseif mode == "JUMP" and not jumpFoundSrc then
                        jumpFoundSrc = tag
                    end
                end
            end
            return nil
        end

        local gameUi = UI and UI.MainUI and UI.MainUI:FindFirstChild("UI") and UI.MainUI.UI:FindFirstChild("Game")
        if gameUi then
            for _, bannerName in ipairs({ "EventBanner", "WaveBanner", "TurnHerald", "EncounterNote" }) do
                local b = gameUi:FindFirstChild(bannerName)
                if b and scanGuiContainer(b, bannerName) == "FREEZE" then
                    return "FREEZE", bannerName
                end
            end
        end

        -- 3. During active RunPhase or live CrownFX/LightFX boss arena, inspect visible PlayerGui ScreenGuis (NEVER CoreGui/gethui!)
        if (okRP and inRP == true) or hasLiveBossArena then
            local pGui = LocalPlayer:FindFirstChildOfClass("PlayerGui")
            if pGui then
                for _, sg in ipairs(pGui:GetChildren()) do
                    if sg:IsA("ScreenGui") and sg.Enabled and sg ~= UI.MainUI
                        and sg.Name ~= "Chat" and sg.Name ~= "BubbleChat" and sg.Name ~= "Freecam"
                        and sg.Name ~= "TopbarPlus" and sg.Name ~= "Backpack" and sg.Name ~= "PlayerList"
                    then
                        if scanGuiContainer(sg, sg.Name) == "FREEZE" then
                            return "FREEZE", sg.Name
                        end
                    end
                end
            end
        end

        if jumpFoundSrc then
            return "JUMP", jumpFoundSrc
        end
        return nil, nil
    end

    local function enforceBossFreezeHold(char)
        if type(ActiveMoveCleanup) == "function" then
            pcall(ActiveMoveCleanup)
        end
        setSprinting(false)
        local c = char or LocalPlayer.Character
        local hrp = c and c:FindFirstChild("HumanoidRootPart")
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        if hum and hrp then
            pcall(function()
                hum:MoveTo(hrp.Position)
                hum:Move(Vector3.zero, false)
            end)
        end
    end

    local function triggerSafeBossJump(char)
        local now = os.clock()
        -- Short 0.45s cooldown handles Undercoil's rapid back-to-back tail sweeps without spamming!
        if (now - lastBossJumpAt) < 0.45 then
            return false
        end
        local c = char or LocalPlayer.Character
        local hum = c and c:FindFirstChildOfClass("Humanoid")
        if not (hum and hum.Health > 0) then
            return false
        end
        local state = hum:GetState()
        if state == Enum.HumanoidStateType.Freefall or state == Enum.HumanoidStateType.Jumping then
            return false
        end
        lastBossJumpAt = now
        pcall(function()
            hum.Jump = true
        end)
        return true
    end

    local function collectActiveHazardZones(hrp)
        local zones = {}
        if not (Config.AutoBossDodge and hrp and hrp.Parent) then
            return zones
        end
        local hrpPos = hrp.Position

        -- Verified from `UnderFX.LightFX`: golden `Well1..N` rings in `workspace.RootCrownArena.LastLight`
        -- (`Done ~= true` and `Snuffed ~= true`, RGB(255,214,120)) are SAFE objective wells to stand IN, not hazards!
        local activeLightWells = {}
        local lightArena = workspace:FindFirstChild("RootCrownArena")
        local lastLightModel = lightArena and lightArena:FindFirstChild("LastLight")
        if lastLightModel then
            for _, child in ipairs(lastLightModel:GetChildren()) do
                if child:IsA("BasePart") and child.Name:match("^Well%d+$")
                    and child:GetAttribute("Done") ~= true
                    and child:GetAttribute("Snuffed") ~= true
                then
                    table.insert(activeLightWells, child)
                end
            end
        end

        local function considerPart(part, isFxFolder, isLightFx)
            if not (part:IsA("BasePart") and part.Parent and part.Transparency < 0.94) then
                return
            end
            if part.Name == "InteractionPart" or part.Name == "HumanoidRootPart" or part.Name == "ChannelRing" then
                return
            end
            if isLightFx then
                -- Never treat golden Well rings or parts attached to active golden Wells as hazards!
                local col = part.Color
                if col.R > 0.85 and col.G > 0.70 then
                    return
                end
                for _, well in ipairs(activeLightWells) do
                    local dx = part.Position.X - well.Position.X
                    local dz = part.Position.Z - well.Position.Z
                    if (dx * dx + dz * dz) <= 36 then
                        return
                    end
                end
            end
            local isCyl = part:IsA("Part") and (part.Shape == Enum.PartType.Cylinder or part.Shape == Enum.PartType.Ball)
            local radius = (part:IsA("Part") and part.Shape == Enum.PartType.Cylinder)
                and (math.max(part.Size.Y, part.Size.Z) * 0.5)
                or (math.max(part.Size.X, part.Size.Z) * 0.5)
            -- Allow up to 46 studs inside boss FX folders (`CrownFX`/`LightFX`/`StormbreakFX`) so tail-sweep wedges
            -- are dodged by walking out of their exact Oriented Bounding Box (while still jumping on "Jump" cues!).
            local maxRadius = isFxFolder and 46 or 18
            if radius < 1.2 or radius > maxRadius then
                return
            end
            if math.abs(part.Position.Y - hrpPos.Y) > 10 then
                return
            end

            local lowName = part.Name:lower()
            local matched = false
            for _, kw in ipairs(BOSS_HAZARD_PART_KEYWORDS) do
                if lowName:find(kw, 1, true) then
                    matched = true
                    break
                end
            end
            if not matched and not part.CanCollide and (isFxFolder or part.Size.Y <= 4.5) and (part.Material == Enum.Material.Neon or part.Material == Enum.Material.SmoothPlastic) then
                -- Bright lime-green/yellow-green poison globules, puddles, impact rings, purple Vael rings, and danger red telegraphs
                local col = part.Color
                local isPoisonGreen = (col.G > 0.50 and col.G > (col.B * 1.15))
                local isDangerRed = (col.R > 0.65 and col.G < 0.40)
                local isVoidPurple = isFxFolder and (col.R > 0.45 and col.B > 0.65)
                if isPoisonGreen or isDangerRed or isVoidPurple then
                    matched = true
                end
            end
            if matched then
                if not isCyl then
                    table.insert(zones, {
                        Part = part,
                        IsBox = true,
                        CF = part.CFrame,
                        Pos = part.Position,
                        HalfX = part.Size.X * 0.5 + 1.8,
                        HalfZ = part.Size.Z * 0.5 + 1.8,
                        Radius = radius + 2.0,
                    })
                else
                    table.insert(zones, {
                        Part = part,
                        IsBox = false,
                        Pos = part.Position,
                        Radius = radius + 2.0,
                    })
                end
            end
        end

        local hasDedicatedBossFx = (workspace:FindFirstChild("CrownFX") ~= nil)
            or (workspace:FindFirstChild("LightFX") ~= nil)
            or (workspace:FindFirstChild("StormbreakFX") ~= nil)
        local hazardFolders = hasDedicatedBossFx
            and { "CrownFX", "LightFX", "StormbreakFX", "RootCrownArena", "IgnoreFolder", "Hazards", "Effects" }
            or { "CrownFX", "LightFX", "StormbreakFX", "RootCrownArena", "IgnoreFolder", "Hazards", "Effects", "Map" }
        for _, folderName in ipairs(hazardFolders) do
            local f = workspace:FindFirstChild(folderName)
            if f then
                local isFxFolder = (folderName == "CrownFX" or folderName == "LightFX" or folderName == "StormbreakFX")
                local isLightFx = (folderName == "LightFX")
                local scanned = 0
                for _, desc in ipairs(f:GetDescendants()) do
                    scanned = scanned + 1
                    if scanned > 1200 then break end
                    if desc:IsA("BasePart") then
                        considerPart(desc, isFxFolder, isLightFx)
                    end
                end
            end
        end
        return zones
    end

    local function isPosInsideHazard(pos, hazards)
        if not (typeof(pos) == "Vector3" and type(hazards) == "table" and #hazards > 0) then
            return false
        end
        for _, hz in ipairs(hazards) do
            if hz.IsBox and hz.CF then
                local rel = hz.CF:PointToObjectSpace(pos)
                if math.abs(rel.X) <= hz.HalfX and math.abs(rel.Z) <= hz.HalfZ then
                    return true
                end
            else
                local dx = pos.X - hz.Pos.X
                local dz = pos.Z - hz.Pos.Z
                if (dx * dx + dz * dz) <= (hz.Radius * hz.Radius) then
                    return true
                end
            end
        end
        return false
    end

    local safePosRayParams = RaycastParams.new()
    safePosRayParams.FilterType = Enum.RaycastFilterType.Exclude
    local safePosRayChar = nil

    local function findNearestSafePosition(char, hrpPos, hazards)
        if char ~= safePosRayChar then
            safePosRayChar = char
            safePosRayParams.FilterDescendantsInstances = char and { char } or {}
        end
        local rayParams = safePosRayParams

        for _, dist in ipairs({ 8, 14, 22, 30 }) do
            local bestPos = nil
            local bestClearance = -1
            for deg = 0, 330, 30 do
                local rad = math.rad(deg)
                local dirX, dirZ = math.cos(rad), math.sin(rad)
                local candXZ = Vector3.new(hrpPos.X + dirX * dist, hrpPos.Y, hrpPos.Z + dirZ * dist)
                if not isPosInsideHazard(candXZ, hazards) then
                    local floorHit = workspace:Raycast(Vector3.new(candXZ.X, hrpPos.Y + 6, candXZ.Z), Vector3.new(0, -18, 0), rayParams)
                    -- Edge-safety check: verify solid floor also exists 2.5 studs further out so we never step off the Crown arena into void!
                    local marginHit = floorHit and workspace:Raycast(Vector3.new(candXZ.X + dirX * 2.5, hrpPos.Y + 6, candXZ.Z + dirZ * 2.5), Vector3.new(0, -18, 0), rayParams)
                    if floorHit and floorHit.Instance and floorHit.Instance.CanCollide and marginHit and marginHit.Instance and marginHit.Instance.CanCollide then
                        local minClear = math.huge
                        for _, hz in ipairs(hazards) do
                            local d
                            if hz.IsBox and hz.CF then
                                local rel = hz.CF:PointToObjectSpace(candXZ)
                                d = math.max(math.abs(rel.X) - hz.HalfX, math.abs(rel.Z) - hz.HalfZ)
                            else
                                d = Vector3.new(candXZ.X - hz.Pos.X, 0, candXZ.Z - hz.Pos.Z).Magnitude - hz.Radius
                            end
                            if d < minClear then minClear = d end
                        end
                        if minClear > bestClearance then
                            bestClearance = minClear
                            bestPos = Vector3.new(candXZ.X, floorHit.Position.Y + 0.5, candXZ.Z)
                        end
                    end
                end
            end
            if bestPos then
                return bestPos
            end
        end
        return nil
    end

    local function isAnyBlockingMinigameActive(char)
        local c = char or LocalPlayer.Character
        if c and (c:GetAttribute("Carried") == true or c:GetAttribute("StruggleProgress") ~= nil or c:GetAttribute("SiegeSeat") ~= nil) then
            return true
        end
        if isForesightStateActive() then
            return true
        end
        if detectBossRunPhaseCue() == "FREEZE" then
            return true
        end
        return isAnyGatherMinigameOpen()
    end

    local function hasActiveHostileCombat()
        if ClientHandler.State ~= "Game" then
            return false
        end
        local okRP, inRP = pcall(UI.InRunPhase, UI)
        if okRP and inRP == true then
            return false
        end
        local folder = workspace:FindFirstChild("Enemies")
        if not folder then
            return false
        end
        for _, enemy in ipairs(folder:GetChildren()) do
            if (enemy:GetAttribute("Health") or 0) > 0
                and enemy:GetAttribute("Order") ~= nil
                and not enemy:GetAttribute("Dead")
                and not enemy:GetAttribute("Burrowed")
                and not enemy:GetAttribute("OffBoard")
            then
                return true
            end
        end
        return false
    end

    local function computeDistanceToTarget(hrpPos, targetPos)
        local dx = hrpPos.X - targetPos.X
        local dy = hrpPos.Y - targetPos.Y
        local dz = hrpPos.Z - targetPos.Z
        local flat = math.sqrt(dx * dx + dz * dz)
        -- Tall doors/gates often have centers 4-8 studs above floor height; use flat distance when on same floor
        if math.abs(dy) <= 9.0 then
            return flat
        end
        return math.sqrt(dx * dx + dy * dy + dz * dz)
    end

    -- Stand-Off Point Near Pillars/Obstacles:
    -- Offsets targetPos 2.5-3.5 studs toward player (testing radial angles if a narrow pillar blocks the front)
    -- and ground-checks with a downward raycast so the bot never walks dead-center into a pillar or post!
    local standPosRayParams = RaycastParams.new()
    standPosRayParams.FilterType = Enum.RaycastFilterType.Exclude

    local function computeWalkableStandPos(char, hrpPos, targetPos, stopDist, watchInst)
        local rayParams = standPosRayParams
        local ignore = {}
        if char then table.insert(ignore, char) end
        if typeof(watchInst) == "Instance" then table.insert(ignore, watchInst) end
        rayParams.FilterDescendantsInstances = ignore

        local desiredStandBack = math.clamp((tonumber(stopDist) or 6) * 0.48, 2.5, 3.5)
        local flatToPlayer = Vector3.new(hrpPos.X - targetPos.X, 0, hrpPos.Z - targetPos.Z)
        local baseDir = (flatToPlayer.Magnitude > 0.25) and flatToPlayer.Unit or Vector3.new(0, 0, 1)

        local testAnglesDeg = { 0, 35, -35, 70, -70, 110, -110 }
        local chosenXZ = targetPos + (baseDir * desiredStandBack)

        for _, deg in ipairs(testAnglesDeg) do
            local rad = math.rad(deg)
            local cosA, sinA = math.cos(rad), math.sin(rad)
            local rotDir = Vector3.new(
                baseDir.X * cosA - baseDir.Z * sinA,
                0,
                baseDir.X * sinA + baseDir.Z * cosA
            )
            local candXZ = Vector3.new(
                targetPos.X + rotDir.X * desiredStandBack,
                hrpPos.Y,
                targetPos.Z + rotDir.Z * desiredStandBack
            )

            -- Check that no solid pillar/wall sits directly on the stand-off spot
            local chestOrigin = Vector3.new(targetPos.X, math.max(hrpPos.Y, targetPos.Y), targetPos.Z)
            local sideCheck = workspace:Raycast(chestOrigin, Vector3.new(rotDir.X, 0, rotDir.Z) * (desiredStandBack + 0.8), rayParams)
            local blockedByPillar = (sideCheck ~= nil and sideCheck.Instance ~= nil and sideCheck.Instance.CanCollide)

            local groundOrigin = Vector3.new(candXZ.X, math.max(targetPos.Y, hrpPos.Y) + 6.0, candXZ.Z)
            local floorHit = workspace:Raycast(groundOrigin, Vector3.new(0, -24.0, 0), rayParams)

            if not blockedByPillar and floorHit then
                return Vector3.new(candXZ.X, floorHit.Position.Y + 0.5, candXZ.Z)
            elseif deg == 0 and floorHit then
                chosenXZ = Vector3.new(candXZ.X, floorHit.Position.Y + 0.5, candXZ.Z)
            end
        end

        return Vector3.new(chosenXZ.X, chosenXZ.Y or hrpPos.Y, chosenXZ.Z)
    end

    local function clickToMoveToTarget(targetPos, stopDist, timeoutSec, watchInst, allowedStates)
        if not Config.ClickToMoveFallback then
            return false
        end
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local hum = char and char:FindFirstChildOfClass("Humanoid")
        if not (char and hrp and hum and hum.Health > 0 and typeof(targetPos) == "Vector3") then
            return false
        end

        local effectiveStop = math.max(tonumber(stopDist) or 6, 4.5)
        if computeDistanceToTarget(hrp.Position, targetPos) <= effectiveStop then
            return true
        end

        local okStartRP, startRPVal = pcall(UI.InRunPhase, UI)
        local startedInRunPhase = (okStartRP and startRPVal == true)

        local walkGoal = computeWalkableStandPos(char, hrp.Position, targetPos, effectiveStop, watchInst)
        local deadline = os.clock() + math.clamp(tonumber(timeoutSec) or 15, 3, 35)

        local stopped = false
        local function stopAllMovement()
            if stopped then return end
            stopped = true
            setSprinting(false)
            callWithIdentity(GAME_SCRIPT_IDENTITY, function()
                pcall(function()
                    if ClickToMoveController and type(ClickToMoveController.CleanupPath) == "function" then
                        ClickToMoveController:CleanupPath()
                    end
                end)
            end)
            pcall(function()
                if hum and hum.Parent and hrp and hrp.Parent then
                    hum:MoveTo(hrp.Position)
                    hum:Move(Vector3.zero, false)
                end
            end)
            if ActiveMoveCleanup == stopAllMovement then
                ActiveMoveCleanup = nil
            end
        end
        ActiveMoveCleanup = stopAllMovement

        local lastSprintSyncAt = 0
        local function syncSprintWhileMoving()
            local now = os.clock()
            if not Config.AutoSprint or isStrictStealthCrouchNeeded() then
                setSprinting(false)
                return
            end
            if (now - lastSprintSyncAt) >= 0.30 and char:GetAttribute("Sprinting") ~= true then
                lastSprintSyncAt = now
                setSprinting(true)
            end
        end

        local function shouldAbort()
            if not Running or not Config.Enabled or not Config.ClickToMoveFallback then
                return true
            end
            if not (char.Parent and hrp.Parent and hum.Parent and hum.Health > 0) then
                return true
            end
            if watchInst ~= nil and not watchInst.Parent then
                return true
            end
            if isAnyBlockingMinigameActive(char) then
                return true
            end
            local st = ClientHandler.State
            if st == "Voting" or st == "Event" or st == "Loading" then
                return true
            end
            local okRP, inRP = pcall(UI.InRunPhase, UI)
            local nowInRunPhase = (okRP and inRP == true)
            if nowInRunPhase ~= startedInRunPhase then
                -- Instant abort if UI:InRunPhase() starts mid-walk (or ends during a RunPhase lever walk)
                return true
            end
            if hasActiveHostileCombat() then
                return true
            end
            if allowedStates and not allowedStates[st] and not nowInRunPhase then
                return true
            end
            return false
        end

        -- Rolling 0.35s horizontal (X, Z) sampler: returns true if displacement over 1.4s is < 1.5 studs!
        local function makeAntiStuckSampler(initialPos)
            local samples = { { t = os.clock(), x = initialPos.X, z = initialPos.Z } }
            local lastSampleAt = samples[1].t
            return function(curPos)
                local now = os.clock()
                if (now - lastSampleAt) < 0.35 then
                    return false
                end
                lastSampleAt = now
                table.insert(samples, { t = now, x = curPos.X, z = curPos.Z })
                while #samples > 1 and (now - samples[1].t) > 1.75 do
                    table.remove(samples, 1)
                end
                local oldest = samples[1]
                if (now - oldest.t) >= 1.40 then
                    local dx = curPos.X - oldest.x
                    local dz = curPos.Z - oldest.z
                    if math.sqrt(dx * dx + dz * dz) < 1.5 then
                        samples = { { t = now, x = curPos.X, z = curPos.Z } }
                        return true
                    end
                end
                return false
            end
        end

        -- Ensure PlayerControls are enabled if the game unlocked free-roam movement
        pcall(function()
            if PlayerControls and not PlayerControls.controlsEnabled and type(PlayerControls.Enable) == "function" then
                PlayerControls:Enable(true)
            end
        end)

        -- Activate native game sprint at start of walk (if AutoSprint is ON & not stealth-crouching)
        setSprinting(true)

        -- 1. PRIMARY: Roblox Native ClickToMoveController:MoveTo(walkGoal, false, false) under GAME_SCRIPT_IDENTITY
        local ctmStarted = false
        local function startNativeClickToMove(goalVec)
            if not (ClickToMoveController and type(ClickToMoveController.MoveTo) == "function") then
                return false
            end
            local startedOk = false
            callWithIdentity(GAME_SCRIPT_IDENTITY, function()
                pcall(function()
                    if type(ClickToMoveController.SetShowPath) == "function" then
                        ClickToMoveController:SetShowPath(false)
                    end
                    if type(ClickToMoveController.SetFailureAnimationEnabled) == "function" then
                        ClickToMoveController:SetFailureAnimationEnabled(false)
                    end
                end)
                local okM1, r1 = pcall(ClickToMoveController.MoveTo, ClickToMoveController, goalVec, false, false)
                if okM1 and r1 == true then
                    startedOk = true
                    return
                end
                local okM2, r2 = pcall(ClickToMoveController.MoveTo, ClickToMoveController, goalVec, false, true)
                startedOk = (okM2 and r2 == true)
            end)
            return startedOk
        end

        ctmStarted = startNativeClickToMove(walkGoal)

        local reached = false
        if ctmStarted then
            local checkStuck = makeAntiStuckSampler(hrp.Position)
            local ctmStuckRetries = 0
            while os.clock() < deadline do
                if shouldAbort() then
                    stopAllMovement()
                    return isAnyBlockingMinigameActive(char) or computeDistanceToTarget(hrp.Position, targetPos) <= (effectiveStop + 1.5)
                end
                if computeDistanceToTarget(hrp.Position, targetPos) <= effectiveStop then
                    reached = true
                    break
                end

                syncSprintWhileMoving()

                if checkStuck(hrp.Position) then
                    -- Anti-Stuck: < 1.5 studs over 1.4s -> Jump + recompute ClickToMove once, then hand off to Pillar-Avoiding PathfindingService!
                    hum.Jump = true
                    callWithIdentity(GAME_SCRIPT_IDENTITY, function()
                        pcall(function()
                            if ClickToMoveController.CleanupPath then
                                ClickToMoveController:CleanupPath()
                            end
                        end)
                    end)
                    if ctmStuckRetries < 1 then
                        ctmStuckRetries = ctmStuckRetries + 1
                        walkGoal = computeWalkableStandPos(char, hrp.Position, targetPos, effectiveStop, watchInst)
                        checkStuck = makeAntiStuckSampler(hrp.Position)
                        if not startNativeClickToMove(walkGoal) then
                            break
                        end
                    else
                        break
                    end
                end
                task.wait(0.06)
            end
        end

        -- 2. FALLBACK / PILLAR AVOIDER: PathfindingService:CreatePath (AgentRadius = 3.0, AgentHeight = 5.5) + Humanoid:MoveTo
        local pathRecomputes = 0
        while not reached and os.clock() < deadline and not shouldAbort() and pathRecomputes < 4 do
            pathRecomputes = pathRecomputes + 1
            walkGoal = computeWalkableStandPos(char, hrp.Position, targetPos, effectiveStop, watchInst)

            local waypoints = nil
            local allowClimb = (GameFolder and GameFolder:GetAttribute("GatherKind") == "Stormbreak")
            for _, agentCfg in ipairs({
                { AgentRadius = 3.0, AgentHeight = 5.5, AgentCanJump = true, AgentCanClimb = allowClimb },
                { AgentRadius = 1.75, AgentHeight = 5.0, AgentCanJump = true, AgentCanClimb = allowClimb }, -- Narrow cave bridge/doorway fallback
            }) do
                local okPath, pathObj = pcall(function()
                    return PathfindingService:CreatePath(agentCfg)
                end)
                if okPath and pathObj then
                    local okComp = pcall(pathObj.ComputeAsync, pathObj, hrp.Position, walkGoal)
                    if okComp and pathObj.Status == Enum.PathStatus.Success then
                        local okWp, wps = pcall(pathObj.GetWaypoints, pathObj)
                        if okWp and type(wps) == "table" and #wps > 1 then
                            waypoints = wps
                            break
                        end
                    end
                end
            end

            local stuckRecomputeNeeded = false
            local checkStuck = makeAntiStuckSampler(hrp.Position)

            if waypoints then
                for idx = 2, #waypoints do
                    if os.clock() >= deadline or shouldAbort() then
                        break
                    end
                    if computeDistanceToTarget(hrp.Position, targetPos) <= effectiveStop then
                        reached = true
                        break
                    end
                    local wp = waypoints[idx]
                    if wp.Action == Enum.PathWaypointAction.Jump then
                        hum.Jump = true
                    end
                    hum:MoveTo(wp.Position)
                    local wpDeadline = math.min(deadline, os.clock() + 2.4)
                    while os.clock() < wpDeadline do
                        if shouldAbort() then break end
                        if computeDistanceToTarget(hrp.Position, targetPos) <= effectiveStop then
                            reached = true
                            break
                        end
                        syncSprintWhileMoving()
                        local flatWp = Vector3.new(hrp.Position.X - wp.Position.X, 0, hrp.Position.Z - wp.Position.Z).Magnitude
                        if flatWp <= 3.6 then
                            break
                        end
                        if checkStuck(hrp.Position) then
                            hum.Jump = true
                            stuckRecomputeNeeded = true
                            break
                        end
                        task.wait(0.06)
                    end
                    if reached or stuckRecomputeNeeded then break end
                end
                if not stuckRecomputeNeeded then
                    break
                end
            else
                -- Direct Humanoid:MoveTo fallback when custom mesh floor has no baked NavMesh
                local nextRefresh = 0
                while os.clock() < deadline do
                    if shouldAbort() then break end
                    if computeDistanceToTarget(hrp.Position, targetPos) <= effectiveStop then
                        reached = true
                        break
                    end
                    syncSprintWhileMoving()
                    if checkStuck(hrp.Position) then
                        hum.Jump = true
                        walkGoal = computeWalkableStandPos(char, hrp.Position, targetPos, effectiveStop, watchInst)
                        nextRefresh = 0
                    end
                    local now = os.clock()
                    if now >= nextRefresh then
                        nextRefresh = now + 0.55
                        hum:MoveTo(walkGoal)
                    end
                    task.wait(0.06)
                end
                break
            end
        end

        stopAllMovement()
        return reached or computeDistanceToTarget(hrp.Position, targetPos) <= (effectiveStop + 1.5)
    end

    -- ========================================================================
    -- UNIFIED REMOTE-FIRST + CLICK-TO-MOVE + INSTANT PROMPT PIPELINE
    -- ========================================================================
    local function resolvePromptBasePart(prompt, fallbackModel)
        if fallbackModel and fallbackModel.Parent and prompt == nil then
            local intPart = fallbackModel:FindFirstChild("InteractionPart")
            if intPart and intPart:IsA("BasePart") then
                return intPart
            end
        end
        if prompt and prompt.Parent then
            if prompt.Parent:IsA("BasePart") then
                return prompt.Parent
            elseif prompt.Parent:IsA("Attachment") and prompt.Parent.Parent and prompt.Parent.Parent:IsA("BasePart") then
                return prompt.Parent.Parent
            end
            local anc = prompt:FindFirstAncestorWhichIsA("BasePart")
            if anc then
                return anc
            end
        end
        if fallbackModel and fallbackModel.Parent then
            return fallbackModel:FindFirstChild("InteractionPart")
                or fallbackModel.PrimaryPart
                or fallbackModel:FindFirstChildWhichIsA("BasePart", true)
        end
        return nil
    end

    local function resolveTargetPositionAndStopDist(model, explicitPrompt)
        local part = resolvePromptBasePart(explicitPrompt, model)
        local targetPos = nil
        if explicitPrompt and explicitPrompt.Parent and explicitPrompt.Parent:IsA("Attachment") then
            targetPos = explicitPrompt.Parent.WorldPosition
        elseif part and part.Parent then
            targetPos = part.Position
        elseif model and model.Parent and model:IsA("PVInstance") then
            local okPiv, piv = pcall(model.GetPivot, model)
            if okPiv and typeof(piv) == "CFrame" then
                targetPos = piv.Position
            end
        end

        local prompt = explicitPrompt
            or (model and model.Parent and model:FindFirstChildWhichIsA("ProximityPrompt", true))
            or (part and part.Parent and part:FindFirstChildWhichIsA("ProximityPrompt", true))

        local modelRange = model and tonumber(model:GetAttribute("InteractionRange"))
        local promptUseRange = prompt and tonumber(prompt:GetAttribute("UseRange"))
        local promptMaxDist = prompt and tonumber(prompt.MaxActivationDistance)
        if promptMaxDist and (promptMaxDist > 14 or promptMaxDist <= 0) then
            promptMaxDist = 10
        end
        local rawRange = modelRange or promptMaxDist or 10
        if promptUseRange and promptUseRange > 0 and promptUseRange < rawRange then
            rawRange = promptUseRange
        end
        if rawRange > 14 or rawRange <= 0 then
            rawRange = 10
        end
        local stopDist = math.max(rawRange - 2, 5.5)
        return part, targetPos, prompt, stopDist
    end

    -- Instant ProximityPrompt Trigger (HoldDuration = 0, Enabled = true, RequiresLineOfSight = false)
    local function fireInstantProximityPrompt(prompt)
        if not (prompt and prompt.Parent) then
            return false
        end
        pcall(function()
            prompt.HoldDuration = 0
            prompt.Enabled = true
            prompt.RequiresLineOfSight = false
            if prompt.MaxActivationDistance > 14 then
                prompt.MaxActivationDistance = 10
            end
        end)
        pcall(prompt.InputHoldBegin, prompt)
        task.wait()
        pcall(prompt.InputHoldEnd, prompt)
        callWithIdentity(EXECUTOR_IDENTITY, function()
            if type(fireproximityprompt) == "function" then
                pcall(fireproximityprompt, prompt)
            end
        end)
        return true
    end

    -- Direct Instant Prompt + Remote Interaction (returns serverAccepted, firedAnyPrompt)
    local function triggerModelAndPromptsInstant(model, explicitPrompt, firePromptsNow)
        local firedAny = false
        local ihObj = model and InteractableHandler and InteractableHandler.Interactables and InteractableHandler.Interactables[model]

        -- 1. Safe Lure-Cut on Forage traps first (prevents getting lunged!)
        if model and model.Parent and model.Name == "Forage" and ihObj and (ihObj.CutPrompt ~= nil or ihObj.LureLoop ~= nil) then
            if firePromptsNow and ihObj.CutPrompt then
                fireInstantProximityPrompt(ihObj.CutPrompt)
            end
            local okCut, cutRes = invokeWithTimeout(InteractRequest, 4.5, "Interact", model, "Cut")
            if okCut and cutRes then
                return true, true
            end
        end

        -- 2. Collect & instant-fire ProximityPrompts when requested (in range)
        if firePromptsNow then
            local promptsToFire = {}
            local seenPrompts = {}
            local function addPrompt(p)
                if p and typeof(p) == "Instance" and p:IsA("ProximityPrompt") and p.Parent and not seenPrompts[p] then
                    seenPrompts[p] = true
                    table.insert(promptsToFire, p)
                end
            end

            addPrompt(explicitPrompt)
            if ihObj and ihObj.Prompt then
                addPrompt(ihObj.Prompt)
            end
            if model and model.Parent then
                for _, desc in ipairs(model:GetDescendants()) do
                    if desc:IsA("ProximityPrompt") and (ihObj == nil or desc ~= ihObj.CutPrompt) then
                        addPrompt(desc)
                    end
                end
            end

            for _, p in ipairs(promptsToFire) do
                if fireInstantProximityPrompt(p) then
                    firedAny = true
                end
            end
        end

        -- 3. Direct InteractRequest:InvokeServer("Interact", model) + InteractableHandler hook (Timeout-Safe)
        if model and model.Parent and model:FindFirstChild("InteractionPart") then
            local okInv, invRes = invokeWithTimeout(InteractRequest, 4.5, "Interact", model)
            if okInv and invRes then
                if ihObj and type(ihObj.Interact) == "function" then
                    pcall(ihObj.Interact, ihObj)
                end
                return true, true
            end
        end

        return false, firedAny
    end

    -- Unified Central Interaction Pipeline:
    -- Step 1 (Remote-First) -> Step 2 (Click-to-Move Walk) -> Step 3 (In-Range Attempt Count + Instant Prompt & Remote Fire)
    local function moveAndInteract(model, explicitPrompt, opts)
        opts = opts or {}
        if not Config.InstantRemotePrompts and not Config.ClickToMoveFallback then
            return false
        end

        local attemptKey = opts.AttemptKey or model or explicitPrompt
        local cooldownOnly = (opts.CooldownOnly == true)
        local isBossTarget = (opts.IsBoss == true)
        local stateBefore = ClientHandler.State
        local leaveBefore = LocalPlayer:GetAttribute("GatherLeaving")

        local part, targetPos, prompt, stopDist = resolveTargetPositionAndStopDist(model, explicitPrompt)
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local startInRange = (hrp and targetPos) and (computeDistanceToTarget(hrp.Position, targetPos) <= (stopDist + 2.0)) or false

        local isCaveMouth = (model ~= nil and model.Name == "CaveMouth")
        local expectedCaveLeaving = isCaveMouth and ((model:GetAttribute("Exit") == "Gate") and "Gate" or true) or nil

        local function isCaveMouthAlreadyArmed()
            if not isCaveMouth then
                return false
            end
            local curLeave = LocalPlayer:GetAttribute("GatherLeaving")
            return (curLeave ~= nil and curLeave ~= false) and (curLeave == expectedCaveLeaving or curLeave ~= leaveBefore)
        end

        -- Never re-trigger CaveMouth if GatherLeaving is already armed (prevents toggling exit OFF!)
        if isCaveMouthAlreadyArmed() then
            return true
        end

        local function isInteractionSatisfied()
            if type(opts.CheckDone) == "function" and opts.CheckDone() then
                return true
            end
            if isAnyBlockingMinigameActive(LocalPlayer.Character)
                or ClientHandler.State ~= stateBefore
                or hasActiveHostileCombat()
            then
                return true
            end
            if model and (not model.Parent or hasBlockedNodeAttr(model)) then
                return true
            end
            if explicitPrompt and (not explicitPrompt.Parent or explicitPrompt:GetAttribute("Broken") == true) then
                return true
            end
            if isCaveMouthAlreadyArmed() then
                return true
            end
            return false
        end

        -- STEP 1: Remote-First Check (Zero Walking When Server Accepts Remotely or Already In Range!)
        if Config.InstantRemotePrompts then
            local acceptedRemote = false
            if type(opts.RemoteProbe) == "function" then
                local okProbe, probeRes = pcall(opts.RemoteProbe)
                acceptedRemote = (okProbe and probeRes == true)
            else
                acceptedRemote = triggerModelAndPromptsInstant(model, prompt, startInRange)
            end

            if acceptedRemote then
                if startInRange then
                    markTriggerAttempt(attemptKey, cooldownOnly)
                else
                    markOutOfRangeCooldown(attemptKey)
                end
                return true
            end

            task.wait(0.06)
            if isInteractionSatisfied() then
                if startInRange then
                    markTriggerAttempt(attemptKey, cooldownOnly)
                else
                    markOutOfRangeCooldown(attemptKey)
                end
                return true
            end
        end

        -- STEP 2: Native Click-to-Move Walk Into Required Range
        char = LocalPlayer.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        part, targetPos, prompt, stopDist = resolveTargetPositionAndStopDist(model, explicitPrompt)

        if not (hrp and targetPos) then
            markOutOfRangeCooldown(attemptKey)
            return false
        end

        local labelStr = tostring(opts.Label or (model and model.Name) or (part and part.Name) or "Target")
        if computeDistanceToTarget(hrp.Position, targetPos) > stopDist then
            if not Config.ClickToMoveFallback then
                markOutOfRangeCooldown(attemptKey)
                return false
            end
            setStatus((isBossTarget and "Walking to Boss Door: " or "Walking to ") .. labelStr)
            local walkTimeout = tonumber(opts.Timeout) or (cooldownOnly and 25 or 15)
            clickToMoveToTarget(targetPos, stopDist, walkTimeout, model or part, opts.AllowedStates)
        end

        if isInteractionSatisfied() then
            return true
        end

        -- STEP 3: Verify In-Range -> Increment Attempt Count -> Instant Prompt + Remote Fire!
        char = LocalPlayer.Character
        hrp = char and char:FindFirstChild("HumanoidRootPart")
        part, targetPos, prompt, stopDist = resolveTargetPositionAndStopDist(model, explicitPrompt)

        if not (hrp and targetPos) or computeDistanceToTarget(hrp.Position, targetPos) > (stopDist + 2.5) then
            -- Never increment triggerAttempts.count when walk aborted/timed out before reaching range!
            markOutOfRangeCooldown(attemptKey)
            return false
        end

        -- Guard CaveMouth one more time right before firing in-range so a late GatherLeaving sync never toggles it OFF
        if isCaveMouthAlreadyArmed() then
            return true
        end

        -- Character is confirmed in range: now record the attempt!
        markTriggerAttempt(attemptKey, cooldownOnly)
        setStatus((isBossTarget and "Activating Boss Door: " or "Interacting: ") .. labelStr)

        local acceptedAfter, firedAfter = triggerModelAndPromptsInstant(model, prompt, true)
        local customAfter = false
        if type(opts.OnInRange) == "function" then
            local okInRange, resInRange = pcall(opts.OnInRange)
            customAfter = (okInRange and resInRange == true)
        end

        return acceptedAfter or firedAfter or customAfter or isInteractionSatisfied()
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

    local function getStormslingerBisTier(itemData)
        if type(itemData) ~= "table" then
            return 0
        end
        local nameLow = tostring(itemData.ItemName or itemData.Name or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
        if nameLow == "" then
            return 0
        end
        -- Explicitly exclude Courier's Charm ("Courier's Last Round") per Stormslinger build
        if nameLow:find("courier", 1, true) and nameLow:find("last round", 1, true) then
            return 0
        end
        -- Primary BiS (Tier 100)
        if nameLow == "nightshade drop" or nameLow:find("nightshade earring", 1, true)
            or nameLow == "stormglass coat" or nameLow == "stormglass stetson"
            or (nameLow:find("stormglass", 1, true) and not nameLow:find("flintlock", 1, true) and itemData.IsEquipment)
            or nameLow == "hollowheart charm"
            or nameLow == "delver's treads" or nameLow:find("deepdelver", 1, true)
            or nameLow == "emerald ring"
            or nameLow == "orebore flintlocks" or nameLow == "grizzlebore flintlocks"
            or nameLow == "plunderer's purse" or nameLow == "orehide girdle" or nameLow == "leechhide girdle"
            or nameLow == "highwayman's cape"
        then
            return 100
        end
        -- Secondary BiS / DPS Alts (Tier 70)
        if nameLow == "courier's duster" or nameLow == "courier's stetson"
            or nameLow == "wyrmtooth charm" or nameLow == "murkwyrm's tooth" or nameLow:find("murkwyrm charm", 1, true)
            or nameLow == "stormglass flintlocks"
        then
            return 70
        end
        return 0
    end

    local function evaluateGearUpgradeGain(candData, cmp, profile, isCraftEval)
        if type(cmp) ~= "table" then
            return -999
        end
        local baseGain = (cmp.Current == nil) and 100 or computeWeightedDeltas(cmp.Deltas, profile)
        if getCurrentClassName() ~= "Stormslinger" then
            return baseGain
        end

        local candTier = getStormslingerBisTier(candData)
        local curData = nil
        if type(cmp.Current) == "table" then
            curData = (cmp.Current.ItemId and ItemsData[cmp.Current.ItemId]) or cmp.Current
        end
        local curTier = getStormslingerBisTier(curData)

        -- Never overwrite an equipped Stormslinger BiS piece with a non-BiS / lower-tier piece
        if curTier > candTier then
            return -999
        end
        -- Strongly prioritize crafting & equipping Stormslinger BiS pieces first!
        if candTier > curTier then
            return 500 + (candTier * 10) + math.max(0, baseGain)
        end
        -- Don't waste materials re-crafting the exact same BiS piece already equipped in that slot
        if isCraftEval and candTier > 0 and curData then
            local cName = tostring(candData.ItemName or candData.Name or ""):lower()
            local eName = tostring(curData.ItemName or curData.Name or ""):lower()
            if cName ~= "" and cName == eName and baseGain <= 0.5 then
                return -999
            end
        end
        return baseGain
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
                        local gain = evaluateGearUpgradeGain(itemData, cmp, profile, false)
                        if gain > 0.05 then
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
    -- 2.9. REAL-TIME HEARTBEAT BOSS TIMING QTE SOLVER (FORESIGHT FEINT + STRUGGLE)
    -- ========================================================================
    -- Runs on RunService.Heartbeat (~60Hz) so tight boss timing windows (Sable's
    -- Foresight Dial + 0.45s Eye skill-switch, and WardenStruggle) NEVER miss
    -- due to main-loop LoopInterval sleep!
    local lastFeintQteId = nil
    local feintTriedSkills = {}

    local function pickValidFeintSwitchSkill(originalActId, triedMap)
        local char = LocalPlayer.Character
        local hp = char and (tonumber(char:GetAttribute("Health")) or 100) or 100
        local mana = char and (tonumber(char:GetAttribute("Mana")) or 0) or 0
        local rage = char and (tonumber(char:GetAttribute("Rage")) or 0) or 0

        local okCd, cdTbl = pcall(UI.GetCooldowns, UI)
        local cooldowns = (okCd and type(cdTbl) == "table") and cdTbl or {}

        local upgrades = {}
        if char then
            local okUp, rawUp = pcall(char.GetAttribute, char, "Upgrades")
            if okUp and type(rawUp) == "string" and rawUp ~= "" then
                local okDec, dec = pcall(HttpService.JSONDecode, HttpService, rawUp)
                if okDec and type(dec) == "table" then
                    upgrades = dec
                end
            end
        end

        local hushedSet = nil
        local rawHushed = nil
        if char then
            local okH, rH = pcall(char.GetAttribute, char, "Hushed")
            if okH then
                rawHushed = rH
                if type(rH) == "string" and rH ~= "" then
                    hushedSet = {}
                    for tok in string.gmatch(rH, "[^,]+") do
                        local clean = tok:gsub("^%s+", ""):gsub("%s+$", "")
                        if clean ~= "" then
                            hushedSet[clean] = true
                        end
                    end
                end
            end
        end

        local okAllies, livingAllies = pcall(UI.LivingAllies, UI)
        local allyCount = (okAllies and type(livingAllies) == "table") and #livingAllies or 1

        local owned = discoverOwnedActions(true)
        local offensivePick = nil
        local fallbackPick = nil

        for _, actId in ipairs(owned) do
            if actId ~= originalActId and not triedMap[actId] then
                local info = ActionData[actId]
                local cd = cooldowns[actId] or 0
                local isHushed = (hushedSet and hushedSet[actId] == true)
                    or (rawHushed == true and info and (info.ManaCost or 0) > 0)

                if info
                    and not info.Picks
                    and cd <= 0
                    and not isHushed
                    and not (info.PairOnly and allyCount < 2)
                    and not (info.HealthCost and hp <= info.HealthCost)
                then
                    local affordable = false
                    local okCost, costTbl = pcall(UI.DeckCost, UI, actId, info, upgrades, mana)
                    if okCost and type(costTbl) == "table" then
                        affordable = (costTbl.Affordable == true)
                    else
                        local manaOk = (not info.ManaCost or mana >= info.ManaCost)
                        local rageOk = (not info.RageCost or rage >= info.RageCost)
                            and (not info.RageMin or rage >= info.RageMin)
                        affordable = manaOk and rageOk
                    end

                    if affordable then
                        if not info.SelfCast and not info.AllyTarget and actId ~= "Guard" then
                            offensivePick = offensivePick or actId
                        else
                            fallbackPick = fallbackPick or actId
                        end
                    end
                end
            end
        end

        return offensivePick or fallbackPick
    end

    table.insert(Connections, RunService.Heartbeat:Connect(function()
        if not Running then
            return
        end

        -- A. Sable Foresight Feint QTE ("He Reads You" Dial + Eye Skill Switch)
        local foresight = UI and UI.Foresight
        if Config.AutoMinigame and type(foresight) == "table" and type(foresight.State) == "table" then
            local fState = foresight.State
            local fId = fState.Id
            if fId ~= nil then
                if fId ~= lastFeintQteId then
                    lastFeintQteId = fId
                    table.clear(feintTriedSkills)
                end

                local serverNow = workspace:GetServerTimeNow()
                if fState.Stage == "Dial" and not fState.Pressed then
                    local fStart = tonumber(fState.Start)
                    local fPeriod = tonumber(fState.Period)
                    local fCentre = tonumber(fState.Centre) or 0.5
                    local fHalf = math.max(tonumber(fState.Half) or 0.06, 0.01)
                    if fStart and fPeriod and fPeriod > 0 and serverNow <= (fStart + math.max(fPeriod, 0.2) * 2.5 + 1.5) then
                        local targetTime = fStart + (fCentre * fPeriod)
                        if serverNow >= math.max(fStart - 0.05, targetTime - 0.008) then
                            fState.Pressed = true
                            local exactProgress = math.clamp(
                                (serverNow - fStart) / fPeriod,
                                math.max(0, fCentre - fHalf * 0.5),
                                fCentre + fHalf * 0.5
                            )
                            setStatus("Foresight QTE: Perfect Dial Read!")
                            if PlayerRequest then
                                pcall(function()
                                    PlayerRequest:FireServer("FeintPress", fId, exactProgress)
                                end)
                            end
                        else
                            setStatus("Foresight QTE: Syncing Dial...")
                        end
                    end
                elseif fState.Stage == "Eye" and not fState.Sent then
                    local snapAt = tonumber(fState.SnapAt) or serverNow
                    local winLen = math.max(tonumber(fState.Window) or 0.45, 0.25)
                    if serverNow >= (snapAt + 0.015) and serverNow <= (snapAt + winLen + 0.25) then
                        local altSkill = pickValidFeintSwitchSkill(fState.Original, feintTriedSkills)
                        if altSkill then
                            feintTriedSkills[altSkill] = true
                            setStatus("Foresight QTE: Outwitting -> " .. tostring(altSkill))
                            if type(foresight.Grab) == "function" then
                                pcall(foresight.Grab, foresight, altSkill)
                            end
                            if not fState.Sent and PlayerRequest then
                                fState.Sent = true
                                pcall(function()
                                    PlayerRequest:FireServer("FeintSwitch", fId, altSkill, workspace:GetServerTimeNow())
                                end)
                            end
                        end
                    elseif serverNow < snapAt then
                        setStatus("Foresight QTE: Waiting for Eye...")
                    end
                end
            end
        end

        -- B. WardenStruggle / CovenStruggle QTE (Exact Server-Synced Center on Heartbeat)
        local char = LocalPlayer.Character
        if Config.AutoStruggleQTE
            and char
            and char:GetAttribute("Carried") == true
            and char:GetAttribute("StruggleProgress") ~= nil
            and char:GetAttribute("StruggleSealed") ~= true
        then
            local struggleId = char:GetAttribute("StruggleId")
            local struggleStart = tonumber(char:GetAttribute("StruggleStart")) or 0
            local strugglePeriod = math.max(tonumber(char:GetAttribute("StrugglePeriod")) or 1, 0.1)
            local fromVal = tonumber(char:GetAttribute("StruggleFrom")) or 0.5
            local toVal = tonumber(char:GetAttribute("StruggleTo")) or 0.58
            local exactCenter = (fromVal + toVal) / 2
            local targetServerTime = struggleStart + (exactCenter * strugglePeriod)
            local serverNow = workspace:GetServerTimeNow()

            if struggleId ~= nil
                and not firedStruggleIds[struggleId]
                and serverNow >= (struggleStart - 0.05)
                and serverNow >= math.max(struggleStart, targetServerTime - 0.008)
            then
                firedStruggleIds[struggleId] = true
                setStatus("Struggle QTE: Perfect Hit!")
                if PlayerRequest then
                    pcall(function()
                        PlayerRequest:FireServer("WardenStruggle", struggleId, exactCenter)
                    end)
                end
            end
        end
    end))

    -- ========================================================================
    -- 3. HIGH-PRIORITY INTERRUPTS (RUN BEFORE STATE MACHINE EVERY TICK)
    -- ========================================================================
    local function handleInterrupts()
        -- 0. Boss RunPhase "DON'T MOVE" Freeze & "Jump" Cue (Highest Priority — Zero Anchor/Noclip!)
        local bossCue, bossCueSrc = detectBossRunPhaseCue()
        if bossCue == "FREEZE" then
            enforceBossFreezeHold(LocalPlayer.Character)
            setStatus("Boss Freeze (DON'T MOVE): Holding Still")
            return true, 0.04
        elseif bossCue == "JUMP" then
            if triggerSafeBossJump(LocalPlayer.Character) then
                setStatus("Boss Cue (" .. tostring(bossCueSrc or "Banner") .. "): Jumping!")
            end
        end

        -- 1. WardenStruggle & CovenStruggle QTE (Handled frame-accurately by Heartbeat QTE Solver; pause main loop while active)
        local char = LocalPlayer.Character
        local isCarriedNow = (char ~= nil and (char:GetAttribute("Carried") == true or char:GetAttribute("StruggleProgress") ~= nil))
        if not isCarriedNow then
            if next(firedStruggleIds) ~= nil then
                table.clear(firedStruggleIds)
            end
        elseif Config.AutoStruggleQTE
            and char
            and char:GetAttribute("Carried") == true
            and char:GetAttribute("StruggleProgress") ~= nil
            and char:GetAttribute("StruggleSealed") ~= true
        then
            return true, 0.025
        end

        -- 1b. Foresight Feint QTE ("He Reads You" Sable Boss Dial + Eye Skill Switch — Handled frame-accurately on Heartbeat)
        if Config.AutoMinigame and isForesightStateActive() then
            return true, 0.02
        end

        -- 1b2. Auto-dismiss optional camp overlays (`FortuneDeck`, `EclipseForge`) & pause cleanly during boss cutscenes
        if UI.FortuneDeck and UI.FortuneDeck.Root and UI.FortuneDeck.Root.Visible and type(UI.FortuneDeck.Close) == "function" then
            pcall(UI.FortuneDeck.Close, UI.FortuneDeck)
            return true, 0.15
        end
        if UI.EclipseForge and UI.EclipseForge.Root and UI.EclipseForge.Root.Visible and type(UI.EclipseForge.Close) == "function" then
            pcall(UI.EclipseForge.Close, UI.EclipseForge)
            return true, 0.15
        end
        if workspace:GetAttribute("CutsceneHold") == true then
            return true, 0.15
        end

        -- 1c. NPC / Shrine / Class-Trial Dialogue Modal (MainUI.Dialogue)
        local dlg = UI.Dialogue
        if (Config.AutoVoteEvents or Config.AutoClassUpgrade) and dlg and dlg.IsOpen and not dlg.Busy then
            if dlg.Typing and type(dlg.FinishTyping) == "function" then
                pcall(dlg.FinishTyping, dlg)
                return true, 0.12
            end
            if type(dlg.Choices) == "table" and #dlg.Choices > 0 then
                local pickChoice = nil
                local canPromote = Config.AutoClassUpgrade and (select(1, canUpgradeClass()) or matchesClassUpgradeText(tostring(dlg.NpcId or "")))

                -- 1) Class Upgrade / Promotion / Trial choices first
                if Config.AutoClassUpgrade then
                    for _, c in ipairs(dlg.Choices) do
                        if type(c) == "table" and not c.Leave and not c.Back then
                            local txt = (tostring(c.Text or "") .. " " .. tostring(c.Sub or "") .. " " .. tostring(c.Topic and c.Topic.Action or "")):lower()
                            if matchesClassUpgradeText(txt)
                                or (canPromote and (txt:find("accept", 1, true) or txt:find("train", 1, true) or txt:find("trial", 1, true)
                                    or txt:find("oath", 1, true) or txt:find("embrace", 1, true) or txt:find("unlock", 1, true)
                                    or txt:find("promote", 1, true) or txt:find("ascend", 1, true) or txt:find("challenge", 1, true)))
                            then
                                pickChoice = c
                                break
                            end
                        end
                    end
                end

                -- 2) Actionable NPC topics (skip pure shop "Trade" unless no other action exists)
                if not pickChoice then
                    for _, c in ipairs(dlg.Choices) do
                        if type(c) == "table" and c.Topic and c.Topic.Action and c.Topic.Action ~= "Trade" then
                            pickChoice = c
                            break
                        end
                    end
                end
                if not pickChoice then
                    for _, c in ipairs(dlg.Choices) do
                        if type(c) == "table" and c.Topic and c.Topic.Action then
                            pickChoice = c
                            break
                        end
                    end
                end
                if not pickChoice then
                    for _, c in ipairs(dlg.Choices) do
                        if type(c) == "table" and c.Leave then
                            pickChoice = c
                            break
                        end
                    end
                end
                pickChoice = pickChoice or dlg.Choices[1]
                if pickChoice then
                    setStatus("Dialogue: Choosing " .. tostring(pickChoice.Text or "Option"))
                    pcall(dlg.Choose, dlg, pickChoice)
                    return true, 0.45
                end
            end
        end

        -- 2. RunEnd Screen (with AutoRecoverTeleport Watchdog)
        local runEnd = UI.RunEnd
        if runEnd and runEnd.Root and runEnd.Root.Visible then
            local now = os.clock()
            if runEndFirstSeenAt == nil then
                SessionStats.RunsCompleted = (tonumber(SessionStats.RunsCompleted) or 0) + 1
                if Config.WebhookNotifyRunEnd then
                    local alive = GameFolder and GameFolder:GetAttribute("PlayersAlive")
                    local cleared = GameFolder and GameFolder:GetAttribute("RunCleared")
                    local outcome = (alive == false) and "💀 Run Ended (Defeat)" or "🏁 Run Ended"
                    local summaryFields = buildRunSummaryFields()
                    table.insert(summaryFields, { name = "Session Runs", value = tostring(SessionStats.RunsCompleted) })
                    sendWebhook(outcome, string.format("Run finished after %s rooms. Auto %s.", tostring(cleared or "?"), Config.AutoPlayAgain and "replaying" or "returning to lobby"),
                        (alive == false) and "CC0000" or "F1C232", summaryFields, { DedupeKey = "RunEnd:" .. tostring(game.JobId) .. ":" .. tostring(cleared) })
                end
            end
            runEndFirstSeenAt = runEndFirstSeenAt or now

            -- Check party/replay ready state so PlayAgain is NOT spammed/toggled off when already "READY"!
            local okBtnTitle, btnTitle = pcall(function()
                return tostring(runEnd.Shake.LobbyHolder.PlayAgain.Title.Text or ""):upper()
            end)
            local alreadyReplayReady = (runEnd.ReplayLaunching == true)
                or (okBtnTitle and (btnTitle == "READY" or btnTitle == "SETTING OUT"))

            local teleportFailedRecently = Config.AutoRecoverTeleport and (LastTeleportFailedAt > lastReplayAt)
            local forceUnstickThreshold = alreadyReplayReady and 25.0 or 10.0
            local stalledTooLong = Config.AutoRecoverTeleport and ((now - lastReplayAt) >= forceUnstickThreshold) and ((now - runEndFirstSeenAt) >= forceUnstickThreshold)

            if stalledTooLong and Config.WebhookNotifyErrors and (now - runEndFirstSeenAt) >= 30 and (now - lastStallWebhookAt) >= 120 then
                lastStallWebhookAt = now
                sendWebhook("⚠️ RunEnd Stalled", string.format("Stuck on RunEnd for %ds; forcing replay/lobby retry.", math.floor(now - runEndFirstSeenAt)), "E69138",
                    { { name = "Last Teleport Error", value = tostring(env.GrimwildsAutoLastTeleportError or "none"), inline = false } }, { Ping = true })
            end

            if teleportFailedRecently or stalledTooLong then
                runEnd.LobbyRequested = nil
                runEnd.ReplayLaunching = nil
                pcall(UI.Teleporting, UI, false)
            end

            if Config.AutoPlayAgain and alreadyReplayReady and not (teleportFailedRecently or stalledTooLong) then
                setStatus("RunEnd: Ready (Waiting to set out)...")
                return true, 0.6
            end

            if (now - lastReplayAt >= 2.5) or teleportFailedRecently then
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

                local whitelistKws = parseKeywordList(Config.BoonWhitelist)
                local blacklistKws = parseKeywordList(Config.BoonBlacklist)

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
                        local fullBoonSearch = (tostring(boon.Id or "") .. " " .. tostring(boon.Name or "") .. " " .. desc):lower()

                        for _, wKw in ipairs(whitelistKws) do
                            if fullBoonSearch:find(wKw, 1, true) then
                                score = score + 500
                                break
                            end
                        end
                        for _, bKw in ipairs(blacklistKws) do
                            if fullBoonSearch:find(bKw, 1, true) then
                                score = score - 500
                                break
                            end
                        end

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
                if Config.WebhookNotifyRare then
                    local picked = boons.Shown.Cards[bestSlotIndex]
                    local pKind = type(picked) == "table" and (picked.Kind or (picked.Boon and picked.Boon.Rarity)) or nil
                    if pKind == "Legendary" or pKind == "Relic" then
                        local pName = type(picked) == "table" and picked.Boon and (picked.Boon.Name or picked.Boon.Id) or "Unknown"
                        sendWebhook("🌟 " .. tostring(pKind) .. " Boon Picked", "**" .. tostring(pName) .. "**\n" .. tostring(picked.Boon and picked.Boon.Description or ""):gsub("<[^>]+>", ""), "FF9900", nil,
                            { DedupeKey = "Boon:" .. draftId, Ping = true })
                    end
                end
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
                if takeIt and Config.WebhookNotifyRare then
                    local relicId = type(relicPick.SlotIds) == "table" and relicPick.SlotIds[validSlot] or nil
                    local relicInfo = relicId and ItemsData and ItemsData[relicId]
                    sendWebhook("💎 Relic Claimed", "Picked up a relic: **" .. tostring((relicInfo and relicInfo.Name) or relicId or "Unknown") .. "**", "9900FF", nil,
                        { DedupeKey = "Relic:" .. tostring(relicId) .. ":" .. tostring(GameFolder and GameFolder:GetAttribute("ZoneProgress")), Ping = true })
                end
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
                if bargain.Pick ~= choice and WickerBargain then
                    pcall(function()
                        WickerBargain:FireServer("Pick", choice)
                    end)
                end
                return true, 0.65
            end
        end

        return false, nil
    end

    -- ========================================================================
    -- 4. ADVANCED TURN-BASED COMBAT ENGINE (State == "Game")
    --    Includes AimRings Multi-Part Boss Weakpoints, Silvereye RiddlePlate
    --    Solver, Gloomhang "Spotted" Eye Guard, OathSeal Rite & QuiverUI!
    -- ========================================================================
    -- Verified via `UIHandler.AimRings` & `UIHandler.BossBar`: `AimRing<Part>` is a 0..1 charge fraction (12 pips)
    -- and `Glowing` names the currently glowing weakpoint part (e.g. `"Throat"`). Prioritize glowing / `AimSnap` /
    -- `AimRing > 0` weakpoints first, `Body` (`false`) second, and `AimRing == 0` / nil parts as fallback.
    local function getEnemyCandidateParts(enemyModel)
        if not enemyModel then
            return { false }
        end
        local aimPartsStr = enemyModel:GetAttribute("AimParts")
        local noBody = (enemyModel:GetAttribute("AimNoBody") == true)
        local glowingPart = enemyModel:GetAttribute("Glowing")
        if type(aimPartsStr) ~= "string" or aimPartsStr == "" then
            return { false }
        end

        local activeWeakpoints = {}
        local normalParts = {}
        for rawPart in string.gmatch(aimPartsStr, "[^,]+") do
            local partName = rawPart:gsub("^%s+", ""):gsub("%s+$", "")
            if partName ~= "" then
                local ringVal = enemyModel:GetAttribute("AimRing" .. partName)
                local snapVal = enemyModel:GetAttribute("AimSnap" .. partName)
                local isGlowing = (type(glowingPart) == "string" and glowingPart == partName)
                if isGlowing or (type(ringVal) == "number" and ringVal > 0) or snapVal == true then
                    table.insert(activeWeakpoints, partName)
                else
                    table.insert(normalParts, partName)
                end
            end
        end

        local orderedParts = {}
        for _, p in ipairs(activeWeakpoints) do
            table.insert(orderedParts, p)
        end
        if not noBody then
            table.insert(orderedParts, false) -- false represents Body (Part = nil)
        end
        for _, p in ipairs(normalParts) do
            table.insert(orderedParts, p)
        end
        if #orderedParts == 0 then
            table.insert(orderedParts, false)
        end
        return orderedParts
    end

    local function getRiddlePlateTargetOrder()
        if not Config.AutoMinigame then
            return nil, false
        end
        local rp = UI.RiddlePlateUI
        if not (rp and rp.Frame and rp.Frame.Visible and type(rp.Answers) == "table" and #rp.Answers > 0) then
            return nil, false
        end

        -- Gather all visible text inside RiddlePlate Frame to extract Silvereye's riddle question
        local combinedQuestion = ""
        for _, desc in ipairs(rp.Frame:GetDescendants()) do
            if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" then
                combinedQuestion = combinedQuestion .. " " .. desc.Text
            end
        end
        local expectedAnsNorm = solveRiddleAnswerFromText(combinedQuestion)

        local function resolveAnswerEnemyOrder(ansEntry)
            if type(ansEntry) ~= "table" then return nil end
            local model = nil
            local src = ansEntry.Source
            if type(src) == "table" then
                if typeof(src.Character) == "Instance" then
                    model = src.Character
                elseif type(src.Order) == "number" then
                    return src.Order
                elseif type(src.Name) == "string" and workspace:FindFirstChild("Enemies") then
                    model = workspace.Enemies:FindFirstChild(src.Name)
                end
            end
            if not model and typeof(ansEntry.Head) == "Instance" then
                model = ansEntry.Head:FindFirstAncestorOfClass("Model")
            end
            if model and (model:GetAttribute("Health") or 0) > 0 and not model:GetAttribute("Dead") then
                return model:GetAttribute("Order")
            end
            return nil
        end

        if expectedAnsNorm then
            for _, entry in ipairs(rp.Answers) do
                local chipNorm = normalizeRiddleKey(entry.Text)
                if chipNorm ~= "" and (chipNorm == expectedAnsNorm or chipNorm:find(expectedAnsNorm, 1, true) or expectedAnsNorm:find(chipNorm, 1, true)) then
                    local ord = resolveAnswerEnemyOrder(entry)
                    if ord ~= nil then
                        return ord, true
                    end
                end
            end
        end

        -- Fallback if riddle text isn't matched yet: check if any answer chip matches any known canonical riddle answer
        local canonicalSet = {}
        for _, r in ipairs(RIDDLE_SOLUTIONS) do
            canonicalSet[normalizeRiddleKey(r.Ans)] = true
        end
        local matchedOrders = {}
        for _, entry in ipairs(rp.Answers) do
            if canonicalSet[normalizeRiddleKey(entry.Text)] then
                local ord = resolveAnswerEnemyOrder(entry)
                if ord ~= nil then
                    table.insert(matchedOrders, ord)
                end
            end
        end
        if #matchedOrders == 1 then
            return matchedOrders[1], true
        end

        return nil, true
    end

    -- Verified via `UIHandler.BossBar.tellText()` (`enemy:GetAttribute("Tag")`) and `FXHandler.GloomFX`
    -- (`char:GetAttribute("GloomSeen")`), with safe fallback scan across other string intent attributes.
    local function isGloomhangEyeOpening()
        if not Config.AutoMinigame then
            return false
        end
        local myChar = LocalPlayer.Character
        if myChar and myChar:GetAttribute("GloomSeen") then
            return true
        end
        local folder = workspace:FindFirstChild("Enemies")
        if not folder then return false end
        for _, enemy in ipairs(folder:GetChildren()) do
            if (enemy:GetAttribute("Health") or 0) > 0 and not enemy:GetAttribute("Dead") then
                local tagVal = enemy:GetAttribute("Tag")
                if type(tagVal) == "string" and tagVal ~= "" then
                    local lowTag = tagVal:lower()
                    if lowTag:find("eye", 1, true) or lowTag:find("gaze", 1, true) or lowTag:find("gloomhang", 1, true) then
                        return true
                    end
                end
                local okAttrs, attrs = pcall(enemy.GetAttributes, enemy)
                if okAttrs and type(attrs) == "table" then
                    for attrName, attrVal in pairs(attrs) do
                        if type(attrName) == "string" and type(attrVal) == "string" then
                            local lowK = attrName:lower()
                            local lowV = attrVal:lower()
                            if (lowK == "tag" or lowK:find("intent", 1, true) or lowK:find("action", 1, true) or lowK:find("move", 1, true)
                                or lowK:find("cast", 1, true) or lowK:find("skill", 1, true) or lowK:find("next", 1, true))
                                and (lowV:find("gloomhangeye", 1, true) or lowV:find("the eye opens", 1, true) or lowV:find("eyeopens", 1, true))
                            then
                                return true
                            end
                        end
                    end
                end
            end
        end
        return false
    end

    local function tryAutoArmQuiverAndOath(char, isMyTurn, isSubUnit)
        if not (isMyTurn and not isSubUnit and Config.UseSpecialSkills) then
            return false
        end

        -- A. Ranger QuiverUI: automatically arm an available special arrow before attacking
        local quiver = UI.DeckHeart and UI.DeckHeart.QuiverUI
        if quiver and not quiver.Busy then
            local okUsable, usable = pcall(quiver.Usable, quiver)
            if okUsable and usable then
                local okRead, slots, pickedSlot = pcall(quiver.Read, quiver, char)
                if okRead and type(slots) == "table" and pickedSlot == nil then
                    for slotIdx, arrowId in ipairs(slots) do
                        if arrowId then
                            setStatus("Combat: Arming Arrow (" .. tostring(arrowId) .. ")")
                            pcall(quiver.PickSlot, quiver, slotIdx)
                            task.wait(0.12)
                            break
                        end
                    end
                end
            end
        end

        -- B. OathSeal Active Rite: trigger non-harmful ready Shrine Oath rites
        local seal = UI.OathSeal
        if seal then
            if seal.Seal and seal.Seal:FindFirstChild("Choice") and seal.Seal.Choice.Visible and type(seal.Offer) == "table" then
                setStatus("Combat: Oath Choice #1")
                pcall(seal.Pick, seal, 1)
                task.wait(0.15)
                if not UI:IsMyTurn() then
                    return true
                end
            end

            local okClick, clickable = pcall(seal.Clickable, seal)
            local okEntry, entry = pcall(seal.Entry, seal)
            if okClick and clickable and okEntry and type(entry) == "table" then
                -- Skip ShrineTithe (costs Gold/HP every turn) and targeted rites that need manual selection
                if entry.Id ~= "ShrineTithe" and entry.RiteTarget ~= "Enemy" and entry.RiteTarget ~= "Ally" then
                    setStatus("Combat: Activating Oath Rite...")
                    pcall(seal.Use, seal)
                    task.wait(0.18)
                    if seal.Seal and seal.Seal:FindFirstChild("Choice") and seal.Seal.Choice.Visible and type(seal.Offer) == "table" then
                        pcall(seal.Pick, seal, 1)
                        task.wait(0.15)
                    end
                    if not UI:IsMyTurn() then
                        return true
                    end
                end
            end
        end

        return false
    end

    local function getEnemyCoverGuard(enemyModel)
        if not enemyModel then
            return nil
        end
        local coverObj = enemyModel:FindFirstChild("CoverLink")
        local guardModel = (coverObj and coverObj:IsA("ObjectValue")) and coverObj.Value or nil
        if guardModel
            and guardModel ~= enemyModel
            and guardModel.Parent ~= nil
            and not guardModel:GetAttribute("Dead")
            and not guardModel:GetAttribute("Burrowed")
            and not guardModel:GetAttribute("OffBoard")
            and (guardModel:GetAttribute("Health") or 0) > 0
        then
            return guardModel
        end
        return nil
    end

    -- Resolves an active UI.AimRings selection via UI.AimRings:Pick(ring), prioritizing weakpoints over Body
    local function tryResolveOpenAimRings(enemies, preferredOrder)
        local aimRings = UI.AimRings
        if not (Config.AutoMinigame and aimRings and type(aimRings.Pick) == "function" and type(aimRings.Rings) == "table") then
            return false
        end
        local okPick, canPick = pcall(UI.CanPick, UI)
        local okAlly, targetsAllies = pcall(UI.SelectedTargetsAllies, UI)
        if not (okPick and canPick and UI.Selected and UI.Selected.Selection ~= nil and not (okAlly and targetsAllies)) then
            return false
        end

        local enemyRankByOrder = {}
        for rankIdx, e in ipairs(enemies or {}) do
            enemyRankByOrder[e.Order] = rankIdx
        end

        local bestRing = nil
        local bestScore = -1e9
        for _, ring in pairs(aimRings.Rings) do
            if type(ring) == "table" and ring.Model and ring.Order ~= nil then
                local score = 0
                if preferredOrder ~= nil and ring.Order == preferredOrder then
                    score = score + 500
                end
                local eRank = enemyRankByOrder[ring.Order]
                if eRank then
                    score = score + (100 - eRank * 10)
                end
                local partName = tostring(ring.Part or "Body")
                if partName ~= "Body" then
                    local snap = ring.Model:GetAttribute("AimSnap" .. partName) == true
                    local pips = tonumber(ring.Model:GetAttribute("AimRing" .. partName)) or 0
                    local isGlowing = (ring.Model:GetAttribute("Glowing") == partName)
                    if isGlowing or snap or pips > 0 then
                        score = score + 80 + (isGlowing and 40 or 0) + (pips * 20)
                    else
                        score = score + 10
                    end
                else
                    score = score + 25
                end
                if score > bestScore then
                    bestScore = score
                    bestRing = ring
                end
            end
        end

        if bestRing then
            setStatus("AimRings: Picking " .. tostring(bestRing.Part or "Body") .. " (#" .. tostring(bestRing.Order) .. ")")
            pcall(aimRings.Pick, aimRings, bestRing)
            return true
        end
        return false
    end

    local function getUnitEffects(unit)
        if not (typeof(unit) == "Instance") then
            return nil
        end
        local raw = unit:GetAttribute("Effects")
        if type(raw) ~= "string" or raw == "" or raw == "{}" then
            return nil
        end
        local okDec, dec = pcall(HttpService.JSONDecode, HttpService, raw)
        if okDec and type(dec) == "table" then
            return dec
        end
        return nil
    end

    local function unitHasEffect(unit, effectKey)
        local eff = getUnitEffects(unit)
        return eff ~= nil and eff[effectKey] ~= nil
    end

    local function getSortedEnemies()
        local list = {}
        local folder = workspace:FindFirstChild("Enemies")
        if not folder then return list end

        local protectingCounts = {}
        local children = folder:GetChildren()
        for _, enemy in ipairs(children) do
            local guardModel = getEnemyCoverGuard(enemy)
            if guardModel then
                protectingCounts[guardModel] = (protectingCounts[guardModel] or 0) + 1
            end
        end

        for _, enemy in ipairs(children) do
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
                local coverGuard = getEnemyCoverGuard(enemy)
                local eName = tostring(enemy:GetAttribute("Name") or enemy.Name)
                local isLucid = unitHasEffect(enemy, "Lucid")
                local isPrioKill = (eName == "Murder Raven" or eName == "Veinheart")
                table.insert(list, {
                    Model = enemy,
                    Name = eName,
                    Order = order,
                    Health = hp,
                    EffHp = effHp,
                    IsCovered = (coverGuard ~= nil),
                    CoverGuard = coverGuard,
                    ProtectingCount = protectingCounts[enemy] or 0,
                    IsLucid = isLucid,
                    IsPriorityKill = isPrioKill,
                })
            end
        end

        table.sort(list, function(a, b)
            -- Always target exposed enemies (and active CoverLink protectors) before CoverLink-guarded units
            if a.IsCovered ~= b.IsCovered then
                return not a.IsCovered
            end
            -- Spare Lucid Oriel whenever another non-Lucid target exists (avoids Blight recoil + grants Resolve)
            if a.IsLucid ~= b.IsLucid then
                return not a.IsLucid
            end
            -- Focus high-threat utility summons (Murder Raven steals buffs; Veinheart links damage)
            if a.IsPriorityKill ~= b.IsPriorityKill then
                return a.IsPriorityKill
            end
            if Config.TargetPriority == "Strongest" then
                if a.EffHp ~= b.EffHp then
                    return a.EffHp > b.EffHp
                end
            else
                if a.EffHp ~= b.EffHp then
                    return a.EffHp < b.EffHp
                end
            end
            if a.ProtectingCount ~= b.ProtectingCount then
                return a.ProtectingCount > b.ProtectingCount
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
            if (not e.IsCovered) and e.EffHp <= effectiveDmg then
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

        -- Special Case A: Rogue Fan of Blades (info.Knives == true via UI.KnifeVolley)
        -- Verified from KnifeVolley module: Charges() = min(FanCharges, floor(Mana / KnifeMana)); Add(order) auto-submits
        -- once Used() reaches Charges(); Submit() sends { Target = mostHitOrder, Knives = { [tostring(order)] = n } }.
        if info.Knives then
            local kv = UI.KnifeVolley
            if not (Config.UseSpecialSkills and type(kv) == "table" and type(kv.Add) == "function" and #enemies > 0) then
                return nil
            end

            local function kvCall(methodName, ...)
                local fn = kv[methodName]
                if type(fn) ~= "function" then
                    return false, nil
                end
                return pcall(fn, kv, ...)
            end
            local function kvActive()
                local ok, a = kvCall("Active")
                return ok and a == true
            end
            local function kvUsed()
                local ok, u = kvCall("Used")
                return (ok and type(u) == "number") and u or 0
            end
            local function abortVolley()
                kvCall("Clear")
                pcall(UI.CancelSkillSelection, UI)
            end

            kvCall("Clear")
            pcall(UI.SelectDeckSkill, UI, actId)
            local pollDeadline = os.clock() + 0.24
            while not kvActive() and os.clock() < pollDeadline do
                task.wait(0.03)
            end
            if not kvActive() then
                abortVolley()
                return nil
            end

            local okChg, charges = kvCall("Charges")
            charges = (okChg and type(charges) == "number") and math.floor(charges) or 0
            local perCost = tonumber(info.Values and info.Values.KnifeMana) or 0
            local throws = charges
            if perCost > 0 then
                throws = math.min(throws, math.floor((mana + 1e-6) / perCost))
            end
            if throws <= 0 then
                abortVolley()
                return nil
            end

            -- Exposed enemies first (CoverLink-guarded units last)
            local ordered = orderTargetsForDamage(enemies, desc.EffectiveDmg)
            local targets = {}
            for _, e in ipairs(ordered) do
                if not e.IsCovered then
                    table.insert(targets, e)
                end
            end
            for _, e in ipairs(ordered) do
                if e.IsCovered then
                    table.insert(targets, e)
                end
            end

            local kvRiddleOrder, kvRiddleActive = getRiddlePlateTargetOrder()
            if kvRiddleActive then
                if kvRiddleOrder == nil then
                    abortVolley()
                    return nil
                end
                local onlyRiddle = {}
                for _, e in ipairs(targets) do
                    if e.Order == kvRiddleOrder then
                        table.insert(onlyRiddle, e)
                    end
                end
                if #onlyRiddle > 0 then
                    targets = onlyRiddle
                end
            end
            if #targets == 0 then
                abortVolley()
                return nil
            end

            -- Focus-fire plan: spend just enough knives to finish each target, then spill over to the next one
            local perKnife = math.max(tonumber(desc.EffectiveDmg) or tonumber(info.Damage) or 6, 1)
            local plan = {}
            local remaining = throws
            for _, e in ipairs(targets) do
                if remaining <= 0 then
                    break
                end
                local need = math.clamp(math.ceil((tonumber(e.EffHp) or perKnife) / perKnife), 1, remaining)
                for _ = 1, need do
                    table.insert(plan, e.Order)
                end
                remaining = remaining - need
            end
            while remaining > 0 do
                table.insert(plan, targets[1].Order)
                remaining = remaining - 1
            end

            local assigned = {}
            local addedCount = 0
            local submitted = false
            for _, ord in ipairs(plan) do
                if not kvActive() then
                    submitted = (addedCount > 0)
                    break
                end
                local usedBefore = kvUsed()
                local okAdd = kvCall("Add", ord)
                if okAdd then
                    local usedAfter = kvUsed()
                    local stillActive = kvActive()
                    if usedAfter > usedBefore or not stillActive or (usedAfter == 0 and usedBefore > 0) then
                        addedCount = addedCount + 1
                        local key = tostring(ord)
                        assigned[key] = (assigned[key] or 0) + 1
                        if usedAfter == 0 then
                            -- Add() reached the charge limit and auto-submitted (Submit() -> Clear() resets Used)
                            submitted = true
                            break
                        end
                    end
                end
            end

            if not submitted and addedCount > 0 and kvActive() and kvUsed() > 0 then
                local okSub, subRes = kvCall("Submit")
                submitted = (okSub and subRes == true)
            end

            if not submitted and addedCount > 0 then
                -- Fallback: Submit() returned falsy -> send the same payload KnifeVolley:Submit() builds
                local mainTarget, best = nil, -1
                for key, n in pairs(assigned) do
                    if n > best then
                        best = n
                        mainTarget = tonumber(key)
                    end
                end
                kvCall("Clear")
                local okFb, fbRes = pcall(UI.SubmitSelection, UI, {
                    User = "Player",
                    SelectionType = "Action",
                    Selection = actId,
                    Target = mainTarget,
                    Knives = assigned,
                })
                submitted = (okFb and fbRes ~= nil and fbRes ~= false)
            end

            if submitted then
                setStatus(string.format("Combat: Fan of Blades x%d", addedCount))
                task.wait(0.08)
                kvCall("Clear")
                return true
            end

            abortVolley()
            return nil
        end

        -- Special Case B: Priest Bless (info.Blessings == true via UI.BlessVolley)
        -- Verified from BlessVolley module: Charges() = min(BlessCharges, floor(Mana / BlessMana)); per-ally cap = Bless.Values.Cap;
        -- Add(order) auto-submits at the charge limit; Submit() sends { Target = topOrder, Blessings = { [tostring(order)] = n } }.
        if info.Blessings then
            local bv = UI.BlessVolley
            if not (Config.UseSpecialSkills and type(bv) == "table" and type(bv.Add) == "function") then
                return nil
            end

            local function bvCall(methodName, ...)
                local fn = bv[methodName]
                if type(fn) ~= "function" then
                    return false, nil
                end
                return pcall(fn, bv, ...)
            end
            local function bvActive()
                local ok, a = bvCall("Active")
                return ok and a == true
            end
            local function bvUsed()
                local ok, u = bvCall("Used")
                return (ok and type(u) == "number") and u or 0
            end
            local function abortBless()
                bvCall("Clear")
                pcall(UI.CancelSkillSelection, UI)
            end

            -- Candidate pool: living allies + the deck unit itself (Bless can target yourself)
            local pool = table.clone(livingAllies)
            local okDc, deckUnit = pcall(UI.DeckCharacter, UI)
            if okDc and typeof(deckUnit) == "Instance" and deckUnit:GetAttribute("Order") ~= nil and not table.find(pool, deckUnit) then
                table.insert(pool, deckUnit)
            end
            if #pool == 0 then
                return nil
            end

            bvCall("Clear")
            pcall(UI.SelectDeckSkill, UI, actId)
            local pollDeadline = os.clock() + 0.24
            while not bvActive() and os.clock() < pollDeadline do
                task.wait(0.03)
            end
            if not bvActive() then
                abortBless()
                return nil
            end

            local okChg, charges = bvCall("Charges")
            charges = (okChg and type(charges) == "number") and math.floor(charges) or 0
            local perCost = tonumber(info.Values and info.Values.BlessMana) or 0
            local count = charges
            if perCost > 0 then
                count = math.min(count, math.floor((mana + 1e-6) / perCost))
            end
            if count <= 0 then
                abortBless()
                return nil
            end

            table.sort(pool, function(a, b)
                local ra = (tonumber(a:GetAttribute("Health")) or 1) / math.max(tonumber(a:GetAttribute("MaxHealth")) or 1, 1)
                local rb = (tonumber(b:GetAttribute("Health")) or 1) / math.max(tonumber(b:GetAttribute("MaxHealth")) or 1, 1)
                return ra < rb
            end)

            local cap = tonumber(info.Values and info.Values.Cap) or 3
            local assigned = {}
            local addedCount = 0
            local submitted = false
            for _ = 1, count do
                if not bvActive() then
                    submitted = (addedCount > 0)
                    break
                end
                -- Spread Blessings: pick the ally with the fewest Blessings (ties -> lowest HP first)
                local pick, pickCur = nil, math.huge
                for _, ally in ipairs(pool) do
                    local order = ally:GetAttribute("Order")
                    if order ~= nil then
                        local cur = (tonumber(ally:GetAttribute("Blessings")) or 0) + (assigned[tostring(order)] or 0)
                        if cur < cap and cur < pickCur then
                            pick = ally
                            pickCur = cur
                        end
                    end
                end
                if not pick then
                    break
                end
                local order = pick:GetAttribute("Order")
                local usedBefore = bvUsed()
                local okAdd = bvCall("Add", order)
                if not okAdd then
                    break
                end
                local usedAfter = bvUsed()
                if usedAfter > usedBefore or not bvActive() or (usedAfter == 0 and usedBefore > 0) then
                    addedCount = addedCount + 1
                    local key = tostring(order)
                    assigned[key] = (assigned[key] or 0) + 1
                    if usedAfter == 0 then
                        submitted = true
                        break
                    end
                else
                    break
                end
            end

            if not submitted and addedCount > 0 and bvActive() and bvUsed() > 0 then
                local okSub, subRes = bvCall("Submit")
                submitted = (okSub and subRes == true)
            end

            if not submitted and addedCount > 0 then
                local mainTarget, best = nil, -1
                for key, n in pairs(assigned) do
                    if n > best then
                        best = n
                        mainTarget = tonumber(key)
                    end
                end
                bvCall("Clear")
                local okFb, fbRes = pcall(UI.SubmitSelection, UI, {
                    User = "Player",
                    SelectionType = "Action",
                    Selection = actId,
                    Target = mainTarget,
                    Blessings = assigned,
                })
                submitted = (okFb and fbRes ~= nil and fbRes ~= false)
            end

            if submitted then
                setStatus(string.format("Combat: Bless x%d", addedCount))
                task.wait(0.08)
                bvCall("Clear")
                return true
            end

            abortBless()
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

        -- Single-Target / Sweep Enemy Attack (iterates candidates + AimRings weakpoint/body parts!)
        local riddleOrder, riddleActive = getRiddlePlateTargetOrder()
        if riddleActive and (info.AllTargets or info.Shape == "Sweep") and #enemies > 1 then
            -- Never cleave wrong Raven Sisters while Silvereye's RiddlePlate is active!
            return nil
        end

        local candidateTargets = orderTargetsForDamage(enemies, desc.EffectiveDmg)
        if riddleOrder ~= nil then
            local prioritized = {}
            for _, e in ipairs(candidateTargets) do
                if e.Order == riddleOrder then
                    table.insert(prioritized, e)
                end
            end
            if #prioritized > 0 then
                candidateTargets = prioritized
            end
        end

        for _, enemy in ipairs(candidateTargets) do
            if not (UI:IsMyTurn() or (Config.QueueOutOfTurn and UI:CanQueue())) then
                return "TurnEnded"
            end
            local candidateParts = getEnemyCandidateParts(enemy.Model)
            for _, partEntry in ipairs(candidateParts) do
                local payload = {
                    User = "Player",
                    SelectionType = "Action",
                    Selection = actId,
                    Target = enemy.Order,
                }
                if type(partEntry) == "string" and partEntry ~= "" and partEntry ~= "Body" then
                    payload.Part = partEntry
                end
                applyHumanizedDelay()
                local res = submitWithOvercharge(actId, info, mana, payload)
                if res then
                    return res
                end
            end
        end

        return nil
    end

    local NON_PROACTIVE_ALLY_ACTIONS = {
        PassWardStone = true,
        PassToken = true,
        CutTheVein = true,
    }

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

        local hpRatio, hp, maxHp, mana, maxMana = getUnitVitals(char)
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

        -- 0. Gloomhang / Thornseer "The Eye Opens" Counter: Guarding keeps hero Unseen (avoids "Spotted"!)
        if isMyTurn and isGloomhangEyeOpening() then
            local isDrowning = char:GetAttribute("Drowning") == true
            local isChained = char:GetAttribute("Chained") ~= nil
            local okRest, guardRest = pcall(UI.GuardRest, UI)
            if not isDrowning and not isChained and ((okRest and guardRest or 0) < 2) then
                setStatus("Combat: Guarding Eye ('Spotted' Counter)!")
                local okG, gRes = pcall(UI.SubmitSelection, UI, {
                    User = "Player",
                    SelectionType = "Guard",
                })
                if okG and gRes then
                    turnStartTime = nil
                    return Config.LoopInterval
                end
            end
        end

        -- 0b. Auto-Arm Ranger Quiver Special Arrow & Ready OathSeal Rite
        if tryAutoArmQuiverAndOath(char, isMyTurn, isSubUnit) then
            turnStartTime = nil
            return Config.LoopInterval
        end

        local riddleTargetOrder, isRiddleActive = getRiddlePlateTargetOrder()
        if isRiddleActive and riddleTargetOrder ~= nil then
            setStatus("RiddlePlate: Striking Sister #" .. tostring(riddleTargetOrder))
        end

        -- 0c. If an AimRings prompt is already open for a pending selection, resolve via UI.AimRings:Pick(ring)
        if tryResolveOpenAimRings(enemies, riddleTargetOrder) then
            task.wait(0.12)
            if not UI:IsMyTurn() or UI.Queued ~= nil then
                turnStartTime = nil
                return Config.LoopInterval
            end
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

        local function getLowestAllyHpRatio(alliesList)
            local lowest = 1.0
            for _, ally in ipairs(alliesList or {}) do
                if typeof(ally) == "Instance" and not ally:GetAttribute("Dead") then
                    local aHp = tonumber(ally:GetAttribute("Health"))
                    local aMax = tonumber(ally:GetAttribute("MaxHealth"))
                    if aHp and aMax and aMax > 0 then
                        local r = aHp / aMax
                        if r < lowest then
                            lowest = r
                        end
                    end
                end
            end
            return lowest
        end

        local function extractSkillHealAmount(infoTbl, unitMaxHp)
            if type(infoTbl) ~= "table" then
                return 0
            end
            local refMaxHp = math.max(tonumber(unitMaxHp) or 100, 1)
            local direct = tonumber(infoTbl.Heal) or tonumber(infoTbl.HealBase)
            if direct and direct > 0 then
                return direct
            end
            local share = tonumber(infoTbl.HealShare)
            if share and share > 0 then
                local frac = (share > 1) and (share / 100) or share
                return refMaxHp * frac
            end
            local vals = type(infoTbl.Values) == "table" and infoTbl.Values or nil
            if vals then
                local vDirect = tonumber(vals.HealBase) or tonumber(vals.Amount)
                if vDirect and vDirect > 0 then
                    return vDirect
                end
                local vPct = tonumber(vals.HealPercent)
                if vPct and vPct > 0 then
                    local frac = (vPct > 1) and (vPct / 100) or vPct
                    return refMaxHp * frac
                end
                if type(vals.Heal) == "number" and vals.Heal > 0 then
                    return (vals.Heal <= 1) and (refMaxHp * vals.Heal) or vals.Heal
                elseif type(vals.Heal) == "string" then
                    local lead = tonumber(vals.Heal:match("^(%d+%.?%d*)"))
                    if lead and lead > 0 then
                        if vals.Heal:find("%%", 1, true) then
                            return refMaxHp * (lead / 100)
                        end
                        return lead
                    end
                end
            end
            return 0
        end

        local lowestAllyHpRatio = getLowestAllyHpRatio(livingAllies)
        local lowestPartyHpRatio = math.min(hpRatio, lowestAllyHpRatio)
        -- Verified via live MCP (`UI:LivingAllies()` includes self, so #livingAllies == 1 in solo and >= 2 in 2P/party!)
        local hasPartyAllies = (#livingAllies >= 2)

        local usableById = {}
        local reviveBucket = {}
        local healBucket = {}
        local shieldBucket = {}
        local attackBucket = {}
        local buffBucket = {}

        -- Safe `Hushed` status helper (checks `char:GetAttribute("Hushed") == actId` / CSV list + `Cooldowns[actId] > 0`)
        local okHushed, rawHushed = pcall(char.GetAttribute, char, "Hushed")
        local hushedSet = nil
        if okHushed then
            if type(rawHushed) == "string" and rawHushed ~= "" then
                hushedSet = {}
                for token in string.gmatch(rawHushed, "[^,]+") do
                    local clean = token:gsub("^%s+", ""):gsub("%s+$", "")
                    if clean ~= "" then
                        hushedSet[clean] = true
                    end
                end
            end
        end

        for _, actId in ipairs(candidateIds) do
            local info = ActionData[actId]
            local cd = cooldowns[actId] or 0
            local isHushedSkill = (hushedSet ~= nil and hushedSet[actId] == true)
                or (okHushed and rawHushed == true and info ~= nil and (info.ManaCost or 0) > 0)

            local skipSkill = (info == nil)
                or (info.Picks ~= nil)
                or (cd > 0)
                or isHushedSkill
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
                    local curRage = tonumber(char:GetAttribute("Rage")) or 0
                    local rageOk = (not info.RageCost or curRage >= info.RageCost)
                        and (not info.RageMin or curRage >= info.RageMin)
                    isAffordable = (mana >= (info.ManaCost or 0)) and rageOk
                end

                if isAffordable and specialReady then
                    local okDmg, effDmg = pcall(UI.EffectiveDamage, UI, info)
                    local baseEffDmg = (okDmg and type(effDmg) == "number") and effDmg or (info.Damage or 0)
                    local multiHits = (info.Values and (tonumber(info.Values.Hits) or tonumber(info.Values.Volleys) or tonumber(info.Values.Strikes)))
                        or tonumber(info.Hits)
                        or 1
                    local totalEstDmg = baseEffDmg * math.max(multiHits, 1)
                    local healAmt = extractSkillHealAmount(info, maxHp)

                    if info.Knives and UI.KnifeVolley then
                        local okCh, ch = pcall(UI.KnifeVolley.Charges, UI.KnifeVolley)
                        local charges = (okCh and type(ch) == "number") and ch or 0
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
                        local charges = (okCh and type(ch) == "number") and ch or 0
                        local perCost = (info.Values and info.Values.BlessMana) or 0
                        local count = math.min(charges, perCost > 0 and math.floor((mana + 1e-6) / perCost) or charges)
                        if count <= 0 then
                            specialReady = false
                        else
                            healAmt = math.max(healAmt, 12 * count)
                        end
                    end

                    if specialReady then
                        local isAllyOrPartyHeal = (info.AllyTarget == true or info.Blessings == true or (info.AllTargets == true and (info.SelfCast == true or healAmt > 0 or info.AbsorbBase ~= nil)))
                        local isPartyBuffSkill = isAllyOrPartyHeal
                            and not (totalEstDmg > 0 and not info.AllyTarget)
                            and not NON_PROACTIVE_ALLY_ACTIONS[actId]
                        local desc = {
                            Name = actId,
                            Info = info,
                            EffectiveDmg = baseEffDmg,
                            TotalDmg = totalEstDmg,
                            Heal = healAmt,
                            CanHealAllies = isAllyOrPartyHeal,
                            IsPartySupport = isPartyBuffSkill,
                            Score = 0,
                        }
                        usableById[actId] = desc

                        if info.FallenTarget then
                            if #fallenAllies > 0 then
                                desc.Score = 200 + healAmt
                                table.insert(reviveBucket, desc)
                            end
                        elseif (healAmt > 0 or info.Blessings) and (info.SelfCast or info.AllyTarget or info.AllTargets or info.Blessings) and not (totalEstDmg > 0 and not info.AllyTarget) then
                            local partyHealBoost = (hasPartyAllies and isAllyOrPartyHeal) and 25 or 0
                            desc.Score = (info.Blessings and 115 or 160) + healAmt + partyHealBoost
                            table.insert(healBucket, desc)
                            if info.Blessings then
                                -- Bless also buffs damage (+20% Blessed) and cleanses debuffs when party is healthy
                                table.insert(buffBucket, desc)
                            end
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
                            local gaugeBonus = 0
                            local curFlow = tonumber(char:GetAttribute("Flow"))
                            local curMist = tonumber(char:GetAttribute("Mist"))
                            if curFlow ~= nil or curMist ~= nil then
                                local lowDesc = (tostring(actId) .. " " .. tostring(info.Name or "") .. " " .. tostring(info.Description or "")):lower()
                                if curFlow ~= nil then
                                    local usesFlow = lowDesc:find("flow", 1, true) ~= nil
                                    if curFlow >= 80 and (usesFlow or (info.Cooldown or 0) >= 2) then
                                        gaugeBonus = gaugeBonus + (usesFlow and 26 or 12)
                                    elseif curFlow < 50 and usesFlow then
                                        gaugeBonus = gaugeBonus + 10
                                    end
                                end
                                if curMist ~= nil then
                                    local usesMist = lowDesc:find("mist", 1, true) ~= nil
                                    if curMist >= 75 and (usesMist or (info.Cooldown or 0) >= 2) then
                                        gaugeBonus = gaugeBonus + (usesMist and 26 or 12)
                                    elseif curMist < 25 and usesMist then
                                        gaugeBonus = gaugeBonus + 10
                                    end
                                end
                            end
                            desc.Score = (totalEstDmg * aoeMultiplier * 10)
                                + ((info.Cooldown or 0) * 6)
                                + ((info.ManaCost or 0) * 0.25)
                                + lethalBonus
                                + gaugeBonus
                            table.insert(attackBucket, desc)
                            -- Hybrid attack + party heal (e.g. Priest Radiance in Mercy) also registers as emergency heal!
                            if healAmt > 0 and info.AllTargets then
                                table.insert(healBucket, desc)
                            end
                        elseif actId == "ManaSiphon" and manaRatio < 0.45 and totalEnemyHp > 18 then
                            -- Wizard Arcane Overflow: restore mana when starved so high-impact spells stay online
                            desc.Score = (mana < 18) and 135 or 95
                            table.insert(attackBucket, desc)
                        else
                            local vals = info.Values or {}
                            local isDefensiveShield = (info.AbsorbBase ~= nil)
                                or (vals.Absorb ~= nil)
                                or (vals.Cut ~= nil)
                                or (vals.Counter ~= nil)
                            local partyBuffBoost = (hasPartyAllies and desc.IsPartySupport) and 45 or 0
                            if isDefensiveShield and (info.SelfCast or info.AllTargets or info.AllyTarget) then
                                desc.Score = 90 + (tonumber(info.AbsorbBase) or 8) * 3 + (info.Cooldown or 0) * 4 + partyBuffBoost
                                table.insert(shieldBucket, desc)
                                -- Party/ally defensive shields also qualify as proactive party support when party is present
                                if hasPartyAllies and desc.IsPartySupport then
                                    table.insert(buffBucket, desc)
                                end
                            elseif not info.AllyTarget or #livingAllies > 0 then
                                desc.Score = 30 + (info.AbsorbBase or 0) * 2 + (info.Cooldown or 0) * 4 + (info.ManaCost or 0) * 0.2 + partyBuffBoost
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
        table.sort(shieldBucket, sortByScoreDesc)
        table.sort(attackBucket, sortByScoreDesc)
        table.sort(buffBucket, sortByScoreDesc)

        local function tryEmergencyHeal()
            local selfLow = hpRatio < Config.CombatHealThreshold
            local allyLow = lowestAllyHpRatio < Config.CombatHealThreshold
            if not selfLow and not allyLow then
                return nil
            end
            for _, sk in ipairs(healBucket) do
                if selfLow or sk.CanHealAllies then
                    setStatus((allyLow and not selfLow and "Combat: Heal Ally -> " or "Combat: Heal -> ") .. sk.Name)
                    local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                    if res then return res end
                end
            end
            if selfLow and isMyTurn and not isSubUnit and Config.AutoUsePotions then
                local potItem, potName = findCombatPotion()
                if potItem then
                    setStatus("Combat: Potion -> " .. tostring(potName))
                    local okPot, potRes = pcall(InventoryHandler.UseCombatItem, InventoryHandler, potItem)
                    if okPot and potRes then
                        return potRes
                    end
                end
            end
            if selfLow or allyLow then
                for _, sk in ipairs(shieldBucket) do
                    if selfLow or sk.CanHealAllies then
                        setStatus((allyLow and not selfLow and "Combat: Party Shield -> " or "Combat: Shield/Counter -> ") .. sk.Name)
                        local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                        if res then return res end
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

        -- 1.5. Oriel & Sable (Twins) & Monarch Boss Special Mechanics AI
        -- A. Guard when marked by Elowen's Judgement, Crownfall, or Monarch Judged (cuts dmg to 1/3 + avoids permanent Scar!)
        local selfMarkedJudgement = unitHasEffect(char, "TwinsJudgement")
            or unitHasEffect(char, "TwinsCrownfall")
            or unitHasEffect(char, "Judged")
        if selfMarkedJudgement and Config.AutoGuard and isMyTurn and not isSubUnit then
            local okRest, guardRest = pcall(UI.GuardRest, UI)
            local isDrowning = char:GetAttribute("Drowning") == true
            local isChained = char:GetAttribute("Chained") ~= nil
            if not isDrowning and not isChained and ((okRest and guardRest or 0) < 2) then
                setStatus("Boss AI: Guarding Judgement/Crownfall!")
                local okG, gRes = pcall(UI.SubmitSelection, UI, {
                    User = "Player",
                    SelectionType = "Guard",
                })
                if okG and gRes then
                    return handleCastOutcome(gRes)
                end
            end
        end

        -- B. Intercede for ally marked with TwinsCrownfall (when carrying Elowen's Token)
        if usableById["Intercede"] and #livingAllies >= 2 then
            for _, ally in ipairs(livingAllies) do
                if ally ~= char and unitHasEffect(ally, "TwinsCrownfall") and ally:GetAttribute("Order") ~= nil then
                    setStatus("Boss AI: Interceding Crownfall!")
                    local okInt, intRes = pcall(UI.SubmitSelection, UI, {
                        User = "Player",
                        SelectionType = "Action",
                        Selection = "Intercede",
                        Target = ally:GetAttribute("Order"),
                    })
                    if okInt and intRes then
                        return handleCastOutcome(intRes)
                    end
                end
            end
        end

        -- C. PullFree on Pinioned ally (frees them from Sable's gold quills + crashes Sable's Stoop!)
        if usableById["PullFree"] and #livingAllies >= 2 then
            for _, ally in ipairs(livingAllies) do
                if ally ~= char and unitHasEffect(ally, "Pinioned") and ally:GetAttribute("Order") ~= nil then
                    setStatus("Boss AI: Pulling Free Pinioned Ally!")
                    local okPF, pfRes = pcall(UI.SubmitSelection, UI, {
                        User = "Player",
                        SelectionType = "Action",
                        Selection = "PullFree",
                        Target = ally:GetAttribute("Order"),
                    })
                    if okPF and pfRes then
                        return handleCastOutcome(pfRes)
                    end
                end
            end
        end

        -- D. Take Elowen's Token from Oriel's body when healthy (grants Elowen's Ward + blocks Sable Read in party)
        if usableById["TakeToken"] and hpRatio >= 0.45 then
            setStatus("Boss AI: Taking Elowen's Token!")
            local okTT, ttRes = pcall(UI.SubmitSelection, UI, {
                User = "Player",
                SelectionType = "Action",
                Selection = "TakeToken",
            })
            if okTT and ttRes then
                return handleCastOutcome(ttRes)
            end
        end

        -- E. Spare Lucid Oriel if all living enemies are Lucid (grants Resolve -> frees Oriel's Spirit in Act II!)
        if #enemies > 0 then
            local allLucid = true
            for _, e in ipairs(enemies) do
                if not e.IsLucid then
                    allLucid = false
                    break
                end
            end
            if allLucid then
                for _, sk in ipairs(healBucket) do
                    if hpRatio < 0.92 or sk.CanHealAllies then
                        setStatus("Boss AI: Sparing Lucid Oriel (Heal)")
                        local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                        if res then return handleCastOutcome(res) end
                    end
                end
                for _, sk in ipairs(shieldBucket) do
                    setStatus("Boss AI: Sparing Lucid Oriel (Shield)")
                    local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                    if res then return handleCastOutcome(res) end
                end
                for _, sk in ipairs(buffBucket) do
                    setStatus("Boss AI: Sparing Lucid Oriel (Buff)")
                    local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                    if res then return handleCastOutcome(res) end
                end
                setStatus("Boss AI: Sparing Lucid Oriel (Guard/Focus)")
                local fbRes = forceSafeFallback(char)
                if fbRes then return handleCastOutcome(fbRes) end
                turnStartTime = nil
                return Config.LoopInterval
            end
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
                    elseif (desc.Heal > 0 and not (desc.TotalDmg > 0) and not desc.Info.Blessings) then
                        local relevantHpRatio = desc.CanHealAllies and lowestPartyHpRatio or hpRatio
                        if relevantHpRatio > 0.92 then
                            validContext = false
                        end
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

        -- 5. Smart Auto-Scoring Fallback (Proactive Party Support in 2P/Party -> Offensive -> Buff)
        -- Verified via MCP: `UI:LivingAllies()` includes self, so `hasPartyAllies` (`#livingAllies >= 2`) accurately detects 2P/party.
        if hasPartyAllies and manaRatio >= 0.45 and #buffBucket > 0 then
            local hasImmediateLethal = false
            local topAtk = attackBucket[1]
            if topAtk and topAtk.TotalDmg and topAtk.TotalDmg > 0 then
                for _, e in ipairs(enemies) do
                    if topAtk.TotalDmg >= e.EffHp then
                        hasImmediateLethal = true
                        break
                    end
                end
            end
            if not hasImmediateLethal then
                local nowClock = os.clock()
                local blessCap = (ActionData.Bless and ActionData.Bless.Values and tonumber(ActionData.Bless.Values.Cap)) or 3
                for _, sk in ipairs(buffBucket) do
                    if sk.IsPartySupport then
                        local worthCasting = true
                        if sk.Info.Blessings then
                            worthCasting = false
                            for _, ally in ipairs(livingAllies) do
                                if typeof(ally) == "Instance" and not ally:GetAttribute("Dead") and (tonumber(ally:GetAttribute("Blessings")) or 0) < blessCap then
                                    worthCasting = true
                                    break
                                end
                            end
                        elseif (sk.Info.Cooldown or 0) == 0 then
                            local prevAt = lastPartyBuffAt[sk.Name] or 0
                            if (nowClock - prevAt) < 8 then
                                worthCasting = false
                            end
                        end
                        if worthCasting then
                            setStatus("Combat: Party Support -> " .. sk.Name)
                            local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
                            if res then
                                lastPartyBuffAt[sk.Name] = nowClock
                                return handleCastOutcome(res)
                            end
                        end
                    end
                end
            end
        end

        for _, sk in ipairs(attackBucket) do
            setStatus("Combat: " .. sk.Name .. " [" .. Config.TargetPriority .. "]")
            local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
            if res then return handleCastOutcome(res) end
        end

        for _, sk in ipairs(buffBucket) do
            setStatus("Combat: Buff -> " .. sk.Name)
            local res = executeSkillDescriptor(sk, mana, enemies, livingAllies, fallenAllies)
            if res then
                lastPartyBuffAt[sk.Name] = os.clock()
                return handleCastOutcome(res)
            end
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

    local function pickOptimalSceneMinigameChoice(choices)
        if not Config.AutoMinigame or #choices == 0 then
            return nil, nil
        end

        local evScene = UI.EventScene

        -- 1. ShellGame 3D Cup-Shuffle Tracker (Reads live Shell.Pea, Shell.At, and Shell.Palmed!)
        if evScene and type(evScene.Shell) == "table" then
            local shell = evScene.Shell
            -- Check if we are on the cup-picking node ("left cup", "middle cup", "right cup")
            local cupSlotMap = {}
            for _, ch in ipairs(choices) do
                if ch.Text:find("left cup", 1, true) then
                    cupSlotMap[1] = ch.Index
                elseif ch.Text:find("middle cup", 1, true) then
                    cupSlotMap[2] = ch.Index
                elseif ch.Text:find("right cup", 1, true) then
                    cupSlotMap[3] = ch.Index
                end
            end
            if next(cupSlotMap) ~= nil then
                local peaCup = shell.Pea
                local winningSlot = (peaCup and type(shell.At) == "table" and shell.At[peaCup]) or 2
                local targetChoice = cupSlotMap[winningSlot] or choices[1].Index
                return targetChoice, "ShellGame: Pea at Slot #" .. tostring(winningSlot)
            end

            -- Round 1 win -> ALWAYS "take the winnings" (Round 2 "double or nothing" is Rigged/Palmed!)
            for _, ch in ipairs(choices) do
                if ch.Text:find("take the winnings", 1, true) or ch.Text:find("leave while you're ahead", 1, true) then
                    return ch.Index, "ShellGame: Banking Winnings"
                end
            end

            -- Initial bet if player has >= 20 gold; otherwise or if cheated, kick the crate for 70-100g!
            local gold = getPlayerGold()
            for _, ch in ipairs(choices) do
                if ch.Text:find("bet 20 gold", 1, true) and (gold == nil or gold >= 20) then
                    return ch.Index, "ShellGame: Betting 20g"
                end
            end
            for _, ch in ipairs(choices) do
                if ch.Text:find("kick the crate", 1, true) or ch.Text:find("fight for the purse", 1, true) then
                    return ch.Index, "ShellGame: Flipping Crate"
                end
            end
        end

        -- 2. RiddlingRaven 3D Event Auto-Solver (Answers all 3 riddles -> Claims Hoard!)
        if (evScene and type(evScene.Raven) == "table") or UI.VoteMode == "Scene" or UI.VoteMode == "Event" then
            -- Gather active scene/event prompt dialogue text
            local promptBuilder = {}
            if evScene and evScene.Frame then
                for _, desc in ipairs(evScene.Frame:GetDescendants()) do
                    if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" then
                        table.insert(promptBuilder, desc.Text)
                    end
                end
            end
            if UI.MainUI and UI.MainUI:FindFirstChild("UI") and UI.MainUI.UI:FindFirstChild("Voting") then
                local evStage = UI.MainUI.UI.Voting.Stage:FindFirstChild("Event")
                if evStage and evStage.Visible then
                    for _, desc in ipairs(evStage:GetDescendants()) do
                        if desc:IsA("TextLabel") and desc.Visible and desc.Text ~= "" then
                            table.insert(promptBuilder, desc.Text)
                        end
                    end
                end
            end
            local expectedAns = solveRiddleAnswerFromText(table.concat(promptBuilder, " "))
            if expectedAns then
                for _, ch in ipairs(choices) do
                    local optNorm = normalizeRiddleKey(ch.Text)
                    if optNorm == expectedAns or optNorm:find(expectedAns, 1, true) or expectedAns:find(optNorm, 1, true) then
                        return ch.Index, "Riddle Solved: Option #" .. tostring(ch.Index)
                    end
                end
            end

            -- Advance through all 3 Raven riddles to claim the full Hoard!
            for _, ch in ipairs(choices) do
                if ch.Text:find("claim the hoard", 1, true)
                    or ch.Text:find("hear the first riddle", 1, true)
                    or ch.Text:find("hear the second riddle", 1, true)
                    or ch.Text:find("hear the last riddle", 1, true)
                then
                    return ch.Index, "Raven: Advancing Hoard"
                end
            end
        end

        -- 3. TrollBridge Safe Sneak (unless AutoSummonBoss wants to fight the Bridge Troll when healthy)
        for _, ch in ipairs(choices) do
            if ch.Text:find("sneak across", 1, true) or ch.Text:find("keep low", 1, true) then
                local hpRatio = getUnitVitals()
                if not (Config.AutoSummonBoss and hpRatio >= Config.AvoidBossThreshold) then
                    return ch.Index, "TrollBridge: Sneaking Across"
                end
            end
        end

        return nil, nil
    end

    local lastEventPromptSig = ""
    local lastVotedPromptSig = ""
    local lastTriedEventIdx = nil
    local eventOptionTryCounts = {}
    local eventRejectedIndices = {}

    local function buildEventPromptSignature(choices)
        local parts = { tostring(UI.VoteMode or "") }
        pcall(function()
            local evStage = UI.MainUI.UI.Voting.Stage.Event
            if evStage and evStage.Visible then
                local storyBody = evStage:FindFirstChild("Column")
                    and evStage.Column:FindFirstChild("Story")
                    and evStage.Column.Story:FindFirstChild("Body")
                if storyBody and storyBody.Text ~= "" then
                    table.insert(parts, storyBody.Text)
                end
            end
        end)
        pcall(function()
            if UI.EventScene and UI.EventScene.Frame and UI.EventScene.Frame.Visible then
                local cap = UI.EventScene.Frame:FindFirstChild("Caption")
                if cap then
                    for _, d in ipairs(cap:GetDescendants()) do
                        if d:IsA("TextLabel") and d.Visible and d.Text ~= "" then
                            table.insert(parts, d.Text)
                        end
                    end
                end
            end
        end)
        for _, ch in ipairs(choices) do
            table.insert(parts, tostring(ch.Index) .. ":" .. tostring(ch.Text))
        end
        return table.concat(parts, "|")
    end

    local function fireEventVoteOption(idx)
        applyHumanizedDelay()
        pcall(function()
            PlayerRequest:FireServer("SetVote", idx)
        end)
        if UI.VoteMode == "Scene" and UI.EventScene and not UI.EventScene.Locked then
            pcall(UI.EventScene.Vote, UI.EventScene, idx)
        end
        local optBtn = (type(UI.EventOptions) == "table" and UI.EventOptions[idx])
            or (UI.EventScene and type(UI.EventScene.Chips) == "table" and UI.EventScene.Chips[idx])
        if typeof(optBtn) == "Instance" and optBtn:IsA("GuiButton") then
            callWithIdentity(EXECUTOR_IDENTITY, function()
                if type(firesignal) == "function" then
                    pcall(firesignal, optBtn.Activated)
                end
            end)
        end
    end

    local function pickClassUpgradeEventChoice(choices, promptSig)
        if not Config.AutoClassUpgrade or #choices == 0 then
            return nil, nil
        end

        local eligible, eligInfo = canUpgradeClass()
        local promptMatchesClass, matchedSub = matchesClassUpgradeText(promptSig)
        if not eligible and not promptMatchesClass then
            return nil, nil
        end

        local function isRetreatOption(lowTxt)
            return lowTxt:find("head back", 1, true)
                or lowTxt:find("turn back", 1, true)
                or lowTxt:find("walk away", 1, true)
                or lowTxt:find("leave", 1, true)
                or lowTxt:find("refuse", 1, true)
                or lowTxt:find("flee", 1, true)
                or lowTxt:find("run", 1, true)
        end

        -- 1. Direct option text matching Subclass / Trial / Advance keywords
        for _, ch in ipairs(choices) do
            local low = ch.Text
            if not isRetreatOption(low) then
                local hitKw, subId = matchesClassUpgradeText(low)
                if hitKw
                    or low:find("head inside", 1, true)
                    or low:find("step inside", 1, true)
                    or low:find("enter the", 1, true)
                    or low:find("accept", 1, true)
                    or low:find("embrace", 1, true)
                    or low:find("swear", 1, true)
                    or low:find("claim", 1, true)
                    or low:find("challenge", 1, true)
                    or low:find("talk", 1, true)
                    or low:find("speak", 1, true)
                    or low:find("listen", 1, true)
                then
                    local tag = subId or matchedSub or (eligInfo and eligInfo.TargetSubclass) or "Subclass"
                    return ch.Index, "Class Upgrade (" .. tostring(tag) .. "): Option #" .. tostring(ch.Index)
                end
            end
        end

        -- 2. If the event scene itself is a Subclass Trial threshold (e.g. HedgewoodThreshold), pick first non-retreat option
        if promptMatchesClass then
            for _, ch in ipairs(choices) do
                if not isRetreatOption(ch.Text) then
                    local tag = matchedSub or (eligInfo and eligInfo.TargetSubclass) or "Subclass"
                    return ch.Index, "Class Trial (" .. tostring(tag) .. "): Advancing #" .. tostring(ch.Index)
                end
            end
        end

        return nil, nil
    end

    local function handleEvent()
        local choices = collectEventChoices()
        local promptSig = buildEventPromptSignature(choices)
        local hasBossDialogue = false
        for _, ch in ipairs(choices) do
            if ch.Text:find("draw your weapons", 1, true) or isBossSummonEventText(ch.Text) then
                hasBossDialogue = true
                break
            end
        end
        local hasUpgradeEvent = Config.AutoClassUpgrade and (matchesClassUpgradeText(promptSig))

        if not Config.AutoVoteEvents and not (Config.AutoSummonBoss and hasBossDialogue) and not hasUpgradeEvent then
            setStatus("Event: Manual")
            return Config.LoopInterval
        end

        if UI.VoteMode == "Scene" and UI.EventScene and UI.EventScene.Locked then
            setStatus("Event: Waiting for scene...")
            return Config.LoopInterval
        end

        if promptSig ~= lastEventPromptSig then
            lastEventPromptSig = promptSig
            lastTriedEventIdx = nil
            table.clear(eventOptionTryCounts)
            table.clear(eventRejectedIndices)
        end

        local now = os.clock()
        local okVote, myVote = pcall(UI.GetPlayerVote, UI, LocalPlayer.Name)

        -- Guard against stale UI.Votes across multi-step Card Events & retry if stuck > 3.5s
        if okVote and myVote ~= nil and lastVotedPromptSig == promptSig and (now - lastVoteAt) < 3.5 then
            setStatus("Event: Voted #" .. tostring(myVote))
            return Config.LoopInterval
        end

        -- Use a slightly longer post-vote debounce in 3D Scene mode where GetPlayerVote / scene replication can lag,
        -- and require >= 2 unacknowledged tries before temporarily deprioritizing an option (never permanently discarded!)
        local voteRetryWindow = (UI.VoteMode == "Scene") and 1.45 or 0.95
        if now - lastVoteAt >= voteRetryWindow then
            if lastVotedPromptSig == promptSig and lastTriedEventIdx ~= nil and (not okVote or myVote == nil) then
                local tries = (eventOptionTryCounts[lastTriedEventIdx] or 0) + 1
                eventOptionTryCounts[lastTriedEventIdx] = tries
                if tries >= 2 then
                    eventRejectedIndices[lastTriedEventIdx] = true
                end
            end

            local availableChoices = {}
            for _, ch in ipairs(choices) do
                if not eventRejectedIndices[ch.Index] then
                    table.insert(availableChoices, ch)
                end
            end
            if #availableChoices == 0 and #choices > 0 then
                table.clear(eventOptionTryCounts)
                table.clear(eventRejectedIndices)
                availableChoices = choices
            end

            lastVoteAt = now
            local hpRatio = getUnitVitals()
            local chosenIdx = 1
            local customReason = nil

            if #availableChoices > 0 then
                chosenIdx = availableChoices[1].Index

                -- Priority 1: Class Upgrade / Subclass Trial Event Choice when eligible & healthy
                local upgIdx, upgReason = nil, nil
                if hpRatio >= 0.30 then
                    upgIdx, upgReason = pickClassUpgradeEventChoice(availableChoices, promptSig)
                end

                if upgIdx ~= nil and not eventRejectedIndices[upgIdx] then
                    chosenIdx = upgIdx
                    customReason = upgReason
                else
                    local smartIdx, smartStatus = pickOptimalSceneMinigameChoice(availableChoices)
                    if smartIdx ~= nil and not eventRejectedIndices[smartIdx] then
                        chosenIdx = smartIdx
                        customReason = smartStatus
                    else
                        local pickedBossOpt = false

                        -- Prefer Boss summon / challenge / intro options when healthy and AutoSummonBoss is ON
                        if Config.AutoSummonBoss and hpRatio >= 0.45 then
                            for _, ch in ipairs(availableChoices) do
                                if isBossSummonEventText(ch.Text) then
                                    chosenIdx = ch.Index
                                    pickedBossOpt = true
                                    break
                                end
                            end
                        end

                        if not pickedBossOpt and hpRatio < 0.45 then
                            for _, ch in ipairs(availableChoices) do
                                if not isDangerousEventText(ch.Text) and not isBossSummonEventText(ch.Text) then
                                    chosenIdx = ch.Index
                                    break
                                end
                            end
                        end
                    end
                end
            end

            lastVotedPromptSig = promptSig
            lastTriedEventIdx = chosenIdx
            setStatus(customReason or ("Event: Selecting Option #" .. tostring(chosenIdx)))
            fireEventVoteOption(chosenIdx)
        end
        return 0.45
    end

    local function is2DEventActive()
        if UI.VoteMode == "Event" or UI.VoteMode == "Scene" then
            return true
        end
        -- Only fall back to Stage.Event.Visible when VoteMode is nil AND Voting.Stage + EventOptions are genuinely active
        -- (UpdateVote sets VoteMode = nil without hiding Stage.Event, so never hijack Paths/Oaths/Omens!)
        if UI.VoteMode ~= nil then
            return false
        end
        local okVis, vis = pcall(function()
            local voting = UI.MainUI.UI.Voting
            return voting.Visible == true
                and voting.Stage.Visible == true
                and voting.Stage.Event.Visible == true
                and type(UI.EventOptions) == "table"
                and next(UI.EventOptions) ~= nil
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
            local pickIdx = 1
            if mode == "Oaths" and UI.Oaths and type(UI.Oaths.KeepIndex) == "number" then
                pickIdx = UI.Oaths.KeepIndex
            end
            lastVoteAt = os.clock()
            setStatus("Voting: " .. tostring(mode) .. " #" .. tostring(pickIdx))
            applyHumanizedDelay()
            pcall(function()
                PlayerRequest:FireServer("SetVote", pickIdx)
            end)
            return 0.6
        end

        if mode == "Paths" and type(UI.PathCards) == "table" then
            local hpRatio = getUnitVitals()
            local subclassFeatureOn = (Config.PrioritizeSubclass ~= false) and (Config.AutoClassUpgrade ~= false)
            local canPromoteClass = subclassFeatureOn and select(1, canUpgradeClass())
            local curClass = getCurrentClassName()
            local notAlreadyPromoted = not (type(ClassData) == "table" and ClassData[curClass] and type(ClassData[curClass].Parent) == "string")

            -- Build rank lookup from user-defined Config.PathPriority: score = 100 - (rankIndex * 15)
            local orderedPathTypes = normalizePathPriorityList(Config.PathPriority)
            local rankScoreByCategory = {}
            for rankIdx, catName in ipairs(orderedPathTypes) do
                rankScoreByCategory[catName] = 100 - (rankIdx * 15)
            end

            local preset = tostring(Config.FarmPreset or "Balanced")
            local bestIndex = nil
            local bestScore = -1e9
            local bestReason = nil

            local cachedWalkingEncounterTitles = nil
            local function isWalkingEncounterCard(roomTypeStr, titleStr, catName)
                local titleLow = tostring(titleStr or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
                if titleLow:find("waystation", 1, true) then
                    return false
                end
                if catName == "Gather" then
                    return true
                end
                if roomTypeStr:find("GATHER", 1, true)
                    or roomTypeStr:find("CAVE", 1, true)
                    or roomTypeStr:find("DELVE", 1, true)
                    or roomTypeStr:find("CAIRN", 1, true)
                    or roomTypeStr:find("STRONGHOLD", 1, true)
                    or roomTypeStr:find("EXPEDITION", 1, true)
                    or roomTypeStr:find("GROTTO", 1, true)
                then
                    return true
                end

                if not cachedWalkingEncounterTitles then
                    cachedWalkingEncounterTitles = {
                        ["coven's cave"] = true,
                        ["the goblin fort"] = true,
                        ["the heart tree"] = true,
                        ["the hedgewood"] = true,
                        ["the delvers' hoard"] = true,
                        ["the pale hedge"] = true,
                        ["the red cairn"] = true,
                        ["rootmaw cave"] = true,
                        ["the saintsmire"] = true,
                        ["the stormbreak"] = true,
                        ["the tithe hold"] = true,
                        ["the collapse"] = true,
                        ["the night shift"] = true,
                        ["the sapworks"] = true,
                        ["the grotto"] = true,
                    }
                    pcall(function()
                        local dataFolder = ReplicatedStorage:FindFirstChild("Data")
                        local encFolder = dataFolder and dataFolder:FindFirstChild("Encounters")
                        if encFolder then
                            for _, mod in ipairs(encFolder:GetChildren()) do
                                if mod:IsA("ModuleScript") then
                                    local okReq, enc = pcall(require, mod)
                                    if okReq and type(enc) == "table" and (enc.MapType == "Gather" or enc.EncounterType == "Gather") then
                                        if type(enc.MapName) == "string" and enc.MapName ~= "" then
                                            cachedWalkingEncounterTitles[enc.MapName:lower()] = true
                                        end
                                        cachedWalkingEncounterTitles[mod.Name:lower()] = true
                                    end
                                end
                            end
                        end
                    end)
                end

                if titleLow ~= "" and cachedWalkingEncounterTitles[titleLow] then
                    return true
                end
                return false
            end

            for i, card in pairs(UI.PathCards) do
                if type(i) == "number"
                    and i ~= UI.LobbyVoteIndex
                    and i ~= UI.RestVoteIndex
                then
                    local styleLbl = UI.PathStyles and UI.PathStyles[i] and UI.PathStyles[i].Label
                    local cardLbl = card and card:FindFirstChild("TypeLabel", true)
                    local roomType = tostring(styleLbl or (cardLbl and cardLbl.Text) or ""):upper()
                    local isVeiled = card and card:GetAttribute("Veiled") == true

                    local nameLbl = card and card:FindFirstChild("NameLabel", true)
                    local descLbl = card and card:FindFirstChild("Description", true)
                    local cardTitle = tostring((nameLbl and nameLbl.Text) or "")
                    local cardDesc = tostring((descLbl and descLbl.Text) or ""):gsub("<[^>]+>", " ")
                    local combinedCardText = cardTitle .. " " .. cardDesc .. " " .. roomType

                    local isSubclassCard, targetSub = false, nil
                    if subclassFeatureOn and notAlreadyPromoted and not isVeiled then
                        local hitSub, subName = matchesClassUpgradeText(combinedCardText)
                        if roomType:find("CAIRN") and curClass == "Warrior" then
                            hitSub = true
                            subName = subName or "Berserker"
                        end
                        if hitSub and (canPromoteClass or preset == "Class Upgrade Rush" or cardDesc:lower():find("summons", 1, true) or roomType:find("CAIRN")) then
                            isSubclassCard = true
                            targetSub = subName
                        end
                    end

                    -- Classify card into one of: Subclass, Camp, Event, Gather, Fight, Boss, Veiled
                    local category = "Fight"
                    if isSubclassCard then
                        category = "Subclass"
                    elseif isVeiled and roomType == "" then
                        category = "Veiled"
                    elseif roomType:find("CAMP") or roomType:find("REST") then
                        category = "Camp"
                    elseif roomType:find("BOSS") or roomType:find("GUARDIAN") or roomType:find("CAIRN") then
                        category = "Boss"
                    elseif roomType:find("EVENT") or roomType:find("SHRINE") then
                        category = "Event"
                    elseif roomType:find("GATHER") or roomType:find("CAVE") or roomType:find("DELVE") then
                        category = "Gather"
                    elseif roomType:find("DESCENT") then
                        category = "Fight"
                    elseif isVeiled then
                        category = "Veiled"
                    end

                    local score = rankScoreByCategory[category] or 40
                    local cardReason = nil

                    -- 1. Subclass Priority Bonus when PrioritizeSubclass & eligible
                    if category == "Subclass" and hpRatio >= 0.30 then
                        score = score + ((preset == "Class Upgrade Rush") and 200 or 160)
                        cardReason = "Voting: Subclass (" .. tostring(targetSub or cardTitle) .. ") #" .. tostring(i)
                    end

                    -- 2. HP Threshold Adjustments (CampPathThreshold boost & AvoidBossThreshold penalty)
                    if category == "Camp" then
                        if hpRatio < Config.CampPathThreshold then
                            score = score + 95
                        elseif hpRatio >= 0.90 and orderedPathTypes[1] ~= "Camp" and preset ~= "Safe Survival" then
                            score = score - 20
                        end
                    elseif category == "Boss" then
                        if hpRatio < Config.AvoidBossThreshold then
                            score = score - 85
                        elseif preset == "Boss Rush" then
                            score = score + 85
                        end
                    end

                    if roomType:find("DESCENT") then
                        score = score + ((preset == "Boss Rush" or preset == "Class Upgrade Rush") and 55 or 18)
                    end

                    -- 3. Optional FarmPreset nudges when user selected a specialized preset
                    if preset == "Gather / Gold" then
                        if category == "Gather" then score = score + 65 end
                        if category == "Event" then score = score + 35 end
                    elseif preset == "Safe Survival" then
                        if category == "Camp" and hpRatio < 0.85 then score = score + 60 end
                        if category == "Event" then score = score + 25 end
                        if roomType:find("ELITE") then score = score - 35 end
                    end

                    -- 4. Avoid Walking / Gather Encounters when AvoidWalkingRooms is ON (picks Fight/Event/Camp/Combat Boss first!)
                    if Config.AvoidWalkingRooms and not isVeiled and isWalkingEncounterCard(roomType, cardTitle, category) then
                        score = score - 400
                        cardReason = string.format("Voting [AvoidWalk Fallback]: %s (#%d)", (cardTitle ~= "" and cardTitle or category), i)
                    end

                    if score > bestScore then
                        bestScore = score
                        bestIndex = i
                        bestReason = cardReason or string.format("Voting [%s]: %s (#%d)", preset, category, i)
                    end
                end
            end

            if bestIndex then
                lastVoteAt = os.clock()
                setStatus(bestReason or ("Voting: Path #" .. tostring(bestIndex)))
                applyHumanizedDelay()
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

        -- 2. Auto-Accept Bounty at Camp (Unified moveAndInteract -> BountyBoard)
        if state == "Camp" and Config.AutoBountyAccept and not campSession.BountyChecked then
            if GameFolder:GetAttribute("BountyId") ~= nil then
                campSession.BountyChecked = true
            elseif UI.Bounty then
                local interactables = workspace:FindFirstChild("Interactables")
                local board = interactables and interactables:FindFirstChild("BountyBoard")
                local part = board and board:FindFirstChild("InteractionPart")
                local boardMode = board and board:GetAttribute("BountyMode")

                if board and part and boardMode == "Offer" and canAttemptBossTrigger(board) then
                    pcall(InventoryHandler.Close, InventoryHandler)

                    local function tryAcceptBountyRemote()
                        for slotIdx = 1, 3 do
                            local okRem, remRes = invokeWithTimeout(InteractRequest, 4.5, "Interact", board, slotIdx)
                            if okRem and remRes then
                                task.wait(0.20)
                                return true
                            end
                        end
                        return GameFolder:GetAttribute("BountyId") ~= nil
                    end

                    moveAndInteract(board, nil, {
                        Label = "BountyBoard",
                        CooldownOnly = true,
                        Timeout = 14,
                        AllowedStates = { Camp = true },
                        CheckDone = function()
                            return GameFolder:GetAttribute("BountyId") ~= nil
                        end,
                        RemoteProbe = tryAcceptBountyRemote,
                        OnInRange = function()
                            if tryAcceptBountyRemote() then
                                campSession.BountyChecked = true
                                return true
                            end
                            if ClientHandler.State == "Camp" and board.Parent then
                                pcall(UI.Bounty.OpenBoard, UI.Bounty, board)
                                task.wait(0.20)
                                for slotIdx = 1, 3 do
                                    local okCan, canPick = pcall(UI.Bounty.CanChoose, UI.Bounty, slotIdx)
                                    if okCan and canPick then
                                        setStatus("Camp: Accepting Bounty #" .. tostring(slotIdx))
                                        pcall(UI.Bounty.Choose, UI.Bounty, slotIdx)
                                        task.wait(0.25)
                                        break
                                    end
                                end
                                pcall(UI.Bounty.CloseBoard, UI.Bounty)
                            end
                            campSession.BountyChecked = true
                            return GameFolder:GetAttribute("BountyId") ~= nil
                        end,
                    })

                    if GameFolder:GetAttribute("BountyId") ~= nil then
                        campSession.BountyChecked = true
                    end
                elseif board and boardMode ~= "Offer" then
                    campSession.BountyChecked = true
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
                                local gain = evaluateGearUpgradeGain(st.Result, cmp, profile, true)
                                if gain > bestGain then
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
                            local okAwk, awkRes = invokeWithTimeout(RequestPlayer, 4.5, "Awaken", { Item = item.Instance })
                            task.wait(0.35)
                            if okAwk and awkRes then
                                runAutoEquipPass(profile)
                                break
                            end
                        end
                    end
                end
                if type(InventoryHandler.HideAltar) == "function" then
                    pcall(InventoryHandler.HideAltar, InventoryHandler)
                elseif type(InventoryHandler.CloseAwaken) == "function" then
                    pcall(InventoryHandler.CloseAwaken, InventoryHandler)
                end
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
            local curCls = getCurrentClassName()
            local guardIter = 0
            while Running and guardIter < 30 do
                local okSpend, canSpend = pcall(InventoryHandler.CanSpendPoints, InventoryHandler)
                if not (okSpend and canSpend) then break end
                guardIter = guardIter + 1

                local statName = nil
                if curCls == "Stormslinger" then
                    -- Stormslinger custom build: Top up DEX to 10 -> 2:1 CON:STR until 20 CON -> Full pivot into STR
                    local liveChar = LocalPlayer.Character
                    local dexVal = liveChar and tonumber(liveChar:GetAttribute("Dexterity")) or 0
                    local conVal = liveChar and tonumber(liveChar:GetAttribute("Constitution")) or 0
                    if dexVal < 10 then
                        statName = "Dexterity"
                    elseif conVal < 20 then
                        env.GrimwildsStormStatStep = (tonumber(env.GrimwildsStormStatStep) or 0) + 1
                        statName = ((env.GrimwildsStormStatStep % 3) ~= 0) and "Constitution" or "Strength"
                    else
                        statName = "Strength"
                    end
                else
                    statFlip = not statFlip
                    statName = statFlip and profile.Primary or profile.Secondary
                end

                setStatus(state .. ": +1 " .. statName)
                local okInv, spent = invokeWithTimeout(RequestPlayer, 4.5, "SpendStatPoint", statName)
                if not (okInv and spent) then break end
                task.wait(0.15)
            end
        end

        -- 11. Ready Up (Camp uses SetVote 1; Regroup uses UI.Regroup:Answer("Go") / PlayerRequest("Regroup", "Go"))
        if Config.AutoCampReady then
            if state == "Regroup" then
                local regroupUI = UI.Regroup
                local regState = regroupUI and (regroupUI.State or (type(regroupUI.Decode) == "function" and select(2, pcall(regroupUI.Decode, regroupUI))))
                local openVote = type(regState) == "table" and regState.Vote or nil
                local myUid = tostring(LocalPlayer.UserId)
                local alreadyAnswered = openVote and type(openVote.Yes) == "table" and table.find(openVote.Yes, myUid) ~= nil

                if not alreadyAnswered and os.clock() - lastVoteAt >= 1.2 then
                    lastVoteAt = os.clock()
                    setStatus("Regroup: Readying Up ('Go')...")
                    local voteKind = (openVote and openVote.Kind) or "Go"
                    local voteTarget = openVote and openVote.Target or nil
                    if regroupUI and type(regroupUI.Answer) == "function" then
                        pcall(regroupUI.Answer, regroupUI, voteKind, voteTarget)
                    else
                        pcall(function()
                            PlayerRequest:FireServer("Regroup", voteKind, voteTarget)
                        end)
                    end
                else
                    setStatus("Regroup: Ready (Waiting)")
                end
            else
                local alreadyVoted = false
                if UI.Camp and type(UI.Camp.Votes) == "table" then
                    alreadyVoted = table.find(UI.Camp.Votes[1] or {}, LocalPlayer.Name) ~= nil
                else
                    local okV, v = pcall(UI.GetPlayerVote, UI, LocalPlayer.Name)
                    alreadyVoted = (okV and v ~= nil)
                end

                if not alreadyVoted and os.clock() - lastVoteAt >= 1.2 then
                    lastVoteAt = os.clock()
                    setStatus("Camp: Readying Up...")
                    pcall(function()
                        PlayerRequest:FireServer("SetVote", 1)
                    end)
                else
                    setStatus("Camp: Ready (Waiting)")
                end
            end
        else
            setStatus(state .. ": Manual Ready")
        end

        return Config.LoopInterval
    end

    -- ========================================================================
    -- 6. UNIFIED GATHER, AUTO-MINIGAME SOLVER & BOSS DOOR/SUMMON TRIGGER
    -- ========================================================================
    local GATHER_NODE_NAMES = {
        Forage = true,
        Vein = true,
        GatherNode = true,
        Secret = true,
        RingSkeleton = true,
        Sleeper = true,
        Key = true,
        WebSack = true,
        Cache = true,
        Chest = true,
        Corpse = true,
        Remains = true,
        Glint = true,
        Hoard = true,
        Larder = true,
        Knot = true,
        Whetstone = true,
        Candle = true,
        Holdout = true,
    }
    local EXCLUDED_GATHER_MODELS = {
        BountyBoard = true,
        CampStation = true,
        CaveMouth = true,
        Torch = true,
        TorchBracket = true,
        SecretWall = true,
        Vendor = true,
        ArmWrestleSeat = true,
        LanternDock = true,
    }
    local NON_BOSS_GATHER_OBJECTS = {
        Forage = true,
        Vein = true,
        GatherNode = true,
        Secret = true,
        RingSkeleton = true,
        Sleeper = true,
        Key = true,
        WebSack = true,
        Cache = true,
        Chest = true,
        Corpse = true,
        Remains = true,
        Feat = true,
        BountyBoard = true,
        CampStation = true,
        ArmWrestleSeat = true,
        LanternDock = true,
        Villager = true,
        Vendor = true,
    }
    local BOSS_TRIGGER_KEYWORDS = {
        "door", "gate", "bell", "altar", "shrine", "lever", "summon", "boss",
        "cairn", "seal", "horn", "rite", "crown", "waystation", "switch",
        "winch", "gong", "pedestal", "reliquary", "pit", "nave", "spire", "throne",
        "knock", "roadhouse", "well", "ember", "brazier", "cauldron", "open", "enter",
        "stone", "ward", "pillar", "socket", "obelisk", "totem", "crystal", "pull", "chain",
        "wake", "overseer", "cathedral", "lift", "hoist", "ascend", "crank",
    }

    local lastWrestleTapAt = 0
    local lastStealthCrouchAt = 0
    local lastMaskToggleAt = 0
    local lastHeartLiftRideAt = 0
    local lastHeartLiftStartY = nil
    local lastHeartLiftCallAt = 0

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

    local function isInteractableUsable(model, maxTries)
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
        if not canAttemptTrigger(model, maxTries or 3) then
            return false
        end
        if InteractableHandler and InteractableHandler.Interactables then
            local obj = InteractableHandler.Interactables[model]
            if obj then
                if obj.Busy then
                    return false
                end
                if type(obj.CanPrompt) == "function" then
                    local okCP, canP = pcall(obj.CanPrompt, obj)
                    if okCP and canP == false then
                        return false
                    end
                end
            end
        end
        if model.Name == "Villager" or model.Name == "Vendor" or model:GetAttribute("NpcId") ~= nil then
            -- Skip all ambient/town/shop NPCs during AFK to prevent dialogue loops!
            -- Only allow a Villager if AutoClassUpgrade is ON and this NPC specifically matches our Class Upgrade Trial.
            local gk = GameFolder and GameFolder:GetAttribute("GatherKind")
            local skipAllNpcsHere = (gk == "HeartTree2" or gk == "HeartTree" or gk == "HeartDescent"
                or gk == "Sapworks" or gk == "NightShift" or gk == "WarrenEscape"
                or gk == "MimicHoard" or gk == "GoblinSack")
            if skipAllNpcsHere or model.Name == "Vendor" or not Config.AutoClassUpgrade then
                return false
            end
            local curCls = getCurrentClassName()
            local alreadyPromoted = (type(ClassData) == "table" and ClassData[curCls] and type(ClassData[curCls].Parent) == "string")
            if alreadyPromoted then
                return false
            end
            local npcId = tostring(model:GetAttribute("NpcId") or "")
            local npcText = npcId .. " " .. tostring(model:GetAttribute("InteractText") or "")
            if not matchesClassUpgradeText(npcText) then
                return false
            end
        end
        return true
    end

    -- Solves Mining Vein Timing, Feat Lift Bar/Band, Feat Arm-Wrestle Dial,
    -- TitheHold Silence/Verse Mask Management, CovensCave SecretWall, GoblinCharge Gate Walk, and Stealth Crouch!
    local function solveActiveMinigames()
        if not Config.AutoMinigame then
            return false, nil
        end

        -- A. Mining Vein Timing Minigame (0.02s precision)
        local gatherUI = UI.Gather
        if gatherUI and gatherUI.StrikeVein then
            local now = os.clock()
            local lockUntil = gatherUI.LockUntil or 0
            local cycle = gatherUI.Cycle or 0
            local strike = GatherData.Strike
            if now >= lockUntil and math.abs((now - cycle) - strike.Approach) <= strike.Window then
                setStatus("Minigame: Perfect Vein Strike!")
                pcall(gatherUI.OnStrikeInput, gatherUI)
            else
                setStatus("Minigame: Timing Vein...")
            end
            return true, 0.02
        end

        -- B. Feat Bar / Band ("Lift") & Dial Red-Zone ("Wrestle") Minigames
        if InteractableHandler and type(InteractableHandler.Interactables) == "table" then
            for _, obj in pairs(InteractableHandler.Interactables) do
                if type(obj) == "table" and obj.Name == "Feat" and type(obj.Game) == "table" and not obj.Game.Over then
                    local g = obj.Game
                    local info = g.Info or {}
                    if g.Kind == "Lift" then
                        -- PD-track moving band center so Needle stays inside Band until Grip == 1
                        local predicted = (tonumber(g.Needle) or 0) + ((tonumber(g.Velocity) or 0) * 0.11)
                        local bandCenter = tonumber(g.Band) or 0.5
                        g.Held = (predicted < bandCenter)
                        setStatus(string.format("Minigame (Lift Bar): %d%%", math.round((tonumber(g.Grip) or 0) * 100)))
                        return true, 0.02
                    elseif g.Kind == "Wrestle" then
                        local zoneAt = tonumber(g.ZoneAt)
                        local halfWindow = ((tonumber(info.Zone) or 28) * 0.45) + ((tonumber(info.Slack) or 4) * 0.5)
                        local now = os.clock()
                        if zoneAt ~= nil and math.abs(zoneAt) <= halfWindow and (now - lastWrestleTapAt) >= 0.14 then
                            lastWrestleTapAt = now
                            setStatus(string.format("Minigame (Wrestle Dial): %d%%", math.round((tonumber(g.Tug) or 0.5) * 100)))
                            callWithIdentity(EXECUTOR_IDENTITY, function()
                                if VirtualInputManager then
                                    VirtualInputManager:SendKeyEvent(true, Enum.KeyCode.Space, false, game)
                                    task.wait(0.02)
                                    VirtualInputManager:SendKeyEvent(false, Enum.KeyCode.Space, false, game)
                                end
                            end)
                        end
                        return true, 0.02
                    end
                end
            end
        end

        if ClientHandler.State == "Gather" then
            local char = LocalPlayer.Character
            local hrp = char and char:FindFirstChild("HumanoidRootPart")
            local gatherKind = GameFolder:GetAttribute("GatherKind")
            local kindInfo = gatherKind and GatherData.For and GatherData.For(gatherKind)

            -- C. TitheHold Chant/Silence Bone Mask Manager (4x Silence noise protection + Verse recharge!)
            if gatherKind == "TitheHold"
                and GameFolder:GetAttribute("TitheChant") ~= nil
                and not GameFolder:GetAttribute("TitheFight")
                and LocalPlayer:GetAttribute("TitheMask") ~= nil
                and (os.clock() - lastMaskToggleAt) >= 0.85
            then
                local phase = GameFolder:GetAttribute("TitheChant") or "Verse"
                local maskOn = (char and char:GetAttribute("TitheMaskOn") == true)
                local meter = tonumber(LocalPlayer:GetAttribute("TitheMaskMeter")) or 1
                local wantMask = false
                if phase == "Silence" then
                    wantMask = (meter > 0.05) and (maskOn or meter >= 0.16)
                else
                    wantMask = maskOn and (meter >= 0.38) or (not maskOn and meter >= 0.72)
                end
                if wantMask ~= maskOn and (wantMask == false or meter >= 0.16) then
                    lastMaskToggleAt = os.clock()
                    setStatus(wantMask and "TitheHold: Wearing Mask (Silence)!" or "TitheHold: Resting Mask (Verse)...")
                    pcall(function()
                        PlayerRequest:FireServer("ToggleMask")
                    end)
                end
            end

            -- D. Auto Stealth Crouch when AutoSprint is OFF or when strict stealth silence requires crouch
            local isStealthLair = (gatherKind == "TitheHold")
                or (gatherKind == "Hedgewood")
                or (gatherKind == "PaleHedge")
                or (gatherKind == "TrollCrossing")
                or (kindInfo and kindInfo.Stealth ~= nil)
            local shouldCrouchNow = isStrictStealthCrouchNeeded()
                or (not Config.AutoSprint and (((char and char:GetAttribute("CanCrouch") == true) or isStealthLair)))
            if shouldCrouchNow and (os.clock() - lastStealthCrouchAt) >= 2.5 then
                lastStealthCrouchAt = os.clock()
                setSprinting(false)
                if CrouchSystem then
                    pcall(function()
                        CrouchSystem.Active = true
                    end)
                end
                pcall(function()
                    PlayerRequest:FireServer("SetCrouch", true)
                end)
            end

            -- E. CovensCave SecretWall Support (Unified moveAndInteract — attempt counted ONLY once in range!)
            local intFolder = workspace:FindFirstChild("Interactables")
            local secretWall = intFolder and intFolder:FindFirstChild("SecretWall")
            local wallPrompt = secretWall and secretWall:FindFirstChild("WallPrompt")
            if wallPrompt and wallPrompt:GetAttribute("Broken") ~= true and canAttemptTrigger(wallPrompt, 3) then
                local allowedStr = tostring(wallPrompt:GetAttribute("Allowed") or "")
                if table.find(string.split(allowedStr, ","), tostring(LocalPlayer.UserId)) ~= nil then
                    moveAndInteract(secretWall, wallPrompt, {
                        Label = "Cracked Wall",
                        AttemptKey = wallPrompt,
                        MaxTries = 3,
                        AllowedStates = { Gather = true },
                    })
                    return true, getPromptCooldown()
                end
            end

            -- F. GoblinCharge ("Unseen -> Spotted -> Horns" Bar): Unified moveAndInteract + ClickToMove to Fort Gate!
            if gatherKind == "GoblinCharge" and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
                local chargeInfo = (kindInfo and kindInfo.Charge) or {}
                local gateZ = tonumber(chargeInfo.GateZ) or -62
                if intFolder then
                    for _, m in ipairs(intFolder:GetChildren()) do
                        if (m.Name == "CaveMouth" or matchesBossTriggerKeyword(m.Name)) and canAttemptBossTrigger(m) then
                            moveAndInteract(m, nil, {
                                Label = m.Name,
                                IsBoss = true,
                                CooldownOnly = true,
                                Timeout = 18,
                                AllowedStates = { Gather = true },
                            })
                            return true, getPromptCooldown()
                        end
                    end
                end
                if Config.ClickToMoveFallback and hrp.Position.Z > (gateZ + 1.5) then
                    local stageIdx = GameFolder:GetAttribute("GatherStage") or 1
                    local stageLabel = (stageIdx >= 3 and "Horns") or (stageIdx == 2 and "Spotted") or "Unseen"
                    setStatus("GoblinCharge (" .. stageLabel .. "): Click-to-Move to Gate!")
                    local goalPos = Vector3.new(math.clamp(hrp.Position.X, -8, 8), hrp.Position.Y, gateZ - 2.0)
                    clickToMoveToTarget(goalPos, 5.0, 12, nil, { Gather = true })
                    return true, 0.20
                end
            end

            -- F2. GoblinSiege Cannon Defense (`EncounterFX.FortSiege`, `SiegeSeat ~= nil`, `FireCannon`)
            -- Verified via live MCP: runners (`Dart Gob`/`Grub Gob`/`Tall Gob`) spawn in `IgnoreFolder`;
            -- cannon fires in `Map.GoblinFortCharge.WorldPivot` object-space `(Aim.X, Aim.Z)` via `PlayerRequest:FireServer("FireCannon", x, z)`.
            if (gatherKind == "GoblinSiege" or (char and char:GetAttribute("SiegeSeat") ~= nil)) and GameFolder:GetAttribute("GatherActive") ~= false then
                if Config.AutoMinigame and PlayerRequest then
                    local mapFolder = workspace:FindFirstChild("Map")
                    local fortMap = mapFolder and (mapFolder:FindFirstChild("GoblinFortCharge") or mapFolder:FindFirstChildWhichIsA("Model"))
                    local frame = fortMap and fortMap.WorldPivot
                    local igFolder = workspace:FindFirstChild("IgnoreFolder")
                    if frame and igFolder then
                        local bestAimX, bestAimZ, bestProgressZ = nil, nil, -1e9
                        local runnerNames = { ["Dart Gob"] = true, ["Grub Gob"] = true, ["Tall Gob"] = true }
                        for _, child in ipairs(igFolder:GetChildren()) do
                            if child:IsA("Model") and runnerNames[child.Name] then
                                local rRoot = child:FindFirstChild("HumanoidRootPart") or child.PrimaryPart
                                if rRoot and rRoot:IsA("BasePart") then
                                    -- Lead moving goblin along its forward running vector (~0.45s flight * ~14.5 studs/s)
                                    local leadPos = rRoot.Position + (rRoot.CFrame.LookVector * 6.5)
                                    local loc = frame:PointToObjectSpace(leadPos)
                                    if loc.X >= -58 and loc.X <= 58 and loc.Z >= -310 and loc.Z <= -56 then
                                        -- Prioritize runner closest to the fort wall (largest Z toward -64)
                                        if loc.Z > bestProgressZ then
                                            bestProgressZ = loc.Z
                                            bestAimX = math.clamp(loc.X, -52, 52)
                                            bestAimZ = math.clamp(loc.Z, -300, -64)
                                        end
                                    end
                                end
                            end
                        end

                        local now = os.clock()
                        if bestAimX and bestAimZ and (now - lastSiegeFireAt) >= 0.94 then
                            lastSiegeFireAt = now
                            setStatus(string.format("GoblinSiege: Firing Cannon (%.0f, %.0f)", bestAimX, bestAimZ))
                            pcall(function()
                                PlayerRequest:FireServer("FireCannon", bestAimX, bestAimZ)
                            end)
                        else
                            setStatus("GoblinSiege: Tracking Goblins...")
                        end
                    else
                        setStatus("GoblinSiege: Waiting for Siege Arena...")
                    end
                end
                return true, 0.08
            end

            -- G. PaleHedge (Rogue -> Mistwalker Maze): Follow verified `workspace.Map.PaleHedge.Markers.Trail`
            -- ordered nearest-neighbor (XZ) from `Markers.TurnBack` via Click-to-Move to Gate (`"Speak to the Master"`).
            if gatherKind == "PaleHedge" and GameFolder:GetAttribute("GatherActive") ~= false and (Config.AutoClassUpgrade or Config.AutoSummonBoss) and hrp then
                local gateModel = nil
                if intFolder then
                    for _, m in ipairs(intFolder:GetChildren()) do
                        if m.Name == "CaveMouth" and m:GetAttribute("Exit") == "Gate" then
                            gateModel = m
                            break
                        end
                    end
                end
                local gatePart = gateModel and (gateModel:FindFirstChild("InteractionPart") or gateModel:FindFirstChildWhichIsA("BasePart", true))
                if gateModel and gatePart and computeDistanceToTarget(hrp.Position, gatePart.Position) <= 26 and canAttemptBossTrigger(gateModel) then
                    moveAndInteract(gateModel, nil, {
                        Label = "Speak to the Master",
                        IsBoss = true,
                        CooldownOnly = true,
                        Timeout = 18,
                        AllowedStates = { Gather = true },
                    })
                    return true, getPromptCooldown()
                end

                local mapPale = workspace:FindFirstChild("Map") and workspace.Map:FindFirstChild("PaleHedge")
                local markers = mapPale and mapPale:FindFirstChild("Markers")
                local trailFolder = markers and markers:FindFirstChild("Trail")
                if trailFolder and Config.ClickToMoveFallback then
                    local ordered = (cachedPaleHedgeTrailFolder == trailFolder) and cachedPaleHedgeTrailOrder or nil
                    if not ordered or #ordered == 0 or not ordered[1].Parent then
                        local rawParts = {}
                        for _, child in ipairs(trailFolder:GetChildren()) do
                            if child:IsA("BasePart") then
                                table.insert(rawParts, child)
                            end
                        end
                        if #rawParts > 0 then
                            local turnBack = markers:FindFirstChild("TurnBack")
                            local startPos = (turnBack and turnBack:IsA("BasePart")) and turnBack.Position or rawParts[1].Position
                            local firstPart, bestStartDist = rawParts[1], math.huge
                            for _, p in ipairs(rawParts) do
                                local d = Vector2.new(p.Position.X - startPos.X, p.Position.Z - startPos.Z).Magnitude
                                if d < bestStartDist then
                                    bestStartDist = d
                                    firstPart = p
                                end
                            end
                            ordered = { firstPart }
                            local used = { [firstPart] = true }
                            while #ordered < #rawParts do
                                local prev = ordered[#ordered]
                                local nextBest, bestD = nil, math.huge
                                for _, p in ipairs(rawParts) do
                                    if not used[p] then
                                        local d = Vector2.new(p.Position.X - prev.Position.X, p.Position.Z - prev.Position.Z).Magnitude
                                        if d < bestD then
                                            bestD = d
                                            nextBest = p
                                        end
                                    end
                                end
                                if not nextBest then break end
                                used[nextBest] = true
                                table.insert(ordered, nextBest)
                            end
                            cachedPaleHedgeTrailFolder = trailFolder
                            cachedPaleHedgeTrailOrder = ordered
                        end
                    end
                    if ordered and #ordered > 0 then
                        local nearestIdx, nearestDist = 1, math.huge
                        for idx, p in ipairs(ordered) do
                            if p and p.Parent then
                                local d = Vector2.new(p.Position.X - hrp.Position.X, p.Position.Z - hrp.Position.Z).Magnitude
                                if d < nearestDist then
                                    nearestDist = d
                                    nearestIdx = idx
                                end
                            end
                        end
                        local targetIdx = (nearestDist <= 7.5 and nearestIdx < #ordered) and (nearestIdx + 1) or nearestIdx
                        local wpPart = ordered[targetIdx]
                        if wpPart and wpPart.Parent then
                            setStatus(string.format("PaleHedge Maze: Trail %d/%d", targetIdx, #ordered))
                            clickToMoveToTarget(wpPart.Position, 5.5, 10, nil, { Gather = true })
                            return true, 0.15
                        end
                    end
                end
            end

            -- H. Stormbreak (Ranger -> Stormslinger Spire): Evade `workspace.StormbreakFX` lightning telegraphs safely
            if gatherKind == "Stormbreak" and GameFolder:GetAttribute("GatherActive") ~= false and Config.AutoBossDodge and hrp then
                local stormHazards = collectActiveHazardZones(hrp)
                if #stormHazards > 0 and isPosInsideHazard(hrp.Position, stormHazards) then
                    local safePos = findNearestSafePosition(char, hrp.Position, stormHazards)
                    if safePos and Config.ClickToMoveFallback then
                        setStatus("Stormbreak: Dodging lightning strike!")
                        clickToMoveToTarget(safePos, 3.0, 4.0, nil, { Gather = true })
                        return true, 0.08
                    end
                end
            end
        end

        return false, nil
    end

    -- Cached Map ProximityPrompt / InteractionPart scanner (1.75s TTL; avoids repeated Map:GetDescendants() per tick)
    local cachedMapFolder = nil
    local cachedMapScanAt = 0
    local cachedMapPrompts = {}
    local cachedMapInteractionParts = {}

    local function getCachedMapInteractables()
        local mapFolder = workspace:FindFirstChild("Map")
        if not mapFolder then
            cachedMapFolder = nil
            return cachedMapPrompts, cachedMapInteractionParts, nil
        end
        local now = os.clock()
        if mapFolder ~= cachedMapFolder or (now - cachedMapScanAt) >= 1.75 then
            cachedMapFolder = mapFolder
            cachedMapScanAt = now
            table.clear(cachedMapPrompts)
            table.clear(cachedMapInteractionParts)
            for _, inst in ipairs(mapFolder:GetDescendants()) do
                if inst:IsA("ProximityPrompt") then
                    table.insert(cachedMapPrompts, inst)
                elseif inst.Name == "InteractionPart" then
                    table.insert(cachedMapInteractionParts, inst)
                end
            end
        end
        return cachedMapPrompts, cachedMapInteractionParts, mapFolder
    end

    -- Scans Interactables, Interactions, Map, and workspace for Boss Doors ("Knock"), Bells, Altars, Gates & Levers
    -- Uses cooldown-based retries ONLY (NO permanent lockout!)
    local function findBossOrObjectiveTarget(inRunPhase)
        local candidates = {}
        local seen = {}
        local isBossArena = (GameFolder:GetAttribute("BossFight") == true)
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")

        local function considerPrompt(prompt, requireBossKeyword)
            if not (prompt and prompt.Parent and not seen[prompt]) then
                return
            end
            if char and prompt:IsDescendantOf(char) then
                return
            end
            if not canAttemptBossTrigger(prompt) then
                return
            end
            if isPromptBlockedBySkin(prompt) then
                return
            end

            -- Never treat standard gather loot nodes (Forage/Vein/WebSack/Search/etc.) as Boss Triggers!
            local intFolder = workspace:FindFirstChild("Interactables")
            if not inRunPhase and intFolder and prompt:IsDescendantOf(intFolder) then
                local topModel = prompt:FindFirstAncestorOfClass("Model")
                if topModel and (NON_BOSS_GATHER_OBJECTS[topModel.Name] or (topModel.Name == "CaveMouth" and topModel:GetAttribute("Exit") ~= "Gate")) then
                    return
                end
                if prompt.Parent and (prompt.Parent.Name == "SecretWall" or prompt.Name == "TakePrompt") then
                    return
                end
            end

            local part = resolvePromptBasePart(prompt, nil)
            if part and hasBlockedNodeAttr(part) then
                return
            end

            local ownerInteractable = prompt:FindFirstAncestor("BountyBoard")
                or prompt:FindFirstAncestor("CampStation")
                or prompt:FindFirstAncestor("ArmWrestleSeat")
            if ownerInteractable or prompt:GetAttribute("LanternPrompt") ~= nil then
                return
            end

            local interactAttr = tostring(prompt:GetAttribute("InteractText") or "")
            local actLow = tostring((interactAttr ~= "" and interactAttr) or prompt.ActionText or ""):lower()
            if not inRunPhase and (actLow == "search" or actLow == "take torch" or actLow == "unlock" or actLow == "cluck" or actLow:find("hold rail", 1, true)) then
                return
            end

            local promptLabel = (interactAttr ~= "" and interactAttr)
                or (prompt.ObjectText ~= "" and (prompt.ActionText .. " " .. prompt.ObjectText))
                or (prompt.ActionText ~= "" and prompt.ActionText)
                or (part and part.Name)
                or prompt.Name

            local combinedTxt = getPromptFullText(prompt, part)
            local hasKeyword = matchesBossTriggerKeyword(combinedTxt)
            if requireBossKeyword and not isBossArena and not hasKeyword then
                return
            end

            local ownerModel = prompt:FindFirstAncestorOfClass("Model")
            if ownerModel == workspace or ownerModel == char or (ownerModel and ownerModel.Name == "Map") then
                ownerModel = nil
            end

            local dist = (hrp and part) and computeDistanceToTarget(hrp.Position, part.Position) or 999
            local prio = (actLow:find("knock") and 0)
                or (hasKeyword and prompt.Enabled and 1)
                or (prompt.Enabled and 2)
                or 3

            seen[prompt] = true
            table.insert(candidates, {
                Key = prompt,
                Model = ownerModel,
                Prompt = prompt,
                Part = part,
                Label = promptLabel,
                Priority = prio,
                Dist = dist,
            })
        end

        local function considerModel(m, requireBossKeyword)
            if not (m and m.Parent and not seen[m] and m ~= char) then
                return
            end
            if m.Name == "BountyBoard" or m.Name == "CampStation" or m.Name == "Torch" or m.Name == "TorchBracket" then
                return
            end
            if not inRunPhase and NON_BOSS_GATHER_OBJECTS[m.Name] then
                return
            end
            if m.Name == "CaveMouth" and m:GetAttribute("Exit") ~= "Gate" then
                return
            end
            if hasBlockedNodeAttr(m) or not canAttemptBossTrigger(m) then
                return
            end

            local part = m:FindFirstChild("InteractionPart")
            local prompt = m:FindFirstChildWhichIsA("ProximityPrompt", true)
            if not part then
                if prompt then
                    considerPrompt(prompt, requireBossKeyword)
                end
                return
            end

            local interactTxt = tostring(m:GetAttribute("InteractText") or "")
            local promptTxt = prompt and (tostring(prompt.ActionText) .. " " .. tostring(prompt.ObjectText)) or ""
            local isGateExit = (m:GetAttribute("Exit") == "Gate")
            local hasKeyword = isGateExit
                or matchesBossTriggerKeyword(m.Name)
                or matchesBossTriggerKeyword(interactTxt)
                or matchesBossTriggerKeyword(promptTxt)

            if requireBossKeyword and not isBossArena and not hasKeyword then
                return
            end

            local dist = hrp and computeDistanceToTarget(hrp.Position, part.Position) or 999
            seen[m] = true
            if prompt then
                seen[prompt] = true
            end
            table.insert(candidates, {
                Key = m,
                Model = m,
                Prompt = prompt,
                Part = part,
                Label = (promptTxt ~= " " and promptTxt ~= "" and promptTxt) or m.Name,
                Priority = isGateExit and 0 or 1,
                Dist = dist,
            })
        end

        -- Verified live Undercoil "The Crown" arena (`workspace.RootCrownArena` -> `Ring1..4` -> `Post1..4` -> `ProximityPrompt`)
        local crownArena = workspace:FindFirstChild("RootCrownArena")
        if crownArena then
            for i = 1, 4 do
                local ringName = "Ring" .. tostring(i)
                local ring = crownArena:FindFirstChild(ringName)
                local post = ring and ring:FindFirstChild("Post" .. tostring(i))
                local prompt = post and post:FindFirstChildOfClass("ProximityPrompt")
                if prompt and prompt.Enabled and not seen[prompt] and canAttemptBossTrigger(prompt) then
                    local part = post:IsA("BasePart") and post or post:FindFirstChildWhichIsA("BasePart", true)
                    if part then
                        seen[prompt] = true
                        table.insert(candidates, {
                            Key = prompt,
                            Model = ring,
                            Prompt = prompt,
                            Part = part,
                            Label = "PULL THE STONE (" .. ringName .. ")",
                            Priority = 0,
                            Dist = hrp and computeDistanceToTarget(hrp.Position, part.Position) or 999,
                        })
                    end
                end
            end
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

        local mapPrompts, mapIntParts, mapFolder = getCachedMapInteractables()
        if mapFolder then
            for _, inst in ipairs(mapPrompts) do
                if inst and inst.Parent then
                    considerPrompt(inst, not inRunPhase)
                end
            end
            for _, inst in ipairs(mapIntParts) do
                if inst and inst.Parent then
                    considerModel(inst.Parent, not inRunPhase)
                end
            end
        end

        for _, m in ipairs(workspace:GetChildren()) do
            if m:IsA("Model") and m ~= char and m.Name ~= "Map" then
                considerModel(m, not inRunPhase)
            elseif m:IsA("BasePart") then
                local p = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                if p then
                    considerPrompt(p, not inRunPhase)
                end
            end
        end

        table.sort(candidates, function(a, b)
            if a.Priority ~= b.Priority then
                return a.Priority < b.Priority
            end
            return a.Dist < b.Dist
        end)
        return candidates[1]
    end

    -- Boss Door ("Knock") / Gate / Summon / Lever Trigger via Unified moveAndInteract
    local function tryTriggerBossOrObjective(inRunPhase, allowedStates)
        if not Config.InstantRemotePrompts and not Config.ClickToMoveFallback then
            return false
        end

        local entry = findBossOrObjectiveTarget(inRunPhase)
        if not entry then
            return false
        end

        return moveAndInteract(entry.Model, entry.Prompt, {
            Label = entry.Label,
            AttemptKey = entry.Key,
            IsBoss = not inRunPhase,
            CooldownOnly = true,
            Timeout = 25,
            AllowedStates = allowedStates,
        })
    end

    local function handleGather(inRunPhaseOnly)
        -- 1. Active Minigame Solver Priority (0.02s precision tick for Vein, Lift Bar, Wrestle Dial, Tithe, Stealth)
        local solvedMini, miniWait = solveActiveMinigames()
        if solvedMini then
            return miniWait or 0.02
        end

        local folder = workspace:FindFirstChild("Interactables")
        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")

        -- Free-Roam Combat Run/Lever/Boss Hazard Phase (UI:InRunPhase())
        -- Priority: 1. DON'T MOVE Freeze -> 2. Jump Cue -> 3. Evade Active Floor Hazards -> 4. Timed Stone/Lever Objectives
        if inRunPhaseOnly then
            local cueMode, cueSrc = detectBossRunPhaseCue()
            if cueMode == "FREEZE" then
                enforceBossFreezeHold(char)
                setStatus("Boss RunPhase: DON'T MOVE!")
                return 0.04
            elseif cueMode == "JUMP" then
                if triggerSafeBossJump(char) then
                    setStatus("Boss RunPhase: Jumping (" .. tostring(cueSrc or "Cue") .. ")!")
                end
            end

            local hazards = (Config.AutoBossDodge and hrp) and collectActiveHazardZones(hrp) or {}
            if #hazards > 0 and hrp and isPosInsideHazard(hrp.Position, hazards) then
                local safePos = findNearestSafePosition(char, hrp.Position, hazards)
                if safePos then
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if hum and hum.Health > 0 then
                        setStatus("Boss Dodge: Stepping out of hazard...")
                        if Config.AutoSprint then
                            setSprinting(true)
                        end
                        pcall(hum.MoveTo, hum, safePos)
                        return 0.05
                    end
                end
            end

            -- Verified from `UnderFX.LightFX`: During LastLight, stand inside the nearest active golden `Well<i>`
            -- (`Done ~= true` and `Snuffed ~= true`) in `workspace.RootCrownArena.LastLight` to charge it!
            if hrp and workspace:FindFirstChild("LightFX") then
                local crownArena = workspace:FindFirstChild("RootCrownArena")
                local lastLight = crownArena and crownArena:FindFirstChild("LastLight")
                if lastLight then
                    local bestWell, bestDist = nil, math.huge
                    for _, child in ipairs(lastLight:GetChildren()) do
                        if child:IsA("BasePart") and child.Name:match("^Well%d+$")
                            and child:GetAttribute("Done") ~= true
                            and child:GetAttribute("Snuffed") ~= true
                            and not isPosInsideHazard(child.Position, hazards)
                        then
                            local d = computeDistanceToTarget(hrp.Position, child.Position)
                            if d < bestDist then
                                bestDist = d
                                bestWell = child
                            end
                        end
                    end
                    if bestWell then
                        if bestDist > 3.5 then
                            local hum = char and char:FindFirstChildOfClass("Humanoid")
                            if hum and hum.Health > 0 then
                                setStatus("LastLight: Moving into " .. bestWell.Name)
                                if Config.AutoSprint then
                                    setSprinting(true)
                                end
                                pcall(hum.MoveTo, hum, bestWell.Position)
                                return 0.06
                            end
                        else
                            local prog = math.round((tonumber(bestWell:GetAttribute("Progress")) or 0) * 100)
                            setStatus(string.format("LastLight: Charging %s (%d%%)", bestWell.Name, prog))
                            return 0.06
                        end
                    end
                end
            end

            if Config.AutoSummonBoss or Config.AutoGather then
                local objEntry = findBossOrObjectiveTarget(true)
                if objEntry then
                    local objInHazard = objEntry.Part and isPosInsideHazard(objEntry.Part.Position, hazards)
                    if not objInHazard then
                        -- Non-blocking short-step approach in real-time boss phases so DON'T MOVE / Jump / Poison Dodge stay responsive every 60ms!
                        local activateRange = math.max((objEntry.Prompt and objEntry.Prompt.MaxActivationDistance) or 10, 9.5)
                        local distToObj = (hrp and objEntry.Part) and computeDistanceToTarget(hrp.Position, objEntry.Part.Position) or 999
                        if distToObj <= activateRange then
                            setStatus("Boss RunPhase: Activating " .. tostring(objEntry.Label))
                            markTriggerAttempt(objEntry.Key, true)
                            triggerModelAndPromptsInstant(objEntry.Model, objEntry.Prompt, true)
                            return getPromptCooldown()
                        elseif objEntry.Part then
                            local hum = char and char:FindFirstChildOfClass("Humanoid")
                            if hum and hum.Health > 0 then
                                setStatus("Boss RunPhase: Moving -> " .. tostring(objEntry.Label))
                                if Config.AutoSprint then
                                    setSprinting(true)
                                end
                                pcall(hum.MoveTo, hum, objEntry.Part.Position)
                                return 0.06
                            end
                        end
                    else
                        setStatus("Boss RunPhase: Waiting for hazard on " .. tostring(objEntry.Label))
                        return 0.10
                    end
                end
            end
            setStatus("Combat: Run Phase active")
            return 0.10
        end

        if not Config.AutoGather and not Config.AutoSummonBoss then
            setStatus("Gather: Manual")
            return Config.LoopInterval
        end

        -- Direct Boss Door ("Knock" / "Peer In" / "Rouse") Priority when BossFight == true
        if Config.AutoSummonBoss and GameFolder:GetAttribute("BossFight") == true then
            local bossTarget = findBossOrObjectiveTarget(false)
            if bossTarget and (bossTarget.Model == nil or bossTarget.Model.Name ~= "CaveMouth") then
                if moveAndInteract(bossTarget.Model, bossTarget.Prompt, {
                    Label = bossTarget.Label,
                    AttemptKey = bossTarget.Key,
                    IsBoss = true,
                    CooldownOnly = true,
                    Timeout = 25,
                    AllowedStates = { Gather = true, Game = true },
                }) then
                    return getPromptCooldown()
                end
            end
        end

        local gatherStage = GameFolder:GetAttribute("GatherStage") or 1
        local gatherKind = GameFolder:GetAttribute("GatherKind")

        -- 1.5. WORLD 1 FINAL BOSS UPDATE: THE HEART TREE (`HeartTree2` / `HeartTree`) & POST-BOSS `HeartDescent`
        -- Ring-aware looting per floor (Rings = {55, 110, 165, 220}), Lift ascent to Cathedral ("Wake the Overseer"),
        -- and post-boss Elowen's Crown carry -> CrownSocket -> Lift descent!
        if gatherKind == "HeartDescent" and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
            local mapPrompts, _, mapFolder = getCachedMapInteractables()
            local socketCandidate = nil
            local crownCandidate = nil
            local liftCandidate = nil

            local function inspectDescentPrompt(inst, ownerModel)
                if not (inst and inst.Parent and inst.Enabled) then
                    return
                end
                if isPromptBlockedBySkin(inst) then
                    return
                end
                local pPart = resolvePromptBasePart(inst, ownerModel)
                local pPos = (inst.Parent and inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                if not pPos or (pPart and hasBlockedNodeAttr(pPart)) then
                    return
                end
                local fullLow = getPromptFullText(inst, pPart):lower()
                local dist = computeDistanceToTarget(hrp.Position, pPos)
                local entry = {
                    Key = inst,
                    Model = ownerModel,
                    Prompt = inst,
                    Part = pPart,
                    Pos = pPos,
                    Dist = dist,
                    Label = tostring(inst:GetAttribute("InteractText") or (inst.ActionText ~= "" and inst.ActionText) or inst.Name),
                }

                local isSocket = fullLow:find("crownsocket", 1, true)
                    or fullLow:find("socket", 1, true)
                    or fullLow:find("place", 1, true)
                    or fullLow:find("seat", 1, true)
                    or fullLow:find("return", 1, true)
                    or (fullLow:find("crown", 1, true) and (fullLow:find("lift", 1, true) or fullLow:find("set ", 1, true)))
                local isCrownTake = (not isSocket)
                    and (fullLow:find("crown", 1, true) or fullLow:find("take", 1, true) or fullLow:find("pick", 1, true))
                    and not fullLow:find("lift", 1, true)
                    and not fullLow:find("ride", 1, true)
                local isLift = (not isSocket) and (not isCrownTake)
                    and (fullLow:find("lift", 1, true) or fullLow:find("ride", 1, true) or fullLow:find("descend", 1, true) or fullLow:find("down", 1, true))

                if isSocket and canAttemptBossTrigger(inst) then
                    if not socketCandidate or dist < socketCandidate.Dist then
                        socketCandidate = entry
                    end
                elseif isCrownTake and canAttemptBossTrigger(inst) then
                    if not crownCandidate or dist < crownCandidate.Dist then
                        crownCandidate = entry
                    end
                elseif isLift and canAttemptBossTrigger(inst) then
                    if not liftCandidate or dist < liftCandidate.Dist then
                        liftCandidate = entry
                    end
                end
            end

            if folder then
                for _, m in ipairs(folder:GetChildren()) do
                    if m:IsA("Model") and not hasBlockedNodeAttr(m) then
                        local pr = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                        if pr then
                            inspectDescentPrompt(pr, m)
                        end
                    end
                end
            end
            if mapFolder then
                for _, inst in ipairs(mapPrompts) do
                    local ownerM = inst and inst.Parent and inst:FindFirstAncestorOfClass("Model")
                    if ownerM == workspace or ownerM == mapFolder then ownerM = nil end
                    inspectDescentPrompt(inst, ownerM)
                end
            end

            if socketCandidate then
                moveAndInteract(socketCandidate.Model, socketCandidate.Prompt, {
                    Label = "Place Elowen's Crown",
                    AttemptKey = socketCandidate.Key,
                    IsBoss = true,
                    CooldownOnly = true,
                    Timeout = 24,
                    AllowedStates = { Gather = true },
                })
                return getPromptCooldown()
            elseif crownCandidate then
                moveAndInteract(crownCandidate.Model, crownCandidate.Prompt, {
                    Label = "Take Elowen's Crown",
                    AttemptKey = crownCandidate.Key,
                    IsBoss = true,
                    CooldownOnly = true,
                    Timeout = 24,
                    AllowedStates = { Gather = true },
                })
                return getPromptCooldown()
            elseif liftCandidate then
                moveAndInteract(liftCandidate.Model, liftCandidate.Prompt, {
                    Label = "Ride Lift Down",
                    AttemptKey = liftCandidate.Key,
                    IsBoss = true,
                    CooldownOnly = true,
                    Timeout = 20,
                    AllowedStates = { Gather = true },
                })
                return getPromptCooldown()
            end

            -- Stand on the lift platform (`Car` / `CrownSocket` / `CaveMouth`) while it descends
            if mapFolder then
                local liftTargetPart = mapFolder:FindFirstChild("Car", true) or mapFolder:FindFirstChild("CrownSocket", true)
                local targetPart = liftTargetPart and (liftTargetPart:IsA("BasePart") and liftTargetPart or liftTargetPart:FindFirstChildWhichIsA("BasePart", true))
                if targetPart and Config.ClickToMoveFallback and computeDistanceToTarget(hrp.Position, targetPart.Position) > 7.5 then
                    setStatus("HeartDescent: Boarding Lift...")
                    clickToMoveToTarget(targetPart.Position, 5.5, 14, nil, { Gather = true })
                    return 0.20
                end
            end
            setStatus("HeartDescent: Riding Lift Down...")
            return 0.35
        end

        if (gatherKind == "HeartTree2" or gatherKind == "HeartTree") and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
            local now = os.clock()
            -- Stay still while the lift is actively carrying us upward so we never walk off!
            local risingOnLift = (hrp.AssemblyLinearVelocity.Y > 3.5)
                or (lastHeartLiftRideAt > 0 and (now - lastHeartLiftRideAt) < 2.2 and lastHeartLiftStartY and (hrp.Position.Y - lastHeartLiftStartY) > 1.5)
            if risingOnLift then
                stopAllMovement()
                setStatus(string.format("HeartTree: Riding Lift Up (Y=%.0f)...", hrp.Position.Y))
                return 0.15
            end

            local RING_Y_TOL = 28
            local gateMouth, gatePart = nil, nil
            if folder then
                for _, m in ipairs(folder:GetChildren()) do
                    if m.Name == "CaveMouth" and m:GetAttribute("Exit") == "Gate" and not hasBlockedNodeAttr(m) then
                        gateMouth = m
                        gatePart = m:FindFirstChild("InteractionPart") or m:FindFirstChildWhichIsA("BasePart", true)
                        break
                    end
                end
            end
            local gateY = (gatePart and gatePart.Position.Y) or (gatherKind == "HeartTree" and 370 or 220)
            local onTopRing = (gateY - hrp.Position.Y) <= RING_Y_TOL

            local mapPrompts, _, mapFolder = getCachedMapInteractables()

            -- A. Skip all map looting in HeartTree: rush straight to the Lift UP when below the Cathedral!
            if Config.AutoSummonBoss and not onTopRing then
                local liftCandidates = {}
                local function considerHeartLiftPrompt(inst, ownerModel)
                    if not (inst and inst.Parent and inst.Enabled) then
                        return
                    end
                    if isPromptBlockedBySkin(inst) or not canAttemptBossTrigger(inst) then
                        return
                    end
                    local pPart = resolvePromptBasePart(inst, ownerModel)
                    local pPos = (inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                    if not pPos or (pPart and hasBlockedNodeAttr(pPart)) then
                        return
                    end
                    if math.abs(pPos.Y - hrp.Position.Y) > RING_Y_TOL then
                        return
                    end
                    local fullLow = getPromptFullText(inst, pPart):lower()
                    -- Strictly ignore launchers/flings, skybolt, rails, exit, and non-lift prompts
                    if fullLow:find("turn back", 1, true)
                        or fullLow:find("stay", 1, true)
                        or fullLow:find("rail", 1, true)
                        or fullLow:find("fling", 1, true)
                        or fullLow:find("launch", 1, true)
                        or fullLow:find("spring", 1, true)
                        or fullLow:find("catapult", 1, true)
                        or fullLow:find("skybolt", 1, true)
                        or fullLow:find("ballista", 1, true)
                        or fullLow:find("bough", 1, true)
                        or fullLow:find("branch", 1, true)
                        or fullLow:find("chime", 1, true)
                        or fullLow:find("larder", 1, true)
                        or fullLow:find("knot", 1, true)
                        or fullLow:find("candle", 1, true)
                        or fullLow:find("whetstone", 1, true)
                        or fullLow:find("holdout", 1, true)
                        or fullLow:find("pod", 1, true)
                    then
                        return
                    end
                    local isDown = fullLow:find("down", 1, true) or fullLow:find("lower", 1, true) or fullLow:find("descend", 1, true)
                    local isCall = fullLow:find("call", 1, true)
                    local isLiftWord = fullLow:find("lift", 1, true)
                        or fullLow:find("elevator", 1, true)
                        or fullLow:find("ride up", 1, true)
                        or fullLow:find("go up", 1, true)
                        or fullLow:find("send up", 1, true)
                        or fullLow:find("ascend", 1, true)
                        or fullLow:find("hoist", 1, true)
                        or fullLow:find("crank", 1, true)
                        or fullLow:find("cage", 1, true)

                    local prio = nil
                    local kindTag = "Ride"
                    if isCall and (isLiftWord or fullLow:find("car", 1, true) or fullLow:find("platform", 1, true)) then
                        prio = 2
                        kindTag = "Call"
                    elseif isLiftWord and not isDown then
                        prio = 1
                        kindTag = "Ride"
                    end
                    if not prio then
                        return
                    end
                    local lbl = tostring(inst:GetAttribute("InteractText") or (inst.ActionText ~= "" and inst.ActionText) or "Ride Lift Up")
                    table.insert(liftCandidates, {
                        Key = inst,
                        Model = ownerModel,
                        Prompt = inst,
                        Part = pPart,
                        Label = lbl,
                        Kind = kindTag,
                        Priority = prio,
                        Dist = computeDistanceToTarget(hrp.Position, pPos),
                    })
                end

                if mapFolder then
                    for _, inst in ipairs(mapPrompts) do
                        local ownerM = inst and inst.Parent and inst:FindFirstAncestorOfClass("Model")
                        if ownerM == workspace or ownerM == mapFolder then ownerM = nil end
                        considerHeartLiftPrompt(inst, ownerM)
                    end
                end
                if folder then
                    for _, m in ipairs(folder:GetChildren()) do
                        if m:IsA("Model") and m.Name ~= "CaveMouth" and not hasBlockedNodeAttr(m) then
                            local pr = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if pr then
                                considerHeartLiftPrompt(pr, m)
                            end
                        end
                    end
                end

                table.sort(liftCandidates, function(a, b)
                    if a.Priority ~= b.Priority then
                        return a.Priority < b.Priority
                    end
                    return a.Dist < b.Dist
                end)

                local bestLift = liftCandidates[1]
                if bestLift then
                    local okLift = moveAndInteract(bestLift.Model, bestLift.Prompt, {
                        Label = "HeartTree Lift (" .. bestLift.Label .. ")",
                        AttemptKey = bestLift.Key,
                        IsBoss = true,
                        CooldownOnly = true,
                        Timeout = 22,
                        AllowedStates = { Gather = true },
                    })
                    if okLift then
                        if bestLift.Kind == "Ride" then
                            lastHeartLiftRideAt = os.clock()
                            lastHeartLiftStartY = hrp.Position.Y
                            setStatus("HeartTree: Riding Lift Up...")
                            return 0.45
                        elseif bestLift.Kind == "Call" then
                            lastHeartLiftCallAt = os.clock()
                            setStatus("HeartTree: Calling Lift...")
                            return 0.85
                        end
                        return getPromptCooldown()
                    end
                end

                -- If we just called the lift, wait briefly on this ring instead of walking toward the Y=220 Boss Gate!
                if (os.clock() - lastHeartLiftCallAt) < 12 then
                    setStatus("HeartTree: Waiting for Lift...")
                    return 0.40
                end
                -- Do NOT fall through to walk straight toward a Y=220 gate from a lower ring
                setStatus(string.format("HeartTree: Looking for Lift (Y=%.0f / %.0f)...", hrp.Position.Y, gateY))
                return 0.40
            end

            -- B. On the Cathedral ring -> Go straight to the Boss Gate ("Wake the Overseer") without looting!
            if Config.AutoSummonBoss and onTopRing and gateMouth then
                if LocalPlayer:GetAttribute("GatherLeaving") == "Gate" then
                    if Config.ClickToMoveFallback and gatePart and computeDistanceToTarget(hrp.Position, gatePart.Position) > 10 then
                        clickToMoveToTarget(gatePart.Position, 7, 10, gateMouth, { Gather = true })
                    end
                    setStatus("HeartTree: Challenging Overseer...")
                    return 0.40
                end
                if canAttemptBossTrigger(gateMouth) then
                    moveAndInteract(gateMouth, nil, {
                        Label = "Wake the Overseer",
                        IsBoss = true,
                        CooldownOnly = true,
                        Timeout = 22,
                        AllowedStates = { Gather = true },
                    })
                    return getPromptCooldown()
                end
                setStatus("HeartTree: Approaching Boss Gate...")
                return 0.25
            end
        end

        -- 1.6. WORLD 2 (HOLLOW BELOW): SAPWORKS ("Pin the Foreman's Roots" + Rising Sap Escape)
        if gatherKind == "Sapworks" and GameFolder:GetAttribute("GatherActive") ~= false and not GameFolder:GetAttribute("SapFight") and hrp then
            local splinters = tonumber(GameFolder:GetAttribute("SapSplinters")) or 0
            local sapWay = GameFolder:GetAttribute("SapWay") == true
            local sapKey = GameFolder:GetAttribute("SapKey") == true
            local drowning = LocalPlayer:GetAttribute("SapDrowning") == true
            local rushDoor = drowning or (splinters >= 3 and sapWay) or (gatherStage >= 3)

            if not rushDoor then
                local mapPrompts, _, mapFolder = getCachedMapInteractables()
                local sapCandidates = {}

                local function inspectSapPrompt(inst, ownerModel)
                    if not (inst and inst.Parent and inst.Enabled) then
                        return
                    end
                    if isPromptBlockedBySkin(inst) or not canAttemptTrigger(inst, 3) then
                        return
                    end
                    local pPart = resolvePromptBasePart(inst, ownerModel)
                    local pPos = (inst.Parent and inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                    if not pPos or (pPart and hasBlockedNodeAttr(pPart)) then
                        return
                    end
                    local fullLow = getPromptFullText(inst, pPart):lower()
                    if fullLow:find("heart door", 1, true) or fullLow:find("step back", 1, true) then
                        return
                    end

                    local prio = nil
                    if splinters < 3 and (fullLow:find("knot", 1, true) or fullLow:find("splinter", 1, true) or fullLow:find("cut the roots", 1, true) or fullLow:find("pry off the bark", 1, true)) then
                        prio = 1
                    elseif not sapWay and not sapKey and (fullLow:find("gate key", 1, true) or fullLow:find("take the key", 1, true)) then
                        prio = 2
                    elseif not sapWay and (fullLow:find("pump", 1, true) or fullLow:find("wake the roots", 1, true) or fullLow:find("valve", 1, true) or fullLow:find("lever", 1, true) or fullLow:find("bar the door", 1, true)) then
                        prio = 2
                    elseif fullLow:find("crew picks", 1, true) then
                        prio = 3
                    elseif Config.AutoGather and (fullLow:find("chest", 1, true) or fullLow:find("cache", 1, true) or fullLow:find("strongbox", 1, true)) then
                        prio = 4
                    end

                    if prio then
                        local lbl = tostring(inst:GetAttribute("InteractText") or (inst.ActionText ~= "" and inst.ActionText) or "Sapworks Objective")
                        table.insert(sapCandidates, {
                            Key = inst,
                            Model = ownerModel,
                            Prompt = inst,
                            Label = lbl,
                            Priority = prio,
                            Dist = computeDistanceToTarget(hrp.Position, pPos),
                            Height = pPos.Y,
                        })
                    end
                end

                if mapFolder then
                    for _, inst in ipairs(mapPrompts) do
                        local ownerM = inst and inst.Parent and inst:FindFirstAncestorOfClass("Model")
                        if ownerM == workspace or ownerM == mapFolder then ownerM = nil end
                        inspectSapPrompt(inst, ownerM)
                    end
                end
                if folder then
                    for _, m in ipairs(folder:GetChildren()) do
                        if m:IsA("Model") and m.Name ~= "CaveMouth" and not hasBlockedNodeAttr(m) then
                            local pr = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if pr then inspectSapPrompt(pr, m) end
                        end
                    end
                end

                table.sort(sapCandidates, function(a, b)
                    if a.Priority ~= b.Priority then return a.Priority < b.Priority end
                    return a.Dist < b.Dist
                end)

                local bestSap = sapCandidates[1]
                if bestSap then
                    moveAndInteract(bestSap.Model, bestSap.Prompt, {
                        Label = string.format("Sapworks (%d/3): %s", splinters, bestSap.Label),
                        AttemptKey = bestSap.Key,
                        MaxTries = 3,
                        Timeout = 20,
                        AllowedStates = { Gather = true },
                    })
                    return getPromptCooldown()
                end
            end
            -- Fall through to Step 3 (CaveMouth -> "Open the Heart Door") when objectives done or Sap rising!
        end

        -- 1.7. WORLD 2 (HOLLOW BELOW): NIGHT SHIFT ("Stop the Dig" + Brace! Chalk Ring Dodge + Lift Down)
        if gatherKind == "NightShift" and GameFolder:GetAttribute("GatherActive") ~= false and not GameFolder:GetAttribute("ShiftFight") and hrp then
            -- A. Dodge active Brace! chalk rings or lurker ground hazards immediately
            if Config.AutoBossDodge then
                local shiftHazards = collectActiveHazardZones(hrp)
                if #shiftHazards > 0 and isPosInsideHazard(hrp.Position, shiftHazards) then
                    local safePos = findNearestSafePosition(char, hrp.Position, shiftHazards)
                    local hum = char and char:FindFirstChildOfClass("Humanoid")
                    if safePos and hum and hum.Health > 0 then
                        setStatus("NightShift: Dodging Brace! ring")
                        if Config.AutoSprint then setSprinting(true) end
                        pcall(hum.MoveTo, hum, safePos)
                        return 0.06
                    end
                end
            end

            -- Parse ShiftSeams to see how many seams are still digging
            local totalSeams, stoppedSeams, brokenSeams = 0, 0, 0
            for code in string.gmatch(tostring(GameFolder:GetAttribute("ShiftSeams") or ""), "(%a)%d+") do
                totalSeams = totalSeams + 1
                if code == "F" then
                    brokenSeams = brokenSeams + 1
                elseif code == "W" or code == "B" or code == "P" then
                    stoppedSeams = stoppedSeams + 1
                end
            end
            local activeSeams = math.max(0, totalSeams - stoppedSeams - brokenSeams)
            local shiftEnd = tonumber(GameFolder:GetAttribute("ShiftEnd")) or math.huge
            local timeLeft = shiftEnd - workspace:GetServerTimeNow()
            local shouldRideLift = (totalSeams > 0 and activeSeams == 0) or (timeLeft <= 30) or (gatherStage >= 3)

            if not shouldRideLift then
                local mapPrompts, _, mapFolder = getCachedMapInteractables()
                local shiftCandidates = {}

                local function inspectShiftPrompt(inst, ownerModel)
                    if not (inst and inst.Parent and inst.Enabled) then
                        return
                    end
                    if isPromptBlockedBySkin(inst) or not canAttemptTrigger(inst, 3) then
                        return
                    end
                    local pPart = resolvePromptBasePart(inst, ownerModel)
                    local pPos = (inst.Parent and inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                    if not pPos or (pPart and hasBlockedNodeAttr(pPart)) then
                        return
                    end
                    local fullLow = getPromptFullText(inst, pPart):lower()
                    if fullLow:find("ride the lift", 1, true) or fullLow:find("step off", 1, true) then
                        return
                    end

                    local prio = nil
                    if fullLow:find("cocoon", 1, true) then
                        prio = 1
                    elseif fullLow:find("snatch the pick", 1, true) or fullLow:find("snatch", 1, true) then
                        prio = 2
                    elseif fullLow:find("wedge the seam", 1, true) or fullLow:find("wedge", 1, true) or fullLow:find("sap stoppers", 1, true) or inst.Name == "SapHaymaker" then
                        prio = 3
                    elseif Config.AutoGather and (fullLow:find("sapbloom", 1, true) or fullLow:find("strongbox", 1, true) or fullLow:find("sap vein drop", 1, true) or fullLow:find("glowcap", 1, true)) then
                        prio = 4
                    end

                    if prio then
                        local lbl = tostring(inst:GetAttribute("InteractText") or (inst.ActionText ~= "" and inst.ActionText) or "NightShift")
                        table.insert(shiftCandidates, {
                            Key = inst,
                            Model = ownerModel,
                            Prompt = inst,
                            Label = lbl,
                            Priority = prio,
                            Dist = computeDistanceToTarget(hrp.Position, pPos),
                        })
                    end
                end

                if mapFolder then
                    for _, inst in ipairs(mapPrompts) do
                        local ownerM = inst and inst.Parent and inst:FindFirstAncestorOfClass("Model")
                        if ownerM == workspace or ownerM == mapFolder then ownerM = nil end
                        inspectShiftPrompt(inst, ownerM)
                    end
                end
                if folder then
                    for _, m in ipairs(folder:GetChildren()) do
                        if m:IsA("Model") and m.Name ~= "CaveMouth" and not hasBlockedNodeAttr(m) then
                            local pr = m:FindFirstChildWhichIsA("ProximityPrompt", true)
                            if pr then inspectShiftPrompt(pr, m) end
                        end
                    end
                end

                table.sort(shiftCandidates, function(a, b)
                    if a.Priority ~= b.Priority then return a.Priority < b.Priority end
                    return a.Dist < b.Dist
                end)

                local bestShift = shiftCandidates[1]
                if bestShift then
                    moveAndInteract(bestShift.Model, bestShift.Prompt, {
                        Label = "NightShift: " .. bestShift.Label,
                        AttemptKey = bestShift.Key,
                        MaxTries = 3,
                        Timeout = 18,
                        AllowedStates = { Gather = true },
                    })
                    return getPromptCooldown()
                end
            end
            -- Fall through to Step 3 (CaveMouth -> "Ride the Lift Down") when seams stopped or <= 30s left!
        end

        -- 1.8. WORLD 2 (HOLLOW BELOW): WARREN ESCAPE ("The Flood" — Sprint to Exit / Climb Out)
        if gatherKind == "WarrenEscape" and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
            if Config.AutoSprint then
                setSprinting(true)
            end
            -- Prioritize CaveMouth ("Climb Out") or any enabled escape/cart/climb prompt at full sprint
            if folder then
                for _, m in ipairs(folder:GetChildren()) do
                    if m.Name == "CaveMouth" and m:FindFirstChild("InteractionPart") and not hasBlockedNodeAttr(m) then
                        if canAttemptBossTrigger(m) then
                            moveAndInteract(m, nil, {
                                Label = "WarrenEscape: Climb Out!",
                                IsBoss = true,
                                CooldownOnly = true,
                                Timeout = 25,
                                AllowedStates = { Gather = true },
                            })
                            return 0.15
                        end
                    end
                end
            end
            local mapPrompts, _, mapFolder = getCachedMapInteractables()
            if mapFolder then
                local bestEsc, bestDist = nil, math.huge
                for _, inst in ipairs(mapPrompts) do
                    if inst and inst.Parent and inst.Enabled and not isPromptBlockedBySkin(inst) and canAttemptBossTrigger(inst) then
                        local pPart = resolvePromptBasePart(inst, nil)
                        local pPos = (inst.Parent and inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                        if pPos and (not pPart or not hasBlockedNodeAttr(pPart)) then
                            local fullLow = getPromptFullText(inst, pPart):lower()
                            if fullLow:find("climb", 1, true) or fullLow:find("board", 1, true) or fullLow:find("cart", 1, true) or fullLow:find("escape", 1, true) or fullLow:find("exit", 1, true) then
                                local d = computeDistanceToTarget(hrp.Position, pPos)
                                if d < bestDist then
                                    bestDist = d
                                    bestEsc = { Prompt = inst, Label = tostring(inst:GetAttribute("InteractText") or inst.ActionText or "Escape") }
                                end
                            end
                        end
                    end
                end
                if bestEsc then
                    moveAndInteract(nil, bestEsc.Prompt, {
                        Label = "WarrenEscape: " .. bestEsc.Label,
                        AttemptKey = bestEsc.Prompt,
                        IsBoss = true,
                        CooldownOnly = true,
                        Timeout = 20,
                        AllowedStates = { Gather = true },
                    })
                    return 0.15
                end
            end
            setStatus("WarrenEscape: Escaping Flood...")
            return 0.15
        end

        -- 1.9. MIMIC HOARD ("The Delvers' Hoard" — Safe Loose Loot Only, Avoid Mimic Chests!)
        if gatherKind == "MimicHoard" and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
            if Config.AutoGather and gatherStage < math.min(Config.FleeGatherAtStage, 2) then
                local mapPrompts, _, mapFolder = getCachedMapInteractables()
                local safeHoardLoot = {}
                local SAFE_HOARD_KEYWORDS = {
                    "loose coin", "scattered coin", "coin pouch", "gold bar", "old ring",
                    "strongbox", "lockjaw ring", "glint", "pouch", "coin", "pry open",
                }
                if mapFolder then
                    for _, inst in ipairs(mapPrompts) do
                        if inst and inst.Parent and inst.Enabled and not isPromptBlockedBySkin(inst) and canAttemptTrigger(inst, 3) then
                            local pPart = resolvePromptBasePart(inst, nil)
                            local pPos = (inst.Parent and inst.Parent:IsA("Attachment") and inst.Parent.WorldPosition) or (pPart and pPart.Position)
                            local ownerM = inst:FindFirstAncestorOfClass("Model")
                            local isMimicFlag = (ownerM and (ownerM:GetAttribute("Mimic") == true or ownerM:GetAttribute("IsMimic") == true or ownerM:GetAttribute("Tell") ~= nil))
                                or (pPart and (pPart:GetAttribute("Mimic") == true or pPart:GetAttribute("Tell") ~= nil))
                            if pPart and pPos and not isMimicFlag and not hasBlockedNodeAttr(pPart) then
                                local fullLow = getPromptFullText(inst, pPart):lower()
                                -- Never open suspicious generic Chests or VaultLock wheels in AFK (prevents Mimic ambush!)
                                if not fullLow:find("chest", 1, true) and not fullLow:find("inspect", 1, true) and not fullLow:find("vault", 1, true) and not fullLow:find("wheel", 1, true) and not fullLow:find("lift", 1, true) then
                                    for _, kw in ipairs(SAFE_HOARD_KEYWORDS) do
                                        if fullLow:find(kw, 1, true) then
                                            table.insert(safeHoardLoot, {
                                                Key = inst,
                                                Prompt = inst,
                                                Label = tostring(inst:GetAttribute("InteractText") or inst.ActionText or "Hoard Loot"),
                                                Dist = computeDistanceToTarget(hrp.Position, pPos),
                                            })
                                            break
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                table.sort(safeHoardLoot, function(a, b) return a.Dist < b.Dist end)
                if safeHoardLoot[1] then
                    moveAndInteract(nil, safeHoardLoot[1].Prompt, {
                        Label = "MimicHoard: " .. safeHoardLoot[1].Label,
                        AttemptKey = safeHoardLoot[1].Key,
                        MaxTries = 3,
                        Timeout = 16,
                        AllowedStates = { Gather = true },
                    })
                    return getPromptCooldown()
                end
            end
            -- Safe exit via Lift/CaveMouth without risking Mimic ambush
            local mapPrompts, _, mapFolder = getCachedMapInteractables()
            if mapFolder then
                for _, inst in ipairs(mapPrompts) do
                    if inst and inst.Parent and inst.Enabled and not isPromptBlockedBySkin(inst) and canAttemptBossTrigger(inst) then
                        local fullLow = getPromptFullText(inst, nil):lower()
                        if fullLow:find("lift", 1, true) or fullLow:find("ride", 1, true) or fullLow:find("leave", 1, true) then
                            moveAndInteract(nil, inst, {
                                Label = "MimicHoard: Exit Lift",
                                AttemptKey = inst,
                                IsBoss = false,
                                CooldownOnly = true,
                                Timeout = 20,
                                AllowedStates = { Gather = true },
                            })
                            return getPromptCooldown()
                        end
                    end
                end
            end
            -- Fall through to Step 3 (CaveMouth Exit)
        end

        -- 1.10. GOBLIN SACK ("The Goblins Regroup" — Loot Fort then Man the Cannon before Horns!)
        if gatherKind == "GoblinSack" and GameFolder:GetAttribute("GatherActive") ~= false and hrp then
            if gatherStage >= 3 or not Config.AutoGather then
                local mapPrompts, _, mapFolder = getCachedMapInteractables()
                if mapFolder then
                    for _, inst in ipairs(mapPrompts) do
                        if inst and inst.Parent and inst.Enabled and not isPromptBlockedBySkin(inst) and canAttemptBossTrigger(inst) then
                            local fullLow = getPromptFullText(inst, nil):lower()
                            if fullLow:find("man the cannon", 1, true) or fullLow:find("cannon", 1, true) then
                                moveAndInteract(nil, inst, {
                                    Label = "GoblinSack: Man the Cannon",
                                    AttemptKey = inst,
                                    IsBoss = true,
                                    CooldownOnly = true,
                                    Timeout = 18,
                                    AllowedStates = { Gather = true },
                                })
                                return getPromptCooldown()
                            end
                        end
                    end
                end
            end
        end

        -- 2. All Cave Loot & Feat Nodes via Unified moveAndInteract (Closest Distance First!)
        if Config.AutoGather and gatherStage < Config.FleeGatherAtStage and GameFolder:GetAttribute("GatherActive") ~= false then
            local nodeCandidates = {}

            if folder then
                for _, model in ipairs(folder:GetChildren()) do
                    if model:IsA("Model") and not EXCLUDED_GATHER_MODELS[model.Name] then
                        local isFeatModel = (model.Name == "Feat")
                        local allowFeat = isFeatModel and Config.AutoMinigame and (model:GetAttribute("FeatKind") ~= "Run")
                        local isBossOnly = (not GATHER_NODE_NAMES[model.Name]) and (not isFeatModel) and matchesBossTriggerKeyword(model.Name)
                        if (GATHER_NODE_NAMES[model.Name] or allowFeat or (not isFeatModel and not isBossOnly))
                            and isInteractableUsable(model, 3)
                        then
                            local plugOrd = tonumber(model:GetAttribute("Order")) or 99
                            local dist = (hrp and model:FindFirstChild("InteractionPart"))
                                and computeDistanceToTarget(hrp.Position, model.InteractionPart.Position)
                                or 999
                            local kindAttr = tostring(model:GetAttribute("Kind") or "")
                            local dispLabel = (kindAttr ~= "" and (model.Name .. " (" .. kindAttr .. ")")) or model.Name
                            table.insert(nodeCandidates, {
                                Key = model,
                                Model = model,
                                Prompt = nil,
                                Label = dispLabel,
                                Order = plugOrd,
                                Dist = dist,
                            })
                        end
                    end
                end
            end

            -- Also include standalone cave SearchPrompts (e.g. Dead Thrall / Remains) in workspace.Map (cached 1.75s TTL)
            local mapPrompts, _, mapFolder = getCachedMapInteractables()
            if mapFolder then
                for _, inst in ipairs(mapPrompts) do
                    if inst and inst.Parent and inst.Enabled and inst.Name == "SearchPrompt" and canAttemptTrigger(inst, 3) then
                        local pPart = resolvePromptBasePart(inst, nil)
                        if pPart and not hasBlockedNodeAttr(pPart) then
                            local dist = hrp and computeDistanceToTarget(hrp.Position, pPart.Position) or 999
                            table.insert(nodeCandidates, {
                                Key = inst,
                                Model = nil,
                                Prompt = inst,
                                Label = (inst.ObjectText ~= "" and (inst.ActionText .. " " .. inst.ObjectText)) or "Search",
                                Order = 99,
                                Dist = dist,
                            })
                        end
                    end
                end
            end

            -- Sort by puzzle Order when present (e.g. Grotto Plugs 1..N), otherwise strictly Closest Distance First!
            table.sort(nodeCandidates, function(a, b)
                if a.Order ~= b.Order then
                    return a.Order < b.Order
                end
                return a.Dist < b.Dist
            end)

            local picked = nodeCandidates[1]
            if picked then
                moveAndInteract(picked.Model, picked.Prompt, {
                    Label = picked.Label,
                    AttemptKey = picked.Key,
                    MaxTries = 3,
                    Timeout = 16,
                    AllowedStates = { Gather = true },
                })
                return getPromptCooldown()
            end
        end

        -- 3. Advance via Boss Gate (CaveMouth Exit=="Gate") or Exit CaveMouth via Unified moveAndInteract
        if folder then
            local gateMouth = nil
            local exitMouth = nil
            for _, m in ipairs(folder:GetChildren()) do
                if m.Name == "CaveMouth" and m:FindFirstChild("InteractionPart") and not hasBlockedNodeAttr(m) then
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

                -- Keep player within CaveMouth radius while GatherLeaving countdown completes; never toggle it OFF!
                if curLeaving == expectedLeaving then
                    local part = targetMouth:FindFirstChild("InteractionPart")
                    if Config.ClickToMoveFallback and hrp and part and computeDistanceToTarget(hrp.Position, part.Position) > 10 then
                        clickToMoveToTarget(part.Position, 7, 10, targetMouth, { Gather = true })
                    end
                    setStatus(isGate and "Gather: Holding Boss Gate..." or "Gather: Holding Exit...")
                    return 0.45
                end

                if canAttemptBossTrigger(targetMouth) then
                    local mouthLabel = isGate and "Boss Gate" or "Cave Exit"
                    if moveAndInteract(targetMouth, nil, {
                        Label = mouthLabel,
                        IsBoss = isGate,
                        CooldownOnly = true,
                        Timeout = 20,
                        AllowedStates = { Gather = true },
                    }) then
                        return getPromptCooldown()
                    end
                end
            end
        end

        -- 4. Any remaining Boss Door / Altar / Shrine Trigger in Gather
        if Config.AutoSummonBoss then
            if tryTriggerBossOrObjective(false, { Gather = true, Game = true }) then
                return getPromptCooldown()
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
    -- CAVE ESP PROVIDER (Highlights + Distance Labels + Trapped Forage Color!)
    -- ========================================================================
    DungeonEspProvider = function()
        if not Config.DungeonEsp or not Running then
            return
        end

        local char = LocalPlayer.Character
        local hrp = char and char:FindFirstChild("HumanoidRootPart")
        local validTargets = {}

        local function registerTarget(targetInst, partInst, labelTxt, color3)
            if not (targetInst and targetInst.Parent and partInst and partInst.Parent) then
                return
            end
            validTargets[targetInst] = {
                Part = partInst,
                Label = labelTxt,
                Color = color3,
            }
        end

        local intFolder = workspace:FindFirstChild("Interactables")
        if intFolder then
            for _, m in ipairs(intFolder:GetChildren()) do
                if m:IsA("Model") and not hasBlockedNodeAttr(m) then
                    local part = m:FindFirstChild("InteractionPart") or m.PrimaryPart or m:FindFirstChildWhichIsA("BasePart", true)
                    if part then
                        local ihObj = InteractableHandler and InteractableHandler.Interactables and InteractableHandler.Interactables[m]
                        local kind = tostring(m:GetAttribute("Kind") or "")
                        if m.Name == "Vein" then
                            registerTarget(m, part, "Vein", Color3.fromRGB(77, 208, 225))
                        elseif m.Name == "WebSack" or (m.Name == "Forage" and kind == "WebSack") then
                            registerTarget(m, part, "WebSack", Color3.fromRGB(206, 147, 216))
                        elseif m.Name == "Forage" then
                            local isTrapped = (ihObj and (ihObj.CutPrompt ~= nil or ihObj.LureLoop ~= nil))
                                or (m:FindFirstChild("CutPrompt", true) ~= nil)
                            if isTrapped then
                                registerTarget(m, part, "⚠️ Trapped Forage", Color3.fromRGB(255, 82, 82))
                            else
                                registerTarget(m, part, (kind ~= "" and ("Forage (" .. kind .. ")") or "Forage"), Color3.fromRGB(102, 187, 106))
                            end
                        elseif m.Name == "SecretWall" then
                            local wp = m:FindFirstChild("WallPrompt")
                            if not wp or wp:GetAttribute("Broken") ~= true then
                                registerTarget(m, part, "Secret Wall", Color3.fromRGB(255, 213, 79))
                            end
                        elseif m.Name == "Secret" or m.Name == "Key" or m.Name == "RingSkeleton" then
                            registerTarget(m, part, (kind ~= "" and (m.Name .. " (" .. kind .. ")") or m.Name), Color3.fromRGB(255, 213, 79))
                        elseif m.Name == "CaveMouth" then
                            if m:GetAttribute("Exit") == "Gate" then
                                registerTarget(m, part, "Boss Gate", Color3.fromRGB(255, 64, 129))
                            else
                                registerTarget(m, part, "Cave Exit", Color3.fromRGB(79, 195, 247))
                            end
                        elseif GATHER_NODE_NAMES[m.Name] then
                            registerTarget(m, part, m.Name, Color3.fromRGB(129, 199, 132))
                        elseif matchesBossTriggerKeyword(m.Name) then
                            registerTarget(m, part, "Boss: " .. m.Name, Color3.fromRGB(255, 82, 82))
                        end
                    end
                end
            end
        end

        local mapPrompts, _, mapFolder = getCachedMapInteractables()
        if mapFolder then
            for _, desc in ipairs(mapPrompts) do
                if desc and desc.Parent and desc.Enabled and not isPromptBlockedBySkin(desc) then
                    local fullLow = getPromptFullText(desc, nil):lower()
                    local actLow = tostring(desc:GetAttribute("InteractText") or desc.ActionText or ""):lower()
                    if actLow:find("knock", 1, true) or matchesBossTriggerKeyword(fullLow) then
                        local pPart = resolvePromptBasePart(desc, nil)
                        if pPart and not hasBlockedNodeAttr(pPart) then
                            local owner = desc:FindFirstAncestorOfClass("Model")
                            if owner == workspace or owner == mapFolder then owner = nil end
                            local lbl = (desc.ObjectText ~= "" and (desc.ActionText .. " " .. desc.ObjectText)) or desc.ActionText or "Boss Door"
                            registerTarget(owner or pPart, pPart, "🚪 " .. lbl, Color3.fromRGB(255, 82, 82))
                        end
                    end
                end
            end
        end

        callWithIdentity(EXECUTOR_IDENTITY, function()
            if not (EspContainer and EspContainer.Parent) then
                local uiParent = getSafeUiParent()
                if not uiParent then return end
                local folderInst = Instance.new("Folder")
                folderInst.Name = "GrimwildsEspContainer"
                folderInst.Parent = uiParent
                EspContainer = folderInst
            end

            for targetInst, rec in pairs(activeEspRecords) do
                if not validTargets[targetInst] or not targetInst.Parent then
                    if rec.Highlight and rec.Highlight.Parent then pcall(rec.Highlight.Destroy, rec.Highlight) end
                    if rec.Billboard and rec.Billboard.Parent then pcall(rec.Billboard.Destroy, rec.Billboard) end
                    activeEspRecords[targetInst] = nil
                end
            end

            for targetInst, info in pairs(validTargets) do
                local rec = activeEspRecords[targetInst]
                if not rec then
                    local hl = Instance.new("Highlight")
                    hl.Adornee = targetInst
                    hl.FillColor = info.Color
                    hl.OutlineColor = info.Color
                    hl.FillTransparency = 0.72
                    hl.OutlineTransparency = 0.15
                    hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                    hl.Parent = EspContainer

                    local bb = Instance.new("BillboardGui")
                    bb.Adornee = info.Part
                    bb.Size = UDim2.fromOffset(160, 28)
                    bb.StudsOffset = Vector3.new(0, 2.8, 0)
                    bb.AlwaysOnTop = true

                    local txt = Instance.new("TextLabel")
                    txt.Name = "Tag"
                    txt.Size = UDim2.fromScale(1, 1)
                    txt.BackgroundTransparency = 1
                    txt.Font = Enum.Font.GothamBold
                    txt.TextSize = 12
                    txt.TextStrokeTransparency = 0.25
                    txt.TextColor3 = info.Color
                    txt.Parent = bb

                    bb.Parent = EspContainer
                    rec = { Highlight = hl, Billboard = bb, Label = txt }
                    activeEspRecords[targetInst] = rec
                end

                local distTxt = ""
                if hrp and info.Part and info.Part.Parent then
                    local d = math.round((hrp.Position - info.Part.Position).Magnitude)
                    distTxt = string.format(" [%dm]", d)
                end
                rec.Highlight.FillColor = info.Color
                rec.Highlight.OutlineColor = info.Color
                rec.Label.TextColor3 = info.Color
                rec.Label.Text = info.Label .. distTxt
            end
        end)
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

            -- Track positive gold deltas across runs into SessionStats.TotalGoldEarned
            local curRunGold = tonumber(LocalPlayer:GetAttribute("RunGoldEarned")) or 0
            local prevRunGold = tonumber(SessionStats.LastObservedRunGold) or 0
            if curRunGold > prevRunGold then
                SessionStats.TotalGoldEarned = (tonumber(SessionStats.TotalGoldEarned) or 0) + (curRunGold - prevRunGold)
            end
            SessionStats.LastObservedRunGold = curRunGold

            setVitals(state or "Loading", cls, hp, maxHp, mana, maxMana)

            -- Immediately refresh owned skills dropdown whenever Class upgrades/changes!
            if cls ~= lastKnownClass then
                local prevClass = lastKnownClass
                lastKnownClass = cls
                lastOwnedSignature = ""
                local prevEntry = prevClass and type(ClassData) == "table" and ClassData[prevClass]
                local newEntry = type(ClassData) == "table" and ClassData[cls]
                if Config.WebhookNotifyRare and prevEntry and newEntry and newEntry.Parent == prevClass then
                    sendWebhook("⚔️ Class Upgraded!", string.format("**%s** → **%s**", tostring(prevClass), tostring(cls)), "00B3FF", nil,
                        { DedupeKey = "ClassUp:" .. tostring(cls), Ping = true })
                end
            end

            -- Boss Fight entry notification (GameFolder.BossFight rising edge)
            local bossFlag = GameFolder and GameFolder:GetAttribute("BossFight") == true
            if bossFlag and not lastBossFightFlag and Config.WebhookNotifyRare then
                sendWebhook("👹 Boss Fight", "Entering a boss encounter in " .. tostring(GameFolder:GetAttribute("Zone") or "the Wilds") .. ".", "CC0000", nil,
                    { DedupeKey = "Boss:" .. tostring(game.JobId) .. ":" .. tostring(GameFolder:GetAttribute("ZoneProgress")), Ping = true })
            end
            lastBossFightFlag = bossFlag and true or false
            if runEndFirstSeenAt == nil and UI.RunEnd and UI.RunEnd.Root and not UI.RunEnd.Root.Visible then
                -- RunEnd hidden again -> allow next run's summary
                resetWebhookDedupe("RunEnd:")
            end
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

            local hasLiveRealTimeBoss = (workspace:FindFirstChild("CrownFX") ~= nil)
                or (workspace:FindFirstChild("LightFX") ~= nil)
                or (workspace:FindFirstChild("RootCrownArena") ~= nil)

            if hasLiveRealTimeBoss and state ~= "Camp" and state ~= "Voting" and state ~= "Regroup" then
                -- Real-time boss phases (CrownFX / LightFX / RootCrownArena) do NOT set UI:InRunPhase() == true!
                -- Route directly into handleGather(true) at 50ms tick rate for instant DON'T MOVE / Jump / Poison Dodge / Stone Pull!
                turnStartTime = nil
                waitTime = handleGather(true)
            elseif state == "Game" then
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
            elseif is2DEventActive() then
                -- Catch 2D/3D Events even while ClientHandler.State is briefly "Loading" during transition fade
                waitTime = handleEvent()
            elseif state == "Camp" or state == "Regroup" then
                waitTime = handleCampOrRegroup(state)
            elseif state == "Gather" then
                waitTime = handleGather(false)
            elseif Config.AutoSummonBoss and state ~= "Loading" and activeChar and activeChar:FindFirstChild("HumanoidRootPart") and #getSortedEnemies() == 0 and tryTriggerBossOrObjective(false) then
                -- Catch Boss-intro free-roam rooms ("Knock" / Altar / Shrine) under any custom state
                waitTime = getPromptCooldown()
            else
                setStatus("State: " .. tostring(state or "Loading"))
                waitTime = Config.LoopInterval
            end
        end)

        if not okTick then
            setStatus("Recovering: " .. tostring(tickErr):sub(1, 34))
            waitTime = 0.5
            consecutiveTickErrors = consecutiveTickErrors + 1
            if consecutiveTickErrors == 10 and Config.WebhookNotifyErrors then
                sendWebhook("⚠️ Repeated Loop Errors", "Main loop failed 10 ticks in a row; watchdog is recovering.", "E06666",
                    { { name = "Error", value = tostring(tickErr):sub(1, 900), inline = false } }, { Ping = true })
            end
        else
            consecutiveTickErrors = 0
        end

        task.wait(waitTime or Config.LoopInterval)
    end
end

-- ============================================================================
-- ENTRYPOINT DISPATCH (NON-BLOCKING MANAGED BACKGROUND THREAD)
-- ============================================================================
spawnManaged(function()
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