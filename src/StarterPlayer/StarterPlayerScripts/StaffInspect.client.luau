-- Inspect your staff (I, or the "Inspect" button): a photo mode.
--
-- A copy of your equipped staff floats upright in front of the camera, slowly
-- turning, with the background softly blurred. Every interface, the cursor
-- and your character are hidden so you can take a clean picture.
--
--   Drag (left mouse)  turn the staff
--   Scroll             zoom in / out
--   Space              start / stop the slow spin
--   B                  background blur on / off
--   I or Esc           leave
--
-- Everything here is local: nobody else sees the floating staff.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local CursorHUD = require(ReplicatedStorage:WaitForChild("CursorHUD"))

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local SPIN_SPEED = 0.45 -- radians per second
local DRAG_SPEED = 0.008 -- radians per pixel

------------------------------------------------------------ UI
local gui = Instance.new("ScreenGui")
gui.Name = "StaffInspectGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.DisplayOrder = 60
gui.Parent = playerGui

-- Button left of the Equip button
local button = Instance.new("TextButton")
button.AnchorPoint = Vector2.new(1, 1)
button.Position = UDim2.new(1, -200, 1, -20)
button.Size = UDim2.fromOffset(120, 46)
button.AutoButtonColor = false
button.TextSize = 16
button.Text = "Inspect  [I]"
button.Parent = gui
UITheme.Panel(button)
UITheme.Text(button)
local buttonCorner = Instance.new("UICorner")
buttonCorner.CornerRadius = UDim.new(0, 6)
buttonCorner.Parent = button

local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(0.5, 1)
hint.Position = UDim2.new(0.5, 0, 1, -24)
hint.Size = UDim2.fromOffset(640, 26)
hint.BackgroundTransparency = 1
hint.TextSize = 18
hint.Text = "Drag to turn  ·  Scroll to zoom  ·  Space: spin  ·  B: blur  ·  I / Esc: leave"
hint.Visible = false
hint.Parent = gui
UITheme.Text(hint)

local function flashHint(text: string)
	hint.Text = text
	hint.Visible = true
	hint.TextTransparency = 0
	local s = hint:FindFirstChild("InkStroke")
	if s then
		(s :: UIStroke).Transparency = 0
	end
	local token = {}
	hint:SetAttribute("Token", tostring(token))
	task.delay(3.5, function()
		if hint:GetAttribute("Token") ~= tostring(token) then
			return
		end
		TweenService:Create(hint, TweenInfo.new(0.6), { TextTransparency = 1 }):Play()
		if s then
			TweenService:Create(s, TweenInfo.new(0.6), { Transparency = 1 }):Play()
		end
	end)
end

------------------------------------------------------------ state
local active = false
local session: any = nil

local function setCharacterHidden(character: Model, hidden: boolean)
	for _, d in ipairs(character:GetDescendants()) do
		if d:IsA("BasePart") or d:IsA("Decal") then
			d.LocalTransparencyModifier = hidden and 1 or 0
		end
	end
end

local function controls()
	local ok, result = pcall(function()
		local module = require(player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule") :: ModuleScript)
		return module:GetControls()
	end)
	return ok and result or nil
end

local function exit()
	if not active then
		return
	end
	active = false
	local s = session
	session = nil
	if s.Conn then
		s.Conn:Disconnect()
	end
	s.Folder:Destroy()
	if s.Blur then
		s.Blur:Destroy()
	end
	local camera = workspace.CurrentCamera
	camera.CameraType = s.CameraType
	if s.Character.Parent then
		setCharacterHidden(s.Character, false)
	end
	for g, wasEnabled in pairs(s.Guis) do
		if g.Parent then
			g.Enabled = wasEnabled
		end
	end
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
	end)
	local c = controls()
	if c then
		c:Enable()
	end
	CursorHUD.SetHidden(false)
	button.Visible = true
	hint.Visible = false
end

