--!strict
-- Neutral forces on the map: a raider group guards every neutral planet (defenders on the
-- colossi), and beaten groups come back after a while if the planet is still neutral.
-- Moons that were looted to nothing come back too.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Raiders = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Raiders"))
local Layers = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Layers"))
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))

local Galaxy = require(script.Parent.Galaxy)
local Net = require(script.Parent.Net)

local PvE = {}

PvE.MOON_RESPAWN = 60 * 60

local fleets: { [string]: any } = {} -- raider fleet id -> Types.Fleet (with damage taken)
local backAt: { [number]: number } = {} -- planet id -> when its raiders return
local moonBackAt: { [number]: number } = {}

function PvE.raiderId(planetId: number): string
	return `r{planetId}`
end

-- The fleet a raider group fights with, keeping damage between battles.
function PvE.fleetFor(f: any): any
	local fleet = fleets[f.id]
	if not fleet then
		local p = Galaxy.planet(f.planet)
		fleet = Raiders.fleetFor(f.id, p.layer)
		fleets[f.id] = fleet
	end
	return fleet
end

function PvE.setFleet(id: string, fleet: any)
	fleets[id] = fleet
end

-- A raider group was beaten: the planet is open until they return.
function PvE.beaten(f: any)
	fleets[f.id] = nil
	Galaxy.remove(f.id)
	local s = Galaxy.planets[f.planet]
	if s then
		s.raiders = false
		backAt[f.planet] = Galaxy.now() + Raiders.RESPAWN
		Galaxy.planetChanged(f.planet)
	end
end

-- A planet went back to neutral: raiders move in after the usual wait.
function PvE.planetFreed(planetId: number)
	backAt[planetId] = Galaxy.now() + Raiders.RESPAWN
end

local function spawn(planetId: number): boolean
	local id = PvE.raiderId(planetId)
	if Galaxy.fleets[id] then
		return true
	end
	local p = Galaxy.planet(planetId)
	for _, t in Galaxy.contactTiles(planetId) do
		if Galaxy.free(t[1], t[2]) then
			Galaxy.place({
				id = id,
				owner = 0,
				name = if p.layer == Layers.COLOSSI then "Defenders" else "Raiders",
				kind = if p.layer == Layers.COLOSSI then "defender" else "raider",
				x = t[1],
				y = t[2],
				charges = { full = 0, fillingSince = 0 },
				planet = planetId,
			})
			local s = Galaxy.planets[planetId]
			s.raiders = true
			backAt[planetId] = nil
			return true
		end
	end
	return false
end

function PvE.moonDestroyed(moonId: number)
	Galaxy.moonHp[moonId] = nil
	moonBackAt[moonId] = Galaxy.now() + PvE.MOON_RESPAWN
	Net.pushAll(NetDefs.PUSHES.moon, { id = moonId, hp = nil })
end

function PvE.init() end

function PvE.start()
	-- Every neutral planet outside the starting band starts guarded.
	for id, s in Galaxy.planets do
		if s.raiders and s.owner == nil then
			spawn(id)
		elseif s.owner == nil and not Galaxy.planet(id).starting then
			-- Beaten before a restart: they come back after the usual wait.
			PvE.planetFreed(id)
		end
	end
	task.spawn(function()
		while true do
			task.wait(15)
			local now = Galaxy.now()
			for planetId, at in backAt do
				local s = Galaxy.planets[planetId]
				if s.owner ~= nil then
					backAt[planetId] = nil
				elseif now >= at then
					spawn(planetId)
					Galaxy.planetChanged(planetId)
				end
			end
			for moonId, at in moonBackAt do
				if now >= at then
					moonBackAt[moonId] = nil
					local m = Galaxy.map.moons[moonId]
					Galaxy.moonHp[moonId] = m.maxHp
					Net.pushAll(NetDefs.PUSHES.moon, { id = moonId, hp = m.maxHp })
				end
			end
		end
	end)
end

return PvE
