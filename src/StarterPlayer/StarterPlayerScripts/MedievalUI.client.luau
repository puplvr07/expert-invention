-- Restyles every interface (mana bar, color picker, buttons, ...) with the
-- medieval theme: serif/calligraphic fonts, parchment text, dark wood panels
-- with gold trim. Colored things (color swatches, the mana fill) keep their
-- colors; only neutral grey/black panels are re-toned.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local C = UITheme.Colors

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Our own screens style themselves
local SKIP = { Announcement = true, CursorHUD = true, StaffInspectGui = true, TutorialGui = true,
	SpellbookGui = true, MagicCustomizerGui = true, BossBarGui = true }

local function isNeutral(color: Color3): boolean
	local _, s = color:ToHSV()
	return s < 0.18
end

local function style(obj: Instance)
	if obj:IsA("TextLabel") or obj:IsA("TextButton") or obj:IsA("TextBox") then
		local big = obj.TextSize >= 22 or obj.Name:lower():find("title") ~= nil
		obj.Font = big and UITheme.Fonts.Title or UITheme.Fonts.Body
		-- Keep colored accent text, tone the neutral white/grey text
		if isNeutral(obj.TextColor3) then
			obj.TextColor3 = C.Parchment
		end
	end
	if obj:IsA("GuiObject") and not obj:IsA("ImageLabel") and not obj:IsA("ImageButton") and obj.BackgroundTransparency < 0.95 then
		local bg = obj.BackgroundColor3
		local _, _, v = bg:ToHSV()
		if isNeutral(bg) then
			-- Dark panels become wood, light ones parchment
			obj.BackgroundColor3 = (v < 0.5) and ((v < 0.15) and C.WoodDark or C.Wood) or C.ParchmentDark
		end
	end
	if obj:IsA("UIStroke") and obj.Name ~= "InkStroke" then
		if isNeutral(obj.Color) then
			obj.Color = C.Gold
		end
	end
	if obj:IsA("UICorner") then
		-- Squarer, more carved corners
		if obj.CornerRadius.Scale == 0 and obj.CornerRadius.Offset > 6 then
			obj.CornerRadius = UDim.new(0, 6)
		end
	end
end

local function watch(gui: Instance)
	if not gui:IsA("ScreenGui") or SKIP[gui.Name] then
		return
	end
	for _, d in ipairs(gui:GetDescendants()) do
		style(d)
	end
	gui.DescendantAdded:Connect(function(d)
		task.defer(style, d)
	end)
	-- The mana bar gets a proper frame
	if gui.Name == "ManaGui" then
		local bar = gui:FindFirstChild("Bar", true)
		if bar and bar:IsA("GuiObject") then
			UITheme.Panel(bar)
			local fill = bar:FindFirstChild("Mana")
			if fill and fill:IsA("GuiObject") then
				fill.BackgroundColor3 = Color3.fromRGB(70, 95, 190) -- sapphire
			end
		end
	end
end

for _, g in ipairs(playerGui:GetChildren()) do
	watch(g)
end
playerGui.ChildAdded:Connect(function(g)
	task.defer(watch, g)
end)
