local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local player = Players.LocalPlayer
local camera = workspace.CurrentCamera
local beamEvent = ReplicatedStorage:WaitForChild("BeamEv")
local beamAnimObject = script:FindFirstChild("BeamAnimation") or ReplicatedStorage:FindFirstChild("BeamAnimation")

local USE_UPLOADED_ANIMATION = false
local TAP_TIME = 0.2 -- release R faster than this to fire a Zoltraak instead
local rHeld = false
local rPressId = 0
local isChanneling = false
local aimThread = nil
local activeAnimTrack = nil

local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local heldKey: Enum.KeyCode? = nil

-- Aim assist / lock-on picks the target (falls back to the cursor)
local function getTargetPosition()
	return (AimAssist.GetAim())
end

local function stopChanneling()
	if not isChanneling then return end
	isChanneling = false

	if aimThread then
		task.cancel(aimThread)
		aimThread = nil
	end

	if activeAnimTrack then
		activeAnimTrack:Stop(0.2)
		activeAnimTrack = nil
	end

	beamEvent:FireServer("Stop")
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end

	local key = Loadout.KeyFor(player, "Zoltraak")
	if key and input.KeyCode == key and not isChanneling then
		heldKey = key
		local currentMana = player:GetAttribute("Mana") or 0
		if currentMana < 5 then return end

		local character = player.Character
		if not character or not character:FindFirstChild("HumanoidRootPart") then return end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")

		-- Tap R = Zoltraak, hold R = channel the beam.
		local pressId = (rPressId or 0) + 1
		rPressId = pressId
		rHeld = true
		task.wait(TAP_TIME)
		if rPressId ~= pressId then
			return
		end
		if not rHeld then
			beamEvent:FireServer("Zoltraak", getTargetPosition())
			return
		end

		isChanneling = true

		-- The staff Channel animation (StaffAnim) now handles the pose.
		-- Set USE_UPLOADED_ANIMATION to true to also play BeamAnimation.
		if USE_UPLOADED_ANIMATION and animator and beamAnimObject then
			local success, track = pcall(function()
				return animator:LoadAnimation(beamAnimObject)
			end)
			if success and track then
				track.Priority = Enum.AnimationPriority.Action
				track.Looped = false
				track:Play(0.15)
				activeAnimTrack = track

				task.spawn(function()
					local holdTime = math.max(0.05, track.Length - 0.05)
					task.wait(holdTime)
					if isChanneling and activeAnimTrack == track and track.IsPlaying then
						track:AdjustSpeed(0)
					end
				end)
			end
		end

		beamEvent:FireServer("Start", getTargetPosition())

		-- Active 30Hz aim synchronization loop
		aimThread = task.spawn(function()
			while isChanneling do
				task.wait(0.033)
				if isChanneling then
					beamEvent:FireServer("Aim", getTargetPosition())
				end
			end
		end)
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == heldKey then
		rHeld = false
		if isChanneling then
			stopChanneling()
		end
	end
end)

player:GetAttributeChangedSignal("Mana"):Connect(function()
	local mana = player:GetAttribute("Mana") or 0
	if mana <= 0 and isChanneling then
		stopChanneling()
	end
end)
