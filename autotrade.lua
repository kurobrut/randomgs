if not game:IsLoaded() then
    game.Loaded:Wait()
end

--// SERVICES

local Players = game:GetService("Players")
local RS = game:GetService("ReplicatedStorage")
local VirtualUser = game:GetService("VirtualUser")

local LP = Players.LocalPlayer
local API = RS:WaitForChild("API")
local ENV = (getgenv and getgenv()) or _G

--// STOP PREVIOUS INSTANCE

for _, key in ipairs({
    "__RayfieldAutoTradeStop",
    "__AutoTradeStop",
    "__AutoTradeUIStop",
    "__AMTradeQueueStop"
}) do
    if type(ENV[key]) == "function" then
        pcall(ENV[key])
    end
end

--// CONFIG

local CONFIG = {
    MaxItems = 18,
    RequestTimeout = 20,
    RepeatDelay = 1,

    OfferTimeout = 20,
    NegotiationTimeout = 60,
    ConfirmationTimeout = 60,
    InventorySyncTimeout = 12,

    StableTime = 2,
    AcceptInterval = 1,
    ConfirmInterval = 1,

    MaxAcceptAttempts = 20,
    MaxConfirmAttempts = 20,
    MaxFailures = 3,

    BatchYieldEvery = 6,
    IncomingCooldown = 3,
    EveryonePollInterval = 0.1
}

--// STATE

local State = {
    Player = nil,
    Amount = 0,

    Categories = {},
    Items = {},
    Filters = {},

    Inventory = {},
    VisibleItems = {},

    Traded = 0,
    CompletedTrades = 0,
    Failures = 0,

    RequestSent = false,
    RequestTime = 0,
    LastTradeKey = nil
}

local running = true
local autoTrade = false
local autoEveryone = false
local disablePopups = false
local antiAfkEnabled = true

local tradeGeneration = 0
local everyoneGeneration = 0

local processing = false
local everyoneProcessing = false
local refreshing = false
local inventoryRefreshing = false
local restoringConfig = false

local connections = {}
local antiAfkConnection = nil

local Rayfield
local TradeToggle
local EveryoneToggle
local PopupToggle
local AntiAfkToggle
local PlayerDropdown
local CategoryDropdown
local ItemDropdown

--// MODULES

local load = require(
    RS:WaitForChild("Fsys")
).load

local function SafeLoad(name)
    local ok, result = pcall(function()
        return load(name)
    end)

    if ok then
        return result
    end

    warn("[AutoTrade] Module error:", name, result)
    return nil
end

local ClientData = SafeLoad("ClientData")
local ItemDB = SafeLoad("ItemDB")
local ItemHider = SafeLoad("ItemHider")
local Router = SafeLoad("RouterClient")

if not ClientData or not ItemDB or not Router then
    error("Required trading modules unavailable")
end

--// GENERAL HELPERS

local function Log(...)
    print("[AutoTrade]", ...)
end

local function Track(connection)
    if connection then
        table.insert(connections, connection)
    end
    return connection
end

local function Notify(title, message, duration)
    if not Rayfield then
        return
    end

    pcall(function()
        Rayfield:Notify({
            Title = title,
            Content = tostring(message),
            Duration = duration or 6,
            Image = 4483362458
        })
    end)
end

local function Count(tbl)
    local n = 0
    for _ in pairs(tbl or {}) do
        n += 1
    end
    return n
end

local function Single(value)
    if type(value) == "string" then
        return value
    end

    if type(value) == "table" then
        if type(value[1]) == "string" then
            return value[1]
        end

        for key, selected in pairs(value) do
            if type(key) == "string"
                and selected == true then
                return key
            end
        end
    end

    return nil
end

local function Multi(value)
    local result = {}

    if type(value) == "string" then
        result[value] = true

    elseif type(value) == "table" then
        for key, entry in pairs(value) do
            if type(key) == "number"
                and type(entry) == "string" then

                result[entry] = true

            elseif type(key) == "string"
                and entry == true then

                result[key] = true
            end
        end
    end

    return result
end

local function GetData(key)
    local ok, result = pcall(function()
        return ClientData.get(key)
    end)
    return ok and result or nil
end

local function GetRemote(name)
    local ok, remote = pcall(function()
        return Router.get("TradeAPI/" .. name)
    end)

    if ok and remote then
        return remote
    end

    return API:FindFirstChild("TradeAPI/" .. name)
end

local function FireRemote(name, ...)
    local remote = GetRemote(name)

    if not remote then
        return false, "Remote missing: " .. name
    end

    local args = table.pack(...)

    return pcall(function()
        remote:FireServer(
            table.unpack(args, 1, args.n)
        )
    end)
end

--// ANTI-AFK

