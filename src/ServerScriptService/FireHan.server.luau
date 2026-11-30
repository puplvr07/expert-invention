-- Magic bolt (E): charge in a rune circle at the staff tip, then fire.
-- Holding E afterwards starts a barrage from circles around the caster.
--
-- Bolts are pure math on the server (position + direction + spherecasts, no
-- parts), and every client draws them locally from the "Bolt" FX event. That
-- keeps them smooth and cheap no matter how many are in the air.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local VFXColorizer = require(ReplicatedStorage:WaitForChild("VFXColorizer"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Loadout = require(game:GetService("ReplicatedStorage"):WaitForChild("Loadout"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))

local SPEED = 120
local DAMAGE = 30
local LIFETIME = 3
local MANA_COST = 15
local CHARGE_TIME = 0.8 -- matches the client's CHARGE_DURATION and the Fireball animation
local MAX_CHARGE_TIME = 2.5 -- charge is cancelled if Launch never arrives
local HIT_RADIUS = 0.9
local COOLDOWN = 1.2
-- Homing
local HOMING_TURN_RATE = 3.2 -- radians per second a bolt can curve
local BARRAGE_TURN_RATE = 2.6
local HOMING_RANGE = 220
local HOMING_PICK_ANGLE = 18 -- degrees off the aim line to auto-pick a target
local BURN_TICKS = 4
local BURN_DAMAGE = 4
-- Lock-on trade-off: locked bolts are reliable but weaker; free-aimed bolts
-- only curve a little but hit harder.
local LOCKED_TURN_SCALE = 0.7
local LOCKED_DAMAGE = 0.75
local FREE_TURN_RATE = 0.8
local FREE_AIM_BONUS = 1.25
-- Perfect release: let go of E inside this window (seconds into the charge)
local MIN_CHARGE = 0.45
local PERFECT_START = 0.66
local PERFECT_END = 0.94
local AUTO_RELEASE = 1.4 -- still holding by now: fires and starts a barrage
local PERFECT_DAMAGE = 1.5
local PERFECT_SPEED = 1.4
local PERFECT_SCALE = 1.3

local objectFireTemplate = ReplicatedStorage:WaitForChild("ObjectFire")
local fireballEvent = ReplicatedStorage:WaitForChild("FireEv")
local fxEvent = ShieldService.FXEvent

local fxFolder = SpellFX.GetFolder()

local activeCharges = {}
local lastCast = {}

local function scaleEmitters(container, scaleFactor)
	for _, emitter in ipairs(container:GetDescendants()) do
		if emitter:IsA("ParticleEmitter") then
			local keypoints = emitter.Size.Keypoints
			local newKeypoints = {}

			for _, kp in ipairs(keypoints) do
				table.insert(newKeypoints, NumberSequenceKeypoint.new(
					kp.Time,
					math.clamp(kp.Value * scaleFactor, 0.5, 40),
					math.clamp(kp.Envelope * scaleFactor, 0, 10)
					))
			end

			emitter.Size = NumberSequence.new(newKeypoints)
		end
	end
end

local function igniteObject(target, playerColor)
	local targetModel = target:FindFirstAncestorOfClass("Model")
	local rootTarget = (targetModel and targetModel:GetAttribute("Flammable") and targetModel) or target

	if rootTarget:GetAttribute("Burning") then return end
	rootTarget:SetAttribute("Burning", true)

	local burnDuration = 6
	local spreadInterval = 1
	local spreadRadius = 2

	local targetBoundsSize = rootTarget:IsA("Model") and rootTarget:GetExtentsSize() or rootTarget.Size
	local averageDimension = (targetBoundsSize.X + targetBoundsSize.Y + targetBoundsSize.Z) / 3
	local BASELINE_SIZE = 4
	local scaleMultiplier = math.clamp(averageDimension / BASELINE_SIZE, 0.4, 4.0)

	local burnParts = {}
	if rootTarget:IsA("BasePart") then
		table.insert(burnParts, rootTarget)
	elseif rootTarget:IsA("Model") then
		for _, desc in ipairs(rootTarget:GetDescendants()) do
			if desc:IsA("BasePart") then
				table.insert(burnParts, desc)
			end
		end
	end

	if #burnParts == 0 then return end

	local mainPart = (rootTarget:IsA("Model") and (rootTarget.PrimaryPart or burnParts[1])) or rootTarget
	local fireVFX = objectFireTemplate:Clone()

	if playerColor then
		VFXColorizer.Apply(fireVFX, playerColor)
	end
	scaleEmitters(fireVFX, scaleMultiplier)

	local fireBase = fireVFX:IsA("BasePart") and fireVFX or fireVFX:FindFirstChildWhichIsA("BasePart", true)

	if fireBase then
		fireBase.Anchored = false
		fireBase.CanCollide = false
		fireBase.Massless = true
		fireBase.CFrame = mainPart.CFrame

		local weld = Instance.new("WeldConstraint")
		weld.Part0 = mainPart
		weld.Part1 = fireBase
		weld.Parent = fireBase
		fireVFX.Parent = mainPart
	else
		for _, child in ipairs(fireVFX:GetChildren()) do
			child.Parent = mainPart
		end
		fireVFX:Destroy()
		fireVFX = mainPart
	end

	for _, part in ipairs(burnParts) do
		part.Material = Enum.Material.CorrodedMetal
		TweenService:Create(part, TweenInfo.new(burnDuration * 0.7, Enum.EasingStyle.Linear), {
			Color = Color3.fromRGB(25, 25, 25)
		}):Play()
	end

	task.spawn(function()
		local elapsed = 0

		while elapsed < burnDuration and rootTarget and rootTarget.Parent do
			task.wait(spreadInterval)
			elapsed = elapsed + spreadInterval

			local overlapParams = OverlapParams.new()
			overlapParams.FilterType = Enum.RaycastFilterType.Exclude
			overlapParams.FilterDescendantsInstances = {rootTarget}

			local centerPos = mainPart and mainPart.Position or rootTarget:GetPivot().Position
			local nearbyParts = workspace:GetPartBoundsInRadius(centerPos, spreadRadius, overlapParams)

			for _, nearby in ipairs(nearbyParts) do
				local nearbyModel = nearby:FindFirstAncestorOfClass("Model")
				local candidate = (nearbyModel and nearbyModel:GetAttribute("Flammable") and nearbyModel) or nearby

				if candidate:GetAttribute("Flammable") and not candidate:GetAttribute("Burning") then
					igniteObject(candidate, playerColor)
				end

				local model = nearby:FindFirstAncestorOfClass("Model")
				local humanoid = model and model:FindFirstChildOfClass("Humanoid")
				if humanoid and humanoid.Health > 0 and not model:GetAttribute("Burning") and not model:GetAttribute("WeakPointOnly") then
					model:SetAttribute("Burning", true)
					humanoid:TakeDamage(10)

					task.spawn(function()
						for _ = 1, 4 do
							task.wait(0.5)
							if humanoid and humanoid.Health > 0 then
								humanoid:TakeDamage(5)
							end
						end
						model:SetAttribute("Burning", nil)
					end)
				end
			end
		end

		if rootTarget and rootTarget.Parent then
			for _, emitter in ipairs(rootTarget:GetDescendants()) do
				if emitter:IsA("ParticleEmitter") then
					emitter.Enabled = false
				end
			end

			for _, part in ipairs(burnParts) do
				TweenService:Create(part, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Transparency = 1
				}):Play()
			end

			task.wait(0.5)
			rootTarget:Destroy()
		end
	end)
end



local function cancelCharge(player)
	local charge = activeCharges[player]
	if not charge then
		return
	end
	activeCharges[player] = nil
	Combat.SetCastSlow(charge.Character, "FireballCharge", false)
	StaffAnim.ClearCircle(charge.Character, charge.CircleToken)
	StaffAnim.Stop(charge.Character, charge.AnimToken)
end

game:GetService("Players").PlayerRemoving:Connect(function(player)
	cancelCharge(player)
	lastCast[player] = nil
end)

------------------------------------------------------------ bolts
type Bolt = {
	Id: number,
	Pos: Vector3,
	Dir: Vector3,
	Speed: number,
	Born: number,
	Caster: any,
	Character: Model,
	Color: Color3,
	Damage: number,
	Burn: boolean,
	Scale: number,
	Params: RaycastParams,
	Ignore: { Instance },
	OnDone: (() -> ())?,
}
local bolts: { Bolt } = {}
local nextBoltId = 0

-- Fires one bolt. opts: { Scale, Damage, Burn, SpeedScale }
local function fireBolt(caster, character: Model, origin: Vector3, direction: Vector3, color: Color3, opts: { [string]: any }?)
	opts = opts or {}
	nextBoltId += 1
	local extra = { fxFolder, workspace:FindFirstChild("LocalMagicFX") }
	for _, inst in ipairs(opts.IgnoreExtra or {}) do
		table.insert(extra, inst) -- e.g. a boss's allies, so they don't hit each other
	end
	local ignore = ShieldService.IgnoreFor(caster, character, extra)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = true
	local bolt: Bolt = {
		Id = nextBoltId,
		Pos = origin,
		Dir = direction.Unit,
		Speed = SPEED * (opts.SpeedScale or 1),
		Born = os.clock(),
		Caster = caster,
		Character = character,
		Color = color,
		Damage = opts.Damage or DAMAGE,
		Burn = opts.Burn ~= false,
		Scale = opts.Scale or 1,
		Params = params,
		Ignore = ignore,
		OnDone = opts.OnDone,
		Target = opts.Target,
		TurnRate = opts.TurnRate or HOMING_TURN_RATE,
		NextSync = 0,
		Kind = opts.Kind or (opts.Burn ~= false and "Fire" or "Arcane"),
		Life = LIFETIME * (opts.RangeScale or 1),
		FreeAim = opts.FreeAim == true,
		Reflected = opts.Reflected == true,
	}
	table.insert(bolts, bolt)
	fxEvent:FireAllClients("Bolt", bolt.Id, origin, bolt.Dir, bolt.Speed, color, bolt.Scale, workspace:GetServerTimeNow(), character, bolt.Target, bolt.TurnRate, bolt.Kind)
end

------------------------------------------------------------ homing
-- Bolts track a target: the one the caster locked/aimed at, or else the
-- enemy closest to where they aimed.
local function chestOf(model: Model): BasePart?
	local p = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	return (p and p:IsA("BasePart")) and p or nil
end

local function aliveTarget(model: Instance?): boolean
	if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
		return false
	end
	local h = model:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

-- Validates the client's suggested target, or finds one near the aim line.
local function pickTarget(character: Model, origin: Vector3, direction: Vector3, suggested: Instance?): Model?
	-- Never home in on your own golem
	local owner = game:GetService("Players"):GetPlayerFromCharacter(character)
	local function ownGolem(m: Instance): boolean
		return owner ~= nil and m:GetAttribute("GolemOwner") == owner.UserId
	end
	if suggested and ownGolem(suggested) then
		suggested = nil
	end
	if suggested and suggested ~= character and aliveTarget(suggested) then
		local chest = chestOf(suggested :: Model)
		if chest and (chest.Position - origin).Magnitude <= HOMING_RANGE then
			return suggested :: Model
		end
	end
	local best, bestAngle = nil, math.rad(HOMING_PICK_ANGLE)
	for _, m in ipairs(workspace:GetChildren()) do
		if m ~= character and aliveTarget(m) and not ownGolem(m) then
			local chest = chestOf(m)
			if chest then
				local to = chest.Position - origin
				if to.Magnitude > 1 and to.Magnitude <= HOMING_RANGE then
					local angle = math.acos(math.clamp(to.Unit:Dot(direction), -1, 1))
					if angle < bestAngle then
						best, bestAngle = m, angle
					end
				end
			end
		end
	end
	return best
end

-- Turns `dir` toward the target, limited by the turn rate. Gives up on
-- targets that end up behind the bolt (so it can't U-turn forever).
local function steer(dir: Vector3, pos: Vector3, target: Model?, turnRate: number, dt: number): Vector3
	if not target or not aliveTarget(target) then
		return dir
	end
	local chest = chestOf(target)
	if not chest then
		return dir
	end
	local to = chest.Position - pos
	if to.Magnitude < 0.5 then
		return dir
	end
	to = to.Unit
	local angle = math.acos(math.clamp(dir:Dot(to), -1, 1))
	if angle < 1e-3 or angle > math.rad(100) then
		return dir
	end
	local axis = dir:Cross(to)
	if axis.Magnitude < 1e-4 then
		return dir
	end
	local turn = math.min(angle, turnRate * dt)
	return CFrame.fromAxisAngle(axis.Unit, turn):VectorToWorldSpace(dir).Unit
end

local function burnTarget(humanoid: Humanoid, model: Model, caster)
	if model:GetAttribute("MagicBurning") then
		return
	end
	model:SetAttribute("MagicBurning", true)
	task.spawn(function()
		for _ = 1, BURN_TICKS do
			task.wait(0.5)
			if humanoid.Health <= 0 then
				break
			end
			Combat.Damage(model, BURN_DAMAGE, caster, { Kind = "Fire", NoReward = true, NoCombo = true })
		end
		if model.Parent then
			model:SetAttribute("MagicBurning", nil)
		end
	end)
end

local function resolveHit(bolt: Bolt, result: RaycastResult)
	local hit = result.Instance
	local pos = result.Position
	-- PARRY: a shield raised just in time sends the bolt back at its caster
	local parrier = not bolt.Reflected and ShieldService.TryParry(hit)
	if parrier and parrier ~= bolt.Caster and parrier.Character then
		fxEvent:FireAllClients("BoltHit", bolt.Id, pos, result.Normal, bolt.Color, bolt.Scale, "Shield")
		Combat.Parried(parrier, pos + Vector3.new(0, 2, 0))
		local back = bolt.Character and chestOf(bolt.Character)
		local dir = back and (back.Position - pos) or -bolt.Dir
		dir = dir.Magnitude > 0.1 and dir.Unit or -bolt.Dir
		local color = Elements.ForSpell(parrier, "Bolt")
		fireBolt(parrier, parrier.Character, pos + dir * 1.5, dir, typeof(color) == "Color3" and color or bolt.Color, {
			Scale = bolt.Scale, Damage = bolt.Damage * 1.25, Burn = bolt.Burn, Kind = bolt.Kind,
			SpeedScale = 1.3, Target = bolt.Character, TurnRate = 5, Reflected = true,
		})
		return
	end
	-- A blood tendril in the way takes the hit
	if ShieldService.HitTendril(hit, pos) then
		fxEvent:FireAllClients("BoltHit", bolt.Id, pos, result.Normal, bolt.Color, bolt.Scale, "World")
		return
	end
	-- Someone's shield soaks it up
	if ShieldService.Hit(hit, bolt.Damage, pos, 3, HIT_RADIUS * bolt.Scale) then
		fxEvent:FireAllClients("BoltHit", bolt.Id, pos, result.Normal, bolt.Color, bolt.Scale, "Shield")
		return
	end
	local model = hit:FindFirstAncestorOfClass("Model")
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		local damage = bolt.Damage
		if bolt.FreeAim then
			damage *= FREE_AIM_BONUS -- aimed it yourself: direct hit bonus
		end
		Combat.Damage(model, damage, bolt.Caster, { Kind = bolt.Kind, Part = hit })
		if bolt.Burn then
			burnTarget(humanoid, model, bolt.Caster)
		end
		fxEvent:FireAllClients("BoltHit", bolt.Id, pos, result.Normal, bolt.Color, bolt.Scale, "Body", model, bolt.Burn and BURN_TICKS * 0.5 or 0)
	else
		if bolt.Burn and (hit:GetAttribute("Flammable") or (model and model:GetAttribute("Flammable"))) then
			igniteObject(model and model:GetAttribute("Flammable") and model or hit, bolt.Color)
		end
		fxEvent:FireAllClients("BoltHit", bolt.Id, pos, result.Normal, bolt.Color, bolt.Scale, "World")
	end
end

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for i = #bolts, 1, -1 do
		local bolt = bolts[i]
		local remove = false
		if now - bolt.Born > bolt.Life or not bolt.Character.Parent then
			fxEvent:FireAllClients("BoltHit", bolt.Id, bolt.Pos, -bolt.Dir, bolt.Color, bolt.Scale, "Fizzle")
			remove = true
		else
			-- Homing: curve toward the target
			if bolt.Target then
				bolt.Dir = steer(bolt.Dir, bolt.Pos, bolt.Target, bolt.TurnRate, dt)
				-- Keep every client's copy of the bolt on the same path
				if now >= bolt.NextSync then
					bolt.NextSync = now + 0.1
					fxEvent:FireAllClients("BoltSync", bolt.Id, bolt.Pos, bolt.Dir, workspace:GetServerTimeNow())
				end
			end
			local step = bolt.Dir * bolt.Speed * dt
			local result
			for _ = 1, 4 do
				result = workspace:Spherecast(bolt.Pos, HIT_RADIUS * bolt.Scale, step, bolt.Params)
				-- Pass through invisible, non-solid parts like trigger zones (not shields).
				if result and not result.Instance.CanCollide and result.Instance.Transparency >= 0.9
					and not result.Instance:FindFirstAncestorOfClass("Model")
					and not ShieldService.GetShield(result.Instance)
					and not ShieldService.IsTendril(result.Instance) then
					table.insert(bolt.Ignore, result.Instance)
					bolt.Params.FilterDescendantsInstances = bolt.Ignore
				else
					break
				end
			end
			if result then
				resolveHit(bolt, result)
				remove = true
			else
				bolt.Pos += step
			end
		end
		if remove then
			table.remove(bolts, i)
			if bolt.OnDone then
				task.spawn(bolt.OnDone)
			end
		end
	end
end)

------------------------------------------------------------ charge + launch
local CIRCLE_SIZE = 4.5

local function startCharge(player, character: Model, aimAt: Vector3?)
	local now = os.clock()
	if lastCast[player] and now - lastCast[player] < COOLDOWN then
		return
	end
	if not Staff.RequireEquipped(player, character) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, true) then
		return
	end
	lastCast[player] = now
	cancelCharge(player)
	SpellRegistry.Note(player, "Fireball")

	local playerColor = Elements.ForSpell(player, "Bolt")

	local charge = {
		Character = character,
		Color = playerColor,
		StartTime = now,
		AnimToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "Fireball"), aimAt),
		-- Clients draw the rune circle and the growing core at the staff tip
		-- (or at the hand while flying).
		CircleToken = StaffAnim.SetCircle(character, "Fire", CIRCLE_SIZE),
	}
	activeCharges[player] = charge
	Combat.SetCastSlow(character, "FireballCharge", true)
	SpellFX.StaffGlow(character, 4, CHARGE_TIME)

	task.delay(MAX_CHARGE_TIME, function()
		if activeCharges[player] == charge then
			cancelCharge(player)
		end
	end)
