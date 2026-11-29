-- Beginner tutorial (optional). New players are offered it once; anyone can
-- open it again with the "Guide" button or H.
--
-- Each step explains one thing and gives a small goal ("Press G to take out
-- your staff"). The goal ticks off by itself when you do it, then the guide
-- moves on. Back / Skip let you move freely, and X closes it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local TextService = game:GetService("TextService")

local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local tutorialEvent = ReplicatedStorage:WaitForChild("TutorialEv")
local fxEvent = ReplicatedStorage:WaitForChild("SpellFXEv")
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))

local player = Players.LocalPlayer
local C = UITheme.Colors

------------------------------------------------------------ goal helpers
local function character(): Model?
	return player.Character
end
local function root(): BasePart?
	local c = character()
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end
-- True once the character starts the staff move `base` (or its flying version)
local function moveStarted(base: string): () -> boolean
	return function()
		local c = character()
		local m = c and c:GetAttribute("StaffMove")
		return m == base or m == "Fly" .. base
	end
end
local function attrTrue(name: string): () -> boolean
	return function()
		local c = character()
		local v = c and c:GetAttribute(name)
		return v ~= nil and v ~= false
	end
end

-- Keys pressed / released since the step began
local pressed: { [Enum.KeyCode]: boolean } = {}
local released: { [Enum.KeyCode]: boolean } = {}
local sawText: { [string]: boolean } = {}

