-- Earth Golem (V) - creator-exclusive spell.
--
-- The caster raises their staff and points at the ground in front of them.
-- A magic circle opens there, the earth cracks, and a golem made of whatever
-- that ground is made of (its material and color) drags itself up out of it.
-- The golem fights for its summoner: it punches enemies up close, slams the
-- ground when they crowd it, and hurls boulders at anyone further away. It
-- never hurts its summoner, and the summoner's spells pass through it.
--
-- Only players with the "ExclusiveSpells" attribute (the creator tier, see
-- Tiers.luau) can cast it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local fxEvent = ShieldService.FXEvent

local golemEvent = ReplicatedStorage:FindFirstChild("GolemEv")
if not golemEvent then
	golemEvent = Instance.new("RemoteEvent")
	golemEvent.Name = "GolemEv"
	golemEvent.Parent = ReplicatedStorage
end

local TAG = "Golem"
local MANA_COST = 120
local COOLDOWN = 20
local LIFETIME = 45
local HEALTH_MULT = 5 -- golem health = 5x its summoner's max health
local WALK_SPEED = 14
local SUMMON_DISTANCE = 11 -- studs in front of the caster
local CIRCLE_SIZE = 17
local CIRCLE_TIME = 1.0 -- circle opens, then the golem starts rising
local RISE_TIME = 1.5
local AGGRO_RANGE = 70
local LEASH = 45 -- won't chase enemies further than this from its summoner
-- Attacks (before the summoner's damage multiplier)
local PUNCH = { Range = 9, Damage = 14, Cooldown = 1.3 }
local SLAM = { Range = 14, Radius = 13, Damage = 18, Cooldown = 6, Stun = 0.6 }
local THROW = { Min = 16, Max = 75, Damage = 12, Cooldown = 3.5 }

local ROLLOFF_MIN, ROLLOFF_MAX = 40, 800
local SOUNDS = {
	Rumble = { "rbxassetid://2101148", 0.9, 0.45 }, -- the place's "Boom", slowed into a rumble
	Punch = { "rbxassetid://5540424854", 0.8, 0.7 },
	Slam = { "rbxassetid://2101148", 1, 0.7 },
	Throw = { "rbxassetid://9120769331", 0.6, 0.9 },
}

-- Ground that would look odd as a body gets a stone finish (keeps its color)
local ODD_MATERIALS = {
	[Enum.Material.Neon] = true, [Enum.Material.ForceField] = true, [Enum.Material.Glass] = true,
	[Enum.Material.Water] = true, [Enum.Material.Air] = true,
}

local golems: { [Player]: any } = {}
local readyAt: { [Player]: number } = {}

------------------------------------------------------------ helpers
local function sound(kind: string, parent: Instance)
	local s = SOUNDS[kind]
	local snd = Instance.new("Sound")
	snd.SoundId = s[1]
	snd.Volume = s[2]
	snd.PlaybackSpeed = s[3]
	snd.RollOffMode = Enum.RollOffMode.InverseTapered
	snd.RollOffMinDistance = ROLLOFF_MIN
	snd.RollOffMaxDistance = ROLLOFF_MAX
	snd.Parent = parent
	snd:Play()
	Debris:AddItem(snd, 4)
end

local function rootOf(model: Instance?): BasePart?
	local r = model and model:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end

local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))

local function magicColor(player: Player): Color3
	return Elements.ForSpell(player, "Golem")
end

local function characterIgnore(extra: { Instance }?): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX"), ShieldService.Folder }
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(ignore, m)
		end
	end
	for _, i in ipairs(extra or {}) do
		table.insert(ignore, i)
	end
	params.FilterDescendantsInstances = ignore
	return params
end

