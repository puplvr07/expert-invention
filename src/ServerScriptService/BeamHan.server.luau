-- Beam magic (R)
--
--   Tap R  : Zoltraak, a single piercing line of light.
--   Hold R : Beam volley. Rune circles open around you and each fires a thin
--            beam at your target, like the bolt barrage.
--   Clash  : If two casters hold R aimed at each other, their volleys merge
--            into one great beam each and the beams collide. Both press the
--            key shown on screen (1-4) to push the clash point toward the
--            other. Whoever it reaches takes a huge hit.
--
-- All beam visuals are drawn by clients (SpellFXEv "Zoltraak" / "Clash*").
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Staff = require(ReplicatedStorage:WaitForChild("Staff"))
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local SpellFX = require(ReplicatedStorage:WaitForChild("SpellFX"))
local ShieldService = require(script.Parent:WaitForChild("ShieldService"))
local SpellRegistry = require(script.Parent:WaitForChild("SpellRegistry"))
local Combat = require(script.Parent:WaitForChild("Combat"))
local Loadout = require(game:GetService("ReplicatedStorage"):WaitForChild("Loadout"))
local Elements = require(game:GetService("ReplicatedStorage"):WaitForChild("Elements"))

local beamEvent = ReplicatedStorage:WaitForChild("BeamEv")
local fxEvent = ShieldService.FXEvent
local clashEvent = ReplicatedStorage:FindFirstChild("ClashEv")
if not clashEvent then
	clashEvent = Instance.new("RemoteEvent")
	clashEvent.Name = "ClashEv"
	clashEvent.Parent = ReplicatedStorage
end
local fxFolder = SpellFX.GetFolder()

-- Zoltraak (tap)
local ZOLTRAAK_MANA = 20
local ZOLTRAAK_DAMAGE = 25
local ZOLTRAAK_COOLDOWN = 1.2
local ZOLTRAAK_FIRE_AT = 0.42 -- let the staff draw back before the thrust lands
local ZOLTRAAK_RANGE = 250
local ZOLTRAAK_CIRCLE = 6
-- Combo: Zoltraak fired through your open barrage circles
local AMPLIFY_DAMAGE = 1.6
local AMPLIFY_WIDTH = 1.8

-- Volley (hold)
local VOLLEY_MANA = 6
local VOLLEY_DAMAGE = 7
local VOLLEY_CHARGE = 0.25
local VOLLEY_INTERVAL = 0.22
local VOLLEY_MAX_LIVE = 4
local VOLLEY_MAX_TIME = 6
local VOLLEY_RANGE = 200

-- Clash
local CLASH_RANGE = 160
local CLASH_AIM_DOT = 0.8 -- how directly both must aim at each other (~37 degrees)
-- Each side gets a sequence of SEQ_LENGTH keys to type in order. A correct
-- key pushes the clash point toward the enemy, finishing a sequence gives a
-- bonus push, and a wrong key pulls it back harder and restarts the
-- sequence. Pushes grow stronger as the clash goes on, so it speeds up.
-- Every press costs mana (stamina); with none left, pushes are half as strong.
-- Reach the enemy's end to win outright, otherwise whoever is ahead wins
-- when time runs out.
local CLASH_STEP = 0.035
local CLASH_SPEEDUP = 1.5 -- pushes are (1 + this) times stronger by the end
local MISS_PUSH = -2
local SEQ_BONUS = 2
local SEQ_LENGTH = 4
local PRESS_MANA = 3
local TIRED_PUSH = 0.5
local CLASH_MAX_TIME = 10
local CLONE_PRESS_RATE = { 0.35, 0.6 } -- seconds between the clone's presses
local CLONE_ACCURACY = 0.8
local CLASH_DAMAGE = 60
local CLASH_CIRCLE = 9
local CLASH_KEYS = { "One", "Two", "Three", "Four" }

local lastZoltraak = {}
local volleys = {}
local clashes = {}
local clashOf = {} -- caster -> clash

local function rootOf(caster): BasePart?
	local c = caster.Character
	local r = c and c:FindFirstChild("HumanoidRootPart")
	return r and r:IsA("BasePart") and r or nil
end

local function colorOf(caster): Color3
	local c = Elements.ForSpell(caster, "Zoltraak")
	return typeof(c) == "Color3" and c or Color3.fromRGB(0, 170, 255)
end

local function rayParams(caster, character: Model): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ShieldService.IgnoreFor(caster, character, { fxFolder, workspace:FindFirstChild("LocalMagicFX") })
	params.IgnoreWater = true
	return params
