-- The Stone Colossus: a boss sleeping in the Stonefield (see WorldBuilder).
--
-- Until someone comes close it is just a huge, mossy boulder half sunk in
-- the ground. Step near it and the ground shakes, the boulder splits, and a
-- hunched, Stone Talus-style rock golem (mossy boulders, huge fists, glowing
-- ore in its chest) about as tall as two trees drags itself out of the earth.
--
-- Attacks:
--   Fist Slam    : a warning circle under its target, then a fist crashes down
--   Stomp        : lifts a foot and stomps; a shockwave rolls out (jump it!)
--   Boulder Toss : rips up a boulder and hurls it at far-away targets
--
-- It returns to sleep (healed) if everyone leaves, and wakes again some time
-- after it's defeated.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local GolemBody = require(script.Parent:WaitForChild("GolemBody"))
local WorldBuilder = require(script.Parent:WaitForChild("WorldBuilder"))
local fxEvent = ShieldService.FXEvent

local NAME = "Stone Colossus"
local TREE_HEIGHT_FALLBACK = 85
local HEIGHT_IN_TREES = 2 -- "about the size of two trees"
local MAX_HEALTH = 6000
local WAKE_DISTANCE = 45 -- studs from the boulder's edge
local AGGRO_RANGE = 320
local LEASH = 220 -- how far it will wander from home
local SLEEP_AFTER = 25 -- seconds with nobody around
local RESPAWN_TIME = 240
local WALK_SPEED = 9
local TURN_SPEED = 0.45 -- radians per second; the colossus turns deliberately
local GLOW = Color3.fromRGB(255, 150, 60)
local STONE = Color3.fromRGB(118, 112, 104)
local ORE = Color3.fromRGB(70, 255, 215) -- the glowing weak-point ore on its chest
local ORE_DAMAGE_MULT = 1 -- damage multiplier for hits on the ore (it's the only thing that hurts it)

local SLAM = { Cooldown = 4.5, Warn = 1.1, Damage = 35, RadiusPerScale = 1.5, Stun = 0.5 }
local STOMP = { Cooldown = 10, Warn = 0.9, Damage = 22, RangePerScale = 7, Stun = 0.8 }
local TOSS = { Cooldown = 5.5, Damage = 28 }

------------------------------------------------------------ helpers
local function rootOf(model: Instance?): BasePart?
	local r = model and model:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end

local function sound(id: string, parent: Instance, volume: number, speed: number)
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = speed
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = 80
	s.RollOffMaxDistance = 1200
	s.Parent = parent
	s:Play()
	Debris:AddItem(s, 5)
end
local RUMBLE = "rbxassetid://2101148"
local SMASH = "rbxassetid://5540424854"
local WHOOSH = "rbxassetid://9120769331"

local function treeHeight(): number
	local heights = {}
	for _, m in ipairs(workspace:GetDescendants()) do
		if m:IsA("BasePart") and m.Name == "Trunk" then
			table.insert(heights, m.Size.Y)
			if #heights > 60 then
				break
			end
		end
	end
	table.sort(heights)
	return heights[math.max(1, math.floor(#heights / 2))] or TREE_HEIGHT_FALLBACK
end

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
local function groundY(x: number, z: number, ignore: { Instance }): number
	groundParams.FilterDescendantsInstances = ignore
	local hit = workspace:Raycast(Vector3.new(x, 400, z), Vector3.new(0, -800, 0), groundParams)
	return hit and hit.Position.Y or 0
end

local function announceNear(pos: Vector3, radius: number, text: string)
	for _, p in ipairs(Players:GetPlayers()) do
		local r = rootOf(p.Character)
		if r and (r.Position - pos).Magnitude <= radius then
			fxEvent:FireClient(p, "Announce", text, GLOW)
		end
	end
end

local function quake(pos: Vector3, strength: number, radius: number)
	fxEvent:FireAllClients("Quake", pos, strength, radius)
end

------------------------------------------------------------ boss
local home: Vector3? = nil
local scale = 1
local state = "Sleeping" -- Sleeping | Waking | Awake | Dead
local boulder: Model? = nil
local body: any = nil
local caster: any = nil
local brainToken = 0

local function ignoreList(): { Instance }
	local list = { workspace:FindFirstChild("MagicFX"), ShieldService.Folder }
	if body then
		table.insert(list, body.Model)
	end
	if boulder then
		table.insert(list, boulder)
	end
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(list, m)
		end
	end
	return list
end

-- The sleeping form: a great mossy boulder sunk into the field
local function makeBoulder()
	if boulder then
		boulder:Destroy()
	end
	local m = Instance.new("Model")
	m.Name = "Strange Boulder"
	local size = 6.5 * scale
	local gy = groundY(home.X, home.Z, ignoreList())
	local rng = Random.new(7)
	local function rock(s: Vector3, offset: Vector3, mat: Enum.Material, color: Color3)
		local p = Instance.new("Part")
		p.Shape = Enum.PartType.Ball
		p.Size = s
		p.Material = mat
		p.Color = color
		p.Anchored = true
		p.CFrame = CFrame.new(Vector3.new(home.X, gy, home.Z) + offset) * CFrame.Angles(rng:NextNumber(0, 6), rng:NextNumber(0, 6), 0)
		p.Parent = m
		return p
	end
	rock(Vector3.new(size * 1.3, size, size * 1.15), Vector3.new(0, size * 0.18, 0), Enum.Material.Rock, STONE)
	rock(Vector3.new(size * 0.8, size * 0.65, size * 0.7), Vector3.new(size * 0.45, size * 0.05, size * 0.2), Enum.Material.Slate, STONE:Lerp(Color3.new(0, 0, 0), 0.1))
	rock(Vector3.new(size * 0.7, size * 0.55, size * 0.8), Vector3.new(-size * 0.4, 0, -size * 0.3), Enum.Material.Rock, STONE:Lerp(Color3.new(1, 1, 1), 0.05))
	rock(Vector3.new(size * 1.05, size * 0.25, size * 0.95), Vector3.new(0, size * 0.62, 0), Enum.Material.Grass, Color3.fromRGB(86, 120, 58))
	-- A faint glow seeping from the cracks gives it away to the observant
	local seam = Instance.new("Part")
	seam.Material = Enum.Material.Neon
	seam.Color = ORE
	seam.Transparency = 0.6
	seam.Size = Vector3.new(size * 0.04, size * 0.5, size * 0.9)
	seam.Anchored = true
	seam.CanCollide = false
	seam.CFrame = CFrame.new(Vector3.new(home.X, gy + size * 0.2, home.Z)) * CFrame.Angles(0, 0.6, 0.2)
	seam.Parent = m
	m:SetAttribute("Radius", size * 0.65)
	m.Parent = workspace:FindFirstChild("World") or workspace
	boulder = m
end

local function setJoint(name: string, angles: CFrame, t: number, style: Enum.EasingStyle?)
	local j = body and body.Joints[name]
	if j then
		TweenService:Create(j, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = body.Base[name] * angles }):Play()
	end
end

local function standCF(x: number, z: number, look: Vector3): CFrame
	local y = groundY(x, z, ignoreList()) + body.HipOffset
	local pos = Vector3.new(x, y, z)
	return CFrame.lookAt(pos, pos + Vector3.new(look.X, 0, look.Z))
end

-- Players and golems the colossus can fight
local function targets(): { Model }
	local list = {}
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and (not body or m ~= body.Model) then
			local h = m:FindFirstChildOfClass("Humanoid")
			local r = rootOf(m)
			if h and r and h.Health > 0 and (Players:GetPlayerFromCharacter(m) or m:GetAttribute("GolemOwner")) then
				if (r.Position - home).Magnitude <= AGGRO_RANGE then
					table.insert(list, m)
				end
			end
		end
	end
	return list
end

local function within(pos: Vector3, radius: number, groundOnly: boolean?): { Model }
	local list = {}
	for _, m in ipairs(targets()) do
		local r = rootOf(m) :: BasePart
		local d = Vector3.new(r.Position.X - pos.X, 0, r.Position.Z - pos.Z).Magnitude
		if d <= radius and (not groundOnly or r.Position.Y - pos.Y < 7) then
			table.insert(list, m)
		end
	end
	return list
end

local function shove(m: Model, from: Vector3, power: number)
	local r = rootOf(m)
	if not r then
		return
	end
	local d = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
	d = d.Magnitude > 0.1 and d.Unit or Vector3.zAxis
	local att = Instance.new("Attachment")
	att.Parent = r
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.MaxForce = 8e4
	lv.VectorVelocity = d * power + Vector3.new(0, power * 0.5, 0)
	lv.Parent = r
	Debris:AddItem(att, 0.25)
	Debris:AddItem(lv, 0.25)
end

------------------------------------------------------------ attacks
local function fistSlam(target: Model)
	local tr = rootOf(target)
	if not tr then
		return
	end
	local spot = Vector3.new(tr.Position.X, groundY(tr.Position.X, tr.Position.Z, ignoreList()), tr.Position.Z)
	local radius = SLAM.RadiusPerScale * scale
	fxEvent:FireAllClients("Circle", CFrame.lookAt(spot + Vector3.new(0, 0.4, 0), spot + Vector3.new(0, 10, 0)), GLOW, radius * 2, SLAM.Warn + 0.3, "Fire", SLAM.Warn, true)
	-- Raise the right fist high
	setJoint("RightShoulder", CFrame.Angles(math.rad(165), 0, math.rad(-10)), SLAM.Warn * 0.8)
	task.wait(SLAM.Warn)
	if state ~= "Awake" then
		return
	end
	setJoint("RightShoulder", CFrame.Angles(math.rad(70), 0, 0), 0.15, Enum.EasingStyle.Back)
	task.wait(0.13)
	sound(SMASH, body.Root, 3, 0.35)
	sound(RUMBLE, body.Root, 2.5, 0.5)
	quake(spot, 1.2, 160)
	fxEvent:FireAllClients("Template", "GroundCrack", CFrame.new(spot), 1.4, scale * 0.45, GLOW)
	SpellFX.Ring(CFrame.lookAt(spot, spot + Vector3.yAxis), STONE, radius * 2.4, 0.5)
	SpellFX.Smoke(spot, STONE, 20)
	SpellFX.Burst(spot, STONE, 50, 40, 2)
	for _, m in ipairs(within(spot, radius)) do
		Combat.Damage(m, SLAM.Damage, caster, { Kind = "Earth" })
		Combat.Stun(m, SLAM.Stun)
		shove(m, spot, 60)
	end
	task.wait(0.6)
	setJoint("RightShoulder", CFrame.new(), 0.8)
	task.wait(0.5)
end

local function stomp()
	local range = STOMP.RangePerScale * scale
	local foot = body.Root.Position - Vector3.new(0, body.HipOffset, 0)
	fxEvent:FireAllClients("Circle", CFrame.lookAt(foot + Vector3.new(0, 0.4, 0), foot + Vector3.new(0, 10, 0)), GLOW, range * 2, STOMP.Warn + 0.4, "Spirit", STOMP.Warn, true)
	setJoint("LeftHip", CFrame.Angles(math.rad(-60), 0, 0), STOMP.Warn * 0.8)
	task.wait(STOMP.Warn)
	if state ~= "Awake" then
		return
	end
	setJoint("LeftHip", CFrame.new(), 0.12, Enum.EasingStyle.Back)
	task.wait(0.12)
	sound(RUMBLE, body.Root, 3, 0.4)
	quake(foot, 1.5, 220)
	SpellFX.Ring(CFrame.lookAt(foot, foot + Vector3.yAxis), STONE, range * 2.2, 0.7)
	SpellFX.Smoke(foot, STONE, 24)
	fxEvent:FireAllClients("Template", "GroundCrack", CFrame.new(foot), 1.6, scale * 0.6, GLOW)
	-- Only people on the ground get hit: jump the shockwave
	for _, m in ipairs(within(foot, range, true)) do
		Combat.Damage(m, STOMP.Damage, caster, { Kind = "Earth" })
		Combat.Stun(m, STOMP.Stun)
		shove(m, foot, 45)
	end
	task.wait(0.8)
end

local function toss(target: Model)
	local tr = rootOf(target)
	if not tr then
		return
	end
	setJoint("LeftShoulder", CFrame.Angles(math.rad(170), 0, 0), 0.6)
	SpellFX.Burst(body.Root.Position - Vector3.new(0, body.HipOffset - 2, 0), STONE, 30, 20, 2)
	task.wait(0.65)
	if state ~= "Awake" or not tr.Parent then
		setJoint("LeftShoulder", CFrame.new(), 0.5)
		return
	end
	setJoint("LeftShoulder", CFrame.Angles(math.rad(40), 0, 0), 0.2, Enum.EasingStyle.Back)
	local hand = body.Root.CFrame:PointToWorldSpace(Vector3.new(-3.6 * scale, 4 * scale, -2 * scale))
	SpellRegistry.Cast("RawBolt", caster, hand, (tr.Position - hand).Unit, GLOW, {
		Scale = 4.5, Damage = TOSS.Damage, Burn = false, Kind = "Earth", SpeedScale = 0.7,
		Target = target, TurnRate = 0.7, IgnoreExtra = { body.Model },
	})
	sound(WHOOSH, body.Root, 2.5, 0.6)
	task.wait(0.6)
	setJoint("LeftShoulder", CFrame.new(), 0.6)
	task.wait(0.3)
end

------------------------------------------------------------ life cycle
-- When the body becomes solid, anyone standing inside it would get stuck, so
-- move them to the nearest free spot outside first.
local function ejectOverlappingPlayers()
	if not body then
		return
	end
	local chars = {}
	for _, p in ipairs(Players:GetPlayers()) do
		if p.Character then
			table.insert(chars, p.Character)
		end
	end
	if #chars == 0 then
		return
	end
	local charParams = OverlapParams.new()
	charParams.FilterType = Enum.RaycastFilterType.Include
	charParams.FilterDescendantsInstances = chars
	local inside: { [Model]: boolean } = {}
	for _, piece in ipairs(body.Model:GetChildren()) do
		if piece:IsA("BasePart") and piece ~= body.Root then
			for _, hit in ipairs(workspace:GetPartsInPart(piece, charParams)) do
				local m = hit:FindFirstAncestorOfClass("Model")
				if m then
					inside[m] = true
				end
			end
		end
	end
	local bodyParams = OverlapParams.new()
	bodyParams.FilterType = Enum.RaycastFilterType.Include
	bodyParams.FilterDescendantsInstances = { body.Model }
	local center = body.Root.Position
	for m in pairs(inside) do
		local r = rootOf(m)
		if r then
			local away = Vector3.new(r.Position.X - center.X, 0, r.Position.Z - center.Z)
			away = away.Magnitude > 0.1 and away.Unit or Vector3.xAxis
			for i = 1, 60 do
				local x, z = center.X + away.X * i * 6, center.Z + away.Z * i * 6
				local y = groundY(x, z, ignoreList()) + 5
				if #workspace:GetPartBoundsInBox(CFrame.new(x, y + 2, z), Vector3.new(6, 10, 6), bodyParams) == 0 then
					m:PivotTo(CFrame.new(x, y, z) * m:GetPivot().Rotation)
					break
				end
			end
		end
	end
end

local wake -- forward
local sleep

local function crumble()
	if not body then
		return
	end
	local model = body.Model
	local pos = body.Root.Position
	announceNear(pos, 600, "The Stone Colossus crumbles")
	quake(pos, 2, 300)
	sound(RUMBLE, body.Root, 3, 0.35)
	-- Everyone who fought it gets their mana back
	for _, m in ipairs(within(pos, AGGRO_RANGE)) do
		local p = Players:GetPlayerFromCharacter(m)
		if p then
			Combat.GiveMana(p, p:GetAttribute("MaxMana") or 1000)
			local r = rootOf(m)
			if r then
				Combat.Text(r.Position + Vector3.new(0, 4, 0), "COLOSSUS FELLED", GLOW)
			end
		end
	end
	model:SetAttribute("Crumbling", true) -- the body stops holding together
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("CFrameValue") then
			d:Destroy()
		end
	end
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = true
			d.Massless = false
			d.AssemblyLinearVelocity = Vector3.new(math.random(-20, 20), math.random(5, 25), math.random(-20, 20))
			TweenService:Create(d, TweenInfo.new(4, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		elseif d:IsA("Light") then
			d.Enabled = false
		end
	end
	Debris:AddItem(model, 4.5)
	body = nil
	if caster then
		caster.Parent = nil
		caster = nil
	end
	state = "Dead"
	task.delay(RESPAWN_TIME, function()
		if state == "Dead" then
			state = "Sleeping"
			makeBoulder()
		end
	end)
end

local function brain(token: number)
	local ready = { Slam = os.clock() + 2, Stomp = os.clock() + 5, Toss = os.clock() + 3 }
	local lonelySince = nil
	local facing = body.Root.CFrame.LookVector
	local walkClock = 0
	local last = os.clock()
	while state == "Awake" and brainToken == token and body do
		local now = os.clock()
		local dt = now - last
		last = now
		-- Pick the nearest target
		local best, bestDist = nil, math.huge
		for _, m in ipairs(targets()) do
			local r = rootOf(m) :: BasePart
			local d = Vector3.new(r.Position.X - body.Root.Position.X, 0, r.Position.Z - body.Root.Position.Z).Magnitude
			if d < bestDist then
				best, bestDist = m, d
			end
		end
		if not best then
			lonelySince = lonelySince or now
			if now - lonelySince > SLEEP_AFTER then
				sleep()
				return
			end
		else
			lonelySince = nil
			local tr = rootOf(best) :: BasePart
			local to = Vector3.new(tr.Position.X - body.Root.Position.X, 0, tr.Position.Z - body.Root.Position.Z)
			-- Turn slowly toward the target
			if to.Magnitude > 1 then
				local want = to.Unit
				local angle = math.acos(math.clamp(facing:Dot(want), -1, 1))
				local step = math.min(angle, TURN_SPEED * dt)
				if angle > 1e-3 then
					local axis = facing:Cross(want).Y >= 0 and 1 or -1
					facing = (CFrame.Angles(0, axis * step, 0):VectorToWorldSpace(facing)).Unit
				end
			end
			local reach = 8 * scale
			local pos = body.Root.Position
			-- Walk closer if out of reach (but stay near home)
			local moving = false
			if bestDist > reach * 0.8 and bestDist < AGGRO_RANGE then
				local nextPos = pos + Vector3.new(facing.X, 0, facing.Z) * WALK_SPEED * dt
				if (Vector3.new(nextPos.X - home.X, 0, nextPos.Z - home.Z)).Magnitude <= LEASH then
					body.Model:PivotTo(standCF(nextPos.X, nextPos.Z, facing))
					moving = true
				end
			end
			if not moving then
				body.Model:PivotTo(standCF(pos.X, pos.Z, facing))
			end
			-- Heavy steps
			if moving then
				local before = math.sin(walkClock)
				walkClock += dt * 1.6
				local swing = math.sin(walkClock) * math.rad(22)
				body.Joints.LeftHip.Value = body.Base.LeftHip * CFrame.Angles(swing, 0, 0)
				body.Joints.RightHip.Value = body.Base.RightHip * CFrame.Angles(-swing, 0, 0)
				if (before < 0) ~= (math.sin(walkClock) < 0) then
					quake(pos, 0.5, 120)
					sound(RUMBLE, body.Root, 1.5, 0.6)
				end
			end
			-- Attack
			local facingTarget = to.Magnitude < 1 or facing:Dot(to.Unit) > 0.7
			if facingTarget then
				local ok, err = true, nil
				if now >= ready.Stomp and #within(pos, STOMP.RangePerScale * scale * 0.7) >= 1 then
					ready.Stomp = now + STOMP.Cooldown
					ok, err = pcall(stomp)
				elseif now >= ready.Slam and bestDist <= reach * 1.3 then
					ready.Slam = now + SLAM.Cooldown
					ok, err = pcall(fistSlam, best)
				elseif now >= ready.Toss and bestDist > reach then
					ready.Toss = now + TOSS.Cooldown
					ok, err = pcall(toss, best)
				end
				if not ok then
					warn("[Colossus]", err)
				end
				last = os.clock()
			end
		end
		task.wait(0.05)
	end
end

function wake()
	if state ~= "Sleeping" or not home then
		return
	end
	state = "Waking"
	brainToken += 1
	local token = brainToken
	announceNear(home, 500, "The ground trembles...")
	quake(home, 1, 250)
	sound(RUMBLE, boulder and boulder:FindFirstChildWhichIsA("BasePart") or workspace, 3, 0.4)
	task.wait(1.2)

	-- Build the colossus deep underground
	local height = math.clamp(treeHeight() * HEIGHT_IN_TREES, 60, 190)
	scale = height / 10.2
	body = GolemBody.Build(Enum.Material.Rock, STONE, GLOW, MAX_HEALTH, { Scale = scale, Moss = true, Style = "Talus", OreColor = ORE })
	local model = body.Model
	model.Name = NAME
	body.Humanoid.DisplayName = NAME
	body.Humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	body.Root.Anchored = true
	body.Root.CanCollide = false
	model:SetAttribute("BossName", NAME)
	model:SetAttribute("MagicColor", GLOW)
	CollectionService:AddTag(model, "Boss")
	model:SetAttribute("WeakPointOnly", true) -- only the glowing ore can hurt it (see Combat.Damage)
	model:SetAttribute("WeakPointMultiplier", ORE_DAMAGE_MULT)
	caster = SpellRegistry.NewCaster(model, NAME)

	-- Face the nearest player
	local look = Vector3.zAxis
	local near = targets()[1]
	local nr = near and rootOf(near)
	if nr then
		local d = Vector3.new(nr.Position.X - home.X, 0, nr.Position.Z - home.Z)
		if d.Magnitude > 1 then
			look = d.Unit
		end
	end
	local final = standCF(home.X, home.Z, look)
	local start = final - Vector3.new(0, height + 10, 0)
	model:PivotTo(start)
	body.Joints.LeftShoulder.Value = body.Base.LeftShoulder * CFrame.Angles(math.rad(160), 0, math.rad(15))
	body.Joints.RightShoulder.Value = body.Base.RightShoulder * CFrame.Angles(math.rad(160), 0, math.rad(-15))
	model.Parent = workspace

	-- The boulder splits apart
	if boulder then
		local b = boulder
		boulder = nil
		for _, p in ipairs(b:GetChildren()) do
			if p:IsA("BasePart") then
				p.Anchored = false
				p.AssemblyLinearVelocity = Vector3.new(math.random(-30, 30), math.random(20, 50), math.random(-30, 30))
				TweenService:Create(p, TweenInfo.new(2.5), { Transparency = 1 }):Play()
			end
		end
		Debris:AddItem(b, 2.6)
	end
	announceNear(home, 500, "The Stone Colossus awakens!")
	fxEvent:FireAllClients("Template", "GroundCrack", CFrame.new(home), 4, scale * 0.8, GLOW)

	-- Rise out of the earth
	local rise = 4
	local t0 = os.clock()
	local nextFx = 0
	while os.clock() - t0 < rise do
		local a = (os.clock() - t0) / rise
		local e = 1 - (1 - a) ^ 2
		local jitter = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * scale * 0.15 * (1 - a)
		model:PivotTo(start:Lerp(final, e) + jitter)
		if os.clock() >= nextFx then
			nextFx = os.clock() + 0.35
			SpellFX.Smoke(home, STONE, 14)
			SpellFX.Burst(home + Vector3.new(0, 2, 0), STONE, 30, 30, 2.5)
			quake(home, 0.8, 250)
		end
		RunService.Heartbeat:Wait()
	end
	model:PivotTo(final)
	-- Now that it has risen, make the body solid (after moving anyone inside it out)
	ejectOverlappingPlayers()
	body.SetCollide(true)
	setJoint("LeftShoulder", CFrame.new(), 1)
	setJoint("RightShoulder", CFrame.new(), 1)
	sound(RUMBLE, body.Root, 3, 0.3)
	quake(home, 1.6, 300)

	body.Humanoid.Died:Connect(function()
		if state == "Awake" then
			crumble()
		end
	end)
	state = "Awake"
	task.spawn(brain, token)
end

function sleep()
	if not body then
		return
	end
	state = "Waking" -- busy
	brainToken += 1
	body.SetCollide(false) -- it sinks into the ground, so stop colliding
	local model = body.Model
	local from = model:GetPivot()
	local to = from - Vector3.new(0, body.Height + 10, 0)
	announceNear(home, 400, "The Colossus sinks back into the earth")
	local t0 = os.clock()
	while os.clock() - t0 < 3 do
		model:PivotTo(from:Lerp(to, (os.clock() - t0) / 3))
		RunService.Heartbeat:Wait()
	end
	model:Destroy()
	body = nil
	if caster then
		caster.Parent = nil
		caster = nil
	end
	state = "Sleeping"
	makeBoulder()
end

------------------------------------------------------------ start
task.spawn(function()
	local world = WorldBuilder.Build()
	if not world or not world.BossHome then
		warn("[Colossus] No place for the colossus; it will not appear.")
		return
	end
	home = world.BossHome
	scale = math.clamp(treeHeight() * HEIGHT_IN_TREES, 60, 190) / 10.2
	makeBoulder()
	-- Wake when someone walks up to the boulder
	while true do
		task.wait(0.5)
		if state == "Sleeping" and boulder then
			local radius = (boulder:GetAttribute("Radius") or 20) + WAKE_DISTANCE
			for _, p in ipairs(Players:GetPlayers()) do
				local r = rootOf(p.Character)
				local h = p.Character and p.Character:FindFirstChildOfClass("Humanoid")
				if r and h and h.Health > 0 and Vector3.new(r.Position.X - home.X, 0, r.Position.Z - home.Z).Magnitude <= radius then
					task.spawn(wake)
					break
				end
			end
		end
	end
end)