-- Steps with a Spell only show if that spell is in your loadout; "%KEY%" in
-- their text becomes the key it's on.
type Step = { Title: string, Body: string, Goal: string?, Done: (() -> boolean)?, Key: Enum.KeyCode?, Release: boolean?, Text: string?, Creator: boolean?, Lair: boolean?, Spell: string? }
local STEPS: { Step } = {
	{
		Title = "Welcome, apprentice",
		Body = "This short guide teaches you to cast. Each page has a small goal that ticks off by itself. Use Skip to move on, or close it any time and reopen it with Guide (H).",
	},
	{
		Title = "Your staff",
		Body = "Spells only work while your staff is in your hand.",
		Goal = "Press G to take out your staff",
		Done = attrTrue("StaffEquipped"),
	},
	{
		Title = "Magic bolt",
		Body = "Hold %KEY% to charge a bolt of fire in a rune circle, then let go to fire it at the dot.",
		Goal = "Hold %KEY%, then let go",
		Done = moveStarted("Fireball"),
		Spell = "Bolt",
	},
	{
		Title = "Perfect release",
		Body = "While charging, a row of grey blocks appears under the dot. Let go while the fill is inside the outlined blocks: the bolt flies faster, hits harder and gives you mana back.",
		Goal = "Land a PERFECT release",
		Text = "PERFECT",
		Spell = "Bolt",
	},
	{
		Title = "Barrage",
		Body = "Keep holding %KEY% after your bolt flies. Circles open around you and keep firing until you let go or run low on mana.",
		Goal = "Hold %KEY% for a barrage",
		Done = moveStarted("Barrage"),
		Spell = "Bolt",
	},
	{
		Title = "Zoltraak",
		Body = "Tap %KEY% for Zoltraak, a piercing line of lightning. Hold it instead to fire a volley of beams. Two volleys aimed at each other start a beam clash: type the keys shown, in order.",
		Goal = "Tap %KEY%",
		Done = moveStarted("Zoltraak"),
		Spell = "Zoltraak",
	},
	{
		Title = "Spirits",
		Body = "Press %KEY% to swipe your staff and release water spirits that circle you and dive at nearby enemies. Their touch soaks the target.",
		Goal = "Press %KEY%",
		Done = moveStarted("Summon"),
		Spell = "Spirits",
	},
	{
		Title = "Shield and parry",
		Body = "Hold T to raise a wall of hexagons. Raise it just before a bolt hits to PARRY it straight back at the caster. Holding it up drains more mana the longer you hold it.",
		Goal = "Hold T",
		Done = attrTrue("ShieldUp"),
	},
	{
		Title = "Dodge",
		Body = "Press C to dash the way you are moving. For a split second nothing can hurt you, and dodging a hit gives mana back.",
		Goal = "Press C",
		Key = Enum.KeyCode.C,
	},
	{
		Title = "Telekinesis",
		Body = "Hold %KEY% to tear chunks out of the ground (or water), let go to hurl them. When the last one rises, a ring flashes around the dot: let go right then for a perfect throw.",
		Goal = "Hold %KEY%",
		Done = moveStarted("TKHold"),
		Spell = "Telekinesis",
	},
	{
		Title = "Ice Spears",
		Body = "Press %KEY%: a wave of ice crystals bursts out of the ground and races along it to your target, growing as it goes and ending in a great spire. Ice on a soaked target FREEZES it.",
		Goal = "Press %KEY%",
		Done = moveStarted("GroundSlam"),
		Spell = "IceSpears",
	},
	{
		Title = "Cutting Magic",
		Body = "Hold %KEY% to picture the cut - a faint line shows its reach, growing the longer you focus. Let go to slice through everything along it, walls and shields included.",
		Goal = "Hold %KEY%, then let go",
		Done = moveStarted("Summon"),
		Spell = "Cutting",
	},
	{
		Title = "Steel Petals",
		Body = "Tap %KEY% with a target in sight: petals fly at them, turn to steel and swarm them. Hold %KEY% instead to gather a spinning storm of petals - the longer you hold, the bigger it grows - and let go to blast it as slicing blades.",
		Goal = "Use %KEY% near an enemy",
		Done = function()
			local c = character()
			local m = c and c:GetAttribute("StaffMove")
			return m == "StaffSpin" or m == "FlyStaffSpin" or m == "Summon" or m == "FlySummon"
		end,
		Spell = "SteelPetals",
	},
	{
		Title = "Blood Tendrils",
		Body = "Hold %KEY% to raise three tendrils of your own blood. Every few seconds they strike together, seize the nearest enemy and pin them to a wall - or the ground - for a moment. They also catch attacks aimed at you, and cost mana and a little health while held.",
		Goal = "Hold %KEY%",
		Done = moveStarted("BloodHold"),
		Spell = "BloodTendrils",
	},
	{
		Title = "Your spellbook",
		Body = "You carry 5 spells at a time on E, R, Q, X and T, plus your shield on F. Open the Spellbook (K) to swap spells and choose which key each one sits on.",
		Goal = "Press K to open the Spellbook",
		Key = Enum.KeyCode.K,
	},
	{
		Title = "Lock-on",
		Body = "Press Z (or middle mouse) to lock onto the enemy nearest the dot. Locked bolts always home in but hit softer. Aim yourself and direct hits deal extra damage. The lock breaks if they get out of sight.",
		Goal = "Press Z",
		Key = Enum.KeyCode.Z,
	},
	{
		Title = "Flight",
		Body = "Press F to ride your staff. Casting from the air costs more mana and a heavy hit knocks you off, but spells cast from high ground reach further.",
		Goal = "Press Ctrl to fly",
		Done = function()
			local c = character()
			return c ~= nil and c:GetAttribute("IsFlying") == true
		end,
	},
	{
		Title = "Mana",
		Body = "The bar and number beside the dot are your mana. It slowly refills, and hits, parries, dodges and perfect casts give some back. Casting with too little burns your health instead: an OVERLOAD that stuns you.",
	},
	{
		Title = "Combos",
		Body = "Spirits soak a target, then Zoltraak ELECTROCUTES it. A bolt sets it burning, then thrown rocks make it MOLTEN. Cast Zoltraak while your barrage circles are open to AMPLIFY it.",
	},
	{
		Title = "Earth Golem",
		Body = "Your exclusive spell. Press %KEY% to point at the ground and raise a golem made of whatever you're standing on. It fights at your side.",
		Goal = "Press %KEY%",
		Done = moveStarted("GolemSummon"),
		Creator = true,
		Spell = "Golem",
	},
	{
		Title = "The Mirror Lair",
		Body = "Beyond the forest rises a mountain. Inside its cave stands a mirror shrine: step inside to face echoes of your friends, then your own reflection. Follow the marker.",
		Goal = "Reach the Mirror Lair",
		Lair = true,
		Done = function()
			local lair = workspace:GetAttribute("LairPosition")
			local r = root()
			return typeof(lair) == "Vector3" and r ~= nil and (r.Position - lair).Magnitude < 45
		end,
	},
	{
		Title = "Explore",
		Body = "The land is bigger than the forest: look for old ruins, and a strange boulder in a field of stones. Some say it isn't a boulder at all. Bring friends.",
	},
	{
		Title = "You're ready",
		Body = "That's everything. Open this guide again any time with the Guide button or H. Good luck, mage.",
	},
}

