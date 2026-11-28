-- Health bar across the top of the screen while you're near an awake boss
-- (models tagged "Boss", e.g. the Stone Colossus).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))

local player = Players.LocalPlayer
local SHOW_WITHIN = 380

local gui = Instance.new("ScreenGui")
gui.Name = "BossBarGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 15
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

local nameLabel = Instance.new("TextLabel")
nameLabel.AnchorPoint = Vector2.new(0.5, 0)
nameLabel.Position = UDim2.new(0.5, 0, 0, 52)
nameLabel.Size = UDim2.fromOffset(500, 30)
nameLabel.BackgroundTransparency = 1
nameLabel.TextSize = 28
nameLabel.Parent = gui
UITheme.Text(nameLabel, true)
nameLabel.TextColor3 = UITheme.Colors.GoldBright
UITheme.Glow(nameLabel, Color3.fromRGB(255, 150, 60))

local back = Instance.new("Frame")
back.AnchorPoint = Vector2.new(0.5, 0)
back.Position = UDim2.new(0.5, 0, 0, 86)
back.Size = UDim2.fromOffset(520, 14)
back.BackgroundColor3 = UITheme.Colors.WoodDark
back.BorderSizePixel = 0
back.Parent = gui
local stroke = Instance.new("UIStroke")
stroke.Color = UITheme.Colors.Gold
stroke.Thickness = 2
stroke.Parent = back
local fill = Instance.new("Frame")
fill.BorderSizePixel = 0
fill.BackgroundColor3 = Color3.fromRGB(200, 90, 40)
fill.Size = UDim2.fromScale(1, 1)
fill.Parent = back
local lag = Instance.new("Frame") -- trailing chunk that shows recent damage
lag.BorderSizePixel = 0
lag.BackgroundColor3 = Color3.fromRGB(255, 220, 150)
lag.BackgroundTransparency = 0.3
lag.ZIndex = 0
lag.Size = UDim2.fromScale(1, 1)
lag.Parent = back

local shownLag = 1
RunService.RenderStepped:Connect(function(dt)
	local myRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local boss, bestDist = nil, SHOW_WITHIN
	if myRoot then
		for _, m in ipairs(CollectionService:GetTagged("Boss")) do
			local r = m:FindFirstChild("HumanoidRootPart")
			local h = m:FindFirstChildOfClass("Humanoid")
			if r and h and h.Health > 0 then
				local d = (r.Position - myRoot.Position).Magnitude
				if d < bestDist then
					boss, bestDist = m, d
				end
			end
		end
	end
	gui.Enabled = boss ~= nil
	if not boss then
		shownLag = 1
		return
	end
	local h = boss:FindFirstChildOfClass("Humanoid") :: Humanoid
	local frac = math.clamp(h.Health / math.max(1, h.MaxHealth), 0, 1)
	nameLabel.Text = boss:GetAttribute("BossName") or boss.Name
	fill.Size = UDim2.fromScale(frac, 1)
	shownLag = math.max(frac, shownLag - dt * 0.25)
	lag.Size = UDim2.fromScale(shownLag, 1)
end)
