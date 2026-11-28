-- Paste this whole file into Studio's Command Bar (View > Command Bar) and
-- press Enter. It keeps your Forest, the Terrain, the Baseplate and the
-- SpawnLocation, and moves everything else in the Workspace into
-- ServerStorage > MapArchive. Nothing is deleted: drag anything back if you
-- need it, or press Ctrl+Z right after to undo.
local CHS = game:GetService("ChangeHistoryService")
local ServerStorage = game:GetService("ServerStorage")
local KEEP_CLASSES = { Camera = true, Terrain = true, SpawnLocation = true }
local KEEP_NAMES = { Baseplate = true, LairSpot = true }
local forest = nil
for _, c in ipairs(workspace:GetChildren()) do
	if c.Name:lower():find("forest") then
		forest = c
	end
end
if not forest then
	warn("CleanupMap: no 'Forest' in the Workspace - nothing was moved.")
	return
end
local recording = CHS:TryBeginRecording("Clean up map")
local archive = ServerStorage:FindFirstChild("MapArchive") or Instance.new("Folder")
archive.Name = "MapArchive"
archive.Parent = ServerStorage
local moved = {}
for _, c in ipairs(workspace:GetChildren()) do
	local keep = KEEP_CLASSES[c.ClassName] or KEEP_NAMES[c.Name] or c.Name:lower():find("forest")
	if not keep then
		local ok = pcall(function()
			c.Parent = archive
		end)
		if ok then
			table.insert(moved, c.Name)
		end
	end
end
if recording then
	CHS:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
print(("CleanupMap: moved %d things into ServerStorage.MapArchive:"):format(#moved))
print(table.concat(moved, ", "))
