-- Mana pools by tier (see Tiers): Apprentices get 500, Archmages and the
-- creator get 1000. Mana regenerates slowly; good play (hits, parries,
-- dodges, perfect casts) refunds more through the Combat module.
local Players = game:GetService("Players")

local Tiers = require(script.Parent:WaitForChild("Tiers"))

local REGEN_RATE = 2 -- Mana gained per second
local REGEN_INTERVAL = 0.8

local function onPlayerAdded(player: Player)
	Tiers.Apply(player)
	player:SetAttribute("Mana", player:GetAttribute("MaxMana"))

	-- Passive mana regeneration loop
	task.spawn(function()
		while player.Parent do
			task.wait(REGEN_INTERVAL)
			local currentMana = player:GetAttribute("Mana") or 0
			local max = player:GetAttribute("MaxMana") or 500
			if currentMana < max then
				player:SetAttribute("Mana", math.min(max, currentMana + REGEN_RATE * REGEN_INTERVAL))
			end
		end
	end)
end

Players.PlayerAdded:Connect(onPlayerAdded)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end
