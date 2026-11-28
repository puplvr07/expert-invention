-- Stores each player's spell loadout (max 5 spells + the shield) and saves
-- it between visits. Clients change it from the Spellbook (LoadoutEv).
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))

local loadoutEvent = ReplicatedStorage:FindFirstChild("LoadoutEv")
if not loadoutEvent then
	loadoutEvent = Instance.new("RemoteEvent")
	loadoutEvent.Name = "LoadoutEv"
	loadoutEvent.Parent = ReplicatedStorage
end

local okStore, store = pcall(function()
	return DataStoreService:GetDataStore("Loadout_v1")
end)
if not okStore then
	store = nil
end

local function key(player: Player): string
	return "u" .. player.UserId
end

local function load(player: Player)
	-- Wait for the tier so exclusive spells (the creator's golem) are allowed
	local t0 = os.clock()
	while player.Parent and player:GetAttribute("Tier") == nil and os.clock() - t0 < 10 do
		task.wait(0.2)
	end
	local list = nil
	if store then
		local ok, value = pcall(function()
			return store:GetAsync(key(player))
		end)
		if ok and typeof(value) == "string" then
			list = Loadout.Sanitize(player, string.split(value, ","))
		end
	end
	if not list or #list == 0 then
		list = Loadout.Default(player)
	end
	if player.Parent then
		player:SetAttribute("Loadout", Loadout.Encode(list))
	end
end

Players.PlayerAdded:Connect(load)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(load, p)
end

local lastSave: { [Player]: number } = {}
loadoutEvent.OnServerEvent:Connect(function(player, list)
	if typeof(list) ~= "table" then
		return
	end
	local clean = Loadout.Sanitize(player, list)
	local encoded = Loadout.Encode(clean)
	player:SetAttribute("Loadout", encoded)
	-- Save, at most every few seconds
	if store and os.clock() - (lastSave[player] or 0) > 4 then
		lastSave[player] = os.clock()
		task.spawn(pcall, function()
			store:SetAsync(key(player), encoded)
		end)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	local encoded = player:GetAttribute("Loadout")
	if store and typeof(encoded) == "string" then
		pcall(function()
			store:SetAsync(key(player), encoded)
		end)
	end
	lastSave[player] = nil
end)
