-- Client-only visuals for the hexagon shield.
-- Cells bloom outward ring by ring, shimmer, ripple where they're hit, and
-- shatter into spinning shards when the shield breaks.
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ShieldShape = require(script.Parent:WaitForChild("ShieldShape"))

local ShieldFX = {}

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
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	return p
end

local function weld(p0: BasePart, p1: BasePart, c0: CFrame)
	local w = Instance.new("Weld")
	w.Part0 = p0
	w.Part1 = p1
	w.C0 = c0
	w.Parent = p1
end

export type Cell = {
	Root: BasePart,
	Parts: { { Part: BasePart, Base: number } },
	Ring: number,
	X: number,
	Y: number,
	Flash: number,
}
export type Shield = {
	Model: Model,
	Center: BasePart,
	Cells: { Cell },
	Light: PointLight,
	Motes: ParticleEmitter,
	Color: Color3,
	UpTime: number?,
	Fade: number,
	Broken: boolean,
}

function ShieldFX.new(color: Color3): Shield
	local pal = palette(color)
	local model = Instance.new("Model")
	model.Name = "HexShield"
	local center = newPart({ Name = "Center", Anchored = true, Size = Vector3.one * 0.1, Transparency = 1 })
	center.Parent = model

	local r = ShieldShape.CELL_RADIUS
	local cells = {}
	for _, c in ipairs(ShieldShape.Cells()) do
		local offset = ShieldShape.CellOffset(c.x, c.y)
		local root = newPart({ Name = "Cell", Size = Vector3.one * 0.05, Transparency = 1 })
		root.CFrame = center.CFrame * offset
		weld(center, root, offset)
		root.Parent = model
		local parts = {}
		local function piece(size: Vector3, cf: CFrame, col: Color3, base: number, material: Enum.Material?)
			local p = newPart({ Size = size, Color = col, Transparency = 1 })
			if material then
				p.Material = material
			end
			p.CFrame = root.CFrame * cf
			weld(root, p, cf)
			p.Parent = model
			table.insert(parts, { Part = p, Base = base })
		end
		-- Edges (pointy-top hexagon, corners at 30 + 60k degrees)
		for k = 0, 5 do
			local a0 = math.rad(30 + 60 * k)
			local a1 = math.rad(30 + 60 * (k + 1))
			local p0 = Vector2.new(math.cos(a0), math.sin(a0)) * r * 0.96
			local p1 = Vector2.new(math.cos(a1), math.sin(a1)) * r * 0.96
			local mid = (p0 + p1) / 2
			local d = p1 - p0
			-- Thicker glowing seams keep each hexagon readable at a distance.
			piece(Vector3.new(d.Magnitude + 0.03, 0.055, 0.035), CFrame.new(mid.X, mid.Y, 0) * CFrame.Angles(0, 0, math.atan2(d.Y, d.X)), pal.Core, 0.32)
		end
		-- Fill: a hexagon of shimmering force field (three overlapping
		-- rectangles). ForceField material is see-through and animated.
		for k = 0, 2 do
			piece(Vector3.new(r * math.sqrt(3) * 0.97, r * 0.97, 0.02), CFrame.new(0, 0, 0.01) * CFrame.Angles(0, 0, math.rad(60 * k)), pal.Mid, 0, Enum.Material.ForceField)
		end
		table.insert(cells, { Root = root, Parts = parts, Ring = c.ring, X = c.x, Y = c.y, Flash = 0 })
	end

	-- Glow and rising motes across the whole face
	local zone = newPart({
		Name = "MoteZone",
		Size = Vector3.new(r * math.sqrt(3) * (ShieldShape.RINGS * 2 + 1), r * (ShieldShape.RINGS * 3 + 2), 0.2),
		Transparency = 1,
	})
	zone.CFrame = center.CFrame
	weld(center, zone, CFrame.new())
	zone.Parent = model
	local motes = Instance.new("ParticleEmitter")
	motes.Shape = Enum.ParticleEmitterShape.Box
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	motes.Color = ColorSequence.new(pal.Core, color)
	motes.LightEmission = 1
	motes.LightInfluence = 0
	motes.Rate = 30
	motes.Lifetime = NumberRange.new(0.6, 1.2)
	motes.Speed = NumberRange.new(0.2, 0.6)
	motes.Acceleration = Vector3.new(0, 2.5, 0)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.14),
		NumberSequenceKeypoint.new(1, 0),
	})
	motes.Enabled = false
	motes.Parent = zone
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = 14
	light.Brightness = 0
	light.Shadows = false
	light.Parent = zone

	model.Parent = getFolder()
	return {
		Model = model,
		Center = center,
		Cells = cells,
		Light = light,
		Motes = motes,
		Color = color,
		Fade = 0,
		Broken = false,
	}
end

