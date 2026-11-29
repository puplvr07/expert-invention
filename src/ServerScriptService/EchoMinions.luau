-- Stage 1 of the Mirror Trial: echoes of the player's friends.
--
-- Each echo wears one of the player's Roblox friends' avatars (or a stranger's
-- look if there aren't enough friends), wields one element and has three
-- skills. They have a quarter of the player's health and deal about a
-- quarter of the player's damage.
--
--   Fire      : Fireball, Flame Burst (close-range blast), Fire Rain
--   Water     : Water Orb, Tidal Wave (rolling splash line), Healing Spring
--   Lightning : Spark Bolt (instant), Thunder Strike (telegraphed), Chain Spark
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local MudLook = require(script.Parent:WaitForChild("MudLook"))
local fxEvent = ShieldService.FXEvent
local vfxLibrary = ReplicatedStorage:WaitForChild("VFXLibrary", 10)

local EchoMinions = {}

local TAG = "EchoMinion"
local ROGUE_TAG = "RogueMage"
local HEALTH_FRACTION = 0.25

EchoMinions.Elements = {
	Fire = { Color = Color3.fromRGB(255, 112, 36), Title = "Ember", Aura = "FireAura", Range = 18 },
	Water = { Color = Color3.fromRGB(56, 150, 255), Title = "Tide", Aura = "WaterAura", Range = 24 },
	Lightning = { Color = Color3.fromRGB(255, 226, 80), Title = "Storm", Aura = nil, Range = 30 },
	Earth = { Color = Color3.fromRGB(174, 122, 74), Title = "Stone", Aura = nil, Range = 20 },
	Ice = { Color = Color3.fromRGB(142, 225, 255), Title = "Frost", Aura = nil, Range = 26 },
	Wind = { Color = Color3.fromRGB(146, 255, 205), Title = "Gale", Aura = nil, Range = 28 },
	Elemental = { Color = Color3.fromRGB(198, 127, 255), Title = "Primal", Aura = nil, Range = 25 },
}

local ANIMS = {
	Idle = "rbxassetid://507766388",
	Walk = "rbxassetid://913402848",
	Run = "rbxassetid://913376220",
}

------------------------------------------------------------ helpers
local function echoModels(): { Instance }
	local models = CollectionService:GetTagged(TAG)
	for _, model in ipairs(CollectionService:GetTagged(ROGUE_TAG)) do
		table.insert(models, model)
	end
	return models
end

local function isAlly(model: Instance?): boolean
	return model ~= nil and (CollectionService:HasTag(model, TAG) or (model:GetAttribute("IsClone") == true))
end

-- Damage a model unless it's another echo (no friendly fire).
local function hurt(model: Model?, amount: number, kind: string?, attacker: any?)
	if not model or isAlly(model) then
		return
	end
	local h = model:FindFirstChildOfClass("Humanoid")
	if h and h.Health > 0 then
		Combat.Damage(model, amount, attacker, { Kind = kind })
	end
end

local function humanoidsNear(pos: Vector3, radius: number): { Model }
	local found = {}
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and not isAlly(m) then
			local root = m:FindFirstChild("HumanoidRootPart")
			local h = m:FindFirstChildOfClass("Humanoid")
			if root and h and h.Health > 0 and (root.Position - pos).Magnitude <= radius then
				table.insert(found, m)
			end
		end
	end
	return found
end

local function handPos(model: Model): Vector3
	local hand = model:FindFirstChild("RightHand") or model:FindFirstChild("Right Arm")
	if hand and hand:IsA("BasePart") then
		return hand.Position
	end
	return model:GetPivot().Position + Vector3.new(0, 1, 0)
end

local function groundBelow(pos: Vector3): Vector3
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { workspace:FindFirstChild("MagicFX"), ShieldService.Folder }
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(ignore, m)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(pos + Vector3.new(0, 4, 0), Vector3.new(0, -60, 0), params)
	return hit and hit.Position or (pos - Vector3.new(0, 3, 0))
end

local function circle(cf: CFrame, color: Color3, size: number, life: number, style: string, charge: number)
	fxEvent:FireAllClients("Circle", cf, color, size, life, style, charge, true)
end

local function template(name: string, cf: CFrame, duration: number, color: Color3)
	fxEvent:FireAllClients("Template", name, cf, duration, nil, color)
end

------------------------------------------------------------ skills
-- Each skill: { Name, Cooldown, Can(echo, targetRoot, dist) -> bool?, Run(echo, targetRoot) }
local SKILLS = {}

SKILLS.Fire = {
	{
		Name = "Fireball", Cooldown = 2.5,
		Run = function(e, target: BasePart)
			local origin = handPos(e.Model) + e.Root.CFrame.LookVector * 1.5
			local dir = (target.Position - origin).Unit
			circle(CFrame.lookAt(origin, origin + dir), e.Color, 2.4, 0.6, "Fire", 0.35)
			task.wait(0.35)
			SpellRegistry.Cast("RawBolt", e.Caster, origin, (target.Position - origin).Unit, e.Color, {
				Scale = 0.8, Damage = 8, Burn = true, Kind = "Fire", Target = target.Parent, TurnRate = 2.2, IgnoreExtra = echoModels(),
			})
		end,
	},
	{
		Name = "Flame Burst", Cooldown = 6,
		Can = function(_, _, dist)
			return dist < 14
		end,
		Run = function(e)
			local feet = groundBelow(e.Root.Position)
			-- Telegraph: a burning ring at its feet
			circle(CFrame.lookAt(feet + Vector3.new(0, 0.2, 0), feet + Vector3.new(0, 5, 0)), e.Color, 12, 0.9, "Fire", 0.7)
			template("GroundCrack", CFrame.new(feet), 0.7, e.Color)
			task.wait(0.7)
			if not e.Active then
				return
			end
			SpellFX.Flash(e.Root.Position, e.Color, 14, 0.4)
			SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), e.Color, 24, 0.5)
			SpellFX.Burst(e.Root.Position, e.Color, 50, 30, 0.6)
			SpellFX.Smoke(e.Root.Position, e.Color, 12)
			template("StarExplosion", CFrame.new(e.Root.Position), 0.15, e.Color)
			for _, m in ipairs(humanoidsNear(e.Root.Position, 12)) do
				hurt(m, 7, "Fire", e.Caster)
			end
		end,
	},
	{
		Name = "Fire Rain", Cooldown = 8,
		Run = function(e, target: BasePart)
			for i = 1, 5 do
				if not e.Active or not target.Parent then
					return
				end
				local sky = target.Position + Vector3.new((math.random() - 0.5) * 12, 22, (math.random() - 0.5) * 12)
				local dir = (target.Position - sky).Unit
				circle(CFrame.lookAt(sky, sky + dir), e.Color, 2.6, 0.5, "Fire", 0.25)
				task.delay(0.25, function()
					if e.Active then
						SpellRegistry.Cast("RawBolt", e.Caster, sky, (target.Position - sky).Unit, e.Color, {
							Scale = 0.55, Damage = 3, Burn = false, Kind = "Fire", Target = target.Parent, TurnRate = 1.5, IgnoreExtra = echoModels(),
						})
					end
				end)
				task.wait(0.18)
			end
		end,
	},
}

