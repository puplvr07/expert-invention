-- Input for Lightning Storm: press its slot key to channel a moving beam of
-- lightning from the staff; cursor aim is streamed while the channel lasts.
local AimAssist = require(game:GetService("ReplicatedStorage"):WaitForChild("AimAssist"))
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local stormEvent = ReplicatedStorage:WaitForChild("StormEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local COOLDOWN = 12
local MANA_COST = 45
local CHANNEL_TIME = 2.4
local AIM_RAY_DISTANCE = 90
local AIM_SEND_INTERVAL = 0.03
local AIM_SEND_THRESHOLD = 0.35
local onCooldown = false

local function getStormAim(): Vector3
	local aim, target, rayDirection = AimAssist.GetAim()
	if not target and rayDirection then
		local char = player.Character
		local tip = char and StaffAnim.GetTip(char)
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local camera = workspace.CurrentCamera
		local source = tip or (root and root.Position) or (camera and camera.CFrame.Position) or Vector3.zero
		return source + rayDirection * AIM_RAY_DISTANCE
	end
	return aim
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local key = Loadout.KeyFor(player, "Storm")
	if key and input.KeyCode == key and not onCooldown then
		local currentMana = player:GetAttribute("Mana") or 0
		if currentMana < MANA_COST then return end
		onCooldown = true
		local initialAim = getStormAim()
		stormEvent:FireServer("Start", initialAim)
		local channelEndsAt = os.clock() + CHANNEL_TIME
		task.spawn(function()
			local lastSentAim = initialAim
			while os.clock() < channelEndsAt do
				task.wait(AIM_SEND_INTERVAL)
				local aim = getStormAim()
				if (aim - lastSentAim).Magnitude >= AIM_SEND_THRESHOLD then
					stormEvent:FireServer("Aim", aim)
					lastSentAim = aim
				end
			end
		end)
		task.wait(COOLDOWN)
		onCooldown = false
	end
end)
