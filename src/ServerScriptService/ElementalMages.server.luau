-- Open-world rogue mages. All archetype values are centralized in MageData;
-- one shared Heartbeat drives every mage so idle NPCs stay inexpensive.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local TweenService = game:GetService("TweenService")

local MageData = require(script.Parent:WaitForChild("MageData"))
-- updateMage reads this per-archetype value; inherit the common default so
-- idle mages never compare their home distance against nil.
for _, config in pairs(MageData.Types) do
	config.WanderRadius = config.WanderRadius or MageData.Common.WanderRadius
end
local MapLayout = require(script.Parent:WaitForChild("MapLayout"))
local WorldBuilder = require(script.Parent:WaitForChild("WorldBuilder"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local GiveStaff = script.Parent:WaitForChild("GiveStaff") :: BindableFunction
local FXEvent = ShieldService.FXEvent

local RNG = Random.new()
local states = {}
local aliveByType = {}
local respawnPending = {}
local totalAlive = 0
local spawnMage
local thinkAccum = 0
local billboardAccum = 0
local replenishAccum = 0
local CLOSE_AGGRO_RANGE = 24
local COLOSSUS_KEEP_OUT = 350
local EARTH_MAGE_KEEP_OUT = 550
local colossusHome: Vector3? = nil
local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true
groundParams.IgnoreWater = true

local ANIMS = {
	Idle = "rbxassetid://507766388",
	Walk = "rbxassetid://913402848",
	Run = "rbxassetid://913376220",
}

local function loadAnimations(humanoid: Humanoid): RBXScriptConnection
	local animator = humanoid:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = humanoid
	local tracks = {}
	for name, asset in pairs(ANIMS) do
		local animation = Instance.new("Animation")
		animation.AnimationId = asset
		local ok, track = pcall(function()
			return animator:LoadAnimation(animation)
		end)
		if ok and track then
			track.Looped = true
			track.Priority = Enum.AnimationPriority.Core
			tracks[name] = track
		end
	end
	local current = "Idle"
	if tracks.Idle then tracks.Idle:Play(0.2) end
	return humanoid.Running:Connect(function(speed)
		local wanted = speed > 12 and "Run" or (speed > 0.5 and "Walk" or "Idle")
		if wanted == current then return end
		if tracks[current] then tracks[current]:Stop(0.2) end
		current = wanted
		if tracks[current] then tracks[current]:Play(0.2) end
	end)
end

local function rootOf(model: Instance?): BasePart?
	local root = model and model:FindFirstChild("HumanoidRootPart")
	return root and root:IsA("BasePart") and root or nil
end

local function groundAt(x: number, z: number, y: number): Vector3?
	local ignore = {}
	local magicFX = workspace:FindFirstChild("MagicFX")
	local localFX = workspace:FindFirstChild("LocalMagicFX")
	if magicFX then table.insert(ignore, magicFX) end
	if localFX then table.insert(ignore, localFX) end
	if ShieldService.Folder then table.insert(ignore, ShieldService.Folder) end
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then table.insert(ignore, player.Character) end
	end
	for _, model in ipairs(CollectionService:GetTagged("StaffCaster")) do
		if model:IsA("Model") then table.insert(ignore, model) end
	end
	groundParams.FilterDescendantsInstances = ignore
	local top = y + 350
	for _ = 1, 8 do
		local hit = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -900, 0), groundParams)
		if not hit then return nil end
		local name = hit.Instance.Name:lower()
		local water = hit.Material == Enum.Material.Water or name:find("water") or name:find("river") or name:find("foam")
		if not water then return hit.Position end
		-- Water is excluded by IgnoreWater; name-based water parts are skipped by
		-- nudging the ray's origin search on the next attempt.
		x += RNG:NextNumber(-14, 14)
		z += RNG:NextNumber(-14, 14)
	end
	return nil
end

local function rayIgnore(mage: Model): { Instance }
	local list = { mage }
	for _, name in ipairs({ "MagicFX", "LocalMagicFX" }) do
		local folder = workspace:FindFirstChild(name)
		if folder then table.insert(list, folder) end
	end
	if ShieldService.Folder then table.insert(list, ShieldService.Folder) end
	-- Another roaming mage standing between this mage and a player must not
	-- make that player appear invisible.
	for _, otherMage in ipairs(CollectionService:GetTagged("ElementalMage")) do
		if otherMage ~= mage and otherMage:IsA("Model") then
			table.insert(list, otherMage)
		end
	end
	return list