SKILLS.Water = {
	{
		Name = "Water Orb", Cooldown = 2.8,
		Run = function(e, target: BasePart)
			local origin = handPos(e.Model) + e.Root.CFrame.LookVector * 1.5
			circle(CFrame.lookAt(origin, target.Position), e.Color, 2.6, 0.7, "Spirit", 0.4)
			task.wait(0.4)
			SpellRegistry.Cast("RawBolt", e.Caster, origin, (target.Position - origin).Unit, e.Color, {
				Scale = 1, Damage = 7, Burn = false, Kind = "Water", SpeedScale = 0.7, Target = target.Parent, TurnRate = 3, IgnoreExtra = echoModels(),
			})
		end,
	},
	{
		Name = "Tidal Wave", Cooldown = 7,
		Can = function(_, _, dist)
			return dist < 40
		end,
		Run = function(e, target: BasePart)
			local start = groundBelow(e.Root.Position)
			local flat = Vector3.new(target.Position.X - start.X, 0, target.Position.Z - start.Z)
			if flat.Magnitude < 1 then
				return
			end
			local dir = flat.Unit
			local hitOnce = {}
			for i = 1, 10 do
				if not e.Active then
					return
				end
				local p = start + dir * (i * 4)
				SpellFX.Ring(CFrame.lookAt(p, p + Vector3.yAxis), e.Color, 7, 0.4)
				SpellFX.Burst(p + Vector3.new(0, 1, 0), e.Color, 18, 16, 0.5)
				SpellFX.Smoke(p, Color3.fromRGB(200, 230, 255), 4)
				for _, m in ipairs(humanoidsNear(p, 5)) do
					if not hitOnce[m] then
						hitOnce[m] = true
						hurt(m, 6, "Water", e.Caster)
						-- Shove them along the wave
						local root = m:FindFirstChild("HumanoidRootPart")
						if root and root:IsA("BasePart") then
							local att = Instance.new("Attachment")
							att.Parent = root
							local push = Instance.new("LinearVelocity")
							push.Attachment0 = att
							push.MaxForce = 4e4
							push.VectorVelocity = dir * 35 + Vector3.new(0, 18, 0)
							push.Parent = root
							game:GetService("Debris"):AddItem(att, 0.25)
							game:GetService("Debris"):AddItem(push, 0.25)
						end
					end
				end
				task.wait(0.07)
			end
		end,
	},
	{
		Name = "Healing Spring", Cooldown = 12,
		Can = function(e)
			for _, m in ipairs(echoModels()) do
				local h = m:FindFirstChildOfClass("Humanoid")
				if h and h.Health > 0 and h.Health < h.MaxHealth * 0.7 then
					return true
				end
			end
			return false
		end,
		Run = function(e)
			local heal = Color3.fromRGB(120, 255, 200)
			circle(CFrame.lookAt(groundBelow(e.Root.Position) + Vector3.new(0, 0.2, 0), e.Root.Position + Vector3.new(0, 10, 0)), heal, 9, 1, "Spirit", 0.6)
			task.wait(0.6)
			for _, m in ipairs(echoModels()) do
				local h = m:FindFirstChildOfClass("Humanoid")
				local root = m:FindFirstChild("HumanoidRootPart")
				if h and root and h.Health > 0 then
					h.Health = math.min(h.MaxHealth, h.Health + h.MaxHealth * 0.2)
					SpellFX.Flash(root.Position, heal, 5, 0.4)
					SpellFX.Burst(root.Position, heal, 25, 8, 0.4)
				end
			end
		end,
	},
}

