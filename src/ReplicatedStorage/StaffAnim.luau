-- Staff animation system.
--
-- The staff hangs off the HumanoidRootPart (weld "StaffMount"). Each pose says
-- where the staff sits relative to the root, and the hands are placed on the
-- shaft with IKControl, so poses work with any avatar proportions.
--
-- The server starts moves with StaffAnim.Play(character, "Fireball", aimAt),
-- which only sets attributes. Every client animates every character from those
-- attributes: staff pose, hand IK, head look, equip fade, magic circles,
-- swipe trails and camera shake. The server never moves the staff; it uses the
-- same math (StaffAnim.GetCirclePoint / GetTip) to know where spells come out.
--
-- Root space: X = right, Y = up (0 = waist), -Z = forward. Staff space: Y runs
-- along the shaft (pommel at -3.25, orb at +3.35 unless the staff overrides
-- it with an "OrbY" attribute).
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local StaffAnim = {}

StaffAnim.ORB_Y = 3.35
StaffAnim.CIRCLE_OFFSET = 1.1 -- staff circles sit this far past the orb
StaffAnim.HAND_REACH = 1.8 -- shoulder to hand when casting from the hand
StaffAnim.HAND_CIRCLE = 1.2 -- hand circles sit this far past the hand

local ATTR_MOVE = "StaffMove"
local ATTR_START = "StaffMoveStart"
local ATTR_AIM = "StaffAim"
local ATTR_EQUIPPED = "StaffEquipped"
local ATTR_CIRCLE = "CastCircle"
local ATTR_CIRCLE_SIZE = "CastCircleSize"
local ATTR_CIRCLE_START = "CastCircleStart"
local ATTR_CIRCLE_OFFSET = "CastCircleOffset"

type Pose = {
	staff: CFrame, -- staff root in root-part space
	rGrip: number, -- right hand position on the shaft (staff Y)
	lGrip: number?, -- left hand position on the shaft
	lRest: number?, -- 0..1: hold the left hand in its relaxed side position
	aim: number?, -- 0..1, how much the staff turns toward StaffAim
	kick: number?, -- recoil tilt (radians), positive = orb up
	ride: number?, -- 0..1, sitting/leaning pose
	reach: number?, -- 0..1+, left hand lets go and reaches toward StaffAim
	open: number?, -- 0..1, both hands let go and spread wide (the staff floats on its own)
	bodyPitch: number?, -- forward/back torso lean during larger casting motions
	bodyRoll: number?, -- side-to-side torso lean during sweeps
}
type Key = { t: number, ease: string?, pose: Pose }
type Move = {
	keys: { Key },
	length: number?,
	after: string?, -- move to return to when this one ends
	tremble: number?,
	face: string?, -- "side" (left shoulder to target) or "front"
	idleBob: boolean?,
	trail: { number }?, -- { start, end } window for the staff swipe trail
	shake: { { number } }?, -- { start, end, strength } camera shake windows
}

local function variant(base: Pose, changes: { [string]: any }): Pose
	local p = table.clone(base)
	for k, v in pairs(changes) do
		(p :: any)[k] = v
	end
	return p
end

-- Staff CFrame with the point `rGrip` along the shaft at `grip`, pointing `dir`.
local function pointing(grip: Vector3, dir: Vector3, rGrip: number): CFrame
	dir = dir.Unit
	local right = dir:Cross(Vector3.yAxis)
	if right.Magnitude < 1e-3 then
		right = Vector3.xAxis
	end
	return CFrame.fromMatrix(grip, right.Unit, dir) * CFrame.new(0, -rGrip, 0)
end

-- Where the hands hold the shaft. Every on-foot pose uses the SAME spots,
-- so the hand never slides along the staff between moves:
--   GRIP_R: right hand, on the leather grip
--   GRIP_L: left hand (two-handed poses), just above the grip on the shaft
local GRIP_R = -1.0
local GRIP_L = 0.4

-- Resting: upright at the right side, pommel near the ground.
local HOLD: Pose = {
	staff = CFrame.new(1.2, 0.25, -0.4) * CFrame.Angles(0, 0, -0.06),
	rGrip = GRIP_R,
}

-- Side-on stance (left shoulder toward the target): staff held level at the
-- waist with both hands, rear hand on the grip, front hand just ahead of it.
-- CFrame.Angles(0, 0, pi/2) points the staff along -X (toward the target).
local LEVEL = CFrame.Angles(0, 0, math.pi / 2)
local SIDE: Pose = {
	staff = CFrame.new(-0.5, -0.05, -0.95) * LEVEL,
	rGrip = GRIP_R,
	lGrip = GRIP_L,
	aim = 1,
}
local SIDE_READY = variant(SIDE, { staff = CFrame.new(-0.1, 0.05, -0.9) * LEVEL, kick = -0.06 })
local SIDE_PUSH = variant(SIDE, { staff = CFrame.new(-0.85, -0.05, -0.95) * LEVEL })
local SIDE_KICK = variant(SIDE, { staff = CFrame.new(-0.25, 0.02, -0.95) * LEVEL, kick = 0.3 })

-- One-handed swipe (spirits / cutting magic): wind-up to the front-right, then
-- sweep across the front from right to left. All Z values are negative so the
-- staff stays in front of the body the whole time. lRest = 1 parks the left
-- hand in its relaxed position so it doesn't flail during a one-handed move.
local SWIPE_WIND: Pose = { staff = pointing(Vector3.new(1.3, 0.3, -0.65), Vector3.new(0.6, 0.2, -0.8), GRIP_R), rGrip = GRIP_R, lRest = 1 }
local SWIPE_MID: Pose = { staff = pointing(Vector3.new(0.3, 0.15, -1.2), Vector3.new(-0.3, 0.1, -0.95), GRIP_R), rGrip = GRIP_R, lRest = 1 }
local SWIPE_END: Pose = { staff = pointing(Vector3.new(-0.7, 0.1, -1.0), Vector3.new(-0.9, 0.1, -0.4), GRIP_R), rGrip = GRIP_R, lRest = 1 }
local SWIPE_FOLLOW: Pose = { staff = pointing(Vector3.new(-1.0, 0.05, -0.75), Vector3.new(-0.85, 0.0, 0.3), GRIP_R), rGrip = GRIP_R, lRest = 1 }

-- Shield: staff upright in front-right, free hand pushed out toward the barrier.
local SHIELD: Pose = {
	staff = CFrame.new(1.0, 0.55, -0.85) * CFrame.Angles(-0.12, 0, -0.05),
	rGrip = GRIP_R,
	reach = 1,
}

