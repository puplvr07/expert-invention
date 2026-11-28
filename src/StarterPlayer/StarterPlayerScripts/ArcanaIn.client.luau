-- Input for Ice Spears, Cutting Magic, Steel Petals and Blood Tendrils.
-- Each uses whatever key its loadout slot has (see the Spellbook).
--
--   Ice Spears / Steel Petals : tap
--   Cutting Magic             : hold to focus (a faint line shows how far it
--                               will reach - only you see it), let go to cut
--   Blood Tendrils            : hold to keep them up, let go to dismiss
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local ClientFX = require(ReplicatedStorage:WaitForChild("ClientFX"))
local arcanaEvent = ReplicatedStorage:WaitForChild("ArcanaEv")

local player = Players.LocalPlayer

-- Keep in sync with ArcanaHan
local CUT_BASE, CUT_MAX, CUT_FOCUS = 18, 160, 1.4
local TAP_SPELLS = { IceSpears = true }
-- Steel Petals: tap for the swarm, hold to gather a petal storm and blast it
local HOLD_SPELLS = { Cutting = true, BloodTendrils = true, SteelPetals = true }

local held: { [Enum.KeyCode]: string } = {}

local function spellForKey(key: Enum.KeyCode): string?
	for id in pairs(TAP_SPELLS) do
		if Loadout.KeyFor(player, id) == key then
			return id
		end
	end
	for id in pairs(HOLD_SPELLS) do
		if Loadout.KeyFor(player, id) == key then
			return id
		end
	end
	return nil
end

local function alive(): boolean
	local c = player.Character
	local h = c and c:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

------------------------------------------------------------ cut preview
local preview: Part? = nil
local focusStart = 0
local function stopPreview()
	if preview then
		preview:Destroy()
		preview = nil
	end
end
RunService.RenderStepped:Connect(function()
	if not preview then
		return
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if not root then
		stopPreview()
		return
	end
	local k = math.clamp((os.clock() - focusStart) / CUT_FOCUS, 0, 1) ^ 1.2
	local range = CUT_BASE + (CUT_MAX - CUT_BASE) * k
	local origin = root.Position + Vector3.new(0, 1.2, 0)
	local aim = AimAssist.GetAim()
	local dir = (aim - origin).Magnitude > 0.5 and (aim - origin).Unit or root.CFrame.LookVector
	preview.Size = Vector3.new(0.06, 0.06, range)
	preview.CFrame = CFrame.lookAt(origin + dir * (range / 2), origin + dir * range)
	preview.Transparency = 0.75 - 0.25 * k
end)

------------------------------------------------------------ input
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or not alive() then
		return
	end
	local spell = spellForKey(input.KeyCode)
	if not spell or held[input.KeyCode] then
		return
	end
	local aim, target = AimAssist.GetAim()
	if TAP_SPELLS[spell] then
		arcanaEvent:FireServer(spell, "Cast", aim, target)
		if spell == "IceSpears" then
			-- Steer the ice wave with the cursor while it grows
			task.spawn(function()
				local t0 = os.clock()
				while os.clock() - t0 < 1.4 do
					task.wait(0.05)
					local a, t = AimAssist.GetAim()
					arcanaEvent:FireServer("IceSpears", "Aim", a, t)
				end
			end)
		end
		return
	end
	held[input.KeyCode] = spell
	arcanaEvent:FireServer(spell, "Start", aim, target)
	if spell == "Cutting" then
		stopPreview()
		focusStart = os.clock()
		preview = ClientFX.Part({ Color = Elements.ForSpell(player, "Cutting"), Transparency = 0.75 })
		preview.Parent = ClientFX.Folder()
	end
	task.spawn(function()
		while held[input.KeyCode] == spell do
			task.wait(0.12)
			if held[input.KeyCode] == spell then
				local a, t = AimAssist.GetAim()
				arcanaEvent:FireServer(spell, "Aim", a, t)
			end
		end
	end)
end)

UserInputService.InputEnded:Connect(function(input)
	local spell = held[input.KeyCode]
	if not spell then
		return
	end
	held[input.KeyCode] = nil
	if spell == "Cutting" then
		stopPreview()
	end
	local aim, target = AimAssist.GetAim()
	arcanaEvent:FireServer(spell, "Release", aim, target)
end)