-- The ground in front of the caster: where, and what it's made of.
local function groundInFront(root: BasePart): (Vector3, Enum.Material, Color3)
	local look = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
	look = look.Magnitude > 0.01 and look.Unit or Vector3.zAxis
	local params = characterIgnore()
	for _, dist in ipairs({ SUMMON_DISTANCE, SUMMON_DISTANCE * 0.6, 4 }) do
		local from = root.Position + look * dist + Vector3.new(0, 8, 0)
		local hit = workspace:Raycast(from, Vector3.new(0, -40, 0), params)
		if hit then
			local material = hit.Material
			local color = hit.Instance.Color
			if hit.Instance == workspace.Terrain then
				color = workspace.Terrain:GetMaterialColor(material)
			end
			if ODD_MATERIALS[material] then
				material = Enum.Material.Slate
			end
			return hit.Position, material, color
		end
	end
	return root.Position + look * SUMMON_DISTANCE - Vector3.new(0, 3, 0), Enum.Material.Slate, Color3.fromRGB(110, 105, 100)
end

local function niceName(material: Enum.Material): string
	-- "CorrodedMetal" -> "Corroded Metal"
	return (material.Name:gsub("(%l)(%u)", "%1 %2"))
end

local GolemBody = require(script.Parent:WaitForChild("GolemBody"))

