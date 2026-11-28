-- Spirits (Q): level the staff, a rune circle opens at the tip, and
-- will-o'-the-wisps pour out of it. They drift around the caster, then dive
-- at the nearest enemy.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Loadout = require(game:GetService("ReplicatedStorage"):WaitForChild("Loadout"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))

local summonEvent = ReplicatedStorage:FindFirstChild("SummonSpirit")
if not summonEvent then
	summonEvent = Instance.new("RemoteEvent")
	summonEvent.Name = "SummonSpirit"
	summonEvent.Parent = ReplicatedStorage
end

local fxFolder = SpellFX.GetFolder()

local SPIRIT_COUNT = 5
local ORBIT_RADIUS = 5
local ORBIT_HEIGHT = 2.5
local ORBIT_SPEED = 1.6 -- radians per second
local MANA_COST = 25
local COOLDOWN = 8
local DETECTION_RADIUS = 40
local DAMAGE_PER_HIT = 12
local SPIRIT_CLASH_PUSH = 2 -- each spirit hitting a clashing enemy pushes your beam
local LIFETIME = 15
local DIVE_SPEED = 45
local RELEASE_TIME = 0.42 -- the swipe starts sweeping through here in the Summon animation
local SWIPE_SPACING = 0.04 -- seconds between wisps peeling off the staff tip
local EMERGE_TIME = 0.9
local CIRCLE_SIZE = 4

-- Sounds. Swap these IDs for your own if you like.
local SOUNDS = {
	Summon = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.6, Speed = 0.55 },
	Hum = { Id = "rbxassetid://112553783607296", Volume = 0.12, Speed = 1.8 },
	Launch = { Id = "rbxasset://sounds/swoosh.wav", Volume = 0.7, Speed = 1.3 },
	Impact = { Id = "rbxassetid://2248511", Volume = 0.35, Speed = 1.6 },
	Fade = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.25, Speed = 1.4 },
}

local function makeSound(kind: string, parent: Instance, looped: boolean?): Sound
	local cfg = SOUNDS[kind]
	local s = Instance.new("Sound")
	s.Name = kind .. "Sound"
	s.SoundId = cfg.Id
	s.Volume = cfg.Volume
	s.PlaybackSpeed = cfg.Speed * (0.9 + math.random() * 0.2)
	-- Same carry as every spell sound (see ClientFX.ApplyRolloff)
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 40
	s.RollOffMaxDistance = 800
	s.Looped = looped == true
	s.Parent = parent
	return s
end

-- One-shot sound at a position.
local function playAt(kind: string, position: Vector3)
	local anchor = SpellFX.NewPart({ Size = Vector3.one * 0.2, Transparency = 1, CFrame = CFrame.new(position) })
	anchor.Parent = fxFolder
	local s = makeSound(kind, anchor)
	s:Play()
	Debris:AddItem(anchor, 3)
end

local lastCast = {}
Players.PlayerRemoving:Connect(function(player)
	lastCast[player] = nil
end)