end

local function launch(player, character: Model, rootPart: BasePart, targetPosition: Vector3?, targetModel: Instance?, locked: boolean?)
	local charge = activeCharges[player]
	if not charge then
		return
	end
	-- Released too early: the bolt still needs a moment to form
	local held = os.clock() - charge.StartTime
	if held < MIN_CHARGE then
		task.wait(MIN_CHARGE - held)
		if activeCharges[player] ~= charge or not character.Parent then
			return
		end
		held = MIN_CHARGE
	end
	activeCharges[player] = nil
	Combat.SetCastSlow(character, "FireballCharge", false)
	local color = charge.Color
	-- A little slack for network jitter on both ends of the window
	local perfect = held >= PERFECT_START - 0.04 and held <= PERFECT_END + 0.04

	if targetPosition then
		StaffAnim.SetAim(character, targetPosition)
	end
	local spawnPos, staffDir = StaffAnim.GetCirclePoint(character)
	spawnPos = spawnPos or Staff.GetCastPosition(character)
	staffDir = staffDir or rootPart.CFrame.LookVector

	local direction = staffDir
	if targetPosition then
		local toTarget = targetPosition - spawnPos
		-- Fly at the cursor if it's roughly where the staff points.
		if toTarget.Magnitude > 3 and toTarget.Unit:Dot(staffDir) > 0.5 then
			direction = toTarget.Unit
		end
	end

	StaffAnim.ClearCircle(character, charge.CircleToken, 0.35)
	fxEvent:FireAllClients("Muzzle", spawnPos, direction, color, perfect and 1.5 or 1)
	SpellFX.StaffGlow(character, perfect and 10 or 6, 0.4)
	if perfect then
		Combat.Perfect(player, spawnPos + Vector3.new(0, 1.5, 0))
	end
	local isLocked = locked == true and targetModel ~= nil
	fireBolt(player, character, spawnPos, direction, color, {
		Target = isLocked and pickTarget(character, spawnPos, direction, targetModel) or pickTarget(character, spawnPos, direction, nil),
		TurnRate = isLocked and HOMING_TURN_RATE * LOCKED_TURN_SCALE or FREE_TURN_RATE,
		Damage = DAMAGE * (isLocked and LOCKED_DAMAGE or 1) * (perfect and PERFECT_DAMAGE or 1),
		FreeAim = not isLocked,
		SpeedScale = perfect and PERFECT_SPEED or 1,
		Scale = perfect and PERFECT_SCALE or 1,
		Kind = "Fire",
		RangeScale = Combat.RangeMult(player, targetPosition),
	})