local function SetAntiAFK(enabled)
    antiAfkEnabled = enabled == true

    if antiAfkConnection then
        pcall(function()
            antiAfkConnection:Disconnect()
        end)

        antiAfkConnection = nil
    end

    if not antiAfkEnabled or not running then
        Log("Anti-AFK disabled")
        return
    end

    antiAfkConnection = LP.Idled:Connect(function()
        if not running or not antiAfkEnabled then
            return
        end

        pcall(function()
            VirtualUser:CaptureController()
            VirtualUser:ClickButton2(
                Vector2.new(0, 0)
            )
        end)

        Log("Anti-AFK activity triggered")
    end)

    Log("Anti-AFK enabled")
end

--// DISABLE POPUPS

local PlayerGui = LP:WaitForChild("PlayerGui")
local popupConnections = {}
local currentDialog = nil
local originalDialogVisible = nil

local function DisconnectPopupConnections()
    for _, connection in ipairs(popupConnections) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    table.clear(popupConnections)
end

local function HideDialog()
    if not disablePopups then
        return
    end

    local dialogApp = PlayerGui:FindFirstChild(
        "DialogApp"
    )

    local dialog = dialogApp
        and dialogApp:FindFirstChild("Dialog")

    if not dialog or not dialog:IsA("GuiObject") then
        return
    end

    if currentDialog ~= dialog then
        DisconnectPopupConnections()

        currentDialog = dialog
        originalDialogVisible = dialog.Visible

        table.insert(
            popupConnections,
            dialog:GetPropertyChangedSignal(
                "Visible"
            ):Connect(function()
                if running
                    and disablePopups
                    and dialog.Visible then

                    dialog.Visible = false
                end
            end)
        )
    end

    if dialog.Visible then
        dialog.Visible = false
    end
end

local function SetDisablePopups(value)
    disablePopups = value == true

    if disablePopups then
        HideDialog()
    else
        DisconnectPopupConnections()

        if currentDialog
            and currentDialog.Parent
            and originalDialogVisible ~= nil then

            pcall(function()
                currentDialog.Visible =
                    originalDialogVisible
            end)
        end

        currentDialog = nil
        originalDialogVisible = nil
    end
end

Track(
    PlayerGui.DescendantAdded:Connect(function(obj)
        if not running or not disablePopups then
            return
        end

        if obj.Name == "Dialog"
            or obj.Name == "DialogApp" then

            task.defer(HideDialog)
        end
    end)
)

--// PLAYERS

local function GetPlayers()
    local result = {}

    for _, player in ipairs(Players:GetPlayers()) do
        if player ~= LP then
            table.insert(result, player.Name)
        end
    end

    table.sort(result)
    return result
end

local function Target()
    return State.Player
        and Players:FindFirstChild(State.Player)
        or nil
end

local function ResolvePlayer(value)
    if typeof(value) == "Instance"
        and value:IsA("Player") then
        return value
    end

    if typeof(value) == "number" then
        return Players:GetPlayerByUserId(value)
    end

    if typeof(value) == "string" then
        return Players:FindFirstChild(value)
            or Players:GetPlayerByUserId(
                tonumber(value) or -1
            )
    end

    return nil
end

--// CATEGORIES

local CATEGORY_NAMES = {
    pets = "Pets",
    pet_accessories = "Pet Wear",
    strollers = "Strollers",
    food = "Food",
    transport = "Vehicles",
    toys = "Toys",
    gifts = "Gifts",
    stickers = "Stickers",
    houses = "Houses"
}

local CATEGORIES = {
    "All",
    "Pets",
    "Pet Wear",
    "Strollers",
    "Food",
    "Vehicles",
    "Toys",
    "Gifts",
    "Stickers",
    "Houses"
}

local FILTERS = {
    "Exclude eggs",
    "Exclude pets",
    "Exclude regulars",
    "Exclude neons",
    "Exclude megas"
}

--// INVENTORY

local function ReadInventory()
    local raw = GetData("inventory")

    if type(raw) ~= "table" then
        return nil
    end

    local result = {}

    for category, entries in pairs(raw) do
        if type(entries) == "table" then
            for id, entry in pairs(entries) do
                if type(entry) == "table"
                    and entry.kind then

                    local group = ItemDB[category]

                    local definition =
                        type(group) == "table"
                        and group[entry.kind]
                        or nil

                    local unique = entry.unique or id

                    if unique ~= nil then
                        table.insert(result, {
                            Unique = tostring(unique),
                            Kind = entry.kind,
                            Category = category,

                            CategoryName =
                                CATEGORY_NAMES[category]
                                or tostring(category),

                            Name = tostring(
                                definition
                                and definition.name
                                or entry.kind
                            ),

                            Properties =
                                entry.properties or {},

                            Definition = definition,
                            Data = entry
                        })
                    end
                end
            end
        end
    end

    table.sort(result, function(a, b)
        local an = a.Name:lower()
        local bn = b.Name:lower()

        if an == bn then
            return a.Unique < b.Unique
        end

        return an < bn
    end)

    return result
end

