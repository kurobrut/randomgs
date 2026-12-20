print("[Cubix] Loaded")
if not game:IsLoaded() then
	game.Loaded:Wait()
end

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local VirtualUser = game:GetService("VirtualUser")

local router = require(ReplicatedStorage.ClientModules.Core.RouterClient.RouterClient)
local cd = require(ReplicatedStorage.ClientModules.Core.ClientData)
local furnituresdb = require(ReplicatedStorage.ClientDB.Housing.FurnitureDB)
local texturesdb = require(ReplicatedStorage.ClientDB.Housing.TexturesDB)
local housedb = require(ReplicatedStorage.ClientDB.Housing.HouseDB)

local Fsys = require(ReplicatedStorage:WaitForChild("Fsys")).load
local HouseDB = Fsys("HouseDB")
local ClientData = Fsys("ClientData")
local Router = Fsys("RouterClient")

local function restoreIdentity()
	local setId = setthreadidentity or set_thread_identity or setidentity
		or (syn and syn.set_thread_identity)
	if type(setId) == "function" then
		pcall(setId, 8)
	end
end

local function withIdentity(module)
	if type(module) ~= "table" then return module end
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
		__newindex = function(_, key, value) module[key] = value end,
	})
end

router = withIdentity(router)
cd = withIdentity(cd)
Router = withIdentity(Router)
ClientData = withIdentity(ClientData)
restoreIdentity()


local plr = Players.LocalPlayer
while not plr do
	task.wait()
	plr = Players.LocalPlayer
end

local TRADE_LICENSE_SLOT = 1

local function tableContainsTradeLicense(value, depth, seen)
	if type(value) ~= "table" then
		return false
	end

	depth = depth or 0
	if depth > 6 then
		return false
	end

	seen = seen or {}
	if seen[value] then
		return false
	end
	seen[value] = true

	local category = string.lower(tostring(value.category or value.item_category or ""))
	local kind = string.lower(tostring(value.kind or value.item_kind or value.id or ""))

	if category == "toys" and kind == "trade_license" then
		return true
	end

	if kind == "trade_license" then
		return true
	end

	for _, child in pairs(value) do
		if type(child) == "table" and tableContainsTradeLicense(child, depth + 1, seen) then
			return true
		end
	end

	return false
end

local function tradeLicenseAlreadyInHotbar()
	local candidateKeys = {
		"tool_slots",
		"tool_slot_properties",
		"hotbar",
		"hotbar_slots",
		"backpack_slots",
		"equipped_tools",
	}

	for _, key in ipairs(candidateKeys) do
		local ok, data = pcall(function()
			return ClientData.get(key)
		end)

		if ok and type(data) == "table" and tableContainsTradeLicense(data) then
			return true, key
		end
	end

	return false, nil
end

local function ensureTradeLicenseInHotbar()
	local alreadyThere, source = tradeLicenseAlreadyInHotbar()
	if alreadyThere then
		print("[Cubix] Trade License already in hotbar; skipping. Source:", source)
		return true, "already_present"
	end

	local remote = ReplicatedStorage
		:WaitForChild("API")
		:WaitForChild("ToolAPI/SetSlotProperties")

	local ok, result = pcall(function()
		return remote:InvokeServer(
			TRADE_LICENSE_SLOT,
			{
				category = "toys",
				kind = "trade_license",
			}
		)
	end)

	if not ok then
		warn("[Cubix] Failed to put Trade License in hotbar:", result)
		return false, tostring(result)
	end

	print("[Cubix] Trade License assigned to hotbar slot", TRADE_LICENSE_SLOT)
	return true, "assigned"
end

local function ensureTradeLicense()
	local setId = setthreadidentity or set_thread_identity or setidentity
		or (syn and syn.set_thread_identity)

	-- TradeLicenseHelper needs game-level identity to load
	local loadOk, License = pcall(function()
		if type(setId) == "function" then pcall(setId, 2) end
		return Fsys("TradeLicenseHelper")
	end)
	restoreIdentity()

	if not loadOk or type(License) ~= "table" then
		warn("[Cubix] Could not load TradeLicenseHelper:", tostring(License))
		return false, "helper_unavailable"
	end

	local hasOk, hasLicense = pcall(function()
		return License.player_has_trade_license(plr)
	end)
	if hasOk and hasLicense then
		print("[Cubix] Trade License already owned; skipping quiz.")
		return true, "already_owned"
	end

	local ok, err = pcall(function()
		Router.get("TradeAPI/BeginQuiz"):FireServer()

		for i = 1, 3 do
			local quiz
			local started = tick()
			repeat
				task.wait()
				quiz = ClientData.get("trade_license_quiz_manager")
			until (quiz and quiz.question_index == i) or tick() - started > 10

			if not (quiz and quiz.question_index == i) then
				error("Timed out waiting for question " .. i)
			end

			Router.get("TradeAPI/AnswerQuizQuestion"):FireServer(quiz.quiz[i].answer)
		end
	end)

	if not ok then
		warn("[Cubix] Trade License quiz failed:", tostring(err))
		return false, tostring(err)
	end

	print("[Cubix] Trade License quiz completed.")
	return true, "completed"
end