------------------------------------------------------------ golem
local function dismiss(player: Player, quiet: boolean?)
	local g = golems[player]
	-- Stray golems of this player (e.g. one whose summon was interrupted)
	for _, m in ipairs(CollectionService:GetTagged(TAG)) do
		if m:GetAttribute("GolemOwner") == player.UserId and not (g and m == g.Model) then
			m:Destroy()
		end
	end
	if not g then
		return
	end
	golems[player] = nil
	g.Active = false
	for _, c in ipairs(g.Conns) do
		c:Disconnect()
	end
	g.Caster.Parent = nil
	local model = g.Model
	if not model.Parent then
		return
	end
	-- Crumble back into rubble
	local center = g.Root.Position
	if not quiet then
		SpellFX.Smoke(center, g.Color, 18)
		SpellFX.Burst(center, g.Color, 30, 18, 1)
		sound("Rumble", g.Root)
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
			d.CanCollide = d.Name ~= "HumanoidRootPart"
			d.Massless = false
			d.AssemblyLinearVelocity = Vector3.new(math.random(-12, 12), math.random(4, 14), math.random(-12, 12))
			TweenService:Create(d, TweenInfo.new(1.6, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		elseif d:IsA("Light") then
			d.Enabled = false
		end
	end
	local hum = model:FindFirstChildOfClass("Humanoid")
	if hum then
		hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	end
	Debris:AddItem(model, 1.8)
end

local function enemiesNear(g, pos: Vector3, radius: number): { Model }
	local found = {}
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m ~= g.Model and m ~= g.Owner.Character
			and m:GetAttribute("IsElementalMage") ~= true and m:GetAttribute("IsClone") ~= true
			and not Combat.IsFriendly(m, g.Caster) then
			local r = rootOf(m)
			local h = m:FindFirstChildOfClass("Humanoid")
			if r and h and h.Health > 0 and (r.Position - pos).Magnitude <= radius then
				table.insert(found, m)
			end
		end
	end
	return found
end

-- Closest enemy to the golem that isn't too far from its summoner.
local function pickTarget(g): (Model?, BasePart?)
	local ownerRoot = rootOf(g.Owner.Character)
	local best, bestRoot, bestDist = nil, nil, AGGRO_RANGE
	for _, m in ipairs(enemiesNear(g, g.Root.Position, AGGRO_RANGE)) do
		local r = rootOf(m) :: BasePart
		local d = (r.Position - g.Root.Position).Magnitude
		if d < bestDist and (not ownerRoot or (r.Position - ownerRoot.Position).Magnitude <= LEASH + 20) then
			best, bestRoot, bestDist = m, r, d
		end
	end
	return best, bestRoot
end

local function tweenJoint(j: CFrameValue, c0: CFrame, t: number, style: Enum.EasingStyle?)
	TweenService:Create(j, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = c0 }):Play()
end

local function shove(m: Model, from: Vector3, power: number)
	local r = rootOf(m)
	if not r then
		return
	end
	local flat = Vector3.new(r.Position.X - from.X, 0, r.Position.Z - from.Z)
	local dir = flat.Magnitude > 0.1 and flat.Unit or Vector3.zAxis
	local att = Instance.new("Attachment")
	att.Parent = r
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.MaxForce = 6e4
	lv.VectorVelocity = dir * power + Vector3.new(0, power * 0.45, 0)
	lv.Parent = r
	Debris:AddItem(att, 0.22)
	Debris:AddItem(lv, 0.22)
end

local function punch(g, target: Model)
	local j = g.Joints.RightShoulder
	local base = g.Base.RightShoulder
	-- Wind back, then swing through
	tweenJoint(j, base * CFrame.Angles(math.rad(-45), 0, math.rad(-10)), 0.3)
	task.wait(0.32)
	if not g.Active then
		return
	end
	tweenJoint(j, base * CFrame.Angles(math.rad(95), 0, 0), 0.12, Enum.EasingStyle.Back)
	task.wait(0.1)
	local tr = rootOf(target)
	if tr and (tr.Position - g.Root.Position).Magnitude <= PUNCH.Range + 2 then
		Combat.Damage(target, PUNCH.Damage, g.Caster, { Kind = "Earth" })
		shove(target, g.Root.Position, 55)
		local fist = g.Root.Position + g.Root.CFrame.LookVector * 4
		SpellFX.Burst(fist, g.Color, 20, 18, 0.8)
		SpellFX.Flash(fist, g.Glow, 4, 0.2)
		sound("Punch", g.Root)
	end
	task.wait(0.35)
	tweenJoint(j, base, 0.35)
	task.wait(0.3)
end

local function slam(g)
	local ls, rs = g.Joints.LeftShoulder, g.Joints.RightShoulder
	local lb, rb = g.Base.LeftShoulder, g.Base.RightShoulder
	-- Both fists overhead...
	tweenJoint(ls, lb * CFrame.Angles(math.rad(170), 0, math.rad(15)), 0.45)
	tweenJoint(rs, rb * CFrame.Angles(math.rad(170), 0, math.rad(-15)), 0.45)
	local feet = g.Root.Position - Vector3.new(0, 5, 0)
	fxEvent:FireAllClients("Circle", CFrame.lookAt(feet + Vector3.new(0, 0.3, 0), feet + Vector3.new(0, 10, 0)), g.Glow, SLAM.Radius * 2, 0.9, "Spirit", 0.55, true)
	task.wait(0.55)
	if not g.Active then
		return
	end
	-- ...and down into the ground
	tweenJoint(ls, lb * CFrame.Angles(math.rad(50), 0, 0), 0.12, Enum.EasingStyle.Back)
	tweenJoint(rs, rb * CFrame.Angles(math.rad(50), 0, 0), 0.12, Enum.EasingStyle.Back)
	task.wait(0.12)
	local front = g.Root.Position + g.Root.CFrame.LookVector * 3
	local ground = Vector3.new(front.X, feet.Y, front.Z)
	fxEvent:FireAllClients("Template", "GroundCrack", CFrame.new(ground), 1.2, 1.5, g.Glow)
	SpellFX.Ring(CFrame.lookAt(ground, ground + Vector3.yAxis), g.Color, SLAM.Radius * 2.2, 0.5)
	SpellFX.Smoke(ground, g.Color, 16)
	SpellFX.Burst(ground, g.Color, 40, 26, 1)
	sound("Slam", g.Root)
	for _, m in ipairs(enemiesNear(g, ground, SLAM.Radius)) do
		Combat.Damage(m, SLAM.Damage, g.Caster, { Kind = "Earth" })
		Combat.Stun(m, SLAM.Stun)
		shove(m, ground, 40)
	end
	task.wait(0.5)
	tweenJoint(ls, lb, 0.4)
	tweenJoint(rs, rb, 0.4)
	task.wait(0.35)
end

local function throw(g, target: Model, targetRoot: BasePart)
	local j = g.Joints.RightShoulder
	local base = g.Base.RightShoulder
	-- Rip a boulder up and heave it overarm
	tweenJoint(j, base * CFrame.Angles(math.rad(160), 0, 0), 0.4)
	SpellFX.Burst(g.Root.Position - Vector3.new(0, 4.5, 0) + g.Root.CFrame.RightVector * 3, g.Color, 18, 14, 0.9)
	task.wait(0.45)
	if not g.Active or not targetRoot.Parent then
		tweenJoint(j, base, 0.3)
		return
	end
	tweenJoint(j, base * CFrame.Angles(math.rad(40), 0, 0), 0.15, Enum.EasingStyle.Back)
	local origin = g.Root.Position + Vector3.new(0, 5, 0) + g.Root.CFrame.LookVector * 2
	SpellRegistry.Cast("RawBolt", g.Caster, origin, (targetRoot.Position - origin).Unit, g.Color, {
		Scale = 1.6, Damage = THROW.Damage, Burn = false, Kind = "Earth", SpeedScale = 0.75,
		Target = target, TurnRate = 1.6, IgnoreExtra = { g.Model, g.Owner.Character },
	})
	sound("Throw", g.Root)
	task.wait(0.4)
	tweenJoint(j, base, 0.35)
	task.wait(0.25)
end

local function summon(player: any)
	local character = player.Character
	local root = rootOf(character)
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then
		return
	end
	local isMage = character:GetAttribute("IsElementalMage") == true
	if not isMage and (player:GetAttribute("ExclusiveSpells") ~= true or not Loadout.Has(player, "Golem")) then
		return -- creator only, and it has to be in the spell loadout
	end
	if character:GetAttribute("InClash") or character:GetAttribute("IsFlying") == true then
		return
	end
	if os.clock() < (readyAt[player] or 0) then
		return
	end
	if not Staff.RequireEquipped(player, character) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, true) then
		return
	end
	readyAt[player] = os.clock() + COOLDOWN
	SpellRegistry.Note(player, "Golem")
	dismiss(player) -- one golem at a time

	local glow = magicColor(player)
	local ground, material, color = groundInFront(root)

	-- Point at the ground; the circle opens there
	local token = StaffAnim.Play(character, "GolemSummon", ground)
	SpellFX.StaffGlow(character, 6, CIRCLE_TIME + RISE_TIME)
	local circleCF = CFrame.lookAt(ground + Vector3.new(0, 0.15, 0), ground + Vector3.new(0, 10, 0))
	fxEvent:FireAllClients("Circle", circleCF, glow, CIRCLE_SIZE, CIRCLE_TIME + RISE_TIME + 0.6, "Spirit", CIRCLE_TIME)
	fxEvent:FireAllClients("Circle", circleCF * CFrame.new(0, 0, -0.1), glow, CIRCLE_SIZE * 0.55, CIRCLE_TIME + RISE_TIME + 0.4, "Beam", CIRCLE_TIME * 0.8, true)
	task.wait(CIRCLE_TIME)
	if not character.Parent or hum.Health <= 0 then
		StaffAnim.Stop(character, token)
		return
	end

	-- The earth cracks open
	fxEvent:FireAllClients("Template", "GroundCrack", CFrame.new(ground), RISE_TIME + 0.8, 1.8, glow)
	SpellFX.Flash(ground + Vector3.new(0, 1, 0), glow, 10, 0.4)
	SpellFX.Smoke(ground, color, 20)

	local body = GolemBody.Build(material, color, glow, hum.MaxHealth * HEALTH_MULT)
	local model, gRoot, gHum, joints, core = body.Model, body.Root, body.Humanoid, body.Joints, body.Core
	gHum.WalkSpeed = WALK_SPEED
	local name = niceName(material) .. " Golem"
	model.Name = name
	gHum.DisplayName = name
	model:SetAttribute("GolemOwner", player.UserId)
	model:SetAttribute("MagicColor", glow)
	model:SetAttribute("DamageMult", player:GetAttribute("DamageMult") or 1)
	CollectionService:AddTag(model, TAG)

	local flat = Vector3.new(ground.X - root.Position.X, 0, ground.Z - root.Position.Z)
	local facing = flat.Magnitude > 0.1 and flat.Unit or Vector3.zAxis
	local standCF = CFrame.lookAt(ground + Vector3.new(0, 5.1, 0), ground + Vector3.new(0, 5.1, 0) + facing)
	local startCF = standCF - Vector3.new(0, 11, 0)
	gRoot.Anchored = true
	model:PivotTo(startCF)
	-- Arms reaching up as it claws its way out
	local base = {}
	for k, j in pairs(joints) do
		base[k] = j.Value
	end
	joints.LeftShoulder.Value = base.LeftShoulder * CFrame.Angles(math.rad(150), 0, math.rad(20))
	joints.RightShoulder.Value = base.RightShoulder * CFrame.Angles(math.rad(150), 0, math.rad(-20))
	model.Parent = workspace

	-- Rise out of the ground, shaking
	sound("Rumble", gRoot)
	local t0 = os.clock()
	local nextDust = 0
	while true do
		local a = math.clamp((os.clock() - t0) / RISE_TIME, 0, 1)
		local e = 1 - (1 - a) ^ 2
		local jitter = Vector3.new(math.random() - 0.5, 0, math.random() - 0.5) * 0.35 * (1 - a)
		model:PivotTo(startCF:Lerp(standCF, e) + jitter)
		if os.clock() >= nextDust then
			nextDust = os.clock() + 0.2
			SpellFX.Burst(ground + Vector3.new(0, 0.5, 0), color, 14, 16, 1.1)
		end
		if a >= 1 then
			break
		end
		task.wait()
	end
	tweenJoint(joints.LeftShoulder, base.LeftShoulder, 0.5)
	tweenJoint(joints.RightShoulder, base.RightShoulder, 0.5)
	SpellFX.Ring(CFrame.lookAt(ground, ground + Vector3.yAxis), color, 18, 0.5)
	SpellFX.Flash(core.Position, glow, 6, 0.3)
	StaffAnim.Stop(character, token)
	if not model.Parent then
		return
	end
	gRoot.Anchored = false
	pcall(function()
		gRoot:SetNetworkOwner(nil)
	end)

	-- Faces where it's going or what it's fighting
	local att = Instance.new("Attachment")
	att.Parent = gRoot
	local align = Instance.new("AlignOrientation")
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = att
	align.Responsiveness = 10
	align.MaxTorque = 1e7
	align.CFrame = standCF.Rotation
	align.Parent = gRoot

	local g = {
		Owner = player,
		Model = model,
		Root = gRoot,
		Humanoid = gHum,
		Joints = joints,
		Base = base,
		Color = color,
		Glow = glow,
		Caster = SpellRegistry.NewCaster(model, name),
		Active = true,
		Busy = false,
		Conns = {},
		Born = os.clock(),
		Ready = { Punch = 0, Slam = os.clock() + 2, Throw = os.clock() + 1 },
	}
	golems[player] = g

	table.insert(g.Conns, gHum.Died:Connect(function()
		dismiss(player)
	end))
	table.insert(g.Conns, hum.Died:Connect(function()
		dismiss(player)
	end))

	-- Heavy walk: legs and arms swing with its speed
	local walkClock = 0
	table.insert(g.Conns, RunService.Heartbeat:Connect(function(dt)
		if not g.Active then
			return
		end
		local v = gRoot.AssemblyLinearVelocity
		local speed = Vector3.new(v.X, 0, v.Z).Magnitude
		walkClock += dt * math.clamp(speed / 3, 0, 5)
		local swing = math.sin(walkClock) * math.clamp(speed / WALK_SPEED, 0, 1) * math.rad(28)
		joints.LeftHip.Value = base.LeftHip * CFrame.Angles(swing, 0, 0)
		joints.RightHip.Value = base.RightHip * CFrame.Angles(-swing, 0, 0)
		if not g.Busy then
			joints.LeftShoulder.Value = base.LeftShoulder * CFrame.Angles(-swing * 0.6, 0, 0)
			joints.RightShoulder.Value = base.RightShoulder * CFrame.Angles(swing * 0.6, 0, 0)
		end
	end))

	-- Brain
	task.spawn(function()
		while g.Active and model.Parent do
			if os.clock() - g.Born > LIFETIME then
				dismiss(player)
				break
			end
			local ownerRoot = rootOf(player.Character)
			if not ownerRoot then
				dismiss(player)
				break
			end
			local target, targetRoot = pickTarget(g)
			local focus = targetRoot and targetRoot.Position or ownerRoot.Position
			local flatTo = Vector3.new(focus.X - gRoot.Position.X, 0, focus.Z - gRoot.Position.Z)
			if flatTo.Magnitude > 0.5 then
				align.CFrame = CFrame.lookAt(Vector3.zero, flatTo.Unit)
			end
			-- Fell behind? Burst out of the ground next to its summoner.
			if (ownerRoot.Position - gRoot.Position).Magnitude > 140 then
				model:PivotTo(CFrame.new(ownerRoot.Position + ownerRoot.CFrame.RightVector * 8 + Vector3.new(0, 3, 0)))
			end
			if target and targetRoot then
				local dist = flatTo.Magnitude
				local now = os.clock()
				if not g.Busy then
					local action
					if dist <= SLAM.Range and now >= g.Ready.Slam and #enemiesNear(g, gRoot.Position, SLAM.Radius) >= 2 then
						action = "Slam"
					elseif dist <= PUNCH.Range and now >= g.Ready.Punch then
						action = "Punch"
					elseif dist <= SLAM.Range and now >= g.Ready.Slam and math.random() < 0.25 then
						action = "Slam"
					elseif dist >= THROW.Min and dist <= THROW.Max and now >= g.Ready.Throw then
						action = "Throw"
					end
					if action then
						g.Busy = true
						gHum:MoveTo(gRoot.Position)
						task.spawn(function()
							local ok, err = pcall(function()
								if action == "Punch" then
									g.Ready.Punch = os.clock() + PUNCH.Cooldown
									punch(g, target)
								elseif action == "Slam" then
									g.Ready.Slam = os.clock() + SLAM.Cooldown
									slam(g)
								else
									g.Ready.Throw = os.clock() + THROW.Cooldown
									throw(g, target, targetRoot)
								end
							end)
							if not ok then
								warn("[Golem]", err)
							end
							g.Busy = false
						end)
					elseif dist > PUNCH.Range - 2 then
						gHum:MoveTo(targetRoot.Position - flatTo.Unit * (PUNCH.Range - 3))
					end
				end
			else
				-- No enemies: lumber along behind its summoner
				local toOwner = Vector3.new(ownerRoot.Position.X - gRoot.Position.X, 0, ownerRoot.Position.Z - gRoot.Position.Z)
				if toOwner.Magnitude > 12 then
					gHum:MoveTo(ownerRoot.Position - toOwner.Unit * 8)
				else
					gHum:MoveTo(gRoot.Position)
				end
			end
			task.wait(0.25)
		end
	end)
end

-- Only one summon at a time per player, so there is never more than one golem
local summoning: { [Player]: boolean } = {}
local function summonOnce(player: any)
	if summoning[player] then
		return
	end
	summoning[player] = true
	local ok, err = pcall(summon, player)
	summoning[player] = nil
	if not ok then
		warn("[Golem]", err)
	end
end

golemEvent.OnServerEvent:Connect(function(player, action)
	if action == "Summon" then
		summonOnce(player)
	elseif action == "Dismiss" then
		dismiss(player)
	end
end)
SpellRegistry.Register("Golem", function(caster)
	if (typeof(caster) == "Instance" and caster:IsA("Player")) or (type(caster) == "table" and caster.Character) then
		summonOnce(caster)
	end
end)

Players.PlayerRemoving:Connect(function(player)
	dismiss(player, true)
	readyAt[player] = nil
end)
