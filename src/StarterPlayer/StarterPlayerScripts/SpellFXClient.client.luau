-- Client-side spell visuals driven by the server's SpellFXEv:
--   Bolt / BoltHit / Muzzle   magic bolts (drawn locally, no replicated parts)
--   Zoltraak                  the tap-R piercing beam
--   Circle                    barrage magic circles
--   ShieldHit / ShieldBreak   hexagon shield ripples and shattering
-- Shields are drawn for every character with the "ShieldUp" attribute,
-- including NPC casters tagged "StaffCaster" (the mirror clone).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Debris = game:GetService("Debris")

local CastCircleFX = require(ReplicatedStorage:WaitForChild("CastCircleFX"))
local ShieldFX = require(ReplicatedStorage:WaitForChild("ShieldFX"))
local ShieldShape = require(ReplicatedStorage:WaitForChild("ShieldShape"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local ClientFX = require(ReplicatedStorage:WaitForChild("ClientFX"))
local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local IceShape = require(ReplicatedStorage:WaitForChild("IceShape"))
local PetalShape = require(ReplicatedStorage:WaitForChild("PetalShape"))
local spellFxEvent = ReplicatedStorage:WaitForChild("SpellFXEv")

local localPlayer = Players.LocalPlayer

-- Swap these for your own sounds if you like (Roblox only plays audio that is
-- public or owned by you / Roblox).
local SOUNDS = {
	BoltCast = { Id = "rbxasset://sounds/swoosh.wav", Volume = 0.5, Speed = 1.6 },
	-- Barrage shots: a bright crystal chime (cut short), and the impact sound
	-- from the place's own "vfx pack"
	BarrageCast = { Id = "rbxassetid://9116394545", Volume = 0.3, Speed = 1.7, Life = 0.35 }, -- "Magic Glows Soft Clusters Of Chiming Hits 1"
	BarrageHit = { Id = "rbxassetid://5540424854", Volume = 0.22, Speed = 1.35, Life = 0.5 }, -- vfx pack > Explosion > Hit > Impact
	-- Beam volley shots, clash and telekinesis
	VolleyShot = { Id = "rbxassetid://9116231442", Volume = 0.3, Speed = 2.1, Life = 0.35 }, -- "Laser Cannon 207", fast
	ClashLoop = { Id = "rbxassetid://133964855452065", Volume = 0.6, Speed = 0.85 }, -- "Laser Beam Loop V3"
	ClashEnd = { Id = "rbxassetid://9057675920", Volume = 0.8, Speed = 0.8 }, -- "Laser Explosion"
	RockRip = { Id = "rbxassetid://2101148", Volume = 0.25, Speed = 1.6, Life = 0.5 }, -- "Boom" from the place
	RockThrow = { Id = "rbxassetid://9120769331", Volume = 0.5, Speed = 1.4, Life = 1 }, -- "Wind Whoosh Sonic Boom"
	RockHit = { Id = "rbxassetid://5540424854", Volume = 0.3, Speed = 0.9, Life = 0.6 },
	BoltHit = { Id = "rbxassetid://2248511", Volume = 0.3, Speed = 1.7 },
	Zoltraak = { Id = "rbxassetid://9116231442", Volume = 0.8, Speed = 1.35 }, -- "Laser Cannon 207"
	ZoltraakImpact = { Id = "rbxassetid://9057675920", Volume = 0.55, Speed = 1.1 }, -- "Laser Explosion"
}
local lastPlayed: { [string]: number } = {}
local MIN_GAP = { BarrageCast = 0.08, BarrageHit = 0.08, VolleyShot = 0.1, RockRip = 0.12, RockHit = 0.08 } -- keep rapid casts from stacking

local function play(kind: string, pos: Vector3, scale: number?, mine: boolean?)
	local gap = MIN_GAP[kind]
	if gap then
		local now = os.clock()
		if now - (lastPlayed[kind] or 0) < gap then
			return
		end
		lastPlayed[kind] = now
	end
	local s = SOUNDS[kind]
	if s then
		ClientFX.Sound(s.Id, pos, s.Volume * (scale or 1), s.Speed, s.Life, mine)
	end
end

local function colorOf(character: Instance?): Color3
	if character then
		local c = character:GetAttribute("MagicColor")
		if typeof(c) == "Color3" then
			return c
		end
		local player = Players:GetPlayerFromCharacter(character)
		c = player and player:GetAttribute("MagicColor")
		if typeof(c) == "Color3" then
			return c
		end
	end
	return Color3.fromRGB(0, 170, 255)
end

local function shakeIfNear(pos: Vector3, amount: number, radius: number)
	local camera = workspace.CurrentCamera
	if camera then
		local d = (camera.CFrame.Position - pos).Magnitude
		if d < radius then
			StaffAnim.AddShake(amount * (1 - d / radius))
		end
	end
end

------------------------------------------------------------ elements
-- Extra impact effects so each element reads at a glance.
local function shards(pos: Vector3, normal: Vector3, color: Color3, material: Enum.Material, count: number, size: number)
	for _ = 1, count do
		local p = ClientFX.Part({
			Color = color,
			Material = material,
			Size = Vector3.new(size * 0.4, size * 0.4, size) * (0.6 + math.random() * 0.8),
			Transparency = 0.1,
		})
		p.CFrame = CFrame.new(pos) * CFrame.Angles(math.random() * 6.3, math.random() * 6.3, 0)
		p.Parent = ClientFX.Folder()
		local dir = (normal + Vector3.new(math.random() - 0.5, math.random(), math.random() - 0.5)).Unit
		ClientFX.Tween(p, 0.5, {
			CFrame = p.CFrame + dir * (4 + math.random() * 5) - Vector3.new(0, 1.5, 0),
			Transparency = 1,
		})
		Debris:AddItem(p, 0.55)
	end
end

-- Ice hitting something: it shatters into glittering splinters, a ring of
-- frost spreads out and jagged crystals burst from the spot for a moment.
local function iceBurst(pos: Vector3, normal: Vector3, color: Color3, scale: number)
	-- Your ice explosion (SpellModels "IceExplosion") replaces everything below
	local played, hadSound = ClientFX.EmitModel("IceExplosion", CFrame.lookAt(pos, pos + normal), scale)
	if played then
		if not hadSound then
			ClientFX.Sound(IceShape.SHATTER_SOUND, pos, 0.5, 1.15 + math.random() * 0.15, 1)
			ClientFX.Sound(IceShape.CRACKLE_SOUND, pos, 0.45, 1.3, 1.1)
		end
		return
	end
	-- Built-in version: a sharp shatter over deep cracking ice...
	ClientFX.Sound(IceShape.SHATTER_SOUND, pos, 0.5, 1.15 + math.random() * 0.15, 1)
	ClientFX.Sound(IceShape.CRACKLE_SOUND, pos, 0.45, 1.3, 1.1)
	local usedModels = false
	do
		-- ...a breaking shell and a shockwave of specks, tinted ice-blue
		usedModels = ClientFX.EmitModel("ForceField-Break-01", CFrame.new(pos), 1.1 * scale, color)
		usedModels = ClientFX.EmitModel("Shield-Break-01", CFrame.lookAt(pos, pos + normal), 0.9 * scale, color, 12) or usedModels
	end
	if not usedModels then
		ClientFX.Flash(pos, Color3.fromRGB(220, 245, 255), 3 * scale, 0.15)
		ClientFX.Puff(pos, Color3.fromRGB(235, 248, 255), 8, 1.4 * scale)
		ClientFX.Sparks(pos, Color3.fromRGB(220, 245, 255), math.floor(16 * scale), 24)
	end
	-- Flying splinters
	for _ = 1, math.floor(8 * scale) do
		local shard = IceShape.Icicle(color, (0.6 + math.random() * 0.8) * scale)
		local dir = (normal + Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5) * 1.6).Unit
		shard:PivotTo(CFrame.lookAt(pos, pos + dir))
		shard.Parent = ClientFX.Folder()
		local root = shard.PrimaryPart :: BasePart
		local goal = root.CFrame + dir * (3 + math.random() * 4) - Vector3.new(0, 1.2, 0)
		ClientFX.Tween(root, 0.45, { CFrame = goal * CFrame.Angles(math.random() * 4, math.random() * 4, 0) })
		task.delay(0.3, function()
			for _, p in ipairs(shard:GetChildren()) do
				if p:IsA("BasePart") then
					ClientFX.Tween(p, 0.2, { Transparency = 1 })
				end
			end
		end)
		Debris:AddItem(shard, 0.55)
	end
	-- Frost ring on the surface
	local ring = ClientFX.Part({ Shape = Enum.PartType.Cylinder, Color = Color3.fromRGB(200, 240, 255), Material = Enum.Material.Ice,
		Transparency = 0.25, Size = Vector3.new(0.15, 1, 1) })
	ring.CFrame = CFrame.lookAt(pos, pos + normal) * CFrame.Angles(0, math.rad(90), 0)
	ring.Parent = ClientFX.Folder()
	ClientFX.Tween(ring, 0.5, { Size = Vector3.new(0.15, 7 * scale, 7 * scale), Transparency = 1 })
	Debris:AddItem(ring, 0.55)
	-- Jagged crystals jutting out of the impact, then melting away
	for _ = 1, 4 do
		local dir = (normal + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 1.1).Unit
		local spikeLength = (2 + math.random() * 1.5) * scale
		local spike = IceShape.Icicle(color, spikeLength)
		spike:PivotTo(CFrame.lookAt(pos, pos + dir))
		spike:ScaleTo(0.05)
		spike.Parent = ClientFX.Folder()
		task.spawn(function()
			local t0 = os.clock()
			while os.clock() - t0 < 1.3 and spike.Parent do
				local t = os.clock() - t0
				local s = t < 0.12 and (t / 0.12) or (t > 1 and math.max(0.05, 1 - (t - 1) / 0.3) or 1)
				spike:ScaleTo(math.max(0.05, s))
				-- Keep the base planted at the impact point
				spike:PivotTo(CFrame.lookAt(pos, pos + dir) * CFrame.new(0, 0, -spikeLength * 0.45 * math.max(0.05, s)))
				task.wait()
			end
			spike:Destroy()
		end)
	end
end

local function elementAccent(element: string?, pos: Vector3, normal: Vector3, color: Color3, scale: number)
	local n = normal.Magnitude > 0.1 and normal.Unit or Vector3.yAxis
	if element == "Fire" then
		-- Your Fire Vfx model at the impact, tinted to the bolt's color; the
		-- sparks are the fallback when the model isn't in the place
		local used = ClientFX.EmitModel("Fire Vfx", CFrame.lookAt(pos, pos + n), 2.6 * scale, color)
		if not used then
			ClientFX.Sparks(pos, Color3.fromRGB(255, 180, 60), math.floor(14 * scale), 22)
			ClientFX.Puff(pos, Color3.fromRGB(70, 50, 40), 4, 1.2 * scale)
		end
	elseif element == "Water" then
		-- Droplets fly out and fall, plus your "water vfx" bubbles if you have them
		ClientFX.Droplets(pos, color, math.floor(20 * scale + 4), 16, scale)
		local used = ClientFX.EmitModel("water vfx", CFrame.lookAt(pos, pos + n), 0.8 * scale, nil, 10)
		if not used then
			ClientFX.Ring(CFrame.lookAt(pos, pos + n), color, 6 * scale, 0.35)
			ClientFX.Puff(pos, color, 6, 1 * scale)
			shards(pos, n, color, Enum.Material.Glass, 5, 0.5 * scale)
		end
	elseif element == "Lightning" then
		ClientFX.PlayTemplate("LightningImpact", CFrame.new(pos), 0.25, 0.6 * scale, color)
	elseif element == "Earth" then
		ClientFX.Puff(pos, Color3.fromRGB(120, 96, 70), 10, 1.8 * scale)
		shards(pos, n, Color3.fromRGB(110, 100, 90), Enum.Material.Slate, math.floor(5 * scale), 0.9 * scale)
		if scale >= 1.4 then
			ClientFX.PlayTemplate("GroundCrack", CFrame.new(pos), 0.8, scale * 0.5, color)
			shakeIfNear(pos, 0.5, 50)
		end
	elseif element == "Ice" then
		iceBurst(pos, n, color, scale)
	elseif element == "Steel" then
		ClientFX.Sparks(pos, Color3.fromRGB(255, 230, 190), math.floor(20 * scale), 34)
		ClientFX.Flash(pos, Color3.new(1, 1, 1), 2.5 * scale, 0.12)
	elseif element == "Blood" then
		ClientFX.Puff(pos, color, 7, 0.9 * scale)
		shards(pos, n, color, Enum.Material.Glass, 6, 0.35 * scale)
	elseif element == "Wind" then
		ClientFX.Ring(CFrame.lookAt(pos, pos + n), color, 7 * scale, 0.25)
	end
end

-- Bolts of some elements aren't balls of light: ice spears, steel blades,
-- thrown boulders.
local function shapeBolt(b: any, element: string?, color: Color3, scale: number)
	if element == "Water" then
		-- A glassy blob of water with bubbles churning inside and droplets
		-- trailing off the back
		b.Glow.Transparency = 1
		b.Shell.Transparency = 1
		b.Ring.Transparency = 1
		b.Core.Material = Enum.Material.Glass
		b.Core.Transparency = 0.25
		b.Core.Size = Vector3.one * 1.1 * scale
		b.Core.Color = color:Lerp(Color3.new(1, 1, 1), 0.3)
		-- Everything tints toward the caster's magic color
		local pal = ClientFX.Palette(color)
		local churn = Instance.new("ParticleEmitter")
		churn.Shape = Enum.ParticleEmitterShape.Sphere
		churn.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
		churn.ShapeInOut = Enum.ParticleEmitterShapeInOut.InAndOut
		churn.LockedToPart = true
		churn.Color = ColorSequence.new(pal.Core, color)
		churn.LightEmission = 0.5
		churn.Rate = 14 * scale
		churn.Lifetime = NumberRange.new(0.4, 0.8)
		churn.Speed = NumberRange.new(0.6, 1.6)
		churn.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1 * scale),
			NumberSequenceKeypoint.new(0.5, 0.22 * scale),
			NumberSequenceKeypoint.new(1, 0),
		})
		churn.Transparency = NumberSequence.new(0.15, 0.8)
		churn.Parent = b.Core
		local drops = Instance.new("ParticleEmitter")
		drops.EmissionDirection = Enum.NormalId.Back
		drops.Color = ColorSequence.new(pal.Core, color)
		drops.LightEmission = 0.35
		drops.Rate = 22 * scale
		drops.Lifetime = NumberRange.new(0.45, 0.8)
		drops.Speed = NumberRange.new(2, 4.5)
		drops.SpreadAngle = Vector2.new(14, 14)
		drops.Acceleration = Vector3.new(0, -30, 0)
		drops.Drag = 1.5
		drops.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.22 * scale),
			NumberSequenceKeypoint.new(0.7, 0.12 * scale),
			NumberSequenceKeypoint.new(1, 0),
		})
		drops.Transparency = NumberSequence.new(0.1, 1)
		drops.Parent = b.Core
		-- Your "water vfx" bubbles ride along on top, if you have the model
		local template = ClientFX.SpellModel("water vfx")
		if template then
			for _, e in ipairs(template:GetDescendants()) do
				if e:IsA("ParticleEmitter") then
					local copy = e:Clone()
					copy.Enabled = true
					copy.Color = ColorSequence.new(pal.Core, color)
					copy.LightEmission = 0.45
					-- A steady stream of bubbles trailing the orb
					copy.Rate = 18 * scale
					copy.Lifetime = NumberRange.new(0.4, 0.7)
					local kps = {}
					for _, kp in ipairs(e.Size.Keypoints) do
						table.insert(kps, NumberSequenceKeypoint.new(kp.Time, kp.Value * 0.45 * scale, kp.Envelope * 0.45 * scale))
					end
					copy.Size = NumberSequence.new(kps)
					copy.Parent = b.Core
				end
			end
		end
		if b.Emitters[1] then
			b.Emitters[1].Rate = 0
		end
		return
	end
	if element ~= "Ice" and element ~= "Steel" and element ~= "Earth" then
		return
	end
	for _, p in ipairs({ b.Glow, b.Shell, b.Ring }) do
		p.Transparency = 1
	end
	local core = b.Core
	core.Shape = Enum.PartType.Block
	core.Transparency = 0
	local function attach(model: Model)
		-- Weld a shaped model to the (invisible) bolt core so it flies with it
		local root = model.PrimaryPart :: BasePart
		model:PivotTo(core.CFrame)
		root.Anchored = false
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1 = core, root
		w.Parent = root
		model.Parent = core
	end
	if element == "Ice" then
		-- A real icicle: frosted top, clear body, needle point
		core.Transparency = 1
		core.Size = Vector3.one * 0.3
		attach(IceShape.Icicle(color, 5.5 * scale))
		for _, t in ipairs(b.Trails) do
			t.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
			t.LightEmission = 0.6
		end
		-- Frost mist streaming off it
		ClientFX.Emitter(core, {
			Enabled = true,
			Texture = "rbxasset://textures/particles/smoke_main.dds",
			Color = ColorSequence.new(Color3.fromRGB(235, 248, 255)),
			Rate = 30,
			Lifetime = NumberRange.new(0.3, 0.6),
			Speed = NumberRange.new(0.2, 1),
			SpreadAngle = Vector2.new(180, 180),
			Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.4 * scale), NumberSequenceKeypoint.new(1, 1.2 * scale) }),
			Transparency = NumberSequence.new(0.6, 1),
		}).Enabled = true
	elseif element == "Steel" then
		-- A leaf-shaped steel blade, like a petal turned to metal
		core.Transparency = 1
		core.Size = Vector3.one * 0.3
		attach(PetalShape.Blade(color, 3.8 * scale))
	else -- Earth: a thrown boulder
		core.Material = Enum.Material.Slate
		core.Color = Color3.fromRGB(110, 102, 92)
		core.Size = Vector3.new(1.8, 1.5, 1.7) * scale
		for _, t in ipairs(b.Trails) do
			t.LightEmission = 0
			t.Color = ColorSequence.new(Color3.fromRGB(140, 120, 95), Color3.fromRGB(90, 80, 70))
		end
	end
	-- Fire wisps don't suit these; keep only the glitter
	if b.Emitters[1] then
		b.Emitters[1].Rate = 0
	end