end

local function visible(mage: Model, target: Model, origin: Vector3, targetPos: Vector3): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = rayIgnore(mage)
	-- The forest has non-collidable, queryable grass and foliage. Those should
	-- not make every player appear hidden from a mage.
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local samples = { targetPos }
	for _, partName in ipairs({ "UpperTorso", "Torso", "Head", "HumanoidRootPart" }) do
		local part = target:FindFirstChild(partName)
		if part and part:IsA("BasePart") then
			local sample = part.Position
			if partName == "Head" then sample += Vector3.new(0, 0.35, 0) end
			table.insert(samples, sample)
		end
	end
	for _, sample in ipairs(samples) do
		local delta = sample - origin
		if delta.Magnitude > 0.05 then
			local hit = workspace:Raycast(origin, delta, params)
			if not hit or hit.Instance:IsDescendantOf(target) then
				return true
			end
		end
	end
	return false
end

local function groundSpawn(home: Vector3, config): Vector3?
	local spawnRadius = MageData.SpawnRadius
	local keepOut = config.Element == "Earth" and EARTH_MAGE_KEEP_OUT or COLOSSUS_KEEP_OUT
	for _ = 1, 30 do
		local angle = RNG:NextNumber(0, math.pi * 2)
		local radius = RNG:NextNumber(spawnRadius.Min, spawnRadius.Max)
		local position = groundAt(home.X + math.cos(angle) * radius, home.Z + math.sin(angle) * radius, home.Y)
		if position and (not colossusHome or (position - colossusHome).Magnitude >= keepOut) then
			return position
		end
	end
	local spawn = MapLayout.SpawnSpot() or home
	local fallback = MageData.FallbackRadius
	for _ = 1, 60 do
		local angle = RNG:NextNumber(0, math.pi * 2)
		local radius = RNG:NextNumber(fallback.Min, fallback.Max)
		local position = groundAt(spawn.X + math.cos(angle) * radius, spawn.Z + math.sin(angle) * radius, spawn.Y)
		if position and (not colossusHome or (position - colossusHome).Magnitude >= keepOut) then
			return position
		end
	end
	local homePosition = groundAt(home.X, home.Z, home.Y)
	if homePosition and (not colossusHome or (homePosition - colossusHome).Magnitude >= keepOut) then
		return homePosition
	end
	return nil
end

local function makeBillboard(model: Model, config, humanoid: Humanoid)
	local head = model:FindFirstChild("Head") or model:FindFirstChild("UpperTorso")
	if not head or not head:IsA("BasePart") then return nil end
	local gui = Instance.new("BillboardGui")
	gui.Name = "MageHealthBillboard"
	gui.Adornee = head
	gui.Size = UDim2.fromOffset(170, 34)
	gui.StudsOffset = Vector3.new(0, 2.6, 0)
	gui.MaxDistance = MageData.BillboardDistance
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.Parent = model
	local name = Instance.new("TextLabel")
	name.Name = "Name"
	name.BackgroundTransparency = 1
	name.Size = UDim2.new(1, 0, 0, 22)
	name.Font = Enum.Font.GothamBold
	name.Text = config.Name
	name.TextColor3 = Color3.new(1, 1, 1)
	name.TextStrokeTransparency = 0.45
	name.TextScaled = true
	name.Parent = gui
	local back = Instance.new("Frame")
	back.Name = "HealthBack"
	back.Position = UDim2.new(0.08, 0, 0, 25)
	back.Size = UDim2.new(0.84, 0, 0, 7)
	back.BackgroundColor3 = Color3.fromRGB(30, 25, 35)
	back.BorderSizePixel = 0
	back.Parent = gui
	local fill = Instance.new("Frame")
	fill.Name = "HealthFill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = config.Color
	fill.BorderSizePixel = 0
	fill.Parent = back
	return gui, fill
end

local function tintDescription(description: HumanoidDescription, color: Color3)
	local robe = color:Lerp(Color3.fromRGB(30, 29, 38), 0.5)
	local trim = color:Lerp(Color3.new(1, 1, 1), 0.18)
	description.HeadColor = Color3.fromRGB(201, 174, 145)
	description.TorsoColor = robe
	description.LeftArmColor = trim
	description.RightArmColor = trim
	description.LeftLegColor = robe:Lerp(Color3.new(0, 0, 0), 0.12)
	description.RightLegColor = robe:Lerp(Color3.new(0, 0, 0), 0.12)