------------------------------------------------------------ UI
local gui = Instance.new("ScreenGui")
gui.Name = "TutorialGui"
gui.ResetOnSpawn = false
gui.DisplayOrder = 30
gui.Parent = player:WaitForChild("PlayerGui")

local function label(parent: Instance, size: UDim2, pos: UDim2, textSize: number, title: boolean?): TextLabel
	local l = Instance.new("TextLabel")
	l.BackgroundTransparency = 1
	l.Size = size
	l.Position = pos
	l.TextSize = textSize
	l.TextWrapped = true
	l.TextXAlignment = Enum.TextXAlignment.Left
	l.TextYAlignment = Enum.TextYAlignment.Top
	l.Parent = parent
	UITheme.Text(l, title)
	return l
end
local function button(parent: Instance, text: string, size: UDim2, pos: UDim2): TextButton
	local b = Instance.new("TextButton")
	b.AutoButtonColor = false
	b.Size = size
	b.Position = pos
	b.TextSize = 16
	b.Text = text
	b.Parent = parent
	UITheme.Panel(b)
	UITheme.Text(b)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = b
	b.MouseEnter:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0 }):Play()
	end)
	b.MouseLeave:Connect(function()
		TweenService:Create(b, TweenInfo.new(0.12), { BackgroundTransparency = 0.08 }):Play()
	end)
	return b
end

-- Guide button (left of Inspect)
local guideButton = button(gui, "Guide  [H]", UDim2.fromOffset(110, 46), UDim2.new(1, -330, 1, -20))
guideButton.AnchorPoint = Vector2.new(1, 1)

-- The guide panel, at the left of the screen
local panel = Instance.new("Frame")
panel.AnchorPoint = Vector2.new(0, 0.5)
panel.Position = UDim2.new(0, 20, 0.5, 0)
panel.Size = UDim2.fromOffset(360, 250)
panel.Visible = false
panel.Parent = gui
UITheme.Panel(panel)
local panelCorner = Instance.new("UICorner")
panelCorner.CornerRadius = UDim.new(0, 8)
panelCorner.Parent = panel

local stepLabel = label(panel, UDim2.new(1, -60, 0, 16), UDim2.fromOffset(16, 12), 14)
stepLabel.TextColor3 = C.ParchmentDark
local titleLabel = label(panel, UDim2.new(1, -32, 0, 34), UDim2.fromOffset(16, 30), 28, true)
titleLabel.TextColor3 = C.GoldBright
local bodyLabel = label(panel, UDim2.new(1, -32, 0, 104), UDim2.fromOffset(16, 70), 17)
local goalLabel = label(panel, UDim2.new(1, -32, 0, 22), UDim2.new(0, 16, 1, -86), 18, true)
local closeButton = button(panel, "X", UDim2.fromOffset(28, 28), UDim2.new(1, -38, 0, 10))
local backButton = button(panel, "Back", UDim2.fromOffset(90, 34), UDim2.new(0, 16, 1, -48))
local nextButton = button(panel, "Next", UDim2.fromOffset(110, 34), UDim2.new(1, -126, 1, -48))

