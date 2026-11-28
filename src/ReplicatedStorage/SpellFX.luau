-- Small, self-cleaning visual effects shared by the spell scripts (server side).
-- Every part made here is anchored and has collisions and queries turned off,
-- so effects never push or snag characters.
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local SpellFX = {}

local function getFolder(): Folder
	local folder = workspace:FindFirstChild("MagicFX")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "MagicFX"
		folder.Parent = workspace
	end
	return folder
end
SpellFX.GetFolder = getFolder

-- Light, saturated and dark variants of a magic color.
function SpellFX.Palette(color: Color3)
	local h, s, v = color:ToHSV()
	return {
		Core = Color3.fromHSV(h, s * 0.3, 1),
		Mid = color,
		Dark = Color3.fromHSV(h, math.min(1, s * 1.2), v * 0.45),
	}
end

function SpellFX.NewPart(props: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if props then
		for k, v in pairs(props) do
			(p :: any)[k] = v
		end
	end
	return p
end

local function tween(instance: Instance, duration: number, goal: { [string]: any }, style: Enum.EasingStyle?, dir: Enum.EasingDirection?)
	local t = TweenService:Create(instance, TweenInfo.new(duration, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out), goal)
	t:Play()
	return t
end
SpellFX.Tween = tween

-- Glowing sphere that swells and fades out.
function SpellFX.Flash(position: Vector3, color: Color3, size: number, duration: number?)
	duration = duration or 0.35
	local ball = SpellFX.NewPart({
		Name = "Flash",
		Shape = Enum.PartType.Ball,
		Material = Enum.Material.Neon,
		Color = SpellFX.Palette(color).Core,
		Size = Vector3.one * size * 0.3,
		CFrame = CFrame.new(position),
		Transparency = 0.1,
	})
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = size * 4
	light.Brightness = 4
	light.Parent = ball
	ball.Parent = getFolder()
	tween(ball, duration, { Size = Vector3.one * size, Transparency = 1 })
	tween(light, duration, { Brightness = 0 })
	Debris:AddItem(ball, duration + 0.1)
end

-- Flat ring that expands outward. `cf` faces the ring along its LookVector.
function SpellFX.Ring(cf: CFrame, color: Color3, size: number, duration: number?)
	duration = duration or 0.45
	local ring = SpellFX.NewPart({
		Name = "Shockwave",
		Shape = Enum.PartType.Cylinder,
		Material = Enum.Material.Neon,
		Color = color,
		Size = Vector3.new(0.05, size * 0.2, size * 0.2),
		-- Cylinders run along X, so turn X to face the ring's look direction.
		CFrame = cf * CFrame.Angles(0, math.pi / 2, 0),
		Transparency = 0.2,
	})
	ring.Parent = getFolder()
	tween(ring, duration, { Size = Vector3.new(0.05, size, size), Transparency = 1 })
	Debris:AddItem(ring, duration + 0.1)
end

-- One-off spray of sparks.
function SpellFX.Burst(position: Vector3, color: Color3, count: number, speed: number?, size: number?)
	local anchor = SpellFX.NewPart({
		Name = "Burst",
		Size = Vector3.one * 0.2,
		Transparency = 1,
		CFrame = CFrame.new(position),
	})
	local palette = SpellFX.Palette(color)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Enabled = false
	emitter.Color = ColorSequence.new(palette.Core, palette.Mid)
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Lifetime = NumberRange.new(0.35, 0.8)
	emitter.Speed = NumberRange.new((speed or 20) * 0.5, speed or 20)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 4
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size or 0.5),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Parent = anchor
	anchor.Parent = getFolder()
	emitter:Emit(count)
	Debris:AddItem(anchor, 1)
end

-- Particles that spawn on a sphere and rush inward: "gathering power".
-- Returns the anchor part; move it with .CFrame and destroy it when done.
function SpellFX.Gather(color: Color3, radius: number): Part
	local anchor = SpellFX.NewPart({
		Name = "Gather",
		Shape = Enum.PartType.Ball,
		Size = Vector3.one * radius * 2,
		Transparency = 1,
	})
	local palette = SpellFX.Palette(color)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Shape = Enum.ParticleEmitterShape.Sphere
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Surface
	emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Inward
	emitter.Color = ColorSequence.new(palette.Mid, palette.Core)
	emitter.LightEmission = 1
	emitter.LightInfluence = 0
	emitter.Rate = 60
	emitter.Lifetime = NumberRange.new(0.25, 0.35)
	emitter.Speed = NumberRange.new(radius * 3, radius * 3.5)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.5, 0.25),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Transparency = NumberSequence.new(0.1, 0.6)
	emitter.LockedToPart = true
	emitter.Parent = anchor
	anchor.Parent = getFolder()
	return anchor