end

local function aliveTarget(entry): boolean
	return entry ~= nil and entry.Player.Parent == Players and entry.Model.Parent ~= nil and entry.Humanoid.Health > 0 and entry.Root.Parent ~= nil
end

local function aimPoint(entry): Vector3
	return entry.Root.Position + entry.Root.AssemblyLinearVelocity * 0.12 + Vector3.new(0, 1.2, 0)
end

local function telegraph(mage, targetEntry, style: string?, duration: number?): (number?, number?)
	if not aliveTarget(targetEntry) then return nil, nil end
	local aim = aimPoint(targetEntry)
	StaffAnim.SetAim(mage.Model, aim)
	local moveToken = StaffAnim.Play(mage.Model, StaffAnim.CastMove(mage.Model, "Channel"), aim)
	local circleToken = StaffAnim.SetCircle(mage.Model, style or "Beam", 4, mage.Config.Element)
	SpellFX.StaffGlow(mage.Model, 4, duration or MageData.Common.AttackWindup)
	FXEvent:FireAllClients("Circle", CFrame.lookAt(Staff.GetCastPosition(mage.Model), aim), mage.Config.Color, 3.4,
		duration or MageData.Common.AttackWindup, style or "Beam", 0.5, true)
	return moveToken, circleToken
end

local function finishTelegraph(mage, moveToken, circleToken)
	StaffAnim.ClearCircle(mage.Model, circleToken, 0.15)
	StaffAnim.Stop(mage.Model, moveToken)
end

local function castRawBolt(mage, targetEntry, damage: number, scale: number, kind: string, manaCost: number, direction: Vector3?)
	if not aliveTarget(targetEntry) or not Combat.SpendMana(mage.Caster, manaCost, false) then return end
	local origin = Staff.GetCastPosition(mage.Model)
	local aim = aimPoint(targetEntry)
	local dir = direction or (aim - origin)
	if dir.Magnitude < 0.05 then return end
	local ignore = CollectionService:GetTagged("StaffCaster")
	SpellRegistry.Cast("RawBolt", mage.Caster, origin, dir.Unit, mage.Config.Color, {
		Scale = scale,
		Damage = damage,
		Burn = kind == "Fire",
		Kind = kind,
		Target = targetEntry.Model,
		TurnRate = 2.6,
		IgnoreExtra = ignore,
	})
end

local function startCast(mage, targetEntry, cooldownKey: string, cooldown: number, fn)
	if mage.Busy or not aliveTarget(targetEntry) then return end
	mage.Busy = true
	mage.Cooldowns[cooldownKey] = os.clock() + cooldown
	task.spawn(function()
		local ok, err = pcall(fn)
		if not ok then warn("[ElementalMages]", mage.Config.Name, err) end
		mage.Busy = false
	end)
end

