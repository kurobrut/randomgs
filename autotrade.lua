-- Auto Accept Trade + Anti AFK (standalone, fixed)
local ENV = (getgenv and getgenv()) or _G

if type(ENV.__AutoTradeShutdown) == "function" then
    pcall(ENV.__AutoTradeShutdown)
    ENV.__AutoTradeShutdown = nil
end

if not game:IsLoaded() then
    game.Loaded:Wait()
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")

local player = Players.LocalPlayer
while not player do
    task.wait()
    player = Players.LocalPlayer
end

--// THREAD IDENTITY (fixes nil calls / capability errors on mobile executors)
local function restoreIdentity()
    local setId = setthreadidentity or set_thread_identity or setidentity
        or (syn and syn.set_thread_identity)
    if type(setId) == "function" then
        pcall(setId, 8)
    end
end

local function withIdentity(module)
    if type(module) ~= "table" then
        return module
    end

    return setmetatable({}, {
        __index = function(_, key)
            local value = module[key]
            if type(value) == "function" then
                return function(...)
                    restoreIdentity()
                    return value(...)
                end
            end
            return value
        end,
        __newindex = function(_, key, value)
            module[key] = value
        end,
    })
end

restoreIdentity()

--// LOAD GAME MODULES (Fsys first, direct require as fallback)
local Router, ClientData

do
    local okFsys, fsysModule = pcall(function()
        return require(ReplicatedStorage:WaitForChild("Fsys", 15))
    end)

    if okFsys and type(fsysModule) == "table" and type(fsysModule.load) == "function" then
        local okR, r = pcall(fsysModule.load, "RouterClient")
        if okR and type(r) == "table" then
            Router = r
        end

        local okC, c = pcall(fsysModule.load, "ClientData")
        if okC and type(c) == "table" then
            ClientData = c
        end
    end

    if not Router then
        local ok, r = pcall(function()
            return require(ReplicatedStorage.ClientModules.Core.RouterClient.RouterClient)
        end)
        if ok and type(r) == "table" then
            Router = r
        end
    end

    if not ClientData then
        local ok, c = pcall(function()
            return require(ReplicatedStorage.ClientModules.Core.ClientData)
        end)
        if ok and type(c) == "table" then
            ClientData = c
        end
    end
end

assert(Router, "[AutoTrade] Could not load RouterClient")

Router = withIdentity(Router)
ClientData = ClientData and withIdentity(ClientData) or nil

--// LOAD RAYFIELD (safe)
local function loadRayfield()
    local okFetch, source = pcall(function()
        return game:HttpGet("https://sirius.menu/rayfield")
    end)

    if not okFetch or type(source) ~= "string" or source == "" then
        error("Failed to download Rayfield: " .. tostring(source))
    end

    if type(loadstring) ~= "function" then
        error("This executor has no loadstring")
    end

    local chunk, compileError = loadstring(source)
    if not chunk then
        error("Failed to compile Rayfield: " .. tostring(compileError))
    end

    local okRun, lib = pcall(chunk)
    if not okRun or type(lib) ~= "table" then
        error("Failed to initialize Rayfield: " .. tostring(lib))
    end

    return lib
end

local Rayfield = loadRayfield()
restoreIdentity()

--// SETTINGS
local settings = {
    AutoAccept = true,
    TradeMode = "Everyone", -- Everyone / Friends Only / Whitelist
    Whitelist = "",
    AntiAFK = true,
    SequenceSeconds = 60,
}

local alive = true
local connections = {}
local token = 0
local accepted = 0
local inTrade = false

local function track(conn)
    if conn then
        table.insert(connections, conn)
    end
    return conn
end

local function notify(title, content, duration)
    pcall(function()
        restoreIdentity()
        Rayfield:Notify({
            Title = title,
            Content = content,
            Duration = duration or 3,
        })
    end)
end

--// HELPERS
local function getRemote(name)
    local ok, remote = pcall(function()
        return Router.get(name)
    end)
    return ok and remote or nil
