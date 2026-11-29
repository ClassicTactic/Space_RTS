--!strict
-- Each player's profile while they're on this server: what they own, and their fleets on the
-- map. New players get a starting planet and Fleet 1. Profiles settle their timers every
-- second (finished crafts and upgrades) and changes are pushed to the phone.
-- Milestone 4 adds saving to DataStores.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local World = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("World"))
local Ships = (require :: any)(Shared:WaitForChild("Config"):WaitForChild("Ships"))
local ProfileRules = (require :: any)(Shared:WaitForChild("Rules"):WaitForChild("Profile"))
local NetDefs = (require :: any)(Shared:WaitForChild("Net"))
local Signal = (require :: any)(Shared:WaitForChild("Signal"))

local Net = require(script.Parent.Net)
local Galaxy = require(script.Parent.Galaxy)

local PlayerData = {}

PlayerData.VERSION = "0.3.0 (milestone 3)"

-- Fired with (userId) after a profile is ready on this server.
PlayerData.loaded = Signal.new()
-- Fired with (userId, events) when crafts or upgrades finish.
PlayerData.settled = Signal.new()

local profiles: { [number]: any } = {}
local dirty: { [number]: boolean } = {}

-- Hooks later milestones fill in: loading and saving profiles.
PlayerData.loadProfile = nil :: ((userId: number) -> any)?
PlayerData.saveProfile = nil :: ((profile: any) -> ())?

function PlayerData.get(userId: number): any
	return profiles[userId]
end

function PlayerData.all(): { [number]: any }
	return profiles
end

-- Mark a profile changed: its owner gets a fresh copy shortly, and it will be saved.
function PlayerData.changed(userId: number)
	dirty[userId] = true
end

function PlayerData.push(userId: number)
	local p = profiles[userId]
	local player = Players:GetPlayerByUserId(userId)
	if p and player then
		Net.push(player, NetDefs.PUSHES.profile, p)
	end
end

function PlayerData.toast(userId: number, text: string)
	local player = Players:GetPlayerByUserId(userId)
	if player then
		Net.push(player, NetDefs.PUSHES.toast, text)
	end
end

-- A free starting planet, picked at random so new players spread around the rim.
function PlayerData.claimStartingPlanet(p: any): number?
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
	PlayerData.givePlanet(p, id)
	return id
end

function PlayerData.givePlanet(p: any, id: number)
	local s = Galaxy.planets[id]
	if s.owner and s.owner ~= p.userId then
		local old = profiles[s.owner]
		if old then
			local i = table.find(old.planets, id)
			if i then
				table.remove(old.planets, i)
			end
			PlayerData.changed(old.userId)
		end
	end
	s.owner = p.userId
	s.ownerName = p.name
	s.guild = p.guild
	s.raiders = false
	if not table.find(p.planets, id) then
		table.insert(p.planets, id)
	end
	Galaxy.planetChanged(id)
	PlayerData.changed(p.userId)
end

-- Where a player's fleets gather when they have no saved spot: their first planet, or the
-- middle of the starting band.
local function rallyTile(p: any): (number, number)
	local id = p.planets[1]
	if id then
		local c = Galaxy.contactTiles(id)[1]
		return c[1], c[2]
	end
	return 20, 290
end

-- Makes the map match the profile: every fleet in the profile is on the map, and no others.
function PlayerData.syncFleets(p: any)
	local now = Galaxy.now()
	for _, fid in ProfileRules.fleetIds(p) do
		local info = p.fleets[fid]
		local f = Galaxy.fleets[fid]
		if f then
			f.name = info.name
		else
			local x, y = info.x, info.y
			if not x or not y or not Galaxy.free(x, y) then
				local rx, ry = rallyTile(p)
				x, y = Galaxy.freeTileNear(rx, ry, 40)
			end
			if x and y then
				Galaxy.place({
					id = fid,
					owner = p.userId,
					name = info.name,
					kind = "player",
					x = x,
					y = y,
					charges = info.charges or { full = World.NEW_FLEET_CHARGES, fillingSince = now },
				})
			end
		end
	end
	for _, f in Galaxy.fleetsOf(p.userId) do
		if not p.fleets[f.id] then
			Galaxy.remove(f.id)
		end
	end
