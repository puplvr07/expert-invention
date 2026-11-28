-- Maps your Forest model and decides where things go.
--
-- When the server starts it maps the forest: every solid piece standing on
-- the ground (trunks, rocks, fallen trees, ...) is an obstacle.
--
--   Spawn : an open clearing surrounded by trees, near the forest's middle.
--   Lair  : the mirror shrine sits inside the mountain cave that
--           WorldBuilder raises beyond the forest.
--
-- To choose the spots yourself, put a Part named "LairSpot" (and/or a
-- SpawnLocation with the attribute Manual = true) in the Workspace. Those are
-- used as they are.
local MapLayout = {}

local GRID_STEP = 12
local SPAWN_CLEARANCE = 12
local DENSITY_RADIUS_SPAWN = 80

local computed = false
local lairSpot: Vector3? = nil
local spawnSpot: Vector3? = nil
local forestBounds: { [string]: any }? = nil

local function findForest(): Model?
	local best, bestCount = nil, 0
	for _, c in ipairs(workspace:GetChildren()) do
		local n = c.Name:lower()
		if c:IsA("Model") and n:find("forest") and not n:find("background") then
			local count = #c:GetDescendants()
			if count > bestCount then
				best, bestCount = c, count
			end
		end
	end
	return best
end

-- World-space box around a part (min, max)
local function bounds(p: BasePart): (Vector3, Vector3)
	local cf, s = p.CFrame, p.Size
	local r, u, l = cf.RightVector * s.X / 2, cf.UpVector * s.Y / 2, cf.LookVector * s.Z / 2
	local ex = Vector3.new(
		math.abs(r.X) + math.abs(u.X) + math.abs(l.X),
		math.abs(r.Y) + math.abs(u.Y) + math.abs(l.Y),
		math.abs(r.Z) + math.abs(u.Z) + math.abs(l.Z)
	)
	return cf.Position - ex, cf.Position + ex
end

local function isWater(hit: RaycastResult): boolean
	if hit.Material == Enum.Material.Water then
		return true
	end
	local n = hit.Instance.Name:lower()
	return n:find("water") ~= nil or n:find("river") ~= nil or n:find("foam") ~= nil
end

local groundParams = RaycastParams.new()
groundParams.FilterType = Enum.RaycastFilterType.Exclude
groundParams.RespectCanCollide = true -- go through leaves and other non-solid decor

-- Solid ground under (x, z): position, or nil if it's water / nothing.
local function groundAt(x: number, z: number, top: number): Vector3?
	local hit = workspace:Raycast(Vector3.new(x, top, z), Vector3.new(0, -top - 500, 0), groundParams)
	if not hit or isWater(hit) then
		return nil
	end
	return hit.Position
end

local function flatEnough(center: Vector3, radius: number, top: number): boolean
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		local g = groundAt(center.X + math.cos(a) * radius, center.Z + math.sin(a) * radius, top)
		if not g or math.abs(g.Y - center.Y) > 4 then
			return false
		end
	end
	return true
end

