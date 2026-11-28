-- V: summon an Earth Golem from the ground in front of you (creator only).
-- Press V again while one is out to summon a fresh one (cooldown permitting).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local golemEvent = ReplicatedStorage:WaitForChild("GolemEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Loadout.KeyFor(player, "Golem") then
		return
	end
	if player:GetAttribute("ExclusiveSpells") ~= true then
		return
	end
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	golemEvent:FireServer("Summon")
end)
