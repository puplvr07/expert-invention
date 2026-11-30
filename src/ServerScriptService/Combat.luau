-- Shared combat rules. Every spell deals damage and spends mana through here,
-- so the skill mechanics apply everywhere:
--
--   * Damage multipliers: Archmage tier (creator / gamepass) x2, high ground
--     +15%, direct head hits +30%, riders take +25% while flying.
--   * Dodge i-frames: a dashing character takes no damage (and earns mana).
--   * Elements + combos: Water soaks (Wet), Fire burns (Burning).
--       Lightning on a Wet target  -> ELECTROCUTED: double damage + stun
--       Earth on a Burning target  -> MOLTEN: an extra explosion around them
--   * Mana from good play: hits, parries, dodges and perfect casts refund mana.
--   * Overload: cast without enough mana and you pay the rest in health and
--     get stunned briefly.
--   * Flying casters pay 1.5x mana; heavy hits knock riders off the broom.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Combat = {}

local HIT_MANA_REFUND = 0.35 -- mana gained per point of damage dealt
local PARRY_MANA = 25
local DODGE_MANA = 15
local PERFECT_MANA = 10
local FLYING_MANA_MULT = 1.5
local FLYING_DAMAGE_TAKEN = 1.25
local HIGH_GROUND_HEIGHT = 10
local HIGH_GROUND_BONUS = 1.15
local HEAD_BONUS = 1.3
local KNOCKOFF_DAMAGE = 8 -- hits this big knock a rider off the broom
local WET_TIME = 5
local BURN_STATUS_TIME = 4
local CAST_SLOW_MULTIPLIER = 0.58
local castSlowStates = setmetatable({}, { __mode = "k" })

local fxEvent = ReplicatedStorage:FindFirstChild("SpellFXEv")
if not fxEvent then
	fxEvent = Instance.new("RemoteEvent")
	fxEvent.Name = "SpellFXEv"
	fxEvent.Parent = ReplicatedStorage
end

-- Fired with (player) when a rider should be knocked off their broom
local dismount = script.Parent:FindFirstChild("Dismount")
if not dismount then
	dismount = Instance.new("BindableEvent")
	dismount.Name = "Dismount"
	dismount.Parent = script.Parent
end
Combat.DismountEvent = dismount

local function now(): number
	return workspace:GetServerTimeNow()
end

local function rootOf(model: Instance?): BasePart?
	local r = model and model:FindFirstChild("HumanoidRootPart")
	return (r and r:IsA("BasePart")) and r or nil
end

-- Floating combat text at a spot, seen by everyone nearby.
function Combat.Text(position: Vector3, text: string, color: Color3?)
	fxEvent:FireAllClients("CombatText", position, text, color or Color3.fromRGB(240, 204, 120))
end

function Combat.CharacterOf(caster): Model?
	return caster and caster.Character
end

function Combat.DamageMult(caster): number
	if not caster then
		return 1
	end
	local m = caster:GetAttribute("DamageMult")
	return typeof(m) == "number" and m or 1
end

function Combat.GiveMana(caster, amount: number)
	if not caster then
		return
	end
	local mana = caster:GetAttribute("Mana")
	local max = caster:GetAttribute("MaxMana") or 1000
	if typeof(mana) == "number" then
		caster:SetAttribute("Mana", math.min(max, mana + amount))
	end
end

-- High ground: casting from well above where you aim reaches further
-- (up to +50% range, starting 5 studs up).
function Combat.RangeMult(caster, aimAt: Vector3?): number
	local root = caster and rootOf(caster.Character)
	if not root or typeof(aimAt) ~= "Vector3" then
		return 1
	end
	return 1 + math.clamp((root.Position.Y - aimAt.Y - 5) / 50, 0, 0.5)
end

-- Set by BeamHan: (hitCharacter, attacker, amount) pushes a beam clash
-- toward whoever was hit. Spirits use it.
Combat.ClashBoost = nil :: ((Model, any, number) -> ())?

------------------------------------------------------------ status
function Combat.IsStunned(character: Model?): boolean
	return character ~= nil and (character:GetAttribute("StunnedUntil") or 0) > now()
end