-- Telekinesis: staff raised upright in the right hand, free hand outstretched.
-- Telekinesis: the right hand controls the staff while the left stays relaxed.
local TK_HOLD: Pose = {
	staff = CFrame.new(0.55, 1.3, -0.7) * CFrame.Angles(-0.2, 0, -0.1),
	rGrip = GRIP_R,
	lRest = 1,
}
local TK_THROW: Pose = {
	staff = pointing(Vector3.new(0.55, 0.3, -1.0), Vector3.new(-0.05, 0.15, -1), GRIP_R),
	rGrip = GRIP_R,
	lRest = 1,
	aim = 0,
	kick = 0.25,
}
local TK_WIND_BACK: Pose = variant(TK_HOLD, {
	-- Draw the right-hand grip to the left side of the chest with the staff
	-- angled back; the sweep carries that same grip diagonally across-right.
	staff = pointing(Vector3.new(-0.3, 0.35, -0.7), Vector3.new(-0.65, 0.35, 0.68), GRIP_R),
	aim = 0,
	kick = -0.2,
})
local TK_SWEEP: Pose = variant(TK_THROW, {
	-- A diagonal left-to-right cut: right-hand IK follows this extended grip,
	-- and aim stays off so cursor tracking can't turn the swipe back into a jab.
	staff = pointing(Vector3.new(2.15, 0.9, -1.85), Vector3.new(0.72, 0.48, -0.5), GRIP_R),
	aim = 0,
	reach = 0,
	kick = 0.32,
})
local TK_FOLLOW: Pose = variant(TK_SWEEP, {
	staff = pointing(Vector3.new(2.35, 0.55, -2.15), Vector3.new(0.45, -0.12, -0.88), GRIP_R),
	kick = 0.38,
})
local TK_THROW_START: Pose = variant(TK_HOLD, {})

-- Ground slam (ice wave, golem): lift the staff high in both hands, then
-- drive its foot down into the ground in front
local STAFF_LIFT: Pose = {
	staff = pointing(Vector3.new(0.4, 1.4, -0.7), Vector3.new(0, 1, 0.1), GRIP_R),
	rGrip = GRIP_R,
	lGrip = GRIP_L,
}
local STAFF_PLANT: Pose = {
	staff = pointing(Vector3.new(0.3, -0.45, -1.35), Vector3.new(0, 1, 0.22), GRIP_R),
	rGrip = GRIP_R,
	lGrip = GRIP_L,
	kick = -0.1,
}

-- Blood tendrils: arms flung open, the staff floating upright in front of
-- the chest; with each strike it surges forward
local BLOOD_OPEN: Pose = { staff = CFrame.new(0, -1.25, -2.3) * CFrame.Angles(0.06, 0, 0), rGrip = GRIP_R, open = 1 }
local BLOOD_SURGE: Pose = { staff = CFrame.new(0, -1.05, -3.1) * CFrame.Angles(-0.2, 0, 0), rGrip = GRIP_R, open = 1 }

-- Staff spun like a wheel in front of the body (gathering a petal storm)
local function frontSpin(angle: number): Pose
	return {
		staff = CFrame.new(0.15, 0.35, -1.45) * CFrame.Angles(0, 0, angle) * CFrame.new(0, -GRIP_R - 1.2, 0),
		rGrip = GRIP_R,
	}
end
local SPIN_KEYS = {}
do
	SPIN_KEYS[1] = { t = 0, pose = HOLD }
	-- Speeds up as it charges
	local angle, t = 0, 0.15
	while t <= 3.2 do
		angle += 0.6 + t * 0.35
		table.insert(SPIN_KEYS, { t = t, pose = frontSpin(angle) })
		t += 0.08
	end
end

-- Riding the staff like a broom: shaft under the hips, nose tilted up, both
-- hands on the front of the shaft.
-- Side-saddle: the broom lies level under the hips pointing along -X, which
-- is the direction of travel (FlightHan turns the body to face 90 degrees
-- right of where you fly). Left hand holds the front of the broom, right
-- hand rests on it beside the hip.
local RIDE_CF = CFrame.new(0, -0.95, 0.05) * LEVEL
-- The right hand stays on its usual grip (at the right hip); the left hand
-- holds the front of the broom.
local RIDE: Pose = { staff = RIDE_CF, rGrip = GRIP_R, lGrip = 0.9, ride = 1 }
-- Casting while riding: right hand holds on, left hand thrusts at the target.
local RIDE_CAST: Pose = { staff = RIDE_CF, rGrip = GRIP_R, ride = 1, reach = 1 }
local RIDE_PUSH: Pose = { staff = RIDE_CF, rGrip = GRIP_R, ride = 1, reach = 1.15 }

-- Equip: twirl the staff around the right hand (on its usual grip) above
-- the shoulder as it materializes.
local function twirl(angle: number): Pose
	return {
		staff = CFrame.new(1.35, 1.0, -0.9) * CFrame.Angles(0, 0, angle) * CFrame.new(0, -GRIP_R, 0),
		rGrip = GRIP_R,
	}
end

