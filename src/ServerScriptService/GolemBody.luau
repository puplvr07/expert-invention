-- Builds a rock golem body on a Humanoid, used by the summoned golem
-- (GolemHan) and the Stone Colossus boss (ColossusHan, scaled way up).
--
-- The body isn't held together by physics joints (those left the arms stuck
-- in the air). Instead every piece is anchored and placed by this module each
-- frame from the HumanoidRootPart and the joint angles:
--
--   body.Joints.LeftShoulder / RightShoulder / LeftHip / RightHip are
--   CFrameValues. Set (or tween) their .Value to body.Base[name] * rotation
--   to swing a limb; body.Base[name] is the resting pose.
--
-- Only the HumanoidRootPart is a physics part, so the golem can walk with
-- Humanoid:MoveTo (or be moved by setting its CFrame when anchored).
local RunService = game:GetService("RunService")

local GolemBody = {}

export type Body = {
	Model: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	Joints: { [string]: CFrameValue },
	Base: { [string]: CFrame },
	Core: BasePart,
	Height: number, -- feet to top of head, in studs
	HipOffset: number, -- root part center height above the ground
}

-- opts: { Scale = 1, Moss = false }
function GolemBody.Build(material: Enum.Material, color: Color3, glow: Color3, maxHealth: number, opts: { [string]: any }?): Body
	opts = opts or {}
	local S = opts.Scale or 1
	local model = Instance.new("Model")
	local rng = Random.new()

	-- Each visual piece belongs to a bone: Torso, LeftArm, RightArm, LeftLeg, RightLeg
	local pieces: { { Part: BasePart, Bone: string, Offset: CFrame } } = {}

	local function shade(): Color3
		local k = rng:NextNumber(-0.12, 0.1)
		return k < 0 and color:Lerp(Color3.new(0, 0, 0), -k) or color:Lerp(Color3.new(1, 1, 1), k)
	end
	local function piece(bone: string, name: string, size: Vector3, offset: CFrame, props: { [string]: any }?): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Size = size * S
		p.Material = material
		p.Color = shade()
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.Massless = true
		for k, v in pairs(props or {}) do
			(p :: any)[k] = v
		end
		p.Parent = model
		table.insert(pieces, { Part = p, Bone = bone, Offset = offset.Rotation + offset.Position * S })
		return p
	end

	local root = Instance.new("Part")
	root.Name = "HumanoidRootPart"
	root.Size = Vector3.new(4, 5, 2.4) * S
	root.Transparency = 1
	root.CanCollide = true
	root.Parent = model
	model.PrimaryPart = root

	-- Torso bone sits 0.2 above the root's center
	piece("Torso", "Torso", Vector3.new(5.2, 4.6, 3.2), CFrame.new())
	piece("Torso", "Chest", Vector3.new(4.4, 2.2, 0.6), CFrame.new(0, 0.9, -1.6))
	piece("Torso", "Waist", Vector3.new(4.2, 1.4, 2.8), CFrame.new(0, -2.6, 0))
	piece("Torso", "Head", Vector3.new(2.6, 2.3, 2.4), CFrame.new(0, 3.2, -0.5))
	piece("Torso", "Brow", Vector3.new(2.9, 0.6, 0.8), CFrame.new(0, 3.95, -1.45))
	for _, x in ipairs({ -0.55, 0.55 }) do
		piece("Torso", "Eye", Vector3.new(0.5, 0.3, 0.15), CFrame.new(x, 3.35, -1.72), { Material = Enum.Material.Neon, Color = glow })
	end
	local core = piece("Torso", "Core", Vector3.one * 1.3, CFrame.new(0, 0.6, -1.75),
		{ Shape = Enum.PartType.Ball, Material = Enum.Material.Neon, Color = glow })
	local light = Instance.new("PointLight")
	light.Color = glow
	light.Range = math.min(60, 14 * S)
	light.Brightness = 2
	light.Parent = core
	if opts.Moss then
		piece("Torso", "Moss", Vector3.new(4.8, 0.35, 2.8), CFrame.new(0, 2.35, 0.2), { Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58) })
		piece("Torso", "Moss", Vector3.new(2.3, 0.3, 2), CFrame.new(0, 4.4, -0.4), { Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58) })
	end

	-- Limbs: the bone frame is at the joint; the limb hangs below it
	local joints: { [string]: CFrameValue } = {}
	local base: { [string]: CFrame } = {}
	local pivots = {
		LeftShoulder = Vector3.new(-3.6, 1.7, 0), RightShoulder = Vector3.new(3.6, 1.7, 0),
		LeftHip = Vector3.new(-1.4, -2.1, 0), RightHip = Vector3.new(1.4, -2.1, 0),
	}
	for name, pivot in pairs(pivots) do
		local v = Instance.new("CFrameValue")
		v.Name = name
		v.Value = CFrame.new(pivot * S)
		v.Parent = model
		joints[name] = v
		base[name] = v.Value
	end
	piece("LeftArm", "LeftArm", Vector3.new(2.2, 5.2, 2.2), CFrame.new(0, -2.2, 0))
	piece("LeftArm", "Fist", Vector3.new(2.8, 2.4, 2.8), CFrame.new(0, -5.1, 0))
	piece("RightArm", "RightArm", Vector3.new(2.2, 5.2, 2.2), CFrame.new(0, -2.2, 0))
	piece("RightArm", "Fist", Vector3.new(2.8, 2.4, 2.8), CFrame.new(0, -5.1, 0))
	piece("LeftLeg", "LeftLeg", Vector3.new(2.3, 3.2, 2.3), CFrame.new(0, -1.6, 0))
	piece("LeftLeg", "Foot", Vector3.new(2.6, 0.8, 3), CFrame.new(0, -2.85, -0.25))
	piece("RightLeg", "RightLeg", Vector3.new(2.3, 3.2, 2.3), CFrame.new(0, -1.6, 0))
	piece("RightLeg", "Foot", Vector3.new(2.6, 0.8, 3), CFrame.new(0, -2.85, -0.25))

	local hum = Instance.new("Humanoid")
	hum.RigType = Enum.HumanoidRigType.R15
	hum.HipHeight = 2.6 * S -- bottom of the root part to the soles of the feet
	hum.MaxHealth = maxHealth
	hum.Health = maxHealth
	hum.AutoRotate = false
	hum.BreakJointsOnDeath = false
	hum.Parent = model

	-- Place every piece from the root and the joint angles
	local torsoOffset = CFrame.new(0, 0.2 * S, 0)
	local boneJoint = { LeftArm = joints.LeftShoulder, RightArm = joints.RightShoulder, LeftLeg = joints.LeftHip, RightLeg = joints.RightHip }
	local parts = table.create(#pieces)
	local cframes = table.create(#pieces)
	for i, pc in ipairs(pieces) do
		parts[i] = pc.Part
	end
	local function place()
		local torso = root.CFrame * torsoOffset
		local frames = { Torso = torso }
		for bone, j in pairs(boneJoint) do
			frames[bone] = torso * j.Value
		end
		for i, pc in ipairs(pieces) do
			cframes[i] = frames[pc.Bone] * pc.Offset
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	place()
	local conn
	conn = RunService.Heartbeat:Connect(function()
		-- Stops when the golem crumbles (pieces are let loose) or is removed
		if not model.Parent or model:GetAttribute("Crumbling") then
			conn:Disconnect()
			return
		end
		place()
	end)
	model.Destroying:Once(function()
		conn:Disconnect()
	end)
	-- Moving the whole model (PivotTo) should also move the root
	model.PrimaryPart = root

	return {
		Model = model,
		Root = root,
		Humanoid = hum,
		Joints = joints,
		Base = base,
		Core = core,
		Height = 10.2 * S,
		HipOffset = 5.1 * S,
	}
end

return GolemBody