local function computeNow()
	local manualLair = workspace:FindFirstChild("LairSpot")
	if manualLair and manualLair:IsA("BasePart") then
		lairSpot = manualLair.Position - Vector3.new(0, manualLair.Size.Y / 2, 0)
	end

	local forest = findForest()
	if not forest then
		warn("[MapLayout] No model named 'Forest' in the Workspace; using the default spots.")
		return
	end

	-- Obstacles and tree trunks
	local trunkBottoms = {}
	local parts = {}
	for _, d in ipairs(forest:GetDescendants()) do
		if d:IsA("BasePart") and d.CanCollide and d.Transparency < 0.9 then
			local lo, hi = bounds(d)
			table.insert(parts, { lo, hi, d })
			if d.Name:find("Trunk") then
				table.insert(trunkBottoms, lo.Y)
			end
		end
	end
	table.sort(trunkBottoms)
	local groundY = trunkBottoms[math.max(1, math.floor(#trunkBottoms / 2))] or 0
	local obstacles = {}
	local trunks = {}
	local minX, maxX, minZ, maxZ = math.huge, -math.huge, math.huge, -math.huge
	for _, p in ipairs(parts) do
		local lo, hi = p[1], p[2]
		-- Standing on the ground and taller than a step
		if hi.Y - lo.Y >= 3 and lo.Y < groundY + 14 and hi.Y > groundY + 3 then
			table.insert(obstacles, p)
			if p[3].Name:find("Trunk") then
				local c = (lo + hi) / 2
				table.insert(trunks, c)
				minX, maxX = math.min(minX, c.X), math.max(maxX, c.X)
				minZ, maxZ = math.min(minZ, c.Z), math.max(maxZ, c.Z)
			end
		end
	end
	if #trunks == 0 then
		local cf, size = forest:GetBoundingBox()
		minX, maxX = cf.Position.X - size.X / 2, cf.Position.X + size.X / 2
		minZ, maxZ = cf.Position.Z - size.Z / 2, cf.Position.Z + size.Z / 2
	end
	local top = groundY + 300

	local function clearance(x: number, z: number): number
		local best = math.huge
		for _, o in ipairs(obstacles) do
			local lo, hi = o[1], o[2]
			local dx = math.max(lo.X - x, 0, x - hi.X)
			local dz = math.max(lo.Z - z, 0, z - hi.Z)
			local d = dx * dx + dz * dz
			if d < best then
				best = d
			end
		end
		return math.sqrt(best)
	end
	local function density(x: number, z: number, r: number): number
		local n, r2 = 0, r * r
		for _, t in ipairs(trunks) do
			if (t.X - x) ^ 2 + (t.Z - z) ^ 2 < r2 then
				n += 1
			end
		end
		return n
	end

	-- Score every grid point once
	local grid = {}
	local rows = 0
	for x = minX - 60, maxX + 60, GRID_STEP do
		for z = minZ - 60, maxZ + 60, GRID_STEP do
			local c = clearance(x, z)
			if c >= SPAWN_CLEARANCE then
				table.insert(grid, { X = x, Z = z, Clear = c })
			end
		end
		rows += 1
		if rows % 10 == 0 then
			task.wait() -- keep the server responsive while it maps
		end
	end

	-- Remember the forest's extent (WorldBuilder grows the map around it)
	forestBounds = { MinX = minX, MaxX = maxX, MinZ = minZ, MaxZ = maxZ, GroundY = groundY, Forest = forest }

	-- Spawn: a tree-surrounded clearing near the middle of the forest
	local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
	local best, bestScore = nil, -math.huge
	for _, g in ipairs(grid) do
		local d = math.sqrt((g.X - cx) ^ 2 + (g.Z - cz) ^ 2)
		local score = density(g.X, g.Z, DENSITY_RADIUS_SPAWN) * 10 - d * 0.04
		if score > bestScore then
			local ground = groundAt(g.X, g.Z, top)
			if ground and flatEnough(ground, 6, top) then
				best, bestScore = ground, score
			end
		end
	end
	spawnSpot = best
end

-- Maps the forest once; anyone asking while it's busy waits for the result.
local computing = false
local function compute()
	if computed then
		return
	end
	if computing then
		while not computed do
			task.wait()
		end
		return
	end
	computing = true
	local ok, err = pcall(computeNow)
	if not ok then
		warn("[MapLayout]", err)
	end
	computed = true
end

-- The forest's extent: { MinX, MaxX, MinZ, MaxZ, GroundY, Forest } (or nil).
function MapLayout.ForestBounds(): { [string]: any }?
	compute()
	return forestBounds
end

-- Ground position for the mirror lair: your LairSpot part, or the floor of
-- the mountain cave (nil = let CloneHan decide).
function MapLayout.LairSpot(): Vector3?
	compute()
	if lairSpot then
		return lairSpot
	end
	local world = require(script.Parent:WaitForChild("WorldBuilder")).Build()
	return world and world.Lair or nil
end

-- Ground position for the spawn (nil = leave the spawn where it is).
function MapLayout.SpawnSpot(): Vector3?
	compute()
	return spawnSpot
end

-- Moves the spawn into the forest (unless you placed it yourself).
function MapLayout.ApplySpawn()
	local spot = MapLayout.SpawnSpot()
	local spawns = {}
	for _, d in ipairs(workspace:GetDescendants()) do
		if d:IsA("SpawnLocation") then
			table.insert(spawns, d)
		end
	end
	for _, s in ipairs(spawns) do
		if s:GetAttribute("Manual") == true then
			return -- you placed it: leave it
		end
	end
	if not spot then
		return
	end
	local main = spawns[1]
	if not main then
		main = Instance.new("SpawnLocation")
		main.Name = "SpawnLocation"
		main.Size = Vector3.new(12, 1, 12)
		main.Anchored = true
		main.Neutral = true
		main.Parent = workspace
	end
	-- Only one spawn: the forest one
	for i = 2, #spawns do
		spawns[i].Enabled = false
	end
	main.Enabled = true
	main.Neutral = true
	main.Material = Enum.Material.Slate
	main.Color = Color3.fromRGB(92, 84, 72)
	main.Transparency = 0
	local face = MapLayout.LairSpot()
	local look = face and Vector3.new(face.X, spot.Y, face.Z) or (spot + Vector3.zAxis)
	main.CFrame = CFrame.lookAt(spot + Vector3.new(0, main.Size.Y / 2, 0), look + Vector3.new(0, main.Size.Y / 2, 0))
end

return MapLayout