end

------------------------------------------------------------ barrage
-- Holding E after a bolt: small rune circles open at random spots around the
-- caster, charge for a moment and each fire a smaller bolt at the cursor.
local BARRAGE_INTERVAL = 0.16
local BARRAGE_MAX_LIVE = 5 -- circles + bolts in flight at once, per caster
local BARRAGE_MANA = 5
local BARRAGE_CHARGE = 0.3
local BARRAGE_MAX_TIME = 6
local BARRAGE_DAMAGE = 9
local barrages = {}

local function stopBarrage(player)
	local b = barrages[player]
	if not b then
		return
	end
	barrages[player] = nil
	b.Active = false
	Combat.SetCastSlow(b.Character, "FireBarrage", false)
	StaffAnim.Stop(b.Character, b.AnimToken)
	-- Zoltraak fired right after still passes through the fading circles
	local character = b.Character
	task.delay(0.6, function()
		if not barrages[player] and character.Parent then
			character:SetAttribute("BarrageCircles", nil)
		end
	end)
end

local function barrageSpot(root: BasePart, aim: Vector3): Vector3
	local pos = root.Position
	local flat = Vector3.new(aim.X - pos.X, 0, aim.Z - pos.Z)
	if flat.Magnitude < 0.5 then
		flat = root.CFrame.LookVector
	end
	local frame = CFrame.lookAt(pos, pos + flat.Unit)
	for _ = 1, 8 do
		local x = (math.random() * 2 - 1) * 6
		local y = 0.5 + math.random() * 5
		local z = math.random() * 2.5
		-- Keep circles off the caster's body
		if math.abs(x) > 1.6 or y > 3.4 then
			return frame:PointToWorldSpace(Vector3.new(x, y, z))
		end
	end
	return frame:PointToWorldSpace(Vector3.new(3, 4, 1))
