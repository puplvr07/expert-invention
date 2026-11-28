-- Lets spells be cast by players or by NPCs (the mirror clone) through the
-- same code, and tracks which spells each player uses so the clone can copy
-- their style.
--
-- A "caster" is either a Player or a table made by SpellRegistry.NewCaster
-- with the same fields the spell scripts use: Character, Name, UserId,
-- Parent, GetAttribute, SetAttribute.
local SpellRegistry = {}

local handlers: { [string]: (any, ...any) -> () } = {}
local usage: { [number]: { [string]: number } } = {}

function SpellRegistry.Register(name: string, handler: (any, ...any) -> ())
	handlers[name] = handler
end

-- Casts a registered spell as `caster` (runs in its own thread).
function SpellRegistry.Cast(name: string, caster: any, ...: any)
	local handler = handlers[name]
	if handler then
		task.spawn(handler, caster, ...)
	end
end

-- Spell scripts call this when a cast actually happens.
function SpellRegistry.Note(caster: any, spell: string)
	if typeof(caster) ~= "Instance" then
		return -- only learn from real players
	end
	local u = usage[caster.UserId]
	if not u then
		u = {}
		usage[caster.UserId] = u
	end
	u[spell] = (u[spell] or 0) + 1
end

function SpellRegistry.Usage(player: Player): { [string]: number }
	return usage[player.UserId] or {}
end

local nextId = 0
-- Makes a caster for an NPC model. Mana, MaxMana and MagicColor live as
-- attributes on the model.
function SpellRegistry.NewCaster(model: Model, name: string)
	nextId += 1
	local caster = {
		Character = model,
		Name = name,
		-- Far below any real (or Studio test, -1, -2, ...) player's UserId
		UserId = -(1e9 + nextId),
		Parent = workspace,
		IsClone = true,
	}
	function caster:GetAttribute(key: string)
		return model:GetAttribute(key)
	end
	function caster:SetAttribute(key: string, value: any)
		model:SetAttribute(key, value)
	end
	return caster
end

return SpellRegistry
