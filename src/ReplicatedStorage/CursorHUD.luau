-- Client-only HUD that follows the mouse:
--
--   * Crosshair: the mouse pointer is replaced by a small dot.
--   * Mana bar: a slim vertical bar well to the right of the dot (shown while
--     the staff is equipped). This is the only mana display; the old
--     ManaGui bar is hidden.
--   * Charge meter: a row of grey blocks well below the dot while charging a
--     bolt. The outlined blocks are the PERFECT window; let go of the key
--     while the fill is inside them.
--   * Perfect flash: a ring around the dot when a telekinesis throw can be
--     released perfectly (the server sets PerfectFrom/PerfectUntil).
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local CursorHUD = {}

local player = Players.LocalPlayer

-- Layout (pixels from the dot)
local MANA_OFFSET_X = 34
local MANA_SIZE = Vector2.new(5, 44)
local CHARGE_OFFSET_Y = 40
local CHARGE_BLOCKS = 14
local BLOCK_W, BLOCK_H, BLOCK_GAP = 5, 9, 2

-- Neutral palette for the timing meter
local BLOCK_EMPTY = Color3.fromRGB(45, 45, 45)
local BLOCK_FILL = Color3.fromRGB(175, 175, 175)
local BLOCK_ZONE_EDGE = Color3.fromRGB(235, 235, 235)
local BLOCK_HIT = Color3.fromRGB(255, 255, 255)

local gui: ScreenGui? = nil
local dot: Frame
local manaBack: Frame, manaFill: Frame
local manaText: TextLabel, manaGlow: UIStroke
local chargeRow: Frame
local blocks: { { Frame: Frame, Stroke: UIStroke } } = {}
local ring: Frame, ringStroke: UIStroke

local charge: { Start: number, Total: number, From: number, To: number }? = nil
local shownMana = 1
local hidden = false

local function corner(parent: Instance, r: UDim)
	local c = Instance.new("UICorner")
	c.CornerRadius = r
	c.Parent = parent
end

local function magicColor(): Color3
	return require(script.Parent:WaitForChild("Elements")).Color(player, "Arcane")
end

-- The old on-screen mana bar: mana now lives only by the crosshair
local function hideOldManaGui(g: Instance)
	if g.Name == "ManaGui" and g:IsA("ScreenGui") then
		g.Enabled = false
		g:GetPropertyChangedSignal("Enabled"):Connect(function()
			if g.Enabled then
				g.Enabled = false
			end
		end)
	end
end