-- First-visit offer
local offer = Instance.new("Frame")
offer.AnchorPoint = Vector2.new(0.5, 0)
offer.Position = UDim2.new(0.5, 0, 0, 90)
offer.Size = UDim2.fromOffset(420, 120)
offer.Visible = false
offer.Parent = gui
UITheme.Panel(offer)
local offerCorner = Instance.new("UICorner")
offerCorner.CornerRadius = UDim.new(0, 8)
offerCorner.Parent = offer
local offerTitle = label(offer, UDim2.new(1, -32, 0, 30), UDim2.fromOffset(16, 10), 26, true)
offerTitle.Text = "New to magic?"
offerTitle.TextColor3 = C.GoldBright
local offerBody = label(offer, UDim2.new(1, -32, 0, 22), UDim2.fromOffset(16, 42), 16)
offerBody.Text = "Take a short tutorial. You can open it any time with Guide (H)."
local startButton = button(offer, "Start tutorial", UDim2.fromOffset(170, 32), UDim2.new(0, 16, 1, -44))
local laterButton = button(offer, "Not now", UDim2.fromOffset(120, 32), UDim2.new(1, -136, 1, -44))

-- World marker for the lair step
local marker = Instance.new("BillboardGui")
marker.Size = UDim2.fromOffset(200, 50)
marker.AlwaysOnTop = true
marker.LightInfluence = 0
marker.Enabled = false
marker.Parent = gui
local markerText = Instance.new("TextLabel")
markerText.BackgroundTransparency = 1
markerText.Size = UDim2.fromScale(1, 1)
markerText.TextSize = 22
markerText.Parent = marker
UITheme.Text(markerText, true)
markerText.TextColor3 = C.GoldBright
local markerAnchor = Instance.new("Part")
markerAnchor.Anchored = true
markerAnchor.CanCollide = false
markerAnchor.CanQuery = false
markerAnchor.CanTouch = false
markerAnchor.Transparency = 1
markerAnchor.Size = Vector3.one * 0.2

------------------------------------------------------------ flow
local steps: { Step } = {}
local index = 1
local open = false
local stepDone = false
local advanceToken = 0

local function rebuildSteps()
	table.clear(steps)
	for _, s in ipairs(STEPS) do
		local creatorOk = not s.Creator or player:GetAttribute("ExclusiveSpells") == true
		local spellOk = not s.Spell or Loadout.KeyFor(player, s.Spell) ~= nil
		if creatorOk and spellOk then
			table.insert(steps, s)
		end
	end
end

local function markSeen()
	if player:GetAttribute("TutorialSeen") ~= true then
		tutorialEvent:FireServer("Seen")
	end
end