local function attack(mage, targetEntry, dist: number)
	local config = mage.Config
	local now = os.clock()
	if config.Element == "Fire" then
		if dist <= config.BarrageRange and now >= (mage.Cooldowns.Barrage or 0) then
			startCast(mage, targetEntry, "Barrage", config.BarrageCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Fire", 0.5)
				task.wait(0.5)
				for _ = 1, config.BarrageCount do
					if not mage.Active or not aliveTarget(targetEntry) then break end
					castRawBolt(mage, targetEntry, config.BarrageDamage, 0.62, "Fire", config.BarrageMana)
					task.wait(0.18)
				end
				finishTelegraph(mage, move, circle)
			end)
		elseif now >= (mage.Cooldowns.Bolt or 0) then
			startCast(mage, targetEntry, "Bolt", config.AttackCooldown, function()
				local move, circle = telegraph(mage, targetEntry)
				task.wait(MageData.Common.AttackWindup)
				castRawBolt(mage, targetEntry, config.Damage, config.BoltScale, "Fire", config.ManaCost)
				finishTelegraph(mage, move, circle)
			end)
		end
	elseif config.Element == "Water" then
		if dist < 55 and now >= (mage.Cooldowns.Spirits or 0) then
			startCast(mage, targetEntry, "Spirits", config.SpiritCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Spirit")
				task.wait(MageData.Common.AttackWindup)
				if aliveTarget(targetEntry) then SpellRegistry.Cast("Spirits", mage.Caster, aimPoint(targetEntry)) end
				finishTelegraph(mage, move, circle)
			end)
		elseif now >= (mage.Cooldowns.WaterBolt or 0) then
			startCast(mage, targetEntry, "WaterBolt", config.AttackCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Spirit")
				task.wait(MageData.Common.AttackWindup)
				castRawBolt(mage, targetEntry, config.Damage, config.BoltScale, "Water", config.ManaCost)
				finishTelegraph(mage, move, circle)
			end)
		end
	elseif config.Element == "Lightning" then
		local stormReady = now >= (mage.Cooldowns.Storm or 0)
		local zoltraakReady = now >= (mage.Cooldowns.Zoltraak or 0)
		if stormReady then
			startCast(mage, targetEntry, "Storm", config.StormCooldown, function()
				-- Cast the existing Storm registration; its normal 2.4s channel,
				-- damage, cooldown and range remain authoritative.
				if aliveTarget(targetEntry) then SpellRegistry.Cast("Storm", mage.Caster, aimPoint(targetEntry)) end
				task.wait(2.5)
			end)
		elseif zoltraakReady then
			startCast(mage, targetEntry, "Zoltraak", config.ZoltraakCooldown, function()
				local move, circle = telegraph(mage, targetEntry)
				task.wait(MageData.Common.AttackWindup)
				if aliveTarget(targetEntry) then SpellRegistry.Cast("Beam", mage.Caster, "Zoltraak", aimPoint(targetEntry)) end
				finishTelegraph(mage, move, circle)
			end)
		end
	elseif config.Element == "Earth" then
		if dist <= config.SlamRange and now >= (mage.Cooldowns.Slam or 0) then
			startCast(mage, targetEntry, "Slam", config.SlamCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Beam", 0.72)
				local spot = Vector3.new(targetEntry.Root.Position.X, targetEntry.Root.Position.Y - 2.8, targetEntry.Root.Position.Z)
				FXEvent:FireAllClients("Circle", CFrame.lookAt(spot, spot + Vector3.yAxis), config.Color, config.SlamRadius * 2, 0.72, "Beam", 0.8, true)
				task.wait(0.72)
				if mage.Active then
					SpellFX.Ring(CFrame.new(spot), config.Color, config.SlamRadius * 2, 0.45)
					SpellFX.Burst(spot, config.Color, 28, 14, 0.5)
					for _, player in ipairs(Players:GetPlayers()) do
						local character = player.Character
						local root = rootOf(character)
						if character and root and (root.Position - spot).Magnitude <= config.SlamRadius then
							Combat.Damage(character, config.SlamDamage, mage.Caster, { Kind = "Earth" })
						end
					end
				end
				finishTelegraph(mage, move, circle)
			end)
		elseif dist > 35 and now >= (mage.Cooldowns.Telekinesis or 0) then
			startCast(mage, targetEntry, "Telekinesis", config.TelekinesisCooldown, function()
				local move, circle = telegraph(mage, targetEntry)
				if aliveTarget(targetEntry) then
					SpellRegistry.Cast("Telekinesis", mage.Caster, "Start", aimPoint(targetEntry))
					task.wait(0.65)
					if aliveTarget(targetEntry) then
						SpellRegistry.Cast("Telekinesis", mage.Caster, "Aim", aimPoint(targetEntry))
						task.wait(0.25)
						SpellRegistry.Cast("Telekinesis", mage.Caster, "Release", aimPoint(targetEntry))
					end
				end
				finishTelegraph(mage, move, circle)
			end)
		elseif now >= (mage.Cooldowns.Golem or 0) and RNG:NextNumber() < 0.18 then
			startCast(mage, targetEntry, "Golem", config.GolemCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Beam", 0.6)
				task.wait(0.6)
				if mage.Active then SpellRegistry.Cast("Golem", mage.Caster) end
				finishTelegraph(mage, move, circle)
			end)
		elseif now >= (mage.Cooldowns.EarthBolt or 0) then
			startCast(mage, targetEntry, "EarthBolt", config.AttackCooldown, function()
				local move, circle = telegraph(mage, targetEntry)
				task.wait(MageData.Common.AttackWindup)
				castRawBolt(mage, targetEntry, config.Damage, config.BoltScale, "Earth", config.ManaCost)
				finishTelegraph(mage, move, circle)
			end)
		end
	elseif config.Element == "Ice" then
		if now >= (mage.Cooldowns.Spear or 0) then
			startCast(mage, targetEntry, "Spear", config.AttackCooldown, function()
				local move, circle = telegraph(mage, targetEntry, "Spirit")
				task.wait(MageData.Common.AttackWindup)
				castRawBolt(mage, targetEntry, config.Damage, config.BoltScale, "Ice", config.ManaCost)
				finishTelegraph(mage, move, circle)
			end)
		end
	elseif config.Element == "Wind" then
		if now >= (mage.Cooldowns.Slash or 0) then
			startCast(mage, targetEntry, "Slash", config.AttackCooldown, function()
				local move, circle = telegraph(mage, targetEntry)
				task.wait(MageData.Common.AttackWindup)
				local base = aimPoint(targetEntry) - Staff.GetCastPosition(mage.Model)
				for _, angle in ipairs({ -0.13, 0, 0.13 }) do
					if aliveTarget(targetEntry) and Combat.SpendMana(mage.Caster, config.ManaCost, false) then
						local direction = CFrame.fromAxisAngle(Vector3.yAxis, angle):VectorToWorldSpace(base.Unit)
						castRawBolt(mage, targetEntry, config.Damage, config.BoltScale, "Wind", 0, direction)
					end
				end
				finishTelegraph(mage, move, circle)
			end)
		end
	end
