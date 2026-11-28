-- Remembers whether each player has seen the beginner tutorial, so it is only
-- offered on their first visit. (They can always reopen it with the Guide
-- button or H.) Uses a DataStore; if DataStores aren't available (e.g. Studio
-- without API access) the tutorial is simply offered every visit.
local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local tutorialEvent = ReplicatedStorage:FindFirstChild("TutorialEv")
if not tutorialEvent then
	tutorialEvent = Instance.new("RemoteEvent")
	tutorialEvent.Name = "TutorialEv"
	tutorialEvent.Parent = ReplicatedStorage
end

local okStore, store = pcall(function()
	return DataStoreService:GetDataStore("TutorialSeen_v1")
end)
if not okStore then
	store = nil
end

local function key(player: Player): string
	return "u" .. player.UserId
end

local function load(player: Player)
	local seen = false
	if store then
		local ok, value = pcall(function()
			return store:GetAsync(key(player))
		end)
		seen = ok and value == true
	end
	if player.Parent then
		player:SetAttribute("TutorialSeen", seen)
	end
end
Players.PlayerAdded:Connect(load)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(load, p)
end

tutorialEvent.OnServerEvent:Connect(function(player, action)
	if action ~= "Seen" or player:GetAttribute("TutorialSeen") == true then
		return
	end
	player:SetAttribute("TutorialSeen", true)
	if store then
		task.spawn(pcall, function()
			store:SetAsync(key(player), true)
		end)
	end
end)