local function loadMain()
	local fetchOk, rayfieldSource = pcall(function()
		return game:HttpGet("https://sirius.menu/rayfield")
	end)
	if not fetchOk or type(rayfieldSource) ~= "string" or rayfieldSource == "" then
		error("Failed to download Rayfield: " .. tostring(rayfieldSource))
	end
	local rayfieldChunk, compileError = loadstring(rayfieldSource)
	if not rayfieldChunk then
		error("Failed to compile Rayfield: " .. tostring(compileError))
	end
	local runOk, Rayfield = pcall(rayfieldChunk)
	if not runOk or not Rayfield then
		error("Failed to initialize Rayfield: " .. tostring(Rayfield))
	end

	local Window = Rayfield:CreateWindow({
		Name = "Cubix . House Cloner ",
		LoadingTitle = "Cubix",
		LoadingSubtitle = "House Cloner",
		ShowText = "Cubix",
		Theme = "Amethyst",
		DisableRayfieldPrompts = true,
		DisableBuildWarnings = true,
		ConfigurationSaving = {
			Enabled = type(writefile) == "function" and type(readfile) == "function" and type(isfolder) == "function",
			FolderName = "Cubix",
			FileName = "HouseCloner",
		},
		Discord = {
			Enabled = false,
			Invite = "VVsxaBNakm",
			RememberJoins = false,
		},
	})

	-- [Cubix fix] Some mobile executors drop the thread identity after game code
	-- runs, which makes Rayfield fail with "lacking capability Plugin".
	-- Re-assert identity before every UI creation call, and fall back to a
	-- label without an icon if the icon lookup is what fails.
	restoreIdentity()

	local rawCreateTab = Window.CreateTab
	Window.CreateTab = function(self, ...)
		restoreIdentity()
		local tab = rawCreateTab(self, ...)
		local rawCreateLabel = tab.CreateLabel
		tab.CreateLabel = function(tabSelf, text, icon, ...)
			restoreIdentity()
			local ok, label = pcall(rawCreateLabel, tabSelf, text, icon, ...)
			if ok then return label end
			warn("[Cubix] CreateLabel failed (" .. tostring(label) .. "); retrying without icon")
			restoreIdentity()
			local ok2, label2 = pcall(rawCreateLabel, tabSelf, text)
			if ok2 then return label2 end
			error(label2, 0)
		end
		local rawCreateDropdown = tab.CreateDropdown
		tab.CreateDropdown = function(tabSelf, ...)
			restoreIdentity()
			local dropdownSettings = (...)
			local isMulti = type(dropdownSettings) == "table" and dropdownSettings.MultipleOptions == true
			local dropdown = rawCreateDropdown(tabSelf, ...)
			if type(dropdown) == "table" then
				for _, method in ipairs({ "Refresh", "Set" }) do
					local rawMethod = dropdown[method]
					if type(rawMethod) == "function" then
						dropdown[method] = function(self, ...)
							restoreIdentity()
							if method == "Set" and not isMulti then
								-- Rayfield calls Set({}) on load when nothing was saved; that would crash the label
								local value = (...)
								local first = type(value) == "table" and value[1] or value
								if first == nil or first == "" then return true end
							end
							local ok, err = pcall(rawMethod, self, ...)
							if not ok then
								warn("[Cubix] Dropdown:" .. method .. " failed: " .. tostring(err))
							end
							return ok
						end
					end
				end
			end
			return dropdown
		end
		return tab
	end


	local savedhouse = nil
	local stopFlag = false

	local pastehousefast
	local pastehouseslow
	local IgnoreTypeCheck
	local Pastetextures

	local afkEnabled = false
	plr.Idled:Connect(function()
		local afkOk = pcall(function()
			VirtualUser:CaptureController()
			VirtualUser:ClickButton2(Vector2.new(0, 0))
		end)
		if not afkEnabled then
			afkEnabled = true
			Rayfield:Notify({
				Title = "AFK",
				Content = afkOk and "Anti-AFK is now active" or "Anti-AFK is unavailable in this executor",
				Duration = 3
			})
		end
	end)

	local Manager = Window:CreateTab("Manager", "trending-up")
	local Tab = Window:CreateTab("Main", "home")
	local BuyerTab = Window:CreateTab("House Buyer", "shopping-bag")
	local TradeTab = Window:CreateTab("Trading", "repeat")

	-- Shared UI helpers are forward-declared; their private locals live inside do/end
	-- so loadMain stays under Lua's 200-local limit.
	local setscaninfo, updatestatus, updateprog, updateitem
	do
		Manager:CreateSection("Scan Information")
		local furniture_label = Manager:CreateLabel("House Furniture: 0 ($0)", "armchair")
		local textures_label = Manager:CreateLabel("House Textures: 0 ($0)", "grid-2x2")
		local ambiance_label = Manager:CreateLabel("House Ambiance: No", "sun")
		local type_label = Manager:CreateLabel("House Type: -", "home")

		local scanInfoGui
		local scanInfoFrame
		local scanInfoLabels = {}
		local scanInfoVisible = false
		local scanInfoValues = { 0, 0, 0, 0, "No", "-" }

		local function getScanInfoParent()
			return plr:WaitForChild("PlayerGui")
		end

		local function createScanInfoGui()
			if scanInfoGui then return end

			scanInfoGui = Instance.new("ScreenGui")
			scanInfoGui.Name = "CubixScanInformation"
			scanInfoGui.ResetOnSpawn = false
			scanInfoGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
			scanInfoGui.Enabled = scanInfoVisible
			scanInfoGui.Parent = getScanInfoParent()

			scanInfoFrame = Instance.new("Frame")
			scanInfoFrame.Name = "ScanInformation"
			scanInfoFrame.Position = UDim2.new(0, 20, 0, 100)
			scanInfoFrame.Size = UDim2.new(0, 260, 0, 150)
			scanInfoFrame.BackgroundColor3 = Color3.fromRGB(28, 28, 38)
			scanInfoFrame.BackgroundTransparency = 0.1
			scanInfoFrame.BorderSizePixel = 0
			scanInfoFrame.Parent = scanInfoGui

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 8)
			corner.Parent = scanInfoFrame

			local title = Instance.new("TextLabel")
			title.Name = "Title"
			title.Size = UDim2.new(1, -20, 0, 28)
			title.Position = UDim2.new(0, 10, 0, 8)
			title.BackgroundTransparency = 1
			title.Font = Enum.Font.GothamBold
			title.Text = "House Scan Information"
			title.TextColor3 = Color3.fromRGB(255, 255, 255)
			title.TextSize = 16
			title.TextXAlignment = Enum.TextXAlignment.Left
			title.Parent = scanInfoFrame

			local entries = {
				{ name = "Furniture",  y = 40 },
				{ name = "Textures",   y = 62 },
				{ name = "Ambiance",   y = 84 },
				{ name = "House Type", y = 106 },
			}
			for _, entry in ipairs(entries) do
				local label = Instance.new("TextLabel")
				label.Name = entry.name:gsub("%s", "")
				label.Size = UDim2.new(1, -20, 0, 20)
				label.Position = UDim2.new(0, 10, 0, entry.y)
				label.BackgroundTransparency = 1
				label.Font = Enum.Font.Gotham
				label.TextColor3 = Color3.fromRGB(225, 225, 235)
				label.TextSize = 13
				label.TextXAlignment = Enum.TextXAlignment.Left
				label.Parent = scanInfoFrame
				scanInfoLabels[entry.name] = label
			end
		end

		local function updateScanInfoGui(f_count, f_cost, t_count, t_cost, amb, typ)
			if not scanInfoGui then return end
			scanInfoLabels.Furniture.Text = "Furniture: " .. f_count .. " ($" .. f_cost .. ")"
			scanInfoLabels.Textures.Text = "Textures: " .. t_count .. " ($" .. t_cost .. ")"
			scanInfoLabels.Ambiance.Text = "Ambiance: " .. amb
			scanInfoLabels["House Type"].Text = "House Type: " .. typ
		end

		Manager:CreateSection("Process Status")
		local status_label = Manager:CreateLabel("Building Status: Idle", "activity")
		local prog_label = Manager:CreateLabel("Building Prog: -", "trending-up")
		local item_label = Manager:CreateLabel("Items: -", "box")

		function setscaninfo(f_count, f_cost, t_count, t_cost, amb, typ)
			scanInfoValues = { f_count, f_cost, t_count, t_cost, amb, typ }
			updateScanInfoGui(f_count, f_cost, t_count, t_cost, amb, typ)
			pcall(function()
				furniture_label:Set("House Furniture: " .. f_count .. " ($" .. f_cost .. ")")
				textures_label:Set("House Textures: " .. t_count .. " ($" .. t_cost .. ")")
				ambiance_label:Set("House Ambiance: " .. amb)
				type_label:Set("House Type: " .. typ)
			end)
		end

		Manager:CreateToggle({
			Name = "Show Scan Information Overlay",
			CurrentValue = false,
			Flag = "ShowScanInformationOverlay",
			Callback = function(value)
				scanInfoVisible = value
				createScanInfoGui()
				scanInfoGui.Enabled = value
				if value then
					updateScanInfoGui(table.unpack(scanInfoValues))
				end
			end,
		})

		function updatestatus(s)
			pcall(function()
				status_label:Set("Building Status: " .. s)
			end)
		end

		function updateprog(p)
			pcall(function()
				prog_label:Set("Building Prog: " .. p)
			end)
		end

		function updateitem(i)
			pcall(function()
				item_label:Set("Items: " .. i)
			end)
		end

		updatestatus("Idle")
		updateprog("-")
		updateitem("-")
	end

	local ownedHouseList = {}
	local ownedHouseMap = {}
	local ownedHouseLabelById = {}
	local ownedHouseTypeMap = {}
	local ownedDropdown
	local tradeDropdown
	local syncTradeDropdown
	local autoPasteDropdown
	local autoPasteSelections = {}
	local pendingAutoPasteTargetIds = {}
	local restorePendingAutoPasteTargets
	local autoPasteApplyingSavedTargets = false

	local function resolveHouseType(typeValue)
		if not typeValue or typeValue == "-" or typeValue == "Unknown" or typeValue == "" then
			return nil
		end

		local low = string.lower(tostring(typeValue))
		for kind, data in pairs(housedb) do
			if string.lower(tostring(kind)) == low then
				return string.lower(tostring(kind))
			end
			if data.name and string.lower(data.name) == low then
				return string.lower(tostring(kind))
			end
			if data.building_type and string.lower(tostring(data.building_type)) == low then
				return string.lower(tostring(kind))
			end
			if data.type and string.lower(tostring(data.type)) == low then
				return string.lower(tostring(kind))
			end
		end

		return low
	end

	local function resolveExactHouseType(typeValue)
		if not typeValue or typeValue == "-" or typeValue == "Unknown" then return nil end
		for kind, data in pairs(housedb) do
			if kind == typeValue then return kind end
			if data.name and string.lower(data.name) == string.lower(tostring(typeValue)) then return kind end
			if data.building_type and data.building_type == typeValue then return kind end
			if data.type and data.type == typeValue then return kind end
		end
		return typeValue
	end

	local function getExactHouseDisplayName(kind)
		for k, data in pairs(housedb) do
			if k == kind then return data.name or kind end
		end
		return kind
	end

	local function isExactSameHouseType(a, b)
		if a == b then return true end
		local function getName(val)
			for kind, data in pairs(housedb) do
				if kind == val then return data.name end
				if data.name and string.lower(data.name) == string.lower(tostring(val)) then return data.name end
			end
			return tostring(val)
		end
		return string.lower(getName(a)) == string.lower(getName(b))
	end

	local function getSavedHouseExactType(houseData)
		local savedType = "-"
		local savedKind = nil
		local savedName = nil
		pcall(function()
			savedType = houseData.building_type or "-"
			savedKind = houseData.kind
			savedName = houseData.name
		end)

		local resolvedSaved = resolveExactHouseType(savedType)
		if not resolvedSaved and savedKind then resolvedSaved = resolveExactHouseType(savedKind) end
		if not resolvedSaved and savedName then resolvedSaved = resolveExactHouseType(savedName) end
		return resolvedSaved
	end

	local function getInteriorExactType(houseInterior)
		local currentType = "-"
		pcall(function()
			currentType = houseInterior.building_type or "-"
		end)
		return resolveExactHouseType(currentType)
	end

	local function refreshOwnedHouses()
		table.clear(ownedHouseList)
		table.clear(ownedHouseMap)
		table.clear(ownedHouseLabelById)
		table.clear(ownedHouseTypeMap)

		local manager = {}
		pcall(function()
			manager = ClientData.get("house_manager") or {}
		end)
		local nameCounts = {}
		for _, house in pairs(manager) do
			local baseName = tostring(house.name or "House")
			nameCounts[baseName] = (nameCounts[baseName] or 0) + 1
		end

		for _, house in pairs(manager) do
			local baseName = tostring(house.name or "House")
			local label = baseName
			if (nameCounts[baseName] or 0) > 1 then
				label = baseName .. " [" .. tostring(house.house_id) .. "]"
			end
			table.insert(ownedHouseList, label)
			ownedHouseMap[label] = house.house_id
			ownedHouseLabelById[house.house_id] = label
			local houseType = house.building_type or house.kind or house.type or "unknown"
			ownedHouseTypeMap[house.house_id] = resolveExactHouseType(houseType) or resolveHouseType(houseType) or
				tostring(houseType)
		end

		table.sort(ownedHouseList)

		if ownedDropdown then
			pcall(function() ownedDropdown:Refresh(ownedHouseList, true) end)
		end
		if tradeDropdown then
			pcall(function() tradeDropdown:Refresh(ownedHouseList, true) end)
			if syncTradeDropdown then syncTradeDropdown() end
		end
		if autoPasteDropdown then
			autoPasteApplyingSavedTargets = true
			pcall(function()
				autoPasteDropdown:Refresh(ownedHouseList, true)
				local selectedLabels = {}
				for houseId in pairs(autoPasteSelections) do
					local label = ownedHouseLabelById[houseId]
					if label then table.insert(selectedLabels, label) end
				end
				table.sort(selectedLabels)
				autoPasteDropdown:Set(selectedLabels)
			end)
			autoPasteApplyingSavedTargets = false
		end

		if restorePendingAutoPasteTargets then
			restorePendingAutoPasteTargets(true)
		end
	end

	local AutoPasteTab = Window:CreateTab("Auto Paste", "copy")

	local autoPasteRunning = false
	local autoListAfterPaste = false
	local queueKaliremHouses
	local processAutoList
	local autoBuyQueuedHouses
	local autoBuyQueuedEnabled = false
	local autoBuyQueuedRunning = false
	local autoBuyQueuedToggle
	local pendingAutoPasteRenameIds = {}
	local finalizeAutoPasteHouseRename
	local autoTradeEnabled = false
	local selectedPlayer = nil
	local autoAcceptToggle
	local PlayerDropdown
	local getPlayers
	local skipCompletedHouses = true
	local autoPasteMode = "fast"
	local autoPasteSource = "loaded"

	local kaliremAP = {
		enabled = false,
		toggle = nil,
		changing = false,
		autoSelected = {},
	}

	local fileQueue = {}
	local fqAllFiles = {}
	local fqSearchQuery = ""
	local fqFileDropdown
	local fqQueueListLabel
	local queueViewerGui
	local queueViewerList
	local queueViewerCount
	local queueViewerSearch = ""
	local refreshQueueViewer
	local autoPasteFileInfo
	local autoPasteQueueCostLabel
	local autoPasteStatus
	local autoPasteProgress
	local autoPastePastebinValue = ""
	local autoPasteQueueCopies = 1
	local autoPasteSourceDropdown
	local autoPasteConfigReady = false
	local autoPasteSaveState = { pending = false, dirty = false, lastError = nil }
	local saveAutoPasteConfig

	local houseFSPath = "HouseFS"
	local houseSettingsPath = houseFSPath .. "/settings"
	local houseFilesPath = houseFSPath .. "/Houses"

	-- Internal state files (not settings). Settings are saved by Rayfield's config system.
	local pasteHistoryPath = houseSettingsPath .. "/paste_history.json"
	local freshPurchasesPath = houseSettingsPath .. "/fresh_purchases.json"
	local freshPurchases = {}
	local pasteCheckpointPath = houseSettingsPath .. "/paste_checkpoint.json"
	local pasteHistory = {}
	local pasteCheckpoint = nil
	local function safeWriteJSON(path, value)
		local ok, err = pcall(function() writefile(path, HttpService:JSONEncode(value)) end)
		return ok, err
	end
	local function safeReadJSON(path)
		local ok, result = pcall(function()
			if not isfile(path) then return nil end
			return HttpService:JSONDecode(readfile(path))
		end)
		if ok and type(result) == "table" then return result end
		return nil
	end
	local function persistCheckpoint(value)
		pasteCheckpoint = value
		return safeWriteJSON(pasteCheckpointPath, value or { state = "idle" })
	end
	local function saveHistory()
		return safeWriteJSON(pasteHistoryPath, pasteHistory)
	end
	local function markFreshPurchase(houseId)
		if houseId == nil then return end
		local key = tostring(houseId)
		freshPurchases[key] = os.time()
		local saved, err = safeWriteJSON(freshPurchasesPath, freshPurchases)
		if not saved then warn("[Cubix] Could not save newly purchased house:", err) end
		print("[Cubix] New purchase eligible for paste:", key)
	end
	local function wasPreviouslyCompleted(houseId)
		local key = tostring(houseId)
		return pasteHistory[key] ~= nil and freshPurchases[key] == nil
	end
	local function recordPasteSuccess(houseId, houseName, sourceName, fileName)
		pasteHistory[tostring(houseId)] = {
			house_id = tostring(houseId),
			name = tostring(houseName),
			source = tostring(sourceName or "Loaded House"),
			file = tostring(fileName or sourceName or "Loaded House"),
			timestamp = os.time()
		}
		saveHistory()
		-- The new purchase is now legitimately completed.
		freshPurchases[tostring(houseId)] = nil
		safeWriteJSON(freshPurchasesPath, freshPurchases)
		persistCheckpoint(nil)
	end
	local function countFurniture(houseData)
		local n = 0
		for _ in pairs((houseData and houseData.furniture) or {}) do n += 1 end
		return n
	end

	pcall(function()
		if not isfolder(houseFSPath) then
			makefolder(houseFSPath)
		end

		if not isfolder(houseSettingsPath) then
			makefolder(houseSettingsPath)
		end

		if not isfolder(houseFilesPath) then
			makefolder(houseFilesPath)
		end
	end)

	local function deserializeFileValue(value, context)
		if type(value) ~= "table" then return value end

		if context == "colors" then
			local colors = {}
			for key, color in pairs(value) do
				local index = tonumber(key)
				if not index or index < 1 or index % 1 ~= 0 or index == math.huge then
					error("Invalid furniture color index: " .. tostring(key))
				end
				colors[index] = deserializeFileValue(color, "color")
			end
			return colors
		end

		if value.__type == "CFrame" then
			local components = value.components or value.c or {}
			return CFrame.new(table.unpack(components))
		elseif value.__type == "Vector3" then
			return Vector3.new(value.x or value.X or 0, value.y or value.Y or 0, value.z or value.Z or 0)
		elseif value.__type == "Color3" then
			return Color3.new(value.r or value.R or 0, value.g or value.G or 0, value.b or value.B or 0)
		end

		if context ~= "preserve" and #value > 0 then
			if #value == 12 and type(value[1]) == "number" then
				return CFrame.new(table.unpack(value))
			end
			if #value == 3 and type(value[1]) == "number" and (context == "color" or context == "ambiance") then
				return Color3.new(value[1], value[2], value[3])
			end
		end

		if value.r and value.g and value.b and type(value.r) == "number" then
			return Color3.new(value.r, value.g, value.b)
		end
		if value.R and value.G and value.B and type(value.R) == "number" then
			return Color3.new(value.R, value.G, value.B)
		end

		for k, v in pairs(value) do
			local key = string.lower(tostring(k))
			local nextContext = context
			if context == "colors" then
				nextContext = "color"
			elseif context == "ambiance" then
				nextContext = "ambiance"
			elseif key == "colors" then
				nextContext = "colors"
			elseif key == "ambiance" then
				nextContext = "ambiance"
			elseif key == "outfit" then
				nextContext = "preserve"
			end
			value[k] = deserializeFileValue(v, nextContext)
		end
		return value
	end

	local function convertFileToInternalFormat(decoded)
		if decoded.f and type(decoded.f) == "table" and #decoded.f > 0 and decoded.t and decoded.b then
			local furniture = {}
			for i, f in ipairs(decoded.f) do
				local colors = {}
				for ck, cv in pairs(f.cl or {}) do colors[tonumber(ck)] = cv end
				furniture[tostring(i)] = {
					id = f.i,
					cframe = f.c,
					colors = colors,
					scale = f.s,
					outfit = f.outfit or f.o,
					outfit_name = f.outfit_name or f.on,
				}
			end
			decoded.furniture = furniture
			decoded.f = nil

			local textures = {}
			for _, t in pairs(decoded.t or {}) do
				local room = t.r
				if not textures[room] then textures[room] = {} end
				if t.k == "walls" then
					textures[room].walls = t.i
				elseif t.k == "floors" then
					textures[room].floors = t.i
				end
			end
			decoded.textures = textures
			decoded.building_type = decoded.b
			decoded.ambiance = decoded.a
		elseif decoded.Furniture then
			decoded.furnitures = decoded.Furniture
			decoded.Furniture = nil
		end

		if decoded.Floors or decoded.Walls then
			decoded.textures = {}
			if decoded.Floors then
				for _, f in ipairs(decoded.Floors) do
					table.insert(decoded.textures, { type = f.typeOfTexture, id = f.id, room = f.room })
				end
			end
			if decoded.Walls then
				for _, w in ipairs(decoded.Walls) do
					table.insert(decoded.textures, { type = w.typeOfTexture, id = w.id, room = w.room })
				end
			end
		end

		if decoded.BuildType then
			decoded.building_type = decoded.BuildType
			decoded.BuildType = nil
		end

		if decoded.furnitures and #decoded.furnitures > 0 then
			local function convertColors(obj)
				if type(obj) ~= "table" then return obj end
				if obj.__isColor then return { __type = "Color3", r = obj.r, g = obj.g, b = obj.b } end
				for k, v in pairs(obj) do obj[k] = convertColors(v) end
				return obj
			end

			local furniture = {}
			for i, f in ipairs(decoded.furnitures) do
				local colors = {}
				for ck, cv in pairs(f.colors or {}) do colors[ck] = cv end
				furniture[tostring(i)] = {
					id = f.id,
					cframe = f.cframe,
					colors = colors,
					scale = f.scale,
					outfit = f.outfit,
					outfit_name = f.outfit_name,
				}
			end
			decoded.furniture = furniture
			decoded.furnitures = nil

			local textures = {}
			for _, t in ipairs(decoded.textures or {}) do
				if not textures[t.room] then textures[t.room] = {} end
				if t.type == "walls" then
					textures[t.room].walls = t.id
				elseif t.type == "floors" then
					textures[t.room].floors = t.id
				end
			end
			decoded.textures = textures
			if decoded.ambiance then decoded.ambiance = convertColors(decoded.ambiance) end
		elseif type(decoded.furniture) == "table" then
			for _, item in pairs(decoded.furniture) do
				local new_colors = {}
				for i, col in pairs(item.colors or {}) do new_colors[i] = col end
				item.colors = new_colors
				if type(item.cframe) == "table" and item.cframe.components then
					item.cframe = item.cframe.components
				end
			end
		end

		decoded.building_type = decoded.building_type or decoded.buildingType or "Unknown"
		decoded.buildingType = nil
		return decoded
	end

	local function loadHouseDataFromFile(filename)
		filename = tostring(filename or ""):match("([^/\\]+)$") or tostring(filename or "")
		local filePath = houseFilesPath .. "/" .. filename
		local success, content = pcall(readfile, filePath)
		if not success or not content then
			return nil, "Failed to read file"
		end

		local decoded
		local ok = pcall(function()
			decoded = HttpService:JSONDecode(content)
		end)

		if not ok then
			local env = {
				Vector3 = { new = function(x, y, z) return { __type = "Vector3", X = x, Y = y, Z = z } end },
				Color3 = { new = function(r, g, b) return { __type = "Color3", R = r, G = g, B = b } end },
				CFrame = { new = function(...) return { __type = "CFrame", components = { ... } } end },
			}
			local func, loaderr = loadstring(content)
			if not func then return nil, "Loadstring error: " .. tostring(loaderr) end
			if type(setfenv) ~= "function" then
				return nil, "This executor cannot safely load Lua-format house files (setfenv unavailable)"
			end
			local envOk, envErr = pcall(setfenv, func, env)
			if not envOk then return nil, "Sandbox error: " .. tostring(envErr) end
			local runok, data = pcall(func)
			if not runok then return nil, "Run error: " .. tostring(data) end
			decoded = data
		end

		if type(decoded) ~= "table" then
			return nil, "Invalid data in file"
		end

		return deserializeFileValue(convertFileToInternalFormat(decoded)), nil
	end

	local function loadHouseDataFromPastebin(pasteValue)
		local input = tostring(pasteValue or ""):gsub("^%s+", ""):gsub("%s+$", "")
		if input == "" then
			return nil, "Please enter a Pastebin link or ID"
		end

		local pasteId = input:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]*pastebin%.com/raw/([^/?#]+)")
			or input:match("^[Hh][Tt][Tt][Pp][Ss]?://[^/]*pastebin%.com/([^/?#]+)")
			or input:match("^[Ww][Ww][Ww]%.pastebin%.com/raw/([^/?#]+)")
			or input:match("^[Ww][Ww][Ww]%.pastebin%.com/([^/?#]+)")
			or input:match("^[Pp]astebin%.com/raw/([^/?#]+)")
			or input:match("^[Pp]astebin%.com/([^/?#]+)")
			or input:match("^([^/?#%s]+)$")

		if not pasteId or not pasteId:match("^[%w_-]+$") then
			return nil, "Enter a Pastebin ID or Pastebin link"
		end

		local response
		local success = pcall(function()
			response = HttpService:RequestAsync({
				Url = "https://pastebin.com/raw/" .. pasteId,
				Method = "GET",
			})
		end)

		if not success or not response or response.Success == false or not response.Body or response.Body == "" then
			return nil, "Failed to fetch Pastebin data"
		end

		local decoded
		local ok = pcall(function()
			decoded = HttpService:JSONDecode(response.Body)
		end)

		if not ok or type(decoded) ~= "table" then
			return nil, "Invalid Pastebin JSON"
		end

		return deserializeFileValue(convertFileToInternalFormat(decoded)), pasteId
	end

	local function getFileHouseType(houseData)
		return getSavedHouseExactType(houseData) or "Unknown"
	end

	local function findMatchingHouse(fileType, candidateIds, usedIds)
		local fallbackId = nil
		for _, houseId in ipairs(candidateIds) do
			if not usedIds[houseId] then
				local ownedType = ownedHouseTypeMap[houseId]
				if ownedType and isExactSameHouseType(fileType, ownedType) then
					return houseId
				end
				if not fallbackId and (not ownedType or ownedType == "unknown" or ownedType == "Unknown") then
					fallbackId = houseId
				end
			end
		end
		return fallbackId
	end

	local queueHouseCostCache = setmetatable({}, { __mode = "k" })

	local function getQueueHouseCost(houseData)
		if type(houseData) ~= "table" then
			return 0
		end

		local cached = queueHouseCostCache[houseData]
		if cached ~= nil then
			return cached
		end

		local furnitureCost = 0
		for _, item in pairs(houseData.furniture or {}) do
			if furnituresdb[item.id] then
				furnitureCost += furnituresdb[item.id].cost or 0
			end
		end

		local textureCost = 0
		for _, texture in pairs(houseData.textures or {}) do
			if texturesdb.walls[texture.walls] then
				textureCost += texturesdb.walls[texture.walls].cost or 0
			end
			if texturesdb.floors[texture.floors] then
				textureCost += texturesdb.floors[texture.floors].cost or 0
			end
		end

		local total = furnitureCost + textureCost
		queueHouseCostCache[houseData] = total
		return total
	end

	local function getQueueTotalCost()
		local total = 0
		for _, entry in ipairs(fileQueue) do
			total += getQueueHouseCost(entry.houseData)
		end
		return total
	end

	local function setAPFileInfo()
		if autoPasteFileInfo then
			pcall(function()
				autoPasteFileInfo:Set("File Queue: " .. #fileQueue .. " file(s)")
			end)
		end
		if autoPasteQueueCostLabel then
			pcall(function()
				autoPasteQueueCostLabel:Set("Queued Total Cost: $" .. getQueueTotalCost())
			end)
		end
	end

	local updatingPasteSourceUI = false
	local function setAutoPasteSource(source, fromDropdown)
		source = source == "filequeue" and "filequeue" or "loaded"
		local changed = autoPasteSource ~= source
		autoPasteSource = source
		if fromDropdown or updatingPasteSourceUI or not autoPasteSourceDropdown then
			return changed
		end
		local desired = source == "filequeue" and "File Queue" or "Loaded House"
		local current = autoPasteSourceDropdown.CurrentOption
		if type(current) == "table" then current = current[1] end
		if current ~= desired then
			updatingPasteSourceUI = true
			local ok, err = pcall(function()
				autoPasteSourceDropdown:Set(desired)
			end)
			updatingPasteSourceUI = false
			if not ok then warn("[Cubix] Paste Source UI sync failed:", err) end
		end
		return changed
	end

	local function rebuildQueueLabel()
		if fqQueueListLabel then
			local count = #fileQueue
			local nextEntry = fileQueue[1]
			local preview = nextEntry and tostring(nextEntry.filename or "Unknown") or "(empty)"
			if #preview > 35 then preview = preview:sub(1, 32) .. "..." end
			pcall(function()
				fqQueueListLabel:Set(string.format("Queue: %d file(s) | Next: %s", count, preview))
			end)
		end
		if refreshQueueViewer then refreshQueueViewer() end
	end

	local function createQueueViewer()
		if queueViewerGui and queueViewerGui.Parent then return end
		local parent = plr:WaitForChild("PlayerGui")
		local old = parent:FindFirstChild("CubixQueueViewer")
		if old then old:Destroy() end
		local gui = Instance.new("ScreenGui")
		gui.Name = "CubixQueueViewer"
		gui.ResetOnSpawn = false
		gui.IgnoreGuiInset = true
		gui.DisplayOrder = 30
		gui.Enabled = false
		gui.Parent = parent
		queueViewerGui = gui

		local overlay = Instance.new("Frame")
		overlay.Name = "Window"
		overlay.AnchorPoint = Vector2.new(0.5, 0.5)
		overlay.Position = UDim2.fromScale(0.5, 0.5)
		overlay.Size = UDim2.new(0.94, 0, 0.84, 0)
		overlay.BackgroundColor3 = Color3.fromRGB(25, 23, 36)
		overlay.BorderSizePixel = 0
		overlay.Parent = gui
		local maxSize = Instance.new("UISizeConstraint")
		maxSize.MaxSize = Vector2.new(440, 470)
		maxSize.MinSize = Vector2.new(240, 210)
		maxSize.Parent = overlay
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = overlay

		local title = Instance.new("TextLabel")
		title.Size = UDim2.new(1, -74, 0, 38)
		title.Position = UDim2.fromOffset(16, 7)
		title.BackgroundTransparency = 1
		title.Text = "Cubix  •  File Queue"
		title.Font = Enum.Font.GothamBold
		title.TextColor3 = Color3.fromRGB(247, 241, 255)
		title.TextSize = 18
		title.TextXAlignment = Enum.TextXAlignment.Left
		title.Parent = overlay

		local close = Instance.new("TextButton")
		close.Size = UDim2.fromOffset(32, 32)
		close.Position = UDim2.new(1, -43, 0, 10)
		close.Text = "×"
		close.Font = Enum.Font.GothamBold
		close.TextSize = 24
		close.TextColor3 = Color3.new(1, 1, 1)
		close.BackgroundColor3 = Color3.fromRGB(69, 53, 85)
		close.Parent = overlay
		Instance.new("UICorner", close).CornerRadius = UDim.new(0, 8)
		close.MouseButton1Click:Connect(function() gui.Enabled = false end)

		local search = Instance.new("TextBox")
		search.Name = "Search"
		search.Size = UDim2.new(1, -32, 0, 36)
		search.Position = UDim2.fromOffset(16, 54)
		search.BackgroundColor3 = Color3.fromRGB(43, 39, 58)
		search.TextColor3 = Color3.new(1, 1, 1)
		search.PlaceholderColor3 = Color3.fromRGB(160, 153, 177)
		search.PlaceholderText = "Search queued files..."
		search.Text = queueViewerSearch
		search.TextSize = 14
		search.Font = Enum.Font.Gotham
		search.ClearTextOnFocus = false
		search.Parent = overlay
		Instance.new("UICorner", search).CornerRadius = UDim.new(0, 8)

		local count = Instance.new("TextLabel")
		count.Position = UDim2.fromOffset(16, 96)
		count.Size = UDim2.new(1, -32, 0, 25)
		count.BackgroundTransparency = 1
		count.TextColor3 = Color3.fromRGB(185, 178, 204)
		count.TextXAlignment = Enum.TextXAlignment.Left
		count.Font = Enum.Font.Gotham
		count.TextSize = 12
		count.Parent = overlay
		queueViewerCount = count

		local scroller = Instance.new("ScrollingFrame")
		scroller.Name = "Items"
		scroller.Position = UDim2.fromOffset(16, 126)
		scroller.Size = UDim2.new(1, -32, 1, -142)
		scroller.BackgroundTransparency = 1
		scroller.BorderSizePixel = 0
		scroller.ScrollBarThickness = 5
		scroller.ScrollBarImageColor3 = Color3.fromRGB(158, 119, 207)
		scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
		scroller.CanvasSize = UDim2.fromOffset(0, 0)
		scroller.Parent = overlay
		queueViewerList = scroller
		local layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 6)
		layout.Parent = scroller
		search:GetPropertyChangedSignal("Text"):Connect(function()
			queueViewerSearch = search.Text
			if refreshQueueViewer then refreshQueueViewer() end
		end)
	end

	refreshQueueViewer = function()
		if not queueViewerGui or not queueViewerGui.Parent or not queueViewerGui.Enabled then return end
		if not queueViewerList then return end
		for _, child in ipairs(queueViewerList:GetChildren()) do
			if child:IsA("Frame") then child:Destroy() end
		end
		local filter = string.lower(queueViewerSearch)
		local shown = 0
		for index, entry in ipairs(fileQueue) do
			local filename = tostring(entry.filename or "Unknown")
			if filter == "" or string.find(string.lower(filename), filter, 1, true) then
				shown += 1
				local row = Instance.new("Frame")
				row.LayoutOrder = index
				row.Size = UDim2.new(1, -7, 0, 52)
				row.BackgroundColor3 = Color3.fromRGB(42, 37, 57)
				row.BorderSizePixel = 0
				row.Parent = queueViewerList
				Instance.new("UICorner", row).CornerRadius = UDim.new(0, 7)
				local nameLabel = Instance.new("TextLabel")
				nameLabel.Position = UDim2.fromOffset(10, 4)
				nameLabel.Size = UDim2.new(1, -103, 0, 23)
				nameLabel.BackgroundTransparency = 1
				nameLabel.TextXAlignment = Enum.TextXAlignment.Left
				nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
				nameLabel.Text = string.format("%d. %s", index, filename)
				nameLabel.TextColor3 = Color3.fromRGB(250, 247, 255)
				nameLabel.Font = Enum.Font.GothamBold
				nameLabel.TextSize = 13
				nameLabel.Parent = row
				local info = Instance.new("TextLabel")
				info.Position = UDim2.fromOffset(10, 27)
				info.Size = UDim2.new(1, -103, 0, 18)
				info.BackgroundTransparency = 1
				info.TextXAlignment = Enum.TextXAlignment.Left
				info.TextTruncate = Enum.TextTruncate.AtEnd
				info.Text = tostring(getFileHouseType(entry.houseData)) ..
					"  •  $" .. tostring(getQueueHouseCost(entry.houseData))
				info.TextColor3 = Color3.fromRGB(189, 177, 213)
				info.Font = Enum.Font.Gotham
				info.TextSize = 11
				info.Parent = row

				-- Remove this exact queue entry (not every copy of the same file).
				local removeButton = Instance.new("TextButton")
				removeButton.Name = "RemoveEntry"
				removeButton.AnchorPoint = Vector2.new(1, 0.5)
				removeButton.Position = UDim2.new(1, -9, 0.5, 0)
				removeButton.Size = UDim2.fromOffset(75, 32)
				removeButton.BackgroundColor3 = Color3.fromRGB(144, 53, 73)
				removeButton.BorderSizePixel = 0
				removeButton.Text = "Remove"
				removeButton.TextColor3 = Color3.fromRGB(255, 255, 255)
				removeButton.Font = Enum.Font.GothamBold
				removeButton.TextSize = 12
				removeButton.Parent = row
				Instance.new("UICorner", removeButton).CornerRadius = UDim.new(0, 6)
				removeButton.MouseButton1Click:Connect(function()
					-- Avoid changing indices while an active paste/buy task uses the queue.
					if autoPasteRunning or autoBuyQueuedRunning then
						pcall(function()
							Rayfield:Notify({
								Title = "File Queue",
								Content =
								"Stop Auto Paste / Auto Buy before removing queue entries.",
								Duration = 4
							})
						end)
						return
					end
					local removeIndex = table.find(fileQueue, entry)
					if not removeIndex then return end
					local removed = table.remove(fileQueue, removeIndex)
					rebuildQueueLabel()
					setAPFileInfo()
					local ok, saved, saveErr = pcall(saveAutoPasteConfig)
					if not ok or not saved then
						warn("[Cubix Queue] Could not save removal:", tostring(saveErr or saved))
						pcall(function()
							Rayfield:Notify({
								Title = "File Queue",
								Content =
								"Removed, but failed to save. Check console.",
								Duration = 5
							})
						end)
					else
						print("[Cubix Queue] Removed:", tostring(removed.filename), "| Remaining:", #fileQueue)
					end
				end)
			end
		end
		if queueViewerCount then
			queueViewerCount.Text = string.format("%d shown  •  %d queued  •  scroll to browse", shown, #fileQueue)
		end
	end

	local function removeCompletedQueueEntry(entry, expectedIndex)
		if not entry then return false end

		local removeIndex = nil

		if expectedIndex and fileQueue[expectedIndex] == entry then
			removeIndex = expectedIndex
		end

		if not removeIndex then
			for i, queuedEntry in ipairs(fileQueue) do
				if queuedEntry == entry then
					removeIndex = i
					break
				end
			end
		end

		if not removeIndex then
			for i, queuedEntry in ipairs(fileQueue) do
				if tostring(queuedEntry.filename or "") == tostring(entry.filename or "")
					and tostring(queuedEntry.sourceName or "") == tostring(entry.sourceName or "") then
					removeIndex = i
					break
				end
			end
		end

		if not removeIndex then
			warn("[Auto Paste] Completed queue entry was not found: " .. tostring(entry.filename))
			return false
		end

		local removed = table.remove(fileQueue, removeIndex)

		rebuildQueueLabel()
		setAPFileInfo()

		if type(saveAutoPasteConfig) == "function" then
			local ok, saved, err = pcall(saveAutoPasteConfig)
			if not ok or not saved then
				warn("[Auto Paste] Could not persist queue removal: " .. tostring(err or saved))
			end
		else
			warn("[Auto Paste] saveAutoPasteConfig is unavailable while removing queue item")
		end

		print("[Auto Paste] Removed completed queue item #" .. tostring(removeIndex)
			.. ": " .. tostring(removed and removed.filename or entry.filename)
			.. " | Remaining: " .. tostring(#fileQueue))

		return true
	end

	local function getAutoPasteTargetNames()
		local selectedNames = {}
		for houseId in pairs(autoPasteSelections) do
			local label = ownedHouseLabelById[houseId]
			if label then table.insert(selectedNames, label) end
		end
		table.sort(selectedNames)
		return selectedNames
	end

	restorePendingAutoPasteTargets = function(updateDropdown)
		local restored = 0
		for savedId in pairs(pendingAutoPasteTargetIds) do
			for label, houseId in pairs(ownedHouseMap) do
				if tostring(houseId) == tostring(savedId) then
					autoPasteSelections[houseId] = label
					pendingAutoPasteTargetIds[savedId] = nil
					restored += 1
					break
				end
			end
		end

		for houseId in pairs(autoPasteSelections) do
			local label = ownedHouseLabelById[houseId]
			if label then autoPasteSelections[houseId] = label end
		end

		if updateDropdown and restored > 0 and autoPasteDropdown then
			autoPasteApplyingSavedTargets = true
			pcall(function()
				local selected = getAutoPasteTargetNames()
				autoPasteDropdown:Set(selected)
			end)
			autoPasteApplyingSavedTargets = false
		end
		return restored
	end

	local function serializeAutoPasteValue(value, seen)
		local valueType = typeof(value)
		if valueType == "CFrame" then
			return { __type = "CFrame", components = { value:GetComponents() } }
		elseif valueType == "Color3" then
			return { __type = "Color3", r = value.R, g = value.G, b = value.B }
		elseif valueType == "Vector3" then
			return { __type = "Vector3", x = value.X, y = value.Y, z = value.Z }
		elseif valueType == "Instance" or valueType == "function" or valueType == "thread" then
			return nil
		elseif valueType == "table" then
			seen = seen or {}
			if seen[value] then return nil end
			seen[value] = true

			local count = 0
			local maxIndex = 0
			local numericOnly = true
			for key in pairs(value) do
				count += 1
				if type(key) ~= "number" or key < 1 or key % 1 ~= 0 then
					numericOnly = false
				else
					maxIndex = math.max(maxIndex, key)
				end
			end

			local isArray = numericOnly and count == maxIndex
			local copy = {}
			if isArray then
				for i = 1, maxIndex do
					local serialized = serializeAutoPasteValue(value[i], seen)
					if serialized ~= nil then copy[i] = serialized end
				end
			else
				for key, item in pairs(value) do
					local serialized = serializeAutoPasteValue(item, seen)
					if serialized ~= nil then copy[tostring(key)] = serialized end
				end
			end

			seen[value] = nil
			return copy
		end
		return value
	end

	---------------------------------------------------------------------
	-- Rayfield config integration
	-- Rayfield saves every element that has a Flag. The queue is saved as
	-- a small JSON list of source names in a flagged Input, and the house
	-- data is re-read from HouseFS/Houses or Pastebin when the config loads.
	---------------------------------------------------------------------
	-- Hidden Rayfield flag (no UI element) that carries the queue list in the config file.
	local queueFlag = { Type = "Input", CurrentValue = "" }
	local queueSyncing = false
	local queueRestoring = false
	local lastQueueJson = nil

	saveAutoPasteConfig = function()
		if queueRestoring then return false, "Queue is still restoring" end
		if type(Rayfield.Flags) ~= "table" then return false, "Rayfield flags unavailable" end

		local list = {}
		for _, entry in ipairs(fileQueue) do
			table.insert(list, { filename = entry.filename, sourceName = entry.sourceName })
		end
		local ok, encoded = pcall(function() return HttpService:JSONEncode(list) end)
		if not ok then return false, tostring(encoded) end
		if encoded == lastQueueJson then return true, #fileQueue end

		queueFlag.CurrentValue = encoded

		-- Some Rayfield builds don't expose SaveConfiguration. In that case re-Set a flagged
		-- toggle to its own value: every Rayfield element saves the whole config when Set.
		local saved = false
		local fnOk, saveFn = pcall(function() return Rayfield.SaveConfiguration end)
		if fnOk and type(saveFn) == "function" then
			saved = pcall(saveFn, Rayfield)
		end
		if not saved and Pastetextures and type(Pastetextures.Set) == "function" then
			saved = pcall(function() Pastetextures:Set(Pastetextures.CurrentValue ~= false) end)
		end
		if not saved then return false, "Could not trigger Rayfield save" end

		lastQueueJson = encoded
		return true, #fileQueue
	end

	local function restoreQueueFromSaved(json)
		if queueRestoring or type(json) ~= "string" or json == "" then return end
		local ok, list = pcall(function() return HttpService:JSONDecode(json) end)
		if not ok or type(list) ~= "table" then return end

		queueRestoring = true
		task.spawn(function()
			local cache = {}
			table.clear(fileQueue)
			for _, e in ipairs(list) do
				if type(e) == "table" and e.sourceName then
					local src = tostring(e.sourceName)
					if cache[src] == nil then
						local pasteId = src:match("^Pastebin_(.+)$")
						local data
						if pasteId then
							data = loadHouseDataFromPastebin(pasteId)
						else
							data = loadHouseDataFromFile(src)
						end
						cache[src] = data or false
					end
					if cache[src] then
						table.insert(fileQueue, {
							filename = tostring(e.filename or src),
							sourceName = src,
							houseData = cache[src],
						})
					else
						warn("[Cubix] Could not restore queue item: " .. src)
					end
				end
			end
			lastQueueJson = json
			queueRestoring = false
			rebuildQueueLabel()
			setAPFileInfo()
		end)
	end

	-- Rayfield calls :Set(value) on every flag during LoadConfiguration.
	function queueFlag:Set(value)
		self.CurrentValue = type(value) == "string" and value or ""
		if queueSyncing or autoPasteConfigReady then return end
		restoreQueueFromSaved(self.CurrentValue)
	end

	if type(Rayfield.Flags) == "table" then
		Rayfield.Flags["AutoPasteQueueData"] = queueFlag
	end

	local function autoSaveAutoPasteConfig()
		if not autoPasteConfigReady or queueRestoring then return end
		if autoPasteSaveState.pending then return end
		autoPasteSaveState.pending = true
		task.delay(0.05, function()
			autoPasteSaveState.pending = false
			local ok, saved, err = pcall(saveAutoPasteConfig)
			if not ok then
				warn("[Cubix Save] " .. tostring(saved))
			elseif not saved then
				warn("[Cubix Save] " .. tostring(err))
			end
		end)
	end

	local function refreshFQFileList()
		table.clear(fqAllFiles)
		local folderOk, folderExists = pcall(isfolder, houseFilesPath)
		if not folderOk or not folderExists then
			pcall(makefolder, houseFilesPath)
		end

		local listed, files = pcall(listfiles, houseFilesPath)
		if not listed or type(files) ~= "table" then
			files = {}
		end

		for _, filePath in ipairs(files) do
			local fileName = tostring(filePath):match("([^/\\]+)$") or tostring(filePath)
			if fileName ~= "auto_paste_config.json"
				and (fileName:sub(-5) == ".json" or fileName:sub(-4) == ".txt" or fileName:sub(-4) == ".lua")
			then
				table.insert(fqAllFiles, fileName)
			end
		end
		table.sort(fqAllFiles)

		local filtered = {}
		for _, name in ipairs(fqAllFiles) do
			if fqSearchQuery == "" or string.find(string.lower(name), string.lower(fqSearchQuery), 1, true) then
				table.insert(filtered, name)
			end
		end

		if fqFileDropdown then
			pcall(function() fqFileDropdown:Refresh(filtered) end)
		end
	end

	refreshOwnedHouses()
	AutoPasteTab:CreateLabel("Use the current loaded house, or queue files from HouseFS/Houses.", "info")

	AutoPasteTab:CreateSection("Source")
	autoPasteSourceDropdown = AutoPasteTab:CreateDropdown({
		Name = "Paste Source",
		Options = { "Loaded House", "File Queue" },
		CurrentOption = { "Loaded House" },
		MultipleOptions = false,
		Flag = "AutoPasteSource",
		Callback = function(opt)
			if updatingPasteSourceUI then return end
			local v = (typeof(opt) == "table") and opt[1] or opt
			local changed = setAutoPasteSource(v == "File Queue" and "filequeue" or "loaded", true)
			if changed then autoSaveAutoPasteConfig() end
		end,
	})

	autoBuyQueuedToggle = AutoPasteTab:CreateToggle({
		Name = "Auto Buy Queued Houses",
		CurrentValue = false,
		Callback = function(value)
			autoBuyQueuedEnabled = value
			autoSaveAutoPasteConfig()
			if value and #fileQueue > 0 and autoBuyQueuedHouses then
				autoBuyQueuedHouses()
			end
		end,
	})

	AutoPasteTab:CreateSection("File Queue")

	AutoPasteTab:CreateInput({
		Name = "Copies To Queue",
		PlaceholderText = "1",
		RemoveTextAfterFocusLost = false,
		CurrentValue = "1",
		Flag = "AutoPasteQueueCopies",
		Callback = function(value)
			local n = tonumber(value)
			if n and n > 0 then
				autoPasteQueueCopies = math.clamp(math.floor(n), 1, 50)
				Rayfield:Notify({
					Title = "File Queue",
					Content = "Copies set to " .. autoPasteQueueCopies,
					Duration = 2,
				})
				autoSaveAutoPasteConfig()
			end
		end,
	})

	AutoPasteTab:CreateInput({
		Name = "Search Files",
		PlaceholderText = "Type to filter files...",
		RemoveTextAfterFocusLost = false,
		Callback = function(value)
			fqSearchQuery = tostring(value or "")
			refreshFQFileList()
		end,
	})

	fqFileDropdown = AutoPasteTab:CreateDropdown({
		Name = "Select File(s) to Queue",
		Options = {},
		CurrentOption = {},
		MultipleOptions = true,
		Flag = "AutoPasteQueueFiles",
		Callback = function(_) end,
	})

	AutoPasteTab:CreateButton({
		Name = "Refresh File List",
		Callback = function()
			refreshFQFileList()
			Rayfield:Notify({ Title = "File Queue", Content = "File list refreshed", Duration = 2 })
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Add Selected File(s) to Queue",
		Callback = function()
			local selected = fqFileDropdown.CurrentOption
			if type(selected) == "string" then selected = { selected } end
			if not selected or #selected == 0 then
				return Rayfield:Notify({ Title = "File Queue", Content = "No file selected", Duration = 3 })
			end

			local added = 0
			for _, filename in ipairs(selected) do
				local houseData, err = loadHouseDataFromFile(filename)
				if houseData then
					setAutoPasteSource("filequeue")
					for copyIndex = 1, autoPasteQueueCopies do
						local displayName = filename
						if autoPasteQueueCopies > 1 then
							displayName = filename .. " #" .. copyIndex
						end
						table.insert(fileQueue, { filename = displayName, sourceName = filename, houseData = houseData })
						added += 1
					end
					Rayfield:Notify({
						Title = "File Queue",
						Content = "Added " ..
							autoPasteQueueCopies .. "x " .. filename .. " [" .. getFileHouseType(houseData) .. "]",
						Duration = 2,
					})
				else
					Rayfield:Notify({
						Title = "File Queue",
						Content = "Failed to load " .. filename .. ": " .. tostring(err),
						Duration = 4,
					})
				end
			end

			rebuildQueueLabel()
			setAPFileInfo()
			autoSaveAutoPasteConfig()
			if added > 0 and autoBuyQueuedEnabled and autoBuyQueuedHouses then
				autoBuyQueuedHouses()
			end
			if added > 0 then
				Rayfield:Notify({ Title = "File Queue", Content = added .. " file(s) added", Duration = 3 })
			end
		end,
	})

	fqQueueListLabel = AutoPasteTab:CreateLabel("Queue: 0 file(s) | Next: (empty)", "list")
	AutoPasteTab:CreateButton({
		Name = "View Queue (Scrollable)",
		Callback = function()
			local ok, err = pcall(createQueueViewer)
			if not ok or not queueViewerGui then
				warn("[Cubix Queue] Custom window unavailable: " .. tostring(err))
				pcall(function()
					Rayfield:Notify({
						Title = "Queue Viewer",
						Content =
						"Executor denied custom GUI access. Queue still works.",
						Duration = 5
					})
				end)
				return
			end
			queueViewerGui.Enabled = true
			refreshQueueViewer()
		end,
	})
	rebuildQueueLabel()

	AutoPasteTab:CreateInput({
		Name = "Pastebin Link / ID",
		PlaceholderText = "https://pastebin.com/xxxxxx or xxxxxx",
		RemoveTextAfterFocusLost = false,
		CurrentValue = "",
		Flag = "AutoPastePastebinLink",
		Callback = function(value)
			autoPastePastebinValue = tostring(value or "")
			autoSaveAutoPasteConfig()
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Add Pastebin to Queue",
		Callback = function()
			local houseData, pasteIdOrErr = loadHouseDataFromPastebin(autoPastePastebinValue)
			if not houseData then
				return Rayfield:Notify({
					Title = "Pastebin Queue",
					Content = tostring(pasteIdOrErr),
					Duration = 4,
				})
			end

			local pasteId = tostring(pasteIdOrErr)
			local baseName = "Pastebin_" .. pasteId
			setAutoPasteSource("filequeue")
			for copyIndex = 1, autoPasteQueueCopies do
				local displayName = baseName
				if autoPasteQueueCopies > 1 then
					displayName = baseName .. " #" .. copyIndex
				end
				table.insert(fileQueue, {
					filename = displayName,
					sourceName = baseName,
					houseData = houseData,
				})
			end
			rebuildQueueLabel()
			setAPFileInfo()
			autoSaveAutoPasteConfig()
			if autoBuyQueuedEnabled and autoBuyQueuedHouses then
				autoBuyQueuedHouses()
			end

			Rayfield:Notify({
				Title = "Pastebin Queue",
				Content = "Added " ..
					autoPasteQueueCopies .. "x " .. baseName .. " [" .. getFileHouseType(houseData) .. "]",
				Duration = 3,
			})
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Remove First Queue Item",
		Callback = function()
			if #fileQueue == 0 then
				return Rayfield:Notify({ Title = "File Queue", Content = "Queue is empty", Duration = 2 })
			end
			local removed = table.remove(fileQueue, 1)
			rebuildQueueLabel()
			setAPFileInfo()
			autoSaveAutoPasteConfig()
			Rayfield:Notify({ Title = "File Queue", Content = "Removed " .. removed.filename, Duration = 2 })
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Clear File Queue",
		Callback = function()
			autoPasteRunning = false
			stopFlag = true
			table.clear(fileQueue)
			rebuildQueueLabel()
			setAPFileInfo()
			autoSaveAutoPasteConfig()
			if autoPasteStatus then
				pcall(function() autoPasteStatus:Set("Status: Idle") end)
			end
			if autoPasteProgress then
				pcall(function() autoPasteProgress:Set("Progress: -") end)
			end
			Rayfield:Notify({ Title = "File Queue", Content = "Queue cleared", Duration = 2 })
		end,
	})

	AutoPasteTab:CreateSection("Target Houses")

	function kaliremAP.refreshDropdown()
		if not autoPasteDropdown then return end
		autoPasteApplyingSavedTargets = true
		pcall(function()
			local selected = getAutoPasteTargetNames()
			autoPasteDropdown:Set(selected)
		end)
		autoPasteApplyingSavedTargets = false
	end

	function kaliremAP.selectAvailable(forceUi)
		local added = 0
		local available = 0
		local changed = false
		local manager = {}
		pcall(function()
			manager = ClientData.get("house_manager") or {}
		end)

		for _, house in pairs(manager) do
			if type(house) == "table" and house.house_id ~= nil then
				local houseId = house.house_id
				local key = tostring(houseId)
				local houseName = tostring(house.name or "")
				if string.lower(houseName):match("^%s*kalirem") then
					available += 1

					local label = ownedHouseLabelById[houseId]
						or (houseName ~= "" and houseName)
						or ("Kalirem [" .. key .. "]")
					ownedHouseLabelById[houseId] = label
					ownedHouseMap[label] = houseId

					if not autoPasteSelections[houseId] then
						added += 1
						changed = true
						kaliremAP.autoSelected[key] = true
						autoPasteSelections[houseId] = label
					elseif autoPasteSelections[houseId] ~= label then
						autoPasteSelections[houseId] = label
						changed = true
					end
				end
			end
		end

		if changed or forceUi then
			kaliremAP.refreshDropdown()
		end

		return added, available, changed
	end

	function kaliremAP.removeAutomatic()
		local changed = false
		for key in pairs(kaliremAP.autoSelected) do
			for houseId in pairs(autoPasteSelections) do
				if tostring(houseId) == key then
					autoPasteSelections[houseId] = nil
					changed = true
					break
				end
			end
			kaliremAP.autoSelected[key] = nil
		end
		if changed then
			kaliremAP.refreshDropdown()
		end
	end

	function kaliremAP.setToggle(value, silent)
		value = value == true
		if kaliremAP.enabled == value and not kaliremAP.changing then
			if value then kaliremAP.selectAvailable() end
			return
		end

		kaliremAP.enabled = value
		if kaliremAP.toggle and not kaliremAP.changing then
			kaliremAP.changing = true
			pcall(function() kaliremAP.toggle:Set(value) end)
			kaliremAP.changing = false
		end

		local added = 0
		if value then
			added = kaliremAP.selectAvailable(true)
		else
			kaliremAP.removeAutomatic()
		end

		if not silent and autoPasteConfigReady then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = value
					and ("Enabled: selected " .. tostring(added) .. " new Kalirem house(s).")
					or "Disabled Auto Paste Kalirem.",
				Duration = 3,
			})
		end
	end

	kaliremAP.toggle = AutoPasteTab:CreateToggle({
		Name = "Auto Paste Kalirem Houses",
		CurrentValue = false,
		Flag = "AutoPasteKaliremHouses",
		Callback = function(value)
			if kaliremAP.changing then
				kaliremAP.enabled = value == true
				return
			end
			kaliremAP.setToggle(value, false)
		end,
	})

	autoPasteDropdown = AutoPasteTab:CreateDropdown({
		Name = "Select Houses to Paste Into",
		Options = ownedHouseList,
		CurrentOption = {},
		MultipleOptions = true,
		Flag = "AutoPasteTargetHouses",
		Callback = function(opts)
			if autoPasteApplyingSavedTargets then return end
			table.clear(autoPasteSelections)
			table.clear(pendingAutoPasteTargetIds)
			for _, name in ipairs(opts or {}) do
				local id = ownedHouseMap[name]
				if id then
					autoPasteSelections[id] = name
				end
			end
			local count = 0
			for _ in pairs(autoPasteSelections) do count += 1 end
			autoSaveAutoPasteConfig()
			if autoPasteConfigReady then
				Rayfield:Notify({
					Title = "Auto Paste",
					Content = count .. " house(s) selected",
					Duration = 2,
				})
			end
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Refresh House List",
		Callback = function()
			refreshOwnedHouses()
			restorePendingAutoPasteTargets(true)

			local added = 0
			if kaliremAP.enabled then
				added = kaliremAP.selectAvailable(true)
			end

			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "House list refreshed (" .. #ownedHouseList .. " houses)."
					.. (kaliremAP.enabled and (" Added " .. tostring(added) .. " new Kalirem target(s).") or ""),
				Duration = 4,
			})
		end,
	})

	AutoPasteTab:CreateSection("Paste Mode")

	AutoPasteTab:CreateDropdown({
		Name = "Paste Mode",
		Options = { "Fast", "Slow" },
		CurrentOption = { "Fast" },
		MultipleOptions = false,
		Flag = "AutoPasteMode",
		Callback = function(opt)
			local v = (typeof(opt) == "table") and opt[1] or opt
			autoPasteMode = v == "Slow" and "slow" or "fast"
			autoSaveAutoPasteConfig()
		end,
	})

	AutoPasteTab:CreateToggle({
		Name = "Skip Previously Completed Houses",
		CurrentValue = true,
		Flag = "CubixSkipCompleted",
		Callback = function(value) skipCompletedHouses = value == true end,
	})
	AutoPasteTab:CreateSection("Controls")
	do
		AutoPasteTab:CreateButton({
			Name = "Recently Completed Houses",
			Callback = function()
				local records = {}
				for _, record in pairs(pasteHistory) do
					if type(record) == "table" then table.insert(records, record) end
				end
				table.sort(records, function(a, b)
					return (tonumber(a.timestamp) or 0) > (tonumber(b.timestamp) or 0)
				end)

				print("[Cubix Recent] ---- Recently Completed Houses (" .. #records .. ") ----")
				for _, record in ipairs(records) do
					local fileName = tostring(record.file or record.source or "Unknown"):gsub("%.json$", ""):gsub(
					"%.txt$", ""):gsub("%.lua$", "")
					print(tostring(record.name or record.house_id) .. " " .. fileName .. " done")
				end
				if #records == 0 then
					print("[Cubix Recent] No completed houses yet.")
				end
			end,
		})

		AutoPasteTab:CreateButton({
			Name = "Clear Completed Houses",
			Callback = function()
				local n = 0
				for _ in pairs(pasteHistory) do n += 1 end
				table.clear(pasteHistory)
				saveHistory()
				print("[Cubix Recent] Cleared " .. n .. " completed house(s).")
				Rayfield:Notify({ Title = "Recently Completed", Content = "Cleared " .. n .. " completed house(s).", Duration = 3 })
			end,
		})
	end

	autoPasteStatus = AutoPasteTab:CreateLabel("Status: Idle", "activity")
	autoPasteProgress = AutoPasteTab:CreateLabel("Progress: -", "trending-up")
	autoPasteFileInfo = AutoPasteTab:CreateLabel("File Queue: 0 file(s)", "list")
	autoPasteQueueCostLabel = AutoPasteTab:CreateLabel("Queued Total Cost: $0", "list")

	-- Pawify-style per-house progress board. Status symbols carry the colour:
	-- green = pasted, red = failed, white = not yet, yellow = partial/interrupted.
	AutoPasteTab:CreateSection("House Paste Progress")
	local autoPasteBoardLabel = AutoPasteTab:CreateLabel(
		"🟢 0 pasted   🟡 0 partial   ⚪ 0 not yet   🔴 0 failed\\nNo paste run yet.",
		"clipboard-list"
	)
	local autoPasteBoardRows = {}

	local function refreshAutoPasteBoard()
		local counts = { pasted = 0, partial = 0, pending = 0, failed = 0 }
		local lines = {}
		for _, row in ipairs(autoPasteBoardRows) do
			counts[row.state] = (counts[row.state] or 0) + 1
			local icon = row.state == "pasted" and "🟢"
				or row.state == "partial" and "🟡"
				or row.state == "failed" and "🔴" or "⚪"
			table.insert(lines, icon .. " " .. tostring(row.name) .. "  —  " .. tostring(row.detail or row.state))
		end
		local header = ("🟢 %d pasted   🟡 %d partial   ⚪ %d not yet   🔴 %d failed"):format(
			counts.pasted, counts.partial, counts.pending, counts.failed
		)
		pcall(function() autoPasteBoardLabel:Set(header .. (#lines > 0 and ("\\n" .. table.concat(lines, "\\n")) or "")) end)
	end

	local function resetAutoPasteBoard(ids)
		table.clear(autoPasteBoardRows)
		for _, houseId in ipairs(ids or {}) do
			table.insert(autoPasteBoardRows, {
				id = tostring(houseId),
				name = tostring(autoPasteSelections[houseId] or houseId),
				state = "pending",
				detail = "Not started",
			})
		end
		refreshAutoPasteBoard()
	end

	local function setAutoPasteBoard(houseId, state, detail)
		local key = tostring(houseId)
		for _, row in ipairs(autoPasteBoardRows) do
			if row.id == key then
				row.state = state
				row.detail = detail or state
				refreshAutoPasteBoard()
				return
			end
		end
		table.insert(autoPasteBoardRows, {
			id = key,
			name = tostring(autoPasteSelections[houseId] or houseId),
			state = state,
			detail = detail or state,
		})
		refreshAutoPasteBoard()
	end

	local function setAPStatus(s) pcall(function() autoPasteStatus:Set("Status: " .. s) end) end
	local function setAPProg(s) pcall(function() autoPasteProgress:Set("Progress: " .. s) end) end

	local function waitUntilInsideHouse(targetId, timeout)
		timeout = timeout or 30
		local start = tick()
		while tick() - start < timeout do
			local ok, interior = pcall(function() return cd.get("house_interior") end)
			if ok and interior and tostring(interior.house_id) == tostring(targetId) then
				return true
			end
			task.wait(0.5)
		end
		return false
	end

	local function teleportToHouse(houseId)
		local ok, err = pcall(function()
			local interiors = Fsys("InteriorsM")

			interiors.enter("housing", "MainDoor", { house_owner = Players.LocalPlayer })
		end)
		return ok, err
	end

	-- Pawify-style readiness gate: confirm the correct interior, subscribe when
	-- needed, then allow a short server-settle period before furniture operations.
	local function waitForHouseReady(targetId, timeout, safetyCheck)
		timeout = timeout or 25
		local function stopped()
			return stopFlag or (safetyCheck and not safetyCheck())
		end
		local function currentInterior()
			local ok, interior = pcall(function()
				return ClientData.get("house_interior")
			end)
			if ok and type(interior) == "table" then return interior end
			return nil
		end
		local interior = currentInterior()
		if not (interior and tostring(interior.house_id) == tostring(targetId)) then
			local api = ReplicatedStorage:FindFirstChild("API")
			local subscribe = api and api:FindFirstChild("HousingAPI/SubscribeToHouse")
			if subscribe then
				pcall(function() subscribe:FireServer(Players.LocalPlayer) end)
			end
		end
		local started = tick()
		while tick() - started < timeout do
			if stopped() then return false, "Stopped while waiting for house readiness" end
			interior = currentInterior()
			if interior and tostring(interior.house_id) == tostring(targetId) then
				task.wait(0.25)
				local confirmed = currentInterior()
				if confirmed and tostring(confirmed.house_id) == tostring(targetId) then
					return true, confirmed
				end
			end
			task.wait(0.15)
		end
		return false, "Timed out waiting for the correct house interior to become ready"
	end

	function kaliremAP.loadHouseBeforeEntering(houseId, houseName, safetyCheck)
		local maxAttempts = 3
		local readOk, interior = pcall(function() return cd.get("house_interior") end)
		if readOk and interior and tostring(interior.house_id) == tostring(houseId) then
			return true
		end

		for attempt = 1, maxAttempts do
			if stopFlag or not autoPasteRunning then
				return false, "Stopped"
			end
			if safetyCheck and not safetyCheck() then
				return false, "Safety stop"
			end

			setAPStatus("Loading house")
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "Loading house first: " .. tostring(houseName)
					.. (attempt > 1 and (" (attempt " .. attempt .. "/" .. maxAttempts .. ")") or ""),
				Duration = 3,
			})

			local spawnOk, spawnErr = pcall(function()
				router.get("HousingAPI/SpawnHouse"):FireServer(houseId)
			end)

			if spawnOk then
				local loadStarted = tick()
				while tick() - loadStarted < 4 do
					if stopFlag or not autoPasteRunning then
						return false, "Stopped"
					end
					if safetyCheck and not safetyCheck() then
						return false, "Safety stop"
					end
					task.wait(0.25)
				end

				return true
			end

			warn("[Auto Paste] SpawnHouse attempt " .. attempt .. " failed: " .. tostring(spawnErr))
			task.wait(1)
		end

		return false, "Failed to load/spawn house after " .. maxAttempts .. " attempts"
	end

	local function exitCurrentHouse()
		local ok, err = pcall(function()
			local interior = ClientData.get("house_interior")
			if interior then
				Router.get("HousingAPI/UnsubscribeFromHouse")
					:InvokeServer(interior.house_owner or Players.LocalPlayer, true)
			end
		end)
		return ok, err
	end

	local function deselectAutoPasteTarget(houseId)
		if not houseId then return end
		autoPasteSelections[houseId] = nil
		if autoPasteDropdown then
			local selectedNames = {}
			for _, name in pairs(autoPasteSelections) do
				table.insert(selectedNames, name)
			end
			table.sort(selectedNames)
			-- Don't let our own refresh trigger the selection callback (it would re-save mid-update)
			autoPasteApplyingSavedTargets = true
			pcall(function()
				autoPasteDropdown:Refresh(ownedHouseList, true)
				autoPasteDropdown:Set(selectedNames)
			end)
			autoPasteApplyingSavedTargets = false
		end
		autoSaveAutoPasteConfig()
	end

	local function clearCurrentHouseFurniture(timeout, safetyCheck)
		timeout = timeout or 15
		local ok, interior = pcall(function() return cd.get("house_interior") end)
		if not ok or not interior then
			return false, "Could not read current house"
		end

		local ids = {}
		for furnitureId in pairs(interior.furniture or {}) do
			table.insert(ids, furnitureId)
		end
		if #ids == 0 then return true end

		if safetyCheck and not safetyCheck() then return false, "Safety stop" end
		local sellOk, sellErr = pcall(function()
			router.get("HousingAPI/SellFurniture"):FireServer(false, ids, "sell")
		end)
		if not sellOk then
			return false, tostring(sellErr)
		end

		local started = tick()
		while tick() - started < timeout do
			if stopFlag or (safetyCheck and not safetyCheck()) then return false, "Stopped" end
			local readOk, current = pcall(function() return cd.get("house_interior") end)
			if readOk and current then
				local remaining = 0
				for _ in pairs(current.furniture or {}) do remaining += 1 end
				if remaining == 0 then return true end
			end
			task.wait(0.5)
		end
		return false, "Timed out waiting for furniture to clear"
	end

	local function getCurrentHouseType()
		local ok, interior = pcall(function() return cd.get("house_interior") end)
		if not ok or not interior then
			return nil
		end

		return getInteriorExactType(interior)
	end

	local function preflightHousePaste(houseId, houseData)
		if type(houseData) ~= "table" or type(houseData.furniture) ~= "table" then
			return false, "Invalid source house data"
		end
		local ok, interior = pcall(function() return cd.get("house_interior") end)
		if not ok or type(interior) ~= "table" or tostring(interior.house_id) ~= tostring(houseId) then
			return false, "Correct target interior is not ready"
		end
		local count, cost, skipped = 0, 0, 0
		for _, item in pairs(houseData.furniture) do
			if type(item) ~= "table" or not item.id then
				skipped += 1
			elseif item.id ~= "lures_2023_cozy_home_lure" then
				local db = furnituresdb[item.id]
				if not db or db.off_sale or type(db.cost) ~= "number" then
					skipped += 1
				else
					local validCf = typeof(item.cframe) == "CFrame"
					if not validCf and type(item.cframe) == "table" then
						local cfOk, cf = pcall(function() return CFrame.new(table.unpack(item.cframe)) end)
						validCf = cfOk and typeof(cf) == "CFrame"
					end
					if validCf then
						count += 1
						cost += db.cost
					else
						skipped += 1
					end
				end
			end
		end
		if count == 0 then
			return false,
				"No available furniture with valid positions to paste (skipped " .. skipped .. ")"
		end
		local moneyOk, data = pcall(function() return cd.get_data()[plr.Name] end)
		local money = moneyOk and type(data) == "table" and tonumber(data.money) or nil
		if not money then return false, "Could not verify your current money" end
		for _, texture in pairs(houseData.textures or {}) do
			for _, key in ipairs({ "walls", "floors" }) do
				if texture[key] and texture[key] ~= "tile" then
					local db = texturesdb[key] and texturesdb[key][texture[key]]
					if not db then return false, "Unavailable texture: " .. tostring(texture[key]) end
					if Pastetextures and Pastetextures.CurrentValue then cost += tonumber(db.cost) or 0 end
				end
			end
		end
		if money < cost then return false, "Insufficient money: need $" .. cost .. ", have $" .. money end
		return true,
			"Preflight passed: " .. count .. " available furniture; skipped " .. skipped .. "; estimated $" .. cost
	end


	-- Pawify-style outside check: read only the owned target house and compare
	-- saved furniture IDs/poses/scale/colors. Textures are not exposed by this
	-- outside read, so layouts with saved textures still enter and run paint.
	local function autoPasteLayoutAlreadyPresent(houseId, houseData)
		if type(houseData) ~= "table" or type(houseData.furniture) ~= "table" then
			return false, "invalid_layout"
		end
		if type(houseData.textures) == "table" and next(houseData.textures) ~= nil
			and Pastetextures and Pastetextures.CurrentValue then
			return false, "textures_need_interior_check"
		end
		local api = ReplicatedStorage:FindFirstChild("API")
		local getFurniture = api and api:FindFirstChild("HousingAPI/GetFurnitureWithinHouse")
		if not getFurniture then return false, "outside_reader_unavailable" end
		local ok, reply = pcall(function()
			return getFurniture:InvokeServer(houseId)
		end)
		if not ok or type(reply) ~= "table" then return false, "outside_read_failed" end

		local current = {}
		for _, wrapped in pairs(reply) do
			local item = type(wrapped) == "table" and (wrapped.data or wrapped) or nil
			if type(item) == "table" and item.id then table.insert(current, item) end
		end
		local function closeCFrame(a, b)
			if typeof(a) ~= "CFrame" and type(a) == "table" then
				local good, converted = pcall(function() return CFrame.new(table.unpack(a)) end)
				if good then a = converted end
			end
			if typeof(b) ~= "CFrame" and type(b) == "table" then
				local good, converted = pcall(function() return CFrame.new(table.unpack(b)) end)
				if good then b = converted end
			end
			if typeof(a) ~= "CFrame" or typeof(b) ~= "CFrame" then return false end
			local ac, bc = {a:GetComponents()}, {b:GetComponents()}
			for i = 1, 12 do
				if math.abs((ac[i] or 0) - (bc[i] or 0)) > 0.035 then return false end
			end
			return true
		end
		local function sameValue(a, b)
			if type(a) ~= "table" or type(b) ~= "table" then return a == b end
			for k, v in pairs(a) do
				if type(v) == "number" and type(b[k]) == "number" then
					if math.abs(v - b[k]) > 0.01 then return false end
				elseif type(v) == "table" then
					if not sameValue(v, b[k]) then return false end
				elseif v ~= b[k] then return false end
			end
			for k in pairs(b) do if a[k] == nil then return false end end
			return true
		end

		local matched = 0
		local used = {}
		local expected = 0
		for _, saved in pairs(houseData.furniture) do
			if type(saved) == "table" and saved.id then
				expected += 1
				for index, live in ipairs(current) do
					if not used[index] and live.id == saved.id
						and closeCFrame(live.cframe, saved.cframe)
						and (live.scale == saved.scale or (live.scale == nil and saved.scale == nil))
						and sameValue(live.colors or {}, saved.colors or {}) then
						used[index] = true
						matched += 1
						break
					end
				end
			end
		end
		return expected > 0 and matched == expected, {
			matched = matched, expected = expected, current = #current
		}
	end

	local function pasteIntoHouse(houseId, houseName, houseData, mode, expectedType, fileLabel)
		local mutationStarted = false
		local safetyStopped = false

		local function checkTargetName()
			if safetyStopped or stopFlag or not autoPasteRunning then return false end
			local ok, manager = pcall(function()
				return ClientData.get("house_manager")
			end)
			local target = nil
			if ok and type(manager) == "table" then
				for _, house in pairs(manager) do
					if type(house) == "table" and house.house_id ~= nil
						and tostring(house.house_id) == tostring(houseId) then
						target = house
						break
					end
				end
			end
			local reason = nil
			if not ok or type(manager) ~= "table" then
				reason = "Could not read the live house list."
			elseif not target then
				reason = "The selected house is no longer in your owned house list."
			elseif type(target.name) ~= "string" or not target.name:match("%S") then
				reason = "The selected house's live name could not be verified."
			elseif target.name:find("#", 1, true) then
				reason = "The selected house's name contains # (possibly filtered). Rename it in-game before restarting."
			end
			if reason then
				safetyStopped = true
				stopFlag = true
				setAPStatus("Stopped")
				Rayfield:Notify({
					Title = "Auto Paste Safety Stop",
					Content = reason .. "\nHouse ID: " .. tostring(houseId)
						..
						(mutationStarted and "\nPartial work may remain; an in-flight request may still finish." or "\nFurniture was not cleared.")
						.. "\nTarget and queue item kept. Rename, then restart to rebuild this target.",
					Duration = 10,
				})
				return false
			end
			houseName = target.name
			return true
		end

		if not checkTargetName() then return false end

		setAPStatus("Checking house layout")
		local alreadyBuilt, checkInfo = autoPasteLayoutAlreadyPresent(houseId, houseData)
		if alreadyBuilt then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = houseName .. " already has the complete layout. Skipping paste.",
				Duration = 4,
			})
			recordPasteSuccess(houseId, houseName,
				autoPasteSource == "filequeue" and "File Queue" or "Loaded House", fileLabel)
			deselectAutoPasteTarget(houseId)
			autoSaveAutoPasteConfig()
			return true
		elseif type(checkInfo) == "table" then
			print(string.format("[Auto Paste] Outside check %s: %d/%d matching pieces (%d total)",
				tostring(houseName), checkInfo.matched or 0, checkInfo.expected or 0, checkInfo.current or 0))
		else
			print("[Auto Paste] Outside check unavailable for " .. tostring(houseName)
				.. "; continuing with normal enter/readiness checks (" .. tostring(checkInfo) .. ")")
		end

		local readOk, existingInterior = pcall(function() return cd.get("house_interior") end)
		local alreadyInside = readOk and existingInterior and tostring(existingInterior.house_id) == tostring(houseId)
		local loaded, loadErr = true, nil
		if not alreadyInside then
			loaded, loadErr = kaliremAP.loadHouseBeforeEntering(houseId, houseName, checkTargetName)
		end
		if not loaded then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "Could not load " .. houseName .. ": " .. tostring(loadErr),
				Duration = 5,
			})
			return false
		end

		local currentInterior = nil
		pcall(function() currentInterior = cd.get("house_interior") end)
		if currentInterior and tostring(currentInterior.house_id) ~= tostring(houseId) then
			exitCurrentHouse()
			task.wait(1)
		end

		setAPStatus("Enter — " .. tostring(houseName))
		Rayfield:Notify({ Title = "Auto Paste", Content = "Entering loaded house: " .. houseName, Duration = 3 })

		local inside = alreadyInside == true
		local lastEnterErr = nil
		for enterAttempt = 1, (alreadyInside and 0 or 3) do
			if stopFlag or not autoPasteRunning or not checkTargetName() then break end

			local enterOk, enterErr = teleportToHouse(houseId)
			lastEnterErr = enterErr
			if enterOk and waitUntilInsideHouse(houseId, 12) then
				inside = true
				break
			end

			exitCurrentHouse()
			task.wait(1)
			if enterAttempt < 3 then
				local reloaded, reloadErr = kaliremAP.loadHouseBeforeEntering(houseId, houseName, checkTargetName)
				if not reloaded then
					lastEnterErr = reloadErr
					break
				end
			end
		end

		if not inside then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "Could not verify the exact loaded house " .. houseName
					.. ". Nothing was cleared or pasted."
					.. (lastEnterErr and ("\n" .. tostring(lastEnterErr)) or ""),
				Duration = 6,
			})
			exitCurrentHouse()
			return false
		end

		setAPStatus("Waiting for house readiness")
		local ready, readyResult = waitForHouseReady(houseId, 25, checkTargetName)
		if not ready then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "House was not ready: " .. tostring(readyResult)
					.. "\nNothing was cleared or pasted.",
				Duration = 7,
			})
			exitCurrentHouse()
			return false
		end

		setAPStatus("Paste — preparing " .. tostring(houseName))

		local actualType = getCurrentHouseType()
		if actualType then ownedHouseTypeMap[houseId] = actualType end

		if expectedType and (not actualType or not isExactSameHouseType(expectedType, actualType)) then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "House types do not match!\nSaved: "
					.. tostring(getExactHouseDisplayName(expectedType))
					.. "\nCurrent: "
					.. tostring(actualType and getExactHouseDisplayName(actualType) or "Unknown")
					.. "\nSkipped: " .. houseName,
				Duration = 6,
			})
			exitCurrentHouse()
			task.wait(1)
			return "type_mismatch"
		end

		if not checkTargetName() then
			exitCurrentHouse()
			return false
		end

		local safe, safeReason = preflightHousePaste(houseId, houseData)
		if not safe then
			setAPStatus("Preflight blocked")
			Rayfield:Notify({ Title = "Pre-Paste Safety Check", Content = safeReason .. "\nHouse unchanged; queue kept.", Duration = 8 })
			exitCurrentHouse()
			return false
		end

		local checkpoint = pasteCheckpoint
		if checkpoint and checkpoint.state ~= "idle" and tostring(checkpoint.house_id) == tostring(houseId) then
			local okCount, current = pcall(function() return cd.get("house_interior") end)
			if not okCount or not current then return false end
			local currentCount = countFurniture(current)
			if currentCount > 0 then
				Rayfield:Notify({
					Title = "Resume Requires Review",
					Content = "Interrupted clear/paste detected in " ..
						houseName .. ". Not clearing or replaying to avoid duplicates. Inspect the house first.",
					Duration = 9
				})
				exitCurrentHouse()
				return false
			end
		end
		persistCheckpoint({
			state = "clearing",
			house_id = tostring(houseId),
			house_name = houseName,
			started_at = os
				.time(),
			source_count = countFurniture(houseData)
		})
		mutationStarted = true
		local cleared, clearErr = clearCurrentHouseFurniture(15, checkTargetName)
		if not cleared then
			Rayfield:Notify({
				Title = "Auto Paste",
				Content = "Could not clear " ..
					houseName .. ": " .. tostring(clearErr),
				Duration = 5
			})
			exitCurrentHouse()
			return false
		end
		if stopFlag or not autoPasteRunning then
			exitCurrentHouse()
			return false
		end

		persistCheckpoint({
			state = "pasting",
			house_id = tostring(houseId),
			house_name = houseName,
			started_at = os
				.time(),
			source_count = countFurniture(houseData)
		})
		setAPStatus("Paste — applying furniture")
		local monitoring = true
		task.spawn(function()
			while monitoring do
				if not checkTargetName() then break end
				task.wait(0.2)
			end
		end)
		local callOk, pasteOk = pcall(function()
			if mode == "slow" then
				return pastehouseslow(houseData, checkTargetName)
			end
			return pastehousefast(houseData, checkTargetName)
		end)
		monitoring = false
		if not callOk then
			warn("[Auto Paste] Paste error: " .. tostring(pasteOk))
			pasteOk = false
		end
		if not checkTargetName() then pasteOk = false end
		if pasteOk ~= true then
			Rayfield:Notify({ Title = "Auto Paste", Content = "Paste/verify/paint failed for " .. houseName .. "; queue item kept", Duration = 5 })
			exitCurrentHouse()
			return false
		end
		if stopFlag or not autoPasteRunning then
			exitCurrentHouse()
			return false
		end
		setAPStatus("Verify + Paint complete — renaming/next")
		recordPasteSuccess(houseId, houseName, autoPasteSource == "filequeue" and "File Queue" or "Loaded House",
			fileLabel)
		deselectAutoPasteTarget(houseId)
		autoSaveAutoPasteConfig()

		exitCurrentHouse()
		task.wait(2)

		return true
	end

	function kaliremAP.isName(name)
		return string.lower(tostring(name or "")):match("^%s*kalirem") ~= nil
	end

	function kaliremAP.buildCandidateIds()
		local ids = {}
		local seen = {}

		for id in pairs(autoPasteSelections) do
			local key = tostring(id)
			if not seen[key] and not (skipCompletedHouses and wasPreviouslyCompleted(key)) then
				seen[key] = true
				table.insert(ids, id)
			end
		end

		if kaliremAP.enabled then
			local manager = {}
			pcall(function()
				manager = ClientData.get("house_manager") or {}
			end)

			for _, house in pairs(manager) do
				if type(house) == "table" and house.house_id ~= nil and kaliremAP.isName(house.name) then
					local key = tostring(house.house_id)
					if not seen[key] and not (skipCompletedHouses and wasPreviouslyCompleted(key)) then
						seen[key] = true
						autoPasteSelections[house.house_id] = tostring(house.name or ("Kalirem [" .. key .. "]"))
						table.insert(ids, house.house_id)
					end
				end
			end
		end

		table.sort(ids, function(a, b)
			local an = tostring(autoPasteSelections[a] or a)
			local bn = tostring(autoPasteSelections[b] or b)
			local ai = tonumber(an:match("[Kk][Aa][Ll][Ii][Rr][Ee][Mm]%s*(%d+)"))
			local bi = tonumber(bn:match("[Kk][Aa][Ll][Ii][Rr][Ee][Mm]%s*(%d+)"))
			if ai and bi and ai ~= bi then return ai < bi end
			if ai and not bi then return true end
			if bi and not ai then return false end
			return string.lower(an) < string.lower(bn)
		end)

		return ids
	end

	AutoPasteTab:CreateButton({
		Name = "Start Auto Paste Queue",
		Callback = function()
			if autoPasteRunning then
				return Rayfield:Notify({ Title = "Auto Paste", Content = "Already running!", Duration = 3 })
			end

			if type(pastehousefast) ~= "function" or type(pastehouseslow) ~= "function" then
				return Rayfield:Notify({
					Title = "Auto Paste",
					Content = "Script not fully loaded yet.\nPlease wait a moment and try again.",
					Duration = 5,
				})
			end

			if queueRestoring then
				return Rayfield:Notify({
					Title = "Auto Paste",
					Content = "Saved queue is still restoring.\nPlease wait a moment and try again.",
					Duration = 4,
				})
			end

			if autoPasteSource == "loaded" and not savedhouse then
				return Rayfield:Notify({
					Title = "Auto Paste",
					Content = "No house loaded.\nPlease scan or load a house first.",
					Duration = 4,
				})
			end

			if autoPasteSource == "filequeue" and #fileQueue == 0 then
				return Rayfield:Notify({
					Title = "Auto Paste",
					Content = "File Queue is empty.\nAdd files first.",
					Duration = 4,
				})
			end

			-- In File Queue mode, Start performs the queued purchases first, then
			-- continues into the normal check/enter/paste runner.
			if autoPasteSource == "filequeue" then
				autoPasteRunning = true
				stopFlag = false
				setAPStatus("Buying queued house types...")
				autoBuyQueuedEnabled = true
				if autoBuyQueuedHouses then autoBuyQueuedHouses() end
				while autoBuyQueuedRunning and autoPasteRunning and not stopFlag do
					task.wait(0.25)
				end
				if stopFlag or not autoPasteRunning then
					setAPStatus("Stopped during Auto Buy")
					return
				end
				autoPasteRunning = false
				autoBuyQueuedEnabled = false
				if autoBuyQueuedToggle then pcall(function() autoBuyQueuedToggle:Set(false) end) end
			end

			refreshOwnedHouses()
			if autoPasteSource == "filequeue" then
				-- Add owned houses whose exact type is represented in the queue.
				-- The queue runner still consumes at most one house per file entry.
				for houseId, ownedType in pairs(ownedHouseTypeMap) do
					for _, queuedEntry in ipairs(fileQueue) do
						local queuedType = getFileHouseType(queuedEntry.houseData)
						if isExactSameHouseType(queuedType, ownedType) then
							autoPasteSelections[houseId] = ownedHouseLabelById[houseId] or tostring(houseId)
							break
						end
					end
				end
			end
			local candidateIds = kaliremAP.buildCandidateIds()

			if #candidateIds == 0 then
				return Rayfield:Notify({
					Title = "Auto Paste",
					Content = kaliremAP.enabled
						and "No selected houses and no Kalirem house is currently available."
						or "No houses selected.\nUse Refresh then select houses from dropdown.",
					Duration = 5,
				})
			end

			if kaliremAP.enabled then
				local kaliremCount = 0
				for _, houseId in ipairs(candidateIds) do
					if kaliremAP.isName(autoPasteSelections[houseId]) then
						kaliremCount += 1
					end
				end
				Rayfield:Notify({
					Title = "Auto Paste",
					Content = "Found " .. kaliremCount .. " Kalirem target house(s).",
					Duration = 3,
				})
			end

			autoPasteRunning = true
			stopFlag = false
			resetAutoPasteBoard(candidateIds)

			task.spawn(function()
				setAPStatus("Running")

				task.spawn(function()
					while autoPasteRunning and not stopFlag do
						task.wait(2)
						setAPFileInfo()
					end
					setAPFileInfo()
				end)

				if autoPasteSource == "loaded" then
					local total = #candidateIds
					for i, houseId in ipairs(candidateIds) do
						if stopFlag or not autoPasteRunning then break end
						local houseName = autoPasteSelections[houseId] or tostring(houseId)
						local expectedType = nil
						if not (IgnoreTypeCheck and IgnoreTypeCheck.CurrentValue) then
							expectedType = getSavedHouseExactType(savedhouse)
						end
						setAPProg(i .. "/" .. total .. " - " .. houseName)
						local pasteResult = pasteIntoHouse(houseId, houseName, savedhouse, autoPasteMode, expectedType, "Loaded House")
						if pasteResult == true then
							setAutoPasteBoard(houseId, "pasted", "Paste completed")
							Rayfield:Notify({ Title = "Auto Paste", Content = houseName .. " done", Duration = 2 })
						else
							local cp = pasteCheckpoint
							local wasPartial = type(cp) == "table"
								and tostring(cp.house_id) == tostring(houseId)
								and (cp.state == "clearing" or cp.state == "pasting")
							setAutoPasteBoard(houseId, wasPartial and "partial" or "failed",
								wasPartial and "Interrupted — partial work may remain" or "Paste failed")
						end
						task.wait(1)
					end
				elseif autoPasteSource == "filequeue" then
					local usedHouseIds = {}
					local totalFiles = #fileQueue
					local fileIndex = 1
					local progressIndex = 0

					while fileIndex <= #fileQueue and autoPasteRunning and not stopFlag do
						local fileEntry = fileQueue[fileIndex]
						local currentProgress = math.min(progressIndex + 1, totalFiles)
						local fileType = getFileHouseType(fileEntry.houseData)
						local matchedId = findMatchingHouse(fileType, candidateIds, usedHouseIds)

						if not matchedId then
							-- No compatible target was found; leave houses white/not-yet.
							Rayfield:Notify({
								Title = "Auto Paste",
								Content = "No matching house for " ..
									fileEntry.filename .. " [" .. fileType .. "], skipping",
								Duration = 5,
							})
							progressIndex += 1
							fileIndex += 1
							continue
						end

						local houseName = autoPasteSelections[matchedId] or tostring(matchedId)
						setAPProg(currentProgress ..
							"/" .. totalFiles .. " - " .. fileEntry.filename .. " -> " .. houseName)

						local pasteResult = pasteIntoHouse(matchedId, houseName, fileEntry.houseData, autoPasteMode,
							fileType, fileEntry.filename)
						if pasteResult == true then
							if finalizeAutoPasteHouseRename then finalizeAutoPasteHouseRename(matchedId) end
							setAutoPasteBoard(matchedId, "pasted", "Pasted " .. tostring(fileEntry.filename))
							progressIndex += 1
							usedHouseIds[matchedId] = true

							local removedOk = removeCompletedQueueEntry(fileEntry, fileIndex)
							if not removedOk then
								warn("[Auto Paste] Paste succeeded but queue removal failed for " ..
									tostring(fileEntry.filename))
							end
							Rayfield:Notify({
								Title = "Auto Paste",
								Content = fileEntry.filename .. " -> " .. houseName .. " done",
								Duration = 3,
							})
						elseif pasteResult == "type_mismatch" then
							setAutoPasteBoard(matchedId, "failed", "House type mismatch")
							usedHouseIds[matchedId] = true
						else
							local cp = pasteCheckpoint
							local wasPartial = type(cp) == "table"
								and tostring(cp.house_id) == tostring(matchedId)
								and (cp.state == "clearing" or cp.state == "pasting")
							setAutoPasteBoard(matchedId, wasPartial and "partial" or "failed",
								wasPartial and "Interrupted — partial work may remain" or ("Failed: " .. tostring(fileEntry.filename)))
							progressIndex += 1
							fileIndex += 1
						end

						task.wait(1)
					end
				end

				local wasStopped = stopFlag
				autoPasteRunning = false

				rebuildQueueLabel()
				setAPFileInfo()
				pcall(saveAutoPasteConfig)
				setAPStatus(wasStopped and "Stopped" or "Idle")
				setAPProg("-")
				if not wasStopped then
					Rayfield:Notify({ Title = "Auto Paste", Content = "Auto paste finished", Duration = 5 })
				end
				if autoListAfterPaste and not wasStopped then
					processAutoList()
				end
			end)
		end,
	})

	AutoPasteTab:CreateButton({
		Name = "Stop",
		Callback = function()
			autoPasteRunning = false
			stopFlag = true
			autoSaveAutoPasteConfig()
			setAPStatus("Stopped")
			setAPProg("-")
			local cp = pasteCheckpoint
			if type(cp) == "table" and cp.house_id then
				setAutoPasteBoard(cp.house_id, "partial", "Stopped during " .. tostring(cp.state or "paste"))
			end
			Rayfield:Notify({ Title = "Auto Paste", Content = "Stopped", Duration = 3 })
		end,
	})

	refreshFQFileList()

	local selectedHouseKinds = {}
	local selectedHouseId = nil
	local autoBuy = false
	local buyAmount = 1

	local houseList = {}
	local houseMap = {}

	for _, data in pairs(HouseDB) do
		if data.is_for_sale then
			table.insert(houseList, data.name)
			houseMap[data.name] = data.kind
		end
	end

	table.sort(houseList)

	BuyerTab:CreateDropdown({
		Name = "Select House To Buy",
		Options = houseList,
		MultipleOptions = true,
		Flag = "BuyerHouseKinds",
		Callback = function(opt)
			table.clear(selectedHouseKinds)
			if typeof(opt) == "table" then
				for _, v in ipairs(opt) do
					if houseMap[v] then
						table.insert(selectedHouseKinds, houseMap[v])
					end
				end
			else
				if houseMap[opt] then
					table.insert(selectedHouseKinds, houseMap[opt])
				end
			end
		end,
	})

	BuyerTab:CreateInput({
		Name = "Amount of Houses to Buy",
		PlaceholderText = "Enter number...",
		RemoveTextAfterFocusLost = false,
		Callback = function(t)
			local n = tonumber(t)
			if n and n > 0 then
				buyAmount = math.clamp(math.floor(n), 1, 100)
				Rayfield:Notify({ Title = "Auto Buy", Content = "Set to " .. buyAmount, Duration = 3 })
			end
		end,
	})

	local function captureOwnedHouseIds()
		local ids = {}
		for _, house in pairs(ClientData.get("house_manager") or {}) do
			ids[house.house_id] = true
		end
		return ids
	end

	local function getOwnedHouseById(id)
		for _, house in pairs(ClientData.get("house_manager") or {}) do
			if house.house_id == id then return house end
		end
		return nil
	end

	local function waitUntilHouseGone(id, timeout, shouldContinue)
		local started = tick()
		while true do
			if shouldContinue and not shouldContinue() then
				return false, "cancelled"
			end

			if not getOwnedHouseById(id) then
				return true
			end

			if timeout and timeout > 0 and tick() - started >= timeout then
				return false, "timeout"
			end

			task.wait(0.5)
		end
	end

		-- Pawify-inspired rename queue:
		-- * one rename request at a time, spaced 13 seconds apart;
		-- * reserve sequential names immediately so rapid purchases cannot collide;
		-- * wait 25 seconds after a pass, then re-check and retry masked names up to 3 rounds.
		local renameQueue = {}
		local renameWanted = {}
		local renameRunning = false
		local renameLastAt = -math.huge
		local renameNextNumber = nil
		local RENAME_GAP = 13
		local RENAME_VERIFY_WAIT = 25
		local RENAME_RETRY_ROUNDS = 3

		local function getNextKaliremNumber()
			if renameNextNumber ~= nil then
				return renameNextNumber
			end

			local highest = 0
			for _, house in pairs(ClientData.get("house_manager") or {}) do
				local n = tonumber(string.match(tostring(house.name or ""), "^Kalirem (%d+)$")) or 0
				if n > highest then highest = n end
			end
			renameNextNumber = highest
			return highest
		end

		local function enqueueHouseRename(houseId, name)
			renameWanted[houseId] = name
			-- Prevent duplicate queue entries for the same house.
			for _, entry in ipairs(renameQueue) do
				if entry.houseId == houseId then
					entry.name = name
					return
				end
			end
			table.insert(renameQueue, { houseId = houseId, name = name })
		end

		local function runRenameQueue()
			if renameRunning then return end
			renameRunning = true

			task.spawn(function()
				while #renameQueue > 0 do
					local entry = table.remove(renameQueue, 1)
					local waitForGap = RENAME_GAP - (os.clock() - renameLastAt)
					if waitForGap > 0 then
						task.wait(waitForGap)
					end

					local current = getOwnedHouseById(entry.houseId)
					if current then
						local ok, err = pcall(function()
							Router.get("HousingAPI/RenameHouse"):FireServer(entry.houseId, entry.name)
						end)
						renameLastAt = os.clock()
						if ok then
							print("[Cubix] Rename queued:", tostring(entry.houseId), entry.name)
						else
							warn("[Cubix] Rename request failed:", tostring(entry.houseId), tostring(err))
						end
					else
						warn("[Cubix] Skipped rename; house is no longer owned:", tostring(entry.houseId))
					end
				end

				-- Pawify's delayed verification avoids treating the immediate cached
				-- name as final; Roblox may later replace a throttled name with #####.
				task.wait(RENAME_VERIFY_WAIT)
				for round = 1, RENAME_RETRY_ROUNDS do
					local bad = {}
					for _, house in pairs(ClientData.get("house_manager") or {}) do
						local wanted = renameWanted[house.house_id]
						if wanted and house.name ~= wanted then
							table.insert(bad, house.house_id)
						end
					end

					if #bad == 0 then
						print("[Cubix] All queued house names verified.")
						break
					end

					if round == RENAME_RETRY_ROUNDS then
						warn("[Cubix] Rename verification ended with", #bad, "house(s) still masked or incorrect.")
						break
					end

					warn("[Cubix] Rename verification round", round, "retrying", #bad, "house(s).")
					for _, houseId in ipairs(bad) do
						enqueueHouseRename(houseId, renameWanted[houseId])
					end

					while #renameQueue > 0 do
						local entry = table.remove(renameQueue, 1)
						local waitForGap = RENAME_GAP - (os.clock() - renameLastAt)
						if waitForGap > 0 then task.wait(waitForGap) end

						if getOwnedHouseById(entry.houseId) then
							local ok, err = pcall(function()
								Router.get("HousingAPI/RenameHouse"):FireServer(entry.houseId, entry.name)
							end)
							renameLastAt = os.clock()
							if not ok then
								warn("[Cubix] Rename retry failed:", tostring(entry.houseId), tostring(err))
							end
						end
					end
					task.wait(RENAME_VERIFY_WAIT)
				end

				renameRunning = false
				-- A purchase may have queued another rename as verification ended.
				if #renameQueue > 0 then
					runRenameQueue()
				end
			end)
		end

		local function autoRenameNewHouse(before, timeout)
			timeout = timeout or 8
			local started = tick()
			local newHouses = {}
			repeat
				table.clear(newHouses)
				for _, house in pairs(ClientData.get("house_manager") or {}) do
					if house.house_id and not before[house.house_id] then
						table.insert(newHouses, house)
					end
				end
				if #newHouses > 0 then break end
				task.wait(0.4)
			until tick() - started >= timeout

			if #newHouses == 0 then return 0 end

			-- Stable ordering makes multi-house purchases receive predictable numbers.
			table.sort(newHouses, function(a, b)
				return tostring(a.house_id) < tostring(b.house_id)
			end)

			getNextKaliremNumber()
			for _, house in ipairs(newHouses) do
				-- Only purchase-confirmed new house IDs bypass old completion records.
				markFreshPurchase(house.house_id)
				if autoPasteRunning and autoPasteSource == "filequeue" then
					pendingAutoPasteRenameIds[tostring(house.house_id)] = house.house_id
				else
					renameNextNumber += 1
					local newName = "Kalirem " .. tostring(renameNextNumber)
					enqueueHouseRename(house.house_id, newName)
					Rayfield:Notify({ Title = "Rename queued", Content = newName, Duration = 2 })
				end
			end

			if not (autoPasteRunning and autoPasteSource == "filequeue") then runRenameQueue() end
			return #newHouses
		end

	finalizeAutoPasteHouseRename = function(houseId)
			local key = tostring(houseId)
			if not pendingAutoPasteRenameIds[key] then return false end
			pendingAutoPasteRenameIds[key] = nil
			getNextKaliremNumber()
			renameNextNumber += 1
			local newName = "Kalirem " .. tostring(renameNextNumber)
			enqueueHouseRename(houseId, newName)
			runRenameQueue()
			Rayfield:Notify({Title = "Rename queued", Content = newName .. " (after paste)", Duration = 2})
			return true
		end

	local function buyOneHouse(kind)
		local before = captureOwnedHouseIds()
		local invokeOk, invokeResult = pcall(function()
			return Router.get("HousingAPI/BuyHouseWithAddons")
				:InvokeServer(kind, {}, Color3.fromRGB(255, 182, 193))
		end)
		if not invokeOk then
			Rayfield:Notify({ Title = "Auto Buy", Content = "Failed " .. tostring(kind) .. ": " .. tostring(invokeResult), Duration = 4 })
			return false
		end

		local renamed = autoRenameNewHouse(before, 8)
		if renamed <= 0 then
			Rayfield:Notify({ Title = "Auto Buy", Content = "Purchase was not confirmed for " .. tostring(kind), Duration = 4 })
			return false
		end
		Rayfield:Notify({ Title = "Auto Buy", Content = "Bought " .. tostring(kind) .. " 🏠", Duration = 2 })
		return true
	end

	local function buyHouse()
		if #selectedHouseKinds == 0 then
			Rayfield:Notify({ Title = "Auto Buy", Content = "No house selected ❌", Duration = 3 })
			return false
		end
		local allSucceeded = true
		for _, kind in ipairs(selectedHouseKinds) do
			if not buyOneHouse(kind) then allSucceeded = false end
			task.wait(0.5)
		end
		refreshOwnedHouses()
		return allSucceeded
	end

	autoBuyQueuedHouses = function()
		if not autoBuyQueuedEnabled or #fileQueue == 0 or autoBuyQueuedRunning then
			return
		end

		autoBuyQueuedRunning = true

		task.spawn(function()
			local ok, err = pcall(function()
				local required = {}

				for _, entry in ipairs(fileQueue) do
					local houseType = getFileHouseType(entry.houseData)

					if houseType == "Tiny Home" then
						houseType = "micro_2023"
					end

					local buyKind = nil

					for dbKind, data in pairs(HouseDB) do
						if type(data) ~= "table" then
							continue
						end

						if data.is_for_sale ~= true then
							continue
						end

						local candidates = {
							data.kind,
							dbKind,
							data.building_type,
							data.type,
							data.name,
						}

						for _, candidate in ipairs(candidates) do
							if candidate and (
									string.lower(tostring(candidate))
									== string.lower(tostring(houseType))
									or isExactSameHouseType(houseType, candidate)
								) then
								buyKind = data.kind or dbKind
								break
							end
						end

						if buyKind then
							break
						end
					end

					if buyKind then
						required[buyKind] = (required[buyKind] or 0) + 1
					else
						Rayfield:Notify({
							Title = "Auto Buy",
							Content = "Could not find purchasable house for: "
								.. tostring(houseType),
							Duration = 4,
						})
					end
				end

				local totalRequired = 0

				for _, amount in pairs(required) do
					totalRequired += amount
				end

				if totalRequired == 0 then
					return
				end

				local boughtTotal = 0

				for kind, needed in pairs(required) do
					if not autoBuyQueuedEnabled then
						return
					end

					for i = 1, needed do
						if not autoBuyQueuedEnabled then
							return
						end

						local before = {}

						for _, house in pairs(ClientData.get("house_manager") or {}) do
							before[house.house_id] = true
						end

						local success, buyError = pcall(function()
							Router.get("HousingAPI/BuyHouseWithAddons")
								:InvokeServer(
									kind,
									{},
									Color3.fromRGB(255, 182, 193)
								)
						end)

						if success then
							local renamed = autoRenameNewHouse(before, 8)
							if renamed > 0 then
								boughtTotal += 1
								Rayfield:Notify({
									Title = "Auto Buy",
									Content = "Bought queued " ..
										tostring(kind) ..
										" (" .. i .. "/" .. needed .. ")\nTotal: " .. boughtTotal .. "/" .. totalRequired,
									Duration = 2,
								})
							else
								Rayfield:Notify({
									Title = "Auto Buy",
									Content = "Purchase was not confirmed for " ..
										tostring(kind),
									Duration = 4
								})
								break
							end
						else
							Rayfield:Notify({
								Title = "Auto Buy",
								Content =
									"Failed to buy "
									.. tostring(kind)
									.. " ❌"
									.. "\n"
									.. tostring(buyError or ""),
								Duration = 4,
							})

							break
						end

						task.wait(0.5)
					end
				end

				Rayfield:Notify({
					Title = "Auto Buy",
					Content =
						"Finished buying queued houses 🏠"
						.. "\nBought: "
						.. boughtTotal
						.. "/"
						.. totalRequired,
					Duration = 5,
				})
			end)

			autoBuyQueuedRunning = false

			autoBuyQueuedEnabled = false
			if autoBuyQueuedToggle then
				pcall(function() autoBuyQueuedToggle:Set(false) end)
			end
			autoSaveAutoPasteConfig()

			if not ok then
				warn("Queued house auto-buy failed: " .. tostring(err))
			end
		end)
	end

	ownedDropdown = BuyerTab:CreateDropdown({
		Name = "Select Owned House to Sell",
		Options = ownedHouseList,
		CurrentOption = {},
		MultipleOptions = false,
		Flag = "BuyerOwnedHouse",
		Callback = function(opt)
			local name = (typeof(opt) == "table") and opt[1] or opt
			selectedHouseId = ownedHouseMap[name] or nil
		end,
	})

	BuyerTab:CreateButton({
		Name = "Sell Selected House",
		Callback = function()
			if not selectedHouseId then
				return Rayfield:Notify({ Title = "Sell", Content = "No house selected ❌", Duration = 3 })
			end
			local sellingId = selectedHouseId
			local ok, err = pcall(function()
				return Router.get("HousingAPI/SellHouse"):InvokeServer(sellingId)
			end)
			if not ok then
				return Rayfield:Notify({ Title = "Sell", Content = "Sell request failed: " .. tostring(err), Duration = 4 })
			end
			if waitUntilHouseGone(sellingId, 8) then
				selectedHouseId = nil
				refreshOwnedHouses()
				Rayfield:Notify({ Title = "Sell", Content = "House sold ✔", Duration = 3 })
			else
				Rayfield:Notify({ Title = "Sell", Content = "Sell was not confirmed by inventory", Duration = 4 })
			end
		end,
	})

	BuyerTab:CreateButton({
		Name = "Buy Selected House (One-Time)",
		Callback = function()
			buyHouse()
		end,
	})

	local autoBuyToggle
	autoBuyToggle = BuyerTab:CreateToggle({
		Name = "Auto Buy",
		Callback = function(v)
			autoBuy = v
			if v then
				if #selectedHouseKinds == 0 then
					autoBuy = false
					pcall(function() autoBuyToggle:Set(false) end)
					return Rayfield:Notify({ Title = "Auto Buy", Content = "No house selected ❌", Duration = 3 })
				end
				task.spawn(function()
					for index = 1, buyAmount do
						if not autoBuy then break end
						local kind = selectedHouseKinds[((index - 1) % #selectedHouseKinds) + 1]
						buyOneHouse(kind)
						task.wait(0.5)
					end
					autoBuy = false
					refreshOwnedHouses()
					pcall(function() autoBuyToggle:Set(false) end)
				end)
			end
		end,
	})

	local tradingRunning = false
	local tradeSelections = {}
	local lastTradeCount = -1

	local tradeApplying = false

	tradeDropdown = TradeTab:CreateDropdown({
		Name = "Select Houses To Trade",
		Options = ownedHouseList,
		CurrentOption = {},
		MultipleOptions = true,
		Flag = "TradeHouseTargets",
		Callback = function(opts)
			if tradeApplying then return end
			table.clear(tradeSelections)
			for _, name in ipairs(opts or {}) do
				local id = ownedHouseMap[name]
				if id then tradeSelections[id] = name end
			end
			local selectedCount = 0
			for _ in pairs(tradeSelections) do selectedCount += 1 end
			if selectedCount ~= lastTradeCount then
				lastTradeCount = selectedCount
				Rayfield:Notify({ Title = "Trading", Content = selectedCount .. " houses selected" })
			end
		end,
	})

	-- Make the dropdown show exactly what is still queued (drops traded / sold / failed houses)
	syncTradeDropdown = function()
		if not tradeDropdown then return end
		local names = {}
		for id in pairs(tradeSelections) do
			local label = ownedHouseLabelById[id]
			if label then
				tradeSelections[id] = label
				table.insert(names, label)
			else
				tradeSelections[id] = nil
			end
		end
		table.sort(names)
		lastTradeCount = #names
		tradeApplying = true
		pcall(function() tradeDropdown:Set(names) end)
		tradeApplying = false
	end

	local function removeTradeSelection(id)
		tradeSelections[id] = nil
		syncTradeDropdown()
	end

	local function processTrade()
		if tradingRunning then return end
		tradingRunning = true

		Rayfield:Notify({
			Title = "Trading",
			Content = "Started dynamic queue",
			Duration = 3
		})

		task.spawn(function()
			while tradingRunning do
				refreshOwnedHouses()

				local currentQueue = {}

				for id, _ in pairs(tradeSelections) do
					table.insert(currentQueue, id)
				end

				if #currentQueue == 0 then
					Rayfield:Notify({
						Title = "Trading",
						Content = "Queue finished ✅",
						Duration = 3
					})
					break
				end

				if not tradingRunning then break end
				local id = currentQueue[1]
				local name = tradeSelections[id]
				if not name then
					task.wait()
					continue
				end

				Rayfield:Notify({
					Title = "Trading",
					Content = "Spawning " .. name,
					Duration = 3
				})

				local spawnSuccess = pcall(function()
					Router.get("HousingAPI/SpawnHouse"):FireServer(id)
				end)

				if not spawnSuccess then
					Rayfield:Notify({ Title = "Trading", Content = "Failed to spawn " .. name .. " ❌; skipped", Duration = 4 })
					removeTradeSelection(id)
					task.wait(1)
					continue
				end

				task.wait(5)

				Rayfield:Notify({
					Title = "Trading",
					Content = "Listing " .. name,
					Duration = 3
				})

				local listSuccess = pcall(function()
					Router.get("HousingAPI/ListHouse"):InvokeServer(id)
				end)

				if not listSuccess then
					Rayfield:Notify({ Title = "Trading", Content = "Failed to list " .. name .. " ❌; skipped", Duration = 4 })
					removeTradeSelection(id)
					task.wait(1)
					continue
				end

				if waitUntilHouseGone(id, 300, function() return tradingRunning end) then
					Rayfield:Notify({
						Title = "Trading",
						Content = name .. " traded ✔",
						Duration = 3
					})

					removeTradeSelection(id)
				else
					Rayfield:Notify({ Title = "Trading", Content = name .. " timeout ❌; removed from queue", Duration = 4 })
					removeTradeSelection(id)
				end

				task.wait(1)
			end

			tradingRunning = false
		end)
	end

	local function isKaliremHouseName(name)
		local lowered = string.lower(tostring(name or ""))

		return lowered:match("^%s*kalirem") ~= nil
	end

	local autoTradeLoopRunning = false
	local autoTradeLoopToken = 0
	local autoTradeWaitingNoticeShown = false
	local autoTradeToggle

	local function getKaliremTradeHouses()
		local manager = {}
		pcall(function()
			manager = ClientData.get("house_manager") or {}
		end)

		local matches = {}
		for _, house in pairs(manager) do
			local houseName = tostring(house.name or "")
			if house.house_id and isKaliremHouseName(houseName) then
				table.insert(matches, {
					id = house.house_id,
					name = houseName,
				})
			end
		end

		table.sort(matches, function(a, b)
			local aNum = tonumber(a.name:match("[Kk][Aa][Ll][Ii][Rr][Ee][Mm]%s*(%d+)"))
			local bNum = tonumber(b.name:match("[Kk][Aa][Ll][Ii][Rr][Ee][Mm]%s*(%d+)"))
			if aNum and bNum and aNum ~= bNum then
				return aNum < bNum
			elseif aNum and not bNum then
				return true
			elseif bNum and not aNum then
				return false
			end

			local aName = string.lower(a.name)
			local bName = string.lower(b.name)
			if aName ~= bName then
				return aName < bName
			end
			return tostring(a.id) < tostring(b.id)
		end)

		return matches
	end

	local function refreshKaliremTradeSelections()
		return #getKaliremTradeHouses()
	end

	queueKaliremHouses = function()
		return refreshKaliremTradeSelections()
	end

	processAutoList = function()
		if autoTradeLoopRunning then return end

		autoTradeLoopToken += 1
		local myLoopToken = autoTradeLoopToken
		autoTradeLoopRunning = true
		autoTradeWaitingNoticeShown = false

		task.spawn(function()
			local tradedAnyThisRun = false

			local function autoTradeStillEnabled()
				return autoTradeLoopRunning
					and autoListAfterPaste
					and autoTradeLoopToken == myLoopToken
			end

			while autoTradeStillEnabled() do
				if autoPasteRunning then
					task.wait(0.5)
					continue
				end

				local matches = getKaliremTradeHouses()

				if #matches == 0 then
					if tradedAnyThisRun then
						Rayfield:Notify({
							Title = "Auto Trade",
							Content = "All Kalirem houses were traded - Auto Trade disabled",
							Duration = 4,
						})

						if autoTradeToggle then
							pcall(function() autoTradeToggle:Set(false) end)
						else
							autoListAfterPaste = false
							autoTradeLoopToken += 1
							autoTradeLoopRunning = false
						end
						break
					end

					if not autoTradeWaitingNoticeShown then
						autoTradeWaitingNoticeShown = true
						Rayfield:Notify({
							Title = "Auto Trade",
							Content = "Waiting for a Kalirem house...",
							Duration = 3,
						})
					end
					task.wait(1)
					continue
				end

				autoTradeWaitingNoticeShown = false
				local entry = matches[1]
				local entryId = entry.id
				local entryName = entry.name

				local currentHouse = getOwnedHouseById(entryId)
				if not currentHouse or not isKaliremHouseName(currentHouse.name) then
					task.wait(0.25)
					continue
				end

				Rayfield:Notify({
					Title = "Auto Trade",
					Content = "Spawning " .. entryName,
					Duration = 3,
				})

				local spawned = false
				while autoTradeStillEnabled() and not spawned do
					currentHouse = getOwnedHouseById(entryId)
					if not currentHouse or not isKaliremHouseName(currentHouse.name) then
						break
					end

					spawned = pcall(function()
						Router.get("HousingAPI/SpawnHouse"):FireServer(entryId)
					end)

					if not spawned then
						task.wait(1)
					end
				end

				if not autoTradeStillEnabled() then break end

				currentHouse = getOwnedHouseById(entryId)
				if not currentHouse or not isKaliremHouseName(currentHouse.name) then
					task.wait(0.25)
					continue
				end

				task.wait(4)

				if not autoTradeStillEnabled() then break end
				currentHouse = getOwnedHouseById(entryId)
				if not currentHouse or not isKaliremHouseName(currentHouse.name) then
					continue
				end

				Rayfield:Notify({
					Title = "Auto Trade",
					Content = "Listing " .. entryName .. " and waiting for trade...",
					Duration = 4,
				})

				local lastListAttempt = 0
				while autoTradeStillEnabled() do
					currentHouse = getOwnedHouseById(entryId)
					if not currentHouse then
						tradedAnyThisRun = true
						Rayfield:Notify({
							Title = "Auto Trade",
							Content = entryName .. " traded ✔",
							Duration = 3,
						})

						pcall(refreshOwnedHouses)
						break
					end

					if not isKaliremHouseName(currentHouse.name) then
						break
					end

					if tick() - lastListAttempt >= 4 then
						if not autoTradeStillEnabled() then break end

						lastListAttempt = tick()
						pcall(function()
							if not autoTradeStillEnabled() then return end
							Router.get("HousingAPI/ListHouse"):InvokeServer(entryId)

							if not autoTradeStillEnabled() then
								pcall(function()
									Router.get("HousingAPI/UnlistHouse"):InvokeServer()
								end)
							end
						end)
					end

					task.wait(0.5)
				end

				task.wait(0.5)
			end

			if autoTradeLoopToken == myLoopToken then
				autoTradeLoopRunning = false
				autoTradeWaitingNoticeShown = false
			end
		end)
	end

	autoTradeToggle = AutoPasteTab:CreateToggle({
		Name = "Auto Trade",
		CurrentValue = false,
		Callback = function(value)
			autoListAfterPaste = value

			if value then
				local selectedCount = queueKaliremHouses()

				if selectedCount > 0 then
					Rayfield:Notify({
						Title = "Auto Trade",
						Content = "Loop started - found " .. selectedCount .. " Kalirem house(s)",
						Duration = 3,
					})
				else
					Rayfield:Notify({
						Title = "Auto Trade",
						Content = "Loop started - waiting for a Kalirem house",
						Duration = 3,
					})
				end

				processAutoList()
			else
				autoTradeLoopToken += 1
				autoTradeLoopRunning = false
				autoTradeWaitingNoticeShown = false

				local offToken = autoTradeLoopToken
				local function ensureAutoTradeUnlisted()
					if autoListAfterPaste or autoTradeLoopToken ~= offToken then return end
					pcall(function()
						Router.get("HousingAPI/UnlistHouse"):InvokeServer()
					end)
				end

				ensureAutoTradeUnlisted()
				task.delay(0.35, ensureAutoTradeUnlisted)
				task.delay(1.0, ensureAutoTradeUnlisted)
			end
		end,
	})

	TradeTab:CreateButton({ Name = "Start Trading Queue", Callback = processTrade })

	TradeTab:CreateButton({
		Name = "Clear Queue",
		Callback = function()
			tradingRunning = false
			table.clear(tradeSelections)
			lastTradeCount = 0
			pcall(function()
				if tradeDropdown then
					tradeDropdown:Refresh(ownedHouseList, true)
				end
			end)
			syncTradeDropdown()
			Rayfield:Notify({ Title = "Trading", Content = "Queue cleared & stopped 🛑" })
		end,
	})

	local function countfurnitures(t)
		local c = 0
		for _ in pairs(t or {}) do c += 1 end
		return c
	end

	local function counttextures(textures)
		local c = 0
		for _, v in pairs(textures or {}) do
			if v.walls then c += 1 end
			if v.floors then c += 1 end
		end
		return c
	end


	local function deepCopy(tbl)
		if type(tbl) ~= "table" then return tbl end
		local t = {}
		for k, v in pairs(tbl) do t[k] = deepCopy(v) end
		return t
	end

	Tab:CreateLabel(
		"If you are using glitch houses, use the slow paste. And if you are using normal houses, use the fast paste. If you use it on higher builds expect lagging or crashing.",
		"info"
	)
	Tab:CreateLabel("Do not Touch", "info")

	Pastetextures = Tab:CreateToggle({
		Name = "Paste textures",
		CurrentValue = true,
		Flag = "Pastetextures",
		Callback = function(_) end,
	})
	IgnoreTypeCheck = Tab:CreateToggle({
		Name = "Ignore House Type",
		CurrentValue = false,
		Flag = "IgnoreType",
		Callback = function(_) end,
	})

	Tab:CreateSection("Slow Paste Settings")
	local batch_size = 10
	local delay_seconds = 1

	Tab:CreateInput({
		Name = "Batch Size (items per batch)",
		PlaceholderText = "10",
		RemoveTextAfterFocusLost = false,
		CurrentValue = "10",
		Flag = "SlowBatchSize",
		Callback = function(value)
			batch_size = math.clamp(math.floor(tonumber(value) or 10), 1, 100)
		end,
	})

	Tab:CreateInput({
		Name = "Delay (seconds between batches)",
		PlaceholderText = "1",
		RemoveTextAfterFocusLost = false,
		CurrentValue = "1",
		Flag = "SlowDelaySeconds",
		Callback = function(value)
			delay_seconds = math.clamp(tonumber(value) or 1, 0.05, 10)
		end,
	})

	Tab:CreateSection("Main Function")

	local function canbuyfurniture(kind)
		local db_entry = furnituresdb[kind]
		if not db_entry or not db_entry.cost or db_entry.off_sale then
			return false, false
		end
		local success, player_data = pcall(function()
			return cd.get_data()[plr.Name]
		end)
		if not success or not player_data or tonumber(player_data.money) == nil then
			return false, true
		end
		return db_entry.cost <= tonumber(player_data.money), true
	end

	local function getPlayerMoney()
		local ok, playerData = pcall(function() return cd.get_data()[plr.Name] end)
		if not ok or not playerData then return nil end
		return tonumber(playerData.money) or 0
	end

	local function getFurnitureRequestsCost(requests)
		local total = 0
		for _, request in ipairs(requests or {}) do
			local db = furnituresdb[request.kind]
			if db and db.cost then total += db.cost end
		end
		return total
	end

	local function canAffordFurnitureRequests(requests)
		local money = getPlayerMoney()
		if money == nil then return false, 0, 0 end
		local cost = getFurnitureRequestsCost(requests)
		return money >= cost, cost, money
	end

	local function notifyUnavailableFurniture(items)
		if #items == 0 then return end
		local names = {}
		for _, kind in ipairs(items) do
			if not table.find(names, kind) then
				table.insert(names, kind)
			end
		end
		local content = "Skipped " ..
			#items ..
			" unavailable furniture item(s). Auto Paste will continue and remove the completed house from the queue."
		if #names <= 3 then
			content = content .. "\n" .. table.concat(names, ", ")
		else
			content = content .. "\n" .. names[1] .. ", " .. names[2] .. ", " .. names[3] .. ", ..."
		end
		Rayfield:Notify({
			Title = "Unavailable Furniture",
			Content = content,
			Duration = 8,
		})
	end

	local function textureexists(room, texturetype, texture)
		if texture == "tile" then return true end
		local success, textures = pcall(function()
			return cd.get("house_interior").textures
		end)
		if not success or not textures then return false end
		for i, v in pairs(textures) do
			if i == room and v[texturetype] == texture then return true end
		end
		return false
	end

	local function buytexturewithretry(room, texturetype, texture, tries, safetyCheck)
		tries = tries or 0
		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if textureexists(room, texturetype, texture) then return true end
		if tries >= 10 then
			warn("Failed to buy texture:", texture)
			return false
		end
		local ok = pcall(function()
			router.get("HousingAPI/BuyTexture"):FireServer(room, texturetype, texture)
		end)
		if not ok then return false end
		task.wait(0.2)
		return textureexists(room, texturetype, texture) or
			buytexturewithretry(room, texturetype, texture, tries + 1, safetyCheck)
	end

	local max_retries = 3

	local function applyRequestedOutfits(requests, safetyCheck)
		if type(requests) ~= "table" then return true end

		local outfitRequests = {}
		for _, request in ipairs(requests) do
			local properties = request.properties or {}
			if properties.outfit ~= nil then
				table.insert(outfitRequests, request)
			end
		end
		if #outfitRequests == 0 then return true end

		local character = plr.Character
		if not character then
			local ok, result = pcall(function()
				return plr.CharacterAdded:Wait()
			end)
			if ok then character = result end
		end

		local usedFurniture = {}
		local applied = 0

		for requestIndex, request in ipairs(outfitRequests) do
			if stopFlag or (safetyCheck and not safetyCheck()) then return false end

			local properties = request.properties or {}
			local matchedId = nil
			local matchedDistance = math.huge

			local lookupStarted = tick()
			repeat
				if stopFlag or (safetyCheck and not safetyCheck()) then return false end
				local success, interior = pcall(function()
					return cd.get("house_interior")
				end)

				if success and interior and interior.furniture then
					local fallbackId = nil
					for furnitureId, furniture in pairs(interior.furniture) do
						if not usedFurniture[furnitureId] and furniture.id == request.kind then
							fallbackId = fallbackId or furnitureId
							local distance = math.huge
							if typeof(furniture.cframe) == "CFrame" and typeof(properties.cframe) == "CFrame" then
								distance = (furniture.cframe.Position - properties.cframe.Position).Magnitude
							end
							if distance < matchedDistance then
								matchedDistance = distance
								matchedId = furnitureId
							end
						end
					end

					if not matchedId then matchedId = fallbackId end
				end

				if not matchedId then task.wait(0.25) end
			until matchedId or tick() - lookupStarted >= 5

			if not matchedId then
				warn("[Cubix Outfit] Could not find pasted mannequin for", request.kind, "request", requestIndex)
			else
				usedFurniture[matchedId] = true
				local saved = false
				local lastErr = nil

				for attempt = 1, 3 do
					if stopFlag or (safetyCheck and not safetyCheck()) then return false end

					local editOk, editResult = pcall(function()
						return router.get("AvatarAPI/StartEditingMannequin"):InvokeServer(properties.outfit)
					end)
					if not editOk then
						lastErr = "StartEditingMannequin: " .. tostring(editResult)
					else
						task.wait(0.2)
						if stopFlag or (safetyCheck and not safetyCheck()) then return false end
						local saveOk, saveResult = pcall(function()
							return router.get("HousingAPI/ActivateFurniture"):InvokeServer(
								plr,
								matchedId,
								"UseBlock",
								{ save_outfit = true, outfit_name = properties.outfit_name or "Outfit" },
								character or plr.Character
							)
						end)
						if saveOk then
							saved = true
							break
						else
							lastErr = "ActivateFurniture: " .. tostring(saveResult)
						end
					end

					task.wait(0.35)
				end

				if saved then
					applied += 1
				else
					warn("[Cubix Outfit] Failed to apply outfit to", request.kind, "-", tostring(lastErr))
				end
			end
		end

		if applied < #outfitRequests then
			Rayfield:Notify({
				Title = "Outfits",
				Content = "Applied " ..
					applied .. "/" .. #outfitRequests .. " mannequin outfit(s). Check console for failed ones.",
				Duration = 5,
			})
		end

		return applied == #outfitRequests
	end

	local function placeFurnitures(furnList, isFix, safetyCheck)
		local totalfurnitures = #furnList
		if totalfurnitures == 0 then return true end
		updateprog("0/" .. totalfurnitures)

		local batches, currentBatch = {}, {}
		for _, item in ipairs(furnList) do
			table.insert(currentBatch, item)
			if #currentBatch >= batch_size then
				table.insert(batches, currentBatch)
				currentBatch = {}
			end
		end
		if #currentBatch > 0 then table.insert(batches, currentBatch) end

		local placed = 0
		local allSuccessful = true
		updatestatus(isFix and "Fixing Missing Items" or "Pasting Furniture (Slow)")

		for batchIndex, batch in ipairs(batches) do
			if stopFlag or (safetyCheck and not safetyCheck()) then return false end
			for _, item in ipairs(batch) do
				updateitem((isFix and "Fixing: " or "Placing: ") .. (item.kind or "Unknown"))
				local normalized = {}
				for colorIndex, color in pairs((item.properties and item.properties.colors) or {}) do
					if typeof(color) == "Color3" then
						normalized[tonumber(colorIndex) or colorIndex] = color
					elseif type(color) == "table" then
						normalized[tonumber(colorIndex) or colorIndex] = Color3.new(color[1] or color.R or color.r or 1,
							color[2] or color.G or color.g or 1, color[3] or color.B or color.b or 1)
					end
				end
				item.properties.colors = normalized
			end

			local beforeOk, beforeCount = pcall(function() return countfurnitures(cd.get("house_interior").furniture) end)
			if not beforeOk then return false end

			if stopFlag or (safetyCheck and not safetyCheck()) then return false end
			local invokeOk, invokeErr = pcall(function()
				return router.get("HousingAPI/BuyFurnitures"):InvokeServer(batch)
			end)
			if not invokeOk then
				allSuccessful = false
				warn("Furniture batch invoke failed:", invokeErr)
			else
				local confirmed = false
				local started = tick()
				while tick() - started < math.max(4, delay_seconds + 3) do
					if stopFlag or (safetyCheck and not safetyCheck()) then return false end
					local afterOk, afterCount = pcall(function()
						return countfurnitures(cd.get("house_interior")
							.furniture)
					end)
					if afterOk and afterCount - beforeCount >= #batch then
						confirmed = true
						break
					end
					task.wait(0.4)
				end
				if confirmed then
					placed += #batch
				else
					allSuccessful = false
					Rayfield:Notify({
						Title = "Warning",
						Content = "Batch " ..
							batchIndex .. " was not fully confirmed. It will not be resent to avoid duplicates.",
						Duration = 6,
						Image =
						"circle-alert"
					})
				end
			end
			updateprog(placed .. "/" .. totalfurnitures)
			task.wait(delay_seconds)
		end
		return allSuccessful
	end

	Tab:CreateButton({
		Name = "Scan house",
		Callback = function()
			local success, house = pcall(function()
				return cd.get("house_interior")
			end)
			if not success or not house or house.player == nil then
				Rayfield:Notify({
					Title = "Error",
					Content = "You need to enter a house to copy",
					Duration = 3,
					Image = "circle-alert",
				})
				return
			end
			updatestatus("Scanning")
			savedhouse = deepCopy(house)
			if savedhouse.furniture then
				for _, v in pairs(savedhouse.furniture) do
					if v.creator then v.creator = nil end
				end
			end
			local furniturecost = 0
			for _, v in pairs(savedhouse.furniture or {}) do
				local db_entry = furnituresdb[v.id]
				if db_entry and db_entry.cost then furniturecost += db_entry.cost end
			end
			local texturecost = 0
			for _, v in pairs(savedhouse.textures or {}) do
				if v.walls and texturesdb.walls[v.walls] and texturesdb.walls[v.walls].cost then
					texturecost += texturesdb.walls[v.walls].cost
				end
				if v.floors and texturesdb.floors[v.floors] and texturesdb.floors[v.floors].cost then
					texturecost += texturesdb.floors[v.floors].cost
				end
			end
			local t_count = counttextures(savedhouse.textures)
			local amb = savedhouse.ambiance and "Yes" or "No"
			local typ = "-"
			pcall(function() typ = savedhouse.building_type or "-" end)
			task.spawn(setscaninfo, countfurnitures(savedhouse.furniture), furniturecost, t_count, texturecost, amb, typ)
			Rayfield:Notify({ Title = "Success", Content = "Scanned house", Duration = 3, Image = "circle-check" })
			updatestatus("Idle")
		end,
	})

	Tab:CreateButton({
		Name = "Sell All Furnitures",
		Callback = function()
			stopFlag = false
			updatestatus("Clearing House")
			local cleared, err = clearCurrentHouseFurniture(15)
			if cleared then
				Rayfield:Notify({
					Title = "Success",
					Content = "House cleared successfully!",
					Duration = 3,
					Image =
					"circle-check"
				})
			else
				Rayfield:Notify({
					Title = "Error",
					Content = "House clear failed: " .. tostring(err),
					Duration = 4,
					Image =
					"circle-alert"
				})
			end
			updatestatus("Idle")
		end,
	})

	Tab:CreateSection("Paste Functions")

	pastehousefast = function(houseData, safetyCheck)
		local houseToPaste = houseData or savedhouse
		if not houseToPaste or not houseToPaste.furniture then
			Rayfield:Notify({ Title = "Error", Content = "No house has been saved", Duration = 3, Image = "circle-alert" })
			return false
		end
		Rayfield:Notify({ Title = "Loading", Content = "Pasting furnitures...", Duration = 3, Image = "loader" })
		updatestatus("Pasting Furniture")

		local validFurniture = {}
		local totalfurnitures = 0
		for i, v in pairs(houseToPaste.furniture) do
			if v.id == "lures_2023_cozy_home_lure" then
				warn("[SKIP] Skipping lure item:", v.id)
				continue
			end
			if type(v.cframe) == "table" then
				local ok, cf = pcall(function() return CFrame.new(table.unpack(v.cframe)) end)
				if ok and cf then
					v.cframe = cf
				else
					warn("[SKIP] Could not convert cframe for:", v.id)
					continue
				end
			end
			if typeof(v.cframe) == "CFrame" then
				validFurniture[i] = v
				totalfurnitures += 1
			else
				warn("[SKIP] Missing or invalid cframe for:", v.id)
			end
		end

		updateprog("0/" .. totalfurnitures)
		updateitem("-")

		local processedCount = 0
		local furniturest = {}
		local unavailableFurniture = {}

		for i, v in pairs(validFurniture) do
			if stopFlag or (safetyCheck and not safetyCheck()) then break end
			local canbuy, exists = canbuyfurniture(v.id)
			if not canbuy and exists == true then
				updatestatus("Idle")
				updateprog("-")
				updateitem("-")
				Rayfield:Notify({
					Title = "Error",
					Content = "Insufficient funds for furniture: " .. v.id,
					Duration = 3,
					Image =
					"circle-alert"
				})
				return false
			elseif not canbuy and exists == false then
				table.insert(unavailableFurniture, v.id)
				processedCount += 1
				updateprog(processedCount .. "/" .. totalfurnitures)
				continue
			end
			local normalizedColors = {}
			for ci, col in pairs(v.colors or {}) do
				if typeof(col) == "Color3" then
					normalizedColors[tonumber(ci) or ci] = col
				elseif type(col) == "table" then
					normalizedColors[tonumber(ci) or ci] = Color3.new(
						col[1] or col.R or col.r or 1,
						col[2] or col.G or col.g or 1,
						col[3] or col.B or col.b or 1
					)
				end
			end
			table.insert(furniturest, {
				kind = v.id,
				properties = {
					colors = normalizedColors,
					cframe = v.cframe,
					scale = v.scale,
					outfit = v.outfit,
					outfit_name = v.outfit_name,
				},
			})
			processedCount += 1
			updateprog(processedCount .. "/" .. totalfurnitures)
			updateitem(v.id)
		end

		notifyUnavailableFurniture(unavailableFurniture)

		if stopFlag or (safetyCheck and not safetyCheck()) then
			updatestatus("Stopped")
			updateprog("-")
			updateitem("-")
			return false
		end

		if #furniturest > 0 then
			local affordable, requiredCost, availableMoney = canAffordFurnitureRequests(furniturest)
			if not affordable then
				Rayfield:Notify({
					Title = "Error",
					Content = "Not enough money for this paste. Need $" ..
						requiredCost .. ", have $" .. availableMoney,
					Duration = 5,
					Image = "circle-alert"
				})
				updatestatus("Idle")
				updateprog("-")
				updateitem("-")
				return false
			end
			local beforeOk, beforeCount = pcall(function() return countfurnitures(cd.get("house_interior").furniture) end)
			if not beforeOk then return false end
			if stopFlag or (safetyCheck and not safetyCheck()) then return false end
			local invokeOk, invokeErr = pcall(function()
				return router.get("HousingAPI/BuyFurnitures"):InvokeServer(furniturest)
			end)
			if not invokeOk then
				warn("BuyFurnitures failed:", invokeErr)
				return false
			end
			local confirmed = false
			local started = tick()
			while tick() - started < 6 do
				if stopFlag or (safetyCheck and not safetyCheck()) then return false end
				local afterOk, afterCount = pcall(function() return countfurnitures(cd.get("house_interior").furniture) end)
				if afterOk and afterCount - beforeCount >= #furniturest then
					confirmed = true
					break
				end
				task.wait(0.35)
			end
			if not confirmed then
				Rayfield:Notify({
					Title = "Error",
					Content = "Furniture paste was not fully confirmed",
					Duration = 5,
					Image =
					"circle-alert"
				})
				return false
			end
			applyRequestedOutfits(furniturest, safetyCheck)
		end

		local success, interior = pcall(function() return cd.get("house_interior") end)
		if success and interior and interior.furniture then
			for i, v in pairs(interior.furniture) do
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if v.text then
					pcall(function()
						router.get("HousingAPI/ActivateFurniture"):InvokeServer(plr, i, "UseBlock", v.text, plr
							.Character)
					end)
				end
			end
		end

		local texturesSuccessful = true
		if houseToPaste.textures and Pastetextures.CurrentValue then
			updatestatus("Pasting Textures")
			updateprog("-")
			for roomId, textureData in pairs(houseToPaste.textures) do
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if textureData.floors and not textureexists(roomId, "floors", textureData.floors) then
					updateitem(roomId .. " floors: " .. textureData.floors)
					if not buytexturewithretry(roomId, "floors", textureData.floors, nil, safetyCheck) then texturesSuccessful = false end
				end
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if textureData.walls and not textureexists(roomId, "walls", textureData.walls) then
					updateitem(roomId .. " walls: " .. textureData.walls)
					if not buytexturewithretry(roomId, "walls", textureData.walls, nil, safetyCheck) then texturesSuccessful = false end
				end
				task.wait()
			end
		end

		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if houseToPaste.ambiance then
			pcall(function() router.get("AmbianceAPI/UpdateAmbiance"):FireServer(houseToPaste.ambiance) end)
		end
		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if houseToPaste.music then
			pcall(function()
				router.get("RadioAPI/Play"):FireServer(houseToPaste.music.name, houseToPaste.music.id)
				if not houseToPaste.music.playing then
					if stopFlag or (safetyCheck and not safetyCheck()) then return end
					router.get("RadioAPI/Pause"):InvokeServer()
				end
			end)
		end

		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if not texturesSuccessful then
			Rayfield:Notify({
				Title = "Warning",
				Content = "Paste completed. Unavailable/failed textures were skipped.",
				Duration = 5,
				Image =
				"circle-alert"
			})
			updatestatus("Idle")
			updateprog("-")
			updateitem("-")
			return true
		end
		Rayfield:Notify({ Title = "Success", Content = "House Placed successfully!", Duration = 3, Image = "circle-check" })
		updatestatus("Idle")
		updateprog("-")
		updateitem("-")
		return true
	end

	pastehouseslow = function(houseData, safetyCheck)
		local houseToPaste = houseData or savedhouse
		if not houseToPaste or not houseToPaste.furniture then
			Rayfield:Notify({ Title = "Error", Content = "No house has been saved", Duration = 3, Image = "circle-alert" })
			return false
		end
		Rayfield:Notify({ Title = "Loading", Content = "Pasting furnitures slowly...", Duration = 3, Image = "loader" })
		updatestatus("Pasting Furniture (Slow)")

		local validFurniture = {}
		local totalfurnitures = 0
		for i, v in pairs(houseToPaste.furniture) do
			if v.id == "lures_2023_cozy_home_lure" then
				warn("[SKIP] Skipping lure item:", v.id)
				continue
			end
			if type(v.cframe) == "table" then
				local ok, cf = pcall(function() return CFrame.new(table.unpack(v.cframe)) end)
				if ok and cf then
					v.cframe = cf
				else
					warn("[SKIP] Could not convert cframe for:", v.id)
					continue
				end
			end
			if typeof(v.cframe) == "CFrame" then
				validFurniture[i] = v
				totalfurnitures += 1
			else
				warn("[SKIP] Missing or invalid cframe for:", v.id)
			end
		end

		updateprog("0/" .. totalfurnitures)
		updateitem("-")

		local processedCount = 0
		local furniturest = {}
		local unavailableFurniture = {}

		for i, v in pairs(validFurniture) do
			if stopFlag or (safetyCheck and not safetyCheck()) then break end
			local canbuy, exists = canbuyfurniture(v.id)
			if not canbuy and exists == true then
				updatestatus("Idle")
				updateprog("-")
				updateitem("-")
				Rayfield:Notify({
					Title = "Error",
					Content = "Insufficient funds for furniture: " .. v.id,
					Duration = 3,
					Image =
					"circle-alert"
				})
				return false
			elseif not canbuy and exists == false then
				table.insert(unavailableFurniture, v.id)
				processedCount += 1
				updateprog(processedCount .. "/" .. totalfurnitures)
				continue
			end
			local normalizedColors = {}
			for ci, col in pairs(v.colors or {}) do
				if typeof(col) == "Color3" then
					normalizedColors[tonumber(ci) or ci] = col
				elseif type(col) == "table" then
					normalizedColors[tonumber(ci) or ci] = Color3.new(
						col[1] or col.R or col.r or 1,
						col[2] or col.G or col.g or 1,
						col[3] or col.B or col.b or 1
					)
				end
			end
			table.insert(furniturest, {
				kind = v.id,
				properties = {
					colors = normalizedColors,
					cframe = v.cframe,
					scale = v.scale,
					outfit = v.outfit,
					outfit_name = v.outfit_name,
				},
			})
			processedCount += 1
			updateprog(processedCount .. "/" .. totalfurnitures)
			updateitem(v.id)
		end

		notifyUnavailableFurniture(unavailableFurniture)

		if stopFlag or (safetyCheck and not safetyCheck()) then
			updatestatus("Stopped")
			updateprog("-")
			updateitem("-")
			return false
		end

		if #furniturest > 0 then
			local affordable, requiredCost, availableMoney = canAffordFurnitureRequests(furniturest)
			if not affordable then
				Rayfield:Notify({
					Title = "Error",
					Content = "Not enough money for this paste. Need $" ..
						requiredCost .. ", have $" .. availableMoney,
					Duration = 5,
					Image = "circle-alert"
				})
				return false
			end
			if not placeFurnitures(furniturest, false, safetyCheck) then return false end
			task.wait(1)
			applyRequestedOutfits(furniturest, safetyCheck)
		end

		if stopFlag or (safetyCheck and not safetyCheck()) then
			updatestatus("Stopped")
			updateprog("-")
			updateitem("-")
			return false
		end

		local success, interior = pcall(function() return cd.get("house_interior") end)
		if success and interior and interior.furniture then
			for i, v in pairs(interior.furniture) do
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if v.text then
					pcall(function()
						router.get("HousingAPI/ActivateFurniture"):InvokeServer(plr, i, "UseBlock", v.text, plr
							.Character)
					end)
				end
			end
		end

		local texturesSuccessful = true
		if houseToPaste.textures and Pastetextures.CurrentValue then
			updatestatus("Pasting Textures")
			updateprog("-")
			for roomId, textureData in pairs(houseToPaste.textures) do
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if textureData.floors and not textureexists(roomId, "floors", textureData.floors) then
					updateitem(roomId .. " floors: " .. textureData.floors)
					if not buytexturewithretry(roomId, "floors", textureData.floors, nil, safetyCheck) then texturesSuccessful = false end
				end
				if stopFlag or (safetyCheck and not safetyCheck()) then break end
				if textureData.walls and not textureexists(roomId, "walls", textureData.walls) then
					updateitem(roomId .. " walls: " .. textureData.walls)
					if not buytexturewithretry(roomId, "walls", textureData.walls, nil, safetyCheck) then texturesSuccessful = false end
				end
				task.wait()
			end
		end

		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if houseToPaste.ambiance then
			pcall(function() router.get("AmbianceAPI/UpdateAmbiance"):FireServer(houseToPaste.ambiance) end)
		end
		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if houseToPaste.music then
			pcall(function()
				router.get("RadioAPI/Play"):FireServer(houseToPaste.music.name, houseToPaste.music.id)
				if not houseToPaste.music.playing then
					if stopFlag or (safetyCheck and not safetyCheck()) then return end
					router.get("RadioAPI/Pause"):InvokeServer()
				end
			end)
		end

		if stopFlag or (safetyCheck and not safetyCheck()) then return false end
		if not texturesSuccessful then
			Rayfield:Notify({
				Title = "Warning",
				Content = "Paste completed. Unavailable/failed textures were skipped.",
				Duration = 5,
				Image =
				"circle-alert"
			})
			updatestatus("Idle")
			updateprog("-")
			updateitem("-")
			return true
		end
		Rayfield:Notify({
			Title = "Success",
			Content = "House Placed successfully! (Slow mode)",
			Duration = 3,
			Image =
			"circle-check"
		})
		updatestatus("Idle")
		updateprog("-")
		updateitem("-")
		return true
	end

	local function colorValueToTuple(value)
		if typeof(value) == "Color3" then return value.R, value.G, value.B end
		if type(value) == "table" then
			return value[1] or value.R or value.r, value[2] or value.G or value.g,
				value[3] or value.B or value.b
		end
		return nil
	end

	local function colorsEqual(a, b)
		a, b = a or {}, b or {}
		local bByKey, countA, countB = {}, 0, 0
		for k, v in pairs(b) do
			bByKey[tostring(k)] = v
			countB += 1
		end
		for k, av in pairs(a) do
			countA += 1
			local bv = bByKey[tostring(k)]
			if bv == nil then return false end
			local ar, ag, ab = colorValueToTuple(av)
			local br, bg, bb = colorValueToTuple(bv)
			if not ar or not br or math.abs(ar - br) > 0.001 or math.abs(ag - bg) > 0.001 or math.abs(ab - bb) > 0.001 then return false end
		end
		return countA == countB
	end

	local function cframesClose(a, b)
		if typeof(a) ~= "CFrame" or typeof(b) ~= "CFrame" then return a == b end
		local ac, bc = { a:GetComponents() }, { b:GetComponents() }
		for i = 1, 12 do if math.abs(ac[i] - bc[i]) > 0.002 then return false end end
		return true
	end

	local function fixMissing()
		stopFlag = false
		if not savedhouse then
			return Rayfield:Notify({
				Title = "Error",
				Content = "No house has been saved",
				Duration = 3,
				Image =
				"circle-alert"
			})
		end
		local house_success, houseInterior = pcall(function() return cd.get("house_interior") end)
		if not house_success or not houseInterior or houseInterior.player ~= plr then
			return Rayfield:Notify({
				Title = "Error",
				Content = "Please enter your house",
				Duration = 3,
				Image =
				"circle-alert"
			})
		end
		updatestatus("Checking Missing Items")
		local currentFurn = houseInterior.furniture or {}
		local missing = {}
		local skipped = 0
		for _, savedItem in pairs(savedhouse.furniture or {}) do
			if stopFlag then break end
			local found = false
			for _, currItem in pairs(currentFurn) do
				if currItem.id == savedItem.id
					and cframesClose(currItem.cframe, savedItem.cframe)
					and (currItem.scale == savedItem.scale or (not currItem.scale and not savedItem.scale))
					and colorsEqual(currItem.colors, savedItem.colors)
				then
					found = true
					break
				end
			end
			if not found then
				local canbuy, exists = canbuyfurniture(savedItem.id)
				if canbuy then
					table.insert(missing, {
						kind = savedItem.id,
						properties = {
							colors = savedItem.colors,
							cframe = savedItem.cframe,
							scale = savedItem.scale,
							outfit = savedItem.outfit,
							outfit_name = savedItem.outfit_name,
						},
					})
				else
					skipped += 1
					if exists then
						Rayfield:Notify({
							Title = "Warning",
							Content = "Insufficient funds for: " .. savedItem.id,
							Duration = 3,
							Image =
							"circle-alert"
						})
					else
						Rayfield:Notify({
							Title = "Warning",
							Content = savedItem.id .. " is off-sale or invalid",
							Duration = 3,
							Image =
							"circle-alert"
						})
					end
				end
			end
		end
		if #missing == 0 then
			Rayfield:Notify({
				Title = "Info",
				Content = "No missing items found (or all skipped). Skipped: " .. skipped,
				Duration = 5,
				Image =
				"info"
			})
			updatestatus("Idle")
			updateprog("-")
			updateitem("-")
			return
		end
		local affordable, requiredCost, availableMoney = canAffordFurnitureRequests(missing)
		if not affordable then
			updatestatus("Idle")
			updateprog("-")
			updateitem("-")
			return Rayfield:Notify({
				Title = "Error",
				Content = "Not enough money to fix missing items. Need $" ..
					requiredCost .. ", have $" .. availableMoney,
				Duration = 5,
				Image = "circle-alert"
			})
		end
		Rayfield:Notify({
			Title = "Fixing",
			Content = "Attempting to place " .. #missing .. " missing items...",
			Duration = 5,
			Image =
			"loader"
		})
		if not placeFurnitures(missing, true) then
			updatestatus("Idle")
			updateprog("-")
			updateitem("-")
			return Rayfield:Notify({
				Title = "Warning",
				Content =
				"Some missing items were not confirmed; no batch was resent to avoid duplicates.",
				Duration = 6,
				Image =
				"circle-alert"
			})
		end
		task.wait(1)
		applyRequestedOutfits(missing)
		if stopFlag then
			updatestatus("Stopped")
			updateprog("-")
			updateitem("-")
			return false
		end
		local success, interior = pcall(function() return cd.get("house_interior") end)
		if success and interior and interior.furniture then
			for i, v in pairs(interior.furniture) do
				if stopFlag then break end
				if v.text then
					pcall(function()
						router.get("HousingAPI/ActivateFurniture"):InvokeServer(plr, i, "UseBlock", v.text, plr
							.Character)
					end)
				end
			end
		end
		Rayfield:Notify({ Title = "Success", Content = "Fix attempt completed!", Duration = 3, Image = "circle-check" })
		updatestatus("Idle")
		updateprog("-")
		updateitem("-")
	end

	local manualPasteRunning = false
	local function pastehouseinit(mode)
		if manualPasteRunning then
			return Rayfield:Notify({
				Title = "Paste",
				Content = "A manual paste is already running",
				Duration = 3,
				Image =
				"circle-alert"
			})
		end
		stopFlag = false
		if not savedhouse then
			return Rayfield:Notify({
				Title = "Error",
				Content = "No house has been saved",
				Duration = 3,
				Image =
				"circle-alert"
			})
		end
		local success, houseInterior = pcall(function() return cd.get("house_interior") end)
		if not success or not houseInterior or not houseInterior.player or houseInterior.player ~= plr then
			return Rayfield:Notify({
				Title = "Error",
				Content = "Please enter your house to paste the house",
				Duration = 3,
				Image =
				"circle-alert"
			})
		end

		local resolvedSaved = getSavedHouseExactType(savedhouse)
		local resolvedCurrent = getInteriorExactType(houseInterior)
		if not IgnoreTypeCheck.CurrentValue and not isExactSameHouseType(resolvedSaved, resolvedCurrent) then
			return Rayfield:Notify({
				Title = "Error",
				Content = "House types do not match!\nSaved: " ..
					tostring(getExactHouseDisplayName(resolvedSaved)) ..
					"\nCurrent: " ..
					tostring(getExactHouseDisplayName(resolvedCurrent)) ..
					"\n\nEnable 'Ignore House Type' to force paste.",
				Duration = 6,
				Image = "circle-alert",
			})
		end

		local houseSnapshot = savedhouse
		manualPasteRunning = true
		task.spawn(function()
			local ok, result = pcall(function()
				local current = cd.get("house_interior")
				local targetId = current and current.house_id
				if not targetId then error("Could not identify the current house") end
				updatestatus("Waiting for House")
				Rayfield:Notify({ Title = "Loading", Content = "Waiting for house to be ready...", Duration = 3, Image = "loader" })
				local ready, readyResult = waitForHouseReady(targetId, 25)
				if not ready then error(readyResult or "House did not become ready") end
				if stopFlag then return false end
				Rayfield:Notify({ Title = "Loading", Content = "House ready — clearing furniture", Duration = 3, Image = "loader" })
				updatestatus("Clearing House")
				local cleared, clearErr = clearCurrentHouseFurniture(15)
				if not cleared then
					if stopFlag then return false end
					error(clearErr or "Could not clear house")
				end
				if stopFlag then return false end
				return (mode == "slow") and pastehouseslow(houseSnapshot) or pastehousefast(houseSnapshot)
			end)
			manualPasteRunning = false
			if not ok then
				updatestatus("Idle")
				updateprog("-")
				updateitem("-")
				Rayfield:Notify({ Title = "Paste Error", Content = tostring(result), Duration = 5, Image = "circle-alert" })
			end
		end)
	end

	Tab:CreateButton({ Name = "Place House Fast", Callback = function() pastehouseinit("fast") end })
	Tab:CreateButton({ Name = "Place House Slow", Callback = function() pastehouseinit("slow") end })
	Tab:CreateButton({ Name = "Fix Missing Items", Callback = fixMissing })

	Tab:CreateButton({
		Name = "Stop All",
		Callback = function()
			stopFlag = true
			autoPasteRunning = false
			updatestatus("Stopped")
			updateprog("-")
			updateitem("-")
			Rayfield:Notify({ Title = "Stopped", Content = "All processes stopped", Duration = 3, Image = "circle-check" })
		end,
	})

	Tab:CreateSection("Trade Functions")

	Tab:CreateButton({
		Name = "List House for Trade",
		Callback = function()
			local success, house = pcall(function() return cd.get("house_interior") end)
			if not success or not house then
				return Rayfield:Notify({
					Title = "Error",
					Content = "Failed to access house data",
					Duration = 3,
					Image =
					"circle-alert"
				})
			end
			local listOk, listErr = pcall(function() return router.get("HousingAPI/ListHouse"):InvokeServer() end)
			if not listOk then
				return Rayfield:Notify({
					Title = "Trade",
					Content = "List request failed: " .. tostring(listErr),
					Duration = 4,
					Image =
					"circle-alert"
				})
			end
			Rayfield:Notify({ Title = "Trade", Content = "List request sent.", Duration = 3, Image = "circle-check" })
		end,
	})

	Tab:CreateButton({
		Name = "Unlist House for Trade",
		Callback = function()
			local success, house = pcall(function() return cd.get("house_interior") end)
			if not success or not house then
				return Rayfield:Notify({
					Title = "Error",
					Content = "Failed to access house data",
					Duration = 3,
					Image =
					"circle-alert"
				})
			end
			local unlistOk, unlistErr = pcall(function() return router.get("HousingAPI/UnlistHouse"):InvokeServer() end)
			if not unlistOk then
				return Rayfield:Notify({
					Title = "Trade",
					Content = "Unlist request failed: " .. tostring(unlistErr),
					Duration = 4,
					Image =
					"circle-alert"
				})
			end
			Rayfield:Notify({ Title = "Trade", Content = "Unlist request sent.", Duration = 3, Image = "circle-check" })
		end,
	})

	local tradeSection = Tab:CreateSection("Auto Accept Trade Requests")
	local TradeRequestEvent = router.get_event("TradeAPI/TradeRequestReceived")
	local activeAcceptedTradePlayer = nil
	local activeAcceptedTradeAt = 0

	local function resolvePlayer(obj)
		if typeof(obj) == "Instance" and obj:IsA("Player") then
			return obj
		elseif typeof(obj) == "number" then
			return Players:GetPlayerByUserId(obj)
		elseif typeof(obj) == "string" then
			local wanted = string.lower(obj)
			for _, player in ipairs(Players:GetPlayers()) do
				if string.lower(player.Name) == wanted or string.lower(player.DisplayName) == wanted then
					return player
				end
			end
		end
		return nil
	end

	getPlayers = function()
		local t = { "None" }
		local seen = {}
		for _, p in ipairs(Players:GetPlayers()) do
			if p ~= Players.LocalPlayer then
				table.insert(t, p.Name)
				seen[string.lower(p.Name)] = true
			end
		end

		if selectedPlayer and selectedPlayer ~= "" and not seen[string.lower(selectedPlayer)] then
			table.insert(t, selectedPlayer)
		end

		if #t == 1 then table.insert(t, "No Players Online") end
		return t
	end

	-- No Flag here: the "Type Player Name" input below stores the name via Rayfield config.
	PlayerDropdown = Tab:CreateDropdown({
		Name = "Select Player",
		Options = getPlayers(),
		CurrentOption = "None",
		MultipleOptions = false,
		Callback = function(option)
			if autoPasteApplyingSavedTargets then return end
			local value = (typeof(option) == "table") and option[1] or option
			if value == "None" or value == "No Players Online" then
				selectedPlayer = nil
			else
				selectedPlayer = value
			end
			autoSaveAutoPasteConfig()
		end,
	})

	local function refreshPlayers()
		local players = getPlayers()
		autoPasteApplyingSavedTargets = true
		pcall(function()
			PlayerDropdown:Refresh(players)
			PlayerDropdown:Set(selectedPlayer or "None")
		end)
		autoPasteApplyingSavedTargets = false
	end

	Tab:CreateInput({
		Name = "Type Player Name",
		PlaceholderText = "Enter username...",
		RemoveTextAfterFocusLost = false,
		CurrentValue = "",
		Flag = "AutoAcceptPlayerName",
		Callback = function(text)
			if text ~= "" then
				selectedPlayer = text
				autoSaveAutoPasteConfig()
				Rayfield:Notify({ Title = "Player Set", Content = "Now accepting: " .. text, Duration = 3 })
			else
				selectedPlayer = nil
				autoPasteApplyingSavedTargets = true
				pcall(function() PlayerDropdown:Set("None") end)
				autoPasteApplyingSavedTargets = false
				autoSaveAutoPasteConfig()
			end
		end,
	})

	local function isSelectedTradeStillActive(playerName, acceptedAt)
		if not autoTradeEnabled or activeAcceptedTradeAt ~= acceptedAt then
			return false
		end

		if not selectedPlayer or selectedPlayer == "" then
			return activeAcceptedTradePlayer ~= nil
				and string.lower(activeAcceptedTradePlayer) == string.lower(tostring(playerName))
		end

		local player = resolvePlayer(selectedPlayer)
		return player ~= nil and string.lower(player.Name) == string.lower(tostring(playerName))
	end

	local function runTradeAcceptSequence(playerName, acceptedAt)
		task.spawn(function()
			local player = resolvePlayer(playerName)
			if not player then
				if activeAcceptedTradeAt == acceptedAt then activeAcceptedTradePlayer = nil end
				return
			end

			for _ = 1, 8 do
				if not isSelectedTradeStillActive(player.Name, acceptedAt) then return end
				pcall(function()
					local remote = router.get("TradeAPI/AcceptOrDeclineTradeRequest")
					if not remote then return end
					pcall(function() remote:FireServer(player, true) end)
					pcall(function() remote:InvokeServer(player, true) end)
					pcall(function() remote:FireServer(true) end)
				end)
				task.wait()
			end

			for _ = 1, 8 do
				if not isSelectedTradeStillActive(player.Name, acceptedAt) then return end
				pcall(function()
					local remote = router.get("TradeAPI/AcceptNegotiation")
					if not remote then return end
					pcall(function() remote:FireServer() end)
					pcall(function() remote:InvokeServer() end)
				end)
				task.wait()
			end

			for _ = 1, 32 do
				if not isSelectedTradeStillActive(player.Name, acceptedAt) then return end
				pcall(function()
					local remote = router.get("TradeAPI/ConfirmTrade")
					if not remote then return end
					pcall(function() remote:FireServer() end)
					pcall(function() remote:InvokeServer() end)
				end)
				task.wait()
			end

			if activeAcceptedTradeAt == acceptedAt then
				activeAcceptedTradePlayer = nil
			end
		end)
	end

	local autoDeclineOthers = false

	local function declineTradeRequest(player)
		pcall(function()
			local remote = router.get("TradeAPI/AcceptOrDeclineTradeRequest")
			if not remote then return end
			pcall(function() remote:FireServer(player, false) end)
			pcall(function() remote:InvokeServer(player, false) end)
		end)
	end

	TradeRequestEvent.OnClientEvent:Connect(function(...)
		local args = { ... }
		local hasSelected = selectedPlayer ~= nil and selectedPlayer ~= ""
		local selected = hasSelected and resolvePlayer(selectedPlayer) or nil

		-- Find who sent the request, and whether it is the selected player
		local requester = nil
		local matchedSelected = nil
		for _, arg in ipairs(args) do
			local candidate = resolvePlayer(arg)
			if candidate and candidate ~= Players.LocalPlayer then
				requester = requester or candidate
				if selected and candidate.UserId == selected.UserId then
					matchedSelected = candidate
					break
				end
			end
		end

		-- Auto decline anyone who is not the selected player
		if autoDeclineOthers and hasSelected and requester and not matchedSelected then
			declineTradeRequest(requester)
			return
		end

		if not autoTradeEnabled then return end

		local player = hasSelected and matchedSelected or requester
		if not player then return end

		activeAcceptedTradePlayer = player.Name
		activeAcceptedTradeAt += 1
		runTradeAcceptSequence(player.Name, activeAcceptedTradeAt)
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			if autoTradeEnabled and selectedPlayer and not activeAcceptedTradePlayer then
				local player = resolvePlayer(selectedPlayer)
				if player and player ~= Players.LocalPlayer then
					pcall(function()
						local remote = router.get("TradeAPI/AcceptOrDeclineTradeRequest")
						if remote then
							pcall(function() remote:FireServer(player, true) end)
							pcall(function() remote:InvokeServer(player, true) end)
							pcall(function() remote:FireServer(true) end)
						end
					end)
					activeAcceptedTradePlayer = player.Name
					activeAcceptedTradeAt += 1
					runTradeAcceptSequence(player.Name, activeAcceptedTradeAt)
				end
			end
		end
	end)

	autoAcceptToggle = Tab:CreateToggle({
		Name = "Auto Accept Player",
		CurrentValue = false,
		Flag = "AutoAcceptPlayerToggle",
		Callback = function(val)
			autoTradeEnabled = val
			if not val then
				activeAcceptedTradePlayer = nil
				activeAcceptedTradeAt += 1
			end
			autoSaveAutoPasteConfig()
			Rayfield:Notify({
				Title = "Auto Trade",
				Content = val and ("Enabled for: " .. (selectedPlayer or "Any Player")) or "Disabled",
				Duration = 3,
			})
		end,
	})

	Tab:CreateToggle({
		Name = "Auto Decline Other Players",
		CurrentValue = false,
		Flag = "AutoDeclineOthers",
		Callback = function(val)
			autoDeclineOthers = val == true
			Rayfield:Notify({
				Title = "Auto Trade",
				Content = autoDeclineOthers
					and "Trade requests from anyone except the selected player will be declined."
					or "Auto decline disabled",
				Duration = 3,
			})
		end,
	})

	Players.PlayerAdded:Connect(function(player)
		task.wait(0.3)
		refreshPlayers()
		if autoTradeEnabled and not selectedPlayer and player ~= Players.LocalPlayer then
			Rayfield:Notify({
				Title = "Auto Trade",
				Content = player.Name .. " joined - Auto Accept is ready for their trade request.",
				Duration = 3,
			})
		end
	end)
	Players.PlayerRemoving:Connect(function()
		task.wait(0.3)
		refreshPlayers()
	end)

	-- Wrapped in do/end so its locals don't count toward the 200-local limit of loadMain
	do
		local PastebinTab = Window:CreateTab("Pastebin", "clipboard")
		local userPastebinDevKey = ""
		local userPastebinUsername = ""
		local userPastebinPassword = ""

		PastebinTab:CreateLabel(
			"TO GET DEV API KEY YOU NEED TO MAKE ACCOUNT ON PASTEBIN AFTER THAT GO TO https://pastebin.com/doc_api AND COPY YOUR DEV API KEY",
			"info"
		)
		PastebinTab:CreateDivider()

		-- No Flags on these three on purpose: Rayfield saves config files in plain text.
		PastebinTab:CreateInput({
			Name = "Pastebin Dev API Key (Required)",
			PlaceholderText = "Paste ONLY the API key (not a link)",
			RemoveTextAfterFocusLost = false,
			Callback = function(value)
				value = tostring(value):gsub("%s+", ""):gsub("YouruniquedeveloperAPIkey:", ""):gsub(
					"Your%w+developer%w+API%w+key:", "")
				userPastebinDevKey = value
			end,
		})
		PastebinTab:CreateInput({
			Name = "Pastebin Username",
			PlaceholderText = "Your Pastebin username",
			RemoveTextAfterFocusLost = false,
			Callback = function(value) userPastebinUsername = value end,
		})
		PastebinTab:CreateInput({
			Name = "Pastebin Password",
			PlaceholderText = "Your Pastebin password",
			RemoveTextAfterFocusLost = false,
			Callback = function(value) userPastebinPassword = value end,
		})

		local pasteNameInput = PastebinTab:CreateInput({
			Name = "House Name for Pastebin",
			PlaceholderText = "Enter house name (optional)",
			RemoveTextAfterFocusLost = false,
			Callback = function() end,
		})

		PastebinTab:CreateInput({
			Name = "Pastebin Link / ID",
			PlaceholderText = "https://pastebin.com/xxxxxx or xxxxxx",
			RemoveTextAfterFocusLost = true,
			WaitTime = 2,
			Callback = function(pasteValue)
				local houseData, pasteIdOrErr = loadHouseDataFromPastebin(pasteValue)
				if not houseData then
					return Rayfield:Notify({ Title = "Error", Content = tostring(pasteIdOrErr), Duration = 4 })
				end
				savedhouse = houseData
				local furniturecost = 0
				for _, v in pairs(savedhouse.furniture or {}) do
					if furnituresdb[v.id] then
						furniturecost += furnituresdb[v.id].cost or 0
					end
				end
				local texturecost = 0
				for _, v in pairs(savedhouse.textures or {}) do
					if texturesdb.walls[v.walls] then texturecost += texturesdb.walls[v.walls].cost or 0 end
					if texturesdb.floors[v.floors] then texturecost += texturesdb.floors[v.floors].cost or 0 end
				end
				local t_count = counttextures(savedhouse.textures)
				local amb = savedhouse.ambiance and "Yes" or "No"
				local typ = savedhouse.building_type or "-"
				task.spawn(setscaninfo, countfurnitures(savedhouse.furniture), furniturecost, t_count, texturecost, amb, typ)
				Rayfield:Notify({ Title = "Success", Content = "House loaded from Pastebin", Duration = 3, Image = "circle-check" })
			end,
		})

		PastebinTab:CreateButton({
			Name = "Save House to Pastebin",
			Callback = function()
				if not savedhouse then
					return Rayfield:Notify({ Title = "Error", Content = "No house has been scanned or loaded", Duration = 3 })
				end
				if #userPastebinDevKey < 20 or not userPastebinDevKey:match("^[%w]+$") then
					return Rayfield:Notify({
						Title = "Invalid API Key",
						Content =
						"Paste ONLY the Pastebin Dev API key.\nDo not paste a URL.",
						Duration = 5
					})
				end
				local clean_house = deepCopy(savedhouse)
				local furniturecost = 0
				for _, v in pairs(clean_house.furniture or {}) do
					if furnituresdb[v.id] then furniturecost += furnituresdb[v.id].cost or 0 end
					v.hash = nil
					v.was_free = nil
					v.no_value = nil
					v.was_default = nil
					v.item_category = nil
					v.item_kind = nil
					v.occupied = v.occupied or nil
					v.door_position = nil
					v.last_position = nil
					v.on = nil
				end
				local texturecost = 0
				for _, v in pairs(clean_house.textures or {}) do
					if texturesdb.walls[v.walls] then texturecost += texturesdb.walls[v.walls].cost or 0 end
					if texturesdb.floors[v.floors] then texturecost += texturesdb.floors[v.floors].cost or 0 end
				end
				clean_house.total_cost = furniturecost + texturecost
				clean_house.furniture_quantity = countfurnitures(clean_house.furniture)
				clean_house.saved_by = "Cubix-HouseCloner"
				clean_house.properties = nil
				clean_house.house_id = nil
				clean_house.listed_for_trade = nil
				clean_house.unique = nil
				clean_house.active_addons = nil
				clean_house.allows_coop_building = nil
				clean_house.house_pos = nil
				clean_house.textures_hash = nil
				clean_house.player = nil
				local serializableHouse = serializeAutoPasteValue(clean_house)
				local ok, encoded = pcall(function() return HttpService:JSONEncode(serializableHouse) end)
				if not ok then return Rayfield:Notify({ Title = "Error", Content = "Failed to encode house data", Duration = 3 }) end
				local apiUserKey, loginErr = getUserKey(userPastebinDevKey, userPastebinUsername, userPastebinPassword)
				if not apiUserKey and loginErr ~= "NO_LOGIN" then
					Rayfield:Notify({ Title = "Warning", Content = "Pastebin login failed; posting as guest", Duration = 3 })
				end
				local inputtedName = pasteNameInput.CurrentValue or ""
				local pasteName = "CubixHouse" .. (inputtedName ~= "" and "_" .. inputtedName or "")
				local result, err = createPaste(encoded, pasteName, userPastebinDevKey, apiUserKey)
				if err or not result then
					return Rayfield:Notify({ Title = "Pastebin Error", Content = tostring(err or result), Duration = 6 })
				end
				if setclipboard then setclipboard(result) end
				Rayfield:Notify({ Title = "Success", Content = "House saved to Pastebin\nLink copied to clipboard", Duration = 8 })
			end,
		})
	end

	local function initializeFileManagementTabs()
		local CreateFileTab = Window:CreateTab("Create File", "folder")

		if not isfolder(houseFilesPath) then makefolder(houseFilesPath) end

		CreateFileTab:CreateSection("Saved Houses")

		local fileDropdown = CreateFileTab:CreateDropdown({
			Name = "Select Saved House",
			Options = {},
			CurrentOption = nil,
			MultipleOptions = false,
			Flag = "FileDropdown",
			Callback = function(_) end,
		})

		local saveInput = CreateFileTab:CreateInput({
			Name = "Save As",
			PlaceholderText = "Enter File Name",
			RemoveTextAfterFocusLost = false,
			Callback = function(_) end,
		})

		local pendingDelete = nil
		local fileSearchQuery = ""
		local allFilesCache = {}

		local function getBaseFileName(path)
			return tostring(path or ""):match("([^/\\]+)$") or tostring(path or "")
		end

		local function sanitizeFileName(name)
			name = tostring(name or ""):gsub("^%s+", ""):gsub("%s+$", "")
			name = name:gsub("%.json$", ""):gsub("%.txt$", ""):gsub("%.lua$", "")
			name = name:gsub("%.%.", "_"):gsub("[/\\:*?\"<>|]", "_")
			name = name:gsub("[%c]", "_"):sub(1, 100)
			if name == "" then return nil end
			return name
		end

		local function naturalSort(a, b)
			local function pad(n) return ("%010d"):format(tonumber(n) or 0) end
			local na = a:lower():gsub("%d+", pad)
			local nb = b:lower():gsub("%d+", pad)
			return na < nb
		end

		local function refreshFileDropdown()
			local folderOk, folderExists = pcall(isfolder, houseFilesPath)
			if not folderOk or not folderExists then
				pcall(makefolder, houseFilesPath)
			end

			local listed, files = pcall(listfiles, houseFilesPath)
			if not listed or type(files) ~= "table" then
				files = {}
			end
			local validFiles = {}
			for _, filePath in ipairs(files) do
				local fileName = tostring(filePath):match("([^/\\]+)$") or tostring(filePath)
				if fileName:sub(-5) == ".json" or fileName:sub(-4) == ".txt" or fileName:sub(-4) == ".lua" then
					table.insert(validFiles, fileName)
				end
			end
			table.sort(validFiles, naturalSort)
			allFilesCache = validFiles
			local filtered = {}
			for _, name in ipairs(allFilesCache) do
				if fileSearchQuery == "" or string.find(string.lower(name), string.lower(fileSearchQuery), 1, true) then
					table.insert(filtered, name)
				end
			end
			if not fileDropdown then
				refreshFQFileList()
				return
			end

			local currentlySelected = fileDropdown.CurrentOption
			if type(currentlySelected) == "table" then currentlySelected = currentlySelected[1] end
			pcall(function() fileDropdown:Refresh(filtered) end)
			if currentlySelected and table.find(filtered, currentlySelected) then
				pcall(function() fileDropdown:Set(currentlySelected) end)
			elseif #filtered > 0 then
				pcall(function() fileDropdown:Set(filtered[1]) end)
			else
				pcall(function() fileDropdown:Refresh(filtered, true) end)
			end
			refreshFQFileList()
		end

		refreshFileDropdown()

		CreateFileTab:CreateInput({
			Name = "Search Files",
			PlaceholderText = "Type to search house files...",
			RemoveTextAfterFocusLost = false,
			Callback = function(value)
				fileSearchQuery = tostring(value or "")
				refreshFileDropdown()
			end,
		})

		CreateFileTab:CreateButton({
			Name = "Save House to File",
			Callback = function()
				if not savedhouse then
					return Rayfield:Notify({
						Title = "Error",
						Content = "No house has been scanned or loaded",
						Duration = 3,
						Image =
						"circle-alert"
					})
				end
				local filename = sanitizeFileName(saveInput.CurrentValue)
				if not filename then
					return Rayfield:Notify({
						Title = "Error",
						Content = "Please enter a valid filename",
						Duration = 3,
						Image =
						"circle-alert"
					})
				end
				local clean_house = deepCopy(savedhouse)
				local furniturecost = 0
				for _, v in pairs(clean_house.furniture or {}) do
					if furnituresdb[v.id] then furniturecost += furnituresdb[v.id].cost or 0 end
					v.hash = nil
					v.was_free = nil
					v.no_value = nil
					v.was_default = nil
					v.item_category = nil
					v.item_kind = nil
					v.occupied = v.occupied or nil
					v.door_position = nil
					v.last_position = nil
					v.on = nil
				end
				local texturecost = 0
				for _, v in pairs(clean_house.textures or {}) do
					if texturesdb.walls[v.walls] then texturecost += texturesdb.walls[v.walls].cost or 0 end
					if texturesdb.floors[v.floors] then texturecost += texturesdb.floors[v.floors].cost or 0 end
				end
				clean_house.total_cost = furniturecost + texturecost
				clean_house.furniture_quantity = countfurnitures(clean_house.furniture)
				clean_house.saved_by = "Cubix-HouseCloner"
				clean_house.properties = nil
				clean_house.house_id = nil
				clean_house.listed_for_trade = nil
				clean_house.unique = nil
				clean_house.active_addons = nil
				clean_house.allows_coop_building = nil
				clean_house.house_pos = nil
				clean_house.textures_hash = nil
				clean_house.player = nil
				local serializableHouse = serializeAutoPasteValue(clean_house)
				local success, encoded = pcall(function() return HttpService:JSONEncode(serializableHouse) end)
				if not success then
					return Rayfield:Notify({
						Title = "Error",
						Content = "Failed to encode house data",
						Duration = 3,
						Image =
						"circle-alert"
					})
				end
				local wrote, writeErr = pcall(function() writefile(houseFilesPath .. "/" .. filename .. ".json", encoded) end)
				if not wrote then
					return Rayfield:Notify({
						Title = "Error",
						Content = "Failed to save file: " .. tostring(writeErr),
						Duration = 4,
						Image =
						"circle-alert"
					})
				end
				refreshFileDropdown()
				Rayfield:Notify({
					Title = "Success",
					Content = "House saved: " .. filename .. ".json",
					Duration = 3,
					Image =
					"circle-check"
				})
			end,
		})

		CreateFileTab:CreateButton({
			Name = "Load House from File",
			Callback = function()
				local selected = fileDropdown.CurrentOption
				if type(selected) == "table" then selected = selected[1] end
				if not selected or selected == "" then
					return Rayfield:Notify({ Title = "Error", Content = "No file selected to load", Duration = 3 })
				end
				local houseData, err = loadHouseDataFromFile(selected)
				if not houseData then
					return Rayfield:Notify({
						Title = "Error",
						Content = "Failed to load " ..
							selected .. ": " .. tostring(err),
						Duration = 3
					})
				end
				savedhouse = houseData
				local furniturecost = 0
				for _, v in pairs(savedhouse.furniture or {}) do
					if furnituresdb[v.id] then furniturecost += furnituresdb[v.id].cost or 0 end
				end
				local texturecost = 0
				for _, v in pairs(savedhouse.textures or {}) do
					if texturesdb.walls[v.walls] then texturecost += texturesdb.walls[v.walls].cost or 0 end
					if texturesdb.floors[v.floors] then texturecost += texturesdb.floors[v.floors].cost or 0 end
				end
				local t_count = counttextures(savedhouse.textures)
				local amb = savedhouse.ambiance and "Yes" or "No"
				local typ = savedhouse.building_type or "-"
				task.spawn(setscaninfo, countfurnitures(savedhouse.furniture), furniturecost, t_count, texturecost, amb,
					typ)
				Rayfield:Notify({ Title = "Success", Content = "House loaded from file: " .. selected, Duration = 3 })
				refreshFileDropdown()
			end,
		})

		CreateFileTab:CreateButton({
			Name = "Delete Selected House",
			Callback = function()
				local selected = fileDropdown.CurrentOption
				if type(selected) == "table" then selected = selected[1] end
				if not selected or selected == "" then
					return Rayfield:Notify({ Title = "Error", Content = "No house selected to delete.", Duration = 3 })
				end
				if pendingDelete == selected then
					selected = getBaseFileName(selected)
					local filePath = houseFilesPath .. "/" .. selected
					local existsOk, exists = pcall(isfile, filePath)
					if existsOk and exists then
						local deleteOk, deleteErr = pcall(delfile, filePath)
						if not deleteOk then
							return Rayfield:Notify({ Title = "Error", Content = "Delete failed: " .. tostring(deleteErr), Duration = 4 })
						end
						Rayfield:Notify({
							Title = "Deleted",
							Content = selected .. " has been deleted.",
							Duration = 3,
							Image =
							"circle-check"
						})
						pendingDelete = nil
						refreshFileDropdown()
					else
						Rayfield:Notify({ Title = "Error", Content = "File not found: " .. selected, Duration = 3 })
					end
				else
					pendingDelete = selected
					Rayfield:Notify({
						Title = "Confirm Delete",
						Content = "Are you sure you want to delete **" ..
							selected .. "**?\n\nClick the Delete button again to confirm.",
						Duration = 10,
						Image = "circle-alert",
					})
				end
			end,
		})

		CreateFileTab:CreateButton({
			Name = "Refresh List",
			Callback = function()
				refreshFileDropdown()
				Rayfield:Notify({ Title = "Refreshed", Content = "File list updated and sorted", Duration = 2 })
			end,
		})

		do
			local ConverterTab = Window:CreateTab("Converter", "repeat")
			local convertPath = houseFSPath .. "/Convert"
			local sourceCloner = "Rage"
			local selectedFile = nil
			local outputName = ""
			local busy = false
			local sourceDropdown
			local convertSearch = ""
			local status = ConverterTab:CreateLabel("Put source JSON files in HouseFS/Convert, then refresh the list.",
				"info")

			local function ensureFolders()
				for _, path in ipairs({ houseFSPath, convertPath, houseFilesPath }) do
					if not isfolder(path) then makefolder(path) end
				end
			end

			local function refreshSources()
				local ok, err = pcall(function()
					ensureFolders()
					local options = {}
					for _, path in ipairs(listfiles(convertPath)) do
						local name = getBaseFileName(path)
						if name:lower():sub(-5) == ".json" and isfile(convertPath .. "/" .. name)
							and (convertSearch == "" or string.find(string.lower(name), string.lower(convertSearch), 1, true)) then
							table.insert(options, name)
						end
					end
					table.sort(options, naturalSort)
					if not table.find(options, selectedFile) then selectedFile = options[1] end
					sourceDropdown:Refresh(options, true)
					if selectedFile then
						sourceDropdown:Set({ selectedFile })
					end
					status:Set("Source files: " .. #options .. " | Folder: HouseFS/Convert")
				end)
				if not ok then status:Set("Cannot read Convert folder: " .. tostring(err)) end
			end

			local function convertSource(data, cloner)
				local function requireValue(condition, message)
					if not condition then error(message, 0) end
				end
				local function finite(value)
					return type(value) == "number" and value == value and math.abs(value) < math.huge
				end
				local function array(value, length)
					if type(value) ~= "table" or #value ~= length then return false end
					local count = 0
					for key in pairs(value) do
						if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > length then return false end
						count = count + 1
					end
					return count == length
				end
				requireValue(type(data) == "table", "JSON must contain a house object.")
				local items = cloner == "Rage" and data.furniture or data.furnitures
				local houseType = cloner == "Rage" and data.building_type or data.buildingType

				if cloner == "Rage" then
					items = data.furniture; houseType = data.building_type
				end
				requireValue(type(items) == "table",
					"This file does not match " .. cloner .. ". Check the Source Cloner selection.")
				requireValue(type(houseType) == "string" and houseType:match("%S"), "Missing house type.")
				if cloner == "TBI" then requireValue(array(items, #items), "TBI furniture must be a list.") end
				local result = {
					furniture = {},
					textures = {},
					building_type = resolveExactHouseType(houseType),
					ambiance =
						data.ambiance
				}
				local count, cost = 0, 0
				for key, item in pairs(items) do
					requireValue(type(item) == "table" and type(item.id) == "string" and item.id ~= "",
						"Invalid furniture ID at " .. tostring(key))
					requireValue(array(item.cframe, 12), "Invalid CFrame for " .. item.id)
					for _, value in ipairs(item.cframe) do
						requireValue(finite(value),
							"Invalid CFrame number for " .. item.id)
					end
					requireValue(item.scale == nil or (finite(item.scale) and item.scale > 0),
						"Invalid scale for " .. item.id)
					requireValue(item.colors == nil or type(item.colors) == "table", "Invalid colors for " .. item.id)
					local converted = deepCopy(item)
					converted.colors = {}
					for channel, color in pairs(item.colors or {}) do
						local index = tonumber(channel)
						requireValue(index and index >= 1 and index % 1 == 0, "Invalid color index for " .. item.id)
						requireValue(array(color, 3), "Invalid RGB color for " .. item.id)
						for _, value in ipairs(color) do
							requireValue(finite(value) and value >= 0 and value <= 1,
								"RGB color outside 0-1 for " .. item.id)
						end
						requireValue(converted.colors[index] == nil, "Duplicate color index for " .. item.id)
						converted.colors[index] = color
					end

					result.furniture[tostring(key)] = converted
					count = count + 1
					local db = furnituresdb[item.id]
					cost = cost + (db and db.cost or 0)
				end
				requireValue(data.textures == nil or type(data.textures) == "table", "Invalid textures.")
				if cloner == "TBI" then
					local textures = data.textures or {}
					requireValue(array(textures, #textures), "TBI textures must be a list.")
					for _, entry in ipairs(textures) do
						requireValue(
							type(entry) == "table" and type(entry.room) == "string" and type(entry.id) == "string",
							"Invalid TBI texture entry.")
						requireValue(entry.type == "walls" or entry.type == "floors", "Unknown texture type.")
						result.textures[entry.room] = result.textures[entry.room] or {}
						requireValue(result.textures[entry.room][entry.type] == nil,
							"Duplicate texture for " .. entry.room)
						result.textures[entry.room][entry.type] = entry.id
					end
				else
					result.textures = deepCopy(data.textures or {})
				end
				for room, surfaces in pairs(result.textures) do
					requireValue(type(room) == "string" and type(surfaces) == "table", "Invalid room textures.")
					for surface, id in pairs(surfaces) do
						requireValue((surface == "walls" or surface == "floors") and type(id) == "string",
							"Invalid texture in " .. room)
						local db = texturesdb[surface] and texturesdb[surface][id]
						cost = cost + (db and db.cost or 0)
					end
				end
				requireValue(result.ambiance == nil or type(result.ambiance) == "table", "Invalid ambiance.")
				result.furniture_quantity = count
				result.total_cost = cost
				result.saved_by = "Cubix-HouseCloner"

				return serializeAutoPasteValue(deserializeFileValue(result)), count
			end

			ConverterTab:CreateDropdown({
				Name = "Source Cloner",
				Options = { "Rage", "TBI" },
				CurrentOption = { "Rage" },
				MultipleOptions = false,
				Flag = "ConverterSourceCloner",
				Callback = function(value)
					local choice = type(value) == "table" and value[1] or value
					if choice == "Rage" or choice == "TBI" then sourceCloner = choice end
				end,
			})
			ConverterTab:CreateInput({
				Name = "Search Convert Files",
				PlaceholderText = "Type to filter files...",
				RemoveTextAfterFocusLost = false,
				Callback = function(value)
					convertSearch = tostring(value or "")
					refreshSources()
				end,
			})
			sourceDropdown = ConverterTab:CreateDropdown({
				Name = "File to Convert",
				Options = {},
				CurrentOption = {},
				MultipleOptions = false,
				Flag = "ConverterFile",
				Callback = function(value) selectedFile = type(value) == "table" and value[1] or value end,
			})
			ConverterTab:CreateInput({
				Name = "Save As (optional)",
				PlaceholderText = "Defaults to source filename",
				RemoveTextAfterFocusLost = false,
				Callback = function(value) outputName = tostring(value or "") end,
			})
			ConverterTab:CreateButton({ Name = "Refresh Convert Files", Callback = refreshSources })
			ConverterTab:CreateButton({
				Name = "Convert & Save",
				Callback = function()
					if busy then return end
					if not selectedFile or selectedFile == "" then
						return Rayfield:Notify({
							Title = "Converter",
							Content =
							"Put a JSON file in HouseFS/Convert, refresh, and select it.",
							Duration = 5
						})
					end
					busy = true
					local ok, filename, count = pcall(function()
						ensureFolders()
						local sourceName = getBaseFileName(selectedFile)
						local raw = readfile(convertPath .. "/" .. sourceName)
						local decoded = HttpService:JSONDecode(raw)
						local converted, itemCount = convertSource(decoded, sourceCloner)
						local encoded = HttpService:JSONEncode(converted)
						local base = sanitizeFileName(outputName:match("%S") and outputName or sourceName)
						if not base then error("Enter a valid output filename.", 0) end
						local name, suffix = base .. ".json", 2
						while isfile(houseFilesPath .. "/" .. name) do
							name = base .. " (" .. suffix .. ").json"
							suffix = suffix + 1
						end
						local path = houseFilesPath .. "/" .. name
						writefile(path, encoded)
						if readfile(path) ~= encoded then error("Saved file verification failed: " .. name, 0) end
						return name, itemCount
					end)
					busy = false
					if not ok then
						status:Set("Conversion failed: " .. tostring(filename))
						return Rayfield:Notify({ Title = "Conversion Failed", Content = tostring(filename), Duration = 7 })
					end
					local refreshed = pcall(refreshFileDropdown)
					status:Set("Saved " .. filename .. " | " .. count .. " furniture items")
					Rayfield:Notify({
						Title = "Converted & Saved",
						Content = "HouseFS/Houses/" ..
							filename ..
							(refreshed and "\nAvailable in Saved Houses and Auto Paste." or "\nUse Refresh List to update Saved Houses."),
						Duration = 6
					})
				end
			})

			-----------------------------------------------------------------
			-- Export: Cubix file -> Rage / TBI
			-----------------------------------------------------------------
			local exportPath = houseFSPath .. "/Export"
			local exportTarget = "Rage"
			local exportDropdown
			local exportBusy = false
			local exportSearch = ""

			-- Color3 -> {r,g,b}; drops Instances/CFrames etc. (used for ambiance)
			local function plainColors(value)
				local t = typeof(value)
				if t == "Color3" then return { value.R, value.G, value.B } end
				if t == "table" then
					local out = {}
					for k, v in pairs(value) do
						local nv = plainColors(v)
						if nv ~= nil then out[type(k) == "number" and k or tostring(k)] = nv end
					end
					return out
				end
				if t == "CFrame" or t == "Vector3" or t == "Instance" or t == "function" then return nil end
				return value
			end

			local function exportItem(item)
				local out = serializeAutoPasteValue(item)
				if type(out) ~= "table" then error("Invalid furniture entry", 0) end

				-- CFrame -> 12 numbers
				if typeof(item.cframe) == "CFrame" then
					out.cframe = { item.cframe:GetComponents() }
				elseif type(item.cframe) == "table" and #item.cframe == 12 then
					out.cframe = item.cframe
				else
					error("Invalid CFrame for " .. tostring(item.id), 0)
				end

				-- Colors -> { ["1"] = {r,g,b}, ... }
				local colors = {}
				for index, color in pairs(item.colors or {}) do
					local r, g, b
					if typeof(color) == "Color3" then
						r, g, b = color.R, color.G, color.B
					elseif type(color) == "table" then
						r = color[1] or color.R or color.r
						g = color[2] or color.G or color.g
						b = color[3] or color.B or color.b
					end
					if r and g and b then
						colors[tostring(tonumber(index) or index)] = { r, g, b }
					end
				end
				out.colors = colors
				return out
			end

			local function exportHouse(houseData, target)
				local keys = {}
				for key in pairs(houseData.furniture or {}) do table.insert(keys, key) end
				table.sort(keys, function(a, b)
					local na, nb = tonumber(a), tonumber(b)
					if na and nb then return na < nb end
					return tostring(a) < tostring(b)
				end)

				local list = {}
				for _, key in ipairs(keys) do
					table.insert(list, exportItem(houseData.furniture[key]))
				end

				local houseType = getFileHouseType(houseData)
				local ambiance = houseData.ambiance and plainColors(houseData.ambiance) or nil

				local rooms = {}
				for room, surfaces in pairs(houseData.textures or {}) do
					if type(room) == "string" and type(surfaces) == "table" then
						table.insert(rooms, room)
					end
				end
				table.sort(rooms)

				if target == "Rage" then
					local furniture = {}
					for i, item in ipairs(list) do furniture[tostring(i)] = item end
					local textures = {}
					for _, room in ipairs(rooms) do
						local s = houseData.textures[room]
						textures[room] = {}
						if s.walls then textures[room].walls = s.walls end
						if s.floors then textures[room].floors = s.floors end
					end
					return {
						building_type = houseType,
						furniture = furniture,
						textures = textures,
						ambiance = ambiance,
					}, #list
				else -- TBI
					local textures = {}
					for _, room in ipairs(rooms) do
						local s = houseData.textures[room]
						if s.walls then table.insert(textures, { room = room, id = s.walls, type = "walls" }) end
						if s.floors then table.insert(textures, { room = room, id = s.floors, type = "floors" }) end
					end
					return {
						buildingType = houseType,
						furnitures = list,
						textures = textures,
						ambiance = ambiance,
					}, #list
				end
			end

			local function refreshExportFiles()
				local options = {}
				local listed, files = pcall(listfiles, houseFilesPath)
				if listed and type(files) == "table" then
					for _, path in ipairs(files) do
						local name = getBaseFileName(path)
						if (name:sub(-5) == ".json" or name:sub(-4) == ".txt" or name:sub(-4) == ".lua")
							and (exportSearch == "" or string.find(string.lower(name), string.lower(exportSearch), 1, true)) then
							table.insert(options, name)
						end
					end
				end
				table.sort(options, naturalSort)
				if exportDropdown then
					pcall(function() exportDropdown:Refresh(options, true) end)
				end
				return #options
			end

			ConverterTab:CreateSection("Export Cubix Files To Rage / TBI")

			ConverterTab:CreateDropdown({
				Name = "Export Format",
				Options = { "Rage", "TBI" },
				CurrentOption = { "Rage" },
				MultipleOptions = false,
				Flag = "ExportTargetFormat",
				Callback = function(value)
					local choice = type(value) == "table" and value[1] or value
					if choice == "Rage" or choice == "TBI" then exportTarget = choice end
				end,
			})

			ConverterTab:CreateInput({
				Name = "Search Export Files",
				PlaceholderText = "Type to filter files...",
				RemoveTextAfterFocusLost = false,
				Callback = function(value)
					exportSearch = tostring(value or "")
					refreshExportFiles()
				end,
			})

			exportDropdown = ConverterTab:CreateDropdown({
				Name = "Cubix File(s) to Export",
				Options = {},
				CurrentOption = {},
				MultipleOptions = true,
				Callback = function(_) end,
			})

			ConverterTab:CreateButton({
				Name = "Refresh Export List",
				Callback = function()
					local n = refreshExportFiles()
					Rayfield:Notify({ Title = "Export", Content = n .. " file(s) found", Duration = 2 })
				end,
			})

			ConverterTab:CreateButton({
				Name = "Export Selected",
				Callback = function()
					if exportBusy then return end
					local selected = exportDropdown.CurrentOption
					if type(selected) == "string" then selected = { selected } end
					if type(selected) ~= "table" or #selected == 0 then
						return Rayfield:Notify({ Title = "Export", Content = "Select at least one file", Duration = 3 })
					end

					exportBusy = true
					local target = exportTarget
					local done, failed = 0, 0

					pcall(function()
						if not isfolder(houseFSPath) then makefolder(houseFSPath) end
						if not isfolder(exportPath) then makefolder(exportPath) end
					end)

					for _, filename in ipairs(selected) do
						local ok, result = pcall(function()
							local houseData, loadErr = loadHouseDataFromFile(filename)
							if not houseData then error(loadErr or "Could not load file", 0) end
							local exported, count = exportHouse(houseData, target)
							local encoded = HttpService:JSONEncode(exported)

							local base = sanitizeFileName(getBaseFileName(filename)) or "house"
							local name, suffix = base .. " (" .. target .. ").json", 2
							while isfile(exportPath .. "/" .. name) do
								name = base .. " (" .. target .. " " .. suffix .. ").json"
								suffix += 1
							end
							writefile(exportPath .. "/" .. name, encoded)
							return name, count
						end)

						if ok then
							done += 1
							print("[Cubix Export] " .. tostring(filename) .. " -> HouseFS/Export/" .. tostring(result))
						else
							failed += 1
							warn("[Cubix Export] " .. tostring(filename) .. " failed: " .. tostring(result))
						end
						task.wait()
					end

					exportBusy = false
					status:Set("Exported " .. done .. " file(s) as " .. target .. " | Folder: HouseFS/Export")
					Rayfield:Notify({
						Title = "Export",
						Content = "Exported " .. done .. " as " .. target
							.. (failed > 0 and ("\n" .. failed .. " failed (see console)") or "")
							.. "\nSaved in HouseFS/Export",
						Duration = 6,
					})
				end,
			})

			refreshExportFiles()
			refreshSources()
		end
	end
	initializeFileManagementTabs()

	local function initializeScannerAndPreview()
		local ScannerTab = Window:CreateTab("Scanner", "search")
		local PreviewTab = Window:CreateTab("Ghost Preview", "eye")
		local scanRows = {}
		local scanDropdown
		local scanStatus
		local previewModel
		local previewBusy = false

		local function clearGhostPreview()
			if previewModel then pcall(function() previewModel:Destroy() end) end
			previewModel = nil
			local old = workspace:FindFirstChild("CubixGhostPreview")
			if old then old:Destroy() end
		end

		ScannerTab:CreateSection("Server House Scan")
		scanStatus = ScannerTab:CreateLabel("Status: Not scanned", "search")
		scanDropdown = ScannerTab:CreateDropdown({
			Name = "Scanned Houses", Options = {}, CurrentOption = {},
			Callback = function(option)
				local selected = type(option) == "table" and option[1] or option
				for _, row in ipairs(scanRows) do
					if row.label == selected then
						setscaninfo(row.furnitureCount or 0, row.furnitureValue or 0, 0, 0, "Unknown", row.kind or "-")
						break
					end
				end
			end,
		})

		local function scanAllServerHouses()
			task.spawn(function()
				table.clear(scanRows)
					pcall(function() scanStatus:Set("Status: Reading houses in this server...") end)
					local exteriors = {}
					local ok, data = pcall(function() return ClientData.get("house_exteriors") end)
					if ok and type(data) == "table" then
						for _, exterior in pairs(data) do
							if type(exterior) == "table" and exterior.house_id and exterior.player then
								table.insert(exteriors, exterior)
							end
						end
					end
					table.sort(exteriors, function(a, b)
						return tostring(a.player_name or ""):lower() < tostring(b.player_name or ""):lower()
					end)
					local ownManager = {}
					pcall(function() ownManager = ClientData.get("house_manager") or {} end)
					local ownById = {}
					for _, h in pairs(ownManager) do if type(h) == "table" then ownById[tostring(h.house_id)] = h end end
					local api = ReplicatedStorage:WaitForChild("API")
					local subscribe = api:FindFirstChild("HousingAPI/SubscribeToHouse")
					local getFurniture = api:FindFirstChild("HousingAPI/GetFurnitureWithinHouse")
					if subscribe then
						pcall(function() subscribe:FireServer(plr) end)
						task.wait(0.8)
					end
					for index, exterior in ipairs(exteriors) do
						local owner = exterior.player
						local ownerName = tostring(exterior.player_name or (typeof(owner) == "Instance" and owner.Name) or "Unknown")
						local houseId = exterior.house_id
						local count, value, readState = nil, nil, "Not readable (not your house)"
						if owner == plr and getFurniture then
							local success, reply = pcall(function() return getFurniture:InvokeServer(houseId) end)
							if success and type(reply) == "table" then
								count, value = 0, 0
								for _, wrapped in pairs(reply) do
									local item = type(wrapped) == "table" and (wrapped.data or wrapped) or nil
									if type(item) == "table" and item.id then
										count += 1
										local db = furnituresdb[item.id]
										if type(db) == "table" then value += tonumber(db.cost) or 0 end
									end
								end
								readState = "Read"
							else
								readState = "Read failed"
							end
						end
						local kind = tostring(exterior.building_type or exterior.kind or "Unknown")
						local label = string.format("%s | %s | #%s | %s", ownerName, kind, tostring(houseId), count and (tostring(count) .. " pieces / $" .. tostring(value)) or readState)
						table.insert(scanRows, { label = label, owner = owner, houseId = houseId, kind = kind, furnitureCount = count, furnitureValue = value })
						if index % 5 == 0 then task.wait(0.15) end
					end
					local options = {}
					for _, row in ipairs(scanRows) do table.insert(options, row.label) end
					pcall(function() scanDropdown:Refresh(options, true) end)
					pcall(function() scanStatus:Set("Status: Complete — " .. #scanRows .. " house(s) found in this server. Other players' private furniture is not exposed unless the game streams an accessible interior.") end)
					Rayfield:Notify({ Title = "Scan All Houses", Content = "Found " .. #scanRows .. " house(s) in this server.", Duration = 5 })
			end)
		end

		ScannerTab:CreateButton({ Name = "Scan All Houses in Server", Callback = scanAllServerHouses })
		ScannerTab:CreateButton({ Name = "Refresh Scan List", Callback = function()
			local options = {}
			for _, row in ipairs(scanRows) do table.insert(options, row.label) end
			pcall(function() scanDropdown:Refresh(options, true) end)
		end })
		ScannerTab:CreateParagraph({ Title = "Scan scope", Content = "Lists every house exterior currently published in your server. Furniture count and estimated value are read only for your own houses; other players' private layouts are not fetched or bypassed." })

		PreviewTab:CreateSection("Unlimited Ghost Preview")
		PreviewTab:CreateParagraph({ Title = "Loaded layout", Content = "Load a house layout first using your existing file or Pastebin controls, then build its preview here. The preview processes every furniture entry; it does not truncate the layout to a fixed piece count." })
		PreviewTab:CreateButton({ Name = "Build Full Ghost Preview", Callback = function()
			if previewBusy then return Rayfield:Notify({ Title = "Preview", Content = "A preview is already being built.", Duration = 3 }) end
			if type(savedhouse) ~= "table" or type(savedhouse.furniture) ~= "table" then
				return Rayfield:Notify({ Title = "Preview", Content = "Load a house layout first.", Duration = 4 })
			end
			local interior = workspace:FindFirstChild("HouseInteriors")
			local blueprint = interior and interior:FindFirstChild("blueprint")
			local houseModel = blueprint and blueprint:GetChildren()[1]
			local special = houseModel and houseModel:FindFirstChild("SpecialParts")
			local originPart = special and special:FindFirstChild("FurnitureOrigin")
			if not originPart then return Rayfield:Notify({ Title = "Preview", Content = "Enter a house first so its furniture origin is available.", Duration = 4 }) end
			clearGhostPreview()
			previewBusy = true
			task.spawn(function()
				local holder = Instance.new("Model")
				holder.Name = "CubixGhostPreview"
				holder.Parent = workspace
				previewModel = holder
				local highlight = Instance.new("Highlight")
				highlight.FillColor = Color3.fromRGB(115, 190, 255)
				highlight.OutlineColor = Color3.fromRGB(190, 225, 255)
				highlight.FillTransparency = 0.78
				highlight.OutlineTransparency = 0.15
				highlight.Parent = holder
				local origin = originPart.CFrame
				local total, made, skipped = 0, 0, 0
				for _, item in pairs(savedhouse.furniture) do
					total += 1
					if type(item) == "table" and typeof(item.cframe) == "CFrame" then
						local ghost = Instance.new("Part")
						ghost.Name = "FurnitureGhost_" .. tostring(item.id or total)
						ghost.Anchored = true
						ghost.CanCollide, ghost.CanTouch, ghost.CanQuery = false, false, false
						ghost.Material = Enum.Material.ForceField
						ghost.Color = Color3.fromRGB(115, 190, 255)
						ghost.Transparency = 0.48
						local scale = tonumber(item.scale) or 1
						ghost.Size = Vector3.new(2, 2, 2) * math.clamp(scale, 0.1, 10)
						ghost.CFrame = origin * item.cframe
						ghost.Parent = holder
						made += 1
					else
						skipped += 1
					end
					if made % 25 == 0 then task.wait() end
				end
				previewBusy = false
				Rayfield:Notify({ Title = "Ghost Preview", Content = string.format("Previewed %d/%d entries%s. Blue boxes are placement markers, not exact furniture models.", made, total, skipped > 0 and ("; skipped " .. skipped) or ""), Duration = 6 })
			end)
		end })
		PreviewTab:CreateButton({ Name = "Clear Ghost Preview", Callback = function()
			clearGhostPreview()
			Rayfield:Notify({ Title = "Ghost Preview", Content = "Preview cleared.", Duration = 2 })
		end })
	end
	initializeScannerAndPreview()

	local function initializeTeleportAndStartup()
		local Teleport = Window:CreateTab("Teleport", "map-pin")
		Teleport:CreateSection("House Teleports")

		local function loadinterior(interiortype, name)
			local load = require(game:GetService("ReplicatedStorage").Fsys).load
			local interiors = load("InteriorsM")
			local enter = interiors.enter
			if interiortype == "interior" then
				enter(name, "", {})
				return
			end
			if interiortype == "house" then enter("housing", "MainDoor", { house_owner = name }) end
		end

		local function getplayernames()
			local players = Players:GetPlayers()
			local names = table.create(#players)
			for i, player in ipairs(players) do names[i] = player.Name end
			return names
		end

		local selectedplayer = Teleport:CreateDropdown({
			Name = "Select Player",
			Options = getplayernames(),
			CurrentOption = { getplayernames()[1] },
			MultipleOptions = false,
			Flag = "TeleportPlayer",
			Callback = function(_) end,
		})

		Players.PlayerAdded:Connect(function() selectedplayer:Refresh(getplayernames()) end)
		Players.PlayerRemoving:Connect(function() selectedplayer:Refresh(getplayernames()) end)

		Teleport:CreateButton({
			Name = "Enter House",
			Callback = function()
				local target = Players:FindFirstChild(selectedplayer.CurrentOption[1])
				if target then loadinterior("house", target) end
			end,
		})

		Teleport:CreateButton({
			Name = "Teleport to My House",
			Callback = function()
				local lp = Players.LocalPlayer
				if lp then loadinterior("house", lp) end
			end,
		})

		refreshOwnedHouses()

		pcall(function()
			ClientData.register_callback_plus_existing("house_manager", function()
				refreshOwnedHouses()
			end)
		end)

		task.spawn(function()
			local lastSignature = nil

			local function getHouseManagerSignature()
				local parts = {}
				local ok, manager = pcall(function()
					return ClientData.get("house_manager") or {}
				end)

				if not ok or type(manager) ~= "table" then
					return nil
				end

				for _, house in pairs(manager) do
					table.insert(parts,
						tostring(house.house_id or "")
						.. "|" .. tostring(house.name or "")
						.. "|" .. tostring(house.building_type or house.kind or house.type or "")
					)
				end

				table.sort(parts)
				return table.concat(parts, ";")
			end

			while true do
				local signature = getHouseManagerSignature()
				if signature ~= nil and signature ~= lastSignature then
					lastSignature = signature
					refreshOwnedHouses()
				end
				task.wait(2)
			end
		end)

		pasteHistory = safeReadJSON(pasteHistoryPath) or {}
		freshPurchases = safeReadJSON(freshPurchasesPath) or {}
		pasteCheckpoint = safeReadJSON(pasteCheckpointPath)
		if pasteCheckpoint and pasteCheckpoint.state == "idle" then pasteCheckpoint = nil end

		-- Load all saved settings through Rayfield's official config system.
		task.spawn(function()
			-- Wait for the house list so saved target houses can be matched by name
			local deadline = tick() + 8
			while tick() < deadline do
				local ok, m = pcall(function() return ClientData.get("house_manager") end)
				if ok and type(m) == "table" and next(m) then break end
				task.wait(0.25)
			end
			refreshOwnedHouses()

			local ok, err = pcall(function() Rayfield:LoadConfiguration() end)
			if not ok then warn("[Cubix] LoadConfiguration failed: " .. tostring(err)) end

			refreshPlayers()
			rebuildQueueLabel()
			setAPFileInfo()
			autoPasteConfigReady = true -- from here on, changes are saved
		end)

		task.spawn(function()
			local deadline = tick() + 10
			repeat
				local ok = pcall(function()
					ClientData.get("inventory")
				end)
				if ok then break end
				task.wait(0.25)
			until tick() >= deadline

			ensureTradeLicense()
			task.wait(1)
			ensureTradeLicenseInHotbar()
		end)

		Rayfield:Notify({ Title = "Cubix", Content = "Loaded successfully!", Duration = 5 })
	end
	initializeTeleportAndStartup()
end

local startupOk, startupErr = xpcall(loadMain, function(err)
	local trace = (debug and type(debug.traceback) == "function") and debug.traceback(tostring(err), 2) or tostring(err)
	warn("[Cubix Mobile Startup Error] " .. trace)
	return trace
end)
if not startupOk then
	warn("[Cubix] Startup failed. See the error printed above: " .. tostring(startupErr))
end
