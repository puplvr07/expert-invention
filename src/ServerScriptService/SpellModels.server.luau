-- Gathers the spell models you made/found into ReplicatedStorage.SpellModels
-- when the server starts, so every client can copy them for effects.
--
-- They can live in the Workspace, in ReplicatedStorage or in ServerStorage
-- under these names; whatever is found is moved (out of sight) into the folder.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local NAMES = {
	"ICE SPELL", -- icicle mesh (Ice Spears)
	"Sakura Petal", -- petal with a picture on both sides (Steel Petals)
	"Slash-01", "Slashes-01", "Slash-Impact-01", "Fire-Slash-01", -- slash effects (Cutting Magic)
	"Blood-01", "Blood-02", "Blood-Punch-01", -- blood effects (Blood Tendrils, severed limbs)
	-- ("water vfx" - Water Spirits, water orbs, splashes - is found further down)
	"Water-01", "Water-02", "Splash-01", -- older water effects: no longer used, just tidied away
	"Fire Vfx", -- fire effect model (creator staff flame, fire bolt impacts)
	"Shield-Break-01", "ForceField-Break-01", -- shatter effects (ice impacts)
	"Charge-01", "Wind-01", -- gathering / gusts (Steel Petals charge and blast)
	"IceExplosion", "PetalExplosion", -- explosion effects (rename yours to these to use them)
}

local folder = ReplicatedStorage:FindFirstChild("SpellModels")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "SpellModels"
	folder.Parent = ReplicatedStorage
end

local function find(name: string): Instance?
	local lower = name:lower()
	for _, place in ipairs({ workspace, ReplicatedStorage, ServerStorage, ServerStorage:FindFirstChild("MapArchive") }) do
		if place then
			local found = place:FindFirstChild(name)
			if not found then
				-- Same name with different capitals / spaces at the ends counts too
				for _, c in ipairs(place:GetChildren()) do
					if c.Name:lower():match("^%s*(.-)%s*$") == lower then
						found = c
						break
					end
				end
			end
			if found and found.Parent ~= folder then
				found.Name = name
				return found
			end
		end
	end
	return nil
end

for _, name in ipairs(NAMES) do
	if not folder:FindFirstChild(name) then
		local model = find(name)
		if model then
			-- Effects only: never solid, never in the way of spells
			local parts = { model }
			for _, d in ipairs(model:GetDescendants()) do
				table.insert(parts, d)
			end
			for _, d in ipairs(parts) do
				if d:IsA("BasePart") then
					d.Anchored = true
					d.CanCollide = false
					d.CanQuery = false
					d.CanTouch = false
				elseif d:IsA("ParticleEmitter") then
					d.Enabled = false
				end
			end
			model.Parent = folder
		else
			warn("[SpellModels] Couldn't find '" .. name .. "'; that spell uses its built-in look instead.")
		end
	end
end
-- "water vfx": also accept names that start with it, e.g.
-- "water vfx (make this light blue)"
if not folder:FindFirstChild("water vfx") then
	for _, place in ipairs({ workspace, ReplicatedStorage, ServerStorage }) do
		for _, c in ipairs(place:GetChildren()) do
			if c ~= folder and c.Name:lower():sub(1, 9) == "water vfx" then
				for _, d in ipairs(c:GetDescendants()) do
					if d:IsA("BasePart") then
						d.Anchored = true
						d.CanCollide = false
						d.CanQuery = false
						d.CanTouch = false
					elseif d:IsA("ParticleEmitter") then
						d.Enabled = false
						-- It was set to darken (LightEmission -5): make it a soft,
						-- glowing light blue instead
						d.LightEmission = 0.45
						d.LightInfluence = 0.2
						d.Color = ColorSequence.new(Color3.fromRGB(215, 240, 255), Color3.fromRGB(140, 205, 255))
					end
				end
				if c:IsA("BasePart") then
					c.Anchored = true
					c.CanCollide = false
					c.CanQuery = false
				end
				c.Name = "water vfx"
				c.Parent = folder
				break
			end
		end
		if folder:FindFirstChild("water vfx") then
			break
		end
	end
end

-- Extra copies (e.g. a second ICE SPELL) are left where they are
folder:SetAttribute("Ready", true)
