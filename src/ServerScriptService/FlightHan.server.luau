local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local flightEvent = ReplicatedStorage:WaitForChild("FlightEv")
assert(flightEvent:IsA("RemoteEvent"), "FlightEv must be a RemoteEvent")

local FLY_SPEED = 65
local MANA_DRAIN_PER_SECOND = 10
local TICK_RATE = 0.1
local MANA_PER_TICK = MANA_DRAIN_PER_SECOND * TICK_RATE

-- No extra 180-degree rotation.
local VFX_OFFSET = CFrame.new(0, -0.6, 0)

local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local RunService = game:GetService("RunService")

-- Flight feel
local LIFT_SPEED = 30 -- upward speed during takeoff
local LIFT_TIME = 0.45 -- how long the takeoff push lasts
local ACCELERATION = 4.5 -- higher = snappier speed changes
local TURN_RATE = 4 -- radians per second the heading can turn
local MAX_BANK = 0.65 -- radians of roll when swerving
local BANK_PER_TURN = 0.3 -- roll per (radian/second) of turning

-- Swap for your own sounds if you like.
local FLIGHT_SOUNDS = {
	Takeoff = { Id = "rbxassetid://9120769331", Volume = 0.7, Speed = 1.1 }, -- "Wind Whoosh Sonic Boom Low End Impact 1"
	Wind = { Id = "rbxassetid://9125742262", Volume = 0.45, Speed = 1 }, -- "Plasma Trails Constant Airy Whooshing Windy"
	Land = { Id = "rbxassetid://9113077473", Volume = 0.5, Speed = 1.2 }, -- "Air Whoosh Heavy Bys And Impacts 2"
}

local function playSound(kind: string, parent: Instance, looped: boolean?): Sound
	local cfg = FLIGHT_SOUNDS[kind]
	local s = Instance.new("Sound")
	s.Name = "Flight" .. kind
	s.SoundId = cfg.Id
	s.Volume = cfg.Volume
	s.PlaybackSpeed = cfg.Speed
	s.Looped = looped == true
	-- Same carry as every spell sound (see ClientFX.ApplyRolloff)
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 40
	s.RollOffMaxDistance = 800
	s.Parent = parent
	s:Play()
	if not looped then
		game:GetService("Debris"):AddItem(s, 4)
	end
	return s
end

local activeFlights = {}
local VFXColorizer

-- Load the optional colorizer separately so it cannot block
-- the RemoteEvent listener from connecting.
task.spawn(function()
	local module = ReplicatedStorage:WaitForChild("VFXColorizer", 10)
	if not module then
		warn("VFXColorizer not found; using template colors")
		return
	end

	local success, result = pcall(require, module)
	if success and type(result) == "table"
		and type(result.Apply) == "function" then
		VFXColorizer = result
	else
		warn("Could not load VFXColorizer:", result)
	end
end)

local function isFiniteNumber(value)
	return type(value) == "number"
		and value == value
		and math.abs(value) < math.huge
end

local function isValidVector(value)
	return typeof(value) == "Vector3"
		and isFiniteNumber(value.X)
		and isFiniteNumber(value.Y)
		and isFiniteNumber(value.Z)
end

local function getMana(player)
	local mana = player:GetAttribute("Mana")

	if not isFiniteNumber(mana) then
		mana = 100
		player:SetAttribute("Mana", mana)
	end

	return math.max(0, mana)
end

local function configureEffect(instance, color)
	if instance:IsA("BasePart") then
		instance.CanCollide = false
		instance.CanQuery = false
		instance.CanTouch = false
		instance.Massless = true
		instance.Anchored = false

	elseif instance:IsA("ParticleEmitter") then
		instance.Enabled = true
		instance.Color = ColorSequence.new(color)
		instance.Rate = math.max(instance.Rate, 20)
		instance.Speed = NumberRange.new(
			instance.Speed.Min * 0.8,
			instance.Speed.Max * 0.8
		)
		instance.LightEmission = 0.5
		instance.LightInfluence = 0

	elseif instance:IsA("Light") then
		instance.Enabled = true
		instance.Color = color
		instance.Brightness *= 1.5
	end
end