local function build()
	if gui then
		return
	end
	local playerGui = player:WaitForChild("PlayerGui")
	for _, g in ipairs(playerGui:GetChildren()) do
		hideOldManaGui(g)
	end
	playerGui.ChildAdded:Connect(hideOldManaGui)

	local g = Instance.new("ScreenGui")
	g.Name = "CursorHUD"
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = true
	g.DisplayOrder = 50
	g.Parent = playerGui
	gui = g

	-- Dot crosshair
	dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(6, 6)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BorderSizePixel = 0
	dot.ZIndex = 5
	dot.Parent = g
	corner(dot, UDim.new(1, 0))
	local dotStroke = Instance.new("UIStroke")
	dotStroke.Color = Color3.new(0, 0, 0)
	dotStroke.Thickness = 1
	dotStroke.Transparency = 0.3
	dotStroke.Parent = dot

	-- Mana: slim rounded vertical bar in your magic color
	manaBack = Instance.new("Frame")
	manaBack.AnchorPoint = Vector2.new(0, 0.5)
	manaBack.Size = UDim2.fromOffset(MANA_SIZE.X, MANA_SIZE.Y)
	manaBack.BackgroundColor3 = Color3.new(0, 0, 0)
	manaBack.BackgroundTransparency = 0.55
	manaBack.BorderSizePixel = 0
	manaBack.Parent = g
	corner(manaBack, UDim.new(1, 0))
	manaFill = Instance.new("Frame")
	manaFill.AnchorPoint = Vector2.new(0, 1)
	manaFill.Position = UDim2.fromScale(0, 1)
	manaFill.Size = UDim2.fromScale(1, 1)
	manaFill.BorderSizePixel = 0
	manaFill.Parent = manaBack
	corner(manaFill, UDim.new(1, 0))
	-- The exact amount, just right of the bar
	manaText = Instance.new("TextLabel")
	manaText.AnchorPoint = Vector2.new(0, 0.5)
	manaText.Position = UDim2.new(1, 6, 0.5, 0)
	manaText.Size = UDim2.fromOffset(44, 14)
	manaText.BackgroundTransparency = 1
	manaText.Font = Enum.Font.GothamMedium
	manaText.TextSize = 13
	manaText.TextXAlignment = Enum.TextXAlignment.Left
	manaText.TextColor3 = Color3.new(1, 1, 1)
	manaText.Text = ""
	manaText.Parent = manaBack
	manaGlow = Instance.new("UIStroke")
	manaGlow.Thickness = 2
	manaGlow.Transparency = 0.6
	manaGlow.LineJoinMode = Enum.LineJoinMode.Round
	manaGlow.Parent = manaText

	-- Charge: a row of square grey blocks
	chargeRow = Instance.new("Frame")
	chargeRow.AnchorPoint = Vector2.new(0.5, 0)
	chargeRow.Size = UDim2.fromOffset(CHARGE_BLOCKS * (BLOCK_W + BLOCK_GAP) - BLOCK_GAP, BLOCK_H)
	chargeRow.BackgroundTransparency = 1
	chargeRow.Visible = false
	chargeRow.Parent = g
	for i = 1, CHARGE_BLOCKS do
		local b = Instance.new("Frame")
		b.Position = UDim2.fromOffset((i - 1) * (BLOCK_W + BLOCK_GAP), 0)
		b.Size = UDim2.fromOffset(BLOCK_W, BLOCK_H)
		b.BorderSizePixel = 0
		b.BackgroundColor3 = BLOCK_EMPTY
		b.BackgroundTransparency = 0.2
		b.Parent = chargeRow
		local s = Instance.new("UIStroke")
		s.Color = BLOCK_ZONE_EDGE
		s.Thickness = 1
		s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		s.Enabled = false
		s.Parent = b
		blocks[i] = { Frame = b, Stroke = s }
	end

	-- Perfect-release ring
	ring = Instance.new("Frame")
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Size = UDim2.fromOffset(40, 40)
	ring.BackgroundTransparency = 1
	ring.Visible = false
	ring.Parent = g
	corner(ring, UDim.new(1, 0))
	ringStroke = Instance.new("UIStroke")
	ringStroke.Color = Color3.new(1, 1, 1)
	ringStroke.Thickness = 2
	ringStroke.Parent = ring

	RunService.RenderStepped:Connect(function()
		g.Enabled = not hidden
		if hidden then
			return -- whoever hid the HUD controls the pointer
		end
		-- Hide the system pointer; the dot replaces it
		UserInputService.MouseIconEnabled = false
		local mouse = UserInputService:GetMouseLocation()
		local character = player.Character
		dot.Position = UDim2.fromOffset(mouse.X, mouse.Y)

		-- Mana
		local equipped = character ~= nil and character:GetAttribute("StaffEquipped") == true
		local mana = player:GetAttribute("Mana")
		local max = player:GetAttribute("MaxMana")
		local show = (equipped or charge ~= nil) and typeof(mana) == "number"
		manaBack.Visible = show
		if show then
			local frac = math.clamp(mana / ((typeof(max) == "number" and max > 0) and max or 1000), 0, 1)
			shownMana += (frac - shownMana) * 0.25
			manaBack.Position = UDim2.fromOffset(mouse.X + MANA_OFFSET_X, mouse.Y)
			manaFill.Size = UDim2.fromScale(1, shownMana)
			manaText.Text = tostring(math.floor(mana))
			manaGlow.Color = magicColor():Lerp(Color3.new(1, 1, 1), 0.2)
			manaText.TextColor3 = mana < 15 and Color3.fromRGB(255, 120, 120) or Color3.new(1, 1, 1)
			-- Flashes red when a cast would overload you
			manaFill.BackgroundColor3 = mana < 15 and Color3.fromRGB(210, 50, 50):Lerp(magicColor(), (math.sin(os.clock() * 10) + 1) / 2)
				or magicColor()
		end

		-- Charge
		if charge then
			local t = os.clock() - charge.Start
			local filled = math.floor(math.clamp(t / charge.Total, 0, 1) * CHARGE_BLOCKS + 0.5)
			local inZone = t >= charge.From and t <= charge.To
			chargeRow.Visible = true
			chargeRow.Position = UDim2.fromOffset(mouse.X, mouse.Y + CHARGE_OFFSET_Y)
			for i, b in ipairs(blocks) do
				local blockStart = (i - 1) / CHARGE_BLOCKS * charge.Total
				local blockEnd = i / CHARGE_BLOCKS * charge.Total
				local zone = blockEnd > charge.From and blockStart < charge.To
				b.Stroke.Enabled = zone
				if i <= filled then
					b.Frame.BackgroundColor3 = (zone and inZone) and BLOCK_HIT or BLOCK_FILL
				else
					b.Frame.BackgroundColor3 = BLOCK_EMPTY
				end
			end
		else
			chargeRow.Visible = false
		end

		-- Telekinesis "release now" window
		local from = character and character:GetAttribute("PerfectFrom")
		local untilT = character and character:GetAttribute("PerfectUntil")
		local now = workspace:GetServerTimeNow()
		if typeof(from) == "number" and typeof(untilT) == "number" and now >= from and now <= untilT then
			local k = (now - from) / math.max(0.01, untilT - from)
			ring.Visible = true
			ring.Position = UDim2.fromOffset(mouse.X, mouse.Y)
			local size = 60 - k * 36
			ring.Size = UDim2.fromOffset(size, size)
			ringStroke.Transparency = k * 0.6
		else
			ring.Visible = false
		end
	end)
end

-- Starts the charge meter. `total` = seconds until it auto-releases; the
-- perfect window runs from `from` to `to` seconds.
function CursorHUD.StartCharge(total: number, from: number, to: number)
	build()
	charge = { Start = os.clock(), Total = total, From = from, To = to }
end

-- Stops the meter. Returns true if it was released inside the window.
function CursorHUD.StopCharge(): boolean
	if not charge then
		return false
	end
	local t = os.clock() - charge.Start
	local perfect = t >= charge.From and t <= charge.To
	charge = nil
	return perfect
end

-- Hides the whole HUD (and gives the normal pointer back), e.g. for the
-- staff inspect view.
function CursorHUD.SetHidden(on: boolean)
	hidden = on
end

function CursorHUD.Start()
	build()
end

return CursorHUD
