-- Grows the map around your Forest when the server starts.
--
--   Mountain + cave : a rocky mountain beyond the forest. A torch-lit tunnel
--                     leads into a crystal cavern; the mirror shrine (the
--                     lair) stands on the cavern floor.
--   Stonefield      : an open, rocky plain where the Stone Colossus sleeps,
--                     looking like nothing more than a huge boulder.
--   Old ruins       : broken pillars and a fallen arch to stumble upon.
--   Groves & paths  : copies of your own trees spread across the new land,
--                     and dirt paths from the forest to each place.
--
-- Everything is generated (terrain + parts in Workspace.World), so your
-- Forest itself is never changed. Build() runs once and returns where things
-- are: { Lair, CaveEntrance, BossHome, Ruins }.
local MapLayout = require(script.Parent:WaitForChild("MapLayout"))

local WorldBuilder = {}

local MOUNTAIN_RADIUS = 140
local CHAMBER_RADIUS = 50
local CHAMBER_LIFT = 12 -- chamber sphere center above the floor
local TUNNEL_WIDTH, TUNNEL_HEIGHT = 18, 18
local FIELD_RADIUS = 120
local RUINS_RADIUS = 50
local MARGIN = 90 -- gap between the forest's trees and a new place

local built = false
local building = false
local result: { [string]: any }? = nil

local terrain = workspace.Terrain
local rng = Random.new(20260601) -- same world every time

local function folder(): Folder
	local f = workspace:FindFirstChild("World")
	if not f then
		f = Instance.new("Folder")
		f.Name = "World"
		f.Parent = workspace
	end
	return f :: Folder
end

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = props.Parent or folder()
	return p
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

------------------------------------------------------------ ground
local function groundPatch(center: Vector3, size: number, material: Enum.Material)
	-- Top of the new ground sits 1 stud above the baseplate
	terrain:FillBlock(CFrame.new(center.X, -1.5, center.Z), Vector3.new(size, 5, size), material)
end

local function path(from: Vector3, to: Vector3, width: number)
	local a, b = flat(from), flat(to)
	local length = (b - a).Magnitude
	if length < 1 then
		return
	end
	local mid = (a + b) / 2
	terrain:FillBlock(CFrame.lookAt(Vector3.new(mid.X, -1.4, mid.Z), Vector3.new(b.X, -1.4, b.Z)), Vector3.new(width, 5, length), Enum.Material.Ground)
end

