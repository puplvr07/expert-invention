local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer
local flightEvent = ReplicatedStorage:WaitForChild("FlightEv")
local flightAnimObject = ReplicatedStorage:WaitForChild("FlightAnimation")

assert(
	flightAnimObject:IsA("Animation"),
	"FlightAnimation must be an Animation with its AnimationId set"
)

local SEND_INTERVAL = 1 / 30
local USE_FLIGHT_ANIMATION = false

local character
local humanoid
local animator
local animate

local isFlying = false
local startPending = false
local requestId = 0

local animTrack
local flyConnection
local animationConnection
local stateConnection
local deathConnection

local animateWasEnabled = true
local defaultAnimationIds = {}

local function isDefaultTrack(track)
	if track == animTrack then
		return false
	end

	return track.Priority == Enum.AnimationPriority.Core
		or (
			track.Animation
			and defaultAnimationIds[track.Animation.AnimationId] == true
		)
end

local function getMoveDirection()
	local camera = workspace.CurrentCamera

	if not camera or UserInputService:GetFocusedTextBox() then
		return Vector3.zero
	end

	local direction = Vector3.zero

	if UserInputService:IsKeyDown(Enum.KeyCode.W) then
		direction += camera.CFrame.LookVector
	end

	if UserInputService:IsKeyDown(Enum.KeyCode.S) then
		direction -= camera.CFrame.LookVector
	end

	if UserInputService:IsKeyDown(Enum.KeyCode.D) then
		direction += camera.CFrame.RightVector
	end

	if UserInputService:IsKeyDown(Enum.KeyCode.A) then
		direction -= camera.CFrame.RightVector
	end

	if UserInputService:IsKeyDown(Enum.KeyCode.Space) then
		direction += Vector3.yAxis
	end

	if UserInputService:IsKeyDown(Enum.KeyCode.LeftShift) then
		direction -= Vector3.yAxis
	end

	if direction.Magnitude > 0 then
		return direction.Unit
	end

	return Vector3.zero
end

local function clearLocalFlight()
	isFlying = false
	startPending = false
	requestId += 1

	if flyConnection then
		flyConnection:Disconnect()
		flyConnection = nil
	end

	if animationConnection then
		animationConnection:Disconnect()
		animationConnection = nil
	end

	if animTrack then
		local oldTrack = animTrack
		animTrack = nil

		oldTrack:Stop(0.15)

		task.delay(0.2, function()
			oldTrack:Destroy()
		end)
	end

	if animate and animate.Parent then
		animate.Enabled = animateWasEnabled
	end
end

local function stopFlight()
	local shouldNotify = isFlying
		or startPending
		or (
			character
			and character:GetAttribute("IsFlying") == true
		)

	clearLocalFlight()

	if shouldNotify then
		flightEvent:FireServer("Stop")
	end
end

local function beginLocalFlight()
	if isFlying then
		return
	end

	if not character or not humanoid or not animator
		or humanoid.Health <= 0 then
		stopFlight()
		return
	end

	startPending = false
	requestId += 1

	local success, track = pcall(function()
		return animator:LoadAnimation(flightAnimObject)
	end)

	if not success then
		warn("Could not load FlightAnimation:", track)
		stopFlight()
		return
	end

	isFlying = true
	animTrack = track

	table.clear(defaultAnimationIds)

	if animate and animate.Parent then
		animateWasEnabled = animate.Enabled

		for _, instance in ipairs(animate:GetDescendants()) do
			if instance:IsA("Animation") then
				defaultAnimationIds[instance.AnimationId] = true
			end
		end

		animate.Enabled = false
	end

	-- Stop default animations that were already playing.
	for _, playingTrack in ipairs(animator:GetPlayingAnimationTracks()) do
		if isDefaultTrack(playingTrack) then
			playingTrack:Stop(0.1)
		end
	end

	-- Stop any default animation that starts during flight.
	animationConnection = animator.AnimationPlayed:Connect(function(playingTrack)
		if isFlying and isDefaultTrack(playingTrack) then
			playingTrack:Stop(0)
		end
	end)

	track.Priority = Enum.AnimationPriority.Action

	-- Loop temporarily so the track cannot finish while its
	-- length is loading. It will freeze near its final pose.
	track.Looped = true
	-- The staff-riding pose (StaffAnim "Fly") replaces the uploaded flight
	-- animation. Set USE_FLIGHT_ANIMATION to true to bring it back.
	if USE_FLIGHT_ANIMATION then
		track:Play(0.2, 1, 1)
	end

	task.spawn(function()
		while isFlying and animTrack == track and track.IsPlaying do
			local length = track.Length

			if length > 0 then
				local holdPoint = math.max(0, length - 0.05)

				if track.TimePosition >= holdPoint then
					track.TimePosition = holdPoint
					return
				end
			end

			RunService.Heartbeat:Wait()
		end
	end)

	-- Use elapsed time instead of assuming a fixed frame rate.
	local elapsed = 0

	flyConnection = RunService.Heartbeat:Connect(function(deltaTime)
		if not isFlying then
			return
		end

		elapsed += deltaTime

		if elapsed < SEND_INTERVAL then
			return
		end

		elapsed %= SEND_INTERVAL

		local camera = workspace.CurrentCamera

		if camera then
			flightEvent:FireServer(
				"Move",
				getMoveDirection(),
				camera.CFrame.LookVector
			)
		end
	end)