local function ItemKey(item)
    return tostring(item.Category)
        .. "::"
        .. tostring(item.Kind)
end

local function CategoryAllowed(item)
    if Count(State.Categories) == 0 then
        return true
    end

    return State.Categories.All == true
        or State.Categories[item.CategoryName] == true
end

local function IsEgg(item)
    if item.Category ~= "pets" then
        return false
    end

    return item.Name:lower():find(
        "egg", 1, true
    ) ~= nil
        or tostring(item.Kind):lower():find(
            "egg", 1, true
        ) ~= nil
end

local function PassesFilters(item)
    local f = State.Filters
    local p = item.Properties

    local neon = p.neon == true
    local mega = p.mega_neon == true

    if f["Exclude eggs"] and IsEgg(item) then
        return false
    end

    if f["Exclude pets"]
        and item.Category == "pets"
        and not IsEgg(item) then
        return false
    end

    if f["Exclude regulars"]
        and item.Category == "pets"
        and not IsEgg(item)
        and not neon
        and not mega then
        return false
    end

    if f["Exclude neons"]
        and neon
        and not mega then
        return false
    end

    if f["Exclude megas"] and mega then
        return false
    end

    return true
end

local function IsTradeable(item)
    if not ItemHider
        or not item.Definition
        or type(ItemHider.is_item_tradeable)
            ~= "function" then
        return false
    end

    local ok, result = pcall(function()
        return ItemHider.is_item_tradeable(
            item.Definition,
            item.Data
        )
    end)

    return ok and result == true
end

--// ITEM DROPDOWN

local function RefreshItemDropdown()
    if not ItemDropdown or refreshing then
        return
    end

    local options = {}
    local mapping = {}
    local seen = {}

    for _, item in ipairs(State.Inventory) do
        if CategoryAllowed(item) then
            local key = ItemKey(item)

            if not seen[key] then
                seen[key] = true

                local label = item.Name

                if mapping[label] then
                    label = label .. " {" .. key .. "}"
                end

                mapping[label] = key
                table.insert(options, label)
            end
        end
    end

    table.sort(options)

    refreshing = true
    State.VisibleItems = mapping

    local ok, err = pcall(function()
        ItemDropdown:Refresh(options, true)

        local selected = {}

        for _, label in ipairs(options) do
            if State.Items[mapping[label]] then
                table.insert(selected, label)
            end
        end

        ItemDropdown:Set(selected)
    end)

    refreshing = false

    if not ok then
        warn("[AutoTrade] Dropdown:", err)
    end
end

local function RefreshInventory()
    if inventoryRefreshing then
        return false
    end

    inventoryRefreshing = true

    local ok, items = pcall(ReadInventory)

    if ok and type(items) == "table" then
        State.Inventory = items
        RefreshItemDropdown()
    end

    inventoryRefreshing = false

    return ok and type(items) == "table"
end

local function ApplyItems(value)
    if refreshing then
        return
    end

    local chosen = Multi(value)

    for _, key in pairs(State.VisibleItems) do
        State.Items[key] = nil
    end

    for label in pairs(chosen) do
        local key = State.VisibleItems[label]

        if key then
            State.Items[key] = true
        end
    end
end

--// MATCHING INVENTORY

local function MatchingInventory()
    local inventory = ReadInventory()

    if not inventory then
        return nil
    end

    State.Inventory = inventory

    local result = {}
    local noSpecificItems = Count(State.Items) == 0

    for _, item in ipairs(inventory) do
        local itemAllowed =
            noSpecificItems
            or State.Items[ItemKey(item)] == true

        if CategoryAllowed(item)
            and itemAllowed
            and PassesFilters(item)
            and IsTradeable(item) then

            result[item.Unique] = item
        end
    end

    return result
end

--// QUOTA

local function QuotaRemaining()
    if State.Amount <= 0 then
        return math.huge
    end

    return math.max(
        0,
        State.Amount - State.Traded
    )
end

local function QuotaReached()
    return State.Amount > 0
        and State.Traded >= State.Amount
end

local function ResolveItems()
    local matching = MatchingInventory()

    if not matching then
        return nil
    end

    local items = {}

    for _, item in pairs(matching) do
        table.insert(items, item)
    end

    table.sort(items, function(a, b)
        local an = a.Name:lower()
        local bn = b.Name:lower()

        if an == bn then
            return a.Unique < b.Unique
        end

        return an < bn
    end)

    local limit = math.min(
        CONFIG.MaxItems,
        QuotaRemaining()
    )

    local result = {}

    for _, item in ipairs(items) do
        if #result >= limit then
            break
        end

        table.insert(result, item)
    end

    return result
end

--// TRADE STATE

local function GetTrade()
    local trade = GetData("trade")

    if type(trade) == "table"
        and trade.sender
        and trade.recipient then
        return trade
    end

    return nil
end

local function IsOurTrade(trade)
    return trade
        and (
            trade.sender == LP
            or trade.recipient == LP
        )