local function enter()
	if active then
		return
	end
	local character = player.Character
	local staff = character and character:FindFirstChild("Staff")
	if not staff or character:GetAttribute("StaffEquipped") ~= true then
		flashHint("Equip your staff first (G)")
		return
	end
	local camera = workspace.CurrentCamera

	-- A still copy of the staff
	local folder = Instance.new("Folder")
	folder.Name = "StaffInspect"
	folder.Parent = workspace
	local copy = staff:Clone()
	local copyRoot: BasePart? = nil
	for _, d in ipairs(copy:GetDescendants()) do
		if d.Name == "StaffMount" then
			copyRoot = d.Parent :: BasePart
			d:Destroy()
		end
	end
	for _, d in ipairs(copy:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.LocalTransparencyModifier = 0
		end
	end
	if not copyRoot then
		copyRoot = copy:FindFirstChildWhichIsA("BasePart", true)
	end
	if not copyRoot then
		copy:Destroy()
		folder:Destroy()
		return
	end
	copy.Parent = folder

	-- Its size and where its middle is relative to the shaft
	local boxCF, boxSize = copy:GetBoundingBox()
	local length = math.max(boxSize.X, boxSize.Y, boxSize.Z)
	local centerOffset = copyRoot.CFrame:PointToObjectSpace(boxCF.Position)
	copy.WorldPivot = copyRoot.CFrame

	-- Soft fill light from the camera's side
	local lamp = Instance.new("Part")
	lamp.Anchored = true
	lamp.CanCollide = false
	lamp.CanQuery = false
	lamp.Transparency = 1
	lamp.Size = Vector3.one * 0.2
	lamp.Parent = folder
	local light = Instance.new("PointLight")
	light.Brightness = 1.4
	light.Range = length * 2 + 8
	light.Color = Color3.fromRGB(255, 240, 220)
	light.Parent = lamp

	-- Background blur focused on the staff
	local blur = Instance.new("DepthOfFieldEffect")
	blur.FarIntensity = 0.75
	blur.NearIntensity = 0
	blur.InFocusRadius = length * 0.6
	blur.Parent = camera

	active = true
	local s = {
		Character = character,
		Folder = folder,
		Blur = blur,
		CameraType = camera.CameraType,
		CameraCF = camera.CFrame,
		Guis = {},
		Yaw = 0,
		Pitch = 0,
		Distance = length * 0.95 + 2,
		MinDistance = length * 0.35 + 1,
		MaxDistance = length * 2.5 + 4,
		Spin = true,
		Dragging = false,
	}
	session = s

	-- Hide everything else
	camera.CameraType = Enum.CameraType.Scriptable
	camera.CFrame = s.CameraCF
	setCharacterHidden(character, true)
	for _, g in ipairs(playerGui:GetChildren()) do
		if g:IsA("ScreenGui") and g ~= gui then
			s.Guis[g] = g.Enabled
			g.Enabled = false
		end
	end
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
	end)
	local c = controls()
	if c then
		c:Disable()
	end
	CursorHUD.SetHidden(true)
	button.Visible = false
	flashHint("Drag to turn  ·  Scroll to zoom  ·  Space: spin  ·  B: blur  ·  I / Esc: leave")

	s.Conn = RunService.RenderStepped:Connect(function(dt)
		UserInputService.MouseIconEnabled = s.Dragging -- clean frame unless you're turning it
		if s.Spin and not s.Dragging then
			s.Yaw += SPIN_SPEED * dt
		end
		local camCF = s.CameraCF
		camera.CFrame = camCF
		local center = camCF.Position + camCF.LookVector * s.Distance
		-- Upright staff, turned by yaw (around world up) and tipped by pitch
		-- (toward / away from the camera)
		local facing = Vector3.new(camCF.LookVector.X, 0, camCF.LookVector.Z)
		facing = facing.Magnitude > 0.01 and facing.Unit or Vector3.zAxis
		local base = CFrame.lookAt(Vector3.zero, facing)
		local rot = CFrame.fromAxisAngle(camCF.RightVector, s.Pitch) * base * CFrame.Angles(0, s.Yaw, 0)
		copy:PivotTo(CFrame.new(center) * rot * CFrame.new(-centerOffset))
		lamp.Position = camCF.Position + camCF.RightVector * (length * 0.5) + Vector3.new(0, length * 0.4, 0)
		blur.FocusDistance = s.Distance
		blur.InFocusRadius = length * 0.6
	end)
end

------------------------------------------------------------ input
local function toggle()
	if active then
		exit()
	else
		enter()
	end
end

button.MouseButton1Click:Connect(toggle)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if input.KeyCode == Enum.KeyCode.I and not gameProcessed then
		toggle()
		return
	end
	if not active then
		return
	end
	local s = session
	if input.KeyCode == Enum.KeyCode.Escape then
		exit()
	elseif input.KeyCode == Enum.KeyCode.Space then
		s.Spin = not s.Spin
	elseif input.KeyCode == Enum.KeyCode.B then
		s.Blur.Enabled = not s.Blur.Enabled
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		s.Dragging = true
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if active and input.UserInputType == Enum.UserInputType.MouseButton1 then
		session.Dragging = false
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if not active then
		return
	end
	local s = session
	if input.UserInputType == Enum.UserInputType.MouseMovement and s.Dragging then
		s.Yaw += input.Delta.X * DRAG_SPEED
		s.Pitch = math.clamp(s.Pitch + input.Delta.Y * DRAG_SPEED, -1.2, 1.2)
	elseif input.UserInputType == Enum.UserInputType.MouseWheel then
		s.Distance = math.clamp(s.Distance * (1 - input.Position.Z * 0.1), s.MinDistance, s.MaxDistance)
	end
end)

-- Leave cleanly if the character respawns or the staff is put away
player.CharacterRemoving:Connect(exit)
RunService.Heartbeat:Connect(function()
	if active and session and not session.Character:FindFirstChild("Staff") then
		exit()
	end
end)
