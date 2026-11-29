--!strict
-- Each player's own data while they're on this server. Milestone 2 keeps it in memory and
-- gives a new player a starting planet and their first fleet; saving arrives in milestone 4.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)

export type Profile = {
	userId: number,
	name: string,
	seedLevel: number,
	home: number?, -- starting planet id
	nextFleet: number,
}

local PlayerData = {}

PlayerData.VERSION = "0.2.0 (milestone 2)"

local profiles: { [number]: Profile } = {}

function PlayerData.get(userId: number): Profile?
	return profiles[userId]
end

function PlayerData.newFleetId(p: Profile): string
	local id = `{p.userId}:{p.nextFleet}`
	p.nextFleet += 1
	return id
end

-- A free starting planet, picked at random so new players spread around the rim.
local function claimStartingPlanet(p: Profile): number?
	local free = {}
	for id, s in Galaxy.planets do
		local planet = Galaxy.planet(id)
		if planet.starting and s.owner == nil then
			table.insert(free, id)
		end
	end
	if #free == 0 then
		return nil
	end
	local id = free[math.random(1, #free)]
	local s = Galaxy.planets[id]
	s.owner = p.userId
	s.ownerName = p.name
	s.raiders = false
	Galaxy.planetChanged(id)
	return id
end

local function placeFirstFleet(p: Profile)
	local planetId = p.home
	if not planetId then
		return
	end
	for _, t in Galaxy.contactTiles(planetId) do
		if Galaxy.free(t[1], t[2]) then
			Galaxy.place({
				id = PlayerData.newFleetId(p),
				owner = p.userId,
				name = "Fleet 1",
				kind = "player",
				x = t[1],
				y = t[2],
				charges = { full = World.FOLD_CHARGES, fillingSince = Galaxy.now() },
			})
			return
		end
	end
end

local function onJoin(player: Player)
	if profiles[player.UserId] then
		return
	end
	local p: Profile = {
		userId = player.UserId,
		name = player.DisplayName,
		seedLevel = 1,
		home = nil,
		nextFleet = 1,
	}
	profiles[player.UserId] = p
	if #Galaxy.fleetsOf(player.UserId) == 0 then
		p.home = claimStartingPlanet(p)
		placeFirstFleet(p)
	end
end

local function onHello(player: Player): { [string]: any }
	local p = profiles[player.UserId]
	if not p then
		onJoin(player)
		p = profiles[player.UserId]
	end
	local fleets = {}
	for _, f in Galaxy.fleetsOf(player.UserId) do
		table.insert(fleets, Galaxy.fleetView(f))
	end
	local home = p and p.home and Galaxy.planet(p.home)
	return {
		version = PlayerData.VERSION,
		seed = Galaxy.map.seed,
		now = Galaxy.now(),
		userId = player.UserId,
		fleets = fleets,
		home = if home then { id = home.id, x = home.x, y = home.y } else nil,
	}
end

function PlayerData.init()
	-- Nobody walks around: the game is the map, so characters never spawn.
	Players.CharacterAutoLoads = false
	Net.on("hello", onHello)
end

function PlayerData.start()
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
	print(`Seed War server {PlayerData.VERSION} started`)
end

return PlayerData