end

-- Copies map positions back into the profile (before saving).
function PlayerData.recordPositions(p: any)
	for fid, info in p.fleets do
		local f = Galaxy.fleets[fid]
		if f then
			info.x, info.y = f.x, f.y
			info.charges = f.charges
		end
	end
end

local function onJoin(player: Player)
	if profiles[player.UserId] then
		return
	end
	local now = Galaxy.now()
	local loader = PlayerData.loadProfile
	local p = if loader then loader(player.UserId) else nil
	if p == false then
		player:Kick("Your save couldn't be loaded. Please try again in a minute.")
		return
	end
	if not player.Parent then
		return
	end
	local isNew = p == nil
	if not p then
		p = ProfileRules.new(player.UserId, player.DisplayName, now)
	end
	p.name = player.DisplayName
	profiles[player.UserId] = p
	if isNew or #p.planets == 0 and next(p.fleets) == nil then
		PlayerData.claimStartingPlanet(p)
	end
	-- New players' Fleet 1 starts with full fold charges.
	if isNew then
		for _, info in p.fleets do
			info.charges = { full = World.FOLD_CHARGES, fillingSince = now }
			local rx, ry = rallyTile(p)
			info.x, info.y = Galaxy.freeTileNear(rx, ry, 40)
		end
	end
	ProfileRules.settle(p, now)
	PlayerData.syncFleets(p)
	PlayerData.changed(p.userId)
	PlayerData.loaded:fire(p.userId)
end

local function onLeave(player: Player)
	local p = profiles[player.UserId]
	if not p then
		return
	end
	PlayerData.recordPositions(p)
	local saver = PlayerData.saveProfile
	if saver then
		saver(p)
	end
	profiles[player.UserId] = nil
	dirty[player.UserId] = nil
	-- Fleets stay on the map while their owner is away.
end

local function onHello(player: Player): { [string]: any }
	local p = profiles[player.UserId]
	local waited = 0
	while not p and waited < 15 do
		task.wait(0.25)
		waited += 0.25
		p = profiles[player.UserId]
	end
	if not p then
		Net.fail("Still loading, try again")
	end
	local fleets = {}
	for _, f in Galaxy.fleetsOf(player.UserId) do
		table.insert(fleets, Galaxy.fleetView(f))
	end
	local homeId = p.planets[1]
	local home = homeId and Galaxy.planet(homeId)
	return {
		version = PlayerData.VERSION,
		seed = Galaxy.map.seed,
		now = Galaxy.now(),
		userId = player.UserId,
		fleets = fleets,
		profile = p,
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
	Players.PlayerRemoving:Connect(onLeave)
	for _, player in Players:GetPlayers() do
		task.spawn(onJoin, player)
	end
	-- Settle timers every second; push changed profiles at most a few times a second.
	task.spawn(function()
		while true do
			task.wait(1)
			local now = Galaxy.now()
			for userId, p in profiles do
				local events = ProfileRules.settle(p, now)
				if #events > 0 then
					PlayerData.syncFleets(p)
					PlayerData.changed(userId)
					PlayerData.settled:fire(userId, events)
					for _, e in events do
						local s = p.ships[e.ship]
						local name = if s then Ships.DEFS[s.kind].name else "Ship"
						if e.kind == "crafted" then
							PlayerData.toast(userId, `{name} crafted`)
						elseif e.kind == "upgraded" then
							PlayerData.toast(userId, `{name} reached level {e.level}`)
						elseif e.kind == "aura" then
							PlayerData.toast(userId, `{name} aura reached level {e.level}`)
						end
					end
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(0.3)
			for userId in dirty do
				dirty[userId] = nil
				PlayerData.push(userId)
			end
		end
	end)
	print(`Seed War server {PlayerData.VERSION} started`)
end

return PlayerData
