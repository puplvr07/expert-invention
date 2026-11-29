-- Element colors, shared by the server and every client.
--
-- Every spell belongs to an element and, by default, is drawn in that
-- element's color (fire bolts are orange, Zoltraak is lightning yellow, ...).
-- Players who own the Magic Color gamepass can switch to their own color
-- instead (attributes on the Player: ColorPass, UseCustomColor, MagicColor).
local Players = game:GetService("Players")

local Elements = {}

Elements.Colors = {
	Fire = Color3.fromRGB(255, 112, 36),
	Lightning = Color3.fromRGB(168, 84, 255),
	Water = Color3.fromRGB(56, 150, 255),
	Earth = Color3.fromRGB(214, 150, 70),
	Ice = Color3.fromRGB(150, 222, 255),
	Wind = Color3.fromRGB(205, 255, 232),
	Steel = Color3.fromRGB(214, 220, 232),
	Blood = Color3.fromRGB(140, 6, 12),
	-- Arcane reads as white with blue and pink undertones (the undertones
	-- are drawn by the Zoltraak visuals themselves)
	Arcane = Color3.fromRGB(236, 238, 255),
}

-- Which element each spell uses
Elements.Spell = {
	Bolt = "Fire",
	Barrage = "Fire",
	Zoltraak = "Arcane",
	Volley = "Lightning",
	Storm = "Lightning",
	Spirits = "Water",
	Telekinesis = "Earth",
	Golem = "Earth",
	IceSpears = "Ice",
	Cutting = "Wind",
	SteelPetals = "Steel",
	BloodTendrils = "Blood",
	Shield = "Arcane",
	Flight = "Wind",
	Dodge = "Wind",
}

-- Circle styles drawn by CastCircleFX, mapped to their element
Elements.Style = { Fire = "Fire", Beam = "Lightning", Spirit = "Water" }

-- The Player behind a character / caster (or the thing itself).
function Elements.Owner(thing: any): any
	if typeof(thing) == "Instance" and thing:IsA("Model") then
		return Players:GetPlayerFromCharacter(thing) or thing
	end
	return thing
end

-- True if this player has chosen (and may use) their own magic color.
function Elements.UsesCustom(owner: any): boolean
	if not owner then
		return false
	end
	local ok, result = pcall(function()
		return owner:GetAttribute("ColorPass") == true
			and owner:GetAttribute("UseCustomColor") == true
			and typeof(owner:GetAttribute("MagicColor")) == "Color3"
	end)
	return ok and result == true
end

-- Color for `element` as cast by `owner` (Player, NPC caster, character...).
function Elements.Color(owner: any, element: string?): Color3
	owner = Elements.Owner(owner)
	if Elements.UsesCustom(owner) then
		return owner:GetAttribute("MagicColor")
	end
	return Elements.Colors[element or "Arcane"] or Elements.Colors.Arcane
end

-- Color for a spell (by its id in Elements.Spell).
function Elements.ForSpell(owner: any, spell: string): Color3
	return Elements.Color(owner, Elements.Spell[spell] or "Arcane")
end

return Elements
