-- Equip / unequip button for the staff (also bound to G).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer
local equipEvent = ReplicatedStorage:WaitForChild("StaffEquipEv")

local gui = Instance.new("ScreenGui")
gui.Name = "StaffEquipGui"
gui.ResetOnSpawn = false
gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
gui.Parent = player:WaitForChild("PlayerGui")

local button = Instance.new("TextButton")
button.Name = "EquipButton"
button.AnchorPoint = Vector2.new(1, 1)
button.Position = UDim2.new(1, -20, 1, -20)
button.Size = UDim2.fromOffset(170, 46)
button.BackgroundColor3 = Color3.fromRGB(22, 20, 34)
button.BackgroundTransparency = 0.15
button.AutoButtonColor = false
button.Font = Enum.Font.GothamBold
button.TextSize = 16
button.TextColor3 = Color3.fromRGB(240, 240, 255)
button.Text = "Equip Staff  [G]"
button.Parent = gui

local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 10)
corner.Parent = button

local stroke = Instance.new("UIStroke")
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
stroke.Thickness = 2
stroke.Parent = button

local gradient = Instance.new("UIGradient")
gradient.Rotation = 90
gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(170, 170, 200))
gradient.Parent = button

local function magicColor(): Color3
	local c = player:GetAttribute("MagicColor")
	return typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
end

local function refresh()
	local character = player.Character
	local equipped = character and character:GetAttribute("StaffEquipped") == true
	button.Text = equipped and "Unequip Staff  [G]" or "Equip Staff  [G]"
	stroke.Color = magicColor()
	stroke.Transparency = equipped and 0 or 0.4
end

local function toggle()
	equipEvent:FireServer()
	-- Little press bounce
	button.Size = UDim2.fromOffset(160, 42)
	TweenService:Create(button, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(170, 46),
	}):Play()
end

button.MouseButton1Click:Connect(toggle)
button.MouseEnter:Connect(function()
	TweenService:Create(button, TweenInfo.new(0.15), { BackgroundTransparency = 0 }):Play()
end)
button.MouseLeave:Connect(function()
	TweenService:Create(button, TweenInfo.new(0.15), { BackgroundTransparency = 0.15 }):Play()
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.G then
		toggle()
	end
end)

local charConn
local function bindCharacter(character: Model)
	if charConn then
		charConn:Disconnect()
	end
	charConn = character:GetAttributeChangedSignal("StaffEquipped"):Connect(refresh)
	refresh()
end
player.CharacterAdded:Connect(bindCharacter)
if player.Character then
	bindCharacter(player.Character)
end
player:GetAttributeChangedSignal("MagicColor"):Connect(refresh)