local function attachHandVFX(session, hand, template, color)
	local clone = template:Clone()
	clone.Name = "FlightHandVFX_" .. hand.Name

	-- Track immediately so cleanup also handles partially built effects.
	table.insert(session.VFXInstances, clone)

	configureEffect(clone, color)

	for _, descendant in ipairs(clone:GetDescendants()) do
		configureEffect(descendant, color)
	end

	if VFXColorizer then
		local success, message = pcall(function()
			VFXColorizer.Apply(clone, color)
		end)

		if not success then
			warn("Flight VFX colorizer error:", message)
		end
	end

	local parts = {}

	if clone:IsA("BasePart") then
		table.insert(parts, clone)
	end

	for _, descendant in ipairs(clone:GetDescendants()) do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
		end
	end

	if #parts > 0 then
		local targetCFrame = hand.CFrame * VFX_OFFSET

		if clone:IsA("Model") then
			clone:PivotTo(targetCFrame)

		elseif clone:IsA("BasePart") then
			clone.CFrame = targetCFrame

		else
			-- Support folders containing parts.
			local reference = parts[1]
			local transform = targetCFrame * reference.CFrame:Inverse()

			for _, part in ipairs(parts) do
				part.CFrame = transform * part.CFrame
			end
		end

		for _, part in ipairs(parts) do
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = hand
			weld.Part1 = part
			weld.Parent = part
		end

		clone.Parent = session.Character

	elseif clone:IsA("Attachment") then
		-- Preserve the attachment's original rotation.
		clone.CFrame = VFX_OFFSET * clone.CFrame.Rotation
		clone.Parent = hand

	else
		local attachment = Instance.new("Attachment")
		attachment.Name = "FlightVFXAttach"
		attachment.CFrame = VFX_OFFSET
		attachment.Parent = hand
		table.insert(session.VFXInstances, attachment)

		if clone:IsA("ParticleEmitter") or clone:IsA("Light") then
			clone.Parent = attachment
		else
			for _, child in ipairs(clone:GetChildren()) do
				child.Parent = attachment
			end

			clone:Destroy()
		end
	end
	
	-- Place the emitter attachment exactly at the hand,
	-- regardless of the imported model's pivot.
	local main = clone:FindFirstChild("Main", true)

	if main and main:IsA("Attachment") then
		main.WorldCFrame = hand.CFrame * VFX_OFFSET
	end
	
	for _, instance in ipairs(clone:GetDescendants()) do
		if instance:IsA("ParticleEmitter") then
			instance.Enabled = true
			instance.Rate = 50
			instance.Size = NumberSequence.new(1)
			instance.Transparency = NumberSequence.new(0)
			instance.Lifetime = NumberRange.new(1)
			instance.Speed = NumberRange.new(2)
		end
	end
	
	local light = Instance.new("SpotLight")
	light.Name = "FlightHandLight"
	light.Face = Enum.NormalId.Bottom
	light.Color = color
	light.Brightness = 4
	light.Range = 22
	light.Angle = 65
	light.Parent = hand

	table.insert(session.VFXInstances, light)
end

local function endFlight(player, expectedSession)
	local session = activeFlights[player]

	if not session then
		return
	end

	-- An old task must never stop a newer flight session.
	if expectedSession and session ~= expectedSession then
		return
	end

	activeFlights[player] = nil
	session.Active = false

	if session.DeathConnection then
		session.DeathConnection:Disconnect()
	end
	if session.SmoothConn then
		session.SmoothConn:Disconnect()
	end
	if session.WindSound then
		session.WindSound:Destroy()
	end
	-- Landing / dismount puff
	local landRoot = session.Character:FindFirstChild("HumanoidRootPart")
	if landRoot then
		local c = session.Color or Color3.fromRGB(0, 170, 255)
		SpellFX.Burst(landRoot.Position - Vector3.new(0, 2.5, 0), c, 18, 12, 0.35)
		SpellFX.Ring(CFrame.lookAt(landRoot.Position - Vector3.new(0, 2.8, 0), landRoot.Position - Vector3.new(0, 2.8, 0) + Vector3.yAxis), c, 7, 0.4)
		playSound("Land", landRoot)
	end

	for _, instance in ipairs({
		session.Mover,
		session.Rotator,
		session.Attachment,
		}) do
		instance:Destroy()
	end

	local longestLifetime = 1

	for _, effect in ipairs(session.VFXInstances) do
		local instances = { effect }

		for _, descendant in ipairs(effect:GetDescendants()) do
			table.insert(instances, descendant)
		end

		for _, instance in ipairs(instances) do
			if instance:IsA("ParticleEmitter") then
				instance.Enabled = false
				longestLifetime = math.max(
					longestLifetime,
					instance.Lifetime.Max
				)
			elseif instance:IsA("Light") then
				instance.Enabled = false
			end
		end
	end

	task.delay(longestLifetime, function()
		for _, effect in ipairs(session.VFXInstances) do
			effect:Destroy()
		end
	end)

	local humanoid = session.Humanoid

	if humanoid.Parent then
		humanoid.AutoRotate = session.PreviousAutoRotate
	end

	if session.Character.Parent then
		session.Character:SetAttribute("IsFlying", false)
		-- Climb off the staff (also ends any hand cast made mid-air).
		local move = session.Character:GetAttribute("StaffMove")
		if typeof(move) == "string" and move:sub(1, 3) == "Fly" then
			StaffAnim.Play(session.Character, "Hold")
		end
	end
