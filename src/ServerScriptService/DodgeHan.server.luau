-- Dodge dash (C): a quick burst of speed with a moment of invulnerability.
-- Anything that would hit you during the i-frames misses ("DODGE") and
-- refunds mana (see Combat.Damage), so a well-timed dodge pays for itself.
--
-- The client moves the character (it owns its own physics, so the dash feels
-- instant); the server checks the cooldown, takes the mana, grants the
-- i-frames and shows the effect to everyone.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))

local MANA_COST = 12
local COOLDOWN = 0.9
local IFRAMES = 0.35

local dodgeEvent = ReplicatedStorage:FindFirstChild("DodgeEv")
if not dodgeEvent then
	dodgeEvent = Instance.new("RemoteEvent")
	dodgeEvent.Name = "DodgeEv"
	dodgeEvent.Parent = ReplicatedStorage
end

local readyAt: { [Player]: number } = {}

dodgeEvent.OnServerEvent:Connect(function(player, dir)
	if typeof(dir) ~= "Vector3" or dir ~= dir then
		return
	end
	local now = os.clock()
	if now < (readyAt[player] or 0) then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 then
		return
	end
	if character:GetAttribute("InClash") or character:GetAttribute("IsFlying") == true or Combat.IsStunned(character) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, false) then
		return
	end
	readyAt[player] = now + COOLDOWN
	Combat.SetIFrames(character, IFRAMES)

	local c = Elements.ForSpell(player, "Dodge")
	local color = typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
	local feet = root.Position - Vector3.new(0, 2.6, 0)
	SpellFX.Burst(root.Position, color, 18, 14, 0.3)
	SpellFX.Ring(CFrame.lookAt(feet, feet + Vector3.yAxis), color, 6, 0.3)
end)

Players.PlayerRemoving:Connect(function(player)
	readyAt[player] = nil
end)
