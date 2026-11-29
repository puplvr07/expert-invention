-- Server-side shield bookkeeping shared by the spell scripts.
-- Each raised guard is a Model in workspace.Shields with invisible hit boxes
-- (CanQuery on), so fireball/beam/spirit raycasts stop on it.
--
-- Kinds: "Hex" (the T shield, can parry) and "Blood" (blood tendrils
-- guarding their caster, can't parry).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CollectionService = game:GetService("CollectionService")

local ShieldService = {}

local folder = workspace:FindFirstChild("Shields")
if not folder then
	folder = Instance.new("Folder")
	folder.Name = "Shields"
	folder.Parent = workspace
end
ShieldService.Folder = folder

local spellFxEvent = ReplicatedStorage:FindFirstChild("SpellFXEv")
if not spellFxEvent then
	spellFxEvent = Instance.new("RemoteEvent")
	spellFxEvent.Name = "SpellFXEv"
	spellFxEvent.Parent = ReplicatedStorage
end
ShieldService.FXEvent = spellFxEvent

-- Player is a Player or an NPC caster table (see SpellRegistry).
type Shield = { Model: Model, Player: any, Health: number, OnBreak: (() -> ())?, Raised: number, Kind: string }

-- Raising the shield this soon before a hit is a PARRY: the bolt bounces back.
ShieldService.PARRY_WINDOW = 0.3

local shields: { [Model]: Shield } = {}

function ShieldService.Register(model: Model, player: any, health: number, onBreak: () -> (), kind: string?)
	shields[model] = { Model = model, Player = player, Health = health, OnBreak = onBreak, Raised = os.clock(), Kind = kind or "Hex" }
	model:SetAttribute("ShieldMaxHealth", health)
	model:SetAttribute("ShieldHealth", health)
	local character = typeof(player) == "Instance" and player:IsA("Player") and player.Character
	if character then
		character:SetAttribute("ShieldMaxHealth", health)
		character:SetAttribute("ShieldHealth", health)
	end
	model.Destroying:Once(function()
		shields[model] = nil
	end)
end

-- The shield model a part belongs to, if any.
function ShieldService.GetShield(part: Instance?): Model?
	if not part or not part:IsDescendantOf(folder) then
		return nil
	end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and shields[model] then
		return model
	end
	return nil
end

-- Who a shield part belongs to (Player or caster), if it's a shield.
function ShieldService.OwnerOf(part: Instance?): any?
	local model = ShieldService.GetShield(part)
	return model and shields[model].Player or nil
end

-- The player's own hexagon shield (first one found).
function ShieldService.GetOwnShield(player: any): Model?
	for model, s in pairs(shields) do
		if s.Player == player then
			return model
		end
	end
	return nil
end

-- Blood tendrils on their way to a target are solid: spells (Zoltraak, beams,
-- cutting magic, bolts) can hit them. Each registered hitbox calls `onHit`.
local tendrilParts: { [BasePart]: { Owner: any, OnHit: (Vector3) -> () } } = {}

function ShieldService.RegisterTendril(part: BasePart, owner: any, onHit: (Vector3) -> ())
	tendrilParts[part] = { Owner = owner, OnHit = onHit }
	part.Destroying:Once(function()
		tendrilParts[part] = nil
	end)
end

function ShieldService.IsTendril(part: Instance?): boolean
	return part ~= nil and tendrilParts[part :: BasePart] ~= nil
end

-- If `part` is a tendril, strikes it and returns true (the spell stops there).
function ShieldService.HitTendril(part: Instance?, position: Vector3): boolean
	local t = part and tendrilParts[part :: BasePart]
	if not t then
		return false
	end
	task.spawn(t.OnHit, position)
	return true
end

-- Ignore list for a caster's raycasts: their character, effects, all their
-- own guards and their own golem (so your spells fly through your ally).
function ShieldService.IgnoreFor(player: any, character: Model, extra: { Instance }?): { Instance }
	local list = { character }
	for _, i in ipairs(extra or {}) do
		table.insert(list, i)
	end
	for _, golem in ipairs(CollectionService:GetTagged("Golem")) do
		if golem:GetAttribute("GolemOwner") == player.UserId then
			table.insert(list, golem)
		end
	end
	for model, s in pairs(shields) do
		if s.Player == player then
			table.insert(list, model)
		end
	end
	for part, t in pairs(tendrilParts) do
		if t.Owner == player then
			table.insert(list, part)
		end
	end
	return list
end

-- If `part` is a hexagon shield raised within the parry window, returns its
-- owner (and the shield takes no damage).
function ShieldService.TryParry(part: Instance?): any?
	local model = ShieldService.GetShield(part)
	local s = model and shields[model]
	if s and s.Kind == "Hex" and os.clock() - s.Raised <= ShieldService.PARRY_WINDOW then
		return s.Player
	end
	return nil
end

-- Damages a shield. Returns true if `part` was a shield (so the hit is absorbed).
-- `cells` is how many hexagons light up (3 for bolts, 6-8 for beams).
function ShieldService.Hit(part: Instance?, damage: number, position: Vector3, cells: number?, impactRadius: number?): boolean
	local model = ShieldService.GetShield(part)
	if not model then
		return false
	end
	local s = shields[model]
	s.Health -= damage
	model:SetAttribute("ShieldHealth", math.max(0, s.Health))
	local character = typeof(s.Player) == "Instance" and s.Player:IsA("Player") and s.Player.Character
	if character then character:SetAttribute("ShieldHealth", math.max(0, s.Health)) end
	local radius = typeof(impactRadius) == "number" and math.max(0, impactRadius)
		or math.clamp(math.sqrt(math.max(damage, 1)) * 0.14, 0.45, 2.5)
	spellFxEvent:FireAllClients("ShieldHit", s.Player.Character, position, damage, cells or 3, s.Kind, radius)
	if s.Health <= 0 then
		shields[model] = nil
		if s.OnBreak then
			s.OnBreak()
		end
	end
	return true
end

return ShieldService
