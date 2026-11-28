-- Keeps your own character visible.
--
-- Roblox's camera fades your body (LocalTransparencyModifier) when it zooms
-- into first person. If something leaves it stuck while the camera is zoomed
-- out, this restores it. It also warns in Output when it had to fix
-- something, with details that help track down the cause.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local FIRST_PERSON_DISTANCE = 1.5
local warned = false

local function isBody(part: BasePart, character: Model): boolean
	-- Skip the staff (it fades itself for equip/unequip) and invisible parts
	local staff = character:FindFirstChild("Staff")
	if staff and part:IsDescendantOf(staff) then
		return false
	end
	return part.Name ~= "HumanoidRootPart"
end

RunService.RenderStepped:Connect(function()
	local character = player.Character
	local camera = workspace.CurrentCamera
	local head = character and character:FindFirstChild("Head")
	if not character or not camera or not head or not head:IsA("BasePart") then
		return
	end
	local distance = (camera.CFrame.Position - head.Position).Magnitude
	if distance <= FIRST_PERSON_DISTANCE then
		return -- first person: let the camera hide the body as normal
	end
	local fixed = 0
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("BasePart") and d.LocalTransparencyModifier > 0.01 and isBody(d, character) then
			d.LocalTransparencyModifier = 0
			fixed += 1
		end
	end
	if fixed > 0 and not warned then
		warned = true
		warn(string.format(
			"[CharacterVisibility] Restored %d hidden body parts (camera %.1f studs from head, subject %s). Tell the developer what you were doing.",
			fixed, distance, tostring(camera.CameraSubject)
		))
	end
end)

-- Also report if the body is see-through for another reason
player.CharacterAdded:Connect(function(character)
	task.wait(3)
	local hidden, total = 0, 0
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("BasePart") and isBody(d, character) then
			total += 1
			if d.Transparency >= 0.95 then
				hidden += 1
			end
		end
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	if total > 0 and hidden > total * 0.5 then
		warn(string.format("[CharacterVisibility] %d of %d body parts have Transparency 1 (root at %s).",
			hidden, total, root and tostring(root.Position) or "?"))
	end
end)