end

------------------------------------------------------------ bolts
type BoltVisual = {
	Parts: { BasePart },
	Core: BasePart,
	Glow: BasePart,
	Shell: BasePart,
	Ring: BasePart,
	Emitters: { ParticleEmitter },
	Trails: { Trail },
	Origin: Vector3,
	Dir: Vector3,
	Speed: number,
	T0: number,
	Scale: number,
	Params: RaycastParams,
	Stopped: boolean,
	Pos: Vector3,
	Born: number,
}
local bolts: { [number]: BoltVisual } = {}

local function makeBolt(id: number, origin: Vector3, dir: Vector3, speed: number, color: Color3, scale: number, t0: number,
	caster: Instance?, target: Instance?, turnRate: number?, element: string?)
	local pal = ClientFX.Palette(color)
	local folder = ClientFX.Folder()
	local core = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = pal.Core, Size = Vector3.one * 0.7 * scale })
	local glow = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = color, Transparency = 0.45, Size = Vector3.one * 1.5 * scale })
	local shell = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = color, Material = Enum.Material.ForceField, Size = Vector3.one * 2.3 * scale })
	local ring = ClientFX.Part({ Shape = Enum.PartType.Cylinder, Color = pal.Core, Material = Enum.Material.ForceField, Size = Vector3.new(0.05, 2 * scale, 2 * scale) })
	for _, p in ipairs({ core, glow, shell, ring }) do
		p.CFrame = CFrame.new(origin)
		p.Parent = folder
	end

	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 12 * scale
	light.Brightness = 3
	light.Parent = core

	local emitters = {}
	table.insert(emitters, ClientFX.Emitter(glow, {
		Enabled = true,
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Rate = 45 * scale,
		Lifetime = NumberRange.new(0.15, 0.3),
		Speed = NumberRange.new(0.5, 1.5),
		SpreadAngle = Vector2.new(180, 180),
		RotSpeed = NumberRange.new(-200, 200),
		Rotation = NumberRange.new(0, 360),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.2 * scale), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new(0.35, 1),
	}))
	table.insert(emitters, ClientFX.Emitter(core, {
		Enabled = true,
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Rate = 35 * scale,
		Lifetime = NumberRange.new(0.25, 0.5),
		Speed = NumberRange.new(0.5, 2.5),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 2,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18 * scale), NumberSequenceKeypoint.new(1, 0) }),
	}))
	for _, e in ipairs(emitters) do
		e.Enabled = true
	end

	-- Two trails: a wide soft one and a thin bright core
	local trails = {}
	local function trail(width: number, lifetime: number, c0: Color3, c1: Color3, t: number)
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, width / 2, 0)
		a0.Parent = core
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -width / 2, 0)
		a1.Parent = core
		local tr = Instance.new("Trail")
		tr.Attachment0 = a0
		tr.Attachment1 = a1
		tr.FaceCamera = true
		tr.LightEmission = 1
		tr.LightInfluence = 0
		tr.Lifetime = lifetime
		tr.Color = ColorSequence.new(c0, c1)
		tr.Transparency = NumberSequence.new(t, 1)
		tr.WidthScale = NumberSequence.new(1, 0)
		tr.Parent = core
		table.insert(trails, tr)
	end
	-- Long, bright trails so you can follow the bolt's curve as it homes in:
	-- a wide soft glow, a colored body and a white-hot core streak.
	trail(3.2 * scale, 0.55, color, pal.Dark, 0.55)
	trail(1.7 * scale, 0.4, pal.Core, color, 0.1)
	trail(0.6 * scale, 0.28, Color3.new(1, 1, 1), pal.Core, 0)
	-- Glitter left hanging in the air along the path
	table.insert(emitters, ClientFX.Emitter(core, {
		Enabled = true,
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Rate = 60 * scale,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(0, 0.6),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.22 * scale), NumberSequenceKeypoint.new(1, 0) }),
	}))
	emitters[#emitters].Enabled = true
	if scale >= 0.8 then
		-- (full-size bolt keeps its shell, ring and flame wisps)
	else
		-- Small barrage bolts: drop the extra shell, ring and flame wisps
		shell.Transparency = 1
		ring.Transparency = 1
		emitters[1].Rate = 0
		emitters[2].Rate = 12
	end

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {
		caster,
		folder,
		workspace:FindFirstChild("MagicFX"),
		workspace:FindFirstChild("Shields"),
	}
	params.IgnoreWater = true

	bolts[id] = {
		Parts = { core, glow, shell, ring },
		Core = core,
		Glow = glow,
		Shell = shell,
		Ring = ring,
		Emitters = emitters,
		Trails = trails,
		Origin = origin,
		Dir = dir,
		Speed = speed,
		T0 = t0,
		Scale = scale,
		Params = params,
		Stopped = false,
		-- Catch up for the time the event took to arrive
		Pos = origin + dir * speed * math.max(0, workspace:GetServerTimeNow() - t0),
		Born = os.clock(),
		Target = target,
		TurnRate = turnRate or 3,
		Caster = caster,
		Element = element,
	}
	shapeBolt(bolts[id], element, color, scale)
end

-- Same steering as the server, so the bolt curves identically on screen.
local function chestOf(model: Instance?): BasePart?
	if typeof(model) ~= "Instance" or not model:IsA("Model") or not model.Parent then
		return nil
	end
	local h = model:FindFirstChildOfClass("Humanoid")
	if not h or h.Health <= 0 then
		return nil
	end
	local p = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	return (p and p:IsA("BasePart")) and p or nil
end

local function steer(dir: Vector3, pos: Vector3, target: Instance?, turnRate: number, dt: number): Vector3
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
	return CFrame.fromAxisAngle(axis.Unit, math.min(angle, turnRate * dt)):VectorToWorldSpace(dir).Unit
end

local function stopBolt(b: BoltVisual)
	if b.Stopped then
		return
	end
	b.Stopped = true
	for _, e in ipairs(b.Emitters) do
		e.Enabled = false
	end
	for _, p in ipairs(b.Parts) do
		p.Transparency = 1
	end
	local light = b.Core:FindFirstChildOfClass("PointLight")
	if light then
		light.Enabled = false
	end
end

local function removeBolt(id: number)
	local b = bolts[id]
	if not b then
		return
	end
	bolts[id] = nil
	stopBolt(b)
	-- Let the trails finish fading before cleaning up
	for _, p in ipairs(b.Parts) do
		Debris:AddItem(p, 0.4)
	end
end

local function impact(kind: string, pos: Vector3, normal: Vector3, color: Color3, scale: number, model: Instance?, burn: number?, mine: boolean?)
	local n = normal.Magnitude > 0.1 and normal.Unit or Vector3.yAxis
	local facing = CFrame.lookAt(pos, pos + n)
	if kind == "Body" then
		ClientFX.Flash(pos, color, 4 * scale, 0.22)
		ClientFX.Ring(facing, color, 5 * scale, 0.3)
		ClientFX.Ring(facing, color, 3.2 * scale, 0.25, 0.06)
		ClientFX.Streaks(pos, n, color, math.floor(16 * scale), 75, 40)
		ClientFX.Sparks(pos, color, math.floor(14 * scale), 18)
		ClientFX.Puff(pos, color, 4, 0.8 * scale)
		if model then
			ClientFX.HitHighlight(model, color)
			local root = (model :: Model):FindFirstChild("UpperTorso") or (model :: Model):FindFirstChild("HumanoidRootPart")
			if burn and burn > 0 and root and root:IsA("BasePart") then
				ClientFX.Burn(root, color, burn)
			end
		end
		play(scale < 0.8 and "BarrageHit" or "BoltHit", pos, scale, mine)
	elseif kind == "World" then
		ClientFX.Flash(pos, color, 6 * scale, 0.3)
		ClientFX.Ring(facing, color, 8 * scale, 0.4)
		ClientFX.Ring(facing, color, 5 * scale, 0.3, 0.07)
		ClientFX.Streaks(pos, n, color, math.floor(22 * scale), 65, 45)
		ClientFX.Sparks(pos, color, math.floor(24 * scale), 26)
		ClientFX.Puff(pos, color, 8, 1.3 * scale)
		play(scale < 0.8 and "BarrageHit" or "BoltHit", pos, scale, mine)
		shakeIfNear(pos, 0.35 * scale, 35)
	elseif kind == "Shield" then
		ClientFX.Flash(pos, color, 3 * scale, 0.2)
		ClientFX.Streaks(pos, n, color, math.floor(10 * scale), 60, 30)
		play(scale < 0.8 and "BarrageHit" or "BoltHit", pos, scale * 0.7, mine)
	else -- Fizzle
		ClientFX.Flash(pos, color, 2 * scale, 0.2)
		ClientFX.Puff(pos, color, 3, 0.6 * scale)
	end
end

------------------------------------------------------------ zoltraak
-- One jagged polyline of lightning: a white core in purple glow layers,
-- drawn as short face-camera Beam segments, quickly shrinking away.
local function lightningLine(parent: Part, pts: { Vector3 }, color: Color3, width: number, life: number)
	local pal = ClientFX.Palette(color)
	for i = 1, #pts - 1 do
		local a0 = Instance.new("Attachment")
		a0.Position = pts[i]
		a0.Parent = parent
		local a1 = Instance.new("Attachment")
		a1.Position = pts[i + 1]
		a1.Parent = parent
		for _, info in ipairs({
			{ w = width, c = ColorSequence.new(Color3.new(1, 1, 1)), t = 0 },
			{ w = width * 2.6, c = ColorSequence.new(pal.Core, color), t = 0.25 },
			{ w = width * 4.5, c = ColorSequence.new(color, pal.Dark), t = 0.7 },
		}) do
			local beam = Instance.new("Beam")
			beam.Attachment0 = a0
			beam.Attachment1 = a1
			beam.Width0 = info.w
			beam.Width1 = info.w * 0.85
			beam.FaceCamera = true
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Segments = 2
			beam.Color = info.c
			beam.Transparency = NumberSequence.new(info.t)
			beam.Parent = parent
			ClientFX.Tween(beam, life, { Width0 = 0, Width1 = 0 }, Enum.EasingStyle.Quart)
		end
	end
end


local function zoltraak(startPos: Vector3, endPos: Vector3, color: Color3, kind: string, model: Instance?, widthScale: number?)
	local s = widthScale or 1 -- volley beams are thin (0.4), Zoltraak is full size
	-- Fired by me? (it starts right next to my character)
	local myRoot = localPlayer.Character and localPlayer.Character:FindFirstChild("HumanoidRootPart")
	local mine = myRoot ~= nil and (myRoot.Position - startPos).Magnitude < 16
	local small = s < 0.8
	local pal = ClientFX.Palette(color)
	local dir = (endPos - startPos)
	local len = dir.Magnitude
	if len < 0.1 then
		return
	end
	dir = dir.Unit
	local LIFE = small and 0.35 or 0.7
	local a = ClientFX.Anchor(CFrame.lookAt(startPos, endPos), LIFE + 0.6)
	local b = ClientFX.Anchor(CFrame.lookAt(endPos, endPos + dir), LIFE + 0.6)
	local att0 = Instance.new("Attachment")
	att0.Parent = a
	local att1 = Instance.new("Attachment")
	att1.Parent = b

	-- Layered beam: blinding core, bright body, wide soft glow, and two
	-- textured layers scrolling in opposite directions for a crackling look.
	local function layer(width: number, c: ColorSequence, t: number, life: number, texture: string?, speed: number?)
		local beam = Instance.new("Beam")
		beam.Attachment0 = att0
		beam.Attachment1 = att1
		beam.Width0 = width
		beam.Width1 = width * 0.9
		beam.FaceCamera = true
		beam.LightEmission = 1
		beam.LightInfluence = 0
		beam.Segments = 1
		beam.Color = c
		beam.Transparency = NumberSequence.new(t)
		if texture then
			beam.Texture = texture
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = 8
			beam.TextureSpeed = speed or 8
		end
		beam.Parent = a
		-- Swell briefly, then collapse to a thread
		ClientFX.Tween(beam, 0.06, { Width0 = width * 1.25, Width1 = width * 1.1 })
		task.delay(0.06, function()
			ClientFX.Tween(beam, life, { Width0 = 0, Width1 = 0 }, Enum.EasingStyle.Quart)
		end)
	end
	layer(1.4 * s, ColorSequence.new(Color3.new(1, 1, 1)), 0, LIFE * 0.8)
	layer(3.2 * s, ColorSequence.new(pal.Core, color), 0.1, LIFE)
	layer(6.5 * s, ColorSequence.new(color, pal.Dark), 0.6, LIFE)
	layer(4.5 * s, ColorSequence.new(pal.Core, color), 0.1, LIFE, "rbxasset://textures/particles/sparkles_main.dds", 14)
	if small then
		-- Thin volley beam: light muzzle + impact only
		ClientFX.Flash(startPos, color, 3, 0.2)
		ClientFX.Ring(CFrame.lookAt(startPos, endPos), color, 4, 0.25)
		local ik = kind == "Body" and "Body" or (kind == "Shield" and "Shield" or "World")
		impact(ik, endPos, -dir, color, 0.6, model, 0, mine)
		play("VolleyShot", startPos, nil, mine)
		return
	end
	layer(11, ColorSequence.new(color, pal.Dark), 0.88, LIFE * 1.2)
	layer(5.5, ColorSequence.new(color, pal.Core), 0.3, LIFE, "rbxasset://textures/particles/fire_main.dds", -10)
	-- Arcane is white with blue and pink undertones: two thin tinted
	-- layers hugging the white core
	local h0, sat0 = color:ToHSV()
	if sat0 < 0.2 then
		layer(2.6, ColorSequence.new(Color3.fromRGB(150, 190, 255)), 0.2, LIFE)
		layer(1.7, ColorSequence.new(Color3.fromRGB(255, 170, 215)), 0.28, LIFE, nil, 12)
	end

	-- Strays: small branches of energy leaping off the beam and fading,
	-- like the arcane burst in the reference. Undertones follow the beam
	-- color: blue/pink for arcane white, the color itself otherwise.
	local unit = dir.Unit
	local side = unit:Cross(Vector3.yAxis)
	if side.Magnitude < 0.05 then
		side = Vector3.xAxis
	end
	side = side.Unit
	for i = 1, 6 do
		local t = 0.15 + math.random() * 0.7
		local at = startPos + unit * (len * t)
		local out = (side * (math.random() - 0.5) * 2 + Vector3.yAxis * (math.random() * 1.2 - 0.3)).Unit
		local reach = 2.5 + math.random() * 5
		local tip = at + out * reach + unit * (math.random() * 5 - 2.5)
		local mid = at + out * (reach * 0.45) + unit * (math.random() * 3 - 1.5)
		local glow = (sat0 < 0.2) and ((i % 2 == 0) and Color3.fromRGB(150, 190, 255) or Color3.fromRGB(255, 170, 215)) or color
		task.delay(math.random() * LIFE * 0.45, function()
			local p = ClientFX.Part({ Name = "Stray", Transparency = 1, Size = Vector3.one, CFrame = CFrame.new(at) })
			p.Parent = ClientFX.Folder()
			Debris:AddItem(p, 0.6)
			lightningLine(p, { at - p.Position, mid - p.Position, tip - p.Position }, glow, 0.13, 0.22)
		end)
	end

	-- Rings racing down the beam
	local ringCount = math.clamp(math.floor(len / 8), 3, 12)
	for i = 1, ringCount do
		local t = i / (ringCount + 1)
		local pos = startPos + dir * len * t
		ClientFX.Ring(CFrame.lookAt(pos, pos + dir), color, 7 - t * 3, 0.35, t * 0.12)
	end

	-- Sparkles shed along the whole line
	local line = ClientFX.Part({ Transparency = 1, Size = Vector3.new(1.5, 1.5, len), CFrame = CFrame.lookAt((startPos + endPos) / 2, endPos) })
	line.Parent = ClientFX.Folder()
	Debris:AddItem(line, 1.5)
	local e = ClientFX.Emitter(line, {
		Shape = Enum.ParticleEmitterShape.Box,
		ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume,
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Lifetime = NumberRange.new(0.4, 0.9),
		Speed = NumberRange.new(2, 7),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 3,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
	})
	e:Emit(math.clamp(math.floor(len * 2), 30, 200))

	-- Muzzle: big flash and a tunnel of rings
	local muzzle = CFrame.lookAt(startPos, endPos)
	ClientFX.Flash(startPos, color, 9, 0.35)
	ClientFX.Ring(muzzle, color, 12, 0.45)
	ClientFX.Ring(muzzle * CFrame.new(0, 0, -2.5), color, 8, 0.4, 0.04)
	ClientFX.Ring(muzzle * CFrame.new(0, 0, -5), color, 5.5, 0.35, 0.08)
	ClientFX.Streaks(startPos, dir, color, 28, 18, 80)
	ClientFX.Streaks(startPos, -dir, color, 12, 50, 30)

	-- Impact: bigger than a bolt hit
	local impactKind = kind == "Body" and "Body" or (kind == "Shield" and "Shield" or "World")
	impact(impactKind, endPos, -dir, color, 1.6, model, 0, mine)
	-- Arcane flare at the impact: a white pop with blue and pink undertones
	ClientFX.Flash(endPos, Color3.new(1, 1, 1), 9, 0.35)
	ClientFX.Ring(CFrame.lookAt(endPos, endPos - dir), Color3.fromRGB(160, 200, 255), 10, 0.4)
	ClientFX.Ring(CFrame.lookAt(endPos, endPos - dir), Color3.fromRGB(255, 175, 220), 7, 0.35, 0.06)
	ClientFX.Flash(endPos, color, 10, 0.4)
	ClientFX.Ring(CFrame.lookAt(endPos, endPos - dir), color, 12, 0.45)

	play("Zoltraak", startPos)
	play("ZoltraakImpact", endPos, nil, mine)
	shakeIfNear(startPos, 0.8, 35)
	shakeIfNear(endPos, 0.5, 30)
end


------------------------------------------------------------ barrage circles
type Active = { Circle: any, CFrame: CFrame, Style: string, Size: number, Born: number, Life: number, Charge: number }
local pool = {}
local active: { Active } = {}

local MAX_BARRAGE_CIRCLES = 6

local function spawnCircle(cf: CFrame, color: Color3, size: number, life: number, style: string, charge: number)
	if #active >= MAX_BARRAGE_CIRCLES then
		return
	end
	local circle = table.remove(pool)
	if circle then
		CastCircleFX.SetColor(circle, color)
	else
		circle = CastCircleFX.new(color, true) -- lightweight version
	end
	table.insert(active, { Circle = circle, CFrame = cf, Style = style, Size = size, Born = os.clock(), Life = life, Charge = charge })
end

------------------------------------------------------------ announcements
-- Centered caption that fades in and out (e.g. "Your reflection awakens").
-- Captions queue up so a new one never draws over the last.
local CAPTION_FADE_IN = 0.35
local CAPTION_HOLD = 1.9
local CAPTION_FADE_OUT = 0.45
local captionQueue: { { Text: string, Color: Color3? } } = {}
local captionBusy = false

local function showCaption(text: string, color: Color3?)
	local gui = Instance.new("ScreenGui")
	gui.Name = "Announcement"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.Parent = localPlayer:WaitForChild("PlayerGui")
	local label = Instance.new("TextLabel")
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, 0.26)
	label.Size = UDim2.fromScale(0.7, 0.055)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Fondamento -- light, hand-lettered
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = Color3.fromRGB(240, 228, 198) -- parchment
	label.TextTransparency = 1
	label.Parent = gui
	-- Soft glow in the caption's color, no dark outline
	local stroke = UITheme.Glow(label, color or Color3.fromRGB(240, 204, 120))
	local glowTarget = stroke.Transparency
	stroke.Transparency = 1
	-- A thin rule under the words
	local rule = Instance.new("Frame")
	rule.AnchorPoint = Vector2.new(0.5, 0)
	rule.Position = UDim2.new(0.5, 0, 1, 4)
	rule.Size = UDim2.new(0, 0, 0, 1)
	rule.BorderSizePixel = 0
	rule.BackgroundColor3 = color or Color3.fromRGB(201, 160, 72)
	rule.BackgroundTransparency = 0.3
	rule.Parent = label
	ClientFX.Tween(label, CAPTION_FADE_IN, { TextTransparency = 0 })
	ClientFX.Tween(stroke, CAPTION_FADE_IN, { Transparency = glowTarget })
	ClientFX.Tween(rule, CAPTION_FADE_IN + 0.3, { Size = UDim2.new(0.45, 0, 0, 1) })
	task.wait(CAPTION_FADE_IN + CAPTION_HOLD)
	ClientFX.Tween(label, CAPTION_FADE_OUT, { TextTransparency = 1 })
	ClientFX.Tween(stroke, CAPTION_FADE_OUT, { Transparency = 1 })
	ClientFX.Tween(rule, CAPTION_FADE_OUT, { BackgroundTransparency = 1 })
	task.wait(CAPTION_FADE_OUT)
	gui:Destroy()
