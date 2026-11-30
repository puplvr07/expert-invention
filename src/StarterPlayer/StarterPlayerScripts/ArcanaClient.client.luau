-- Visuals for Ice Spears, Cutting Magic, Steel Petals and Blood Tendrils
-- (the server sends them through SpellFXEv; see ArcanaHan).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Debris = game:GetService("Debris")

local ClientFX = require(ReplicatedStorage:WaitForChild("ClientFX"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local IceShape = require(ReplicatedStorage:WaitForChild("IceShape"))
local PetalShape = require(ReplicatedStorage:WaitForChild("PetalShape"))
local fxEvent = ReplicatedStorage:WaitForChild("SpellFXEv")

-- Pro Sound Effects / Roblox audio
local CUT_SOUND = "rbxassetid://9120769331" -- Wind Whoosh Sonic Boom (pitched high for a sharp slash)
local CUT_AIR_SOUND = "rbxassetid://9113077473" -- Air Whoosh Heavy Bys And Impacts 2
local CUT_SWOOSH = "rbxasset://sounds/swoosh.wav" -- built-in Roblox swoosh
local LASH_SOUND = "rbxassetid://9120769331" -- whoosh
local WIND_GUST = "rbxassetid://6438066124" -- Large Extended Wind Gust

-- Preload spell sounds so first-cast playback never stalls on asset streaming.
task.spawn(function()
	local ContentProvider = game:GetService("ContentProvider")
	local preload = {}
	for _, id in ipairs({ CUT_SOUND, CUT_AIR_SOUND, CUT_SWOOSH, LASH_SOUND, WIND_GUST, PetalShape.BLADE_SOUND }) do
		local s = Instance.new("Sound")
		s.SoundId = id
		table.insert(preload, s)
	end
	pcall(function()
		ContentProvider:PreloadAsync(preload)
	end)
	for _, s in ipairs(preload) do
		s:Destroy()
	end
end)

local function chestOf(model: Instance?): BasePart?
	if typeof(model) ~= "Instance" or not model.Parent then
		return nil
	end
	local p = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	return (p and p:IsA("BasePart")) and p or nil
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

local function fadeModel(model: Model, time: number)
	for _, p in ipairs(model:GetDescendants()) do
		if p:IsA("BasePart") then
			ClientFX.Tween(p, time, { Transparency = 1 })
		end
	end
	Debris:AddItem(model, time + 0.05)
end

------------------------------------------------------------ ice spears
-- Crystals erupting out of the ground, one burst per step of the wave (the
-- server sends each step as the caster steers it). Every crystal is
-- different: length, thickness, lean, twist and tint are all random, and
-- they come in uneven clusters. Each rises up out of the ground, shivers,
-- then sinks back. Cold mist rolls along behind over patches of frost. The
-- end is a great spire that shatters with your IceExplosion.
local rand = Random.new()

local function tint(color: Color3): Color3
	local r = rand:NextNumber()
	if r < 0.35 then
		return color:Lerp(Color3.new(1, 1, 1), rand:NextNumber(0.25, 0.55))
	elseif r > 0.8 then
		return color:Lerp(Color3.fromRGB(40, 90, 200), rand:NextNumber(0.15, 0.35))
	end
	return color
end

-- One crystal rising out of the ground at `base`, leaning along `axis`
local function eruptCrystal(base: Vector3, axis: Vector3, color: Color3, length: number, delay: number, life: number)
	task.delay(delay, function()
		local width = rand:NextNumber(0.6, 1.5)
		local depth = width * rand:NextNumber(0.7, 1.3)
		local icicle = IceShape.Icicle(tint(color), length, width, depth)
		-- Make the visible crystal geometry itself physically solid.
		for _, desc in ipairs(icicle:GetDescendants()) do
			if desc:IsA("BasePart") and desc.Name ~= "Root" then
				desc.CanCollide = true
			end
		end
		local dir = axis.Unit
		local frame = CFrame.lookAt(base, base + dir) * CFrame.Angles(0, 0, rand:NextNumber(0, math.pi * 2))
		local buried = length * 0.62
		local planted = length * 0.18
		icicle:PivotTo(frame * CFrame.new(0, 0, buried))
		icicle.Parent = ClientFX.Folder()
		local rise = rand:NextNumber(0.12, 0.2)
		local t0 = os.clock()
		local conn
		conn = RunService.RenderStepped:Connect(function()
			local t = os.clock() - t0
			if not icicle.Parent or t > life + 0.45 then
				conn:Disconnect()
				icicle:Destroy()
				return
			end
			local out
			if t < rise then
				local k = t / rise
				out = 1 - (1 - k) ^ 3 + math.sin(k * math.pi) * 0.06
			elseif t > life then
				out = math.max(0, 1 - (t - life) / 0.45)
			else
				out = 1
			end
			local shiver = t < rise + 0.1 and (rand:NextNumber(-1, 1) * 0.05) or 0
			local z = buried - (buried - (-length * 0.5 + planted)) * out
			icicle:PivotTo(frame * CFrame.new(shiver, shiver, z))
		end)
	end)
end

local function mist(pos: Vector3, amount: number, size: number)
	local holder = ClientFX.Part({ Transparency = 1, Size = Vector3.one * 0.2 })
	holder.CFrame = CFrame.new(pos + Vector3.new(0, 0.8, 0))
	holder.Parent = ClientFX.Folder()
	local e = ClientFX.Emitter(holder, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(Color3.fromRGB(235, 246, 255), Color3.fromRGB(190, 220, 245)),
		LightEmission = 0.25,
		LightInfluence = 0.6,
		Lifetime = NumberRange.new(1.6, 2.6),
		Speed = NumberRange.new(1, 3.5),
		SpreadAngle = Vector2.new(80, 15),
		Drag = 1.5,
		Acceleration = Vector3.new(0, 0.6, 0),
		Rotation = NumberRange.new(0, 360),
		RotSpeed = NumberRange.new(-20, 20),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size * 0.6), NumberSequenceKeypoint.new(1, size * 1.8) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(0.2, 0.55), NumberSequenceKeypoint.new(1, 1) }),
	})
	e:Emit(amount)
	Debris:AddItem(holder, 2.8)
end