local MOVES: { [string]: Move } = {
	Hold = { keys = { { t = 0, pose = HOLD } }, idleBob = true },

	Equip = {
		length = 1.0,
		keys = {
			{ t = 0, pose = twirl(0) },
			{ t = 0.15, pose = twirl(2.1) },
			{ t = 0.3, pose = twirl(4.2) },
			{ t = 0.45, ease = "out", pose = twirl(math.pi * 2) },
			{ t = 0.8, ease = "inout", pose = HOLD },
			{ t = 1.0, pose = HOLD },
		},
	},

	Unequip = {
		length = 0.7,
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.3, ease = "out", pose = twirl(0.4) },
			{ t = 0.7, pose = twirl(1.2) },
		},
	},

	-- Level the staff side-on, charge in the circle, fire with a recoil kick.
	Fireball = {
		length = 1.7,
		face = "side",
		shake = { { 0.8, 1.15, 0.5 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.25, ease = "out", pose = SIDE_READY },
			{ t = 0.75, ease = "inout", pose = SIDE },
			{ t = 0.82, ease = "out", pose = SIDE_PUSH },
			{ t = 0.9, ease = "out", pose = SIDE_KICK },
			{ t = 1.25, ease = "inout", pose = SIDE },
			{ t = 1.7, ease = "inout", pose = HOLD },
		},
	},

	-- Holding E after a fireball: stay braced while circles fire around you.
	Barrage = {
		face = "side",
		tremble = 0.03,
		shake = { { 0, 1e9, 0.18 } },
		keys = {
			{ t = 0, pose = SIDE },
			{ t = 0.15, ease = "out", pose = SIDE_PUSH },
		},
	},

	-- Same stance, held while the beam channels.
	Channel = {
		face = "side",
		tremble = 0.045,
		shake = { { 0.15, 1e9, 0.12 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.2, ease = "out", pose = SIDE_PUSH },
		},
	},

	StormWindup = {
		length = 0.5,
		after = "Channel",
		face = "side",
		shake = { { 0.35, 0.5, 0.16 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.22, ease = "out", pose = SIDE_READY },
			{ t = 0.5, ease = "inout", pose = SIDE_PUSH },
		},
	},

	-- Tap R: quick thrust, the Zoltraak fires after a readable draw-back.
	Zoltraak = {
		length = 1.1,
		face = "side",
		shake = { { 0.3, 0.55, 0.6 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.15, ease = "out", pose = SIDE_READY },
			{ t = 0.38, ease = "inout", pose = SIDE_PUSH },
			{ t = 0.46, ease = "out", pose = variant(SIDE_KICK, { kick = 0.4 }) },
			{ t = 0.7, ease = "inout", pose = SIDE },
			{ t = 1.1, ease = "inout", pose = HOLD },
		},
	},

	-- One-handed swipe; spirits peel off the tip between 0.42s and 0.6s.
	Summon = {
		length = 1.6,
		face = "side",
		trail = { 0.34, 0.72 },
		shake = { { 0.46, 0.7, 0.35 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.28, ease = "out", pose = SWIPE_WIND },
			{ t = 0.36, pose = SWIPE_WIND },
			{ t = 0.47, ease = "in", pose = SWIPE_MID },
			{ t = 0.57, ease = "out", pose = SWIPE_END },
			{ t = 0.7, ease = "out", pose = SWIPE_FOLLOW },
			{ t = 1.1, pose = SWIPE_FOLLOW },
			{ t = 1.6, ease = "inout", pose = HOLD },
		},
	},

	-- Facing the barrier, staff planted, palm out.
	Shield = {
		face = "front",
		tremble = 0.015,
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.18, ease = "out", pose = SHIELD },
		},
	},

	-- Telekinesis: staff raised in the right hand, left hand reaching out
	-- to hold the rocks; then a hard throwing push.
	TKHold = {
		tremble = 0.02,
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.2, ease = "out", pose = TK_HOLD },
		},
	},
	TKThrow = {
		length = 1.35,
		trail = { 0.42, 1.05 },
		shake = { { 0.62, 0.86, 0.45 } },
		keys = {
			{ t = 0, pose = TK_THROW_START },
			{ t = 0.16, ease = "out", pose = TK_WIND_BACK },
			{ t = 0.34, pose = TK_WIND_BACK },
			{ t = 0.62, ease = "inout", pose = TK_SWEEP },
			{ t = 0.78, ease = "out", pose = TK_FOLLOW },
			{ t = 0.98, pose = TK_FOLLOW },
			{ t = 1.35, ease = "inout", pose = HOLD },
		},
	},
	-- Golem (creator spell): staff held high in the right hand, the free hand
	-- points down at the ground where the circle opens (StaffAim is set to that
	-- spot), trembling while the golem drags itself out of the earth.
	-- Golem: lift the staff and drive it into the ground; hold it planted
	-- (trembling) while the golem claws its way out
	GolemSummon = {
		length = 3.0,
		face = "front",
		tremble = 0.02,
		shake = { { 0.45, 0.7, 0.6 }, { 0.9, 2.4, 0.3 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.3, ease = "out", pose = STAFF_LIFT },
			{ t = 0.45, ease = "in", pose = STAFF_PLANT },
			{ t = 2.4, pose = STAFF_PLANT },
			{ t = 3.0, ease = "inout", pose = HOLD },
		},
	},
	-- Ice wave: one hard slam of the staff into the ground (ice erupts at 0.4s)
	GroundSlam = {
		length = 1.2,
		face = "front",
		shake = { { 0.6, 0.82, 0.6 } },
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.4, ease = "out", pose = STAFF_LIFT },
			{ t = 0.62, ease = "in", pose = STAFF_PLANT },
			{ t = 0.82, pose = STAFF_PLANT },
			{ t = 1.2, ease = "inout", pose = HOLD },
		},
	},
	-- Steel petals charging: the staff spins faster and faster in front
	StaffSpin = {
		face = "front",
		keys = SPIN_KEYS,
	},
	-- Blood tendrils: arms open, the staff floating in front (it bobs and
	-- trembles with power)
	BloodHold = {
		face = "front",
		tremble = 0.03,
		idleBob = true,
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.3, ease = "out", pose = BLOOD_OPEN },
		},
	},
	-- ...and with every strike the floating staff surges forward
	BloodStrike = {
		length = 0.7,
		after = "BloodHold",
		face = "front",
		tremble = 0.03,
		shake = { { 0.1, 0.3, 0.4 } },
		keys = {
			{ t = 0, pose = BLOOD_OPEN },
			{ t = 0.12, ease = "out", pose = BLOOD_SURGE },
			{ t = 0.7, ease = "inout", pose = BLOOD_OPEN },
		},
	},
	-- Riding the staff: every new spell is cast from the hand instead
	FlyBloodHold = {
		after = "Fly",
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.2, ease = "out", pose = RIDE_CAST },
		},
	},
	FlyBloodStrike = {
		length = 0.6,
		after = "FlyBloodHold",
		shake = { { 0.1, 0.3, 0.3 } },
		keys = {
			{ t = 0, pose = RIDE_CAST },
			{ t = 0.1, ease = "out", pose = RIDE_PUSH },
			{ t = 0.6, ease = "inout", pose = RIDE_CAST },
		},
	},
	FlyStaffSpin = {
		after = "Fly",
		tremble = 0.02,
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.2, ease = "out", pose = RIDE_CAST },
		},
	},
	FlyGroundSlam = {
		length = 1.2,
		after = "Fly",
		shake = { { 0.6, 0.82, 0.4 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.4, ease = "out", pose = RIDE_CAST },
			{ t = 0.62, ease = "out", pose = RIDE_PUSH },
			{ t = 1.2, ease = "inout", pose = RIDE },
		},
	},
	FlyTKHold = {
		after = "Fly",
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.2, ease = "out", pose = RIDE_CAST },
		},
	},
	FlyTKThrow = {
		length = 0.8,
		after = "Fly",
		shake = { { 0.05, 0.3, 0.4 } },
		keys = {
			{ t = 0, pose = RIDE_CAST },
			{ t = 0.1, ease = "out", pose = RIDE_PUSH },
			{ t = 0.4, pose = RIDE_PUSH },
			{ t = 0.8, ease = "inout", pose = RIDE },
		},
	},

	Fly = {
		keys = {
			{ t = 0, pose = HOLD },
			{ t = 0.35, ease = "out", pose = RIDE },
		},
	},

	-- Hand casts while riding
	FlyFireball = {
		length = 1.4,
		after = "Fly",
		shake = { { 0.8, 1.1, 0.4 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.2, ease = "out", pose = RIDE_CAST },
			{ t = 0.8, pose = RIDE_CAST },
			{ t = 0.86, ease = "out", pose = RIDE_PUSH },
			{ t = 1.0, pose = RIDE_CAST },
			{ t = 1.4, ease = "inout", pose = RIDE },
		},
	},
	FlyBarrage = {
		after = "Fly",
		tremble = 0.02,
		shake = { { 0, 1e9, 0.15 } },
		keys = {
			{ t = 0, pose = RIDE_CAST },
			{ t = 0.15, ease = "out", pose = RIDE_PUSH },
		},
	},
	FlyZoltraak = {
		length = 1.0,
		after = "Fly",
		shake = { { 0.42, 0.62, 0.5 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.18, ease = "out", pose = RIDE_CAST },
			{ t = 0.42, ease = "out", pose = RIDE_PUSH },
			{ t = 0.6, pose = RIDE_CAST },
			{ t = 1.0, ease = "inout", pose = RIDE },
		},
	},
	FlyChannel = {
		after = "Fly",
		tremble = 0.03,
		shake = { { 0.15, 1e9, 0.1 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.2, ease = "out", pose = RIDE_PUSH },
		},
	},
	FlyStormWindup = {
		length = 0.5,
		after = "FlyChannel",
		shake = { { 0.35, 0.5, 0.12 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.22, ease = "out", pose = RIDE_CAST },
			{ t = 0.5, ease = "inout", pose = RIDE_PUSH },
		},
	},
	FlySummon = {
		length = 1.4,
		after = "Fly",
		shake = { { 0.4, 0.6, 0.3 } },
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.25, ease = "out", pose = RIDE_CAST },
			{ t = 0.42, ease = "out", pose = RIDE_PUSH },
			{ t = 0.9, pose = RIDE_CAST },
			{ t = 1.4, ease = "inout", pose = RIDE },
		},
	},
	FlyShield = {
		after = "Fly",
		keys = {
			{ t = 0, pose = RIDE },
			{ t = 0.18, ease = "out", pose = RIDE_CAST },
		},
	},
}
StaffAnim.Moves = MOVES