end

local function stopMage(mage, killed: boolean)
	if not mage.Active then return end
	mage.Active = false
	mage.Caster.Parent = nil
	for _, connection in ipairs(mage.Connections) do connection:Disconnect() end
	states[mage] = nil
	aliveByType[mage.Type] = math.max(0, (aliveByType[mage.Type] or 1) - 1)
	totalAlive = math.max(0, totalAlive - 1)
	if killed and mage.Model.Parent then
		local position = mage.Root.Position
		SpellFX.Flash(position, mage.Config.Color, 10, 0.45)
		SpellFX.Burst(position, mage.Config.Color, 45, 18, 0.6)
		SpellFX.Ring(CFrame.new(position), mage.Config.Color, 12, 0.5)
		for _, player in ipairs(Players:GetPlayers()) do
			local root = rootOf(player.Character)
			if root and (root.Position - position).Magnitude <= 110 then
				Combat.GiveMana(player, MageData.Common.DeathManaReward)
			end
		end
	end
	if mage.Model.Parent then
		for _, item in ipairs(mage.Model:GetDescendants()) do
			if item:IsA("BasePart") then
				TweenService:Create(item, TweenInfo.new(0.65), { Transparency = 1 }):Play()
			elseif item:IsA("ParticleEmitter") then
				item.Enabled = false
			end
		end
		task.delay(0.75, function() mage.Model:Destroy() end)
	end
	if killed then
		respawnPending[mage.Type] = (respawnPending[mage.Type] or 0) + 1
		task.delay(RNG:NextNumber(MageData.RespawnMin, MageData.RespawnMax), function()
			respawnPending[mage.Type] = math.max(0, (respawnPending[mage.Type] or 1) - 1)
			if totalAlive < MageData.MaxTotal then spawnMage(mage.Type, mage.Home) end
		end)
	end
end

