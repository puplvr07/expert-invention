-- Spell Colors window ("Colors" button).
--
--   Element colors (default): every spell shows its element - orange fire,
--                             yellow lightning, blue water, pale ice, ...
--   My color (gamepass):      every spell uses the color you pick here.
--
-- Without the Magic Color gamepass, "My color" opens the purchase prompt.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))

local player = Players.LocalPlayer
local setColorEv = ReplicatedStorage:WaitForChild("SetMagicColorEv")
local C = UITheme.Colors

local PRESETS = {
	Color3.fromRGB(0, 170, 255), Color3.fromRGB(255, 35, 35), Color3.fromRGB(40, 230, 90),
	Color3.fromRGB(160, 40, 255), Color3.fromRGB(255, 200, 20), Color3.fromRGB(230, 230, 255),
	Color3.fromRGB(255, 110, 200), Color3.fromRGB(20, 230, 210),
}

local gui = Instance.new("ScreenGui")
gui.Name = "MagicCustomizerGui"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(o: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end
local function button(parent: Instance, text: string, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.Size = size
	b.Position = pos
	b.TextSize = 15
	b.Text = text
	b.Parent = parent
	UITheme.Panel(b)
	UITheme.Text(b)
	corner(b, 6)
	return b
end
local function label(parent: Instance, text: string, size: UDim2, pos: UDim2, textSize: number, title: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.TextSize = textSize
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.Text = text
	l.Parent = parent
	UITheme.Text(l, title)
	return l
end

-- Button above Inspect
local toggleBtn = button(gui, "Colors", UDim2.fromOffset(120, 40), UDim2.new(1, -200, 1, -76))
toggleBtn.AnchorPoint = Vector2.new(1, 1)

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(1, 1)
window.Position = UDim2.new(1, -20, 1, -126)
window.Size = UDim2.fromOffset(300, 330)
window.Visible = false
window.Parent = gui
UITheme.Panel(window)
corner(window, 8)

local title = label(window, "Spell Colors", UDim2.new(1, -24, 0, 30), UDim2.fromOffset(14, 8), 26, true)
title.TextColor3 = C.GoldBright

local elementBtn = button(window, "Element colors", UDim2.fromOffset(132, 34), UDim2.fromOffset(14, 46))
local customBtn = button(window, "My color", UDim2.fromOffset(132, 34), UDim2.fromOffset(154, 46))

-- Element swatches (what the default looks like)
local swatchRow = Instance.new("Frame")
swatchRow.BackgroundTransparency = 1
swatchRow.Position = UDim2.fromOffset(14, 90)
swatchRow.Size = UDim2.new(1, -28, 0, 18)
swatchRow.Parent = window
local swatchLayout = Instance.new("UIListLayout")
swatchLayout.FillDirection = Enum.FillDirection.Horizontal
swatchLayout.Padding = UDim.new(0, 6)
swatchLayout.Parent = swatchRow
for _, name in ipairs({ "Fire", "Lightning", "Water", "Earth", "Ice", "Wind", "Steel", "Blood", "Arcane" }) do
	local s = Instance.new("Frame")
	s.Size = UDim2.fromOffset(24, 18)
	s.BackgroundColor3 = Elements.Colors[name]
	s.BorderSizePixel = 0
	s.Parent = swatchRow
	corner(s, 4)
end

local info = label(window, "", UDim2.new(1, -28, 0, 36), UDim2.fromOffset(14, 114), 15)
info.TextYAlignment = Enum.TextYAlignment.Top

-- Custom color picker (gamepass)
local picker = Instance.new("Frame")
picker.BackgroundTransparency = 1
picker.Position = UDim2.fromOffset(14, 156)
picker.Size = UDim2.new(1, -28, 0, 166)
picker.Parent = window

local preview = Instance.new("Frame")
preview.Size = UDim2.fromOffset(44, 44)
preview.BorderSizePixel = 0
preview.Parent = picker
corner(preview, 6)

local presetGrid = Instance.new("Frame")
presetGrid.BackgroundTransparency = 1
presetGrid.Position = UDim2.fromOffset(54, 0)
presetGrid.Size = UDim2.new(1, -54, 0, 50)
presetGrid.Parent = picker
local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(44, 21)
grid.CellPadding = UDim2.fromOffset(5, 5)
grid.Parent = presetGrid

local sliders = {}
local function currentColor(): Color3
	local c = player:GetAttribute("MagicColor")
	return typeof(c) == "Color3" and c or PRESETS[1]
end
local function refreshSliders()
	local c = currentColor()
	preview.BackgroundColor3 = c
	for ch, s in pairs(sliders) do
		local v = (ch == "R" and c.R) or (ch == "G" and c.G) or c.B
		s.Fill.Size = UDim2.fromScale(v, 1)
	end
end

local pending: Color3? = nil
local function applyColor(color: Color3)
	preview.BackgroundColor3 = color
	if pending == nil then
		task.delay(0.1, function()
			if pending then
				setColorEv:FireServer(pending)
				pending = nil
			end
		end)
	end
	pending = color
end

for _, color in ipairs(PRESETS) do
	local b = Instance.new("TextButton")
	b.Text = ""
	b.AutoButtonColor = false
	b.BackgroundColor3 = color
	b.BorderSizePixel = 0
	b.Parent = presetGrid
	corner(b, 4)
	b.MouseButton1Click:Connect(function()
		applyColor(color)
	end)
end

local function makeSlider(ch: string, y: number, accent: Color3)
	label(picker, ch, UDim2.fromOffset(16, 18), UDim2.fromOffset(0, y), 16)
	local track = Instance.new("TextButton")
	track.Text = ""
	track.AutoButtonColor = false
	track.Position = UDim2.fromOffset(22, y + 4)
	track.Size = UDim2.new(1, -24, 0, 10)
	track.BackgroundColor3 = C.WoodDark
	track.BorderSizePixel = 0
	track.Parent = picker
	corner(track, 5)
	local fill = Instance.new("Frame")
	fill.BackgroundColor3 = accent
	fill.BorderSizePixel = 0
	fill.Size = UDim2.fromScale(0.5, 1)
	fill.Parent = track
	corner(fill, 5)
	sliders[ch] = { Track = track, Fill = fill }
	local dragging = false
	local function set(x: number)
		local ratio = math.clamp((x - track.AbsolutePosition.X) / track.AbsoluteSize.X, 0, 1)
		fill.Size = UDim2.fromScale(ratio, 1)
		local c = preview.BackgroundColor3
		local r, g, b = c.R, c.G, c.B
		if ch == "R" then r = ratio elseif ch == "G" then g = ratio else b = ratio end
		applyColor(Color3.new(r, g, b))
	end
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = true
			set(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
			dragging = false
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and (input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch) then
			set(input.Position.X)
		end
	end)
end
makeSlider("R", 62, Color3.fromRGB(255, 80, 80))
makeSlider("G", 92, Color3.fromRGB(80, 230, 80))
makeSlider("B", 122, Color3.fromRGB(80, 140, 255))

local lockLabel = label(picker, "", UDim2.new(1, 0, 0, 40), UDim2.fromOffset(0, 50), 16)

------------------------------------------------------------ state
local function hasPass(): boolean
	return player:GetAttribute("ColorPass") == true
end
local function passId(): number
	local id = ReplicatedStorage:GetAttribute("ColorPassId")
	return typeof(id) == "number" and id or 0
end

local function refresh()
	local custom = Elements.UsesCustom(player)
	local function mark(b: TextButton, on: boolean)
		b.TextColor3 = on and C.GoldBright or C.Parchment
		local s = b:FindFirstChildOfClass("UIStroke")
		if s then
			s.Thickness = on and 3 or 1
		end
	end
	mark(elementBtn, not custom)
	mark(customBtn, custom)
	if hasPass() then
		customBtn.Text = "My color"
		info.Text = custom and "All your spells use the color below." or "Each spell shows its element's color."
		for _, s in pairs(sliders) do
			s.Track.Visible = true
		end
		presetGrid.Visible = true
		preview.Visible = true
		lockLabel.Visible = false
		refreshSliders()
	else
		customBtn.Text = "My color  (pass)"
		info.Text = "Each spell shows its element's color."
		for _, s in pairs(sliders) do
			s.Track.Visible = false
		end
		presetGrid.Visible = false
		preview.Visible = false
		lockLabel.Visible = true
		lockLabel.Text = passId() ~= 0 and "Get the Magic Color gamepass to cast in your own color."
			or "Custom colors are coming soon."
	end
end

elementBtn.MouseButton1Click:Connect(function()
	if hasPass() then
		setColorEv:FireServer("Mode", false)
	end
end)
customBtn.MouseButton1Click:Connect(function()
	if hasPass() then
		setColorEv:FireServer("Mode", true)
	elseif passId() ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, passId())
	end
end)
toggleBtn.MouseButton1Click:Connect(function()
	window.Visible = not window.Visible
	refresh()
end)
for _, b in ipairs({ toggleBtn, elementBtn, customBtn }) do
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0.08 }):Play()
	end)
end
for _, attr in ipairs({ "ColorPass", "UseCustomColor", "MagicColor" }) do
	player:GetAttributeChangedSignal(attr):Connect(refresh)
end
refresh()