function Combat.Stun(character: Model, duration: number)
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then
		return
	end
	local untilT = now() + duration
	if not Combat.IsStunned(character) then
		character:SetAttribute("StunSpeed", hum.WalkSpeed)
	end
	character:SetAttribute("StunnedUntil", math.max(untilT, character:GetAttribute("StunnedUntil") or 0))
	hum.WalkSpeed = 0
	task.delay(duration + 0.05, function()
		if character.Parent and not Combat.IsStunned(character) and not character:GetAttribute("InClash") then
			hum.WalkSpeed = character:GetAttribute("StunSpeed") or 16
		end
	end)
end

-- Applies a keyed, composable movement slow while a spell is charging/channeling.
-- The original speed is restored when the final charge window ends, while
-- respecting concurrent stuns, clashes, and ice slow.
function Combat.SetCastSlow(character: Model?, reason: string, enabled: boolean)
	if not character then return end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum then return end
	local state = castSlowStates[character]
	if enabled then
		if not state then
			local baseSpeed = hum.WalkSpeed
			if Combat.IsStunned(character) then
				baseSpeed = character:GetAttribute("StunSpeed") or baseSpeed
			elseif character:GetAttribute("InClash") then
				baseSpeed = character:GetAttribute("ClashWalkSpeed") or baseSpeed
			elseif (character:GetAttribute("IceSlowUntil") or 0) > now() then
				baseSpeed = character:GetAttribute("IceSlowBaseSpeed") or baseSpeed
			end
			state = { BaseSpeed = baseSpeed, Reasons = {} }
			castSlowStates[character] = state
		end
		state.Reasons[reason] = true
		if not Combat.IsStunned(character) and not character:GetAttribute("InClash") then
			local multiplier = CAST_SLOW_MULTIPLIER
			if (character:GetAttribute("IceSlowUntil") or 0) > now() then
				local iceBase = character:GetAttribute("IceSlowBaseSpeed")
				if typeof(iceBase) == "number" and iceBase > 0 then
					multiplier *= math.clamp(hum.WalkSpeed / iceBase, 0.1, 1)
				end
			end
			hum.WalkSpeed = state.BaseSpeed * multiplier
		end
		return
	end
	if not state then return end
	state.Reasons[reason] = nil
	if next(state.Reasons) then return end
	castSlowStates[character] = nil
	if Combat.IsStunned(character) then
		character:SetAttribute("StunSpeed", state.BaseSpeed)
	elseif character:GetAttribute("InClash") then
		character:SetAttribute("ClashWalkSpeed", state.BaseSpeed)
	elseif (character:GetAttribute("IceSlowUntil") or 0) > now() then
		local iceBase = character:GetAttribute("IceSlowBaseSpeed")
		local multiplier = 0.72
		if typeof(iceBase) == "number" and iceBase > 0 then
			multiplier = math.clamp(hum.WalkSpeed / iceBase, 0.1, 1)
		end
		character:SetAttribute("IceSlowBaseSpeed", state.BaseSpeed)
		hum.WalkSpeed = state.BaseSpeed * multiplier
	else
		hum.WalkSpeed = state.BaseSpeed
	end
end

function Combat.SetIFrames(character: Model, duration: number)
	character:SetAttribute("IFramesUntil", now() + duration)
end

function Combat.HasIFrames(character: Model?): boolean
	return character ~= nil and (character:GetAttribute("IFramesUntil") or 0) > now()
end

local function hasStatus(model: Model, name: string): boolean
	return (model:GetAttribute(name .. "Until") or 0) > now()
end
local function setStatus(model: Model, name: string, duration: number)
	model:SetAttribute(name .. "Until", now() + duration)
end
local function clearStatus(model: Model, name: string)
	model:SetAttribute(name .. "Until", nil)
end
Combat.HasStatus = hasStatus
Combat.SetStatus = setStatus

------------------------------------------------------------ mana
-- Spends mana for a cast. Flying costs 1.5x. If `allowOverload` and there
-- isn't enough, the caster pays the rest in health and is stunned briefly.
function Combat.SpendMana(caster, cost: number, allowOverload: boolean?): boolean
	local character = caster.Character
	if character and character:GetAttribute("IsFlying") == true then
		cost *= FLYING_MANA_MULT
	end
	local mana = caster:GetAttribute("Mana")
	if typeof(mana) ~= "number" then
		return true -- NPCs without a mana pool cast freely
	end
	if mana >= cost then
		caster:SetAttribute("Mana", mana - cost)
		return true
	end
	if not allowOverload or not character then
		return false
	end
	local hum = character:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 1 then
		return false
	end
	-- OVERLOAD: drain the rest from your life force
	local missing = cost - mana
	caster:SetAttribute("Mana", 0)
	hum.Health = math.max(1, hum.Health - missing * 0.6)
	Combat.Stun(character, 0.7)
	local root = rootOf(character)
	if root then
		Combat.Text(root.Position + Vector3.new(0, 3, 0), "OVERLOAD", Color3.fromRGB(200, 40, 40))
	end
	return true