end

-- Try both FireServer and InvokeServer (same as Cubix)
local function fireBoth(remote, ...)
    if not remote then
        return
    end

    local args = table.pack(...)

    task.spawn(function()
        pcall(function()
            remote:FireServer(table.unpack(args, 1, args.n))
        end)
    end)

    task.spawn(function()
        pcall(function()
            remote:InvokeServer(table.unpack(args, 1, args.n))
        end)
    end)
end

local function resolvePlayer(obj)
    if typeof(obj) == "Instance" and obj:IsA("Player") then
        return obj
    elseif typeof(obj) == "number" then
        return Players:GetPlayerByUserId(obj)
    elseif typeof(obj) == "string" then
        local wanted = string.lower(obj)
        for _, p in ipairs(Players:GetPlayers()) do
            if string.lower(p.Name) == wanted
                or string.lower(p.DisplayName) == wanted then
                return p
            end
        end
    end
    return nil
end

local function shouldAccept(fromPlayer)
    if not fromPlayer or fromPlayer == player then
        return false
    end

    if settings.TradeMode == "Everyone" then
        return true
    elseif settings.TradeMode == "Friends Only" then
        local ok, isFriend = pcall(function()
            return player:IsFriendsWith(fromPlayer.UserId)
        end)
        return ok and isFriend == true
    elseif settings.TradeMode == "Whitelist" then
        for name in string.gmatch(settings.Whitelist or "", "[^,%s]+") do
            if string.lower(name) == string.lower(fromPlayer.Name) then
                return true
            end
        end
    end

    return false
end

--// TRADE UI DETECTION (looks for a visible "trade" window with action buttons)
local PlayerGui = player:WaitForChild("PlayerGui")

local function actionKind(obj)
    local name = string.lower(obj.Name or "")

    if name:find("accept", 1, true) then return "accept" end
    if name:find("decline", 1, true) then return "decline" end
    if name:find("confirm", 1, true) then return "confirm" end

    return nil
end

local function effectivelyVisible(obj)
    local current = obj

    while current and current ~= PlayerGui do
        if current:IsA("ScreenGui") then
            if not current.Enabled then
                return false
            end
        elseif current:IsA("GuiObject") then
            if not current.Visible then
                return false
            end
        end

        current = current.Parent
    end

    return current == PlayerGui
end

local function scanTradeUi()
    local best = 0

    for _, gui in ipairs(PlayerGui:GetChildren()) do
        if gui:IsA("ScreenGui") and gui.Enabled then
            for _, obj in ipairs(gui:GetDescendants()) do
                if (obj:IsA("Frame") or obj:IsA("CanvasGroup"))
                    and string.lower(obj.Name):find("trade", 1, true) then

                    local kinds = {}
                    local count = 0

                    for _, d in ipairs(obj:GetDescendants()) do
                        if d:IsA("GuiObject") then
                            local kind = actionKind(d)
                            if kind and not kinds[kind] and effectivelyVisible(d) then
                                kinds[kind] = true
                                count += 1
                            end
                        end
                    end

                    if count > best then
                        best = count
                    end
                end
            end
        end
    end

    return best >= 2
end

task.spawn(function()
    while alive do
        local ok, result = pcall(scanTradeUi)
        inTrade = ok and result == true
        task.wait(0.5)
    end
end)

--// ACCEPT SEQUENCE
local function runAcceptSequence(fromPlayer)
    token += 1
    local myToken = token

    local function valid()
        return alive and settings.AutoAccept and token == myToken
    end

    task.spawn(function()
        local requestRemote = getRemote("TradeAPI/AcceptOrDeclineTradeRequest")
        local negotiationRemote = getRemote("TradeAPI/AcceptNegotiation")
        local confirmRemote = getRemote("TradeAPI/ConfirmTrade")

        -- 1) accept the request
        if requestRemote then
            fireBoth(requestRemote, fromPlayer, true)
            accepted += 1
        end

        -- 2) accept + confirm repeatedly until the trade closes
        local startedAt = os.clock()
        local deadline = startedAt + settings.SequenceSeconds
        local sawTrade = false

        while valid() and os.clock() < deadline do
            if inTrade then
                sawTrade = true
            elseif sawTrade then
                break -- trade finished
            end

            fireBoth(negotiationRemote)
            fireBoth(confirmRemote)

            task.wait(0.25)
        end
    end)
