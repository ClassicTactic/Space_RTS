--!strict
-- Walks new players through the tutorial (shared/Config/Tutorial). Steps finish when the
-- player does the thing: a request, a game event, or a tap on Next for reading steps.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local TutorialDefs = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Tutorial"))

local Net = require(script.Parent.Net)
local PlayerData = require(script.Parent.PlayerData)
local Combat = require(script.Parent.Combat)
local Capture = require(script.Parent.Capture)

local Tutorial = {}

-- Requests that finish a step when they succeed.
local ACTION_TRIGGERS = {
	setFormation = "setFormation",
	savePreset = "savePreset",
	craft = "craft",
	split = "split",
	fold = "fold",
}

-- p.tutorial counts finished steps; past the last step the tutorial is done.
function Tutorial.trigger(userId: number, trigger: string)
	local p = PlayerData.get(userId)
	if not p then
		return
	end
	local step = TutorialDefs.STEPS[p.tutorial + 1]
	if step and step.trigger == trigger then
		p.tutorial += 1
		PlayerData.changed(userId)
	end
end

function Tutorial.init()
	Net.on("tutorial", function(player: Player, trigger: string)
		if not TutorialDefs.CLIENT_TRIGGERS[trigger] then
			Net.fail("Unknown step")
		end
		Tutorial.trigger(player.UserId, trigger)
		return true
	end)
	Net.on("skipTutorial", function(player: Player)
		local p = PlayerData.get(player.UserId)
		if p then
			p.tutorial = #TutorialDefs.STEPS
			PlayerData.changed(player.UserId)
		end
		return true
	end)
	Net.done:connect(function(player: Player, action: string, ...)
		local t = ACTION_TRIGGERS[action]
		if t then
			Tutorial.trigger(player.UserId, t)
		elseif action == "upgrade" then
			local p = PlayerData.get(player.UserId)
			local shipId = ...
			local s = p and p.ships[shipId]
			if s and s.kind == "seed" then
				Tutorial.trigger(player.UserId, "upgradeSeed")
			end
		end
	end)
	Combat.fought:connect(function(attacker: number, defender: number)
		if attacker > 0 and defender == 0 then
			Tutorial.trigger(attacker, "raiders")
		end
	end)
	Capture.taken:connect(function(userId: number)
		Tutorial.trigger(userId, "capture")
	end)
end

return Tutorial
