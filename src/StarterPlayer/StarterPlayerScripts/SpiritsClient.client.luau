local AimAssist = require(game:GetService("ReplicatedStorage"):WaitForChild("AimAssist"))
-- Q: summon spirits (F is used by flight).
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local summonEvent = ReplicatedStorage:WaitForChild("SummonSpirit")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local COOLDOWN = 8
local MANA_COST = 25
local onCooldown = false
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local key = Loadout.KeyFor(player, "Spirits")
	if key and input.KeyCode == key and not onCooldown then
		local currentMana = player:GetAttribute("Mana") or 0
		if currentMana < MANA_COST then return end
		onCooldown = true
		summonEvent:FireServer((AimAssist.GetAim()))
		task.wait(COOLDOWN)
		onCooldown = false
	end
end)
