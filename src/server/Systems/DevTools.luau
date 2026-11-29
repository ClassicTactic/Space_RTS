--!strict
-- Test place tools from prototype v7, so long timers can be checked in minutes: +100k of
-- every resource, finish every timer, and skip time forward. Only in Studio, or in a place
-- marked with the workspace attribute TestPlace = true, and only for the game's creator or
-- user ids listed in the workspace attribute Testers ("123,456"). Never in the live game.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local World = (require :: any)(
	ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("World")
)

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)
local Movement = require(script.Parent.Movement)
local PlayerData = require(script.Parent.PlayerData)

local DevTools = {}

DevTools.MAX_SKIP = 7 * 24 * 3600
DevTools.MAX_BOTS = 500

-- Load test: bot fleets that wander the map like players would, so the map sharing, pathing
-- and phone traffic can be measured with many fleets. Bots never fight.
local bots: { string } = {}
local botRun = 0

local function stopBots()
	botRun += 1
	for _, id in bots do
		if Galaxy.fleets[id] then
			Galaxy.remove(id)
		end
	end
	table.clear(bots)
end

local function startBots(count: number, near: { number }?): number
	stopBots()
	local run = botRun
	local rng = Random.new()
	local size = World.MAP_TILES
	local tag = string.sub(if game.JobId ~= "" then game.JobId else "studio", 1, 6)
	for n = 1, count do
		for _ = 1, 20 do
			local x, y
			if near then
				x = near[1] + rng:NextInteger(-40, 40)
				y = near[2] + rng:NextInteger(-40, 40)
			else
				x = rng:NextInteger(1, size)
				y = rng:NextInteger(1, size)
			end
			local fx, fy = Galaxy.freeTileNear(x, y, 3)
			if fx and fy then
				local id = `bot{tag}:{n}`
				Galaxy.place({
					id = id,
					owner = -n,
					name = `Bot {n}`,
					kind = "bot",
					x = fx,
					y = fy,
					charges = { full = 0, fillingSince = 0 },
				})
				table.insert(bots, id)
				break
			end
		end
	end
	task.spawn(function()
		local started = os.clock()
		while botRun == run do
			for _, id in bots do
				local f = Galaxy.fleets[id]
				if f and not f.move and rng:NextNumber() < 0.3 then
					local tx = math.clamp(f.x + rng:NextInteger(-15, 15), 1, size)
					local ty = math.clamp(f.y + rng:NextInteger(-15, 15), 1, size)
					Movement.go(f, tx, ty)
				end
			end
			task.wait(2)
			if os.clock() - started > 10 then
				started = os.clock()
				local moving = 0
				for _, id in bots do
					local f = Galaxy.fleets[id]
					if f and f.move then
						moving += 1
					end
				end
				print(
					`[LoadTest] {#bots} bots, {moving} moving, {math.floor(workspace:GetRealPhysicsFPS())} fps, `
						.. `{math.floor(Stats:GetTotalMemoryUsageMb())} MB, `
						.. `{math.floor(Stats.DataSendKbps)} kB/s out`
				)
			end
		end
	end)
	return #bots
end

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
		elseif tool == "loadtest" then
			local home = p.planets[1] and Galaxy.planet(p.planets[1])
			local placed = startBots(
				math.clamp(math.floor(amount or 100), 1, DevTools.MAX_BOTS),
				if home then { home.x, home.y } else nil
			)
			return placed
		elseif tool == "stoptest" then
			stopBots()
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
