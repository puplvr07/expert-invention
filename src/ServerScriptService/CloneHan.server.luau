-- Mirror Shrine + Mirror Clone.
--
-- The server builds a stone shrine with a tall magic mirror in an empty spot
-- near the spawn. Walk up to the mirror and hold E ("Face your Reflection"):
-- a dark reflection of you steps out of it. It copies your avatar, health,
-- speed, mana and magic color, and fights you with the same spells (bolt,
-- barrage, beam, Zoltraak, spirits, shield), favouring the ones you use most.
-- Use the mirror again to dismiss it.
--
-- Set SHRINE_POSITION to place the shrine yourself (nil = find a free spot).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local MudLook = require(script.Parent:WaitForChild("MudLook"))
local giveStaff = script.Parent:WaitForChild("GiveStaff") :: BindableFunction

local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local fxEvent = ShieldService.FXEvent
local vfxLibrary = ReplicatedStorage:WaitForChild("VFXLibrary", 10)

local SHRINE_POSITION: Vector3? = nil -- e.g. Vector3.new(0, 0, -150)
local SHRINE_RADIUS = 34
local SPAWN_DISTANCE = 22
local PREFERRED_RANGE = 24
local MANA_REGEN = 4 -- per second
local THINK_INTERVAL = 0.15
local ACT_CHANCE = 0.35 -- chance per think tick to start a spell when free

-- Default R15 animations (Roblox-owned)
local ANIMS = {
	Idle = "rbxassetid://507766388",
	Walk = "rbxassetid://913402848",
	Run = "rbxassetid://913376220",
}

-- Moves the player makes that the clone may raise its shield against
local THREATS = {
	Fireball = true, Barrage = true, Zoltraak = true, Summon = true, TKThrow = true,
	FlyFireball = true, FlyBarrage = true, FlyZoltraak = true, FlySummon = true, FlyTKThrow = true,
}

type CloneState = {
	Owner: Player,
	Model: Model,
	Humanoid: Humanoid,
	Root: BasePart,
	Caster: any,
	Active: boolean,
	Busy: boolean,
	Cooldowns: { [string]: number },
	Conns: { RBXScriptConnection },
}
local clones: { [Player]: CloneState } = {}

local function despawn(player: Player, defeated: boolean?)
	local state = clones[player]
	if not state then
		return
	end
	clones[player] = nil
	state.Active = false
	state.Caster.Parent = nil
	for _, c in ipairs(state.Conns) do
		c:Disconnect()
	end
	local model = state.Model
	if model.Parent then
		local color = model:GetAttribute("MagicColor") or Color3.new(1, 1, 1)
		local pos = state.Root.Position
		SpellFX.Flash(pos, color, defeated and 9 or 6, 0.5)
		SpellFX.Ring(CFrame.lookAt(pos, pos + Vector3.yAxis), color, defeated and 16 or 10, 0.6)
		SpellFX.Burst(pos, color, 50, 22, 0.5)
		SpellFX.Smoke(pos, color, 12)
		-- Dissolve
		for _, d in ipairs(model:GetDescendants()) do
			if d:IsA("BasePart") then
				TweenService:Create(d, TweenInfo.new(0.6), { Transparency = 1 }):Play()
			end
		end
		task.delay(0.7, function()
			model:Destroy()
		end)
	end
end

local function loadAnims(humanoid: Humanoid)
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end
	local tracks = {}
	for name, id in pairs(ANIMS) do
		local anim = Instance.new("Animation")
		anim.AnimationId = id
		local ok, track = pcall(function()
			return animator:LoadAnimation(anim)
		end)
		if ok and track then
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Core
			tracks[name] = track
		end
	end
	local current
	local function playTrack(name: string)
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
		if speed > 12 then
			playTrack("Run")
		elseif speed > 0.5 then
			playTrack("Walk")
		else
			playTrack("Idle")
		end
	end)
end

------------------------------------------------------------ AI
local function ownerTarget(state: CloneState): (Model?, BasePart?)
	local char = state.Owner.Character
	local root = char and char:FindFirstChild("HumanoidRootPart")
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if root and hum and hum.Health > 0 then
		return char, root :: BasePart
	end
	return nil, nil
