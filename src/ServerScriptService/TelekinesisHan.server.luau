-- Telekinesis (hold X): tear chunks out of the ground around you and keep
-- them orbiting. Holding longer pulls up more rocks (up to MAX_ROCKS), but
-- mana drains faster the more you hold. Releasing hurls every rock at once
-- at your target.
--
-- Rocks are pure data on the server (like bolts); clients draw them from the
-- "TK*" FX events, so even a full orbit costs no replicated parts.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local TKShape = require(ReplicatedStorage:WaitForChild("TelekinesisShape"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Loadout = require(game:GetService("ReplicatedStorage"):WaitForChild("Loadout"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local fxEvent = ShieldService.FXEvent

local tkEvent = ReplicatedStorage:FindFirstChild("TelekinesisEv")
if not tkEvent then
	tkEvent = Instance.new("RemoteEvent")
	tkEvent.Name = "TelekinesisEv"
	tkEvent.Parent = ReplicatedStorage
end

local START_MANA = 5
local ROCK_INTERVAL = 0.28 -- a new rock this often while held
local MAX_ROCKS = 10
local DRAIN_BASE = 1 -- mana per second just for holding
local DRAIN_PER_ROCK = 1.6 -- extra mana per second for each rock held
local ROCK_DAMAGE = 6 -- per rock (a full hold beats a bolt, not a beam clash)
local ROCK_SPEED = 100
local ROCK_LIFETIME = 2.5
local MAX_HOLD = 8
local COOLDOWN = 1.2
-- Perfect release: when the last rock rises the rocks flash; let go of X
-- within this many seconds for faster, harder rocks.
local PERFECT_WINDOW = 0.45
local PERFECT_DAMAGE = 1.5
local PERFECT_SPEED = 1.35

-- Ground materials that look odd as rock get swapped for stone
local SOFT_MATERIALS = {
	[Enum.Material.Plastic] = true, [Enum.Material.SmoothPlastic] = true, [Enum.Material.Neon] = true,
	[Enum.Material.ForceField] = true, [Enum.Material.Glass] = true, [Enum.Material.Foil] = true,
}

type Rock = { Id: number, Index: number, Size: number, Ground: Vector3, Born: number }
type Session = { Caster: any, Character: Model, Rocks: { Rock }, Active: boolean, Start: number, AnimToken: number?, Color: Color3 }
local sessions: { [any]: Session } = {}
local lastCast = {}
local nextRockId = 0

type Flying = { Id: number, Pos: Vector3, Dir: Vector3, Born: number, Radius: number, Params: RaycastParams, Caster: any, Color: Color3 }
local flying: { Flying } = {}

local function colorOf(caster): Color3
	local c = Elements.ForSpell(caster, "Telekinesis")
	return typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
end

local function rootOf(character: Model): BasePart?
	local r = character:FindFirstChild("HumanoidRootPart")
	return r and r:IsA("BasePart") and r or nil
end

local WATER_COLOR = Color3.fromRGB(70, 150, 210)
local SHIELD_POSTURE_MULTIPLIER = 1.6

-- Is this hit water? (terrain water, or a part that's meant to be water)
local function isWater(hit: RaycastResult): boolean
	if hit.Material == Enum.Material.Water then
		return true
	end
	local n = hit.Instance.Name:lower()
	return n:find("water") ~= nil or n:find("river") ~= nil or n:find("foam") ~= nil
end

-- Finds a patch of ground near the caster to rip up. Works on any surface:
-- terrain, parts, meshes inside models (like the forest floor) and water,
-- which comes up as orbs of water. With nothing below at all (high in the
-- air) the rocks are conjured out of thin air.
local function groundSpot(character: Model, root: BasePart): (Vector3?, Color3?, string?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { character, workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX"), ShieldService.Folder }
	for _, m in ipairs(workspace:GetChildren()) do
		if m:IsA("Model") and m:FindFirstChildOfClass("Humanoid") then
			table.insert(ignore, m) -- other people aren't ground
		end
	end
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = false
	params.RespectCanCollide = false
	for _ = 1, 8 do
		local a = math.random() * math.pi * 2
		local r = 3 + math.random() * 6
		local from = root.Position + Vector3.new(math.cos(a) * r, 4, math.sin(a) * r)
		local hit = workspace:Raycast(from, Vector3.new(0, -60, 0), params)
		-- Skip see-through things like trigger zones, but not water
		if hit and hit.Instance.Transparency >= 0.95 and not isWater(hit) then
			hit = nil
		end
		if hit then
			if isWater(hit) then
				return hit.Position, WATER_COLOR, "Water"
			end
			local mat, col = hit.Material, hit.Instance.Color
			if hit.Instance == workspace.Terrain then
				col = workspace.Terrain:GetMaterialColor(mat)
			end
			if SOFT_MATERIALS[mat] then
				mat = Enum.Material.Slate
				col = col:Lerp(Color3.fromRGB(110, 105, 100), 0.5)
			end
			return hit.Position, col, mat.Name
		end
	end
	-- Nothing underneath: conjure stone just below the caster
	local a = math.random() * math.pi * 2
	local p = root.Position + Vector3.new(math.cos(a) * 5, -3, math.sin(a) * 5)
	return p, Color3.fromRGB(120, 112, 104), "Slate"
end

local function stop(caster, quiet: boolean?)
	local s = sessions[caster]
	if not s then
		return
	end
	sessions[caster] = nil
	s.Active = false
	Combat.SetCastSlow(s.Character, "Telekinesis", false)
	if s.Character.Parent then
		s.Character:SetAttribute("PerfectFrom", nil)
		s.Character:SetAttribute("PerfectUntil", nil)
	end
	if not quiet and #s.Rocks > 0 then
		fxEvent:FireAllClients("TKDrop", s.Character)
	end
	StaffAnim.Stop(s.Character, s.AnimToken)
end

local function start(caster, character: Model, aimAt: Vector3?)
	if sessions[caster] or character:GetAttribute("InClash") then
		return
	end
	local now = os.clock()
	if lastCast[caster] and now - lastCast[caster] < COOLDOWN then
		return
	end
	local root = rootOf(character)
	if not root or not Staff.RequireEquipped(caster, character) then
		return
	end
	if not Combat.SpendMana(caster, START_MANA, true) then
		return
	end
	SpellRegistry.Note(caster, "Telekinesis")

	local s: Session = {
		Caster = caster,
		Character = character,
		Rocks = {},
		Active = true,
		Start = now,
		Color = colorOf(caster),
	}
	sessions[caster] = s
	Combat.SetCastSlow(character, "Telekinesis", true)
	s.AnimToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "TKHold"), aimAt)
	fxEvent:FireAllClients("TKStart", character, s.Color)

	task.spawn(function()
		local nextRock = 0
		local last = os.clock()
		while s.Active do
			task.wait(0.1)
			local t = os.clock()
			local dt = t - last
			last = t
			local hum = character:FindFirstChildOfClass("Humanoid")
			if not character.Parent or not hum or hum.Health <= 0 then
				stop(caster)
				return
			end
			-- Mana drain grows with every rock you hold
			local cost = (DRAIN_BASE + DRAIN_PER_ROCK * #s.Rocks) * dt
			if t - s.Start > MAX_HOLD or not Combat.SpendMana(caster, cost, false) then
				-- Out of mana (or held too long): throw what you have
				SpellRegistry.Cast("Telekinesis", caster, "Release", character:GetAttribute("StaffAim"))
				return
			end
			-- Pull up another rock
			if t >= nextRock and #s.Rocks < MAX_ROCKS then
				nextRock = t + ROCK_INTERVAL
				local ground, color, material = groundSpot(character, root)
				if ground then
					nextRockId += 1
					local rock: Rock = {
						Id = nextRockId,
						Index = #s.Rocks + 1,
						Size = 0.9 + math.random() * 1.1,
						Ground = ground,
						Born = workspace:GetServerTimeNow(),
						Kind = material == "Water" and "Water" or "Earth",
					}
					table.insert(s.Rocks, rock)
					fxEvent:FireAllClients("TKRock", character, rock.Id, rock.Index, ground, rock.Size, color, material, rock.Born, s.Color)
					if #s.Rocks == MAX_ROCKS then
						-- Full orbit: the rocks flash. Release now for a perfect throw.
						s.FullAt = os.clock()
						local serverNow = workspace:GetServerTimeNow()
						character:SetAttribute("PerfectFrom", serverNow)
						character:SetAttribute("PerfectUntil", serverNow + PERFECT_WINDOW)
						SpellFX.Flash(root.Position + Vector3.new(0, 2, 0), s.Color, 9, 0.3)
					end
				end
			end
		end
	end)
end

local function release(caster, character: Model, aimAt: Vector3?)
	local s = sessions[caster]
	if not s then
		return
	end
	local root = rootOf(character)
	if not root or #s.Rocks == 0 then
		stop(caster)
		return
	end
	sessions[caster] = nil
	s.Active = false
	lastCast[caster] = os.clock()
	aimAt = aimAt or (root.Position + root.CFrame.LookVector * 60)
	character:SetAttribute("PerfectFrom", nil)
	character:SetAttribute("PerfectUntil", nil)
	-- +0.1 s slack for network delay
	local perfect = s.FullAt ~= nil and os.clock() - s.FullAt <= PERFECT_WINDOW + 0.1
	if perfect then
		Combat.Perfect(caster, root.Position + Vector3.new(0, 4, 0))
	end
	local speed = ROCK_SPEED * (perfect and PERFECT_SPEED or 1)
	local damage = ROCK_DAMAGE * (perfect and PERFECT_DAMAGE or 1)

	local token = StaffAnim.Play(character, StaffAnim.CastMove(character, "TKThrow"), aimAt)
	-- Release at the peak of the full right-arm sweep, after the staff reaches
	-- its extended follow-through instead of launching at the start of the cut.
	task.wait(0.62)
	if not character.Parent or not root.Parent then
		Combat.SetCastSlow(character, "Telekinesis", false)
		StaffAnim.Stop(character, token)
		return
	end
	local now = workspace:GetServerTimeNow()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(caster, character, { workspace:FindFirstChild("MagicFX"), workspace:FindFirstChild("LocalMagicFX") })
	params.IgnoreWater = true

	local launches = {}
	local flatAim = Vector3.new(aimAt.X - root.Position.X, 0, aimAt.Z - root.Position.Z)
	flatAim = flatAim.Magnitude > 0.5 and flatAim.Unit or root.CFrame.LookVector
	local right = flatAim:Cross(Vector3.yAxis)
	right = right.Magnitude > 0.01 and right.Unit or root.CFrame.RightVector
	local rockCount = #s.Rocks
	-- Start at the cursor and add the fan outward as more rocks are charged.
	-- This keeps a quick release aimed at the actual target instead of an edge.
	local fanHalfWidth = rockCount > 1 and 14 * ((rockCount - 1) / (MAX_ROCKS - 1)) or 0
	local acrossOffsets = table.create(rockCount)
	if rockCount > 0 then
		acrossOffsets[1] = 0
		local remaining = rockCount - 1
		local pairCount = math.floor(remaining / 2)
		local outerStep = pairCount + (remaining % 2)
		for pair = 1, pairCount do
			local across = pair / outerStep
			acrossOffsets[#acrossOffsets + 1] = -across
			acrossOffsets[#acrossOffsets + 1] = across
		end
		if remaining % 2 == 1 then
			acrossOffsets[#acrossOffsets + 1] = pairCount % 2 == 0 and 1 or -1
		end
	end
	for rockNumber, rock in ipairs(s.Rocks) do
		local pos = TKShape.Pos(root.Position, rock.Index, now, rock.Ground, rock.Born)
		-- The first rock targets the cursor; later rocks fill a symmetric,
		-- center-out horizontal fan.
		local across = acrossOffsets[rockNumber] or 0
		local spreadAim = aimAt + right * across * fanHalfWidth
		local dir = spreadAim - pos
		dir = dir.Magnitude > 0.5 and dir.Unit or root.CFrame.LookVector
		table.insert(flying, {
			Id = rock.Id,
			Pos = pos,
			Dir = dir,
			Born = os.clock(),
			Radius = rock.Size * 0.5,
			Params = params,
			Caster = caster,
			Color = s.Color,
			Speed = speed,
			Damage = damage,
			Kind = (rock :: any).Kind or "Earth",
		})
		table.insert(launches, { rock.Id, pos, dir })
	end
	fxEvent:FireAllClients("TKLaunch", character, launches, speed, now, s.Color)
	task.delay(0.8, function()
		Combat.SetCastSlow(character, "Telekinesis", false)
		StaffAnim.Stop(character, token)
	end)
end

-- Fly the thrown rocks
RunService.Heartbeat:Connect(function(dt)
	local now = os.clock()
	for i = #flying, 1, -1 do
		local r = flying[i]
		local done = false
		if now - r.Born > ROCK_LIFETIME then
			fxEvent:FireAllClients("TKHit", r.Id, r.Pos, -r.Dir, "Fizzle", nil, r.Color)
			done = true
		else
			local step = r.Dir * r.Speed * dt
			local result = workspace:Spherecast(r.Pos, r.Radius, step, r.Params)
			if result then
				local kind, model = "World", nil
				if ShieldService.HitTendril(result.Instance, result.Position) then
					-- Thrown rocks can knock a blood tendril apart.
					kind = "World"
				elseif ShieldService.Hit(result.Instance, r.Damage * SHIELD_POSTURE_MULTIPLIER, result.Position, 3, r.Radius) then
					kind = "Shield"
				else
					local m = result.Instance:FindFirstAncestorOfClass("Model")
					local hum = m and m:FindFirstChildOfClass("Humanoid")
					if hum and hum.Health > 0 then
						-- Rocks are Earth: on a burning target they go MOLTEN
						Combat.Damage(m, r.Damage, r.Caster, { Kind = (r :: any).Kind or "Earth", Part = result.Instance })
						kind, model = "Body", m
					end
				end
				fxEvent:FireAllClients("TKHit", r.Id, result.Position, result.Normal, kind, model, r.Color)
				done = true
			else
				r.Pos += step
			end
		end
		if done then
			table.remove(flying, i)
		end
	end
end)

local function handle(caster, action, aimAt)
	local character = caster.Character
	if not character then
		return
	end
	if typeof(aimAt) ~= "Vector3" or aimAt ~= aimAt then
		aimAt = nil
	end
	if action == "Start" then
		start(caster, character, aimAt)
	elseif action == "Aim" then
		if sessions[caster] and aimAt then
			StaffAnim.SetAim(character, aimAt)
		end
	elseif action == "Release" then
		release(caster, character, aimAt)
	end
end

tkEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Telekinesis", handle)
Players.PlayerRemoving:Connect(function(player)
	stop(player, true)
	lastCast[player] = nil
end)
