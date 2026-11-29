-- Spellbook (K, or the "Spells" button): choose up to 5 spells to carry.
-- The shield (F) is always available on top of these.
--
-- Click a spell to put it in the next free slot; click it again (or click
-- its slot) to take it out. Slot keys: E, R, Q, X, T.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))
local loadoutEvent = ReplicatedStorage:WaitForChild("LoadoutEv")

local player = Players.LocalPlayer
local C = UITheme.Colors

local gui = Instance.new("ScreenGui")
gui.Name = "SpellbookGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 25
gui.Parent = player:WaitForChild("PlayerGui")

local function corner(o: Instance, r: number)
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, r)
	c.Parent = o
end
local function hover(b: GuiButton)
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0.08 }):Play()
	end)
end
local function text(parent: Instance, s: string, size: UDim2, pos: UDim2, textSize: number, title: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.TextSize = textSize
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.Text = s
	l.Parent = parent
	UITheme.Text(l, title)
	return l
end

-- Button above Guide
local openBtn = Instance.new("TextButton")
openBtn.AnchorPoint = Vector2.new(1, 1)
openBtn.Position = UDim2.new(1, -330, 1, -76)
openBtn.Size = UDim2.fromOffset(110, 40)
openBtn.AutoButtonColor = false
openBtn.TextSize = 15
openBtn.Text = "Spells  [K]"
openBtn.Parent = gui
UITheme.Panel(openBtn)
UITheme.Text(openBtn)
corner(openBtn, 6)
hover(openBtn)

local window = Instance.new("Frame")
window.AnchorPoint = Vector2.new(0.5, 0.5)
window.Position = UDim2.fromScale(0.5, 0.5)
window.Size = UDim2.fromOffset(640, 470)
window.Visible = false
window.Parent = gui
UITheme.Panel(window)
corner(window, 8)

local title = text(window, "Spellbook", UDim2.new(1, -40, 0, 34), UDim2.fromOffset(18, 10), 30, true)
title.TextColor3 = C.GoldBright
text(window, "Carry up to 5 spells. Your shield (F) is always with you.", UDim2.new(1, -40, 0, 20), UDim2.fromOffset(18, 46), 16)
local closeBtn = Instance.new("TextButton")
closeBtn.Size = UDim2.fromOffset(30, 30)
closeBtn.Position = UDim2.new(1, -42, 0, 12)
closeBtn.Text = "X"
closeBtn.TextSize = 16
closeBtn.AutoButtonColor = false
closeBtn.Parent = window
UITheme.Panel(closeBtn)
UITheme.Text(closeBtn)
corner(closeBtn, 6)

-- The five slots
local slotRow = Instance.new("Frame")
slotRow.BackgroundTransparency = 1
slotRow.Position = UDim2.fromOffset(18, 76)
slotRow.Size = UDim2.new(1, -36, 0, 58)
slotRow.Parent = window
local slotLayout = Instance.new("UIListLayout")
slotLayout.FillDirection = Enum.FillDirection.Horizontal
slotLayout.Padding = UDim.new(0, 8)
slotLayout.Parent = slotRow
local slots = {}
for i = 1, Loadout.MAX do
	local b = Instance.new("TextButton")
	b.Size = UDim2.fromOffset(113, 58)
	b.AutoButtonColor = false
	b.Text = ""
	b.Parent = slotRow
	UITheme.Panel(b)
	corner(b, 6)
	hover(b)
	local key = text(b, Loadout.KEY_NAMES[i], UDim2.fromOffset(24, 22), UDim2.fromOffset(8, 4), 20, true)
	key.TextColor3 = C.GoldBright
	local name = text(b, "", UDim2.new(1, -12, 0, 30), UDim2.fromOffset(8, 26), 15)
	local bar = Instance.new("Frame")
	bar.BorderSizePixel = 0
	bar.Size = UDim2.new(1, -16, 0, 3)
	bar.Position = UDim2.new(0, 8, 1, -6)
	bar.Parent = b
	slots[i] = { Button = b, Name = name, Bar = bar }
end
local shieldNote = text(window, "", UDim2.new(1, -36, 0, 18), UDim2.fromOffset(18, 140), 14)
shieldNote.Text = "+ Shield [F]    Dodge [C]    Fly [Ctrl]    Lock-on [Z]"
shieldNote.TextColor3 = C.ParchmentDark

-- All spells
local list = Instance.new("ScrollingFrame")
list.BackgroundTransparency = 1
list.BorderSizePixel = 0
list.Position = UDim2.fromOffset(18, 166)
list.Size = UDim2.new(1, -36, 1, -184)
list.ScrollBarThickness = 6
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.Parent = window
local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromOffset(292, 84)
grid.CellPadding = UDim2.fromOffset(10, 10)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = list

local cards = {}
for order, spell in ipairs(Loadout.Spells) do
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.Text = ""
	b.LayoutOrder = order
	b.Parent = list
	UITheme.Panel(b)
	corner(b, 6)
	hover(b)
	local swatch = Instance.new("Frame")
	swatch.BorderSizePixel = 0
	swatch.Size = UDim2.fromOffset(6, 68)
	swatch.Position = UDim2.fromOffset(8, 8)
	swatch.BackgroundColor3 = Elements.Colors[spell.Element] or Elements.Colors.Arcane
	swatch.Parent = b
	corner(swatch, 3)
	local name = text(b, spell.Name, UDim2.new(1, -70, 0, 22), UDim2.fromOffset(22, 6), 20, true)
	local element = text(b, spell.Element, UDim2.fromOffset(80, 16), UDim2.new(1, -90, 0, 9), 13)
	element.TextXAlignment = Enum.TextXAlignment.Right
	element.TextColor3 = Elements.Colors[spell.Element] or C.Parchment
	text(b, spell.Desc, UDim2.new(1, -32, 0, 46), UDim2.fromOffset(22, 32), 14)
	local badge = text(b, "", UDim2.fromOffset(40, 22), UDim2.new(1, -46, 1, -28), 20, true)
	badge.TextXAlignment = Enum.TextXAlignment.Right
	badge.TextColor3 = C.GoldBright
	cards[spell.Id] = { Button = b, Badge = badge, Name = name, Spell = spell }
end

------------------------------------------------------------ state
local function current(): { string }
	return Loadout.Get(player)
end

local function save(newList: { string })
	-- Show it right away; the server confirms
	player:SetAttribute("Loadout", Loadout.Encode(newList))
	loadoutEvent:FireServer(newList)
end

local function refresh()
	local chosen = current()
	for i, s in ipairs(slots) do
		local id = chosen[i]
		local spell = id and Loadout.ById[id]
		s.Name.Text = spell and spell.Name or "(empty)"
		s.Name.TextColor3 = spell and C.Parchment or C.ParchmentDark
		s.Bar.BackgroundColor3 = spell and (Elements.Colors[spell.Element] or C.Gold) or C.WoodDark
	end
	for id, card in pairs(cards) do
		local allowed = not card.Spell.Exclusive or player:GetAttribute("ExclusiveSpells") == true
		card.Button.Visible = allowed
		local slot = table.find(chosen, id)
		card.Badge.Text = slot and Loadout.KEY_NAMES[slot] or ""
		local stroke = card.Button:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Thickness = slot and 3 or 1
			stroke.Color = slot and C.GoldBright or C.Gold
		end
		card.Name.TextColor3 = slot and C.GoldBright or C.Parchment
	end
end

for id, card in pairs(cards) do
	card.Button.MouseButton1Click:Connect(function()
		local chosen = current()
		local at = table.find(chosen, id)
		if at then
			table.remove(chosen, at)
		elseif #chosen < Loadout.MAX then
			table.insert(chosen, id)
		else
			-- Full: flash the slots
			for _, s in ipairs(slots) do
				local st = s.Button:FindFirstChildOfClass("UIStroke")
				if st then
					st.Color = C.Blood
					task.delay(0.4, refresh)
				end
			end
			return
		end
		save(chosen)
	end)
end
for i, s in ipairs(slots) do
	s.Button.MouseButton1Click:Connect(function()
		local chosen = current()
		if chosen[i] then
			table.remove(chosen, i)
			save(chosen)
		end
	end)
end

local function toggle()
	window.Visible = not window.Visible
	refresh()
end
openBtn.MouseButton1Click:Connect(toggle)
closeBtn.MouseButton1Click:Connect(toggle)
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if not gameProcessed and input.KeyCode == Enum.KeyCode.K then
		toggle()
	end
end)
player:GetAttributeChangedSignal("Loadout"):Connect(refresh)
player:GetAttributeChangedSignal("ExclusiveSpells"):Connect(refresh)
refresh()