spawnMage = function(mageType: string, home: Vector3)
	local config = MageData.Types[mageType]
	if not config or totalAlive >= MageData.MaxTotal or (aliveByType[mageType] or 0) >= MageData.MaxPerType then return end
	local position = groundSpawn(home, config)
	if not position then
		warn("[ElementalMages] No ground point found for", config.Name)
		return
	end
	local description = Instance.new("HumanoidDescription")
	tintDescription(description, config.Color)
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(description, Enum.HumanoidRigType.R15)
	end)
	if not ok or not model then
		warn("[ElementalMages] Avatar creation failed for", config.Name, model)
		return
	end
	model.Name = config.Name
	local humanoid = model:FindFirstChildOfClass("Humanoid") :: Humanoid?
	local root = rootOf(model)
	if not humanoid or not root then model:Destroy(); return end
	local animate = model:FindFirstChild("Animate")
	if animate then animate:Destroy() end
	humanoid.DisplayName = config.Name
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.MaxHealth = config.Health
	humanoid.Health = config.Health
	humanoid.WalkSpeed = config.WalkSpeed
	humanoid.AutoRotate = false
	humanoid.BreakJointsOnDeath = false
	model:SetAttribute("IsElementalMage", true)
	model:SetAttribute("Element", config.Element)
	model:SetAttribute("MagicColor", config.Color)
	model:SetAttribute("ColorPass", true)
	model:SetAttribute("UseCustomColor", true)
	model:SetAttribute("MaxMana", MageData.Common.MaxMana)
	model:SetAttribute("Mana", MageData.Common.MaxMana)
	model:SetAttribute("DamageMult", 1)
	model:SetAttribute("IceSlowDuration", config.SlowDuration)
	model:SetAttribute("IceSlowMultiplier", config.SlowMultiplier)
	model:SetAttribute("MageState", "Idle")
	local aura = Instance.new("Highlight")
	aura.Name = "MageAura"
	aura.Adornee = model
	aura.FillColor = config.Color
	aura.FillTransparency = 0.88
	aura.OutlineColor = config.Color
	aura.OutlineTransparency = 0.3
	aura.DepthMode = Enum.HighlightDepthMode.Occluded
	aura.Parent = model
	local at = CFrame.lookAt(position + Vector3.new(0, 3, 0), home + Vector3.new(0, 3, 0))
	model:PivotTo(at)
	CollectionService:AddTag(model, "StaffCaster")
	CollectionService:AddTag(model, "ElementalMage")
	model.Parent = workspace
	local staffOk, staff = pcall(function() return GiveStaff:Invoke(model, config.Color, "Wood") end)
	if not staffOk or not staff then
		warn("[ElementalMages] Staff creation failed for", config.Name, staff)
		model:Destroy()
		return
	end
	pcall(function() root:SetNetworkOwner(nil) end)

	local attachment = Instance.new("Attachment")
	attachment.Parent = root
	local align = Instance.new("AlignOrientation")
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.Responsiveness = 15
	align.MaxTorque = 1e6
	align.CFrame = root.CFrame.Rotation
	align.Parent = root
	local billboard, healthFill = makeBillboard(model, config, humanoid)
	local caster = SpellRegistry.NewCaster(model, config.Name)
	local mage = {
		Type = mageType, Config = config, Model = model, Root = root, Humanoid = humanoid,
		Caster = caster, Home = home, Active = true, State = "Idle", Target = nil,
		AlertUntil = 0, Busy = false, Cooldowns = {}, LastMoveAt = 0, MoveGoal = nil,
		NextWander = 0, Connections = {}, Align = align, Billboard = billboard,
		HealthFill = healthFill, CoreColor = config.Color,
	}
	table.insert(mage.Connections, loadAnimations(humanoid))
	table.insert(mage.Connections, humanoid.Died:Connect(function() stopMage(mage, true) end))
	states[mage] = true
	aliveByType[mageType] = (aliveByType[mageType] or 0) + 1
	totalAlive += 1
	SpellFX.Flash(position, config.Color, 7, 0.35)
	SpellFX.Ring(CFrame.new(position), config.Color, 9, 0.45)
	return mage
end

local function playerEntries(): { any }
	local entries = {}
	for _, player in ipairs(Players:GetPlayers()) do
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = rootOf(character)
		if character and humanoid and humanoid.Health > 0 and root then
			table.insert(entries, { Player = player, Model = character, Humanoid = humanoid, Root = root })
		end
	end
	return entries
end

local function nearestVisibleTarget(mage, entries)
	local candidates = {}
	for _, entry in ipairs(entries) do
		local distance = (entry.Root.Position - mage.Root.Position).Magnitude
		if distance <= math.min(mage.Config.AggroRange, MageData.SimulationRadius) then
			table.insert(candidates, { Entry = entry, Distance = distance })
		end
	end
	table.sort(candidates, function(a, b) return a.Distance < b.Distance end)
	for _, item in ipairs(candidates) do
		-- At close range, proximity itself should reliably start combat; a
		-- single prop, another character, or an awkward ray endpoint must not
		-- leave a mage idle beside the player.
		if item.Distance <= CLOSE_AGGRO_RANGE then
			return item.Entry, item.Distance
		end
		local chest = mage.Root.Position + Vector3.new(0, 1.5, 0)
		local targetPos = item.Entry.Root.Position + Vector3.new(0, 1.5, 0)
		if visible(mage.Model, item.Entry.Model, chest, targetPos) then
			return item.Entry, item.Distance
		end
	end
	return nil, math.huge
end

local function move(mage, destination: Vector3, now: number)
	if now - mage.LastMoveAt > 0.55 or not mage.MoveGoal or (destination - mage.MoveGoal).Magnitude > 4 then
		mage.LastMoveAt = now
		mage.MoveGoal = destination
		mage.Humanoid:MoveTo(destination)
	end
end