end

-- Fires one straight beam from `origin` along `dir`. Returns the end point.
local function fireLine(caster, character: Model, origin: Vector3, dir: Vector3, range: number, radius: number,
	damage: number, shieldCells: number, color: Color3, widthScale: number)
	local result = workspace:Spherecast(origin, radius, dir * range, rayParams(caster, character))
	local endPos = result and result.Position or (origin + dir * range)
	local kind, hitModel = "World", nil
	if result then
		if ShieldService.HitTendril(result.Instance, result.Position) then
			kind = "World" -- it blasts a chunk off a blood tendril
		elseif ShieldService.Hit(result.Instance, damage, result.Position, shieldCells, radius) then
			kind = "Shield"
		else
			local model = result.Instance:FindFirstAncestorOfClass("Model")
			local humanoid = model and model:FindFirstChildOfClass("Humanoid")
			if humanoid and humanoid.Health > 0 then
				Combat.Damage(model, damage, caster, { Kind = "Arcane", Part = result.Instance })
				kind, hitModel = "Body", model
			end
		end
	end
	fxEvent:FireAllClients("Zoltraak", origin, endPos, color, kind, hitModel, widthScale)
	return endPos
end

------------------------------------------------------------ zoltraak
local function zoltraak(caster, character: Model, rootPart: BasePart, aimAt: Vector3?)
	local now = os.clock()
	if lastZoltraak[caster] and now - lastZoltraak[caster] < ZOLTRAAK_COOLDOWN then
		return
	end
	if volleys[caster] or clashOf[caster] then
		return
	end
	if not Staff.RequireEquipped(caster, character) then
		return
	end
	if not Combat.SpendMana(caster, ZOLTRAAK_MANA, true) then
		return
	end
	lastZoltraak[caster] = now
	SpellRegistry.Note(caster, "Zoltraak")

	local color = colorOf(caster)
	local animToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "Zoltraak"), aimAt)
	local circleToken = StaffAnim.SetCircle(character, "Beam", ZOLTRAAK_CIRCLE, "Arcane")
	SpellFX.StaffGlow(character, 5, 0.5)

	task.wait(ZOLTRAAK_FIRE_AT)
	if not character.Parent or not rootPart.Parent then
		return
	end
	local origin, staffDir = StaffAnim.GetCirclePoint(character)
	origin = origin or Staff.GetCastPosition(character)
	staffDir = staffDir or rootPart.CFrame.LookVector
	local dir = staffDir
	if aimAt then
		local d = aimAt - origin
		if d.Magnitude > 2 and d.Unit:Dot(staffDir) > 0.3 then
			dir = d.Unit
		end
	end
	local range = ZOLTRAAK_RANGE * Combat.RangeMult(caster, aimAt)
	if character:GetAttribute("BarrageCircles") then
		-- COMBO: the beam passes through the barrage circles and swells
		Combat.Text(origin + Vector3.new(0, 2, 0), "AMPLIFIED", Color3.fromRGB(255, 236, 160))
		fxEvent:FireAllClients("Circle", CFrame.lookAt(origin + dir * 3, origin + dir * 4), color, ZOLTRAAK_CIRCLE * 1.3, 0.6, "Beam", 0.05, true)
		fireLine(caster, character, origin, dir, range, 1.6 * AMPLIFY_WIDTH, ZOLTRAAK_DAMAGE * AMPLIFY_DAMAGE, 9, color, AMPLIFY_WIDTH)
	else
		fireLine(caster, character, origin, dir, range, 1.6, ZOLTRAAK_DAMAGE, 8, color, 1)
	end
	StaffAnim.ClearCircle(character, circleToken, 0.3)
	task.delay(0.8, function()
		StaffAnim.Stop(character, animToken)
	end)
end

------------------------------------------------------------ volley
local function stopVolley(caster)
	local v = volleys[caster]
	if not v then
		return
	end
	volleys[caster] = nil
	v.Active = false
	Combat.SetCastSlow(v.Character, "BeamVolley", false)
	if v.Character.Parent then
		v.Character:SetAttribute("BeamVolley", nil)
	end
	if not clashOf[caster] then
		StaffAnim.Stop(v.Character, v.AnimToken)
	end
end