end

local function CorrectTarget(trade)
    local target = Target()

    return target and trade and (
        (
            trade.sender == LP
            and trade.recipient == target
        ) or (
            trade.recipient == LP
            and trade.sender == target
        )
    )
end

local function MyOffer(trade)
    if not IsOurTrade(trade) then
        return nil
    end

    return trade.sender == LP
        and trade.sender_offer
        or trade.recipient_offer
end

local function OtherOffer(trade)
    if not IsOurTrade(trade) then
        return nil
    end

    return trade.sender == LP
        and trade.recipient_offer
        or trade.sender_offer
end

local function Signature(offer)
    local ids = {}

    for _, item in pairs(
        (offer and offer.items) or {}
    ) do
        if type(item) == "table"
            and item.unique then

            table.insert(
                ids,
                tostring(item.unique)
            )
        end
    end

    table.sort(ids)
    return table.concat(ids, "|")
end

local function ExpectedSignature(items)
    local ids = {}

    for _, item in ipairs(items) do
        table.insert(ids, item.Unique)
    end

    table.sort(ids)
    return table.concat(ids, "|")
end

local function TradeKey(trade)
    return tostring(trade.trade_id or trade)
end

--// CONTROL

local function StopTrade(message, showNotice)
    -- Stop the worker immediately so no further requests are sent.
    autoTrade = false
    tradeGeneration += 1

    State.RequestSent = false
    State.RequestTime = 0
    State.LastTradeKey = nil

    -- Update Rayfield outside the trade worker. Some Rayfield builds
    -- do not reliably redraw a toggle when Set(false) is called inline
    -- from the same task that is processing the trade.
    if TradeToggle then
        task.defer(function()
            if TradeToggle then
                pcall(function()
                    TradeToggle:Set(false)
                end)
            end
        end)
    end

    if showNotice then
        Notify(
            "Auto Trade",
            message or "Stopped",
            7
        )
    end
end

local function StopEveryone()
    autoEveryone = false
    everyoneGeneration += 1

    if EveryoneToggle then
        task.defer(function()
            if EveryoneToggle then
                pcall(function()
                    EveryoneToggle:Set(false)
                end)
            end
        end)
    end
end

local function FinishTrade(reason)
    local message = string.format(
        "%s %d items transferred across %d trades.",
        reason,
        State.Traded,
        State.CompletedTrades
    )

    -- Use the same stop path as manual/error stops, including the UI reset.
    StopTrade(message, false)

    Notify(
        "Trading Complete!",
        message,
        10
    )
end

local function Valid(token, key)
    if not running
        or not autoTrade
        or tradeGeneration ~= token then
        return false
    end

    local trade = GetTrade()

    return trade
        and CorrectTarget(trade)
        and TradeKey(trade) == key
end

local function WaitFor(token, timeout, callback)
    local deadline = os.clock() + timeout

    while running
        and autoTrade
        and tradeGeneration == token
        and os.clock() < deadline do

        local ok, result = pcall(callback)

        if ok and result then
            return true
        end

        task.wait(0.1)
    end

    return false
end

--// SEND TRADE REQUEST

local function SendTradeRequest()
    local target = Target()

    if not target then
        return false, "Player unavailable"
    end

    return FireRemote(
        "SendTradeRequest",
        target
    )
end

--// TRANSFER VERIFICATION

local function VerifyTransfer(before, offered, token)
    local deadline =
        os.clock() + CONFIG.InventorySyncTimeout

    while running
        and autoTrade
        and tradeGeneration == token
        and os.clock() < deadline do

        local after = MatchingInventory()

        if after then
            local removed = 0

            for _, item in ipairs(offered) do
                if before[item.Unique]
                    and not after[item.Unique] then

                    removed += 1
                end
            end

            if removed == #offered then
                return true, removed
            end
        end

        task.wait(0.3)
    end

    return false, 0
end

--// PROCESS SELECTED-PLAYER TRADE

