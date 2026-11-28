-- Beam clash: draws the two great beams pushing against each other and,
-- for the players in the clash, shows which key (1-4) to press.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")
local StarterGui = game:GetService("StarterGui")

local ClientFX = require(ReplicatedStorage:WaitForChild("ClientFX"))
local UITheme = require(ReplicatedStorage:WaitForChild("UITheme"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local fxEvent = ReplicatedStorage:WaitForChild("SpellFXEv")
local clashEvent = ReplicatedStorage:WaitForChild("ClashEv")

local player = Players.LocalPlayer

local LOOP_SOUND = "rbxassetid://133964855452065" -- "Laser Beam Loop V3"
local END_SOUND = "rbxassetid://9057675920" -- "Laser Explosion"

local KEY_LABEL = { One = "1", Two = "2", Three = "3", Four = "4" }

------------------------------------------------------------ key prompt UI
local gui = Instance.new("ScreenGui")
gui.Name = "ClashGui"
gui.ResetOnSpawn = false
gui.IgnoreGuiInset = true
gui.Enabled = false
gui.Parent = player:WaitForChild("PlayerGui")

-- The key sequence: type the keys left to right. The current one is big and
-- bright, finished ones fade out, upcoming ones are dim.
local SLOT_SIZE = 84
local SLOT_GAP = 14
local MAX_SLOTS = 4
local row = Instance.new("Frame")
row.AnchorPoint = Vector2.new(0.5, 0.5)
row.Position = UDim2.fromScale(0.5, 0.68)
row.Size = UDim2.fromOffset(MAX_SLOTS * SLOT_SIZE + (MAX_SLOTS - 1) * SLOT_GAP, SLOT_SIZE + 20)
row.BackgroundTransparency = 1
row.Parent = gui
local slots: { { Label: TextLabel, Stroke: UIStroke } } = {}
for i = 1, MAX_SLOTS do
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.new(0, (i - 1) * (SLOT_SIZE + SLOT_GAP) + SLOT_SIZE / 2, 0.5, 0)
	l.Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE)
	l.BackgroundColor3 = Color3.fromRGB(18, 14, 30)
	l.BackgroundTransparency = 0.1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Text = "1"
	l.Parent = row
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, 14)
	c.Parent = l
	local s = Instance.new("UIStroke")
	s.Thickness = 3
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = l
	slots[i] = { Label = l, Stroke = s }
end
local stroke = slots[1].Stroke -- tinted with your color below
local hint = Instance.new("TextLabel")
hint.AnchorPoint = Vector2.new(0.5, 0)
hint.Position = UDim2.new(0.5, 0, 0.68, 64)
hint.Size = UDim2.fromOffset(460, 30)
hint.BackgroundTransparency = 1
hint.Font = Enum.Font.GothamBold
hint.TextScaled = true
hint.TextColor3 = Color3.new(1, 1, 1)
hint.Text = "BEAM CLASH - type the keys in order!"
hint.Parent = gui
local hintStroke = UITheme.Glow(hint) -- recolored to your magic color below

-- Tug-of-war meter
local bar = Instance.new("Frame")
bar.AnchorPoint = Vector2.new(0.5, 0.5)
bar.Position = UDim2.fromScale(0.5, 0.58)
bar.Size = UDim2.fromOffset(420, 14)
bar.BackgroundColor3 = Color3.fromRGB(30, 26, 44)
bar.Parent = gui
local barCorner = Instance.new("UICorner")
barCorner.CornerRadius = UDim.new(1, 0)
barCorner.Parent = bar
local fill = Instance.new("Frame")
fill.Size = UDim2.fromScale(0.5, 1)
fill.BorderSizePixel = 0
fill.Parent = bar
local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(1, 0)
fillCorner.Parent = fill

