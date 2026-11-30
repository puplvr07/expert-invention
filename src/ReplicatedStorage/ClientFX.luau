-- Client-only effect helpers (never replicated, so they cost no bandwidth).
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")

local ClientFX = {}

local function folder(): Folder
	local f = workspace:FindFirstChild("LocalMagicFX")
	if not f then
		f = Instance.new("Folder")
		f.Name = "LocalMagicFX"
		f.Parent = workspace
	end
	return f
end
ClientFX.Folder = folder

function ClientFX.Palette(color: Color3)
	local h, s, v = color:ToHSV()
	return {
		Core = Color3.fromHSV(h, s * 0.25, 1),
		Mid = color,
		Dark = Color3.fromHSV(h, math.min(1, s * 1.15), v * 0.5),
	}
end

function ClientFX.Part(props: { [string]: any }?): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	p.Massless = true
	p.Material = Enum.Material.Neon
	p.Size = Vector3.one * 0.2
	if props then
		for k, v in pairs(props) do
			(p :: any)[k] = v
		end
	end
	return p
end

local function tween(i: Instance, t: number, goal: { [string]: any }, style: Enum.EasingStyle?)
	local tw = TweenService:Create(i, TweenInfo.new(t, style or Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	tw:Play()
	return tw
end
ClientFX.Tween = tween

local function emitter(parent: Instance, props: { [string]: any }): ParticleEmitter
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.LightInfluence = 0
	for k, v in pairs(props) do
		(e :: any)[k] = v
	end
	e.Parent = parent
	return e
end
ClientFX.Emitter = emitter

-- Anchor part that removes itself after `life` seconds.
local function anchor(cf: CFrame, life: number): Part
	local a = ClientFX.Part({ Transparency = 1, CFrame = cf })
	a.Parent = folder()
	Debris:AddItem(a, life)
	return a
end
ClientFX.Anchor = anchor

function ClientFX.Flash(pos: Vector3, color: Color3, size: number, life: number?)
	life = life or 0.25
	local pal = ClientFX.Palette(color)
	local core = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = pal.Core, Size = Vector3.one * size * 0.25, CFrame = CFrame.new(pos) })
	local glow = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = color, Transparency = 0.5, Size = Vector3.one * size * 0.4, CFrame = CFrame.new(pos) })
	core.Parent = folder()
	glow.Parent = folder()
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = size * 3
	light.Brightness = 5
	light.Parent = core
	tween(core, life * 0.7, { Size = Vector3.one * size * 0.6, Transparency = 1 })
	tween(glow, life, { Size = Vector3.one * size, Transparency = 1 })
	tween(light, life, { Brightness = 0 })
	Debris:AddItem(core, life + 0.1)
	Debris:AddItem(glow, life + 0.1)
end

-- Thin expanding ring facing `cf.LookVector`.
function ClientFX.Ring(cf: CFrame, color: Color3, size: number, life: number?, delay: number?)
	local function go()
		life = life or 0.35
		local ring = ClientFX.Part({
			Shape = Enum.PartType.Cylinder,
			Color = color,
			Material = Enum.Material.ForceField,
			Size = Vector3.new(0.05, size * 0.2, size * 0.2),
			CFrame = cf * CFrame.Angles(0, math.pi / 2, 0),
		})
		local edge = ClientFX.Part({
			Shape = Enum.PartType.Cylinder,
			Color = ClientFX.Palette(color).Core,
			Transparency = 0.6,
			Size = Vector3.new(0.03, size * 0.2, size * 0.2),
			CFrame = cf * CFrame.Angles(0, math.pi / 2, 0),
		})
		ring.Parent = folder()
		edge.Parent = folder()
		tween(ring, life, { Size = Vector3.new(0.05, size, size), Transparency = 1 })
		tween(edge, life * 0.8, { Size = Vector3.new(0.03, size * 0.9, size * 0.9), Transparency = 1 })
		Debris:AddItem(ring, life + 0.1)
		Debris:AddItem(edge, life + 0.1)
	end
	if delay then
		task.delay(delay, go)
	else
		go()
	end