end

local function updateServerFlightState()
	if not character then
		return
	end

	if character:GetAttribute("IsFlying") == true
		and humanoid and humanoid.Health > 0 then
		beginLocalFlight()
	else
		clearLocalFlight()
	end
end

local function startFlight()
	if isFlying or startPending then
		return
	end

	if not character or not humanoid or not animator
		or humanoid.Health <= 0 then
		return
	end

	local mana = player:GetAttribute("Mana")

	if typeof(mana) == "number" and mana < 1 then
		return
	end

	startPending = true
	requestId += 1

	local thisRequest = requestId

	flightEvent:FireServer("Start")

	-- The animation starts after the server confirms IsFlying.
	-- Allow another attempt if the server rejects the request.
	task.delay(2, function()
		if startPending and requestId == thisRequest then
			startPending = false
		end
	end)
end

local function bindCharacter(newCharacter)
	clearLocalFlight()

	if stateConnection then
		stateConnection:Disconnect()
		stateConnection = nil
	end

	if deathConnection then
		deathConnection:Disconnect()
		deathConnection = nil
	end

	character = newCharacter
	humanoid = nil
	animator = nil
	animate = nil

	local newHumanoid = newCharacter:WaitForChild("Humanoid")
	local newAnimator = newHumanoid:WaitForChild("Animator")
	local newAnimate = newCharacter:WaitForChild("Animate")

	-- Ignore an old character if a respawn occurred while waiting.
	if character ~= newCharacter then
		return
	end

	humanoid = newHumanoid
	animator = newAnimator
	animate = newAnimate
	animateWasEnabled = animate.Enabled

	stateConnection =
		character:GetAttributeChangedSignal("IsFlying"):Connect(
			updateServerFlightState
		)

	deathConnection = humanoid.Died:Connect(stopFlight)

	updateServerFlightState()
end

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end

	if input.KeyCode == Enum.KeyCode.LeftControl or input.KeyCode == Enum.KeyCode.RightControl then
		if isFlying or startPending then
			stopFlight()
		else
			startFlight()
		end
	end
end)

------------------------------------------------------------ flying feel
-- Speed lines rushing past the camera, wind trails off the rider and a
-- gentle shake that grows with speed. All local, only you see them.
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))

local windPart = Instance.new("Part")
windPart.Name = "FlightWind"
windPart.Anchored = true
windPart.CanCollide = false
windPart.CanQuery = false
windPart.CanTouch = false
windPart.Transparency = 1
windPart.Size = Vector3.new(26, 16, 2)
local speedLines = Instance.new("ParticleEmitter")
speedLines.Shape = Enum.ParticleEmitterShape.Box
speedLines.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
speedLines.EmissionDirection = Enum.NormalId.Back -- toward the camera
speedLines.Orientation = Enum.ParticleOrientation.VelocityParallel
speedLines.Color = ColorSequence.new(Color3.fromRGB(235, 245, 255))
speedLines.LightEmission = 0.6
speedLines.LightInfluence = 0
speedLines.Lifetime = NumberRange.new(0.18, 0.3)
speedLines.Speed = NumberRange.new(70, 110)
speedLines.SpreadAngle = Vector2.new(4, 4)
speedLines.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.5, 0.09), NumberSequenceKeypoint.new(1, 0) })
speedLines.Squash = NumberSequence.new(-4)
speedLines.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 1),
	NumberSequenceKeypoint.new(0.3, 0.55),
	NumberSequenceKeypoint.new(1, 1),
})
speedLines.Rate = 0
speedLines.Parent = windPart
local windFolder = workspace:FindFirstChild("LocalMagicFX") or Instance.new("Folder")
windFolder.Name = "LocalMagicFX"
windFolder.Parent = workspace
windPart.Parent = windFolder