-- Scores (you vs them) and a countdown above the bar
local function scoreLabel(anchorX: number, align: Enum.TextXAlignment): TextLabel
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(anchorX, 1)
	l.Position = UDim2.new(anchorX, 0, 0, -4)
	l.Size = UDim2.fromOffset(160, 30)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.TextXAlignment = align
	l.TextColor3 = Color3.new(1, 1, 1)
	l.Text = "0"
	l.Parent = bar
	UITheme.Glow(l, Color3.new(1, 1, 1), 0.7)
	return l
end
local myScoreLabel = scoreLabel(0, Enum.TextXAlignment.Left)
local theirScoreLabel = scoreLabel(1, Enum.TextXAlignment.Right)
local timerLabel = scoreLabel(0.5, Enum.TextXAlignment.Center)
timerLabel.Size = UDim2.fromOffset(80, 26)

-- "+1" / "MISS" pop next to the key
local function popText(text: string, color: Color3)
	local l = Instance.new("TextLabel")
	l.AnchorPoint = Vector2.new(0.5, 0.5)
	l.Position = UDim2.new(0.5, math.random(70, 110), 0.68, math.random(-30, 10))
	l.Size = UDim2.fromOffset(110, 36)
	l.BackgroundTransparency = 1
	l.Font = Enum.Font.GothamBlack
	l.TextScaled = true
	l.Text = text
	l.TextColor3 = color
	l.Parent = gui
	local s = UITheme.Glow(l, color)
	ClientFX.Tween(l, 0.5, { Position = l.Position - UDim2.fromOffset(0, 40), TextTransparency = 1 })
	ClientFX.Tween(s, 0.5, { Transparency = 1 })
	Debris:AddItem(l, 0.6)
end

local myClashId = nil
local mySeq: { string } = {}
local myIndex = 1
local myColor = Color3.new(1, 1, 1)
local mySide = 1 -- 1 if I'm A (pushing T up), -1 if I'm B
local timeLeft, timeAt = 0, 0

-- Note: Roblox's hotbar (Backpack) marks number keys as "game processed",
-- so we can't skip those here; only ignore keys typed into a text box.
UserInputService.InputBegan:Connect(function(input)
	if not myClashId or UserInputService:GetFocusedTextBox() then
		return
	end
	local name = input.KeyCode.Name
	if KEY_LABEL[name] then
		clashEvent:FireServer(myClashId, name)
		-- Press feedback
		local slot = slots[myIndex]
		if slot then
			slot.Label.Size = UDim2.fromOffset(SLOT_SIZE * 0.85, SLOT_SIZE * 0.85)
			ClientFX.Tween(slot.Label, 0.15, { Size = UDim2.fromOffset(SLOT_SIZE * 1.1, SLOT_SIZE * 1.1) })
		end
	end
end)

local function drawSequence()
	for i, slot in ipairs(slots) do
		local key = mySeq[i]
		slot.Label.Visible = key ~= nil
		slot.Label.Text = key and KEY_LABEL[key] or ""
		if i < myIndex then -- done
			slot.Label.BackgroundTransparency = 0.7
			slot.Label.TextTransparency = 0.7
			slot.Stroke.Color = Color3.fromRGB(120, 255, 150)
			slot.Stroke.Transparency = 0.6
			slot.Label.Size = UDim2.fromOffset(SLOT_SIZE * 0.8, SLOT_SIZE * 0.8)
		elseif i == myIndex then -- press this one
			slot.Label.BackgroundTransparency = 0.05
			slot.Label.TextTransparency = 0
			slot.Stroke.Color = myColor
			slot.Stroke.Transparency = 0
			slot.Label.Size = UDim2.fromOffset(SLOT_SIZE * 1.1, SLOT_SIZE * 1.1)
		else -- coming up
			slot.Label.BackgroundTransparency = 0.4
			slot.Label.TextTransparency = 0.45
			slot.Stroke.Color = myColor
			slot.Stroke.Transparency = 0.6
			slot.Label.Size = UDim2.fromOffset(SLOT_SIZE * 0.85, SLOT_SIZE * 0.85)
		end
	end
