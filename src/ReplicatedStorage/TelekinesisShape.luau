-- Shared math for telekinesis rocks, so the server (which aims and hits)
-- and every client (which draws the rocks) agree on where each rock is.
local TelekinesisShape = {}

TelekinesisShape.RISE_TIME = 0.45 -- seconds for a rock to lift into orbit

-- Where rock `index` orbits around the caster at server time `t`.
function TelekinesisShape.OrbitPos(center: Vector3, index: number, t: number): Vector3
	local angle = index * 2.4 + t * 1.3 -- golden-angle spacing, slow spin
	local radius = 3.6 + (index % 3) * 0.8
	local height = 1.6 + (index % 4) * 0.7 + math.sin(t * 2 + index) * 0.3
	return center + Vector3.new(math.cos(angle) * radius, height, math.sin(angle) * radius)
end

-- Position including the lift from the ground when it was just torn up.
function TelekinesisShape.Pos(center: Vector3, index: number, t: number, ground: Vector3, born: number): Vector3
	local orbit = TelekinesisShape.OrbitPos(center, index, t)
	local a = math.clamp((t - born) / TelekinesisShape.RISE_TIME, 0, 1)
	a = 1 - (1 - a) ^ 3
	return ground:Lerp(orbit, a) + Vector3.new(0, math.sin(a * math.pi) * 1.5, 0)
end

return TelekinesisShape