-- Thin white trails streaming off the feet and the staff tip
local windTrails = {}
local function clearWindTrails()
	for _, t in ipairs(windTrails) do
		t:Destroy()
	end
	table.clear(windTrails)
end
local function addWindTrail(part: Instance?, offset: Vector3)
	if not part or not part:IsA("BasePart") then
		return
	end
	local a0 = Instance.new("Attachment")
	a0.Position = offset + Vector3.new(0, 0.08, 0)
	a0.Parent = part
	local a1 = Instance.new("Attachment")
	a1.Position = offset - Vector3.new(0, 0.08, 0)
	a1.Parent = part
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.FaceCamera = true
	trail.LightEmission = 0.4
	trail.Lifetime = 0.35
	trail.Color = ColorSequence.new(Color3.fromRGB(240, 248, 255))
	trail.Transparency = NumberSequence.new(1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = part
	table.insert(windTrails, a0)
	table.insert(windTrails, a1)
	table.insert(windTrails, trail)
end

local trailsFor = nil
RunService.RenderStepped:Connect(function()
	local camera = workspace.CurrentCamera
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local speed = (isFlying and root) and root.AssemblyLinearVelocity.Magnitude or 0
	local t = math.clamp((speed - 8) / 60, 0, 1.2)

	-- Speed lines in front of the camera, angled into the direction of travel
	if camera and root and isFlying and speed > 1 then
		local vel = root.AssemblyLinearVelocity.Unit
		local camPos = camera.CFrame.Position
		windPart.CFrame = CFrame.lookAt(camPos + vel * 22, camPos + vel * 40)
		speedLines.Rate = 140 * t
	else
		speedLines.Rate = 0
	end

	-- Wind trails on the rider
	if isFlying and character and trailsFor ~= character then
		clearWindTrails()
		trailsFor = character
		addWindTrail(character:FindFirstChild("LeftFoot"), Vector3.zero)
		addWindTrail(character:FindFirstChild("RightFoot"), Vector3.zero)
		local staff = character:FindFirstChild("Staff")
		addWindTrail(staff and staff:FindFirstChild("StaffHead"), Vector3.zero)
	elseif not isFlying and trailsFor then
		clearWindTrails()
		trailsFor = nil
	end
	for _, item in ipairs(windTrails) do
		if item:IsA("Trail") then
			item.Transparency = NumberSequence.new(1 - 0.55 * math.min(1, t), 1)
		end
	end

	-- A light rumble that builds with speed
	if isFlying and t > 0.05 then
		StaffAnim.AddShake(0.1 + 0.3 * math.min(1, t))
	end
end)

-- Field of view widens with flight speed for a sense of rush.
local BASE_FOV = 70
RunService.RenderStepped:Connect(function(dt)
	local camera = workspace.CurrentCamera
	if not camera then
		return
	end
	local goal = BASE_FOV
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if isFlying and root then
		goal = BASE_FOV + math.clamp(root.AssemblyLinearVelocity.Magnitude / 65, 0, 1.2) * 12
	end
	if math.abs(camera.FieldOfView - goal) > 0.05 then
		camera.FieldOfView += (goal - camera.FieldOfView) * math.min(1, 4 * dt)
	end
end)

player.CharacterAdded:Connect(bindCharacter)

player.CharacterRemoving:Connect(function(oldCharacter)
	if character == oldCharacter then
		stopFlight()
		character = nil
	end
end)

if player.Character then
	task.spawn(bindCharacter, player.Character)
end