end

------------------------------------------------------------ beam visuals
type Side = { Character: Model, Color: Color3, Anchor: BasePart, Att: Attachment, Beams: { Beam } }
type Clash = {
	Id: number,
	A: Side,
	B: Side,
	T: number,
	Shown: number,
	Point: BasePart,
	PointAtt: Attachment,
	Orb: BasePart,
	Shell: BasePart,
	Sound: Sound,
	NextRing: number,
}
local clashes: { [number]: Clash } = {}

local function makeSide(character: Model, color: Color3, pointAtt: Attachment): Side
	local pal = ClientFX.Palette(color)
	local anchor = ClientFX.Part({ Transparency = 1 })
	anchor.Parent = ClientFX.Folder()
	local att = Instance.new("Attachment")
	att.Parent = anchor
	local beams = {}
	local function layer(width: number, c: ColorSequence, t: number, texture: string?, speed: number?)
		local b = Instance.new("Beam")
		b.Attachment0 = att
		b.Attachment1 = pointAtt
		b.Width0 = width * 0.8
		b.Width1 = width
		b.FaceCamera = true
		b.LightEmission = 1
		b.LightInfluence = 0
		b.Segments = 1
		b.Color = c
		b.Transparency = NumberSequence.new(t)
		if texture then
			b.Texture = texture
			b.TextureMode = Enum.TextureMode.Wrap
			b.TextureLength = 8
			b.TextureSpeed = speed or 10
		end
		b.Parent = anchor
		table.insert(beams, b)
	end
	layer(1.8, ColorSequence.new(Color3.new(1, 1, 1)), 0)
	layer(4, ColorSequence.new(pal.Core, color), 0.1)
	layer(8, ColorSequence.new(color, pal.Dark), 0.65)
	layer(6, ColorSequence.new(pal.Core, color), 0.15, "rbxasset://textures/particles/sparkles_main.dds", 16)
	layer(7, ColorSequence.new(color, pal.Core), 0.35, "rbxasset://textures/particles/fire_main.dds", 12)
	return { Character = character, Color = color, Anchor = anchor, Att = att, Beams = beams }
end

local function destroyClash(c: Clash)
	clashes[c.Id] = nil
	c.A.Anchor:Destroy()
	c.B.Anchor:Destroy()
	c.Point:Destroy()
	c.Sound:Stop()
	c.Sound:Destroy()
end

local function circlePoint(character: Model): Vector3?
	local p = StaffAnim.GetCirclePoint(character)
	if p then
		return p
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	return root and root.Position or nil
end

