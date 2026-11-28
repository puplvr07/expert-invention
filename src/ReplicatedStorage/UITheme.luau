-- Medieval look shared by all interfaces: parchment, dark wood, aged gold,
-- calligraphic titles and a serif body font.
local UITheme = {}

UITheme.Colors = {
	Parchment = Color3.fromRGB(236, 220, 182),
	ParchmentDark = Color3.fromRGB(196, 172, 128),
	Ink = Color3.fromRGB(42, 28, 16),
	Wood = Color3.fromRGB(54, 37, 23),
	WoodDark = Color3.fromRGB(34, 23, 14),
	Gold = Color3.fromRGB(201, 160, 72),
	GoldBright = Color3.fromRGB(240, 204, 120),
	Blood = Color3.fromRGB(150, 32, 30),
	Moss = Color3.fromRGB(96, 140, 70),
}

UITheme.Fonts = {
	Title = Enum.Font.Fondamento, -- light, hand-lettered
	Body = Enum.Font.Garamond, -- book serif
	Bold = Enum.Font.Antique, -- carved-looking caps
}

-- Wood panel with a gold rim.
function UITheme.Panel(frame: GuiObject, rim: boolean?)
	frame.BackgroundColor3 = UITheme.Colors.Wood
	frame.BackgroundTransparency = 0.08
	local stroke = frame:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Color = UITheme.Colors.Gold
	stroke.Thickness = rim == false and 0 or 2
	stroke.Parent = frame
	local gradient = frame:FindFirstChild("ThemeGradient") or Instance.new("UIGradient")
	gradient.Name = "ThemeGradient"
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 150, 130))
	gradient.Parent = frame
end

-- Soft glow around important text (no dark outline): a wide, faint stroke in
-- a bright version of `color` (gold by default). `strength` 0..1 (default 1).
-- Returns the stroke so callers can fade it.
function UITheme.Glow(label: TextLabel | TextButton | TextBox, color: Color3?, strength: number?): UIStroke
	local glow = (color or UITheme.Colors.GoldBright):Lerp(Color3.new(1, 1, 1), 0.25)
	local stroke = label:FindFirstChild("InkStroke") or label:FindFirstChildOfClass("UIStroke") or Instance.new("UIStroke")
	stroke.Name = "GlowStroke"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Color = glow
	stroke.Thickness = 3
	stroke.Transparency = 1 - 0.45 * (strength or 1)
	stroke.Parent = label
	label:SetAttribute("GlowTransparency", stroke.Transparency)
	return stroke :: UIStroke
end

-- Text in parchment with a dark ink outline.
function UITheme.Text(label: TextLabel | TextButton | TextBox, title: boolean?)
	label.Font = title and UITheme.Fonts.Title or UITheme.Fonts.Body
	label.TextColor3 = UITheme.Colors.Parchment
	if title then
		-- Titles glow instead of having an ink outline
		UITheme.Glow(label)
		return
	end
	local stroke = label:FindFirstChild("InkStroke") or Instance.new("UIStroke")
	stroke.Name = "InkStroke"
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Color = UITheme.Colors.Ink
	stroke.Thickness = 1.5
	stroke.Parent = label
end

return UITheme