------------------------------------------------------------ mountain + cave
local function buildMountain(center: Vector3, towardForest: Vector3): (Vector3, Vector3)
	local m = Vector3.new(center.X, 0, center.Z)
	-- The bulk of the mountain and a few lumps so it isn't a perfect dome
	terrain:FillBall(m + Vector3.new(0, -30, 0), MOUNTAIN_RADIUS * 0.93, Enum.Material.Rock)
	for i = 1, 7 do
		local a = (i / 7) * math.pi * 2 + rng:NextNumber(-0.3, 0.3)
		local r = MOUNTAIN_RADIUS * rng:NextNumber(0.45, 0.75)
		local c = m + Vector3.new(math.cos(a) * r, rng:NextNumber(-25, 10), math.sin(a) * r)
		terrain:FillBall(c, rng:NextNumber(55, 80), i % 2 == 0 and Enum.Material.Slate or Enum.Material.Rock)
	end
	terrain:FillBall(m + Vector3.new(rng:NextNumber(-30, 30), 55, rng:NextNumber(-30, 30)), 58, Enum.Material.Rock)
	-- Grassy skirt around the foot
	for i = 1, 10 do
		local a = (i / 10) * math.pi * 2
		local c = m + Vector3.new(math.cos(a) * MOUNTAIN_RADIUS * 0.95, -16, math.sin(a) * MOUNTAIN_RADIUS * 0.95)
		terrain:FillBall(c, rng:NextNumber(26, 36), Enum.Material.LeafyGrass)
	end

	-- The cavern, with a flat stone floor at ground level
	local chamber = m + Vector3.new(0, CHAMBER_LIFT, 0)
	terrain:FillBall(chamber, CHAMBER_RADIUS, Enum.Material.Air)
	terrain:FillBlock(CFrame.new(m.X, -5, m.Z), Vector3.new(CHAMBER_RADIUS * 2.2, 10, CHAMBER_RADIUS * 2.2), Enum.Material.Slate)

	-- The tunnel out toward the forest
	local dir = towardForest.Unit
	local tunnelLength = MOUNTAIN_RADIUS + 30
	local tunnelMid = m + dir * (tunnelLength / 2 + CHAMBER_RADIUS * 0.4)
	local tunnelCF = CFrame.lookAt(tunnelMid + Vector3.new(0, TUNNEL_HEIGHT / 2, 0), tunnelMid + Vector3.new(0, TUNNEL_HEIGHT / 2, 0) + dir)
	terrain:FillBlock(tunnelCF, Vector3.new(TUNNEL_WIDTH, TUNNEL_HEIGHT, tunnelLength), Enum.Material.Air)
	-- Rounded tunnel roof
	for t = 0, tunnelLength, 12 do
		local p = tunnelMid - dir * (tunnelLength / 2) + dir * t
		terrain:FillBall(p + Vector3.new(0, TUNNEL_HEIGHT - 3, 0), TUNNEL_WIDTH * 0.55, Enum.Material.Air)
	end
	local floorCF = CFrame.lookAt(tunnelMid + Vector3.new(0, -5, 0), tunnelMid + Vector3.new(0, -5, 0) + dir)
	terrain:FillBlock(floorCF, Vector3.new(TUNNEL_WIDTH + 4, 10, tunnelLength), Enum.Material.Slate)

	-- Where the tunnel meets the open air: walk inward from the far end until
	-- there is rock overhead
	local entrance = m + dir * (MOUNTAIN_RADIUS + CHAMBER_RADIUS * 0.4)
	for t = MOUNTAIN_RADIUS + 40, CHAMBER_RADIUS, -6 do
		local p = m + dir * t
		local up = workspace:Raycast(p + Vector3.new(0, 4, 0), Vector3.new(0, 80, 0))
		if up and up.Instance == terrain then
			entrance = p
			break
		end
	end

	-- Cave lighting: crystals around the cavern wall, torches along the tunnel
	local cave = Instance.new("Model")
	cave.Name = "MirrorCave"
	cave.Parent = folder()
	local crystalColors = { Color3.fromRGB(150, 110, 255), Color3.fromRGB(110, 200, 255), Color3.fromRGB(200, 140, 255) }
	for i = 1, 14 do
		local a = (i / 14) * math.pi * 2
		local r = CHAMBER_RADIUS - 1 -- set into the cavern wall
		local h = rng:NextNumber(1, 22)
		local horiz = math.sqrt(math.max(0, r * r - (h - CHAMBER_LIFT) ^ 2))
		local pos = m + Vector3.new(math.cos(a) * horiz, h, math.sin(a) * horiz)
		-- Skip the tunnel mouth
		if flat(pos - m).Unit:Dot(dir) < 0.85 then
			local color = crystalColors[(i % #crystalColors) + 1]
			for k = 1, 3 do
				local c = part({
					Name = "Crystal",
					Material = Enum.Material.Neon,
					Color = color,
					Size = Vector3.new(rng:NextNumber(1, 2), rng:NextNumber(3, 7), rng:NextNumber(1, 2)),
					CanCollide = false,
					CFrame = CFrame.new(pos + Vector3.new(rng:NextNumber(-2, 2), 0, rng:NextNumber(-2, 2)))
						* CFrame.Angles(rng:NextNumber(-0.5, 0.5), rng:NextNumber(0, 6), rng:NextNumber(-0.5, 0.5)),
					Parent = cave,
				})
				if k == 1 then
					local l = Instance.new("PointLight")
					l.Color = color
					l.Range = 22
					l.Brightness = 1.6
					l.Shadows = true
					l.Parent = c
				end
			end
		end
	end
	-- Hanging stone teeth from the ceiling
	for _ = 1, 16 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(10, CHAMBER_RADIUS - 14)
		local top = CHAMBER_LIFT + math.sqrt(math.max(0, CHAMBER_RADIUS ^ 2 - r * r)) - 1
		local len = rng:NextNumber(5, 12)
		part({
			Name = "Stalactite",
			Material = Enum.Material.Slate,
			Color = Color3.fromRGB(90, 86, 82),
			Size = Vector3.new(2.4, len, 2.4),
			CFrame = CFrame.new(m + Vector3.new(math.cos(a) * r, top - len / 2, math.sin(a) * r)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0),
			CanCollide = false,
			Parent = cave,
		})
	end
	-- Torches on both tunnel walls
	local right = dir:Cross(Vector3.yAxis).Unit
	local tunnelStart = m + dir * (CHAMBER_RADIUS * 0.9)
	local tunnelEnd = entrance + dir * 6
	local n = math.max(2, math.floor((tunnelEnd - tunnelStart).Magnitude / 22))
	for i = 0, n do
		local p = tunnelStart:Lerp(tunnelEnd, i / n)
		for _, side in ipairs({ -1, 1 }) do
			local base = p + right * side * (TUNNEL_WIDTH / 2 - 1.2) + Vector3.new(0, 7, 0)
			local stick = part({
				Name = "Torch",
				Material = Enum.Material.Wood,
				Color = Color3.fromRGB(80, 55, 35),
				Size = Vector3.new(0.5, 2.6, 0.5),
				CFrame = CFrame.new(base) * CFrame.Angles(0, 0, side * 0.35),
				CanCollide = false,
				Parent = cave,
			})
			local fire = Instance.new("Fire")
			fire.Size = 3
			fire.Heat = 6
			fire.Color = Color3.fromRGB(255, 150, 60)
			fire.SecondaryColor = Color3.fromRGB(255, 220, 120)
			fire.Parent = stick
			local l = Instance.new("PointLight")
			l.Color = Color3.fromRGB(255, 170, 90)
			l.Range = 18
			l.Brightness = 1.4
			l.Parent = stick
		end
	end
	-- Two standing stones marking the cave mouth
	for _, side in ipairs({ -1, 1 }) do
		part({
			Name = "MarkerStone",
			Material = Enum.Material.Slate,
			Color = Color3.fromRGB(96, 92, 88),
			Size = Vector3.new(4, 16, 4),
			CFrame = CFrame.new(entrance + dir * 14 + right * side * (TUNNEL_WIDTH / 2 + 5) + Vector3.new(0, 7, 0)) * CFrame.Angles(0, 0, side * 0.08),
			Parent = cave,
		})
	end
	return m, entrance
end

------------------------------------------------------------ stonefield
local function buildStonefield(center: Vector3)
	local c = Vector3.new(center.X, 0, center.Z)
	groundPatch(c, FIELD_RADIUS * 2.2, Enum.Material.Ground)
	-- Rocky mounds and scattered boulders
	for _ = 1, 26 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(30, FIELD_RADIUS)
		local p = c + Vector3.new(math.cos(a) * r, 0, math.sin(a) * r)
		local big = rng:NextNumber() < 0.3
		terrain:FillBall(p + Vector3.new(0, big and -6 or -2, 0), big and rng:NextNumber(9, 15) or rng:NextNumber(3, 6),
			rng:NextNumber() < 0.5 and Enum.Material.Rock or Enum.Material.Basalt)
	end
	for _ = 1, 10 do
		local a = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(20, FIELD_RADIUS * 1.1)
		terrain:FillBall(c + Vector3.new(math.cos(a) * r, -3, math.sin(a) * r), rng:NextNumber(10, 18), Enum.Material.Grass)
	end
end

------------------------------------------------------------ ruins
local function buildRuins(center: Vector3)
	local c = Vector3.new(center.X, 1, center.Z)
	groundPatch(c, RUINS_RADIUS * 3, Enum.Material.LeafyGrass)
	terrain:FillCylinder(CFrame.new(c - Vector3.new(0, 1.5, 0)), 3, RUINS_RADIUS * 0.7, Enum.Material.Cobblestone)
	local ruins = Instance.new("Model")
	ruins.Name = "OldRuins"
	ruins.Parent = folder()
	local stone = Color3.fromRGB(150, 142, 128)
	for i = 1, 10 do
		local a = (i / 10) * math.pi * 2
		local p = c + Vector3.new(math.cos(a) * RUINS_RADIUS * 0.6, 0, math.sin(a) * RUINS_RADIUS * 0.6)
		if rng:NextNumber() < 0.3 then
			-- A toppled pillar
			part({
				Name = "FallenPillar", Material = Enum.Material.Cobblestone, Color = stone,
				Size = Vector3.new(4, 4, rng:NextNumber(10, 18)),
				CFrame = CFrame.new(p + Vector3.new(0, 2, 0)) * CFrame.Angles(0, rng:NextNumber(0, 6), 0), Parent = ruins,
			})
		else
			local h = rng:NextNumber(6, 20)
			part({
				Name = "Pillar", Material = Enum.Material.Cobblestone, Color = stone,
				Size = Vector3.new(4, h, 4), CFrame = CFrame.new(p + Vector3.new(0, h / 2, 0)) * CFrame.Angles(0, a, rng:NextNumber(-0.06, 0.06)), Parent = ruins,
			})
			part({
				Name = "Capital", Material = Enum.Material.Slate, Color = stone:Lerp(Color3.new(0, 0, 0), 0.15),
				Size = Vector3.new(5.5, 1.2, 5.5), CFrame = CFrame.new(p + Vector3.new(0, h + 0.4, 0)) * CFrame.Angles(0, a, 0), Parent = ruins,
			})
		end
	end
	-- A broken arch in the middle, with a moss-covered altar
	for _, side in ipairs({ -1, 1 }) do
		part({ Name = "ArchLeg", Material = Enum.Material.Cobblestone, Color = stone, Size = Vector3.new(4, 22, 4),
			CFrame = CFrame.new(c + Vector3.new(side * 9, 11, 0)), Parent = ruins })
	end
	part({ Name = "ArchTop", Material = Enum.Material.Cobblestone, Color = stone, Size = Vector3.new(14, 3.5, 4),
		CFrame = CFrame.new(c + Vector3.new(-3, 22.5, 0)) * CFrame.Angles(0, 0, -0.12), Parent = ruins })
	part({ Name = "Altar", Material = Enum.Material.Slate, Color = stone, Size = Vector3.new(7, 3, 4),
		CFrame = CFrame.new(c + Vector3.new(0, 1.5, 7)), Parent = ruins })
	part({ Name = "Moss", Material = Enum.Material.Grass, Color = Color3.fromRGB(86, 120, 58), Size = Vector3.new(6, 0.4, 3.4),
		CFrame = CFrame.new(c + Vector3.new(0, 3.1, 7)), Parent = ruins })
	-- A faintly glowing rune on the altar
	local rune = part({ Name = "Rune", Material = Enum.Material.Neon, Color = Color3.fromRGB(160, 120, 255), Size = Vector3.new(1.6, 0.1, 1.6),
		CFrame = CFrame.new(c + Vector3.new(0, 3.35, 7)), CanCollide = false, Parent = ruins })
	local l = Instance.new("PointLight")
	l.Color = rune.Color
	l.Range = 12
	l.Parent = rune
end

------------------------------------------------------------ groves
local function treeTemplates(forest: Instance?): { Model }
	local list = {}
	if not forest then
		return list
	end
	for _, c in ipairs(forest:GetChildren()) do
		local n = c.Name:lower()
		if c:IsA("Model") and n:find("tree") and not n:find("fallen") and #c:GetDescendants() < 80 then
			table.insert(list, c)
		end
	end
	return list
end

local function plantTree(template: Model, x: number, z: number, parent: Instance)
	local tree = template:Clone()
	local pivot = tree:GetPivot()
	local cf, size = tree:GetBoundingBox()
	local bottom = cf.Position.Y - size.Y / 2
	local sink = pivot.Position.Y - bottom -- pivot height above the tree's base
	local scale = rng:NextNumber(0.85, 1.2)
	pcall(function()
		tree:ScaleTo(scale)
	end)
	tree:PivotTo(CFrame.new(x, 1 + sink * scale - 1, z) * CFrame.Angles(0, rng:NextNumber(0, math.pi * 2), 0))
	for _, d in ipairs(tree:GetDescendants()) do
		if d:IsA("BasePart") then
			d.Anchored = true
		elseif d:IsA("Script") or d:IsA("LocalScript") then
			d:Destroy()
		end
	end
	tree.Parent = parent
end

------------------------------------------------------------ the whole land
local MAP_HALF = 1000 -- the map covers -1000..1000 (the baseplate's size)
local MAP_TREES = 150 -- trees spread over the land between places
local EDGE_TREES = 90 -- the tree line along the edge hills

-- A grass floor under everything, gentle hills dotted around, and higher
-- hills along the edges so the world ends in slopes
local function connectLand(_fc: Vector3, minX: number, maxX: number, minZ: number, maxZ: number)
	-- Top at 0.2: just below the forest's own ground tiles, over the baseplate
	terrain:FillBlock(CFrame.new(0, -2.3, 0), Vector3.new(MAP_HALF * 2, 5, MAP_HALF * 2), Enum.Material.LeafyGrass)
	-- Patches of plain grass and earth so it isn't one flat color
	for _ = 1, 60 do
		local x, z = rng:NextNumber(-MAP_HALF, MAP_HALF), rng:NextNumber(-MAP_HALF, MAP_HALF)
		if not (x > minX - 20 and x < maxX + 20 and z > minZ - 20 and z < maxZ + 20) then
			terrain:FillCylinder(CFrame.new(x, -1.6, z), 4, rng:NextNumber(15, 45), rng:NextNumber() < 0.7 and Enum.Material.Grass or Enum.Material.Ground)
		end
	end
	-- Low rolling hills in the open land
	for _ = 1, 26 do
		local x, z = rng:NextNumber(-MAP_HALF + 120, MAP_HALF - 120), rng:NextNumber(-MAP_HALF + 120, MAP_HALF - 120)
		if not (x > minX - 80 and x < maxX + 80 and z > minZ - 80 and z < maxZ + 80) then
			local r = rng:NextNumber(30, 70)
			terrain:FillBall(Vector3.new(x, -r * 0.75, z), r, Enum.Material.Grass)
		end
	end
	-- Edge hills: a ring of big grassy mounds all the way round
	local step = 80
	for s = -MAP_HALF, MAP_HALF, step do
		for _, pos in ipairs({ Vector3.new(s, 0, -MAP_HALF), Vector3.new(s, 0, MAP_HALF), Vector3.new(-MAP_HALF, 0, s), Vector3.new(MAP_HALF, 0, s) }) do
			local r = rng:NextNumber(70, 110)
			terrain:FillBall(pos + Vector3.new(rng:NextNumber(-20, 20), -r * 0.45, rng:NextNumber(-20, 20)), r, Enum.Material.Grass)
		end
		task.wait()
	end
end

------------------------------------------------------------ build
local function buildNow(): { [string]: any }
	local b = MapLayout.ForestBounds()
	local minX, maxX, minZ, maxZ = -200, 200, -200, 200
	local forest = nil
	if b then
		minX, maxX, minZ, maxZ, forest = b.MinX, b.MaxX, b.MinZ, b.MaxZ, b.Forest
	end
	local fc = Vector3.new((minX + maxX) / 2, 0, (minZ + maxZ) / 2)

	-- Which sides of the forest have the most room on the baseplate
	local sides = {
		{ Dir = Vector3.new(-1, 0, 0), Edge = minX, Room = minX + 1024 },
		{ Dir = Vector3.new(1, 0, 0), Edge = maxX, Room = 1024 - maxX },
		{ Dir = Vector3.new(0, 0, -1), Edge = minZ, Room = minZ + 1024 },
		{ Dir = Vector3.new(0, 0, 1), Edge = maxZ, Room = 1024 - maxZ },
	}
	table.sort(sides, function(a, c)
		return a.Room > c.Room
	end)
	local function placeBeyond(side, radius: number): Vector3
		local along = side.Dir.X ~= 0 and Vector3.new(side.Edge, 0, fc.Z) or Vector3.new(fc.X, 0, side.Edge)
		return along + side.Dir * (MARGIN + radius)
	end

	local mountainCenter = placeBeyond(sides[1], MOUNTAIN_RADIUS)
	local fieldCenter = placeBeyond(sides[2], FIELD_RADIUS)
	local ruinsCenter = placeBeyond(sides[3], RUINS_RADIUS)

	-- One continuous land: a grass floor under the whole map (just below the
	-- forest's own ground, so the forest sits on it), with rolling hills
	-- around the edge so the world ends in green slopes, not a drop
	connectLand(fc, minX, maxX, minZ, maxZ)

	-- Each place's own ground on top
	groundPatch(mountainCenter - sides[1].Dir * 40, (MOUNTAIN_RADIUS + MARGIN) * 2.3, Enum.Material.LeafyGrass)
	groundPatch(fieldCenter - sides[2].Dir * 50, (FIELD_RADIUS + MARGIN) * 2.1, Enum.Material.Grass)

	local lair, entrance = buildMountain(mountainCenter, -sides[1].Dir)
	buildStonefield(fieldCenter)
	buildRuins(ruinsCenter)

	-- Dirt paths: from the forest's edge to each place, and between places
	local function forestEdge(toward: Vector3): Vector3
		local d = flat(toward - fc)
		local half = Vector3.new((maxX - minX) / 2, 0, (maxZ - minZ) / 2)
		local tx = d.X ~= 0 and half.X / math.abs(d.X) or math.huge
		local tz = d.Z ~= 0 and half.Z / math.abs(d.Z) or math.huge
		return fc + d * math.min(tx, tz)
	end
	local roads = {
		{ forestEdge(entrance), entrance, 10 },
		{ forestEdge(fieldCenter), fieldCenter, 9 },
		{ forestEdge(ruinsCenter), ruinsCenter, 7 },
		-- a loop road joining the three places around the forest
		{ entrance, fieldCenter, 7 },
		{ fieldCenter, ruinsCenter, 7 },
		{ ruinsCenter, entrance, 7 },
	}
	for _, r in ipairs(roads) do
		path(r[1], r[2], r[3])
	end

	-- Trees all over the land between the places (copies of your own trees)
	local templates = treeTemplates(forest)
	if #templates > 0 then
		local grove = Instance.new("Folder")
		grove.Name = "Groves"
		grove.Parent = folder()
		local keepClear = {
			{ mountainCenter, MOUNTAIN_RADIUS + 18 }, { fieldCenter, FIELD_RADIUS + 5 }, { ruinsCenter, RUINS_RADIUS + 8 },
			{ entrance, 40 },
		}
		local function nearRoad(p: Vector3): boolean
			for _, r in ipairs(roads) do
				local a, b = flat(r[1]), flat(r[2])
				local ab = b - a
				local t = ab.Magnitude > 0 and math.clamp((p - a):Dot(ab) / ab:Dot(ab), 0, 1) or 0
				if (p - (a + ab * t)).Magnitude < r[3] + 8 then
					return true
				end
			end
			return false
		end
		local function free(p: Vector3): boolean
			if p.X > minX - 30 and p.X < maxX + 30 and p.Z > minZ - 30 and p.Z < maxZ + 30 then
				return false -- the forest already has its trees
			end
			for _, k in ipairs(keepClear) do
				if (flat(p) - flat(k[1])).Magnitude < k[2] then
					return false
				end
			end
			return not nearRoad(p)
		end
		local planted = 0
		local tries = 0
		while planted < MAP_TREES and tries < MAP_TREES * 8 do
			tries += 1
			-- Clumped: most trees near another grove centre, some alone
			local x = rng:NextNumber(-MAP_HALF + 60, MAP_HALF - 60)
			local z = rng:NextNumber(-MAP_HALF + 60, MAP_HALF - 60)
			local p = Vector3.new(x, 0, z)
			if free(p) then
				plantTree(templates[rng:NextInteger(1, #templates)], x, z, grove)
				planted += 1
				-- A few neighbours around it
				for _ = 1, rng:NextInteger(0, 3) do
					local q = p + Vector3.new(rng:NextNumber(-22, 22), 0, rng:NextNumber(-22, 22))
					if planted < MAP_TREES and free(q) then
						plantTree(templates[rng:NextInteger(1, #templates)], q.X, q.Z, grove)
						planted += 1
					end
				end
				if planted % 10 == 0 then
					task.wait()
				end
			end
		end
		-- A thick tree line along the hills at the edge of the world
		for i = 1, EDGE_TREES do
			local a = (i / EDGE_TREES) * math.pi * 2 + rng:NextNumber(-0.02, 0.02)
			local r = MAP_HALF - rng:NextNumber(40, 90)
			local x, z = math.cos(a) * r, math.sin(a) * r
			-- square map: push the circle out to the square's edge
			local s = MAP_HALF / math.max(math.abs(math.cos(a)), math.abs(math.sin(a))) / MAP_HALF
			x, z = x * math.min(s, 1.4), z * math.min(s, 1.4)
			if free(Vector3.new(x, 0, z)) then
				plantTree(templates[rng:NextInteger(1, #templates)], x, z, grove)
			end
			if i % 10 == 0 then
				task.wait()
			end
		end
	end

	return { Lair = lair, CaveEntrance = entrance, BossHome = fieldCenter, Ruins = ruinsCenter }
end

-- Builds the world once; anyone asking while it's busy waits for it.
function WorldBuilder.Build(): { [string]: any }?
	if built then
		return result
	end
	if building then
		while not built do
			task.wait()
		end
		return result
	end
	building = true
	local ok, value = pcall(buildNow)
	if ok then
		result = value
	else
		warn("[WorldBuilder]", value)
	end
	built = true
	return result
end

return WorldBuilder