fxEvent.OnClientEvent:Connect(function(kind, ...)
	if kind == "ClashStart" then
		local id, charA, charB, colorA, colorB = ...
		if not charA or not charB then
			return
		end
		local point = ClientFX.Part({ Transparency = 1 })
		point.Parent = ClientFX.Folder()
		local pointAtt = Instance.new("Attachment")
		pointAtt.Parent = point
		-- The clash point: a blinding orb of colliding energy
		local orb = ClientFX.Part({ Shape = Enum.PartType.Ball, Color = Color3.new(1, 1, 1), Size = Vector3.one * 3 })
		orb.Parent = point
		local shell = ClientFX.Part({ Shape = Enum.PartType.Ball, Material = Enum.Material.ForceField, Color = colorA:Lerp(colorB, 0.5), Size = Vector3.one * 6 })
		shell.Parent = point
		local light = Instance.new("PointLight")
		light.Range = 30
		light.Brightness = 5
		light.Color = colorA:Lerp(colorB, 0.5)
		light.Parent = orb
		for _, col in ipairs({ colorA, colorB }) do
			ClientFX.Emitter(orb, {
				Enabled = true,
				Color = ColorSequence.new(Color3.new(1, 1, 1), col),
				LightEmission = 1,
				Rate = 70,
				Lifetime = NumberRange.new(0.2, 0.5),
				Speed = NumberRange.new(20, 45),
				SpreadAngle = Vector2.new(180, 180),
				Drag = 4,
				Orientation = Enum.ParticleOrientation.VelocityParallel,
				Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 0) }),
				Squash = NumberSequence.new(-2),
			}).Enabled = true
		end
		local snd = Instance.new("Sound")
		snd.SoundId = LOOP_SOUND
		snd.Looped = true
		snd.Volume = 0.6
		snd.PlaybackSpeed = 0.85
		ClientFX.ApplyRolloff(snd)
		snd.Parent = orb
		snd:Play()
		local clash: Clash = {
			Id = id,
			A = makeSide(charA, colorA, pointAtt),
			B = makeSide(charB, colorB, pointAtt),
			T = 0.5,
			Shown = 0.5,
			Point = point,
			PointAtt = pointAtt,
			Orb = orb,
			Shell = shell,
			Sound = snd,
			NextRing = 0,
		}
		clashes[id] = clash
		if charA == player.Character or charB == player.Character then
			myClashId = id
			mySide = (charA == player.Character) and 1 or -1
			gui.Enabled = true
			myScoreLabel.Text = "0"
			theirScoreLabel.Text = "0"
			myScoreLabel.TextColor3 = (mySide == 1) and colorA or colorB
			theirScoreLabel.TextColor3 = (mySide == 1) and colorB or colorA
			-- Hide the hotbar so 1-4 don't also equip tools during the clash
			pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
			end)
			fill.BackgroundColor3 = (mySide == 1) and colorA or colorB
			myColor = fill.BackgroundColor3
			stroke.Color = myColor
			hintStroke.Color = myColor:Lerp(Color3.new(1, 1, 1), 0.25)
			mySeq, myIndex = {}, 1 -- the first sequence arrives right after
			drawSequence()
		end
	elseif kind == "ClashUpdate" then
		local id, t, scoreA, scoreB, remaining, presser, correct = ...
		local c = clashes[id]
		if c then
			c.T = t
			-- A burst at the clash point on every press, in the presser's color
			if presser then
				local col = (presser == c.A.Character) and c.A.Color or c.B.Color
				ClientFX.Sparks(c.Point.Position, correct and col or Color3.fromRGB(90, 90, 90), correct and 10 or 4, 28)
				if correct then
					ClientFX.Ring(CFrame.lookAt(c.Point.Position, c.B.Anchor.Position), col, 6, 0.2)
				end
			end
		end
		if id == myClashId then
			local mine = (mySide == 1) and scoreA or scoreB
			local theirs = (mySide == 1) and scoreB or scoreA
			myScoreLabel.Text = tostring(math.floor(mine + 0.5))
			theirScoreLabel.Text = tostring(math.floor(theirs + 0.5))
			-- Mana is your stamina in a clash
			local mana = player:GetAttribute("Mana")
			if typeof(mana) == "number" and mana < 3 then
				hint.Text = "OUT OF MANA - your pushes are weak!"
				hint.TextColor3 = Color3.fromRGB(255, 110, 110)
			else
				hint.Text = "BEAM CLASH - type the keys in order!"
				hint.TextColor3 = Color3.new(1, 1, 1)
			end
			if remaining then
				timeLeft, timeAt = remaining, os.clock()
			end
			if presser == player.Character then
				if correct then
					popText("+1", Color3.fromRGB(120, 255, 150))
				else
					popText("MISS", Color3.fromRGB(255, 90, 90))
				end
			end
		end
	elseif kind == "ClashPrompt" then
		local id, seq, index = ...
		if id == myClashId and typeof(seq) == "table" then
			local fresh = index == 1 and seq ~= mySeq
			mySeq, myIndex = seq, index or 1
			drawSequence()
			if fresh then
				row.Rotation = math.random(-5, 5)
				ClientFX.Tween(row, 0.12, { Rotation = 0 })
			end
		end
	elseif kind == "ClashEnd" then
		local id, winnerChar, loserChar, winnerColor = ...
		local c = clashes[id]
		if id == myClashId then
			myClashId = nil
			gui.Enabled = false
			pcall(function()
				StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, true)
			end)
		end
		if not c then
			return
		end
		-- The winning beam punches through to the loser
		local hitPos = c.Point.Position
		if loserChar then
			local lp = circlePoint(loserChar)
			if lp then
				hitPos = lp
			end
		end
		local color = winnerColor or Color3.new(1, 1, 1)
		ClientFX.Flash(c.Point.Position, color, 14, 0.45)
		ClientFX.Ring(CFrame.lookAt(c.Point.Position, hitPos), color, 18, 0.5)
		ClientFX.Flash(hitPos, color, 12, 0.45)
		ClientFX.Ring(CFrame.lookAt(hitPos, hitPos + Vector3.yAxis), color, 16, 0.5)
		ClientFX.Sparks(hitPos, color, 40, 30)
		ClientFX.Puff(hitPos, color, 10, 1.6)
		ClientFX.PlayTemplate("LightningImpact", CFrame.new(hitPos), 0.3, nil, color)
		if loserChar then
			ClientFX.HitHighlight(loserChar, color)
		end
		ClientFX.Sound(END_SOUND, hitPos, 0.8, 0.8)
		StaffAnim.AddShake(1)
		destroyClash(c)
	end