end

-- Light streaks shooting out (around `dir` within `spread` degrees).
function ClientFX.Streaks(pos: Vector3, dir: Vector3, color: Color3, count: number, spread: number?, speed: number?)
	local a = anchor(CFrame.lookAt(pos, pos + dir) * CFrame.Angles(-math.pi / 2, 0, 0), 1)
	local pal = ClientFX.Palette(color)
	local e = emitter(a, {
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Orientation = Enum.ParticleOrientation.VelocityParallel,
		Lifetime = NumberRange.new(0.12, 0.28),
		Speed = NumberRange.new((speed or 50) * 0.6, speed or 50),
		SpreadAngle = Vector2.new(spread or 30, spread or 30),
		Drag = 6,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) }),
		Squash = NumberSequence.new(-2.5),
	})
	e:Emit(count)
end

-- Glittering sparks that arc and fall.
function ClientFX.Sparks(pos: Vector3, color: Color3, count: number, speed: number?)
	local a = anchor(CFrame.new(pos), 2)
	local pal = ClientFX.Palette(color)
	local e = emitter(a, {
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Lifetime = NumberRange.new(0.4, 0.9),
		Speed = NumberRange.new((speed or 20) * 0.4, speed or 20),
		SpreadAngle = Vector2.new(180, 180),
		Acceleration = Vector3.new(0, -35, 0),
		Drag = 1.5,
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.18), NumberSequenceKeypoint.new(1, 0) }),
	})
	e:Emit(count)
end

-- Glassy droplets of water that fly out and fall, for splashes.
function ClientFX.Droplets(pos: Vector3, color: Color3, count: number, speed: number?, scale: number?)
	scale = scale or 1
	local a = anchor(CFrame.new(pos), 2)
	local pal = ClientFX.Palette(color)
	local e = emitter(a, {
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 0.4,
		Lifetime = NumberRange.new(0.5, 0.9),
		Speed = NumberRange.new((speed or 16) * 0.5, speed or 16),
		SpreadAngle = Vector2.new(65, 65),
		Acceleration = Vector3.new(0, -55, 0),
		Drag = 1.2,
		Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.3 * scale),
			NumberSequenceKeypoint.new(0.6, 0.18 * scale),
			NumberSequenceKeypoint.new(1, 0),
		}),
		Transparency = NumberSequence.new(0.1, 1),
	})
	e:Emit(count)
end

-- Soft colored puff.
function ClientFX.Puff(pos: Vector3, color: Color3, count: number, size: number?)
	local a = anchor(CFrame.new(pos), 2)
	local pal = ClientFX.Palette(color)
	local e = emitter(a, {
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(pal.Mid, pal.Dark),
		LightEmission = 0.6,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(2, 6),
		SpreadAngle = Vector2.new(180, 180),
		Drag = 4,
		RotSpeed = NumberRange.new(-90, 90),
		Rotation = NumberRange.new(0, 360),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, (size or 1) * 0.8), NumberSequenceKeypoint.new(1, (size or 1) * 2.5) }),
		Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(1, 1) }),
	})
	e:Emit(count)
end

-- Flash a model with a colored outline/fill.
function ClientFX.HitHighlight(model: Instance, color: Color3)
	if not model or not model:IsA("Model") then
		return
	end
	local h = Instance.new("Highlight")
	h.FillColor = color
	h.OutlineColor = ClientFX.Palette(color).Core
	h.FillTransparency = 0.35
	h.OutlineTransparency = 0
	h.DepthMode = Enum.HighlightDepthMode.Occluded
	h.Parent = model
	tween(h, 0.35, { FillTransparency = 1, OutlineTransparency = 1 })
	Debris:AddItem(h, 0.4)
end