local function updateMage(mage, dt: number, now: number, entries)
	if not mage.Active or not mage.Model.Parent or mage.Humanoid.Health <= 0 then
		stopMage(mage, false)
		return
	end
	local mana = mage.Model:GetAttribute("Mana") or 0
	mage.Model:SetAttribute("Mana", math.min(MageData.Common.MaxMana, mana + MageData.Common.ManaRegen * dt))
	if mage.Config.Element == "Earth" and colossusHome then
		local fromBoss = Vector3.new(mage.Root.Position.X - colossusHome.X, 0, mage.Root.Position.Z - colossusHome.Z)
		if fromBoss.Magnitude < EARTH_MAGE_KEEP_OUT then
			mage.Target = nil
			mage.State = "Return"
			mage.Model:SetAttribute("MageState", "Return")
			move(mage, mage.Home, now)
			return
		end
	end
	local homeDist = (Vector3.new(mage.Root.Position.X - mage.Home.X, 0, mage.Root.Position.Z - mage.Home.Z)).Magnitude
	local nearby = false
	for _, entry in ipairs(entries) do
		if (entry.Root.Position - mage.Root.Position).Magnitude <= MageData.SimulationRadius then nearby = true; break end
	end
	local targetEntry
	if nearby then targetEntry = nearestVisibleTarget(mage, entries) end
	if targetEntry and homeDist <= mage.Config.Leash then
		-- Derive distance locally from the live roots. Never rely on a second
		-- return value from target selection for range comparisons.
		local dist = (targetEntry.Root.Position - mage.Root.Position).Magnitude
		if mage.Target ~= targetEntry.Model then
			mage.Target = targetEntry.Model
			mage.AlertUntil = now + MageData.Common.AlertTime
			mage.State = "Alert"
		end
		if mage.State == "Alert" and now >= mage.AlertUntil then mage.State = "Combat" end
		mage.Model:SetAttribute("MageState", mage.State)
		local flat = Vector3.new(targetEntry.Root.Position.X - mage.Root.Position.X, 0, targetEntry.Root.Position.Z - mage.Root.Position.Z)
		if flat.Magnitude > 0.5 then
			mage.Align.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
			if mage.State == "Combat" then
				local dir = flat.Unit
				local side = dir:Cross(Vector3.yAxis)
				local preferredRange = mage.Config.PreferredRange or 48
				-- Hold a ranged standoff point behind the target relative to the
				-- mage. The old close-range offset pointed through the target,
				-- making mages charge directly at the player.
				local strafe = side * math.sin(now * 1.35 + mage.Root.Position.X) * 5
				local standoff = targetEntry.Root.Position - dir * preferredRange + strafe
				move(mage, standoff, now)
			end
		end
		if mage.State == "Combat" and not mage.Busy then
			local config = mage.Config
			if config.Element == "Wind" and dist < 17 and now >= (mage.Cooldowns.Dodge or 0)
				and RNG:NextNumber() < config.DodgeChance then
				mage.Cooldowns.Dodge = now + config.DodgeCooldown
				Combat.SetIFrames(mage.Model, config.DodgeIFrames)
				local away = -flat.Unit
				mage.Root.AssemblyLinearVelocity = away * config.DodgePower + Vector3.new(0, 9, 0)
				SpellFX.Flash(mage.Root.Position, config.Color, 4, 0.2)
			elseif config.Element == "Earth" and dist < 32 and now >= (mage.Cooldowns.Shield or 0)
				and RNG:NextNumber() < 0.12 then
				mage.Cooldowns.Shield = now + config.ShieldCooldown
				SpellRegistry.Cast("Shield", mage.Caster, "Raise", aimPoint(targetEntry))
				task.delay(config.ShieldDuration, function()
					if mage.Active then SpellRegistry.Cast("Shield", mage.Caster, "Lower") end
				end)
			else
				attack(mage, targetEntry, dist)
			end
		end
	else
		mage.Target = nil
		if homeDist > (mage.Config.WanderRadius or MageData.Common.WanderRadius) then
			mage.State = "Return"
			mage.Model:SetAttribute("MageState", "Return")
			move(mage, mage.Home, now)
			mage.Humanoid.Health = math.min(mage.Humanoid.MaxHealth, mage.Humanoid.Health + mage.Humanoid.MaxHealth * 0.08 * dt)
		else
			mage.State = "Idle"
			mage.Model:SetAttribute("MageState", "Idle")
			if now >= mage.NextWander or not mage.MoveGoal or (mage.Root.Position - mage.MoveGoal).Magnitude < 5 then
				local angle = RNG:NextNumber(0, math.pi * 2)
				local radius = RNG:NextNumber(4, MageData.Common.WanderRadius)
				local point = groundAt(mage.Home.X + math.cos(angle) * radius, mage.Home.Z + math.sin(angle) * radius, mage.Home.Y)
				if point then move(mage, point + Vector3.new(0, 2, 0), now) end
				mage.NextWander = now + RNG:NextNumber(3, 6)
			end
		end
	end
