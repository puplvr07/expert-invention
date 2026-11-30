-- Client-side icicle / crystal models for the ice spells.
--
-- IceShape.Icicle(color, length) builds an icicle pointing along its
-- LookVector (the tip is in front): a frosted, chunky top, a clear glassy
-- body that tapers into a long needle, a cold glow inside and two thin drips
-- running down its sides. Returns a Model whose PrimaryPart is anchored;
-- everything else is welded to it, so moving/scaling the Model moves it all.
local IceShape = {}

IceShape.FORM_SOUND = "rbxassetid://9125611419" -- Ice Freeze Large Piece Crackles (Pro Sound Effects)
IceShape.SHATTER_SOUND = "rbxassetid://9114855870" -- Ice Block Drop To Concrete Shatter (Pro Sound Effects)
IceShape.CRACKLE_SOUND = "rbxassetid://9114858583" -- Ice Crackle Large Block Cracks (Pro Sound Effects)
IceShape.CRYSTAL_SOUND = "rbxassetid://103299884118401" -- crisp ice-crystal crackle

-- An ellipsoid piece (a block with a sphere mesh stretched to its size)
local function blob(size: Vector3, color: Color3, material: Enum.Material, transparency: number): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material
	p.Transparency = transparency
	p.CastShadow = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.Anchored = false
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Parent = p
	return p
end

-- Your "ICE SPELL" mesh is long along its Y axis. TIP_DOWN = true means the
-- sharp tip is at its bottom (-Y), like a hanging icicle; flip it to false if
-- the icicles fly thick end first.
IceShape.TIP_DOWN = true

local function meshIcicle(color: Color3, length: number, width: number?, depth: number?): Model?
	local f = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	local template = f and f:FindFirstChild("ICE SPELL")
	if not template or not template:IsA("BasePart") then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = "Icicle"
	-- An invisible root that points along the icicle (LookVector = tip)
	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.one * 0.2
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.Parent = model
	model.PrimaryPart = root
	local mesh = template:Clone()
	for _, d in ipairs(mesh:GetChildren()) do
		if d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	local native = template.Size
	local k = length / math.max(0.01, native.Y)
	-- `width` / `depth` make it thinner or chunkier than the original shape
	mesh.Size = Vector3.new(native.X * k * (width or 1), native.Y * k, native.Z * k * (depth or width or 1))
	mesh.Color = color:Lerp(template.Color, 0.35)
	mesh.Anchored = false
	mesh.CanCollide = false
	mesh.CanQuery = false
	mesh.CanTouch = false
	mesh.Massless = true
	mesh.CastShadow = false
	-- Lay the mesh along the root's LookVector with its tip in front
	local turn = IceShape.TIP_DOWN and CFrame.Angles(math.pi / 2, 0, 0) or CFrame.Angles(-math.pi / 2, 0, 0)
	mesh.CFrame = root.CFrame * turn
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = mesh
	w.Parent = mesh
	mesh.Parent = model
	local glow = Instance.new("PointLight")
	glow.Color = color
	glow.Range = math.max(4, length * 1.2)
	glow.Brightness = 0.8
	glow.Parent = mesh
	model:SetAttribute("Length", length)
	return model
end

function IceShape.Icicle(color: Color3, length: number, width: number?, depth: number?): Model
	local fromMesh = meshIcicle(color, length, width, depth)
	if fromMesh then
		return fromMesh
	end
	local L = length
	local w = math.max(0.5, L * 0.16) -- thickness grows with length
	local model = Instance.new("Model")
	model.Name = "Icicle"
	local frost = color:Lerp(Color3.new(1, 1, 1), 0.65)
	local deep = color:Lerp(Color3.fromRGB(30, 70, 160), 0.35)

	-- The main glassy body is the root; everything is placed relative to it
	local body = blob(Vector3.new(w, w, L * 0.55), color, Enum.Material.Glass, 0.15)
	body.Name = "Body"
	body.Anchored = true
	body.Parent = model
	model.PrimaryPart = body

	local function add(size: Vector3, offset: CFrame, c: Color3, mat: Enum.Material, t: number): Part
		local p = blob(size, c, mat, t)
		p.CFrame = body.CFrame * offset
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = body
		weld.Part1 = p
		weld.Parent = p
		p.Parent = model
		return p
	end
	-- Frosted, lumpy top (at the back) - like ice that broke off a ledge
	add(Vector3.new(w * 1.45, w * 1.25, L * 0.26), CFrame.new(0, w * 0.1, L * 0.3), frost, Enum.Material.Ice, 0)
	add(Vector3.new(w * 1.0, w * 0.9, L * 0.18), CFrame.new(w * 0.35, w * 0.3, L * 0.36) * CFrame.Angles(0.3, 0.4, 0), frost, Enum.Material.Ice, 0.05)
	-- Tapering down to the point
	add(Vector3.new(w * 0.62, w * 0.62, L * 0.45), CFrame.new(0, 0, -L * 0.2), color, Enum.Material.Glass, 0.15)
	add(Vector3.new(w * 0.32, w * 0.32, L * 0.42), CFrame.new(0, 0, -L * 0.4), color:Lerp(Color3.new(1, 1, 1), 0.3), Enum.Material.Glass, 0.1)
	add(Vector3.new(w * 0.14, w * 0.14, L * 0.22), CFrame.new(0, 0, -L * 0.56), Color3.new(1, 1, 1), Enum.Material.Glass, 0.05)
	-- Deep blue streaks inside the clear ice
	add(Vector3.new(w * 0.35, w * 0.55, L * 0.5), CFrame.new(w * 0.12, 0, -L * 0.02), deep, Enum.Material.Glass, 0.45)
	add(Vector3.new(w * 0.12, w * 0.12, L * 0.62), CFrame.new(0, 0, -L * 0.12), Color3.new(1, 1, 1), Enum.Material.Neon, 0.55)
	-- Two thin drips running down beside it
	for _, side in ipairs({ -1, 1 }) do
		add(Vector3.new(w * 0.2, w * 0.2, L * 0.34), CFrame.new(side * w * 0.38, -w * 0.18, -L * 0.06) * CFrame.Angles(0, side * 0.08, 0),
			color:Lerp(Color3.new(1, 1, 1), 0.2), Enum.Material.Glass, 0.15)
	end
	model:SetAttribute("Length", L)
	return model
end

return IceShape