local function ProcessTrade(token)
    local trade = GetTrade()

    if not CorrectTarget(trade)
        or trade.current_stage ~= "negotiation" then

        return false, "Wrong trade or stage"
    end

    local key = TradeKey(trade)
    local items = ResolveItems()

    if not items or #items == 0 then
        return false, "No matching items"
    end

    local expected = ExpectedSignature(items)
    local mine = MyOffer(trade)

    if not mine or mine.negotiated then
        return false, "Offer unavailable"
    end

    local existing = {}
    local permitted = {}

    for _, item in ipairs(items) do
        permitted[item.Unique] = true
    end

    for _, item in pairs(mine.items or {}) do
        if type(item) == "table"
            and item.unique then

            existing[tostring(item.unique)] = true
        end
    end

    for id in pairs(existing) do
        if not permitted[id] then
            return false, "Unexpected outgoing item"
        end
    end

    -- FAST ADD

    local added = 0

    for _, item in ipairs(items) do
        if not Valid(token, key) then
            return false, "Trade changed"
        end

        if not existing[item.Unique] then
            local ok, err = FireRemote(
                "AddItemToOffer",
                item.Unique
            )

            if not ok then
                return false, tostring(err)
            end

            added += 1

            if added % CONFIG.BatchYieldEvery == 0 then
                task.wait()
            end
        end
    end

    -- VERIFY OFFER

    local ready = WaitFor(
        token,
        CONFIG.OfferTimeout,
        function()
            local t = GetTrade()

            return Valid(token, key)
                and t.current_stage == "negotiation"
                and Signature(MyOffer(t)) == expected
        end
    )

    if not ready then
        return false, "Offer not verified"
    end

    -- NEGOTIATION STABILITY

    trade = GetTrade()

    local partnerSignature =
        Signature(OtherOffer(trade))

    local version = nil
    local stableSince = os.clock()

    local stable = WaitFor(token, 25, function()
        local t = GetTrade()

        if not Valid(token, key)
            or t.current_stage ~= "negotiation"
            or Signature(MyOffer(t)) ~= expected
            or Signature(OtherOffer(t))
                ~= partnerSignature then

            return false
        end

        local v = tostring(t.offer_version)

        if v ~= version then
            version = v
            stableSince = os.clock()
        end

        return os.clock() - stableSince
            >= CONFIG.StableTime
    end)

    if not stable then
        return false, "Offer changed"
    end

    -- ACCEPT NEGOTIATION

    local lastAccept = -math.huge
    local attempts = 0

    local deadline =
        os.clock() + CONFIG.NegotiationTimeout

    while Valid(token, key)
        and os.clock() < deadline do

        trade = GetTrade()

        if Signature(MyOffer(trade)) ~= expected
            or Signature(OtherOffer(trade))
                ~= partnerSignature then

            return false, "Offer changed"
        end

        if trade.current_stage == "confirmation" then
            break
        end

        if trade.current_stage ~= "negotiation" then
            return false, "Stage changed"
        end

        if not MyOffer(trade).negotiated
            and os.clock() - lastAccept
                >= CONFIG.AcceptInterval then

            if attempts >= CONFIG.MaxAcceptAttempts then
                return false, "Accept attempts exceeded"
            end

            attempts += 1
            lastAccept = os.clock()

            local ok, err = FireRemote(
                "AcceptNegotiation"
            )

            if not ok then
                return false, tostring(err)
            end
        end

        task.wait(0.1)
    end

    trade = GetTrade()

    if not Valid(token, key)
        or trade.current_stage ~= "confirmation" then

        return false, "Confirmation not reached"
    end

    -- FINAL STABILITY

    local finalVersion = nil
    local finalSince = os.clock()

    local finalReady = WaitFor(
        token,
        30,
        function()
            local t = GetTrade()

            if not Valid(token, key)
                or t.current_stage ~= "confirmation"
                or Signature(MyOffer(t)) ~= expected
                or Signature(OtherOffer(t))
                    ~= partnerSignature then

                return false
            end

            local v = tostring(t.offer_version)

            if v ~= finalVersion then
                finalVersion = v
                finalSince = os.clock()
            end

            return os.clock() - finalSince
                >= CONFIG.StableTime
        end
    )

    if not finalReady then
        return false, "Final offer changed"
    end

    -- CONFIRM

    local lastConfirm = -math.huge
    local confirms = 0

    local confirmDeadline =
        os.clock() + CONFIG.ConfirmationTimeout

    while running
        and autoTrade
        and tradeGeneration == token
        and os.clock() < confirmDeadline do

        trade = GetTrade()

        if not trade then
            return true, items
        end

        if not CorrectTarget(trade)
            or TradeKey(trade) ~= key then

            return false, "Trade changed"
        end

        if trade.current_stage ~= "confirmation"
            or Signature(MyOffer(trade)) ~= expected
            or Signature(OtherOffer(trade))
                ~= partnerSignature then

            return false, "Final offer changed"
        end

        if not MyOffer(trade).confirmed
            and os.clock() - lastConfirm
                >= CONFIG.ConfirmInterval then

            if confirms >= CONFIG.MaxConfirmAttempts then
                return false, "Confirm attempts exceeded"
            end

            confirms += 1
            lastConfirm = os.clock()

            local ok, err = FireRemote(
                "ConfirmTrade"
            )

            if not ok then
                return false, tostring(err)
            end
        end

        task.wait(0.1)
    end

    return false, "Confirmation timed out"
end

--// AUTO ACCEPT EVERYONE - INCOMING REQUESTS

local incomingAttempts = {}
local AcceptRequestRemote
local TradeRequestEvent

local function BindIncoming()
    local okRemote, remote = pcall(function()
        return Router.get(
            "TradeAPI/AcceptOrDeclineTradeRequest"
        )
    end)

    if okRemote then
        AcceptRequestRemote = remote
    end

    local okEvent, event = pcall(function()
        return Router.get_event(
            "TradeAPI/TradeRequestReceived"
        )
    end)

    if okEvent then
        TradeRequestEvent = event
    end

    return AcceptRequestRemote ~= nil
        and TradeRequestEvent ~= nil
