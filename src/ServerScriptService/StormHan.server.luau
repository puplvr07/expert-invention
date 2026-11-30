-- Lightning Storm: a steady channel. One constant beam of lightning pours
-- from the staff, zig-zagging like a real bolt (clients redraw the arc every
-- beat), damaging whatever it touches. Lightning spells are purple
-- (Elements.Colors.Lightning).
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

local CHANNEL_TIME = 2.4 -- seconds the beam holds
local WINDUP_TIME = 0.5 -- visible staff draw-back before the beam starts
local TICK = 0.12 -- seconds between damage ticks
local BEAM_RANGE = 90
local CIRCLE_SIZE = 4.5
local CIRCLE_FORWARD_OFFSET = 2.5
local TICK_DAMAGE = 3 -- per tick, so a held target eats ~25 per second
local SHIELD_CELLS = 1
local SHIELD_POSTURE_DAMAGE = 8 -- lightning stresses a raised guard more than ordinary bolts
local MANA_COST = 45
local COOLDOWN = 6

local lastCast = {}
local activeChannels = {}
Players.PlayerRemoving:Connect(function(player)
	lastCast[player] = nil
	activeChannels[player] = nil
end)

local function rayParams(caster, character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(caster, character, { fxFolder, workspace:FindFirstChild("LocalMagicFX") })
	params.IgnoreWater = true
	return params
end

-- The Colossus is made of many solid parts, but only its ore is damageable.
-- Let the storm pass through its stone pieces so it can reach that weak point.
local function stormCast(origin: Vector3, direction: Vector3, caster, character: Model): RaycastResult?
	local params = rayParams(caster, character)
	local excluded = params.FilterDescendantsInstances
	for _ = 1, 32 do
		local result = workspace:Spherecast(origin, 1.4, direction * BEAM_RANGE, params)
		if not result then
			return nil
		end
		local model = result.Instance:FindFirstAncestorOfClass("Model")
		if model and model:GetAttribute("WeakPointOnly") == true
			and result.Instance:GetAttribute("WeakPoint") ~= true then
			table.insert(excluded, result.Instance)
			params.FilterDescendantsInstances = excluded
		else
			return result
		end
	end
	return nil
end


local function validAim(value): boolean
	return typeof(value) == "Vector3" and value == value and value.Magnitude < 1e6
end

local function handle(player, actionOrAim, updatedAim)
	local isPlayer = typeof(player) == "Instance" and player:IsA("Player")
	local caster = player
	local char = player.Character
	if not char or not char:IsA("Model") then return end
	if actionOrAim == "Aim" then
		local channel = activeChannels[player]
		if channel and validAim(updatedAim) then
			channel.Aim = updatedAim
			StaffAnim.SetAim(channel.Character, updatedAim)
		end
		return
	end
	local aimAt = validAim(actionOrAim) and actionOrAim or (validAim(updatedAim) and updatedAim or nil)
	if activeChannels[player] then
		return
	end
	local now = os.clock()
	if lastCast[player] and now - lastCast[player] < COOLDOWN then
		return
	end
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
	local channel = { Aim = aimAt, Character = char }
	activeChannels[player] = channel
	Combat.SetCastSlow(char, "StormChannel", true)

	local color = Elements.ForSpell(player, "Storm")
	local circleToken = StaffAnim.SetCircle(char, "Beam", CIRCLE_SIZE, "Lightning", CIRCLE_FORWARD_OFFSET)
	SpellFX.StaffGlow(char, 5, 0.6)
	local animToken = StaffAnim.Play(char, StaffAnim.CastMove(char, "StormWindup"), aimAt)
	task.wait(WINDUP_TIME)
	if not char.Parent or not rootPart.Parent or humanoid.Health <= 0 then
		activeChannels[player] = nil
		Combat.SetCastSlow(char, "StormChannel", false)
		StaffAnim.ClearCircle(char, circleToken, 0.25)
		StaffAnim.Stop(char, animToken)
		return
	end
	-- StormWindup automatically transitions into the held channel pose here.

	local origin = StaffAnim.GetCirclePoint(char) or Staff.GetCastPosition(char)
	local dir = rootPart.CFrame.LookVector
	if typeof(channel.Aim) == "Vector3" and channel.Aim == channel.Aim then
		local d = channel.Aim - origin
		if d.Magnitude > 2 then
			dir = d.Unit
		end
	end
	if channel.Aim then
		StaffAnim.SetAim(char, channel.Aim)
	end

	-- Keep the original lightning crackle playing continuously for the full beam.
	local hum = Instance.new("Sound")
	hum.Name = "StormLightningCrackle"
	hum.SoundId = "rbxassetid://9116279358"
	hum.Volume = 0.42
	hum.PlaybackSpeed = 0.92
	hum.Looped = true
	hum.RollOffMode = Enum.RollOffMode.InverseTapered
	hum.RollOffMinDistance = 40
	hum.RollOffMaxDistance = 800
	hum.Parent = rootPart
	hum:Play()

	fxEvent:FireAllClients("StormBeamStart", char, origin, dir, color, CHANNEL_TIME, BEAM_RANGE)

	local startTime = os.clock()
	while true do
		task.wait(TICK)
		if (isPlayer and player.Parent ~= Players) or (not isPlayer and player.Parent == nil)
			or not char.Parent or not rootPart.Parent or humanoid.Health <= 0 then
			break
		end
		if os.clock() - startTime >= CHANNEL_TIME then
			break
		end
		origin = StaffAnim.GetCirclePoint(char) or Staff.GetCastPosition(char)
		if validAim(channel.Aim) then
			local toAim = channel.Aim - origin
			if toAim.Magnitude > 2 then
				dir = toAim.Unit
			end
		end
		local result = stormCast(origin, dir, caster, char)
		local endPos = result and result.Position or (origin + dir * BEAM_RANGE)
		if result then
			if ShieldService.HitTendril(result.Instance, result.Position) then
				-- Enemy storm bolts can sever blood tendrils just like regular bolts.
			elseif not ShieldService.Hit(result.Instance, SHIELD_POSTURE_DAMAGE, result.Position, SHIELD_CELLS, 1.4) then
				local model = result.Instance:FindFirstAncestorOfClass("Model")
				local victimHum = model and model:FindFirstChildOfClass("Humanoid")
				if victimHum and victimHum.Health > 0 then
					Combat.Damage(model, TICK_DAMAGE, caster, { Kind = "Lightning", Part = result.Instance })
				end
			end
		end
		fxEvent:FireAllClients("StormBeamTick", char, origin, endPos, result ~= nil)
	end

	fxEvent:FireAllClients("StormBeamEnd", char)
	activeChannels[player] = nil
	Combat.SetCastSlow(char, "StormChannel", false)
	if not isPlayer then lastCast[player] = nil end
	hum:Stop()
	Debris:AddItem(hum, 2)
	StaffAnim.ClearCircle(char, circleToken, 0.4)
	task.delay(0.4, function()
		StaffAnim.Stop(char, animToken)
	end)
end

stormEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Storm", handle)
