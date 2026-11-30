-- Spirits (Q): level the staff, a rune circle opens at the tip, and
-- Spirits (Q): level the staff, a rune circle opens at the tip, and blobs of
-- water pour out of it. They drift around the caster, then dive at the nearest
-- enemy and burst into a splash of droplets.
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
local SWIPE_SPACING = 0.04 -- seconds between blobs peeling off the staff tip
local EMERGE_TIME = 0.9
local CIRCLE_SIZE = 4
local BLOB_SIZE = 1.15 -- the resting size of a water blob

-- Sounds. Swap these IDs for your own if you like.
local SOUNDS = {
	Summon = { Id = "rbxasset://sounds/electronicpingshort.wav", Volume = 0.6, Speed = 0.55 },
	Hum = { Id = "rbxassetid://112553783607296", Volume = 0.12, Speed = 1.8 },
	Launch = { Id = "rbxasset://sounds/swoosh.wav", Volume = 0.7, Speed = 1.3 },
	Splash = { Id = "rbxasset://sounds/impact_water.mp3", Volume = 0.5, Speed = 1.1 },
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

-- A blob of water: a glassy droplet shell around a glowing core, churning
-- with bubbles, shedding droplets and mist as it moves. The shell carries a
-- sphere mesh instead of the Ball shape so it can squash and stretch into a
-- teardrop while it dives.
local function makeBlob(color: Color3): BasePart
	local palette = SpellFX.Palette(color)
	local shell = SpellFX.NewPart({
		Name = "Blob",
		Material = Enum.Material.Glass,
		Color = color:Lerp(Color3.new(1, 1, 1), 0.3),
		Transparency = 0.25,
		Size = Vector3.one * BLOB_SIZE,
	})
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = shell

	-- Sunlight caught inside the water
	local core = SpellFX.NewPart({
		Name = "Core",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = palette.Core,
		Transparency = 0.12,
		Size = Vector3.one * 0.55,
	})
	core.Parent = shell

	local light = Instance.new("PointLight")
	light.Name = "Glow"
	light.Color = palette.Core
	light.Range = 8
	light.Brightness = 1.2
	light.Shadows = false
	light.Parent = shell

	-- Bubbles churning around inside the blob
	local churn = Instance.new("ParticleEmitter")
	churn.Name = "Churn"
	churn.Shape = Enum.ParticleEmitterShape.Sphere
	churn.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	churn.ShapeInOut = Enum.ParticleEmitterShapeInOut.InAndOut
	churn.LockedToPart = true
	churn.Color = ColorSequence.new(color)
	churn.LightEmission = 0.25
	churn.LightInfluence = 0
	churn.Rate = 14
	churn.Lifetime = NumberRange.new(0.4, 0.8)
	churn.Speed = NumberRange.new(0.6, 1.6)
	churn.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.1),
		NumberSequenceKeypoint.new(0.5, 0.22),
		NumberSequenceKeypoint.new(1, 0),
	})
	churn.Transparency = NumberSequence.new(0.15, 0.8)
	churn.Parent = shell

	-- Droplets shed off the back, arcing down like a real wake
	local drops = Instance.new("ParticleEmitter")
	drops.Name = "Droplets"
	drops.Color = ColorSequence.new(color)
	drops.LightEmission = 0.2
	drops.LightInfluence = 0
	drops.EmissionDirection = Enum.NormalId.Bottom
	drops.Rate = 12
	drops.Lifetime = NumberRange.new(0.45, 0.8)
	drops.Speed = NumberRange.new(0.6, 1.8)
	drops.SpreadAngle = Vector2.new(18, 18)
	drops.Acceleration = Vector3.new(0, -18, 0)
	drops.Drag = 1.5
	drops.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.12),
		NumberSequenceKeypoint.new(0.7, 0.07),
		NumberSequenceKeypoint.new(1, 0),
	})
	drops.Transparency = NumberSequence.new(0.1, 1)
	drops.Parent = shell

	-- Fine mist hanging in the blob's wake
	local mist = Instance.new("ParticleEmitter")
	mist.Name = "Mist"
	mist.Texture = "rbxasset://textures/particles/bubble_main.dds"
	mist.Color = ColorSequence.new(color)
	mist.LightEmission = 0.12
	mist.LightInfluence = 0.2
	mist.EmissionDirection = Enum.NormalId.Bottom
	mist.Rate = 3
	mist.Lifetime = NumberRange.new(0.6, 1)
	mist.Speed = NumberRange.new(0.2, 0.7)
	mist.SpreadAngle = Vector2.new(18, 18)
	mist.Acceleration = Vector3.new(0, -4, 0)
	mist.Drag = 2
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.16),
		NumberSequenceKeypoint.new(1, 0.42),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.55),
		NumberSequenceKeypoint.new(1, 1),
	})
	mist.Parent = shell

	local a0 = Instance.new("Attachment")
	a0.Position = Vector3.new(0, 0.3, 0)
	a0.Parent = shell
	local a1 = Instance.new("Attachment")
	a1.Position = Vector3.new(0, -0.3, 0)
	a1.Parent = shell
	local trail = Instance.new("Trail")
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Lifetime = 0.3
	trail.FaceCamera = true
	trail.LightEmission = 0.45
	trail.Color = ColorSequence.new(color)
	trail.Transparency = NumberSequence.new(0.4, 1)
	trail.WidthScale = NumberSequence.new(1, 0)
	trail.Parent = shell

	-- Your "water vfx" bubbles (if you dropped the model in the place) ride
	-- along on top of the built-in look
	local models = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	local template = models and models:FindFirstChild("water vfx")
	if template then
		for _, e in ipairs(template:GetDescendants()) do
			if e:IsA("ParticleEmitter") then
				local copy = e:Clone()
				copy.Enabled = true
				-- Keep every supplied water particle the same color and make it
				-- fall beneath the spirit instead of streaming sideways behind it.
				copy.Color = ColorSequence.new(color)
				copy.EmissionDirection = Enum.NormalId.Bottom
				copy.Acceleration = Vector3.new(0, -7, 0)
				copy.Speed = NumberRange.new(0.25, 1.2)
				copy.SpreadAngle = Vector2.new(18, 18)
				copy.Rate = math.clamp(copy.Rate, 2, 6)
				copy.LightEmission = 0.2
				copy.Lifetime = NumberRange.new(0.35, 0.65) -- brief, small bubbles around the orb
				copy.Size = NumberSequence.new((function()
					local kps = {}
					for _, kp in ipairs(e.Size.Keypoints) do
						table.insert(kps, NumberSequenceKeypoint.new(kp.Time, kp.Value * 0.18, kp.Envelope * 0.18))
					end
					return kps
				end)())
				copy.Parent = shell
			end
		end
	end

	makeSound("Hum", shell, true)
	return shell