local function volleySpot(root: BasePart, aim: Vector3): Vector3
	local pos = root.Position
	local flat = Vector3.new(aim.X - pos.X, 0, aim.Z - pos.Z)
	if flat.Magnitude < 0.5 then
		flat = root.CFrame.LookVector
	end
	local frame = CFrame.lookAt(pos, pos + flat.Unit)
	for _ = 1, 8 do
		local x = (math.random() * 2 - 1) * 5.5
		local y = 1 + math.random() * 4.5
		local z = math.random() * 2
		if math.abs(x) > 1.6 or y > 3.4 then
			return frame:PointToWorldSpace(Vector3.new(x, y, z))
		end
	end
	return frame:PointToWorldSpace(Vector3.new(-3, 4, 1))
end

local function startVolley(caster, character: Model, root: BasePart, aimAt: Vector3?)
	if volleys[caster] or clashOf[caster] then
		return
	end
	if not Staff.RequireEquipped(caster, character) then
		return
	end
	local v = {
		Caster = caster,
		Character = character,
		Aim = aimAt or (root.Position + root.CFrame.LookVector * 60),
		Active = true,
		Live = 0,
		Start = os.clock(),
	}
	volleys[caster] = v
	Combat.SetCastSlow(character, "BeamVolley", true)
	-- Lets other casters (the clone) see a volley they could clash with
	character:SetAttribute("BeamVolley", true)
	SpellRegistry.Note(caster, "Beam")
	v.AnimToken = StaffAnim.Play(character, StaffAnim.CastMove(character, "Barrage"), v.Aim)
	local color = colorOf(caster)

	task.spawn(function()
		while v.Active and character.Parent and os.clock() - v.Start < VOLLEY_MAX_TIME do
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if not humanoid or humanoid.Health <= 0 then
				break
			end
			if v.Live >= VOLLEY_MAX_LIVE then
				task.wait(0.05)
				continue
			end
			if not Combat.SpendMana(caster, VOLLEY_MANA, false) then
				break
			end
			v.Live += 1
			local spot = volleySpot(root, v.Aim)
			local dir = (v.Aim - spot)
			dir = dir.Magnitude > 1 and dir.Unit or root.CFrame.LookVector
			fxEvent:FireAllClients("Circle", CFrame.lookAt(spot, spot + dir), color, 2.6, VOLLEY_CHARGE + 0.35, "Beam", VOLLEY_CHARGE)
			task.delay(VOLLEY_CHARGE, function()
				if v.Active and character.Parent then
					local d = v.Aim - spot
					d = d.Magnitude > 1 and d.Unit or dir
					fireLine(caster, character, spot, d, VOLLEY_RANGE * Combat.RangeMult(caster, v.Aim), 0.6, VOLLEY_DAMAGE, 6, color, 0.4)
				end
				task.delay(0.15, function()
					v.Live -= 1
				end)
			end)
			task.wait(VOLLEY_INTERVAL * (0.8 + math.random() * 0.4))
		end
		if volleys[caster] == v then
			stopVolley(caster)
		end
	end)
end

------------------------------------------------------------ clash
local nextClashId = 0
local clashPress -- defined below startClash

