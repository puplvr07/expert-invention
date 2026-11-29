-- Tuning values and elemental archetypes for open-world rogue mages.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Elements = require(ReplicatedStorage:WaitForChild("Elements"))

return {
	MaxTotal = 12,
	MaxPerType = 2,
	RespawnMin = 60,
	RespawnMax = 120,
	ThinkInterval = 0.15,
	SimulationRadius = 250,
	BillboardDistance = 80,
	SpawnRadius = { Min = 32, Max = 90 },
	FallbackRadius = { Min = 220, Max = 400 },
	Common = {
		MaxMana = 180,
		ManaRegen = 9,
		AlertTime = 0.55,
		WanderRadius = 28,
		AttackWindup = 0.55,
		DeathManaReward = 25,
	},
	Types = {
		Fire = {
			Name = "Fire Mage", Element = "Fire", Color = Elements.Colors.Fire,
			Home = "FireHome", Health = 125, WalkSpeed = 14, AggroRange = 92, Leash = 170, PreferredRange = 38,
			AttackCooldown = 2.7, ManaCost = 9, Damage = 13, BoltScale = 0.85, Burn = true,
			BarrageRange = 24, BarrageCooldown = 9, BarrageCount = 3, BarrageDamage = 6, BarrageMana = 4,
		},
		Water = {
			Name = "Water Mage", Element = "Water", Color = Elements.Colors.Water,
			Home = "WaterHome", Health = 118, WalkSpeed = 13, AggroRange = 88, Leash = 165, PreferredRange = 36,
			AttackCooldown = 2.9, ManaCost = 8, Damage = 10, BoltScale = 0.8, SpiritCooldown = 16,
		},
		Lightning = {
			Name = "Lightning Mage", Element = "Lightning", Color = Elements.Colors.Lightning,
			Home = "LightningHome", Health = 112, WalkSpeed = 14, AggroRange = 100, Leash = 180, PreferredRange = 48,
			AttackCooldown = 13, StormCooldown = 16, ZoltraakCooldown = 7,
		},
		Earth = {
			Name = "Earth Mage", Element = "Earth", Color = Elements.Colors.Earth,
			Home = "EarthHome", Health = 190, WalkSpeed = 10, AggroRange = 82, Leash = 150, PreferredRange = 28,
			AttackCooldown = 3.5, ManaCost = 9, Damage = 12, BoltScale = 1.05, SlamRange = 16,
			SlamCooldown = 11, SlamDamage = 17, SlamRadius = 9, TelekinesisCooldown = 13,
			GolemCooldown = 32,
			ShieldCooldown = 15, ShieldDuration = 0.8,
		},
		Ice = {
			Name = "Ice Mage", Element = "Ice", Color = Elements.Colors.Ice,
			Home = "IceHome", Health = 112, WalkSpeed = 14, AggroRange = 92, Leash = 170, PreferredRange = 42,
			AttackCooldown = 3.1, ManaCost = 9, Damage = 11, BoltScale = 0.9, SlowDuration = 2, SlowMultiplier = 0.72,
		},
		Wind = {
			Name = "Wind Mage", Element = "Wind", Color = Elements.Colors.Wind,
			Home = "WindHome", Health = 96, WalkSpeed = 18, AggroRange = 90, Leash = 185, PreferredRange = 34,
			AttackCooldown = 2.4, ManaCost = 7, Damage = 8, BoltScale = 0.75,
			DodgeChance = 0.28, DodgeCooldown = 4.5, DodgeIFrames = 0.38, DodgePower = 34,
		},
	},
}
