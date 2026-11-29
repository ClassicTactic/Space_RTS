--!strict
-- Test place tools from prototype v7, so long timers can be checked in minutes: +100k of
-- every resource, finish every timer, and skip time forward. Only in Studio, or in a place
-- marked with the workspace attribute TestPlace = true, and only for the game's creator or
-- user ids listed in the workspace attribute Testers ("123,456"). Never in the live game.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local PlayerData = require(script.Parent.PlayerData)

local DevTools = {}

DevTools.MAX_SKIP = 7 * 24 * 3600

function DevTools.enabled(): boolean
	return RunService:IsStudio() or workspace:GetAttribute("TestPlace") == true
end

function DevTools.allowed(player: Player): boolean
	if not DevTools.enabled() then
		return false
	end
	if RunService:IsStudio() or player.UserId == game.CreatorId then
		return true
	end
	local list = workspace:GetAttribute("Testers")
	if type(list) == "string" then
		for id in string.gmatch(list, "%d+") do
			if tonumber(id) == player.UserId then
				return true
			end
		end
	end
	return false
end

-- Moves a profile's timers `seconds` into the past. With `everything`, income, healing and
-- shields move too (skip time); without, only crafts, upgrades and charges (finish now).
local function shift(p: any, seconds: number, everything: boolean)
	for _, s in p.ships do
		if s.upgrade then
			s.upgrade.startedAt -= seconds
		end
		for _, h in s.hulls or {} do
			if h.upgrade then
				h.upgrade.startedAt -= seconds
			end
		end
		if s.hpAt and everything then
			s.hpAt -= seconds
		end
	end
	for _, q in p.queues do
		q.startedAt -= seconds
	end
	if everything then
		p.resAt -= seconds
		if p.shieldUntil > Galaxy.now() then
			p.shieldUntil -= seconds
		end
	end
	for _, f in Galaxy.fleetsOf(p.userId) do
		f.charges.fillingSince -= seconds
		Galaxy.fleetChanged(f)
	end
	for _, info in p.fleets do
		info.cooldownUntil = 0
	end
end

function DevTools.init()
	Net.on("dev", function(player: Player, tool: string, amount: number?)
		if not DevTools.allowed(player) then
			Net.fail("Test tools are off here")
		end
		local p = PlayerData.get(player.UserId)
		if not p then
			Net.fail("Still loading")
		end
		if tool == "resources" then
			for i = 1, 4 do
				p.resources[i] += 100000
			end
		elseif tool == "finish" then
			shift(p, 365 * 24 * 3600, false)
		elseif tool == "skip" then
			shift(p, math.clamp(amount or 3600, 0, DevTools.MAX_SKIP), true)
		else
			Net.fail("Unknown tool")
		end
		PlayerData.changed(p.userId)
		return true
	end)
	Players.PlayerAdded:Connect(function(player)
		player:SetAttribute("SeedWarDev", DevTools.allowed(player))
	end)
	for _, player in Players:GetPlayers() do
		player:SetAttribute("SeedWarDev", DevTools.allowed(player))
	end
end

return DevTools
