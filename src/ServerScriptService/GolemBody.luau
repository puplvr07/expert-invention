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
	SetCollide: (boolean) -> (), -- let players/NPCs collide with the body pieces (off by default)
}

-- opts: {
--   Scale = 1,
--   Moss = false,
--   Style = "Golem" | "Talus",  -- "Talus": hunched boulder body, huge fists,
--                               -- stumpy legs and a glowing ore weak point
--   OreColor = Color3,          -- colour of the Talus ore (defaults to `glow`)
-- }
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

	local talus = opts.Style == "Talus"
	local oreColor: Color3 = opts.OreColor or glow
	local core: any
	local pivots: { [string]: Vector3 } = {
		LeftShoulder = Vector3.new(-3.6, 1.7, 0), RightShoulder = Vector3.new(3.6, 1.7, 0),
		LeftHip = Vector3.new(-1.4, -2.1, 0), RightHip = Vector3.new(1.4, -2.1, 0),
	}

	if talus then
		-- TALUS STYLE ------------------------------------------------
		-- A hunched heap of boulders: big mossy hump on the back, heavy
		-- shoulders, long arms ending in huge fists, short stumpy legs and a
		-- glowing ore set into the chest (the weak point).
		local function ang(x: number, y: number, z: number): CFrame
			return CFrame.Angles(math.rad(x), math.rad(y), math.rad(z))
		end
		local mossy = color:Lerp(Color3.fromRGB(84, 104, 70), 0.45)
		local grass = { Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58) }

		piece("Torso", "Torso", Vector3.new(6.4, 5.2, 4.2), CFrame.new(0, 0.4, 0.2) * ang(0, 3, 0))
		piece("Torso", "Hump", Vector3.new(7.4, 4.6, 4.8), CFrame.new(0, 1.9, 1.5) * ang(-8, 5, 3), { Color = mossy })
		piece("Torso", "HumpTop", Vector3.new(5, 2.2, 3.6), CFrame.new(-0.6, 3.9, 1.8) * ang(6, -12, -8))
		piece("Torso", "Waist", Vector3.new(5.2, 2, 3.6), CFrame.new(0, -2.7, 0.1) * ang(0, -4, 0))
		piece("Torso", "Head", Vector3.new(2.8, 2.2, 2.6), CFrame.new(0, 3.6, -1.4) * ang(10, 0, 0))
		piece("Torso", "Brow", Vector3.new(4.6, 1.2, 1.6), CFrame.new(0, 3, -2.2) * ang(-12, 0, 0), { Color = mossy })
		for _, sx in ipairs({ -1, 1 }) do
			piece("Torso", "Shoulder", Vector3.new(3.6, 3.2, 3.6), CFrame.new(sx * 3.7, 2.5, 0) * ang(8 * sx, 10, -12 * sx), { Color = mossy })
		end

		-- Rocks framing the ore
		piece("Torso", "OreFrame", Vector3.new(1.6, 3, 1.2), CFrame.new(-2.1, 0.2, -2.2) * ang(0, 0, 6))
		piece("Torso", "OreFrame", Vector3.new(1.6, 2.6, 1.2), CFrame.new(2.1, 0.1, -2.2) * ang(0, 0, -8))
		piece("Torso", "OreFrame", Vector3.new(3.8, 1, 1.2), CFrame.new(0, -1.6, -2.2))
		piece("Torso", "OreFrame", Vector3.new(3.4, 1, 1.2), CFrame.new(0, 1.9, -2.25) * ang(-6, 0, 0))

		-- The glowing ore
		core = piece("Torso", "Core", Vector3.new(2.4, 2.4, 1), CFrame.new(0, 0.2, -2.55) * ang(0, 0, 18),
			{ Material = Enum.Material.Neon, Color = oreColor })
		local shard = piece("Torso", "OreShard", Vector3.new(1.8, 1.8, 0.8), CFrame.new(0.2, 0.3, -2.75) * ang(0, 0, 62),
			{ Material = Enum.Material.Neon, Color = oreColor })
		-- Marks the weak point: Combat.Damage only hurts a "WeakPointOnly" boss through these
		core:SetAttribute("WeakPoint", true)
		shard:SetAttribute("WeakPoint", true)

		if opts.Moss then
			piece("Torso", "Moss", Vector3.new(5, 0.35, 3), CFrame.new(-0.6, 5.05, 1.8) * ang(6, -12, -8), grass)
			piece("Torso", "Moss", Vector3.new(6.4, 0.35, 3), CFrame.new(0, 4.25, 1.5) * ang(-8, 5, 3), grass)
			for _, sx in ipairs({ -1, 1 }) do
				piece("Torso", "Moss", Vector3.new(2.6, 0.3, 2.6), CFrame.new(sx * 3.7, 4.15, 0), grass)
			end
		end

		-- Limbs: long arms with huge fists, short thick legs
		pivots = {
			LeftShoulder = Vector3.new(-4.4, 1.8, 0), RightShoulder = Vector3.new(4.4, 1.8, 0),
			LeftHip = Vector3.new(-2.2, -2.1, 0), RightHip = Vector3.new(2.2, -2.1, 0),
		}
		for _, side in ipairs({ "Left", "Right" }) do
			local arm = side .. "Arm"
			local leg = side .. "Leg"
			piece(arm, arm, Vector3.new(3, 4.4, 3), CFrame.new(0, -2.1, 0) * ang(0, 5, 0))
			piece(arm, "Elbow", Vector3.new(3.8, 2.4, 3.6), CFrame.new(0, -1, 0.2) * ang(10, 0, 8), { Color = mossy })
			piece(arm, "Fist", Vector3.new(4.2, 3.6, 4.2), CFrame.new(0, -4.6, -0.1) * ang(6, 12, 0))
			piece(arm, "Knuckles", Vector3.new(3.2, 1.2, 1.4), CFrame.new(0, -4.9, -2.1) * ang(0, 8, 0))
			piece(leg, leg, Vector3.new(3.4, 3.2, 3.4), CFrame.new(0, -1.6, 0))
			piece(leg, "Knee", Vector3.new(3.8, 1.8, 3.6), CFrame.new(0, -0.6, -0.2) * ang(8, 0, 0), { Color = mossy })
			piece(leg, "Foot", Vector3.new(3.8, 1, 4.4), CFrame.new(0, -2.75, -0.5))
		end
	else
		-- Torso bone sits 0.2 above the root's center
		piece("Torso", "Torso", Vector3.new(5.2, 4.6, 3.2), CFrame.new())
		piece("Torso", "Chest", Vector3.new(4.4, 2.2, 0.6), CFrame.new(0, 0.9, -1.6))
		piece("Torso", "Waist", Vector3.new(4.2, 1.4, 2.8), CFrame.new(0, -2.6, 0))
		piece("Torso", "Head", Vector3.new(2.6, 2.3, 2.4), CFrame.new(0, 3.2, -0.5))
		piece("Torso", "Brow", Vector3.new(2.9, 0.6, 0.8), CFrame.new(0, 3.95, -1.45))
		for _, x in ipairs({ -0.55, 0.55 }) do
			piece("Torso", "Eye", Vector3.new(0.5, 0.3, 0.15), CFrame.new(x, 3.35, -1.72), { Material = Enum.Material.Neon, Color = glow })
		end
		core = piece("Torso", "Core", Vector3.one * 1.3, CFrame.new(0, 0.6, -1.75),
			{ Shape = Enum.PartType.Ball, Material = Enum.Material.Neon, Color = glow })
		if opts.Moss then
			piece("Torso", "Moss", Vector3.new(4.8, 0.35, 2.8), CFrame.new(0, 2.35, 0.2), { Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58) })
			piece("Torso", "Moss", Vector3.new(2.3, 0.3, 2), CFrame.new(0, 4.4, -0.4), { Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58) })
		end
	end

	-- Glow from the core / ore
	local light = Instance.new("PointLight")
	light.Color = talus and oreColor or glow
	light.Range = math.min(60, 14 * S)
	light.Brightness = talus and 3 or 2
	light.Parent = core

	-- Limbs: the bone frame is at the joint; the limb hangs below it
	local joints: { [string]: CFrameValue } = {}
	local base: { [string]: CFrame } = {}
	for name, pivot in pairs(pivots) do
		local v = Instance.new("CFrameValue")
		v.Name = name
		v.Value = CFrame.new(pivot * S)
		v.Parent = model
		joints[name] = v
		base[name] = v.Value
	end
	if not talus then
		piece("LeftArm", "LeftArm", Vector3.new(2.2, 5.2, 2.2), CFrame.new(0, -2.2, 0))
		piece("LeftArm", "Fist", Vector3.new(2.8, 2.4, 2.8), CFrame.new(0, -5.1, 0))
		piece("RightArm", "RightArm", Vector3.new(2.2, 5.2, 2.2), CFrame.new(0, -2.2, 0))
		piece("RightArm", "Fist", Vector3.new(2.8, 2.4, 2.8), CFrame.new(0, -5.1, 0))
		piece("LeftLeg", "LeftLeg", Vector3.new(2.3, 3.2, 2.3), CFrame.new(0, -1.6, 0))
		piece("LeftLeg", "Foot", Vector3.new(2.6, 0.8, 3), CFrame.new(0, -2.85, -0.25))
		piece("RightLeg", "RightLeg", Vector3.new(2.3, 3.2, 2.3), CFrame.new(0, -1.6, 0))
		piece("RightLeg", "Foot", Vector3.new(2.6, 0.8, 3), CFrame.new(0, -2.85, -0.25))
	end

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
		SetCollide = function(enabled: boolean)
			for _, p in ipairs(parts) do
				p.CanCollide = enabled
			end
		end,
	}
end

return GolemBody