end

local function announce(text: string, color: Color3?)
	-- Drop exact repeats already waiting, and don't let a backlog build up
	for _, c in ipairs(captionQueue) do
		if c.Text == text then
			return
		end
	end
	if #captionQueue >= 3 then
		table.remove(captionQueue, 1)
	end
	table.insert(captionQueue, { Text = text, Color = color })
	if captionBusy then
		return
	end
	captionBusy = true
	task.spawn(function()
		while #captionQueue > 0 do
			local c = table.remove(captionQueue, 1)
			showCaption(c.Text, c.Color)
		end
		captionBusy = false
	end)
end

------------------------------------------------------------ combat text
-- Floating words over the action: PERFECT, PARRY, ELECTROCUTED, ...
local function combatText(pos: Vector3, text: string, color: Color3)
	local anchor = ClientFX.Part({ Transparency = 1, Size = Vector3.one * 0.2 })
	anchor.CFrame = CFrame.new(pos + Vector3.new((math.random() - 0.5) * 1.5, 0, (math.random() - 0.5) * 1.5))
	anchor.Parent = ClientFX.Folder()
	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(220, 44)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 260
	gui.Adornee = anchor
	gui.Parent = anchor
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.Fondamento
	label.TextScaled = true
	label.Text = text
	label.TextColor3 = Color3.new(1, 1, 1):Lerp(color, 0.55)
	label.Parent = gui
	local stroke = UITheme.Glow(label, color)
	gui.Size = UDim2.fromOffset(150, 30)
	ClientFX.Tween(gui, 0.15, { Size = UDim2.fromOffset(220, 44) })
	ClientFX.Tween(anchor, 1.1, { CFrame = anchor.CFrame + Vector3.new(0, 3, 0) })
	task.delay(0.6, function()
		ClientFX.Tween(label, 0.5, { TextTransparency = 1 })
		ClientFX.Tween(stroke, 0.5, { Transparency = 1 })
	end)
	Debris:AddItem(anchor, 1.2)
