-- C: dodge dash in the direction you're moving (backwards if standing
-- still). You're untouchable for a split second; see DodgeHan.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local player = Players.LocalPlayer
local dodgeEvent = ReplicatedStorage:WaitForChild("DodgeEv")

local MANA_COST = 12 -- keep in sync with DodgeHan
local COOLDOWN = 0.9
local DASH_SPEED = 75
local DASH_TIME = 0.18

local readyAt = 0

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed or input.KeyCode ~= Enum.KeyCode.C then
		return
	end
	local now = os.clock()
	if now < readyAt then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not hum or hum.Health <= 0 or not root:IsA("BasePart") then
		return
	end
	if character:GetAttribute("InClash") or character:GetAttribute("IsFlying") == true then
		return
	end
	local mana = player:GetAttribute("Mana")
	if typeof(mana) == "number" and mana < MANA_COST then
		return
	end
	local stunned = character:GetAttribute("StunnedUntil")
	if typeof(stunned) == "number" and stunned > workspace:GetServerTimeNow() then
		return
	end
	readyAt = now + COOLDOWN

	local move = hum.MoveDirection
	local dir = Vector3.new(move.X, 0, move.Z)
	if dir.Magnitude < 0.1 then
		local back = -root.CFrame.LookVector
		dir = Vector3.new(back.X, 0, back.Z)
	end
	if dir.Magnitude < 0.01 then
		return
	end
	dir = dir.Unit
	dodgeEvent:FireServer(dir)

	-- The dash itself
	local att = Instance.new("Attachment")
	att.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Attachment0 = att
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.xAxis
	lv.SecondaryTangentAxis = Vector3.zAxis
	lv.PlaneVelocity = Vector2.new(dir.X, dir.Z) * DASH_SPEED
	lv.MaxForce = 1e5
	lv.Parent = root
	Debris:AddItem(lv, DASH_TIME)
	Debris:AddItem(att, DASH_TIME)

	-- A faint afterimage trail of your body
	for _, part in ipairs(character:GetChildren()) do
		if part:IsA("BasePart") and part.Transparency < 1 and part.Name ~= "HumanoidRootPart" then
			local ghost = Instance.new("Part")
			ghost.Anchored = true
			ghost.CanCollide = false
			ghost.CanQuery = false
			ghost.CanTouch = false
			ghost.CastShadow = false
			ghost.Material = Enum.Material.Neon
			local c = player:GetAttribute("MagicColor")
			ghost.Color = typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
			ghost.Size = part.Size
			ghost.CFrame = part.CFrame
			ghost.Transparency = 0.6
			ghost.Parent = workspace:FindFirstChild("LocalMagicFX") or workspace
			game:GetService("TweenService"):Create(ghost, TweenInfo.new(0.35), { Transparency = 1 }):Play()
			Debris:AddItem(ghost, 0.4)
		end
	end
end)
