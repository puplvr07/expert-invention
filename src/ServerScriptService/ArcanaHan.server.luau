-- Four more spells (each must be in the caster's loadout, see Loadout.luau):
--
--   Ice Spears     : great spears of ice form in an arc around the caster,
--                    then fire one after another at the target.
--   Cutting Magic  : hold to picture the cut (the longer you focus, the
--                    further it reaches: ~5 m at first, up to a tall
--                    building), let go and the staff slices along the aim
--                    line. It cuts through anything in the way, walls and
--                    shields included, and is almost impossible to see.
--   Steel Petals   : petals fly at the target and turn into steel blades
--                    that swarm and cut it, then merge into larger blades
--                    that are hurled at it.
--   Blood Tendrils : hold to raise tendrils of your own blood. They lash at
--                    nearby enemies and catch incoming attacks. Costs mana
--                    and a little health while held.
--
-- Visuals are drawn by clients (ArcanaClient) from SpellFXEv events.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local fxEvent = ShieldService.FXEvent

local arcanaEvent = ReplicatedStorage:FindFirstChild("ArcanaEv")
if not arcanaEvent then
	arcanaEvent = Instance.new("RemoteEvent")
	arcanaEvent.Name = "ArcanaEv"
	arcanaEvent.Parent = ReplicatedStorage
end

local CUT = { Mana = 12, ManaPerStud = 0.12, BaseRange = 18, MaxRange = 160, FocusTime = 1.4, MaxHold = 4,
	Cooldown = 1.1, Damage = 26, Width = 5, ShieldDamage = 30 }
-- (the swarm does all the damage now: a bit more per cut)
local PETAL = { Mana = 35, Cooldown = 7, Range = 110, Travel = 0.9, Swarm = 2.2, Tick = 0.25, TickDamage = 4 }

local readyAt: { [Player]: { [string]: number } } = {}
local sliceLimb -- defined with the cutting magic below
local pinned: { [Model]: any } = {}

------------------------------------------------------------ helpers
local function rootOf(model: Instance?): BasePart?
	local r = model and model:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end

local function chestOf(model: Model): BasePart?
	local p = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	return (p and p:IsA("BasePart")) and p or nil
end

local function ready(player: Player, spell: string): boolean
	local t = readyAt[player]
	return not t or os.clock() >= (t[spell] or 0)
end
local function setCooldown(player: Player, spell: string, seconds: number)
	readyAt[player] = readyAt[player] or {}
	readyAt[player][spell] = os.clock() + seconds
end

-- An enemy: a living Humanoid model that isn't you or your golem.
local function isEnemy(player: Player, m: Instance?): boolean
	if typeof(m) ~= "Instance" or not m:IsA("Model") or not m:IsDescendantOf(workspace) or m == player.Character then
		return false
	end
	if m:GetAttribute("GolemOwner") == player.UserId then
		return false
	end
	local h = m:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

local function isPinnedTarget(model: Model?): boolean
	if not model then
		return false
	end
	local untilTime = model:GetAttribute("PinnedUntil")
	return pinned[model] ~= nil or (typeof(untilTime) == "number" and untilTime > workspace:GetServerTimeNow())
end

-- The client's suggested target if valid, else the enemy nearest the aim line.
local function findTarget(player: Player, origin: Vector3, aim: Vector3, suggested: Instance?, range: number): Model?
	if isEnemy(player, suggested) then
		local c = chestOf(suggested :: Model)
		if c and (c.Position - origin).Magnitude <= range then
			return suggested :: Model
		end
	end
	local dir = aim - origin
	dir = dir.Magnitude > 0.1 and dir.Unit or Vector3.zAxis
	local best, bestAngle = nil, math.rad(20)
	for _, m in ipairs(workspace:GetChildren()) do
		if isEnemy(player, m) then
			local c = chestOf(m)
			if c then
				local to = c.Position - origin
				if to.Magnitude > 1 and to.Magnitude <= range then
					local angle = math.acos(math.clamp(to.Unit:Dot(dir), -1, 1))
					if angle < bestAngle then
						best, bestAngle = m, angle
					end
				end
			end
		end
	end
	return best
end

local function nearestEnemy(player: Player, pos: Vector3, range: number): Model?
	local best, bestDist = nil, range
	for _, m in ipairs(workspace:GetChildren()) do
		if isEnemy(player, m) and not isPinnedTarget(m) then
			local c = chestOf(m)
			if c then
				local d = (c.Position - pos).Magnitude
				if d < bestDist then
					best, bestDist = m, d
				end
			end
		end
	end
	return best
end

local function hint(player: Player, text: string)
	fxEvent:FireClient(player, "Announce", text, Elements.Colors.Arcane)
end

local function canCast(player: Player, character: Model, spell: string): boolean
	if not Loadout.Has(player, spell) or character:GetAttribute("InClash") or Combat.IsStunned(character) then
		return false
	end
	return ready(player, spell) and Staff.RequireEquipped(player, character)
end

------------------------------------------------------------ ice spears
-- A wave of ice crystals bursts out of the ground in front of the caster and
-- grows along the ground, each crystal bigger than the last, ending in a
-- great spire and an icy explosion. The caster steers it with the cursor
-- while it grows: it bends toward wherever they aim (front, then right,
-- then left...). It follows slopes and stops at walls and cliffs.
local ICE = { Mana = 30, Cooldown = 4, Range = 45, Step = 3.4, Speed = 60, HitRadius = 5, Damage = 14,
	FinalDamage = 12, FinalRadius = 9, Launch = 34, TurnPerStep = math.rad(38),
	SolidWidth = 5.2, SolidHeight = 6.5, SolidTime = 5.0 }
local ICE_WINDUP = 0.62
local ICE_SHIELD_POSTURE_DAMAGE = 32
local BLOOD_SHIELD_POSTURE_DAMAGE = 24
local iceAims: { [Player]: Vector3 } = {}

local function groundParams(ignore: { Instance }): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local list = { workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX"), ShieldService.Folder }
	for _, i in ipairs(ignore) do
		table.insert(list, i)
	end
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(list, m)
		end
	end
	params.FilterDescendantsInstances = list
	return params
end

local function launch(m: Model, up: number, push: Vector3)
	local r = rootOf(m)
	if not r or r.Anchored then
		return
	end
	local att = Instance.new("Attachment")
	att.Parent = r
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.MaxForce = 5e4
	lv.VectorVelocity = push + Vector3.new(0, up, 0)
	lv.Parent = r
	game:GetService("Debris"):AddItem(att, 0.2)
	game:GetService("Debris"):AddItem(lv, 0.2)
end

-- Turns `dir` toward `want` by at most `maxAngle` (both flat)
local function turnToward(dir: Vector3, want: Vector3, maxAngle: number): Vector3
	if want.Magnitude < 0.1 then
		return dir
	end
	want = want.Unit
	local angle = math.acos(math.clamp(dir:Dot(want), -1, 1))
	if angle < 1e-3 then
		return want
	end
	local sign = dir:Cross(want).Y >= 0 and 1 or -1
	return CFrame.Angles(0, sign * math.min(angle, maxAngle), 0):VectorToWorldSpace(dir).Unit
end

local function iceSpears(player: Player, character: Model, root: BasePart, aim: Vector3, suggested: Instance?)
	if not canCast(player, character, "IceSpears") or not Combat.SpendMana(player, ICE.Mana, true) then
		return
	end
	setCooldown(player, "IceSpears", ICE.Cooldown)
	SpellRegistry.Note(player, "IceSpears")
	local color = Elements.ForSpell(player, "IceSpears")
	local target = findTarget(player, root.Position, aim, suggested, ICE.Range + 10)
	local tChest = target and chestOf(target)
	iceAims[player] = tChest and tChest.Position or aim
	local token = StaffAnim.Play(character, StaffAnim.CastMove(character, "GroundSlam"), iceAims[player])
	task.wait(ICE_WINDUP) -- let the staff draw back before the ice erupts
	if not character.Parent or not root.Parent then
		iceAims[player] = nil
		return
	end

	local solidFolder = Instance.new("Folder")
	solidFolder.Name = "IceSpearSolids"
	solidFolder.Parent = workspace
	local params = groundParams({ character, solidFolder })
	local shieldParams = RaycastParams.new()
	shieldParams.FilterType = Enum.RaycastFilterType.Include
	local blockingShields = {}
	local ownShield = ShieldService.GetOwnShield(player)
	for _, shieldModel in ipairs(ShieldService.Folder:GetChildren()) do
		if shieldModel ~= ownShield then
			table.insert(blockingShields, shieldModel)
		end
	end
	shieldParams.FilterDescendantsInstances = blockingShields
	local start = iceAims[player] - root.Position
	local dir = Vector3.new(start.X, 0, start.Z)
	dir = dir.Magnitude > 0.5 and dir.Unit or Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	local prev = root.Position - Vector3.new(0, 2.5, 0) + dir * 2
	local travelled = 0
	local interval = ICE.Step / ICE.Speed
	local hit = {}
	local i = 0
	local lastPoint = nil
	while travelled < ICE.Range do
		i += 1
		-- Steer toward the caster's cursor (or the target they locked on)
		-- (the client keeps sending where the cursor points; lock-on makes
		-- that the locked enemy)
		local aimNow = iceAims[player] or aim
		dir = turnToward(dir, Vector3.new(aimNow.X - prev.X, 0, aimNow.Z - prev.Z), ICE.TurnPerStep)
		local p = prev + dir * ICE.Step
		local shieldImpact = workspace:Spherecast(prev + Vector3.new(0, 2, 0), 0.8, p - prev, shieldParams)
		if shieldImpact and ShieldService.Hit(shieldImpact.Instance, ICE_SHIELD_POSTURE_DAMAGE, shieldImpact.Position, 5, 0.8) then
			break
		end
		-- A wall stops it; so does a drop
		if workspace:Raycast(prev + Vector3.new(0, 2.5, 0), p - prev, params) then
			break
		end
		local down = workspace:Raycast(p + Vector3.new(0, 8, 0), Vector3.new(0, -22, 0), params)
		if not down then
			break
		end
		p = down.Position
		travelled += ICE.Step
		local k = math.clamp(travelled / ICE.Range, 0, 1)
		local isLast = travelled + ICE.Step >= ICE.Range
		-- Server-owned invisible collision volumes make the visible client-side
		-- crystals physically solid for every player without duplicate geometry.
		local solid = Instance.new("Part")
		solid.Name = "IceSpearSolid"
		solid.Size = Vector3.new(ICE.SolidWidth, ICE.SolidHeight, ICE.Step + 0.8)
		local solidCenter = p + Vector3.new(0, ICE.SolidHeight * 0.5, 0)
		solid.CFrame = CFrame.lookAt(solidCenter, solidCenter + dir)
		solid.Material = Enum.Material.Ice
		solid.Color = color:Lerp(Color3.new(1, 1, 1), 0.45)
		solid.Transparency = 0.3  -- visible ice block (matches the client crystal visuals)
		solid.Anchored = true
		solid.CanCollide = true
		solid.CanTouch = false
		solid.Parent = solidFolder
		fxEvent:FireAllClients("IceStep", character, p, dir, color, k, i, isLast)
		lastPoint = p
		prev = p
		for _, m in ipairs(workspace:GetChildren()) do
			if not hit[m] and isEnemy(player, m) then
				local r = rootOf(m)
				if r then
					local flatDist = Vector3.new(r.Position.X - p.X, 0, r.Position.Z - p.Z).Magnitude
					if flatDist <= ICE.HitRadius * (0.8 + 0.6 * k) and math.abs(r.Position.Y - p.Y) < 9 then
						hit[m] = true
						Combat.Damage(m, ICE.Damage, player, { Kind = "Ice", Part = r })
						Combat.Stun(m, 0.4)
						launch(m, ICE.Launch, dir * 10)
					end
				end
			end
		end
		task.wait(interval)
	end
	iceAims[player] = nil
	game:GetService("Debris"):AddItem(solidFolder, ICE.SolidTime)
	-- The great spire at the end shatters (if it stopped early, it ends there)
	if lastPoint then
		fxEvent:FireAllClients("IceEnd", character, lastPoint, dir, color)
		task.wait(0.1)
		for _, m in ipairs(workspace:GetChildren()) do
			if isEnemy(player, m) then
				local r = rootOf(m)
				if r and (r.Position - lastPoint).Magnitude <= ICE.FinalRadius then
					Combat.Damage(m, ICE.FinalDamage, player, { Kind = "Ice", Part = r })
				end
			end
		end
	end
	task.delay(0.4, function()
		StaffAnim.Stop(character, token)
	end)
end

------------------------------------------------------------ cutting magic
local cuts: { [Player]: { Start: number, Token: number? } } = {}

local function cutStart(player: Player, character: Model, aim: Vector3?)
	if cuts[player] or not canCast(player, character, "Cutting") then
		return
	end
	local token = StaffAnim.Play(character, StaffAnim.CastMove(character, "Channel"), aim)
	cuts[player] = { Start = os.clock(), Token = token }
	Combat.SetCastSlow(character, "CuttingCharge", true)
	-- Lets the caster's client draw how far the cut will reach
	character:SetAttribute("CutFocus", workspace:GetServerTimeNow())
	task.delay(CUT.MaxHold, function()
		local c = cuts[player]
		if c and c.Token == token then
			cuts[player] = nil
			character:SetAttribute("CutFocus", nil)
			Combat.SetCastSlow(character, "CuttingCharge", false)
			StaffAnim.Stop(character, token)
		end
	end)
end

-- Cutting magic slices limbs clean off. Each entry is a limb and everything
-- below it (an upper arm takes the forearm and hand with it).
local LIMB_CHAINS = {
	{ "LeftUpperArm", "LeftLowerArm", "LeftHand" }, { "RightUpperArm", "RightLowerArm", "RightHand" },
	{ "LeftLowerArm", "LeftHand" }, { "RightLowerArm", "RightHand" },
	{ "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" }, { "RightUpperLeg", "RightLowerLeg", "RightFoot" },
	{ "LeftLowerLeg", "LeftFoot" }, { "RightLowerLeg", "RightFoot" },
	{ "Left Arm" }, { "Right Arm" }, { "Left Leg" }, { "Right Leg" }, -- R6
	{ "LeftArm" }, { "RightArm" }, -- golems
}
local REGROW_TIME = 6 -- the severed limb's magic seals back after this long
local BLOOD_COLOR = Color3.fromRGB(150, 10, 20)

local function distToLine(p: Vector3, origin: Vector3, dir: Vector3): number
	local v = p - origin
	return (v - dir * v:Dot(dir)).Magnitude
end

-- Severs the limb of `model` closest to the cut line: a loose copy flies off
-- while the real one vanishes, then grows back after a few seconds.
function sliceLimb(model: Model, origin: Vector3, dir: Vector3)
	if game:GetService("CollectionService"):HasTag(model, "Boss") then
		return -- far too big to lop off
	end
	local best, bestDist = nil, math.huge
	for _, chain in ipairs(LIMB_CHAINS) do
		local top = model:FindFirstChild(chain[1])
		if top and top:IsA("BasePart") and top.Transparency < 1 and not top:GetAttribute("Severed") then
			local d = distToLine(top.Position, origin, dir)
			if d < bestDist then
				best, bestDist = chain, d
			end
		end
	end
	if not best then
		return
	end
	local hidden = {}
	local cutAt = nil
	for _, name in ipairs(best) do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			cutAt = cutAt or part.Position
			-- The piece that falls away
			local piece = part:Clone()
			for _, d in ipairs(piece:GetDescendants()) do
				if not (d:IsA("SpecialMesh") or d:IsA("Decal") or d:IsA("Texture") or d:IsA("SurfaceAppearance")) then
					d:Destroy()
				end
			end
			piece.Name = "Severed" .. name
			piece.Anchored = false
			piece.CanCollide = true
			piece.CanQuery = false
			piece.Massless = false
			piece.Transparency = 0
			piece.CFrame = part.CFrame
			piece.Parent = workspace:FindFirstChild("World") or workspace
			local side = dir:Cross(Vector3.yAxis)
			side = side.Magnitude > 0.1 and side.Unit or Vector3.xAxis
			piece.AssemblyLinearVelocity = dir * 18 + side * (math.random() - 0.5) * 20 + Vector3.new(0, 22, 0)
			piece.AssemblyAngularVelocity = Vector3.new(math.random(-12, 12), math.random(-12, 12), math.random(-12, 12))
			game:GetService("Debris"):AddItem(piece, 6)
			-- The real limb disappears (it keeps working, just unseen)
			part:SetAttribute("Severed", true)
			hidden[part] = part.Transparency
			part.Transparency = 1
			for _, d in ipairs(part:GetDescendants()) do
				if d:IsA("Decal") then
					hidden[d] = d.Transparency
					d.Transparency = 1
				end
			end
		end
	end
	if cutAt then
		fxEvent:FireAllClients("Sever", cutAt, BLOOD_COLOR)
		Combat.Text(cutAt + Vector3.new(0, 2, 0), "SEVERED", Color3.fromRGB(230, 60, 60))
	end
	task.delay(REGROW_TIME, function()
		for inst, t in pairs(hidden) do
			if inst.Parent then
				inst.Transparency = t
				if inst:IsA("BasePart") then
					inst:SetAttribute("Severed", nil)
				end
			end
		end
	end)
end

local function cutRange(held: number): number
	local k = math.clamp(held / CUT.FocusTime, 0, 1) ^ 1.2
	return CUT.BaseRange + (CUT.MaxRange - CUT.BaseRange) * k
end

local function cutRelease(player: Player, character: Model, root: BasePart, aim: Vector3?)
	local c = cuts[player]
	if not c then
		return
	end
	cuts[player] = nil
	character:SetAttribute("CutFocus", nil)
	Combat.SetCastSlow(character, "CuttingCharge", false)
	local range = cutRange(os.clock() - c.Start)
	if not Combat.SpendMana(player, CUT.Mana + range * CUT.ManaPerStud, true) then
		StaffAnim.Stop(character, c.Token)
		return
	end
	setCooldown(player, "Cutting", CUT.Cooldown)
	SpellRegistry.Note(player, "Cutting")
	local color = Elements.ForSpell(player, "Cutting")
	-- One quick swipe of the staff
	local token = StaffAnim.Play(character, StaffAnim.CastMove(character, "Summon"), aim)
	task.wait(0.42)
	if not character.Parent or not root.Parent then
		return
	end
	local origin = root.Position + Vector3.new(0, 1.2, 0)
	local dir = (aim and (aim - origin).Magnitude > 0.5) and (aim - origin).Unit or root.CFrame.LookVector
	local finish = origin + dir * range
	-- Fire the slash audio slightly after the wait so it lines up with the
	-- visual crescent peak rather than the very first frame of the wind-up.
	local _cutOrigin, _cutDir = origin, dir
	task.delay(0.09, function()
		fxEvent:FireAllClients("CutSound", _cutOrigin, _cutDir)
	end)
	local cf = CFrame.lookAt(origin + dir * (range / 2), finish)

	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(player, character, {
		workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX"),
	})
	local parts = workspace:GetPartBoundsInBox(cf, Vector3.new(CUT.Width, 3, range), params)
	local hitModels, cutShields, slits = {}, {}, {}
	for _, p in ipairs(parts) do
		local along = math.clamp((p.Position - origin):Dot(dir), 0, range)
		local onLine = origin + dir * along
		-- It slices clean through blood tendrils in its way
		if ShieldService.IsTendril(p) then
			ShieldService.HitTendril(p, onLine)
			table.insert(slits, onLine)
			continue
		end
		local shield = ShieldService.GetShield(p)
		if shield then
			-- It cuts straight through barriers, scarring them on the way
			if not cutShields[shield] then
				cutShields[shield] = true
				ShieldService.Hit(p, CUT.ShieldDamage, onLine, 6, CUT.Width * 0.5)
			end
		else
			local m = p:FindFirstAncestorOfClass("Model")
			if m and isEnemy(player, m) then
				if not hitModels[m] then
					hitModels[m] = true
					Combat.Damage(m, CUT.Damage, player, { Kind = "Wind", Part = p })
					table.insert(slits, onLine)
					sliceLimb(m, origin, dir)
				end
			elseif #slits < 10 and p.Transparency < 0.9 then
				table.insert(slits, onLine) -- a scar where it cut through the world
			end
		end
	end
	fxEvent:FireAllClients("Cut", origin, finish, color, slits)
	task.delay(0.8, function()
		StaffAnim.Stop(character, token)
	end)
end

------------------------------------------------------------ steel petals
local function steelPetals(player: Player, character: Model, root: BasePart, aim: Vector3, suggested: Instance?)
	if not canCast(player, character, "SteelPetals") then
		return
	end
	local target = findTarget(player, root.Position, aim, suggested, PETAL.Range)
	if not target then
		hint(player, "No target for the petals")
		return
	end
	if not Combat.SpendMana(player, PETAL.Mana, true) then
		return
	end
	setCooldown(player, "SteelPetals", PETAL.Cooldown)
	SpellRegistry.Note(player, "SteelPetals")
	local color = Elements.ForSpell(player, "SteelPetals")
	-- Fire the event first so the wind-gust sound reaches clients before the
	-- Summon animation begins (network latency would otherwise make it late).
	fxEvent:FireAllClients("Petals", character, target, color, workspace:GetServerTimeNow(), PETAL.Travel, PETAL.Swarm)
	local token = StaffAnim.Play(character, StaffAnim.CastMove(character, "Summon"), aim)

	task.wait(PETAL.Travel)
	-- The blades swarm around the target, cutting
	local t0 = os.clock()
	while os.clock() - t0 < PETAL.Swarm do
		local h = target:FindFirstChildOfClass("Humanoid")
		if not character.Parent or not h or h.Health <= 0 then
			break
		end
		Combat.Damage(target, PETAL.TickDamage, player, { Kind = "Steel", NoCombo = true })
		task.wait(PETAL.Tick)
	end
	-- That's all: the blades scatter once they've done their cutting
	StaffAnim.Stop(character, token)
end

-- Holding the spell charges it: petals gather into a spinning storm around
-- the caster. A quick tap still sends the swarm at a target; a longer hold
-- releases the storm as a blast of slicing steel petals at the aim point.
-- The blast grows with the charge: wider and harder-hitting
local PETAL_CHARGE = { TapTime = 0.35, MaxTime = 2.5, ManaPerSec = 8,
	Radius = 4, RadiusBonus = 6, Damage = 20, DamageBonus = 30, Speed = 110, Range = 130 }
local petalCharges: { [Player]: { Start: number, Token: number? } } = {}

local function petalStart(player: Player, character: Model, aim: Vector3)
	if petalCharges[player] or not canCast(player, character, "SteelPetals") then
		return
	end
	local c = { Start = os.clock(), Token = StaffAnim.Play(character, StaffAnim.CastMove(character, "StaffSpin"), aim) }
	petalCharges[player] = c
	Combat.SetCastSlow(character, "PetalCharge", true)
	fxEvent:FireAllClients("PetalCharge", character, Elements.ForSpell(player, "SteelPetals"), workspace:GetServerTimeNow(), PETAL_CHARGE.MaxTime)
	-- Charging costs mana over time
	task.spawn(function()
		local last = os.clock()
		while petalCharges[player] == c do
			task.wait(0.1)
			local now = os.clock()
			if not Combat.SpendMana(player, PETAL_CHARGE.ManaPerSec * (now - last), false) then
				break -- out of mana: it stops growing, release whenever
			end
			last = now
			if now - c.Start >= PETAL_CHARGE.MaxTime then
				break
			end
		end
	end)
end

local function petalRelease(player: Player, character: Model, root: BasePart, aim: Vector3, suggested: Instance?)
	local c = petalCharges[player]
	if not c then
		return
	end
	petalCharges[player] = nil
	Combat.SetCastSlow(character, "PetalCharge", false)
	fxEvent:FireAllClients("PetalChargeEnd", character)
	local held = os.clock() - c.Start
	if held < PETAL_CHARGE.TapTime then
		StaffAnim.Stop(character, c.Token)
		steelPetals(player, character, root, aim, suggested) -- a tap: the swarm
		return
	end
	if not Combat.SpendMana(player, PETAL.Mana * 0.7, true) then
		StaffAnim.Stop(character, c.Token)
		return
	end
	setCooldown(player, "SteelPetals", PETAL.Cooldown)
	SpellRegistry.Note(player, "SteelPetals")
	local power = math.clamp((held - PETAL_CHARGE.TapTime) / (PETAL_CHARGE.MaxTime - PETAL_CHARGE.TapTime), 0, 1)
	local color = Elements.ForSpell(player, "SteelPetals")
	local origin = root.Position + Vector3.new(0, 1.5, 0)
	local dir = (aim - origin).Magnitude > 0.5 and (aim - origin).Unit or root.CFrame.LookVector
	local target = findTarget(player, origin, aim, suggested, 200)
	StaffAnim.Play(character, StaffAnim.CastMove(character, "Summon"), aim)
	-- Aim at the target if there is one (the blast flies straight, it doesn't home)
	local tChest = target and chestOf(target)
	if tChest then
		local d = tChest.Position - origin
		if d.Magnitude > 1 then
			dir = d.Unit
		end
	end
	-- One big blast of petal blades. It passes straight through people (and
	-- walls and shields), cutting everyone it touches once.
	local radius = PETAL_CHARGE.Radius + PETAL_CHARGE.RadiusBonus * power
	local damage = PETAL_CHARGE.Damage + PETAL_CHARGE.DamageBonus * power
	local speed, range = PETAL_CHARGE.Speed, PETAL_CHARGE.Range
	fxEvent:FireAllClients("PetalBlast", origin, dir, color, power, speed, range, radius, workspace:GetServerTimeNow())
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(player, character, {
		workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX"),
	})
	local hit, cutShields = {}, {}
	local t0 = os.clock()
	while true do
		local dist = (os.clock() - t0) * speed
		if dist > range then
			break
		end
		local center = origin + dir * dist
		for _, p in ipairs(workspace:GetPartBoundsInRadius(center, radius, params)) do
			local shield = ShieldService.GetShield(p)
			if shield then
				if not cutShields[shield] then
					cutShields[shield] = true
					ShieldService.Hit(p, damage, center, 6, radius)
				end
			else
				local m = p:FindFirstAncestorOfClass("Model")
				if m and not hit[m] and isEnemy(player, m) then
					hit[m] = true
					Combat.Damage(m, damage, player, { Kind = "Steel", Part = p })
					-- The wind in the petals cuts them as it passes through
					fxEvent:FireAllClients("PetalCut", p.Position, dir)
				end
			end
		end
		task.wait(0.03)
	end
	task.delay(0.3, function()
		StaffAnim.Stop(character, c.Token)
	end)
end

------------------------------------------------------------ blood tendrils
-- Three tendrils of blood grow from the caster while the spell is held.
-- Every few seconds all three strike the nearest enemy together, seize them
-- and pin them - against the nearest wall behind them, or flat on the ground
-- if there's no wall - holding them there, bleeding, for a moment. They also
-- guard the caster, catching incoming attacks.
local BLOOD = { Mana = 20, ManaPerSec = 7, HpPerSec = 1.5, MaxTime = 8, Cooldown = 3, StrikeEvery = 2.6, Range = 50,
	StrikeDamage = 16, PinTime = 1.8, PinTick = 0.3, PinTickDamage = 4, WallSearch = 28,
	TravelTime = 1.1, -- seconds for the tendrils to reach the target (if nobody hacks at them)
	CutsToSever = 3, CutKnockback = 0.3, CutSlow = 0.6, -- what each spell hit does to them
	GuardHealth = 90, GuardRadius = 5.5 }

type BloodSession = { Character: Model, Guard: Model, Ball: BasePart, Token: number?, Target: Instance?, Start: number, Active: boolean, Color: Color3 }
local blood: { [Player]: BloodSession } = {}

-- Where the tendrils pin `target`: against a wall behind them (relative to
-- the caster), or lying on the ground.
local function pinSpot(caster: Model, target: Model, root: BasePart): CFrame?
	local from = rootOf(caster)
	if not from then
		return nil
	end
	local away = Vector3.new(root.Position.X - from.Position.X, 0, root.Position.Z - from.Position.Z)
	away = away.Magnitude > 0.5 and away.Unit or Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z).Unit
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { caster, target, workspace:FindFirstChild("MagicFX"), ShieldService.Folder }
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(ignore, m)
		end
	end
	params.FilterDescendantsInstances = ignore
	local wall = workspace:Raycast(root.Position, away * BLOOD.WallSearch, params)
	if wall and math.abs(wall.Normal.Y) < 0.5 then
		-- Back against the wall, facing out toward the caster
		local pos = wall.Position + wall.Normal * 1.3
		return CFrame.lookAt(pos, pos + Vector3.new(wall.Normal.X, 0, wall.Normal.Z))
	end
	local ground = workspace:Raycast(root.Position + Vector3.new(0, 2, 0), Vector3.new(0, -40, 0), params)
	if ground then
		-- Flat on their back, head away from the caster
		local pos = ground.Position + Vector3.new(0, 1.1, 0)
		return CFrame.lookAt(pos, pos + Vector3.yAxis, away)
	end
	return nil
end

local function pin(player: Player, caster: Model, target: Model)
	if pinned[target] or game:GetService("CollectionService"):HasTag(target, "Boss") then
		return false
	end
	local root = rootOf(target)
	local hum = target:FindFirstChildOfClass("Humanoid")
	if not root or not hum then
		return false
	end
	local spot = pinSpot(caster, target, root)
	if not spot then
		return false
	end
	local pinState = { Release = false }
	pinned[target] = pinState :: any
	-- Riders are torn off their brooms
	local victim = Players:GetPlayerFromCharacter(target)
	if victim and target:GetAttribute("IsFlying") == true then
		Combat.DismountEvent:Fire(victim)
	end
	local wasAnchored = root.Anchored
	local start = root.CFrame
	root.Anchored = true
	hum.PlatformStand = true
	Combat.Stun(target, BLOOD.PinTime + 0.2)
	target:SetAttribute("PinnedUntil", workspace:GetServerTimeNow() + BLOOD.PinTime)
	task.spawn(function()
		-- Slammed into place...
		for k = 1, 6 do
			if root.Parent then
				root.CFrame = start:Lerp(spot, k / 6)
			end
			task.wait()
		end
		fxEvent:FireAllClients("Quake", spot.Position, 0.5, 40)
		fxEvent:FireAllClients("Sever", spot.Position, Color3.fromRGB(120, 8, 14))
		-- ...and held there, bleeding
		local t0 = os.clock()
		while os.clock() - t0 < BLOOD.PinTime and root.Parent and hum.Health > 0 and not pinState.Release do
			task.wait(BLOOD.PinTick)
			Combat.Damage(target, BLOOD.PinTickDamage, player, { Kind = "Blood", NoCombo = true })
		end
		if root.Parent then
			root.Anchored = wasAnchored
			root.AssemblyLinearVelocity = Vector3.zero
		end
		if hum.Parent then
			hum.PlatformStand = false
		end
		target:SetAttribute("PinnedUntil", nil)
		pinned[target] = nil
	end)
	return pinState
end

-- One strike: the three tendrils (as one solid bundle) grow out from the
-- caster toward the target. Spells that hit the bundle hack a piece off: it
-- is knocked back and slows down; three hits sever it. If it arrives it
-- seizes and pins the target; hitting it while it holds them breaks the pin.
local function runStrike(player: Player, s: any, character: Model, root: BasePart, target: Model)
	s.Striking = true
	local color = s.Color
	fxEvent:FireAllClients("TendrilStrike", character, target, (chestOf(target) :: BasePart).Position, color)
	s.Token = StaffAnim.Play(character, StaffAnim.CastMove(character, "BloodStrike"), (chestOf(target) :: BasePart).Position)

	local box = Instance.new("Part")
	box.Name = "BloodTendril"
	box.Anchored = true
	box.CanCollide = false
	box.CanTouch = false
	box.CanQuery = true
	box.Transparency = 1
	box.Size = Vector3.new(2.4, 2.4, 1)
	box.Parent = ShieldService.Folder
	local strike = { Progress = 0, Speed = 1 / BLOOD.TravelTime, Hits = 0, Severed = false, Pin = nil :: any }
	ShieldService.RegisterTendril(box, player, function(pos: Vector3)
		if strike.Severed then
			return
		end
		strike.Hits += 1
		fxEvent:FireAllClients("TendrilCut", character, pos)
		Combat.Text(pos + Vector3.new(0, 1.5, 0), strike.Hits >= BLOOD.CutsToSever and "SEVERED" or "CUT", Color3.fromRGB(230, 70, 70))
		if strike.Pin then
			strike.Pin.Release = true -- the hold is broken
			strike.Severed = true
		elseif strike.Hits >= BLOOD.CutsToSever then
			strike.Severed = true
		else
			-- Hacked back and slowed
			strike.Progress = math.max(0, strike.Progress - BLOOD.CutKnockback)
			strike.Speed *= BLOOD.CutSlow
		end
	end)

	local last = os.clock()
	local lastSync = 0
	local grabbed = false
	while s.Active and not strike.Severed do
		task.wait(0.05)
		local now = os.clock()
		local dt = now - last
		last = now
		local tc = chestOf(target)
		if not tc or not isEnemy(player, target) or not root.Parent then
			break
		end
		local base = root.Position + Vector3.new(0, 1.2, 0)
		if not grabbed then
			strike.Progress = math.min(1, strike.Progress + strike.Speed * dt)
			if (tc.Position - base).Magnitude > BLOOD.Range * 1.4 then
				break -- they got away
			end
		end
		local tip = base:Lerp(tc.Position, strike.Progress)
		local len = (tip - base).Magnitude
		box.Size = Vector3.new(2.4, 2.4, math.max(1, len))
		box.CFrame = len > 0.1 and CFrame.lookAt(base:Lerp(tip, 0.5), tip) or CFrame.new(base)
		local overlaps = workspace:GetPartBoundsInBox(box.CFrame, box.Size)
		local shieldBlocked = false
		for _, part in ipairs(overlaps) do
			if ShieldService.GetShield(part) and ShieldService.OwnerOf(part) ~= player then
				ShieldService.Hit(part, BLOOD_SHIELD_POSTURE_DAMAGE, part.Position, 4, 1.2)
				fxEvent:FireAllClients("TendrilCut", character, part.Position)
				strike.Severed = true
				shieldBlocked = true
				break
			end
		end
		if shieldBlocked then break end
		if now - lastSync > 0.08 then
			lastSync = now
			fxEvent:FireAllClients("TendrilReach", character, strike.Progress)
		end
		if not grabbed and strike.Progress >= 1 then
			grabbed = true
			fxEvent:FireAllClients("TendrilGrab", character, tc.Position)
			Combat.Damage(target, BLOOD.StrikeDamage, player, { Kind = "Blood", Part = tc })
			local p = pin(player, character, target)
			if not p then
				break
			end
			strike.Pin = p
		end
		if grabbed and (not pinned[target] or (strike.Pin and strike.Pin.Release)) then
			break -- the pin ended (or was broken)
		end
	end
	box:Destroy()
	fxEvent:FireAllClients("TendrilRetract", character)
	if character.Parent and s.Active then
		s.Token = StaffAnim.Play(character, StaffAnim.CastMove(character, "BloodHold"))
	end
	s.Striking = false
	s.NextStrike = os.clock() + BLOOD.StrikeEvery * 0.5
end

local function bloodStop(player: Player)
	local s = blood[player]
	if not s then
		return
	end
	blood[player] = nil
	s.Active = false
	if s.Guard.Parent then
		s.Guard:Destroy()
	end
	fxEvent:FireAllClients("TendrilsOff", s.Character)
	StaffAnim.Stop(s.Character, s.Token)
	setCooldown(player, "BloodTendrils", BLOOD.Cooldown)
end

local function bloodStart(player: Player, character: Model, root: BasePart, aim: Vector3?)
	if blood[player] or not canCast(player, character, "BloodTendrils") then
		return
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum or not Combat.SpendMana(player, BLOOD.Mana, true) then
		return
	end
	SpellRegistry.Note(player, "BloodTendrils")
	local color = Elements.ForSpell(player, "BloodTendrils")

	-- The tendrils guard their caster: an invisible ball that soaks hits
	local guard = Instance.new("Model")
	guard.Name = "BloodGuard_" .. player.UserId
	local ball = Instance.new("Part")
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * BLOOD.GuardRadius * 2
	ball.Anchored = true
	ball.CanCollide = false
	ball.CanTouch = false
	ball.CanQuery = true
	ball.Transparency = 1
	ball.CFrame = root.CFrame
	ball.Parent = guard
	guard.Parent = ShieldService.Folder

	local s: BloodSession = {
		Character = character, Guard = guard, Ball = ball, Start = os.clock(), Active = true, Color = color,
		Token = StaffAnim.Play(character, StaffAnim.CastMove(character, "BloodHold"), aim),
	}
	blood[player] = s
	ShieldService.Register(guard, player, BLOOD.GuardHealth, function()
		bloodStop(player) -- torn apart
	end, "Blood")
	fxEvent:FireAllClients("TendrilsOn", character, color)

	task.spawn(function()
		local last = os.clock()
		local nextStrike = os.clock() + 0.35
		while s.Active do
			task.wait(0.1)
			local now = os.clock()
			local dt = now - last
			last = now
			if not character.Parent or not root.Parent or hum.Health <= 0 or now - s.Start > BLOOD.MaxTime then
				bloodStop(player)
				return
			end
			-- It runs on your blood and mana
			if not Combat.SpendMana(player, BLOOD.ManaPerSec * dt, false) then
				bloodStop(player)
				return
			end
			hum.Health = math.max(1, hum.Health - BLOOD.HpPerSec * dt)
			ball.CFrame = root.CFrame
			if not s.Striking and now >= math.max(nextStrike, s.NextStrike or 0) then
				local target = (isEnemy(player, s.Target) and not isPinnedTarget(s.Target) and s.Target)
					or nearestEnemy(player, root.Position, BLOOD.Range)
				local tc = target and chestOf(target :: Model)
				if tc and (tc.Position - root.Position).Magnitude <= BLOOD.Range and not pinned[target :: Model] then
					nextStrike = now + BLOOD.StrikeEvery
					-- All three tendrils strike together, slowly and solidly
					task.spawn(runStrike, player, s, character, root, target :: Model)
				end
			end
		end
	end)
	-- Keep the guard ball glued to the caster every frame
	local conn
	conn = RunService.Heartbeat:Connect(function()
		if not s.Active or not root.Parent then
			conn:Disconnect()
			return
		end
		ball.CFrame = root.CFrame
	end)
end

------------------------------------------------------------ input
arcanaEvent.OnServerEvent:Connect(function(player, spell, action, aim, suggested)
	local character = player.Character
	local root = rootOf(character)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then
		return
	end
	if typeof(aim) ~= "Vector3" or aim ~= aim then
		aim = root.Position + root.CFrame.LookVector * 40
	end
	if typeof(suggested) ~= "Instance" then
		suggested = nil
	end
	if spell == "IceSpears" and action == "Cast" then
		iceSpears(player, character, root, aim, suggested)
	elseif spell == "IceSpears" and action == "Aim" then
		if iceAims[player] then
			iceAims[player] = aim -- steering the wave
		end
	elseif spell == "Cutting" then
		if action == "Start" then
			cutStart(player, character, aim)
		elseif action == "Aim" then
			StaffAnim.SetAim(character, aim)
		elseif action == "Release" then
			cutRelease(player, character, root, aim)
		end
	elseif spell == "SteelPetals" then
		if action == "Cast" then
			steelPetals(player, character, root, aim, suggested)
		elseif action == "Start" then
			petalStart(player, character, aim)
		elseif action == "Aim" then
			StaffAnim.SetAim(character, aim)
		elseif action == "Release" then
			petalRelease(player, character, root, aim, suggested)
		end
	elseif spell == "BloodTendrils" then
		if action == "Start" then
			bloodStart(player, character, root, aim)
		elseif action == "Aim" then
			local s = blood[player]
			if s then
				s.Target = suggested
				StaffAnim.SetAim(character, aim)
			end
		elseif action == "Release" then
			bloodStop(player)
		end
	end
end)

Players.PlayerRemoving:Connect(function(player)
	bloodStop(player)
	if player.Character then
		Combat.SetCastSlow(player.Character, "CuttingCharge", false)
		Combat.SetCastSlow(player.Character, "PetalCharge", false)
	end
	cuts[player] = nil
	petalCharges[player] = nil
	readyAt[player] = nil
end)

