-- Player tiers.
--
--   Apprentice (everyone)      : basic wooden staff, 500 mana, normal damage
--   Archmage (gamepass owners) : the moon staff, 1000 mana, x2 damage
--   Creator (you)              : Archmage + exclusive spells (Golem)
--
-- SET GAMEPASS_ID to your "Archmage Staff" gamepass (Creator Hub > your game >
-- Monetization > Passes > Create a Pass, price 200 Robux). 0 = no gamepass yet.
local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")

local Tiers = {}

Tiers.GAMEPASS_ID = 2098945338
-- "Magic Color" gamepass: lets a player cast in their own color instead of
-- the element colors. 0 = no pass yet (only the creator has it).
Tiers.COLOR_PASS_ID = 0
-- Extra user IDs that count as the creator (game.CreatorId is included
-- automatically when the game is owned by a user).
Tiers.CREATOR_IDS = {}

Tiers.Data = {
	Apprentice = { MaxMana = 500, DamageMult = 1, Staff = "Wood", Exclusive = false },
	Archmage = { MaxMana = 1000, DamageMult = 2, Staff = "Moon", Exclusive = false },
	Creator = { MaxMana = 5000, DamageMult = 2, Staff = "Creator", Exclusive = true },
}

function Tiers.IsCreator(player: Player): boolean
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	if table.find(Tiers.CREATOR_IDS, player.UserId) then
		return true
	end
	-- Testing in Studio with a local test server: treat the first player as you
	if RunService:IsStudio() and player.UserId <= 0 and #Players:GetPlayers() <= 1 then
		return true
	end
	return false
end

local function owns(player: Player, passId: number): boolean
	if passId == 0 then
		return false
	end
	local ok, result = pcall(function()
		return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passId)
	end)
	return ok and result == true
end

function Tiers.OwnsPass(player: Player): boolean
	return owns(player, Tiers.GAMEPASS_ID)
end

function Tiers.OwnsColorPass(player: Player): boolean
	return Tiers.IsCreator(player) or owns(player, Tiers.COLOR_PASS_ID)
end

-- Works out and stores the player's tier (attributes "Tier", "MaxMana",
-- "DamageMult", "StaffKind"). Returns the tier name.
function Tiers.Apply(player: Player): string
	local name = "Apprentice"
	if Tiers.IsCreator(player) then
		name = "Creator"
	elseif Tiers.OwnsPass(player) then
		name = "Archmage"
	end
	local data = Tiers.Data[name]
	player:SetAttribute("Tier", name)
	player:SetAttribute("MaxMana", data.MaxMana)
	player:SetAttribute("DamageMult", data.DamageMult)
	player:SetAttribute("StaffKind", data.Staff)
	player:SetAttribute("ExclusiveSpells", data.Exclusive)
	player:SetAttribute("ColorPass", Tiers.OwnsColorPass(player))
	local mana = player:GetAttribute("Mana")
	if typeof(mana) ~= "number" or mana > data.MaxMana then
		player:SetAttribute("Mana", data.MaxMana)
	end
	return name
end

-- Lets the client's shop button know which pass to offer.
game:GetService("ReplicatedStorage"):SetAttribute("ArchmagePassId", Tiers.GAMEPASS_ID)
game:GetService("ReplicatedStorage"):SetAttribute("ColorPassId", Tiers.COLOR_PASS_ID)

-- Buying a pass mid-game upgrades straight away.
MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
	if not purchased then
		return
	end
	if passId == Tiers.GAMEPASS_ID then
		Tiers.Apply(player)
		player:SetAttribute("Mana", player:GetAttribute("MaxMana"))
	elseif passId == Tiers.COLOR_PASS_ID then
		player:SetAttribute("ColorPass", true)
		player:SetAttribute("UseCustomColor", true)
	end
end)

return Tiers
