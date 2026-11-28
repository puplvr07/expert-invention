-- Makes a character look sculpted from dirt and mud: one earthy brown, no
-- clothes, faces or textures, a matte mud surface and a few falling clods.
local MudLook = {}

MudLook.BROWN = Color3.fromRGB(104, 74, 48)
local DARK = Color3.fromRGB(62, 43, 27)

function MudLook.Apply(model: Model)
	for _, d in ipairs(model:GetDescendants()) do
		if d:IsA("Shirt") or d:IsA("Pants") or d:IsA("ShirtGraphic") or d:IsA("Decal") or d:IsA("Texture")
			or d:IsA("SurfaceAppearance") then
			d:Destroy()
		elseif d:IsA("BodyColors") then
			for _, prop in ipairs({ "HeadColor3", "TorsoColor3", "LeftArmColor3", "RightArmColor3", "LeftLegColor3", "RightLegColor3" }) do
				(d :: any)[prop] = MudLook.BROWN
			end
		elseif d:IsA("BasePart") and d.Name ~= "HumanoidRootPart" then
			d.Color = MudLook.BROWN
			d.Material = Enum.Material.Mud
			if d:IsA("MeshPart") then
				d.TextureID = ""
			end
		elseif d:IsA("SpecialMesh") then
			d.TextureId = ""
		end
	end
	local highlight = model:FindFirstChildOfClass("Highlight") or Instance.new("Highlight")
	highlight.FillColor = MudLook.BROWN
	highlight.FillTransparency = 0.55
	highlight.OutlineColor = DARK
	highlight.OutlineTransparency = 0.2
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.Parent = model

	-- Clods of mud dropping off
	local torso = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso")
	if torso then
		local e = Instance.new("ParticleEmitter")
		e.Name = "MudDrip"
		e.Color = ColorSequence.new(MudLook.BROWN, DARK)
		e.LightInfluence = 1
		e.Rate = 6
		e.Lifetime = NumberRange.new(0.5, 0.9)
		e.Speed = NumberRange.new(0.5, 1.5)
		e.SpreadAngle = Vector2.new(60, 60)
		e.Acceleration = Vector3.new(0, -30, 0)
		e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0.1) })
		e.Parent = torso
	end
end

return MudLook