end

local function aimAt(targetRoot: BasePart): Vector3
	-- Lead the target a little
	return targetRoot.Position + targetRoot.AssemblyLinearVelocity * 0.2
end

local function ready(state: CloneState, name: string): boolean
	return os.clock() >= (state.Cooldowns[name] or 0)
end

local function mana(state: CloneState): number
	return state.Model:GetAttribute("Mana") or 0
end

-- Each spell: base weight, cooldown, mana needed, and how to perform it.
local SPELLS = {
	{
		Name = "Fireball",
		Weight = 3, Cooldown = 2.5, Mana = 15,
		Run = function(state: CloneState, targetRoot: BasePart, usage)
			local c = state.Caster
			SpellRegistry.Cast("Fire", c, "Charge", aimAt(targetRoot))
			-- Its release timing is only sometimes perfect, like a person's
			task.wait(0.5 + math.random() * 0.6)
			SpellRegistry.Cast("Fire", c, "Launch", aimAt(targetRoot))
			-- Players who barrage get barraged back
			local barrageChance = 0.2 + math.min(0.5, (usage.Barrage or 0) * 0.08)
			if math.random() < barrageChance and mana(state) > 60 then
				task.wait(0.15)
				SpellRegistry.Cast("Fire", c, "BarrageStart", aimAt(targetRoot))
				for _ = 1, 12 do
					task.wait(0.1)
					if not state.Active or not targetRoot.Parent then
						break
					end
					SpellRegistry.Cast("Fire", c, "BarrageAim", aimAt(targetRoot))
				end
				SpellRegistry.Cast("Fire", c, "BarrageStop")
			end
		end,
	},
	{
		Name = "Zoltraak",
		Weight = 2, Cooldown = 3, Mana = 20,
		Run = function(state: CloneState, targetRoot: BasePart)
			SpellRegistry.Cast("Beam", state.Caster, "Zoltraak", aimAt(targetRoot))
			task.wait(1.1)
		end,
	},
	{
		-- Beam volley (and a clash if the player is volleying back)
		Name = "Beam",
		Weight = 1.2, Cooldown = 7, Mana = 40, MaxRange = 120,
		Run = function(state: CloneState, targetRoot: BasePart)
			local c = state.Caster
			SpellRegistry.Cast("Beam", c, "Start", targetRoot.Position)
			for _ = 1, 22 do
				task.wait(0.1)
				if not state.Active or not targetRoot.Parent then
					break
				end
				SpellRegistry.Cast("Beam", c, "Aim", targetRoot.Position)
			end
			SpellRegistry.Cast("Beam", c, "Stop")
			-- Wait out a clash if one started
			while state.Active and state.Model:GetAttribute("InClash") do
				task.wait(0.2)
			end
			task.wait(0.3)
		end,
	},
	{
		Name = "Telekinesis",
		Weight = 1.2, Cooldown = 9, Mana = 30,
		Run = function(state: CloneState, targetRoot: BasePart)
			local c = state.Caster
			SpellRegistry.Cast("Telekinesis", c, "Start", aimAt(targetRoot))
			local hold = 1.2 + math.random() * 1.6
			local t = 0
			while t < hold and state.Active and targetRoot.Parent do
				task.wait(0.1)
				t += 0.1
				SpellRegistry.Cast("Telekinesis", c, "Aim", aimAt(targetRoot))
			end
			SpellRegistry.Cast("Telekinesis", c, "Release", aimAt(targetRoot))
			task.wait(0.8)
		end,
	},
	{
		Name = "Spirits",
		Weight = 1, Cooldown = 11, Mana = 25,
		Run = function(state: CloneState, targetRoot: BasePart)
			SpellRegistry.Cast("Spirits", state.Caster, aimAt(targetRoot))
			task.wait(1.6)
		end,
	},
}

local function raiseShield(state: CloneState, targetRoot: BasePart)
	local c = state.Caster
	SpellRegistry.Cast("Shield", c, "Raise", targetRoot.Position)
	for _ = 1, 15 do
		task.wait(0.1)
		if not state.Active or not targetRoot.Parent then
			break
		end
		SpellRegistry.Cast("Shield", c, "Aim", targetRoot.Position)
	end
	SpellRegistry.Cast("Shield", c, "Lower")
