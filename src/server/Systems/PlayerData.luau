--!strict
-- Each player's profile while they're on this server: what they own, and their fleets on the
-- map. New players get a starting planet and Fleet 1. Profiles settle their timers every
-- second (finished crafts and upgrades) and changes are pushed to the phone.
--
-- Saving: profiles live in a DataStore with a session lock (Lib/Store), saved every minute
-- when changed, when the player leaves and when the server shuts down. A player who is
-- offline can still be attacked: their profile is loaded for the battle and saved after.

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
local Store = require(script.Parent.Parent.Lib.Store)

local PlayerData = {}

PlayerData.VERSION = "0.4.0 (milestone 4)"
PlayerData.STORE = "SeedWarProfiles"
PlayerData.AUTOSAVE = 60
PlayerData.OFFLINE_IDLE = 90 -- seconds an offline player's profile stays loaded after use

-- Whether a player is online on another server of the galaxy (GalaxyShare sets it). Their
-- profile is locked there, so battles here use the shared snapshot and send the result over.
PlayerData.elsewhere = function(_userId: number): boolean
	return false
end

-- The tag of a guild id, for fleets placed on the map (Guilds sets it).
PlayerData.guildTag = nil :: ((guildId: string) -> string?)?

-- Decides whether a player plays on this server (the Router sets it). Returns false when
-- the player is being sent to a server running their galaxy.
PlayerData.route = nil :: ((player: Player, profile: any) -> boolean)?

-- Fired with (userId) after a profile is ready on this server.
PlayerData.loaded = Signal.new()
-- Fired with (userId, events) when crafts or upgrades finish.
PlayerData.settled = Signal.new()
-- Fired with (userId) when this server lets go of a profile (saved and unlocked).
PlayerData.released = Signal.new()
-- Called before loading a profile from the store, so a server holding it can be asked to
-- let go first (GalaxyShare sets it).
PlayerData.beforeLoad = nil :: ((userId: number) -> ())?

local profiles: { [number]: any } = {}
local dirty: { [number]: boolean } = {} -- needs pushing to the phone
local unsaved: { [number]: boolean } = {} -- needs saving
local online: { [number]: boolean } = {}
local lastUsed: { [number]: number } = {}
local loading: { [number]: boolean } = {}

local function key(userId: number): string
	return `p_{userId}`
end

function PlayerData.get(userId: number): any
	return profiles[userId]
end

function PlayerData.all(): { [number]: any }
	return profiles
end

-- Mark a profile changed: its owner gets a fresh copy shortly, and it will be saved.
function PlayerData.changed(userId: number)
	dirty[userId] = true
	unsaved[userId] = true
	lastUsed[userId] = os.clock()
end

-- Marks a profile for the next save without pushing it to the phone.
function PlayerData.touch(userId: number)
	unsaved[userId] = true
end

function PlayerData.isOnline(userId: number): boolean
	return online[userId] == true
end

-- Loads (and locks) a profile from the store. Returns the profile, nil for a new player,
-- or false when it couldn't be loaded.
local function loadFromStore(userId: number, name: string): any
	local before = PlayerData.beforeLoad
	if before then
		before(userId)
	end
	local ok, data = Store.lockAndLoad(PlayerData.STORE, key(userId))
	if not ok then
		return false
	end
	if data == nil then
		return nil
	end
	return ProfileRules.migrate(data, userId, name, Galaxy.now())
end

function PlayerData.save(userId: number, release: boolean): boolean
	local p = profiles[userId]
	if not p then
		return true
	end
	PlayerData.recordPositions(p)
	unsaved[userId] = nil
	local ok = Store.saveLocked(PlayerData.STORE, key(userId), p, release)
	if not ok then
		warn(`[PlayerData] lost the save lock for {userId}`)
	end
	return ok
end

-- Reads a saved profile without loading or locking it (for profile views). May be a little
-- out of date when another server holds it.
function PlayerData.peek(userId: number): any
	local p = profiles[userId]
	if p then
		return p
	end
	local ok, record = Store.get(PlayerData.STORE, key(userId))
	if ok and type(record) == "table" and type(record.data) == "table" then
		return record.data
	end
	return nil
end

-- Saves a profile, lets go of its lock and forgets it.
local function drop(userId: number)
	if profiles[userId] then
		PlayerData.save(userId, true)
		profiles[userId] = nil
		dirty[userId] = nil
		unsaved[userId] = nil
		PlayerData.released:fire(userId)
	end
end

-- Deletes a player's saved profile for good and forgets it here without saving it again.
function PlayerData.erase(userId: number): boolean
	profiles[userId] = nil
	dirty[userId] = nil
	unsaved[userId] = nil
	local ok = Store.remove(PlayerData.STORE, key(userId))
	PlayerData.released:fire(userId)
	return ok
end

