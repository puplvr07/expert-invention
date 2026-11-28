-- Animates every caster's staff on this client (poses, hand IK, circles),
-- starts aim assist / lock-on (Z or middle mouse) and the cursor HUD
-- (mana bar + charge meter).
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local StaffAnim = require(ReplicatedStorage:WaitForChild("StaffAnim"))
local AimAssist = require(ReplicatedStorage:WaitForChild("AimAssist"))
local CursorHUD = require(ReplicatedStorage:WaitForChild("CursorHUD"))
StaffAnim.StartClient()
AimAssist.Start()
CursorHUD.Start()