end

local function act(state: CloneState, fn: () -> ())
	state.Busy = true
	task.spawn(function()
		local ok, err = pcall(fn)
		if not ok then
			warn("[Clone]", err)
		end
		state.Busy = false
	end)
end

local function think(state: CloneState)
	local _, targetRoot = ownerTarget(state)
	if not targetRoot then
		state.Humanoid:MoveTo(state.Root.Position)
		return
	end
	local root = state.Root
	local usage = SpellRegistry.Usage(state.Owner)
	local now = os.clock()
	-- Locked in a beam clash: the clash code presses its keys
	if state.Model:GetAttribute("InClash") then
		return
	end

	-- Mana regen
	local maxMana = state.Model:GetAttribute("MaxMana") or 1000
	state.Model:SetAttribute("Mana", math.min(maxMana, mana(state) + MANA_REGEN * THINK_INTERVAL))

	-- Movement: keep a fighting distance and strafe side to side
	local toTarget = targetRoot.Position - root.Position
	local flat = Vector3.new(toTarget.X, 0, toTarget.Z)
	local dist = flat.Magnitude
	if dist > 0.5 then
		local dir = flat.Unit
		if now > (state.StrafeUntil or 0) then
			state.StrafeDir = math.random() < 0.5 and -1 or 1
			state.StrafeUntil = now + 1 + math.random() * 1.5
		end
		local side = dir:Cross(Vector3.yAxis) * (state.StrafeDir or 1)
		local goal = targetRoot.Position - dir * PREFERRED_RANGE + side * 7
		state.Humanoid:MoveTo(Vector3.new(goal.X, root.Position.Y, goal.Z))
	end

	-- Shield up when the player starts casting something dangerous
	local ownerChar = state.Owner.Character
	local ownerMove = ownerChar and ownerChar:GetAttribute("StaffMove")
	local ownerStart = ownerChar and ownerChar:GetAttribute("StaffMoveStart")
	if not state.Busy and ownerMove and THREATS[ownerMove] and typeof(ownerStart) == "number"
		and workspace:GetServerTimeNow() - ownerStart < 0.4 and ready(state, "Shield") and mana(state) > 30 then
		local chance = 0.35 + math.min(0.4, (usage.Shield or 0) * 0.05)
		state.Cooldowns.Shield = now + 4
		if math.random() < chance then
			act(state, function()
				raiseShield(state, targetRoot)
			end)
			return
		end
	end

	-- The player is pouring a beam volley at us: answer with our own, which
	-- turns into a beam clash.
	if ownerChar and ownerChar:GetAttribute("BeamVolley") and not state.Busy
		and ready(state, "Counter") and mana(state) > 20 and dist < 150 then
		state.Cooldowns.Counter = now + 3
		if math.random() < 0.85 then
			act(state, function()
				local c = state.Caster
				SpellRegistry.Cast("Beam", c, "Start", targetRoot.Position)
				local t = 0
				while state.Active and t < 4 and ownerChar:GetAttribute("BeamVolley") and not state.Model:GetAttribute("InClash") do
					task.wait(0.1)
					t += 0.1
					SpellRegistry.Cast("Beam", c, "Aim", targetRoot.Position)
				end
				SpellRegistry.Cast("Beam", c, "Stop")
				while state.Active and state.Model:GetAttribute("InClash") do
					task.wait(0.2)
				end
			end)
			return
		end
	end

	if state.Busy or math.random() > ACT_CHANCE then
		return
	end

	-- Pick a spell, favouring what the player uses
	local options, total = {}, 0
	for _, spell in ipairs(SPELLS) do
		if ready(state, spell.Name) and mana(state) >= spell.Mana and (not spell.MaxRange or dist <= spell.MaxRange) then
			local w = spell.Weight + (usage[spell.Name] or 0) * 1.5
			table.insert(options, { Spell = spell, W = w })
			total += w
		end
	end
	if total <= 0 then
		return
	end
	local roll = math.random() * total
	for _, o in ipairs(options) do
		roll -= o.W
		if roll <= 0 then
			state.Cooldowns[o.Spell.Name] = now + o.Spell.Cooldown
			act(state, function()
				o.Spell.Run(state, targetRoot, usage)
			end)
			return
		end
	end