-- Lets go of an offline player's profile so another server can load it. Returns false when
-- the player is online here (their profile stays).
function PlayerData.release(userId: number): boolean
	if online[userId] then
		return false
	end
	drop(userId)
	return true
end

-- The profile of any player, loading it if they're offline (for battles and captures).
-- Returns nil if it can't be loaded right now.
function PlayerData.ensure(userId: number): any
	local p = profiles[userId]
	if p then
		lastUsed[userId] = os.clock()
		return p
	end
	if userId <= 0 or loading[userId] or PlayerData.elsewhere(userId) then
		return nil
	end
	loading[userId] = true
	local loaded = loadFromStore(userId, "Commander")
	loading[userId] = nil
	if loaded == false or loaded == nil then
		return nil
	end
	if profiles[userId] then
		return profiles[userId]
	end
	profiles[userId] = loaded
	lastUsed[userId] = os.clock()
	PlayerData.reconcilePlanets(loaded)
	ProfileRules.settle(loaded, Galaxy.now())
	PlayerData.loaded:fire(userId)
	return loaded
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
	-- GDD: new players start on an outer rim Carbon specialist when one is free.
	local free, carbon = {}, {}
	for id, s in Galaxy.planets do
		local planet = Galaxy.planet(id)
		if planet.starting and s.owner == nil then
			table.insert(free, id)
			if planet.specialty == 4 then
				table.insert(carbon, id)
			end
		end
	end
	if #carbon > 0 then
		free = carbon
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
				local tag = PlayerData.guildTag
				local gid = if tag then p.guild else nil
				Galaxy.place({
					id = fid,
					owner = p.userId,
					name = info.name,
					kind = "player",
					x = x,
					y = y,
					charges = info.charges or { full = World.NEW_FLEET_CHARGES, fillingSince = now },
					guild = gid,
					tag = if tag and gid then tag(gid) else nil,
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

-- Drops planets the player no longer holds (lost while they were offline).
function PlayerData.reconcilePlanets(p: any)
	for i = #p.planets, 1, -1 do
		local s = Galaxy.planets[p.planets[i]]
		if not s or s.owner ~= p.userId then
			table.remove(p.planets, i)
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
	local userId = player.UserId
	online[userId] = true
	if profiles[userId] then
		-- Already loaded (they were attacked while offline, or rejoined quickly).
		profiles[userId].name = player.DisplayName
		PlayerData.changed(userId)
		return
	end
	while loading[userId] do
		task.wait(0.2)
	end
	local now = Galaxy.now()
	local p = profiles[userId] or loadFromStore(userId, player.DisplayName)
	if p == false then
		online[userId] = nil
		player:Kick("Your save couldn't be loaded. Please try again in a minute.")
		return
	end
	if not player.Parent then
		-- Left while loading: let go of the lock.
		if p then
			profiles[userId] = p
			PlayerData.save(userId, true)
			profiles[userId] = nil
		end
		online[userId] = nil
		return
	end
	local isNew = p == nil
	if not p then
		p = ProfileRules.new(userId, player.DisplayName, now)
	end
	p.name = player.DisplayName
	profiles[userId] = p
	local route = PlayerData.route
	if route and not route(player, p) then
		-- Off to a server running their galaxy: save and let go of the lock first.
		online[userId] = nil
		drop(userId)
		return
	end
	Galaxy.waitLoaded()
	if isNew then
		PlayerData.claimStartingPlanet(p)
		-- New players' Fleet 1 starts with full fold charges, next to their planet.
		for _, info in p.fleets do
			info.charges = { full = World.FOLD_CHARGES, fillingSince = now }
			local rx, ry = rallyTile(p)
			info.x, info.y = Galaxy.freeTileNear(rx, ry, 40)
		end
	end
	PlayerData.reconcilePlanets(p)
	ProfileRules.settle(p, now)
	PlayerData.syncFleets(p)
	PlayerData.changed(userId)
	PlayerData.loaded:fire(userId)
end

local function onLeave(player: Player)
	local userId = player.UserId
	online[userId] = nil
	drop(userId)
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
	game:BindToClose(function()
		local pending = 0
		for userId in profiles do
			pending += 1
			task.spawn(function()
				PlayerData.save(userId, true)
				pending -= 1
			end)
		end
		local waited = 0
		while pending > 0 and waited < 25 do
			task.wait(0.5)
			waited += 0.5
		end
	end)
	-- Autosave changed profiles, and let go of offline players' profiles once idle.
	task.spawn(function()
		while true do
			task.wait(PlayerData.AUTOSAVE)
			for userId in table.clone(unsaved) do
				if profiles[userId] then
					PlayerData.save(userId, false)
				end
			end
		end
	end)
	task.spawn(function()
		while true do
			task.wait(15)
			for userId in table.clone(profiles) do
				if not online[userId] and os.clock() - (lastUsed[userId] or 0) > PlayerData.OFFLINE_IDLE then
					drop(userId)
				end
			end
		end
	end)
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
