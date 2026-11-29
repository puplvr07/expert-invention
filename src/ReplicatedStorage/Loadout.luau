-- Spell loadout, shared by the server and clients.
--
-- Each player carries at most MAX spells (the shield on T is always extra).
-- The spells sit in slots, and each slot has a key: slot 1 = E, 2 = R,
-- 3 = Q, 4 = X, 5 = V. The chosen spells are stored on the Player as the
-- attribute "Loadout" (ids separated by commas), set by LoadoutService.
local Loadout = {}

Loadout.MAX = 5
Loadout.SLOT_KEYS = { Enum.KeyCode.E, Enum.KeyCode.R, Enum.KeyCode.Q, Enum.KeyCode.X, Enum.KeyCode.V }
Loadout.KEY_NAMES = { "E", "R", "Q", "X", "V" }

Loadout.Spells = {
	{ Id = "Bolt", Name = "Magic Bolt", Element = "Fire",
		Desc = "Hold to charge, let go to fire. Keep holding for a barrage." },
	{ Id = "Zoltraak", Name = "Zoltraak", Element = "Lightning",
		Desc = "Tap for a piercing beam. Hold for a volley that can clash." },
	{ Id = "Spirits", Name = "Water Spirits", Element = "Water",
		Desc = "Spirits circle you, then dive at nearby enemies and soak them." },
	{ Id = "Telekinesis", Name = "Telekinesis", Element = "Earth",
		Desc = "Hold to tear up the ground (rock, earth or water), let go to hurl it." },
	{ Id = "IceSpears", Name = "Ice Spears", Element = "Ice",
		Desc = "A wave of ice crystals bursts from the ground and races to your target, ending in a great spire." },
	{ Id = "Cutting", Name = "Cutting Magic", Element = "Wind",
		Desc = "Hold to picture the cut, let go to slice through anything in line. Longer focus, longer reach." },
	{ Id = "SteelPetals", Name = "Steel Petals", Element = "Steel",
		Desc = "Tap: petals swarm your target as steel blades. Hold: gather a spinning petal storm, let go to blast it." },
	{ Id = "Storm", Name = "Lightning Storm", Element = "Lightning",
		Desc = "Channel a steady beam of power: numerous bolts of lightning burst out in every direction from your staff." },
	{ Id = "BloodTendrils", Name = "Blood Tendrils", Element = "Blood",
		Desc = "Hold to raise three tendrils of blood that seize enemies and pin them to walls or the ground. Costs a little health." },
	{ Id = "Golem", Name = "Earth Golem", Element = "Earth", Exclusive = true,
		Desc = "Raise a golem from the ground in front of you to fight at your side." },
}

local byId = {}
for _, s in ipairs(Loadout.Spells) do
	byId[s.Id] = s
end
Loadout.ById = byId

local function canUse(owner: any, id: string): boolean
	local s = byId[id]
	if not s then
		return false
	end
	return not s.Exclusive or owner:GetAttribute("ExclusiveSpells") == true
end

function Loadout.Default(owner: any): { string }
	local list = { "Bolt", "Zoltraak", "Spirits", "Telekinesis" }
	table.insert(list, canUse(owner, "Golem") and "Golem" or "IceSpears")
	return list
end

-- Cleans a requested list: known spells only, no repeats, at most MAX.
function Loadout.Sanitize(owner: any, list: { any }): { string }
	local out, seen = {}, {}
	for _, id in ipairs(list) do
		if typeof(id) == "string" and not seen[id] and canUse(owner, id) and #out < Loadout.MAX then
			seen[id] = true
			table.insert(out, id)
		end
	end
	return out
end

function Loadout.Get(owner: any): { string }
	local raw = owner and owner:GetAttribute("Loadout")
	if typeof(raw) ~= "string" then
		return Loadout.Default(owner)
	end
	if raw == "" then
		return {}
	end
	return Loadout.Sanitize(owner, string.split(raw, ","))
end

function Loadout.Encode(list: { string }): string
	return table.concat(list, ",")
end

-- May this caster cast `id`? NPC casters (tables, not Players) always can.
function Loadout.Has(caster: any, id: string): boolean
	if typeof(caster) ~= "Instance" or not caster:IsA("Player") then
		return true
	end
	return table.find(Loadout.Get(caster), id) ~= nil
end

-- Slot number (1-5) of a spell, or nil.
function Loadout.SlotOf(owner: any, id: string): number?
	return table.find(Loadout.Get(owner), id)
end

-- The key that casts `id` for this player, or nil if it isn't equipped.
function Loadout.KeyFor(owner: any, id: string): Enum.KeyCode?
	local slot = Loadout.SlotOf(owner, id)
	return slot and Loadout.SLOT_KEYS[slot] or nil
end

function Loadout.KeyNameFor(owner: any, id: string): string?
	local slot = Loadout.SlotOf(owner, id)
	return slot and Loadout.KEY_NAMES[slot] or nil
end

return Loadout
