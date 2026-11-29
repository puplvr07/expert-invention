-- Maintains a small, roaming population of hostile wild mages in the forest.
local CollectionService = game:GetService("CollectionService")

local EchoMinions = require(script.Parent:WaitForChild("EchoMinions"))
local MapLayout = require(script.Parent:WaitForChild("MapLayout"))

local POPULATION = 5
local RESPAWN_DELAY = 18
local ELEMENTS = { "Fire", "Earth", "Ice", "Lightning", "Wind", "Elemental" }
local RNG = Random.new()
local live = {}

local function getGround(bounds): Vector3?
	local minX, maxX = bounds.MinX + 18, bounds.MaxX - 18
	local minZ, maxZ = bounds.MinZ + 18, bounds.MaxZ - 18
	if minX >= maxX or minZ >= maxZ then
		return nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore = { workspace:FindFirstChild("MagicFX") }
	for _, player in ipairs(game:GetService("Players"):GetPlayers()) do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	for _, mage in ipairs(CollectionService:GetTagged("RogueMage")) do
		table.insert(ignore, mage)
	end
	params.FilterDescendantsInstances = ignore
	for _ = 1, 18 do
		local x = RNG:NextNumber(minX, maxX)
		local z = RNG:NextNumber(minZ, maxZ)
		local origin = Vector3.new(x, bounds.GroundY + 180, z)
		local hit = workspace:Raycast(origin, Vector3.new(0, -360, 0), params)
		if hit and hit.Position.Y >= bounds.GroundY - 24 then
			return hit.Position
		end
	end
	return nil
end

local function spawnOne(bounds)
	local ground = getGround(bounds)
	if not ground then
		return false
	end
	local element = ELEMENTS[RNG:NextInteger(1, #ELEMENTS)]
	local yaw = RNG:NextNumber(0, math.pi * 2)
	local mage
	mage = EchoMinions.SpawnWild(element, CFrame.new(ground + Vector3.new(0, 3, 0)) * CFrame.Angles(0, yaw, 0), function()
		live[mage] = nil
		task.delay(RESPAWN_DELAY, function()
			if workspace:GetAttribute("MapReady") == true then
				spawnOne(bounds)
			end
		end)
	end)
	if mage then
		live[mage] = true
		return true
	end
	return false
end

while workspace:GetAttribute("MapReady") ~= true do
	task.wait(0.5)
end

local bounds = MapLayout.ForestBounds()
if not bounds then
	warn("[RogueMageWorld] Forest bounds unavailable; wild mages were not spawned.")
	return
end

for _ = 1, POPULATION do
	local attempts = 0
	while attempts < 4 and not spawnOne(bounds) do
		attempts += 1
		task.wait(0.2)
	end
	task.wait(0.15)
end

-- Recover the population if avatar creation or a transient spawn failure prevented a full initial wave.
while true do
	task.wait(8)
	local count = 0
	for mage in pairs(live) do
		if mage and mage.Active and mage.Model.Parent then
			count += 1
		else
			live[mage] = nil
		end
	end
	if count < POPULATION then
		spawnOne(bounds)
	end
end