SKILLS.Lightning = {
	{
		Name = "Spark Bolt", Cooldown = 2.2,
		Run = function(e, target: BasePart)
			local origin = handPos(e.Model)
			circle(CFrame.lookAt(origin, target.Position), e.Color, 2.2, 0.5, "Beam", 0.3)
			task.wait(0.3)
			if not e.Active or not target.Parent then
				return
			end
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			local ignore = echoModels()
			table.insert(ignore, workspace:FindFirstChild("MagicFX"))
			params.FilterDescendantsInstances = ignore
			local dir = (target.Position - origin).Unit
			local result = workspace:Spherecast(origin, 0.6, dir * 160, params)
			local endPos = result and result.Position or origin + dir * 160
			local kind, model = "World", nil
			if result then
				if ShieldService.Hit(result.Instance, 6, result.Position, 6, 0.6) then
					kind = "Shield"
				else
					local m = result.Instance:FindFirstAncestorOfClass("Model")
					if m and m:FindFirstChildOfClass("Humanoid") and not isAlly(m) then
						hurt(m, 6, "Lightning", e.Caster)
						kind, model = "Body", m
					end
				end
			end
			fxEvent:FireAllClients("Zoltraak", origin, endPos, e.Color, kind, model, 0.35)
		end,
	},
	{
		Name = "Thunder Strike", Cooldown = 6,
		Run = function(e, target: BasePart)
			local spot = groundBelow(target.Position)
			-- Warning circle on the ground: get out of it!
			circle(CFrame.lookAt(spot + Vector3.new(0, 0.3, 0), spot + Vector3.new(0, 10, 0)), e.Color, 11, 1.2, "Beam", 0.9)
			task.wait(0.9)
			if not e.Active then
				return
			end
			fxEvent:FireAllClients("Zoltraak", spot + Vector3.new(0, 70, 0), spot, e.Color, "World", nil, 1)
			template("LightningImpact", CFrame.new(spot), 0.35, e.Color)
			for _, m in ipairs(humanoidsNear(spot, 6.5)) do
				hurt(m, 11, "Lightning", e.Caster)
			end
		end,
	},
	{
		Name = "Chain Spark", Cooldown = 5,
		Run = function(e, target: BasePart)
			for _ = 1, 3 do
				if not e.Active or not target.Parent then
					return
				end
				local origin = handPos(e.Model) + Vector3.new((math.random() - 0.5) * 2, math.random(), (math.random() - 0.5) * 2)
				SpellRegistry.Cast("RawBolt", e.Caster, origin, (target.Position - origin).Unit, e.Color, {
					Scale = 0.45, Damage = 3, Burn = false, Kind = "Lightning", SpeedScale = 1.5, Target = target.Parent, TurnRate = 4.5, IgnoreExtra = echoModels(),
				})
				task.wait(0.15)
			end
		end,
	},
}