end

local function startBarrage(player, character: Model, root: BasePart, aimAt: Vector3?)
	if barrages[player] then
		return
	end
	local b = {
		Character = character,
		Aim = aimAt or (root.Position + root.CFrame.LookVector * 50),
		Active = true,
		Start = os.clock(),
	}
	barrages[player] = b
	Combat.SetCastSlow(character, "FireBarrage", true)
	SpellRegistry.Note(player, "Barrage")
	-- Zoltraak cast through open barrage circles gets amplified (BeamHan)
	character:SetAttribute("BarrageCircles", true)
	b.AnimToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "Barrage"), b.Aim)
	local color = Elements.ForSpell(player, "Barrage")

	task.spawn(function()
		while b.Active and character.Parent do
			if os.clock() - b.Start > BARRAGE_MAX_TIME then
				break
			end
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if not humanoid or humanoid.Health <= 0 then
				break
			end
			-- Only a few shots alive at a time keeps it smooth
			if (b.Live or 0) >= BARRAGE_MAX_LIVE then
				task.wait(0.05)
				continue
			end
			if not Combat.SpendMana(player, BARRAGE_MANA, false) then
				break
			end
			b.Live = (b.Live or 0) + 1

			local spot = barrageSpot(root, b.Aim)
			local dir = b.Aim - spot
			dir = dir.Magnitude > 1 and dir.Unit or root.CFrame.LookVector
			fxEvent:FireAllClients("Circle", CFrame.lookAt(spot, spot + dir), color, 2.2 + math.random() * 0.8, BARRAGE_CHARGE + 0.35, "Fire", BARRAGE_CHARGE, true)

			task.delay(BARRAGE_CHARGE, function()
				if not character.Parent then
					b.Live -= 1
					return
				end
				-- Re-aim at the latest cursor position when it fires
				local d = b.Aim - spot
				d = d.Magnitude > 1 and d.Unit or dir
				fxEvent:FireAllClients("Muzzle", spot, d, color, 0.55)
				local isLocked = b.Locked == true and b.Target ~= nil
				fireBolt(player, character, spot + d * 0.5, d, color, {
					Scale = 0.55,
					Damage = BARRAGE_DAMAGE * (isLocked and LOCKED_DAMAGE or 1),
					Burn = false,
					Kind = "Fire",
					SpeedScale = 1.25,
					Target = pickTarget(character, spot, d, isLocked and b.Target or nil),
					TurnRate = isLocked and BARRAGE_TURN_RATE * LOCKED_TURN_SCALE or FREE_TURN_RATE,
					FreeAim = not isLocked,
					RangeScale = Combat.RangeMult(player, b.Aim),
					OnDone = function()
						b.Live -= 1
					end,
				})
			end)
			task.wait(BARRAGE_INTERVAL * (0.8 + math.random() * 0.4))
		end
		stopBarrage(player)
	end)