-- Ripple: cells near `position` flash, strongest at the impact.
function ShieldFX.Hit(shield: Shield, position: Vector3, maxCells: number?, impactRadius: number?)
	-- Scale the ripple to the hit footprint, with three cells as a visible floor.
	maxCells = math.max(3, maxCells or 3)
	impactRadius = math.max(0, impactRadius or 0.7)
	local ranked = {}
	for _, cell in ipairs(shield.Cells) do
		table.insert(ranked, { Cell = cell, D = (cell.Root.Position - position).Magnitude })
	end
	table.sort(ranked, function(a, b)
		return a.D < b.D
	end)
	local affected = {}
	for _, entry in ipairs(ranked) do
		if entry.D <= impactRadius + 0.3 and #affected < maxCells then
			table.insert(affected, entry)
		end
	end
	local minimumCells = math.min(3, #ranked)
	for _, entry in ipairs(ranked) do
		if #affected >= minimumCells then break end
		local alreadyAdded = false
		for _, selected in ipairs(affected) do
			if selected.Cell == entry.Cell then
				alreadyAdded = true
				break
			end
		end
		if not alreadyAdded then table.insert(affected, entry) end
	end
	for i, entry in ipairs(affected) do
		local cell, d = entry.Cell, entry.D
		local f = 1 - (i - 1) / (#affected + 1) * 0.35
		if f > cell.Flash then
			cell.Delay = d * 0.035 -- the ripple spreads outward
		end
		cell.Flash = math.max(cell.Flash, f)
	end

	-- Sparks at the impact
	local anchor = Instance.new("Part")
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.2
	anchor.CFrame = CFrame.new(position)
	anchor.Parent = getFolder()
	local e = Instance.new("ParticleEmitter")
	e.Enabled = false
	e.Color = ColorSequence.new(palette(shield.Color).Core, shield.Color)
	e.LightEmission = 1
	e.LightInfluence = 0
	e.Lifetime = NumberRange.new(0.2, 0.45)
	e.Speed = NumberRange.new(8, 18)
	e.SpreadAngle = Vector2.new(180, 180)
	e.Drag = 4
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
	e.Parent = anchor
	e:Emit(18)
	Debris:AddItem(anchor, 1)
end

-- Shatter: every piece flies off spinning and fades. The shield can't be
-- reused after this.
function ShieldFX.Break(shield: Shield)
	if shield.Broken then
		return
	end
	shield.Broken = true
	local centerPos = shield.Center.Position
	-- The whole shield shows itself as it shatters
	for _, cell in ipairs(shield.Cells) do
		for _, entry in ipairs(cell.Parts) do
			entry.Part.Transparency = entry.Base
		end
	end
	for _, cell in ipairs(shield.Cells) do
		local outward = (cell.Root.Position - centerPos)
		outward = (outward.Magnitude > 0.1 and outward.Unit or Vector3.yAxis) + shield.Center.CFrame.LookVector * 0.6
		for _, entry in ipairs(cell.Parts) do
			local p = entry.Part
			local cf = p.CFrame
			for _, w in ipairs(p:GetChildren()) do
				if w:IsA("Weld") then
					w:Destroy()
				end
			end
			p.Anchored = true
			p.CFrame = cf
			if p.Transparency < 0.95 then
				local spin = CFrame.Angles(math.random() * 4 - 2, math.random() * 4 - 2, math.random() * 4 - 2)
				local dist = 2 + math.random() * 4
				TweenService:Create(p, TweenInfo.new(0.7, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					CFrame = (cf + outward.Unit * dist + Vector3.new(0, -1.5 * math.random(), 0)) * spin,
					Transparency = 1,
				}):Play()
			end
		end
	end
	shield.Motes.Enabled = false
	shield.Motes:Emit(80)
	TweenService:Create(shield.Light, TweenInfo.new(0.5), { Brightness = 0 }):Play()
	shield.Light.Brightness = 6
	Debris:AddItem(shield.Model, 1.2)
end

-- Call every frame. `cf` is the shield frame (ShieldShape.GetCFrame).
-- Returns false once a lowered shield has fully faded (safe to destroy).
function ShieldFX.Update(shield: Shield, cf: CFrame?, up: boolean, now: number, dt: number): boolean
	if shield.Broken then
		return true
	end
	if up and not shield.UpTime then
		shield.UpTime = now
	elseif not up and shield.UpTime then
		shield.UpTime = nil
	end
	if up then
		shield.Fade = math.min(1, shield.Fade + dt / 0.15)
	else
		shield.Fade = math.max(0, shield.Fade - dt / 0.25)
	end
	if cf then
		shield.Center.CFrame = cf
	end

	-- The shield is invisible until something hits it. Only the hexagons near
	-- each impact light up, then fade, so it "forms" where it's struck.
	shield.Motes.Enabled = false
	local brightest = 0
	for _, cell in ipairs(shield.Cells) do
		if cell.Delay and cell.Delay > 0 then
			cell.Delay -= dt
		else
			cell.Flash = math.max(0, cell.Flash - dt * 1.4)
		end
		local flash = (cell.Delay and cell.Delay > 0) and 0 or cell.Flash
		brightest = math.max(brightest, flash)
		local vis = math.clamp(flash * 1.8, 0, 1) * shield.Fade
		if vis <= 0.001 and cell.Hidden then
			continue
		end
		cell.Hidden = vis <= 0.001
		local shimmer = math.sin(now * 6 + cell.Ring * 0.9 + cell.X) * 0.05
		for _, entry in ipairs(cell.Parts) do
			local base = math.clamp(entry.Base + shimmer - flash * 0.5, 0, 1)
			entry.Part.Transparency = 1 - (1 - base) * vis
		end
	end
	shield.Light.Brightness = 3 * brightest * shield.Fade
	return up or shield.Fade > 0
end

function ShieldFX.Destroy(shield: Shield)
	shield.Model:Destroy()
end

return ShieldFX