end)

RunService.PreSimulation:Connect(function(dt)
	local now = os.clock()
	for id, c in pairs(clashes) do
		local pa = c.A.Character.Parent and circlePoint(c.A.Character)
		local pb = c.B.Character.Parent and circlePoint(c.B.Character)
		if not pa or not pb then
			destroyClash(c)
			continue
		end
		c.Shown += (c.T - c.Shown) * math.min(1, 10 * dt)
		local point = pa:Lerp(pb, c.Shown)
		local wobble = Vector3.new(math.noise(now * 6, 1), math.noise(now * 6, 2), math.noise(now * 6, 3)) * 0.5
		c.Point.CFrame = CFrame.new(point + wobble)
		c.Orb.CFrame = c.Point.CFrame
		c.Shell.CFrame = c.Point.CFrame
		local pulse = 1 + math.sin(now * 25) * 0.15
		c.Orb.Size = Vector3.one * 3 * pulse
		c.Shell.Size = Vector3.one * 6.5 * (2 - pulse)
		c.A.Anchor.CFrame = CFrame.lookAt(pa, point)
		c.B.Anchor.CFrame = CFrame.lookAt(pb, point)
		-- Beams flicker in width
		for _, side in ipairs({ c.A, c.B }) do
			local f = 1 + math.noise(now * 12, side == c.A and 5 or 9) * 0.25
			for i, b in ipairs(side.Beams) do
				local base = ({ 1.8, 4, 8, 6, 7 })[i]
				b.Width1 = base * f
				b.Width0 = base * 0.8 * f
			end
		end
		-- Shockwaves off the clash point
		if now >= c.NextRing then
			c.NextRing = now + 0.22
			local axis = (pb - pa).Unit
			ClientFX.Ring(CFrame.lookAt(point, point + axis), c.A.Color:Lerp(c.B.Color, c.Shown), 9, 0.3)
			ClientFX.Sparks(point, (math.random() < 0.5) and c.A.Color or c.B.Color, 8, 30)
		end
		-- Local player: meter and rumble
		if id == myClashId then
			local mine = (mySide == 1) and c.Shown or (1 - c.Shown)
			fill.Size = UDim2.fromScale(math.clamp(mine, 0, 1), 1)
			timerLabel.Text = string.format("%.1f", math.max(0, timeLeft - (now - timeAt)))
			StaffAnim.AddShake(0.35)
		end
	end
end)
