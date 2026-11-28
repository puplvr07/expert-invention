local ReplicatedStorage = game:GetService("ReplicatedStorage")
local vfx = ReplicatedStorage:WaitForChild("FlightVFX")

local white = Color3.new(1, 1, 1)

local function resetTint(effect)
	if effect:IsA("ParticleEmitter")
		or effect:IsA("Beam")
		or effect:IsA("Trail") then

		effect.Color = ColorSequence.new(white)

	elseif effect:IsA("Light") then
		effect.Color = white
	end
end

-- Handle effects added later.
vfx.DescendantAdded:Connect(resetTint)

-- Handle existing effects.
for _, effect in ipairs(vfx:GetDescendants()) do
	resetTint(effect)
end