end

local function AcceptIncoming(fromPlayer)
    if not running
        or not autoEveryone
        or autoTrade
        or restoringConfig then

        return false
    end

    if not fromPlayer
        or fromPlayer == LP
        or not fromPlayer:IsA("Player") then

        return false
    end

    if GetTrade() or not AcceptRequestRemote then
        return false
    end

    local now = os.clock()
    local key = fromPlayer.UserId

    if incomingAttempts[key]
        and now - incomingAttempts[key]
            < CONFIG.IncomingCooldown then

        return false
    end

    incomingAttempts[key] = now

    local ok, result = pcall(function()
        return AcceptRequestRemote:InvokeServer(
            fromPlayer,
            true
        )
    end)

    if not ok then
        warn(
            "[AutoAccept] Request failed:",
            result
        )
        return false
    end

    return result ~= false
end

local function StartIncomingListener()
    if not BindIncoming() then
        warn(
            "[AutoAccept] Incoming event or remote unavailable"
        )
        return
    end

    Track(
        TradeRequestEvent.OnClientEvent:Connect(
            function(...)
                if not running
                    or not autoEveryone
                    or autoTrade
                    or restoringConfig then

                    return
                end

                local args = {...}
                local sender = ResolvePlayer(args[1])

                if sender then
                    task.spawn(function()
                        AcceptIncoming(sender)
                    end)
                end
            end
        )
    )
end

--// EVERYONE MODE - NEGOTIATION / CONFIRMATION

local function OwnOfferEmpty(trade)
    local mine = MyOffer(trade)

    return mine ~= nil
        and next(mine.items or {}) == nil
end

local function ProcessEveryoneTrade(token, key)
    local deadline = os.clock() + 90

    local lastSignature = nil
    local lastVersion = nil
    local stableSince = os.clock()

    local lastAccept = -math.huge
    local lastConfirm = -math.huge

    local acceptAttempts = 0
    local confirmAttempts = 0

    while running
        and autoEveryone
        and not autoTrade
        and everyoneGeneration == token
        and os.clock() < deadline do

        local trade = GetTrade()

        if not trade
            or not IsOurTrade(trade)
            or TradeKey(trade) ~= key then

            return
        end

        if not OwnOfferEmpty(trade) then
            return
        end

        local mine = MyOffer(trade)
        local partner = OtherOffer(trade)

        if not mine or not partner then
            return
        end

        local signature = Signature(partner)
        local version = tostring(trade.offer_version)

        if signature ~= lastSignature
            or version ~= lastVersion then

            lastSignature = signature
            lastVersion = version
            stableSince = os.clock()
        end

        local stable =
            os.clock() - stableSince
            >= CONFIG.StableTime

        if stable then
            if trade.current_stage == "negotiation" then

                if not mine.negotiated
                    and acceptAttempts
                        < CONFIG.MaxAcceptAttempts
                    and os.clock() - lastAccept
                        >= CONFIG.AcceptInterval then

                    acceptAttempts += 1
                    lastAccept = os.clock()

                    FireRemote(
                        "AcceptNegotiation"
                    )
                end

            elseif trade.current_stage == "confirmation" then

                if not mine.confirmed
                    and confirmAttempts
                        < CONFIG.MaxConfirmAttempts
                    and os.clock() - lastConfirm
                        >= CONFIG.ConfirmInterval then

                    confirmAttempts += 1
                    lastConfirm = os.clock()

                    FireRemote(
                        "ConfirmTrade"
                    )
                end
            end
        end

        if trade.current_stage == "negotiation"
            and acceptAttempts >= CONFIG.MaxAcceptAttempts
            and not mine.negotiated then
            return
        end

        if trade.current_stage == "confirmation"
            and confirmAttempts >= CONFIG.MaxConfirmAttempts
            and not mine.confirmed then
            return
        end

        task.wait(CONFIG.EveryonePollInterval)
    end
end

--// RAYFIELD

Rayfield = loadstring(
    game:HttpGet(
        "https://sirius.menu/rayfield"
    )
)()

local Window = Rayfield:CreateWindow({
    Name = "Adopt Me | Auto Trade",
    LoadingTitle = "Auto Trade",
    LoadingSubtitle = "Clean Trading",

    ConfigurationSaving = {
        Enabled = true,
        FolderName = "AdoptMeAutoTrade",
        FileName = "TradingSettings"
    },

    KeySystem = false
})

--// TRADING TAB

local TradingTab = Window:CreateTab(
    "Trading",
    4483362458
)

TradingTab:CreateSection("Trading")