end

local COMBO_COLORS = {
	Electrocute = Color3.fromRGB(255, 240, 110),
	Molten = Color3.fromRGB(255, 120, 30),
	Freeze = Color3.fromRGB(170, 230, 255),
}
local function comboFX(name: string, pos: Vector3)
	local color = COMBO_COLORS[name] or Color3.new(1, 1, 1)
	ClientFX.Flash(pos, color, 10, 0.35)
	ClientFX.Ring(CFrame.lookAt(pos, pos + Vector3.yAxis), color, 14, 0.4)
	ClientFX.Sparks(pos, color, 36, 32)
	if name == "Electrocute" then
		ClientFX.PlayTemplate("LightningImpact", CFrame.new(pos), 0.3, nil, color)
		ClientFX.Sound("rbxassetid://9057675920", pos, 0.6, 1.3)
	elseif name == "Freeze" then
		iceBurst(pos, Vector3.yAxis, color, 1.7)
		ClientFX.Sound("rbxassetid://9057675920", pos, 0.5, 1.6)
	else
		ClientFX.Puff(pos, Color3.fromRGB(90, 50, 30), 8, 1.4)
		ClientFX.Sound("rbxassetid://9057675920", pos, 0.7, 0.7)
	end
	shakeIfNear(pos, 0.6, 40)