-- Lingering magic embers on a body part.
function ClientFX.Burn(part: BasePart, color: Color3, duration: number)
	local pal = ClientFX.Palette(color)
	local att = Instance.new("Attachment")
	att.Parent = part
	local e = emitter(att, {
		Enabled = true,
		Texture = "rbxasset://textures/particles/fire_main.dds",
		Color = ColorSequence.new(pal.Core, color),
		LightEmission = 1,
		Rate = 22,
		Lifetime = NumberRange.new(0.3, 0.6),
		Speed = NumberRange.new(1, 3),
		SpreadAngle = Vector2.new(50, 50),
		Acceleration = Vector3.new(0, 6, 0),
		RotSpeed = NumberRange.new(-120, 120),
		Rotation = NumberRange.new(0, 360),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.9), NumberSequenceKeypoint.new(1, 0) }),
		Transparency = NumberSequence.new(0.35, 1),
	})
	e.Enabled = true
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 8
	light.Brightness = 1.2
	light.Parent = att
	task.delay(duration, function()
		e.Enabled = false
		tween(light, 0.4, { Brightness = 0 })
	end)
	Debris:AddItem(att, duration + 1)
end

-- One-shot positional sound. `life` cuts it off (with a quick fade) after
-- that many seconds, for long sounds you only want the start of.
-- Shared distance settings so every spell sound carries the same way:
-- full volume within 40 studs, fading out gently up to 800.
ClientFX.ROLLOFF_MIN = 40
ClientFX.ROLLOFF_MAX = 800
function ClientFX.ApplyRolloff(s: Sound)
	s.RollOffMode = Enum.RollOffMode.InverseTapered
	s.RollOffMinDistance = ClientFX.ROLLOFF_MIN
	s.RollOffMaxDistance = ClientFX.ROLLOFF_MAX
end

-- `mine` = the local player caused it (e.g. their bolt hitting far away):
-- play it without distance falloff so they always hear their own hits.
function ClientFX.Sound(id: string, pos: Vector3, volume: number, speed: number?, life: number?, mine: boolean?, startAt: number?)
	if id == "" then
		return
	end
	local s = Instance.new("Sound")
	s.SoundId = id
	s.Volume = volume
	s.PlaybackSpeed = (speed or 1) * (0.94 + math.random() * 0.12)
	if startAt and startAt > 0 then
		s.TimePosition = startAt
	end
	ClientFX.ApplyRolloff(s)
	local camera = workspace.CurrentCamera
	local far = camera and (camera.CFrame.Position - pos).Magnitude > ClientFX.ROLLOFF_MIN
	if mine and far then
		-- Non-positional: parented to SoundService it plays at the listener
		s.Volume = volume * 0.75
		s.Parent = game:GetService("SoundService")
		Debris:AddItem(s, (life or 4) + 0.3)
	else
		local a = anchor(CFrame.new(pos), (life or 4) + 0.3)
		s.Parent = a
	end
	s:Play()
	if life then
		task.delay(life, function()
			tween(s, 0.12, { Volume = 0 })
		end)
	end
end

