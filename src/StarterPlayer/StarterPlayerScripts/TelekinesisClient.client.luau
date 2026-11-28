-- Telekinesis (hold X, release to throw) - input plus local rock visuals.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")

local ClientFX = require(ReplicatedStorage:WaitForChild("ClientFX"))
local TKShape = require(ReplicatedStorage:WaitForChild("TelekinesisShape"))
local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local tkEvent = ReplicatedStorage:WaitForChild("TelekinesisEv")
local fxEvent = ReplicatedStorage:WaitForChild("SpellFXEv")

local player = Players.LocalPlayer

local SOUNDS = {
	Rip = { "rbxassetid://2101148", 0.25, 1.6, 0.5 }, -- "Boom" from the place, pitched up
	Throw = { "rbxassetid://9120769331", 0.5, 1.4, 1 }, -- "Wind Whoosh Sonic Boom"
	Hit = { "rbxassetid://5540424854", 0.3, 0.9, 0.6 }, -- vfx pack impact
}
local lastSound = {}
local function sound(kind: string, pos: Vector3, mine: boolean?)
	local now = os.clock()
	if now - (lastSound[kind] or 0) < 0.1 then
		return
	end
	lastSound[kind] = now
	local s = SOUNDS[kind]
	ClientFX.Sound(s[1], pos, s[2], s[3], s[4], mine)
end

------------------------------------------------------------ input
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local holding = false
local heldKey: Enum.KeyCode? = nil
UserInputService.InputBegan:Connect(function(input, gameProcessed)
	local key = Loadout.KeyFor(player, "Telekinesis")
	if gameProcessed or not key or input.KeyCode ~= key or holding then
		return
	end
	heldKey = key
	local character = player.Character
	local hum = character and character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return
	end
	holding = true
	tkEvent:FireServer("Start", (AimAssist.GetAim()))
	task.spawn(function()
		while holding do
			task.wait(0.1)
			if holding then
				tkEvent:FireServer("Aim", (AimAssist.GetAim()))
			end
		end
	end)
end)
UserInputService.InputEnded:Connect(function(input)
	if input.KeyCode == heldKey and holding then
		holding = false
		tkEvent:FireServer("Release", (AimAssist.GetAim()))
	end
end)

------------------------------------------------------------ visuals
type RockVis = {
	Part: BasePart,
	Character: Model,
	Index: number,
	Ground: Vector3,
	Born: number,
	State: string, -- "orbit" | "fly" | "drop"
	Start: Vector3?,
	Dir: Vector3?,
	Speed: number?,
	T0: number?,
	Spin: Vector3,
	Color: Color3,
}
local rocks: { [number]: RockVis } = {}
local auras: { [Model]: Instance } = {}

local function makeRock(size: number, color: Color3, material: string, magic: Color3): BasePart
	-- Water comes up as a wobbling orb of water
	local isWater = material == "Water"
	local p = ClientFX.Part({
		Color = color,
		Size = Vector3.new(size, size * (0.7 + math.random() * 0.4), size * (0.8 + math.random() * 0.4)),
		CastShadow = not isWater,
	})
	if isWater then
		p.Shape = Enum.PartType.Ball
		p.Material = Enum.Material.Glass
		p.Transparency = 0.35
		p.Size = Vector3.one * size
	else
		-- Any surface material works; ones parts can't use (Air...) become stone
		local ok = pcall(function()
			p.Material = Enum.Material[material]
		end)
		if not ok then
			p.Material = Enum.Material.Slate
		end
	end
	-- A rough chunk: a second, rotated block fused on
	local chunk = ClientFX.Part({
		Material = p.Material,
		Color = color:Lerp(Color3.new(0, 0, 0), 0.15),
		Size = p.Size * 0.75,
		CastShadow = true,
		Anchored = false,
	})
	local w = Instance.new("Weld")
	w.Part0 = p
	w.Part1 = chunk
	w.C0 = CFrame.Angles(math.random() * 3, math.random() * 3, math.random() * 3)
	w.Parent = chunk
	chunk.Parent = p
	if isWater then
		chunk.Transparency = 1
	end
	-- Faint telekinetic glow and falling dust
	ClientFX.Emitter(p, {
		Enabled = true,
		Color = ColorSequence.new(magic),
		LightEmission = 1,
		Rate = 6,
		Lifetime = NumberRange.new(0.4, 0.8),
		Speed = NumberRange.new(0.2, 0.6),
		SpreadAngle = Vector2.new(180, 180),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 0) }),
	}).Enabled = true
	ClientFX.Emitter(p, {
		Enabled = true,
		Texture = "rbxasset://textures/particles/smoke_main.dds",
		Color = ColorSequence.new(color),
		Rate = 3,
		Lifetime = NumberRange.new(0.6, 1),
		Speed = NumberRange.new(0, 0.5),
		Acceleration = Vector3.new(0, -4, 0),
		Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.3), NumberSequenceKeypoint.new(1, 0.8) }),
		Transparency = NumberSequence.new(0.6, 1),
	}).Enabled = true
	local hl = Instance.new("Highlight")
	hl.FillTransparency = 1
	hl.OutlineColor = magic
	hl.OutlineTransparency = 0.4
	hl.DepthMode = Enum.HighlightDepthMode.Occluded
	hl.Parent = p
	return p
