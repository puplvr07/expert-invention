-- Places the spawn inside the forest (see MapLayout) and tells clients where
-- the mirror lair is (Workspace attribute "LairPosition", used by the tutorial).
local Players = game:GetService("Players")
local MapLayout = require(script.Parent:WaitForChild("MapLayout"))

MapLayout.ApplySpawn()
local lair = MapLayout.LairSpot()
if lair then
	workspace:SetAttribute("LairPosition", lair)
end
workspace:SetAttribute("MapReady", true)

-- Anyone who appeared before the forest was mapped goes to the new spawn
for _, player in ipairs(Players:GetPlayers()) do
	if player.Character then
		task.spawn(function()
			player:LoadCharacter()
		end)
	end
end