local function ease(a: number, style: string?): number
	if style == "out" then
		return 1 - (1 - a) ^ 3
	elseif style == "in" then
		return a ^ 2.2
	elseif style == "inout" then
		return a < 0.5 and 4 * a ^ 3 or 1 - (-2 * a + 2) ^ 3 / 2
	end
	return a
end

type Sampled = {
	staff: CFrame,
	rGrip: number,
	lGrip: number,
	lWeight: number,
	lRest: number,
	aim: number,
	kick: number,
	ride: number,
	reach: number,
	open: number,
	bodyPitch: number,
	bodyRoll: number,
}

local function flatten(p: Pose): Sampled
	return {
		staff = p.staff,
		rGrip = p.rGrip,
		lGrip = p.lGrip or 0,
		lWeight = p.lGrip and 1 or 0,
		lRest = p.lRest or 0,
		aim = p.aim or 0,
		kick = p.kick or 0,
		ride = p.ride or 0,
		reach = p.reach or 0,
		open = p.open or 0,
		bodyPitch = p.bodyPitch or 0,
		bodyRoll = p.bodyRoll or 0,
	}
end

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function lerpSampled(a: Sampled, b: Sampled, t: number): Sampled
	return {
		staff = a.staff:Lerp(b.staff, t),
		rGrip = lerpNum(a.rGrip, b.rGrip, t),
		lGrip = (a.lWeight > 0 and b.lWeight > 0) and lerpNum(a.lGrip, b.lGrip, t)
			or (b.lWeight > 0 and b.lGrip or a.lGrip),
		lWeight = lerpNum(a.lWeight, b.lWeight, t),
		lRest = lerpNum(a.lRest, b.lRest, t),
		aim = lerpNum(a.aim, b.aim, t),
		kick = lerpNum(a.kick, b.kick, t),
		ride = lerpNum(a.ride, b.ride, t),
		reach = lerpNum(a.reach, b.reach, t),
		open = lerpNum(a.open or 0, b.open or 0, t),
		bodyPitch = lerpNum(a.bodyPitch or 0, b.bodyPitch or 0, t),
		bodyRoll = lerpNum(a.bodyRoll or 0, b.bodyRoll or 0, t),
	}
end

local function currentMove(character: Model, now: number): (Move, number, string)
	local name = character:GetAttribute(ATTR_MOVE) or "Hold"
	local move = MOVES[name] or MOVES.Hold
	local t = now - (character:GetAttribute(ATTR_START) or now)
	if move.length and t >= move.length then
		local after = move.after or "Hold"
		if after == "Fly" and character:GetAttribute("IsFlying") ~= true then
			after = "Hold"
		end
		return MOVES[after], 1e6, after
	end
	return move, t, name
end