end

------------------------------------------------------------ events
local shields: { [Model]: any } = {}

-- Lightning Storm uses solid neon cylinders instead of Beam ribbons, which
-- can read as flat translucent decals at the long distances used by this spell.
local stormBeams: { [Model]: any } = {}
local function cleanupStormBeam(char: Model, st: any)
	if stormBeams[char] == st then
		stormBeams[char] = nil
	end
	if st.crackle then
		st.crackle:Stop()
		st.crackle:Destroy()
	end
	if st.model then
		st.model:Destroy()
	end
	if st.diedConnection then
		st.diedConnection:Disconnect()
	end
	if st.ancestryConnection then
		st.ancestryConnection:Disconnect()
	end
end
-- The beam uses only these two opaque Neon colors. Magic Color still supplies
-- the outline color; the core is a restrained lilac mix of that color.
local OUTLINE_COLOR = Color3.fromRGB(240, 130, 255)
local CORE_LILAC = Color3.fromRGB(255, 244, 255)
local CORE_TINT_MIX = 0.82
local BOLT_OUTLINE_WIDTH = 1.5
local BOLT_CORE_RATIO = 0.35
local BOLT_WIDTH_VARIATION = 0.2
local STORM_ORB_TINT = Color3.fromRGB(235, 215, 255)
local STORM_ORB_TINT_MIX = 0.68
local BOLT_FORK_RATIO = 0.45
local BOLT_SUBDIVISIONS = 5
local BOLT_SEGMENT_LENGTH_MIN = 1.5
local BOLT_SEGMENT_LENGTH_MAX = 3.0
local BOLT_MAIN_JAGGEDNESS = 2.5
local BOLT_FORK_JAGGEDNESS = 1.15
local BOLT_FRACTAL_DECAY = 0.56
local STORM_FORK_LEVELS = 2
local STORM_TURN_SMOOTHING = 30
local BOLT_POOL_CAP = 168
local STORM_HIGHLIGHT_OUTLINE_TRANSPARENCY = 0.25
local STORM_INTERPOLATION_TIME = 0.12
local STORM_REDRAW_MIN = 0.045
local STORM_REDRAW_MAX = 0.055

local function spawnStormImpactTemplate(name: string, position: Vector3, color: Color3, scale: number)
	local template = ReplicatedStorage:FindFirstChild(name)
	if not template or (not template:IsA("BasePart") and not template:IsA("Model")) then
		return
	end
	local impact = template:Clone()
	impact.Name = "Storm" .. name
	local emitters = {}
	for _, descendant in ipairs(impact:GetDescendants()) do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanTouch = false
			descendant.CanQuery = false
		elseif descendant:IsA("ParticleEmitter") then
			descendant.Color = ColorSequence.new(color)
			descendant.Size = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 0),
				NumberSequenceKeypoint.new(1, 5 * scale),
			})
			descendant.Enabled = false
			table.insert(emitters, descendant)
		end
	end
	if impact:IsA("BasePart") then
		impact.Anchored = true
		impact.CanCollide = false
		impact.CanTouch = false
		impact.CanQuery = false
		impact.Transparency = 1
		impact.Size = template.Size * scale
		impact.CFrame = CFrame.new(position)
	else
		impact:ScaleTo(scale)
		impact:PivotTo(CFrame.new(position))
	end
	impact.Parent = ClientFX.Folder()
	if #emitters == 0 then
		impact:Destroy()
		return
	end
	for _, emitter in ipairs(emitters) do
		emitter:Emit(math.max(8, math.floor(12 * scale)))
	end
	Debris:AddItem(impact, 1.5)
