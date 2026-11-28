-- Spell colors. By default every spell is drawn in its element's color
-- (see ReplicatedStorage.Elements). Owners of the Magic Color gamepass can
-- pick their own color and switch between it and the element colors.
--
-- SetMagicColorEv:FireServer(color)            -> pick a color
-- SetMagicColorEv:FireServer("Mode", useCustom) -> element colors / my color
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local setColorEv = ReplicatedStorage:FindFirstChild("SetMagicColorEv")
if not setColorEv then
	setColorEv = Instance.new("RemoteEvent")
	setColorEv.Name = "SetMagicColorEv"
	setColorEv.Parent = ReplicatedStorage
end

local DEFAULT_COLOR = Color3.fromRGB(0, 170, 255) -- Cyan

local function setup(player: Player)
	if typeof(player:GetAttribute("MagicColor")) ~= "Color3" then
		player:SetAttribute("MagicColor", DEFAULT_COLOR)
	end
	if player:GetAttribute("UseCustomColor") == nil then
		player:SetAttribute("UseCustomColor", false)
	end
end
Players.PlayerAdded:Connect(setup)
for _, p in ipairs(Players:GetPlayers()) do
	setup(p)
end

setColorEv.OnServerEvent:Connect(function(player, a, b)
	if player:GetAttribute("ColorPass") ~= true then
		return -- the gamepass unlocks custom colors
	end
	if typeof(a) == "Color3" then
		player:SetAttribute("MagicColor", a)
		player:SetAttribute("UseCustomColor", true)
	elseif a == "Mode" and typeof(b) == "boolean" then
		player:SetAttribute("UseCustomColor", b)
	end
end)