end

------------------------------------------------------------ spawn
local function playTemplate(name: string, cf: CFrame, duration: number?, scale: number?, color: Color3?)
	fxEvent:FireAllClients("Template", name, cf, duration, scale, color)
end

-- Glowing eyes from the place's own VFX pack, on the clone's head
local function addEyes(model: Model)
	local head = model:FindFirstChild("Head")
	local eyesTemplate = vfxLibrary and vfxLibrary:FindFirstChild("GlowingEyes")
	if not head or not head:IsA("BasePart") or not eyesTemplate then
		return
	end
	local eyes = eyesTemplate:Clone()
	if eyes:IsA("BasePart") then
		eyes.Anchored = false
		eyes.CanCollide = false
		eyes.CanQuery = false
		eyes.CanTouch = false
		eyes.Massless = true
		eyes.Transparency = 1
		eyes.CFrame = head.CFrame
		local w = Instance.new("Weld")
		w.Part0 = head
		w.Part1 = eyes
		w.Parent = eyes
		eyes.Parent = model
	end
end

local function spawnClone(player: Player, spawnAt: CFrame?)
	local char = player.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	local root = char and char:FindFirstChild("HumanoidRootPart")
	if not hum or not root or hum.Health <= 0 then
		return
	end

	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(hum:GetAppliedDescription(), Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[Clone] Could not copy avatar:", model)
		return
	end
	model.Name = player.DisplayName .. "'s Reflection"
	local cHum = model:FindFirstChildOfClass("Humanoid") :: Humanoid
	local cRoot = model:FindFirstChild("HumanoidRootPart") :: BasePart
	if not cHum or not cRoot then
		model:Destroy()
		return
	end
	local animate = model:FindFirstChild("Animate")
	if animate then
		animate:Destroy()
	end

	-- Copy stats
	cHum.DisplayName = "Reflection of " .. player.DisplayName
	cHum.MaxHealth = hum.MaxHealth
	cHum.Health = hum.MaxHealth
	cHum.WalkSpeed = hum.WalkSpeed
	cHum.UseJumpPower = hum.UseJumpPower
	cHum.JumpPower = hum.JumpPower
	cHum.JumpHeight = hum.JumpHeight
	cHum.AutoRotate = false
	cHum.BreakJointsOnDeath = false
	local color = player:GetAttribute("MagicColor")
	if typeof(color) ~= "Color3" then
		color = Color3.fromRGB(0, 170, 255)
	end
	local maxMana = player:GetAttribute("MaxMana") or 1000
	model:SetAttribute("MagicColor", color)
	model:SetAttribute("MaxMana", maxMana)
	model:SetAttribute("Mana", maxMana)
	model:SetAttribute("IsClone", true)
	model:SetAttribute("OwnerUserId", player.UserId)
	-- Same strength as you (Archmages hit twice as hard)
	model:SetAttribute("DamageMult", player:GetAttribute("DamageMult") or 1)

	-- Sculpted from mud: one earthy brown all over
	MudLook.Apply(model)

	local pos = spawnAt and spawnAt.Position or (root.Position + root.CFrame.LookVector * SPAWN_DISTANCE)
	model:PivotTo(CFrame.lookAt(pos, Vector3.new(root.Position.X, pos.Y, root.Position.Z)))
	CollectionService:AddTag(model, "StaffCaster")
	model.Parent = workspace
	pcall(function()
		cRoot:SetNetworkOwner(nil)
	end)
	giveStaff:Invoke(model, color, player:GetAttribute("StaffKind") or "Wood")
	addEyes(model)

	local feet = pos - Vector3.new(0, 2.8, 0)
	SpellFX.Flash(pos, color, 8, 0.5)
	SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), color, 14, 0.6)
	SpellFX.Burst(pos, color, 50, 20, 0.5)
	SpellFX.Smoke(pos, color, 14)
	playTemplate("GroundCrack", CFrame.new(feet), 1.2, nil, color)
	playTemplate("StarExplosion", CFrame.new(pos), 0.15, nil, color)
	fxEvent:FireClient(player, "Announce", "Your reflection awakens", color)

	-- Turn to face the target (side-on while casting, like the player)
	local att = Instance.new("Attachment")
	att.Parent = cRoot
	local align = Instance.new("AlignOrientation")
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = att
	align.Responsiveness = 15
	align.MaxTorque = 1e6
	align.CFrame = cRoot.CFrame.Rotation
	align.Parent = cRoot

	local state: CloneState = {
		Owner = player,
		Model = model,
		Humanoid = cHum,
		Root = cRoot,
		Caster = SpellRegistry.NewCaster(model, model.Name),
		Active = true,
		Busy = false,
		Cooldowns = {},
		Conns = {},
	}
	clones[player] = state

	table.insert(state.Conns, loadAnims(cHum))
	table.insert(state.Conns, cHum.Died:Connect(function()
		playTemplate("StarExplosion", CFrame.new(cRoot.Position), 0.2, nil, color)
		fxEvent:FireClient(player, "Announce", "Reflection defeated", color)
		player:SetAttribute("ReflectionsDefeated", (player:GetAttribute("ReflectionsDefeated") or 0) + 1)
		despawn(player, true)
	end))
	table.insert(state.Conns, hum.Died:Connect(function()
		task.delay(1, despawn, player)
	end))
	table.insert(state.Conns, RunService.Heartbeat:Connect(function()
		local _, targetRoot = ownerTarget(state)
		if not targetRoot then
			return
		end
		local flat = Vector3.new(targetRoot.Position.X - cRoot.Position.X, 0, targetRoot.Position.Z - cRoot.Position.Z)
		if flat.Magnitude < 0.5 then
			return
		end
		local move = model:GetAttribute("StaffMove")
		local info = move and StaffAnim.Moves[move]
		local look = (info and info.face == "side") and flat.Unit:Cross(Vector3.yAxis) or flat.Unit
		align.CFrame = CFrame.lookAt(Vector3.zero, look)
	end))

	task.spawn(function()
		task.wait(1) -- a beat to appear before it attacks
		while state.Active and model.Parent do
			local okThink, err = pcall(think, state)
			if not okThink then
				warn("[Clone]", err)
			end
			task.wait(THINK_INTERVAL)
		end
	end)