end

-- A handful of water droplets bursting out and falling. Used on its own for
-- small pops and as part of the full splash.
local function dropletBurst(pos: Vector3, color: Color3, scale: number)
	local anchor = SpellFX.NewPart({
		Name = "Splash",
		Size = Vector3.one * 0.2,
		Transparency = 1,
		CFrame = CFrame.new(pos),
	})
	anchor.Parent = fxFolder
	local palette = SpellFX.Palette(color)

	local drops = Instance.new("ParticleEmitter")
	drops.Enabled = false
	drops.Color = ColorSequence.new(palette.Core, color)
	drops.LightEmission = 0.4
	drops.LightInfluence = 0
	drops.Lifetime = NumberRange.new(0.5, 0.9)
	drops.Speed = NumberRange.new(8 * scale, 18 * scale)
	drops.SpreadAngle = Vector2.new(65, 65)
	drops.Acceleration = Vector3.new(0, -55, 0)
	drops.Drag = 1.2
	drops.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.3 * scale),
		NumberSequenceKeypoint.new(0.6, 0.18 * scale),
		NumberSequenceKeypoint.new(1, 0),
	})
	drops.Transparency = NumberSequence.new(0.1, 1)
	drops.Parent = anchor
	drops:Emit(math.floor(26 * scale + 6))

	-- A little column of water shooting up through the middle
	local column = Instance.new("ParticleEmitter")
	column.Enabled = false
	column.Color = ColorSequence.new(palette.Core, color)
	column.LightEmission = 0.4
	column.LightInfluence = 0
	column.Lifetime = NumberRange.new(0.4, 0.6)
	column.Speed = NumberRange.new(14, 20)
	column.SpreadAngle = Vector2.new(14, 14)
	column.Acceleration = Vector3.new(0, -70, 0)
	column.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.32 * scale),
		NumberSequenceKeypoint.new(1, 0),
	})
	column.Transparency = NumberSequence.new(0.05, 1)
	column.Parent = anchor
	column:Emit(math.floor(8 * scale))

	-- Fine mist hanging where the water burst
	local mist = Instance.new("ParticleEmitter")
	mist.Enabled = false
	mist.Texture = "rbxasset://textures/particles/smoke_main.dds"
	mist.Color = ColorSequence.new(palette.Core, palette.Mid)
	mist.LightEmission = 0.2
	mist.LightInfluence = 0.2
	mist.Lifetime = NumberRange.new(0.5, 0.9)
	mist.Speed = NumberRange.new(1, 3)
	mist.SpreadAngle = Vector2.new(180, 180)
	mist.Drag = 3
	mist.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.6 * scale),
		NumberSequenceKeypoint.new(1, 1.6 * scale),
	})
	mist.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(1, 1),
	})
	mist.Parent = anchor
	mist:Emit(math.floor(6 * scale))

	Debris:AddItem(anchor, 2)
