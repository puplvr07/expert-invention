-- Input for Lightning Storm: press the slot key and the staff starts
-- channeling, firing bolts of lightning in many directions.
local AimAssist = require(game:GetService("ReplicatedStorage"):WaitForChild("AimAssist"))
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local stormEvent = ReplicatedStorage:WaitForChild("StormEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local COOLDOWN = 12
local MANA_COST = 45
local onCooldown = false
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local key = Loadout.KeyFor(player, "Storm")
	if key and input.KeyCode == key and not onCooldown then
		local currentMana = player:GetAttribute("Mana") or 0
		if currentMana < MANA_COST then return end
		onCooldown = true
		stormEvent:FireServer((AimAssist.GetAim()))
		task.wait(COOLDOWN)
		onCooldown = false
	end
end)
