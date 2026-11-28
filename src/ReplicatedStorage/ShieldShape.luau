-- Shared layout for the hexagon shield (Frieren-style defensive magic).
-- The server uses it for the invisible hit boxes, clients for the visuals,
-- so both always agree on where the shield is.
--
-- The shield is a curved patch of hexagon cells on a sphere of radius
-- CURVE_RADIUS, standing DISTANCE studs in front of the caster.
local ShieldShape = {}

ShieldShape.CELL_RADIUS = 0.62 -- hexagon corner radius
ShieldShape.RINGS = 3 -- 3 rings around the center = 37 cells
ShieldShape.CURVE_RADIUS = 9
ShieldShape.DISTANCE = 3.4
ShieldShape.HEIGHT = 0.6 -- center height above the root part

-- Axial hex coordinates of every cell, center first, with its ring number.
function ShieldShape.Cells(): { { q: number, r: number, ring: number, x: number, y: number } }
	local cells = {}
	local R = ShieldShape.RINGS
	local size = ShieldShape.CELL_RADIUS
	for q = -R, R do
		for r = math.max(-R, -q - R), math.min(R, -q + R) do
			local ring = math.max(math.abs(q), math.abs(r), math.abs(-q - r))
			-- Pointy-top layout
			local x = size * math.sqrt(3) * (q + r / 2)
			local y = size * 1.5 * r
			table.insert(cells, { q = q, r = r, ring = ring, x = x, y = y })
		end
	end
	table.sort(cells, function(a, b)
		return a.ring < b.ring
	end)
	return cells
end

-- Shield center frame: in front of the caster, facing the aim (horizontal).
-- The shield's face looks along the returned CFrame's LookVector.
function ShieldShape.GetCFrame(rootCF: CFrame, aimAt: Vector3?, flying: boolean?): CFrame
	local pos = rootCF.Position
	local dir = rootCF.LookVector
	if aimAt then
		local d = aimAt - pos
		local flat = Vector3.new(d.X, 0, d.Z)
		if flat.Magnitude > 0.5 then
			-- Let the shield tilt a little up/down toward the aim.
			local pitch = math.clamp(d.Y / math.max(flat.Magnitude, 1), -0.5, 0.5)
			dir = (flat.Unit + Vector3.new(0, pitch, 0)).Unit
		end
	end
	local center = pos + dir * ShieldShape.DISTANCE + Vector3.new(0, ShieldShape.HEIGHT, 0)
	return CFrame.lookAt(center, center + dir)
end

-- Where a cell sits on the curved surface, relative to the shield frame.
-- The cell's own -Z faces outward.
function ShieldShape.CellOffset(x: number, y: number): CFrame
	local Rs = ShieldShape.CURVE_RADIUS
	return CFrame.new(0, 0, Rs) * CFrame.Angles(y / Rs, -x / Rs, 0) * CFrame.new(0, 0, -Rs)
end

return ShieldShape
