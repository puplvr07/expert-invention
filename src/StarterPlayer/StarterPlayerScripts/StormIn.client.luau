-- Input for Lightning Storm: press its slot key to channel a moving beam of
-- lightning from the staff; cursor aim is streamed while the channel lasts.
local AimAssist = require(game:GetService("ReplicatedStorage"):WaitForChild("AimAssist"))
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local stormEvent = ReplicatedStorage:WaitForChild("StormEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local COOLDOWN = 12
local MANA_COST = 45
local CHANNEL_TIME = 2.4
local onCooldown = false
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local key = Loadout.KeyFor(player, "Storm")
	if key and input.KeyCode == key and not onCooldown then
		local currentMana = player:GetAttribute("Mana") or 0
		if currentMana < MANA_COST then return end
		onCooldown = true
		stormEvent:FireServer("Start", AimAssist.GetAim())
		local channelEndsAt = os.clock() + CHANNEL_TIME
		task.spawn(function()
			while os.clock() < channelEndsAt do
				task.wait(0.08)
				stormEvent:FireServer("Aim", AimAssist.GetAim())
			end
		end)
		task.wait(COOLDOWN)
		onCooldown = false
	end
end)