-- A will-o'-the-wisp: a bright core in a flickering flame, trailing embers
-- that float upward.
local function makeWisp(color: Color3): BasePart
	local palette = SpellFX.Palette(color)
	local core = SpellFX.NewPart({
		Name = "Wisp",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = palette.Core,
		Size = Vector3.one * 0.55,
	})

	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = color
	light.Range = 9
	light.Brightness = 2
	light.Shadows = false
	light.Parent = core

	-- Flame body hugging the core
	local flame = Instance.new("ParticleEmitter")
	flame.Name = "Flame"
	flame.Texture = "rbxasset://textures/particles/fire_main.dds"
	flame.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, palette.Core),
		ColorSequenceKeypoint.new(0.4, color),
		ColorSequenceKeypoint.new(1, palette.Dark),
	})
	flame.LightEmission = 1
	flame.LightInfluence = 0
	flame.Rate = 45
	flame.Lifetime = NumberRange.new(0.25, 0.45)
	flame.Speed = NumberRange.new(0.5, 1.2)
	flame.SpreadAngle = Vector2.new(25, 25)
	flame.Acceleration = Vector3.new(0, 4, 0)
	flame.RotSpeed = NumberRange.new(-120, 120)
	flame.Rotation = NumberRange.new(0, 360)
	flame.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.1),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	flame.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	flame.Parent = core

	-- Wispy puffs left behind, drifting up (like the green flames you sent)
	local puffs = Instance.new("ParticleEmitter")
	puffs.Name = "Puffs"
	puffs.Texture = "rbxasset://textures/particles/fire_main.dds"
	puffs.Color = ColorSequence.new(color, palette.Dark)
	puffs.LightEmission = 0.8
	puffs.LightInfluence = 0
	puffs.Rate = 18
	puffs.Lifetime = NumberRange.new(0.8, 1.4)
	puffs.Speed = NumberRange.new(0.3, 0.8)
	puffs.SpreadAngle = Vector2.new(180, 180)
	puffs.Acceleration = Vector3.new(0, 3, 0)
	puffs.Drag = 1.5
	puffs.RotSpeed = NumberRange.new(-60, 60)
	puffs.Rotation = NumberRange.new(0, 360)
	puffs.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6),
		NumberSequenceKeypoint.new(0.4, 0.9),
		NumberSequenceKeypoint.new(1, 0),
	})
	puffs.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 1),
	})
	puffs.Parent = core

	-- Tiny sparkling motes
	local motes = Instance.new("ParticleEmitter")
	motes.Name = "Motes"
	motes.Color = ColorSequence.new(palette.Core)
	motes.LightEmission = 1
	motes.LightInfluence = 0
	motes.Rate = 10
	motes.Lifetime = NumberRange.new(0.6, 1.2)
	motes.Speed = NumberRange.new(1, 2.5)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Drag = 2
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Parent = core

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.2, 0)
	a0.Parent = core
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.2, 0)
	a1.Parent = core
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.35
	trail.FaceCamera = true
	trail.LightEmission = 1
	trail.Color = ColorSequence.new(palette.Core, color)
	trail.Transparency = NumberSequence.new(0.3, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = core

	-- Your water effects (ReplicatedStorage.SpellModels): the spirit becomes a
	-- churning orb of water instead of a flame
	local models = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	local found = false
	-- Your "water vfx" bubbles, light blue: the spirit is a ball of bubbling water
	local blue = ColorSequence.new(Color3.fromRGB(215, 240, 255), Color3.fromRGB(140, 205, 255))
	for _, name in ipairs({ "water vfx" }) do
		local template = models and models:FindFirstChild(name)
		if template then
			for _, e in ipairs(template:GetDescendants()) do
				if e:IsA("ParticleEmitter") then
					local copy = e:Clone()
					copy.Enabled = true
					copy.Color = blue
					copy.Rate = math.max(copy.Rate, 12)
					copy.LightEmission = 0.45
					copy.Lifetime = NumberRange.new(0.5, 0.9) -- a short bubbly trail behind it
					if name == "Bubbles" then
						-- Little bubbles fizzing off and drifting up
						copy.Rate = 25
						copy.Lifetime = NumberRange.new(0.5, 1.1)
						copy.Speed = NumberRange.new(1, 3)
						copy.SpreadAngle = Vector2.new(180, 180)
						copy.Acceleration = Vector3.new(0, 3, 0)
						copy.Drag = 2
						copy.LightEmission = 0.35
						copy.Orientation = Enum.ParticleOrientation.FacingCamera
					end
					copy.Size = NumberSequence.new((function()
						local kps = {}
						for _, kp in ipairs(e.Size.Keypoints) do
							table.insert(kps, NumberSequenceKeypoint.new(kp.Time, kp.Value * 0.45, kp.Envelope * 0.45))
						end
						return kps
					end)())
					copy.Parent = core
					found = true
				end
			end
		end
	end
	if found then
		core.Material = Enum.Material.Glass
		core.Transparency = 0.3
		core.Color = color:Lerp(Color3.new(1, 1, 1), 0.3)
		for _, e in ipairs(core:GetChildren()) do
			if e:IsA("ParticleEmitter") and (e.Name == "Flame" or e.Name == "Puffs") then
				e.Enabled = false
			end
		end
	end

	makeSound("Hum", core, true)
	return core
end

-- A splash where a spirit lands (drawn by clients from your Splash-01 model)
local function splash(pos: Vector3)
	-- A light-blue burst of your "water vfx" bubbles
	ShieldService.FXEvent:FireAllClients("EmitModel", "water vfx", CFrame.new(pos), 0.8, nil, 10)
end

local function getClosestEnemy(casterChar: Model, centerPos: Vector3): BasePart?
	local closestTarget = nil
	local shortestDist = DETECTION_RADIUS
	local owner = game:GetService("Players"):GetPlayerFromCharacter(casterChar)
	for _, model in ipairs(workspace:GetChildren()) do
		-- (skip your own golem)
		if model:IsA("Model") and model ~= casterChar
			and not (owner and model:GetAttribute("GolemOwner") == owner.UserId) then
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
			if hum and hum.Health > 0 and root and root:IsA("BasePart") then
				local dist = (root.Position - centerPos).Magnitude
				if dist < shortestDist then
					shortestDist = dist
					closestTarget = root
				end
			end
		end
	end
	return closestTarget
end

local function smoothNoise(seed: number, t: number): Vector3
	return Vector3.new(math.noise(t, seed, 0), math.noise(seed, t, 1) * 0.6, math.noise(0, seed, t))
end

local function handle(player, aimAt)
	local now = os.clock()
	if lastCast[player] and now - lastCast[player] < COOLDOWN then
		return
	end
	local char = player.Character
	local rootPart = char and char:FindFirstChild("HumanoidRootPart")
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	if not rootPart or not humanoid or humanoid.Health <= 0 or char:GetAttribute("InClash") then
		return
	end
	if not Staff.RequireEquipped(player, char) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, true) then
		return
	end
	lastCast[player] = now
	SpellRegistry.Note(player, "Spirits")

	if typeof(aimAt) ~= "Vector3" or aimAt ~= aimAt then
		aimAt = rootPart.Position + rootPart.CFrame.LookVector * 30
	end

	local playerColor = Elements.ForSpell(player, "Spirits")
	local animToken = StaffAnim.Play(char, StaffAnim.CastMove(char, "Summon"), aimAt)
	SpellFX.StaffGlow(char, 5, RELEASE_TIME + 0.4)

	-- Clients open a rune circle at the staff tip (or hand) that gathers power
	local circleToken = StaffAnim.SetCircle(char, "Spirit", CIRCLE_SIZE)
	local summonSound = makeSound("Summon", rootPart)
	summonSound:Play()
	Debris:AddItem(summonSound, 3)

	task.wait(RELEASE_TIME)
	if not char.Parent or humanoid.Health <= 0 then
		StaffAnim.ClearCircle(char, circleToken)
		return
	end

	-- On foot the staff is swiped one-handed and the wisps peel off its tip
	-- along the arc. While flying they come out of the hand circle together.
	local flying = char:GetAttribute("IsFlying") == true
	local function releasePoint(): (Vector3, Vector3)
		local pos, dir
		if flying then
			pos, dir = StaffAnim.GetCirclePoint(char)
		else
			pos, dir = StaffAnim.GetTip(char)
		end
		return pos or Staff.GetCastPosition(char), dir or rootPart.CFrame.LookVector
	end

	local firstPos, firstDir = releasePoint()
	SpellFX.Flash(firstPos, playerColor, 4, 0.3)
	SpellFX.Burst(firstPos, playerColor, 20, 14, 0.35)
	StaffAnim.ClearCircle(char, circleToken, flying and 0.9 or 0.05)

	local spirits = {}
	local startTime = os.clock()
	for i = 1, SPIRIT_COUNT do
		table.insert(spirits, {
			BaseAngle = (math.pi * 2 / SPIRIT_COUNT) * (i - 1),
			Seed = math.random() * 100,
			State = "Pending", -- "Pending" | "Orbiting" | "Attacking" | "Dead"
			SpawnAt = startTime + (flying and 0 or (i - 1) * SWIPE_SPACING),
			Target = nil,
		})
	end

	local function spawnWisp(sp, index: number)
		local pos, dir = releasePoint()
		local wisp = makeWisp(playerColor)
		wisp.CFrame = CFrame.new(pos)
		wisp.Parent = fxFolder
		local hum = wisp:FindFirstChild("HumSound")
		if hum and hum:IsA("Sound") then
			hum:Play()
		end
		-- Fly off along the staff with a little spread
		local spread = CFrame.lookAt(Vector3.zero, dir)
			* CFrame.Angles(0, 0, (index / SPIRIT_COUNT) * math.pi * 2)
			* CFrame.Angles(math.rad(flying and 22 or 12), 0, 0)
		sp.Instance = wisp
		sp.ReleasePos = pos
		sp.OutDir = spread.LookVector
		sp.Pos = pos
		sp.State = "Orbiting"
		sp.SpawnTime = os.clock()
		SpellFX.Flash(pos, playerColor, 2, 0.2)
		if index == SPIRIT_COUNT then
			SpellFX.Streaks(pos, dir, playerColor, 12)
		end
	end

	local shieldParams = RaycastParams.new()
	shieldParams.FilterType = Enum.RaycastFilterType.Include
	shieldParams.FilterDescendantsInstances = { ShieldService.Folder }
	local ownShield = ShieldService.GetOwnShield(player)

	local function dissolve(sp)
		if sp.State == "Dead" then
			return
		end
		sp.State = "Dead"
		if not sp.Instance then
			return
		end
		local wisp = sp.Instance
		if wisp.Parent then
			local hum = wisp:FindFirstChild("HumSound")
			if hum and hum:IsA("Sound") then
				hum:Stop()
			end
			playAt("Fade", wisp.Position)
			SpellFX.Burst(wisp.Position, playerColor, 12, 6, 0.35)
			SpellFX.FadeOut(wisp, 0.35)
		end
	end

	local launchCooldown = EMERGE_TIME
	local conn
	conn = RunService.Heartbeat:Connect(function(dt)
		local elapsed = os.clock() - startTime
		if not char.Parent or not rootPart.Parent or humanoid.Health <= 0 or elapsed > LIFETIME then
			conn:Disconnect()
			for _, sp in ipairs(spirits) do
				dissolve(sp)
			end
			return
		end

		launchCooldown -= dt
		local target = getClosestEnemy(char, rootPart.Position)
		local aliveCount = 0

		for index, sp in ipairs(spirits) do
			if sp.State == "Pending" then
				aliveCount += 1
				if os.clock() >= sp.SpawnAt then
					spawnWisp(sp, index)
				end
				continue
			end
			local wisp = sp.Instance
			if sp.State == "Dead" then
				continue
			end
			aliveCount += 1
			local age = os.clock() - sp.SpawnTime

			-- Flicker like a flame
			local glow = wisp:FindFirstChild("Glow")
			if glow and glow:IsA("PointLight") then
				glow.Brightness = 1.6 + math.noise(elapsed * 8, sp.Seed) * 1.2
			end

			if sp.State == "Orbiting" then
				if target and launchCooldown <= 0 and age > EMERGE_TIME then
					sp.State = "Attacking"
					sp.Target = target
					sp.Speed = 8
					launchCooldown = 0.4
					SpellFX.Flash(wisp.Position, playerColor, 2, 0.2)
					local s = makeSound("Launch", wisp)
					s:Play()
					Debris:AddItem(s, 2)
				else
					local angle = sp.BaseAngle + elapsed * ORBIT_SPEED
					local drift = smoothNoise(sp.Seed, elapsed * 0.7) * 1.4
					local orbitPos = rootPart.Position
						+ Vector3.new(math.cos(angle) * ORBIT_RADIUS, ORBIT_HEIGHT, math.sin(angle) * ORBIT_RADIUS)
						+ drift
					if age < EMERGE_TIME then
						-- Fling off the staff, then curve into the orbit
						local a = age / EMERGE_TIME
						local burst = sp.ReleasePos + sp.OutDir * (6 * math.sin(a * math.pi * 0.5))
						local eased = a * a * (3 - 2 * a)
						orbitPos = burst:Lerp(orbitPos, eased)
					end
					-- Ease toward the goal so motion stays floaty
					sp.Pos = sp.Pos:Lerp(orbitPos, math.min(1, (age < EMERGE_TIME and 20 or 6) * dt))
					local ahead = sp.Pos + (orbitPos - sp.Pos) + Vector3.new(-math.sin(angle), 0, math.cos(angle))
					wisp.CFrame = CFrame.lookAt(sp.Pos, ahead)
				end
			elseif sp.State == "Attacking" then
				if sp.Target and sp.Target.Parent then
					local aimPos = sp.Target.Position
					local toTarget = aimPos - sp.Pos
					local dist = toTarget.Magnitude
					if dist < 2.5 then
						local victim = sp.Target.Parent
						local hum = victim:FindFirstChildOfClass("Humanoid")
						if hum and hum.Health > 0 then
							-- Spirits are water-natured: they soak the target (Wet)
							Combat.Damage(victim, DAMAGE_PER_HIT, player, { Kind = "Water", Part = sp.Target })
							-- In a beam clash, each spirit that lands pushes your side
							if victim:GetAttribute("InClash") and Combat.ClashBoost then
								Combat.ClashBoost(victim, player, SPIRIT_CLASH_PUSH)
							end
						end
						local humSound = wisp:FindFirstChild("HumSound")
						if humSound and humSound:IsA("Sound") then
							humSound:Stop()
						end
						playAt("Impact", sp.Pos)
						splash(sp.Pos)
						SpellFX.Flash(sp.Pos, playerColor, 4, 0.3)
						SpellFX.Ring(CFrame.lookAt(sp.Pos, sp.Pos + toTarget), playerColor, 5, 0.3)
						SpellFX.Burst(sp.Pos, playerColor, 25, 20, 0.45)
						sp.State = "Dead"
						SpellFX.FadeOut(wisp, 0.15)
					else
						-- Accelerate into a slightly wobbly dive
						sp.Speed = math.min(DIVE_SPEED, sp.Speed + 90 * dt)
						local wobble = smoothNoise(sp.Seed, elapsed * 3) * math.min(1, dist / 10) * 3
						local dir = (toTarget.Unit * 4 + wobble * dt * 10).Unit
						local step = dir * math.min(dist, sp.Speed * dt)
						-- Someone else's shield in the way?
						local block = workspace:Raycast(sp.Pos, step * 1.5, shieldParams)
						if block and ShieldService.OwnerOf(block.Instance) ~= player
							and ShieldService.Hit(block.Instance, DAMAGE_PER_HIT, block.Position, 3) then
							local humSound = wisp:FindFirstChild("HumSound")
							if humSound and humSound:IsA("Sound") then
								humSound:Stop()
							end
							playAt("Impact", block.Position)
							splash(block.Position)
							SpellFX.Flash(block.Position, playerColor, 3, 0.25)
							SpellFX.Burst(block.Position, playerColor, 20, 16, 0.4)
							sp.State = "Dead"
							SpellFX.FadeOut(wisp, 0.15)
							continue
						end
						sp.Pos += step
						wisp.CFrame = CFrame.lookAt(sp.Pos, aimPos)
					end
				else
					dissolve(sp)
				end
			end
		end

		if aliveCount == 0 then
			conn:Disconnect()
		end
	end)

	task.delay(1.8, function()
		StaffAnim.Stop(char, animToken)
	end)
end

summonEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Spirits", handle)
