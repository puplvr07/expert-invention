-- Gives every character a moon staff, mounted on the HumanoidRootPart.
-- Clients animate it (StaffAnimClient). The staff starts unequipped (hidden);
-- the Equip button / G key toggles it, and casting a spell equips it.
--
-- Custom model: put a Model named "StaffModel" in ReplicatedStorage to use it
-- instead of the built-in staff. Its PrimaryPart marks the grip with the shaft
-- running along the PrimaryPart's +Y axis, and it needs a part named
-- "StaffHead" at the orb. Spells come out of StaffHead.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local VFXColorizer = require(ReplicatedStorage:WaitForChild("VFXColorizer"))

local equipEvent = ReplicatedStorage:FindFirstChild("StaffEquipEv")
if not equipEvent then
	equipEvent = Instance.new("RemoteEvent")
	equipEvent.Name = "StaffEquipEv"
	equipEvent.Parent = ReplicatedStorage
end

local SILVER = Color3.fromRGB(205, 210, 222)
local DARK_SILVER = Color3.fromRGB(110, 116, 130)
local GOLD = Color3.fromRGB(214, 164, 72)
local DARK_GOLD = Color3.fromRGB(140, 98, 36)
local LEATHER = Color3.fromRGB(92, 22, 28)
local TEAL = Color3.fromRGB(70, 185, 205)

local METAL = Enum.Material.SmoothPlastic
local METAL_REFLECT = 0.25

local function newPart(className: string?): BasePart
	local p = Instance.new(className or "Part") :: BasePart
	p.Anchored = false
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	return p
end

-- Adds the bits every staff needs: hand grips, tip, light, sparkles,
-- equip particles and the swipe trail.
local function addStaffExtras(model: Model, root: BasePart, head: BasePart, color: Color3, length: number, centerY: number)
	for _, name in ipairs({ "GripR", "GripL" }) do
		local grip = Instance.new("Attachment")
		grip.Name = name
		grip.Parent = root
	end

	local tip = Instance.new("Attachment")
	tip.Name = "Tip"
	tip.Parent = head

	if not head:FindFirstChildOfClass("PointLight") then
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 10
		light.Brightness = 1.5
		light.Parent = head
	end

	local sparkles = Instance.new("ParticleEmitter")
	sparkles.Name = "Sparkles"
	sparkles.Color = ColorSequence.new(color)
	sparkles.LightEmission = 1
	sparkles.LightInfluence = 0
	sparkles.Rate = 10
	sparkles.Lifetime = NumberRange.new(0.6, 1.2)
	sparkles.Speed = NumberRange.new(0.3, 0.8)
	sparkles.SpreadAngle = Vector2.new(180, 180)
	sparkles.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.16), NumberSequenceKeypoint.new(1, 0) })
	sparkles.Transparency = NumberSequence.new(0.2, 1)
	sparkles.Parent = head

	-- Ribbon of light left behind when the staff is swung (spirits swipe).
	-- Attachments are in the head's frame, which shares the staff's axes.
	local headY = root.CFrame:PointToObjectSpace(head.Position).Y
	local a0 = Instance.new("Attachment")
	a0.Name = "SwipeA"
	a0.Position = Vector3.new(0, 0.7, 0)
	a0.Parent = head
	local a1 = Instance.new("Attachment")
	a1.Name = "SwipeB"
	a1.Position = Vector3.new(0, -math.min(2.2, headY), 0)
	a1.Parent = head
	local trail = Instance.new("Trail")
	trail.Name = "SwipeTrail"
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Enabled = false
	trail.Lifetime = 0.28
	trail.LightEmission = 1
	trail.LightInfluence = 0
	trail.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	trail.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.15),
		NumberSequenceKeypoint.new(1, 1),
	})
	trail.WidthScale = NumberSequence.new(1, 0.3)
	trail.Parent = head

	-- Invisible volume along the whole staff for equip/unequip particles
	local aura = newPart()
	aura.Name = "Aura"
	aura.Size = Vector3.new(0.7, length, 0.7)
	aura.Transparency = 1
	aura.CFrame = root.CFrame * CFrame.new(0, centerY, 0)
	local w = Instance.new("Weld")
	w.Part0 = root
	w.Part1 = aura
	w.C0 = CFrame.new(0, centerY, 0)
	w.Parent = aura
	aura.Parent = model

	local motes = Instance.new("ParticleEmitter")
	motes.Name = "Materialize"
	motes.Shape = Enum.ParticleEmitterShape.Box
	motes.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	motes.Enabled = false
	motes.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
	motes.LightEmission = 1
	motes.LightInfluence = 0
	motes.Lifetime = NumberRange.new(0.5, 1)
	motes.Speed = NumberRange.new(1, 4)
	motes.SpreadAngle = Vector2.new(180, 180)
	motes.Drag = 3
	motes.Acceleration = Vector3.new(0, 3, 0)
	motes.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0) })
	motes.Parent = aura
	local glints = Instance.new("ParticleEmitter")
	glints.Name = "Glints"
	glints.Shape = Enum.ParticleEmitterShape.Box
	glints.Enabled = false
	glints.Color = ColorSequence.new(color)
	glints.LightEmission = 1
	glints.LightInfluence = 0
	glints.Lifetime = NumberRange.new(0.3, 0.5)
	glints.Speed = NumberRange.new(0, 0)
	glints.Rotation = NumberRange.new(0, 360)
	glints.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.3, 0.7),
		NumberSequenceKeypoint.new(1, 0),
	})
	glints.Parent = aura

	model:SetAttribute("OrbY", headY)
end