local function rogueBolt(name: string, kind: string, tint: Color3, cooldown: number, scale: number, damage: number)
	return {
		Name = name,
		Cooldown = cooldown,
		Run = function(e, target: BasePart)
			if not e.Active or not target.Parent then
				return
			end
			local origin = handPos(e.Model) + e.Root.CFrame.LookVector * 1.4
			local direction = target.Position - origin
			if direction.Magnitude < 0.1 then
				return
			end
			circle(CFrame.lookAt(origin, target.Position), tint, 2.5, 0.35, "Beam", 0.25)
			task.wait(0.25)
			if e.Active and target.Parent then
				SpellRegistry.Cast("RawBolt", e.Caster, origin, (target.Position - origin).Unit, tint, {
					Scale = scale, Damage = damage, Burn = kind == "Fire", Kind = kind,
					Target = target.Parent, TurnRate = 2.8, IgnoreExtra = echoModels(),
				})
			end
		end,
	}
end

SKILLS.Earth = {
	rogueBolt("Stone Shard", "Earth", EchoMinions.Elements.Earth.Color, 2.8, 1.1, 9),
	rogueBolt("Boulder Shot", "Earth", Color3.fromRGB(205, 155, 99), 5, 1.65, 13),
}
SKILLS.Ice = {
	rogueBolt("Ice Lance", "Ice", EchoMinions.Elements.Ice.Color, 2.6, 1, 8),
	rogueBolt("Frost Spike", "Ice", Color3.fromRGB(220, 250, 255), 4.5, 1.45, 12),
}
SKILLS.Wind = {
	rogueBolt("Gale Dart", "Wind", EchoMinions.Elements.Wind.Color, 2.3, 0.85, 7),
	rogueBolt("Cyclone Bolt", "Wind", Color3.fromRGB(210, 255, 235), 4.2, 1.25, 11),
}
SKILLS.Elemental = {
	rogueBolt("Primal Fire", "Fire", EchoMinions.Elements.Fire.Color, 2.7, 0.9, 8),
	rogueBolt("Primal Stone", "Earth", EchoMinions.Elements.Earth.Color, 3.4, 1, 9),
	rogueBolt("Primal Frost", "Ice", EchoMinions.Elements.Ice.Color, 3.1, 0.95, 8),
	rogueBolt("Primal Spark", "Lightning", EchoMinions.Elements.Lightning.Color, 2.4, 0.75, 7),
}