PlayerDropdown = TradingTab:CreateDropdown({
    Name = "Player to trade",
    Options = GetPlayers(),
    CurrentOption = {},
    MultipleOptions = false,
    Flag = "AT_Player",

    Callback = function(value)
        State.Player = Single(value)
    end
})

TradingTab:CreateButton({
    Name = "Update players dropdown",

    Callback = function()
        PlayerDropdown:Refresh(
            GetPlayers(),
            true
        )
    end
})

TradeToggle = TradingTab:CreateToggle({
    Name = "Autotrade",
    CurrentValue = false,
    Flag = "AT_Autotrade",

    Callback = function(value)
        if restoringConfig then
            autoTrade = false
            return
        end

        if not value then
            autoTrade = false
            tradeGeneration += 1
            State.RequestSent = false
            return
        end

        if not Target() then
            StopTrade(
                "Select a player first",
                true
            )
            return
        end

        if autoEveryone then
            StopEveryone()
        end

        autoTrade = true
        tradeGeneration += 1

        State.Traded = 0
        State.CompletedTrades = 0
        State.Failures = 0

        State.RequestSent = false
        State.RequestTime = 0
        State.LastTradeKey = nil
    end
})

EveryoneToggle = TradingTab:CreateToggle({
    Name = "Auto Accept Everyone",
    CurrentValue = false,
    Flag = "AT_AutoEveryone",

    Callback = function(value)
        if restoringConfig then
            autoEveryone = false
            return
        end

        if not value then
            autoEveryone = false
            everyoneGeneration += 1
            return
        end

        if autoTrade then
            StopTrade()
        end

        autoEveryone = true
        everyoneGeneration += 1

        table.clear(incomingAttempts)

        Notify(
            "Auto Accept Everyone",
            "Incoming requests, negotiation and confirmation enabled for empty outgoing offers.",
            6
        )
    end
})

--// DISABLE POPUPS

PopupToggle = TradingTab:CreateToggle({
    Name = "Disable Popups",
    CurrentValue = false,
    Flag = "AT_DisablePopups",

    Callback = function(value)
        SetDisablePopups(value)
    end
})

--// ANTI-AFK TOGGLE

AntiAfkToggle = TradingTab:CreateToggle({
    Name = "Anti-AFK",
    CurrentValue = true,
    Flag = "AT_AntiAFK",

    Callback = function(value)
        if restoringConfig then
            antiAfkEnabled = value == true
            return
        end

        SetAntiAFK(value)
    end
})

-- Start Anti-AFK by default.
SetAntiAFK(true)

--// SETTINGS TAB

local SettingsTab = Window:CreateTab(
    "Toggle settings",
    4483362458
)

SettingsTab:CreateSection("Auto trade settings")

SettingsTab:CreateDropdown({
    Name = "Trade settings",
    Options = FILTERS,
    CurrentOption = {},
    MultipleOptions = true,
    Flag = "AT_Filters",

    Callback = function(value)
        State.Filters = Multi(value)
    end
})

SettingsTab:CreateInput({
    Name = "Amount to trade",
    PlaceholderText = "0 = all matching items",
    RemoveTextAfterFocusLost = false,
    Flag = "AT_Amount",

    Callback = function(value)
        State.Amount = math.max(
            0,
            math.floor(tonumber(value) or 0)
        )
    end
})

CategoryDropdown = SettingsTab:CreateDropdown({
    Name = "Categories to trade from",
    Options = CATEGORIES,
    CurrentOption = {},
    MultipleOptions = true,
    Flag = "AT_Categories",

    Callback = function(value)
        State.Categories = Multi(value)
        RefreshItemDropdown()
    end
})

ItemDropdown = SettingsTab:CreateDropdown({
    Name = "Items to trade (None = all)",
    Options = {},
    CurrentOption = {},
    MultipleOptions = true,
    Flag = "AT_Items",

    Callback = function(value)
        ApplyItems(value)
    end
})

SettingsTab:CreateButton({
    Name = "Refresh available items",

    Callback = function()
        task.spawn(RefreshInventory)
    end
})

SettingsTab:CreateButton({
    Name = "Clear selected items",

    Callback = function()
        table.clear(State.Items)
        RefreshItemDropdown()
    end
})

--// INITIAL LOAD

RefreshInventory()

restoringConfig = true

pcall(function()
    Rayfield:LoadConfiguration()
end)

-- Do not automatically transfer inventory
-- after loading a previous configuration.

pcall(function()
    TradeToggle:Set(false)
    EveryoneToggle:Set(false)
end)

autoTrade = false
autoEveryone = false

restoringConfig = false

-- Ensure Anti-AFK is running if enabled.
if antiAfkEnabled then
    SetAntiAFK(true)
end

-- Apply popup preference.
if disablePopups then
    HideDialog()
end

--// CONNECT INCOMING REQUESTS

StartIncomingListener()

--// SELECTED-PLAYER TRADING LOOP

