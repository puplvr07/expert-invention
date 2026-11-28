-- Client-only, detailed magic circles (Zoltraak / protractor style).
-- Built once per character and reused. Each circle has three layers that spin
-- at different speeds, plus a core and particles that change with the spell:
--   "Fire"   growing fire core with energy rushing in
--   "Beam"   bright pulsing focus, fast spin
--   "Spirit" swirling motes gathering in
-- Circles are local parts (never replicated), so detail costs nothing on the
-- network. Layout is in the circle's XY plane, facing -Z (its LookVector).
local CastCircleFX = {}

local BUILT_DIAMETER = 4
local R = BUILT_DIAMETER / 2
local DEPTH = 0.025

local function getFolder(): Folder
	local folder = workspace:FindFirstChild("LocalMagicFX")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "LocalMagicFX"
		folder.Parent = workspace
	end
	return folder
end

local function palette(color: Color3)
	local h, s, v = color:ToHSV()
	return {
		Core = Color3.fromHSV(h, s * 0.25, 1),
		Mid = color,
		Dark = Color3.fromHSV(h, math.min(1, s * 1.15), v * 0.55),
	}
end

local function newPart(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Massless = true
	p.Material = Enum.Material.Neon
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	return p
end

local function weld(part0: BasePart, part1: BasePart, c0: CFrame): Weld
	local w = Instance.new("Weld")
	w.Part0 = part0
	w.Part1 = part1
	w.C0 = c0
	w.Parent = part1
	return w
end

-- Simple rune shapes, as strokes in a unit box (u across, v outward).
local GLYPHS = {
	{ { -0.4, -0.45, -0.4, 0.45 }, { -0.4, 0.45, 0.4, 0.1 }, { -0.4, 0, 0.35, -0.4 } },
	{ { 0, -0.45, 0, 0.45 }, { -0.4, 0.2, 0.4, 0.2 }, { -0.3, -0.3, 0.3, -0.3 } },
	{ { -0.4, -0.45, 0, 0.45 }, { 0, 0.45, 0.4, -0.45 }, { -0.2, 0, 0.2, 0 } },
	{ { -0.35, 0.45, 0.35, 0.45 }, { 0.35, 0.45, -0.35, -0.45 }, { -0.35, -0.45, 0.35, -0.45 } },
	{ { 0, -0.45, 0, 0.45 }, { 0, 0.15, 0.4, 0.45 }, { 0, 0.15, -0.4, 0.45 } },
	{ { -0.4, -0.45, -0.4, 0.45 }, { 0.4, -0.45, 0.4, 0.45 }, { -0.4, 0.05, 0.4, -0.25 } },
}

export type Circle = {
	Style: string?,
	Model: Model,
	Center: BasePart,
	Layers: { { Weld: Weld, Speed: number, Z: number } },
	Core: BasePart,
	Aura: BasePart,
	Light: PointLight,
	Flames: ParticleEmitter,
	Gather: ParticleEmitter,
	Motes: ParticleEmitter,
	Fade: number,
	Visible: boolean,
	Scale: number,
	Color: Color3,
	Recolor: { { Part: BasePart, Role: string } },
	BaseTransparency: { [BasePart]: number },
}

-- lite = far fewer parts (used for barrage circles).
function CastCircleFX.new(color: Color3, lite: boolean?): Circle
	local function seg(n: number): number
		return lite and math.max(8, math.floor(n * 0.45)) or n
	end
	local pal = palette(color)
	local model = Instance.new("Model")
	model.Name = "CastCircle"

	local center = newPart({ Name = "Center", Size = Vector3.one * 0.1, Transparency = 1, Anchored = true })
	center.Parent = model
	model.PrimaryPart = center

	local recolor = {}
	local baseT = {}

	local function layer(speed: number, z: number)
		local root = newPart({ Name = "Layer", Size = Vector3.one * 0.05, Transparency = 1 })
		root.Parent = model
		local w = weld(center, root, CFrame.new(0, 0, z))
		return root, { Weld = w, Speed = speed, Z = z }
	end

	local function piece(root: BasePart, size: Vector3, cf: CFrame, role: string, transparency: number)
		local p = newPart({ Size = size, Transparency = transparency })
		p.CFrame = root.CFrame * cf
		weld(root, p, cf)
		p.Parent = model
		table.insert(recolor, { Part = p, Role = role })
		baseT[p] = transparency
		return p
	end

	local function ring(root: BasePart, r: number, segments: number, width: number, role: string, transparency: number)
		local len = 2 * math.pi * r / segments * 1.06
		for i = 0, segments - 1 do
			local a = i / segments * math.pi * 2
			piece(root, Vector3.new(width, len, DEPTH), CFrame.Angles(0, 0, a) * CFrame.new(r, 0, 0), role, transparency)
		end
	end

	local function line(root: BasePart, p: Vector2, q: Vector2, width: number, role: string, transparency: number)
		local d = q - p
		local mid = (p + q) / 2
		piece(root, Vector3.new(d.Magnitude + width * 0.5, width, DEPTH),
			CFrame.new(mid.X, mid.Y, 0) * CFrame.Angles(0, 0, math.atan2(d.Y, d.X)), role, transparency)
	end

	local function polar(r: number, a: number): Vector2
		return Vector2.new(math.cos(a) * r, math.sin(a) * r)
	end

	local layers = {}

	-- Outer layer: protractor ticks, double ring, rune band
	local outer, outerInfo = layer(0.5, 0)
	table.insert(layers, outerInfo)
	ring(outer, R, seg(48), 0.09, "Core", 0)
	ring(outer, R * 0.93, seg(48), 0.04, "Mid", 0.1)
	ring(outer, R * 0.72, seg(40), 0.05, "Core", 0.05)
	for i = 0, (lite and 23 or 59) do
		local a = i / (lite and 24 or 60) * math.pi * 2
		local long = i % (lite and 3 or 5) == 0
		local len = R * (long and 0.14 or 0.07)
		piece(outer, Vector3.new(len, long and 0.04 or 0.025, DEPTH),
			CFrame.Angles(0, 0, a) * CFrame.new(R + 0.04 + len / 2, 0, 0), long and "Core" or "Mid", 0.1)
	end
	local glyphR = R * 0.825
	local glyphSize = R * 0.16
	for i = 0, (lite and -1 or 11) do
		local a = i / 12 * math.pi * 2
		local radial = Vector2.new(math.cos(a), math.sin(a))
		local tangent = Vector2.new(-math.sin(a), math.cos(a))
		local c = radial * glyphR
		for _, s in ipairs(GLYPHS[i % #GLYPHS + 1]) do
			local p = c + tangent * s[1] * glyphSize + radial * s[2] * glyphSize
			local q = c + tangent * s[3] * glyphSize + radial * s[4] * glyphSize
			line(outer, p, q, 0.035, "Core", 0.05)
		end
	end

	-- Middle layer (counter-spin): hexagram with little rings at its points
	local middle, middleInfo = layer(-0.8, -0.03)
	table.insert(layers, middleInfo)
	for _, phase in ipairs({ math.pi / 2, -math.pi / 2 }) do
		for i = 0, 2 do
			local a0 = phase + i / 3 * math.pi * 2
			local a1 = phase + (i + 1) / 3 * math.pi * 2
			line(middle, polar(R * 0.7, a0), polar(R * 0.7, a1), 0.04, "Mid", 0.1)
		end
	end
	for i = 0, (lite and -1 or 5) do
		local a = math.pi / 2 + i / 6 * math.pi * 2
		local c = polar(R * 0.7, a)
		for j = 0, 7 do
			local b = j / 8 * math.pi * 2
			local r = R * 0.075
			piece(middle, Vector3.new(0.03, 2 * math.pi * r / 8 * 1.1, DEPTH),
				CFrame.new(c.X, c.Y, 0) * CFrame.Angles(0, 0, b) * CFrame.new(r, 0, 0), "Core", 0)
		end
	end
	ring(middle, R * 0.48, seg(32), 0.045, "Core", 0.05)

	-- Inner layer (fast spin): square, ring and dots
	local inner, innerInfo = layer(1.6, -0.06)
	table.insert(layers, innerInfo)
	for i = 0, 3 do
		local a0 = math.pi / 4 + i / 4 * math.pi * 2
		local a1 = math.pi / 4 + (i + 1) / 4 * math.pi * 2
		line(inner, polar(R * 0.46, a0), polar(R * 0.46, a1), 0.035, "Mid", 0.1)
	end
	ring(inner, R * 0.25, seg(20), 0.04, "Core", 0)
	for i = 0, (lite and -1 or 7) do
		local a = i / 8 * math.pi * 2
		local c = polar(R * 0.36, a)
		piece(inner, Vector3.new(0.09, 0.09, DEPTH), CFrame.new(c.X, c.Y, 0) * CFrame.Angles(0, 0, math.pi / 4), "Core", 0)
	end

	-- Soft glow disc behind everything
	local aura = newPart({
		Name = "Aura",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.02, R * 2.3, R * 2.3),
		Color = pal.Mid,
		Transparency = 0.86,
	})
	aura.CFrame = center.CFrame * CFrame.new(0, 0, 0.06) * CFrame.Angles(0, math.pi / 2, 0)
	weld(center, aura, CFrame.new(0, 0, 0.06) * CFrame.Angles(0, math.pi / 2, 0))
	aura.Parent = model
	table.insert(recolor, { Part = aura, Role = "Mid" })
	baseT[aura] = 0.86

	-- Core of the spell, in the middle of the circle
	local core = newPart({
		Name = "Core",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * 0.6,
		Color = pal.Core,
		Transparency = 0,
	})
	core.CFrame = center.CFrame * CFrame.new(0, 0, -0.3)
	weld(center, core, CFrame.new(0, 0, -0.3))
	core.Parent = model
	table.insert(recolor, { Part = core, Role = "Core" })
	baseT[core] = 0

	local light = Instance.new("PointLight")
	light.Range = 14
	light.Brightness = 2.5
	light.Color = color
	light.Shadows = false
	light.Parent = core

	local flames = Instance.new("ParticleEmitter")
	flames.Name = "Flames"
	flames.Texture = "rbxasset://textures/particles/fire_main.dds"
	flames.LightEmission = 1
	flames.LightInfluence = 0
	flames.Rate = 50
	flames.Lifetime = NumberRange.new(0.2, 0.4)
	flames.Speed = NumberRange.new(0.5, 1.5)
	flames.SpreadAngle = Vector2.new(180, 180)
	flames.RotSpeed = NumberRange.new(-200, 200)
	flames.Rotation = NumberRange.new(0, 360)
	flames.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) })
	flames.Transparency = NumberSequence.new(0.2, 1)
	flames.Enabled = false
	flames.Parent = core

	-- Energy rushing inward from a sphere around the circle
	local gatherPart = newPart({ Name = "GatherZone", Shape = Enum.PartType.Ball, Size = Vector3.one * R * 2.6, Transparency = 1 })
	gatherPart.CFrame = center.CFrame
	weld(center, gatherPart, CFrame.new())
	gatherPart.Parent = model
	local gather = Instance.new("ParticleEmitter")
	gather.Name = "Gather"
	gather.Shape = Enum.ParticleEmitterShape.Sphere
	gather.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	gather.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
	gather.LightEmission = 1
	gather.LightInfluence = 0
	gather.Rate = 70
	gather.Lifetime = NumberRange.new(0.3, 0.4)
	gather.Speed = NumberRange.new(R * 3.5, R * 4.2)
	gather.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.04),
		NumberSequenceKeypoint.new(0.6, 0.2),
		NumberSequenceKeypoint.new(1, 0),
	})
	gather.Transparency = NumberSequence.new(0.1, 0.5)
	gather.LockedToPart = true
	gather.Enabled = false
	gather.Parent = gatherPart

	-- Sparkles drifting off the face of the circle
	local motes = Instance.new("ParticleEmitter")
	motes.Name = "Motes"
	motes.Shape = Enum.ParticleEmitterShape.Disc
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	motes.EmissionDirection = Enum.NormalId.Right
	motes.LightEmission = 1
	motes.LightInfluence = 0
	motes.Rate = 25
	motes.Lifetime = NumberRange.new(0.4, 0.9)
	motes.Speed = NumberRange.new(1, 4)
	motes.SpreadAngle = Vector2.new(15, 15)
	motes.Drag = 1
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0) })
	motes.Enabled = false
	motes.Parent = aura

	local circle: Circle = {
		Model = model,
		Center = center,
		Layers = layers,
		Core = core,
		Aura = aura,
		Light = light,
		Flames = flames,
		Gather = gather,
		Motes = motes,
		Fade = 0,
		Visible = false,
		Scale = 1,
		Color = color,
		Recolor = recolor,
		BaseTransparency = baseT,
	}
	CastCircleFX.SetColor(circle, color)
	for p in pairs(baseT) do
		p.Transparency = 1
	end
	model.Parent = getFolder()
	return circle