------------------------------------------------------------ looks
local function loadAnims(humanoid: Humanoid): RBXScriptConnection
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local tracks = {}
	for name, id in pairs(ANIMS) do
		local a = Instance.new("Animation")
		a.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(a)
		end)
		if ok and track then
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Core
			tracks[name] = track
		end
	end
	local current
	local function playTrack(name)
		if current == name then
			return
		end
		if current and tracks[current] then
			tracks[current]:Stop(0.2)
		end
		current = name
		if tracks[name] then
			tracks[name]:Play(0.2)
		end
	end
	playTrack("Idle")
	return humanoid.Running:Connect(function(speed)
		playTrack(speed > 12 and "Run" or (speed > 0.5 and "Walk" or "Idle"))
	end)
end

-- Aura particles: the place's own fire/water auras, mapped onto the R15 body;
-- lightning gets crackling sparks.
local LIMB_MAP = {
	Head = "Head", Torso = "UpperTorso",
	["Left Arm"] = "LeftUpperArm", ["Right Arm"] = "RightUpperArm",
	["Left Leg"] = "LeftUpperLeg", ["Right Leg"] = "RightUpperLeg",
}
local function addAura(model: Model, element: string, color: Color3)
	local info = EchoMinions.Elements[element]
	local template = info.Aura and vfxLibrary and vfxLibrary:FindFirstChild(info.Aura)
	if template then
		for _, limb in ipairs(template:GetChildren()) do
			local target = LIMB_MAP[limb.Name] and model:FindFirstChild(LIMB_MAP[limb.Name])
			if target then
				for _, d in ipairs(limb:GetChildren()) do
					if d:IsA("ParticleEmitter") or d:IsA("Attachment") or d:IsA("Light") then
						d:Clone().Parent = target
					end
				end
			end
		end
		return
	end
	-- Lightning: sparks jumping off every limb
	for _, name in ipairs({ "Head", "UpperTorso", "LeftHand", "RightHand", "LeftFoot", "RightFoot" }) do
		local part = model:FindFirstChild(name)
		if part then
			local e = Instance.new("ParticleEmitter")
			e.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
			e.LightEmission = 1
			e.LightInfluence = 0
			e.Rate = 12
			e.Lifetime = NumberRange.new(0.05, 0.15)
			e.Speed = NumberRange.new(8, 16)
			e.SpreadAngle = Vector2.new(180, 180)
			e.Orientation = Enum.ParticleOrientation.VelocityParallel
			e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 0) })
			e.Squash = NumberSequence.new(-3)
			e.Parent = part
		end
	end
	local torso = model:FindFirstChild("UpperTorso")
	if torso then
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 10
		light.Brightness = 1.5
		light.Parent = torso
	end
end

local function buildModel(friendId: number?): Model?
	local ok, model
	if friendId and friendId > 0 then
		ok, model = pcall(function()
			return Players:CreateHumanoidModelFromUserId(friendId)
		end)
	end
	if not ok or not model then
		ok, model = pcall(function()
			local desc = Instance.new("HumanoidDescription")
			local skin = Color3.fromHSV(0.07, 0.3 + math.random() * 0.3, 0.5 + math.random() * 0.4)
			desc.HeadColor, desc.TorsoColor = skin, Color3.fromHSV(math.random(), 0.5, 0.5)
			desc.LeftArmColor, desc.RightArmColor = skin, skin
			desc.LeftLegColor, desc.RightLegColor = desc.TorsoColor, desc.TorsoColor
			return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
		end)
	end
	return ok and model or nil
end

------------------------------------------------------------ friends
-- Up to `n` of the player's friends, shuffled: { { Id, Name } }
function EchoMinions.Friends(player: Player, n: number)
	local list = {}
	local ok, pages = pcall(function()
		return Players:GetFriendsAsync(player.UserId)
	end)
	if ok and pages then
		for _ = 1, 4 do
			for _, f in ipairs(pages:GetCurrentPage()) do
				table.insert(list, { Id = f.Id, Name = f.DisplayName or f.Username })
			end
			if pages.IsFinished then
				break
			end
			if not pcall(function()
				pages:AdvanceToNextPageAsync()
			end) then
				break
			end
		end
	end
	for i = #list, 2, -1 do
		local j = math.random(1, i)
		list[i], list[j] = list[j], list[i]
	end
	local picked = {}
	for i = 1, n do
		picked[i] = list[i] or { Id = nil, Name = "a Lost Companion" }
	end
	return picked
