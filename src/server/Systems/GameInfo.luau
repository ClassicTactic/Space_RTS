--!strict
-- Placeholder system so the start-up path runs end to end in milestone 1.
-- It prints the build and checks that the shared rules load on the server.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameInfo = {}

GameInfo.VERSION = "0.1.0 (milestone 1)"

function GameInfo.init()
	local Shared = ReplicatedStorage:WaitForChild("Shared")
	local Levels = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Levels"))
	assert(Levels.statMult(11) == 2, "shared rules failed to load")
end

function GameInfo.start()
	print(`Seed War server {GameInfo.VERSION} started`)
end

return GameInfo