local function sample(move: Move, t: number): Sampled
	local keys = move.keys
	if t <= keys[1].t then
		return flatten(keys[1].pose)
	end
	for i = 2, #keys do
		local k1 = keys[i]
		if t < k1.t then
			local k0 = keys[i - 1]
			return lerpSampled(flatten(k0.pose), flatten(k1.pose), ease((t - k0.t) / (k1.t - k0.t), k1.ease))
		end
	end
	return flatten(keys[#keys].pose)
end

-- Turns toward `wanted`, but no further than `maxAngle` from `nominal`.
local function clampDir(nominal: Vector3, wanted: Vector3, maxAngle: number): Vector3
	local dot = math.clamp(nominal:Dot(wanted), -1, 1)
	local angle = math.acos(dot)
	if angle <= maxAngle then
		return wanted
	end
	local axis = nominal:Cross(wanted)
	if axis.Magnitude < 1e-4 then
		return nominal
	end
	return CFrame.fromAxisAngle(axis.Unit, maxAngle):VectorToWorldSpace(nominal)
end

-- Final staff CFrame in root space.
local function solveStaff(p: Sampled, aimLocal: Vector3?): CFrame
	local cf = p.staff
	local grip = cf * CFrame.new(0, p.rGrip, 0)
	local frame = cf
	if p.aim > 0.001 and aimLocal then
		local dir = aimLocal - grip.Position
		if dir.Magnitude > 2 then
			dir = clampDir(cf.UpVector, dir.Unit, math.rad(55))
			local right = dir:Cross(Vector3.yAxis)
			if right.Magnitude < 1e-3 then
				right = cf.RightVector
			end
			local aimed = CFrame.new(grip.Position) * CFrame.fromMatrix(Vector3.zero, right.Unit, dir) * CFrame.new(0, -p.rGrip, 0)
			cf = cf:Lerp(aimed, p.aim)
			frame = aimed
		end
	end
	if math.abs(p.kick) > 1e-4 then
		-- Tilt the orb upward about the rear hand.
		local g = cf * CFrame.new(0, p.rGrip, 0)
		local axis = cf.UpVector:Cross(frame.ZVector)
		if axis.Magnitude > 1e-3 then
			local rot = CFrame.fromAxisAngle(axis.Unit, p.kick)
			cf = CFrame.new(g.Position) * rot * (CFrame.new(g.Position):Inverse() * cf)
		end
	end
	return cf
end

-- Left shoulder (root space), and where the casting hand and its circle go.
local function handCast(p: Sampled, aimLocal: Vector3?): (Vector3, Vector3, Vector3)
	local shoulder = Vector3.new(-1.0, 1.15, 0):Lerp(Vector3.new(-0.95, 1.0, -0.2), p.ride)
	-- On foot the free hand reaches forward; riding side-saddle, the
	-- direction of travel is the body's left (-X).
	local nominal = Vector3.new(-0.25, 0, -1):Lerp(Vector3.new(-1, 0, -0.3), p.ride).Unit
	local dir = nominal
	if aimLocal then
		local d = aimLocal - shoulder
		if d.Magnitude > 1 then
			dir = clampDir(nominal, d.Unit, math.rad(75))
		end
	end
	local reach = StaffAnim.HAND_REACH * math.min(1, p.reach)
	local push = math.max(0, p.reach - 1) * 2
	local hand = shoulder + dir * (reach + push * 0.3)
	local circle = hand + dir * StaffAnim.HAND_CIRCLE
	return hand, circle, dir
end

local function getRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root
	end
	return nil
end

local function orbY(character: Model): number
	local staff = character:FindFirstChild("Staff")
	return (staff and staff:GetAttribute("OrbY")) or StaffAnim.ORB_Y
end

local function aimLocalFor(character: Model, root: BasePart, override: Vector3?): Vector3?
	local aim = override or character:GetAttribute(ATTR_AIM)
	if typeof(aim) == "Vector3" then
		return root.CFrame:PointToObjectSpace(aim)
	end
	return nil
end

-- Root-space CFrame of the magic circle (facing along its LookVector).
local function circleLocal(p: Sampled, aimLocal: Vector3?, orb: number, circleOffset: number?): CFrame
	if p.reach > 0.5 then
		local _, point, dir = handCast(p, aimLocal)
		return CFrame.lookAt(point, point + dir)
	end
	local staffCF = solveStaff(p, aimLocal)
	-- Angles(pi/2) turns the circle's -Z to face along the staff.
	return staffCF * CFrame.new(0, orb + (circleOffset or StaffAnim.CIRCLE_OFFSET), 0) * CFrame.Angles(math.pi / 2, 0, 0)
end

-- Server and client: where spells come out, and which way.
function StaffAnim.GetCirclePoint(character: Model): (Vector3?, Vector3?)
	local root = getRoot(character)
	if not root or not character:FindFirstChild("Staff") then
		return nil, nil
	end
	local move, t = currentMove(character, workspace:GetServerTimeNow())
	local p = sample(move, t)
	local cf = root.CFrame * circleLocal(p, aimLocalFor(character, root), orbY(character), character:GetAttribute(ATTR_CIRCLE_OFFSET))
	return cf.Position, cf.LookVector
end

-- Staff orb position and the direction the staff points.
function StaffAnim.GetTip(character: Model): (Vector3?, Vector3?)
	local root = getRoot(character)
	if not root or not character:FindFirstChild("Staff") then
		return nil, nil
	end
	local move, t = currentMove(character, workspace:GetServerTimeNow())
	local p = sample(move, t)
	local cf = root.CFrame * solveStaff(p, aimLocalFor(character, root))
	return (cf * CFrame.new(0, orbY(character), 0)).Position, cf.UpVector
end

-- Hand position while hand-casting (shield, flying casts).
function StaffAnim.GetHandPoint(character: Model): (Vector3?, Vector3?)
	local root = getRoot(character)
	if not root then
		return nil, nil
	end
	local move, t = currentMove(character, workspace:GetServerTimeNow())
	local p = sample(move, t)
	local hand, _, dir = handCast(p, aimLocalFor(character, root))
	return root.CFrame:PointToWorldSpace(hand), root.CFrame:VectorToWorldSpace(dir)
end

------------------------------------------------------------------------
-- Server API (sets attributes; clients do the rest)
------------------------------------------------------------------------

function StaffAnim.Play(character: Model?, moveName: string, aimAt: Vector3?): number?
	if not character then
		return nil
	end
	local now = workspace:GetServerTimeNow()
	if aimAt then
		character:SetAttribute(ATTR_AIM, aimAt)
	end
	character:SetAttribute(ATTR_MOVE, moveName)
	character:SetAttribute(ATTR_START, now)
	return now
end

-- "Fireball" -> "FlyFireball" while riding the staff.
function StaffAnim.CastMove(character: Model, base: string): string
	if character:GetAttribute("IsFlying") == true and MOVES["Fly" .. base] then
		return "Fly" .. base
	end
	return base
end

function StaffAnim.SetAim(character: Model?, aimAt: Vector3)
	if character and typeof(aimAt) == "Vector3" and aimAt == aimAt then
		character:SetAttribute(ATTR_AIM, aimAt)
	end
end

-- Return to the resting pose (or riding pose while flying), but only if
-- `token` is still the active move.
function StaffAnim.Stop(character: Model?, token: number?)
	if not character then
		return
	end
	if token and character:GetAttribute(ATTR_START) ~= token then
		return
	end
	StaffAnim.Play(character, character:GetAttribute("IsFlying") == true and "Fly" or "Hold")
end

-- Show a magic circle ("Fire", "Beam" or "Spirit") at the staff tip, or at
-- the hand during hand casts. Returns a token for ClearCircle.
-- `element` (optional) picks the circle's color; by default it follows the
-- style (Fire = fire, Beam = lightning, Spirit = water).
function StaffAnim.SetCircle(character: Model, style: string, diameter: number, element: string?, forwardOffset: number?): number
	local now = workspace:GetServerTimeNow()
	character:SetAttribute("CastElement", element)
	character:SetAttribute(ATTR_CIRCLE_SIZE, diameter)
	character:SetAttribute(ATTR_CIRCLE_OFFSET, forwardOffset)
	character:SetAttribute(ATTR_CIRCLE_START, now)
	character:SetAttribute(ATTR_CIRCLE, style)
	return now
end

function StaffAnim.ClearCircle(character: Model, token: number?, delay: number?)
	local function clear()
		if character.Parent and (not token or character:GetAttribute(ATTR_CIRCLE_START) == token) then
			character:SetAttribute(ATTR_CIRCLE, nil)
			character:SetAttribute(ATTR_CIRCLE_OFFSET, nil)
		end
	end
	if delay then
		task.delay(delay, clear)
	else
		clear()
	end
end

function StaffAnim.IsEquipped(character: Model?): boolean
	return character ~= nil and character:GetAttribute(ATTR_EQUIPPED) == true
end

------------------------------------------------------------------------
-- Client side
------------------------------------------------------------------------

type JointState = { written: CFrame?, base: CFrame? }
type State = {
	smoothed: Sampled?,
	ik: { [string]: IKControl },
	extras: { [string]: Attachment },
	joints: { [string]: any },
	jointsAt: { [string]: number },
	layered: { [string]: JointState },
	spinBase: { [Weld]: CFrame },
	facing: boolean,
	look: number,
	vis: number,
	equipped: boolean?,
	unequipAt: number,
	parts: { BasePart }?,
	partsAt: number,
	circle: any,
	staff: Instance?,
}
local states: { [Model]: State } = {}

local CastCircleFX -- loaded lazily on clients
local Elements -- loaded lazily too

local RIDE_LEGS = {
	RightHip = CFrame.Angles(1.35, 0, 0.28),
	LeftHip = CFrame.Angles(1.35, 0, -0.28),
	RightKnee = CFrame.Angles(-1.5, 0, 0),
	LeftKnee = CFrame.Angles(-1.5, 0, 0),
}
-- Slight forward hunch and a lean toward the front of the broom (-X)
local RIDE_LEAN = CFrame.Angles(-0.2, 0, 0.18)

local function findJoint(character: Model, name: string): any
	for _, d in ipairs(character:GetDescendants()) do
		if d.Name == name and (d:IsA("AnimationConstraint") or d:IsA("Motor6D")) then
			return d
		end
	end
	return nil
end

local function nearlyEqual(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 1e-4 and a.LookVector:Dot(b.LookVector) > 0.99999
		and a.UpVector:Dot(b.UpVector) > 0.99999
end

local function getJoint(state: State, character: Model, name: string, now: number): any
	local joint = state.joints[name]
	if not joint or not joint.Parent or now - (state.jointsAt[name] or 0) > 2 then
		joint = findJoint(character, name)
		state.joints[name] = joint
		state.jointsAt[name] = now
	end
	return joint
end

-- Writes a joint on top of what the animator produced this frame.
-- mode "layer": goal * animator value. mode "blend": lerp toward goal.
-- If nothing overwrote last frame's value (no animator / throttled), reuse the
-- previous base so layering doesn't pile up.
local function applyJoint(state: State, character: Model, now: number, name: string, mode: string, goal: CFrame?, weight: number)
	local js = state.layered[name]
	if not js then
		js = {}
		state.layered[name] = js
	end
	local joint = getJoint(state, character, name, now)
	if not joint then
		return
	end
	if not goal or weight <= 0.001 then
		js.written = nil
		js.base = nil
		return
	end
	local current = joint.Transform
	local base = (js.written and nearlyEqual(current, js.written)) and js.base or current
	js.base = base
	local out
	if mode == "layer" then
		out = CFrame.identity:Lerp(goal, weight) * base
	else
		out = base:Lerp(goal, weight)
	end
	joint.Transform = out
	js.written = out
end

local function extraAttachment(state: State, root: BasePart, name: string): Attachment
	local a = state.extras[name]
	if not a or a.Parent ~= root then
		a = Instance.new("Attachment")
		a.Name = "StaffIK_" .. name
		a.Parent = root
		state.extras[name] = a
	end
	return a
end

local function setupIK(character: Model, humanoid: Humanoid, root: BasePart, state: State, side: string, target: Attachment?)
	local upper = character:FindFirstChild(side .. "UpperArm")
	local hand = character:FindFirstChild(side .. "Hand")
	if not upper or not hand or not target then
		return nil
	end
	local ik = state.ik[side]
	if not ik or not ik.Parent then
		ik = Instance.new("IKControl")
		ik.Name = "StaffIK_" .. side
		ik.Type = Enum.IKControlType.Position
		ik.SmoothTime = 0.03
		ik.Priority = 10
		ik.Weight = 0
		ik.Parent = humanoid
		state.ik[side] = ik
	end
	-- Elbows point out and down instead of folding through the body.
	local pole = extraAttachment(state, root, "Pole" .. side)
	pole.Position = Vector3.new(side == "Right" and 3 or -3, -1.5, 1)
	if ik.ChainRoot ~= upper then
		ik.ChainRoot = upper
	end
	if ik.EndEffector ~= hand then
		ik.EndEffector = hand
	end
	if ik.Target ~= target then
		ik.Target = target
	end
	if ik.Pole ~= pole then
		ik.Pole = pole
	end
	return ik
end

local AimAssist -- client only, loaded lazily
local function getMouseAim(character: Model): Vector3?
	local camera = workspace.CurrentCamera
	if not camera then
		return nil
	end
	-- Aim assist / lock-on decides where the local player is aiming
	if RunService:IsClient() then
		if not AimAssist then
			AimAssist = require(script.Parent:WaitForChild("AimAssist"))
		end
		return (AimAssist.GetAim())
	end
	local UserInputService = game:GetService("UserInputService")
	local pos = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(pos.X, pos.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = {
		character,
		workspace:FindFirstChild("MagicFX"),
		workspace:FindFirstChild("LocalMagicFX"),
		workspace:FindFirstChild("Shields"),
	}
	local result = workspace:Raycast(ray.Origin, ray.Direction * 500, params)
	return result and result.Position or (ray.Origin + ray.Direction * 300)
end
StaffAnim.GetMouseAim = getMouseAim

local function staffParts(state: State, staff: Instance, now: number): { BasePart }
	if not state.parts or now - state.partsAt > 1 then
		local list = {}
		for _, d in ipairs(staff:GetDescendants()) do
			if d:IsA("BasePart") then
				table.insert(list, d)
			end
		end
		state.parts = list
		state.partsAt = now
	end
	return state.parts :: { BasePart }
end

-- Particles and a flash as the staff appears or vanishes.
local function materializeBurst(staff: Instance, appearing: boolean)
	local aura = staff:FindFirstChild("Aura")
	if aura then
		for _, e in ipairs(aura:GetChildren()) do
			if e:IsA("ParticleEmitter") then
				e:Emit(appearing and 45 or 60)
			end
		end
	end
	local head = staff:FindFirstChild("StaffHead")
	if head and head:IsA("BasePart") then
		local flash = Instance.new("Part")
		flash.Anchored = true
		flash.CanCollide = false
		flash.CanQuery = false
		flash.CanTouch = false
		flash.CastShadow = false
		flash.Shape = Enum.PartType.Ball
		flash.Material = Enum.Material.Neon
		flash.Color = head.Color
		flash.Size = Vector3.one * 0.5
		flash.CFrame = head.CFrame
		flash.Transparency = 0.1
		flash.Parent = workspace:FindFirstChild("LocalMagicFX") or workspace
		game:GetService("TweenService"):Create(flash, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.one * 4,
			Transparency = 1,
		}):Play()
		game:GetService("Debris"):AddItem(flash, 0.4)
	end
end

local SMOOTHING = 20
local shakeAmount = 0

function StaffAnim.AddShake(amount: number)
	shakeAmount = math.max(shakeAmount, amount)
end

-- Creator lantern staff: the hanging lantern is a little pendulum. It is
-- kept upright in world space (so it always hangs straight down, whatever
-- angle the staff is held at) and swings lagging behind the staff's motion,
-- measured from the handle's rendered position -- cast swipes, running and
-- jumping all swing it. Runs on every client for every creator staff.
local lanternStates: { [Model]: any } = {}
local function updateLantern(staffRoot: Model?, dt: number, now: number)
	if not staffRoot or staffRoot:GetAttribute("Kind") ~= "Creator" then
		return
	end
	if not staffRoot.Parent then
		lanternStates[staffRoot] = nil
		return
	end
	local weld = staffRoot:FindFirstChild("LanternSwing", true)
	if not weld or not weld:IsA("Weld") then
		return
	end
	local handle = staffRoot.PrimaryPart
	if not handle then
		return
	end
	local st = lanternStates[staffRoot]
	if not st or st.weld ~= weld then
		st = {
			weld = weld,
			rest = weld.C0,
			pos = handle.Position,
			vel = Vector3.zero,
			ax = 0,
			az = 0,
			vx = 0,
			vz = 0,
		}
		lanternStates[staffRoot] = st
	end
	local pos = handle.Position
	local vel = (pos - st.pos) / math.max(dt, 1 / 240)
	st.pos = pos
	vel = Vector3.new(math.clamp(vel.X, -80, 80), math.clamp(vel.Y, -80, 80), math.clamp(vel.Z, -80, 80))
	local accel = (vel - st.vel) / math.max(dt, 1 / 240)
	st.vel = vel
	if accel.Magnitude > 200 then
		accel = accel.Unit * 200
	end

	-- The upright frame: same facing as the staff, but Y is world-up, so the
	-- lantern hangs straight down instead of tilting with the shaft
	local up = Vector3.yAxis
	local look = handle.CFrame.LookVector
	look = Vector3.new(look.X, 0, look.Z)
	if look.Magnitude < 1e-3 then
		look = Vector3.zAxis
	end
	local right = look.Unit:Cross(up)
	local upright = CFrame.fromMatrix(Vector3.zero, right, up)
	local uprightLocal = handle.CFrame.Rotation:Inverse() * upright.Rotation

	-- Lean away from the acceleration, worked out in the upright frame so
	-- "forward" means world-forward. Swing is limited to about 25 degrees
	-- with strong damping so it settles quickly. Plus a tiny idle sway.
	local aUpright = upright.Rotation:VectorToObjectSpace(handle.CFrame:VectorToWorldSpace(accel))
	local tX = math.clamp(-aUpright.Z * 0.0045, -0.45, 0.45) + math.sin(now * 1.35) * 0.02
	local tZ = math.clamp(aUpright.X * 0.0045, -0.45, 0.45) + math.cos(now * 1.07) * 0.02
	local stiffness, damping = 30, 6
	st.vx += ((tX - st.ax) * stiffness - st.vx * damping) * dt
	st.vz += ((tZ - st.az) * stiffness - st.vz * damping) * dt
	st.ax = math.clamp(st.ax + st.vx * dt, -0.5, 0.5)
	st.az = math.clamp(st.az + st.vz * dt, -0.5, 0.5)
	st.weld.C0 = CFrame.new(st.rest.Position) * uprightLocal * CFrame.Angles(st.ax, 0, st.az)
end

local function stepCharacter(character: Model, dt: number, now: number, localCharacter: Model?)
	local staff = character:FindFirstChild("Staff")
	local root = getRoot(character)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local existing = states[character]
	if not staff or not root or not humanoid then
		-- No staff (unequipped): let go with both hands
		if existing then
			for _, ik in pairs(existing.ik) do
				ik.Weight = 0
			end
			if existing.facing and humanoid then
				existing.facing = false
				humanoid.AutoRotate = true
			end
		end
		return
	end
	local staffRoot = staff:FindFirstChild("StaffHandle")
	local mount = staffRoot and staffRoot:FindFirstChild("StaffMount")
	if not mount or not mount:IsA("Weld") then
		return
	end

	local equipped = character:GetAttribute(ATTR_EQUIPPED) == true
	local state = existing
	if not state then
		state = {
			ik = {}, extras = {}, joints = {}, jointsAt = {}, layered = {}, spinBase = {},
			facing = false, look = 0, vis = 0, equipped = nil, unequipAt = 0, partsAt = 0,
		}
		states[character] = state
	end
	-- A new staff was just created (equipped): start hidden and fade it in
	if state.staff ~= staff then
		state.staff = staff
		state.parts = nil
		state.spinBase = {}
		state.vis = 0
		state.equipped = nil
	end

	-- Equip / unequip: fade the staff in or out locally with particles.
	if equipped ~= state.equipped then
		state.equipped = equipped
		if equipped then
			materializeBurst(staff, true)
		else
			state.unequipAt = now
		end
	end
	local prevVis = state.vis
	if equipped then
		state.vis = math.min(1, state.vis + dt / 0.45)
	elseif now - state.unequipAt > 0.35 then
		if state.vis >= 1 then
			materializeBurst(staff, false)
		end
		state.vis = math.max(0, state.vis - dt / 0.3)
	end
	if state.vis ~= prevVis or not state.parts then
		local hidden = 1 - state.vis
		for _, part in ipairs(staffParts(state, staff, now)) do
			part.LocalTransparencyModifier = hidden
		end
		for _, d in ipairs(staff:GetDescendants()) do
			if d:IsA("Light") or (d:IsA("ParticleEmitter") and d.Name == "Sparkles") then
				d.Enabled = state.vis > 0.5
			end
		end
	end
	local visible = state.vis > 0.01

	local alive = humanoid.Health > 0
	local move, t = currentMove(character, now)
	local target = sample(move, t)

	local isLocal = character == localCharacter
	local wantsAim = move.face ~= nil or target.reach > 0.01
	local mouseAim = (isLocal and wantsAim) and getMouseAim(character) or nil
	local aimLocal = aimLocalFor(character, root, mouseAim)

	-- Smooth toward the keyframed pose.
	local alpha = 1 - math.exp(-SMOOTHING * dt)
	local cur = state.smoothed and lerpSampled(state.smoothed, target, alpha) or target
	state.smoothed = cur

	local pose = table.clone(cur)
	if move.idleBob then
		pose.staff = pose.staff * CFrame.new(0, math.sin(now * 1.8) * 0.04, 0)
	end
	if move.tremble then
		local n = move.tremble
		pose.staff = pose.staff * CFrame.new(math.noise(now * 11, 1) * n, math.noise(now * 11, 2) * n, math.noise(now * 11, 3) * n)
	end
	mount.C0 = solveStaff(pose, aimLocal)
	mount.C1 = CFrame.identity
	updateLantern(staff, dt, now)

	-- Hands: on the shaft, or the left hand reaching out to cast.
	local gripR = staffRoot:FindFirstChild("GripR")
	local gripL = staffRoot:FindFirstChild("GripL")
	if gripR then
		gripR.Position = Vector3.new(0, pose.rGrip, 0)
	end
	if gripL then
		gripL.Position = Vector3.new(0, pose.lGrip, 0)
	end
	local reachTarget = extraAttachment(state, root, "Reach")
	reachTarget.Position = (handCast(pose, aimLocal))
	local restLeftTarget = extraAttachment(state, root, "RestL")
	restLeftTarget.Position = Vector3.new(-1.05, -0.65, 0.2)

	local hold = (alive and visible) and 1 or 0
	-- Arms flung open (the staff floats free): both hands go out to the sides
	local open = pose.open or 0
	local openR = extraAttachment(state, root, "OpenR")
	local openL = extraAttachment(state, root, "OpenL")
	local spread = 1.6 + 0.4 * open
	openR.Position = Vector3.new(spread, 0.75 + math.sin(now * 2) * 0.05, -0.85)
	openL.Position = Vector3.new(-spread, 0.75 + math.sin(now * 2 + 1) * 0.05, -0.85)
	local isOpen = open > 0.5
	local ikR = setupIK(character, humanoid, root, state, "Right", isOpen and openR or gripR)
	local useReach = pose.reach > pose.lWeight
	local useLeftRest = pose.lRest > 0.5
	local leftTarget = isOpen and openL or (useReach and reachTarget or (useLeftRest and restLeftTarget or gripL))
	local ikL = setupIK(character, humanoid, root, state, "Left", leftTarget)
	if ikR then
		ikR.Weight = hold
	end
	if ikL then
		ikL.Weight = alive and (isOpen and 1 or math.max(pose.lWeight * hold, math.min(1, pose.reach), pose.lRest * hold)) or 0
	end

	-- Head (and a little of the chest) turns to look at the target while the
	-- body stays side-on.
	local wantLook = alive and aimLocal ~= nil and (move.face ~= nil or pose.reach > 0.5)
	state.look += ((wantLook and 1 or 0) - state.look) * math.min(1, 10 * dt)
	local yaw, pitch = 0, 0
	if aimLocal and state.look > 0.001 then
		local d = aimLocal - Vector3.new(0, 1.5, 0)
		local flatMag = Vector2.new(d.X, d.Z).Magnitude
		yaw = math.clamp(math.atan2(-d.X, -d.Z), -1.45, 1.45)
		pitch = math.clamp(math.atan2(d.Y, math.max(flatMag, 0.1)), -0.6, 0.6)
	end
	local lookW = state.look

	-- Waist: riding lean plus part of the look turn.
	local waistGoal = CFrame.Angles(pose.bodyPitch, yaw * 0.3 * lookW, pose.bodyRoll) * CFrame.identity:Lerp(RIDE_LEAN, pose.ride)
	applyJoint(state, character, now, "Waist", "layer", waistGoal, (alive and (lookW > 0.001 or pose.ride > 0.001 or math.abs(pose.bodyPitch) > 0.001 or math.abs(pose.bodyRoll) > 0.001)) and 1 or 0)
	applyJoint(state, character, now, "Neck", "layer", CFrame.Angles(0, yaw * 0.7, 0) * CFrame.Angles(pitch * 0.8, 0, 0), alive and lookW or 0)
	for name, goal in pairs(RIDE_LEGS) do
		applyJoint(state, character, now, name, "blend", goal, alive and pose.ride or 0)
	end

	-- Swipe trail along the staff
	local head = staff:FindFirstChild("StaffHead")
	local trail = head and head:FindFirstChild("SwipeTrail")
	if trail and trail:IsA("Trail") then
		local on = visible and move.trail ~= nil and t >= move.trail[1] and t <= move.trail[2]
		trail.Enabled = on
	end

	-- Spin parts of the staff that ask for it (the ring around the orb).
	for _, d in ipairs(staff:GetDescendants()) do
		if d:IsA("Weld") then
			local spin = d:GetAttribute("Spin")
			if spin then
				local base = state.spinBase[d]
				if not base then
					base = d.C0
					state.spinBase[d] = base
				end
				d.C0 = base * CFrame.Angles(0, now * spin, 0)
			end
		end
	end

	-- Magic circle
	local style = character:GetAttribute(ATTR_CIRCLE)
	if style or state.circle then
		if not CastCircleFX then
			CastCircleFX = require(script.Parent:WaitForChild("CastCircleFX"))
		end
		-- The circle takes the color of the spell's element (or the caster's
		-- own color if they use the Magic Color gamepass)
		if not Elements then
			Elements = require(script.Parent:WaitForChild("Elements"))
		end
		local element = character:GetAttribute("CastElement")
		if typeof(element) ~= "string" then
			element = Elements.Style[style or ""] or "Arcane"
		end
		local color = character:GetAttribute("CastColor")
		if typeof(color) ~= "Color3" then
			color = Elements.Color(character, element)
		end
		if not state.circle then
			state.circle = CastCircleFX.new(color)
		elseif state.circle.Color ~= color then
			CastCircleFX.SetColor(state.circle, color)
		end
		local cf = root.CFrame * circleLocal(pose, aimLocal, orbY(character), character:GetAttribute(ATTR_CIRCLE_OFFSET))
		local progress = (now - (character:GetAttribute(ATTR_CIRCLE_START) or now)) / 0.8
		local size = character:GetAttribute(ATTR_CIRCLE_SIZE) or 4
		CastCircleFX.Update(state.circle, cf, (alive and style) or nil, progress, size, now, dt)
	end

	if isLocal then
		if move.shake then
			for _, w in ipairs(move.shake) do
				if t >= w[1] and t <= w[2] then
					local fade = (w[2] - w[1] > 100) and 1 or (1 - (t - w[1]) / (w[2] - w[1]))
					shakeAmount = math.max(shakeAmount, w[3] * fade)
				end
			end
		end

		-- Turn the body toward the target while casting on foot.
		local flying = character:GetAttribute("IsFlying") == true
		if move.face and mouseAim and alive and not flying then
			if not state.facing then
				state.facing = true
				humanoid.AutoRotate = false
			end
			local pos = root.Position
			local flat = Vector3.new(mouseAim.X - pos.X, 0, mouseAim.Z - pos.Z)
			if flat.Magnitude > 0.5 then
				-- Side-on: look 90 degrees to the right of the target.
				local look = move.face == "side" and flat.Unit:Cross(Vector3.yAxis) or flat.Unit
				local goal = CFrame.lookAt(pos, pos + look)
				local rot = root.CFrame.Rotation:Lerp(goal.Rotation, math.min(1, 16 * dt))
				root.CFrame = CFrame.new(pos) * rot
			end
		elseif state.facing then
			state.facing = false
			if not flying then
				humanoid.AutoRotate = true
			end
		end
	end
end

-- Client: animate every player's staff each frame.
function StaffAnim.StartClient()
	local localPlayer = Players.LocalPlayer
	local warned = false
	RunService.PreSimulation:Connect(function(dt)
		local now = workspace:GetServerTimeNow()
		local localCharacter = localPlayer and localPlayer.Character
		local seen = {}
		local characters = {}
		for _, player in ipairs(Players:GetPlayers()) do
			if player.Character then
				table.insert(characters, player.Character)
			end
		end
		-- NPC casters (the mirror clone) are tagged "StaffCaster"
		for _, npc in ipairs(game:GetService("CollectionService"):GetTagged("StaffCaster")) do
			if npc:IsA("Model") and npc:IsDescendantOf(workspace) then
				table.insert(characters, npc)
			end
		end
		for _, character in ipairs(characters) do
			if not seen[character] then
				seen[character] = true
				local ok, err = pcall(stepCharacter, character, dt, now, localCharacter)
				if not ok and not warned then
					warned = true
					warn("[StaffAnim]", err)
				end
			end
		end
		for staffModel in pairs(lanternStates) do
			if not staffModel.Parent then
				lanternStates[staffModel] = nil
			end
		end
		for character, state in pairs(states) do
			if not seen[character] then
				for _, a in pairs(state.extras) do
					a:Destroy()
				end
				if state.circle and CastCircleFX then
					CastCircleFX.Destroy(state.circle)
				end
				states[character] = nil
			end
		end
	end)

	-- Camera shake, applied after the camera updates.
	RunService:BindToRenderStep("StaffCameraShake", Enum.RenderPriority.Camera.Value + 1, function(dt)
		if shakeAmount <= 0.001 then
			shakeAmount = 0
			return
		end
		local camera = workspace.CurrentCamera
		if camera then
			local now = os.clock()
			local s = shakeAmount * 0.02
			camera.CFrame = camera.CFrame * CFrame.Angles(
				math.noise(now * 25, 1) * s,
				math.noise(now * 25, 2) * s,
				math.noise(now * 25, 3) * s * 0.5
			)
		end
		shakeAmount *= math.exp(-10 * dt)
	end)
end

return StaffAnim
