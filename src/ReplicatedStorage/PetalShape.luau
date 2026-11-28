-- Client-side flower, petal and steel-blade models for the Steel Petals
-- spell (inspired by the field of daisies whose petals become blades).
--
-- Every builder returns a Model whose PrimaryPart is anchored and the rest
-- welded to it; pieces point along the LookVector.
local PetalShape = {}

PetalShape.BLADE_SOUND = "rbxassetid://9119742967" -- Sword Draw Clang (Pro Sound Effects)

local PETAL_WHITE = Color3.fromRGB(250, 248, 240)
local PETAL_PINK = Color3.fromRGB(255, 196, 214)
local CENTER = Color3.fromRGB(250, 200, 60)
local STEM = Color3.fromRGB(84, 140, 64)

-- An ellipsoid piece: a block with a sphere mesh stretched to its size
local function blob(size: Vector3, color: Color3, material: Enum.Material): Part
	local p = Instance.new("Part")
	p.Size = size
	p.Color = color
	p.Material = material
	p.CastShadow = false
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	local m = Instance.new("SpecialMesh")
	m.MeshType = Enum.MeshType.Sphere
	m.Parent = p
	return p
end

local function welded(model: Model, root: BasePart, p: BasePart, offset: CFrame)
	p.CFrame = root.CFrame * offset
	p.Anchored = false
	local w = Instance.new("WeldConstraint")
	w.Part0 = root
	w.Part1 = p
	w.Parent = p
	p.Parent = model
end

local function rooted(name: string, root: BasePart): Model
	local model = Instance.new("Model")
	model.Name = name
	root.Anchored = true
	root.Parent = model
	model.PrimaryPart = root
	return model
end

-- A single soft petal (pink or white), slightly cupped
function PetalShape.Petal(pink: boolean?): Model
	-- Your "Sakura Petal" (a flat part with the petal picture on both sides)
	local f = game:GetService("ReplicatedStorage"):FindFirstChild("SpellModels")
	local template = f and f:FindFirstChild("Sakura Petal")
	if template and template:IsA("BasePart") then
		local p = template:Clone()
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Size = template.Size * (0.8 + math.random() * 0.5)
		if not pink then
			-- Some petals paler, like the daisies they came from
			for _, d in ipairs(p:GetChildren()) do
				if d:IsA("Decal") then
					d.Color3 = Color3.fromRGB(255, 235, 240)
				end
			end
		end
		return rooted("Petal", p)
	end
	local color = pink and PETAL_PINK or PETAL_WHITE
	local root = blob(Vector3.new(0.42, 0.05, 0.8), color, Enum.Material.SmoothPlastic)
	local model = rooted("Petal", root)
	welded(model, root, blob(Vector3.new(0.22, 0.06, 0.5), color:Lerp(Color3.new(1, 1, 1), 0.4), Enum.Material.SmoothPlastic), CFrame.new(0, 0.02, -0.08))
	return model
end

-- A green leaf with a darker middle vein
function PetalShape.Leaf(): Model
	local root = blob(Vector3.new(0.5, 0.05, 1.1), Color3.fromRGB(96, 150, 70), Enum.Material.SmoothPlastic)
	local model = rooted("Leaf", root)
	welded(model, root, blob(Vector3.new(0.06, 0.07, 1.0), Color3.fromRGB(60, 100, 45), Enum.Material.SmoothPlastic), CFrame.new())
	return model
end

-- A leaf-shaped blade of polished steel, long and pointed
function PetalShape.Blade(color: Color3, length: number): Model
	local L = length
	local root = blob(Vector3.new(L * 0.2, L * 0.03, L * 0.72), color, Enum.Material.Metal)
	root.Reflectance = 0.45
	local model = rooted("SteelBlade", root)
	-- Tapered point and a bright cutting edge down the middle
	local tip = blob(Vector3.new(L * 0.09, L * 0.028, L * 0.4), color:Lerp(Color3.new(1, 1, 1), 0.3), Enum.Material.Metal)
	tip.Reflectance = 0.5
	welded(model, root, tip, CFrame.new(0, 0, -L * 0.42))
	local ridge = blob(Vector3.new(L * 0.025, L * 0.045, L * 0.8), Color3.new(1, 1, 1), Enum.Material.Metal)
	ridge.Reflectance = 0.6
	welded(model, root, ridge, CFrame.new(0, 0, -L * 0.08))
	-- A hint of the petal it was, at the base
	welded(model, root, blob(Vector3.new(L * 0.12, L * 0.035, L * 0.16), PETAL_PINK, Enum.Material.SmoothPlastic), CFrame.new(0, 0, L * 0.38))
	return model
end

-- A daisy: white petals around a yellow center on a short stem. The flower
-- faces up (+Y); the model's pivot is the bottom of the stem.
function PetalShape.Daisy(size: number?): Model
	local s = size or 1
	local stem = Instance.new("Part")
	stem.Size = Vector3.new(0.12, 1.2, 0.12) * s
	stem.Color = STEM
	stem.Material = Enum.Material.SmoothPlastic
	stem.CanCollide = false
	stem.CanQuery = false
	stem.CanTouch = false
	stem.CastShadow = false
	stem.Massless = true
	local model = rooted("Daisy", stem)
	local headCF = CFrame.new(0, 0.6 * s, 0)
	welded(model, stem, blob(Vector3.new(0.38, 0.18, 0.38) * s, CENTER, Enum.Material.SmoothPlastic), headCF)
	for i = 1, 10 do
		local a = (i / 10) * math.pi * 2
		local petal = blob(Vector3.new(0.18, 0.04, 0.55) * s, PETAL_WHITE, Enum.Material.SmoothPlastic)
		welded(model, stem, petal, headCF * CFrame.Angles(0, a, 0) * CFrame.new(0, 0, -0.32 * s) * CFrame.Angles(0.15, 0, 0))
	end
	welded(model, stem, blob(Vector3.new(0.3, 0.04, 0.6) * s, Color3.fromRGB(96, 150, 70), Enum.Material.SmoothPlastic),
		CFrame.new(0.12 * s, -0.1 * s, 0) * CFrame.Angles(0, 0, -0.6))
	model.WorldPivot = stem.CFrame * CFrame.new(0, -0.6 * s, 0)
	return model
end

return PetalShape