-- Plays one of the effects in ReplicatedStorage.VFXLibrary (exported from
-- the place's own VFX packs) at `cf`: its emitters run for `duration`
-- seconds, then it cleans itself up. Purely local.
local library: Instance? = nil
local VFXColorizer = nil
-- One of your spell models (ReplicatedStorage.SpellModels), or nil.
function ClientFX.SpellModel(name: string): Instance?
	local f = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	return f and f:FindFirstChild(name) or nil
end

-- Plays a particle-effect model from SpellModels once at `cf`: every emitter
-- bursts its "EmitCount" (or `count`) particles. `scale` grows the particles,
-- `color` tints them (nil keeps the original colors). Returns false if the
-- model isn't there.
-- `color` may also be the string "White": every particle is forced to a
-- glowing white (no dark or black layers).
-- `silent` = true skips the model's own sounds (for repeated bursts).
function ClientFX.EmitModel(name: string, cf: CFrame, scale: number?, color: (Color3 | string)?, count: number?, silent: boolean?): (boolean, boolean)
	local template = ClientFX.SpellModel(name)
	if not template then
		return false, false
	end
	local fx = template:Clone()
	if color == "White" then
		for _, d in ipairs(fx:GetDescendants()) do
			if d:IsA("ParticleEmitter") then
				d.Color = ColorSequence.new(Color3.new(1, 1, 1))
				d.LightEmission = math.max(d.LightEmission, 0.6)
				d.LightInfluence = 0
			end
		end
		color = nil
	end
	if typeof(color) == "Color3" then
		VFXColorizer = VFXColorizer or require(game:GetService("ReplicatedStorage"):WaitForChild("VFXColorizer"))
		VFXColorizer.Apply(fx, color)
	end
	local all = { fx }
	for _, d in ipairs(fx:GetDescendants()) do
		table.insert(all, d)
	end
	local longest = 0
	for _, d in ipairs(all) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Transparency = 1
		elseif d:IsA("ParticleEmitter") then
			d.Enabled = false
			longest = math.max(longest, d.Lifetime.Max)
			if scale and scale ~= 1 then
				local kps = {}
				for _, kp in ipairs(d.Size.Keypoints) do
					table.insert(kps, NumberSequenceKeypoint.new(kp.Time, kp.Value * scale, kp.Envelope * scale))
				end
				d.Size = NumberSequence.new(kps)
			end
		end
	end
	if fx:IsA("BasePart") then
		fx.CFrame = cf
	elseif fx:IsA("Model") then
		fx:PivotTo(cf)
	end
	fx.Parent = folder()
	local hasSound = false
	for _, d in ipairs(fx:GetDescendants()) do
		if d:IsA("ParticleEmitter") then
			local n = count or d:GetAttribute("EmitCount")
			d:Emit(typeof(n) == "number" and n or 3)
		elseif d:IsA("Sound") and silent then
			d:Destroy()
		elseif d:IsA("Sound") then
			-- The model's own sound replaces any built-in one
			hasSound = true
			ClientFX.ApplyRolloff(d)
			d:Play()
			longest = math.max(longest, d.TimeLength > 0 and d.TimeLength or 3)
		end
	end
	game:GetService("Debris"):AddItem(fx, longest + 0.2)
	return true, hasSound
end

function ClientFX.PlayTemplate(name: string, cf: CFrame, duration: number?, scale: number?, color: Color3?)
	library = library or game:GetService("ReplicatedStorage"):FindFirstChild("VFXLibrary")
	local template = library and library:FindFirstChild(name)
	if not template then
		return
	end
	duration = duration or 0.2
	local fx = template:Clone()
	-- Recolor to the caster's magic color
	if typeof(color) == "Color3" then
		VFXColorizer = VFXColorizer or require(game:GetService("ReplicatedStorage"):WaitForChild("VFXColorizer"))
		VFXColorizer.Apply(fx, color)
	end
	local longest = 0
	for _, d in ipairs(fx:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Transparency = 1
		elseif d:IsA("ParticleEmitter") then
			longest = math.max(longest, d.Lifetime.Max)
			if d.Rate <= 0 then
				d:Emit(1) -- one-shot emitters like shockwaves
			end
		elseif d:IsA("Sound") then
			d:Play()
		end
	end
	if fx:IsA("BasePart") then
		fx.Anchored = true
		fx.CanCollide = false
		fx.CanQuery = false
		fx.CanTouch = false
		fx.Transparency = 1
		fx.CFrame = cf
	elseif fx:IsA("Model") then
		fx:PivotTo(cf)
	end
	if scale and scale ~= 1 and fx:IsA("Model") then
		fx:ScaleTo(scale)
	end
	fx.Parent = folder()
	for _, d in ipairs(fx:GetDescendants()) do
		if d:IsA("ParticleEmitter") and d.Rate > 0 then
			d.Enabled = true
		end
	end
	task.delay(duration, function()
		for _, d in ipairs(fx:GetDescendants()) do
			if d:IsA("ParticleEmitter") then
				d.Enabled = false
			end
		end
	end)
	Debris:AddItem(fx, duration + longest + 0.5)
end

return ClientFX