end

Players.PlayerRemoving:Connect(function(player)
	endFlight(player)
end)

-- Heavy hits knock riders off the broom (fired by Combat.Damage). They
-- can't take off again for a moment.
local KNOCKDOWN_TIME = 2
local groundedUntil = {}
local Combat = require(script.Parent:WaitForChild("Combat"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))
Combat.DismountEvent.Event:Connect(function(player)
	if activeFlights[player] then
		groundedUntil[player] = os.clock() + KNOCKDOWN_TIME
		endFlight(player)
	end
end)
Players.PlayerRemoving:Connect(function(player)
	groundedUntil[player] = nil
end)

flightEvent.OnServerEvent:Connect(function(player, action, moveDir, camLook)
	if action == "Stop" then
		endFlight(player)
		return
	end
	if action == "Start" and os.clock() < (groundedUntil[player] or 0) then
		return
	end

	if action ~= "Start" and action ~= "Move" then
		return
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")

	if not root or not humanoid or humanoid.Health <= 0 then
		endFlight(player)
		return
	end

	if action == "Start" then
		-- You ride the staff, so it has to be equipped.
		if not activeFlights[player] and not Staff.RequireEquipped(player, character) then
			return
		end
		-- Ignore repeated Start requests during the same flight.
		local existing = activeFlights[player]

		if existing and existing.Character == character then
			return
		end

		endFlight(player)

		if getMana(player) < MANA_PER_TICK then
			return
		end

		-- Create on the server for proper animation replication.
		if not humanoid:FindFirstChildOfClass("Animator") then
			local animator = Instance.new("Animator")
			animator.Parent = humanoid
		end

		local attachment = Instance.new("Attachment")
		attachment.Name = "FlightAttach"
		attachment.Parent = root

		local mover = Instance.new("LinearVelocity")
		mover.Name = "FlightMover"
		mover.Attachment0 = attachment
		mover.RelativeTo = Enum.ActuatorRelativeTo.World
		mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
		mover.MaxForce = 5e5
		mover.VectorVelocity = Vector3.zero
		mover.Parent = root

		local rotator = Instance.new("AlignOrientation")
		rotator.Name = "FlightRotator"
		rotator.Attachment0 = attachment
		rotator.Mode = Enum.OrientationAlignmentMode.OneAttachment
		rotator.Responsiveness = 30
		rotator.MaxTorque = 5e5
		rotator.CFrame = root.CFrame.Rotation
		rotator.Parent = root

		local session = {
			Character = character,
			Humanoid = humanoid,
			Mover = mover,
			Rotator = rotator,
			Attachment = attachment,
			VFXInstances = {},
			PreviousAutoRotate = humanoid.AutoRotate,
			Active = true,
		}

		activeFlights[player] = session
		humanoid.AutoRotate = false
		character:SetAttribute("IsFlying", true)
		session.AnimToken = StaffAnim.Play(character, "Fly")

		-- Sparkles streaming from the back of the staff, like a broom's tail
		local staffModel = character:FindFirstChild("Staff")
		local pommel = staffModel and staffModel:FindFirstChild("Pommel")
		if pommel then
			local flightColor = Elements.ForSpell(player, "Flight")
			if typeof(flightColor) ~= "Color3" then
				flightColor = Color3.fromRGB(0, 170, 255)
			end
			local h, s = flightColor:ToHSV()
			local core = Color3.fromHSV(h, s * 0.3, 1)
			local tail = Instance.new("Attachment")
			tail.Name = "FlightTail"
			tail.Parent = pommel
			table.insert(session.VFXInstances, tail)

			local stream = Instance.new("ParticleEmitter")
			stream.Color = ColorSequence.new(core, flightColor)
			stream.LightEmission = 1
			stream.LightInfluence = 0
			stream.Rate = 60
			stream.Lifetime = NumberRange.new(0.4, 0.8)
			stream.Speed = NumberRange.new(1, 3)
			stream.SpreadAngle = Vector2.new(40, 40)
			stream.EmissionDirection = Enum.NormalId.Bottom
			stream.Drag = 2
			stream.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0.4),
				NumberSequenceKeypoint.new(1, 0),
			})
			stream.Transparency = NumberSequence.new(0.1, 1)
			stream.Parent = tail

			local up = Instance.new("Attachment")
			up.Position = Vector3.new(0.25, 0, 0)
			up.Parent = pommel
			local down = Instance.new("Attachment")
			down.Position = Vector3.new(-0.25, 0, 0)
			down.Parent = pommel
			table.insert(session.VFXInstances, up)
			table.insert(session.VFXInstances, down)
			local trail = Instance.new("Trail")
			trail.Attachment0 = up
			trail.Attachment1 = down
			trail.Lifetime = 0.5
			trail.FaceCamera = true
			trail.LightEmission = 1
			trail.Color = ColorSequence.new(core, flightColor)
			trail.Transparency = NumberSequence.new(0.2, 1)
			trail.WidthScale = NumberSequence.new(1, 0)
			trail.Parent = up
		end

		session.DeathConnection = humanoid.Died:Connect(function()
			endFlight(player, session)
		end)

		-- Takeoff: push up off the ground with a burst of magic and dust
		local color = Elements.ForSpell(player, "Flight")
		if typeof(color) ~= "Color3" then
			color = Color3.fromRGB(0, 170, 255)
		end
		session.Color = color
		local feet = root.Position - Vector3.new(0, 2.8, 0)
		SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), color, 10, 0.5)
		SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), color, 6, 0.35)
		SpellFX.Burst(feet, color, 30, 16, 0.45)
		SpellFX.Smoke(feet, color, 10)
		SpellFX.Streaks(feet, Vector3.yAxis, color, 14)
		-- The place's own wind tornado effect, swirling up from the feet
		local fxEvent = ReplicatedStorage:FindFirstChild("SpellFXEv")
		if fxEvent then
			fxEvent:FireAllClients("Template", "WindTornado", CFrame.new(feet), 0.5, nil, color)
		end
		playSound("Takeoff", root)
		session.WindSound = playSound("Wind", root, true)
		session.WindSound.Volume = 0

		-- Smooth flight: ease velocity, turn gradually, bank into turns
		local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		session.Heading = look.Magnitude > 0.05 and look.Unit or Vector3.new(0, 0, -1)
		session.DesiredHeading = session.Heading
		session.TargetVelocity = Vector3.zero
		session.Velocity = Vector3.new(0, LIFT_SPEED, 0)
		session.LiftUntil = os.clock() + LIFT_TIME
		session.Roll = 0
		session.Pitch = 0
		mover.VectorVelocity = session.Velocity
		rotator.Responsiveness = 18
		local started = os.clock()
		session.SmoothConn = RunService.Heartbeat:Connect(function(dt)
			if not session.Active then
				return
			end
			local now = os.clock()
			-- Velocity
			local target = session.TargetVelocity
			if now < session.LiftUntil then
				target = Vector3.new(target.X, math.max(target.Y, LIFT_SPEED * (session.LiftUntil - now) / LIFT_TIME + 4), target.Z)
			elseif target.Magnitude < 1 then
				-- Gentle hover bob when idle
				target = Vector3.new(0, math.sin((now - started) * 2.2) * 1.2, 0)
			end
			session.Velocity = session.Velocity:Lerp(target, 1 - math.exp(-ACCELERATION * dt))
			mover.VectorVelocity = session.Velocity

			-- Heading turns at a limited rate; turning makes you bank
			local h = session.Heading
			local want = session.DesiredHeading
			local angle = math.acos(math.clamp(h:Dot(want), -1, 1))
			local turnSign = (h:Cross(want).Y >= 0) and 1 or -1
			local stepAngle = math.min(angle, TURN_RATE * dt)
			if stepAngle > 1e-4 then
				h = (CFrame.fromAxisAngle(Vector3.yAxis, stepAngle * turnSign):VectorToWorldSpace(h)).Unit
				session.Heading = h
			end
			local yawRate = (dt > 0) and (stepAngle * turnSign / dt) or 0
			local horizontalSpeed = Vector3.new(session.Velocity.X, 0, session.Velocity.Z).Magnitude
			local speedFactor = math.clamp(horizontalSpeed / FLY_SPEED, 0.3, 1)
			local rollGoal = math.clamp(yawRate * BANK_PER_TURN * speedFactor, -MAX_BANK, MAX_BANK)
			-- Lean into sideways drift too (strafing left/right)
			local right = h:Cross(Vector3.yAxis)
			local side = session.Velocity:Dot(right) / FLY_SPEED
			rollGoal = math.clamp(rollGoal - side * 0.35, -MAX_BANK, MAX_BANK)
			session.Roll += (rollGoal - session.Roll) * math.min(1, 6 * dt)
			local pitchGoal = math.clamp(session.Velocity.Y / FLY_SPEED, -0.45, 0.45) * 0.8
				- math.clamp(session.Velocity:Dot(h) / FLY_SPEED, 0, 1) * 0.12 -- lean forward at speed
			session.Pitch += (pitchGoal - session.Pitch) * math.min(1, 5 * dt)
			-- Side-saddle: the body faces 90 degrees right of travel, so the
			-- broom (along the body's -X) points where you fly. Nose up/down
			-- turns about the body's Z axis; banking leans back/forward.
			local bodyLook = h:Cross(Vector3.yAxis)
			rotator.CFrame = CFrame.lookAt(Vector3.zero, bodyLook)
				* CFrame.Angles(session.Roll, 0, 0)
				* CFrame.Angles(0, 0, -session.Pitch)

			-- Wind gets louder with speed
			if session.WindSound then
				local speed = session.Velocity.Magnitude / FLY_SPEED
				session.WindSound.Volume = FLIGHT_SOUNDS.Wind.Volume * math.clamp(speed, 0, 1.2)
				session.WindSound.PlaybackSpeed = FLIGHT_SOUNDS.Wind.Speed * (0.8 + speed * 0.6)
			end
		end)

		task.spawn(function()
			local previousTime = os.clock()

			while activeFlights[player] == session and session.Active do
				task.wait(TICK_RATE)

				if activeFlights[player] ~= session then
					return
				end

				if not player.Parent
					or player.Character ~= character
					or not character.Parent
					or humanoid.Health <= 0 then
					break
				end

				local now = os.clock()
				local elapsed = now - previousTime
				previousTime = now

				local mana = getMana(player)
				local remaining = math.max(
					0,
					mana - MANA_DRAIN_PER_SECOND * elapsed
				)

				player:SetAttribute("Mana", remaining)

				if remaining <= 0 then
					break
				end
			end

			endFlight(player, session)
		end)

	elseif action == "Move" then
		local session = activeFlights[player]

		if not session or session.Character ~= character then
			return
		end

		if not isValidVector(moveDir) then
			moveDir = Vector3.zero
		end

		-- Prevent clients from exceeding the configured speed.
		if moveDir.Magnitude > 1 then
			moveDir = moveDir.Unit
		end

		-- The smoothing loop (startSmoothing) eases toward these.
		session.TargetVelocity = moveDir * FLY_SPEED
		local flat = Vector3.new(moveDir.X, 0, moveDir.Z)
		if flat.Magnitude > 0.1 then
			-- Face the way you're flying; when you stop, keep the last heading.
			session.DesiredHeading = flat.Unit
		end
	end
end)