end

local function spawnStormImpact(position: Vector3, color: Color3, beamWidth: number)
	local scale = math.clamp(beamWidth * 1.45, 0.75, 1.35)
	spawnStormImpactTemplate("LightningVFX", position, color, scale)
	local accent = color:Lerp(Color3.fromRGB(235, 245, 255), 0.65)
	spawnStormImpactTemplate("LightningVFX2", position, accent, scale * 0.72)
end

local function stormTube(part: BasePart, from: Vector3, to: Vector3, diameter: number)
	local delta = to - from
	local length = delta.Magnitude
	if length < 0.001 then
		part.Transparency = 1
		return
	end
	part.Size = Vector3.new(length, diameter, diameter)
	local axis = delta / length
	local reference = math.abs(axis.Y) < 0.9 and Vector3.yAxis or Vector3.xAxis
	local yAxis = reference:Cross(axis).Unit
	local zAxis = axis:Cross(yAxis).Unit
	part.CFrame = CFrame.fromMatrix((from + to) * 0.5, axis, yAxis, zAxis)
	part.Transparency = 0
end

local function newStormTube(parent: Instance, color: Color3, shape: Enum.PartType): BasePart
	local part = ClientFX.Part({
		Name = shape == Enum.PartType.Ball and "StormLightningJoint" or "StormLightningTube",
		Shape = shape,
		Material = Enum.Material.Neon,
		Color = color,
		Transparency = 0,
		Size = Vector3.new(1, 0.05, 0.05),
	})
	part.Parent = parent
	return part
end

local function stormPartFor(st: any, color: Color3, shape: Enum.PartType): BasePart?
	if st.tubeIndex >= BOLT_POOL_CAP then
		return nil
	end
	st.tubeIndex += 1
	local part = st.tubes[st.tubeIndex]
	if not part then
		part = newStormTube(st.model, color, shape)
		st.tubes[st.tubeIndex] = part
	else
		part.Parent = st.model
		part.Color = color
		part.Shape = shape
		part.Transparency = 0
		part.Material = Enum.Material.Neon
	end
	return part
end

local function setStormBall(part: BasePart, position: Vector3, diameter: number)
	part.Transparency = 0
	part.Size = Vector3.one * diameter
	part.CFrame = CFrame.new(position)
end

type StormOffset = { t: number, x: number, y: number, width: number? }

local function solidStormStroke(st: any, offsets: { StormOffset }, points: { Vector3 }, outlineColor: Color3, coreColor: Color3, outlineWidth: number, coreWidth: number, envelope: number)
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local widthScale = ((offsets[i].width or 1) + (offsets[i + 1].width or 1)) * 0.5
		local shell = stormPartFor(st, outlineColor, Enum.PartType.Cylinder)
		local core = stormPartFor(st, coreColor, Enum.PartType.Cylinder)
		if shell then
			shell.Color = outlineColor
			stormTube(shell, a, b, math.max(0.025, outlineWidth * widthScale * envelope))
		end
		if core then
			core.Color = coreColor
			stormTube(core, a, b, math.max(0.02, coreWidth * widthScale * envelope))
		end
	end
	-- Equal-diameter balls at each vertex join the exact, non-overlapped tubes.
	for i, point in ipairs(points) do
		local widthScale = offsets[i].width or 1
		if i > 1 and i < #points then
			widthScale = ((offsets[i - 1].width or widthScale) + 2 * widthScale + (offsets[i + 1].width or widthScale)) * 0.25
		end
		local joint = stormPartFor(st, outlineColor, Enum.PartType.Ball)
		if joint then
			joint.Color = outlineColor
			setStormBall(joint, point, math.max(0.025, outlineWidth * widthScale * envelope))
		end
		local coreJoint = stormPartFor(st, coreColor, Enum.PartType.Ball)
		if coreJoint then
			coreJoint.Color = coreColor
			setStormBall(coreJoint, point, math.max(0.02, coreWidth * widthScale * envelope))
		end
	end
end

local function perpendicularFrame(direction: Vector3, roll: number): (Vector3, Vector3)
	local reference = math.abs(direction.Y) < 0.9 and Vector3.yAxis or Vector3.xAxis
	local side = direction:Cross(reference).Unit
	local up = direction:Cross(side).Unit
	return side * math.cos(roll) + up * math.sin(roll), up * math.cos(roll) - side * math.sin(roll)
end

local function applyStormWidthWaver(points: { StormOffset }, startWidth: number?)
	local current = startWidth or 1
	for i, point in ipairs(points) do
		if i == 1 then
			point.width = current
		elseif i == #points then
			point.width = startWidth or 1
		else
			current = math.clamp(current + (math.random() * 2 - 1) * BOLT_WIDTH_VARIATION * 0.35,
				1 - BOLT_WIDTH_VARIATION, 1 + BOLT_WIDTH_VARIATION)
			point.width = current
		end
	end
end

