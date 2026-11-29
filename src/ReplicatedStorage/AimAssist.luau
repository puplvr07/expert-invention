-- Client-only aim assist and lock-on for every spell.
--
--   Soft assist: if an enemy is within ASSIST_RADIUS pixels of the cursor (and
--   in line of sight), spells aim at their chest instead of the raw cursor.
--   Lock-on: press Z (or middle mouse) to lock onto the enemy nearest the
--   cursor. Spells then aim at them until you press Z again, they die, or
--   they get too far away. A reticle shows who you're aiming at.
--
-- Enemies are any Humanoid models in the workspace except your own
-- character: other players, the mirror clone, NPCs.
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AimAssist = {}

local ASSIST_RADIUS = 110 -- pixels around the cursor
local LOCK_RADIUS = 260 -- pixels when choosing a lock target
local MAX_RANGE = 220 -- studs
local LEAD = 0.15 -- seconds of target movement to lead by
local LOS_GRACE = 0.6 -- seconds out of sight before a lock breaks

local player = Players.LocalPlayer
local locked: Model? = nil
local candidates: { Model } = {}
local lastScan = 0

local function chestOf(model: Model): BasePart?
	local part = model:FindFirstChild("UpperTorso") or model:FindFirstChild("Torso") or model:FindFirstChild("HumanoidRootPart")
	if part and part:IsA("BasePart") then
		return part
	end
	return nil
end

local function alive(model: Model?): boolean
	if not model or not model.Parent then
		return false
	end
	local h = model:FindFirstChildOfClass("Humanoid")
	return h ~= nil and h.Health > 0
end

local function refresh()
	local now = os.clock()
	if now - lastScan < 0.5 then
		return
	end
	lastScan = now
	table.clear(candidates)
	local mine = player.Character
	for _, m in ipairs(workspace:GetChildren()) do
		-- (never your own golem)
		if m:IsA("Model") and m ~= mine and m:FindFirstChildOfClass("Humanoid") and m:GetAttribute("GolemOwner") ~= player.UserId then
			table.insert(candidates, m)
		end
	end
end

local function visible(from: Vector3, model: Model, part: BasePart): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {
		player.Character,
		workspace:FindFirstChild("MagicFX"),
		workspace:FindFirstChild("LocalMagicFX"),
		workspace:FindFirstChild("Shields"),
	}
	local result = workspace:Raycast(from, part.Position - from, params)
	return result == nil or result.Instance:IsDescendantOf(model)
end

-- Best target within `radius` pixels of the cursor.
local function pick(radius: number): Model?
	local camera = workspace.CurrentCamera
	local mine = player.Character
	local myRoot = mine and mine:FindFirstChild("HumanoidRootPart")
	if not camera or not myRoot then
		return nil
	end
	refresh()
	local mouse = UserInputService:GetMouseLocation()
	local best, bestScore = nil, math.huge
	for _, m in ipairs(candidates) do
		local part = alive(m) and chestOf(m)
		if part and (part.Position - myRoot.Position).Magnitude <= MAX_RANGE then
			local screen, onScreen = camera:WorldToViewportPoint(part.Position)
			if onScreen then
				local d = (Vector2.new(screen.X, screen.Y) - mouse).Magnitude
				if d <= radius and d < bestScore and visible(camera.CFrame.Position, m, part) then
					best, bestScore = m, d
				end
			end
		end
	end
	return best
end

local function aimPoint(model: Model): Vector3?
	local part = chestOf(model)
	if not part then
		return nil
	end
	return part.Position + part.AssemblyLinearVelocity * LEAD
end

