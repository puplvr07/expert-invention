-- Lightning Storm: a steady channel. The staff hums with power and numerous
-- bolts of lightning burst out of it in many directions, striking whatever
-- they hit. Lightning spells are purple (Elements.Colors.Lightning).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local Debris = game:GetService("Debris")

local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Loadout = require(ReplicatedStorage:WaitForChild("Loadout"))
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))

local stormEvent = ReplicatedStorage:FindFirstChild("StormEv")
if not stormEvent then
	stormEvent = Instance.new("RemoteEvent")
	stormEvent.Name = "StormEv"
	stormEvent.Parent = ReplicatedStorage
end
local fxEvent = ShieldService.FXEvent
local fxFolder = SpellFX.GetFolder()

local CHANNEL_TIME = 2.4 -- seconds of steady forking
local BOLT_INTERVAL = 0.14 -- seconds between bolts
local BOLT_RANGE = 85
local BOLT_DAMAGE = 9
local SHIELD_CELLS = 2
local MANA_COST = 45
local COOLDOWN = 12
local ENEMY_SNAP = 0.35 -- chance a bolt seeks an enemy instead of random
local SEEK_RADIUS = 75

local lastCast = {}
Players.PlayerRemoving:Connect(function(player)
	lastCast[player] = nil
end)

local function rootOf(caster): BasePart?
	local c = caster.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return r and r:IsA("BasePart") and r or nil
end

local function rayParams(caster, character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(caster, character, { fxFolder, workspace:FindFirstChild("LocalMagicFX") })
	params.IgnoreWater = true
	return params
end

-- A random enemy near the caster, for bolts that seek targets
local function findEnemy(caster, origin: Vector3): BasePart?
	local owner = Players:GetPlayerFromCharacter(caster.Character)
	local candidates = {}
	for _, model in ipairs(workspace:GetChildren()) do
		if model:IsA("Model") and model ~= caster.Character
			and not (owner and model:GetAttribute("GolemOwner") == owner.UserId) then
			local hum = model:FindFirstChildOfClass("Humanoid")
			local root = model:FindFirstChild("HumanoidRootPart") or model:FindFirstChild("Torso")
			if hum and hum.Health > 0 and root and root:IsA("BasePart")
				and (root.Position - origin).Magnitude < SEEK_RADIUS then
				table.insert(candidates, root)
			end
		end
	end
	if #candidates == 0 then
		return nil
	end
	return candidates[math.random(#candidates)]
end

-- Fires one jagged bolt from the staff. Returns true when the channel ends.
local function fireBolt(caster, character: Model, origin: Vector3, dir: Vector3, color: Color3)
	local result = workspace:Spherecast(origin, 1.2, dir.Unit * BOLT_RANGE, rayParams(caster, character))
	local endPos = result and result.Position or (origin + dir.Unit * BOLT_RANGE)
	local kind, hitModel = "World", nil
	if result then
		if ShieldService.Hit(result.Instance, BOLT_DAMAGE, result.Position, SHIELD_CELLS) then
			kind = "Shield"
		else
			local model = result.Instance:FindFirstAncestorOfClass("Model")
			local humanoid = model and model:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				Combat.Damage(model, BOLT_DAMAGE, caster, { Kind = "Lightning", Part = result.Instance })
				kind, hitModel = "Body", model
			end
		end
	end
	fxEvent:FireAllClients("StormBolt", origin, endPos, color, kind, hitModel)
end

local function handle(player, aimAt)
	local now = os.clock()
	if lastCast[player] and now - lastCast[player] < COOLDOWN then
		return
	end
	local char = player.Character
	local rootPart = char and char:FindFirstChild("HumanoidRootPart")
	local humanoid = char and char:FindFirstChildOfClass("Humanoid")
	if not rootPart or not humanoid or humanoid.Health <= 0 or char:GetAttribute("InClash") then
		return
	end
	if not Staff.RequireEquipped(player, char) then
		return
	end
	if not Combat.SpendMana(player, MANA_COST, true) then
		return
	end
	lastCast[player] = now
	SpellRegistry.Note(player, "Storm")

	local color = Elements.ForSpell(player, "Storm")
	local animToken = StaffAnim.Play(char, StaffAnim.CastMove(char, "Channel"), aimAt)
	local circleToken = StaffAnim.SetCircle(char, "Beam", 9, "Lightning")
	SpellFX.StaffGlow(char, 5, 0.6)

	-- A low electric hum while the storm channels
	local hum = Instance.new("Sound")
	hum.Name = "StormHum"
	hum.SoundId = "rbxassetid://133964855452065" -- "Laser Beam Loop V3"
	hum.Volume = 0.4
	hum.PlaybackSpeed = 1.35
	hum.Looped = true
	hum.RollOffMode = Enum.RollOffMode.InverseTapered
	hum.RollOffMinDistance = 40
	hum.RollOffMaxDistance = 800
	hum.Parent = rootPart
	hum:Play()

	local startTime = os.clock()
	while true do
		task.wait(BOLT_INTERVAL)
		if not char.Parent or not rootPart.Parent or humanoid.Health <= 0 then
			break
		end
		if os.clock() - startTime >= CHANNEL_TIME then
			break
		end
		local origin = StaffAnim.GetCirclePoint(char) or Staff.GetCastPosition(char)
		local boltDir
		local victim = (math.random() < ENEMY_SNAP) and findEnemy(player, origin)
		if victim then
			boltDir = ((victim.Position + Vector3.new(0, 1, 0)) - origin).Unit
			boltDir = (boltDir + Vector3.new((math.random() - 0.5) * 0.2, (math.random() - 0.5) * 0.2, (math.random() - 0.5) * 0.2)).Unit
		else
			-- A bolt in just about any direction, biased a little upward
			local yaw = math.random() * math.pi * 2
			local pitch = -0.1 + math.random() * 0.6
			boltDir = Vector3.new(math.cos(yaw), 0, math.sin(yaw)).Unit
			boltDir = (boltDir * math.cos(pitch) + Vector3.yAxis * math.sin(pitch)).Unit
		end
		fireBolt(player, char, origin, boltDir, color)
	end

	hum:Stop()
	Debris:AddItem(hum, 2)
	StaffAnim.ClearCircle(char, circleToken, 0.4)
	task.delay(0.4, function()
		StaffAnim.Stop(char, animToken)
	end)
end

stormEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Storm", handle)