end

function Combat.Perfect(caster, position: Vector3)
	Combat.GiveMana(caster, PERFECT_MANA)
	Combat.Text(position, "PERFECT", Color3.fromRGB(255, 230, 140))
end

function Combat.Parried(defender, position: Vector3)
	Combat.GiveMana(defender, PARRY_MANA)
	Combat.Text(position, "PARRY", Color3.fromRGB(140, 220, 255))
end

------------------------------------------------------------ damage
-- A golem and its summoner never hurt each other (or the summoner's other golems).
function Combat.IsFriendly(target: Model, attacker): boolean
	if not attacker then
		return false
	end
	local attackerCharacter = attacker.Character
	if attackerCharacter and attackerCharacter:GetAttribute("IsElementalMage") == true
		and (target:GetAttribute("IsElementalMage") == true or target:GetAttribute("IsClone") == true
			or target:GetAttribute("IsEcho") == true) then
		return true
	end
	local targetOwner = target:GetAttribute("GolemOwner")
	if targetOwner ~= nil and targetOwner == attacker.UserId then
		return true
	end
	local attackerOwner = attacker:GetAttribute("GolemOwner")
	if attackerOwner ~= nil then
		local p = Players:GetPlayerFromCharacter(target)
		if (p and p.UserId == attackerOwner) or targetOwner == attackerOwner then
			return true
		end
	end
	return false
end

-- opts: { Kind = "Fire"|"Water"|"Lightning"|"Earth"|"Arcane", Part = hit part,
--         NoReward = true, NoCombo = true }
-- Returns the damage actually dealt.
function Combat.Damage(target: Model?, amount: number, attacker, opts: { [string]: any }?): number
	opts = opts or {}
	local attackerCharacter = attacker and attacker.Character
	if not target then
		return 0
	end
	local hum = target:FindFirstChildOfClass("Humanoid")
	if not hum or hum.Health <= 0 then
		return 0
	end
	if Combat.IsFriendly(target, attacker) then
		return 0
	end
	local targetRoot = rootOf(target)

	-- Weak-point bosses (the Stone Colossus) only take damage from hits on a part
	-- marked with the "WeakPoint" attribute (its glowing ore). Anything else
	-- (rock body, burn ticks, area effects with no hit part) does nothing.
	if target:GetAttribute("WeakPointOnly") == true then
		local part = opts.Part
		if not (part and part:GetAttribute("WeakPoint") == true) then
			if now() - (target:GetAttribute("WeakPointHint") or 0) > 1.5 then
				target:SetAttribute("WeakPointHint", now())
				local at = part and part:IsA("BasePart") and part.Position or (targetRoot and targetRoot.Position)
				if at then
					Combat.Text(at + Vector3.new(0, 4, 0), "AIM FOR THE ORE", Color3.fromRGB(70, 255, 215))
				end
			end
			return 0
		end
		local mult = target:GetAttribute("WeakPointMultiplier")
		if typeof(mult) == "number" then
			amount *= mult
		end
	end

	-- Dodging: i-frames make you untouchable (and reward the dodge)
	if Combat.HasIFrames(target) then
		local last = target:GetAttribute("LastDodgeReward") or 0
		if now() - last > 0.4 then
			target:SetAttribute("LastDodgeReward", now())
			local p = Players:GetPlayerFromCharacter(target)
			if p then
				Combat.GiveMana(p, DODGE_MANA)
			end
			if targetRoot then
				Combat.Text(targetRoot.Position + Vector3.new(0, 3, 0), "DODGE", Color3.fromRGB(180, 255, 180))
			end
		end
		return 0
	end

	amount *= Combat.DamageMult(attacker)
	local attackerRoot = rootOf(attacker and attacker.Character)
	if attackerRoot and targetRoot and attackerRoot.Position.Y - targetRoot.Position.Y > HIGH_GROUND_HEIGHT then
		amount *= HIGH_GROUND_BONUS
	end
	if opts.Part and opts.Part.Name == "Head" then
		amount *= HEAD_BONUS
	end
	if target:GetAttribute("IsFlying") == true then
		amount *= FLYING_DAMAGE_TAKEN
	end

	-- Elemental combos
	local kind = opts.Kind
	if not opts.NoCombo then
		if kind == "Lightning" and hasStatus(target, "Wet") then
			clearStatus(target, "Wet")
			amount *= 2
			Combat.Stun(target, 1)
			if targetRoot then
				Combat.Text(targetRoot.Position + Vector3.new(0, 3.5, 0), "ELECTROCUTED", Color3.fromRGB(255, 240, 110))
				fxEvent:FireAllClients("Combo", "Electrocute", targetRoot.Position)
			end
		elseif kind == "Earth" and hasStatus(target, "Burning") and targetRoot then
			clearStatus(target, "Burning")
			Combat.Text(targetRoot.Position + Vector3.new(0, 3.5, 0), "MOLTEN", Color3.fromRGB(255, 130, 40))
			fxEvent:FireAllClients("Combo", "Molten", targetRoot.Position)
			-- The burning rock bursts, hurting everyone close by
			for _, m in ipairs(workspace:GetChildren()) do
				local r = rootOf(m)
				if m:IsA("Model") and m ~= target and r and (r.Position - targetRoot.Position).Magnitude < 9
					and not (attacker and m == attacker.Character) then
					Combat.Damage(m, 8, attacker, { NoCombo = true, NoReward = true })
				end
			end
			amount += 8
		end
	end
	if not opts.NoCombo and kind == "Ice" and hasStatus(target, "Wet") then
		-- Ice on a soaked target: FROZEN solid for a moment
		clearStatus(target, "Wet")
		amount *= 1.5
		Combat.Stun(target, 1.6)
		if targetRoot then
			Combat.Text(targetRoot.Position + Vector3.new(0, 3.5, 0), "FROZEN", Color3.fromRGB(170, 230, 255))
			fxEvent:FireAllClients("Combo", "Freeze", targetRoot.Position)
		end
	end
	if kind == "Water" then
		setStatus(target, "Wet", WET_TIME)
	elseif kind == "Fire" then
		setStatus(target, "Burning", BURN_STATUS_TIME)
	elseif kind == "Ice" then
		local multiplier = attackerCharacter and attackerCharacter:GetAttribute("IceSlowMultiplier") or 0.72
		local duration = attackerCharacter and attackerCharacter:GetAttribute("IceSlowDuration") or 1.6
		if typeof(multiplier) ~= "number" then multiplier = 0.72 end
		if typeof(duration) ~= "number" then duration = 1.6 end
		local currentUntil = target:GetAttribute("IceSlowUntil") or 0
		if currentUntil <= now() then
			target:SetAttribute("IceSlowBaseSpeed", hum.WalkSpeed)
		end
		local slowUntil = math.max(currentUntil, now() + duration)
		target:SetAttribute("IceSlowUntil", slowUntil)
		hum.WalkSpeed = (target:GetAttribute("IceSlowBaseSpeed") or hum.WalkSpeed) * math.clamp(multiplier, 0.1, 1)
		task.delay(duration + 0.05, function()
			if target.Parent and hum.Parent and (target:GetAttribute("IceSlowUntil") or 0) <= now() then
				hum.WalkSpeed = target:GetAttribute("IceSlowBaseSpeed") or hum.WalkSpeed
				target:SetAttribute("IceSlowUntil", nil)
				target:SetAttribute("IceSlowBaseSpeed", nil)
			end
		end)
	end

	hum:TakeDamage(amount)

	-- Landing hits gives mana back
	if attacker and not opts.NoReward and attacker.Character ~= target then
		Combat.GiveMana(attacker, amount * HIT_MANA_REFUND)
	end
	-- Heavy hits knock riders off the broom
	if target:GetAttribute("IsFlying") == true and amount >= KNOCKOFF_DAMAGE then
		local p = Players:GetPlayerFromCharacter(target)
		if p then
			dismount:Fire(p)
			if targetRoot then
				Combat.Text(targetRoot.Position + Vector3.new(0, 3, 0), "KNOCKED DOWN", Color3.fromRGB(230, 120, 90))
			end
		end
	end
	return amount
end

return Combat