end

------------------------------------------------------------ shrine
local SHRINE_COLOR = Color3.fromRGB(150, 110, 255)
local STONE = Color3.fromRGB(70, 68, 82)
local STONE_DARK = Color3.fromRGB(42, 40, 52)

local function shrinePart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	return p
end

-- Finds open, flat ground near the spawn for the shrine.
local mirrorDir = Vector3.new(0, 0, -1) -- which edge of the shrine the mirror stands on
local function findShrineSpot(): Vector3
	if SHRINE_POSITION then
		return SHRINE_POSITION
	end
	-- The floor of the mountain cave (see MapLayout / WorldBuilder)
	local caveSpot = require(script.Parent:WaitForChild("MapLayout")).LairSpot()
	if caveSpot then
		-- Put the mirror on the far side from the tunnel
		local world = require(script.Parent:WaitForChild("WorldBuilder")).Build()
		if world and world.CaveEntrance then
			local d = Vector3.new(world.CaveEntrance.X - caveSpot.X, 0, world.CaveEntrance.Z - caveSpot.Z)
			if d.Magnitude > 1 then
				mirrorDir = -d.Unit
			end
		end
		return caveSpot
	end
	local spawn = workspace:FindFirstChildOfClass("SpawnLocation")
	local origin = spawn and spawn.Position or Vector3.zero
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { workspace.Terrain }
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		table.insert(ignore, baseplate)
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = ignore

	for _, dist in ipairs({ 90, 130, 170, 220, 280 }) do
		for i = 0, 11 do
			local a = i / 12 * math.pi * 2
			local spot = origin + Vector3.new(math.cos(a) * dist, 0, math.sin(a) * dist)
			-- Ground height under the spot
			local down = workspace:Raycast(spot + Vector3.new(0, 200, 0), Vector3.new(0, -400, 0), RaycastParams.new())
			local groundY = down and down.Position.Y or 0
			local center = Vector3.new(spot.X, groundY, spot.Z)
			local blockers = workspace:GetPartBoundsInBox(
				CFrame.new(center + Vector3.new(0, 16, 0)),
				Vector3.new(SHRINE_RADIUS * 2 + 6, 30, SHRINE_RADIUS * 2 + 6),
				params
			)
			if #blockers == 0 then
				return center
			end
		end
	end
	return origin + Vector3.new(0, 0, -300)
