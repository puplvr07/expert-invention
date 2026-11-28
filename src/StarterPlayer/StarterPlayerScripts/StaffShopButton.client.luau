-- "Archmage Staff" shop button for Apprentices: opens the Roblox purchase
-- prompt for the gamepass (moon staff, 1000 mana, x2 damage). Hidden for
-- players who already have it (and for the creator), or while no gamepass
-- ID is set in Tiers.luau.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MarketplaceService = game:GetService("MarketplaceService")
local TweenService = game:GetService("TweenService")
local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))

local player = Players.LocalPlayer

local gui = Instance.new("ScreenGui")
gui.Name = "StaffShopGui"
gui.ResetOnSpawn = false
gui.Parent = player:WaitForChild("PlayerGui")

local button = Instance.new("TextButton")
button.Name = "ShopButton"
button.AnchorPoint = Vector2.new(1, 1)
button.Position = UDim2.new(1, -20, 1, -76) -- just above the equip button
button.Size = UDim2.fromOffset(170, 40)
button.AutoButtonColor = false
button.TextSize = 17
button.Text = "Archmage Staff"
button.Visible = false
button.Parent = gui
UITheme.Panel(button)
UITheme.Text(button, true)
button.TextColor3 = UITheme.Colors.GoldBright
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 8)
corner.Parent = button

local function passId(): number
	local id = ReplicatedStorage:GetAttribute("ArchmagePassId")
	return typeof(id) == "number" and id or 0
end

local function refresh()
	button.Visible = passId() ~= 0 and player:GetAttribute("Tier") == "Apprentice"
end

button.MouseButton1Click:Connect(function()
	local id = passId()
	if id ~= 0 then
		MarketplaceService:PromptGamePassPurchase(player, id)
	end
end)
button.MouseEnter:Connect(function()
	TweenService:Create(button, TweenInfo.new(0.15), { BackgroundTransparency = 0 }):Play()
end)
button.MouseLeave:Connect(function()
	TweenService:Create(button, TweenInfo.new(0.15), { BackgroundTransparency = 0.08 }):Play()
end)

player:GetAttributeChangedSignal("Tier"):Connect(refresh)
ReplicatedStorage:GetAttributeChangedSignal("ArchmagePassId"):Connect(refresh)
refresh()