end

-- A splash where a blob bursts: a sound, droplets flying, and a ripple
-- spreading across whatever surface is underneath.
local function splash(pos: Vector3, color: Color3, scale: number?)
	scale = scale or 1
	playAt("Splash", pos)
	dropletBurst(pos, color, scale)
	-- Find the ground under the splash so the ripple sits on it (water
	-- terrain counts too). Ripples on characters would look odd, so skip
	-- those.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { fxFolder }
	local hit = workspace:Raycast(pos, Vector3.new(0, -9, 0), params)
	local hitModel = hit and hit.Instance:FindFirstAncestorWhichIsA("Model")
	if hit and not (hitModel and hitModel:FindFirstChildOfClass("Humanoid")) then
		local rippleCf = CFrame.lookAt(hit.Position + hit.Normal * 0.1, hit.Position + hit.Normal * 0.1 + hit.Normal)
		SpellFX.Ring(rippleCf, color, 5 * scale, 0.4)
		task.delay(0.08, function()
			SpellFX.Ring(rippleCf, color, 3.5 * scale, 0.35)
		end)
	end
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
				-- Weak-point bosses must be hit through their ore, not their root.
				-- Homing spirits directly on the ore lets Combat.Damage accept the hit.
				local targetPart = root
				if model:GetAttribute("WeakPointOnly") == true then
					local nearestOre, nearestOreDist = nil, math.huge
					for _, part in ipairs(model:GetDescendants()) do
						if part:IsA("BasePart") and part:GetAttribute("WeakPoint") == true then
							local oreDist = (part.Position - centerPos).Magnitude
							if oreDist < nearestOreDist then
								nearestOre, nearestOreDist = part, oreDist
							end
						end
					end
					targetPart = nearestOre or root
				end
				local dist = (targetPart.Position - centerPos).Magnitude
				if dist < shortestDist then
					shortestDist = dist
					closestTarget = targetPart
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

	-- On foot the staff is swiped one-handed and the blobs peel off its tip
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
	dropletBurst(firstPos, playerColor, 0.6)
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

	local function spawnBlob(sp, index: number)
		local pos, dir = releasePoint()
		local blob = makeBlob(playerColor)
		blob.CFrame = CFrame.new(pos)
		-- Start squashed wide and flat; the orbit motion pops it open
		blob.Size = BLOB_SIZE * Vector3.new(1.3, 1.3, 0.75)
		blob.Parent = fxFolder
		sp.Core = blob:FindFirstChild("Core")
		local hum = blob:FindFirstChild("HumSound")
		if hum and hum:IsA("Sound") then
			hum:Play()
		end
		-- Fly off along the staff with a little spread
		local spread = CFrame.lookAt(Vector3.zero, dir)
			* CFrame.Angles(0, 0, (index / SPIRIT_COUNT) * math.pi * 2)
			* CFrame.Angles(math.rad(flying and 22 or 12), 0, 0)
		sp.Instance = blob
		sp.ReleasePos = pos
		sp.OutDir = spread.LookVector
		sp.Pos = pos
		sp.State = "Orbiting"
		sp.SpawnTime = os.clock()
		SpellFX.Flash(pos, playerColor, 2, 0.2)
		dropletBurst(pos, playerColor, 0.3)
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
		local blob = sp.Instance
		if blob.Parent then
			local hum = blob:FindFirstChild("HumSound")
			if hum and hum:IsA("Sound") then
				hum:Stop()
			end
			playAt("Fade", blob.Position)
			dropletBurst(blob.Position, playerColor, 0.5)
			SpellFX.FadeOut(blob, 0.35)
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
					spawnBlob(sp, index)
				end
				continue
			end
			local blob = sp.Instance
			if sp.State == "Dead" then
				continue
			end
			aliveCount += 1
			local age = os.clock() - sp.SpawnTime

			-- Shimmer like light passing through water
			local glow = blob:FindFirstChild("Glow")
			if glow and glow:IsA("PointLight") then
				glow.Brightness = 1.1 + math.noise(elapsed * 8, sp.Seed) * 0.5
			end

			-- The blob squashes and stretches: round while it drifts, wide
			-- when it pops out of the staff, teardrop while it dives
			local core = sp.Core
			if sp.State == "Attacking" then
				local e = math.clamp((sp.Speed - 8) / (DIVE_SPEED - 8), 0, 1)
				blob.Size = BLOB_SIZE * Vector3.new(1 - e * 0.18, 1 - e * 0.18, 1 + e * 0.6)
			else
				local wobble = 1 + math.noise(elapsed * 6, sp.Seed) * 0.08
				local pop = math.clamp(age / 0.35, 0, 1)
				local squash = wobble + (1 - pop) * 0.3
				blob.Size = BLOB_SIZE * Vector3.new(squash, squash, 1 / squash)
			end
			if core then
				core.CFrame = blob.CFrame
			end

			if sp.State == "Orbiting" then
				if target and launchCooldown <= 0 and age > EMERGE_TIME then
					sp.State = "Attacking"
					sp.Target = target
					sp.Speed = 8
					launchCooldown = 0.4
					SpellFX.Flash(blob.Position, playerColor, 2, 0.2)
					local s = makeSound("Launch", blob)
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
					blob.CFrame = CFrame.lookAt(sp.Pos, ahead)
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
						local humSound = blob:FindFirstChild("HumSound")
						if humSound and humSound:IsA("Sound") then
							humSound:Stop()
						end
						splash(sp.Pos, playerColor, 1)
						SpellFX.Flash(sp.Pos, playerColor, 3.5, 0.25)
						sp.State = "Dead"
						SpellFX.FadeOut(blob, 0.15)
					else
						-- Accelerate into a slightly wobbly dive
						sp.Speed = math.min(DIVE_SPEED, sp.Speed + 90 * dt)
						local wobble = smoothNoise(sp.Seed, elapsed * 3) * math.min(1, dist / 10) * 3
						local dir = (toTarget.Unit * 4 + wobble * dt * 10).Unit
						local step = dir * math.min(dist, sp.Speed * dt)
						-- Someone else's shield in the way?
						local block = workspace:Raycast(sp.Pos, step * 1.5, shieldParams)
						if block and ShieldService.OwnerOf(block.Instance) ~= player
							and ShieldService.Hit(block.Instance, DAMAGE_PER_HIT, block.Position, 3, 0.8) then
							local humSound = blob:FindFirstChild("HumSound")
							if humSound and humSound:IsA("Sound") then
								humSound:Stop()
							end
							splash(block.Position, playerColor, 0.8)
							SpellFX.Flash(block.Position, playerColor, 2.5, 0.2)
							sp.State = "Dead"
							SpellFX.FadeOut(blob, 0.15)
							continue
						end
						sp.Pos += step
						blob.CFrame = CFrame.lookAt(sp.Pos, aimPos)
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
