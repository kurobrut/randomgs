-- Auto Accept Trade + Anti AFK (standalone)
local ENV = (getgenv and getgenv()) or _G

if type(ENV.__AutoTradeShutdown) == "function" then
    pcall(ENV.__AutoTradeShutdown)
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

local Fsys = require(ReplicatedStorage:WaitForChild("Fsys")).load
local Router = Fsys("RouterClient")
local ClientData = Fsys("ClientData")

local Rayfield = loadstring(game:HttpGet("https://sirius.menu/rayfield"))()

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

local function track(conn)
    table.insert(connections, conn)
    return conn
end

local function notify(title, content, duration)
    pcall(function()
        Rayfield:Notify({ Title = title, Content = content, Duration = duration or 3 })
    end)
end

--// HELPERS
local function getRemote(name)
    local ok, remote = pcall(Router.get, name)
    return ok and remote or nil
end

-- Same as Cubix: try both FireServer and InvokeServer
local function fireBoth(remote, ...)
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
        return ok and isFriend
    elseif settings.TradeMode == "Whitelist" then
        for name in string.gmatch(settings.Whitelist or "", "[^,%s]+") do
            if string.lower(name) == string.lower(fromPlayer.Name) then
                return true
            end
        end
    end

    return false
end

-- Best-effort check for an open trade. If the game doesn't expose it,
-- this just returns nil and the sequence runs until its time limit.
local function getTradeActive()
    local ok, trade = pcall(function()
        return ClientData.get("trade")
    end)
    if not ok then
        return nil
    end
    return trade ~= nil
end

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
        local deadline = os.clock() + settings.SequenceSeconds
        local sawTrade = false

        while valid() and os.clock() < deadline do
            local active = getTradeActive()

            if active then
                sawTrade = true
            elseif active == false and sawTrade then
                break -- trade finished
            end

            if negotiationRemote then
                fireBoth(negotiationRemote)
            end

            if confirmRemote then
                fireBoth(confirmRemote)
            end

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

--// UI
local Window = Rayfield:CreateWindow({
    Name = "Auto Trade",
    LoadingTitle = "Auto Trade",
    ConfigurationSaving = { Enabled = false },
    KeySystem = false,
})

local Tab = Window:CreateTab("Main", 4483362458)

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
