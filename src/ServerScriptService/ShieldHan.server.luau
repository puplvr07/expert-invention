-- Shield (hold T): a curved wall of glowing hexagons in front of the caster,
-- inspired by Frieren's defensive magic. Blocks other players' fireballs,
-- beams and spirits until its health runs out, then shatters.
--
-- The server keeps invisible hit boxes in workspace.Shields; clients draw the
-- hexagons (ShieldFX) from the character's "ShieldUp" attribute.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local ShieldShape = require(ReplicatedStorage:WaitForChild("ShieldShape"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))

local shieldEvent = ReplicatedStorage:FindFirstChild("ShieldEv")
if not shieldEvent then
	shieldEvent = Instance.new("RemoteEvent")
	shieldEvent.Name = "ShieldEv"
	shieldEvent.Parent = ReplicatedStorage
end

local MANA_COST = 15 -- to raise
local MANA_PER_SECOND = 6 -- while held; grows the longer it's held, so
-- timing it (a parry) beats hiding behind it
local DRAIN_GROWTH = 0.6 -- extra drain per second held
local SHIELD_HEALTH_PER_MAX_MANA = 0.2 -- shield capacity scales to one-fifth of the player's mana pool
local MAX_DURATION = 8
local COOLDOWN = 1.5
local BREAK_COOLDOWN = 6

type Session = {
	Character: Model,
	Model: Model,
	Boxes: { BasePart },
	Conn: RBXScriptConnection?,
	AnimToken: number?,
	Start: number,
	Active: boolean,
}
local sessions: { [Player]: Session } = {}
local readyAt: { [Player]: number } = {}

-- Hit boxes: a few thick slabs along the curve, covering the hexagon patch.
local SLABS = 5
local function boxOffsets(): ({ CFrame }, number)
	local width = ShieldShape.CELL_RADIUS * math.sqrt(3) * (ShieldShape.RINGS * 2 + 1)
	local offsets = {}
	for i = 1, SLABS do
		local x = (i - (SLABS + 1) / 2) * width / SLABS
		table.insert(offsets, ShieldShape.CellOffset(x, 0))
	end
	return offsets, width
end
local OFFSETS, WIDTH = boxOffsets()
local HEIGHT = ShieldShape.CELL_RADIUS * (ShieldShape.RINGS * 3 + 2)

local function lower(player: Player, broken: boolean?)
	local s = sessions[player]
	if not s then
		return
	end
	sessions[player] = nil
	s.Active = false
	if s.Conn then
		s.Conn:Disconnect()
	end
	if s.Model.Parent then
		s.Model:Destroy()
	end
	if s.Character.Parent then
		s.Character:SetAttribute("ShieldUp", nil)
		s.Character:SetAttribute("ShieldHealth", nil)
		s.Character:SetAttribute("ShieldMaxHealth", nil)
		if broken then
			ShieldService.FXEvent:FireAllClients("ShieldBreak", s.Character)
		end
		StaffAnim.Stop(s.Character, s.AnimToken)
	end
	readyAt[player] = os.clock() + (broken and BREAK_COOLDOWN or COOLDOWN)
end

local function raise(player: Player, aimAt: Vector3?)
	if sessions[player] or (readyAt[player] and os.clock() < readyAt[player]) then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid or humanoid.Health <= 0 or character:GetAttribute("InClash") then
		return
	end
	if not Staff.RequireEquipped(player, character) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, true) then
		return
	end
	SpellRegistry.Note(player, "Shield")

	local model = Instance.new("Model")
	model.Name = "Shield_" .. player.UserId
	local boxes = {}
	for i = 1, SLABS do
		local box = Instance.new("Part")
		box.Name = "ShieldBox"
		box.Anchored = true
		box.CanCollide = false
		box.CanTouch = false
		box.CanQuery = true
		box.CastShadow = false
		box.Transparency = 1
		box.Size = Vector3.new(WIDTH / SLABS + 0.2, HEIGHT, 0.8)
		box.Parent = model
		boxes[i] = box
	end
	model.Parent = ShieldService.Folder

	local session: Session = {
		Character = character,
		Model = model,
		Boxes = boxes,
		Start = os.clock(),
		Active = true,
	}
	sessions[player] = session
	session.AnimToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "Shield"), aimAt)
	character:SetAttribute("ShieldUp", workspace:GetServerTimeNow())

	local maxMana = player:GetAttribute("MaxMana")
	if typeof(maxMana) ~= "number" or maxMana <= 0 then
		maxMana = 500
	end
	local shieldCapacity = math.max(1, math.floor(maxMana * SHIELD_HEALTH_PER_MAX_MANA + 0.5))
	ShieldService.Register(model, player, shieldCapacity, function()
		lower(player, true)
	end)

	local drainAt = os.clock()
	session.Conn = RunService.Heartbeat:Connect(function()
		if not session.Active then
			return
		end
		if not character.Parent or not root.Parent or humanoid.Health <= 0 or os.clock() - session.Start > MAX_DURATION then
			lower(player)
			return
		end
		-- Mana drain
		local now = os.clock()
		if now - drainAt >= 0.25 then
			local m = player:GetAttribute("Mana") or 0
			local cost = MANA_PER_SECOND * (1 + (now - session.Start) * DRAIN_GROWTH) * (now - drainAt)
			drainAt = now
			if m < cost then
				lower(player)
				return
			end
			player:SetAttribute("Mana", m - cost)
		end
		-- Follow the caster
		local aim = character:GetAttribute("StaffAim")
		local cf = ShieldShape.GetCFrame(root.CFrame, typeof(aim) == "Vector3" and aim or nil)
		for i, box in ipairs(boxes) do
			box.CFrame = cf * OFFSETS[i]
		end
	end)
end

local function handle(player, action, aimAt)
	if typeof(aimAt) ~= "Vector3" or aimAt ~= aimAt then
		aimAt = nil
	end
	if action == "Raise" then
		raise(player, aimAt)
	elseif action == "Aim" then
		if sessions[player] and aimAt then
			StaffAnim.SetAim(sessions[player].Character, aimAt)
		end
	elseif action == "Lower" then
		lower(player)
	end
end

shieldEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Shield", handle)

Players.PlayerRemoving:Connect(function(player)
	lower(player)
	readyAt[player] = nil
end)