end

local requestEvent
pcall(function()
    requestEvent = Router.get_event("TradeAPI/TradeRequestReceived")
end)

if requestEvent then
    track(requestEvent.OnClientEvent:Connect(function(...)
        if not alive or not settings.AutoAccept then
            return
        end

        local fromPlayer = resolvePlayer((...))

        if shouldAccept(fromPlayer) then
            runAcceptSequence(fromPlayer)
        end
    end))
else
    warn("[AutoTrade] TradeRequestReceived event not found.")
end

--// ANTI AFK
track(player.Idled:Connect(function()
    if not alive or not settings.AntiAFK then
        return
    end

    pcall(function()
        VirtualUser:CaptureController()
        VirtualUser:ClickButton2(Vector2.new(0, 0))
    end)
end))

--// SHUTDOWN (set before UI so a UI failure can't leave a stuck copy)
ENV.__AutoTradeShutdown = function()
    alive = false
    token += 1

    for _, conn in ipairs(connections) do
        pcall(function()
            conn:Disconnect()
        end)
    end
    table.clear(connections)

    pcall(function()
        Rayfield:Destroy()
    end)
end

--// UI (wrapped so the script keeps working even if the menu fails)
local uiOk, uiErr = pcall(function()
    restoreIdentity()

    local Window = Rayfield:CreateWindow({
        Name = "Auto Trade",
        LoadingTitle = "Auto Trade",
        ConfigurationSaving = { Enabled = false },
        DisableRayfieldPrompts = true,
        DisableBuildWarnings = true,
        KeySystem = false,
    })

    restoreIdentity()

    local Tab = Window:CreateTab("Main", "home")

    Tab:CreateSection("Auto Accept Trade")

    Tab:CreateToggle({
        Name = "Auto Accept Trades",
        CurrentValue = settings.AutoAccept,
        Callback = function(value)
            settings.AutoAccept = value
            if not value then
                token += 1 -- cancels any running sequence
            end
        end,
    })

    Tab:CreateDropdown({
        Name = "Accept Trades From",
        Options = { "Everyone", "Friends Only", "Whitelist" },
        CurrentOption = { settings.TradeMode },
        MultipleOptions = false,
        Callback = function(option)
            local value = type(option) == "table" and option[1] or option
            if value and value ~= "" then
                settings.TradeMode = value
            end
        end,
    })

    Tab:CreateInput({
        Name = "Whitelist (comma separated)",
        PlaceholderText = "user1, user2",
        RemoveTextAfterFocusLost = false,
        CurrentValue = settings.Whitelist,
        Callback = function(text)
            settings.Whitelist = tostring(text or "")
        end,
    })

    Tab:CreateSlider({
        Name = "Max Accept Time",
        Range = { 10, 180 },
        Increment = 5,
        Suffix = "s",
        CurrentValue = settings.SequenceSeconds,
        Callback = function(value)
            settings.SequenceSeconds = value
        end,
    })

    Tab:CreateButton({
        Name = "Show Trades Accepted",
        Callback = function()
            notify("Auto Trade", "Trades accepted this session: " .. accepted, 4)
        end,
    })

    Tab:CreateSection("Anti AFK")

    Tab:CreateToggle({
        Name = "Anti AFK",
        CurrentValue = settings.AntiAFK,
        Callback = function(value)
            settings.AntiAFK = value
        end,
    })
end)

if not uiOk then
    warn("[AutoTrade] Menu failed, running without UI: " .. tostring(uiErr))
end

notify("Auto Trade", "Loaded. Auto Accept and Anti AFK are on.", 4)