local function frostPatch(pos: Vector3, color: Color3, size: number, life: number)
	local patch = ClientFX.Part({ Shape = Enum.PartType.Cylinder, Material = Enum.Material.Ice, Transparency = 0.35,
		Color = color:Lerp(Color3.new(1, 1, 1), 0.55), Size = Vector3.new(0.12, size, size * rand:NextNumber(0.7, 1)) })
	patch.CFrame = CFrame.new(pos + Vector3.new(0, 0.06, 0)) * CFrame.Angles(0, rand:NextNumber(0, math.pi * 2), math.pi / 2)
	patch.Parent = ClientFX.Folder()
	task.delay(life, function()
		ClientFX.Tween(patch, 0.6, { Transparency = 1 })
	end)
	Debris:AddItem(patch, life + 0.65)
end

-- One step of the wave at `p`. `k` = 0 near the caster .. 1 at full range.
local function iceStep(p: Vector3, dir: Vector3, color: Color3, k: number, index: number)
	local side = dir:Cross(Vector3.yAxis).Unit
	local life = 3.5 + 1.0 * k
	if index == 1 then
		ClientFX.Sound(IceShape.FORM_SOUND, p, 0.7, 1.1, 1.6)
	end
	frostPatch(p + side * rand:NextNumber(-1, 1), color, 4 + 4 * k, life)
	mist(p, 3 + math.floor(3 * k), 3 + 3 * k)
	-- From half a body (~2.5 studs) up to about twice a body (~10 studs)
	local main = (2.5 + 7.5 * k ^ 1.2) * rand:NextNumber(0.85, 1.15)
	local lean = Vector3.yAxis * 2 + dir * rand:NextNumber(0.5, 1.3) + side * rand:NextNumber(-0.5, 0.5)
	eruptCrystal(p + side * rand:NextNumber(-0.6, 0.6), lean, color, main, 0, life)
	for _ = 1, rand:NextInteger(1, 4) do
		local s = rand:NextNumber(-1, 1)
		local offset = side * s * (1 + 1.5 * k) + dir * rand:NextNumber(-1.2, 1.2)
		local tilt = Vector3.yAxis * rand:NextNumber(1.2, 2.2) + side * s * rand:NextNumber(0.6, 1.4) + dir * rand:NextNumber(-0.2, 0.8)
		eruptCrystal(p + offset, tilt, color, main * rand:NextNumber(0.3, 0.7), rand:NextNumber(0, 0.08), life * rand:NextNumber(0.85, 1))
	end
	ClientFX.Sparks(p + Vector3.new(0, 1, 0), Color3.fromRGB(220, 245, 255), 5, 10)
	if index % 3 == 0 then
		ClientFX.Sound(IceShape.CRACKLE_SOUND, p, 0.25 + 0.2 * k, rand:NextNumber(1.1, 1.5) - 0.3 * k, 0.6)
	end
	if index % 4 == 2 then
		ClientFX.Sound(IceShape.CRYSTAL_SOUND, p, 0.32, rand:NextNumber(0.92, 1.12), 1.1)
	end
	shakeIfNear(p, 0.15 + 0.25 * k, 30)
end

-- The end of the wave: a great spire ringed by shards, then it shatters
local function iceEnd(p: Vector3, dir: Vector3, color: Color3)
	local side = dir:Cross(Vector3.yAxis).Unit
	eruptCrystal(p + dir * 1.5, Vector3.yAxis * 3 + dir * 0.9, color, 12, 0, 0.9)
	for a = 1, 3 do
		local ang = a / 3 * math.pi * 2 + rand:NextNumber(-0.4, 0.4)
		local out = side * math.cos(ang) + dir * math.sin(ang)
		eruptCrystal(p + out * 2.5, Vector3.yAxis * 2 + out * 1.2, color, rand:NextNumber(6, 8.5), 0.05, 0.85)
	end
	mist(p, 10, 7)
	task.delay(0.15, function()
		local played, hadSound = ClientFX.EmitModel("IceExplosion", CFrame.lookAt(p + Vector3.new(0, 3, 0), p + Vector3.new(0, 3, 0) + dir), 1.4)
		if not hadSound then
			ClientFX.Sound(IceShape.SHATTER_SOUND, p, 0.6, 1, 1.2)
		end
		if not played then
			ClientFX.Puff(p + Vector3.new(0, 3, 0), Color3.fromRGB(235, 248, 255), 14, 2)
		end
		shakeIfNear(p, 0.6, 50)
	end)
end

------------------------------------------------------------ cutting magic
-- A bright crescent where the staff swings, a sheet of light along the
-- whole cut, and gashes wherever it passed through.
local function cutSound(origin: Vector3, dir: Vector3)
	ClientFX.Sound(CUT_SOUND, origin, 1.8, 1.9, 0.45, true)
	ClientFX.Sound(CUT_AIR_SOUND, origin + dir * 0.6, 1.6, 1.5, 0.45, true)
	ClientFX.Sound(CUT_SWOOSH, origin, 1.4, 2.0, 0.35, true)
end

