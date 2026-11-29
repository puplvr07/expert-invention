-- F (hold): raise the hexagon shield toward the cursor; release to lower it.
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local shieldEvent = ReplicatedStorage:WaitForChild("ShieldEv")

local holding = false

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.F or holding then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 then
		return
	end
	holding = true
	shieldEvent:FireServer("Raise", (AimAssist.GetAim()))
	task.spawn(function()
		while holding do
			task.wait(0.1)
			if holding then
				shieldEvent:FireServer("Aim", (AimAssist.GetAim()))
			end
		end
	end)
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == Enum.KeyCode.F and holding then
		holding = false
		shieldEvent:FireServer("Lower")
	end
end)