local function show(i: number)
	index = math.clamp(i, 1, #steps)
	local s = steps[index]
	table.clear(pressed)
	table.clear(released)
	table.clear(sawText)
	stepDone = false
	advanceToken += 1
	local keyName = s.Spell and Loadout.KeyNameFor(player, s.Spell) or "?"
	local function fill(str: string): string
		return (str:gsub("%%KEY%%", keyName))
	end
	stepLabel.Text = string.format("Guide  ·  %d / %d", index, #steps)
	titleLabel.Text = s.Title
	bodyLabel.Text = fill(s.Body)
	goalLabel.Visible = s.Goal ~= nil
	goalLabel.Text = s.Goal and ("Goal: " .. fill(s.Goal)) or ""
	goalLabel.TextColor3 = C.Parchment
	backButton.Visible = index > 1
	nextButton.Text = index == #steps and "Finish" or (s.Goal and "Skip" or "Next")
	UITheme.Glow(goalLabel)
	-- Fit the panel to the text
	local bounds = TextService:GetTextSize(bodyLabel.Text, bodyLabel.TextSize, bodyLabel.Font, Vector2.new(328, 1000))
	local height = math.max(60, bounds.Y + 8)
	bodyLabel.Size = UDim2.new(1, -32, 0, height)
	panel.Size = UDim2.fromOffset(360, 70 + height + (s.Goal and 34 or 0) + 60)
	if s.Lair then
		local lair = workspace:GetAttribute("LairPosition")
		if typeof(lair) == "Vector3" then
			markerAnchor.Position = lair + Vector3.new(0, 14, 0)
			markerAnchor.Parent = workspace
			marker.Adornee = markerAnchor
			marker.Enabled = true
		end
	else
		marker.Enabled = false
	end
end

local function openGuide()
	rebuildSteps()
	offer.Visible = false
	panel.Visible = true
	open = true
	markSeen()
	show(index > #steps and 1 or index)
end

local function closeGuide()
	open = false
	panel.Visible = false
	marker.Enabled = false
	markerAnchor.Parent = nil
end

local function goNext()
	if index >= #steps then
		closeGuide()
		index = 1
	else
		show(index + 1)
	end
end

nextButton.MouseButton1Click:Connect(goNext)
backButton.MouseButton1Click:Connect(function()
	show(index - 1)
end)
closeButton.MouseButton1Click:Connect(closeGuide)
guideButton.MouseButton1Click:Connect(function()
	if open then
		closeGuide()
	else
		openGuide()
	end
end)
startButton.MouseButton1Click:Connect(function()
	index = 1
	openGuide()
end)
laterButton.MouseButton1Click:Connect(function()
	offer.Visible = false
	markSeen()
end)

UserInputService.InputBegan:Connect(function(input, gameProcessed)
	if gameProcessed then
		return
	end
	if input.KeyCode == Enum.KeyCode.H then
		if open then
			closeGuide()
		else
			openGuide()
		end
		return
	end
	pressed[input.KeyCode] = true
end)
UserInputService.InputEnded:Connect(function(input)
	if pressed[input.KeyCode] then
		released[input.KeyCode] = true
	end
end)
fxEvent.OnClientEvent:Connect(function(kind, pos, text)
	if kind == "CombatText" and typeof(pos) == "Vector3" and typeof(text) == "string" then
		local r = root()
		if r and (r.Position - pos).Magnitude < 20 then
			sawText[text] = true
		end
	end
end)

-- Tick goals off as they happen
RunService.Heartbeat:Connect(function()
	if not open or stepDone then
		if open and marker.Enabled then
			local r = root()
			if r then
				markerText.Text = string.format("Mirror Lair  ·  %d studs", math.floor((r.Position - markerAnchor.Position).Magnitude))
			end
		end
		return
	end
	local s = steps[index]
	if not s or not s.Goal then
		return
	end
	local done = false
	if s.Key then
		done = (s.Release and released[s.Key] or pressed[s.Key]) == true
	elseif s.Text then
		done = sawText[s.Text] == true
	elseif s.Done then
		done = s.Done()
	end
	if marker.Enabled then
		local r = root()
		if r then
			markerText.Text = string.format("Mirror Lair  ·  %d studs", math.floor((r.Position - markerAnchor.Position).Magnitude))
		end
	end
	if done then
		stepDone = true
		goalLabel.Text = "Done: " .. (s.Goal:gsub("%%KEY%%", (s.Spell and Loadout.KeyNameFor(player, s.Spell)) or "?"))
		goalLabel.TextColor3 = C.Moss:Lerp(Color3.new(1, 1, 1), 0.35)
		UITheme.Glow(goalLabel, C.Moss)
		nextButton.Text = index == #steps and "Finish" or "Next"
		local token = advanceToken
		task.delay(1.4, function()
			if open and token == advanceToken then
				goNext()
			end
		end)
	end
end)

-- Offer it on a first visit
task.spawn(function()
	local t0 = os.clock()
	while player:GetAttribute("TutorialSeen") == nil and os.clock() - t0 < 8 do
		task.wait(0.25)
	end
	task.wait(2)
	if player:GetAttribute("TutorialSeen") ~= true and not open then
		offer.Visible = true
	end
end)