end

-- Billowing smoke puffs, tinted toward the magic color.
function SpellFX.Smoke(position: Vector3, color: Color3, count: number)
	local anchor = SpellFX.NewPart({ Name = "Smoke", Size = Vector3.one * 0.2, Transparency = 1, CFrame = CFrame.new(position) })
	local palette = SpellFX.Palette(color)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Texture = "rbxasset://textures/particles/smoke_main.dds"
	e.Color = ColorSequence.new(palette.Dark, Color3.fromRGB(40, 40, 45))
	e.LightInfluence = 0.3
	e.Lifetime = NumberRange.new(0.8, 1.4)
	e.Speed = NumberRange.new(4, 9)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Drag = 3
	e.Acceleration = Vector3.new(0, 3, 0)
	e.RotSpeed = NumberRange.new(-60, 60)
	e.Rotation = NumberRange.new(0, 360)
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 1.5), NumberSequenceKeypoint.new(1, 5) })
	e.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.4),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Parent = anchor
	anchor.Parent = getFolder()
	e:Emit(count)
	Debris:AddItem(anchor, 2)
end

-- Glowing embers thrown out that fall with gravity.
function SpellFX.Embers(position: Vector3, color: Color3, count: number)
	local anchor = SpellFX.NewPart({ Name = "Embers", Size = Vector3.one * 0.2, Transparency = 1, CFrame = CFrame.new(position) })
	local palette = SpellFX.Palette(color)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Color = ColorSequence.new(palette.Core, color)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Lifetime = NumberRange.new(0.6, 1.3)
	e.Speed = NumberRange.new(12, 28)
	e.SpreadAngle = Vector2.new(70, 70)
	e.Acceleration = Vector3.new(0, -45, 0)
	e.Drag = 1
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	e.Parent = anchor
	anchor.Parent = getFolder()
	e:Emit(count)
	Debris:AddItem(anchor, 2)
end

-- Fast light streaks shooting forward along `direction` (muzzle blast).
function SpellFX.Streaks(position: Vector3, direction: Vector3, color: Color3, count: number)
	local anchor = SpellFX.NewPart({
		Name = "Streaks",
		Size = Vector3.one * 0.2,
		Transparency = 1,
		-- Emitters fire out of the part's top face, so point +Y along direction.
		CFrame = CFrame.lookAt(position, position + direction) * CFrame.Angles(-math.pi / 2, 0, 0),
	})
	local palette = SpellFX.Palette(color)
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Color = ColorSequence.new(palette.Core, color)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Lifetime = NumberRange.new(0.12, 0.25)
	e.Speed = NumberRange.new(40, 70)
	e.SpreadAngle = Vector2.new(25, 25)
	e.Drag = 6
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
	e.Squash = NumberSequence.new(-3)
	e.Parent = anchor
	anchor.Parent = getFolder()
	e:Emit(count)
	Debris:AddItem(anchor, 1)
end

function SpellFX.FadeOut(model: Instance, duration: number)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") then
			tween(d, duration, { Transparency = 1 })
		elseif d:IsA("ParticleEmitter") then
			d.Enabled = false
		elseif d:IsA("Light") then
			tween(d, duration, { Brightness = 0 })
		elseif d:IsA("Trail") then
			d.Enabled = false
		end
	end
	if model:IsA("BasePart") then
		tween(model, duration, { Transparency = 1 })
	end
	Debris:AddItem(model, duration + 1)
end

-- Briefly brightens the staff's orb light.
function SpellFX.StaffGlow(character: Model?, brightness: number, duration: number)
	local staff = character and character:FindFirstChild("Staff")
	local head = staff and staff:FindFirstChild("StaffHead")
	local light = head and head:FindFirstChildOfClass("PointLight")
	if not light then
		return
	end
	local base = light:GetAttribute("BaseBrightness") or light.Brightness
	light:SetAttribute("BaseBrightness", base)
	local baseRange = light:GetAttribute("BaseRange") or light.Range
	light:SetAttribute("BaseRange", baseRange)
	light.Brightness = brightness
	light.Range = baseRange * 1.8
	tween(light, duration, { Brightness = base, Range = baseRange })
end

return SpellFX