-- Where spells should aim: lock target, else a target near the cursor,
-- else the cursor itself. Also returns the target model (if any).
function AimAssist.GetAim(): (Vector3, Model?, Vector3?)
	if locked and alive(locked) then
		local p = aimPoint(locked)
		if p then
			return p, locked
		end
	end
	local target = pick(ASSIST_RADIUS)
	if target then
		local p = aimPoint(target)
		if p then
			return p, target
		end
	end
	-- Fall back to the cursor
	local camera = workspace.CurrentCamera
	local mouse = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(mouse.X, mouse.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {
		player.Character,
		workspace:FindFirstChild("MagicFX"),
		workspace:FindFirstChild("LocalMagicFX"),
		workspace:FindFirstChild("Shields"),
	}
	local result = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
	if result then
		return result.Position, nil, nil
	end
	return ray.Origin + ray.Direction * 300, nil, ray.Direction
end

function AimAssist.GetLocked(): Model?
	return (locked and alive(locked)) and locked or nil
end

function AimAssist.ToggleLock()
	if locked then
		locked = nil
	else
		locked = pick(LOCK_RADIUS)
	end
end

------------------------------------------------------------ reticle
local started = false
function AimAssist.Start()
	if started then
		return
	end
	started = true

	local gui = Instance.new("BillboardGui")
	gui.Name = "AimReticle"
	gui.AlwaysOnTop = true
	gui.Size = UDim2.fromOffset(56, 56)
	gui.LightInfluence = 0
	gui.ResetOnSpawn = false
	gui.Enabled = false
	gui.Parent = player:WaitForChild("PlayerGui")

	local ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromScale(1, 1)
	ring.BackgroundTransparency = 1
	ring.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2
	stroke.Parent = ring

	-- Four ticks around the ring
	local ticks = {}
	for i = 0, 3 do
		local t = Instance.new("Frame")
		t.AnchorPoint = Vector2.new(0.5, 0.5)
		t.BorderSizePixel = 0
		t.Size = (i % 2 == 0) and UDim2.fromOffset(3, 12) or UDim2.fromOffset(12, 3)
		local a = i * math.pi / 2
		t.Position = UDim2.new(0.5 + math.sin(a) * 0.62, 0, 0.5 - math.cos(a) * 0.62, 0)
		t.Parent = gui
		table.insert(ticks, t)
	end
	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Position = UDim2.fromScale(0.5, 0.5)
	dot.Size = UDim2.fromOffset(5, 5)
	dot.BorderSizePixel = 0
	dot.Parent = gui
	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(0.5, 0)
	dotCorner.Parent = dot

	local hiddenSince: number? = nil
	local nextSightCheck = 0
	RunService.RenderStepped:Connect(function()
		if locked and not alive(locked) then
			locked = nil
		end
		-- The lock breaks if the target stays out of sight (behind a wall,
		-- out of range) for LOS_GRACE seconds
		local now = os.clock()
		if locked and now >= nextSightCheck then
			nextSightCheck = now + 0.15
			local part = chestOf(locked)
			local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			local camera = workspace.CurrentCamera
			local seen = part ~= nil and myRoot ~= nil and camera ~= nil
				and (part.Position - myRoot.Position).Magnitude <= MAX_RANGE
				and visible(camera.CFrame.Position, locked, part)
			if seen then
				hiddenSince = nil
			elseif not hiddenSince then
				hiddenSince = now
			elseif now - hiddenSince > LOS_GRACE then
				locked = nil
				hiddenSince = nil
			end
		end
		local target = AimAssist.GetLocked() or pick(ASSIST_RADIUS)
		local part = target and chestOf(target)
		if not part then
			gui.Enabled = false
			return
		end
		local c = player:GetAttribute("MagicColor")
		local color = typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
		local isLocked = target == locked
		gui.Adornee = part
		gui.Enabled = true
		local pulse = 1 + math.sin(os.clock() * (isLocked and 8 or 4)) * 0.08
		local size = (isLocked and 56 or 40) * pulse
		gui.Size = UDim2.fromOffset(size, size)
		stroke.Color = isLocked and Color3.fromRGB(255, 80, 90) or color
		stroke.Transparency = isLocked and 0 or 0.4
		ring.Rotation = os.clock() * (isLocked and 120 or 40)
		for _, t in ipairs(ticks) do
			t.BackgroundColor3 = stroke.Color
			t.BackgroundTransparency = isLocked and 0 or 0.5
			t.Visible = isLocked
		end
		dot.BackgroundColor3 = stroke.Color
		dot.BackgroundTransparency = isLocked and 0 or 0.4
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed then
			return
		end
		if input.KeyCode == Enum.KeyCode.Z or input.UserInputType == Enum.UserInputType.MouseButton3 then
			AimAssist.ToggleLock()
		end
	end)
end

return AimAssist