end

local function removeRock(id: number, burst: boolean?)
	local r = rocks[id]
	if not r then
		return
	end
	rocks[id] = nil
	if burst then
		ClientFX.Sparks(r.Part.Position, r.Part.Color, 14, 16)
		ClientFX.Puff(r.Part.Position, r.Part.Color, 4, 0.8)
	end
	r.Part:Destroy()
end

fxEvent.OnClientEvent:Connect(function(kind, ...)
	if kind == "TKStart" then
		local character, color = ...
		-- Swirl of telekinetic energy around the caster's free hand
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root then
			ClientFX.Ring(CFrame.lookAt(root.Position - Vector3.new(0, 2.8, 0), root.Position + Vector3.new(0, 10, 0)), color, 12, 0.5)
		end
	elseif kind == "TKRock" then
		local character, id, index, ground, size, color, material, born, magic = ...
		local part = makeRock(size, color, material, magic)
		part.CFrame = CFrame.new(ground)
		part.Parent = ClientFX.Folder()
		rocks[id] = {
			Part = part,
			Character = character,
			Index = index,
			Ground = ground,
			Born = born,
			State = "orbit",
			Spin = Vector3.new(math.random() - 0.5, math.random() - 0.5, math.random() - 0.5) * 4,
			Color = magic,
		}
		-- The ground cracks and spits debris where it was torn out
		ClientFX.PlayTemplate("GroundCrack", CFrame.new(ground), 0.3, 0.6, magic)
		ClientFX.Sparks(ground, color, 10, 12)
		ClientFX.Puff(ground, color, 4, 0.9)
		sound("Rip", ground)
	elseif kind == "TKLaunch" then
		local character, launches, speed, t0, color = ...
		local root = character and character:FindFirstChild("HumanoidRootPart")
		for _, l in ipairs(launches) do
			local r = rocks[l[1]]
			if r then
				r.State = "fly"
				r.Start = l[2]
				r.Dir = l[3]
				r.Speed = speed
				r.T0 = t0
			end
		end
		if root then
			ClientFX.Ring(CFrame.lookAt(root.Position, root.Position + root.CFrame.LookVector), color, 10, 0.4)
			ClientFX.Flash(root.Position + root.CFrame.LookVector * 2, color, 4, 0.25)
			sound("Throw", root.Position)
		end
	elseif kind == "TKHit" then
		local id, pos, normal, hitKind, model, color = ...
		local r = rocks[id]
		local rockColor = r and r.Part.Color or Color3.fromRGB(120, 110, 100)
		local mine = r ~= nil and r.Character == player.Character
		removeRock(id, false)
		if hitKind == "Fizzle" then
			ClientFX.Puff(pos, rockColor, 3, 0.7)
			return
		end
		local n = (typeof(normal) == "Vector3" and normal.Magnitude > 0.1) and normal.Unit or Vector3.yAxis
		ClientFX.Flash(pos, color, 3.5, 0.2)
		ClientFX.Ring(CFrame.lookAt(pos, pos + n), color, 4.5, 0.3)
		ClientFX.Sparks(pos, rockColor, 18, 20)
		ClientFX.Puff(pos, rockColor, 6, 1.1)
		ClientFX.Streaks(pos, n, color, 8, 70, 30)
		if hitKind == "Body" and model then
			ClientFX.HitHighlight(model, color)
		end
		sound("Hit", pos, mine)
	elseif kind == "TKDrop" then
		local character = ...
		for id, r in pairs(rocks) do
			if r.Character == character and r.State == "orbit" then
				r.State = "drop"
				r.T0 = os.clock()
				r.Start = r.Part.Position
				task.delay(0.8, removeRock, id, true)
			end
		end
	end
end)

RunService.PreSimulation:Connect(function(dt)
	local serverNow = workspace:GetServerTimeNow()
	for id, r in pairs(rocks) do
		if r.State == "orbit" then
			local root = r.Character and r.Character:FindFirstChild("HumanoidRootPart")
			if not root then
				removeRock(id, false)
			else
				local pos = TKShape.Pos(root.Position, r.Index, serverNow, r.Ground, r.Born)
				local rot = r.Part.CFrame.Rotation * CFrame.Angles(r.Spin.X * dt, r.Spin.Y * dt, r.Spin.Z * dt)
				r.Part.CFrame = CFrame.new(pos) * rot
			end
		elseif r.State == "fly" and r.Start then
			local pos = r.Start + r.Dir * r.Speed * math.max(0, serverNow - r.T0)
			r.Part.CFrame = CFrame.new(pos) * r.Part.CFrame.Rotation * CFrame.Angles(dt * 10, dt * 7, 0)
			if serverNow - r.T0 > 3 then
				removeRock(id, false)
			end
		elseif r.State == "drop" and r.Start then
			local t = os.clock() - r.T0
			r.Part.CFrame = CFrame.new(r.Start - Vector3.new(0, 30 * t * t, 0)) * r.Part.CFrame.Rotation
		end
	end
end)