local function cut(origin: Vector3, finish: Vector3, color: Color3, slits: { Vector3 })
	local length = (finish - origin).Magnitude
	if length < 0.5 then
		return
	end
	local dir = (finish - origin).Unit
	local tilt = math.rad(math.random(-35, 35))
	local frame = CFrame.lookAt(origin, finish) * CFrame.Angles(0, 0, tilt)
	local edge = Color3.new(1, 1, 1) -- all-white cut, no dark layers

	-- Crescent swing in front of the caster
	for i = 0, 10 do
		task.delay(i * 0.008, function()
			local a = math.rad(-70 + i * 14)
			local cf = frame * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -3.2)
			local seg = ClientFX.Part({ Color = edge, Transparency = 0.05, Size = Vector3.new(0.12, 0.12 + 0.5 * math.sin(i / 10 * math.pi), 1.4) })
			seg.CFrame = cf * CFrame.Angles(0, math.rad(90), 0)
			seg.Parent = ClientFX.Folder()
			ClientFX.Tween(seg, 0.3, { Transparency = 1, Size = Vector3.new(0.04, 0.04, 1.8) })
			Debris:AddItem(seg, 0.32)
		end)
	end
	-- The cut itself: a thin, bright sheet and a lingering line of light
	local mid = origin:Lerp(finish, 0.5)
	local sheet = ClientFX.Part({ Color = Color3.new(1, 1, 1), Transparency = 0.1, Size = Vector3.new(0.06, 5, length) })
	sheet.CFrame = CFrame.lookAt(mid, finish) * CFrame.Angles(0, 0, tilt)
	sheet.Parent = ClientFX.Folder()
	ClientFX.Tween(sheet, 0.18, { Transparency = 1, Size = Vector3.new(0.02, 0.6, length) })
	Debris:AddItem(sheet, 0.2)
	local line = ClientFX.Part({ Color = edge, Transparency = 0, Size = Vector3.new(0.18, 0.18, length) })
	line.CFrame = CFrame.lookAt(mid, finish)
	line.Parent = ClientFX.Folder()
	local glow = Instance.new("PointLight")
	glow.Color = edge
	glow.Range = 14
	glow.Brightness = 3
	glow.Parent = line
	ClientFX.Tween(line, 0.7, { Transparency = 1, Size = Vector3.new(0.03, 0.03, length) })
	ClientFX.Tween(glow, 0.5, { Brightness = 0 })
	Debris:AddItem(line, 0.75)
	-- Air streaks racing along the cut
	ClientFX.Streaks(origin + dir * 3, dir, edge, 24, 8, 140)
	-- Your slash effects: a big slash at the staff, smaller ones along the cut
	ClientFX.EmitModel("Slash-01", CFrame.lookAt(origin + dir * 3, origin + dir * 4) * CFrame.Angles(0, 0, tilt), 1.3, "White")
	local along = math.min(6, math.floor(length / 18))
	for i = 1, along do
		task.delay(i * 0.02, function()
			ClientFX.EmitModel("Slashes-01", CFrame.lookAt(origin + dir * (i * length / (along + 1)), finish) * CFrame.Angles(0, 0, tilt), 1, "White")
		end)
	end
	for _, p in ipairs(slits) do
		task.delay((p - origin).Magnitude / 900, function()
			ClientFX.EmitModel("Slash-Impact-01", CFrame.new(p), 1.2, "White")
			-- A glowing gash and a spray of sparks where it cut through
			for k = -1, 1, 2 do
				local gash = ClientFX.Part({ Color = edge, Size = Vector3.new(0.14, 0.14, 4.5) })
				gash.CFrame = CFrame.lookAt(p, p + dir) * CFrame.Angles(0, math.rad(90), tilt + k * 0.02) * CFrame.new(0, k * 0.08, 0)
				gash.Parent = ClientFX.Folder()
				ClientFX.Tween(gash, 0.9, { Transparency = 1 })
				Debris:AddItem(gash, 0.95)
			end
			ClientFX.Flash(p, edge, 3, 0.15)
			ClientFX.Sparks(p, edge, 14, 30)
		end)
	end
	shakeIfNear(origin, 0.45, 30)
end

-- A severed limb: a burst of blood where it came off
local function sever(pos: Vector3, color: Color3)
	-- Your blood effects, if they're in SpellModels
	local a = ClientFX.EmitModel("Blood-01", CFrame.new(pos), 1)
	local b = ClientFX.EmitModel("Blood-02", CFrame.new(pos), 1, nil, 25)
	if a or b then
		return
	end
	ClientFX.Puff(pos, color, 8, 0.9)
	for _ = 1, 12 do
		local drop = ClientFX.Part({ Shape = Enum.PartType.Ball, Material = Enum.Material.SmoothPlastic, Color = color,
			Size = Vector3.one * (0.15 + math.random() * 0.25) })
		drop.CFrame = CFrame.new(pos)
		drop.Parent = ClientFX.Folder()
		local dir = Vector3.new(math.random() - 0.5, math.random() * 0.8, math.random() - 0.5).Unit
		ClientFX.Tween(drop, 0.5, { CFrame = CFrame.new(pos + dir * (2 + math.random() * 3) - Vector3.new(0, 2.5, 0)), Transparency = 1 })
		Debris:AddItem(drop, 0.55)
	end
end