end

------------------------------------------------------------ spawn
export type Echo = { Model: Model, Root: BasePart, Humanoid: Humanoid, Caster: any, Color: Color3, Active: boolean, Stop: () -> () }

-- Spawns one echo fighting `player`. `onDeath` runs when it's defeated.
function EchoMinions.Spawn(player: Player, element: string, at: CFrame, friend: { Id: number?, Name: string }, onDeath: () -> ()): Echo?
	local info = EchoMinions.Elements[element]
	local playerHum = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	local model = buildModel(friend.Id)
	if not model or not playerHum then
		return nil
	end
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart
	if not hum or not root then
		model:Destroy()
		return nil
	end
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end

	local name = string.format("%s Echo of %s", info.Title, friend.Name)
	model.Name = name
	hum.DisplayName = name
	hum.MaxHealth = math.max(10, playerHum.MaxHealth * HEALTH_FRACTION)
	hum.Health = hum.MaxHealth
	hum.WalkSpeed = playerHum.WalkSpeed
	hum.AutoRotate = false
	hum.BreakJointsOnDeath = false
	model:SetAttribute("MagicColor", info.Color)
	model:SetAttribute("Element", element)
	model:SetAttribute("IsEcho", true)
	model:SetAttribute("OwnerUserId", player.UserId)

	-- Sculpted from mud like the reflection; only the element aura glows
	MudLook.Apply(model)
	addAura(model, element, info.Color)

	model:PivotTo(at)
	CollectionService:AddTag(model, TAG)
	model.Parent = workspace
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	-- Arrival
	local feet = groundBelow(at.Position)
	SpellFX.Flash(at.Position, info.Color, 7, 0.4)
	SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), info.Color, 10, 0.5)
	template("GroundCrack", CFrame.new(feet), 0.8, info.Color)

	local att = Instance.new("Attachment")
	att.Parent = root
	local align = Instance.new("AlignOrientation")
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = att
	align.Responsiveness = 15
	align.MaxTorque = 1e6
	align.CFrame = root.CFrame.Rotation
	align.Parent = root

	local echo = {
		Model = model,
		Root = root,
		Humanoid = hum,
		Caster = SpellRegistry.NewCaster(model, name),
		Color = info.Color,
		Active = true,
	}
	local conns = {}
	local cooldowns = {}
	local busy = false
	local nextCast = os.clock() + 1 + math.random()
	local strafe, strafeUntil = 1, 0

	local function stop()
		if not echo.Active then
			return
		end
		echo.Active = false
		echo.Caster.Parent = nil
		for _, c in ipairs(conns) do
			c:Disconnect()
		end
	end
	echo.Stop = function()
		stop()
		if model.Parent then
			model:Destroy()
		end
	end

	table.insert(conns, loadAnims(hum))
	table.insert(conns, hum.Died:Connect(function()
		stop()
		template("StarExplosion", CFrame.new(root.Position), 0.2, info.Color)
		SpellFX.Flash(root.Position, info.Color, 8, 0.4)
		SpellFX.Burst(root.Position, info.Color, 40, 20, 0.5)
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				TweenService:Create(d, TweenInfo.new(0.6), { Transparency = 1 }):Play()
			elseif d:IsA("ParticleEmitter") then
				d.Enabled = false
			end
		end
		task.delay(0.7, function()
			model:Destroy()
		end)
		onDeath()
	end))

	-- Face the player
	table.insert(conns, RunService.Heartbeat:Connect(function()
		local pr = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if pr then
			local flat = Vector3.new(pr.Position.X - root.Position.X, 0, pr.Position.Z - root.Position.Z)
			if flat.Magnitude > 0.5 then
				align.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
			end
		end
	end))

	-- Brain
	task.spawn(function()
		task.wait(0.8)
		while echo.Active and model.Parent do
			local pr = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local ph = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if pr and ph and ph.Health > 0 then
				local now = os.clock()
				local to = pr.Position - root.Position
				local flat = Vector3.new(to.X, 0, to.Z)
				local dist = flat.Magnitude
				-- Keep its preferred range and circle around
				if now > strafeUntil then
					strafe = math.random() < 0.5 and -1 or 1
					strafeUntil = now + 1 + math.random() * 1.5
				end
				if dist > 0.5 then
					local d = flat.Unit
					local goal = pr.Position - d * info.Range + d:Cross(Vector3.yAxis) * strafe * 6
					hum:MoveTo(Vector3.new(goal.X, root.Position.Y, goal.Z))
				end
				-- Cast a skill now and then
				if not busy and now >= nextCast then
					local options = {}
					for _, skill in ipairs(SKILLS[element]) do
						if now >= (cooldowns[skill.Name] or 0) and (not skill.Can or skill.Can(echo, pr, dist)) then
							table.insert(options, skill)
						end
					end
					if #options > 0 then
						local skill = options[math.random(1, #options)]
						cooldowns[skill.Name] = now + skill.Cooldown
						nextCast = now + 1.6 + math.random() * 1.2
						busy = true
						task.spawn(function()
							local okRun, err = pcall(skill.Run, echo, pr)
							if not okRun then
								warn("[Echo]", err)
							end
							busy = false
						end)
					end
				end
			else
				hum:MoveTo(root.Position)
			end
			task.wait(0.2)
		end
	end)

	return echo :: any
end

-- Wild rogue mages are hostile to players but independent of the Mirror Trial.
-- They share the existing caster and RawBolt combat path; no new spell or remote is registered.
function EchoMinions.SpawnWild(element: string, at: CFrame, onDeath: (() -> ())?): Echo?
	local info = EchoMinions.Elements[element]
	if not info then
		return nil
	end
	local model = buildModel(nil)
	if not model then
		return nil
	end
	local hum = model:FindFirstChildOfClass("Humanoid") :: Humanoid?
	local root = model:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not hum or not root then
		model:Destroy()
		return nil
	end
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end

	local name = info.Title .. " Rogue Mage"
	model.Name = name
	hum.DisplayName = name
	hum.MaxHealth = 95 + math.random(0, 30)
	hum.Health = hum.MaxHealth
	hum.WalkSpeed = 14
	hum.AutoRotate = false
	hum.BreakJointsOnDeath = false
	model:SetAttribute("MagicColor", info.Color)
	model:SetAttribute("Element", element)
	model:SetAttribute("IsRogueMage", true)
	for _, part in ipairs(model:GetDescendants()) do
		if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" then
			part.Material = Enum.Material.SmoothPlastic
			if part.Name:find("Leg") or part.Name:find("Torso") then
				part.Color = Color3.fromRGB(36, 34, 43)
			end
		end
	end
	local highlight = Instance.new("Highlight")
	highlight.Name = "RogueMageOutline"
	highlight.FillColor = info.Color
	highlight.FillTransparency = 0.88
	highlight.OutlineColor = info.Color
	highlight.OutlineTransparency = 0.18
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = model
	addAura(model, element, info.Color)
	model:PivotTo(at)
	CollectionService:AddTag(model, ROGUE_TAG)
	model.Parent = workspace
	pcall(function()
		root:SetNetworkOwner(nil)
	end)

	local attachment = Instance.new("Attachment")
	attachment.Parent = root
	local align = Instance.new("AlignOrientation")
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.Responsiveness = 12
	align.MaxTorque = 1e6
	align.CFrame = root.CFrame.Rotation
	align.Parent = root

	local rogue = {
		Model = model,
		Root = root,
		Humanoid = hum,
		Caster = SpellRegistry.NewCaster(model, name),
		Color = info.Color,
		Active = true,
	}
	local conns = { loadAnims(hum) }
	local cooldowns = {}
	local busy = false
	local nextCast = os.clock() + 2 + math.random() * 2
	local nextRoam = 0
	local roamGoal: Vector3? = nil
	local strafe, strafeUntil = 1, 0
	local skills = SKILLS[element] or SKILLS.Elemental

	local function findTarget(): (BasePart?, Humanoid?, number)
		local nearestRoot, nearestHum, nearestDistance = nil, nil, 110
		for _, player in ipairs(Players:GetPlayers()) do
			local character = player.Character
			local targetRoot = character and character:FindFirstChild("HumanoidRootPart")
			local targetHum = character and character:FindFirstChildOfClass("Humanoid")
			if targetRoot and targetRoot:IsA("BasePart") and targetHum and targetHum.Health > 0 then
				local distance = (targetRoot.Position - root.Position).Magnitude
				if distance < nearestDistance then
					nearestRoot, nearestHum, nearestDistance = targetRoot, targetHum, distance
				end
			end
		end
		return nearestRoot, nearestHum, nearestDistance
	end

	local function stop()
		if not rogue.Active then
			return
		end
		rogue.Active = false
		rogue.Caster.Parent = nil
		for _, connection in ipairs(conns) do
			connection:Disconnect()
		end
	end
	rogue.Stop = function()
		stop()
		if model.Parent then
			model:Destroy()
		end
	end

	table.insert(conns, hum.Died:Connect(function()
		stop()
		template("StarExplosion", CFrame.new(root.Position), 0.2, info.Color)
		SpellFX.Flash(root.Position, info.Color, 7, 0.4)
		for _, descendant in ipairs(model:GetDescendants()) do
			if descendant:IsA("BasePart") then
				TweenService:Create(descendant, TweenInfo.new(0.5), { Transparency = 1 }):Play()
			elseif descendant:IsA("ParticleEmitter") then
				descendant.Enabled = false
			end
		end
		task.delay(0.6, function()
			model:Destroy()
		end)
		if onDeath then
			onDeath()
		end
	end))
	task.spawn(function()
		task.wait(1)
		while rogue.Active and model.Parent do
			local now = os.clock()
			local targetRoot, _, distance = findTarget()
			if targetRoot then
				local offset = targetRoot.Position - root.Position
				local flat = Vector3.new(offset.X, 0, offset.Z)
				if flat.Magnitude > 0.5 then
					align.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
				end
				if now > strafeUntil then
					strafe = math.random() < 0.5 and -1 or 1
					strafeUntil = now + 1.2 + math.random() * 1.4
				end
				if flat.Magnitude > 0.5 then
					local direction = flat.Unit
					local goal = targetRoot.Position - direction * info.Range + direction:Cross(Vector3.yAxis) * strafe * 5
					hum:MoveTo(Vector3.new(goal.X, root.Position.Y, goal.Z))
				end
				if not busy and now >= nextCast then
					local options = {}
					for _, skill in ipairs(skills) do
						if now >= (cooldowns[skill.Name] or 0) then
							table.insert(options, skill)
						end
					end
					if #options > 0 then
						local skill = options[math.random(1, #options)]
						cooldowns[skill.Name] = now + skill.Cooldown
						nextCast = now + 1.5 + math.random() * 1.2
						busy = true
						task.spawn(function()
							local okRun, err = pcall(skill.Run, rogue, targetRoot, distance)
							if not okRun then
								warn("[RogueMage]", err)
							end
							busy = false
						end)
					end
				end
				roamGoal = nil
			else
				if not roamGoal or now >= nextRoam or (roamGoal - root.Position).Magnitude < 4 then
					local angle = math.random() * math.pi * 2
					local radius = 12 + math.random() * 24
					roamGoal = root.Position + Vector3.new(math.cos(angle) * radius, 0, math.sin(angle) * radius)
					nextRoam = now + 4 + math.random() * 4
				end
				hum:MoveTo(roamGoal)
			end
			task.wait(0.25)
		end
	end)

	return rogue :: any
end

return EchoMinions