task.spawn(function()
    while running do
        task.wait(0.2)

        if not autoTrade or processing then
            continue
        end

        processing = true
        local token = tradeGeneration

        local ok, err = pcall(function()
            if not Target() then
                StopTrade(
                    "Player unavailable",
                    true
                )
                return
            end

            if QuotaReached() then
                FinishTrade(
                    "Requested amount reached."
                )
                return
            end

            local trade = GetTrade()

            if trade and not CorrectTarget(trade) then
                StopTrade(
                    "Another trade is active",
                    true
                )
                return
            end

            local before = MatchingInventory()

            if not before then
                StopTrade(
                    "Inventory unavailable",
                    true
                )
                return
            end

            if Count(before) == 0 then
                if State.CompletedTrades > 0 then
                    FinishTrade(
                        "Matching inventory exhausted."
                    )
                else
                    StopTrade(
                        "No matching tradeable items",
                        true
                    )
                end
                return
            end

            -- PROCESS OPEN TRADE

            if trade then
                local key = TradeKey(trade)

                if State.LastTradeKey == key then
                    return
                end

                State.LastTradeKey = key
                State.RequestSent = false

                local success, offered =
                    ProcessTrade(token)

                if not autoTrade
                    or tradeGeneration ~= token then
                    return
                end

                if success then
                    local verified, removed =
                        VerifyTransfer(
                            before,
                            offered,
                            token
                        )

                    if verified then
                        State.Traded += removed
                        State.CompletedTrades += 1
                        State.Failures = 0

                        task.defer(function()
                            if running then
                                RefreshInventory()
                            end
                        end)

                        if QuotaReached() then
                            FinishTrade(
                                "Requested amount reached."
                            )
                            return
                        end

                        local after = MatchingInventory()

                        if after and Count(after) == 0 then
                            FinishTrade(
                                "All matching items traded."
                            )
                            return
                        end
                    else
                        State.Failures += 1
                    end
                else
                    State.Failures += 1
                    warn("[AutoTrade]", offered)
                end

                if State.Failures >= CONFIG.MaxFailures then
                    StopTrade(
                        "Stopped after repeated failures",
                        true
                    )
                    return
                end

                -- WAIT FOR TRADE TO CLOSE

                local deadline = os.clock() + 15

                while GetTrade()
                    and autoTrade
                    and tradeGeneration == token
                    and os.clock() < deadline do

                    task.wait(0.2)
                end

                if GetTrade() then
                    StopTrade(
                        "Previous trade did not close",
                        true
                    )
                    return
                end

                State.RequestSent = false
                task.wait(CONFIG.RepeatDelay)

                return
            end

            -- SEND NEXT REQUEST

            if not State.RequestSent then
                local sent, errorMessage =
                    SendTradeRequest()

                if not sent then
                    StopTrade(
                        "Request error: "
                        .. tostring(errorMessage),
                        true
                    )
                    return
                end

                State.RequestSent = true
                State.RequestTime = os.clock()

            elseif os.clock() - State.RequestTime
                >= CONFIG.RequestTimeout then

                State.RequestSent = false
                State.Failures += 1

                if State.Failures >= CONFIG.MaxFailures then
                    StopTrade(
                        "Trade requests timed out",
                        true
                    )
                    return
                end

                task.wait(CONFIG.RepeatDelay)
            end
        end)

        processing = false

        if not ok then
            StopTrade(
                "Auto Trade error: " .. tostring(err),
                true
            )
        end
    end
end)

--// EVERYONE MODE LOOP

task.spawn(function()
    local lastTradeKey = nil

    while running do
        task.wait(CONFIG.EveryonePollInterval)

        if not autoEveryone or autoTrade then
            lastTradeKey = nil
            continue
        end

        local trade = GetTrade()

        if not trade then
            lastTradeKey = nil
            continue
        end

        if not IsOurTrade(trade)
            or not OwnOfferEmpty(trade)
            or everyoneProcessing then

            continue
        end

        local key = TradeKey(trade)

        if key == lastTradeKey then
            continue
        end

        lastTradeKey = key
        everyoneProcessing = true

        local token = everyoneGeneration

        task.spawn(function()
            local ok, err = pcall(function()
                ProcessEveryoneTrade(token, key)
            end)

            if not ok then
                warn(
                    "[AutoAcceptEveryone]",
                    err
                )
            end

            everyoneProcessing = false
        end)
    end
end)

--// SHUTDOWN

ENV.__RayfieldAutoTradeStop = function()
    running = false

    autoTrade = false
    autoEveryone = false

    tradeGeneration += 1
    everyoneGeneration += 1

    SetDisablePopups(false)
    SetAntiAFK(false)

    for _, connection in ipairs(connections) do
        pcall(function()
            connection:Disconnect()
        end)
    end

    table.clear(connections)
    table.clear(incomingAttempts)

    pcall(function()
        if Rayfield then
            Rayfield:Destroy()
        end
    end)
end

Log("Auto Trade with Anti-AFK loaded")