------------------------------------------------------------ steel petals
-- Daisies spring up around the caster; their petals and leaves lift away,
-- stream to the target, turn into blades of steel and slash around it, then
-- scatter away once they've done their cutting.
local function petals(character: Model, target: Model, color: Color3, t0: number, travel: number, swarm: number)
	local from = chestOf(character)
	local to = chestOf(target)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not from or not to or not root or not root:IsA("BasePart") then
		return
	end
	-- A tap releases a light breeze with the first petals.
	ClientFX.Sound(WIND_GUST, from.Position, 0.34, 1.08, 1.3, nil, 0.85)
	local feet = root.Position - Vector3.new(0, 3, 0)
	-- The flower field
	local flowers = {}
	for i = 1, 9 do
		local a = (i / 9) * math.pi * 2 + math.random() * 0.4
		local r = 2.5 + math.random() * 3
		local daisy = PetalShape.Daisy(0.9 + math.random() * 0.5)
		daisy:PivotTo(CFrame.new(feet + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)) * CFrame.Angles(0, math.random() * 6, 0))
		daisy:ScaleTo(0.05)
		daisy.Parent = ClientFX.Folder()
		table.insert(flowers, daisy)
	end

	local count = 30
	local pieces = {}
	for i = 1, count do
		local model = (i % 5 == 0) and PetalShape.Leaf() or PetalShape.Petal(i % 3 == 0)
		local flower = flowers[(i % #flowers) + 1]
		model:PivotTo(flower:GetPivot() * CFrame.new(0, 0.7, 0))
		model.Parent = ClientFX.Folder()
		pieces[i] = { Model = model, Seed = math.random() * 100, R = 2.6 + math.random() * 2.4, H = (math.random() - 0.5) * 4,
			Speed = 3 + math.random() * 3, Start = flower:GetPivot().Position + Vector3.new(0, 0.7, 0) }
	end
	local start = os.clock() - math.max(0, workspace:GetServerTimeNow() - t0)
	local steel = false
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local age = os.clock() - start
		local tc = chestOf(target) or to
		local center = tc.Position
		-- Flowers bloom fast, then wilt
		for _, f in ipairs(flowers) do
			if f.Parent then
				local s = age < 0.2 and age / 0.2 or (age > travel + 0.6 and math.max(0.05, 1 - (age - travel - 0.6) / 0.5) or 1)
				f:ScaleTo(math.max(0.05, s))
			end
		end
		if age > travel + swarm + 0.4 or not from.Parent then
			conn:Disconnect()
			for _, d in ipairs(pieces) do
				fadeModel(d.Model, 0.15)
			end
			for _, f in ipairs(flowers) do
				f:Destroy()
			end
			return
		end
		if not steel and age >= travel then
			-- The petals become blades of steel
			steel = true
			for _, d in ipairs(pieces) do
				local cf = d.Model:GetPivot()
				d.Model:Destroy()
				d.Model = PetalShape.Blade(color, 1.5 + math.random() * 0.6)
				d.Model:PivotTo(cf)
				d.Model.Parent = ClientFX.Folder()
			end
			ClientFX.Flash(center, Color3.new(1, 1, 1), 5, 0.15)
			ClientFX.Sound(PetalShape.BLADE_SOUND, center, 0.5, 1.2, 0.8)
		end
		for i, d in ipairs(pieces) do
			local a = d.Seed + age * d.Speed
			local orbit = center + Vector3.new(math.cos(a) * d.R, d.H + math.sin(a * 1.7) * 0.8, math.sin(a) * d.R)
			local pos
			if age < 0.25 then
				-- Lifting off the flowers
				pos = d.Start + Vector3.new(0, age * 6, 0)
			elseif age < travel then
				-- Drift to the target on the wind, in a loose stream
				local k = (age - 0.25) / math.max(0.05, travel - 0.25)
				local arc = Vector3.new(0, math.sin(k * math.pi) * 5, 0)
				pos = (d.Start + Vector3.new(0, 1.5, 0)):Lerp(orbit, k * k) + arc
					+ Vector3.new(math.noise(d.Seed, age * 3), math.noise(age * 2, d.Seed), math.noise(age * 3, d.Seed)) * 1.5
			elseif age > travel + swarm then
				-- Done cutting: the blades scatter outward on the wind
				local k = math.clamp((age - travel - swarm) / 0.4, 0, 1)
				pos = orbit + (orbit - center).Unit * k * 6 + Vector3.new(0, k * 2, 0)
			else
				pos = orbit
			end
			local heading = Vector3.new(-math.sin(a), 0.25 * math.sin(a * 2), math.cos(a))
			d.Model:PivotTo(CFrame.lookAt(pos, pos + heading) * CFrame.Angles(0, 0, age * (steel and 10 or 4) + d.Seed))
		end
		-- Sparks and ringing as the blades cut
		if steel and age < travel + swarm and math.random() < 0.3 then
			ClientFX.Sparks(center + Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 3, Color3.fromRGB(255, 235, 200), 5, 22)
			if math.random() < 0.25 then
				ClientFX.Sound(PetalShape.BLADE_SOUND, center, 0.15, 1.6 + math.random() * 0.4, 0.4)
			end
		end
	end)
end

------------------------------------------------------------ blood tendrils
-- Three tendrils of raw flesh, each ONE continuous chain that starts inside
-- the caster's body. At rest they writhe a short way out of the back and
-- shoulders. When they strike, each one grows out from the body - the tip
-- racing ahead, the rest of the tendril following behind it, still attached -
-- zig-zags to the target, wraps it and holds it while it's pinned to a wall
-- or the ground, then shrinks back into the body.
local BLOOD_RED = Color3.fromRGB(78, 8, 12)
local BLOOD_DARK = Color3.fromRGB(48, 4, 8)
local BLOOD_BRIGHT = Color3.fromRGB(110, 18, 22)
local SEGMENTS = 52
local REST_LENGTH = 6
local THICKNESS = 0.72 -- ~0.8 studs max thickness (each tendril has its own scale)
local RETRACT_TIME = 0.3
-- Where the three tendrils grow from: { body part, offset inside it, outward direction (local), thickness scale, rest length }
-- Sprouting from the front (-Z) in varied directions so other mages can blast them right away.
local SOURCES = {
	{ "UpperTorso", Vector3.new(0.55, 0.45, -0.25), Vector3.new(0.75, 0.55, -1.0), 1.05, 7.2 },
	{ "UpperTorso", Vector3.new(-0.6, 0.15, -0.25), Vector3.new(-0.85, 0.18, -1.0), 0.72, 5.2 },
	{ "LowerTorso", Vector3.new(0.25, 0.1, -0.25), Vector3.new(0.42, 0.12, -1.0), 0.88, 5.8 },
}
-- Where on the target each one takes hold (relative to their chest)
local GRABS = { Vector3.new(1.0, 0.5, 0), Vector3.new(-1.0, 0.5, 0), Vector3.new(0, -1.3, 0) }

-- Solidified liquid blood: deep crimson SmoothPlastic without specular seam lines.
local function chunk(color: Color3, shape: Enum.PartType): Part
	return ClientFX.Part({
		Shape = shape,
		Material = Enum.Material.SmoothPlastic,
		Color = color,
		Reflectance = 0,
		CastShadow = true,
		Size = Vector3.one,
	})
end

type Chain = { Segs: { Part }, Knots: { Part }, Lump: { number } }
-- A blood stream: seamless circular cylinders + matching sphere joints so it
-- reads as one continuous smooth body, with a single tapered spike at the tip.
local function makeChain(folder: Instance): Chain
	local chain: Chain = { Segs = {}, Knots = {}, Lump = {} }
	local seed = math.random() * 100
	for i = 1, SEGMENTS do
		local seg
		if i == SEGMENTS then
			seg = chunk(BLOOD_RED, Enum.PartType.Block)
			local mesh = Instance.new("SpecialMesh")
			mesh.MeshType = Enum.MeshType.Sphere
			mesh.Parent = seg
		else
			seg = chunk(BLOOD_RED, Enum.PartType.Cylinder)
		end
		seg.Parent = folder
		local knot = chunk(BLOOD_RED, Enum.PartType.Ball)
		knot.Parent = folder
		chain.Segs[i] = seg
		chain.Knots[i] = knot
		-- Very gradual swell/pinch (<1% step per segment) so it never shows ledges.
		local n = math.noise(seed + i * 0.08, seed * 0.7)
		chain.Lump[i] = math.clamp(1.0 + n * 0.22, 0.82, 1.18)
	end
	return chain
end

-- Places the chain along `points` (SEGMENTS + 1 of them, from the body out)
local function layChain(chain: Chain, points: { Vector3 }, parts: { BasePart }, cframes: { CFrame }, scale: number)
	for i = 1, SEGMENTS - 1 do
		local a, b = points[i], points[i + 1]
		local t = (i - 1) / math.max(1, SEGMENTS - 2)
		local thick = THICKNESS * scale * (1.0 - 0.16 * t) * chain.Lump[i]
		local len = (b - a).Magnitude
		local seg, knot = chain.Segs[i], chain.Knots[i]
		-- Circular cylinder + exact-diameter sphere joint at `a` = zero protruding edges.
		seg.Size = Vector3.new(math.max(0.02, len), thick, thick)
		knot.Size = Vector3.one * thick
		table.insert(parts, seg)
		local look = len > 0.01 and CFrame.lookAt((a + b) / 2, b) or CFrame.new((a + b) / 2)
		table.insert(cframes, look * CFrame.Angles(0, math.pi / 2, 0))
		table.insert(parts, knot)
		table.insert(cframes, CFrame.new(a))
	end
	-- Single sharp needle-like point at the end
	local tipA, tipB = points[SEGMENTS], points[SEGMENTS + 1]
	local tipVec = tipB - tipA
	if tipVec.Magnitude < 0.01 then
		tipVec = tipB - points[SEGMENTS - 1]
	end
	local tipDir = tipVec.Magnitude > 0.01 and tipVec.Unit or Vector3.zAxis
	local tipThick = THICKNESS * scale * 0.84 * chain.Lump[SEGMENTS - 1]
	local tipLen = math.max(tipThick * 4.2, tipVec.Magnitude * 2.2)
	local tipSeg, tipKnot = chain.Segs[SEGMENTS], chain.Knots[SEGMENTS]
	tipSeg.Size = Vector3.new(tipThick, tipThick, tipLen * 2)
	tipKnot.Size = Vector3.one * tipThick
	table.insert(parts, tipKnot)
	table.insert(cframes, CFrame.new(tipA))
	table.insert(parts, tipSeg)
	table.insert(cframes, CFrame.lookAt(tipA, tipA + tipDir))
end

type Tendril = { Source: { any }, Chain: Chain, Seed: number, ZigSeed: number, Grab: Vector3, Scale: number, RestLen: number }
type Strike = { Target: Instance, Last: Vector3, Start: number, Reach: number, Hold: number }
local tendrils: { [Model]: any } = {}

local function sourcePoint(character: Model, src: { any }): (Vector3, Vector3)
	local part = character:FindFirstChild(src[1]) or character:FindFirstChild("Torso") or character:FindFirstChild("HumanoidRootPart")
	if not part or not part:IsA("BasePart") then
		return Vector3.zero, Vector3.zAxis
	end
	local cf = part.CFrame
	return cf:PointToWorldSpace(src[2]), cf:VectorToWorldSpace(src[3]).Unit
end

-- Points of a tendril from `base` toward `goal`. `reach` (0..1) is how far
-- the tip has grown; the tendril is always attached at `base`. Near the body
-- it leaves along `out` (so it visibly grows out of the back/shoulder),
-- then bends toward the target and zig-zags the rest of the way.
local function tendrilPoints(base: Vector3, out: Vector3, goal: Vector3, reach: number, seed: number, _now: number): { Vector3 }
	local pts = table.create(SEGMENTS + 1)
	local path = goal - base
	local dist = math.max(0.5, path.Magnitude)
	local dir = path.Magnitude > 0.01 and path.Unit or out
	local s1 = dir:Cross(Vector3.yAxis)
	s1 = s1.Magnitude > 0.05 and s1.Unit or Vector3.xAxis
	local s2 = s1:Cross(dir).Unit
	local zig = math.clamp(dist * 0.22, 2.5, 9.0)
	local tipDist = dist * reach
	local corners = 7
	local cornerOffsets = table.create(corners + 1)
	cornerOffsets[0] = Vector3.zero
	cornerOffsets[corners] = Vector3.zero
	local angle = seed * 2.3
	for c = 1, corners - 1 do
		-- Step roughly opposite the previous kink with random spread so each
		-- corner snaps in a different direction (up, down, left, right, diagonal).
		angle += math.pi + math.noise(seed * 0.17 + c * 2.9, seed * 0.53) * math.pi * 1.3
		local amp = zig * (0.75 + 0.5 * math.abs(math.noise(seed * 0.23, c * 1.9))) * math.sin(math.pi * (c / corners))
		cornerOffsets[c] = (s1 * math.cos(angle) + s2 * math.sin(angle)) * amp
	end
	local minY = math.min(base.Y, goal.Y) - 1.8
	for i = 0, SEGMENTS do
		local u = i / SEGMENTS -- 0 at the body, 1 at the tip
		local d = tipDist * u
		local along = base + dir * d
		-- Fan outward along `out` widely before converging on the target
		local leave = math.clamp(1 - d / 14, 0, 1)
		local p = along + out * (math.min(d, 7) * leave)
		-- Smooth multi-directional zig-zags, kept above ground
		local zt = math.clamp(d / dist, 0, 1)
		local pos = zt * corners
		local c0 = math.min(corners - 1, math.floor(pos))
		local frac = pos - c0
		frac = frac * frac * (3 - 2 * frac)
		local zz = cornerOffsets[c0]:Lerp(cornerOffsets[c0 + 1], frac)
		local pt = p + zz
		if pt.Y < minY then
			pt = Vector3.new(pt.X, minY, pt.Z)
		end
		pts[i + 1] = pt
	end
	-- Light smoothing pass so bends flow cleanly without sharp kinks
	for _ = 1, 2 do
		for i = 2, SEGMENTS do
			pts[i] = pts[i - 1] * 0.25 + pts[i] * 0.5 + pts[i + 1] * 0.25
		end
	end
	return pts
end

-- At rest: a static curved stream of blood suspended out of the body (no wiggling)
local function restPoints(base: Vector3, out: Vector3, length: number, seed: number, _now: number): { Vector3 }
	local pts = table.create(SEGMENTS + 1)
	local side = out:Cross(Vector3.yAxis)
	side = side.Magnitude > 0.05 and side.Unit or Vector3.xAxis
	local up = side:Cross(out).Unit
	local bend1 = math.sin(seed * 1.7) * 0.65
	local bend2 = math.cos(seed * 2.3) * 0.45
	for i = 0, SEGMENTS do
		local u = i / SEGMENTS
		pts[i + 1] = base + out * length * u + side * (bend1 * u) + up * (bend2 * u) - Vector3.new(0, u * u * 0.45, 0)
	end
	return pts
end

local function tendrilsOff(character: Model)
	local t = tendrils[character]
	if not t then
		return
	end
	tendrils[character] = nil
	t.Conn:Disconnect()
	if t.Sound then
		t.Sound:Destroy()
	end
	for _, td in ipairs(t.List) do
		for _, list in ipairs({ td.Chain.Segs, td.Chain.Knots }) do
			for _, p in ipairs(list) do
				ClientFX.Tween(p, 0.25, { Size = Vector3.one * 0.05, Transparency = 1 })
			end
		end
	end
	Debris:AddItem(t.Folder, 0.3)
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		ClientFX.EmitModel("Blood-02", CFrame.new(root.Position), 0.8, nil, 14)
	end
end

local function tendrilsOn(character: Model, _color: Color3) -- always flesh and blood
	tendrilsOff(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local folder = Instance.new("Folder")
	folder.Name = "BloodTendrils"
	folder.Parent = ClientFX.Folder()
	local list: { Tendril } = {}
	for i, src in ipairs(SOURCES) do
		table.insert(list, { Source = src, Chain = makeChain(folder), Seed = math.random() * 100, ZigSeed = math.random() * 100, Grab = GRABS[i], Scale = src[4], RestLen = src[5] })
	end
	ClientFX.EmitModel("Blood-01", CFrame.new(root.Position), 1)

	local state = { List = list, Sound = nil :: Sound?, Folder = folder, Strike = nil :: any, Conn = nil :: any, LastFrame = nil :: number? }
	local start = os.clock()
	local parts, cframes = {}, {}
	state.Conn = RunService.RenderStepped:Connect(function()
		if not root.Parent then
			tendrilsOff(character)
			return
		end
		local now = os.clock()
		local grow = math.clamp((now - start) / 0.35, 0, 1) -- they push out of the body when raised

		table.clear(parts)
		table.clear(cframes)
		-- How far the strike has got is decided by the server (spells can hack
		-- the tendrils back); we ease toward it so cuts look like a jolt
		local strike: any = state.Strike
		local reach = 0
		if strike then
			local goal = strike.Retracting and 0 or strike.Goal
			local rate = strike.Retracting and (1 / RETRACT_TIME) or 6
			local frameDt = math.min(0.1, now - (state.LastFrame or now))
			if strike.Retracting then
				strike.Shown = math.max(0, strike.Shown - rate * frameDt)
			else
				strike.Shown += (goal - strike.Shown) * math.min(1, rate * frameDt)
			end
			reach = strike.Shown
			if strike.Retracting and strike.Shown < 0.03 then
				state.Strike = nil
				strike = nil
			else
				-- Follow the target while it's dragged and pinned
				local chest = chestOf(strike.Target)
				if chest then
					strike.Last = chest.Position
				end
			end
		end
		for _, td in ipairs(list) do
			local base, out = sourcePoint(character, td.Source)
			local pts
			if strike and reach > 0.02 then
				pts = tendrilPoints(base, out, strike.Last + td.Grab, reach, td.ZigSeed, now)
				-- While pulling back in, blend into the resting shape
				if strike.Retracting then
					local rest = restPoints(base, out, td.RestLen, td.Seed, now)
					local w = math.clamp(1 - reach * 3, 0, 1)
					for i = 1, #pts do
						pts[i] = pts[i]:Lerp(rest[i], w)
					end
				end
			else
				pts = restPoints(base, out, td.RestLen * grow, td.Seed, now)
			end
			layChain(td.Chain, pts, parts, cframes, td.Scale)
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		state.LastFrame = now
	end)
	tendrils[character] = state
end

-- All three tendrils strike `target` together and hold on while it's pinned
local function strike(character: Model, target: Instance, pos: Vector3, _color: Color3)
	local t = tendrils[character]
	if not t then
		return
	end
	for _, td in ipairs(t.List) do
		td.ZigSeed = math.random() * 100
		local base = sourcePoint(character, td.Source)
		ClientFX.EmitModel("Blood-02", CFrame.new(base), 0.6, nil, 5)
	end
	t.Strike = { Target = target, Last = pos, Goal = 0, Shown = 0, Retracting = false }
	ClientFX.Sound(LASH_SOUND, pos, 0.45, 0.9, 0.8)
end

-- The server says how far the tendrils have reached (0..1)
local function strikeReach(character: Model, reach: number)
	local t = tendrils[character]
	local s = t and t.Strike
	if s and not s.Retracting then
		s.Goal = math.clamp(reach, 0, 1)
	end
end

-- A spell hacked a piece off: chunks of flesh fly, the tendrils jolt back
local function strikeCut(character: Model, pos: Vector3)
	for _ = 1, 6 do
		local piece = ClientFX.Part({ Material = Enum.Material.Leather, Color = BLOOD_RED:Lerp(BLOOD_DARK, math.random() * 0.5),
			Size = Vector3.new(0.5, 0.45, 0.7) * (0.7 + math.random() * 0.6), CastShadow = true })
		piece.CFrame = CFrame.new(pos) * CFrame.Angles(math.random() * 6, math.random() * 6, 0)
		piece.Anchored = false
		piece.CanCollide = true
		piece.Parent = ClientFX.Folder()
		piece.AssemblyLinearVelocity = Vector3.new(math.random(-15, 15), math.random(8, 22), math.random(-15, 15))
		task.delay(1.6, function()
			ClientFX.Tween(piece, 0.4, { Transparency = 1 })
		end)
		Debris:AddItem(piece, 2.1)
	end
	if not ClientFX.EmitModel("Blood-Punch-01", CFrame.new(pos), 0.8) then
		sever(pos, BLOOD_RED)
	end
	ClientFX.EmitModel("Blood-02", CFrame.new(pos), 0.8, nil, 14)
	local t = tendrils[character]
	if t and t.Strike then
		-- A visible jolt backwards (the server's next update sets the real reach)
		t.Strike.Shown = math.max(0, t.Strike.Shown - 0.15)
	end
end

-- They seized the target
local function strikeGrab(_character: Model, pos: Vector3)
	if not ClientFX.EmitModel("Blood-Punch-01", CFrame.new(pos), 1) then
		sever(pos, BLOOD_RED)
	end
	ClientFX.EmitModel("Blood-02", CFrame.new(pos), 0.9, nil, 16)
	ClientFX.Sound(LASH_SOUND, pos, 0.5, 1.4, 0.6)
end

local function strikeRetract(character: Model)
	local t = tendrils[character]
	if t and t.Strike then
		t.Strike.Retracting = true
	end
end

------------------------------------------------------------ steel petals: charge
-- Holding the spell gathers petals into a spinning storm around the caster
-- that grows and speeds up; letting go blasts them out as slicing blades.
local charging: { [Model]: { Conn: RBXScriptConnection, Pieces: { any }, Start: number, Sound: Sound? } } = {}

local function petalChargeEnd(character: Model)
	local c = charging[character]
	if not c then
		return
	end
	charging[character] = nil
	c.Conn:Disconnect()
	if c.Sound then
		ClientFX.Tween(c.Sound, 0.12, { Volume = 0 })
		task.delay(0.14, function()
			if c.Sound and c.Sound.Parent then
				c.Sound:Stop()
				c.Sound:Destroy()
			end
		end)
	end
	for _, d in ipairs(c.Pieces) do
		fadeModel(d.Model, 0.12)
	end
end

local function petalCharge(character: Model, color: Color3, t0: number, maxTime: number)
	petalChargeEnd(character)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local MAX = 48
	local pieces = {}
	local start = os.clock() - math.max(0, workspace:GetServerTimeNow() - t0)
	local lastGust = 0
	local wind = Instance.new("Sound")
	wind.Name = "PetalChargeWind"
	wind.SoundId = WIND_GUST
	wind.Looped = true
	wind.Volume = 0.14
	wind.PlaybackSpeed = 0.8
	ClientFX.ApplyRolloff(wind)
	wind.Parent = root
	wind:Play()
	local conn = RunService.RenderStepped:Connect(function()
		if not root.Parent then
			petalChargeEnd(character)
			return
		end
		local age = os.clock() - start
		local k = math.clamp(age / maxTime, 0, 1)
		wind.Volume = 0.14 + 0.1 * k
		wind.PlaybackSpeed = 0.8 + 0.12 * k
		-- More petals gather the longer it's held
		local want = math.floor(8 + (MAX - 8) * k)
		while #pieces < want do
			local model = (#pieces % 6 == 0) and PetalShape.Leaf() or PetalShape.Petal(#pieces % 3 == 0)
			model.Parent = ClientFX.Folder()
			table.insert(pieces, { Model = model, Seed = math.random() * 100, R = 2.5 + math.random() * 2.5, H = (math.random() - 0.4) * 4, Born = age })
		end
		local spin = 2.5 + 9 * k
		for _, d in ipairs(pieces) do
			local a = d.Seed + age * spin * (0.8 + (d.Seed % 1) * 0.4)
			-- They fly in from further out, then tighten into the storm
			local arrive = math.clamp((age - d.Born) / 0.35, 0, 1)
			local r = d.R * (1 - 0.25 * k) + (1 - arrive) * 8
			local pos = root.Position + Vector3.new(math.cos(a) * r, d.H * (1 - 0.4 * k), math.sin(a) * r)
			local heading = Vector3.new(-math.sin(a), 0.1, math.cos(a))
			d.Model:PivotTo(CFrame.lookAt(pos, pos + heading) * CFrame.Angles(0, 0, age * 8 + d.Seed))
		end
		-- Gusts of wind and light swirling in as it builds
		if age - lastGust > 0.45 - 0.25 * k then
			lastGust = age
			ClientFX.EmitModel("Wind-01", CFrame.new(root.Position), 0.6 + 0.6 * k, "White")
			if k > 0.6 then
				ClientFX.EmitModel("Charge-01", CFrame.new(root.Position), 0.5 + 0.5 * k, Color3.fromRGB(255, 205, 220), 2)
			end
		end
	end)
	charging[character] = { Conn = conn, Pieces = pieces, Start = start, Sound = wind }
end

-- The release: a cone of petals bursting out (the server fires the steel
-- blades that actually cut)
-- The release: a stream of petals carried on pink wind ribbons, rushing
-- forward and straight through whoever is in the way (the server does the
-- cutting). A small burst of your PetalExplosion, tinted petal pink, marks
-- where it ends.
local PETAL_TINT = Color3.fromRGB(255, 160, 200)
local function petalBlast(origin: Vector3, dir: Vector3, _color: Color3, power: number, speed: number, range: number, radius: number, t0: number)
	local lag = math.max(0, workspace:GetServerTimeNow() - (t0 or workspace:GetServerTimeNow()))
	local frame = CFrame.lookAt(origin, origin + dir)
	-- The charge is a quiet swirl; once fired, the petals leave with a strong gust.
	ClientFX.Sound(WIND_GUST, origin, 0.88 + 0.18 * power, 1.12, 2.4, nil, 0.85)
	local folder = ClientFX.Folder()
	-- Wind ribbons: glowing trails weaving along the path
	local ribbons = {}
	for i = 1, 3 + math.floor(power * 2) do
		local head = ClientFX.Part({ Transparency = 1, Size = Vector3.one * 0.2 })
		head.CFrame = frame
		head.Parent = folder
		local a0 = Instance.new("Attachment")
		a0.Position = Vector3.new(0, 0.5 + radius * 0.08, 0)
		a0.Parent = head
		local a1 = Instance.new("Attachment")
		a1.Position = Vector3.new(0, -0.5 - radius * 0.08, 0)
		a1.Parent = head
		local trail = Instance.new("Trail")
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Lifetime = 0.45
		trail.FaceCamera = true
		trail.LightEmission = 0.9
		trail.LightInfluence = 0
		trail.Color = ColorSequence.new(Color3.new(1, 0.92, 0.97), PETAL_TINT)
		trail.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.15), NumberSequenceKeypoint.new(1, 1) })
		trail.WidthScale = NumberSequence.new(1, 0.2)
		trail.Parent = head
		ribbons[i] = { Part = head, Phase = math.random() * 6.3, Amp = radius * (0.35 + math.random() * 0.4), Freq = 0.08 + math.random() * 0.06, Tilt = math.random() * 6.3 }
	end
	-- The petals, streaming along with the wind
	local petals = {}
	for i = 1, math.floor(24 + 30 * power) do
		local model = PetalShape.Petal(math.random() < 0.6)
		model.Parent = folder
		petals[i] = { Model = model, Delay = math.random() * 0.25, R = math.random() * radius, A = math.random() * 6.3, Spin = 4 + math.random() * 6 }
	end
	local start = os.clock() - lag
	local conn
	conn = RunService.RenderStepped:Connect(function()
		local age = os.clock() - start
		local front = age * speed
		for _, r in ipairs(ribbons) do
			local d = math.min(front, range)
			local wave = math.sin(d * r.Freq + r.Phase) * r.Amp
			local off = Vector3.new(math.cos(r.Tilt) * wave, math.sin(r.Tilt) * wave, -d)
			r.Part.CFrame = frame * CFrame.new(off)
		end
		local allDone = front > range + speed * 0.3
		for _, p in ipairs(petals) do
			local d = math.clamp((age - p.Delay) * speed, 0, range)
			local a = p.A + age * p.Spin
			local wave = math.sin(d * 0.1 + p.A) * radius * 0.4
			local pos = (frame * CFrame.new(math.cos(a) * p.R + wave, math.sin(a) * p.R * 0.6, -d)).Position
			p.Model:PivotTo(CFrame.lookAt(pos, pos + frame:VectorToWorldSpace(Vector3.new(-math.sin(a), math.cos(a), -1))) * CFrame.Angles(0, 0, age * 10))
		end
		if allDone then
			conn:Disconnect()
			local finish = origin + dir * range
			-- A small petal burst where it ends
			local played, hadSound = ClientFX.EmitModel("PetalExplosion", CFrame.lookAt(finish, finish + dir), 0.45 + 0.3 * power, PETAL_TINT)
			if not hadSound then
				ClientFX.Sound(PetalShape.BLADE_SOUND, finish, 0.3, 1.2, 0.8)
			end
			if not played then
				ClientFX.EmitModel("Wind-01", CFrame.lookAt(finish, finish + dir), 0.8, "White")
			end
			for _, p in ipairs(petals) do
				fadeModel(p.Model, 0.3)
			end
			for _, r in ipairs(ribbons) do
				Debris:AddItem(r.Part, 0.5)
			end
		end
	end)
end

-- The wind cutting someone the petals pass through
local function petalCut(pos: Vector3, dir: Vector3)
	ClientFX.EmitModel("Slash-Impact-01", CFrame.lookAt(pos, pos + dir), 1, "White")
	ClientFX.EmitModel("Wind-01", CFrame.lookAt(pos, pos + dir), 0.6, "White")
	ClientFX.EmitModel("Blood-02", CFrame.new(pos), 0.6, nil, 8)
	ClientFX.Sound(CUT_SOUND, pos, 0.45, 1.8, 0.8)
end

------------------------------------------------------------ events
fxEvent.OnClientEvent:Connect(function(kind, ...)
	if kind == "IceStep" then
		local _character, p, dir, color, k, index = ...
		if typeof(p) == "Vector3" and typeof(dir) == "Vector3" then
			iceStep(p, dir, color, k or 0, index or 1)
		end
	elseif kind == "IceEnd" then
		local _character, p, dir, color = ...
		if typeof(p) == "Vector3" and typeof(dir) == "Vector3" then
			iceEnd(p, dir, color)
		end
	elseif kind == "PetalCut" then
		local pos, dir = ...
		if typeof(pos) == "Vector3" then
			petalCut(pos, typeof(dir) == "Vector3" and dir or Vector3.zAxis)
		end
	elseif kind == "Cut" then
		local origin, finish, color, slits = ...
		if typeof(origin) == "Vector3" and typeof(finish) == "Vector3" then
			cut(origin, finish, color, typeof(slits) == "table" and slits or {})
		end
	elseif kind == "CutSound" then
		local origin, dir = ...
		if typeof(origin) == "Vector3" and typeof(dir) == "Vector3" then
			cutSound(origin, dir)
		end
	elseif kind == "Sever" then
		local pos, color = ...
		if typeof(pos) == "Vector3" then
			sever(pos, typeof(color) == "Color3" and color or Color3.fromRGB(150, 10, 20))
		end
	elseif kind == "Petals" then
		local character, target, color, t0, travel, swarm = ...
		if typeof(character) == "Instance" and typeof(target) == "Instance" then
			petals(character, target, color, t0, travel or 0.5, swarm or 2)
		end
	elseif kind == "TendrilsOn" then
		local character, color = ...
		if typeof(character) == "Instance" then
			tendrilsOn(character, color)
		end
	elseif kind == "TendrilsOff" then
		local character = ...
		if typeof(character) == "Instance" then
			tendrilsOff(character)
		end
	elseif kind == "TendrilStrike" then
		local character, target, pos, color = ...
		if typeof(character) == "Instance" and typeof(target) == "Instance" and typeof(pos) == "Vector3" then
			strike(character, target, pos, color)
		end
	elseif kind == "TendrilReach" then
		local character, reach = ...
		if typeof(character) == "Instance" and typeof(reach) == "number" then
			strikeReach(character, reach)
		end
	elseif kind == "TendrilCut" then
		local character, pos = ...
		if typeof(character) == "Instance" and typeof(pos) == "Vector3" then
			strikeCut(character, pos)
		end
	elseif kind == "TendrilGrab" then
		local character, pos = ...
		if typeof(character) == "Instance" and typeof(pos) == "Vector3" then
			strikeGrab(character, pos)
		end
	elseif kind == "TendrilRetract" then
		local character = ...
		if typeof(character) == "Instance" then
			strikeRetract(character)
		end
	elseif kind == "PetalCharge" then
		local character, color, t0, maxTime = ...
		if typeof(character) == "Instance" then
			petalCharge(character, color, t0 or workspace:GetServerTimeNow(), maxTime or 2.5)
		end
	elseif kind == "PetalChargeEnd" then
		local character = ...
		if typeof(character) == "Instance" then
			petalChargeEnd(character)
		end
	elseif kind == "PetalBlast" then
		local origin, dir, color, power, speed, range, radius, t0 = ...
		if typeof(origin) == "Vector3" and typeof(dir) == "Vector3" then
			petalBlast(origin, dir, color, power or 0.5, speed or 110, range or 120, radius or 6, t0)
		end
	end
end)