end

local function buildShrine(): (Model, BasePart, CFrame)
	local center = findShrineSpot()
	local model = Instance.new("Model")
	model.Name = "MirrorShrine"

	-- Round stone floor with a glowing rune ring
	local floor = shrinePart({
		Name = "Floor",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.2, SHRINE_RADIUS * 2, SHRINE_RADIUS * 2),
		CFrame = CFrame.new(center + Vector3.new(0, 0.6, 0)) * CFrame.Angles(0, 0, math.pi / 2),
		Material = Enum.Material.Slate,
		Color = STONE,
	})
	floor.Parent = model
	local inlay = shrinePart({
		Name = "Inlay",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(1.25, SHRINE_RADIUS * 1.7, SHRINE_RADIUS * 1.7),
		CFrame = floor.CFrame,
		Material = Enum.Material.Slate,
		Color = STONE_DARK,
		CanCollide = false,
	})
	inlay.Parent = model
	for i = 0, 47 do
		local a = i / 48 * math.pi * 2
		local r = SHRINE_RADIUS * 0.86
		local rune = shrinePart({
			Name = "Rune",
			Size = Vector3.new(0.2, 0.12, (i % 4 == 0) and 2.4 or 1.4),
			CFrame = CFrame.new(center + Vector3.new(math.cos(a) * r, 1.26, math.sin(a) * r)) * CFrame.Angles(0, -a, 0),
			Material = Enum.Material.Neon,
			Color = SHRINE_COLOR,
			CanCollide = false,
		})
		rune.Parent = model
	end

	-- Pillars around the edge, each with a glowing crystal on top
	for i = 0, 7 do
		local a = i / 8 * math.pi * 2 + math.pi / 8
		local r = SHRINE_RADIUS - 2.5
		local base = center + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local pillar = shrinePart({
			Name = "Pillar",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(13, 2.4, 2.4),
			CFrame = CFrame.new(base + Vector3.new(0, 7.7, 0)) * CFrame.Angles(0, 0, math.pi / 2),
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(190, 186, 200),
		})
		pillar.Parent = model
		local cap = shrinePart({
			Name = "Cap",
			Size = Vector3.new(3.2, 0.8, 3.2),
			CFrame = CFrame.new(base + Vector3.new(0, 14.4, 0)),
			Material = Enum.Material.Marble,
			Color = Color3.fromRGB(170, 166, 182),
		})
		cap.Parent = model
		local crystal = shrinePart({
			Name = "Crystal",
			Size = Vector3.new(0.9, 1.8, 0.9),
			CFrame = CFrame.new(base + Vector3.new(0, 15.9, 0)) * CFrame.Angles(0, a, math.rad(45)),
			Material = Enum.Material.Neon,
			Color = SHRINE_COLOR,
			CanCollide = false,
		})
		local light = Instance.new("PointLight")
		light.Color = SHRINE_COLOR
		light.Range = 16
		light.Brightness = 1.5
		light.Parent = crystal
		crystal.Parent = model
	end

	-- The mirror, at the north edge, facing the center
	local mirrorBase = center + Vector3.new(0, 1.2, 0) + mirrorDir * (SHRINE_RADIUS - 7)
	local facing = CFrame.lookAt(mirrorBase, Vector3.new(center.X, mirrorBase.Y, center.Z))
	local function mirrorPiece(size: Vector3, offset: Vector3, props: { [string]: any })
		local p = shrinePart(props)
		p.Size = size
		p.CFrame = facing * CFrame.new(offset)
		p.Parent = model
		return p
	end
	local frameProps = { Material = Enum.Material.Marble, Color = Color3.fromRGB(205, 200, 215) }
	mirrorPiece(Vector3.new(12, 1.4, 4), Vector3.new(0, 0.7, 0), frameProps) -- step
	mirrorPiece(Vector3.new(1.2, 15, 1.4), Vector3.new(-5.2, 8.9, 0), frameProps)
	mirrorPiece(Vector3.new(1.2, 15, 1.4), Vector3.new(5.2, 8.9, 0), frameProps)
	mirrorPiece(Vector3.new(11.6, 1.4, 1.6), Vector3.new(0, 16.6, 0), frameProps)
	mirrorPiece(Vector3.new(3, 2.4, 1.2), Vector3.new(0, 18.4, 0), { Material = Enum.Material.Neon, Color = SHRINE_COLOR, CanCollide = false })
	local glass = mirrorPiece(Vector3.new(9.2, 14, 0.3), Vector3.new(0, 8.9, 0), {
		Name = "MirrorGlass",
		Material = Enum.Material.Glass,
		Color = Color3.fromRGB(30, 24, 50),
		Reflectance = 0.6,
		Transparency = 0.15,
	})
	local glow = mirrorPiece(Vector3.new(9.4, 14.2, 0.1), Vector3.new(0, 8.9, -0.25), {
		Name = "MirrorGlow",
		Material = Enum.Material.ForceField,
		Color = SHRINE_COLOR,
		CanCollide = false,
	})
	local mirrorLight = Instance.new("SurfaceLight")
	mirrorLight.Face = Enum.NormalId.Front
	mirrorLight.Color = SHRINE_COLOR
	mirrorLight.Range = 18
	mirrorLight.Brightness = 2
	mirrorLight.Parent = glow

	local sign = Instance.new("BillboardGui")
	sign.Size = UDim2.fromOffset(300, 50)
	sign.StudsOffset = Vector3.new(0, 11, 0)
	sign.MaxDistance = 140
	sign.LightInfluence = 0
	sign.Parent = glass
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Fantasy
	label.TextScaled = true
	label.Text = "Mirror of Reflection"
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Parent = sign
	local labelStroke = Instance.new("UIStroke")
	labelStroke.Color = SHRINE_COLOR
	labelStroke.Thickness = 2
	labelStroke.Parent = label

	-- The place's own aura effects on the shrine floor
	if vfxLibrary then
		local aura = vfxLibrary:FindFirstChild("ShrineAura")
		if aura then
			local a = aura:Clone()
			for _, d in ipairs(a:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					d.CanQuery = false
					d.Transparency = 1
				end
			end
			a:PivotTo(CFrame.new(center + Vector3.new(0, 1.3, 0)))
			a.Parent = model
		end
		local floorFx = vfxLibrary:FindFirstChild("ShrineFloor")
		if floorFx then
			local f = floorFx:Clone()
			for _, d in ipairs(f:GetDescendants()) do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					d.CanQuery = false
					d.Transparency = 1
				end
			end
			f:PivotTo(facing * CFrame.new(0, 0.2, -4))
			f.Parent = model
		end
	end

	model.Parent = workspace
	-- Where reflections step out: just in front of the mirror
	local emerge = facing * CFrame.new(0, 3.2, -4)
	return model, glass, emerge
end

local shrine, mirror, emergeAt = buildShrine()
local shrineCenter = (shrine:FindFirstChild("Floor") :: BasePart).Position

------------------------------------------------------------ the Mirror Trial
-- Walk into the shrine and the trial begins on its own:
--   Stage 1: three echoes of your friends (fire, water, lightning) at once
--   Stage 2: once all three fall, your own reflection steps out
local EchoMinions = require(script.Parent:WaitForChild("EchoMinions"))

local ENTER_RADIUS = SHRINE_RADIUS * 0.8 -- step this far in to trigger
local LEAVE_RADIUS = SHRINE_RADIUS * 3 -- run this far away and it resets
local RETRY_COOLDOWN = 20

type Trial = { Stage: number, Echoes: { any }, Alive: number, Active: boolean, StartDefeats: number }
local trials: { [Player]: Trial } = {}
local readyAt: { [Player]: number } = {}

local function announce(player: Player, text: string, color: Color3?)
	fxEvent:FireClient(player, "Announce", text, color or SHRINE_COLOR)
end

local function endTrial(player: Player, message: string?, color: Color3?)
	local trial = trials[player]
	if not trial then
		return
	end
	trials[player] = nil
	trial.Active = false
	for _, e in ipairs(trial.Echoes) do
		if e.Active then
			e.Stop()
		end
	end
	despawn(player)
	readyAt[player] = os.clock() + RETRY_COOLDOWN
	if message then
		announce(player, message, color)
	end
end

local function stageTwo(player: Player, trial: Trial)
	if not trial.Active then
		return
	end
	trial.Stage = 2
	announce(player, "Stage II - Face your Reflection")
	task.wait(3)
	if not trial.Active then
		return
	end
	local p = mirror.Position
	SpellFX.Flash(p, SHRINE_COLOR, 12, 0.5)
	SpellFX.Burst(p, SHRINE_COLOR, 50, 16, 0.5)
	spawnClone(player, emergeAt)
end

local function startTrial(player: Player)
	local trial: Trial = {
		Stage = 1,
		Echoes = {},
		Alive = 0,
		Active = true,
		StartDefeats = player:GetAttribute("ReflectionsDefeated") or 0,
	}
	trials[player] = trial
	announce(player, "The mirror stirs...")
	local p = mirror.Position
	SpellFX.Flash(p, SHRINE_COLOR, 12, 0.6)
	SpellFX.Ring(CFrame.lookAt(shrineCenter, shrineCenter + Vector3.yAxis), SHRINE_COLOR, SHRINE_RADIUS * 1.6, 0.8)
	-- Let "The mirror stirs..." finish (shown ~2.2 s + 0.5 s fade) first
	task.wait(3)
	if not trial.Active then
		return
	end
	announce(player, "Stage I - Echoes of your Companions")
	task.wait(1.2) -- the echoes step out as the title settles
	if not trial.Active then
		return
	end

	-- Three friends step out of the mirror, side by side
	local friends = EchoMinions.Friends(player, 3)
	local elements = { "Fire", "Water", "Lightning" }
	for i, element in ipairs(elements) do
		local offset = Vector3.new((i - 2) * 7, 0, 0)
		local at = emergeAt * CFrame.new(offset) * CFrame.new(0, 0, -2)
		local echo = EchoMinions.Spawn(player, element, at, friends[i], function()
			trial.Alive -= 1
			if trial.Active and trial.Alive <= 0 then
				task.spawn(stageTwo, player, trial)
			end
		end)
		if echo then
			trial.Alive += 1
			table.insert(trial.Echoes, echo)
		end
	end
	if trial.Alive == 0 then
		task.spawn(stageTwo, player, trial) -- couldn't spawn echoes: go straight on
	end
end

-- Watch who walks in, who wins, who flees and who falls
local checkAccum = 0
RunService.Heartbeat:Connect(function(dt)
	-- Pulse the mirror while a trial is running
	local glow = shrine:FindFirstChild("MirrorGlow")
	if glow and glow:IsA("BasePart") then
		glow.Transparency = next(trials) and (0.2 + math.sin(os.clock() * 4) * 0.15) or 0.5
	end

	checkAccum += dt
	if checkAccum < 0.4 then
		return
	end
	checkAccum = 0
	for _, player in ipairs(Players:GetPlayers()) do
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart")
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		local trial = trials[player]
		if root and hum then
			local flat = Vector3.new(root.Position.X - shrineCenter.X, 0, root.Position.Z - shrineCenter.Z).Magnitude
			if trial then
				if hum.Health <= 0 then
					endTrial(player, "The mirror claims another...", Color3.fromRGB(150, 32, 30))
				elseif flat > LEAVE_RADIUS then
					endTrial(player, "The mirror falls silent")
				elseif trial.Stage == 2 and not clones[player] and (player:GetAttribute("ReflectionsDefeated") or 0) > trial.StartDefeats then
					endTrial(player, "Trial complete - you have mastered yourself", Color3.fromRGB(240, 204, 120))
				end
			elseif flat < ENTER_RADIUS and hum.Health > 0 and os.clock() >= (readyAt[player] or 0) then
				task.spawn(startTrial, player)
			end
		elseif trial then
			endTrial(player)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	endTrial(player)
	despawn(player)
	readyAt[player] = nil
end)
