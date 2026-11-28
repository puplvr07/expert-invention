-- E: hold to charge a bolt, let go to fire it. Letting go while the charge
-- meter is in the gold band is a PERFECT release (faster, bigger, harder
-- hitting, and refunds mana). Keep holding past the end of the meter and the
-- bolt fires on its own, then a barrage starts: magic circles open around
-- you and fire at the cursor until you let go (or run out of mana).
--
-- Lock-on (Z) makes bolts home in reliably but hit softer; aiming yourself
-- curves them only a little but direct hits do extra damage.
local UserInputService = game:GetService("UserInputService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local player = Players.LocalPlayer
local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local CursorHUD = require(ReplicatedStorage:WaitForChild("CursorHUD"))
local fireballEvent = ReplicatedStorage:WaitForChild("FireEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local Loadout = require(game:GetService("ReplicatedStorage"):WaitForChild("Loadout"))

local COOLDOWN = 1.5
-- Keep in sync with FireHan
local PERFECT_START = 0.66
local PERFECT_END = 0.94
local AUTO_RELEASE = 1.4

local onCooldown = false
local holding = false
local heldKey: Enum.KeyCode? = nil

local function aim()
	local pos, model = AimAssist.GetAim()
	return pos, model, AimAssist.GetLocked() ~= nil
end

UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == heldKey then
		holding = false
	end
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then return end
	local key = Loadout.KeyFor(player, "Bolt")
	if key and input.KeyCode == key and not onCooldown then
		heldKey = key
		local char = player.Character
		local hum = char and char:FindFirstChildOfClass("Humanoid")
		if not hum or hum.Health <= 0 then return end
		onCooldown = true
		holding = true
		local started = os.clock()
		fireballEvent:FireServer("Charge", (aim()))
		CursorHUD.StartCharge(AUTO_RELEASE, PERFECT_START, PERFECT_END)
		while holding and os.clock() - started < AUTO_RELEASE do
			task.wait()
		end
		local keptHolding = holding
		CursorHUD.StopCharge()
		fireballEvent:FireServer("Launch", aim())

		-- Held all the way through? Barrage.
		if keptHolding then
			task.wait(0.15)
		end
		if keptHolding and holding then
			fireballEvent:FireServer("BarrageStart", aim())
			while holding do
				task.wait(0.1)
				fireballEvent:FireServer("BarrageAim", aim())
			end
			fireballEvent:FireServer("BarrageStop")
			task.wait(0.5)
		else
			task.wait(math.max(0, COOLDOWN - (os.clock() - started)))
		end
		onCooldown = false
	end
end)