end

game:GetService("Players").PlayerRemoving:Connect(stopBarrage)

local function handle(player, action, targetPosition, targetModel, locked)
	locked = locked == true
	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not rootPart or not humanoid or humanoid.Health <= 0 or character:GetAttribute("InClash") then
		cancelCharge(player)
		stopBarrage(player)
		return
	end
	if typeof(targetPosition) ~= "Vector3" or targetPosition ~= targetPosition then
		targetPosition = nil
	end

	if action == "Charge" then
		startCharge(player, character, targetPosition)
	elseif action == "Launch" then
		launch(player, character, rootPart, targetPosition, targetModel, locked)
	elseif action == "BarrageStart" then
		startBarrage(player, character, rootPart, targetPosition)
		local b = barrages[player]
		if b then
			b.Target = targetModel
			b.Locked = locked
		end
	elseif action == "BarrageAim" then
		local b = barrages[player]
		if b and targetPosition then
			b.Aim = targetPosition
			b.Target = targetModel
			b.Locked = locked
			StaffAnim.SetAim(character, targetPosition)
		end
	elseif action == "BarrageStop" then
		stopBarrage(player)
	end
end

fireballEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Fire", handle)

-- For NPC skills (the mirror's echoes): fire a bolt straight from a point,
-- using the same homing, visuals, impacts and shield handling.
-- opts: { Scale, Damage, Burn, SpeedScale, Target, TurnRate, IgnoreExtra }
SpellRegistry.Register("RawBolt", function(caster, origin: Vector3, direction: Vector3, color: Color3, opts)
	local character = caster.Character
	if not character or typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" then
		return
	end
	fireBolt(caster, character, origin, direction, color, opts)
end)