-- Built-in staff, made of smooth rounded pieces. Staff frame: Y along the
-- shaft, the crescent in the XY plane, Z is thickness. Y = 0 is the root.
local function buildStaffModel(color: Color3): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Staff"

	local root = newPart()
	root.Name = "StaffHandle"
	root.Size = Vector3.one * 0.2
	root.Transparency = 1
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local function add(part: BasePart, cf: CFrame, partColor: Color3, material: Enum.Material, parent: BasePart?)
		local p0 = parent or root
		part.CFrame = p0.CFrame * cf
		part.Color = partColor
		part.Material = material
		if material == METAL then
			part.Reflectance = METAL_REFLECT
		end
		local weld = Instance.new("Weld")
		weld.Part0 = p0
		weld.Part1 = part
		weld.C0 = cf
		weld.Parent = part
		part.Parent = model
		return part
	end

	-- Round section of the shaft from y0 to y1.
	local function rod(y0: number, y1: number, diameter: number, partColor: Color3, material: Enum.Material)
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(y1 - y0, diameter, diameter)
		return add(p, CFrame.new(0, (y0 + y1) / 2, 0) * CFrame.Angles(0, 0, math.pi / 2), partColor, material)
	end

	-- Ellipsoid (sphere mesh stretched to the part's size).
	local function blob(cf: CFrame, size: Vector3, partColor: Color3, material: Enum.Material, name: string?)
		local p = newPart()
		p.Size = size
		if name then
			p.Name = name
		end
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
		return add(p, cf, partColor, material)
	end

	-- Rounded collar ring on the shaft.
	local function collar(y: number, diameter: number, height: number, partColor: Color3)
		return blob(CFrame.new(0, y, 0), Vector3.new(diameter, height, diameter), partColor, METAL)
	end

	-- Smooth tube through points in the staff's XY plane, with an oval cross
	-- section (width in-plane, depth across). widthAt(t) can taper it.
	local function tube(points: { Vector3 }, widthAt: (number) -> number, depth: number, partColor: Color3)
		local n = #points
		for i = 1, n - 1 do
			local p0, p1 = points[i], points[i + 1]
			local d = p1 - p0
			local len = d.Magnitude
			if len > 1e-4 then
				local t = (i - 0.5) / (n - 1)
				local w = widthAt(t)
				local x = d.Unit
				local y = Vector3.zAxis:Cross(x)
				local seg = newPart()
				seg.Size = Vector3.new(len, w, depth)
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Cylinder
				mesh.Parent = seg
				add(seg, CFrame.fromMatrix((p0 + p1) / 2, x, y), partColor, METAL)
				-- Rounded joint so segments blend together
				if i < n - 1 then
					local wj = widthAt(i / (n - 1))
					blob(CFrame.fromMatrix(p1, x, y), Vector3.new(wj, wj, depth), partColor, METAL)
				end
			end
		end
	end

	local function arcPoints(center: Vector3, radius: number, fromDeg: number, toDeg: number, steps: number): { Vector3 }
		local pts = {}
		for i = 0, steps do
			local a = math.rad(fromDeg + (toDeg - fromDeg) * i / steps)
			table.insert(pts, center + Vector3.new(math.cos(a) * radius, math.sin(a) * radius, 0))
		end
		return pts
	end

	local function taper(maxW: number, minW: number): (number) -> number
		return function(t)
			return minW + (maxW - minW) * math.sin(math.pi * t) ^ 0.7
		end
	end

	-- Tapered spike from `base` pointing along `dir` (in the XY plane).
	local function spike(base: Vector3, dir: Vector3, length: number, width: number, partColor: Color3)
		local pts = {}
		for i = 0, 3 do
			table.insert(pts, base + dir.Unit * length * i / 3)
		end
		tube(pts, function(t)
			return width * (1 - t) + 0.02
		end, width * 0.6, partColor)
	end

	local function gem(cf: CFrame, size: number)
		local g = blob(cf, Vector3.new(size * 0.8, size, size * 0.6), color, Enum.Material.Neon, "Gem")
		local shell = blob(cf, Vector3.new(size * 1.05, size * 1.25, size * 0.8), Color3.fromRGB(235, 240, 255), Enum.Material.Glass)
		shell.Transparency = 0.6
		return g
	end

	------------------------------------------------------------ butt end
	spike(Vector3.new(0, -3.05, 0), Vector3.new(0, -1, 0), 0.5, 0.26, SILVER)
	local pommel = blob(CFrame.new(0, -3.0, 0), Vector3.new(0.42, 0.34, 0.42), GOLD, METAL, "Pommel")
	collar(-2.85, 0.4, 0.14, GOLD)
	local glass = rod(-2.8, -2.05, 0.27, TEAL, Enum.Material.Glass)
	glass.Transparency = 0.25
	blob(CFrame.new(0, -2.42, 0), Vector3.new(0.16, 0.5, 0.16), TEAL, Enum.Material.Neon)
	collar(-2.05, 0.4, 0.14, SILVER)

	-- Lower crescent guard (points down) with small spikes
	tube(arcPoints(Vector3.new(0, -2.2, 0), 0.58, 20, 160, 12), taper(0.16, 0.03), 0.1, SILVER)
	for _, deg in ipairs({ 55, 90, 125 }) do
		local a = math.rad(deg)
		local out = Vector3.new(math.cos(a), math.sin(a), 0)
		spike(Vector3.new(0, -2.2, 0) + out * 0.6, out, 0.2, 0.07, SILVER)
	end
	rod(-1.98, -1.62, 0.3, SILVER, METAL)
	collar(-1.62, 0.38, 0.12, GOLD)

	------------------------------------------------------------ leather grip
	rod(-1.6, 0.2, 0.28, LEATHER, Enum.Material.Leather)
	-- Wrapped bindings
	for y = -1.45, 0.05, 0.22 do
		blob(CFrame.new(0, y, 0) * CFrame.Angles(0, 0, 0.12), Vector3.new(0.31, 0.06, 0.31), Color3.fromRGB(70, 14, 20), Enum.Material.Leather)
	end
	collar(0.22, 0.36, 0.16, GOLD)
	collar(0.34, 0.3, 0.08, DARK_GOLD)

	------------------------------------------------------------ upper shaft (slightly tapered)
	rod(0.36, 1.2, 0.25, SILVER, METAL)
	rod(1.2, 2.12, 0.23, SILVER, METAL)
	-- Gold spiral wrap
	local turns, steps = 3, 40
	local spiral = {}
	for i = 0, steps do
		local t = i / steps
		local angle = t * turns * math.pi * 2
		table.insert(spiral, Vector3.new(math.cos(angle) * 0.13, 0.45 + t * 1.6, math.sin(angle) * 0.13))
	end
	for i = 1, #spiral do
		blob(CFrame.new(spiral[i]), Vector3.one * 0.075, GOLD, METAL)
	end
	-- Mid-shaft gem collar
	collar(1.2, 0.32, 0.14, GOLD)
	for i = 0, 3 do
		local a = i * math.pi / 2
		gem(CFrame.new(math.cos(a) * 0.16, 1.2, math.sin(a) * 0.16) * CFrame.Angles(0, -a, 0), 0.1)
	end

	------------------------------------------------------------ head
	collar(2.12, 0.36, 0.14, GOLD)
	blob(CFrame.new(0, 2.3, 0), Vector3.new(0.3, 0.36, 0.3), DARK_GOLD, METAL)
	blob(CFrame.new(0, 2.46, 0), Vector3.new(0.4, 0.3, 0.4), SILVER, METAL)
	gem(CFrame.new(0, 2.46, 0.2), 0.13)

	-- Gold filigree curls under the crescent
	tube(arcPoints(Vector3.new(-0.34, 2.6, 0), 0.22, -40, 220, 10), function() return 0.05 end, 0.05, GOLD)
	tube(arcPoints(Vector3.new(0.34, 2.6, 0), 0.22, -40, 220, 10), function() return 0.05 end, 0.05, GOLD)
	tube(arcPoints(Vector3.new(-0.62, 2.74, 0), 0.1, 0, 300, 6), function() return 0.035 end, 0.04, GOLD)
	tube(arcPoints(Vector3.new(0.62, 2.74, 0), 0.1, -120, 180, 6), function() return 0.035 end, 0.04, GOLD)

	-- Crescent moon: smooth tapered blade, gold inner trim, spikes, gem tips
	local moonCenter = Vector3.new(0, 3.4, 0)
	local moonRadius = 0.98
	tube(arcPoints(moonCenter, moonRadius, 125, 415, 26), taper(0.3, 0.03), 0.13, SILVER)
	tube(arcPoints(moonCenter, moonRadius - 0.17, 140, 400, 20), taper(0.05, 0.015), 0.08, GOLD)
	for _, deg in ipairs({ 320, 345, 10, 35 }) do
		local a = math.rad(deg)
		local out = Vector3.new(math.cos(a), math.sin(a), 0)
		local long = deg == 345 or deg == 10
		spike(moonCenter + out * (moonRadius + 0.05), out, long and 0.42 or 0.26, 0.09, SILVER)
	end
	for _, deg in ipairs({ 125, 415 }) do
		local a = math.rad(deg)
		gem(CFrame.new(moonCenter + Vector3.new(math.cos(a), math.sin(a), 0) * moonRadius), 0.15)
	end

	-- Orb: white-hot core, colored glow, glass shell, halo, spinning ring
	local orb = blob(CFrame.new(moonCenter), Vector3.one * 0.6, color, Enum.Material.Neon, "StaffHead")
	blob(CFrame.new(moonCenter), Vector3.one * 0.34, Color3.new(1, 1, 1), Enum.Material.Neon, "OrbCore")
	local shell = blob(CFrame.new(moonCenter), Vector3.one * 0.82, Color3.fromRGB(230, 240, 255), Enum.Material.Glass, "OrbShell")
	shell.Transparency = 0.55
	local halo = newPart()
	halo.Name = "StaffHalo"
	halo.Shape = Enum.PartType.Ball
	halo.Size = Vector3.one * 1.1
	halo.Transparency = 0.25
	add(halo, CFrame.new(moonCenter), color, Enum.Material.ForceField)

	local ringRoot = newPart()
	ringRoot.Name = "OrbRingRoot"
	ringRoot.Size = Vector3.one * 0.05
	ringRoot.Transparency = 1
	add(ringRoot, CFrame.new(moonCenter) * CFrame.Angles(0.5, 0, 0.3), GOLD, METAL)
	local ringWeld = ringRoot:FindFirstChildOfClass("Weld") :: Weld
	ringWeld:SetAttribute("Spin", 1.2)
	for i = 0, 23 do
		local a = i / 24 * math.pi * 2
		local seg = newPart()
		seg.Name = "OrbRing"
		seg.Size = Vector3.new(2 * math.pi * 0.55 / 24 * 1.15, 0.035, 0.035)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Cylinder
		mesh.Parent = seg
		add(seg, CFrame.Angles(0, a, 0) * CFrame.new(0, 0, 0.55), GOLD, METAL, ringRoot)
	end

	addStaffExtras(model, root, orb, color, 7.6, 0.5)
	return model, root
end

-- Apprentice staff: a gnarled wooden branch with twine wraps and a small
-- crystal caught in its curled top. Same frame as the moon staff (Y along
-- the shaft, grip around Y = -1).
local function buildWoodenStaff(color: Color3): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Staff"
	local root = newPart()
	root.Name = "StaffHandle"
	root.Size = Vector3.one * 0.2
	root.Transparency = 1
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local WOOD = Color3.fromRGB(105, 72, 44)
	local WOOD_DARK = Color3.fromRGB(70, 46, 28)
	local TWINE = Color3.fromRGB(176, 150, 104)

	local function add(part: BasePart, cf: CFrame, c: Color3, material: Enum.Material)
		part.CFrame = cf
		part.Color = c
		part.Material = material
		local w = Instance.new("Weld")
		w.Part0 = root
		w.Part1 = part
		w.C0 = cf
		w.Parent = part
		part.Parent = model
		return part
	end
	local function segment(p0: Vector3, p1: Vector3, d: number, c: Color3)
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		local len = (p1 - p0).Magnitude
		p.Size = Vector3.new(len + d * 0.3, d, d)
		local x = (p1 - p0).Unit
		local y = Vector3.zAxis:Cross(x)
		if y.Magnitude < 1e-3 then
			y = Vector3.xAxis:Cross(x)
		end
		return add(p, CFrame.fromMatrix((p0 + p1) / 2, x, y.Unit), c, Enum.Material.Wood)
	end
	local function knot(pos: Vector3, size: number)
		local p = newPart()
		p.Size = Vector3.new(size, size * 0.8, size)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
		return add(p, CFrame.new(pos), WOOD_DARK, Enum.Material.Wood)
	end

	-- A slightly crooked, tapering shaft from butt to head
	local points = {}
	for i = 0, 12 do
		local t = i / 12
		local y = -3.1 + t * 5.6
		local wobble = Vector3.new(math.sin(t * 9.1) * 0.06, 0, math.cos(t * 7.3) * 0.06)
		table.insert(points, Vector3.new(0, y, 0) + wobble)
	end
	for i = 1, #points - 1 do
		local t = i / #points
		segment(points[i], points[i + 1], 0.32 - t * 0.1, (i % 3 == 0) and WOOD_DARK or WOOD)
	end
	-- Knots and a little side twig
	knot(points[3] + Vector3.new(0.12, 0, 0), 0.2)
	knot(points[8] + Vector3.new(-0.1, 0, 0.05), 0.18)
	segment(points[7], points[7] + Vector3.new(0.35, 0.45, 0), 0.07, WOOD)
	-- Twine wraps on the grip
	for y = -1.4, -0.5, 0.18 do
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.06, 0.35, 0.35)
		add(p, CFrame.new(0, y, 0) * CFrame.Angles(0.15, 0, math.pi / 2), TWINE, Enum.Material.Fabric)
	end
	-- Curled top cradling the crystal
	local top = points[#points]
	local claw = {}
	for i = 0, 8 do
		local a = math.rad(-60 + i * 40)
		table.insert(claw, top + Vector3.new(math.cos(a) * 0.45, 0.35 + math.sin(a) * 0.45 + 0.1, 0))
	end
	for i = 1, #claw - 1 do
		segment(claw[i], claw[i + 1], 0.12, WOOD)
	end
	local crystalPos = top + Vector3.new(0, 0.5, 0)
	local crystal = newPart()
	crystal.Name = "StaffHead"
	crystal.Size = Vector3.new(0.3, 0.55, 0.3)
	local cm = Instance.new("SpecialMesh")
	cm.MeshType = Enum.MeshType.Sphere
	cm.Parent = crystal
	add(crystal, CFrame.new(crystalPos), color, Enum.Material.Neon)
	local glass = newPart()
	glass.Name = "Gem"
	glass.Size = Vector3.new(0.4, 0.7, 0.4)
	local gm = Instance.new("SpecialMesh")
	gm.MeshType = Enum.MeshType.Sphere
	gm.Parent = glass
	add(glass, CFrame.new(crystalPos), Color3.fromRGB(230, 240, 255), Enum.Material.Glass).Transparency = 0.6

	addStaffExtras(model, root, crystal, color, 6.6, -0.3)
	return model, root
end

-- Creator staff: a hand-crafted gnarled wizard's staff. The shaft and crook
-- are made of thin wooden strands twisted around each other like rope, with
-- grooves and irregular bends. A cream cloth grip with an iron band wraps
-- the lower shaft, a vine with leaves and tiny flowers spirals up the wood,
-- moss and mushrooms grow on it, and root tendrils replace a clean-cut foot.
-- The crook ends in a blunt knobbed tip with a twine lashing; an iron hook
-- under the crook's arc carries an angular lantern on a short chain. Two
-- feathers and a bead charm hang from the crook. Inside the lantern burns
-- an orange flame (Fire Vfx) with sparkles around it, and spells come out of
-- the lantern (StaffHead).
local function buildCreatorStaff(color: Color3): (Model, BasePart)
	local model = Instance.new("Model")
	model.Name = "Staff"
	local root = newPart()
	root.Name = "StaffHandle"
	root.Size = Vector3.one * 0.2
	root.Transparency = 1
	root.CFrame = CFrame.new()
	root.Parent = model
	model.PrimaryPart = root

	local WOOD = Color3.fromRGB(96, 66, 40)
	local WOOD_DARK = Color3.fromRGB(63, 42, 25)
	local CLOTH = Color3.fromRGB(226, 214, 190)
	local TWINE = Color3.fromRGB(150, 118, 82)
	local IRON = Color3.fromRGB(58, 60, 66)
	local PANE = Color3.fromRGB(210, 225, 235)
	local LEAF = Color3.fromRGB(88, 122, 62)
	local MOSS = Color3.fromRGB(74, 96, 52)
	local FLOWER = Color3.fromRGB(235, 232, 225)
	local SHROOM = Color3.fromRGB(146, 92, 68)
	local FEATHER = Color3.fromRGB(228, 222, 210)
	local BEAD = Color3.fromRGB(196, 146, 64)
	local FLAME = Color3.fromRGB(255, 150, 50)
	local FLAME_HOT = Color3.fromRGB(255, 200, 110)

	local function add(part: BasePart, cf: CFrame, c: Color3, material: Enum.Material)
		part.CFrame = cf
		part.Color = c
		part.Material = material
		local w = Instance.new("Weld")
		w.Part0 = root
		w.Part1 = part
		w.C0 = cf
		w.Parent = part
		part.Parent = model
		return part
	end
	local function segment(p0: Vector3, p1: Vector3, d: number, c: Color3)
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		local len = (p1 - p0).Magnitude
		p.Size = Vector3.new(len + d * 0.3, d, d)
		local x = (p1 - p0).Unit
		local y = Vector3.zAxis:Cross(x)
		if y.Magnitude < 1e-3 then
			y = Vector3.xAxis:Cross(x)
		end
		return add(p, CFrame.fromMatrix((p0 + p1) / 2, x, y.Unit), c, Enum.Material.Wood)
	end
	-- Perpendicular frames along a polyline, for wrapping strands around it
	local function pathFrames(pts)
		local frames = {}
		for i, p in ipairs(pts) do
			local t
			if i == 1 then
				t = (pts[2] - pts[1]).Unit
			elseif i == #pts then
				t = (pts[i] - pts[i - 1]).Unit
			else
				t = ((pts[i + 1] - pts[i]).Unit + (pts[i] - pts[i - 1]).Unit).Unit
			end
			local u = Vector3.yAxis:Cross(t)
			if u.Magnitude < 1e-3 then
				u = Vector3.xAxis:Cross(t)
			end
			u = u.Unit
			frames[i] = { p = p, u = u, v = t:Cross(u).Unit }
		end
		return frames
	end
	-- A wooden limb made of thin strands twisted around the path: rope-like
	-- ridges and grooves instead of a smooth tube. d0 -> d1 tapers it.
	local function twistedLimb(pts, d0, d1, strands, twist)
		local frames = pathFrames(pts)
		local n = #frames
		for s = 1, strands do
			local base = (s - 1) * (math.pi * 2 / strands)
			local prev
			for i, f in ipairs(frames) do
				local t = (i - 1) / (n - 1)
				local d = d0 + (d1 - d0) * t
				local ang = base + t * twist + math.noise(t * 3.1, s * 7.3) * 0.22
				local p = f.p + (f.u * math.cos(ang) + f.v * math.sin(ang)) * d * 0.16
				if prev then
					segment(prev, p, d * 0.58, ((i + s) % 2 == 0) and WOOD_DARK or WOOD)
				end
				prev = p
			end
		end
	end
	-- A thin side branch: starts thick so it reads as the wood splitting,
	-- tapers into a swirl, ends in small broken twigs
	local function curl(from, pts, d0, d1)
		segment(from, pts[1], d0, WOOD)
		local n = #pts
		for i = 1, n - 1 do
			local t = (i + 1) / n
			segment(pts[i], pts[i + 1], d0 + (d1 - d0) * t, (i % 2 == 0) and WOOD_DARK or WOOD)
		end
		-- Broken twig ends: two short jagged stubs past the tip
		local tipDir = (pts[n] - pts[n - 1]).Unit
		local side = Vector3.yAxis:Cross(tipDir).Unit
		segment(pts[n], pts[n] + (tipDir * 0.5 + side * 0.4).Unit * 0.14, d1 * 0.8, WOOD_DARK)
		segment(pts[n], pts[n] + (tipDir * 0.3 - side * 0.6 + Vector3.yAxis * 0.4).Unit * 0.11, d1 * 0.6, WOOD_DARK)
	end
	local function blob(pos: Vector3, size: Vector3, c: Color3, material: Enum.Material)
		local p = newPart()
		p.Size = size
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
		return add(p, CFrame.new(pos), c, material)
	end

	-- The shaft: thicker at the base, narrower toward the crook, grown bends
	local points = {}
	for i = 0, 10 do
		local t = i / 10
		local y = -2.9 + t * 5
		local bend = Vector3.new(math.sin(t * 5.2) * 0.07, 0, math.cos(t * 4.1) * 0.06)
		table.insert(points, Vector3.new(0, y, 0) + bend)
	end
	twistedLimb(points, 0.42, 0.26, 3, math.pi * 4.4)

	-- Subtle carved swirls in the bark: thin darker rings around the shaft
	for _, y in ipairs({ -2.0, -1.72, 0.55 }) do
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.05, 0.46, 0.46)
		add(p, CFrame.new(0, y, 0) * CFrame.Angles(0.06, 0, math.pi / 2), WOOD_DARK, Enum.Material.Wood)
	end

	-- Oval knot hole in the upper third
	local hole = newPart()
	hole.Size = Vector3.new(0.1, 0.18, 0.14)
	local holeMesh = Instance.new("SpecialMesh")
	holeMesh.MeshType = Enum.MeshType.Sphere
	holeMesh.Scale = Vector3.new(0.5, 1, 0.7)
	holeMesh.Parent = hole
	add(hole, CFrame.new(points[8] + Vector3.new(-0.15, 0.05, 0.02)) * CFrame.Angles(0, 0, 0.35), Color3.fromRGB(30, 20, 12), Enum.Material.Wood)

	-- Grip: pale cream cloth strips with visible overlap and uneven edges
	for i, y in ipairs({ -1.42, -1.31, -1.22, -1.1, -0.99, -0.9, -0.79, -0.68 }) do
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.05, (i % 3 == 0) and 0.34 or 0.42, (i % 3 == 0) and 0.34 or 0.42)
		add(p, CFrame.new(math.sin(i * 1.7) * 0.015, y, 0) * CFrame.Angles(0.1 + (i % 2) * 0.05, i * 0.6, math.pi / 2), (i % 2 == 0) and CLOTH or CLOTH:Lerp(WOOD, 0.12), Enum.Material.Fabric)
	end
	-- One dark iron band around the shaft below the grip
	local band = newPart()
	band.Shape = Enum.PartType.Cylinder
	band.Size = Vector3.new(0.08, 0.5, 0.5)
	add(band, CFrame.new(0, -1.58, 0) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)

	-- The crook: flows from the shaft in the same vertical plane, keeps the
	-- shepherd's-crook silhouette (lowest arc out front, space beneath), and
	-- the tip rises back over the shaft, ending in a blunt knobbed swirl
	local top = points[#points]
	local crook = {
		top,
		Vector3.new(0, 2.4, -0.08),
		Vector3.new(0, 2.62, -0.28),
		Vector3.new(0, 2.72, -0.55),
		Vector3.new(0, 2.68, -0.85),
		Vector3.new(0, 2.5, -1.15),
		Vector3.new(0, 2.28, -1.38),
		Vector3.new(0, 2.05, -1.5),
		Vector3.new(0, 1.95, -1.55),
		Vector3.new(0, 1.98, -1.45),
		Vector3.new(0, 2.12, -1.35),
		Vector3.new(0, 2.3, -1.28),
		Vector3.new(0, 2.5, -1.25),
		Vector3.new(0, 2.68, -1.22),
		Vector3.new(0, 2.82, -1.12),
		Vector3.new(0, 2.88, -0.95),
		Vector3.new(0, 2.85, -0.8),
		Vector3.new(0, 2.72, -0.72),
		Vector3.new(0, 2.62, -0.78),
		Vector3.new(0, 2.6, -0.88),
		Vector3.new(0, 2.68, -0.94),
		Vector3.new(0, 2.74, -0.9),
		Vector3.new(0, 2.72, -0.84),
	}
	twistedLimb(crook, 0.26, 0.1, 2, math.pi * 3.6)
	-- Blunt, slightly knobbed tip
	blob(crook[#crook], Vector3.new(0.14, 0.12, 0.14), WOOD_DARK, Enum.Material.Wood)

	-- Side branches (kept from before), now ending in broken twigs
	curl(points[7], {
		Vector3.new(0, 0.72, -0.1),
		Vector3.new(0, 0.92, -0.28),
		Vector3.new(0, 1.02, -0.5),
		Vector3.new(0, 1.0, -0.68),
		Vector3.new(0, 0.88, -0.74),
		Vector3.new(0, 0.78, -0.66),
		Vector3.new(0, 0.8, -0.54),
	}, 0.16, 0.06)
	curl(points[9], {
		Vector3.new(0, 1.78, 0.18),
		Vector3.new(0, 1.95, 0.32),
		Vector3.new(0, 2.08, 0.28),
		Vector3.new(0, 2.1, 0.16),
		Vector3.new(0, 2.0, 0.08),
	}, 0.14, 0.05)
	curl(crook[4], {
		Vector3.new(0, 2.82, -0.4),
		Vector3.new(0, 2.9, -0.22),
		Vector3.new(0, 2.92, -0.08),
		Vector3.new(0, 2.88, 0.02),
		Vector3.new(0, 2.8, 0.02),
		Vector3.new(0, 2.76, -0.06),
	}, 0.13, 0.05)
	curl(crook[7], {
		Vector3.new(0, 2.35, -1.3),
		Vector3.new(0, 2.22, -1.42),
		Vector3.new(0, 2.18, -1.52),
		Vector3.new(0, 2.24, -1.56),
		Vector3.new(0, 2.32, -1.5),
		Vector3.new(0, 2.34, -1.42),
		Vector3.new(0, 2.3, -1.38),
	}, 0.12, 0.05)

	-- A thin vine spiraling loosely up the shaft, thicker near the top
	local vine = {}
	for i = 0, 14 do
		local t = i / 14
		local y = -2.15 + t * 4
		local r = 0.2 - t * 0.05
		local a = t * math.pi * 4.6
		table.insert(vine, Vector3.new(math.cos(a) * r, y, math.sin(a) * r))
	end
	for i = 1, #vine - 1 do
		local t = i / #vine
		segment(vine[i], vine[i + 1], 0.04 + t * 0.05, (i % 3 == 0) and MOSS or LEAF)
	end
	-- Small leaves and a few tiny flowers along the upper vine
	for i, t in ipairs({ 0.55, 0.66, 0.78, 0.9 }) do
		local a = t * math.pi * 4.6
		local r = 0.2 - t * 0.05
		local lp = Vector3.new(math.cos(a) * r, -2.15 + t * 4, math.sin(a) * r)
		local leaf = newPart()
		leaf.Size = Vector3.new(0.16, 0.02, 0.09)
		add(leaf, CFrame.new(lp) * CFrame.Angles(a, t * 9, 0.4), (i % 2 == 0) and LEAF or MOSS, Enum.Material.Grass)
	end
	for i, t in ipairs({ 0.72, 0.85, 0.97 }) do
		local a = t * math.pi * 4.6
		local r = 0.2 - t * 0.05
		local fp = Vector3.new(math.cos(a) * r, -2.15 + t * 4, math.sin(a) * r) + Vector3.new(0, 0.05, 0)
		blob(fp, Vector3.new(0.06, 0.06, 0.06), (i == 2) and Color3.fromRGB(150, 170, 220) or FLOWER, Enum.Material.SmoothPlastic)
	end

	-- Moss patches at the joints, where branches meet the shaft, near base
	local function moss(pos: Vector3, s: number)
		local p = newPart()
		p.Size = Vector3.new(s, s * 0.4, s)
		local mesh = Instance.new("SpecialMesh")
		mesh.MeshType = Enum.MeshType.Sphere
		mesh.Parent = p
		add(p, CFrame.new(pos), MOSS, Enum.Material.Grass)
	end
	moss(points[1] + Vector3.new(0.1, -0.05, 0.05), 0.26)
	moss(points[7] + Vector3.new(0.06, 0.05, -0.06), 0.2)
	moss(points[9] + Vector3.new(-0.05, 0.05, 0.14), 0.18)
	moss(top + Vector3.new(0, 0.06, -0.05), 0.2)

	-- Root tendrils instead of a clean-cut foot
	for i = 0, 3 do
		local a = math.rad(i * 90 + 25)
		local dir = Vector3.new(math.cos(a), 0, math.sin(a))
		local r0 = points[1] + dir * 0.12
		local r1 = r0 + dir * 0.22 + Vector3.new(0, -0.28, 0)
		local r2 = r1 + dir * 0.12 + Vector3.new(0, -0.14, 0)
		segment(points[1], r1, 0.16 - i * 0.015, WOOD_DARK)
		segment(r1, r2, 0.08, WOOD_DARK)
		blob(r2, Vector3.new(0.08, 0.07, 0.08), WOOD_DARK, Enum.Material.Wood)
	end

	-- Two or three small mushrooms on the shaft
	local function shroom(pos: Vector3, s: number, cf: CFrame?)
		local stem = newPart()
		stem.Shape = Enum.PartType.Cylinder
		stem.Size = Vector3.new(0.1 * s, 0.045 * s, 0.045 * s)
		add(stem, (cf or CFrame.new(pos)) * CFrame.new(0, 0.05 * s, 0), CLOTH, Enum.Material.SmoothPlastic)
		local cap = newPart()
		cap.Size = Vector3.new(0.12 * s, 0.07 * s, 0.12 * s)
		local cm = Instance.new("SpecialMesh")
		cm.MeshType = Enum.MeshType.Sphere
		cm.Scale = Vector3.new(1, 0.6, 1)
		cm.Parent = cap
		add(cap, (cf or CFrame.new(pos)) * CFrame.new(0, 0.11 * s, 0), SHROOM, Enum.Material.SmoothPlastic)
	end
	shroom(points[2] + Vector3.new(0.16, -0.02, 0.06), 1)
	shroom(points[2] + Vector3.new(0.19, -0.09, 0.1), 0.7)
	shroom(points[6] + Vector3.new(-0.17, 0, 0.04), 0.85)

	-- Charms: two feathers on thin cords from the crook, near the lantern
	-- but clear of its swing, plus a bead charm tied to a side branch
	local function cord(from: Vector3, to: Vector3)
		segment(from, to, 0.02, TWINE)
	end
	local function feather(from: Vector3, drop: number, tilt: number)
		local at = from + Vector3.new(0.06, -drop, 0.04)
		cord(from, at)
		local f = newPart()
		f.Size = Vector3.new(0.035, 0.24, 0.1)
		local fmesh = Instance.new("SpecialMesh")
		fmesh.MeshType = Enum.MeshType.Sphere
		fmesh.Scale = Vector3.new(0.5, 1, 0.55)
		fmesh.Parent = f
		add(f, CFrame.new(at + Vector3.new(0, -0.12, 0)) * CFrame.Angles(0, tilt, 0.15), FEATHER, Enum.Material.Fabric)
	end
	feather(Vector3.new(0, 2.32, -1.28), 0.3, 0.6)
	feather(Vector3.new(0, 2.5, -1.22), 0.42, -0.7)
	cord(Vector3.new(0, 0.79, -0.6), Vector3.new(0.03, 0.7, -0.63))
	blob(Vector3.new(0.03, 0.65, -0.63), Vector3.new(0.07, 0.07, 0.07), BEAD, Enum.Material.SmoothPlastic)

	-- Twine lashing where the chain attaches, so it looks intentional
	local hook = Vector3.new(0, 1.93, -1.55)
	for i = 0, 2 do
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.045, 0.2, 0.2)
		add(p, CFrame.new(hook + Vector3.new(0, 0.06, -i * 0.05 + 0.05)) * CFrame.Angles(0, i * 0.5, math.pi / 2), TWINE, Enum.Material.Fabric)
	end
	local hookRing = newPart()
	hookRing.Shape = Enum.PartType.Cylinder
	hookRing.Size = Vector3.new(0.06, 0.14, 0.14)
	add(hookRing, CFrame.new(hook) * CFrame.Angles(0, math.pi / 2, 0), IRON, Enum.Material.Metal)

	-- The lantern assembly hangs from an invisible mount AT the hook, so its
	-- pivot is the hook, not its own center. Clients swing the LanternSwing
	-- weld; everything welded to the mount swings with it, kept upright,
	-- limited to ~25 degrees with damping (see StaffAnim.updateLantern).
	local mount = newPart()
	mount.Name = "LanternMount"
	mount.Size = Vector3.one * 0.1
	mount.Transparency = 1
	add(mount, CFrame.new(hook), IRON, Enum.Material.Metal)
	local swing = Instance.new("Weld")
	swing.Name = "LanternSwing"
	swing.Part0 = root
	swing.Part1 = mount
	swing.C0 = CFrame.new(hook)
	swing.Parent = mount
	local mountInv = CFrame.new(hook):Inverse()
	local function addHang(part: BasePart, cf: CFrame, c: Color3, material: Enum.Material)
		part.CFrame = cf
		part.Color = c
		part.Material = material
		local w = Instance.new("Weld")
		w.Part0 = mount
		w.Part1 = part
		w.C0 = mountInv * cf
		w.Parent = part
		part.Parent = model
		return part
	end

	-- Short chain of alternating links, about 12% of the staff's height
	local chainTop = hook - Vector3.new(0, 0.08, 0)
	for i = 0, 2 do
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = (i % 2 == 0) and Vector3.new(0.13, 0.045, 0.045) or Vector3.new(0.09, 0.055, 0.055)
		local cf = CFrame.new(chainTop - Vector3.new(0, 0.1 * i, 0))
		if i % 2 == 0 then
			cf = cf * CFrame.Angles(0, 0, math.pi / 2)
		else
			cf = cf * CFrame.Angles(0, math.pi / 2, 0)
		end
		addHang(p, cf, IRON, Enum.Material.Metal)
	end

	-- Tall, angular lantern: ridged cap, ring handle, visible frame with
	-- glass panes, base plate, and a glowing flame inside. It hangs straight
	-- down from the chain with plenty of clearance from the wood.
	local center = Vector3.new(0, 0.92, -1.55)
	local handle = newPart()
	handle.Shape = Enum.PartType.Cylinder
	handle.Size = Vector3.new(0.06, 0.18, 0.18)
	addHang(handle, CFrame.new(center + Vector3.new(0, 0.52, 0)) * CFrame.Angles(0, math.pi / 2, 0), IRON, Enum.Material.Metal)
	-- Ridged cap: two shrinking discs above the brim
	addHang((function()
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		p.Size = Vector3.new(0.06, 0.3, 0.3)
		return p
	end)(), CFrame.new(center + Vector3.new(0, 0.33, 0)) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)
	local capTop = newPart()
	capTop.Shape = Enum.PartType.Cylinder
	capTop.Size = Vector3.new(0.1, 0.22, 0.22)
	addHang(capTop, CFrame.new(center + Vector3.new(0, 0.41, 0)) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)
	local capBrim = newPart()
	capBrim.Shape = Enum.PartType.Cylinder
	capBrim.Size = Vector3.new(0.05, 0.42, 0.42)
	addHang(capBrim, CFrame.new(center + Vector3.new(0, 0.27, 0)) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)
	-- Four angular corner posts, splayed from the cap rim to the base rim
	local capC = center + Vector3.new(0, 0.25, 0)
	local baseC = center + Vector3.new(0, -0.22, 0)
	for i = 0, 3 do
		local a = math.rad(45 + i * 90)
		local rimTop = capC + Vector3.new(math.cos(a) * 0.15, 0, math.sin(a) * 0.15)
		local rimBottom = baseC + Vector3.new(math.cos(a) * 0.2, 0, math.sin(a) * 0.2)
		local p = newPart()
		p.Shape = Enum.PartType.Cylinder
		local len = (rimBottom - rimTop).Magnitude
		p.Size = Vector3.new(len + 0.02, 0.05, 0.05)
		local x = (rimBottom - rimTop).Unit
		local y = Vector3.zAxis:Cross(x)
		if y.Magnitude < 1e-3 then
			y = Vector3.xAxis:Cross(x)
		end
		addHang(p, CFrame.fromMatrix((rimTop + rimBottom) / 2, x, y.Unit), IRON, Enum.Material.Metal)
	end
	local glass = newPart()
	glass.Size = Vector3.new(0.34, 0.44, 0.34)
	addHang(glass, CFrame.new(center), PANE, Enum.Material.Glass).Transparency = 0.5
	local baseTop = newPart()
	baseTop.Shape = Enum.PartType.Cylinder
	baseTop.Size = Vector3.new(0.04, 0.3, 0.3)
	addHang(baseTop, CFrame.new(center - Vector3.new(0, 0.2, 0)) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)
	local base = newPart()
	base.Shape = Enum.PartType.Cylinder
	base.Size = Vector3.new(0.06, 0.46, 0.46)
	addHang(base, CFrame.new(center - Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.pi / 2), IRON, Enum.Material.Metal)

	-- The orange flame: the Fire Vfx model's emitters, kept inside the glass
	-- and tinted to a fixed warm orange (the lantern never follows magic
	-- color), with a soft halo light. The invisible StaffHead marks where
	-- spells come out; both hang with the lantern.
	local flamePos = center - Vector3.new(0, 0.02, 0)
	local flame = newPart()
	flame.Name = "Flame"
	flame.Shape = Enum.PartType.Ball
	flame.Size = Vector3.new(0.26, 0.3, 0.26)
	local fm = Instance.new("SpecialMesh")
	fm.MeshType = Enum.MeshType.Sphere
	fm.Parent = flame
	addHang(flame, CFrame.new(flamePos), FLAME_HOT, Enum.Material.Neon)

	local fireTemplate = nil
	local models = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	fireTemplate = models and models:FindFirstChild("Fire Vfx")
	if not fireTemplate then
		fireTemplate = game:GetService("ReplicatedStorage"):FindFirstChild("Fire Vfx")
	end
	if fireTemplate then
		for _, e in ipairs(fireTemplate:GetDescendants()) do
			if e:IsA("ParticleEmitter") then
				local copy = e:Clone()
				copy.Name = "FlameVFX"
				copy.Enabled = true
				-- A lively but contained flame: emit upward from the core,
				-- short life, strong drag, glowing hot so it reads clearly
				-- through the glass.
				copy.Shape = Enum.ParticleEmitterShape.Box
				copy.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
				copy.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
				copy.EmissionDirection = Enum.NormalId.Top
				copy.SpreadAngle = Vector2.new(14, 14)
				copy.LightEmission = 1
				copy.LightInfluence = 0
				copy.Rate = math.min(math.max(copy.Rate, 15), 28)
				copy.Lifetime = NumberRange.new(e.Lifetime.Min * 0.5, e.Lifetime.Max * 0.5)
				copy.Speed = NumberRange.new(0.3, 0.9)
				copy.Acceleration = Vector3.new(0, 2, 0)
				copy.Drag = 2.5
				copy.LockedToPart = false
				copy.Size = NumberSequence.new((function()
					local kps = {}
					for _, kp in ipairs(e.Size.Keypoints) do
						table.insert(kps, NumberSequenceKeypoint.new(kp.Time, kp.Value * 0.22, kp.Envelope * 0.22))
					end
					return kps
				end)())
				copy.Parent = flame
			end
		end
		-- Fixed warm orange, whatever the caster's magic color is
		VFXColorizer.Apply(flame, FLAME)
	end

	local flameLight = Instance.new("PointLight")
	flameLight.Name = "FlameLight"
	flameLight.Color = FLAME
	flameLight.Range = 8
	flameLight.Brightness = 1.6
	flameLight.Shadows = false
	flameLight.Parent = flame

	local head = newPart()
	head.Name = "StaffHead"
	head.Size = Vector3.one * 0.2
	head.Transparency = 1
	-- A dead light so addStaffExtras doesn't add a magic-colored one over the
	-- flame's own glow
	local blocker = Instance.new("PointLight")
	blocker.Brightness = 0
	blocker.Range = 0
	blocker.Parent = head
	addHang(head, CFrame.new(flamePos + Vector3.new(0, 0.1, 0)), FLAME, Enum.Material.Neon)

	-- The flame breathes: its light wobbles on its own rhythm
	task.spawn(function()
		local rng = Random.new()
		while model.Parent do
			flameLight.Brightness = 1.35 + rng:NextNumber(0, 0.55)
			flameLight.Range = 7 + rng:NextNumber(0, 1.8)
			task.wait(0.09 + rng:NextNumber(0, 0.08))
		end
	end)

	addStaffExtras(model, root, head, color, 6.6, -0.4)

	-- The creator staff's idle sparkles, equip glints and swipe trail burn
	-- flame-orange instead of the caster's magic color
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("ParticleEmitter") and (d.Name == "Sparkles" or d.Name == "Materialize" or d.Name == "Glints") then
			d.Color = ColorSequence.new(FLAME_HOT, FLAME)
		elseif d:IsA("Trail") and d.Name == "SwipeTrail" then
			d.Color = ColorSequence.new(Color3.new(1, 1, 1), FLAME)
		end
	end
	return model, root
end

-- Wraps a ReplicatedStorage.StaffModel so it works like the built-in staff.
local function buildCustomStaff(template: Model, color: Color3): (Model?, BasePart?)
	local clone = template:Clone()
	local pivotPart = clone.PrimaryPart
	local head = clone:FindFirstChild("StaffHead", true)
	if not pivotPart or not head or not head:IsA("BasePart") then
		warn("[Staff] StaffModel needs a PrimaryPart (grip) and a part named StaffHead; using the built-in staff")
		clone:Destroy()
		return nil, nil
	end
	local model = Instance.new("Model")
	model.Name = "Staff"
	local root = newPart()
	root.Name = "StaffHandle"
	root.Size = Vector3.one * 0.2
	root.Transparency = 1
	root.CFrame = pivotPart.CFrame
	root.Parent = model
	model.PrimaryPart = root

	local minY, maxY = 0, 0
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("JointInstance") or d:IsA("WeldConstraint") then
			d:Destroy()
		end
	end
	for _, d in ipairs(clone:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = false
			d.CanCollide = false
			d.CanTouch = false
			d.CanQuery = false
			d.Massless = true
			local offset = root.CFrame:ToObjectSpace(d.CFrame)
			minY = math.min(minY, offset.Y)
			maxY = math.max(maxY, offset.Y)
			local w = Instance.new("Weld")
			w.Part0 = root
			w.Part1 = d
			w.C0 = offset
			w.Parent = d
		end
	end
	for _, child in ipairs(clone:GetChildren()) do
		child.Parent = model
	end
	clone:Destroy()
	addStaffExtras(model, root, head, color, maxY - minY + 0.5, (maxY + minY) / 2)
	return model, root
end

local function applyColor(model: Model, color: Color3)
	local creator = model:GetAttribute("Kind") == "Creator"
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("BasePart") and (d.Name == "StaffHead" or d.Name == "StaffHalo" or d.Name == "Gem") then
			d.Color = color
		elseif d:IsA("PointLight") and d.Name ~= "FlameLight" then
			d.Color = color
		elseif d:IsA("Trail") then
			if not (creator and d.Name == "SwipeTrail") then
				d.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
			end
		elseif d:IsA("ParticleEmitter") then
			if creator and (d.Name == "FlameVFX" or d.Name == "Sparkles" or d.Name == "Materialize" or d.Name == "Glints") then
				-- the creator staff keeps its flame-orange effects
			elseif d.Name == "Materialize" then
				d.Color = ColorSequence.new(Color3.new(1, 1, 1), color)
			elseif d.Name == "FlameVFX" then
				-- tinted as a group below, so the layers keep their roles
			else
				d.Color = ColorSequence.new(color)
			end
		end
	end
end

-- Builds a staff and mounts it on `character`'s root part.
-- kind: "Creator" (the lantern staff, you only), "Moon" (Archmage gamepass)
-- or "Wood" (everyone else)
local function mountStaff(character: Model, root: BasePart, color: Color3, equipped: boolean, kind: string?): Model
	local model, staffRoot
	if kind == "Wood" then
		model, staffRoot = buildWoodenStaff(color)
	elseif kind == "Creator" then
		model, staffRoot = buildCreatorStaff(color)
	else
		local template = ReplicatedStorage:FindFirstChild("StaffModel")
		if template and template:IsA("Model") then
			model, staffRoot = buildCustomStaff(template, color)
		end
		if not model then
			model, staffRoot = buildStaffModel(color)
		end
	end
	model:SetAttribute("Kind", kind or "Moon")

	local holdCFrame = StaffAnim.Moves.Hold.keys[1].pose.staff
	model:PivotTo(root.CFrame * holdCFrame)
	local mount = Instance.new("Weld")
	mount.Name = "StaffMount"
	mount.Part0 = root
	mount.Part1 = staffRoot
	mount.C0 = holdCFrame
	mount.Parent = staffRoot
	character:SetAttribute("StaffEquipped", equipped)
	model.Parent = character
	StaffAnim.Play(character, "Hold")
	return model
end

-- Other server scripts (the mirror clone) can ask for a staff:
-- ServerScriptService.GiveStaff:Invoke(character, color)
local giveFn = script.Parent:FindFirstChild("GiveStaff")
if not giveFn then
	giveFn = Instance.new("BindableFunction")
	giveFn.Name = "GiveStaff"
	giveFn.Parent = script.Parent
end
giveFn.OnInvoke = function(character: Model, color: Color3, kind: string?)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or character:FindFirstChild("Staff") then
		return nil
	end
	return mountStaff(character, root :: BasePart, color, true, kind)
end

-- The staff only exists while it's equipped. Equipping builds it (clients
-- fade it in out of thin air), unequipping plays the dissolve and then
-- removes it, so by default nothing is there at all.
local UNEQUIP_REMOVE_DELAY = 0.8 -- lets clients finish the dissolve first

local function equip(player: Player, character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	local existing = character:FindFirstChild("Staff")
	if existing then
		existing:Destroy() -- an old one still dissolving
	end
	local color = player:GetAttribute("MagicColor")
	if typeof(color) ~= "Color3" then
		color = Color3.fromRGB(0, 170, 255)
	end
	-- Archmages (creator / gamepass) get the moon staff, everyone else wood
	local model = mountStaff(character, root, color, true, player:GetAttribute("StaffKind") or "Wood")
	StaffAnim.Play(character, "Equip")

	local colorConn = player:GetAttributeChangedSignal("MagicColor"):Connect(function()
		local newColor = player:GetAttribute("MagicColor")
		if typeof(newColor) == "Color3" then
			applyColor(model, newColor)
		end
	end)
	model.Destroying:Once(function()
		colorConn:Disconnect()
	end)
end

local function unequip(character: Model)
	local model = character:FindFirstChild("Staff")
	character:SetAttribute("StaffEquipped", false)
	StaffAnim.Play(character, "Unequip")
	task.delay(UNEQUIP_REMOVE_DELAY, function()
		-- Only remove it if it wasn't re-equipped in the meantime
		if model and model.Parent and character:GetAttribute("StaffEquipped") ~= true then
			model:Destroy()
			StaffAnim.Play(character, "Hold")
		end
	end)
end

local lastToggle = {}
equipEvent.OnServerEvent:Connect(function(player)
	local now = os.clock()
	if lastToggle[player] and now - lastToggle[player] < 0.9 then
		return
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or humanoid.Health <= 0 then
		return
	end
	-- You're sitting on it while flying, or locked in a clash.
	if character:GetAttribute("IsFlying") == true or character:GetAttribute("InClash") then
		return
	end
	lastToggle[player] = now
	if StaffAnim.IsEquipped(character) then
		unequip(character)
	else
		equip(player, character)
	end
end)

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		-- Start with no staff; the Equip button / G brings it out.
		character:SetAttribute("StaffEquipped", false)
	end)
	if player.Character then
		player.Character:SetAttribute("StaffEquipped", false)
	end
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(function(player)
	lastToggle[player] = nil
end)
for _, player in ipairs(Players:GetPlayers()) do
	onPlayerAdded(player)
end
