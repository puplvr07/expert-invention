-- Helpers for finding the player's staff so spells can spawn from it.
-- Positions come from StaffAnim's pose math, so the server and clients agree
-- even though only clients actually move the staff.
local StaffAnim = require(script.Parent:WaitForChild("StaffAnim"))

local Staff = {}

function Staff.GetHead(character: Model?): BasePart?
	local staff = character and character:FindFirstChild("Staff")
	local head = staff and staff:FindFirstChild("StaffHead")
	if head and head:IsA("BasePart") then
		return head
	end
	return nil
end

-- World position of the staff orb, or nil if the character has no staff.
function Staff.GetTipPosition(character: Model?): Vector3?
	if not character then
		return nil
	end
	local tip = StaffAnim.GetTip(character)
	return tip
end

-- Where spells come out: the magic circle in front of the orb, falling back
-- to the right hand or the character's position.
function Staff.GetCastPosition(character: Model): Vector3
	local point = StaffAnim.GetCirclePoint(character)
	if point then
		return point
	end
	local hand = character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm")
	if hand and hand:IsA("BasePart") then
		return hand.Position
	end
	return character:GetPivot().Position
end

function Staff.IsEquipped(character: Model?): boolean
	return StaffAnim.IsEquipped(character)
end

-- Server: spells call this before casting. The staff must be equipped
-- (G / the Equip button); if it isn't, the player gets a reminder and the
-- spell doesn't cast.
local lastHint = {}
function Staff.RequireEquipped(caster: any, character: Model?): boolean
	if character and StaffAnim.IsEquipped(character) and character:FindFirstChild("Staff") then
		return true
	end
	if typeof(caster) == "Instance" and caster:IsA("Player") then
		local now = os.clock()
		if not lastHint[caster] or now - lastHint[caster] > 2 then
			lastHint[caster] = now
			local fx = game:GetService("ReplicatedStorage"):FindFirstChild("SpellFXEv")
			if fx then
				fx:FireClient(caster, "Announce", "Equip your staff first (G)", caster:GetAttribute("MagicColor"))
			end
		end
	end
	return false
end

-- Direction the staff is pointing (or the character's facing).
function Staff.GetCastDirection(character: Model): Vector3
	local _, dir = StaffAnim.GetTip(character)
	if dir then
		return dir
	end
	return character:GetPivot().LookVector
end

return Staff