end

local function mageHomes(world, forestBounds)
	local spawn = MapLayout.SpawnSpot() or Vector3.zero
	local center = Vector3.new((forestBounds.MinX + forestBounds.MaxX) * 0.5, forestBounds.GroundY, (forestBounds.MinZ + forestBounds.MaxZ) * 0.5)
	local boss = world.BossHome
	local function awayFromBoss(minDistance: number, ...): Vector3?
		for index = 1, select("#", ...) do
			local candidate = select(index, ...)
			if candidate and (not boss or (candidate - boss).Magnitude >= minDistance) then
				return candidate
			end
		end
		return nil
	end
	return {
		FireHome = awayFromBoss(COLOSSUS_KEEP_OUT + 40, world.Ruins, world.Lair, center, spawn),
		WaterHome = awayFromBoss(COLOSSUS_KEEP_OUT + 40, world.Ruins, center, spawn),
		LightningHome = awayFromBoss(COLOSSUS_KEEP_OUT + 40, world.Lair, world.CaveEntrance, center, spawn),
		EarthHome = awayFromBoss(EARTH_MAGE_KEEP_OUT + MageData.SpawnRadius.Max + 40, center, world.Ruins, world.Lair, spawn),
		IceHome = awayFromBoss(COLOSSUS_KEEP_OUT + 40, world.CaveEntrance, world.Lair, center, spawn),
		WindHome = awayFromBoss(COLOSSUS_KEEP_OUT + 40, center, world.Ruins, world.Lair, spawn),
	}
end

local function boot()
	while workspace:GetAttribute("MapReady") ~= true do task.wait(0.5) end
	local world = WorldBuilder.Build() or {}
	colossusHome = world.BossHome
	local bounds = MapLayout.ForestBounds()
	if not bounds then
		warn("[ElementalMages] Map bounds unavailable; using the world origin as fallback.")
		bounds = { MinX = -100, MaxX = 100, MinZ = -100, MaxZ = 100, GroundY = 0 }
	end
	local homes = mageHomes(world, bounds)
	local fallback: Vector3? = MapLayout.SpawnSpot() or Vector3.zero
	if colossusHome and (fallback - colossusHome).Magnitude < EARTH_MAGE_KEEP_OUT + MageData.SpawnRadius.Max + 40 then
		fallback = nil
	end
	for mageType, config in pairs(MageData.Types) do
		local home = homes[config.Home] or fallback
		if home then
			local grounded = groundAt(home.X, home.Z, home.Y) or home
			for _ = 1, MageData.MaxPerType do
				spawnMage(mageType, grounded)
				task.wait(0.12)
			end
		end
	end

	RunService.Heartbeat:Connect(function(dt)
		thinkAccum += dt
		billboardAccum += dt
		replenishAccum += dt
		if thinkAccum < MageData.ThinkInterval then return end
		local step = thinkAccum
		thinkAccum = 0
		local now = os.clock()
		local entries = playerEntries()
		for mage in pairs(states) do
			updateMage(mage, step, now, entries)
			if billboardAccum >= 0.2 and mage.Active and mage.HealthFill then
				mage.HealthFill.Size = UDim2.fromScale(math.clamp(mage.Humanoid.Health / math.max(1, mage.Humanoid.MaxHealth), 0, 1), 1)
			end
		end
		if replenishAccum >= 8 then
			replenishAccum = 0
			for mageType, config in pairs(MageData.Types) do
				if (aliveByType[mageType] or 0) < MageData.MaxPerType and (respawnPending[mageType] or 0) == 0
					and totalAlive < MageData.MaxTotal then
					local home = homes[config.Home] or fallback
					if home then spawnMage(mageType, home) end
				end
			end
		end
		if billboardAccum >= 0.2 then billboardAccum = 0 end
	end)
end

task.spawn(boot)

game:BindToClose(function()
	for mage in pairs(states) do stopMage(mage, false) end
end)