-- A fresh sequence of keys with no key repeated back to back.
local function newSequence(): { string }
	local seq, last = {}, nil
	for i = 1, SEQ_LENGTH do
		local key
		repeat
			key = CLASH_KEYS[math.random(1, #CLASH_KEYS)]
		until key ~= last
		seq[i], last = key, key
	end
	return seq
end

local function prompt(clash, caster)
	if typeof(caster) == "Instance" then
		fxEvent:FireClient(caster, "ClashPrompt", clash.Id, clash.Seq[caster], clash.Index[caster])
	end
end

local function freeze(caster, on: boolean)
	local char = caster.Character
	local hum = char and char:FindFirstChildOfClass("Humanoid")
	if not char or not hum then
		return
	end
	if on then
		char:SetAttribute("InClash", true)
		char:SetAttribute("ClashWalkSpeed", hum.WalkSpeed)
		hum.WalkSpeed = 0
	else
		char:SetAttribute("InClash", nil)
		hum.WalkSpeed = char:GetAttribute("ClashWalkSpeed") or 16
		char:SetAttribute("ClashWalkSpeed", nil)
	end
end

local function endClash(clash, winner, loser)
	if not clash.Active then
		return
	end
	clash.Active = false
	clashes[clash.Id] = nil
	for _, c in ipairs({ clash.A, clash.B }) do
		clashOf[c] = nil
		freeze(c, false)
		if c.Character then
			StaffAnim.ClearCircle(c.Character, clash.Circles[c], 0.4)
			StaffAnim.Stop(c.Character, clash.Anims[c])
		end
	end
	local loserChar = loser and loser.Character
	if loserChar then
		Combat.Damage(loserChar, CLASH_DAMAGE, winner, { Kind = "Arcane", NoCombo = true })
	end
	fxEvent:FireAllClients("ClashEnd", clash.Id, winner and winner.Character, loserChar, winner and colorOf(winner))
	for _, c in ipairs({ clash.A, clash.B }) do
		if typeof(c) == "Instance" then
			fxEvent:FireClient(c, "Announce", c == winner and "You won the clash!" or "Overpowered...", colorOf(c))
		end
	end
end

local function startClash(a, b)
	stopVolley(a)
	stopVolley(b)
	nextClashId += 1
	local clash = {
		Id = nextClashId,
		A = a,
		B = b,
		T = 0.5, -- 0 = at A, 1 = at B
		Score = { [a] = 0, [b] = 0 },
		Seq = { [a] = newSequence(), [b] = newSequence() },
		Index = { [a] = 1, [b] = 1 },
		Anims = {},
		Circles = {},
		Start = os.clock(),
		Active = true,
	}
	clashes[clash.Id] = clash
	clashOf[a] = clash
	clashOf[b] = clash
	for _, pair in ipairs({ { a, b }, { b, a } }) do
		local me, other = pair[1], pair[2]
		freeze(me, true)
		local otherRoot = rootOf(other)
		clash.Anims[me] = StaffAnim.Play(me.Character, StaffAnim.CastMove(me.Character, "Channel"), otherRoot and otherRoot.Position)
		clash.Circles[me] = StaffAnim.SetCircle(me.Character, "Beam", CLASH_CIRCLE, "Arcane")
	end
	fxEvent:FireAllClients("ClashStart", clash.Id, a.Character, b.Character, colorOf(a), colorOf(b))
	prompt(clash, a)
	prompt(clash, b)

	fxEvent:FireAllClients("ClashUpdate", clash.Id, clash.T, 0, 0, CLASH_MAX_TIME)

	task.spawn(function()
		local cloneNext = { [a] = os.clock() + 0.6, [b] = os.clock() + 0.6 }
		while clash.Active do
			task.wait(0.05)
			local ra, rb = rootOf(a), rootOf(b)
			local ha = a.Character and a.Character:FindFirstChildOfClass("Humanoid")
			local hb = b.Character and b.Character:FindFirstChildOfClass("Humanoid")
			if not ra or not rb or not ha or not hb or ha.Health <= 0 or hb.Health <= 0 then
				endClash(clash, nil, nil)
				break
			end
			-- Keep both locked on to each other
			StaffAnim.SetAim(a.Character, rb.Position)
			StaffAnim.SetAim(b.Character, ra.Position)
			-- The clone presses keys on its own
			local now = os.clock()
			for _, c in ipairs({ a, b }) do
				if c.IsClone and now >= cloneNext[c] then
					cloneNext[c] = now + CLONE_PRESS_RATE[1] + math.random() * (CLONE_PRESS_RATE[2] - CLONE_PRESS_RATE[1])
					clashPress(clash, c, math.random() < CLONE_ACCURACY)
				end
			end
			if clash.Active and now - clash.Start > CLASH_MAX_TIME then
				-- Time's up: whoever pushed the clash point past the middle wins
				if clash.T > 0.52 then
					endClash(clash, a, b)
				elseif clash.T < 0.48 then
					endClash(clash, b, a)
				else
					endClash(clash, nil, nil) -- dead even: both beams burst
				end
			end
		end
	end)
end

-- Moves the clash point `units` pushes in `caster`'s favour (negative pulls
-- it back). Pushes get stronger the longer the clash lasts.
local function push(clash, caster, units: number, correct: boolean?)
	if not clash.Active then
		return
	end
	local a, b = clash.A, clash.B
	local elapsed = os.clock() - clash.Start
	local step = CLASH_STEP * (1 + CLASH_SPEEDUP * math.clamp(elapsed / CLASH_MAX_TIME, 0, 1))
	clash.Score[caster] += units
	clash.T = math.clamp(clash.T + units * step * (caster == a and 1 or -1), 0, 1)
	local remaining = math.max(0, CLASH_MAX_TIME - elapsed)
	fxEvent:FireAllClients("ClashUpdate", clash.Id, math.clamp(clash.T, 0.05, 0.95), clash.Score[a], clash.Score[b], remaining, caster.Character, correct)
	if clash.T >= 1 then
		endClash(clash, a, b)
	elseif clash.T <= 0 then
		endClash(clash, b, a)
	end
end

-- One key press in a clash. A correct key advances your sequence and pushes;
-- finishing the sequence pushes extra; a miss pulls back and restarts it.
-- Presses cost mana; when you're out, pushes are weaker.
function clashPress(clash, caster, correct: boolean)
	if not clash.Active then
		return
	end
	local strength = 1
	local mana = caster:GetAttribute("Mana")
	if typeof(mana) == "number" then
		if mana >= PRESS_MANA then
			caster:SetAttribute("Mana", mana - PRESS_MANA)
		else
			strength = TIRED_PUSH
		end
	end
	if correct then
		local units = strength
		clash.Index[caster] += 1
		if clash.Index[caster] > #clash.Seq[caster] then
			units += SEQ_BONUS * strength
			clash.Seq[caster] = newSequence()
			clash.Index[caster] = 1
		end
		push(clash, caster, units, true)
	else
		clash.Index[caster] = 1
		push(clash, caster, MISS_PUSH, false)
	end
	if clash.Active then
		prompt(clash, caster)
	end
end

-- Spirits (or anything else) hitting someone in a clash help their opponent.
Combat.ClashBoost = function(hitCharacter: Model, _attacker, amount: number)
	for _, clash in pairs(clashes) do
		if clash.Active then
			if clash.A.Character == hitCharacter then
				push(clash, clash.B, amount)
				return
			elseif clash.B.Character == hitCharacter then
				push(clash, clash.A, amount)
				return
			end
		end
	end
end

-- Players press the shown key to push
clashEvent.OnServerEvent:Connect(function(player, id, keyName)
	local clash = clashOf[player]
	if not clash or clash.Id ~= id or not clash.Active then
		return
	end
	local now = os.clock()
	clash.LastPress = clash.LastPress or {}
	if clash.LastPress[player] and now - clash.LastPress[player] < 0.07 then
		return -- ignore impossible spam rates
	end
	clash.LastPress[player] = now
	clashPress(clash, player, keyName == clash.Seq[player][clash.Index[player]])
end)

-- Two volleys aimed at each other become a clash
local checkAccum = 0
RunService.Heartbeat:Connect(function(dt)
	checkAccum += dt
	if checkAccum < 0.1 then
		return
	end
	checkAccum = 0
	local list = {}
	for caster, v in pairs(volleys) do
		if v.Active and not clashOf[caster] then
			table.insert(list, v)
		end
	end
	for i = 1, #list do
		for j = i + 1, #list do
			local va, vb = list[i], list[j]
			local ra, rb = rootOf(va.Caster), rootOf(vb.Caster)
			if ra and rb then
				local d = rb.Position - ra.Position
				if d.Magnitude > 4 and d.Magnitude < CLASH_RANGE then
					local aimA = (va.Aim - ra.Position)
					local aimB = (vb.Aim - rb.Position)
					if aimA.Magnitude > 1 and aimB.Magnitude > 1
						and aimA.Unit:Dot(d.Unit) > CLASH_AIM_DOT
						and aimB.Unit:Dot(-d.Unit) > CLASH_AIM_DOT then
						startClash(va.Caster, vb.Caster)
						return
					end
				end
			end
		end
	end
end)

------------------------------------------------------------ input
local function handle(caster, action, targetPos)
	local character = caster.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart")
	if not rootPart then
		stopVolley(caster)
		return
	end
	if typeof(targetPos) ~= "Vector3" or targetPos ~= targetPos then
		targetPos = nil
	end

	if action == "Zoltraak" then
		zoltraak(caster, character, rootPart, targetPos)
	elseif action == "Start" then
		startVolley(caster, character, rootPart, targetPos)
	elseif action == "Aim" then
		local v = volleys[caster]
		if v and targetPos then
			v.Aim = targetPos
			StaffAnim.SetAim(character, targetPos)
		end
	elseif action == "Stop" then
		stopVolley(caster)
	end
end

beamEvent.OnServerEvent:Connect(handle)
SpellRegistry.Register("Beam", handle)
Players.PlayerRemoving:Connect(function(player)
	stopVolley(player)
	lastZoltraak[player] = nil
	local clash = clashOf[player]
	if clash then
		endClash(clash, nil, nil)
	end
end)