end

function CastCircleFX.SetColor(circle: Circle, color: Color3)
	circle.Color = color
	local pal = palette(color)
	for _, entry in ipairs(circle.Recolor) do
		entry.Part.Color = pal[entry.Role]
	end
	circle.Light.Color = color
	circle.Flames.Color = ColorSequence.new(pal.Core, color)
	circle.Gather.Color = ColorSequence.new(color, pal.Core)
	circle.Motes.Color = ColorSequence.new(pal.Core, color)
end

local function applyFade(circle: Circle, f: number)
	for p, base in pairs(circle.BaseTransparency) do
		p.Transparency = 1 - (1 - base) * f
	end
	circle.Light.Brightness = 2.5 * f
end

-- Call every frame. `style` nil hides the circle (with a fade).
-- `progress` is 0..1 for charge-up effects. `diameter` in studs.
function CastCircleFX.Update(circle: Circle, cf: CFrame?, style: string?, progress: number, diameter: number, now: number, dt: number)
	local want = style ~= nil and cf ~= nil
	local prevFade = circle.Fade
	if want then
		circle.Fade = math.min(1, circle.Fade + dt / 0.18)
	else
		circle.Fade = math.max(0, circle.Fade - dt / 0.3)
	end
	local f = circle.Fade

	if f <= 0 then
		if circle.Visible then
			circle.Visible = false
			applyFade(circle, 0)
			circle.Flames.Enabled = false
			circle.Gather.Enabled = false
			circle.Motes.Enabled = false
		end
		return
	end
	circle.Visible = true

	if want then
		circle.Style = style
	end
	local s = circle.Style or style

	-- Size: pops in slightly oversized, then settles
	local scale = diameter / BUILT_DIAMETER
	local pop = 1 + (1 - f) * 0.35
	local target = scale * pop
	if math.abs(target - circle.Scale) > 0.01 then
		circle.Model:ScaleTo(target)
		circle.Scale = target
	end

	if cf then
		circle.Center.CFrame = cf
	end

	local spinBoost = (s == "Beam") and 2.2 or 1
	for _, L in ipairs(circle.Layers) do
		L.Weld.C0 = CFrame.new(0, 0, L.Z * circle.Scale) * CFrame.Angles(0, 0, now * L.Speed * spinBoost)
	end

	if f ~= prevFade then
		applyFade(circle, f)
	end

	-- Spell-specific core
	local coreSize
	if s == "Fire" then
		coreSize = 0.3 + 1.5 * math.clamp(progress, 0, 1)
		circle.Flames.Enabled = want
		circle.Gather.Enabled = want and progress < 1
	elseif s == "Beam" then
		coreSize = 1.1 + math.sin(now * 22) * 0.15
		circle.Flames.Enabled = false
		circle.Gather.Enabled = false
	else
		coreSize = 0.6 + math.sin(now * 6) * 0.1
		circle.Flames.Enabled = false
		circle.Gather.Enabled = want
	end
	circle.Motes.Enabled = want
	circle.Motes.Rate = (s == "Beam") and 60 or 25
	circle.Core.Size = Vector3.one * coreSize * circle.Scale
	circle.Flames.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, coreSize * 0.9 * circle.Scale),
		NumberSequenceKeypoint.new(1, 0),
	})
	circle.Light.Range = 10 + coreSize * 6
end

function CastCircleFX.Destroy(circle: Circle)
	circle.Model:Destroy()
end

return CastCircleFX
