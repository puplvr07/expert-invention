local VFXColorizer = {}

local function generatePalette(baseColor)
	local h, s, v = baseColor:ToHSV()

	return {
		Core = Color3.fromHSV(h, math.clamp(s * 0.35, 0, 1), 1),
		Mid = baseColor,
		Dark = Color3.fromHSV(h, math.clamp(s * 1.2, 0, 1), math.clamp(v * 0.45, 0, 1)),
		Accent = Color3.fromHSV((h + 0.08) % 1, math.clamp(s * 0.9, 0, 1), v),
		SmokeStart = Color3.fromHSV(h, math.clamp(s * 0.5, 0, 1), math.clamp(v * 0.85, 0, 1)),
		SmokeEnd = Color3.fromHSV(h, math.clamp(s * 0.25, 0, 1), math.clamp(v * 0.65, 0, 1)),
	}
end

function VFXColorizer.Apply(rootInstance, baseColor)
	if not rootInstance or not baseColor then return end

	local palette = generatePalette(baseColor)

	for _, item in ipairs(rootInstance:GetDescendants()) do
		local name = item.Name:lower()

		-- 1. Actual Beam Instances (Roblox Beam Class)
		if item:IsA("Beam") then
			item.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.0, palette.Core),
				ColorSequenceKeypoint.new(0.5, palette.Mid),
				ColorSequenceKeypoint.new(1.0, palette.Dark)
			})

			-- 2. Particle Emitters
		elseif item:IsA("ParticleEmitter") then
			if name:find("spark") or name:find("glow") or name:find("core") or name:find("flash") then
				item.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0.0, palette.Core),
					ColorSequenceKeypoint.new(0.5, palette.Mid),
					ColorSequenceKeypoint.new(1.0, palette.Accent)
				})
			elseif name:find("smoke") or name:find("dark") then
				item.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0.0, palette.SmokeStart),
					ColorSequenceKeypoint.new(1.0, palette.SmokeEnd)
				})
			else
				item.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0.0, palette.Core),
					ColorSequenceKeypoint.new(0.35, palette.Mid),
					ColorSequenceKeypoint.new(1.0, palette.Dark)
				})
			end

			-- 3. Trails
		elseif item:IsA("Trail") then
			item.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0.0, palette.Core),
				ColorSequenceKeypoint.new(0.6, palette.Mid),
				ColorSequenceKeypoint.new(1.0, palette.Dark)
			})

			-- 4. Lights
		elseif item:IsA("Light") then
			item.Color = palette.Core

			-- 5. Parts and MeshParts
		elseif item:IsA("BasePart") then
			if name:find("core") or name:find("center") then
				item.Color = palette.Core
				item.Material = Enum.Material.Neon
			elseif name:find("ring") or name:find("accent") then
				item.Color = palette.Accent
				item.Material = Enum.Material.Neon
			else
				item.Color = palette.Mid
			end

			-- 6. SpecialMeshes inside Parts
		elseif item:IsA("SpecialMesh") then
			-- If a texture exists that is hardcoded blue, clear or tint it
			item.VertexColor = Vector3.new(palette.Mid.R, palette.Mid.G, palette.Mid.B)

			-- 7. Highlights
		elseif item:IsA("Highlight") then
			item.FillColor = palette.Mid
			item.OutlineColor = palette.Core
		end
	end

	if rootInstance:IsA("BasePart") then
		rootInstance.Color = palette.Mid
	end
end

return VFXColorizer