local function stormFractalOffsets(a: StormOffset, b: StormOffset, levels: number, amplitude: number): { StormOffset }
	local points: { StormOffset } = { a, b }
	local displacement = amplitude
	for _ = 1, levels do
		local nextPoints: { StormOffset } = {}
		local segmentCount = #points - 1
		for i = 1, segmentCount do
			local p, q = points[i], points[i + 1]
			table.insert(nextPoints, p)
			local midT = (p.t + q.t) * 0.5
			local envelope = math.sin(math.pi * math.clamp((midT - a.t) / math.max(0.001, b.t - a.t), 0, 1))
			table.insert(nextPoints, {
				t = midT,
				x = (p.x + q.x) * 0.5 + (math.random() * 2 - 1) * displacement * envelope,
				y = (p.y + q.y) * 0.5 + (math.random() * 2 - 1) * displacement * envelope,
			})
		end
		table.insert(nextPoints, points[#points])
		points = nextPoints
		displacement *= BOLT_FRACTAL_DECAY
	end
	return points
end

local function hideUnusedStormTubes(st: any)
	for i = st.tubeIndex + 1, #st.tubes do
		st.tubes[i].Transparency = 1
	end
end

local function stormEnvelope(st: any, now: number): number
	local function smoothstep(value: number): number
		local x = math.clamp(value, 0, 1)
		return x * x * (3 - 2 * x)
	end
	local fadeIn = smoothstep((now - st.startedAt) / 0.15)
	local fadeOut = smoothstep((st.endsAt - now) / 0.2)
	return math.min(fadeIn, fadeOut)
end

local function stormWorldPoint(offset: StormOffset, origin: Vector3, direction: Vector3, side: Vector3, up: Vector3, spanLength: number): Vector3
	return origin + direction * (offset.t * spanLength) + side * offset.x + up * offset.y
end

local function rerollStormShape(st: any, origin: Vector3, endPos: Vector3, now: number)
	local span = endPos - origin
	local length = span.Magnitude
	if length < 0.001 then return end
	local roll = math.random() * math.pi * 2
	local targetSegmentLength = (BOLT_SEGMENT_LENGTH_MIN + BOLT_SEGMENT_LENGTH_MAX) * 0.5
	local levels = math.clamp(math.floor(math.log(length / targetSegmentLength) / math.log(2)), 2, BOLT_SUBDIVISIONS)
	local main = stormFractalOffsets({ t = 0, x = 0, y = 0 }, { t = 1, x = 0, y = 0 }, levels,
		math.min(BOLT_MAIN_JAGGEDNESS, length * 0.035))
	applyStormWidthWaver(main)
	local forks = {}
	local candidates = {}
	for i = 3, #main - 2 do table.insert(candidates, i) end
	local forkCount = math.min(2, #candidates)
	for forkNumber = 1, forkCount do
		local pick = math.random(1, #candidates)
		local rootIndex = table.remove(candidates, pick)
		local root = main[rootIndex]
		local sign = forkNumber == 1 and -1 or 1
		local along = 0.86 + math.random() * 0.1
		local lateral = sign * math.sqrt(1 - along * along) * length
		local forkLength = math.min(length * 0.18, 7 + math.random() * 5)
		local endOffset: StormOffset = {
			t = root.t + (forkLength * along) / length,
			x = root.x + lateral * forkLength / length,
			y = root.y + (math.random() - 0.5) * forkLength * 0.18,
		}
		local forkLevels = math.min(STORM_FORK_LEVELS, math.max(1, levels - 2))
		local forkOffsets = stormFractalOffsets(root, endOffset, forkLevels,
			math.min(BOLT_FORK_JAGGEDNESS, forkLength * 0.08))
		applyStormWidthWaver(forkOffsets, root.width)
		table.insert(forks, forkOffsets)
	end
	st.shape = { main = main, forks = forks, roll = roll }
	st.nextJag = now + STORM_REDRAW_MIN + math.random() * (STORM_REDRAW_MAX - STORM_REDRAW_MIN)
end

local function renderStormShape(st: any, origin: Vector3, endPos: Vector3, now: number)
	local span = endPos - origin
	local length = span.Magnitude
	if length < 0.001 or not st.shape then
		st.tubeIndex = 0
		hideUnusedStormTubes(st)
		return
	end
	local direction = span / length
	local side, up = perpendicularFrame(direction, st.shape.roll)
	local function worldPoints(offsets: { StormOffset }): { Vector3 }
		local points = table.create(#offsets)
		for i, offset in ipairs(offsets) do
			points[i] = stormWorldPoint(offset, origin, direction, side, up, length)
		end
		return points
	end
	st.tubeIndex = 0
	local coreColor = st.coreColor
	local envelope = stormEnvelope(st, now)
	solidStormStroke(st, st.shape.main, worldPoints(st.shape.main), st.color, coreColor, BOLT_OUTLINE_WIDTH, BOLT_OUTLINE_WIDTH * BOLT_CORE_RATIO, envelope)
	for _, fork in ipairs(st.shape.forks) do
		solidStormStroke(st, fork, worldPoints(fork), st.color, coreColor, BOLT_OUTLINE_WIDTH * BOLT_FORK_RATIO,
			BOLT_OUTLINE_WIDTH * BOLT_FORK_RATIO * BOLT_CORE_RATIO, envelope)
	end
	hideUnusedStormTubes(st)
end

local function stormPredictionParams(char: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {
		char,
		workspace:FindFirstChild("MagicFX"),
		workspace:FindFirstChild("LocalMagicFX"),
	}
	params.IgnoreWater = true
	return params
end

RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for char, st in pairs(stormBeams) do
		if now >= st.untilT or not char.Parent then
			cleanupStormBeam(char, st)
		end
	end
	for char, st in pairs(stormBeams) do
		local circlePoint = StaffAnim.GetCirclePoint(char)
		local origin = circlePoint or st.serverOrigin or st.origin
		st.origin = origin
		local localCaster = char == localPlayer.Character
		if localCaster then
			local aimAt, assistedTarget, cursorRay = AimAssist.GetAim()
			local desired = aimAt - origin
			if desired.Magnitude > 0.01 or cursorRay then
				local targetDir = (not assistedTarget and cursorRay) and cursorRay or desired.Unit
				local turnAlpha = 1 - math.exp(-STORM_TURN_SMOOTHING * dt)
				local turnedDir = st.dir:Lerp(targetDir, turnAlpha)
				st.dir = turnedDir.Magnitude > 0.001 and turnedDir.Unit or targetDir
				local length = st.range
				local cast = workspace:Spherecast(origin, 1.4, st.dir * length, st.predictionParams)
				st.endPos = cast and cast.Position or (origin + st.dir * length)
			end
		else
			local alpha = math.clamp((now - st.tickAt) / STORM_INTERPOLATION_TIME, 0, 1)
			st.endPos = st.prevEnd:Lerp(st.targetEnd, alpha)
		end
		local span = st.endPos - origin
		if span.Magnitude > 2 then
			if not localCaster then
				st.dir = span.Unit
			end
			-- Reroll only the local offsets; render every pooled part from the
			-- current endpoints in this same Heartbeat so neither end can detach.
			if now >= st.nextJag or not st.shape then
				rerollStormShape(st, origin, st.endPos, now)
			end
			renderStormShape(st, origin, st.endPos, now)
		else
			st.tubeIndex = 0
			hideUnusedStormTubes(st)
		end
	end
end)

spellFxEvent.OnClientEvent:Connect(function(kind, ...)
	if kind == "Bolt" then
		local id, origin, dir, speed, color, scale, t0, caster, target, turnRate, element = ...
		makeBolt(id, origin, dir, speed, color, scale or 1, t0 or workspace:GetServerTimeNow(), caster, target, turnRate, element)
		if (scale or 1) < 0.8 then
			play("BarrageCast", origin)
		else
			play("BoltCast", origin, (scale or 1) * 0.8)
		end
	elseif kind == "BoltSync" then
		-- Homing correction from the server
		local id, pos, dir, t = ...
		local b = bolts[id]
		if b then
			b.SyncPos, b.SyncDir, b.SyncT = pos, dir, t
			b.Dir = b.Dir:Lerp(dir, 0.5).Unit
		end
	elseif kind == "BoltHit" then
		local id, pos, normal, color, scale, hitKind, model, burn = ...
		local b = bolts[id]
		local mine = b ~= nil and b.Caster ~= nil and b.Caster == localPlayer.Character
		local element = b and b.Element
		removeBolt(id)
		-- Ice has its own explosion (your IceExplosion); skip the generic bolt impact
		if element ~= "Ice" or hitKind == "Fizzle" then
			impact(hitKind, pos, normal, color, scale or 1, model, burn, mine)
		end
		if hitKind ~= "Fizzle" then
			elementAccent(element, pos, normal, color, scale or 1)
		end
	elseif kind == "Muzzle" then
		local pos, dir, color, scale = ...
		local cf = CFrame.lookAt(pos, pos + dir)
		ClientFX.Flash(pos, color, 4 * scale, 0.22)
		ClientFX.Ring(cf, color, 6 * scale, 0.3)
		ClientFX.Ring(cf * CFrame.new(0, 0, -1.5 * scale), color, 4 * scale, 0.25, 0.04)
		ClientFX.Streaks(pos, dir, color, math.floor(12 * scale), 20, 55)
	elseif kind == "Template" then
		-- One of the place's own effects (ReplicatedStorage.VFXLibrary)
		local name, cf, duration, scale, color = ...
		if typeof(cf) == "CFrame" then
			ClientFX.PlayTemplate(name, cf, duration, scale, color)
		end
	elseif kind == "Announce" then
		local text, color = ...
		announce(text, color)
	elseif kind == "EmitModel" then
		-- One of your effect models, played from the server
		local name, cf, scale, color, count = ...
		if typeof(name) == "string" and typeof(cf) == "CFrame" then
			ClientFX.EmitModel(name, cf, scale, color, count)
		end
	elseif kind == "Quake" then
		local pos, strength, radius = ...
		if typeof(pos) == "Vector3" then
			shakeIfNear(pos, strength or 1, radius or 100)
		end
	elseif kind == "CombatText" then
		local pos, text, color = ...
		if typeof(pos) == "Vector3" and typeof(text) == "string" then
			combatText(pos, text, typeof(color) == "Color3" and color or Color3.new(1, 1, 1))
		end
	elseif kind == "Combo" then
		local name, pos = ...
		if typeof(pos) == "Vector3" then
			comboFX(name, pos)
		end
	elseif kind == "Zoltraak" then
		local startPos, endPos, color, hitKind, model, widthScale = ...
		zoltraak(startPos, endPos, color, hitKind, model, widthScale)
	elseif kind == "StormBeamStart" then
		local char, origin, beamDir, color, duration, beamRange = ...
		if typeof(char) == "Instance" and typeof(origin) == "Vector3" and typeof(beamDir) == "Vector3" then
			local previous = stormBeams[char]
			if previous then
				cleanupStormBeam(char, previous)
			end
			local range = typeof(beamRange) == "number" and beamRange or 90
			local initialEnd = origin + beamDir * range
			local startedAt = os.clock()
			local model = Instance.new("Model")
			model.Name = "StormLightningArcs"
			model.Parent = ClientFX.Folder()
			local outlineColor = typeof(color) == "Color3" and color or OUTLINE_COLOR
			local highlight = Instance.new("Highlight")
			highlight.Name = "StormBeamOutline"
			highlight.Adornee = model
			highlight.FillTransparency = 1
			highlight.OutlineColor = outlineColor
			highlight.OutlineTransparency = STORM_HIGHLIGHT_OUTLINE_TRANSPARENCY
			highlight.Parent = model
			local st = {
				origin = origin,
				dir = beamDir,
				endPos = initialEnd,
				prevEnd = initialEnd,
				targetEnd = initialEnd,
				tickAt = startedAt,
				color = outlineColor,
				coreColor = outlineColor:Lerp(CORE_LILAC, CORE_TINT_MIX),
				range = range,
				startedAt = startedAt,
				endsAt = startedAt + (typeof(duration) == "number" and duration or 2.4),
				untilT = startedAt + (typeof(duration) == "number" and duration or 2.4) + 0.15,
				nextJag = 0,
				nextImpact = 0,
				model = model,
				highlight = highlight,
				tubes = {},
				tubeIndex = 0,
				predictionParams = stormPredictionParams(char),
			}
			stormBeams[char] = st
			local humanoid = char:FindFirstChildOfClass("Humanoid")
			if humanoid then
				st.diedConnection = humanoid.Died:Connect(function()
					if stormBeams[char] == st then
						cleanupStormBeam(char, st)
					end
				end)
			end
			st.ancestryConnection = char.AncestryChanged:Connect(function(_, parent)
				if parent == nil and stormBeams[char] == st then
					cleanupStormBeam(char, st)
				end
			end)
			local orbColor = outlineColor:Lerp(STORM_ORB_TINT, STORM_ORB_TINT_MIX)
			ClientFX.Flash(origin, orbColor, 4, 0.25)
			-- Start the crackle loop locally so every client hears it at the
			-- same instant rather than waiting for server Sound replication.
			local crackle = Instance.new("Sound")
			crackle.Name = "StormLightningCrackle"
			crackle.SoundId = "rbxassetid://9116279358"
			crackle.Volume = 0.42
			crackle.PlaybackSpeed = 0.92
			crackle.Looped = true
			crackle.RollOffMode = Enum.RollOffMode.InverseTapered
			crackle.RollOffMinDistance = 40
			crackle.RollOffMaxDistance = 800
			local beamOriginPart = char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart
			crackle.Parent = beamOriginPart or workspace
			crackle:Play()
			st.crackle = crackle
		end
	elseif kind == "StormBeamTick" then
		local char, origin, endPos, hitSomething = ...
		local st = typeof(char) == "Instance" and stormBeams[char] or nil
		if st and typeof(endPos) == "Vector3" then
			if char ~= localPlayer.Character then
				st.prevEnd = st.endPos
				st.targetEnd = endPos
				st.tickAt = os.clock()
			end
			if typeof(origin) == "Vector3" then
				st.serverOrigin = origin
			end
			if hitSomething == true and os.clock() >= st.nextImpact then
				st.nextImpact = os.clock() + 0.2
				spawnStormImpact(endPos, st.color, BOLT_OUTLINE_WIDTH)
				ClientFX.Flash(endPos, st.color, 2.2, 0.12)
			end
		end
	elseif kind == "StormBeamEnd" then
		local char = ...
		local st = typeof(char) == "Instance" and stormBeams[char] or nil
		if st then
			cleanupStormBeam(char, st)
		end
	elseif kind == "Circle" then
		local cf, color, size, life, style, charge = ...
		if typeof(cf) == "CFrame" then
			spawnCircle(cf, color, size or 2.5, life or 0.6, style or "Fire", charge or 0.3)
		end
	elseif kind == "ShieldHit" then
		local character, position, _, cells, guardKind, impactRadius = ...
		local shield = character and shields[character]
		if guardKind == "Blood" then
			-- A blood tendril caught it (drawn by NewSpellsClient)
			if typeof(position) == "Vector3" then
				elementAccent("Blood", position, Vector3.yAxis, Elements.ForSpell(character, "BloodTendrils"), 1)
			end
		elseif shield and typeof(position) == "Vector3" then
			ShieldFX.Hit(shield, position, cells, impactRadius)
		end
	elseif kind == "ShieldBreak" then
		local character = ...
		local shield = character and shields[character]
		if shield then
			ShieldFX.Break(shield)
			shields[character] = nil
		end
		if character == localPlayer.Character then
			StaffAnim.AddShake(0.8)
		end
	end
end)

------------------------------------------------------------ per frame
local smoothedCF: { [Model]: CFrame } = {}
local shieldCapacityGui: BillboardGui? = nil
local shieldCapacityText: TextLabel? = nil
local shieldCapacityGlow: UIStroke? = nil

local function removeShieldCapacity()
	if shieldCapacityGui then shieldCapacityGui:Destroy() end
	shieldCapacityGui = nil
	shieldCapacityText = nil
	shieldCapacityGlow = nil
end

local function updateShieldCapacity(shield, visible: boolean)
	if not visible then
		removeShieldCapacity()
		return
	end
	if not shieldCapacityGui then
		local gui = Instance.new("BillboardGui")
		gui.Name = "OwnShieldCapacity"
		gui.Size = UDim2.fromOffset(86, 20)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 3.4, 0)
		gui.AlwaysOnTop = true
		gui.Parent = localPlayer:WaitForChild("PlayerGui")
		local label = Instance.new("TextLabel")
		label.Name = "Capacity"
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.GothamMedium
		label.TextSize = 13
		label.TextXAlignment = Enum.TextXAlignment.Center
		label.TextColor3 = Color3.fromRGB(255, 225, 70)
		label.TextStrokeColor3 = Color3.fromRGB(55, 38, 0)
		label.TextTransparency = 0.28
		label.TextStrokeTransparency = 0.55
		label.Text = ""
		label.Parent = gui
		local glow = Instance.new("UIStroke")
		glow.Thickness = 2
		glow.Color = Color3.fromRGB(255, 220, 55)
		glow.Transparency = 0.72
		glow.LineJoinMode = Enum.LineJoinMode.Round
		glow.Parent = label
		shieldCapacityGui = gui
		shieldCapacityText = label
		shieldCapacityGlow = glow
	end
	shieldCapacityGui.Adornee = shield.Center
	local character = localPlayer.Character
	local health = character and character:GetAttribute("ShieldHealth")
	local maximum = character and character:GetAttribute("ShieldMaxHealth")
	if typeof(health) == "number" and typeof(maximum) == "number" then
		shieldCapacityText.Text = string.format("%d / %d", math.ceil(health), math.ceil(maximum))
		shieldCapacityText.TextColor3 = Color3.fromRGB(255, 225, 70)
		shieldCapacityGlow.Color = Color3.fromRGB(255, 220, 55)
	else
		shieldCapacityText.Text = "Shield"
	end
end

local function casterCharacters(): { Model }
	local list = {}
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	for _, npc in ipairs(CollectionService:GetTagged("StaffCaster")) do
		if npc:IsA("Model") and npc:IsDescendantOf(workspace) then
			table.insert(list, npc)
		end
	end
	return list
end

RunService.PreSimulation:Connect(function(dt)
	local now = os.clock()
	local serverNow = workspace:GetServerTimeNow()

	-- Bolts
	for id, b in pairs(bolts) do
		if now - b.Born > 5 then -- high ground can stretch bolt life to 4.5 s
			removeBolt(id)
		elseif not b.Stopped then
			-- Fly forward, curving toward the target like the server does
			b.Dir = steer(b.Dir, b.Pos, b.Target, b.TurnRate, dt)
			local pos = b.Pos + b.Dir * b.Speed * dt
			-- Ease toward the server's latest position so we never drift
			if b.SyncPos then
				local predicted = b.SyncPos + b.SyncDir * b.Speed * math.max(0, serverNow - b.SyncT)
				pos = pos:Lerp(predicted, math.min(1, 6 * dt))
			end
			-- Stop at walls locally; the server's BoltHit plays the impact
			local step = pos - b.Pos
			if step.Magnitude > 0.01 then
				local hit = workspace:Raycast(b.Pos, step, b.Params)
				if hit then
					pos = hit.Position
					b.Pos = pos
					for _, p in ipairs(b.Parts) do
						p.CFrame = CFrame.new(pos)
					end
					stopBolt(b)
					continue
				end
			end
			b.Pos = pos
			local look = CFrame.lookAt(pos, pos + b.Dir)
			local pulse = 1 + math.sin(now * 30 + b.T0) * 0.12
			b.Core.CFrame = look
			b.Glow.CFrame = look
			b.Glow.Size = Vector3.one * 1.5 * b.Scale * pulse
			b.Shell.CFrame = look
			b.Ring.CFrame = look * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(now * 8, 0, 0)
		end
	end

	-- Barrage circles
	for i = #active, 1, -1 do
		local a = active[i]
		local age = now - a.Born
		local alive = age < a.Life
		local cf = a.CFrame
		if age > a.Charge then
			cf = cf * CFrame.new(0, 0, -math.min(0.6, (age - a.Charge) * 4))
		end
		CastCircleFX.Update(a.Circle, cf, alive and a.Style or nil, age / a.Charge, a.Size, now, dt)
		if not alive and not a.Circle.Visible then
			table.remove(active, i)
			if #pool < MAX_BARRAGE_CIRCLES then
				table.insert(pool, a.Circle)
			else
				CastCircleFX.Destroy(a.Circle)
			end
		end
	end

	-- Shields
	local seen = {}
	for _, character in ipairs(casterCharacters()) do
		local root = character:FindFirstChild("HumanoidRootPart")
		if root then
			seen[character] = true
			local up = character:GetAttribute("ShieldUp") ~= nil
			local shield = shields[character]
			if up and not shield then
				local shieldColor = character == localPlayer.Character
					and Color3.fromRGB(255, 220, 55)
					or Elements.Color(character, "Arcane")
				shield = ShieldFX.new(shieldColor)
				shields[character] = shield
			end
			if shield then
				local aim
				if character == localPlayer.Character then
					aim = StaffAnim.GetMouseAim(character)
				else
					local a = character:GetAttribute("StaffAim")
					aim = typeof(a) == "Vector3" and a or nil
				end
				local goal = ShieldShape.GetCFrame(root.CFrame, aim)
				local prev = smoothedCF[character]
				local cf = prev and prev:Lerp(goal, math.min(1, 18 * dt)) or goal
				smoothedCF[character] = cf
				if not ShieldFX.Update(shield, cf, up, now, dt) then
					ShieldFX.Destroy(shield)
					shields[character] = nil
					smoothedCF[character] = nil
				end
				if character == localPlayer.Character then
					updateShieldCapacity(shield, up)
				end
			end
		end
	end
	for character, shield in pairs(shields) do
		if not seen[character] then
			ShieldFX.Destroy(shield)
			shields[character] = nil
			smoothedCF[character] = nil
			if character == localPlayer.Character then removeShieldCapacity() end
		end
	end
end)
